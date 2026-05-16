`timescale 1ns/1ps

// DPI-C imports — same as tb_top
import "DPI-C" function void         dpi_reg_reset();
import "DPI-C" function void         dpi_reg_write(int unsigned reg_idx,
                                                    int unsigned data,
                                                    int unsigned strb);
import "DPI-C" function int unsigned dpi_reg_read(int unsigned reg_idx);
import "DPI-C" function int unsigned dpi_check_read(int unsigned reg_idx,
                                                     int unsigned actual);

// §2.10 Multi-initiator top: two active agents → arbiter → single DUT.
// Use with +UVM_TESTNAME=axi4lite_multi_test and -top tb_top_multi.
module tb_top_multi;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import axi4lite_cfg_pkg::*;
    import axi4lite_agent_pkg::*;
    import axi4lite_multi_env_pkg::*;
    import axi4lite_test_pkg::*;

    // ------------------------------------------------------------------ //
    // Clock & reset                                                        //
    // ------------------------------------------------------------------ //
    logic aclk = 0;
    logic aresetn;

    always #5 aclk = ~aclk;   // 100 MHz

    rst_if rst_if_inst (.clk(aclk));
    assign aresetn = rst_if_inst.aresetn;

    initial begin
        int rst_cycles;
        rst_cycles = 5;
        if ($value$plusargs("RST_CYCLES=%d", rst_cycles))
            $display("[TB_MULTI] RST_CYCLES = %0d", rst_cycles);
        rst_if_inst.aresetn = 1'b0;
        repeat (rst_cycles) @(posedge aclk);
        @(negedge aclk);
        rst_if_inst.aresetn = 1'b1;
        dpi_reg_reset();
    end

    // ------------------------------------------------------------------ //
    // Interfaces: two master-facing + one DUT-facing (for passive monitor) //
    // ------------------------------------------------------------------ //
    axi4lite_if #(.ADDR_W(32), .DATA_W(32)) mst0_if (.aclk(aclk), .aresetn(aresetn));
    axi4lite_if #(.ADDR_W(32), .DATA_W(32)) mst1_if (.aclk(aclk), .aresetn(aresetn));
    axi4lite_if #(.ADDR_W(32), .DATA_W(32)) dut_if  (.aclk(aclk), .aresetn(aresetn));

    // ------------------------------------------------------------------ //
    // 2-to-1 arbiter: mux mst0_if and mst1_if onto dut_if                //
    // ------------------------------------------------------------------ //
    axi4lite_arbiter #(.ADDR_W(32), .DATA_W(32)) u_arb (
        .aclk        (aclk),              .aresetn     (aresetn),
        // mst0
        .m0_awaddr   (mst0_if.awaddr),    .m0_awprot   (mst0_if.awprot),
        .m0_awvalid  (mst0_if.awvalid),   .m0_awready  (mst0_if.awready),
        .m0_wdata    (mst0_if.wdata),     .m0_wstrb    (mst0_if.wstrb),
        .m0_wvalid   (mst0_if.wvalid),    .m0_wready   (mst0_if.wready),
        .m0_bresp    (mst0_if.bresp),     .m0_bvalid   (mst0_if.bvalid),
        .m0_bready   (mst0_if.bready),
        .m0_araddr   (mst0_if.araddr),    .m0_arprot   (mst0_if.arprot),
        .m0_arvalid  (mst0_if.arvalid),   .m0_arready  (mst0_if.arready),
        .m0_rdata    (mst0_if.rdata),     .m0_rresp    (mst0_if.rresp),
        .m0_rvalid   (mst0_if.rvalid),    .m0_rready   (mst0_if.rready),
        // mst1
        .m1_awaddr   (mst1_if.awaddr),    .m1_awprot   (mst1_if.awprot),
        .m1_awvalid  (mst1_if.awvalid),   .m1_awready  (mst1_if.awready),
        .m1_wdata    (mst1_if.wdata),     .m1_wstrb    (mst1_if.wstrb),
        .m1_wvalid   (mst1_if.wvalid),    .m1_wready   (mst1_if.wready),
        .m1_bresp    (mst1_if.bresp),     .m1_bvalid   (mst1_if.bvalid),
        .m1_bready   (mst1_if.bready),
        .m1_araddr   (mst1_if.araddr),    .m1_arprot   (mst1_if.arprot),
        .m1_arvalid  (mst1_if.arvalid),   .m1_arready  (mst1_if.arready),
        .m1_rdata    (mst1_if.rdata),     .m1_rresp    (mst1_if.rresp),
        .m1_rvalid   (mst1_if.rvalid),    .m1_rready   (mst1_if.rready),
        // slave → DUT
        .s_awaddr    (dut_if.awaddr),     .s_awprot    (dut_if.awprot),
        .s_awvalid   (dut_if.awvalid),    .s_awready   (dut_if.awready),
        .s_wdata     (dut_if.wdata),      .s_wstrb     (dut_if.wstrb),
        .s_wvalid    (dut_if.wvalid),     .s_wready    (dut_if.wready),
        .s_bresp     (dut_if.bresp),      .s_bvalid    (dut_if.bvalid),
        .s_bready    (dut_if.bready),
        .s_araddr    (dut_if.araddr),     .s_arprot    (dut_if.arprot),
        .s_arvalid   (dut_if.arvalid),    .s_arready   (dut_if.arready),
        .s_rdata     (dut_if.rdata),      .s_rresp     (dut_if.rresp),
        .s_rvalid    (dut_if.rvalid),     .s_rready    (dut_if.rready)
    );

    // ------------------------------------------------------------------ //
    // DUT                                                                  //
    // ------------------------------------------------------------------ //
    axi4lite_slave #(.ADDR_W(32), .DATA_W(32)) dut (
        .aclk    (aclk),           .aresetn  (aresetn),
        .awaddr  (dut_if.awaddr),  .awprot   (dut_if.awprot),
        .awvalid (dut_if.awvalid), .awready  (dut_if.awready),
        .wdata   (dut_if.wdata),   .wstrb    (dut_if.wstrb),
        .wvalid  (dut_if.wvalid),  .wready   (dut_if.wready),
        .bresp   (dut_if.bresp),   .bvalid   (dut_if.bvalid),
        .bready  (dut_if.bready),
        .araddr  (dut_if.araddr),  .arprot   (dut_if.arprot),
        .arvalid (dut_if.arvalid), .arready  (dut_if.arready),
        .rdata   (dut_if.rdata),   .rresp    (dut_if.rresp),
        .rvalid  (dut_if.rvalid),  .rready   (dut_if.rready)
    );

    // ------------------------------------------------------------------ //
    // SVA bind — same checker; DUT's internal wr_state/rd_state visible  //
    // ------------------------------------------------------------------ //
    bind axi4lite_slave axi4lite_slave_sva #(
        .ADDR_W(ADDR_W), .DATA_W(DATA_W)
    ) u_sva (
        .aclk    (aclk),    .aresetn (aresetn),
        .awaddr  (awaddr),  .awprot  (awprot),
        .awvalid (awvalid), .awready (awready),
        .wdata   (wdata),   .wstrb   (wstrb),
        .wvalid  (wvalid),  .wready  (wready),
        .bresp   (bresp),   .bvalid  (bvalid),   .bready  (bready),
        .araddr  (araddr),  .arprot  (arprot),
        .arvalid (arvalid), .arready (arready),
        .rdata   (rdata),   .rresp   (rresp),
        .rvalid  (rvalid),  .rready  (rready),
        .wr_state(wr_state), .rd_state(rd_state)
    );

    // ------------------------------------------------------------------ //
    // UVM config_db: publish per-agent vifs at agent-specific paths       //
    // ------------------------------------------------------------------ //
    initial begin
        // mst0 driver and monitor see mst0_if (arbiter port 0)
        uvm_config_db #(virtual axi4lite_if.driver_mp)::set(
            null, "uvm_test_top.env.mst0", "drv_vif", mst0_if.driver_mp);
        uvm_config_db #(virtual axi4lite_if.monitor_mp)::set(
            null, "uvm_test_top.env.mst0", "mon_vif", mst0_if.monitor_mp);

        // mst1 driver and monitor see mst1_if (arbiter port 1)
        uvm_config_db #(virtual axi4lite_if.driver_mp)::set(
            null, "uvm_test_top.env.mst1", "drv_vif", mst1_if.driver_mp);
        uvm_config_db #(virtual axi4lite_if.monitor_mp)::set(
            null, "uvm_test_top.env.mst1", "mon_vif", mst1_if.monitor_mp);

        // passive monitor sees the DUT-facing interface
        uvm_config_db #(virtual axi4lite_if.monitor_mp)::set(
            null, "uvm_test_top.env.mon_ag", "mon_vif", dut_if.monitor_mp);

        // reset interface: published for vseqr.rst_vif
        uvm_config_db #(virtual rst_if.ctrl_mp)::set(
            null, "uvm_test_top", "rst_vif", rst_if_inst.ctrl_mp);

        run_test();
    end

    // ------------------------------------------------------------------ //
    // Waveform dump                                                        //
    // ------------------------------------------------------------------ //
    initial begin
        if ($test$plusargs("WAVES")) begin
            `ifdef XCELIUM
                $shm_open("waves_multi.shm");
                $shm_probe("AS");
            `else
                $dumpfile("waves_multi.vcd");
                $dumpvars(0, tb_top_multi);
            `endif
        end
    end

    // ------------------------------------------------------------------ //
    // Simulation timeout guard                                             //
    // ------------------------------------------------------------------ //
    initial begin
        int timeout_ns;
        timeout_ns = 1_000_000;
        if ($value$plusargs("TIMEOUT_NS=%d", timeout_ns))
            $display("[TB_MULTI] timeout = %0d ns", timeout_ns);
        #(timeout_ns);
        `uvm_fatal("TIMEOUT", $sformatf("Simulation exceeded %0d ns", timeout_ns))
    end

endmodule
