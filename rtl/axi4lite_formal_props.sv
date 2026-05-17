// Standalone formal property module for axi4lite_slave.
// Designed for use with JasperGold or VC Formal (no UVM/clocking-block deps).
// Instantiate in the formal harness and bind/connect to the DUT ports.
module axi4lite_formal_props #(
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
    input logic [1:0]          wr_state,
    input logic                rd_state
);

    logic rst;
    assign rst = !aresetn;

    // FSM state encodings
    localparam logic [1:0] WS_IDLE = 2'b00;
    localparam logic [1:0] WS_AW   = 2'b01;
    localparam logic [1:0] WS_W    = 2'b10;
    localparam logic [1:0] WS_RESP = 2'b11;
    localparam logic       RS_IDLE = 1'b0;
    localparam logic       RS_DATA = 1'b1;

    localparam int TIMEOUT    = 32;
    localparam int PERF_BOUND = 8;

    // ------------------------------------------------------------------
    // Assumptions: constrain the environment (what the master can do)
    // ------------------------------------------------------------------

    // Master must not deassert xVALID before xREADY
    property a_awvalid_stable;
        @(posedge aclk) disable iff (rst)
        (awvalid && !awready) |=> awvalid;
    endproperty

    property a_wvalid_stable;
        @(posedge aclk) disable iff (rst)
        (wvalid && !wready) |=> wvalid;
    endproperty

    property a_arvalid_stable;
        @(posedge aclk) disable iff (rst)
        (arvalid && !arready) |=> arvalid;
    endproperty

    // Payload must be stable while valid is held
    property a_awaddr_stable;
        @(posedge aclk) disable iff (rst)
        (awvalid && !awready) |=> ($stable(awaddr) && $stable(awprot));
    endproperty

    property a_wdata_stable;
        @(posedge aclk) disable iff (rst)
        (wvalid && !wready) |=> ($stable(wdata) && $stable(wstrb));
    endproperty

    property a_araddr_stable;
        @(posedge aclk) disable iff (rst)
        (arvalid && !arready) |=> ($stable(araddr) && $stable(arprot));
    endproperty

    // bready must eventually be asserted (master must accept response)
    property a_bready_eventually;
        @(posedge aclk) disable iff (rst)
        bvalid |-> ##[1:TIMEOUT] bready;
    endproperty

    property a_rready_eventually;
        @(posedge aclk) disable iff (rst)
        rvalid |-> ##[1:TIMEOUT] rready;
    endproperty

    AXI_A_AWVALID_STABLE: assume property (a_awvalid_stable);
    AXI_A_WVALID_STABLE:  assume property (a_wvalid_stable);
    AXI_A_ARVALID_STABLE: assume property (a_arvalid_stable);
    AXI_A_AWADDR_STABLE:  assume property (a_awaddr_stable);
    AXI_A_WDATA_STABLE:   assume property (a_wdata_stable);
    AXI_A_ARADDR_STABLE:  assume property (a_araddr_stable);
    AXI_A_BREADY_LIVE:    assume property (a_bready_eventually);
    AXI_A_RREADY_LIVE:    assume property (a_rready_eventually);

    // ------------------------------------------------------------------
    // Assertions: DUT obligations
    // ------------------------------------------------------------------

    // bvalid/rvalid must not deassert before the handshake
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

    // Write response must arrive within TIMEOUT cycles
    property p_b_response_arrives;
        @(posedge aclk) disable iff (rst)
        (wvalid && wready) |-> ##[1:TIMEOUT] bvalid;
    endproperty

    // Read response must arrive within TIMEOUT cycles
    property p_r_response_arrives;
        @(posedge aclk) disable iff (rst)
        (arvalid && arready) |-> ##[1:TIMEOUT] rvalid;
    endproperty

    // In-range addresses must return OKAY
    property p_okay_on_valid_wr_addr;
        @(posedge aclk) disable iff (rst)
        (bvalid && bready && awaddr[ADDR_W-1:4] == '0) |-> (bresp == 2'b00);
    endproperty

    property p_okay_on_valid_rd_addr;
        @(posedge aclk) disable iff (rst)
        (rvalid && rready && araddr[ADDR_W-1:4] == '0) |-> (rresp == 2'b00);
    endproperty

    // FSM: bvalid only asserted in WS_RESP
    property p_bvalid_implies_resp_state;
        @(posedge aclk) disable iff (rst)
        bvalid |-> (wr_state == WS_RESP);
    endproperty

    // FSM: after B handshake → WS_IDLE next cycle
    property p_b_handshake_to_idle;
        @(posedge aclk) disable iff (rst)
        (bvalid && bready) |=> (wr_state == WS_IDLE);
    endproperty

    // FSM: rvalid only asserted in RS_DATA
    property p_rvalid_implies_data_state;
        @(posedge aclk) disable iff (rst)
        rvalid |-> (rd_state == RS_DATA);
    endproperty

    // FSM: after R handshake → RS_IDLE next cycle
    property p_r_handshake_to_idle;
        @(posedge aclk) disable iff (rst)
        (rvalid && rready) |=> (rd_state == RS_IDLE);
    endproperty

    // FSM: WS_AW → awready deasserted
    property p_ws_aw_stable;
        @(posedge aclk) disable iff (rst)
        (wr_state == WS_AW) |-> !awready;
    endproperty

    // FSM: WS_W → wready deasserted
    property p_ws_w_stable;
        @(posedge aclk) disable iff (rst)
        (wr_state == WS_W) |-> !wready;
    endproperty

    // Performance bound
    property p_write_perf_bound;
        @(posedge aclk) disable iff (rst)
        (awvalid && awready) |-> ##[0:PERF_BOUND] (bvalid && bready);
    endproperty

    property p_read_perf_bound;
        @(posedge aclk) disable iff (rst)
        (arvalid && arready) |-> ##[0:PERF_BOUND] (rvalid && rready);
    endproperty

    F_BVALID_STABLE:   assert property (p_bvalid_stable)            else $error("[FORMAL] bvalid deasserted before bready");
    F_RVALID_STABLE:   assert property (p_rvalid_stable)            else $error("[FORMAL] rvalid deasserted before rready");
    F_RDATA_STABLE:    assert property (p_rdata_stable)             else $error("[FORMAL] rdata changed while rvalid held");
    F_B_RESP_ARRIVE:   assert property (p_b_response_arrives)       else $error("[FORMAL] bvalid not seen within timeout");
    F_R_RESP_ARRIVE:   assert property (p_r_response_arrives)       else $error("[FORMAL] rvalid not seen within timeout");
    F_WR_OKAY:         assert property (p_okay_on_valid_wr_addr)    else $error("[FORMAL] SLVERR on in-range write address");
    F_RD_OKAY:         assert property (p_okay_on_valid_rd_addr)    else $error("[FORMAL] SLVERR on in-range read address");
    F_BVALID_IN_RESP:  assert property (p_bvalid_implies_resp_state) else $error("[FORMAL] bvalid outside WS_RESP");
    F_B_HS_TO_IDLE:    assert property (p_b_handshake_to_idle)      else $error("[FORMAL] wr_state not WS_IDLE after B handshake");
    F_RVALID_IN_DATA:  assert property (p_rvalid_implies_data_state) else $error("[FORMAL] rvalid outside RS_DATA");
    F_R_HS_TO_IDLE:    assert property (p_r_handshake_to_idle)      else $error("[FORMAL] rd_state not RS_IDLE after R handshake");
    F_WS_AW_NO_AWRDY:  assert property (p_ws_aw_stable)             else $error("[FORMAL] awready in WS_AW");
    F_WS_W_NO_WRDY:    assert property (p_ws_w_stable)              else $error("[FORMAL] wready in WS_W");
    F_WR_PERF:         assert property (p_write_perf_bound)         else $error("[FORMAL] write response exceeded PERF_BOUND");
    F_RD_PERF:         assert property (p_read_perf_bound)          else $error("[FORMAL] read response exceeded PERF_BOUND");

    // ------------------------------------------------------------------
    // Cover points
    // ------------------------------------------------------------------
    F_COV_AW_HS:   cover property (@(posedge aclk) disable iff (rst) awvalid && awready);
    F_COV_W_HS:    cover property (@(posedge aclk) disable iff (rst) wvalid  && wready);
    F_COV_AR_HS:   cover property (@(posedge aclk) disable iff (rst) arvalid && arready);
    F_COV_B_HS:    cover property (@(posedge aclk) disable iff (rst) bvalid  && bready);
    F_COV_R_HS:    cover property (@(posedge aclk) disable iff (rst) rvalid  && rready);
    F_COV_WS_AW:   cover property (@(posedge aclk) disable iff (rst) wr_state == WS_AW);
    F_COV_WS_W:    cover property (@(posedge aclk) disable iff (rst) wr_state == WS_W);
    F_COV_SLVERR:  cover property (@(posedge aclk) disable iff (rst) bvalid && bready && bresp == 2'b10);
    F_COV_RSLVERR: cover property (@(posedge aclk) disable iff (rst) rvalid && rready && rresp == 2'b10);

endmodule
