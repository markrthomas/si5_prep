`ifndef AXI4LITE_ENV_PKG_SV
`define AXI4LITE_ENV_PKG_SV

package axi4lite_env_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import axi4lite_agent_pkg::*;

    // ------------------------------------------------------------------ //
    // Register model (simple shadow)
    // ------------------------------------------------------------------ //
    typedef struct {
        logic [31:0] reg0;
        logic [31:0] reg1;
        logic [31:0] reg2_ro;   // read-only: always 0xDEAD_BEEF
        logic [31:0] reg3_w1c;  // write-1-clears, clears on read
    } reg_model_t;

    // ------------------------------------------------------------------ //
    // Scoreboard
    // ------------------------------------------------------------------ //
    class axi4lite_scoreboard extends uvm_scoreboard;
        `uvm_component_utils(axi4lite_scoreboard)

        uvm_analysis_imp #(axi4lite_seq_item, axi4lite_scoreboard) analysis_export;

        reg_model_t shadow;
        int unsigned pass_count;
        int unsigned fail_count;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            analysis_export = new("analysis_export", this);
            shadow.reg0     = '0;
            shadow.reg1     = '0;
            shadow.reg2_ro  = 32'hDEAD_BEEF;
            shadow.reg3_w1c = 32'hFFFF_FFFF;
        endfunction

        function void write(axi4lite_seq_item item);
            if (item.access == UVM_WRITE)
                process_write(item);
            else
                process_read(item);
        endfunction

        function void process_write(axi4lite_seq_item item);
            if (item.resp !== 2'b00) begin
                `uvm_error("SB", $sformatf("Write to 0x%0h got unexpected resp=0x%0h", item.addr, item.resp))
                fail_count++;
                return;
            end
            case (item.addr[3:2])
                2'd0: apply_strb(shadow.reg0, item.data, item.strb);
                2'd1: apply_strb(shadow.reg1, item.data, item.strb);
                2'd2: ; // ignore writes to RO
                2'd3: for (int i=0;i<4;i++)
                          if (item.strb[i]) shadow.reg3_w1c[i*8+:8] &= ~item.data[i*8+:8];
            endcase
            `uvm_info("SB", $sformatf("WR addr=0x%0h data=0x%08h PASS", item.addr, item.data), UVM_HIGH)
            pass_count++;
        endfunction

        function void process_read(axi4lite_seq_item item);
            logic [31:0] expected;
            case (item.addr[3:2])
                2'd0: expected = shadow.reg0;
                2'd1: expected = shadow.reg1;
                2'd2: expected = shadow.reg2_ro;
                2'd3: begin expected = shadow.reg3_w1c; shadow.reg3_w1c = '0; end
                default: expected = '0;
            endcase

            if (item.data !== expected) begin
                `uvm_error("SB", $sformatf(
                    "RD addr=0x%0h expected=0x%08h got=0x%08h FAIL",
                    item.addr, expected, item.data))
                fail_count++;
            end else begin
                `uvm_info("SB", $sformatf("RD addr=0x%0h data=0x%08h PASS", item.addr, item.data), UVM_HIGH)
                pass_count++;
            end
        endfunction

        function void apply_strb(ref logic [31:0] reg_val, input logic [31:0] data, input logic [3:0] strb);
            for (int i = 0; i < 4; i++)
                if (strb[i]) reg_val[i*8+:8] = data[i*8+:8];
        endfunction

        function void report_phase(uvm_phase phase);
            `uvm_info("SB", $sformatf("SCOREBOARD SUMMARY: PASS=%0d  FAIL=%0d",
                pass_count, fail_count), UVM_NONE)
            if (fail_count > 0)
                `uvm_error("SB", "SCOREBOARD: TEST FAILED")
        endfunction
    endclass

    // ------------------------------------------------------------------ //
    // Coverage
    // ------------------------------------------------------------------ //
    class axi4lite_coverage extends uvm_subscriber #(axi4lite_seq_item);
        `uvm_component_utils(axi4lite_coverage)

        axi4lite_seq_item item;

        covergroup axi4lite_cg;
            cp_access: coverpoint item.access {
                bins wr = {UVM_WRITE};
                bins rd = {UVM_READ};
            }
            cp_addr: coverpoint item.addr[3:2] {
                bins reg0 = {2'd0};
                bins reg1 = {2'd1};
                bins reg2 = {2'd2};
                bins reg3 = {2'd3};
            }
            cp_strb: coverpoint item.strb {
                bins full   = {4'hF};
                bins byte0  = {4'h1};
                bins byte1  = {4'h2};
                bins byte2  = {4'h4};
                bins byte3  = {4'h8};
                bins others = default;
            }
            cp_resp: coverpoint item.resp {
                bins okay   = {2'b00};
                bins slverr = {2'b10};
            }
            cx_access_addr: cross cp_access, cp_addr;
        endgroup

        function new(string name, uvm_component parent);
            super.new(name, parent);
            axi4lite_cg = new();
        endfunction

        function void write(axi4lite_seq_item t);
            item = t;
            axi4lite_cg.sample();
        endfunction
    endclass

    // ------------------------------------------------------------------ //
    // Environment
    // ------------------------------------------------------------------ //
    class axi4lite_env extends uvm_env;
        `uvm_component_utils(axi4lite_env)

        axi4lite_agent      agent;
        axi4lite_scoreboard sb;
        axi4lite_coverage   cov;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            agent = axi4lite_agent::type_id::create("agent", this);
            sb    = axi4lite_scoreboard::type_id::create("sb", this);
            cov   = axi4lite_coverage::type_id::create("cov", this);
        endfunction

        function void connect_phase(uvm_phase phase);
            agent.ap.connect(sb.analysis_export);
            agent.ap.connect(cov.analysis_export);
        endfunction
    endclass

endpackage
`endif
