// Round-robin 2-to-1 AXI4-Lite arbiter.
// Grants one master at a time; holds grant until the B or R handshake
// completes; then switches preference to the other master if it has a
// pending request (round-robin).
module axi4lite_arbiter #(
    parameter int ADDR_W = 32,
    parameter int DATA_W = 32
)(
    input  logic                    aclk,
    input  logic                    aresetn,

    // ── Master 0 (active agent 0) ─────────────────────────────────
    input  logic [ADDR_W-1:0]       m0_awaddr,
    input  logic [2:0]              m0_awprot,
    input  logic                    m0_awvalid,
    output logic                    m0_awready,
    input  logic [DATA_W-1:0]       m0_wdata,
    input  logic [DATA_W/8-1:0]     m0_wstrb,
    input  logic                    m0_wvalid,
    output logic                    m0_wready,
    output logic [1:0]              m0_bresp,
    output logic                    m0_bvalid,
    input  logic                    m0_bready,
    input  logic [ADDR_W-1:0]       m0_araddr,
    input  logic [2:0]              m0_arprot,
    input  logic                    m0_arvalid,
    output logic                    m0_arready,
    output logic [DATA_W-1:0]       m0_rdata,
    output logic [1:0]              m0_rresp,
    output logic                    m0_rvalid,
    input  logic                    m0_rready,

    // ── Master 1 (active agent 1) ─────────────────────────────────
    input  logic [ADDR_W-1:0]       m1_awaddr,
    input  logic [2:0]              m1_awprot,
    input  logic                    m1_awvalid,
    output logic                    m1_awready,
    input  logic [DATA_W-1:0]       m1_wdata,
    input  logic [DATA_W/8-1:0]     m1_wstrb,
    input  logic                    m1_wvalid,
    output logic                    m1_wready,
    output logic [1:0]              m1_bresp,
    output logic                    m1_bvalid,
    input  logic                    m1_bready,
    input  logic [ADDR_W-1:0]       m1_araddr,
    input  logic [2:0]              m1_arprot,
    input  logic                    m1_arvalid,
    output logic                    m1_arready,
    output logic [DATA_W-1:0]       m1_rdata,
    output logic [1:0]              m1_rresp,
    output logic                    m1_rvalid,
    input  logic                    m1_rready,

    // ── Slave port → DUT ──────────────────────────────────────────
    output logic [ADDR_W-1:0]       s_awaddr,
    output logic [2:0]              s_awprot,
    output logic                    s_awvalid,
    input  logic                    s_awready,
    output logic [DATA_W-1:0]       s_wdata,
    output logic [DATA_W/8-1:0]     s_wstrb,
    output logic                    s_wvalid,
    input  logic                    s_wready,
    input  logic [1:0]              s_bresp,
    input  logic                    s_bvalid,
    output logic                    s_bready,
    output logic [ADDR_W-1:0]       s_araddr,
    output logic [2:0]              s_arprot,
    output logic                    s_arvalid,
    input  logic                    s_arready,
    input  logic [DATA_W-1:0]       s_rdata,
    input  logic [1:0]              s_rresp,
    input  logic                    s_rvalid,
    output logic                    s_rready
);

    // ── Arbitration state ─────────────────────────────────────────
    // busy: a transaction is in flight (AW/AR accepted, B/R not yet given)
    // grant: which master owns the bus (0 or 1); stable during busy
    // last_grant: after each transaction, records who just went — used for RR
    logic busy;
    logic grant;
    logic last_grant;

    // Round-robin selection: when idle, prefer the master that did NOT go last.
    // Fall back to the same master if only it is requesting.
    logic sel;
    always_comb begin
        if (last_grant == 1'b0)
            sel = (m1_awvalid || m1_arvalid) ? 1'b1 : 1'b0;
        else
            sel = (m0_awvalid || m0_arvalid) ? 1'b0 : 1'b1;
    end

    // Effective grant: locked in when busy, round-robin sel when idle
    logic eff_grant;
    assign eff_grant = busy ? grant : sel;

    always_ff @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            busy       <= 1'b0;
            grant      <= 1'b0;
            last_grant <= 1'b0;
        end else if (!busy) begin
            if (m0_awvalid || m0_arvalid || m1_awvalid || m1_arvalid) begin
                busy  <= 1'b1;
                grant <= sel;   // lock in the round-robin choice
            end
        end else begin
            if ((s_bvalid && s_bready) || (s_rvalid && s_rready)) begin
                busy       <= 1'b0;
                last_grant <= grant;  // advance RR pointer
            end
        end
    end

    // ── Forward path: master → slave (muxed on eff_grant) ────────
    assign s_awaddr  = eff_grant ? m1_awaddr  : m0_awaddr;
    assign s_awprot  = eff_grant ? m1_awprot  : m0_awprot;
    assign s_awvalid = eff_grant ? m1_awvalid : m0_awvalid;
    assign s_wdata   = eff_grant ? m1_wdata   : m0_wdata;
    assign s_wstrb   = eff_grant ? m1_wstrb   : m0_wstrb;
    assign s_wvalid  = eff_grant ? m1_wvalid  : m0_wvalid;
    assign s_araddr  = eff_grant ? m1_araddr  : m0_araddr;
    assign s_arprot  = eff_grant ? m1_arprot  : m0_arprot;
    assign s_arvalid = eff_grant ? m1_arvalid : m0_arvalid;
    assign s_bready  = eff_grant ? m1_bready  : m0_bready;
    assign s_rready  = eff_grant ? m1_rready  : m0_rready;

    // ── Backward path: slave → master (demuxed on eff_grant) ─────
    // Ready signals: only granted master sees ready
    assign m0_awready = (!eff_grant) & s_awready;
    assign m1_awready =   eff_grant  & s_awready;
    assign m0_wready  = (!eff_grant) & s_wready;
    assign m1_wready  =   eff_grant  & s_wready;
    assign m0_arready = (!eff_grant) & s_arready;
    assign m1_arready =   eff_grant  & s_arready;

    // B/R channels: gate valid to granted master (use registered grant to be stable)
    assign m0_bvalid = (!grant) & s_bvalid & busy;
    assign m1_bvalid =   grant  & s_bvalid & busy;
    assign m0_bresp  = s_bresp;
    assign m1_bresp  = s_bresp;

    assign m0_rvalid = (!grant) & s_rvalid & busy;
    assign m1_rvalid =   grant  & s_rvalid & busy;
    assign m0_rdata  = s_rdata;
    assign m1_rdata  = s_rdata;
    assign m0_rresp  = s_rresp;
    assign m1_rresp  = s_rresp;

endmodule
