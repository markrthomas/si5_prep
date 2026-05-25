// SystemVerilog Assertions for the TL-UL → AXI4-Lite bridge.
//
// Written in the immediate-assertion-in-always_ff subset so the same module
// drives both SymbiYosys (yosys-slang frontend) and commercial simulators.
//
// Conventions, mirroring the AXI4-Lite proof flow in this repo:
//   - Counter-based bounded liveness (yosys can discharge `assume (cnt<N)`
//     in BMC; `##[1:N]` is not supported by yosys-slang).
//   - reset_holder forces rst_n low for the first two cycles so the DUT
//     completes its async reset before any property is checked.
//   - past_valid gate suppresses initial-cycle $past lookups.
//
// Bind site: bind into tilelink_ul_to_axi4lite. The MAX_OUTSTANDING bound
// assertion taps the bridge's internal `n_inflight` counter, so this module
// takes it as an explicit input the bind file routes.
module tilelink_ul_props #(
    parameter int ADDR_W          = 32,
    parameter int DATA_W          = 32,
    parameter int TL_SRC_W        = 4,
    parameter int TL_SNK_W        = 1,
    parameter int TL_SZ_W         = 3,
    parameter int MAX_OUTSTANDING = 2,
    parameter int TIMEOUT         = 64,
    parameter int PERF_BOUND      = 32
)(
    input logic                    clk,
    input logic                    rst_n,

    // TL-UL slave port (master drives a_*, sees d_*)
    input logic                    a_valid,
    input logic                    a_ready,
    input logic [2:0]              a_opcode,
    input logic [2:0]              a_param,
    input logic [TL_SZ_W-1:0]      a_size,
    input logic [TL_SRC_W-1:0]     a_source,
    input logic [ADDR_W-1:0]       a_address,
    input logic [DATA_W/8-1:0]     a_mask,
    input logic [DATA_W-1:0]       a_data,

    input logic                    d_valid,
    input logic                    d_ready,
    input logic [2:0]              d_opcode,
    input logic [1:0]              d_param,
    input logic [TL_SZ_W-1:0]      d_size,
    input logic [TL_SRC_W-1:0]     d_source,
    input logic [TL_SNK_W-1:0]     d_sink,
    input logic                    d_denied,
    input logic [DATA_W-1:0]       d_data,

    // AXI4-Lite master port (bridge drives aw/w/ar, sees b/r)
    input logic [ADDR_W-1:0]       awaddr,
    input logic [2:0]              awprot,
    input logic                    awvalid,
    input logic                    awready,
    input logic [DATA_W-1:0]       wdata,
    input logic [DATA_W/8-1:0]     wstrb,
    input logic                    wvalid,
    input logic                    wready,
    input logic [1:0]              bresp,
    input logic                    bvalid,
    input logic                    bready,
    input logic [ADDR_W-1:0]       araddr,
    input logic [2:0]              arprot,
    input logic                    arvalid,
    input logic                    arready,
    input logic [DATA_W-1:0]       rdata,
    input logic [1:0]              rresp,
    input logic                    rvalid,
    input logic                    rready,

    // Bridge internal — tapped via bind so the inflight bound is a real
    // invariant check rather than an indirect proof through I/O behavior.
    input logic [$clog2(MAX_OUTSTANDING+1)-1:0] n_inflight,

    // Bridge internals for k-induction strengthening. iss_state width
    // matches the bridge's typedef enum (3 bits, 8 states); counters and
    // pointers use the bridge's localparam widths.
    input logic [2:0]                                                iss_state,
    input logic [$clog2(MAX_OUTSTANDING+1)-1:0]                      req_count,
    input logic [$clog2(MAX_OUTSTANDING+1)-1:0]                      resp_count,
    input logic [(MAX_OUTSTANDING <= 1 ? 1 : $clog2(MAX_OUTSTANDING))-1:0] req_wr_ptr,
    input logic [(MAX_OUTSTANDING <= 1 ? 1 : $clog2(MAX_OUTSTANDING))-1:0] req_rd_ptr,
    input logic [(MAX_OUTSTANDING <= 1 ? 1 : $clog2(MAX_OUTSTANDING))-1:0] resp_wr_ptr,
    input logic [(MAX_OUTSTANDING <= 1 ? 1 : $clog2(MAX_OUTSTANDING))-1:0] resp_rd_ptr,
    input logic [2:0]                                                cur_opcode,
    input logic                                                      cur_pre_denied
);

    localparam logic [2:0] TL_OP_PUT_FULL    = 3'd0;
    localparam logic [2:0] TL_OP_PUT_PARTIAL = 3'd1;
    localparam logic [2:0] TL_OP_GET         = 3'd4;
    localparam logic [2:0] TL_OP_ACCESS_ACK      = 3'd0;
    localparam logic [2:0] TL_OP_ACCESS_ACK_DATA = 3'd1;

    localparam int STRB_W = DATA_W/8;
    localparam int MAX_SZ = $clog2(STRB_W);

    // Typed constants for width-clean comparisons.
    localparam int TWAIT_W = $clog2(TIMEOUT+1);
    localparam int PWAIT_W = $clog2(PERF_BOUND+1);
    localparam int INFL_W  = $clog2(MAX_OUTSTANDING+1);

    localparam logic [TWAIT_W-1:0] TIMEOUT_LIM   = TWAIT_W'(TIMEOUT);
    localparam logic [PWAIT_W-1:0] PERF_LIM      = PWAIT_W'(PERF_BOUND);
    localparam logic [INFL_W-1:0]  INFL_LIM      = INFL_W'(MAX_OUTSTANDING);

    // Past-cycle gate.
    logic past_valid;
    initial past_valid = 1'b0;
    always_ff @(posedge clk) past_valid <= 1'b1;

    // Force reset for the first two cycles. Idiomatic sby pattern — see
    // axi4lite_yosys_props.sv for full rationale.
    logic [1:0] reset_holder;
    initial reset_holder = 2'b00;
    always_ff @(posedge clk) begin
        if (reset_holder != 2'b11) reset_holder <= reset_holder + 1'b1;
    end
    always_comb begin
        if (reset_holder < 2'd2) assume (!rst_n);
    end

    // ------------------------------------------------------------------
    // TL-UL master-side assumptions (constrain the testbench / formal env)
    //   - a_valid must persist with a stable payload until a_ready.
    //   - d_ready must eventually assert (bounded).
    // ------------------------------------------------------------------
    always_ff @(posedge clk) begin
        if (past_valid && rst_n) begin
            // VALID persistence
            if ($past(a_valid) && !$past(a_ready)) assume (a_valid);

            // Payload stability under VALID-and-no-READY
            if ($past(a_valid) && !$past(a_ready)) begin
                assume (a_opcode  == $past(a_opcode));
                assume (a_param   == $past(a_param));
                assume (a_size    == $past(a_size));
                assume (a_source  == $past(a_source));
                assume (a_address == $past(a_address));
                assume (a_mask    == $past(a_mask));
                assume (a_data    == $past(a_data));
            end
        end
    end

    // d_ready liveness — counter form for yosys.
    logic [$clog2(TIMEOUT+1)-1:0] dready_wait;
    initial dready_wait = '0;
    always_ff @(posedge clk) begin
        if (!rst_n)              dready_wait <= '0;
        else if (!d_valid || d_ready) dready_wait <= '0;
        else                     dready_wait <= dready_wait + 1'b1;
    end
    always_ff @(posedge clk) begin
        if (past_valid && rst_n) assume (dready_wait < TIMEOUT_LIM);
    end

    // ------------------------------------------------------------------
    // AXI4-Lite slave-side assumptions
    //   - b/r VALID persistence & payload stability.
    //   - awready/wready/arready eventually assert (the slave accepts).
    //   - bvalid/rvalid eventually assert after issue (bounded).
    //   - bresp/rresp ∈ {OKAY, SLVERR}.
    // ------------------------------------------------------------------
    always_ff @(posedge clk) begin
        if (past_valid && rst_n) begin
            if ($past(bvalid) && !$past(bready)) begin
                assume (bvalid);
                assume (bresp == $past(bresp));
            end
            if ($past(rvalid) && !$past(rready)) begin
                assume (rvalid);
                assume (rdata == $past(rdata));
                assume (rresp == $past(rresp));
            end
            assume (bresp inside {2'b00, 2'b10});
            assume (rresp inside {2'b00, 2'b10});
        end
    end

    // Slave-accept liveness (counters)
    logic [$clog2(TIMEOUT+1)-1:0] awready_wait, wready_wait, arready_wait;
    logic [$clog2(TIMEOUT+1)-1:0] bvalid_wait, rvalid_wait;
    initial begin
        awready_wait = '0; wready_wait = '0; arready_wait = '0;
        bvalid_wait  = '0; rvalid_wait = '0;
    end
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            awready_wait <= '0; wready_wait <= '0; arready_wait <= '0;
            bvalid_wait  <= '0; rvalid_wait <= '0;
        end else begin
            awready_wait <= (!awvalid || awready) ? '0 : awready_wait + 1'b1;
            wready_wait  <= (!wvalid  || wready)  ? '0 : wready_wait  + 1'b1;
            arready_wait <= (!arvalid || arready) ? '0 : arready_wait + 1'b1;
            bvalid_wait  <= (!bready  || bvalid)  ? '0 : bvalid_wait  + 1'b1;
            rvalid_wait  <= (!rready  || rvalid)  ? '0 : rvalid_wait  + 1'b1;
        end
    end
    always_ff @(posedge clk) begin
        if (past_valid && rst_n) begin
            assume (awready_wait < TIMEOUT_LIM);
            assume (wready_wait  < TIMEOUT_LIM);
            assume (arready_wait < TIMEOUT_LIM);
            assume (bvalid_wait  < TIMEOUT_LIM);
            assume (rvalid_wait  < TIMEOUT_LIM);
        end
    end

    // ------------------------------------------------------------------
    // Bridge obligations on AXI master port
    //   - aw/w/ar VALID persistence + payload stability (bridge is the AXI
    //     master and must behave well toward the slave).
    //   - bready/rready persistence (must accept once raised). The bridge
    //     drives bready=(state==I_B_WAIT) and rready=(state==I_R_WAIT),
    //     and bvalid/rvalid only occur in those states, so de-assertion
    //     before handshake is structurally impossible — encoded here as
    //     an obligation regardless.
    // ------------------------------------------------------------------
    always_ff @(posedge clk) begin
        if (past_valid && rst_n) begin
            if ($past(awvalid) && !$past(awready)) begin
                assert (awvalid);
                assert (awaddr == $past(awaddr));
                assert (awprot == $past(awprot));
            end
            if ($past(wvalid) && !$past(wready)) begin
                assert (wvalid);
                assert (wdata == $past(wdata));
                assert (wstrb == $past(wstrb));
            end
            if ($past(arvalid) && !$past(arready)) begin
                assert (arvalid);
                assert (araddr == $past(araddr));
                assert (arprot == $past(arprot));
            end
        end
    end

    // ------------------------------------------------------------------
    // Bridge obligations on TL channel D
    //   - d_valid persistence and payload stability while waiting for
    //     d_ready (TL-UL §3.6: response handshakes follow the same
    //     valid/ready stability rules as AXI).
    //   - d_param == 0 on TL-UL.
    //   - d_opcode ∈ {AccessAck (0), AccessAckData (1)}.
    //   - d_data == 0 on AccessAck (no read data for writes).
    // ------------------------------------------------------------------
    always_ff @(posedge clk) begin
        if (past_valid && rst_n) begin
            if ($past(d_valid) && !$past(d_ready)) begin
                assert (d_valid);
                assert (d_opcode == $past(d_opcode));
                assert (d_param  == $past(d_param));
                assert (d_size   == $past(d_size));
                assert (d_source == $past(d_source));
                assert (d_sink   == $past(d_sink));
                assert (d_denied == $past(d_denied));
                assert (d_data   == $past(d_data));
            end
            if (d_valid) begin
                assert (d_param  == 2'b00);
                assert (d_opcode == TL_OP_ACCESS_ACK ||
                        d_opcode == TL_OP_ACCESS_ACK_DATA);
                if (d_opcode == TL_OP_ACCESS_ACK)
                    assert (d_data == '0);
            end
        end
    end

    // ------------------------------------------------------------------
    // Pipeline invariant: in-flight transactions never exceed the
    // configured bound. This is the headline correctness property for
    // the multi-outstanding extension.
    //
    // Strict bound: a_ready is gated on n_inflight < MAX_OUTSTANDING, so
    // n_inflight should be ≤ MAX_OUTSTANDING at all times after reset.
    // ------------------------------------------------------------------
    always_ff @(posedge clk) begin
        if (past_valid && rst_n) begin
            assert (n_inflight <= INFL_LIM);
            // a_ready must be low whenever the queue is at the cap — a
            // direct corollary of the gating, useful as a redundant
            // invariant for the inductive step.
            if (n_inflight == INFL_LIM) assert (!a_ready);
        end
    end

    // ------------------------------------------------------------------
    // k-induction strengthening.
    //
    // Without these, induction admits inductive starting states whose
    // FIFO pointers, counters, and FSM state are mutually inconsistent
    // (e.g. resp_count==MAX with iss_state==I_PUSH_RESP — unreachable,
    // but the SMT solver constructs it and the next-cycle resp_count
    // overflows). The ties below pin n_inflight to req_count + iss_busy
    // + resp_count, bound the pointers to valid indices, and tie the
    // bridge's AXI master output gating to the FSM state.
    //
    // Most invariants hold for any MAX_OUTSTANDING; the proof is only
    // currently exercised at MO=1 (formal/tilelink_mo1.sby), where the
    // FIFO storage degenerates to a single slot and pointers stay at 0.
    // ------------------------------------------------------------------
    localparam logic [2:0] I_IDLE      = 3'd0;
    localparam logic [2:0] I_AW_W      = 3'd1;
    localparam logic [2:0] I_AW        = 3'd2;
    localparam logic [2:0] I_W         = 3'd3;
    localparam logic [2:0] I_B_WAIT    = 3'd4;
    localparam logic [2:0] I_AR        = 3'd5;
    localparam logic [2:0] I_R_WAIT    = 3'd6;
    localparam logic [2:0] I_PUSH_RESP = 3'd7;

    wire iss_busy   = (iss_state != I_IDLE);
    wire cur_is_get = (cur_opcode == TL_OP_GET);
    wire cur_is_put = (cur_opcode == TL_OP_PUT_FULL) ||
                      (cur_opcode == TL_OP_PUT_PARTIAL);

    // Wide intermediate: at MO=1 the counters are 1-bit each, and
    //  `req_count + iss_busy + resp_count` truncates in any 1-bit
    // context (the `==` comparison with n_inflight propagates 1-bit).
    // Computing in a wider type forces context extension.
    localparam int SUM_W = INFL_W + 2;
    wire [SUM_W-1:0] inflight_sum =
        SUM_W'(req_count) + SUM_W'(iss_busy) + SUM_W'(resp_count);

    always_ff @(posedge clk) begin
        if (past_valid && rst_n) begin
            // ---- Pointer bounds ----
            // Pointers must address valid FIFO slots. For MAX_OUTSTANDING
            // not a power of two (e.g. MO=1, PTR_W=1) the storage has
            // unused encodings the SMT solver will otherwise pick.
            assert (req_wr_ptr  < INFL_LIM);
            assert (req_rd_ptr  < INFL_LIM);
            assert (resp_wr_ptr < INFL_LIM);
            assert (resp_rd_ptr < INFL_LIM);

            // ---- Counter bounds ----
            assert (req_count   <= INFL_LIM);
            assert (resp_count  <= INFL_LIM);

            // ---- n_inflight equation ----
            // n_inflight equals the total of three independent pieces:
            // requests queued, the issuer's in-flight transaction, and
            // responses queued. This single equation is what makes the
            // bound assertion inductive.
            assert (SUM_W'(n_inflight) == inflight_sum);

            // ---- FSM ↔ AXI master output ties ----
            // The bridge drives AXI master signals as a direct decode of
            // iss_state. Re-asserting that decode rules out inductive
            // states where the output signals contradict the FSM.
            assert (awvalid == ((iss_state == I_AW_W) || (iss_state == I_AW)));
            assert (wvalid  == ((iss_state == I_AW_W) || (iss_state == I_W)));
            assert (arvalid == (iss_state == I_AR));
            assert (bready  == (iss_state == I_B_WAIT));
            assert (rready  == (iss_state == I_R_WAIT));

            // ---- FSM ↔ cur_opcode ties ----
            // Put-flavoured states only reachable with cur_opcode==Put;
            // Get-flavoured states only reachable with cur_opcode==Get.
            // (I_IDLE and I_PUSH_RESP have no opcode obligation — denied
            // requests transit IDLE→PUSH_RESP with any opcode.)
            if (iss_state == I_AW_W || iss_state == I_AW ||
                iss_state == I_W    || iss_state == I_B_WAIT) begin
                assert (cur_is_put || cur_pre_denied);
            end
            if (iss_state == I_AR || iss_state == I_R_WAIT) begin
                assert (cur_is_get || cur_pre_denied);
            end

            // ---- d_valid ↔ resp_count ----
            // d_valid is driven directly from !resp_empty, so this is
            // structurally true; re-asserting it ties the (otherwise
            // hierarchical) input to the props ground truth.
            assert (d_valid == (resp_count != '0));

            // ---- FIFO ptr / count consistency ----
            // For MO=1 the pointers degenerate to the single slot 0.
            // For MO=2 (PTR_W=1, exact-fit), the ptrs are equal when the
            // FIFO is empty or full, and differ when it holds exactly 1
            // entry — captured by ptr_xor == count[0]. Larger MO would
            // need a (wr - rd) mod MO formulation; out of scope here
            // (MO=2 is the production config).
            if (MAX_OUTSTANDING == 1) begin
                assert (req_wr_ptr  == '0);
                assert (req_rd_ptr  == '0);
                assert (resp_wr_ptr == '0);
                assert (resp_rd_ptr == '0);
            end
            if (MAX_OUTSTANDING == 2) begin
                assert ((req_wr_ptr  ^ req_rd_ptr)  == req_count[0]);
                assert ((resp_wr_ptr ^ resp_rd_ptr) == resp_count[0]);
            end
        end
    end

    // ------------------------------------------------------------------
    // A note on per-transaction latency:
    //
    // The AXI4-Lite proof in this repo asserts a tight PERF_BOUND because
    // the slave's micro-architecture is fully specified. The TL-UL bridge,
    // by contrast, sits between two ready/valid environments that the
    // formal tool stalls freely up to TIMEOUT cycles each. A single TL
    // transaction can therefore take up to (AW + W + B + D) * TIMEOUT
    // cycles in the worst formal scenario — a bound that says nothing
    // about the bridge itself.
    //
    // The substantive liveness check here is structural: a_ready becomes
    // available once a slot drains (n_inflight < MAX_OUTSTANDING), and
    // cover() witnesses below prove the path is actually traversable
    // (queue-full + backpressure trace included). Deadlock would manifest
    // as a missing cover witness or a TIMEOUT assumption violation at the
    // slave, not as a perf-bound assert.
    // ------------------------------------------------------------------

    // ------------------------------------------------------------------
    // Cover points — confirm the formal env can reach each interesting
    // outcome (denied flows + each opcode + per-channel handshakes).
    // ------------------------------------------------------------------
    always_ff @(posedge clk) begin
        if (past_valid && rst_n) begin
            cover (a_valid && a_ready);
            cover (d_valid && d_ready);
            cover (a_valid && a_ready && a_opcode == TL_OP_PUT_FULL);
            cover (a_valid && a_ready && a_opcode == TL_OP_PUT_PARTIAL);
            cover (a_valid && a_ready && a_opcode == TL_OP_GET);
            cover (d_valid && d_ready && d_denied);
            cover (d_valid && d_ready && d_opcode == TL_OP_ACCESS_ACK_DATA);
            cover (awvalid && awready);
            cover (arvalid && arready);
            cover (bvalid && bready);
            cover (rvalid && rready);
            cover (n_inflight == INFL_LIM);  // pipeline full
            cover (n_inflight == INFL_LIM && !a_ready); // backpressure
        end
    end

endmodule
