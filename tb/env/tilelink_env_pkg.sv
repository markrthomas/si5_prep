`ifndef TILELINK_ENV_PKG_SV
`define TILELINK_ENV_PKG_SV

package tilelink_env_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tilelink_cfg_pkg::*;
    import tilelink_agent_pkg::*;

    // ================================================================== //
    // Reference model — replays writes to a shadow of the AXI4-Lite      //
    // register file and predicts the bridge's d_denied for each beat.    //
    // The bridge is transparent (no transformation), so the predicted    //
    // response equals what the underlying axi4lite_slave would return.   //
    // ================================================================== //
    class tilelink_scoreboard extends uvm_subscriber #(tilelink_seq_item);
        `uvm_component_utils(tilelink_scoreboard)

        bit [31:0] reg_shadow [4];   // REG0..REG3

        int unsigned checks = 0;
        int unsigned errors = 0;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            reg_shadow[0] = 32'h0;
            reg_shadow[1] = 32'h0;
            reg_shadow[2] = 32'hDEAD_BEEF; // REG2 RO reset value
            reg_shadow[3] = 32'hFFFF_FFFF; // REG3 reset to all-1s (W1C)
        endfunction

        function void write(tilelink_seq_item t);
            bit       expect_denied;
            bit [1:0] idx;
            bit [31:0] expect_data;

            checks++;

            // Decide denial expectation: bridge's pre-AXI denial covers
            // opcode/param/size/alignment. Out-of-range address surfaces
            // as SLVERR from the slave → d_denied on the bridge.
            expect_denied =
                  !(t.opcode inside {TLA_PUT_FULL, TLA_PUT_PARTIAL, TLA_GET})
                || (t.param != 3'd0)
                || (t.size  >  3'd2)
                || (t.addr[1:0] != 2'b00)
                || (t.addr[31:4] != 28'h0);

            if (t.resp_denied !== expect_denied) begin
                errors++;
                `uvm_error("SB", $sformatf(
                    "denied mismatch: got=%0d expected=%0d  %s",
                    t.resp_denied, expect_denied, t.convert2string()))
                return;
            end

            // For accepted Get's, check returned data matches shadow.
            if (!t.resp_denied && t.opcode == TLA_GET) begin
                idx = t.addr[3:2];
                expect_data = reg_shadow[idx];
                if (t.resp_data !== expect_data) begin
                    errors++;
                    `uvm_error("SB", $sformatf(
                        "Get data mismatch @0x%08h: got=0x%08h expected=0x%08h",
                        t.addr, t.resp_data, expect_data))
                end
                // Clear-on-read on REG3 (matches DUT priority: RC > W1C).
                if (idx == 2'd3) reg_shadow[3] = 32'h0;
            end

            // For accepted Put*, update shadow (modeling DUT register policy).
            if (!t.resp_denied && (t.opcode == TLA_PUT_FULL ||
                                   t.opcode == TLA_PUT_PARTIAL)) begin
                idx = t.addr[3:2];
                case (idx)
                    2'd0, 2'd1: begin
                        for (int i = 0; i < 4; i++)
                            if (t.mask[i])
                                reg_shadow[idx][i*8+:8] = t.data[i*8+:8];
                    end
                    2'd2: ; // REG2 is RO — writes silently ignored
                    2'd3: begin
                        // W1C — clear bits where (mask & data) == 1
                        for (int i = 0; i < 4; i++)
                            if (t.mask[i])
                                reg_shadow[3][i*8+:8] = reg_shadow[3][i*8+:8] & ~t.data[i*8+:8];
                    end
                endcase
            end
        endfunction

        function void report_phase(uvm_phase phase);
            if (errors > 0)
                `uvm_error("SB", $sformatf("Scoreboard: %0d errors over %0d checks",
                    errors, checks))
            else
                `uvm_info("SB", $sformatf("Scoreboard: %0d checks PASSED", checks), UVM_NONE)
        endfunction
    endclass

    // ================================================================== //
    // Functional coverage                                                 //
    // ================================================================== //
    class tilelink_coverage extends uvm_subscriber #(tilelink_seq_item);
        `uvm_component_utils(tilelink_coverage)

        tilelink_seq_item ti;

        covergroup tl_cg with function sample(
            tl_a_op_e op, bit [1:0] addr_idx, bit [3:0] mask,
            bit denied, bit [3:0] source);
            option.per_instance = 1;
            cp_op:     coverpoint op {
                bins put_full    = {TLA_PUT_FULL};
                bins put_partial = {TLA_PUT_PARTIAL};
                bins get         = {TLA_GET};
                bins illegal     = default;
            }
            cp_addr:   coverpoint addr_idx {
                bins reg0 = {2'd0}; bins reg1 = {2'd1};
                bins reg2 = {2'd2}; bins reg3 = {2'd3};
            }
            cp_mask:   coverpoint mask {
                bins full = {4'hF}; bins partial = {[4'h1:4'hE]};
                bins zero = {4'h0};
            }
            cp_denied: coverpoint denied { bins ok = {0}; bins denied = {1}; }
            cp_source: coverpoint source {
                bins low  = {[4'h0:4'h3]};
                bins mid  = {[4'h4:4'hB]};
                bins high = {[4'hC:4'hF]};
            }
            cx_op_addr:    cross cp_op, cp_addr;
            cx_op_denied:  cross cp_op, cp_denied;
        endgroup

        function new(string name, uvm_component parent);
            super.new(name, parent);
            tl_cg = new();
        endfunction

        function void write(tilelink_seq_item t);
            ti = t;
            tl_cg.sample(t.opcode, t.addr[3:2], t.mask, t.resp_denied, t.source);
        endfunction

        function void extract_phase(uvm_phase phase);
            `uvm_info("COV", $sformatf("TL coverage: %.1f%%",
                tl_cg.get_inst_coverage()), UVM_NONE)
        endfunction
    endclass

    // ================================================================== //
    // Environment                                                         //
    // ================================================================== //
    class tilelink_env extends uvm_env;
        `uvm_component_utils(tilelink_env)

        tilelink_agent      agent;
        tilelink_scoreboard sb;
        tilelink_coverage   cov;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            tilelink_agent_cfg env_cfg;
            super.build_phase(phase);
            if (!uvm_config_db #(tilelink_agent_cfg)::get(this, "agent", "cfg", env_cfg))
                env_cfg = tilelink_agent_cfg::type_id::create("env_cfg_default");

            agent = tilelink_agent::type_id::create("agent", this);
            sb    = tilelink_scoreboard::type_id::create("sb", this);
            if (env_cfg.has_coverage)
                cov = tilelink_coverage::type_id::create("cov", this);
        endfunction

        function void connect_phase(uvm_phase phase);
            agent.ap.connect(sb.analysis_export);
            if (cov != null) agent.ap.connect(cov.analysis_export);
        endfunction
    endclass

endpackage
`endif
