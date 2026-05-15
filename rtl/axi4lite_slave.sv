// AXI4-Lite slave: 4 x 32-bit registers at 0x00–0x0C
// REG0 = read/write, REG1 = read/write, REG2 = read-only status, REG3 = write-clears on read
module axi4lite_slave #(
    parameter ADDR_W = 32,
    parameter DATA_W = 32
)(
    input  logic                 aclk,
    input  logic                 aresetn,

    // Write address channel
    input  logic [ADDR_W-1:0]    awaddr,
    input  logic [2:0]           awprot,
    input  logic                 awvalid,
    output logic                 awready,

    // Write data channel
    input  logic [DATA_W-1:0]    wdata,
    input  logic [DATA_W/8-1:0]  wstrb,
    input  logic                 wvalid,
    output logic                 wready,

    // Write response channel
    output logic [1:0]           bresp,
    output logic                 bvalid,
    input  logic                 bready,

    // Read address channel
    input  logic [ADDR_W-1:0]    araddr,
    input  logic [2:0]           arprot,
    input  logic                 arvalid,
    output logic                 arready,

    // Read data channel
    output logic [DATA_W-1:0]    rdata,
    output logic [1:0]           rresp,
    output logic                 rvalid,
    input  logic                 rready
);

    localparam OKAY   = 2'b00;
    localparam SLVERR = 2'b10;

    logic [DATA_W-1:0] reg0, reg1, reg2_ro, reg3_w1c;

    // Write path
    logic aw_latched;
    logic [ADDR_W-1:0] aw_addr_lat;

    always_ff @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            awready     <= 1'b1;
            wready      <= 1'b1;
            bvalid      <= 1'b0;
            bresp       <= OKAY;
            aw_latched  <= 1'b0;
            aw_addr_lat <= '0;
            reg0        <= '0;
            reg1        <= '0;
            reg2_ro     <= 32'hDEAD_BEEF;
            reg3_w1c    <= 32'hFFFF_FFFF;
        end else begin
            // Accept address
            if (awvalid && awready) begin
                aw_addr_lat <= awaddr;
                aw_latched  <= 1'b1;
                awready     <= 1'b0;
            end

            // Accept data and write
            if (wvalid && wready && aw_latched) begin
                wready     <= 1'b0;
                aw_latched <= 1'b0;
                awready    <= 1'b1;

                case (aw_addr_lat[3:2])
                    2'd0: for (int i=0;i<DATA_W/8;i++) if (wstrb[i]) reg0[i*8+:8] <= wdata[i*8+:8];
                    2'd1: for (int i=0;i<DATA_W/8;i++) if (wstrb[i]) reg1[i*8+:8] <= wdata[i*8+:8];
                    2'd2: /* read-only, ignore */ ;
                    2'd3: for (int i=0;i<DATA_W/8;i++) if (wstrb[i]) reg3_w1c[i*8+:8] <= reg3_w1c[i*8+:8] & ~wdata[i*8+:8];
                endcase

                bvalid <= 1'b1;
                bresp  <= OKAY;
            end else if (!aw_latched) begin
                wready <= 1'b1;
            end

            if (bvalid && bready) begin
                bvalid <= 1'b0;
            end
        end
    end

    // Read path
    always_ff @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            arready <= 1'b1;
            rvalid  <= 1'b0;
            rdata   <= '0;
            rresp   <= OKAY;
        end else begin
            if (arvalid && arready) begin
                arready <= 1'b0;
                rvalid  <= 1'b1;
                rresp   <= OKAY;
                case (araddr[3:2])
                    2'd0: rdata <= reg0;
                    2'd1: rdata <= reg1;
                    2'd2: rdata <= reg2_ro;
                    2'd3: begin
                        rdata    <= reg3_w1c;
                        reg3_w1c <= '0;  // clear on read
                    end
                    default: begin rdata <= '0; rresp <= SLVERR; end
                endcase
            end

            if (rvalid && rready) begin
                rvalid  <= 1'b0;
                arready <= 1'b1;
            end
        end
    end

endmodule
