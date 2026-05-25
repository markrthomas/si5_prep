`ifndef TILELINK_CFG_PKG_SV
`define TILELINK_CFG_PKG_SV

// TL-UL UVM agent configuration. Mirrors the structure of
// axi4lite_cfg_pkg so cross-agent comparisons are easy.
package tilelink_cfg_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    // D-channel back-pressure policy (mirrors AXI's bp_mode_e).
    typedef enum bit [1:0] {
        TL_DR_ALWAYS_READY = 2'b00,
        TL_DR_RANDOM       = 2'b01,
        TL_DR_DEASSERT     = 2'b10   // hold low for N cycles after d_valid
    } tl_d_ready_mode_e;

    class tilelink_agent_cfg extends uvm_object;
        `uvm_object_utils_begin(tilelink_agent_cfg)
            `uvm_field_enum(uvm_active_passive_enum, is_active, UVM_ALL_ON)
            `uvm_field_int (has_coverage,                       UVM_ALL_ON)
            `uvm_field_int (drv_idle_cycles,                    UVM_ALL_ON)
            `uvm_field_enum(tl_d_ready_mode_e, d_ready_mode,    UVM_ALL_ON)
            `uvm_field_int (d_deassert_cycles,                  UVM_ALL_ON)
        `uvm_object_utils_end

        // vif handles set by tb_top before run_test()
        virtual tilelink_ul_if.master_mp   drv_vif;
        virtual tilelink_ul_if.monitor_mp  mon_vif;

        uvm_active_passive_enum is_active        = UVM_ACTIVE;
        bit                     has_coverage     = 1;
        int unsigned            drv_idle_cycles  = 1;
        tl_d_ready_mode_e       d_ready_mode     = TL_DR_ALWAYS_READY;
        int unsigned            d_deassert_cycles = 3;

        function new(string name = "tilelink_agent_cfg");
            super.new(name);
        endfunction

        function void check_cfg(string context_str = "");
            if (is_active == UVM_ACTIVE && drv_vif == null)
                `uvm_fatal("CFG", $sformatf("[%s] drv_vif not set", context_str))
            if (mon_vif == null)
                `uvm_fatal("CFG", $sformatf("[%s] mon_vif not set", context_str))
        endfunction
    endclass
endpackage
`endif
