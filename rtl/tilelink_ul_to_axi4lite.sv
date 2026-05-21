`timescale 1ns/1ps

// TileLink Uncached Lightweight (TL-UL) slave port that bridges to an
// AXI4-Lite master port. Drives the existing axi4lite_slave in this repo
// so the same RTL can be exercised through either protocol.
//
// Scope:
//   - Single outstanding transaction (a_ready deasserts until D handshake).
//     Adequate for TL-UL and keeps the FSM and verification surface small;
//     the source field is therefore informational only (echoed on D).
//   - PutFullData (opcode 0), PutPartialData (opcode 1), Get (opcode 4).
//   - d_denied is driven from AXI bresp/rresp (any non-OKAY → denied).
//
// Not modeled (deliberate):
//   - Multiple outstanding requests / source-indexed response routing.
//   - TL-UH burst (a_size > log2(DATA_W/8)).
//   - TL-C channels B/C/E (probe / release / grant-ack).
//   - a_corrupt / d_corrupt (TL-UH+).
module tilelink_ul_to_axi4lite #(
    parameter int ADDR_W   = 32,
    parameter int DATA_W   = 32,
    parameter int TL_SRC_W = 4,
    parameter int TL_SNK_W = 1,
    parameter int TL_SZ_W  = 3
)(
    input  logic                    clk,
    input  logic                    rst_n,

    // ---- TileLink TL-UL slave port (master drives a_*, sees d_*) ----
    input  logic                    a_valid,
    output logic                    a_ready,
    input  logic [2:0]              a_opcode,
    input  logic [2:0]              a_param,    // unused (must be 0 on TL-UL)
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

    typedef enum logic [2:0] {
        S_IDLE,     // accept channel A
        S_AW,       // AXI AW handshake pending
        S_W,        // AXI W handshake pending
        S_AW_W,     // both AW and W pending (issued together)
        S_B_WAIT,   // waiting for AXI B response
        S_AR,       // AXI AR handshake pending
        S_R_WAIT,   // waiting for AXI R response
        S_D_RESP    // driving D back to TL master
    } state_e;

    state_e                  state, next_state;

    // Latched request fields (captured at A handshake)
    logic [2:0]              q_opcode;
    logic [TL_SRC_W-1:0]     q_source;
    logic [TL_SZ_W-1:0]      q_size;
    logic [ADDR_W-1:0]       q_address;
    logic [DATA_W/8-1:0]     q_mask;
    logic [DATA_W-1:0]       q_data;

    // Latched response fields (captured at AXI B/R handshake)
    logic                    q_denied;
    logic [DATA_W-1:0]       q_rdata;

    wire is_get = (q_opcode == TL_OP_GET);

    // ---- Next-state ----
    always_comb begin
        next_state = state;
        case (state)
            S_IDLE: if (a_valid) begin
                // Decode at acceptance.
                unique case (a_opcode)
                    TL_OP_PUT_FULL,
                    TL_OP_PUT_PARTIAL: next_state = S_AW_W;
                    TL_OP_GET:         next_state = S_AR;
                    default:           next_state = S_D_RESP; // unsupported → denied
                endcase
            end
            S_AW_W: begin
                if      (awready && wready) next_state = S_B_WAIT;
                else if (awready)           next_state = S_W;
                else if (wready)            next_state = S_AW;
            end
            S_AW: if (awready)             next_state = S_B_WAIT;
            S_W:  if (wready)              next_state = S_B_WAIT;
            S_B_WAIT: if (bvalid)          next_state = S_D_RESP;
            S_AR: if (arready)             next_state = S_R_WAIT;
            S_R_WAIT: if (rvalid)          next_state = S_D_RESP;
            S_D_RESP: if (d_ready)         next_state = S_IDLE;
            default: next_state = S_IDLE;
        endcase
    end

    // ---- Sequential: state + latches ----
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state     <= S_IDLE;
            q_opcode  <= '0;
            q_source  <= '0;
            q_size    <= '0;
            q_address <= '0;
            q_mask    <= '0;
            q_data    <= '0;
            q_denied  <= 1'b0;
            q_rdata   <= '0;
        end else begin
            state <= next_state;

            if (state == S_IDLE && a_valid) begin
                q_opcode  <= a_opcode;
                q_source  <= a_source;
                q_size    <= a_size;
                q_address <= a_address;
                q_mask    <= a_mask;
                q_data    <= a_data;
                // Pre-flag denial for unsupported opcodes.
                q_denied  <= !(a_opcode == TL_OP_PUT_FULL ||
                               a_opcode == TL_OP_PUT_PARTIAL ||
                               a_opcode == TL_OP_GET);
                q_rdata   <= '0;
            end

            if (state == S_B_WAIT && bvalid) begin
                q_denied <= (bresp != 2'b00);
            end
            if (state == S_R_WAIT && rvalid) begin
                q_denied <= (rresp != 2'b00);
                q_rdata  <= rdata;
            end
        end
    end

    // ---- TL channel outputs ----
    // a_ready: accept exactly one request at a time.
    assign a_ready = (state == S_IDLE);

    // d_valid: respond once per accepted request.
    assign d_valid  = (state == S_D_RESP);
    assign d_opcode = is_get ? TL_OP_ACCESS_ACK_DATA : TL_OP_ACCESS_ACK;
    assign d_param  = 2'b00;
    assign d_size   = q_size;
    assign d_source = q_source;
    assign d_sink   = '0;
    assign d_denied = q_denied;
    // d_data is only meaningful on AccessAckData; drive 0 on AccessAck.
    assign d_data   = is_get ? q_rdata : '0;

    // ---- AXI master outputs ----
    assign awaddr  = q_address;
    assign awprot  = 3'b000;
    assign awvalid = (state == S_AW_W) || (state == S_AW);

    assign wdata   = q_data;
    assign wstrb   = q_mask;
    assign wvalid  = (state == S_AW_W) || (state == S_W);

    assign bready  = (state == S_B_WAIT);

    assign araddr  = q_address;
    assign arprot  = 3'b000;
    assign arvalid = (state == S_AR);

    assign rready  = (state == S_R_WAIT);

endmodule
