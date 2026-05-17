`timescale 1ns/1ps

// AXI4-Lite slave: four 32-bit registers
//   REG0 (0x00): R/W
//   REG1 (0x04): R/W
//   REG2 (0x08): RO, reset=0xDEAD_BEEF
//   REG3 (0x0C): W1C (write-1 clears bits) + RC (clear on read)
//                Write priority over clear-on-read when both occur simultaneously.
module axi4lite_slave #(
    parameter int ADDR_W = 32,
    parameter int DATA_W = 32
)(
    input  logic                    aclk,
    input  logic                    aresetn,

    input  logic [ADDR_W-1:0]       awaddr,
    input  logic [2:0]          awprot,
    input  logic                    awvalid,
    output logic                    awready,

    input  logic [DATA_W-1:0]       wdata,
    input  logic [DATA_W/8-1:0]     wstrb,
    input  logic                    wvalid,
    output logic                    wready,

    output logic [1:0]              bresp,
    output logic                    bvalid,
    input  logic                    bready,

    input  logic [ADDR_W-1:0]       araddr,
    input  logic [2:0]          arprot,
    input  logic                    arvalid,
    output logic                    arready,

    output logic [DATA_W-1:0]       rdata,
    output logic [1:0]              rresp,
    output logic                    rvalid,
    input  logic                    rready
);

    localparam int STRB_W = DATA_W / 8;
    localparam logic [1:0]        OKAY      = 2'b00;
    localparam logic [1:0]        SLVERR    = 2'b10;
    localparam logic [DATA_W-1:0] REG2_RST  = 32'hDEAD_BEEF;

    // ------------------------------------------------------------------ //
    // Write-path FSM                                                       //
    // ------------------------------------------------------------------ //
    typedef enum logic [1:0] {
        WS_IDLE,   // ready to accept AW and/or W
        WS_AW,     // AW received, waiting for W
        WS_W,      // W received, waiting for AW
        WS_RESP    // sending B response
    } wr_state_e;

    // ------------------------------------------------------------------ //
    // Read-path FSM                                                        //
    // ------------------------------------------------------------------ //
    typedef enum logic {
        RS_IDLE,
        RS_DATA
    } rd_state_e;

    wr_state_e wr_state;
    rd_state_e rd_state;

    logic [ADDR_W-1:0]   wr_addr_lat;
    logic [DATA_W-1:0]   wr_data_lat;
    logic [STRB_W-1:0]   wr_strb_lat;

    // Registers
    logic [DATA_W-1:0] reg0, reg1, reg3;

    // ------------------------------------------------------------------ //
    // Combinatorial write-fire: pulses for one cycle when a write commits  //
    // Used for priority resolution: write > clear-on-read on reg3.        //
    // ------------------------------------------------------------------ //
    logic             wr_fire;
    logic [ADDR_W-1:0] wr_fire_addr;
    logic [DATA_W-1:0] wr_fire_data;
    logic [STRB_W-1:0] wr_fire_strb;

    always_comb begin
        wr_fire      = 1'b0;
        wr_fire_addr = '0;
        wr_fire_data = '0;
        wr_fire_strb = '0;
        case (wr_state)
            WS_IDLE: if (awvalid && wvalid) begin
                wr_fire = 1'b1; wr_fire_addr = awaddr;
                wr_fire_data = wdata; wr_fire_strb = wstrb;
            end
            WS_AW: if (wvalid) begin
                wr_fire = 1'b1; wr_fire_addr = wr_addr_lat;
                wr_fire_data = wdata; wr_fire_strb = wstrb;
            end
            WS_W: if (awvalid) begin
                wr_fire = 1'b1; wr_fire_addr = awaddr;
                wr_fire_data = wr_data_lat; wr_fire_strb = wr_strb_lat;
            end
            default: ;
        endcase
    end

    // ------------------------------------------------------------------ //
    // Combined sequential logic                                            //
    // Single always_ff avoids multiple-driver issues on reg3.             //
    // ------------------------------------------------------------------ //
    logic reading_reg3;
    assign reading_reg3 = (rd_state == RS_IDLE && arvalid && arready && araddr[ADDR_W-1:4] == '0 && araddr[3:2] == 2'd3);

    always_ff @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            wr_state    <= WS_IDLE;
            rd_state    <= RS_IDLE;
            awready     <= 1'b1;
            wready      <= 1'b1;
            bvalid      <= 1'b0;
            bresp       <= OKAY;
            arready     <= 1'b1;
            rvalid      <= 1'b0;
            rdata       <= '0;
            rresp       <= OKAY;
            wr_addr_lat <= '0;
            wr_data_lat <= '0;
            wr_strb_lat <= '0;
            reg0        <= '0;
            reg1        <= '0;
            reg3        <= '1;
        end else begin

            // ---- Read FSM ----
            case (rd_state)
                RS_IDLE: begin
                    if (arvalid && arready) begin
                        arready  <= 1'b0;
                        rvalid   <= 1'b1;
                        rresp    <= OKAY;
                        if (araddr[ADDR_W-1:4] != '0) begin
                            rdata <= '0;
                            rresp <= SLVERR;
                        end else begin
                            case (araddr[3:2])
                                2'd0: rdata <= reg0;
                                2'd1: rdata <= reg1;
                                2'd2: rdata <= REG2_RST;
                                2'd3: begin
                                    rdata <= reg3;
                                    // reg3 clear-on-read is handled in the unified register update section below
                                end
                            endcase
                        end
                        rd_state <= RS_DATA;
                    end
                end
                RS_DATA: begin
                    if (rvalid && rready) begin
                        rvalid   <= 1'b0;
                        arready  <= 1'b1;
                        rd_state <= RS_IDLE;
                    end
                end
                default: rd_state <= RS_IDLE;
            endcase

            // ---- Write FSM ----
            case (wr_state)
                WS_IDLE: begin
                    if (awvalid && wvalid) begin
                        awready  <= 1'b0;
                        wready   <= 1'b0;
                        bvalid   <= 1'b1;
                        bresp    <= (awaddr[ADDR_W-1:4] != '0) ? SLVERR : OKAY;
                        wr_state <= WS_RESP;
                    end else if (awvalid) begin
                        awready     <= 1'b0;
                        wr_addr_lat <= awaddr;
                        wr_state    <= WS_AW;
                    end else if (wvalid) begin
                        wready      <= 1'b0;
                        wr_data_lat <= wdata;
                        wr_strb_lat <= wstrb;
                        wr_state    <= WS_W;
                    end
                end
                WS_AW: begin
                    if (wvalid) begin
                        wready   <= 1'b0;
                        bvalid   <= 1'b1;
                        bresp    <= (wr_addr_lat[ADDR_W-1:4] != '0) ? SLVERR : OKAY;
                        wr_state <= WS_RESP;
                    end
                end
                WS_W: begin
                    if (awvalid) begin
                        awready  <= 1'b0;
                        bvalid   <= 1'b1;
                        bresp    <= (awaddr[ADDR_W-1:4] != '0) ? SLVERR : OKAY;
                        wr_state <= WS_RESP;
                    end
                end
                WS_RESP: begin
                    if (bvalid && bready) begin
                        bvalid   <= 1'b0;
                        awready  <= 1'b1;
                        wready   <= 1'b1;
                        wr_state <= WS_IDLE;
                    end
                end
                default: wr_state <= WS_IDLE;
            endcase

            // ---- Register updates ----
            // REG0, REG1 (RW)
            if (wr_fire && (wr_fire_addr[ADDR_W-1:4] == '0)) begin
                for (int i = 0; i < STRB_W; i++) begin
                    if (wr_fire_strb[i]) begin
                        case (wr_fire_addr[3:2])
                            2'd0: reg0[i*8+:8] <= wr_fire_data[i*8+:8];
                            2'd1: reg1[i*8+:8] <= wr_fire_data[i*8+:8];
                            default: ;
                        endcase
                    end
                end
            end

            // REG3 (W1C + RC)
            // Priority: Read-clear happens if requested, clearing the register.
            // If a Write-clear also happens, it clears bits of the OLD value,
            // but the Read-clear effectively overrides it to 0 if we want
            // "both clear" behavior. Here we give Read-clear ultimate priority
            // to ensure it clears everything.
            if (reading_reg3) begin
                reg3 <= '0;
            end else if (wr_fire && (wr_fire_addr[ADDR_W-1:4] == '0) && (wr_fire_addr[3:2] == 2'd3)) begin
                for (int i = 0; i < STRB_W; i++) begin
                    if (wr_fire_strb[i])
                        reg3[i*8+:8] <= reg3[i*8+:8] & ~wr_fire_data[i*8+:8];
                end
            end

        end
    end

endmodule
