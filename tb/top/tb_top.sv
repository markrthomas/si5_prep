`timescale 1ns/1ps

// DPI-C imports — compiled C functions in dpi/axi4lite_dpi.c
import "DPI-C" function void         dpi_reg_reset();
import "DPI-C" function void         dpi_reg_write(int unsigned reg_idx,
                                                    int unsigned data,
                                                    int unsigned strb);
import "DPI-C" function int unsigned dpi_reg_read(int unsigned reg_idx);
import "DPI-C" function int unsigned dpi_check_read(int unsigned reg_idx,
                                                     int unsigned actual);

module tb_top;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import axi4lite_cfg_pkg::*;
    import axi4lite_agent_pkg::*;
    import axi4lite_ral_pkg::*;
    import axi4lite_env_pkg::*;
    import axi4lite_seq_lib_pkg::*;
    import axi4lite_test_pkg::*;

    // ------------------------------------------------------------------ //
    // Clock & reset                                                        //
    // ------------------------------------------------------------------ //
    logic aclk = 0;

    // aresetn is driven by rst_if_inst.aresetn (assigned below after interface decl)
    logic aresetn;

    always #5 aclk = ~aclk;    // 100 MHz

    initial begin
        int rst_cycles;
        rst_cycles = 5;
        if ($value$plusargs("RST_CYCLES=%d", rst_cycles))
            $display("[TB] RST_CYCLES = %0d", rst_cycles);
        rst_if_inst.aresetn = 1'b0;
        repeat (rst_cycles) @(posedge aclk);
        @(negedge aclk);
        rst_if_inst.aresetn = 1'b1;
        dpi_reg_reset();  // sync DPI shadow with HW reset
    end

    // ------------------------------------------------------------------ //
    // Interfaces                                                           //
    // ------------------------------------------------------------------ //
    axi4lite_if #(.ADDR_W(32), .DATA_W(32)) axi_if (.aclk(aclk), .aresetn(aresetn));
    rst_if rst_if_inst (.clk(aclk));

    // rst_if drives aresetn; initial block seeds the default deasserted state
    assign aresetn = rst_if_inst.aresetn;

    // ------------------------------------------------------------------ //
    // DUT                                                                  //
    // ------------------------------------------------------------------ //
    axi4lite_slave #(.ADDR_W(32), .DATA_W(32)) dut (
        .aclk    (aclk),            .aresetn (aresetn),
        .awaddr  (axi_if.awaddr),   .awprot  (axi_if.awprot),
        .awvalid (axi_if.awvalid),  .awready (axi_if.awready),
        .wdata   (axi_if.wdata),    .wstrb   (axi_if.wstrb),
        .wvalid  (axi_if.wvalid),   .wready  (axi_if.wready),
        .bresp   (axi_if.bresp),    .bvalid  (axi_if.bvalid),
        .bready  (axi_if.bready),
        .araddr  (axi_if.araddr),   .arprot  (axi_if.arprot),
        .arvalid (axi_if.arvalid),  .arready (axi_if.arready),
        .rdata   (axi_if.rdata),    .rresp   (axi_if.rresp),
        .rvalid  (axi_if.rvalid),   .rready  (axi_if.rready)
    );

    // ------------------------------------------------------------------ //
    // SVA bind — attaches protocol checker to DUT without modifying RTL   //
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
    // UVM config_db wiring & run_test                                     //
    // ------------------------------------------------------------------ //
    initial begin
        // Pass virtual interface modports into config_db for the base_test
        // to pick up and stuff into the config object.
        uvm_config_db #(virtual axi4lite_if.driver_mp)::set(
            null, "uvm_test_top", "drv_vif", axi_if.driver_mp);
        uvm_config_db #(virtual axi4lite_if.monitor_mp)::set(
            null, "uvm_test_top", "mon_vif", axi_if.monitor_mp);
        uvm_config_db #(virtual rst_if.ctrl_mp)::set(
            null, "uvm_test_top", "rst_vif", rst_if_inst.ctrl_mp);

        run_test();
    end

    // ------------------------------------------------------------------ //
    // Waveform dump (Xcelium SHMAX / generic VCD)                         //
    // ------------------------------------------------------------------ //
    initial begin
        if ($test$plusargs("WAVES")) begin
            `ifdef XCELIUM
                $shm_open("waves.shm");
                $shm_probe("AS");
            `else
                $dumpfile("waves.vcd");
                $dumpvars(0, tb_top);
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
            $display("[TB] Simulation timeout = %0d ns", timeout_ns);
        #(timeout_ns);
        `uvm_fatal("TIMEOUT", $sformatf("Simulation exceeded %0d ns", timeout_ns))
    end

    // ------------------------------------------------------------------ //
    // End-of-simulation drain check — 'assert final' form                 //
    // Fires in the Observed region after all time steps have completed.   //
    // A high valid at sim-end means a transaction was never completed.    //
    // ------------------------------------------------------------------ //
    final begin
        assert final (!axi_if.awvalid)
            else $error("[TB] assert final: awvalid asserted at end of simulation");
        assert final (!axi_if.wvalid)
            else $error("[TB] assert final: wvalid asserted at end of simulation");
        assert final (!axi_if.bvalid)
            else $error("[TB] assert final: bvalid asserted at end of simulation");
        assert final (!axi_if.arvalid)
            else $error("[TB] assert final: arvalid asserted at end of simulation");
        assert final (!axi_if.rvalid)
            else $error("[TB] assert final: rvalid asserted at end of simulation");
    end

endmodule
