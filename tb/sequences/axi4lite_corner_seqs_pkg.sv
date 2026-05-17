`ifndef AXI4LITE_CORNER_SEQS_PKG_SV
`define AXI4LITE_CORNER_SEQS_PKG_SV

// Directed corner-case sequences (§2.3.3).
// Compiled before axi4lite_seq_lib_pkg so the library can register them.
// Imports only axi4lite_agent_pkg — no dependency on seq_lib_pkg.

package axi4lite_corner_seqs_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import axi4lite_agent_pkg::*;

    // ================================================================== //
    // OOB address sequence — §2.3.3                                       //
    // Sends num_txns writes to out-of-range addresses via                 //
    // axi4lite_err_seq_item; expects SLVERR each.                         //
    // Demonstrates constraint_mode override via explicit subclass instead  //
    // of factory, and start_item/randomize()/finish_item explicit flow.   //
    // ================================================================== //
    class axi4lite_oob_addr_seq extends uvm_sequence #(axi4lite_seq_item);
        `uvm_object_utils(axi4lite_oob_addr_seq)

        int unsigned num_txns = 8;

        function new(string name = "axi4lite_oob_addr_seq");
            super.new(name);
        endfunction

        task body();
            axi4lite_err_seq_item err_item;
            axi4lite_seq_item     rsp;
            repeat (num_txns) begin
                // Construct error item directly so OOB constraints are active
                // regardless of factory override context.
                err_item = axi4lite_err_seq_item::type_id::create("oob");
                start_item(err_item);
                if (!err_item.randomize() with {
                    access == UVM_WRITE;
                    strb   == 4'hF;
                }) `uvm_fatal("OOB_RAND", "OOB address randomization failed")
                finish_item(err_item);
                get_response(rsp);
                if (rsp.resp != 2'b10)
                    `uvm_error("OOB_SEQ", $sformatf(
                        "addr=0x%08h expected SLVERR, got resp=0x%h",
                        err_item.addr, rsp.resp))
                else
                    `uvm_info("OOB_SEQ", $sformatf(
                        "addr=0x%08h resp=0x%h SLVERR-ok",
                        err_item.addr, rsp.resp), UVM_MEDIUM)
            end
        endtask
    endclass

    // ================================================================== //
    // OOB read sequence — mirrors the write-side OOB test and verifies   //
    // that high address bits do not alias back into the valid register   //
    // window. The expected response is SLVERR with zero read data.       //
    // ================================================================== //
    class axi4lite_oob_read_seq extends uvm_sequence #(axi4lite_seq_item);
        `uvm_object_utils(axi4lite_oob_read_seq)

        int unsigned num_txns = 8;

        function new(string name = "axi4lite_oob_read_seq");
            super.new(name);
        endfunction

        task body();
            axi4lite_err_seq_item err_item;
            axi4lite_seq_item     rsp;
            repeat (num_txns) begin
                err_item = axi4lite_err_seq_item::type_id::create("oob_rd");
                start_item(err_item);
                if (!err_item.randomize() with {
                    access == UVM_READ;
                }) `uvm_fatal("OOB_RD_RAND", "OOB read address randomization failed")
                finish_item(err_item);
                get_response(rsp);
                if (rsp.resp != 2'b10 || rsp.data != 32'h0)
                    `uvm_error("OOB_RD_SEQ", $sformatf(
                        "addr=0x%08h expected SLVERR/0 data, got resp=0x%h data=0x%08h",
                        err_item.addr, rsp.resp, rsp.data))
                else
                    `uvm_info("OOB_RD_SEQ", $sformatf(
                        "addr=0x%08h resp=0x%h data=0x%08h",
                        err_item.addr, rsp.resp, rsp.data), UVM_MEDIUM)
            end
        endtask
    endclass

    // ================================================================== //
    // AW-before-W sequence — §2.3.3                                       //
    // Uses inject_delay so the driver idles before AW+W. With §2.5       //
    // driver enhancement (true channel separation) this would truly       //
    // assert AW first and W gap_cycles later, exercising WS_AW FSM path.  //
    // ================================================================== //
    class axi4lite_aw_before_w_seq extends uvm_sequence #(axi4lite_seq_item);
        `uvm_object_utils(axi4lite_aw_before_w_seq)

        int unsigned num_txns   = 5;
        int unsigned gap_cycles = 3;

        function new(string name = "axi4lite_aw_before_w_seq");
            super.new(name);
        endfunction

        task body();
            axi4lite_seq_item item;
            repeat (num_txns) begin
                item = axi4lite_seq_item::type_id::create("aw_item");
                start_item(item);
                if (!item.randomize() with {
                    access       == UVM_WRITE;
                    addr         inside {32'h0, 32'h4};
                    inject_delay == local::gap_cycles;
                    strb         == 4'hF;
                }) `uvm_fatal("AW_RAND", "AW-before-W randomization failed")
                finish_item(item);
            end
        endtask
    endclass

    // ================================================================== //
    // W-before-AW sequence — §2.3.3                                       //
    // Demonstrates WS_W FSM path intent; gap_cycles varies each item.    //
    // True W-first ordering requires §2.5 driver channel control.        //
    // ================================================================== //
    class axi4lite_w_before_aw_seq extends uvm_sequence #(axi4lite_seq_item);
        `uvm_object_utils(axi4lite_w_before_aw_seq)

        int unsigned num_txns = 5;

        function new(string name = "axi4lite_w_before_aw_seq");
            super.new(name);
        endfunction

        task body();
            axi4lite_seq_item item;
            repeat (num_txns) begin
                item = axi4lite_seq_item::type_id::create("w_item");
                start_item(item);
                if (!item.randomize() with {
                    access       == UVM_WRITE;
                    addr         inside {32'h0, 32'h4};
                    inject_delay inside {[1:5]};
                    strb         == 4'hF;
                }) `uvm_fatal("W_RAND", "W-before-AW randomization failed")
                finish_item(item);
            end
        endtask
    endclass

    // ================================================================== //
    // All-zeros sequence — §2.3.3                                         //
    // Writes 0x00000000 to REG0 and REG1, then reads back.               //
    // Demonstrates explicit start_item/randomize/finish_item with inline  //
    // data constraint (data == 32'h0 consistent with no data constraint). //
    // ================================================================== //
    class axi4lite_all_zeros_seq extends uvm_sequence #(axi4lite_seq_item);
        `uvm_object_utils(axi4lite_all_zeros_seq)

        function new(string name = "axi4lite_all_zeros_seq");
            super.new(name);
        endfunction

        task body();
            axi4lite_seq_item item, rsp;
            logic [31:0] addrs[2] = '{32'h0, 32'h4};
            // Writes
            foreach (addrs[i]) begin
                item = axi4lite_seq_item::type_id::create($sformatf("wr_z%0d", i));
                start_item(item);
                if (!item.randomize() with {
                    access == UVM_WRITE;
                    addr   == local::addrs[i];
                    data   == 32'h0;
                    strb   == 4'hF;
                }) `uvm_fatal("ZERO_RAND", "All-zeros write randomization failed")
                finish_item(item);
            end
            // Readbacks
            foreach (addrs[i]) begin
                item = axi4lite_seq_item::type_id::create($sformatf("rd_z%0d", i));
                start_item(item);
                if (!item.randomize() with {
                    access == UVM_READ;
                    addr   == local::addrs[i];
                }) `uvm_fatal("ZERO_RAND", "All-zeros read randomization failed")
                finish_item(item);
                get_response(rsp);
                `uvm_info("ALL_ZEROS", $sformatf(
                    "addr=0x%h data=0x%08h", addrs[i], rsp.data), UVM_MEDIUM)
            end
        endtask
    endclass

    // ================================================================== //
    // All-ones sequence — §2.3.3                                          //
    // Writes 0xFFFFFFFF to REG0 and REG1, then reads back.               //
    // ================================================================== //
    class axi4lite_all_ones_seq extends uvm_sequence #(axi4lite_seq_item);
        `uvm_object_utils(axi4lite_all_ones_seq)

        function new(string name = "axi4lite_all_ones_seq");
            super.new(name);
        endfunction

        task body();
            axi4lite_seq_item item, rsp;
            logic [31:0] addrs[2] = '{32'h0, 32'h4};
            // Writes
            foreach (addrs[i]) begin
                item = axi4lite_seq_item::type_id::create($sformatf("wr_o%0d", i));
                start_item(item);
                if (!item.randomize() with {
                    access == UVM_WRITE;
                    addr   == local::addrs[i];
                    data   == 32'hFFFF_FFFF;
                    strb   == 4'hF;
                }) `uvm_fatal("ONES_RAND", "All-ones write randomization failed")
                finish_item(item);
            end
            // Readbacks
            foreach (addrs[i]) begin
                item = axi4lite_seq_item::type_id::create($sformatf("rd_o%0d", i));
                start_item(item);
                if (!item.randomize() with {
                    access == UVM_READ;
                    addr   == local::addrs[i];
                }) `uvm_fatal("ONES_RAND", "All-ones read randomization failed")
                finish_item(item);
                get_response(rsp);
                `uvm_info("ALL_ONES", $sformatf(
                    "addr=0x%h data=0x%08h", addrs[i], rsp.data), UVM_MEDIUM)
            end
        endtask
    endclass

endpackage
`endif
