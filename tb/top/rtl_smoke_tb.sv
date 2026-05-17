// Minimal non-UVM smoke testbench for RTL-only checks.
// Compatible with iverilog (-g2012) and Verilator (--binary mode).
// Exercises: reset, REG0 RW, REG1 RW, REG2 RO, REG3 W1C + clear-on-read.
`timescale 1ns/1ps

module rtl_smoke_tb;

    localparam int ADDR_W = 32;
    localparam int DATA_W = 32;
    localparam int CLK_HALF = 5;

    // ------------------------------------------------------------------ //
    // Clock & reset                                                        //
    // ------------------------------------------------------------------ //
    logic aclk    = 0;
    logic aresetn = 0;
    always #CLK_HALF aclk = ~aclk;

`ifdef WAVES
    initial begin
        $dumpfile("rtl_smoke.vcd");
        $dumpvars(0, rtl_smoke_tb);
    end
`endif

    // ------------------------------------------------------------------ //
    // AXI4-Lite signals                                                    //
    // ------------------------------------------------------------------ //
    logic [ADDR_W-1:0]  awaddr  = '0;
    logic [2:0]         awprot  = '0;
    logic               awvalid = '0;
    logic               awready;
    logic [DATA_W-1:0]  wdata   = '0;
    logic [3:0]         wstrb   = '0;
    logic               wvalid  = '0;
    logic               wready;
    logic [1:0]         bresp;
    logic               bvalid;
    logic               bready  = 1;
    logic [ADDR_W-1:0]  araddr  = '0;
    logic [2:0]         arprot  = '0;
    logic               arvalid = '0;
    logic               arready;
    logic [DATA_W-1:0]  rdata;
    logic [1:0]         rresp;
    logic               rvalid;
    logic               rready  = 1;

    // ------------------------------------------------------------------ //
    // DUT                                                                  //
    // ------------------------------------------------------------------ //
    axi4lite_slave #(.ADDR_W(ADDR_W), .DATA_W(DATA_W)) dut (.*);

    // ------------------------------------------------------------------ //
    // Helper tasks                                                         //
    // ------------------------------------------------------------------ //
    task axi_write(input logic [31:0] addr, data, input logic [3:0] strb);
        logic [1:0] resp;
        axi_write_resp(addr, data, strb, resp);
    endtask

    task axi_write_resp(input logic [31:0] addr, data, input logic [3:0] strb,
                        output logic [1:0] resp);
        @(posedge aclk);
        awaddr  <= addr;  awvalid <= 1;
        wdata   <= data;  wstrb   <= strb;  wvalid <= 1;
        // Wait for AW handshake
        @(posedge aclk);
        while (!awready) @(posedge aclk);
        awvalid <= 0;
        // Wait for W handshake
        while (!wready)  @(posedge aclk);
        wvalid  <= 0;
        // Wait for B
        while (!bvalid)  @(posedge aclk);
        resp = bresp;
        @(posedge aclk);
    endtask

    task axi_read(input logic [31:0] addr, output logic [31:0] data);
        logic [1:0] resp;
        axi_read_resp(addr, data, resp);
    endtask

    task axi_read_resp(input logic [31:0] addr, output logic [31:0] data,
                       output logic [1:0] resp);
        @(posedge aclk);
        araddr  <= addr;  arvalid <= 1;
        @(posedge aclk);
        while (!arready) @(posedge aclk);
        arvalid <= 0;
        while (!rvalid)  @(posedge aclk);
        data = rdata;
        resp = rresp;
        @(posedge aclk);
    endtask

    // ------------------------------------------------------------------ //
    // Check macro                                                          //
    // ------------------------------------------------------------------ //
    int pass_cnt = 0, fail_cnt = 0;
    `define CHECK(cond, msg) \
        if (!(cond)) begin $display("FAIL [%0t] %s", $time, msg); fail_cnt++; end \
        else         begin $display("PASS [%0t] %s", $time, msg); pass_cnt++; end

    // ------------------------------------------------------------------ //
    // Stimulus                                                             //
    // ------------------------------------------------------------------ //
    logic [31:0] rval;
    logic [1:0]  resp;

    initial begin
        // Reset
        aresetn = 0;
        repeat (5) @(posedge aclk);
        aresetn = 1;
        @(posedge aclk);

        // -- Test 1: REG0 write and readback --
        axi_write(32'h0, 32'hA5A5_A5A5, 4'hF);
        axi_read (32'h0, rval);
        `CHECK(rval === 32'hA5A5_A5A5, "REG0 write/readback")

        // -- Test 2: REG1 byte-lane write --
        axi_write(32'h4, 32'hFFFF_FFFF, 4'hF);
        axi_write(32'h4, 32'h1234_5678, 4'h5);  // bytes 0 and 2 only
        axi_read (32'h4, rval);
        `CHECK(rval === 32'hFF34_FF78, "REG1 byte-lane write")

        // -- Test 3: REG2 is read-only --
        axi_write(32'h8, 32'hDEAD_0000, 4'hF);
        axi_read (32'h8, rval);
        `CHECK(rval === 32'hDEAD_BEEF, "REG2 RO value after write-ignore")

        // -- Test 4: REG3 W1C — clear lower half of reset value --
        // Write BEFORE any read: reset value (0xFFFF_FFFF) is still intact.
        // W1C clears bits where written data is 1; upper half untouched.
        // The read result (0xFFFF_0000) also implicitly proves the reset value.
        axi_write(32'hC, 32'h0000_FFFF, 4'hF);  // write 1s to lower 16 → clear them
        axi_read (32'hC, rval);
        `CHECK(rval === 32'hFFFF_0000, "REG3 after W1C lower half")

        // -- Test 5: REG3 clear-on-read (RC from test 4 read zeroed reg3) --
        axi_read (32'hC, rval);
        `CHECK(rval === 32'h0000_0000, "REG3 clear-on-read")

        // -- Test 6: REG0 post-reset from earlier tests --
        axi_write(32'h0, 32'h0000_0000, 4'hF);
        axi_read (32'h0, rval);
        `CHECK(rval === 32'h0000_0000, "REG0 write zero")

        // -- Test 7: out-of-range write returns SLVERR and does not update REG0 --
        axi_write_resp(32'h10, 32'hCAFE_BABE, 4'hF, resp);
        `CHECK(resp === 2'b10, "OOB write returns SLVERR")
        axi_read(32'h0, rval);
        `CHECK(rval === 32'h0000_0000, "OOB write does not alias REG0")

        // -- Test 8: out-of-range read returns SLVERR with zero data --
        axi_read_resp(32'h10, rval, resp);
        `CHECK(resp === 2'b10, "OOB read returns SLVERR")
        `CHECK(rval === 32'h0000_0000, "OOB read returns zero data")

        // Summary
        $display("------------------------------");
        $display("RTL SMOKE: PASS=%0d  FAIL=%0d", pass_cnt, fail_cnt);
        if (fail_cnt > 0) begin $display("*** SMOKE CHECK FAILED ***"); $finish(1); end
        else              begin $display("*** SMOKE CHECK PASSED ***"); $finish(0); end
    end

    // Timeout guard
    initial begin
        #500000;
        $display("TIMEOUT: smoke TB exceeded 500us");
        $finish(1);
    end

endmodule
