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
    input logic                rready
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
    // Response must arrive within TIMEOUT cycles of the last handshake
    // ------------------------------------------------------------------
    localparam int TIMEOUT = 32;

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

    // ------------------------------------------------------------------
    // Cover points — ensures assertions are reachable
    // ------------------------------------------------------------------
    COV_AW_HANDSHAKE: cover property (@(posedge aclk) disable iff (rst) awvalid && awready);
    COV_W_HANDSHAKE:  cover property (@(posedge aclk) disable iff (rst) wvalid  && wready);
    COV_AR_HANDSHAKE: cover property (@(posedge aclk) disable iff (rst) arvalid && arready);
    COV_B_RESP:       cover property (@(posedge aclk) disable iff (rst) bvalid  && bready);
    COV_R_RESP:       cover property (@(posedge aclk) disable iff (rst) rvalid  && rready);
    COV_BSLVERR:      cover property (@(posedge aclk) disable iff (rst) bvalid && bready && bresp == 2'b10);

endmodule
