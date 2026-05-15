`ifndef AXI4LITE_CFG_PKG_SV
`define AXI4LITE_CFG_PKG_SV

package axi4lite_cfg_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    // ------------------------------------------------------------------ //
    // Agent configuration object — passed through config_db as a single  //
    // handle rather than individual scalar entries.                       //
    // ------------------------------------------------------------------ //
    class axi4lite_agent_cfg extends uvm_object;
        `uvm_object_utils_begin(axi4lite_agent_cfg)
            `uvm_field_enum(uvm_active_passive_enum, is_active,    UVM_ALL_ON)
            `uvm_field_int (has_coverage,                          UVM_ALL_ON)
            `uvm_field_int (has_callbacks,                         UVM_ALL_ON)
            `uvm_field_int (resp_timeout_cycles,                   UVM_ALL_ON)
            `uvm_field_int (drv_idle_cycles,                       UVM_ALL_ON)
        `uvm_object_utils_end

        // Virtual interface handles populated by tb_top before run_test()
        virtual axi4lite_if.driver_mp  drv_vif;
        virtual axi4lite_if.monitor_mp mon_vif;

        uvm_active_passive_enum is_active         = UVM_ACTIVE;
        bit                     has_coverage      = 1;
        bit                     has_callbacks     = 1;
        int unsigned            resp_timeout_cycles = 100;  // assertion timeout
        int unsigned            drv_idle_cycles     = 2;    // idle beats between txns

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
