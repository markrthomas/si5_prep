// Xcelium filelist — source order matters: packages before consumers
// Usage: xrun -f sim/xrun.f [simulation flags]

// RTL (DUT + SVA module for bind)
// Note: axi4lite_formal_props.sv is a standalone formal-tool target; not in UVM flow
../rtl/axi4lite_slave.sv
../rtl/axi4lite_slave_sva.sv

// Interfaces
../tb/interfaces/axi4lite_if.sv
../tb/interfaces/rst_if.sv

// UVM packages (dependency order)
../tb/cfg/axi4lite_cfg_pkg.sv
../tb/agents/axi4lite_agent_pkg.sv
../tb/ral/axi4lite_ral_pkg.sv
../tb/env/axi4lite_sb_pkg.sv
../tb/env/axi4lite_env_pkg.sv
../tb/sequences/axi4lite_corner_seqs_pkg.sv
../tb/sequences/axi4lite_seq_lib_pkg.sv
../tb/env/axi4lite_multi_env_pkg.sv
../tb/tests/axi4lite_test_pkg.sv

// TB top (contains bind statement — must come after all packages)
../tb/top/tb_top.sv
