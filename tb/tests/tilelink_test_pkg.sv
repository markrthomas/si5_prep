`ifndef TILELINK_TEST_PKG_SV
`define TILELINK_TEST_PKG_SV

package tilelink_test_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tilelink_cfg_pkg::*;
    import tilelink_agent_pkg::*;
    import tilelink_env_pkg::*;
    import tilelink_seq_lib_pkg::*;

    // ================================================================== //
    // Base test                                                            //
    // ================================================================== //
    class tilelink_base_test extends uvm_test;
        `uvm_component_utils(tilelink_base_test)

        tilelink_env        env;
        tilelink_agent_cfg  cfg;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            cfg = tilelink_agent_cfg::type_id::create("cfg");
            if (!uvm_config_db #(virtual tilelink_ul_if.master_mp)::get(
                    this, "", "drv_vif", cfg.drv_vif))
                `uvm_fatal("CFG", "drv_vif not found in config_db")
            if (!uvm_config_db #(virtual tilelink_ul_if.monitor_mp)::get(
                    this, "", "mon_vif", cfg.mon_vif))
                `uvm_fatal("CFG", "mon_vif not found in config_db")
            uvm_config_db #(tilelink_agent_cfg)::set(this, "env.agent", "cfg", cfg);

            env = tilelink_env::type_id::create("env", this);
        endfunction

        task run_seq(uvm_sequence #(tilelink_seq_item) seq);
            seq.start(env.agent.sqr);
        endtask
    endclass

    // ================================================================== //
    // Smoke — one write, one read.
    // ================================================================== //
    class tilelink_smoke_test extends tilelink_base_test;
        `uvm_component_utils(tilelink_smoke_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        task run_phase(uvm_phase phase);
            tilelink_write_seq wr;
            tilelink_read_seq  rd;
            phase.raise_objection(this);

            wr = tilelink_write_seq::type_id::create("wr");
            wr.addr = 32'h0; wr.data = 32'hA5A5_A5A5;
            run_seq(wr);

            rd = tilelink_read_seq::type_id::create("rd");
            rd.addr = 32'h0;
            run_seq(rd);

            phase.drop_objection(this);
        endtask
    endclass

    // ================================================================== //
    // Random regression — exercises opcode/addr/source/data mix.
    // ================================================================== //
    class tilelink_rand_test extends tilelink_base_test;
        `uvm_component_utils(tilelink_rand_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        task run_phase(uvm_phase phase);
            tilelink_base_seq seq;
            phase.raise_objection(this);
            seq = tilelink_base_seq::type_id::create("seq");
            seq.n = 50;
            run_seq(seq);
            phase.drop_objection(this);
        endtask
    endclass

    // ================================================================== //
    // Multi-source pipelined — exercises MAX_OUTSTANDING > 1.
    // ================================================================== //
    class tilelink_multisrc_test extends tilelink_base_test;
        `uvm_component_utils(tilelink_multisrc_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            // Drop driver idle cycles so A beats actually overlap.
            cfg.drv_idle_cycles = 0;
        endfunction

        task run_phase(uvm_phase phase);
            tilelink_multisrc_seq seq;
            phase.raise_objection(this);
            seq = tilelink_multisrc_seq::type_id::create("seq");
            seq.n = 16;
            run_seq(seq);
            phase.drop_objection(this);
        endtask
    endclass

    // ================================================================== //
    // Denial coverage — OOB + illegal opcode.
    // ================================================================== //
    class tilelink_denied_test extends tilelink_base_test;
        `uvm_component_utils(tilelink_denied_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        task run_phase(uvm_phase phase);
            tilelink_oob_seq     oob;
            tilelink_illegal_seq ill;
            phase.raise_objection(this);
            oob = tilelink_oob_seq::type_id::create("oob"); oob.n = 4; run_seq(oob);
            ill = tilelink_illegal_seq::type_id::create("ill"); ill.n = 4; run_seq(ill);
            phase.drop_objection(this);
        endtask
    endclass

    // ================================================================== //
    // Back-pressure — random d_ready stalls during a random regression.
    // ================================================================== //
    class tilelink_backpressure_test extends tilelink_base_test;
        `uvm_component_utils(tilelink_backpressure_test)
        function new(string name, uvm_component parent); super.new(name, parent); endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            cfg.d_ready_mode      = TL_DR_RANDOM;
            cfg.d_deassert_cycles = 3;
        endfunction

        task run_phase(uvm_phase phase);
            tilelink_base_seq seq;
            phase.raise_objection(this);
            seq = tilelink_base_seq::type_id::create("seq");
            seq.n = 30;
            run_seq(seq);
            phase.drop_objection(this);
        endtask
    endclass

endpackage
`endif
