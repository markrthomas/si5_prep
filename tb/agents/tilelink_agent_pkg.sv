`ifndef TILELINK_AGENT_PKG_SV
`define TILELINK_AGENT_PKG_SV

package tilelink_agent_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tilelink_cfg_pkg::*;

    // TL-UL opcode encodings (channel A)
    typedef enum bit [2:0] {
        TLA_PUT_FULL    = 3'd0,
        TLA_PUT_PARTIAL = 3'd1,
        TLA_GET         = 3'd4,
        TLA_ILLEGAL_3   = 3'd3,   // not on TL-UL — used by denial tests
        TLA_ILLEGAL_7   = 3'd7    // not on TL-UL — used by denial tests
    } tl_a_op_e;

    // TL-UL opcode encodings (channel D)
    typedef enum bit [2:0] {
        TLD_ACCESS_ACK      = 3'd0,
        TLD_ACCESS_ACK_DATA = 3'd1
    } tl_d_op_e;

    // ================================================================== //
    // Sequence item — one TL-UL transaction (A request + D response).   //
    // ================================================================== //
    class tilelink_seq_item extends uvm_sequence_item;
        `uvm_object_utils_begin(tilelink_seq_item)
            `uvm_field_enum(tl_a_op_e, opcode,    UVM_ALL_ON)
            `uvm_field_int (param,                UVM_ALL_ON)
            `uvm_field_int (size,                 UVM_ALL_ON)
            `uvm_field_int (source,               UVM_ALL_ON | UVM_HEX)
            `uvm_field_int (addr,                 UVM_ALL_ON | UVM_HEX)
            `uvm_field_int (mask,                 UVM_ALL_ON | UVM_HEX)
            `uvm_field_int (data,                 UVM_ALL_ON | UVM_HEX)
            `uvm_field_enum(tl_d_op_e, resp_op,   UVM_ALL_ON)
            `uvm_field_int (resp_data,            UVM_ALL_ON | UVM_HEX)
            `uvm_field_int (resp_source,          UVM_ALL_ON | UVM_HEX)
            `uvm_field_int (resp_denied,          UVM_ALL_ON)
        `uvm_object_utils_end

        rand tl_a_op_e    opcode;
        rand bit [2:0]    param;
        rand bit [2:0]    size;
        rand bit [3:0]    source;
        rand bit [31:0]   addr;
        rand bit [3:0]    mask;
        rand bit [31:0]   data;

        // Filled in by driver/monitor on the D handshake.
        tl_d_op_e         resp_op;
        bit [31:0]        resp_data;
        bit [3:0]         resp_source;
        bit               resp_denied;
        bit [2:0]         resp_size;

        // Default constraints: legal TL-UL traffic to the DUT register file.
        // Tests/subclasses override via factory or rand_mode toggles.
        constraint c_param_zero  { param == 3'd0; }
        constraint c_size_word   { size  == 3'd2; }      // 4-byte beats
        constraint c_addr_align  { addr[1:0] == 2'b00; } // word-aligned
        constraint c_addr_inrange{ addr inside {32'h0, 32'h4, 32'h8, 32'hC}; }
        constraint c_strb_full   { (opcode == TLA_PUT_FULL) -> mask == 4'hF; }
        constraint c_strb_get    { (opcode == TLA_GET)      -> mask == 4'hF; }
        constraint c_opcode_legal{ opcode inside {TLA_PUT_FULL, TLA_PUT_PARTIAL, TLA_GET}; }
        // Solve opcode first so downstream constraints compose cleanly.
        constraint c_solve_order { solve opcode before mask, addr; }

        function new(string name = "tilelink_seq_item");
            super.new(name);
        endfunction

        function bit is_write();
            return (opcode == TLA_PUT_FULL || opcode == TLA_PUT_PARTIAL);
        endfunction

        function string convert2string();
            return $sformatf(
                "op=%s src=0x%h addr=0x%08h data=0x%08h mask=0x%h size=%0d → resp_op=%s denied=%0d data=0x%08h",
                opcode.name(), source, addr, data, mask, size,
                resp_op.name(), resp_denied, resp_data);
        endfunction
    endclass

    // Out-of-range subclass — addresses above the four-register window so
    // the DUT returns SLVERR which the bridge surfaces as d_denied=1.
    class tilelink_oob_item extends tilelink_seq_item;
        `uvm_object_utils(tilelink_oob_item)
        constraint c_addr_inrange { addr[31:4] != '0; }
        function new(string name = "tilelink_oob_item"); super.new(name); endfunction
    endclass

    // Illegal-opcode subclass — exercises the bridge's pre-AXI denial path.
    class tilelink_illegal_op_item extends tilelink_seq_item;
        `uvm_object_utils(tilelink_illegal_op_item)
        constraint c_opcode_illegal { opcode inside {TLA_ILLEGAL_3, TLA_ILLEGAL_7}; }
        function new(string name = "tilelink_illegal_op_item"); super.new(name); endfunction
    endclass

    // ================================================================== //
    // Driver                                                              //
    // Issues channel-A beats and (optionally throttled) accepts D beats. //
    // Pipelined: a_ready is the bridge's; we just persist a_valid until  //
    // handshake. Multiple seq_items can be in flight when the bridge     //
    // permits (MAX_OUTSTANDING > 1).                                      //
    // ================================================================== //
    class tilelink_driver extends uvm_driver #(tilelink_seq_item, tilelink_seq_item);
        `uvm_component_utils(tilelink_driver)

        tilelink_agent_cfg                    cfg;
        virtual tilelink_ul_if.master_mp      vif;

        // Background response capture queues (see TB note in
        // tilelink_smoke_tb: bridge auto-pops on d_ready so we MUST
        // capture each D in the cycle of handshake into a queue, then
        // hand back to whichever in-flight item is next-to-respond).
        bit [2:0]   d_op_q   [$];
        bit [31:0]  d_data_q [$];
        bit [3:0]   d_src_q  [$];
        bit         d_den_q  [$];
        bit [2:0]   d_sz_q   [$];

        // In-flight item queue. TL-UL spec orders responses per-source;
        // because the bridge guarantees FIFO retire order (single-AXI
        // serialization), we can match D's back to A's by FIFO position.
        tilelink_seq_item   inflight_q [$];

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if (!uvm_config_db #(tilelink_agent_cfg)::get(this, "", "cfg", cfg))
                `uvm_fatal("CFG", "tilelink_driver: cfg not found")
            cfg.check_cfg(get_full_name());
            vif = cfg.drv_vif;
        endfunction

        task run_phase(uvm_phase phase);
            tilelink_seq_item req, rsp;
            idle_bus();
            @(posedge vif.clk iff vif.rst_n);
            fork
                d_capture();
                d_ready_driver();
                d_dispatcher();
            join_none

            forever begin
                seq_item_port.get_next_item(req);
                rsp = tilelink_seq_item::type_id::create("rsp");
                rsp.copy(req);
                // Stash to be filled in by d_dispatcher
                inflight_q.push_back(rsp);
                drive_a(req);
                if (cfg.drv_idle_cycles > 0)
                    repeat (cfg.drv_idle_cycles) @(vif.master_cb);
                seq_item_port.item_done();
                // rsp is returned via the response port lazily after the
                // matching D has been captured.
            end
        endtask

        task idle_bus();
            vif.master_cb.a_valid   <= 0;
            vif.master_cb.a_opcode  <= '0;
            vif.master_cb.a_param   <= '0;
            vif.master_cb.a_size    <= '0;
            vif.master_cb.a_source  <= '0;
            vif.master_cb.a_address <= '0;
            vif.master_cb.a_mask    <= '0;
            vif.master_cb.a_data    <= '0;
            vif.master_cb.d_ready   <= 1;
        endtask

        task drive_a(input tilelink_seq_item req);
            vif.master_cb.a_valid   <= 1;
            vif.master_cb.a_opcode  <= req.opcode;
            vif.master_cb.a_param   <= req.param;
            vif.master_cb.a_size    <= req.size;
            vif.master_cb.a_source  <= req.source;
            vif.master_cb.a_address <= req.addr;
            vif.master_cb.a_mask    <= req.mask;
            vif.master_cb.a_data    <= req.data;
            @(vif.master_cb);
            while (!vif.master_cb.a_ready) @(vif.master_cb);
            vif.master_cb.a_valid   <= 0;
        endtask

        // Background — drive d_ready according to cfg policy.
        task d_ready_driver();
            int unsigned stall_left = 0;
            forever begin
                @(vif.master_cb);
                case (cfg.d_ready_mode)
                    TL_DR_ALWAYS_READY: vif.master_cb.d_ready <= 1;
                    TL_DR_RANDOM:       vif.master_cb.d_ready <= bit'($urandom() & 1);
                    TL_DR_DEASSERT: begin
                        if (vif.master_cb.d_valid && stall_left == 0 && vif.master_cb.d_ready)
                            stall_left = cfg.d_deassert_cycles;
                        if (stall_left > 0) begin
                            vif.master_cb.d_ready <= 0;
                            stall_left--;
                        end else begin
                            vif.master_cb.d_ready <= 1;
                        end
                    end
                    default: vif.master_cb.d_ready <= 1;
                endcase
            end
        endtask

        // Background — push every handshaken D into per-field queues.
        task d_capture();
            forever begin
                @(vif.master_cb);
                if (vif.master_cb.d_valid && vif.master_cb.d_ready) begin
                    d_op_q  .push_back(vif.master_cb.d_opcode);
                    d_data_q.push_back(vif.master_cb.d_data);
                    d_src_q .push_back(vif.master_cb.d_source);
                    d_den_q .push_back(vif.master_cb.d_denied);
                    d_sz_q  .push_back(vif.master_cb.d_size);
                end
            end
        endtask

        // Background — match each captured D to the head of inflight_q
        // and publish via seq_item_port.put_response(rsp).
        task d_dispatcher();
            tilelink_seq_item rsp;
            forever begin
                @(vif.master_cb);
                while (d_op_q.size() > 0 && inflight_q.size() > 0) begin
                    rsp = inflight_q.pop_front();
                    rsp.resp_op     = tl_d_op_e'(d_op_q.pop_front());
                    rsp.resp_data   = d_data_q.pop_front();
                    rsp.resp_source = d_src_q .pop_front();
                    rsp.resp_denied = d_den_q .pop_front();
                    rsp.resp_size   = d_sz_q  .pop_front();
                    seq_item_port.put_response(rsp);
                end
            end
        endtask
    endclass

    // ================================================================== //
    // Monitor — publishes one analysis_port item per A handshake (with   //
    // resp fields filled in once the matching D arrives).                //
    // ================================================================== //
    class tilelink_monitor extends uvm_monitor;
        `uvm_component_utils(tilelink_monitor)

        tilelink_agent_cfg                cfg;
        virtual tilelink_ul_if.monitor_mp vif;
        uvm_analysis_port #(tilelink_seq_item) ap;

        // Held items waiting for their D — same FIFO ordering as driver.
        tilelink_seq_item pending_q [$];

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            ap = new("ap", this);
            if (!uvm_config_db #(tilelink_agent_cfg)::get(this, "", "cfg", cfg))
                `uvm_fatal("CFG", "tilelink_monitor: cfg not found")
            cfg.check_cfg(get_full_name());
            vif = cfg.mon_vif;
        endfunction

        task run_phase(uvm_phase phase);
            fork
                sample_a();
                sample_d();
            join
        endtask

        task sample_a();
            tilelink_seq_item item;
            forever begin
                @(vif.monitor_cb iff (vif.monitor_cb.a_valid && vif.monitor_cb.a_ready));
                item        = tilelink_seq_item::type_id::create("mon_a");
                item.opcode = tl_a_op_e'(vif.monitor_cb.a_opcode);
                item.param  = vif.monitor_cb.a_param;
                item.size   = vif.monitor_cb.a_size;
                item.source = vif.monitor_cb.a_source;
                item.addr   = vif.monitor_cb.a_address;
                item.mask   = vif.monitor_cb.a_mask;
                item.data   = vif.monitor_cb.a_data;
                pending_q.push_back(item);
            end
        endtask

        task sample_d();
            tilelink_seq_item item;
            forever begin
                @(vif.monitor_cb iff (vif.monitor_cb.d_valid && vif.monitor_cb.d_ready));
                if (pending_q.size() == 0) begin
                    `uvm_error("MON", "D handshake with no pending A — bridge produced an unsolicited response")
                    continue;
                end
                item             = pending_q.pop_front();
                item.resp_op     = tl_d_op_e'(vif.monitor_cb.d_opcode);
                item.resp_data   = vif.monitor_cb.d_data;
                item.resp_source = vif.monitor_cb.d_source;
                item.resp_denied = vif.monitor_cb.d_denied;
                item.resp_size   = vif.monitor_cb.d_size;

                // Spec checks: d_source must echo a_source; d_size must
                // echo a_size; d_param must be 0 on TL-UL.
                assert (item.resp_source == item.source)
                    else `uvm_error("MON", $sformatf(
                        "d_source 0x%h != a_source 0x%h", item.resp_source, item.source))
                assert (item.resp_size == item.size)
                    else `uvm_error("MON", $sformatf(
                        "d_size %0d != a_size %0d", item.resp_size, item.size))
                assert (vif.monitor_cb.d_param == 2'b00)
                    else `uvm_error("MON", $sformatf(
                        "d_param 0x%h != 0", vif.monitor_cb.d_param))

                ap.write(item);
            end
        endtask
    endclass

    // ================================================================== //
    // Agent                                                                //
    // ================================================================== //
    class tilelink_agent extends uvm_agent;
        `uvm_component_utils(tilelink_agent)

        tilelink_driver                       drv;
        tilelink_monitor                      mon;
        uvm_sequencer #(tilelink_seq_item)    sqr;
        tilelink_agent_cfg                    cfg;
        uvm_analysis_port #(tilelink_seq_item) ap;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            ap = new("ap", this);
            if (!uvm_config_db #(tilelink_agent_cfg)::get(this, "", "cfg", cfg)) begin
                `uvm_info("AGENT", "No cfg found — using defaults", UVM_MEDIUM)
                cfg = tilelink_agent_cfg::type_id::create("cfg");
            end
            uvm_config_db #(tilelink_agent_cfg)::set(this, "*", "cfg", cfg);

            mon = tilelink_monitor::type_id::create("mon", this);
            if (cfg.is_active == UVM_ACTIVE) begin
                drv = tilelink_driver::type_id::create("drv", this);
                sqr = uvm_sequencer #(tilelink_seq_item)::type_id::create("sqr", this);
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
