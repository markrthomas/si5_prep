`timescale 1ns/1ps

// UVM top for the TL-UL → AXI4-Lite bridge. The TL master is the UVM
// driver; the bridge translates to AXI4-Lite and the existing
// axi4lite_slave is the responder. SVA properties are bound into the
// bridge so monitor + formal-style checks fire under simulation too.
module tb_top_tilelink;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tilelink_cfg_pkg::*;
    import tilelink_agent_pkg::*;
    import tilelink_env_pkg::*;
    import tilelink_seq_lib_pkg::*;
    import tilelink_test_pkg::*;

    localparam int ADDR_W   = 32;
    localparam int DATA_W   = 32;
    localparam int TL_SRC_W = 4;
    localparam int TL_SNK_W = 1;
    localparam int TL_SZ_W  = 3;
    localparam int MAX_OUT  = 2;

    // Clock + reset
    logic clk = 0;
    logic rst_n;
    always #5 clk = ~clk;

    initial begin
        int rst_cycles;
        rst_cycles = 5;
        if ($value$plusargs("RST_CYCLES=%d", rst_cycles))
            $display("[TB] RST_CYCLES = %0d", rst_cycles);
        rst_n = 0;
        repeat (rst_cycles) @(posedge clk);
        @(negedge clk);
        rst_n = 1;
    end

    // TL-UL interface (UVM master ↔ bridge)
    tilelink_ul_if #(
        .ADDR_W(ADDR_W), .DATA_W(DATA_W),
        .TL_SRC_W(TL_SRC_W), .TL_SNK_W(TL_SNK_W), .TL_SZ_W(TL_SZ_W)
    ) tl_if (.clk(clk), .rst_n(rst_n));

    // AXI4-Lite wires (bridge ↔ axi4lite_slave)
    logic [ADDR_W-1:0]  awaddr;
    logic [2:0]         awprot;
    logic               awvalid, awready;
    logic [DATA_W-1:0]  wdata;
    logic [3:0]         wstrb;
    logic               wvalid, wready;
    logic [1:0]         bresp;
    logic               bvalid, bready;
    logic [ADDR_W-1:0]  araddr;
    logic [2:0]         arprot;
    logic               arvalid, arready;
    logic [DATA_W-1:0]  rdata;
    logic [1:0]         rresp;
    logic               rvalid, rready;

    tilelink_ul_to_axi4lite #(
        .ADDR_W(ADDR_W), .DATA_W(DATA_W),
        .TL_SRC_W(TL_SRC_W), .TL_SNK_W(TL_SNK_W), .TL_SZ_W(TL_SZ_W),
        .MAX_OUTSTANDING(MAX_OUT)
    ) bridge (
        .clk    (clk),       .rst_n  (rst_n),
        .a_valid(tl_if.a_valid),  .a_ready(tl_if.a_ready),
        .a_opcode(tl_if.a_opcode), .a_param(tl_if.a_param),
        .a_size(tl_if.a_size),     .a_source(tl_if.a_source),
        .a_address(tl_if.a_address), .a_mask(tl_if.a_mask), .a_data(tl_if.a_data),
        .d_valid(tl_if.d_valid),   .d_ready(tl_if.d_ready),
        .d_opcode(tl_if.d_opcode), .d_param(tl_if.d_param),
        .d_size(tl_if.d_size),     .d_source(tl_if.d_source),
        .d_sink(tl_if.d_sink),     .d_denied(tl_if.d_denied), .d_data(tl_if.d_data),
        .awaddr(awaddr), .awprot(awprot), .awvalid(awvalid), .awready(awready),
        .wdata(wdata),   .wstrb(wstrb),   .wvalid(wvalid),   .wready(wready),
        .bresp(bresp),   .bvalid(bvalid), .bready(bready),
        .araddr(araddr), .arprot(arprot), .arvalid(arvalid), .arready(arready),
        .rdata(rdata),   .rresp(rresp),   .rvalid(rvalid),   .rready(rready)
    );

    axi4lite_slave #(.ADDR_W(ADDR_W), .DATA_W(DATA_W)) slave (
        .aclk(clk), .aresetn(rst_n),
        .awaddr(awaddr), .awprot(awprot), .awvalid(awvalid), .awready(awready),
        .wdata(wdata),   .wstrb(wstrb),   .wvalid(wvalid),   .wready(wready),
        .bresp(bresp),   .bvalid(bvalid), .bready(bready),
        .araddr(araddr), .arprot(arprot), .arvalid(arvalid), .arready(arready),
        .rdata(rdata),   .rresp(rresp),   .rvalid(rvalid),   .rready(rready)
    );

    // Bind the formal/simulation property module into the bridge so the
    // same assertions that the SymbiYosys flow checks also fire during
    // simulation. Tap the bridge's internal n_inflight via the hierarchy.
    bind tilelink_ul_to_axi4lite tilelink_ul_props #(
        .ADDR_W(ADDR_W), .DATA_W(DATA_W),
        .TL_SRC_W(TL_SRC_W), .TL_SNK_W(TL_SNK_W), .TL_SZ_W(TL_SZ_W),
        .MAX_OUTSTANDING(MAX_OUTSTANDING)
    ) u_props (
        .clk(clk), .rst_n(rst_n),
        .a_valid(a_valid), .a_ready(a_ready), .a_opcode(a_opcode),
        .a_param(a_param), .a_size(a_size), .a_source(a_source),
        .a_address(a_address), .a_mask(a_mask), .a_data(a_data),
        .d_valid(d_valid), .d_ready(d_ready), .d_opcode(d_opcode),
        .d_param(d_param), .d_size(d_size), .d_source(d_source),
        .d_sink(d_sink), .d_denied(d_denied), .d_data(d_data),
        .awaddr(awaddr), .awprot(awprot), .awvalid(awvalid), .awready(awready),
        .wdata(wdata), .wstrb(wstrb), .wvalid(wvalid), .wready(wready),
        .bresp(bresp), .bvalid(bvalid), .bready(bready),
        .araddr(araddr), .arprot(arprot), .arvalid(arvalid), .arready(arready),
        .rdata(rdata), .rresp(rresp), .rvalid(rvalid), .rready(rready),
        .n_inflight(n_inflight)
    );

    initial begin
        uvm_config_db #(virtual tilelink_ul_if.master_mp)::set(
            null, "uvm_test_top", "drv_vif", tl_if.master_mp);
        uvm_config_db #(virtual tilelink_ul_if.monitor_mp)::set(
            null, "uvm_test_top", "mon_vif", tl_if.monitor_mp);
        run_test();
    end

    // Sim timeout
    initial begin
        int timeout_ns;
        timeout_ns = 1_000_000;
        if ($value$plusargs("TIMEOUT_NS=%d", timeout_ns))
            $display("[TB] timeout = %0d ns", timeout_ns);
        #(timeout_ns);
        `uvm_fatal("TIMEOUT", $sformatf("Sim exceeded %0d ns", timeout_ns))
    end

    initial begin
        if ($test$plusargs("WAVES")) begin
            `ifdef XCELIUM
                $shm_open("waves.shm");
                $shm_probe("AS");
            `else
                $dumpfile("waves.vcd");
                $dumpvars(0, tb_top_tilelink);
            `endif
        end
    end
endmodule
