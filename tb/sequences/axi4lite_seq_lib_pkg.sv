`ifndef AXI4LITE_SEQ_LIB_PKG_SV
`define AXI4LITE_SEQ_LIB_PKG_SV

package axi4lite_seq_lib_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import axi4lite_agent_pkg::*;
    import axi4lite_ral_pkg::*;
    import axi4lite_env_pkg::*;
    import axi4lite_cfg_pkg::*;
    import axi4lite_corner_seqs_pkg::*;

    // ================================================================== //
    // Sequence library — §2.3.1                                           //
    // uvm_sequence_library randomly selects registered member sequences.  //
    // Declared first so uvm_add_to_seq_lib registrations at the bottom   //
    // of this package have a valid type to register against.              //
    // ================================================================== //
    class axi4lite_seq_library extends uvm_sequence_library #(axi4lite_seq_item);
        `uvm_object_utils(axi4lite_seq_library)
        `uvm_sequence_library_utils(axi4lite_seq_library)

        function new(string name = "axi4lite_seq_library");
            super.new(name);
            init_sequence_library();
        endfunction
    endclass

    // ================================================================== //
    // Base sequence — provides helpers shared by all sequences             //
    // ================================================================== //
    class axi4lite_base_seq extends uvm_sequence #(axi4lite_seq_item);
        `uvm_object_utils(axi4lite_base_seq)
        function new(string name = "axi4lite_base_seq"); super.new(name); endfunction

        // Shorthand: blocking single write
        task write_reg(logic [31:0] addr, logic [31:0] data, logic [3:0] strb = 4'hF);
            axi4lite_seq_item item;
            `uvm_create(item)
            item.access = UVM_WRITE;
            item.addr   = addr;
            item.data   = data;
            item.strb   = strb;
            `uvm_send(item)
        endtask

        // Shorthand: blocking single read — returns data
        task read_reg(logic [31:0] addr, output logic [31:0] data);
            axi4lite_seq_item item;
            `uvm_create(item)
            item.access = UVM_READ;
            item.addr   = addr;
            `uvm_send(item)
            // Retrieve the response the driver put back
            get_response(item);
            data = item.data;
        endtask
    endclass

    // ================================================================== //
    // Single write sequence                                                //
    // ================================================================== //
    class axi4lite_write_seq extends axi4lite_base_seq;
        `uvm_object_utils(axi4lite_write_seq)

        rand logic [31:0] addr;
        rand logic [31:0] data;
        rand logic [3:0]  strb;

        constraint c_addr { addr inside {32'h0, 32'h4, 32'h8, 32'hC}; }
        constraint c_strb { strb != 4'h0; }
        // Ensure strb is chosen before data so data randomization can see it
        constraint c_solve { solve strb before data; }

        function new(string name = "axi4lite_write_seq"); super.new(name); endfunction

        task body();
            `uvm_do_with(req, {
                access == UVM_WRITE;
                req.addr == local::addr;
                req.data == local::data;
                req.strb == local::strb;
            })
        endtask
    endclass

    // ================================================================== //
    // Single read sequence                                                 //
    // ================================================================== //
    class axi4lite_read_seq extends axi4lite_base_seq;
        `uvm_object_utils(axi4lite_read_seq)

        rand logic [31:0]  addr;
        logic [31:0]       rdata;
        axi4lite_seq_item  rsp_item;  // populated after body() for callers to inspect

        constraint c_addr { addr inside {32'h0, 32'h4, 32'h8, 32'hC}; }

        function new(string name = "axi4lite_read_seq"); super.new(name); endfunction

        task body();
            `uvm_do_with(req, { access == UVM_READ; req.addr == local::addr; })
            // Demonstrate explicit get_response
            get_response(rsp_item);
            rdata = rsp_item.data;
            `uvm_info("RD_SEQ", $sformatf("addr=0x%h data=0x%08h resp=0x%h",
                addr, rdata, rsp_item.resp), UVM_HIGH)
        endtask
    endclass

    // ================================================================== //
    // Write-then-readback for reg0 and reg1                               //
    // ================================================================== //
    class axi4lite_wr_rd_seq extends axi4lite_base_seq;
        `uvm_object_utils(axi4lite_wr_rd_seq)
        function new(string name = "axi4lite_wr_rd_seq"); super.new(name); endfunction

        task body();
            logic [31:0] wval, rval;
            for (int reg_idx = 0; reg_idx < 2; reg_idx++) begin
                wval = $urandom();
                write_reg(32'(reg_idx * 4), wval, 4'hF);
                read_reg (32'(reg_idx * 4), rval);
                `uvm_info("WR_RD", $sformatf("reg%0d: wrote=0x%08h read=0x%08h %s",
                    reg_idx, wval, rval, (wval == rval) ? "MATCH" : "MISMATCH"), UVM_MEDIUM)
            end
        endtask
    endclass

    // ================================================================== //
    // Random sequence — uses randcase to weight access types               //
    // ================================================================== //
    class axi4lite_rand_seq extends axi4lite_base_seq;
        `uvm_object_utils(axi4lite_rand_seq)

        int unsigned num_txns = 20;

        function new(string name = "axi4lite_rand_seq"); super.new(name); endfunction

        task body();
            axi4lite_seq_item item;
            repeat (num_txns) begin
                // randcase gives weighted choice (2:1 write:read ratio)
                randcase
                    2: begin  // write
                        `uvm_do_with(item, { access == UVM_WRITE; })
                    end
                    1: begin  // read
                        `uvm_do_with(item, { access == UVM_READ; })
                    end
                endcase
            end
        endtask
    endclass

    // ================================================================== //
    // Byte-lane stress sequence — exercises all strb combinations          //
    // Uses 'randc' to cycle through all 15 non-zero strobe patterns        //
    // without repetition before any value can reappear.                    //
    // ================================================================== //
    // Package-scope helper: randc field cycles through all values before
    // any can repeat — contrast with 'rand' which may produce duplicates.
    class axi4lite_strb_cycler extends uvm_object;
        `uvm_object_utils(axi4lite_strb_cycler)
        randc bit [3:0] strb;
        constraint c_nonzero { strb != 4'h0; }
        function new(string name = "axi4lite_strb_cycler"); super.new(name); endfunction
    endclass

    class axi4lite_strb_seq extends axi4lite_base_seq;
        `uvm_object_utils(axi4lite_strb_seq)
        function new(string name = "axi4lite_strb_seq"); super.new(name); endfunction

        task body();
            axi4lite_strb_cycler cycler;
            logic [31:0] rval;
            cycler = axi4lite_strb_cycler::type_id::create("cycler");
            // randc guarantees all 15 non-zero 4-bit values appear exactly
            // once before any repeats — no manual queue or tracking needed
            repeat (15) begin
                void'(cycler.randomize());
                write_reg(32'h0, $urandom(), cycler.strb);
            end
            read_reg(32'h0, rval);
        endtask
    endclass

    // ================================================================== //
    // Priority sequence — demonstrates sequencer lock/grab                //
    // ================================================================== //
    class axi4lite_priority_seq extends axi4lite_base_seq;
        `uvm_object_utils(axi4lite_priority_seq)
        function new(string name = "axi4lite_priority_seq"); super.new(name); endfunction

        task body();
            // lock() grants exclusive access; no other sequence can run until unlock
            m_sequencer.lock(this);
            `uvm_info("PRIO", "Acquired sequencer lock", UVM_MEDIUM)

            write_reg(32'h0, 32'hCAFE_BABE, 4'hF);
            write_reg(32'h4, 32'hDEAD_C0DE, 4'hF);

            m_sequencer.unlock(this);
            `uvm_info("PRIO", "Released sequencer lock", UVM_MEDIUM)
        endtask
    endclass

    // ================================================================== //
    // Backdoor access sequence — §2.6.1                                   //
    // Demonstrates UVM_FRONTDOOR vs UVM_BACKDOOR via HDL path access.    //
    // Writes via frontdoor, reads back via backdoor to compare.          //
    // Uses poke() to write directly via HDL path, then verifies via      //
    // frontdoor read. Requires add_hdl_path_slice() set in reg_block.   //
    // ================================================================== //
    class axi4lite_backdoor_seq extends uvm_sequence;
        `uvm_object_utils(axi4lite_backdoor_seq)

        axi4lite_reg_block regblock;  // set by test before start()

        function new(string name = "axi4lite_backdoor_seq"); super.new(name); endfunction

        task body();
            uvm_status_e   status;
            uvm_reg_data_t fr_val, bd_val;

            if (regblock == null)
                `uvm_fatal("BD_SEQ", "regblock handle not set before start()")

            // --- Frontdoor write → backdoor read comparison ---
            regblock.reg0.write(status, 32'hFEED_FACE, .parent(this));
            if (status != UVM_IS_OK)
                `uvm_error("BD_SEQ", "Frontdoor write to reg0 failed")

            regblock.reg0.read(status, fr_val, .path(UVM_FRONTDOOR), .parent(this));
            regblock.reg0.read(status, bd_val, .path(UVM_BACKDOOR));

            `uvm_info("BD_SEQ", $sformatf(
                "reg0: frontdoor=0x%08h  backdoor=0x%08h  %s",
                fr_val, bd_val, (fr_val === bd_val) ? "MATCH" : "MISMATCH"), UVM_NONE)

            if (fr_val !== bd_val)
                `uvm_error("BD_SEQ", $sformatf(
                    "reg0 mismatch: frontdoor=0x%08h  backdoor=0x%08h",
                    fr_val, bd_val))

            // --- Backdoor poke → frontdoor read verification ---
            regblock.reg1.poke(status, 32'hC0DE_C0DE);

            regblock.reg1.read(status, fr_val, .path(UVM_FRONTDOOR), .parent(this));

            `uvm_info("BD_SEQ", $sformatf(
                "reg1: poked=0xC0DEC0DE  frontdoor_read=0x%08h  %s",
                fr_val, (fr_val === 32'hC0DE_C0DE) ? "MATCH" : "MISMATCH"), UVM_NONE)

            if (fr_val !== 32'hC0DE_C0DE)
                `uvm_error("BD_SEQ", $sformatf(
                    "reg1 poke mismatch: 0x%08h != 0xC0DEC0DE", fr_val))
        endtask
    endclass

    // ================================================================== //
    // RAL-based register access sequence                                   //
    // ================================================================== //
    class axi4lite_ral_seq extends uvm_sequence;
        `uvm_object_utils(axi4lite_ral_seq)

        axi4lite_reg_block regblock;  // set by test before start()

        function new(string name = "axi4lite_ral_seq"); super.new(name); endfunction

        task body();
            uvm_status_e   status;
            uvm_reg_data_t rdata;

            if (regblock == null)
                `uvm_fatal("RAL_SEQ", "regblock handle not set")

            // RAL write to reg0
            regblock.reg0.write(status, 32'hFACE_F00D, .parent(this));
            if (status != UVM_IS_OK)
                `uvm_error("RAL_SEQ", "RAL write to reg0 failed")

            // RAL read from reg0
            regblock.reg0.read(status, rdata, .parent(this));
            `uvm_info("RAL_SEQ", $sformatf("reg0 mirror=0x%08h read=0x%08h",
                regblock.reg0.get_mirrored_value(), rdata), UVM_MEDIUM)

            // RAL read from RO reg2
            regblock.reg2.read(status, rdata, .parent(this));
            `uvm_info("RAL_SEQ", $sformatf("reg2 (RO) read=0x%08h", rdata), UVM_MEDIUM)

            // RAL write-1-clear to reg3
            regblock.reg3.write(status, 32'h0000_FFFF, .parent(this));
            regblock.reg3.read(status, rdata, .parent(this));
            `uvm_info("RAL_SEQ", $sformatf("reg3 after W1C: 0x%08h", rdata), UVM_MEDIUM)
        endtask
    endclass

    // ================================================================== //
    // Directed sequence — §2.3.2: randsequence grammar-based stimulus     //
    // randsequence is a pure SV construct that picks productions with     //
    // integer weights, analogous to a weighted BNF grammar.               //
    // num_rounds outer iterations; each inner iteration runs 3–6 txns.   //
    // ================================================================== //
    class axi4lite_directed_seq extends axi4lite_base_seq;
        `uvm_object_utils(axi4lite_directed_seq)

        int unsigned num_rounds = 5;

        function new(string name = "axi4lite_directed_seq");
            super.new(name);
        endfunction

        task body();
            logic [31:0] rval;
            repeat (num_rounds) begin
                // randsequence: weighted grammar — weights are integer literals.
                // WRITE:READ:WR_THEN_RD:W1C_CORNER at 3:2:4:1 ratio.
                randsequence (main)
                    main       : repeat ($urandom_range(3, 6)) txn;
                    txn        : WRITE      := 3
                               | READ       := 2
                               | WR_THEN_RD := 4
                               | W1C_CORNER := 1;

                    // Pick between REG0 and REG1 (RW registers) via $urandom
                    WRITE      : { write_reg(
                                       $urandom() & 1 ? 32'h0 : 32'h4,
                                       $urandom(), 4'hF); };

                    // Shift 0–3 by 2 bits → addresses 0x0, 0x4, 0x8, 0xC
                    READ       : { read_reg(32'($urandom_range(3) << 2), rval); };

                    // Write REG0, immediately read REG0
                    WR_THEN_RD : { write_reg(32'h0, $urandom(), 4'hF);
                                   read_reg(32'h0, rval); };

                    // W1C corner: clear lower 16 bits of REG3, then read (RC clears remaining)
                    W1C_CORNER : { write_reg(32'hC, 32'h0000_FFFF, 4'hF);
                                   read_reg(32'hC, rval); };
                endsequence
            end
        endtask
    endclass

    // ================================================================== //
    // Virtual sequence base — accesses vsequencer's axi_sqr handle        //
    // ================================================================== //
    class axi4lite_vseq_base extends uvm_sequence;
        `uvm_object_utils(axi4lite_vseq_base)
        // p_sequencer is the virtual sequencer; cast in body()
        `uvm_declare_p_sequencer(axi4lite_vsequencer)

        function new(string name = "axi4lite_vseq_base"); super.new(name); endfunction

        // Convenience: start a subsequence on the real AXI sequencer
        task start_on_axi(uvm_sequence #(axi4lite_seq_item) seq);
            seq.start(p_sequencer.axi_sqr, this);
        endtask
    endclass

    // ================================================================== //
    // Stress virtual sequence — runs multiple subsequences concurrently    //
    // Uses uvm_event for synchronization between forks.                   //
    // ================================================================== //
    class axi4lite_stress_vseq extends axi4lite_vseq_base;
        `uvm_object_utils(axi4lite_stress_vseq)

        int unsigned rounds = 3;

        function new(string name = "axi4lite_stress_vseq"); super.new(name); endfunction

        task body();
            uvm_event start_ev = uvm_event_pool::get_global("stress_start");
            uvm_barrier sync_bar;
            axi4lite_rand_seq  rseq;
            axi4lite_strb_seq  sseq;

            // uvm_barrier: all threads must arrive before any proceeds
            sync_bar = new("sync_bar", rounds);

            repeat (rounds) begin
                rseq           = axi4lite_rand_seq::type_id::create("rseq");
                rseq.num_txns  = 10;
                sseq           = axi4lite_strb_seq::type_id::create("sseq");

                start_ev.trigger();

                // fork-join_any: both start; body continues when the first finishes
                fork
                    begin
                        start_on_axi(rseq);
                        sync_bar.wait_for();
                    end
                    begin
                        start_on_axi(sseq);
                        sync_bar.wait_for();
                    end
                join_any
                disable fork;
            end

            `uvm_info("STRESS", $sformatf("Stress vseq done after %0d rounds", rounds), UVM_MEDIUM)
        endtask
    endclass

    // ================================================================== //
    // Back-pressure virtual sequence — §2.5.1                            //
    // Reads back-pressure cfg for logging, then drives mixed traffic to  //
    // exercise handle_b_channel / handle_r_channel in the driver.        //
    // The bp_mode is configured by the test on cfg before run_phase.    //
    // ================================================================== //
    class axi4lite_bp_seq extends axi4lite_vseq_base;
        `uvm_object_utils(axi4lite_bp_seq)

        int unsigned num_txns = 30;

        function new(string name = "axi4lite_bp_seq"); super.new(name); endfunction

        task body();
            axi4lite_agent_cfg cfg;
            axi4lite_rand_seq  rseq;
            axi4lite_wr_rd_seq wrrd;

            // Log bp mode — demonstrates config_db lookup from sequence context
            if (uvm_config_db #(axi4lite_agent_cfg)::get(
                    p_sequencer, "", "cfg", cfg))
                `uvm_info("BP_SEQ", $sformatf(
                    "bready_mode=%s  rready_mode=%s  bp_deassert=%0d",
                    cfg.bready_mode.name(), cfg.rready_mode.name(),
                    cfg.bp_deassert_cycles), UVM_MEDIUM)
            else
                `uvm_warning("BP_SEQ", "cfg not found in config_db")

            rseq = axi4lite_rand_seq::type_id::create("rseq");
            rseq.num_txns = num_txns;
            start_on_axi(rseq);

            wrrd = axi4lite_wr_rd_seq::type_id::create("wrrd");
            start_on_axi(wrrd);

            `uvm_info("BP_SEQ", "Back-pressure traffic complete", UVM_MEDIUM)
        endtask
    endclass

    // ================================================================== //
    // Reset virtual sequence — §2.8                                        //
    // Drives aresetn via rst_if; runs a configurable scenario then        //
    // verifies DUT recovery via a read-back after reset release.          //
    // Demonstrates: separate reset interface, interface task, virtual     //
    // sequencer with multiple vif handles, scenario-parameterized testing. //
    // ================================================================== //

    // One reset scenario descriptor — parameterises what traffic to send
    // before asserting reset and what to verify after recovery.
    typedef struct {
        string    name;
        bit [1:0] pre_reset_op;   // 0=none 1=aw_only 2=w_only 3=full_write
        int unsigned hold_cycles; // reset assertion duration
    } rst_scenario_t;

    class axi4lite_reset_vseq extends axi4lite_vseq_base;
        `uvm_object_utils(axi4lite_reset_vseq)

        // Scenarios exercised in order (cold, mid-AW, mid-W, glitch, repeated)
        rst_scenario_t scenarios[] = '{
            '{ "cold_reset",           2'd0, 5  },
            '{ "reset_during_full_wr", 2'd3, 5  },
            '{ "glitch_reset",         2'd3, 1  },
            '{ "repeated_resets",      2'd0, 3  }
        };

        function new(string name = "axi4lite_reset_vseq"); super.new(name); endfunction

        task body();
            if (p_sequencer.rst_vif == null)
                `uvm_fatal("RST_SEQ", "rst_vif handle is null — not wired in env")

            foreach (scenarios[i]) begin
                run_scenario(scenarios[i]);
                // After each reset, allow a few clock cycles before next scenario
                repeat (3) @(posedge p_sequencer.rst_vif.clk);
            end

            // Stress: repeated resets every 20 cycles for 10 iterations
            run_repeated_resets(10, 20);

            `uvm_info("RST_SEQ", "All reset scenarios complete", UVM_MEDIUM)
        endtask

        // ----------------------------------------------------------------
        // Execute one scenario: pre-reset traffic → assert reset → verify
        // ----------------------------------------------------------------
        task run_scenario(rst_scenario_t sc);
            axi4lite_write_seq wr;
            axi4lite_read_seq  rd;
            uvm_status_e       status;
            uvm_reg_data_t     rval;

            `uvm_info("RST_SEQ", $sformatf(
                ">>> Scenario: %s  pre_op=%0d  hold=%0d cycles",
                sc.name, sc.pre_reset_op, sc.hold_cycles), UVM_MEDIUM)

            // Pre-reset traffic
            case (sc.pre_reset_op)
                2'd3: begin  // complete write to REG0 before reset
                    wr       = axi4lite_write_seq::type_id::create("pre_wr");
                    wr.addr  = 32'h0;
                    wr.data  = 32'hCAFE_BABE;
                    wr.strb  = 4'hF;
                    wr.start(p_sequencer.axi_sqr, this);
                end
                default: ;  // no pre-reset traffic for cold/glitch cases
            endcase

            // Assert reset via rst_if task
            p_sequencer.rst_vif.assert_reset(sc.hold_cycles);
            uvm_event_pool::get_global("axi4l_reset_done").trigger();
            `uvm_info("RST_SEQ", $sformatf("%s: reset released", sc.name), UVM_HIGH)

            // Allow DUT to settle
            repeat (3) @(posedge p_sequencer.rst_vif.clk);

            // Verify recovery: REG0 should be back to 0 (reset value)
            rd      = axi4lite_read_seq::type_id::create("post_rd");
            rd.addr = 32'h0;
            rd.start(p_sequencer.axi_sqr, this);

            if (rd.rsp_item == null)
                `uvm_warning("RST_SEQ", $sformatf(
                    "%s: could not retrieve response item", sc.name))
            else begin
                if (rd.rsp_item.data !== 32'h0)
                    `uvm_error("RST_SEQ", $sformatf(
                        "%s: REG0 != 0 after reset; got 0x%08h", sc.name, rd.rsp_item.data))
                else
                    `uvm_info("RST_SEQ", $sformatf(
                        "%s: REG0=0x%08h after reset — PASS", sc.name, rd.rsp_item.data), UVM_MEDIUM)
            end

            // Verify REG3 reset value (0xFFFF_FFFF)
            rd      = axi4lite_read_seq::type_id::create("reg3_rd");
            rd.addr = 32'hC;
            rd.start(p_sequencer.axi_sqr, this);

            if (rd.rsp_item != null) begin
                if (rd.rsp_item.data !== 32'hFFFF_FFFF)
                    `uvm_error("RST_SEQ", $sformatf(
                        "%s: REG3 != 0xFFFF_FFFF after reset; got 0x%08h",
                        sc.name, rd.rsp_item.data))
                else
                    `uvm_info("RST_SEQ", $sformatf(
                        "%s: REG3=0x%08h — PASS", sc.name, rd.rsp_item.data), UVM_MEDIUM)
            end
        endtask

        // ----------------------------------------------------------------
        // Stress: repeated resets at fixed intervals
        // ----------------------------------------------------------------
        task run_repeated_resets(int unsigned count, int unsigned interval_cycles);
            axi4lite_rand_seq  rseq;
            `uvm_info("RST_SEQ",
                $sformatf("Repeated resets: %0d × every ~%0d cycles", count, interval_cycles),
                UVM_MEDIUM)

            repeat (count) begin
                // Kick off background traffic then reset mid-flight
                fork
                    begin
                        rseq          = axi4lite_rand_seq::type_id::create("rr_seq");
                        rseq.num_txns = 3;
                        rseq.start(p_sequencer.axi_sqr, this);
                    end
                    begin
                        repeat (interval_cycles) @(posedge p_sequencer.rst_vif.clk);
                        p_sequencer.rst_vif.assert_reset(3);
                        uvm_event_pool::get_global("axi4l_reset_done").trigger();
                    end
                join_any
                disable fork;  // kill whichever branch is still running

                // Re-sync: wait a few more cycles for DUT to settle
                repeat (5) @(posedge p_sequencer.rst_vif.clk);
            end
        endtask
    endclass

    // ================================================================== //
    // Sequence library registrations — §2.3.1                             //
    // uvm_add_to_seq_lib is a package-scope macro; must appear after all  //
    // referenced class definitions. Registers each sequence as an         //
    // equally-weighted candidate for axi4lite_seq_library selection.      //
    // ================================================================== //
    `uvm_add_to_seq_lib(axi4lite_write_seq,    axi4lite_seq_library)
    `uvm_add_to_seq_lib(axi4lite_read_seq,     axi4lite_seq_library)
    `uvm_add_to_seq_lib(axi4lite_wr_rd_seq,    axi4lite_seq_library)
    `uvm_add_to_seq_lib(axi4lite_rand_seq,     axi4lite_seq_library)
    `uvm_add_to_seq_lib(axi4lite_strb_seq,     axi4lite_seq_library)
    `uvm_add_to_seq_lib(axi4lite_directed_seq, axi4lite_seq_library)
    // Corner sequences (from axi4lite_corner_seqs_pkg):
    `uvm_add_to_seq_lib(axi4lite_oob_addr_seq,   axi4lite_seq_library)
    `uvm_add_to_seq_lib(axi4lite_oob_read_seq,   axi4lite_seq_library)
    `uvm_add_to_seq_lib(axi4lite_all_zeros_seq,   axi4lite_seq_library)
    `uvm_add_to_seq_lib(axi4lite_all_ones_seq,    axi4lite_seq_library)

endpackage
`endif
