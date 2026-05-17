`ifndef AXI4LITE_TEST_PKG_SV
`define AXI4LITE_TEST_PKG_SV

package axi4lite_test_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import axi4lite_cfg_pkg::*;
    import axi4lite_agent_pkg::*;
    import axi4lite_ral_pkg::*;
    import axi4lite_env_pkg::*;
    import axi4lite_multi_env_pkg::*;
    import axi4lite_seq_lib_pkg::*;

    // ================================================================== //
    // Base test                                                            //
    // ================================================================== //
    class axi4lite_base_test extends uvm_test;
        `uvm_component_utils(axi4lite_base_test)

        axi4lite_env            env;
        axi4lite_report_catcher catcher;
        axi4lite_agent_cfg      cfg;

        // Custom plusarg: +MAX_ERRORS=N
        int unsigned max_errors = 5;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            string plusarg_val;
            super.build_phase(phase);

            // Plusarg handling
            if ($value$plusargs("MAX_ERRORS=%d", max_errors))
                `uvm_info("BASE", $sformatf("MAX_ERRORS overridden to %0d", max_errors), UVM_NONE)

            // Config object: populated with virtual interfaces from tb_top
            cfg = axi4lite_agent_cfg::type_id::create("cfg");
            // vif handles set in tb_top via config_db before run_test()
            if (!uvm_config_db #(virtual axi4lite_if.driver_mp)::get(
                    this, "", "drv_vif", cfg.drv_vif))
                `uvm_fatal("CFG", "drv_vif not found in config_db")
            if (!uvm_config_db #(virtual axi4lite_if.monitor_mp)::get(
                    this, "", "mon_vif", cfg.mon_vif))
                `uvm_fatal("CFG", "mon_vif not found in config_db")
            uvm_config_db #(axi4lite_agent_cfg)::set(this, "env.agent", "cfg", cfg);

            // Report catcher — installed globally before env is built
            catcher           = axi4lite_report_catcher::type_id::create("catcher");
            catcher.max_errors = max_errors;
            uvm_report_cb::add(null, catcher);

            env = axi4lite_env::type_id::create("env", this);
        endfunction

        function void end_of_elaboration_phase(uvm_phase phase);
            // Print factory and component state
            uvm_factory::get().print(1);
        endfunction

        function void start_of_simulation_phase(uvm_phase phase);
            `uvm_info("BASE", $sformatf("Test '%s' starting", get_type_name()), UVM_NONE)
        endfunction

        // Convenience wrapper
        task run_seq(uvm_sequence #(axi4lite_seq_item) seq);
            seq.start(env.agent.sqr);
        endtask

        task run_vseq(uvm_sequence seq);
            seq.start(env.vseqr);
        endtask

        function void report_phase(uvm_phase phase);
            `uvm_info("BASE", $sformatf("Error catcher caught %0d errors",
                catcher.error_count), UVM_NONE)
        endfunction
    endclass

    // ================================================================== //
    // Smoke test                                                           //
    // ================================================================== //
    class axi4lite_smoke_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_smoke_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        task run_phase(uvm_phase phase);
            axi4lite_write_seq wr;
            axi4lite_read_seq  rd;
            phase.raise_objection(this, "smoke_test started");

            wr = axi4lite_write_seq::type_id::create("wr");
            wr.addr = 32'h0; wr.data = 32'hA5A5_A5A5; wr.strb = 4'hF;
            run_seq(wr);

            rd = axi4lite_read_seq::type_id::create("rd");
            rd.addr = 32'h0;
            run_seq(rd);

            phase.drop_objection(this, "smoke_test done");
        endtask
    endclass

    // ================================================================== //
    // Out-of-range test                                                    //
    // ================================================================== //
    class axi4lite_oob_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_oob_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        task run_phase(uvm_phase phase);
            axi4lite_oob_addr_seq wr_oob;
            axi4lite_oob_read_seq rd_oob;
            phase.raise_objection(this, "oob_test started");

            wr_oob = axi4lite_oob_addr_seq::type_id::create("wr_oob");
            run_seq(wr_oob);

            rd_oob = axi4lite_oob_read_seq::type_id::create("rd_oob");
            run_seq(rd_oob);

            phase.drop_objection(this, "oob_test done");
        endtask
    endclass

    // ================================================================== //
    // Random test                                                          //
    // ================================================================== //
    class axi4lite_rand_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_rand_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        task run_phase(uvm_phase phase);
            axi4lite_rand_seq seq;
            phase.raise_objection(this, "rand_test started");
            seq          = axi4lite_rand_seq::type_id::create("seq");
            seq.num_txns = 50;
            run_seq(seq);
            phase.drop_objection(this, "rand_test done");
        endtask
    endclass

    // ================================================================== //
    // RO test                                                              //
    // ================================================================== //
    class axi4lite_ro_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_ro_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        task run_phase(uvm_phase phase);
            axi4lite_write_seq wr;
            axi4lite_read_seq  rd;
            phase.raise_objection(this, "ro_test started");

            wr = axi4lite_write_seq::type_id::create("wr");
            wr.addr = 32'h8; wr.data = 32'h1234_5678; wr.strb = 4'hF;
            run_seq(wr);

            rd = axi4lite_read_seq::type_id::create("rd");
            rd.addr = 32'h8;
            run_seq(rd);  // scoreboard expects 0xDEAD_BEEF

            phase.drop_objection(this, "ro_test done");
        endtask
    endclass

    // ================================================================== //
    // W1C + clear-on-read test                                            //
    // ================================================================== //
    class axi4lite_w1c_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_w1c_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        task run_phase(uvm_phase phase);
            axi4lite_write_seq wr;
            axi4lite_read_seq  rd;
            phase.raise_objection(this, "w1c_test started");

            // Clear lower 16 bits via W1C
            wr = axi4lite_write_seq::type_id::create("wr1");
            wr.addr = 32'hC; wr.data = 32'h0000_FFFF; wr.strb = 4'hF;
            run_seq(wr);

            // First read: expect 0xFFFF_0000, side-effect clears all
            rd = axi4lite_read_seq::type_id::create("rd1");
            rd.addr = 32'hC;
            run_seq(rd);

            // Second read: expect 0x0 (cleared on previous read)
            rd = axi4lite_read_seq::type_id::create("rd2");
            rd.addr = 32'hC;
            run_seq(rd);

            phase.drop_objection(this, "w1c_test done");
        endtask
    endclass

    // ================================================================== //
    // Byte-lane stress test                                                //
    // ================================================================== //
    class axi4lite_strb_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_strb_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        task run_phase(uvm_phase phase);
            axi4lite_strb_seq seq;
            phase.raise_objection(this, "strb_test started");
            seq = axi4lite_strb_seq::type_id::create("seq");
            run_seq(seq);
            phase.drop_objection(this, "strb_test done");
        endtask
    endclass

    // ================================================================== //
    // RAL test — uses built-in register sequences + custom ral_seq         //
    // ================================================================== //
    class axi4lite_ral_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_ral_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        task run_phase(uvm_phase phase);
            uvm_reg_hw_reset_seq  hw_rst_seq;
            uvm_reg_bit_bash_seq  bit_bash;
            axi4lite_ral_seq      ral_seq;
            phase.raise_objection(this, "ral_test started");

            // Built-in: verify all resets match configured reset values
            hw_rst_seq = uvm_reg_hw_reset_seq::type_id::create("hw_rst_seq");
            hw_rst_seq.model = env.regblock;
            hw_rst_seq.start(env.agent.sqr);

            // Built-in: walk every bit in RW registers
            bit_bash       = uvm_reg_bit_bash_seq::type_id::create("bit_bash");
            bit_bash.model = env.regblock;
            bit_bash.start(env.agent.sqr);

            // Custom RAL sequence
            ral_seq           = axi4lite_ral_seq::type_id::create("ral_seq");
            ral_seq.regblock  = env.regblock;
            ral_seq.start(env.agent.sqr);

            phase.drop_objection(this, "ral_test done");
        endtask
    endclass

    // ================================================================== //
    // Stress test — runs the virtual sequence                              //
    // ================================================================== //
    class axi4lite_stress_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_stress_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        task run_phase(uvm_phase phase);
            axi4lite_stress_vseq vseq;
            uvm_event done_ev = uvm_event_pool::get_global("stress_done");
            phase.raise_objection(this, "stress_test started");

            vseq        = axi4lite_stress_vseq::type_id::create("vseq");
            vseq.rounds = 5;
            run_vseq(vseq);

            done_ev.trigger();  // signal any listener that stress is complete
            phase.drop_objection(this, "stress_test done");
        endtask
    endclass

    // ================================================================== //
    // Factory override test — replaces seq_item with error-injection type  //
    // ================================================================== //
    class axi4lite_override_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_override_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        function void build_phase(uvm_phase phase);
            // Override: every axi4lite_seq_item created via factory gets the
            // error-injection subclass, which constrains addr outside valid range.
            axi4lite_seq_item::type_id::set_type_override(
                axi4lite_err_seq_item::get_type());
            super.build_phase(phase);
        endfunction

        task run_phase(uvm_phase phase);
            axi4lite_rand_seq seq;
            phase.raise_objection(this, "override_test started");
            seq          = axi4lite_rand_seq::type_id::create("seq");
            seq.num_txns = 10;
            run_seq(seq);
            // All transactions should get SLVERR; scoreboard is pre-configured
            // to accept non-OKAY responses in this context (or count them)
            phase.drop_objection(this, "override_test done");
        endtask
    endclass

    // ================================================================== //
    // Callback test — installs error-injection callback on driver          //
    // ================================================================== //
    class axi4lite_callback_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_callback_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        function void start_of_simulation_phase(uvm_phase phase);
            axi4lite_err_inject_cbs cb;
            super.start_of_simulation_phase(phase);
            cb            = axi4lite_err_inject_cbs::type_id::create("err_cb");
            cb.inject_pct = 30;
            uvm_callbacks #(axi4lite_driver, axi4lite_drv_cbs)::add(
                env.agent.drv, cb);
            `uvm_info("CB_TEST", "Error-injection callback registered", UVM_NONE)
        endfunction

        task run_phase(uvm_phase phase);
            axi4lite_rand_seq seq;
            phase.raise_objection(this, "callback_test started");
            seq          = axi4lite_rand_seq::type_id::create("seq");
            seq.num_txns = 30;
            run_seq(seq);
            phase.drop_objection(this, "callback_test done");
        endtask
    endclass

    // ================================================================== //
    // Priority test — demonstrates sequencer lock/grab                    //
    // ================================================================== //
    class axi4lite_priority_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_priority_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        task run_phase(uvm_phase phase);
            axi4lite_priority_seq prio;
            axi4lite_rand_seq     bg;
            phase.raise_objection(this, "priority_test started");

            // Start background random traffic in a fork
            bg          = axi4lite_rand_seq::type_id::create("bg");
            bg.num_txns = 20;
            fork
                bg.start(env.agent.sqr);
            join_none

            // Priority sequence grabs the sequencer exclusively
            prio = axi4lite_priority_seq::type_id::create("prio");
            prio.start(env.agent.sqr);

            // Wait for background to finish
            wait fork;
            phase.drop_objection(this, "priority_test done");
        endtask
    endclass

    // ================================================================== //
    // Coverage closure test — §2.2.2: CDV loop with $get_coverage()      //
    // Runs random stimulus in batches until the coverage goal is met      //
    // or the iteration limit is exceeded.                                 //
    // ================================================================== //
    class axi4lite_coverage_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_coverage_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        int unsigned goal_pct   = 90;   // coverage target in percent
        int unsigned max_iter   = 20;   // bail-out if not met after this many rounds
        int unsigned batch_size = 25;   // transactions per round

        task run_phase(uvm_phase phase);
            int unsigned iter = 0;
            real         cov;
            phase.raise_objection(this, "coverage_test started");

            do begin
                axi4lite_rand_seq seq;
                seq          = axi4lite_rand_seq::type_id::create("seq");
                seq.num_txns = batch_size;
                run_seq(seq);
                // $get_coverage() returns aggregate coverage 0.0–100.0
                cov = $get_coverage();
                `uvm_info("CDV", $sformatf(
                    "Iter %0d: $get_coverage()=%.1f%%  goal=%0d%%",
                    iter, cov, goal_pct), UVM_NONE)
                iter++;
            end while (cov < real'(goal_pct) && iter < max_iter);

            if (cov < real'(goal_pct))
                `uvm_warning("CDV", $sformatf(
                    "Coverage goal %0d%% not met after %0d iters: %.1f%%",
                    goal_pct, max_iter, cov))
            else
                `uvm_info("CDV", $sformatf(
                    "Coverage goal %0d%% reached after %0d iters",
                    goal_pct, iter), UVM_NONE)

            phase.drop_objection(this, "coverage_test done");
        endtask
    endclass

    // ================================================================== //
    // Performance test — §2.4: exercises perf_monitor SLA reporting       //
    // ================================================================== //
    class axi4lite_perf_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_perf_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        task run_phase(uvm_phase phase);
            axi4lite_rand_seq seq;
            phase.raise_objection(this, "perf_test started");
            seq          = axi4lite_rand_seq::type_id::create("seq");
            seq.num_txns = 100;
            run_seq(seq);
            // perf_mon.report_phase() prints avg/max latency with SLA info
            phase.drop_objection(this, "perf_test done");
        endtask
    endclass

    // ================================================================== //
    // Sequence library test — §2.3.1: exercises uvm_sequence_library      //
    // selection modes. The library randomly picks from all registered     //
    // member sequences (including corner sequences from §2.3.3) for a    //
    // total of min_random_count–max_random_count sequence executions.     //
    // ================================================================== //
    class axi4lite_lib_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_lib_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        task run_phase(uvm_phase phase);
            axi4lite_seq_library lib;
            phase.raise_objection(this, "lib_test started");

            lib = axi4lite_seq_library::type_id::create("lib");
            // UVM_SEQ_LIB_RAND: purely random selection (each item equally probable)
            // Alternatives: UVM_SEQ_LIB_RANDC (no repeat until exhausted),
            //               UVM_SEQ_LIB_ITEM (drive one item at a time),
            //               UVM_SEQ_LIB_DEFAULT (type default)
            lib.selection_mode   = UVM_SEQ_LIB_RAND;
            lib.min_random_count = 20;
            lib.max_random_count = 40;

            run_seq(lib);

            phase.drop_objection(this, "lib_test done");
        endtask
    endclass

    // ================================================================== //
    // RAL backdoor test — §2.6.1/§2.6.2                                  //
    // Exercises frontdoor write→backdoor read, backdoor poke→frontdoor  //
    // read. Also implicitly tests axi4lite_w1c_rc_field post_read() via //
    // the RAL mirror update after reading REG3.                          //
    // ================================================================== //
    class axi4lite_backdoor_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_backdoor_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        task run_phase(uvm_phase phase);
            axi4lite_backdoor_seq bd;
            uvm_status_e          status;
            uvm_reg_data_t        rval;
            phase.raise_objection(this, "backdoor_test started");

            bd          = axi4lite_backdoor_seq::type_id::create("bd");
            bd.regblock = env.regblock;
            bd.start(env.agent.sqr);

            // Exercise W1C+RC custom field: write to clear lower 16, read (RC clears)
            env.regblock.reg3.write(status, 32'h0000_FFFF, .parent(null));
            env.regblock.reg3.read(status, rval, .path(UVM_FRONTDOOR), .parent(null));
            `uvm_info("BD_TEST", $sformatf(
                "reg3 after W1C+read: mirror=0x%08h  read=0x%08h",
                env.regblock.reg3.get_mirrored_value(), rval), UVM_NONE)

            phase.drop_objection(this, "backdoor_test done");
        endtask
    endclass

    // ================================================================== //
    // Back-pressure test — §2.5.1                                        //
    // Configures BP_RANDOM on B-channel and BP_NEVER_READY on R-channel, //
    // then drives mixed traffic to exercise the back-pressure driver     //
    // tasks (handle_b_channel / handle_r_channel).                       //
    // ================================================================== //
    class axi4lite_backpressure_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_backpressure_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            // Modify cfg after super creates it; env.agent.drv reads at run-time
            cfg.bready_mode        = BP_RANDOM;
            cfg.rready_mode        = BP_NEVER_READY;
            cfg.bp_deassert_cycles = 4;
        endfunction

        task run_phase(uvm_phase phase);
            axi4lite_bp_seq bp;
            phase.raise_objection(this, "backpressure_test started");
            bp = axi4lite_bp_seq::type_id::create("bp");
            bp.num_txns = 40;
            run_vseq(bp);
            phase.drop_objection(this, "backpressure_test done");
        endtask
    endclass

    // ================================================================== //
    // Protocol error injection test — §2.5.2                             //
    // Installs axi4lite_proto_err_cbs to randomly inject glitch delays   //
    // or wstrb corruption, demonstrating class-scope enum typedef and    //
    // dist constraint.                                                    //
    // ================================================================== //
    class axi4lite_proto_err_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_proto_err_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        function void start_of_simulation_phase(uvm_phase phase);
            axi4lite_proto_err_cbs cb;
            super.start_of_simulation_phase(phase);
            cb = axi4lite_proto_err_cbs::type_id::create("proto_cb");
            uvm_callbacks #(axi4lite_driver, axi4lite_drv_cbs)::add(
                env.agent.drv, cb);
            `uvm_info("PROTO_TEST", "Protocol-error callback registered", UVM_NONE)
        endfunction

        task run_phase(uvm_phase phase);
            axi4lite_rand_seq seq;
            phase.raise_objection(this, "proto_err_test started");
            seq          = axi4lite_rand_seq::type_id::create("seq");
            seq.num_txns = 40;
            run_seq(seq);
            phase.drop_objection(this, "proto_err_test done");
        endtask
    endclass

    // ================================================================== //
    // Transaction recording test — §2.9                                   //
    // Verifies begin_tr/end_tr waveform annotation and uvm_event_pool     //
    // synchronization. A background thread waits on "axi4l_write_done"   //
    // and counts events; main thread drives 10 writes; both must agree.  //
    // ================================================================== //
    class axi4lite_recording_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_recording_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        task run_phase(uvm_phase phase);
            axi4lite_write_seq wr;
            uvm_event          wr_done_ev;
            int unsigned       event_count  = 0;
            int unsigned       target_count = 10;

            phase.raise_objection(this, "recording_test started");

            wr_done_ev = uvm_event_pool::get_global("axi4l_write_done");

            // Background thread: count every write_done event
            fork
                repeat (target_count) begin
                    axi4lite_seq_item observed;
                    wr_done_ev.wait_trigger_data(observed);
                    event_count++;
                    `uvm_info("REC_TEST", $sformatf(
                        "write_done #%0d: addr=0x%08h data=0x%08h resp=0x%h",
                        event_count, observed.addr, observed.data, observed.resp),
                        UVM_HIGH)
                end
            join_none

            // Main thread: drive target_count writes to each register in turn
            begin
                logic [31:0] addrs[4] = '{32'h0, 32'h4, 32'h8, 32'hC};
                repeat (target_count / 4 + 1) begin
                    foreach (addrs[i]) begin
                        wr      = axi4lite_write_seq::type_id::create($sformatf("wr%0d", i));
                        wr.addr = addrs[i % 4];
                        wr.data = 32'hDEC0_0000 | i;
                        wr.strb = 4'hF;
                        run_seq(wr);
                        if (event_count >= target_count) break;
                    end
                    if (event_count >= target_count) break;
                end
            end

            // Wait for background counter to catch up (all events should have
            // triggered already since writes are synchronous)
            wait (event_count >= target_count);

            `uvm_info("REC_TEST", $sformatf(
                "Transaction recording: %0d write_done events received (expected %0d) — %s",
                event_count, target_count,
                (event_count == target_count) ? "PASS" : "FAIL"), UVM_NONE)

            if (event_count != target_count)
                `uvm_error("REC_TEST", $sformatf(
                    "event_count=%0d != target=%0d", event_count, target_count))

            phase.drop_objection(this, "recording_test done");
        endtask
    endclass

    // ================================================================== //
    // Reset test — §2.8                                                    //
    // Exercises DUT reset via rst_if; verifies recovery after each of:   //
    //   cold reset, reset mid-write, glitch (1-cycle) reset, repeated    //
    //   resets under concurrent traffic.                                  //
    // Features: separate reset interface, interface task, vseq with two  //
    //   vif handles (axi_sqr + rst_vif), scenario-parameterized testing.  //
    // ================================================================== //
    class axi4lite_reset_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_reset_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        task run_phase(uvm_phase phase);
            axi4lite_reset_vseq rst_vseq;
            phase.raise_objection(this, "reset_test started");

            rst_vseq = axi4lite_reset_vseq::type_id::create("rst_vseq");
            run_vseq(rst_vseq);

            phase.drop_objection(this, "reset_test done");
        endtask
    endclass

    // ================================================================== //
    // Multi-initiator test — §2.10                                        //
    // Uses axi4lite_multi_env (two active + one passive agent, arbiter).  //
    // Runs axi4lite_interleave_vseq: both masters drive 20 txns in       //
    // parallel; arbiter serializes; passive monitor feeds scoreboard.     //
    // Features: multiple agent instances, passive agent, multi-handle    //
    //   virtual sequencer, uvm_barrier, separate cfg objects per agent.   //
    // Requires tb_top_multi as the simulation top module.                //
    // ================================================================== //
    class axi4lite_multi_test extends uvm_test;
        `uvm_component_utils(axi4lite_multi_test)

        axi4lite_multi_env      env;
        axi4lite_report_catcher catcher;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            catcher = axi4lite_report_catcher::type_id::create("catcher");
            uvm_report_cb::add(null, catcher);
            env = axi4lite_multi_env::type_id::create("env", this);
        endfunction

        function void end_of_elaboration_phase(uvm_phase phase);
            uvm_factory::get().print(1);
        endfunction

        task run_phase(uvm_phase phase);
            axi4lite_interleave_vseq vseq;
            phase.raise_objection(this, "multi_test started");

            vseq          = axi4lite_interleave_vseq::type_id::create("vseq");
            vseq.num_txns = 20;
            vseq.start(env.vseqr);

            phase.drop_objection(this, "multi_test done");
        endtask

        function void report_phase(uvm_phase phase);
            `uvm_info("MULTI_TEST", $sformatf(
                "Error catcher caught %0d errors", catcher.error_count), UVM_NONE)
        endfunction
    endclass

endpackage
`endif
