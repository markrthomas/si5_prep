// SymbiYosys-flavored formal properties for axi4lite_slave.
//
// Why a second properties module?
//   axi4lite_formal_props.sv uses full concurrent SVA (`property`/`assert
//   property`/`|=>`/`##[m:n]`) and targets commercial formal tools
//   (JasperGold, VC Formal). The open-source yosys-slang frontend used by
//   SymbiYosys only supports a subset of SVA — primarily immediate
//   assertions inside clocked `always` blocks. This module expresses the
//   same intent in that subset, plus explicit counters for bounded
//   liveness so the proofs run cleanly under yosys's smtbmc / k-induction.
//
// Bound into axi4lite_slave via formal/axi4lite_bind_yosys.sv. The DUT
// itself is unchanged.
module axi4lite_yosys_props #(
    parameter int ADDR_W     = 32,
    parameter int DATA_W     = 32,
    parameter int TIMEOUT    = 32,
    parameter int PERF_BOUND = 8
)(
    input logic                aclk,
    input logic                aresetn,
    input logic [ADDR_W-1:0]   awaddr,
    input logic [2:0]          awprot,
    input logic                awvalid,
    input logic                awready,
    input logic [DATA_W-1:0]   wdata,
    input logic [DATA_W/8-1:0] wstrb,
    input logic                wvalid,
    input logic                wready,
    input logic [1:0]          bresp,
    input logic                bvalid,
    input logic                bready,
    input logic [ADDR_W-1:0]   araddr,
    input logic [2:0]          arprot,
    input logic                arvalid,
    input logic                arready,
    input logic [DATA_W-1:0]   rdata,
    input logic [1:0]          rresp,
    input logic                rvalid,
    input logic                rready,
    input logic [1:0]          wr_state,
    input logic                rd_state,
    // DUT-internal latch (bound from axi4lite_slave.wr_addr_lat). Required
    // for k-induction: the WS_AW→WS_RESP transition computes bresp from
    // this signal, and the strengthening invariants below tie it to the
    // ghost q_wr_addr.
    input logic [ADDR_W-1:0]   wr_addr_lat
);

    // FSM state encodings (must match axi4lite_slave.sv)
    localparam logic [1:0] WS_IDLE = 2'b00;
    localparam logic [1:0] WS_AW   = 2'b01;
    localparam logic [1:0] WS_W    = 2'b10;
    localparam logic [1:0] WS_RESP = 2'b11;
    localparam logic       RS_DATA = 1'b1;

    // Track that at least one full reset cycle has occurred.
    // Properties only check after this — without it the very first cycle
    // (when the design starts in an arbitrary state in BMC) trivially
    // falsifies stability properties.
    logic past_valid;
    initial past_valid = 1'b0;
    always_ff @(posedge aclk) past_valid <= 1'b1;

    // Force aresetn low for the first two cycles so the DUT's reset
    // initializes all state. A combinational assume gated by a counter is
    // the idiomatic sby pattern — `initial assume(...)` in a bound module
    // is not honored by yosys-slang's flow.
    logic [1:0] reset_holder;
    initial reset_holder = 2'b00;
    always_ff @(posedge aclk) begin
        if (reset_holder != 2'b11) reset_holder <= reset_holder + 1'b1;
    end
    always_comb begin
        if (reset_holder < 2'd2) assume (!aresetn);
    end

    // ------------------------------------------------------------------
    // Master-side assumptions (constrain the environment).
    // The formal tool would otherwise drive these arbitrarily.
    // ------------------------------------------------------------------
    always_ff @(posedge aclk) begin
        if (past_valid && aresetn) begin
            // VALID must stay high until READY is seen.
            if ($past(awvalid) && !$past(awready)) assume (awvalid);
            if ($past(wvalid)  && !$past(wready))  assume (wvalid);
            if ($past(arvalid) && !$past(arready)) assume (arvalid);

            // Payload must be stable while VALID is held without READY.
            // ($stable(x) is unsupported by yosys-slang; use $past compare.)
            if ($past(awvalid) && !$past(awready)) begin
                assume (awaddr == $past(awaddr));
                assume (awprot == $past(awprot));
            end
            if ($past(wvalid) && !$past(wready)) begin
                assume (wdata == $past(wdata));
                assume (wstrb == $past(wstrb));
            end
            if ($past(arvalid) && !$past(arready)) begin
                assume (araddr == $past(araddr));
                assume (arprot == $past(arprot));
            end
        end
    end

    // Master-liveness: BREADY/RREADY must eventually assert.
    // Counter-based form so smtbmc can discharge it without ranged delays.
    // Sync reset (rather than the DUT's async reset) to keep BMC semantics
    // simple — yosys evaluates the clocked block discretely per cycle.
    logic [$clog2(TIMEOUT+1)-1:0] bready_wait;
    logic [$clog2(TIMEOUT+1)-1:0] rready_wait;
    initial begin
        bready_wait = '0;
        rready_wait = '0;
    end
    always_ff @(posedge aclk) begin
        if (!aresetn) begin
            bready_wait <= '0;
            rready_wait <= '0;
        end else begin
            if (!bvalid || bready) bready_wait <= '0;
            else                   bready_wait <= bready_wait + 1'b1;
            if (!rvalid || rready) rready_wait <= '0;
            else                   rready_wait <= rready_wait + 1'b1;
        end
    end
    always_ff @(posedge aclk) begin
        if (past_valid && aresetn) begin
            assume (bready_wait < TIMEOUT);
            assume (rready_wait < TIMEOUT);
        end
    end

    // Latched address of the in-flight write / read. The master may change
    // awaddr after the AW handshake, so checking bresp against awaddr at
    // the B handshake is a property bug; we must compare against the
    // address that was latched when AW fired.
    logic [ADDR_W-1:0] q_wr_addr;
    logic              q_wr_addr_v;
    logic [ADDR_W-1:0] q_rd_addr;
    logic              q_rd_addr_v;
    initial begin
        q_wr_addr_v = 1'b0;
        q_rd_addr_v = 1'b0;
    end
    always_ff @(posedge aclk) begin
        if (!aresetn) begin
            q_wr_addr_v <= 1'b0;
            q_rd_addr_v <= 1'b0;
        end else begin
            if (awvalid && awready) begin
                q_wr_addr   <= awaddr;
                q_wr_addr_v <= 1'b1;
            end else if (bvalid && bready) begin
                q_wr_addr_v <= 1'b0;
            end
            if (arvalid && arready) begin
                q_rd_addr   <= araddr;
                q_rd_addr_v <= 1'b1;
            end else if (rvalid && rready) begin
                q_rd_addr_v <= 1'b0;
            end
        end
    end

    // ------------------------------------------------------------------
    // DUT-side safety assertions.
    // ------------------------------------------------------------------
    always_ff @(posedge aclk) begin
        if (past_valid && aresetn) begin
            // bvalid/rvalid stability: must not deassert before handshake.
            if ($past(bvalid) && !$past(bready)) assert (bvalid);
            if ($past(rvalid) && !$past(rready)) assert (rvalid);
            // rdata stability while rvalid held without rready.
            if ($past(rvalid) && !$past(rready)) assert (rdata == $past(rdata));

            // In-range addresses must return OKAY (user-visible spec).
            // These are subsumed by the strengthening invariants below but
            // kept here to document the actual specification.
            if (bvalid && bready && q_wr_addr_v && q_wr_addr[ADDR_W-1:4] == '0)
                assert (bresp == 2'b00);
            if (rvalid && rready && q_rd_addr_v && q_rd_addr[ADDR_W-1:4] == '0)
                assert (rresp == 2'b00);

            // ------------------------------------------------------------
            // k-induction strengthening — per-FSM-state invariants.
            //
            // Induction admits arbitrary inductive starting states; without
            // explicit FSM-tied invariants the SMT solver constructs
            // unreachable combinations (e.g. RS_DATA with arready=1, or
            // WS_RESP with bresp=SLVERR while q_wr_addr is in-range). The
            // case blocks below enumerate the reachable shape of each FSM
            // state so each output and ghost has exactly one consistent
            // value per state.
            //
            // For WS_AW the ghost q_wr_addr is tied to the DUT-internal
            // wr_addr_lat: bresp is computed from wr_addr_lat on the
            // WS_AW→WS_RESP transition, so without this tie induction
            // could pick q_wr_addr inconsistent with the bresp that follows.
            // ------------------------------------------------------------
            case (wr_state)
                WS_IDLE: begin
                    assert ( awready);
                    assert ( wready);
                    assert (!bvalid);
                    assert (!q_wr_addr_v);
                end
                WS_AW: begin
                    assert (!awready);
                    assert ( wready);
                    assert (!bvalid);
                    assert ( q_wr_addr_v);
                    assert ( q_wr_addr == wr_addr_lat);
                end
                WS_W: begin
                    assert ( awready);
                    assert (!wready);
                    assert (!bvalid);
                    assert (!q_wr_addr_v);
                end
                WS_RESP: begin
                    assert (!awready);
                    assert (!wready);
                    assert ( bvalid);
                    assert ( q_wr_addr_v);
                    if (q_wr_addr[ADDR_W-1:4] == '0) assert (bresp == 2'b00);
                    else                              assert (bresp == 2'b10);
                end
                default: assert (1'b0);  // unreachable encoding
            endcase

            if (rd_state == 1'b0) begin  // RS_IDLE
                assert ( arready);
                assert (!rvalid);
                assert (!q_rd_addr_v);
            end else begin               // RS_DATA
                assert (!arready);
                assert ( rvalid);
                assert ( q_rd_addr_v);
                if (q_rd_addr[ADDR_W-1:4] == '0) assert (rresp == 2'b00);
                else                              assert (rresp == 2'b10);
            end

            // FSM invariants: bvalid only inside WS_RESP, rvalid only inside RS_DATA.
            if (bvalid) assert (wr_state == WS_RESP);
            if (rvalid) assert (rd_state == RS_DATA);

            // FSM stall: WS_AW deasserts awready; WS_W deasserts wready.
            if (wr_state == WS_AW) assert (!awready);
            if (wr_state == WS_W)  assert (!wready);

            // After B handshake, FSM must return to IDLE next cycle.
            if ($past(bvalid) && $past(bready) && $past(aresetn))
                assert (wr_state == WS_IDLE);
        end
    end

    // ------------------------------------------------------------------
    // DUT-side performance bound (counter form).
    // Measures DUT-internal latency only: AR handshake → rvalid first
    // asserted, and (AW && W handshake-pair complete) → bvalid first
    // asserted. The B/R handshake completion is master-controlled (the
    // master may stall bready/rready) and so is not part of the bound.
    // ------------------------------------------------------------------
    logic [$clog2(PERF_BOUND+1)-1:0] wr_perf_cnt;
    logic                            wr_perf_active;
    logic [$clog2(PERF_BOUND+1)-1:0] rd_perf_cnt;
    logic                            rd_perf_active;
    initial begin
        wr_perf_cnt    = '0;
        wr_perf_active = 1'b0;
        rd_perf_cnt    = '0;
        rd_perf_active = 1'b0;
    end
    // The write transaction needs both AW and W handshakes before the DUT
    // can produce bvalid. Track whether each has been seen and start the
    // perf window when the SECOND one fires.
    logic aw_seen, w_seen;
    initial begin
        aw_seen = 1'b0;
        w_seen  = 1'b0;
    end
    always_ff @(posedge aclk) begin
        if (!aresetn) begin
            aw_seen <= 1'b0;
            w_seen  <= 1'b0;
        end else begin
            if (bvalid) begin
                aw_seen <= 1'b0;
                w_seen  <= 1'b0;
            end else begin
                if (awvalid && awready) aw_seen <= 1'b1;
                if (wvalid  && wready)  w_seen  <= 1'b1;
            end
        end
    end
    wire wr_perf_start = (awvalid && awready && (w_seen  || (wvalid && wready)))
                      || (wvalid  && wready  && (aw_seen || (awvalid && awready)));

    always_ff @(posedge aclk) begin
        if (!aresetn) begin
            wr_perf_cnt    <= '0;
            wr_perf_active <= 1'b0;
            rd_perf_cnt    <= '0;
            rd_perf_active <= 1'b0;
        end else begin
            if (bvalid) begin
                wr_perf_active <= 1'b0;
                wr_perf_cnt    <= '0;
            end else if (wr_perf_start) begin
                wr_perf_active <= 1'b1;
                wr_perf_cnt    <= '0;
            end else if (wr_perf_active) begin
                wr_perf_cnt <= wr_perf_cnt + 1'b1;
            end

            if (rvalid) begin
                rd_perf_active <= 1'b0;
                rd_perf_cnt    <= '0;
            end else if (arvalid && arready) begin
                rd_perf_active <= 1'b1;
                rd_perf_cnt    <= '0;
            end else if (rd_perf_active) begin
                rd_perf_cnt <= rd_perf_cnt + 1'b1;
            end
        end
    end
    always_ff @(posedge aclk) begin
        if (past_valid && aresetn) begin
            if (wr_perf_active) assert (wr_perf_cnt < PERF_BOUND);
            if (rd_perf_active) assert (rd_perf_cnt < PERF_BOUND);

            // ------------------------------------------------------------
            // k-induction strengthening — perf-counter and handshake-seen
            // invariants. Without these, induction admits states like
            // (wr_perf_active=1, wr_perf_cnt=PERF_BOUND-1, wr_state=WS_IDLE)
            // that have no reachable preimage. The ties below pin
            // wr_perf_active to the single cycle when WS_RESP is first
            // entered (bvalid is registered high; the next cycle the
            // bvalid-branch clears wr_perf_active), and aw_seen/w_seen to
            // their FSM-implied values so wr_perf_start can only fire on
            // transitions that the FSM actually makes to WS_RESP.
            // ------------------------------------------------------------
            case (wr_state)
                WS_IDLE: begin assert (!aw_seen); assert (!w_seen); end
                WS_AW:   begin assert ( aw_seen); assert (!w_seen); end
                WS_W:    begin assert (!aw_seen); assert ( w_seen); end
                WS_RESP: begin assert (aw_seen == w_seen); end
                default: ;
            endcase

            if (wr_perf_active) begin
                assert (wr_state == WS_RESP);
                assert (bvalid);
                assert (wr_perf_cnt == '0);
            end
            if (rd_perf_active) begin
                assert (rd_state == RS_DATA);
                assert (rvalid);
                assert (rd_perf_cnt == '0);
            end
        end
    end

    // ------------------------------------------------------------------
    // Reachability cover points.
    // ------------------------------------------------------------------
    always_ff @(posedge aclk) begin
        if (past_valid && aresetn) begin
            cover (awvalid && awready);
            cover (wvalid  && wready);
            cover (arvalid && arready);
            cover (bvalid  && bready);
            cover (rvalid  && rready);
            cover (wr_state == WS_AW);
            cover (wr_state == WS_W);
            cover (bvalid && bready && bresp == 2'b10);    // write SLVERR
            cover (rvalid && rready && rresp == 2'b10);    // read SLVERR
        end
    end

endmodule
