`timescale 1ns/1ps

// TileLink Uncached Lightweight (TL-UL) slave port that bridges to an
// AXI4-Lite master port. Drives the existing axi4lite_slave in this repo
// so the same RTL can be exercised through either protocol.
//
// Pipelining:
//   MAX_OUTSTANDING parameter (default 2) caps the number of TL transactions
//   accepted on channel A before a corresponding D response is consumed.
//   AXI4-Lite itself is single-outstanding (one AW/W/B group and one AR/R
//   group at a time), so the bridge serializes AXI internally; the pipeline
//   buys overlap between TL A acceptance, AXI processing, and D delivery.
//
//   Per TL-1.8.1, responses for transactions sharing an a_source must come
//   back in issue order; transactions with different sources may reorder.
//   Because AXI4-Lite completes in issue order, a FIFO response queue
//   trivially satisfies both: same-source is in-order, different-source
//   is also in-order (a stricter superset that the spec permits).
//
// Supported opcodes (channel A):
//   - PutFullData    (opcode 0)
//   - PutPartialData (opcode 1)
//   - Get            (opcode 4)
// Unsupported opcodes are flagged pre-AXI and return AccessAck with
// d_denied=1 (no AXI traffic generated). a_param must be 0 on TL-UL;
// non-zero a_param also produces d_denied=1.
//
// a_size legality:
//   The bus is DATA_W bits wide; the maximum legal a_size is log2(DATA_W/8).
//   Requests with a_size larger than this are flagged pre-AXI as denied.
//
// Address alignment:
//   TL-UL requires a_address aligned to (1<<a_size). Misaligned requests
//   are flagged pre-AXI as denied.
//
// Not modeled (deliberate):
//   - TL-UH burst (a beat carrying > DATA_W bits).
//   - TL-C channels B/C/E (probe / release / grant-ack).
//   - a_corrupt / d_corrupt (TL-UH+).
module tilelink_ul_to_axi4lite #(
    parameter int ADDR_W          = 32,
    parameter int DATA_W          = 32,
    parameter int TL_SRC_W        = 4,
    parameter int TL_SNK_W        = 1,
    parameter int TL_SZ_W         = 3,
    parameter int MAX_OUTSTANDING = 2
)(
    input  logic                    clk,
    input  logic                    rst_n,

    // ---- TileLink TL-UL slave port (master drives a_*, sees d_*) ----
    input  logic                    a_valid,
    output logic                    a_ready,
    input  logic [2:0]              a_opcode,
    input  logic [2:0]              a_param,    // must be 0 on TL-UL
    input  logic [TL_SZ_W-1:0]      a_size,
    input  logic [TL_SRC_W-1:0]     a_source,
    input  logic [ADDR_W-1:0]       a_address,
    input  logic [DATA_W/8-1:0]     a_mask,
    input  logic [DATA_W-1:0]       a_data,

    output logic                    d_valid,
    input  logic                    d_ready,
    output logic [2:0]              d_opcode,
    output logic [1:0]              d_param,    // always 0 on TL-UL
    output logic [TL_SZ_W-1:0]      d_size,
    output logic [TL_SRC_W-1:0]     d_source,
    output logic [TL_SNK_W-1:0]     d_sink,
    output logic                    d_denied,
    output logic [DATA_W-1:0]       d_data,

    // ---- AXI4-Lite master port (drives axi4lite_slave) ----
    output logic [ADDR_W-1:0]       awaddr,
    output logic [2:0]              awprot,
    output logic                    awvalid,
    input  logic                    awready,

    output logic [DATA_W-1:0]       wdata,
    output logic [DATA_W/8-1:0]     wstrb,
    output logic                    wvalid,
    input  logic                    wready,

    input  logic [1:0]              bresp,
    input  logic                    bvalid,
    output logic                    bready,

    output logic [ADDR_W-1:0]       araddr,
    output logic [2:0]              arprot,
    output logic                    arvalid,
    input  logic                    arready,

    input  logic [DATA_W-1:0]       rdata,
    input  logic [1:0]              rresp,
    input  logic                    rvalid,
    output logic                    rready
);

    // TL-UL opcodes (channel A)
    localparam logic [2:0] TL_OP_PUT_FULL    = 3'd0;
    localparam logic [2:0] TL_OP_PUT_PARTIAL = 3'd1;
    localparam logic [2:0] TL_OP_GET         = 3'd4;

    // TL-UL response opcodes (channel D)
    localparam logic [2:0] TL_OP_ACCESS_ACK      = 3'd0;
    localparam logic [2:0] TL_OP_ACCESS_ACK_DATA = 3'd1;

    localparam int STRB_W = DATA_W/8;
    localparam int MAX_SZ = $clog2(STRB_W); // 32-bit bus → 2

    // Counter / pointer widths
    localparam int CNT_W = $clog2(MAX_OUTSTANDING+1);
    localparam int PTR_W = (MAX_OUTSTANDING <= 1) ? 1 : $clog2(MAX_OUTSTANDING);
    localparam logic [PTR_W-1:0] PTR_LAST = PTR_W'(MAX_OUTSTANDING - 1);

    // ------------------------------------------------------------------
    // Request / response queues.
    //
    // Stored as per-field unpacked arrays rather than struct-arrays:
    // iverilog -g2012 cannot index a packed-struct unpacked array on a
    // non-constant select. Flat arrays are equivalent at synthesis and
    // keep the model portable between iverilog, Verilator, and Yosys.
    //
    // pre_denied is computed at A acceptance and short-circuits the AXI
    // path: when set, the issuer skips AXI traffic and emits AccessAck
    // with d_denied=1.
    // ------------------------------------------------------------------
    logic                  req_pre_denied [MAX_OUTSTANDING];
    logic [2:0]            req_opcode     [MAX_OUTSTANDING];
    logic [TL_SRC_W-1:0]   req_source     [MAX_OUTSTANDING];
    logic [TL_SZ_W-1:0]    req_size       [MAX_OUTSTANDING];
    logic [ADDR_W-1:0]     req_address    [MAX_OUTSTANDING];
    logic [STRB_W-1:0]     req_mask       [MAX_OUTSTANDING];
    logic [DATA_W-1:0]     req_data       [MAX_OUTSTANDING];

    logic                  resp_is_get    [MAX_OUTSTANDING];
    logic [TL_SRC_W-1:0]   resp_source    [MAX_OUTSTANDING];
    logic [TL_SZ_W-1:0]    resp_size      [MAX_OUTSTANDING];
    logic [DATA_W-1:0]     resp_data      [MAX_OUTSTANDING];
    logic                  resp_denied    [MAX_OUTSTANDING];

    logic [PTR_W-1:0]        req_wr_ptr,  req_rd_ptr;
    logic [PTR_W-1:0]        resp_wr_ptr, resp_rd_ptr;
    logic [CNT_W-1:0]        req_count;
    logic [CNT_W-1:0]        resp_count;

    // n_inflight: TL transactions accepted on A but not yet retired on D.
    // Equals req_count + (issuer_busy ? 1 : 0) + resp_count. Tracked as a
    // dedicated counter to make the a_ready gate cheap and the formal
    // bound assertion simple (n_inflight <= MAX_OUTSTANDING).
    logic [CNT_W-1:0]        n_inflight;

    wire req_full   = (req_count  == MAX_OUTSTANDING[CNT_W-1:0]);
    wire req_empty  = (req_count  == '0);
    wire resp_full  = (resp_count == MAX_OUTSTANDING[CNT_W-1:0]);
    wire resp_empty = (resp_count == '0);

    // ------------------------------------------------------------------
    // Channel A acceptance — push into request FIFO.
    //
    // Pre-denial covers four cases (compute once at acceptance so the
    // issuer/SVA can rely on a single denied flag):
    //   1. unsupported opcode (anything other than PutFull/PutPartial/Get)
    //   2. a_param != 0 (reserved on TL-UL)
    //   3. a_size > MAX_SZ (would require burst, which TL-UL forbids)
    //   4. a_address not aligned to (1<<a_size)
    // ------------------------------------------------------------------
    wire op_legal = (a_opcode == TL_OP_PUT_FULL) ||
                    (a_opcode == TL_OP_PUT_PARTIAL) ||
                    (a_opcode == TL_OP_GET);
    wire size_legal = (a_size <= MAX_SZ[TL_SZ_W-1:0]);
    // alignment: low a_size bits of address must be zero.
    // For a_size > MAX_SZ the size_legal check fires first, so we can
    // safely compute alignment against the smaller of a_size and ADDR_W.
    wire [ADDR_W-1:0] align_mask = ({{(ADDR_W-1){1'b0}}, 1'b1} << a_size) - 1'b1;
    wire addr_aligned = ((a_address & align_mask) == '0);
    wire param_legal  = (a_param == 3'd0);

    wire a_pre_denied = !(op_legal && size_legal && addr_aligned && param_legal);

    wire a_fire = a_valid && a_ready;

    assign a_ready = (n_inflight < MAX_OUTSTANDING[CNT_W-1:0]) && !req_full;

    // ------------------------------------------------------------------
    // AXI issuer FSM
    // Pops the head of req_fifo, runs AW+W+B or AR+R against AXI4-Lite,
    // pushes a tl_resp_t into resp_fifo. Skips AXI when pre_denied.
    // ------------------------------------------------------------------
    typedef enum logic [2:0] {
        I_IDLE,
        I_AW_W,
        I_AW,
        I_W,
        I_B_WAIT,
        I_AR,
        I_R_WAIT,
        I_PUSH_RESP
    } issuer_state_e;

    issuer_state_e iss_state, iss_next;

    // Current request being issued — single-instance registers (not arrays),
    // so iverilog has no trouble with selects on them.
    logic                  cur_pre_denied;
    logic [2:0]            cur_opcode;
    logic [TL_SRC_W-1:0]   cur_source;
    logic [TL_SZ_W-1:0]    cur_size;
    logic [ADDR_W-1:0]     cur_address;
    logic [STRB_W-1:0]     cur_mask;
    logic [DATA_W-1:0]     cur_data;

    logic [1:0]            cur_bresp;
    logic [DATA_W-1:0]     cur_rdata;
    logic [1:0]            cur_rresp;
    logic                  cur_denied;

    wire iss_busy   = (iss_state != I_IDLE);
    wire cur_is_get = (cur_opcode == TL_OP_GET);

    // Pop request when transitioning out of IDLE.
    wire req_pop = (iss_state == I_IDLE) && !req_empty && !resp_full;

    // Head-of-queue projections for the issuer next-state logic.
    wire        head_pre_denied = req_pre_denied[req_rd_ptr];
    wire [2:0]  head_opcode     = req_opcode[req_rd_ptr];

    // ---- Issuer next-state ----
    always_comb begin
        iss_next = iss_state;
        case (iss_state)
            I_IDLE: if (!req_empty && !resp_full) begin
                if (head_pre_denied) begin
                    iss_next = I_PUSH_RESP;
                end else begin
                    unique case (head_opcode)
                        TL_OP_PUT_FULL,
                        TL_OP_PUT_PARTIAL: iss_next = I_AW_W;
                        TL_OP_GET:         iss_next = I_AR;
                        default:           iss_next = I_PUSH_RESP; // belt-and-suspenders
                    endcase
                end
            end
            I_AW_W: begin
                if      (awready && wready) iss_next = I_B_WAIT;
                else if (awready)           iss_next = I_W;
                else if (wready)            iss_next = I_AW;
            end
            I_AW:       if (awready) iss_next = I_B_WAIT;
            I_W:        if (wready)  iss_next = I_B_WAIT;
            I_B_WAIT:   if (bvalid)  iss_next = I_PUSH_RESP;
            I_AR:       if (arready) iss_next = I_R_WAIT;
            I_R_WAIT:   if (rvalid)  iss_next = I_PUSH_RESP;
            I_PUSH_RESP: iss_next = I_IDLE; // single-cycle push
            default:     iss_next = I_IDLE;
        endcase
    end

    // ---- Issuer sequential ----
    integer i;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            iss_state      <= I_IDLE;
            req_rd_ptr     <= '0;
            req_wr_ptr     <= '0;
            req_count      <= '0;
            resp_rd_ptr    <= '0;
            resp_wr_ptr    <= '0;
            resp_count     <= '0;
            n_inflight     <= '0;
            cur_bresp      <= 2'b00;
            cur_rresp      <= 2'b00;
            cur_rdata      <= '0;
            cur_denied     <= 1'b0;
            cur_pre_denied <= 1'b0;
            cur_opcode     <= '0;
            cur_source     <= '0;
            cur_size       <= '0;
            cur_address    <= '0;
            cur_mask       <= '0;
            cur_data       <= '0;
            for (i = 0; i < MAX_OUTSTANDING; i++) begin
                req_pre_denied[i] <= 1'b0;
                req_opcode[i]     <= '0;
                req_source[i]     <= '0;
                req_size[i]       <= '0;
                req_address[i]    <= '0;
                req_mask[i]       <= '0;
                req_data[i]       <= '0;
                resp_is_get[i]    <= 1'b0;
                resp_source[i]    <= '0;
                resp_size[i]      <= '0;
                resp_data[i]      <= '0;
                resp_denied[i]    <= 1'b0;
            end
        end else begin
            iss_state <= iss_next;

            // ---- Request push (TL A acceptance) ----
            if (a_fire) begin
                req_pre_denied[req_wr_ptr] <= a_pre_denied;
                req_opcode[req_wr_ptr]     <= a_opcode;
                req_source[req_wr_ptr]     <= a_source;
                req_size[req_wr_ptr]       <= a_size;
                req_address[req_wr_ptr]    <= a_address;
                req_mask[req_wr_ptr]       <= a_mask;
                req_data[req_wr_ptr]       <= a_data;
                req_wr_ptr <= (req_wr_ptr == PTR_LAST) ? '0 : req_wr_ptr + 1'b1;
            end

            // ---- Request pop (issuer captures head into cur_*) ----
            if (req_pop) begin
                cur_pre_denied <= req_pre_denied[req_rd_ptr];
                cur_opcode     <= req_opcode[req_rd_ptr];
                cur_source     <= req_source[req_rd_ptr];
                cur_size       <= req_size[req_rd_ptr];
                cur_address    <= req_address[req_rd_ptr];
                cur_mask       <= req_mask[req_rd_ptr];
                cur_data       <= req_data[req_rd_ptr];
                cur_denied     <= req_pre_denied[req_rd_ptr];
                cur_rdata      <= '0;
                req_rd_ptr     <= (req_rd_ptr == PTR_LAST) ? '0 : req_rd_ptr + 1'b1;
            end

            // ---- Latch AXI response (B / R) ----
            if (iss_state == I_B_WAIT && bvalid) begin
                cur_bresp  <= bresp;
                cur_denied <= cur_denied | (bresp != 2'b00);
            end
            if (iss_state == I_R_WAIT && rvalid) begin
                cur_rresp  <= rresp;
                cur_rdata  <= rdata;
                cur_denied <= cur_denied | (rresp != 2'b00);
            end

            // ---- Response push ----
            if (iss_state == I_PUSH_RESP) begin
                resp_is_get[resp_wr_ptr] <= cur_is_get;
                resp_source[resp_wr_ptr] <= cur_source;
                resp_size[resp_wr_ptr]   <= cur_size;
                resp_data[resp_wr_ptr]   <= cur_is_get ? cur_rdata : {DATA_W{1'b0}};
                resp_denied[resp_wr_ptr] <= cur_denied;
                resp_wr_ptr <= (resp_wr_ptr == PTR_LAST) ? '0 : resp_wr_ptr + 1'b1;
            end

            // ---- Response pop (TL D handshake) ----
            if (d_valid && d_ready) begin
                resp_rd_ptr <= (resp_rd_ptr == PTR_LAST) ? '0 : resp_rd_ptr + 1'b1;
            end

            // ---- Counters ----
            unique case ({a_fire, req_pop})
                2'b10: req_count <= req_count + 1'b1;
                2'b01: req_count <= req_count - 1'b1;
                2'b11: req_count <= req_count;       // both at once
                default: ;
            endcase

            unique case ({iss_state == I_PUSH_RESP, d_valid && d_ready})
                2'b10: resp_count <= resp_count + 1'b1;
                2'b01: resp_count <= resp_count - 1'b1;
                2'b11: resp_count <= resp_count;
                default: ;
            endcase

            unique case ({a_fire, d_valid && d_ready})
                2'b10: n_inflight <= n_inflight + 1'b1;
                2'b01: n_inflight <= n_inflight - 1'b1;
                2'b11: n_inflight <= n_inflight;
                default: ;
            endcase
        end
    end

    // ------------------------------------------------------------------
    // TL channel D outputs (driven directly from resp FIFO head)
    // ------------------------------------------------------------------
    wire                  d_head_is_get = resp_is_get[resp_rd_ptr];
    wire [TL_SRC_W-1:0]   d_head_source = resp_source[resp_rd_ptr];
    wire [TL_SZ_W-1:0]    d_head_size   = resp_size[resp_rd_ptr];
    wire [DATA_W-1:0]     d_head_data   = resp_data[resp_rd_ptr];
    wire                  d_head_denied = resp_denied[resp_rd_ptr];

    assign d_valid  = !resp_empty;
    assign d_opcode = d_head_is_get ? TL_OP_ACCESS_ACK_DATA : TL_OP_ACCESS_ACK;
    assign d_param  = 2'b00;
    assign d_size   = d_head_size;
    assign d_source = d_head_source;
    assign d_sink   = '0;
    assign d_denied = d_head_denied;
    assign d_data   = d_head_is_get ? d_head_data : '0;

    // ------------------------------------------------------------------
    // AXI master outputs (driven from cur_* while issuer is active)
    // ------------------------------------------------------------------
    assign awaddr  = cur_address;
    assign awprot  = 3'b000;
    assign awvalid = (iss_state == I_AW_W) || (iss_state == I_AW);

    assign wdata   = cur_data;
    assign wstrb   = cur_mask;
    assign wvalid  = (iss_state == I_AW_W) || (iss_state == I_W);

    assign bready  = (iss_state == I_B_WAIT);

    assign araddr  = cur_address;
    assign arprot  = 3'b000;
    assign arvalid = (iss_state == I_AR);

    assign rready  = (iss_state == I_R_WAIT);

endmodule
