`ifndef AXI4LITE_AGENT_PKG_SV
`define AXI4LITE_AGENT_PKG_SV

package axi4lite_agent_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import axi4lite_cfg_pkg::*;

    // ------------------------------------------------------------------ //
    // Packed struct: AXI4-Lite response fields used in callbacks          //
    // ------------------------------------------------------------------ //
    typedef struct packed {
        logic [1:0] bresp;
        logic [1:0] rresp;
    } axi4lite_resp_t;

    // ------------------------------------------------------------------ //
    // Sequence item                                                        //
    // ------------------------------------------------------------------ //
    class axi4lite_seq_item extends uvm_sequence_item;
        `uvm_object_utils_begin(axi4lite_seq_item)
            `uvm_field_enum(uvm_access_e, access, UVM_ALL_ON)
            `uvm_field_int (addr,                 UVM_ALL_ON | UVM_HEX)
            `uvm_field_int (data,                 UVM_ALL_ON | UVM_HEX)
            `uvm_field_int (strb,                 UVM_ALL_ON | UVM_HEX)
            `uvm_field_int (resp,                 UVM_ALL_ON | UVM_HEX)
            `uvm_field_int (inject_delay,         UVM_ALL_ON)
        `uvm_object_utils_end

        rand uvm_access_e  access;
        rand logic [31:0]  addr;
        rand logic [31:0]  data;
        rand logic [3:0]   strb;
             logic [1:0]   resp;          // filled in by driver
        rand int unsigned  inject_delay;  // inter-channel idle cycles

        // Timing metadata — populated by monitor; not part of stimulus identity
        longint unsigned  start_time_ps  = 0;   // simulation time of first handshake
        longint unsigned  end_time_ps    = 0;   // simulation time of last handshake
        int unsigned      aw_to_w_cycles = 0;   // cycles between AW and W (writes)

        // Standard valid addresses
        constraint c_addr_aligned { addr[1:0] == 2'b00; }
        constraint c_addr_range   { addr inside {32'h0, 32'h4, 32'h8, 32'hC}; }
        constraint c_strb_write   { access == UVM_WRITE -> strb != 4'h0; }
        constraint c_strb_read    { access == UVM_READ  -> strb == 4'hF; }
        constraint c_delay        { inject_delay inside {[0:4]}; }

        // solve access first so downstream constraints compose cleanly.
        // Without this, the solver may pick a (addr, strb) pair and only
        // then choose access — then c_strb_read fires and the only valid
        // strb is 4'hF, which biases the joint distribution away from the
        // strb=4'h0..4'hF range we want for writes. Solving access first
        // means strb is sampled from its full range when access==UVM_WRITE.
        constraint c_solve_order  { solve access before addr; solve access before strb; }

        function new(string name = "axi4lite_seq_item");
            super.new(name);
        endfunction

        // Deep copy
        function void do_copy(uvm_object rhs);
            axi4lite_seq_item rhs_;
            super.do_copy(rhs);
            if (!$cast(rhs_, rhs)) `uvm_fatal("CAST", "do_copy: type mismatch")
            access       = rhs_.access;
            addr         = rhs_.addr;
            data         = rhs_.data;
            strb         = rhs_.strb;
            resp         = rhs_.resp;
            inject_delay = rhs_.inject_delay;
        endfunction

        function bit do_compare(uvm_object rhs, uvm_comparer comparer);
            axi4lite_seq_item rhs_;
            if (!$cast(rhs_, rhs)) return 0;
            return (super.do_compare(rhs, comparer)
                    && access == rhs_.access
                    && addr   == rhs_.addr
                    && data   == rhs_.data
                    && strb   == rhs_.strb);
        endfunction

        function string convert2string();
            return $sformatf("%s addr=0x%08h data=0x%08h strb=0x%h resp=0x%h",
                access.name(), addr, data, strb, resp);
        endfunction
    endclass

    // ------------------------------------------------------------------ //
    // Error-injection subclass — shows factory override pattern            //
    // ------------------------------------------------------------------ //
    class axi4lite_err_seq_item extends axi4lite_seq_item;
        `uvm_object_utils(axi4lite_err_seq_item)
        localparam int ADDR_W_LOC = 32;
        // Override the base in-range constraint to provoke SLVERR.
        constraint c_addr_range { addr[ADDR_W_LOC-1:4] != '0; }
        function new(string name = "axi4lite_err_seq_item"); super.new(name); endfunction
    endclass

    // ================================================================== //
    // Callback base class — 'virtual class' with 'pure virtual' method   //
    // forces all concrete callbacks to identify themselves via cbs_kind() //
    // ================================================================== //
    virtual class axi4lite_drv_cbs extends uvm_callback;
        `uvm_object_utils(axi4lite_drv_cbs)
        function new(string name = "axi4lite_drv_cbs"); super.new(name); endfunction

        // Concrete callbacks MUST implement this — demonstrates pure virtual
        pure virtual function string cbs_kind();

        // Optional hooks with empty defaults
        virtual task pre_drive(axi4lite_seq_item item);  endtask
        virtual task post_drive(axi4lite_seq_item item); endtask
    endclass

    // ================================================================== //
    // Driver                                                               //
    // ================================================================== //
    class axi4lite_driver extends uvm_driver #(axi4lite_seq_item, axi4lite_seq_item);
        `uvm_component_utils(axi4lite_driver)
        `uvm_register_cb(axi4lite_driver, axi4lite_drv_cbs)

        axi4lite_agent_cfg cfg;
        virtual axi4lite_if.driver_mp vif;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if (!uvm_config_db #(axi4lite_agent_cfg)::get(this, "", "cfg", cfg))
                `uvm_fatal("CFG", "axi4lite_driver: cfg not found")
            cfg.check_cfg(get_full_name());
            vif = cfg.drv_vif;
        endfunction

        task run_phase(uvm_phase phase);
            axi4lite_seq_item req, rsp;
            idle_bus();
            @(posedge vif.aclk iff vif.aresetn);

            forever begin
                seq_item_port.get_next_item(req);
                `uvm_do_callbacks(axi4lite_driver, axi4lite_drv_cbs, pre_drive(req))

                rsp = axi4lite_seq_item::type_id::create("rsp");
                rsp.copy(req);

                if (req.access == UVM_WRITE)
                    do_write(req, rsp);
                else
                    do_read(req, rsp);

                `uvm_do_callbacks(axi4lite_driver, axi4lite_drv_cbs, post_drive(rsp))

                // Put response back so sequences can call get_response()
                seq_item_port.item_done(rsp);

                // Inter-transaction gap: idle bus for drv_idle_cycles clocks
                if (cfg.drv_idle_cycles > 0) begin
                    idle_bus();
                    repeat (cfg.drv_idle_cycles) @(vif.driver_cb);
                end
            end
        endtask

        task idle_bus();
            vif.driver_cb.awvalid <= 0;
            vif.driver_cb.awaddr  <= '0;
            vif.driver_cb.awprot  <= '0;
            vif.driver_cb.wvalid  <= 0;
            vif.driver_cb.wdata   <= '0;
            vif.driver_cb.wstrb   <= '0;
            vif.driver_cb.bready  <= 1;
            vif.driver_cb.arvalid <= 0;
            vif.driver_cb.araddr  <= '0;
            vif.driver_cb.arprot  <= '0;
            vif.driver_cb.rready  <= 1;
        endtask

        task do_write(input axi4lite_seq_item req, inout axi4lite_seq_item rsp);
            // Optional inter-channel gap (demonstrates inject_delay field)
            if (req.inject_delay > 0)
                repeat (req.inject_delay) @(vif.driver_cb);

            // Drive AW and W simultaneously (AXI4-Lite allows this)
            vif.driver_cb.awaddr  <= req.addr;
            vif.driver_cb.awprot  <= 3'b000;
            vif.driver_cb.awvalid <= 1;
            vif.driver_cb.wdata   <= req.data;
            vif.driver_cb.wstrb   <= req.strb;
            vif.driver_cb.wvalid  <= 1;
            @(vif.driver_cb);

            // AW handshake
            while (!vif.driver_cb.awready) @(vif.driver_cb);
            vif.driver_cb.awvalid <= 0;

            // W handshake
            while (!vif.driver_cb.wready) @(vif.driver_cb);
            vif.driver_cb.wvalid <= 0;

            // B response — back-pressure policy from cfg
            handle_b_channel(rsp);
        endtask

        task do_read(input axi4lite_seq_item req, inout axi4lite_seq_item rsp);
            if (req.inject_delay > 0)
                repeat (req.inject_delay) @(vif.driver_cb);

            vif.driver_cb.araddr  <= req.addr;
            vif.driver_cb.arprot  <= 3'b000;
            vif.driver_cb.arvalid <= 1;
            @(vif.driver_cb);

            while (!vif.driver_cb.arready) @(vif.driver_cb);
            vif.driver_cb.arvalid <= 0;

            // R response — back-pressure policy from cfg
            handle_r_channel(rsp);
        endtask

        task handle_b_channel(inout axi4lite_seq_item rsp);
            case (cfg.bready_mode)
                BP_ALWAYS_READY: begin
                    vif.driver_cb.bready <= 1;
                    while (!vif.driver_cb.bvalid) @(vif.driver_cb);
                    rsp.resp = vif.driver_cb.bresp;
                    @(vif.driver_cb);
                end
                BP_RANDOM: begin
                    forever begin
                        vif.driver_cb.bready <= bit'($urandom() & 1);
                        @(vif.driver_cb);
                        if (vif.driver_cb.bvalid && vif.driver_cb.bready) begin
                            rsp.resp = vif.driver_cb.bresp;
                            vif.driver_cb.bready <= 1;
                            @(vif.driver_cb);
                            break;
                        end
                    end
                end
                BP_NEVER_READY: begin
                    vif.driver_cb.bready <= 0;
                    @(vif.driver_cb);
                    while (!vif.driver_cb.bvalid) @(vif.driver_cb);
                    repeat (cfg.bp_deassert_cycles) @(vif.driver_cb);
                    vif.driver_cb.bready <= 1;
                    @(vif.driver_cb);
                    rsp.resp = vif.driver_cb.bresp;
                    @(vif.driver_cb);
                end
                default: begin
                    while (!vif.driver_cb.bvalid) @(vif.driver_cb);
                    rsp.resp = vif.driver_cb.bresp;
                    @(vif.driver_cb);
                end
            endcase
        endtask

        task handle_r_channel(inout axi4lite_seq_item rsp);
            case (cfg.rready_mode)
                BP_ALWAYS_READY: begin
                    vif.driver_cb.rready <= 1;
                    while (!vif.driver_cb.rvalid) @(vif.driver_cb);
                    rsp.data = vif.driver_cb.rdata;
                    rsp.resp = vif.driver_cb.rresp;
                    @(vif.driver_cb);
                end
                BP_RANDOM: begin
                    forever begin
                        vif.driver_cb.rready <= bit'($urandom() & 1);
                        @(vif.driver_cb);
                        if (vif.driver_cb.rvalid && vif.driver_cb.rready) begin
                            rsp.data = vif.driver_cb.rdata;
                            rsp.resp = vif.driver_cb.rresp;
                            vif.driver_cb.rready <= 1;
                            @(vif.driver_cb);
                            break;
                        end
                    end
                end
                BP_NEVER_READY: begin
                    vif.driver_cb.rready <= 0;
                    @(vif.driver_cb);
                    while (!vif.driver_cb.rvalid) @(vif.driver_cb);
                    repeat (cfg.bp_deassert_cycles) @(vif.driver_cb);
                    vif.driver_cb.rready <= 1;
                    @(vif.driver_cb);
                    rsp.data = vif.driver_cb.rdata;
                    rsp.resp = vif.driver_cb.rresp;
                    @(vif.driver_cb);
                end
                default: begin
                    while (!vif.driver_cb.rvalid) @(vif.driver_cb);
                    rsp.data = vif.driver_cb.rdata;
                    rsp.resp = vif.driver_cb.rresp;
                    @(vif.driver_cb);
                end
            endcase
        endtask
    endclass

    // ================================================================== //
    // Monitor                                                              //
    // ================================================================== //
    class axi4lite_monitor extends uvm_monitor;
        `uvm_component_utils(axi4lite_monitor)

        axi4lite_agent_cfg              cfg;
        virtual axi4lite_if.monitor_mp  vif;
        uvm_analysis_port #(axi4lite_seq_item) ap;

        // Typed mailboxes — producer/consumer decoupling between the
        // collection tasks (collect_writes/reads) and the publish task.
        // 'mailbox #(T)' is a built-in SV parameterised class; new(0) = unbounded.
        mailbox #(axi4lite_seq_item) wr_mbx;
        mailbox #(axi4lite_seq_item) rd_mbx;

        // Must match tb_top clock: always #5 → 10 ns period; timescale 1ns/1ps
        localparam real CLK_PERIOD_NS = 10.0;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            ap     = new("ap", this);
            wr_mbx = new(0);   // unbounded typed mailbox
            rd_mbx = new(0);
            if (!uvm_config_db #(axi4lite_agent_cfg)::get(this, "", "cfg", cfg))
                `uvm_fatal("CFG", "axi4lite_monitor: cfg not found")
            cfg.check_cfg(get_full_name());
            vif = cfg.mon_vif;
        endfunction

        task run_phase(uvm_phase phase);
            // Three concurrent threads: collect and publish are decoupled via mailbox.
            // collect_* tasks put completed items into the mailbox;
            // publish_transactions gets items and fans them out to analysis ports + events.
            fork
                collect_writes();
                collect_reads();
                publish_transactions();
            join
        endtask

        // Publish: get from mailboxes, fan out to analysis port + global event.
        // Ensures deterministic ordering if a read and write complete in the same cycle:
        // Read is published first to match DUT register-read priority.
        task publish_transactions();
            axi4lite_seq_item wr_item, rd_item;
            forever begin
                // Wait for at least one item to be available in either mailbox
                wait (wr_mbx.num() > 0 || rd_mbx.num() > 0);

                // If both are available, publish RD first to match DUT register-update order.
                // try_get() is non-blocking and returns 1 on success.
                if (rd_mbx.try_get(rd_item)) begin
                    ap.write(rd_item);
                    uvm_event_pool::get_global("axi4l_read_done").trigger(rd_item);
                end
                if (wr_mbx.try_get(wr_item)) begin
                    ap.write(wr_item);
                    uvm_event_pool::get_global("axi4l_write_done").trigger(wr_item);
                end

                // Small delay to ensure we don't spin in a tight loop if items
                // are added very rapidly in the same delta cycle.
                @(vif.monitor_cb);
            end
        endtask

        // Collect: sample AW → W → B, open/close waveform stream, put to mailbox
        task collect_writes();
            axi4lite_seq_item item;
            real aw_time_ns;
            forever begin
                @(vif.monitor_cb iff (vif.monitor_cb.awvalid && vif.monitor_cb.awready));
                item                = axi4lite_seq_item::type_id::create("mon_wr");
                item.access         = UVM_WRITE;
                item.addr           = vif.monitor_cb.awaddr;
                item.start_time_ps  = longint'($realtime * 1000.0);
                aw_time_ns          = $realtime;
                void'(begin_tr(item, "AXI4L_WRITE"));
                // Immediate assertion: AXI4-Lite requires word-aligned addresses
                assert (vif.monitor_cb.awaddr[1:0] == 2'b00)
                    else `uvm_error("MON", $sformatf(
                        "AW addr not word-aligned: 0x%08h", vif.monitor_cb.awaddr))

                @(vif.monitor_cb iff (vif.monitor_cb.wvalid && vif.monitor_cb.wready));
                item.data           = vif.monitor_cb.wdata;
                item.strb           = vif.monitor_cb.wstrb;
                item.aw_to_w_cycles = int'(($realtime - aw_time_ns) / CLK_PERIOD_NS + 0.5);
                // Immediate assertion: wstrb=0 on a write is a protocol violation
                assert (vif.monitor_cb.wstrb != 4'h0)
                    else `uvm_error("MON", $sformatf(
                        "W channel wstrb=0 at addr=0x%08h", item.addr))

                @(vif.monitor_cb iff (vif.monitor_cb.bvalid && vif.monitor_cb.bready));
                item.resp           = vif.monitor_cb.bresp;
                item.end_time_ps    = longint'($realtime * 1000.0);
                end_tr(item);
                // Immediate assertion: only OKAY(00) and SLVERR(10) are legal for this DUT
                assert (vif.monitor_cb.bresp inside {2'b00, 2'b10})
                    else `uvm_error("MON", $sformatf(
                        "Illegal bresp=0x%h at addr=0x%08h", vif.monitor_cb.bresp, item.addr))

                wr_mbx.put(item);  // hand off to publisher; mailbox.put() blocks if full
            end
        endtask

        task collect_reads();
            axi4lite_seq_item item;
            forever begin
                @(vif.monitor_cb iff (vif.monitor_cb.arvalid && vif.monitor_cb.arready));
                item               = axi4lite_seq_item::type_id::create("mon_rd");
                item.access        = UVM_READ;
                item.addr          = vif.monitor_cb.araddr;
                item.start_time_ps = longint'($realtime * 1000.0);
                void'(begin_tr(item, "AXI4L_READ"));
                // Immediate assertion: AR addr must be word-aligned per AXI4-Lite spec
                assert (vif.monitor_cb.araddr[1:0] == 2'b00)
                    else `uvm_error("MON", $sformatf(
                        "AR addr not word-aligned: 0x%08h", vif.monitor_cb.araddr))

                @(vif.monitor_cb iff (vif.monitor_cb.rvalid && vif.monitor_cb.rready));
                item.data          = vif.monitor_cb.rdata;
                item.resp          = vif.monitor_cb.rresp;
                item.end_time_ps   = longint'($realtime * 1000.0);
                end_tr(item);
                // Immediate assertion: only OKAY(00) and SLVERR(10) are legal for this DUT
                assert (vif.monitor_cb.rresp inside {2'b00, 2'b10})
                    else `uvm_error("MON", $sformatf(
                        "Illegal rresp=0x%h at addr=0x%08h", vif.monitor_cb.rresp, item.addr))

                rd_mbx.put(item);
            end
        endtask
    endclass

    // ================================================================== //
    // Agent                                                                //
    // ================================================================== //
    class axi4lite_agent extends uvm_agent;
        `uvm_component_utils(axi4lite_agent)

        axi4lite_driver                      drv;
        axi4lite_monitor                     mon;
        uvm_sequencer #(axi4lite_seq_item)   sqr;
        axi4lite_agent_cfg                   cfg;
        uvm_analysis_port #(axi4lite_seq_item) ap;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            ap = new("ap", this);

            // Config object must be set before build_phase by tb_top/test
            if (!uvm_config_db #(axi4lite_agent_cfg)::get(this, "", "cfg", cfg)) begin
                `uvm_info("AGENT", "No cfg found — creating default", UVM_MEDIUM)
                cfg = axi4lite_agent_cfg::type_id::create("cfg");
            end
            // Propagate cfg to children via config_db
            uvm_config_db #(axi4lite_agent_cfg)::set(this, "*", "cfg", cfg);

            mon = axi4lite_monitor::type_id::create("mon", this);
            if (cfg.is_active == UVM_ACTIVE) begin
                drv = axi4lite_driver::type_id::create("drv", this);
                sqr = uvm_sequencer #(axi4lite_seq_item)::type_id::create("sqr", this);
            end
        endfunction

        function void connect_phase(uvm_phase phase);
            mon.ap.connect(ap);
            if (cfg.is_active == UVM_ACTIVE)
                drv.seq_item_port.connect(sqr.seq_item_export);
        endfunction
    endclass

endpackage
`endif
