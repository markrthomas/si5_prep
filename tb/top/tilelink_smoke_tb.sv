// Non-UVM smoke testbench for the TL-UL → AXI4-Lite bridge.
// Drives TL-UL Get/PutFull/PutPartial through the bridge into the existing
// axi4lite_slave, checks data correctness and d_source/d_size echo, and
// checks d_denied for OOB and unsupported opcodes.
//
// Compatible with iverilog (-g2012) and Verilator (--binary).
`timescale 1ns/1ps

module tilelink_smoke_tb;

    localparam int ADDR_W   = 32;
    localparam int DATA_W   = 32;
    localparam int TL_SRC_W = 4;
    localparam int TL_SNK_W = 1;
    localparam int TL_SZ_W  = 3;
    localparam int CLK_HALF = 5;

    // TL-UL opcodes
    localparam logic [2:0] TL_PUT_FULL    = 3'd0;
    localparam logic [2:0] TL_PUT_PARTIAL = 3'd1;
    localparam logic [2:0] TL_GET         = 3'd4;
    localparam logic [2:0] TL_ACCESS_ACK      = 3'd0;
    localparam logic [2:0] TL_ACCESS_ACK_DATA = 3'd1;

    // ------------------------------------------------------------------ //
    // Clock & reset
    // ------------------------------------------------------------------ //
    logic clk   = 0;
    logic rst_n = 0;
    always #CLK_HALF clk = ~clk;

`ifdef WAVES
    initial begin
        $dumpfile("tilelink_smoke.vcd");
        $dumpvars(0, tilelink_smoke_tb);
    end
