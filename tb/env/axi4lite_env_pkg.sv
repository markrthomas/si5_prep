`ifndef AXI4LITE_ENV_PKG_SV
`define AXI4LITE_ENV_PKG_SV

package axi4lite_env_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import axi4lite_cfg_pkg::*;
    import axi4lite_agent_pkg::*;
    import axi4lite_ral_pkg::*;

    // ================================================================== //
    // Concrete error-injection callback                                    //
    // Registered on the driver by axi4lite_callback_test.                //
    // ================================================================== //
    class axi4lite_err_inject_cbs extends axi4lite_drv_cbs;
        `uvm_object_utils(axi4lite_err_inject_cbs)

        int unsigned inject_pct = 20;   // percent chance of injecting delay
        semaphore    throttle;           // demonstrates SV semaphore

        function new(string name = "axi4lite_err_inject_cbs");
            super.new(name);
            throttle = new(1);
        endfunction

        virtual task pre_drive(axi4lite_seq_item item);
            // Probabilistic extra delay injection using rand_mode to temporarily
            // unlock the inject_delay constraint
            if ($urandom_range(99) < inject_pct) begin
                throttle.get(1);
                item.inject_delay.rand_mode(0);
                item.inject_delay = $urandom_range(1, 8);
                `uvm_info("CB", $sformatf("Injecting delay=%0d on %s",
                    item.inject_delay, item.convert2string()), UVM_HIGH)
                throttle.put(1);
            end
        endtask
    endclass

    // ================================================================== //
    // Report catcher — counts UVM_ERRORs and suppresses repeated messages //
    // ================================================================== //
    class axi4lite_report_catcher extends uvm_report_catcher;
        `uvm_object_utils(axi4lite_report_catcher)

        int unsigned error_count   = 0;
        int unsigned max_errors    = 10;
        string       last_message  = "";

        function new(string name = "axi4lite_report_catcher");
            super.new(name);
        endfunction

        function action_e catch();
            if (get_severity() == UVM_ERROR) begin
                error_count++;
                if (get_message() == last_message) begin
                    // Suppress duplicate consecutive errors to reduce noise
                    set_severity(UVM_INFO);
                    set_verbosity(UVM_HIGH);
                end
                last_message = get_message();
                if (error_count > max_errors) begin
                    `uvm_fatal("CATCHER",
                        $sformatf("Error limit %0d exceeded — aborting", max_errors))
                end
            end
            return THROW;
        endfunction
    endclass

    // ================================================================== //
    // Virtual sequencer — holds handles to real sequencers                //
    // ================================================================== //
    class axi4lite_vsequencer extends uvm_sequencer;
        `uvm_component_utils(axi4lite_vsequencer)
        // Handle to the AXI4-Lite agent sequencer (set in env connect_phase)
        uvm_sequencer #(axi4lite_seq_item) axi_sqr;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
    endclass

    // ================================================================== //
    // Scoreboard — uses uvm_tlm_analysis_fifo for decoupled analysis      //
    // ================================================================== //
    class axi4lite_scoreboard extends uvm_scoreboard;
        `uvm_component_utils(axi4lite_scoreboard)

        // TLM analysis FIFO: monitor writes in, scoreboard reads out
        uvm_tlm_analysis_fifo #(axi4lite_seq_item) analysis_fifo;
        uvm_analysis_export    #(axi4lite_seq_item) analysis_export;

        // DPI import for golden model comparison
        import "DPI-C" function void         dpi_reg_reset();
        import "DPI-C" function void         dpi_reg_write(int unsigned reg_idx,
                                                            int unsigned data,
                                                            int unsigned strb);
        import "DPI-C" function int unsigned dpi_check_read(int unsigned reg_idx,
                                                             int unsigned actual);

        // Shadow register model (for local predict, independent of DPI)
        logic [31:0] shadow[4];
        localparam logic [31:0] REG2_INIT = 32'hDEAD_BEEF;
        localparam logic [31:0] REG3_INIT = 32'hFFFF_FFFF;

        int unsigned pass_count = 0;
        int unsigned fail_count = 0;

        // Associative array: tracks in-flight transaction IDs for debug
        string txn_log[string];

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            analysis_fifo   = new("analysis_fifo", this);
            analysis_export = analysis_fifo.analysis_export;
            shadow_reset();
            dpi_reg_reset();
        endfunction

        function void shadow_reset();
            shadow[0] = '0;
            shadow[1] = '0;
            shadow[2] = REG2_INIT;
            shadow[3] = REG3_INIT;
        endfunction

        // Drain the FIFO in a background thread during run_phase
        task run_phase(uvm_phase phase);
            axi4lite_seq_item item;
            forever begin
                analysis_fifo.get(item);
                if (item.access == UVM_WRITE)
                    check_write(item);
                else
                    check_read(item);
            end
        endtask

        function void check_write(axi4lite_seq_item item);
            string key;
            if (item.resp !== 2'b00) begin
                `uvm_error("SB", $sformatf("WR 0x%h: unexpected resp=0x%h",
                    item.addr, item.resp))
                fail_count++;
                return;
            end
            apply_shadow_write(item);
            dpi_reg_write(item.addr[3:2], item.data, item.strb);
            key = $sformatf("wr_%0t", $time);
            txn_log[key] = item.convert2string();
            `uvm_info("SB", {"WR PASS: ", item.convert2string()}, UVM_HIGH)
            pass_count++;
        endfunction

        function void check_read(axi4lite_seq_item item);
            logic [31:0] expected;
            int ok;
            case (item.addr[3:2])
                2'd0: expected = shadow[0];
                2'd1: expected = shadow[1];
                2'd2: expected = shadow[2];
                2'd3: begin expected = shadow[3]; shadow[3] = '0; end
                default: expected = '0;
            endcase

            if (item.data !== expected) begin
                `uvm_error("SB", $sformatf(
                    "RD 0x%h: expected=0x%08h actual=0x%08h",
                    item.addr, expected, item.data))
                fail_count++;
            end else begin
                // Cross-check with DPI golden model
                ok = dpi_check_read(item.addr[3:2], item.data);
                if (!ok) begin
                    `uvm_error("SB", $sformatf("DPI mismatch on RD 0x%h", item.addr))
                    fail_count++;
                end else begin
                    `uvm_info("SB", {"RD PASS: ", item.convert2string()}, UVM_HIGH)
                    pass_count++;
                end
            end
        endfunction

        function void apply_shadow_write(axi4lite_seq_item item);
            for (int i = 0; i < 4; i++) begin
                if (item.strb[i]) begin
                    case (item.addr[3:2])
                        2'd0: shadow[0][i*8+:8] = item.data[i*8+:8];
                        2'd1: shadow[1][i*8+:8] = item.data[i*8+:8];
                        2'd2: ;  // RO
                        2'd3: shadow[3][i*8+:8] &= ~item.data[i*8+:8];
                    endcase
                end
            end
        endfunction

        function void report_phase(uvm_phase phase);
            string summary;
            // Print transaction log (demonstrates assoc array iteration)
            foreach (txn_log[k])
                `uvm_info("SB_LOG", $sformatf("  [%s] %s", k, txn_log[k]), UVM_DEBUG)
            summary = $sformatf("SCOREBOARD: PASS=%0d  FAIL=%0d", pass_count, fail_count);
            `uvm_info("SB", summary, UVM_NONE)
            if (fail_count > 0)
                `uvm_error("SB", "SCOREBOARD: FAILURES DETECTED")
        endfunction
    endclass

    // ================================================================== //
    // Functional coverage — enhanced covergroup                            //
    // ================================================================== //
    class axi4lite_coverage extends uvm_subscriber #(axi4lite_seq_item);
        `uvm_component_utils(axi4lite_coverage)

        axi4lite_seq_item item;

        covergroup axi4lite_cg with function sample(
            uvm_access_e access,
            logic [1:0]  addr_idx,
            logic [3:0]  strb,
            logic [1:0]  resp,
            int unsigned delay
        );
            option.per_instance = 1;
            option.goal         = 90;

            cp_access: coverpoint access {
                bins wr = {UVM_WRITE};
                bins rd = {UVM_READ};
            }
            cp_addr: coverpoint addr_idx {
                bins reg0 = {2'd0}; bins reg1 = {2'd1};
                bins reg2 = {2'd2}; bins reg3 = {2'd3};
            }
            cp_strb: coverpoint strb {
                bins full  = {4'hF};
                bins byte0 = {4'h1}; bins byte1 = {4'h2};
                bins byte2 = {4'h4}; bins byte3 = {4'h8};
                bins mixed = {[4'h1:4'hE]} with (item != 4'h1 &&
                             item != 4'h2 && item != 4'h4 && item != 4'h8);
            }
            cp_resp: coverpoint resp {
                bins okay   = {2'b00};
                bins slverr = {2'b10};
            }
            cp_delay: coverpoint delay {
                bins zero = {0};
                bins low  = {[1:2]};
                bins high = {[3:$]};
            }
            cx_access_addr: cross cp_access, cp_addr;
            cx_wr_strb:     cross cp_access, cp_strb { ignore_bins rd_strb = binsof(cp_access.rd); }
        endgroup

        function new(string name, uvm_component parent);
            super.new(name, parent);
            axi4lite_cg = new();
        endfunction

        function void write(axi4lite_seq_item t);
            item = t;
            axi4lite_cg.sample(t.access, t.addr[3:2], t.strb, t.resp, t.inject_delay);
        endfunction

        function void extract_phase(uvm_phase phase);
            `uvm_info("COV", $sformatf("Functional coverage: %.1f%%",
                axi4lite_cg.get_inst_coverage()), UVM_NONE)
        endfunction
    endclass

    // ================================================================== //
    // Environment                                                          //
    // ================================================================== //
    class axi4lite_env extends uvm_env;
        `uvm_component_utils(axi4lite_env)

        axi4lite_agent          agent;
        axi4lite_scoreboard     sb;
        axi4lite_coverage       cov;
        axi4lite_vsequencer     vseqr;
        axi4lite_reg_block      regblock;
        uvm_reg_predictor #(axi4lite_seq_item) predictor;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            axi4lite_reg_adapter adapter;
            super.build_phase(phase);

            agent     = axi4lite_agent::type_id::create("agent", this);
            sb        = axi4lite_scoreboard::type_id::create("sb", this);
            cov       = axi4lite_coverage::type_id::create("cov", this);
            vseqr     = axi4lite_vsequencer::type_id::create("vseqr", this);

            // Build and integrate register block
            regblock  = axi4lite_reg_block::type_id::create("regblock");
            regblock.build();

            // Explicit predictor keeps RAL mirror in sync with observed bus traffic
            adapter   = axi4lite_reg_adapter::type_id::create("adapter");
            predictor = uvm_reg_predictor #(axi4lite_seq_item)::type_id::create("predictor", this);
            predictor.map     = regblock.axi4lite_map;
            predictor.adapter = adapter;

            regblock.axi4lite_map.set_sequencer(agent.sqr, adapter);
        endfunction

        function void connect_phase(uvm_phase phase);
            // Monitor → scoreboard (via TLM analysis FIFO) and coverage
            agent.ap.connect(sb.analysis_export);
            agent.ap.connect(cov.analysis_export);

            // Monitor → RAL predictor (keeps mirror values current)
            agent.ap.connect(predictor.bus_in);

            // Wire virtual sequencer to real sequencer
            vseqr.axi_sqr = agent.sqr;
        endfunction

        function void start_of_simulation_phase(uvm_phase phase);
            `uvm_info("ENV", "Component topology:", UVM_MEDIUM)
            uvm_top.print_topology();
        endfunction
    endclass

endpackage
`endif
