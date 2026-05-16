`ifndef AXI4LITE_MULTI_ENV_PKG_SV
`define AXI4LITE_MULTI_ENV_PKG_SV

// Multi-initiator environment package — §2.10.
// Requires axi4lite_arbiter in tb_top_multi to physically mux two master
// interfaces onto the single DUT port.

package axi4lite_multi_env_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import axi4lite_cfg_pkg::*;
    import axi4lite_agent_pkg::*;
    import axi4lite_sb_pkg::*;
    import axi4lite_env_pkg::*;
    import axi4lite_seq_lib_pkg::*;

    // ================================================================== //
    // Multi-handle virtual sequencer                                       //
    // Holds sequencer handles for both active agents plus the reset vif.  //
    // ================================================================== //
    class axi4lite_multi_vseqr extends uvm_sequencer;
        `uvm_component_utils(axi4lite_multi_vseqr)

        uvm_sequencer #(axi4lite_seq_item) sqr0;  // mst0 sequencer
        uvm_sequencer #(axi4lite_seq_item) sqr1;  // mst1 sequencer
        virtual rst_if.ctrl_mp             rst_vif;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
    endclass

    // ================================================================== //
    // Interleave virtual sequence — §2.10                                 //
    // Runs rand_seq concurrently on sqr0 and sqr1; uvm_barrier(2)        //
    // ensures both branches complete before the fork-join returns.        //
    // Demonstrates: multi-handle vseqr, barrier synchronization.         //
    // ================================================================== //
    class axi4lite_interleave_vseq extends uvm_sequence;
        `uvm_object_utils(axi4lite_interleave_vseq)
        `uvm_declare_p_sequencer(axi4lite_multi_vseqr)

        int unsigned num_txns = 20;

        function new(string name = "axi4lite_interleave_vseq"); super.new(name); endfunction

        task body();
            axi4lite_rand_seq seq0, seq1;
            uvm_barrier       bar;

            seq0 = axi4lite_rand_seq::type_id::create("seq0");
            seq1 = axi4lite_rand_seq::type_id::create("seq1");
            seq0.num_txns = num_txns;
            seq1.num_txns = num_txns;

            // barrier(2): both threads must call wait_for() before either unblocks
            bar = new("interleave_bar", 2);

            fork
                begin
                    seq0.start(p_sequencer.sqr0, this);
                    `uvm_info("INTERLEAVE", "mst0 sequence complete", UVM_HIGH)
                    bar.wait_for();
                end
                begin
                    seq1.start(p_sequencer.sqr1, this);
                    `uvm_info("INTERLEAVE", "mst1 sequence complete", UVM_HIGH)
                    bar.wait_for();
                end
            join

            `uvm_info("INTERLEAVE",
                $sformatf("Both masters complete: each ran %0d txns via arbiter", num_txns),
                UVM_MEDIUM)
        endtask
    endclass

    // ================================================================== //
    // Multi-agent environment — §2.10                                     //
    // Two active agents + one passive monitor; scoreboard + coverage      //
    // attached to the passive monitor's analysis port so correctness is  //
    // checked against DUT-side traffic regardless of which master drove.  //
    // ================================================================== //
    class axi4lite_multi_env extends uvm_env;
        `uvm_component_utils(axi4lite_multi_env)

        axi4lite_agent          mst0;      // active: drives via arbiter port 0
        axi4lite_agent          mst1;      // active: drives via arbiter port 1
        axi4lite_agent          mon_ag;    // passive: monitors DUT-facing port
        axi4lite_multi_vseqr    vseqr;
        axi4lite_sb_env         sb_env;    // predictor + checker
        axi4lite_coverage       cov;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            axi4lite_agent_cfg cfg0, cfg1, cfg_mon;
            super.build_phase(phase);

            // ── Config objects: retrieve vifs set by tb_top_multi ──────
            cfg0 = axi4lite_agent_cfg::type_id::create("cfg0");
            if (!uvm_config_db #(virtual axi4lite_if.driver_mp)::get(
                    this, "mst0", "drv_vif", cfg0.drv_vif))
                `uvm_fatal("MULTI_ENV", "mst0 drv_vif not in config_db")
            if (!uvm_config_db #(virtual axi4lite_if.monitor_mp)::get(
                    this, "mst0", "mon_vif", cfg0.mon_vif))
                `uvm_fatal("MULTI_ENV", "mst0 mon_vif not in config_db")

            cfg1 = axi4lite_agent_cfg::type_id::create("cfg1");
            if (!uvm_config_db #(virtual axi4lite_if.driver_mp)::get(
                    this, "mst1", "drv_vif", cfg1.drv_vif))
                `uvm_fatal("MULTI_ENV", "mst1 drv_vif not in config_db")
            if (!uvm_config_db #(virtual axi4lite_if.monitor_mp)::get(
                    this, "mst1", "mon_vif", cfg1.mon_vif))
                `uvm_fatal("MULTI_ENV", "mst1 mon_vif not in config_db")

            cfg_mon = axi4lite_agent_cfg::type_id::create("cfg_mon");
            cfg_mon.is_active = UVM_PASSIVE;
            if (!uvm_config_db #(virtual axi4lite_if.monitor_mp)::get(
                    this, "mon_ag", "mon_vif", cfg_mon.mon_vif))
                `uvm_fatal("MULTI_ENV", "mon_ag mon_vif not in config_db")

            // Publish individual cfgs so each agent's build_phase picks them up
            uvm_config_db #(axi4lite_agent_cfg)::set(this, "mst0",   "cfg", cfg0);
            uvm_config_db #(axi4lite_agent_cfg)::set(this, "mst1",   "cfg", cfg1);
            uvm_config_db #(axi4lite_agent_cfg)::set(this, "mon_ag", "cfg", cfg_mon);

            mst0   = axi4lite_agent::type_id::create("mst0",   this);
            mst1   = axi4lite_agent::type_id::create("mst1",   this);
            mon_ag = axi4lite_agent::type_id::create("mon_ag", this);
            vseqr  = axi4lite_multi_vseqr::type_id::create("vseqr",  this);
            sb_env = axi4lite_sb_env::type_id::create("sb_env", this);
            cov    = axi4lite_coverage::type_id::create("cov",   this);
        endfunction

        function void connect_phase(uvm_phase phase);
            // passive monitor feeds scoreboard and coverage
            mon_ag.ap.connect(sb_env.predictor.analysis_export);
            mon_ag.ap.connect(sb_env.checker.actual_imp);
            mon_ag.ap.connect(cov.analysis_export);

            // wire virtual sequencer handles
            vseqr.sqr0 = mst0.sqr;
            vseqr.sqr1 = mst1.sqr;
            if (!uvm_config_db #(virtual rst_if.ctrl_mp)::get(
                    this, "", "rst_vif", vseqr.rst_vif))
                `uvm_warning("MULTI_ENV", "rst_vif not in config_db — reset seqs unavailable")
        endfunction

        function void start_of_simulation_phase(uvm_phase phase);
            `uvm_info("MULTI_ENV", "Multi-initiator topology:", UVM_MEDIUM)
            uvm_top.print_topology();
        endfunction
    endclass

endpackage
`endif