`endif

    // ------------------------------------------------------------------ //
    // TL-UL bus (driven by stimulus, slave port = bridge)
    // ------------------------------------------------------------------ //
    logic                    a_valid   = '0;
    logic                    a_ready;
    logic [2:0]              a_opcode  = '0;
    logic [2:0]              a_param   = '0;
    logic [TL_SZ_W-1:0]      a_size    = 3'd2;  // 4 bytes
    logic [TL_SRC_W-1:0]     a_source  = '0;
    logic [ADDR_W-1:0]       a_address = '0;
    logic [DATA_W/8-1:0]     a_mask    = '0;
    logic [DATA_W-1:0]       a_data    = '0;

    logic                    d_valid;
    logic                    d_ready   = 1'b1;  // master always ready in smoke
    logic [2:0]              d_opcode;
    logic [1:0]              d_param;
    logic [TL_SZ_W-1:0]      d_size;
    logic [TL_SRC_W-1:0]     d_source;
    logic [TL_SNK_W-1:0]     d_sink;
    logic                    d_denied;
    logic [DATA_W-1:0]       d_data;

    // ------------------------------------------------------------------ //
    // AXI4-Lite bus (bridge ↔ DUT)
    // ------------------------------------------------------------------ //
    logic [ADDR_W-1:0]  awaddr;
    logic [2:0]         awprot;
    logic               awvalid;
    logic               awready;
    logic [DATA_W-1:0]  wdata;
    logic [3:0]         wstrb;
    logic               wvalid;
    logic               wready;
    logic [1:0]         bresp;
    logic               bvalid;
    logic               bready;
    logic [ADDR_W-1:0]  araddr;
    logic [2:0]         arprot;
    logic               arvalid;
    logic               arready;
    logic [DATA_W-1:0]  rdata;
    logic [1:0]         rresp;
    logic               rvalid;
    logic               rready;

    // ------------------------------------------------------------------ //
    // Bridge + DUT
    // ------------------------------------------------------------------ //
    tilelink_ul_to_axi4lite #(
        .ADDR_W(ADDR_W), .DATA_W(DATA_W),
        .TL_SRC_W(TL_SRC_W), .TL_SNK_W(TL_SNK_W), .TL_SZ_W(TL_SZ_W)
    ) bridge (
        .clk(clk), .rst_n(rst_n),
        .a_valid(a_valid), .a_ready(a_ready),
        .a_opcode(a_opcode), .a_param(a_param), .a_size(a_size),
        .a_source(a_source), .a_address(a_address),
        .a_mask(a_mask), .a_data(a_data),
        .d_valid(d_valid), .d_ready(d_ready),
        .d_opcode(d_opcode), .d_param(d_param), .d_size(d_size),
        .d_source(d_source), .d_sink(d_sink),
        .d_denied(d_denied), .d_data(d_data),
        .awaddr(awaddr), .awprot(awprot), .awvalid(awvalid), .awready(awready),
        .wdata(wdata),   .wstrb(wstrb),   .wvalid(wvalid),   .wready(wready),
        .bresp(bresp),   .bvalid(bvalid), .bready(bready),
        .araddr(araddr), .arprot(arprot), .arvalid(arvalid), .arready(arready),
        .rdata(rdata),   .rresp(rresp),   .rvalid(rvalid),   .rready(rready)
    );

    axi4lite_slave #(.ADDR_W(ADDR_W), .DATA_W(DATA_W)) dut (
        .aclk(clk), .aresetn(rst_n),
        .awaddr(awaddr), .awprot(awprot), .awvalid(awvalid), .awready(awready),
        .wdata(wdata),   .wstrb(wstrb),   .wvalid(wvalid),   .wready(wready),
        .bresp(bresp),   .bvalid(bvalid), .bready(bready),
        .araddr(araddr), .arprot(arprot), .arvalid(arvalid), .arready(arready),
        .rdata(rdata),   .rresp(rresp),   .rvalid(rvalid),   .rready(rready)
    );

    // ------------------------------------------------------------------ //
    // TL master tasks
    // ------------------------------------------------------------------ //
    task automatic tl_put(input  logic [2:0]            opcode,    // PUT_FULL or PUT_PARTIAL
                          input  logic [ADDR_W-1:0]     addr,
                          input  logic [DATA_W-1:0]     data,
                          input  logic [DATA_W/8-1:0]   mask,
                          input  logic [TL_SRC_W-1:0]   source,
                          output logic                  denied,
                          output logic [TL_SRC_W-1:0]   resp_source,
                          output logic [TL_SZ_W-1:0]    resp_size);
        @(posedge clk);
        a_valid   <= 1'b1;
        a_opcode  <= opcode;
        a_param   <= 3'b0;
        a_size    <= 3'd2;
        a_source  <= source;
        a_address <= addr;
        a_mask    <= mask;
        a_data    <= data;
        // Wait for A handshake
        @(posedge clk);
        while (!a_ready) @(posedge clk);
        a_valid <= 1'b0;
        // Wait for D
        while (!d_valid) @(posedge clk);
        denied      = d_denied;
        resp_source = d_source;
        resp_size   = d_size;
        // D handshake (d_ready stays high)
        @(posedge clk);
    endtask

    task automatic tl_get(input  logic [ADDR_W-1:0]     addr,
                          input  logic [TL_SRC_W-1:0]   source,
                          output logic [DATA_W-1:0]     data,
                          output logic                  denied,
                          output logic [TL_SRC_W-1:0]   resp_source);
        @(posedge clk);
        a_valid   <= 1'b1;
        a_opcode  <= TL_GET;
        a_param   <= 3'b0;
        a_size    <= 3'd2;
        a_source  <= source;
        a_address <= addr;
        a_mask    <= 4'hF;
        a_data    <= '0;
        @(posedge clk);
        while (!a_ready) @(posedge clk);
        a_valid <= 1'b0;
        while (!d_valid) @(posedge clk);
        data        = d_data;
        denied      = d_denied;
        resp_source = d_source;
        // Sanity: response opcode must be AccessAckData on Get
        assert (d_opcode === TL_ACCESS_ACK_DATA)
            else $error("Get response opcode wrong: got %0d expected %0d",
                        d_opcode, TL_ACCESS_ACK_DATA);
        @(posedge clk);
    endtask

    // ------------------------------------------------------------------ //
    // Check macro
    // ------------------------------------------------------------------ //
    int pass_cnt = 0, fail_cnt = 0;
    `define CHECK(cond, msg) \
        if (!(cond)) begin $display("FAIL [%0t] %s", $time, msg); fail_cnt++; end \
        else         begin $display("PASS [%0t] %s", $time, msg); pass_cnt++; end

    // ------------------------------------------------------------------ //
    // Stimulus
    // ------------------------------------------------------------------ //
    logic [DATA_W-1:0]   rdata_q;
    logic                denied_q;
    logic [TL_SRC_W-1:0] src_q;
    logic [TL_SZ_W-1:0]  size_q;

    initial begin
        // Reset
        rst_n = 0;
        repeat (5) @(posedge clk);
        rst_n = 1;
        @(posedge clk);

        // -- T1: PutFull to REG0, then Get back --
        tl_put(TL_PUT_FULL, 32'h0, 32'hA5A5_A5A5, 4'hF, 4'd1,
               denied_q, src_q, size_q);
        `CHECK(denied_q === 1'b0,     "T1 PutFull REG0 not denied")
        `CHECK(src_q    === 4'd1,     "T1 d_source echoes 1")
        `CHECK(size_q   === 3'd2,     "T1 d_size echoes 2")

        tl_get(32'h0, 4'd2, rdata_q, denied_q, src_q);
        `CHECK(denied_q === 1'b0,             "T1 Get REG0 not denied")
        `CHECK(rdata_q  === 32'hA5A5_A5A5,    "T1 Get REG0 returns written data")
        `CHECK(src_q    === 4'd2,             "T1 d_source echoes 2")

        // -- T2: PutPartial to REG1 with byte mask --
        tl_put(TL_PUT_FULL,    32'h4, 32'hFFFF_FFFF, 4'hF, 4'd3,
               denied_q, src_q, size_q);
        `CHECK(denied_q === 1'b0,             "T2 PutFull REG1 (prime) not denied")
        tl_put(TL_PUT_PARTIAL, 32'h4, 32'h1234_5678, 4'h5, 4'd4,
               denied_q, src_q, size_q);
        `CHECK(denied_q === 1'b0,             "T2 PutPartial REG1 not denied")
        tl_get(32'h4, 4'd5, rdata_q, denied_q, src_q);
        `CHECK(rdata_q  === 32'hFF34_FF78,    "T2 Get REG1 returns byte-mask result")

        // -- T3: REG2 RO behavior — PutFull is "ignored" by DUT (no SLVERR on write); Get returns reset value
        tl_put(TL_PUT_FULL, 32'h8, 32'hDEAD_0000, 4'hF, 4'd6,
               denied_q, src_q, size_q);
        `CHECK(denied_q === 1'b0,             "T3 PutFull REG2 returns OKAY (DUT ignores)")
        tl_get(32'h8, 4'd7, rdata_q, denied_q, src_q);
        `CHECK(rdata_q  === 32'hDEAD_BEEF,    "T3 Get REG2 returns reset value")

        // -- T4: REG3 W1C lower half, then RC --
        tl_put(TL_PUT_FULL, 32'hC, 32'h0000_FFFF, 4'hF, 4'd8,
               denied_q, src_q, size_q);
        `CHECK(denied_q === 1'b0,             "T4 PutFull REG3 (W1C lower) not denied")
        tl_get(32'hC, 4'd9, rdata_q, denied_q, src_q);
        `CHECK(rdata_q  === 32'hFFFF_0000,    "T4 Get REG3 after W1C lower half")
        tl_get(32'hC, 4'd10, rdata_q, denied_q, src_q);
        `CHECK(rdata_q  === 32'h0000_0000,    "T4 Get REG3 clear-on-read")

        // -- T5: OOB write — bridge propagates SLVERR as d_denied --
        tl_put(TL_PUT_FULL, 32'h10, 32'hCAFE_BABE, 4'hF, 4'd11,
               denied_q, src_q, size_q);
        `CHECK(denied_q === 1'b1,             "T5 OOB PutFull → d_denied=1")

        // -- T6: OOB read — d_denied=1, d_data=0 --
        tl_get(32'h10, 4'd12, rdata_q, denied_q, src_q);
        `CHECK(denied_q === 1'b1,             "T6 OOB Get → d_denied=1")
        `CHECK(rdata_q  === 32'h0,            "T6 OOB Get → d_data=0")

        // -- T7: unsupported opcode (3 = LogicalData on TL-UH; not on TL-UL) → d_denied --
        tl_put(3'd3, 32'h0, 32'h0, 4'hF, 4'd13,
               denied_q, src_q, size_q);
        `CHECK(denied_q === 1'b1,             "T7 unsupported opcode → d_denied=1")

        // -- T8: large source value echoes correctly through full width --
        tl_put(TL_PUT_FULL, 32'h0, 32'hCAFE_F00D, 4'hF, 4'hF,
               denied_q, src_q, size_q);
        `CHECK(src_q === 4'hF,                "T8 d_source echoes 0xF")
        tl_get(32'h0, 4'hE, rdata_q, denied_q, src_q);
        `CHECK(src_q    === 4'hE,             "T8 Get d_source echoes 0xE")
        `CHECK(rdata_q  === 32'hCAFE_F00D,    "T8 Get returns just-written value")

        // Summary
        $display("------------------------------");
        $display("TL-UL SMOKE: PASS=%0d  FAIL=%0d", pass_cnt, fail_cnt);
        if (fail_cnt > 0) begin $display("*** TL-UL SMOKE FAILED ***"); $finish; end
        else              begin $display("*** TL-UL SMOKE PASSED ***"); $finish; end
    end

    // Timeout guard
    initial begin
        #500000;
        $display("TIMEOUT: tilelink smoke TB exceeded 500us");
        $finish;
    end

endmodule
