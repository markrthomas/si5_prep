// Bind axi4lite_arbiter_props into axi4lite_arbiter for the SymbiYosys
// flow. Same pattern as axi4lite_bind_yosys.sv — internal arbiter signals
// (busy/grant/last_grant/eff_grant) are exposed through the bind because
// the fairness counters need to observe arbitration state.
bind axi4lite_arbiter axi4lite_arbiter_props #(
    .ADDR_W(32),
    .DATA_W(32),
    .TRANSACTION_BOUND(16),
    .FAIRNESS_BOUND(24)
) bound_props (
    .aclk(aclk), .aresetn(aresetn),
    .m0_awaddr(m0_awaddr), .m0_awprot(m0_awprot), .m0_awvalid(m0_awvalid), .m0_awready(m0_awready),
    .m0_wdata(m0_wdata),   .m0_wstrb(m0_wstrb),   .m0_wvalid(m0_wvalid),   .m0_wready(m0_wready),
    .m0_bresp(m0_bresp),   .m0_bvalid(m0_bvalid), .m0_bready(m0_bready),
    .m0_araddr(m0_araddr), .m0_arprot(m0_arprot), .m0_arvalid(m0_arvalid), .m0_arready(m0_arready),
    .m0_rdata(m0_rdata),   .m0_rresp(m0_rresp),   .m0_rvalid(m0_rvalid),   .m0_rready(m0_rready),
    .m1_awaddr(m1_awaddr), .m1_awprot(m1_awprot), .m1_awvalid(m1_awvalid), .m1_awready(m1_awready),
    .m1_wdata(m1_wdata),   .m1_wstrb(m1_wstrb),   .m1_wvalid(m1_wvalid),   .m1_wready(m1_wready),
    .m1_bresp(m1_bresp),   .m1_bvalid(m1_bvalid), .m1_bready(m1_bready),
    .m1_araddr(m1_araddr), .m1_arprot(m1_arprot), .m1_arvalid(m1_arvalid), .m1_arready(m1_arready),
    .m1_rdata(m1_rdata),   .m1_rresp(m1_rresp),   .m1_rvalid(m1_rvalid),   .m1_rready(m1_rready),
    .s_awaddr(s_awaddr),   .s_awprot(s_awprot),   .s_awvalid(s_awvalid),   .s_awready(s_awready),
    .s_wdata(s_wdata),     .s_wstrb(s_wstrb),     .s_wvalid(s_wvalid),     .s_wready(s_wready),
    .s_bresp(s_bresp),     .s_bvalid(s_bvalid),   .s_bready(s_bready),
    .s_araddr(s_araddr),   .s_arprot(s_arprot),   .s_arvalid(s_arvalid),   .s_arready(s_arready),
    .s_rdata(s_rdata),     .s_rresp(s_rresp),     .s_rvalid(s_rvalid),     .s_rready(s_rready),
    .busy(busy), .grant(grant), .last_grant(last_grant), .eff_grant(eff_grant)
);
