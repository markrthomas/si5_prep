`ifndef AXI4LITE_RAL_PKG_SV
`define AXI4LITE_RAL_PKG_SV

// UVM Register Abstraction Layer for axi4lite_slave.
// Provides: register classes, block, map, and bus adapter.
package axi4lite_ral_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import axi4lite_agent_pkg::*;

    // ================================================================== //
    // REG0 — 32-bit R/W, reset = 0x0                                     //
    // ================================================================== //
    class axi4lite_reg0 extends uvm_reg;
        `uvm_object_utils(axi4lite_reg0)
        rand uvm_reg_field data_f;

        function new(string name = "axi4lite_reg0");
            super.new(name, 32, UVM_NO_COVERAGE);
        endfunction

        function void build();
            data_f = uvm_reg_field::type_id::create("data_f");
            data_f.configure(this, 32, 0, "RW", 0, 32'h0, 1, 1, 1);
        endfunction
    endclass

    // ================================================================== //
    // REG1 — 32-bit R/W, reset = 0x0                                     //
    // ================================================================== //
    class axi4lite_reg1 extends uvm_reg;
        `uvm_object_utils(axi4lite_reg1)
        rand uvm_reg_field data_f;

        function new(string name = "axi4lite_reg1");
            super.new(name, 32, UVM_NO_COVERAGE);
        endfunction

        function void build();
            data_f = uvm_reg_field::type_id::create("data_f");
            data_f.configure(this, 32, 0, "RW", 0, 32'h0, 1, 1, 1);
        endfunction
    endclass

    // ================================================================== //
    // REG2 — 32-bit RO, reset = 0xDEAD_BEEF                              //
    // ================================================================== //
    class axi4lite_reg2 extends uvm_reg;
        `uvm_object_utils(axi4lite_reg2)
        uvm_reg_field data_f;

        function new(string name = "axi4lite_reg2");
            super.new(name, 32, UVM_NO_COVERAGE);
        endfunction

        function void build();
            data_f = uvm_reg_field::type_id::create("data_f");
            data_f.configure(this, 32, 0, "RO", 0, 32'hDEAD_BEEF, 1, 0, 1);
        endfunction
    endclass

    // ================================================================== //
    // REG3 — 32-bit W1C, reset = 0xFFFF_FFFF                             //
    // Note: clear-on-read (RC) is handled by the scoreboard shadow model  //
    // since UVM RAL has no built-in W1C+RC combined access type.         //
    // ================================================================== //
    class axi4lite_reg3 extends uvm_reg;
        `uvm_object_utils(axi4lite_reg3)
        rand uvm_reg_field data_f;

        function new(string name = "axi4lite_reg3");
            super.new(name, 32, UVM_NO_COVERAGE);
        endfunction

        function void build();
            data_f = uvm_reg_field::type_id::create("data_f");
            // W1C: writing 1 clears the bit; reset value = all ones
            data_f.configure(this, 32, 0, "W1C", 0, 32'hFFFF_FFFF, 1, 1, 1);
        endfunction
    endclass

    // ================================================================== //
    // Register block                                                       //
    // ================================================================== //
    class axi4lite_reg_block extends uvm_reg_block;
        `uvm_object_utils(axi4lite_reg_block)

        rand axi4lite_reg0 reg0;
        rand axi4lite_reg1 reg1;
             axi4lite_reg2 reg2;
        rand axi4lite_reg3 reg3;

        uvm_reg_map axi4lite_map;

        function new(string name = "axi4lite_reg_block");
            super.new(name, UVM_NO_COVERAGE);
        endfunction

        function void build();
            reg0 = axi4lite_reg0::type_id::create("reg0");
            reg0.configure(this, null, "reg0");
            reg0.build();

            reg1 = axi4lite_reg1::type_id::create("reg1");
            reg1.configure(this, null, "reg1");
            reg1.build();

            reg2 = axi4lite_reg2::type_id::create("reg2");
            reg2.configure(this, null, "reg2");
            reg2.build();

            reg3 = axi4lite_reg3::type_id::create("reg3");
            reg3.configure(this, null, "reg3");
            reg3.build();

            axi4lite_map = create_map("axi4lite_map", 32'h0, 4, UVM_LITTLE_ENDIAN);
            axi4lite_map.add_reg(reg0, 32'h00, "RW");
            axi4lite_map.add_reg(reg1, 32'h04, "RW");
            axi4lite_map.add_reg(reg2, 32'h08, "RO");
            axi4lite_map.add_reg(reg3, 32'h0C, "W1C");

            lock_model();
        endfunction
    endclass

    // ================================================================== //
    // Bus adapter: translates between uvm_reg_bus_op and axi4lite_seq_item//
    // ================================================================== //
    class axi4lite_reg_adapter extends uvm_reg_adapter;
        `uvm_object_utils(axi4lite_reg_adapter)

        function new(string name = "axi4lite_reg_adapter");
            super.new(name);
            supports_byte_enable = 1;
            provides_responses   = 1;
        endfunction

        // RAL → bus: called before driving a register access
        function uvm_sequence_item reg2bus(const ref uvm_reg_bus_op rw);
            axi4lite_seq_item item;
            item        = axi4lite_seq_item::type_id::create("ral_item");
            item.access = (rw.kind == UVM_READ) ? UVM_READ : UVM_WRITE;
            item.addr   = rw.addr;
            item.data   = rw.data;
            item.strb   = (rw.byte_en == '1 || rw.kind == UVM_READ) ? 4'hF : rw.byte_en[3:0];
            return item;
        endfunction

        // bus → RAL: called after the bus item completes, updates rw with results
        function void bus2reg(uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
            axi4lite_seq_item item;
            if (!$cast(item, bus_item))
                `uvm_fatal("ADAPTER", "bus2reg: bus_item is not axi4lite_seq_item")
            rw.kind    = (item.access == UVM_READ) ? UVM_READ : UVM_WRITE;
            rw.addr    = item.addr;
            rw.data    = item.data;
            rw.byte_en = item.strb;
            rw.status  = (item.resp == 2'b00) ? UVM_IS_OK : UVM_NOT_OK;
        endfunction
    endclass

endpackage
`endif
