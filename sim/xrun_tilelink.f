// Xcelium filelist for the TL-UL UVM testbench.
// Usage: xrun -f sim/xrun_tilelink.f [simulation flags]
//
// Source order matters: packages must be analyzed before consumers, and
// the TB top (which contains the bind statement) comes last.

// RTL (bridge + AXI4-Lite slave + property module for bind)
../rtl/axi4lite_slave.sv
../rtl/tilelink_ul_to_axi4lite.sv
../rtl/tilelink_ul_props.sv

// Interface
../tb/interfaces/tilelink_ul_if.sv

// UVM packages (dependency order: cfg → agent → env/seq → tests)
../tb/cfg/tilelink_cfg_pkg.sv
../tb/agents/tilelink_agent_pkg.sv
../tb/env/tilelink_env_pkg.sv
../tb/sequences/tilelink_seq_lib_pkg.sv
../tb/tests/tilelink_test_pkg.sv

// TB top (contains bind statement — must come after all packages)
../tb/top/tb_top_tilelink.sv
