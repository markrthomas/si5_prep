`ifndef AXI4LITE_AGENT_PKG_SV
`define AXI4LITE_AGENT_PKG_SV

package axi4lite_agent_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    // ------------------------------------------------------------------ //
    // Sequence item
    // ------------------------------------------------------------------ //
    class axi4lite_seq_item extends uvm_sequence_item;
        `uvm_object_utils_begin(axi4lite_seq_item)
            `uvm_field_enum(uvm_access_e, access,  UVM_ALL_ON)
            `uvm_field_int (addr,                  UVM_ALL_ON | UVM_HEX)
            `uvm_field_int (data,                  UVM_ALL_ON | UVM_HEX)
            `uvm_field_int (strb,                  UVM_ALL_ON | UVM_HEX)
            `uvm_field_int (resp,                  UVM_ALL_ON | UVM_HEX)
        `uvm_object_utils_end

        rand uvm_access_e  access; // UVM_READ or UVM_WRITE
        rand logic [31:0]  addr;
        rand logic [31:0]  data;
        rand logic [3:0]   strb;
             logic [1:0]   resp;

        constraint c_addr_aligned { addr[1:0] == 2'b00; }
        constraint c_addr_range   { addr inside {32'h0, 32'h4, 32'h8, 32'hC}; }
        constraint c_strb_write   { access == UVM_WRITE -> strb != 4'h0; }
        constraint c_strb_read    { access == UVM_READ  -> strb == 4'hF; }

        function new(string name = "axi4lite_seq_item");
            super.new(name);
        endfunction
    endclass

    // ------------------------------------------------------------------ //
    // Driver
    // ------------------------------------------------------------------ //
    class axi4lite_driver extends uvm_driver #(axi4lite_seq_item);
        `uvm_component_utils(axi4lite_driver)

        virtual axi4lite_if.driver_mp vif;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if (!uvm_config_db #(virtual axi4lite_if.driver_mp)::get(
                    this, "", "vif", vif))
                `uvm_fatal("CFG", "axi4lite_driver: vif not found")
        endfunction

        task run_phase(uvm_phase phase);
            axi4lite_seq_item item;
            // Idle
            vif.driver_cb.awvalid <= 0;
            vif.driver_cb.wvalid  <= 0;
            vif.driver_cb.bready  <= 1;
            vif.driver_cb.arvalid <= 0;
            vif.driver_cb.rready  <= 1;
            @(posedge vif.aclk iff vif.aresetn);

            forever begin
                seq_item_port.get_next_item(item);
                if (item.access == UVM_WRITE)
                    do_write(item);
                else
                    do_read(item);
                seq_item_port.item_done();
            end
        endtask

        task do_write(axi4lite_seq_item item);
            // Drive AW and W simultaneously
            vif.driver_cb.awaddr  <= item.addr;
            vif.driver_cb.awprot  <= 3'b000;
            vif.driver_cb.awvalid <= 1;
            vif.driver_cb.wdata   <= item.data;
            vif.driver_cb.wstrb   <= item.strb;
            vif.driver_cb.wvalid  <= 1;
            @(vif.driver_cb);

            // Wait for AW handshake
            while (!vif.driver_cb.awready) @(vif.driver_cb);
            vif.driver_cb.awvalid <= 0;

            // Wait for W handshake
            while (!vif.driver_cb.wready) @(vif.driver_cb);
            vif.driver_cb.wvalid <= 0;

            // Wait for B response
            while (!vif.driver_cb.bvalid) @(vif.driver_cb);
            item.resp = vif.driver_cb.bresp;
            @(vif.driver_cb);
        endtask

        task do_read(axi4lite_seq_item item);
            vif.driver_cb.araddr  <= item.addr;
            vif.driver_cb.arprot  <= 3'b000;
            vif.driver_cb.arvalid <= 1;
            @(vif.driver_cb);

            while (!vif.driver_cb.arready) @(vif.driver_cb);
            vif.driver_cb.arvalid <= 0;

            while (!vif.driver_cb.rvalid) @(vif.driver_cb);
            item.data = vif.driver_cb.rdata;
            item.resp = vif.driver_cb.rresp;
            @(vif.driver_cb);
        endtask
    endclass

    // ------------------------------------------------------------------ //
    // Monitor
    // ------------------------------------------------------------------ //
    class axi4lite_monitor extends uvm_monitor;
        `uvm_component_utils(axi4lite_monitor)

        virtual axi4lite_if.monitor_mp vif;
        uvm_analysis_port #(axi4lite_seq_item) ap;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            ap = new("ap", this);
            if (!uvm_config_db #(virtual axi4lite_if.monitor_mp)::get(
                    this, "", "vif", vif))
                `uvm_fatal("CFG", "axi4lite_monitor: vif not found")
        endfunction

        task run_phase(uvm_phase phase);
            fork
                monitor_writes();
                monitor_reads();
            join
        endtask

        task monitor_writes();
            axi4lite_seq_item item;
            forever begin
                // Wait for AW handshake
                @(vif.monitor_cb iff (vif.monitor_cb.awvalid && vif.monitor_cb.awready));
                item = axi4lite_seq_item::type_id::create("mon_wr");
                item.access = UVM_WRITE;
                item.addr   = vif.monitor_cb.awaddr;
                // Wait for W handshake
                @(vif.monitor_cb iff (vif.monitor_cb.wvalid && vif.monitor_cb.wready));
                item.data = vif.monitor_cb.wdata;
                item.strb = vif.monitor_cb.wstrb;
                // Wait for B response
                @(vif.monitor_cb iff (vif.monitor_cb.bvalid && vif.monitor_cb.bready));
                item.resp = vif.monitor_cb.bresp;
                ap.write(item);
            end
        endtask

        task monitor_reads();
            axi4lite_seq_item item;
            forever begin
                @(vif.monitor_cb iff (vif.monitor_cb.arvalid && vif.monitor_cb.arready));
                item = axi4lite_seq_item::type_id::create("mon_rd");
                item.access = UVM_READ;
                item.addr   = vif.monitor_cb.araddr;
                @(vif.monitor_cb iff (vif.monitor_cb.rvalid && vif.monitor_cb.rready));
                item.data = vif.monitor_cb.rdata;
                item.resp = vif.monitor_cb.rresp;
                ap.write(item);
            end
        endtask
    endclass

    // ------------------------------------------------------------------ //
    // Agent
    // ------------------------------------------------------------------ //
    class axi4lite_agent extends uvm_agent;
        `uvm_component_utils(axi4lite_agent)

        axi4lite_driver                  drv;
        axi4lite_monitor                 mon;
        uvm_sequencer #(axi4lite_seq_item) sqr;

        uvm_analysis_port #(axi4lite_seq_item) ap;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            ap = new("ap", this);
            mon = axi4lite_monitor::type_id::create("mon", this);
            if (get_is_active() == UVM_ACTIVE) begin
                drv = axi4lite_driver::type_id::create("drv", this);
                sqr = uvm_sequencer #(axi4lite_seq_item)::type_id::create("sqr", this);
            end
        endfunction

        function void connect_phase(uvm_phase phase);
            mon.ap.connect(ap);
            if (get_is_active() == UVM_ACTIVE)
                drv.seq_item_port.connect(sqr.seq_item_export);
        endfunction
    endclass

endpackage
`endif
