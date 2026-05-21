// Bind the yosys-flavored property module into axi4lite_slave.
// Used by formal/axi4lite.sby; pairs with rtl/axi4lite_yosys_props.sv.
bind axi4lite_slave axi4lite_yosys_props #(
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
