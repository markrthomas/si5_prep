// Xcelium filelist for multi-initiator scenario (§2.10)
// Usage: xrun -f sim/xrun_multi.f [flags]
// Note: tb_top_multi replaces tb_top; axi4lite_arbiter added.
// Note: tb_top.sv is intentionally excluded — it contains a global SVA bind
//       that would double-bind if compiled alongside tb_top_multi.sv.

// RTL (DUT + arbiter + SVA checker)
../rtl/axi4lite_slave.sv
../rtl/axi4lite_arbiter.sv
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

// Multi-initiator TB top
../tb/top/tb_top_multi.sv
