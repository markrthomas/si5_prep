`ifndef AXI4LITE_TEST_PKG_SV
`define AXI4LITE_TEST_PKG_SV

package axi4lite_test_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import axi4lite_agent_pkg::*;
    import axi4lite_env_pkg::*;
    import axi4lite_seq_lib_pkg::*;

    // ------------------------------------------------------------------ //
    // Base test
    // ------------------------------------------------------------------ //
    class axi4lite_base_test extends uvm_test;
        `uvm_component_utils(axi4lite_base_test)

        axi4lite_env env;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            env = axi4lite_env::type_id::create("env", this);
        endfunction

        // Convenience: run a sequence on the agent sequencer
        task run_seq(uvm_sequence #(axi4lite_seq_item) seq);
            seq.start(env.agent.sqr);
        endtask
    endclass

    // ------------------------------------------------------------------ //
    // Smoke test: single write + readback on reg0
    // ------------------------------------------------------------------ //
    class axi4lite_smoke_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_smoke_test)

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        task run_phase(uvm_phase phase);
            axi4lite_write_seq wr;
            axi4lite_read_seq  rd;
            phase.raise_objection(this);

            wr      = axi4lite_write_seq::type_id::create("wr");
            wr.addr = 32'h0;
            wr.data = 32'hA5A5_A5A5;
            wr.strb = 4'hF;
            run_seq(wr);

            rd      = axi4lite_read_seq::type_id::create("rd");
            rd.addr = 32'h0;
            run_seq(rd);

            phase.drop_objection(this);
        endtask
    endclass

    // ------------------------------------------------------------------ //
    // Rand test: random register accesses
    // ------------------------------------------------------------------ //
    class axi4lite_rand_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_rand_test)

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        task run_phase(uvm_phase phase);
            axi4lite_rand_seq seq;
            phase.raise_objection(this);
            seq          = axi4lite_rand_seq::type_id::create("seq");
            seq.num_txns = 50;
            run_seq(seq);
            phase.drop_objection(this);
        endtask
    endclass

    // ------------------------------------------------------------------ //
    // RO test: verify reg2 returns 0xDEAD_BEEF and ignores writes
    // ------------------------------------------------------------------ //
    class axi4lite_ro_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_ro_test)

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        task run_phase(uvm_phase phase);
            axi4lite_write_seq wr;
            axi4lite_read_seq  rd;
            phase.raise_objection(this);

            // Write to RO register (should be silently ignored)
            wr      = axi4lite_write_seq::type_id::create("wr");
            wr.addr = 32'h8;
            wr.data = 32'hDEAD_0000;
            wr.strb = 4'hF;
            run_seq(wr);

            // Read back — scoreboard expects 0xDEAD_BEEF
            rd      = axi4lite_read_seq::type_id::create("rd");
            rd.addr = 32'h8;
            run_seq(rd);

            phase.drop_objection(this);
        endtask
    endclass

    // ------------------------------------------------------------------ //
    // W1C test: verify reg3 clears bits on write-1 and clears on read
    // ------------------------------------------------------------------ //
    class axi4lite_w1c_test extends axi4lite_base_test;
        `uvm_component_utils(axi4lite_w1c_test)

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        task run_phase(uvm_phase phase);
            axi4lite_write_seq wr;
            axi4lite_read_seq  rd;
            phase.raise_objection(this);

            // Clear lower 16 bits via write-1
            wr      = axi4lite_write_seq::type_id::create("wr1");
            wr.addr = 32'hC;
            wr.data = 32'h0000_FFFF;
            wr.strb = 4'hF;
            run_seq(wr);

            // First read: expect 0xFFFF_0000, also clears remaining bits
            rd      = axi4lite_read_seq::type_id::create("rd1");
            rd.addr = 32'hC;
            run_seq(rd);

            // Second read: expect 0x0000_0000 (cleared on previous read)
            rd      = axi4lite_read_seq::type_id::create("rd2");
            rd.addr = 32'hC;
            run_seq(rd);

            phase.drop_objection(this);
        endtask
    endclass

endpackage
`endif
