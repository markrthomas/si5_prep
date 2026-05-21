// Formal harness: bind the standalone formal property module into the DUT.
// This is the only file the formal flow needs beyond the existing RTL — no
// modifications to axi4lite_slave.sv or axi4lite_formal_props.sv. The bind
// statement attaches the props as a sibling instance inside axi4lite_slave,
// so they see wr_state and rd_state (the internal FSM enums) directly.
bind axi4lite_slave axi4lite_formal_props #(
    .ADDR_W(ADDR_W),
    .DATA_W(DATA_W)
) fp_inst (
    .aclk(aclk),    .aresetn(aresetn),
    .awaddr(awaddr), .awprot(awprot), .awvalid(awvalid), .awready(awready),
    .wdata(wdata),   .wstrb(wstrb),   .wvalid(wvalid),   .wready(wready),
    .bresp(bresp),   .bvalid(bvalid), .bready(bready),
    .araddr(araddr), .arprot(arprot), .arvalid(arvalid), .arready(arready),
    .rdata(rdata),   .rresp(rresp),   .rvalid(rvalid),   .rready(rready),
    .wr_state(wr_state),
    .rd_state(rd_state)
);
