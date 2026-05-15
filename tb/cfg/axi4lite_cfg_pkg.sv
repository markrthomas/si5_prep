`ifndef AXI4LITE_CFG_PKG_SV
`define AXI4LITE_CFG_PKG_SV

package axi4lite_cfg_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    // ------------------------------------------------------------------ //
    // Agent configuration object — passed through config_db as a single  //
    // handle rather than individual scalar entries.                       //
    // ------------------------------------------------------------------ //
    // Back-pressure policy for B and R response channels (§2.5.1)
    typedef enum bit [1:0] {
        BP_ALWAYS_READY = 2'b00,  // ready permanently asserted (original behavior)
        BP_RANDOM       = 2'b01,  // random per-cycle bready/rready toggle
        BP_NEVER_READY  = 2'b10   // hold deasserted until bvalid/rvalid, then delay
    } bp_mode_e;

    class axi4lite_agent_cfg extends uvm_object;
        `uvm_object_utils_begin(axi4lite_agent_cfg)
            `uvm_field_enum(uvm_active_passive_enum, is_active,       UVM_ALL_ON)
            `uvm_field_int (has_coverage,                             UVM_ALL_ON)
            `uvm_field_int (has_callbacks,                            UVM_ALL_ON)
            `uvm_field_int (resp_timeout_cycles,                      UVM_ALL_ON)
            `uvm_field_int (drv_idle_cycles,                          UVM_ALL_ON)
            `uvm_field_enum(bp_mode_e, bready_mode,                   UVM_ALL_ON)
            `uvm_field_enum(bp_mode_e, rready_mode,                   UVM_ALL_ON)
            `uvm_field_int (bp_deassert_cycles,                       UVM_ALL_ON)
        `uvm_object_utils_end

        // Virtual interface handles populated by tb_top before run_test()
        virtual axi4lite_if.driver_mp  drv_vif;
        virtual axi4lite_if.monitor_mp mon_vif;

        uvm_active_passive_enum is_active         = UVM_ACTIVE;
        bit                     has_coverage      = 1;
        bit                     has_callbacks     = 1;
        int unsigned            resp_timeout_cycles = 100;  // assertion timeout
        int unsigned            drv_idle_cycles     = 2;    // idle beats between txns

        // Back-pressure configuration (§2.5.1)
        bp_mode_e    bready_mode        = BP_ALWAYS_READY;  // B channel default
        bp_mode_e    rready_mode        = BP_ALWAYS_READY;  // R channel default
        int unsigned bp_deassert_cycles = 3;  // extra stall cycles for BP_NEVER_READY

        function new(string name = "axi4lite_agent_cfg");
            super.new(name);
        endfunction

        // Validate that vif handles have been set before simulation starts.
        function void check_cfg(string context_str = "");
            if (is_active == UVM_ACTIVE && drv_vif == null)
                `uvm_fatal("CFG", $sformatf("[%s] drv_vif not set in cfg", context_str))
            if (mon_vif == null)
                `uvm_fatal("CFG", $sformatf("[%s] mon_vif not set in cfg", context_str))
        endfunction
    endclass

endpackage
`endif
