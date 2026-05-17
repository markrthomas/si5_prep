// SVA assertion module — bound to axi4lite_slave via bind in tb_top.
// Checks AXI4-Lite handshake protocol and register response correctness.
module axi4lite_slave_sva #(
    parameter int ADDR_W = 32,
    parameter int DATA_W = 32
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
    // §2.7.2: FSM state inputs for state-machine properties
    input logic [1:0]          wr_state,  // WS_IDLE=0, WS_AW=1, WS_W=2, WS_RESP=3
    input logic                rd_state   // RS_IDLE=0, RS_DATA=1
);

    // ------------------------------------------------------------------
    // Convenience: active-high synchronous reset for assertions
    // ------------------------------------------------------------------
    logic rst;
    assign rst = !aresetn;

    // ------------------------------------------------------------------
    // Handshake stability: once xVALID is asserted it must not deassert
    // before the corresponding xREADY (AXI4-Lite spec §A3.2.1)
    // ------------------------------------------------------------------
    property p_awvalid_stable;
        @(posedge aclk) disable iff (rst)
        (awvalid && !awready) |=> awvalid;
    endproperty

    property p_wvalid_stable;
        @(posedge aclk) disable iff (rst)
        (wvalid && !wready) |=> wvalid;
    endproperty

    property p_arvalid_stable;
        @(posedge aclk) disable iff (rst)
        (arvalid && !arready) |=> arvalid;
    endproperty

    // ------------------------------------------------------------------
    // Data/address stability: payload must not change while valid is held
    // ------------------------------------------------------------------
    property p_awaddr_stable;
        @(posedge aclk) disable iff (rst)
        (awvalid && !awready) |=> ($stable(awaddr) && $stable(awprot));
    endproperty

    property p_wdata_stable;
        @(posedge aclk) disable iff (rst)
        (wvalid && !wready) |=> ($stable(wdata) && $stable(wstrb));
    endproperty

    property p_araddr_stable;
        @(posedge aclk) disable iff (rst)
        (arvalid && !arready) |=> ($stable(araddr) && $stable(arprot));
    endproperty

    // ------------------------------------------------------------------
    // FSM state encodings — match typedef enums in axi4lite_slave.sv
    // ------------------------------------------------------------------
    localparam logic [1:0] WS_IDLE = 2'b00;
    localparam logic [1:0] WS_AW   = 2'b01;
    localparam logic [1:0] WS_W    = 2'b10;
    localparam logic [1:0] WS_RESP = 2'b11;
    localparam logic       RS_IDLE = 1'b0;
    localparam logic       RS_DATA = 1'b1;

    // ------------------------------------------------------------------
    // Response must arrive within TIMEOUT cycles of the last handshake
    // ------------------------------------------------------------------
    localparam int TIMEOUT = 32;

    // Tight performance bound: response within PERF_BOUND cycles
    localparam int PERF_BOUND = 8;

    property p_b_response_arrives;
        @(posedge aclk) disable iff (rst)
        (wvalid && wready) |-> ##[1:TIMEOUT] bvalid;
    endproperty

    property p_r_response_arrives;
        @(posedge aclk) disable iff (rst)
        (arvalid && arready) |-> ##[1:TIMEOUT] rvalid;
    endproperty

    // ------------------------------------------------------------------
    // bvalid / rvalid must stay asserted until accepted (AXI4-Lite §A3.3)
    // ------------------------------------------------------------------
    property p_bvalid_stable;
        @(posedge aclk) disable iff (rst)
        (bvalid && !bready) |=> bvalid;
    endproperty

    property p_rvalid_stable;
        @(posedge aclk) disable iff (rst)
        (rvalid && !rready) |=> rvalid;
    endproperty

    property p_rdata_stable;
        @(posedge aclk) disable iff (rst)
        (rvalid && !rready) |=> $stable(rdata);
    endproperty

    // ------------------------------------------------------------------
    // §2.7.1 Liveness: xVALID must eventually be accepted (AXI4-Lite §A3.2)
    // ------------------------------------------------------------------
    property p_aw_must_be_accepted;
        @(posedge aclk) disable iff (rst)
        awvalid |-> ##[1:TIMEOUT] awready;
    endproperty

    property p_w_must_be_accepted;
        @(posedge aclk) disable iff (rst)
        wvalid |-> ##[1:TIMEOUT] wready;
    endproperty

    property p_ar_must_be_accepted;
        @(posedge aclk) disable iff (rst)
        arvalid |-> ##[1:TIMEOUT] arready;
    endproperty

    // ------------------------------------------------------------------
    // §2.7.2 FSM state-machine properties
    // ------------------------------------------------------------------

    // WS_AW state: awready must be deasserted (address already latched)
    property p_ws_aw_stable;
        @(posedge aclk) disable iff (rst)
        (wr_state == WS_AW) |-> !awready;
    endproperty

    // WS_W state: wready must be deasserted (data already latched)
    property p_ws_w_stable;
        @(posedge aclk) disable iff (rst)
        (wr_state == WS_W) |-> !wready;
    endproperty

    // bvalid is only driven in WS_RESP
    property p_bvalid_implies_resp_state;
        @(posedge aclk) disable iff (rst)
        bvalid |-> (wr_state == WS_RESP);
    endproperty

    // After B handshake, FSM returns to WS_IDLE next cycle
    property p_b_handshake_to_idle;
        @(posedge aclk) disable iff (rst)
        (bvalid && bready) |=> (wr_state == WS_IDLE);
    endproperty

    // rvalid is only driven in RS_DATA
    property p_rvalid_implies_data_state;
        @(posedge aclk) disable iff (rst)
        rvalid |-> (rd_state == RS_DATA);
    endproperty

    // After R handshake, read FSM returns to RS_IDLE next cycle
    property p_r_handshake_to_idle;
        @(posedge aclk) disable iff (rst)
        (rvalid && rready) |=> (rd_state == RS_IDLE);
    endproperty

    // ------------------------------------------------------------------
    // §2.7.3 Performance bounds: response within PERF_BOUND cycles
    // ------------------------------------------------------------------
    property p_write_perf_bound;
        @(posedge aclk) disable iff (rst)
        (awvalid && awready) |-> ##[0:PERF_BOUND] (bvalid && bready);
    endproperty

    property p_read_perf_bound;
        @(posedge aclk) disable iff (rst)
        (arvalid && arready) |-> ##[0:PERF_BOUND] (rvalid && rready);
    endproperty

    // ------------------------------------------------------------------
    // Sequence repetition operators: [*], [->], [=]  (T1 gap fill)
    // ------------------------------------------------------------------

    // [*1:TIMEOUT] consecutive repetition:
    // bvalid held for 1 to TIMEOUT consecutive cycles until bready fires.
    // ([*1:$] unbounded form is IEEE-valid but not supported by Verilator lint.)
    sequence s_bvalid_held_until_bready;
        bvalid [*1:TIMEOUT] ##0 (bvalid && bready);
    endsequence

    // [->1] goto (non-consecutive) repetition:
    // After AW handshake, the W handshake must occur exactly once.
    // [->1] matches the first occurrence of the pattern; it may skip
    // cycles where the condition is false (unlike [*] which requires
    // consecutive true cycles).
    sequence s_w_after_aw;
        (awvalid && awready) ##1 (wvalid && wready)[->1];
    endsequence

    // Properties that use the named sequences
    property p_bvalid_held;
        @(posedge aclk) disable iff (rst)
        bvalid |-> s_bvalid_held_until_bready;
    endproperty

    property p_w_follows_aw;
        @(posedge aclk) disable iff (rst)
        (awvalid && awready) |-> s_w_after_aw;
    endproperty

    // ------------------------------------------------------------------
    // Temporal sample functions: $rose, $fell, $past  (T1 gap fill)
    // ------------------------------------------------------------------

    // $rose: awaddr must not be X/Z on the very first cycle awvalid asserts.
    // ($stable already covers subsequent cycles; $rose targets the rising edge.)
    property p_awaddr_known_on_rise;
        @(posedge aclk) disable iff (rst)
        $rose(awvalid) |-> !$isunknown(awaddr);
    endproperty

    // $fell: after reset is applied (aresetn falls), response valids must be
    // de-asserted the following cycle.  No 'disable iff' — this is about reset.
    property p_reset_clears_outputs;
        @(posedge aclk)
        $fell(aresetn) |=> (!bvalid && !rvalid);
    endproperty

    // $past: when B handshake fires on a cycle where bvalid was already held
    // ($past(bvalid)=1), wr_state one cycle ago must have been WS_RESP.
    // Guards with $past(bvalid) to skip the edge case where bready was already
    // high on the first cycle bvalid asserted.
    property p_b_hs_from_resp_state;
        @(posedge aclk) disable iff (rst)
        (bvalid && bready && $past(bvalid)) |-> ($past(wr_state) == WS_RESP);
    endproperty

    // ------------------------------------------------------------------
    // SLVERR only on out-of-range addresses
    // ------------------------------------------------------------------
    property p_okay_on_valid_wr_addr;
        @(posedge aclk) disable iff (rst)
        (bvalid && bready && awaddr[ADDR_W-1:4] == '0) |-> (bresp == 2'b00);
    endproperty

    property p_okay_on_valid_rd_addr;
        @(posedge aclk) disable iff (rst)
        (rvalid && rready && araddr[ADDR_W-1:4] == '0) |-> (rresp == 2'b00);
    endproperty

    // ------------------------------------------------------------------
    // Assertion instances
    // ------------------------------------------------------------------
    AW_VALID_STABLE:   assert property (p_awvalid_stable)   else $error("[SVA] awvalid deasserted before awready");
    W_VALID_STABLE:    assert property (p_wvalid_stable)    else $error("[SVA] wvalid deasserted before wready");
    AR_VALID_STABLE:   assert property (p_arvalid_stable)   else $error("[SVA] arvalid deasserted before arready");
    AW_ADDR_STABLE:    assert property (p_awaddr_stable)    else $error("[SVA] awaddr/awprot changed while awvalid held");
    W_DATA_STABLE:     assert property (p_wdata_stable)     else $error("[SVA] wdata/wstrb changed while wvalid held");
    AR_ADDR_STABLE:    assert property (p_araddr_stable)    else $error("[SVA] araddr changed while arvalid held");
    B_RESP_ARRIVES:    assert property (p_b_response_arrives)  else $error("[SVA] bvalid not seen within timeout after write");
    R_RESP_ARRIVES:    assert property (p_r_response_arrives)  else $error("[SVA] rvalid not seen within timeout after read");
    B_VALID_STABLE:    assert property (p_bvalid_stable)    else $error("[SVA] bvalid deasserted before bready");
    R_VALID_STABLE:    assert property (p_rvalid_stable)    else $error("[SVA] rvalid deasserted before rready");
    R_DATA_STABLE:     assert property (p_rdata_stable)     else $error("[SVA] rdata changed while rvalid held");
    OKAY_ON_VALID_WR:  assert property (p_okay_on_valid_wr_addr) else $error("[SVA] SLVERR on in-range write address");
    OKAY_ON_VALID_RD:  assert property (p_okay_on_valid_rd_addr) else $error("[SVA] SLVERR on in-range read address");

    // §2.7.1 Liveness
    AW_MUST_ACCEPT:    assert property (p_aw_must_be_accepted)   else $error("[SVA] awvalid not accepted within timeout");
    W_MUST_ACCEPT:     assert property (p_w_must_be_accepted)    else $error("[SVA] wvalid not accepted within timeout");
    AR_MUST_ACCEPT:    assert property (p_ar_must_be_accepted)   else $error("[SVA] arvalid not accepted within timeout");

    // §2.7.2 FSM state-machine
    WS_AW_NO_AWREADY:  assert property (p_ws_aw_stable)              else $error("[SVA] awready asserted in WS_AW");
    WS_W_NO_WREADY:    assert property (p_ws_w_stable)               else $error("[SVA] wready asserted in WS_W");
    BVALID_IN_RESP:    assert property (p_bvalid_implies_resp_state)  else $error("[SVA] bvalid outside WS_RESP");
    B_HS_TO_IDLE:      assert property (p_b_handshake_to_idle)        else $error("[SVA] wr_state not WS_IDLE after B handshake");
    RVALID_IN_DATA:    assert property (p_rvalid_implies_data_state)  else $error("[SVA] rvalid outside RS_DATA");
    R_HS_TO_IDLE:      assert property (p_r_handshake_to_idle)        else $error("[SVA] rd_state not RS_IDLE after R handshake");

    // §2.7.3 Performance bounds
    WR_PERF_BOUND:     assert property (p_write_perf_bound)  else $error("[SVA] write response exceeded PERF_BOUND cycles");
    RD_PERF_BOUND:     assert property (p_read_perf_bound)   else $error("[SVA] read response exceeded PERF_BOUND cycles");

    // Sequence repetition + temporal function assertions
    BV_HELD:       assert property (p_bvalid_held)           else $error("[SVA] bvalid dropped before bready ([*] seq)");
    W_FOLLOWS_AW:  assert property (p_w_follows_aw)          else $error("[SVA] W handshake not seen after AW ([->] seq)");
    AW_KNOWN:      assert property (p_awaddr_known_on_rise)  else $error("[SVA] awaddr unknown on $rose(awvalid)");
    RST_CLR:       assert property (p_reset_clears_outputs)  else $error("[SVA] bvalid/rvalid not cleared after $fell(aresetn)");
    B_RESP_STATE:  assert property (p_b_hs_from_resp_state)  else $error("[SVA] $past(wr_state) != WS_RESP before B handshake");

    // ------------------------------------------------------------------
    // Cover points — ensures assertions are reachable
    // ------------------------------------------------------------------
    COV_AW_HANDSHAKE: cover property (@(posedge aclk) disable iff (rst) awvalid && awready);
    COV_W_HANDSHAKE:  cover property (@(posedge aclk) disable iff (rst) wvalid  && wready);
    COV_AR_HANDSHAKE: cover property (@(posedge aclk) disable iff (rst) arvalid && arready);
    COV_B_RESP:       cover property (@(posedge aclk) disable iff (rst) bvalid  && bready);
    COV_R_RESP:       cover property (@(posedge aclk) disable iff (rst) rvalid  && rready);
    COV_BSLVERR:      cover property (@(posedge aclk) disable iff (rst) bvalid && bready && bresp == 2'b10);
    COV_RSLVERR:      cover property (@(posedge aclk) disable iff (rst) rvalid && rready && rresp == 2'b10);

    // §2.7.2 FSM state covers
    COV_WS_AW:        cover property (@(posedge aclk) disable iff (rst) wr_state == WS_AW);
    COV_WS_W:         cover property (@(posedge aclk) disable iff (rst) wr_state == WS_W);
    COV_WS_RESP:      cover property (@(posedge aclk) disable iff (rst) wr_state == WS_RESP);
    COV_RS_DATA:      cover property (@(posedge aclk) disable iff (rst) rd_state == RS_DATA);

    // [=1] non-consecutive repetition cover:
    // Back-pressure scenario where bready was deasserted exactly once
    // during a B-channel transaction before the final handshake.
    // [=N] differs from [->N]: [->N] ends on the Nth match; [=N] requires
    // exactly N matches in the window but the sequence continues past them.
    // Guarded: Verilator lint does not support [=] or negation inside repetition.
`ifndef VERILATOR
    wire bready_low = ~bready;
    COV_BPRESSURE_1:  cover property (
        @(posedge aclk) disable iff (rst)
        bvalid ##1 bready_low[=1] ##0 (bvalid && bready));
`endif

endmodule
