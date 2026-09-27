// License-free constrained-random testbench for axi4lite_slave (iverilog -g2012).
// The OSS counterpart of axi4lite_rand_test: no UVM, no simulator license.
//
// Each transaction is a random read or write (one outstanding at a time) with:
//   address  mostly REG0..REG3, ~1/8 out of range (expects SLVERR / rdata 0)
//   data     random; wstrb random (any byte mix, including 0)
//   ordering AW+W together, AW first or W first, with random gaps between them
//   backpressure  random BREADY / RREADY delays, random idle between transactions
// and is checked against a reference model of the register map:
//   REG0/REG1 R/W (byte strobes), REG2 RO 0xDEADBEEF, REG3 W1C + clear-on-read.
//
// Reproducible: +seed=<n> (default 1, printed at start), +ntxn=<n> (default 200).
// `make wave` runs it with a fresh random seed and opens the FST in GTKWave.
`timescale 1ns/1ps

module rtl_rand_tb;

    localparam int ADDR_W = 32;
    localparam int DATA_W = 32;
    localparam int CLK_HALF = 5;

    logic aclk    = 0;
    logic aresetn = 0;
    always #CLK_HALF aclk = ~aclk;

`ifdef WAVES
    initial begin
        $dumpfile("rtl_rand.fst");
        $dumpvars(0, rtl_rand_tb);
    end
