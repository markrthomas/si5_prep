`ifndef AXI4LITE_SEQ_LIB_PKG_SV
`define AXI4LITE_SEQ_LIB_PKG_SV

package axi4lite_seq_lib_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import axi4lite_agent_pkg::*;

    // ------------------------------------------------------------------ //
    // Single write
    // ------------------------------------------------------------------ //
    class axi4lite_write_seq extends uvm_sequence #(axi4lite_seq_item);
        `uvm_object_utils(axi4lite_write_seq)

        rand logic [31:0] addr;
        rand logic [31:0] data;
        rand logic [3:0]  strb;

        constraint c_addr { addr inside {32'h0, 32'h4, 32'h8, 32'hC}; }
        constraint c_strb { strb != 4'h0; }

        function new(string name = "axi4lite_write_seq");
            super.new(name);
        endfunction

        task body();
            axi4lite_seq_item item = axi4lite_seq_item::type_id::create("item");
            start_item(item);
            if (!item.randomize() with {
                    access == UVM_WRITE;
                    item.addr == local::addr;
                    item.data == local::data;
                    item.strb == local::strb;
                })
                `uvm_fatal("SEQ", "Randomization failed")
            finish_item(item);
        endtask
    endclass

    // ------------------------------------------------------------------ //
    // Single read
    // ------------------------------------------------------------------ //
    class axi4lite_read_seq extends uvm_sequence #(axi4lite_seq_item);
        `uvm_object_utils(axi4lite_read_seq)

        rand logic [31:0] addr;
        logic [31:0]      rdata;

        constraint c_addr { addr inside {32'h0, 32'h4, 32'h8, 32'hC}; }

        function new(string name = "axi4lite_read_seq");
            super.new(name);
        endfunction

        task body();
            axi4lite_seq_item item = axi4lite_seq_item::type_id::create("item");
            start_item(item);
            if (!item.randomize() with {
                    access == UVM_READ;
                    item.addr == local::addr;
                })
                `uvm_fatal("SEQ", "Randomization failed")
            finish_item(item);
            rdata = item.data;
        endtask
    endclass

    // ------------------------------------------------------------------ //
    // Random register walk — N random reads and writes
    // ------------------------------------------------------------------ //
    class axi4lite_rand_seq extends uvm_sequence #(axi4lite_seq_item);
        `uvm_object_utils(axi4lite_rand_seq)

        int unsigned num_txns = 20;

        function new(string name = "axi4lite_rand_seq");
            super.new(name);
        endfunction

        task body();
            axi4lite_seq_item item;
            repeat (num_txns) begin
                item = axi4lite_seq_item::type_id::create("item");
                start_item(item);
                if (!item.randomize())
                    `uvm_fatal("SEQ", "Randomization failed")
                finish_item(item);
            end
        endtask
    endclass

    // ------------------------------------------------------------------ //
    // Write-then-readback sequence for reg0/reg1
    // ------------------------------------------------------------------ //
    class axi4lite_wr_rd_seq extends uvm_sequence #(axi4lite_seq_item);
        `uvm_object_utils(axi4lite_wr_rd_seq)

        function new(string name = "axi4lite_wr_rd_seq");
            super.new(name);
        endfunction

        task body();
            axi4lite_write_seq wr_seq;
            axi4lite_read_seq  rd_seq;

            foreach (logic [1:0] reg_idx = 0; reg_idx < 2; reg_idx++) begin
                wr_seq      = axi4lite_write_seq::type_id::create("wr_seq");
                wr_seq.addr = reg_idx * 4;
                wr_seq.data = $urandom();
                wr_seq.strb = 4'hF;
                wr_seq.start(m_sequencer);

                rd_seq      = axi4lite_read_seq::type_id::create("rd_seq");
                rd_seq.addr = reg_idx * 4;
                rd_seq.start(m_sequencer);
            end
        endtask
    endclass

endpackage
`endif
