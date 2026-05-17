`ifndef AXI4LITE_SB_PKG_SV
`define AXI4LITE_SB_PKG_SV

package axi4lite_sb_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import axi4lite_agent_pkg::*;

    // uvm_analysis_imp_decl generates a distinct analysis-imp class for each
    // suffix.  Must appear at package scope — not inside a class body.
    `uvm_analysis_imp_decl(_actual)
    `uvm_analysis_imp_decl(_expected)

    // ================================================================== //
    // Predictor — SV shadow register model; publishes expected items      //
    //                                                                      //
    // Subscribes directly to the monitor's analysis port.  For every       //
    // observed transaction it computes what the DUT *should* have returned  //
    // and broadcasts that expected item via ap to checker.expected_imp.    //
    //                                                                      //
    // Keeps only a pure-SV shadow (no DPI) so it is independent of the   //
    // DPI golden model used inside axi4lite_checker for cross-verification.//
    // ================================================================== //
    class axi4lite_predictor extends uvm_subscriber #(axi4lite_seq_item);
        `uvm_component_utils(axi4lite_predictor)

        // Output: expected items flow to checker.expected_imp
        uvm_analysis_port #(axi4lite_seq_item) ap;

        // SV-only shadow registers
        logic [31:0] shadow[4];
        localparam logic [31:0] REG2_INIT = 32'hDEAD_BEEF;
        localparam logic [31:0] REG3_INIT = 32'hFFFF_FFFF;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            ap = new("ap", this);
            shadow_reset();
        endfunction

        task run_phase(uvm_phase phase);
            uvm_event reset_ev = uvm_event_pool::get_global("axi4l_reset_done");
            forever begin
                reset_ev.wait_trigger();
                shadow_reset();
                `uvm_info("PRED", "Reset observed: shadow registers reset", UVM_HIGH)
            end
        endtask

        function void shadow_reset();
            shadow[0] = '0; shadow[1] = '0;
            shadow[2] = REG2_INIT; shadow[3] = REG3_INIT;
        endfunction

        // Called synchronously by UVM analysis port fan-out from monitor
        function void write(axi4lite_seq_item t);
            axi4lite_seq_item exp;
            // Use new() directly — bypasses factory override so the
            // axi4lite_override_test does not contaminate expected items.
            exp         = new("exp");
            exp.access  = t.access;
            exp.addr    = t.addr;
            exp.strb    = t.strb;

            if (t.access == UVM_WRITE)
                predict_write(t, exp);
            else
                predict_read(t, exp);

            ap.write(exp);
        endfunction

        function void predict_write(axi4lite_seq_item t, axi4lite_seq_item exp);
            if (t.addr[31:4] != '0) begin   // out-of-range → SLVERR, no update
                exp.resp = 2'b10;
                return;
            end
            exp.resp = 2'b00;   // OKAY
            for (int i = 0; i < 4; i++) begin
                if (t.strb[i]) begin
                    case (t.addr[3:2])
                        2'd0: shadow[0][i*8+:8] = t.data[i*8+:8];
                        2'd1: shadow[1][i*8+:8] = t.data[i*8+:8];
                        2'd2: ;                                          // RO
                        2'd3: shadow[3][i*8+:8] &= ~t.data[i*8+:8];    // W1C
                    endcase
                end
            end
        endfunction

        function void predict_read(axi4lite_seq_item t, axi4lite_seq_item exp);
            if (t.addr[31:4] != '0) begin   // out-of-range → SLVERR
                exp.resp = 2'b10;
                exp.data = '0;
                return;
            end
            exp.resp = 2'b00;   // OKAY
            case (t.addr[3:2])
                2'd0: exp.data = shadow[0];
                2'd1: exp.data = shadow[1];
                2'd2: exp.data = shadow[2];
                2'd3: begin
                    exp.data  = shadow[3];
                    shadow[3] = '0;   // RC: clear-on-read side effect
                end
            endcase
        endfunction
    endclass

    // ================================================================== //
    // Custom comparer — reports all differing fields instead of stopping  //
    // at the first mismatch.  Passed to checker for uvm_comparer demo.   //
    // ================================================================== //
    class axi4lite_seq_item_cmp extends uvm_comparer;
        `uvm_object_utils(axi4lite_seq_item_cmp)

        function new(string name = "axi4lite_seq_item_cmp");
            super.new(name);
            show_max = 8;   // surface up to 8 field differences per compare call
        endfunction
    endclass

    // ================================================================== //
    // Checker — pairs actual (monitor) with expected (predictor);         //
    // reports field-level mismatches; cross-checks reads with DPI model.  //
    //                                                                      //
    // Two analysis imports created via uvm_analysis_imp_decl(_actual/_expected).//
    // Both push to in-order queues; run_phase pairs and compares.         //
    // ================================================================== //
    class axi4lite_checker extends uvm_scoreboard;
        `uvm_component_utils(axi4lite_checker)

        // Dual imports — _decl macro generates distinct class names
        uvm_analysis_imp_actual   #(axi4lite_seq_item, axi4lite_checker) actual_imp;
        uvm_analysis_imp_expected #(axi4lite_seq_item, axi4lite_checker) expected_imp;

        // DPI C golden model — third independent check on read data
        import "DPI-C" function void         dpi_reg_reset();
        import "DPI-C" function void         dpi_reg_write(int unsigned reg_idx,
                                                            int unsigned data,
                                                            int unsigned strb);
        import "DPI-C" function int unsigned dpi_check_read(int unsigned reg_idx,
                                                             int unsigned actual_val);

        axi4lite_seq_item actual_q[$];
        axi4lite_seq_item expected_q[$];

        axi4lite_seq_item_cmp cmp;

        int unsigned pass_count = 0;
        int unsigned fail_count = 0;
        string       txn_log[string];

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            actual_imp   = new("actual_imp",   this);
            expected_imp = new("expected_imp", this);
            cmp          = axi4lite_seq_item_cmp::type_id::create("cmp");
            dpi_reg_reset();
        endfunction

        // Called by monitor's analysis port fan-out
        function void write_actual(axi4lite_seq_item t);
            actual_q.push_back(t);
        endfunction

        // Called by predictor's output analysis port
        function void write_expected(axi4lite_seq_item t);
            expected_q.push_back(t);
        endfunction

        // Background drain: block until both queues are non-empty, then compare.
        // Reset events clear in-flight items and re-sync the DPI shadow model.
        task run_phase(uvm_phase phase);
            fork
                drain_queues();
                track_resets();
            join
        endtask

        task drain_queues();
            axi4lite_seq_item act, exp;
            forever begin
                wait (actual_q.size() > 0 && expected_q.size() > 0);
                act = actual_q.pop_front();
                exp = expected_q.pop_front();
                check_pair(act, exp);
            end
        endtask

        task track_resets();
            uvm_event reset_ev = uvm_event_pool::get_global("axi4l_reset_done");
            forever begin
                reset_ev.wait_trigger();
                actual_q.delete();
                expected_q.delete();
                dpi_reg_reset();
                `uvm_info("CHK", "Reset observed: cleared queues and reset DPI shadow", UVM_HIGH)
            end
        endtask

        function void check_pair(axi4lite_seq_item act, axi4lite_seq_item exp);
            bit  pass = 1;
            string key;

            // Sanity check: queue ordering guarantee (same access + address).
            // assert #0 (deferred immediate) evaluates in the NBA region at the
            // end of the current time step — after all Active/Re-Active updates.
            assert #0 (act.access === exp.access && act.addr === exp.addr)
                else `uvm_error("CHK", $sformatf(
                    "assert #0: Queue pairing error — act=(%s 0x%08h) exp=(%s 0x%08h)",
                    act.access.name(), act.addr, exp.access.name(), exp.addr))
            if (act.access !== exp.access || act.addr !== exp.addr) begin
                fail_count++;
                return;
            end

            // Check AXI response code on every transaction
            if (act.resp !== exp.resp) begin
                `uvm_error("CHK", $sformatf(
                    "%s @ 0x%08h: resp expected=0x%h actual=0x%h",
                    act.access == UVM_WRITE ? "WR" : "RD",
                    act.addr, exp.resp, act.resp))
                pass = 0;
            end

            if (act.access == UVM_READ) begin
                // Check read data against predictor's shadow
                if (act.data !== exp.data) begin
                    `uvm_error("CHK", $sformatf(
                        "RD @ 0x%08h: data expected=0x%08h actual=0x%08h",
                        act.addr, exp.data, act.data))
                    pass = 0;
                end
                // Tertiary check: DPI C model. Only successful in-range reads
                // index the register shadow; SLVERR reads have no register value.
                if (act.resp == 2'b00 && exp.resp == 2'b00 &&
                    !dpi_check_read(act.addr[3:2], act.data)) begin
                    `uvm_error("CHK", $sformatf(
                        "DPI mismatch RD @ 0x%08h actual=0x%08h",
                        act.addr, act.data))
                    pass = 0;
                end
            end else begin
                // Keep DPI model current with writes that the DUT accepted
                if (act.resp == 2'b00)
                    dpi_reg_write(act.addr[3:2], act.data, act.strb);
            end

            if (pass) begin
                key = $sformatf("%s_%0t",
                    act.access == UVM_WRITE ? "wr" : "rd", $time);
                txn_log[key] = act.convert2string();
                `uvm_info("CHK", {"PASS: ", act.convert2string()}, UVM_HIGH)
                pass_count++;
            end else begin
                fail_count++;
            end
        endfunction

        function void report_phase(uvm_phase phase);
            foreach (txn_log[k])
                `uvm_info("CHK_LOG", $sformatf("  [%s] %s", k, txn_log[k]), UVM_DEBUG)
            `uvm_info("CHK", $sformatf(
                "CHECKER: PASS=%0d  FAIL=%0d  unpaired_act=%0d  unpaired_exp=%0d",
                pass_count, fail_count,
                actual_q.size(), expected_q.size()), UVM_NONE)
            if (fail_count > 0)
                `uvm_error("CHK", "CHECKER: FAILURES DETECTED")
            if (actual_q.size() != 0 || expected_q.size() != 0)
                `uvm_warning("CHK", $sformatf(
                    "Unpaired items at end: actual=%0d  expected=%0d",
                    actual_q.size(), expected_q.size()))
        endfunction
    endclass

    // ================================================================== //
    // Scoreboard sub-environment — nested uvm_env                         //
    //                                                                      //
    // Encapsulates predictor + checker as a single connectable unit.      //
    // External env wires:                                                  //
    //   agent.ap  →  sb_env.predictor.analysis_export  (uvm_subscriber)  //
    //   agent.ap  →  sb_env.checker.actual_imp          (_decl imp)       //
    // Internal (connect_phase):                                            //
    //   predictor.ap  →  checker.expected_imp                             //
    // ================================================================== //
    class axi4lite_sb_env extends uvm_env;
        `uvm_component_utils(axi4lite_sb_env)

        axi4lite_predictor  predictor;
        axi4lite_checker    checker;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            predictor = axi4lite_predictor::type_id::create("predictor", this);
            checker   = axi4lite_checker::type_id::create("checker",     this);
        endfunction

        function void connect_phase(uvm_phase phase);
            // Predictor generates expected items → checker's expected analysis imp
            predictor.ap.connect(checker.expected_imp);
        endfunction
    endclass

endpackage
`endif
