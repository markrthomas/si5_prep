// SymbiYosys-flavored formal properties for axi4lite_arbiter.
//
// Demonstrates a *fairness* / no-starvation property: each requesting
// master must be selected within FAIRNESS_BOUND cycles. The bound holds
// under two assumptions:
//   - Master-side AXI protocol compliance (VALID stickiness + payload
//     stability — same shape as the AXI slave proof).
//   - Slave-side bounded transaction time: once `busy` goes high, the
//     granted master + slave together complete the transaction (B or R
//     handshake) within TRANSACTION_BOUND cycles. This abstracts away
//     the granted master's W-after-AW behaviour and the slave latency.
//
// Bound into axi4lite_arbiter via formal/arbiter_bind_yosys.sv. The
// internal arbiter signals (busy/grant/last_grant/eff_grant) are passed
// in through the bind.
module axi4lite_arbiter_props #(
    parameter int ADDR_W            = 32,
    parameter int DATA_W            = 32,
    parameter int TRANSACTION_BOUND = 16,
    parameter int FAIRNESS_BOUND    = 24
)(
    input logic                    aclk,
    input logic                    aresetn,

    // Master 0
    input logic [ADDR_W-1:0]       m0_awaddr,
    input logic [2:0]              m0_awprot,
    input logic                    m0_awvalid,
    input logic                    m0_awready,
    input logic [DATA_W-1:0]       m0_wdata,
    input logic [DATA_W/8-1:0]     m0_wstrb,
    input logic                    m0_wvalid,
    input logic                    m0_wready,
    input logic [1:0]              m0_bresp,
    input logic                    m0_bvalid,
    input logic                    m0_bready,
    input logic [ADDR_W-1:0]       m0_araddr,
    input logic [2:0]              m0_arprot,
    input logic                    m0_arvalid,
    input logic                    m0_arready,
    input logic [DATA_W-1:0]       m0_rdata,
    input logic [1:0]              m0_rresp,
    input logic                    m0_rvalid,
    input logic                    m0_rready,

    // Master 1
    input logic [ADDR_W-1:0]       m1_awaddr,
    input logic [2:0]              m1_awprot,
    input logic                    m1_awvalid,
    input logic                    m1_awready,
    input logic [DATA_W-1:0]       m1_wdata,
    input logic [DATA_W/8-1:0]     m1_wstrb,
    input logic                    m1_wvalid,
    input logic                    m1_wready,
    input logic [1:0]              m1_bresp,
    input logic                    m1_bvalid,
    input logic                    m1_bready,
    input logic [ADDR_W-1:0]       m1_araddr,
    input logic [2:0]              m1_arprot,
    input logic                    m1_arvalid,
    input logic                    m1_arready,
    input logic [DATA_W-1:0]       m1_rdata,
    input logic [1:0]              m1_rresp,
    input logic                    m1_rvalid,
    input logic                    m1_rready,

    // Slave port
    input logic [ADDR_W-1:0]       s_awaddr,
    input logic [2:0]              s_awprot,
    input logic                    s_awvalid,
    input logic                    s_awready,
    input logic [DATA_W-1:0]       s_wdata,
    input logic [DATA_W/8-1:0]     s_wstrb,
    input logic                    s_wvalid,
    input logic                    s_wready,
    input logic [1:0]              s_bresp,
    input logic                    s_bvalid,
    input logic                    s_bready,
    input logic [ADDR_W-1:0]       s_araddr,
    input logic [2:0]              s_arprot,
    input logic                    s_arvalid,
    input logic                    s_arready,
    input logic [DATA_W-1:0]       s_rdata,
    input logic [1:0]              s_rresp,
    input logic                    s_rvalid,
    input logic                    s_rready,

    // Internal arbiter signals (bound from axi4lite_arbiter)
    input logic                    busy,
    input logic                    grant,
    input logic                    last_grant,
    input logic                    eff_grant
);

    // ------------------------------------------------------------------
    // Reset + past-valid scaffolding (same idiom as axi4lite_yosys_props).
    // ------------------------------------------------------------------
    logic past_valid;
    initial past_valid = 1'b0;
    always_ff @(posedge aclk) past_valid <= 1'b1;

    logic [1:0] reset_holder;
    initial reset_holder = 2'b00;
    always_ff @(posedge aclk) begin
        if (reset_holder != 2'b11) reset_holder <= reset_holder + 1'b1;
    end
    always_comb begin
        if (reset_holder < 2'd2) assume (!aresetn);
    end

    // ------------------------------------------------------------------
    // Master-side AXI protocol assumptions: VALID sticky, payload stable.
    // ------------------------------------------------------------------
    always_ff @(posedge aclk) begin
        if (past_valid && aresetn) begin
            // Master 0
            if ($past(m0_awvalid) && !$past(m0_awready)) begin
                assume (m0_awvalid);
                assume (m0_awaddr == $past(m0_awaddr));
                assume (m0_awprot == $past(m0_awprot));
            end
            if ($past(m0_wvalid) && !$past(m0_wready)) begin
                assume (m0_wvalid);
                assume (m0_wdata == $past(m0_wdata));
                assume (m0_wstrb == $past(m0_wstrb));
            end
            if ($past(m0_arvalid) && !$past(m0_arready)) begin
                assume (m0_arvalid);
                assume (m0_araddr == $past(m0_araddr));
                assume (m0_arprot == $past(m0_arprot));
            end
            // Master 1
            if ($past(m1_awvalid) && !$past(m1_awready)) begin
                assume (m1_awvalid);
                assume (m1_awaddr == $past(m1_awaddr));
                assume (m1_awprot == $past(m1_awprot));
            end
            if ($past(m1_wvalid) && !$past(m1_wready)) begin
                assume (m1_wvalid);
                assume (m1_wdata == $past(m1_wdata));
                assume (m1_wstrb == $past(m1_wstrb));
            end
            if ($past(m1_arvalid) && !$past(m1_arready)) begin
                assume (m1_arvalid);
                assume (m1_araddr == $past(m1_araddr));
                assume (m1_arprot == $past(m1_arprot));
            end
        end
    end

    // ------------------------------------------------------------------
    // Slave-side: AXI protocol on the response channels + bounded
    // transaction time. The latter is the key assumption — without it
    // a hostile slave could hold busy forever and starve the other
    // master. This abstracts both slave latency and the granted master's
    // W-after-AW / response-accept behaviour into a single bound.
    // ------------------------------------------------------------------
    always_ff @(posedge aclk) begin
        if (past_valid && aresetn) begin
            if ($past(s_bvalid) && !$past(s_bready)) begin
                assume (s_bvalid);
                assume (s_bresp == $past(s_bresp));
            end
            if ($past(s_rvalid) && !$past(s_rready)) begin
                assume (s_rvalid);
                assume (s_rresp == $past(s_rresp));
                assume (s_rdata == $past(s_rdata));
            end
        end
    end

    logic [$clog2(TRANSACTION_BOUND+1)-1:0] busy_cnt;
    initial busy_cnt = '0;
    always_ff @(posedge aclk) begin
        if (!aresetn)   busy_cnt <= '0;
        else if (!busy) busy_cnt <= '0;
        else            busy_cnt <= busy_cnt + 1'b1;
    end
    always_ff @(posedge aclk) begin
        if (past_valid && aresetn) begin
            assume (busy_cnt < TRANSACTION_BOUND);
        end
    end

    // ------------------------------------------------------------------
    // Fairness — per-master "cycles waited" counters. Each counter
    // increments while its master is requesting (AW or AR valid) but
    // eff_grant points to the other side. Reset when eff_grant matches
    // or the master stops requesting. The assertion bounds wait time.
    // ------------------------------------------------------------------
    wire m0_requesting = m0_awvalid || m0_arvalid;
    wire m1_requesting = m1_awvalid || m1_arvalid;

    logic [$clog2(FAIRNESS_BOUND+1)-1:0] m0_wait_cnt;
    logic [$clog2(FAIRNESS_BOUND+1)-1:0] m1_wait_cnt;
    initial begin
        m0_wait_cnt = '0;
        m1_wait_cnt = '0;
    end
    always_ff @(posedge aclk) begin
        if (!aresetn) begin
            m0_wait_cnt <= '0;
            m1_wait_cnt <= '0;
        end else begin
            if (eff_grant == 1'b0 || !m0_requesting) m0_wait_cnt <= '0;
            else                                     m0_wait_cnt <= m0_wait_cnt + 1'b1;
            if (eff_grant == 1'b1 || !m1_requesting) m1_wait_cnt <= '0;
            else                                     m1_wait_cnt <= m1_wait_cnt + 1'b1;
        end
    end

    always_ff @(posedge aclk) begin
        if (past_valid && aresetn) begin
            assert (m0_wait_cnt < FAIRNESS_BOUND);
            assert (m1_wait_cnt < FAIRNESS_BOUND);
        end
    end

    // ------------------------------------------------------------------
    // Sanity properties — mutual exclusion and grant lock.
    // ------------------------------------------------------------------
    always_ff @(posedge aclk) begin
        if (past_valid && aresetn) begin
            // At most one master may see a ready/valid on any channel.
            assert (!(m0_awready && m1_awready));
            assert (!(m0_wready  && m1_wready));
            assert (!(m0_arready && m1_arready));
            assert (!(m0_bvalid  && m1_bvalid));
            assert (!(m0_rvalid  && m1_rvalid));

            // Grant locked while busy: arbitrage cannot change mid-transaction.
            if ($past(busy) && busy) assert (grant == $past(grant));

            // eff_grant tracks grant while busy, sel while idle.
            if (busy) assert (eff_grant == grant);
        end
    end

    // ------------------------------------------------------------------
    // Cover points — exercise the interesting fairness scenarios.
    // ------------------------------------------------------------------
    always_ff @(posedge aclk) begin
        if (past_valid && aresetn) begin
            cover (eff_grant == 1'b0 && busy);                 // m0 mid-transaction
            cover (eff_grant == 1'b1 && busy);                 // m1 mid-transaction
            cover ($past(grant) == 1'b0 && grant == 1'b1);     // grant switched 0→1
            cover ($past(grant) == 1'b1 && grant == 1'b0);     // grant switched 1→0
            cover (m0_requesting && m1_requesting && !busy);   // contention at idle
            cover (s_bvalid && s_bready);                      // write completed
            cover (s_rvalid && s_rready);                      // read completed
            cover (m0_wait_cnt >= FAIRNESS_BOUND/2);           // m0 waited non-trivially
            cover (m1_wait_cnt >= FAIRNESS_BOUND/2);           // m1 waited non-trivially
        end
    end

endmodule
