// Xcelium filelist for axi4lite_slave UVM TB
// Usage: xrun -f sim/xrun.f [+UVM_TESTNAME=<test>]

// RTL
../rtl/axi4lite_slave.sv

// Interfaces
../tb/interfaces/axi4lite_if.sv

// UVM packages (order matters: agent -> env -> seqs -> tests -> top)
../tb/agents/axi4lite_agent_pkg.sv
../tb/env/axi4lite_env_pkg.sv
../tb/sequences/axi4lite_seq_lib_pkg.sv
../tb/tests/axi4lite_test_pkg.sv

// TB top
../tb/top/tb_top.sv
