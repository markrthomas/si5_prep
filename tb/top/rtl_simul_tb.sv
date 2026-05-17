// RTL-only testbench for simultaneous AXI4-Lite accesses.
// Verifies order of operations when AR and AW+W handshakes happen in the same cycle.
`timescale 1ns/1ps

module rtl_simul_tb;

    localparam int ADDR_W = 32;
    localparam int DATA_W = 32;
    localparam int CLK_HALF = 5;

    logic aclk    = 0;
    logic aresetn = 0;
    always #CLK_HALF aclk = ~aclk;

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

    axi4lite_slave #(.ADDR_W(ADDR_W), .DATA_W(DATA_W)) dut (.*);

    int pass_cnt = 0, fail_cnt = 0;
    `define CHECK(cond, msg) \
        if (!(cond)) begin $display("FAIL [%0t] %s (got 0x%08h)", $time, msg, rdata); fail_cnt++; end \
        else         begin $display("PASS [%0t] %s", $time, msg); pass_cnt++; end

    initial begin
        // Reset
        aresetn = 0;
        repeat (5) @(posedge aclk);
        aresetn = 1;
        @(posedge aclk);

        // -- Setup: write 0xDEADBEEF to REG0 --
        @(posedge aclk);
        awaddr <= 32'h0; awvalid <= 1;
        wdata  <= 32'hDEADBEEF; wstrb <= 4'hF; wvalid <= 1;
        @(posedge aclk);
        while (!awready || !wready) @(posedge aclk);
        awvalid <= 0; wvalid <= 0;
        while (!bvalid) @(posedge aclk);
        @(posedge aclk);

        // -- Test 1: Simultaneous Write and Read to REG0 --
        // Write 0xCAFEBABE, Read REG0 (expecting DEADBEEF if Read happens before Write update)
        $display(">>> Starting simultaneous Write(0xCAFEBABE) and Read from REG0");
        @(posedge aclk);
        awaddr <= 32'h0; awvalid <= 1;
        wdata  <= 32'hCAFEBABE; wstrb <= 4'hF; wvalid <= 1;
        araddr <= 32'h0; arvalid <= 1;
        @(posedge aclk);
        while (!awready || !wready || !arready) @(posedge aclk);
        awvalid <= 0; wvalid <= 0; arvalid <= 0;

        // Wait for both responses (might happen in same cycle)
        while (!bvalid || !rvalid) @(posedge aclk);
        `CHECK(rdata === 32'hDEADBEEF, "Simultaneous Read returns OLD value")
        @(posedge aclk);

        // Verify REG0 now has the NEW value
        $display(">>> Verify REG0 now has the new value");
        araddr <= 32'h0; arvalid <= 1;
        @(posedge aclk);
        while (!arready) @(posedge aclk);
        arvalid <= 0;
        while (!rvalid) @(posedge aclk);
        `CHECK(rdata === 32'hCAFEBABE, "Post-simul Read returns NEW value")
        @(posedge aclk);

        // -- Test 2: Simultaneous W1C and Read to REG3 --
        // REG3 reset is 0xFFFFFFFF
        // W1C 0x0000FFFF (clears lower 16), Read REG3 (expecting FFFFFFFF, then RC clears remaining)
        $display(">>> Starting simultaneous W1C(0x0000FFFF) and Read from REG3");
        @(posedge aclk);
        awaddr <= 32'hC; awvalid <= 1;
        wdata  <= 32'h0000FFFF; wstrb <= 4'hF; wvalid <= 1;
        araddr <= 32'hC; arvalid <= 1;
        @(posedge aclk);
        while (!awready || !wready || !arready) @(posedge aclk);
        awvalid <= 0; wvalid <= 0; arvalid <= 0;
        while (!bvalid || !rvalid) @(posedge aclk);
        `CHECK(rdata === 32'hFFFFFFFF, "Simul REG3 read returns FFFFFFFF")
        @(posedge aclk);

        // Verify REG3 is now 0 (RC cleared upper, W1C cleared lower)
        $display(">>> Verify REG3 is now 0");
        araddr <= 32'hC; arvalid <= 1;
        @(posedge aclk);
        while (!arready) @(posedge aclk);
        arvalid <= 0;
        while (!rvalid) @(posedge aclk);
        `CHECK(rdata === 32'h00000000, "Post-simul REG3 read returns 0")
        @(posedge aclk);

        // Summary
        $display("------------------------------");
        $display("SIMUL ACCESS CHECK: PASS=%0d  FAIL=%0d", pass_cnt, fail_cnt);
        if (fail_cnt > 0) $finish(1); else $finish(0);
    end

endmodule
