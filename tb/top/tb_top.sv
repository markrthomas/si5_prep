`timescale 1ns/1ps

module tb_top;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import axi4lite_agent_pkg::*;
    import axi4lite_env_pkg::*;
    import axi4lite_seq_lib_pkg::*;
    import axi4lite_test_pkg::*;

    // ------------------------------------------------------------------ //
    // Clock and reset
    // ------------------------------------------------------------------ //
    logic aclk    = 0;
    logic aresetn = 0;

    always #5 aclk = ~aclk;   // 100 MHz

    initial begin
        aresetn = 0;
        repeat (5) @(posedge aclk);
        aresetn = 1;
    end

    // ------------------------------------------------------------------ //
    // Interface
    // ------------------------------------------------------------------ //
    axi4lite_if #(.ADDR_W(32), .DATA_W(32)) axi_if (.aclk(aclk), .aresetn(aresetn));

    // ------------------------------------------------------------------ //
    // DUT
    // ------------------------------------------------------------------ //
    axi4lite_slave #(.ADDR_W(32), .DATA_W(32)) dut (
        .aclk     (aclk),
        .aresetn  (aresetn),
        .awaddr   (axi_if.awaddr),
        .awprot   (axi_if.awprot),
        .awvalid  (axi_if.awvalid),
        .awready  (axi_if.awready),
        .wdata    (axi_if.wdata),
        .wstrb    (axi_if.wstrb),
        .wvalid   (axi_if.wvalid),
        .wready   (axi_if.wready),
        .bresp    (axi_if.bresp),
        .bvalid   (axi_if.bvalid),
        .bready   (axi_if.bready),
        .araddr   (axi_if.araddr),
        .arprot   (axi_if.arprot),
        .arvalid  (axi_if.arvalid),
        .arready  (axi_if.arready),
        .rdata    (axi_if.rdata),
        .rresp    (axi_if.rresp),
        .rvalid   (axi_if.rvalid),
        .rready   (axi_if.rready)
    );

    // ------------------------------------------------------------------ //
    // UVM config and run
    // ------------------------------------------------------------------ //
    initial begin
        uvm_config_db #(virtual axi4lite_if.driver_mp)::set(
            null, "uvm_test_top.env.agent.drv", "vif", axi_if.driver_mp);
        uvm_config_db #(virtual axi4lite_if.monitor_mp)::set(
            null, "uvm_test_top.env.agent.mon", "vif", axi_if.monitor_mp);
        run_test();
    end

    // ------------------------------------------------------------------ //
    // Waveform dump
    // ------------------------------------------------------------------ //
    initial begin
        if ($test$plusargs("WAVES")) begin
            $shm_open("waves.shm");
            $shm_probe("AS");
        end
    end

endmodule
