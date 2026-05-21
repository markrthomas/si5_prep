`ifndef AXI4LITE_ENV_PKG_SV
`define AXI4LITE_ENV_PKG_SV

package axi4lite_env_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import axi4lite_cfg_pkg::*;
    import axi4lite_agent_pkg::*;
    import axi4lite_ral_pkg::*;
    import axi4lite_sb_pkg::*;

    // ================================================================== //
    // Concrete error-injection callback                                    //
    // Registered on the driver by axi4lite_callback_test.                //
    // ================================================================== //
    class axi4lite_err_inject_cbs extends axi4lite_drv_cbs;
        `uvm_object_utils(axi4lite_err_inject_cbs)

        int unsigned inject_pct = 20;   // percent chance of injecting delay
        semaphore    throttle;           // demonstrates SV semaphore

        function new(string name = "axi4lite_err_inject_cbs");
            super.new(name);
            throttle = new(1);
        endfunction

        // Required by pure virtual in axi4lite_drv_cbs
        virtual function string cbs_kind(); return "err_inject"; endfunction

        virtual task pre_drive(axi4lite_seq_item item);
            // Probabilistic extra delay injection using rand_mode to temporarily
            // unlock the inject_delay constraint
            if ($urandom_range(99) < inject_pct) begin
                throttle.get(1);
                item.inject_delay.rand_mode(0);
                item.inject_delay = $urandom_range(1, 8);
                `uvm_info("CB", $sformatf("Injecting delay=%0d on %s",
                    item.inject_delay, item.convert2string()), UVM_HIGH)
                throttle.put(1);
            end
        endtask
    endclass

    // ================================================================== //
    // Protocol error injection callback — §2.5.2                         //
    // Demonstrates: class-scope typedef enum, dist constraint on enum.   //
    // Randomly injects extended delays or wstrb corruption on writes.    //
    // ================================================================== //
    class axi4lite_proto_err_cbs extends axi4lite_drv_cbs;
        `uvm_object_utils(axi4lite_proto_err_cbs)

        // Class-scope typedef — enum type is private to this class
        typedef enum bit [1:0] {
            ERR_NONE    = 2'b00,   // normal transaction
            ERR_GLITCH  = 2'b01,   // inject extended idle between transactions
            ERR_CORRUPT = 2'b10    // corrupt wstrb on writes
        } proto_err_e;

        rand proto_err_e inject_err;

        // dist constraint with explicit weights, not equal probability:
        //   60% clean traffic, 40% perturbation split 3:1 between idle
        //   glitches and strobe corruption. The clean-majority weighting is
        //   deliberate — it keeps the bulk of the regression on the
        //   functional path so the scoreboard can settle before the next
        //   perturbation, while still hitting protocol-error coverpoints
        //   frequently enough that one seed (200 txns) reaches them all.
        //   `:=` distributes the weight across each value (vs `:/` which
        //   spreads the weight across the range as a whole).
        constraint c_err_dist {
            inject_err dist {
                ERR_NONE    := 60,
                ERR_GLITCH  := 30,
                ERR_CORRUPT := 10
            };
        }

        function new(string name = "axi4lite_proto_err_cbs");
            super.new(name);
        endfunction

        // Required by pure virtual in axi4lite_drv_cbs
        virtual function string cbs_kind(); return "proto_err"; endfunction

        virtual task pre_drive(axi4lite_seq_item item);
            if (!this.randomize()) `uvm_fatal("PROTO_CB", "Randomize failed")
            case (inject_err)
                ERR_NONE: ;
                ERR_GLITCH: begin
                    item.inject_delay.rand_mode(0);
                    item.inject_delay = $urandom_range(5, 15);
                    `uvm_info("PROTO_CB", $sformatf(
                        "ERR_GLITCH: delay=%0d  %s",
                        item.inject_delay, item.convert2string()), UVM_HIGH)
                end
                ERR_CORRUPT: begin
                    if (item.access == UVM_WRITE) begin
                        item.strb.rand_mode(0);
                        item.strb = 4'hA;   // partial-lane pattern
                        `uvm_info("PROTO_CB", $sformatf(
                            "ERR_CORRUPT: strb→0xA  addr=0x%08h", item.addr), UVM_HIGH)
                    end
                end
                default: ;
            endcase
        endtask
    endclass

    // ================================================================== //
    // Report catcher — counts UVM_ERRORs and suppresses repeated messages //
    // ================================================================== //
    class axi4lite_report_catcher extends uvm_report_catcher;
        `uvm_object_utils(axi4lite_report_catcher)

        int unsigned error_count   = 0;
        int unsigned max_errors    = 10;
        string       last_message  = "";

        function new(string name = "axi4lite_report_catcher");
            super.new(name);
        endfunction

        function action_e catch();
            if (get_severity() == UVM_ERROR) begin
                error_count++;
                if (get_message() == last_message) begin
                    // Suppress duplicate consecutive errors to reduce noise
                    set_severity(UVM_INFO);
                    set_verbosity(UVM_HIGH);
                end
                last_message = get_message();
                if (error_count > max_errors) begin
                    `uvm_fatal("CATCHER",
                        $sformatf("Error limit %0d exceeded — aborting", max_errors))
                end
            end
            return THROW;
        endfunction
    endclass

    // ================================================================== //
    // Virtual sequencer — holds handles to real sequencers + reset vif   //
    // ================================================================== //
    class axi4lite_vsequencer extends uvm_sequencer;
        `uvm_component_utils(axi4lite_vsequencer)
        // Handle to the AXI4-Lite agent sequencer (set in env connect_phase)
        uvm_sequencer #(axi4lite_seq_item) axi_sqr;
        // §2.8: reset interface — allows virtual sequences to drive aresetn
        virtual rst_if.ctrl_mp rst_vif;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
    endclass

    // ================================================================== //
    // Performance monitor — §2.4: latency tracking and SLA enforcement   //
    // Subscribes to monitor's analysis port; fires warnings on violation. //
    // ================================================================== //
    class axi4lite_perf_monitor extends uvm_subscriber #(axi4lite_seq_item);
        `uvm_component_utils(axi4lite_perf_monitor)

        longint unsigned total_write_lat_ps = 0;
        longint unsigned total_read_lat_ps  = 0;
        longint unsigned max_write_lat_ps   = 0;
        longint unsigned max_read_lat_ps    = 0;
        int unsigned     write_count        = 0;
        int unsigned     read_count         = 0;

        // Configurable SLAs — override via config_db or test field assignment
        int unsigned write_sla_ps = 200_000;  // 200 ns
        int unsigned read_sla_ps  = 100_000;  // 100 ns

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            void'(uvm_config_db #(int unsigned)::get(
                this, "", "write_sla_ps", write_sla_ps));
            void'(uvm_config_db #(int unsigned)::get(
                this, "", "read_sla_ps",  read_sla_ps));
        endfunction

        function void write(axi4lite_seq_item t);
            longint unsigned lat;
            if (t.end_time_ps == 0 || t.start_time_ps == 0) return;
            lat = t.end_time_ps - t.start_time_ps;
            if (t.access == UVM_WRITE) begin
                total_write_lat_ps += lat;
                write_count++;
                if (lat > max_write_lat_ps) max_write_lat_ps = lat;
                if (lat > write_sla_ps)
                    `uvm_warning("PERF", $sformatf(
                        "Write SLA exceeded: %0d ps > %0d ps  addr=0x%08h",
                        lat, write_sla_ps, t.addr))
            end else begin
                total_read_lat_ps += lat;
                read_count++;
                if (lat > max_read_lat_ps) max_read_lat_ps = lat;
                if (lat > read_sla_ps)
                    `uvm_warning("PERF", $sformatf(
                        "Read SLA exceeded: %0d ps > %0d ps  addr=0x%08h",
                        lat, read_sla_ps, t.addr))
            end
        endfunction

        function void report_phase(uvm_phase phase);
            if (write_count > 0)
                `uvm_info("PERF", $sformatf(
                    "Write: count=%0d  avg=%0d ps  max=%0d ps  SLA=%0d ps",
                    write_count,
                    total_write_lat_ps / write_count,
                    max_write_lat_ps, write_sla_ps), UVM_NONE)
            if (read_count > 0)
                `uvm_info("PERF", $sformatf(
                    "Read:  count=%0d  avg=%0d ps  max=%0d ps  SLA=%0d ps",
                    read_count,
                    total_read_lat_ps / read_count,
                    max_read_lat_ps, read_sla_ps), UVM_NONE)
        endfunction
    endclass

    // ================================================================== //
    // Functional coverage — §2.2.1: timing coverpoints + resp×addr cross  //
    // ================================================================== //
    class axi4lite_coverage extends uvm_subscriber #(axi4lite_seq_item);
        `uvm_component_utils(axi4lite_coverage)

        axi4lite_seq_item item;

        covergroup axi4lite_cg with function sample(
            uvm_access_e access,
            logic [1:0]  addr_idx,
            logic [3:0]  strb,
            logic [1:0]  resp,
            int unsigned delay,
            int unsigned aw_to_w,       // cycles between AW and W handshakes
            longint unsigned latency_ps  // end-to-end transaction latency
        );
            option.per_instance = 1;
            option.goal         = 90;

            cp_access: coverpoint access {
                bins wr = {UVM_WRITE};
                bins rd = {UVM_READ};
            }
            cp_addr: coverpoint addr_idx {
                bins reg0 = {2'd0}; bins reg1 = {2'd1};
                bins reg2 = {2'd2}; bins reg3 = {2'd3};
            }
            cp_strb: coverpoint strb {
                bins full  = {4'hF};
                bins byte0 = {4'h1}; bins byte1 = {4'h2};
                bins byte2 = {4'h4}; bins byte3 = {4'h8};
                bins mixed = {[4'h1:4'hE]} with (item != 4'h1 &&
                             item != 4'h2 && item != 4'h4 && item != 4'h8);
            }
            cp_resp: coverpoint resp {
                bins okay   = {2'b00};
                bins slverr = {2'b10};
            }
            cp_delay: coverpoint delay {
                bins zero = {0};
                bins low  = {[1:2]};
                bins high = {[3:$]};
            }

            // §2.2.1: AW-to-W gap coverage (tests WS_AW and WS_W FSM paths)
            cp_aw_w_gap: coverpoint aw_to_w {
                bins same_cycle = {0};
                bins one        = {1};
                bins two_four   = {[2:4]};
                bins five_plus  = {[5:$]};
            }

            // §2.2.1: Transaction latency buckets
            cp_latency: coverpoint latency_ps {
                bins fast   = {[0:50_000]};         // ≤ 50 ns
                bins medium = {[50_001:200_000]};   // 51–200 ns
                bins slow   = {[200_001:$]};        // > 200 ns
            }

            cx_access_addr: cross cp_access, cp_addr;
            cx_wr_strb:     cross cp_access, cp_strb { ignore_bins rd_strb = binsof(cp_access.rd); }
            // §2.2.1: Response type crossed with register address
            cx_resp_addr:   cross cp_resp, cp_addr;
        endgroup

        function new(string name, uvm_component parent);
            super.new(name, parent);
            axi4lite_cg = new();
        endfunction

        function void write(axi4lite_seq_item t);
            longint unsigned lat;
            item = t;
            lat  = (t.end_time_ps > t.start_time_ps) ?
                   (t.end_time_ps - t.start_time_ps) : 0;
            axi4lite_cg.sample(t.access, t.addr[3:2], t.strb, t.resp,
                               t.inject_delay, t.aw_to_w_cycles, lat);
        endfunction

        function void extract_phase(uvm_phase phase);
            `uvm_info("COV", $sformatf("Functional coverage: %.1f%%",
                axi4lite_cg.get_inst_coverage()), UVM_NONE)
        endfunction
    endclass

    // ================================================================== //
    // Environment                                                          //
    // ================================================================== //
    class axi4lite_env extends uvm_env;
        `uvm_component_utils(axi4lite_env)

        axi4lite_agent          agent;
        axi4lite_sb_env         sb_env;   // nested scoreboard env (predictor + checker)
        axi4lite_coverage       cov;      // null when has_coverage=0
        axi4lite_perf_monitor   perf_mon; // null when has_coverage=0
        axi4lite_vsequencer     vseqr;
        axi4lite_reg_block      regblock;
        uvm_reg_predictor #(axi4lite_seq_item) predictor;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            axi4lite_agent_cfg   env_cfg;
            axi4lite_reg_adapter adapter;
            super.build_phase(phase);

            // Retrieve cfg to gate optional components; non-fatal if absent
            // (passive agents in multi-env may not set this path)
            if (!uvm_config_db #(axi4lite_agent_cfg)::get(this, "agent", "cfg", env_cfg))
                env_cfg = axi4lite_agent_cfg::type_id::create("env_cfg_default");

            agent    = axi4lite_agent::type_id::create("agent",    this);
            sb_env   = axi4lite_sb_env::type_id::create("sb_env",  this);
            vseqr    = axi4lite_vsequencer::type_id::create("vseqr", this);

            if (env_cfg.has_coverage) begin
                cov      = axi4lite_coverage::type_id::create("cov",     this);
                perf_mon = axi4lite_perf_monitor::type_id::create("perf_mon", this);
            end

            // Build and integrate register block
            regblock  = axi4lite_reg_block::type_id::create("regblock");
            regblock.build();

            // Explicit predictor keeps RAL mirror in sync with observed bus traffic
            adapter   = axi4lite_reg_adapter::type_id::create("adapter");
            predictor = uvm_reg_predictor #(axi4lite_seq_item)::type_id::create("predictor", this);
            predictor.map     = regblock.axi4lite_map;
            predictor.adapter = adapter;
        endfunction

        function void connect_phase(uvm_phase phase);
            // Monitor → sb_env: predictor subscribes for shadow prediction;
            //                   checker.actual_imp receives DUT-observed items.
            agent.ap.connect(sb_env.predictor.analysis_export);
            agent.ap.connect(sb_env.checker.actual_imp);

            // Monitor → coverage + performance monitor (only when has_coverage=1)
            if (cov     != null) agent.ap.connect(cov.analysis_export);
            if (perf_mon != null) agent.ap.connect(perf_mon.analysis_export);

            // Monitor → RAL predictor (keeps mirror values current)
            agent.ap.connect(predictor.bus_in);
            regblock.axi4lite_map.set_sequencer(agent.sqr, predictor.adapter);

            // Wire virtual sequencer to real sequencer and reset interface
            vseqr.axi_sqr = agent.sqr;
            if (!uvm_config_db #(virtual rst_if.ctrl_mp)::get(
                    this, "", "rst_vif", vseqr.rst_vif))
                `uvm_warning("ENV", "rst_vif not found in config_db — reset sequences unavailable")
        endfunction

        function void start_of_simulation_phase(uvm_phase phase);
            `uvm_info("ENV", "Component topology:", UVM_MEDIUM)
            uvm_top.print_topology();
        endfunction
    endclass

endpackage
`endif
