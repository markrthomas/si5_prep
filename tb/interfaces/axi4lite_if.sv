interface axi4lite_if #(
    parameter ADDR_W = 32,
    parameter DATA_W = 32
)(
    input logic aclk,
    input logic aresetn
);

    logic [ADDR_W-1:0]    awaddr;
    logic [2:0]           awprot;
    logic                 awvalid;
    logic                 awready;

    logic [DATA_W-1:0]    wdata;
    logic [DATA_W/8-1:0]  wstrb;
    logic                 wvalid;
    logic                 wready;

    logic [1:0]           bresp;
    logic                 bvalid;
    logic                 bready;

    logic [ADDR_W-1:0]    araddr;
    logic [2:0]           arprot;
    logic                 arvalid;
    logic                 arready;

    logic [DATA_W-1:0]    rdata;
    logic [1:0]           rresp;
    logic                 rvalid;
    logic                 rready;

    clocking driver_cb @(posedge aclk);
        default input #1step output #1;
        output awaddr, awprot, awvalid;
        input  awready;
        output wdata, wstrb, wvalid;
        input  wready;
        input  bresp, bvalid;
        output bready;
        output araddr, arprot, arvalid;
        input  arready;
        input  rdata, rresp, rvalid;
        output rready;
    endclocking

    clocking monitor_cb @(posedge aclk);
        default input #1step;
        input awaddr, awprot, awvalid, awready;
        input wdata, wstrb, wvalid, wready;
        input bresp, bvalid, bready;
        input araddr, arprot, arvalid, arready;
        input rdata, rresp, rvalid, rready;
    endclocking

    modport driver_mp  (clocking driver_cb,  input aclk, aresetn);
    modport monitor_mp (clocking monitor_cb, input aclk, aresetn);

endinterface
