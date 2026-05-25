`ifndef TILELINK_SEQ_LIB_PKG_SV
`define TILELINK_SEQ_LIB_PKG_SV

package tilelink_seq_lib_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tilelink_agent_pkg::*;

    // Base sequence — knobs for opcode mix, count, source distribution.
    class tilelink_base_seq extends uvm_sequence #(tilelink_seq_item);
        `uvm_object_utils(tilelink_base_seq)

        int unsigned n = 20;

        function new(string name = "tilelink_base_seq");
            super.new(name);
        endfunction

        task body();
            tilelink_seq_item req;
            repeat (n) begin
                req = tilelink_seq_item::type_id::create("req");
                start_item(req);
                if (!req.randomize())
                    `uvm_fatal("TLSEQ", "randomize failed")
                finish_item(req);
            end
        endtask
    endclass

    // Directed single-write sequence with caller-set fields.
    class tilelink_write_seq extends uvm_sequence #(tilelink_seq_item);
        `uvm_object_utils(tilelink_write_seq)
        rand bit [31:0] addr;
        rand bit [31:0] data;
        rand bit [3:0]  mask = 4'hF;
        rand bit [3:0]  source = 4'h1;

        function new(string name = "tilelink_write_seq");
            super.new(name);
        endfunction

        task body();
            tilelink_seq_item req;
            req = tilelink_seq_item::type_id::create("req");
            start_item(req);
            req.opcode = TLA_PUT_FULL;
            req.addr   = addr;
            req.data   = data;
            req.mask   = mask;
            req.source = source;
            req.size   = 3'd2;
            req.param  = 3'd0;
            req.addr.rand_mode(0);
            req.opcode.rand_mode(0);
            req.data.rand_mode(0);
            req.mask.rand_mode(0);
            req.source.rand_mode(0);
            if (!req.randomize())
                `uvm_fatal("TLSEQ", "write_seq randomize failed")
            finish_item(req);
        endtask
    endclass

    class tilelink_read_seq extends uvm_sequence #(tilelink_seq_item);
        `uvm_object_utils(tilelink_read_seq)
        rand bit [31:0] addr;
        rand bit [3:0]  source = 4'h2;

        function new(string name = "tilelink_read_seq");
            super.new(name);
        endfunction

        task body();
            tilelink_seq_item req;
            req = tilelink_seq_item::type_id::create("req");
            start_item(req);
            req.opcode = TLA_GET;
            req.addr   = addr;
            req.mask   = 4'hF;
            req.source = source;
            req.size   = 3'd2;
            req.param  = 3'd0;
            req.addr.rand_mode(0);
            req.opcode.rand_mode(0);
            req.mask.rand_mode(0);
            req.source.rand_mode(0);
            if (!req.randomize())
                `uvm_fatal("TLSEQ", "read_seq randomize failed")
            finish_item(req);
        endtask
    endclass

    // Multi-source pipelined sequence — issues N items back-to-back with
    // distinct sources so the bridge's MAX_OUTSTANDING > 1 case is hit.
    class tilelink_multisrc_seq extends uvm_sequence #(tilelink_seq_item);
        `uvm_object_utils(tilelink_multisrc_seq)
        int unsigned n = 8;

        function new(string name = "tilelink_multisrc_seq");
            super.new(name);
        endfunction

        task body();
            tilelink_seq_item req;
            for (int i = 0; i < n; i++) begin
                req = tilelink_seq_item::type_id::create($sformatf("req_%0d", i));
                start_item(req);
                if (!req.randomize() with { source == i[3:0]; })
                    `uvm_fatal("TLSEQ", "multisrc randomize failed")
                finish_item(req);
            end
        endtask
    endclass

    // OOB denial sequence — uses tilelink_oob_item subclass.
    class tilelink_oob_seq extends uvm_sequence #(tilelink_seq_item);
        `uvm_object_utils(tilelink_oob_seq)
        int unsigned n = 4;

        function new(string name = "tilelink_oob_seq");
            super.new(name);
        endfunction

        task body();
            tilelink_oob_item req;
            repeat (n) begin
                req = tilelink_oob_item::type_id::create("req_oob");
                start_item(req);
                if (!req.randomize())
                    `uvm_fatal("TLSEQ", "oob randomize failed")
                finish_item(req);
            end
        endtask
    endclass

    // Illegal-opcode denial sequence.
    class tilelink_illegal_seq extends uvm_sequence #(tilelink_seq_item);
        `uvm_object_utils(tilelink_illegal_seq)
        int unsigned n = 4;

        function new(string name = "tilelink_illegal_seq");
            super.new(name);
        endfunction

        task body();
            tilelink_illegal_op_item req;
            repeat (n) begin
                req = tilelink_illegal_op_item::type_id::create("req_ill");
                start_item(req);
                if (!req.randomize())
                    `uvm_fatal("TLSEQ", "illegal randomize failed")
                finish_item(req);
            end
        endtask
    endclass

endpackage
`endif