`endif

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
    logic               bready  = 0;
    logic [ADDR_W-1:0]  araddr  = '0;
    logic [2:0]         arprot  = '0;
    logic               arvalid = '0;
    logic               arready;
    logic [DATA_W-1:0]  rdata;
    logic [1:0]         rresp;
    logic               rvalid;
    logic               rready  = 0;

    axi4lite_slave #(.ADDR_W(ADDR_W), .DATA_W(DATA_W)) dut (.*);

    // ------------------------------------------------------------------ //
    // Seeded xorshift32 (portable across simulators; 0 is its fixed point) //
    // ------------------------------------------------------------------ //
    logic [31:0] rng;
    function automatic logic [31:0] rand32();
        rng = rng ^ (rng << 13);
        rng = rng ^ (rng >> 17);
        rng = rng ^ (rng << 5);
        return rng;
    endfunction

    // ------------------------------------------------------------------ //
    // Reference model + scoreboard                                         //
    // ------------------------------------------------------------------ //
    logic [DATA_W-1:0] m_reg0 = '0, m_reg1 = '0, m_reg3 = '1;
    int n_wr = 0, n_rd = 0, n_err = 0, n_fail = 0;

    function automatic logic [DATA_W-1:0] merge(input logic [DATA_W-1:0] old_v,
                                                 input logic [DATA_W-1:0] new_v,
                                                 input logic [3:0] strb);
        logic [DATA_W-1:0] r;
        r = old_v;
        for (int i = 0; i < 4; i++) if (strb[i]) r[i*8+:8] = new_v[i*8+:8];
        return r;
    endfunction

    task automatic model_write(input logic [ADDR_W-1:0] a, input logic [DATA_W-1:0] d,
                               input logic [3:0] s);
        if (a[ADDR_W-1:4] == '0)
            case (a[3:2])
                2'd0: m_reg0 = merge(m_reg0, d, s);
                2'd1: m_reg1 = merge(m_reg1, d, s);
                2'd3: for (int i = 0; i < 4; i++) if (s[i]) m_reg3[i*8+:8] &= ~d[i*8+:8];
                default: ;  // REG2 is read-only
            endcase
    endtask

    task automatic model_read(input logic [ADDR_W-1:0] a, output logic [DATA_W-1:0] d);
        d = '0;
        if (a[ADDR_W-1:4] == '0)
            case (a[3:2])
                2'd0: d = m_reg0;
                2'd1: d = m_reg1;
                2'd2: d = 32'hDEAD_BEEF;
                2'd3: begin d = m_reg3; m_reg3 = '0; end  // clear-on-read
            endcase
    endtask

    task automatic check(input bit ok, input string what);
        if (!ok) begin
            n_fail++;
            $display("FAIL [%0t] %s", $time, what);
        end
    endtask

    // ------------------------------------------------------------------ //
    // Random stimulus                                                      //
    // ------------------------------------------------------------------ //
    function automatic logic [ADDR_W-1:0] rand_addr();
        logic [31:0] r;
        r = rand32();
        if (r[2:0] == 3'd0)                        // ~1/8: out of range -> SLVERR
            return {rand32()} | 32'h10;
        return {28'h0, r[5:4], 2'b00};
    endfunction

    task automatic idle(input int max_cycles);
        repeat (rand32() % (max_cycles + 1)) @(posedge aclk);
    endtask

    task automatic do_write();
        logic [ADDR_W-1:0] a;
        logic [DATA_W-1:0] d;
        logic [3:0]        s;
        logic [1:0]        order;
        bit aw_done, w_done;
        a = rand_addr();
        d = rand32();
        s = rand32();
        order = rand32() % 3;                      // 0: together, 1: AW first, 2: W first
        aw_done = 0; w_done = 0;

        awaddr <= a; wdata <= d; wstrb <= s;
        if (order != 2) awvalid <= 1;
        if (order != 1) wvalid  <= 1;
        while (!(aw_done && w_done)) begin
            @(posedge aclk);
            if (awvalid && awready) begin aw_done = 1; awvalid <= 0; end
            if (wvalid  && wready)  begin w_done  = 1; wvalid  <= 0; end
            if (order == 1 && aw_done && !w_done && !wvalid) begin idle(3); wvalid  <= 1; end
            if (order == 2 && w_done && !aw_done && !awvalid) begin idle(3); awvalid <= 1; end
        end

        idle(3);                                   // BREADY backpressure
        bready <= 1;
        do @(posedge aclk); while (!bvalid);
        bready <= 0;

        n_wr++;
        if (a[ADDR_W-1:4] != '0) begin
            n_err++;
            check(bresp == 2'b10, $sformatf("write 0x%08h: expected SLVERR, got bresp=%0d", a, bresp));
        end else begin
            check(bresp == 2'b00, $sformatf("write 0x%08h: expected OKAY, got bresp=%0d", a, bresp));
        end
        model_write(a, d, s);
    endtask

    task automatic do_read();
        logic [ADDR_W-1:0] a;
        logic [DATA_W-1:0] exp_d;
        a = rand_addr();
        araddr <= a; arvalid <= 1;
        do @(posedge aclk); while (!arready);
        arvalid <= 0;

        idle(3);                                   // RREADY backpressure
        rready <= 1;
        do @(posedge aclk); while (!rvalid);
        rready <= 0;

        n_rd++;
        model_read(a, exp_d);
        if (a[ADDR_W-1:4] != '0) begin
            n_err++;
            check(rresp == 2'b10 && rdata == '0,
                  $sformatf("read 0x%08h: expected SLVERR/0, got rresp=%0d rdata=0x%08h", a, rresp, rdata));
        end else begin
            check(rresp == 2'b00 && rdata == exp_d,
                  $sformatf("read 0x%08h: expected OKAY/0x%08h, got rresp=%0d rdata=0x%08h",
                            a, exp_d, rresp, rdata));
        end
    endtask

    // ------------------------------------------------------------------ //
    // Main                                                                 //
    // ------------------------------------------------------------------ //
    int seed, ntxn;
    initial begin
        if (!$value$plusargs("seed=%d", seed)) seed = 1;
        if (!$value$plusargs("ntxn=%d", ntxn)) ntxn = 200;
        rng = (seed == 0) ? 32'd1 : seed;
        $display("RTL RAND: seed=%0d ntxn=%0d  (replay with +seed=%0d)", seed, ntxn, seed);

        repeat (4) @(posedge aclk);
        aresetn <= 1;
        repeat (2) @(posedge aclk);

        for (int t = 0; t < ntxn; t++) begin
            if (rand32() % 2) do_write(); else do_read();
            idle(4);
        end

        // Final sweep: every register must match the model.
        for (int r = 0; r < 4; r++) begin
            araddr <= r * 4; arvalid <= 1;
            do @(posedge aclk); while (!arready);
            arvalid <= 0; rready <= 1;
            do @(posedge aclk); while (!rvalid);
            rready <= 0;
            begin
                logic [DATA_W-1:0] exp_d;
                model_read(r * 4, exp_d);
                check(rresp == 2'b00 && rdata == exp_d,
                      $sformatf("final REG%0d: expected 0x%08h, got 0x%08h", r, exp_d, rdata));
            end
        end

        repeat (4) @(posedge aclk);
        $display("RTL RAND: seed=%0d writes=%0d reads=%0d slverr=%0d FAIL=%0d",
                 seed, n_wr, n_rd, n_err, n_fail);
        if (n_fail > 0) begin $display("*** RAND CHECK FAILED ***"); $finish(1); end
        else            begin $display("*** RAND CHECK PASSED ***"); $finish(0); end
    end

    // Watchdog: a hung handshake must fail, not spin forever.
    // ~20 cycles per transaction worst case; allow 50.
    initial begin
        wait (ntxn != 0);
        #((64'd50 * ntxn + 1000) * CLK_HALF * 2);
        $display("FAIL: watchdog timeout");
        $finish(1);
    end

endmodule
