`ifndef AXI4LITE_SEQ_LIB_PKG_SV
`define AXI4LITE_SEQ_LIB_PKG_SV

package axi4lite_seq_lib_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import axi4lite_agent_pkg::*;
    import axi4lite_ral_pkg::*;
    import axi4lite_env_pkg::*;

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

        rand logic [31:0] addr;
        logic [31:0]      rdata;

        constraint c_addr { addr inside {32'h0, 32'h4, 32'h8, 32'hC}; }

        function new(string name = "axi4lite_read_seq"); super.new(name); endfunction

        task body();
            axi4lite_seq_item rsp;
            `uvm_do_with(req, { access == UVM_READ; req.addr == local::addr; })
            // Demonstrate explicit get_response
            get_response(rsp);
            rdata = rsp.data;
            `uvm_info("RD_SEQ", $sformatf("addr=0x%h data=0x%08h resp=0x%h",
                addr, rdata, rsp.resp), UVM_HIGH)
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
    // ================================================================== //
    class axi4lite_strb_seq extends axi4lite_base_seq;
        `uvm_object_utils(axi4lite_strb_seq)
        function new(string name = "axi4lite_strb_seq"); super.new(name); endfunction

        task body();
            logic [3:0] strb_vals[$] = '{4'h1, 4'h2, 4'h4, 4'h8,
                                         4'h3, 4'h5, 4'hA, 4'hF};
            logic [31:0] rval;
            // Demonstrate queue iteration
            foreach (strb_vals[i]) begin
                write_reg(32'h0, $urandom(), strb_vals[i]);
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

endpackage
`endif
