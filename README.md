# AXI4-Lite Slave — RTL + Full UVM TB

Interview prep: complete RTL design and UVM testbench targeting Xcelium,
portable to Questa/VCS, with iverilog + Verilator RTL backup checks.

> **Note on the UVM code.** The UVM stacks (AXI4-Lite and TL-UL) require a
> commercial simulator (Xcelium / Questa / VCS) and are not runnable on a
> license-free machine. They're kept in the repo as a reviewable portfolio
> artifact. License-free flows — `make rtl_check`, `make tl_smoke`,
> `make formal_prove`, `make tl_formal_all`, `make sva_lint` — exercise the
> RTL, the property modules, and the bridge end-to-end without a commercial
> tool.

## Register map

| Offset | Name | Type    | Reset        | Behavior                           |
|--------|------|---------|--------------|-------------------------------------|
| 0x00   | REG0 | RW      | 0x0          | Full read/write with byte enables   |
| 0x04   | REG1 | RW      | 0x0          | Full read/write with byte enables   |
| 0x08   | REG2 | RO      | 0xDEAD_BEEF  | Writes silently ignored             |
| 0x0C   | REG3 | W1C/RC  | 0xFFFF_FFFF  | Write-1-clears bits; clears on read (RC has priority) |

Write simultaneously to both AW+W channels; out-of-range address (bits[31:4]≠0) returns SLVERR.
Simultaneous Read and Write to the same register: Read is processed before the Write update (returns OLD value).
Specifically for REG3: if a W1C write and an RC read occur in the same cycle, the RC clears all bits (including those targetted by W1C).

## Repository structure

```
rtl/
  axi4lite_slave.sv        FSM-based DUT (WS/RS state machines, single always_ff)
  axi4lite_slave_sva.sv    SVA protocol checker — bound to DUT via tb_top bind
  axi4lite_formal_props.sv Standalone formal module (JasperGold/VC Formal) with
                           assume + assert; lint with `make formal_check`
  axi4lite_arbiter.sv      Round-robin 2:1 AXI4-Lite arbiter for §2.10 multi-master TB

dpi/
  axi4lite_dpi.c           C golden model (shadow registers); imported via DPI-C

tb/
  interfaces/
    axi4lite_if.sv         SV interface with driver/monitor clocking blocks
    rst_if.sv              Reset interface (assert_reset/glitch_reset tasks, ctrl_mp modport)
  cfg/
    axi4lite_cfg_pkg.sv    Config object (axi4lite_agent_cfg) for vif + settings
  agents/
    axi4lite_agent_pkg.sv  seq_item (solve..before, rand_mode, do_copy/compare),
                           callback base (axi4lite_drv_cbs), driver (uvm_do_callbacks,
                           put_response), monitor (fork-join), agent (config-driven)
  ral/
    axi4lite_ral_pkg.sv    UVM RAL: reg0/1/2/3 classes + per-reg covergroup (reg0),
                         axi4lite_w1c_rc_field (post_read RC mirror), reg_block
                         with UVM_CVR_ALL + HDL paths, reg_adapter
  env/
    axi4lite_sb_pkg.sv     Checker/predictor split: uvm_analysis_imp_decl(_actual/
                           _expected), uvm_subscriber predictor (SV shadow model),
                           uvm_comparer (show_max), axi4lite_checker, nested
                           axi4lite_sb_env (uvm_env)
    axi4lite_env_pkg.sv    Error-inject callback, report_catcher, virtual sequencer,
                           coverage (cross, ignore_bins, timing coverpoints, $get_coverage),
                           perf_monitor (SLA latency tracking, $realtime, uvm_warning),
                           env (sb_env + perf_mon + RAL predictor, print_topology)
    axi4lite_multi_env_pkg.sv  §2.10: multi_vseqr (sqr0/sqr1/rst_vif handles),
                           interleave_vseq (uvm_barrier, fork-join), multi_env
                           (two active agents + passive monitor + passive cfg)
  sequences/
    axi4lite_corner_seqs_pkg.sv  Corner-case sequences: oob_addr/oob_read via
                                  err_seq_item, start_item/randomize/finish_item),
                                  aw_before_w, w_before_aw (inject_delay for gap),
                                  all_zeros, all_ones (explicit data constraints)
    axi4lite_seq_lib_pkg.sv  base_seq (write_reg/read_reg helpers), write/read/
                              wr_rd/rand (randcase) / strb / priority (lock/grab) /
                              directed (randsequence) / RAL / virtual sequences
                              (p_sequencer, uvm_barrier, fork-join_any, uvm_event_pool);
                              axi4lite_seq_library (uvm_sequence_library, uvm_add_to_seq_lib)
  tests/
    axi4lite_test_pkg.sv   base_test ($value$plusargs, report_catcher, factory print),
                           smoke / rand / ro / w1c / strb / ral (hw_reset_seq,
                           bit_bash_seq) / stress (vseq) / override (type_override) /
                           callback / priority / coverage ($get_coverage CDV loop) /
                           perf (SLA latency) / lib (uvm_sequence_library) /
                           backpressure (BP_RANDOM+BP_NEVER_READY) /
                           proto_err (class-scope enum, dist constraint) tests
  top/
    tb_top.sv              DPI import, SVA bind, config_db wiring, VCD/SHM waves,
                           timeout guard
    tb_top_multi.sv        §2.10: separate top with mst0_if/mst1_if/dut_if + arbiter;
                           per-agent config_db paths; same SVA bind
    rtl_smoke_tb.sv        Non-UVM smoke TB (iverilog/Verilator compatible)

sim/
  Makefile                 Multi-sim: xcelium / questa / vcs / verilator / iverilog
  xrun.f                   Xcelium filelist
  xrun_multi.f             §2.10: filelist for tb_top_multi (includes arbiter + multi_env_pkg)
  questa.f                 Questa filelist
  vcs.f                    VCS filelist
```

## UVM features demonstrated

| Category       | Features                                                                 |
|----------------|--------------------------------------------------------------------------|
| Architecture   | Agent/env/test hierarchy, virtual sequencer, nested env, TLM analysis FIFO |
| Factory        | `type_id::create`, type override (`set_type_override`), `print()`       |
| Config         | Config object via `config_db`, `check_cfg()`, `get_full_name()`         |
| RAL            | `uvm_reg`, `uvm_reg_block`, `uvm_reg_map`, `uvm_reg_adapter`,           |
|                | `uvm_reg_predictor`, `hw_reset_seq`, `bit_bash_seq`,                    |
|                | `UVM_CVR_ALL`, `add_hdl_path_slice`, `poke()`/`UVM_BACKDOOR`,          |
|                | custom `uvm_reg_field` subclass (`post_read`), per-register covergroup  |
| Callbacks      | `uvm_callback`, `uvm_register_cb`, `uvm_do_callbacks`, `uvm_callbacks::add` |
| Sequences      | `uvm_do_with`, `uvm_create/send`, `get_response`, `randcase`,           |
|                | `randsequence`, `uvm_sequence_library`, `uvm_add_to_seq_lib`,           |
|                | virtual sequences, `p_sequencer`, lock/grab                             |
| Synchronization| `uvm_event_pool`, `uvm_barrier`, `fork-join_any`, `disable fork`        |
| Transaction recording | `begin_tr`/`end_tr`, `uvm_event_pool` trigger/wait on global events |
| Reporting      | `uvm_report_catcher`, error counting/suppression                        |
| Phases         | build, connect, start_of_sim, end_of_elab, run, extract, report         |
| Coverage       | Covergroup with `cross`, `ignore_bins`, `get_inst_coverage()`, timing coverpoints, `$get_coverage()` CDV loop |
| Performance    | `uvm_subscriber` SLA monitor, `$realtime` latency capture, `config_db`-configurable thresholds |
| Back-pressure  | `bp_mode_e` enum, `handle_b_channel`/`handle_r_channel` driver tasks, `BP_ALWAYS_READY`/`BP_RANDOM`/`BP_NEVER_READY` |
| Multi-initiator | Two active agents + passive monitor; round-robin arbiter; `axi4lite_multi_vseqr` (sqr0/sqr1/rst_vif); `uvm_barrier` interleave; per-agent `config_db` paths; `UVM_PASSIVE` cfg |

## SystemVerilog features demonstrated

| Feature                | Location                                      |
|------------------------|-----------------------------------------------|
| SVA concurrent props   | `axi4lite_slave_sva.sv` (safety, liveness, FSM, perf-bound) |
| SVA liveness (`\|-> ##[m:n]`) | `axi4lite_slave_sva.sv` (§2.7.1–§2.7.3) |
| SVA FSM state-machine props | `axi4lite_slave_sva.sv` (§2.7.2: WS/RS state checks) |
| SVA `assume` + formal module | `axi4lite_formal_props.sv` (JasperGold/VC Formal) |
| SymbiYosys k-induction (passing) | `axi4lite_yosys_props.sv` + `formal/axi4lite.sby` — bmc/cover/prove via yosys-slang |
| DPI-C                  | `dpi/axi4lite_dpi.c` + `tb_top.sv` imports   |
| Clocking blocks        | `axi4lite_if.sv` (driver_cb / monitor_cb)    |
| Interface task         | `rst_if.sv` (`assert_reset`, `glitch_reset`) |
| Multiple vif handles   | `axi4lite_vsequencer` (`axi_sqr` + `rst_vif`) |
| Packed struct          | `axi4lite_agent_pkg.sv` (`axi4lite_resp_t`)  |
| FSM enums              | `axi4lite_slave.sv` (`wr_state_e`, `rd_state_e`) |
| `solve...before`       | `axi4lite_seq_item` constraint                |
| `rand_mode()`          | `axi4lite_err_inject_cbs`                     |
| `randsequence`         | `axi4lite_directed_seq`                       |
| Class-scope `typedef enum` | `axi4lite_proto_err_cbs` (`proto_err_e`)  |
| `dist` constraint      | `axi4lite_proto_err_cbs.c_err_dist`           |
| Dynamic arrays/queues  | scoreboard (`txn_log` assoc array, `strb_vals` queue) |
| `$cast`                | RAL adapter `bus2reg`                         |
| `uvm_reg.sample()`     | `axi4lite_reg0` per-register covergroup       |
| `UVM_CVR_ALL`          | `axi4lite_reg_block`                          |
| `add_hdl_path_slice`   | `axi4lite_reg_block.build()`                  |
| `poke()` / `UVM_BACKDOOR` | `axi4lite_backdoor_seq`                    |
| `uvm_reg_field` override (`post_read`) | `axi4lite_w1c_rc_field`       |
| `fork-join{_any,_none}`| monitor, stress vseq, priority test           |
| Semaphore              | `axi4lite_err_inject_cbs.throttle`            |
| `$value$plusargs`      | base_test, tb_top timeout/reset               |

## Running simulations

```bash
cd sim

# Smoke test (Xcelium)
make xcelium

# Specific test + seed
make xcelium TEST=axi4lite_rand_test SEED=42

# All 18 tests (single-agent)
make regression

# Random test across 10 seeds
make rand_regress N=10

# With waveforms
make waves TEST=axi4lite_stress_test

# RAL test (requires UVM RAL library)
make xcelium TEST=axi4lite_ral_test

# Factory override test
make xcelium TEST=axi4lite_override_test

# Alternative simulators
make questa TEST=axi4lite_smoke_test
make vcs    TEST=axi4lite_smoke_test

# RTL-only checks (no simulator license required)
make verilator_check          # Verilator lint
make iverilog_sim             # iverilog compile + run smoke TB
make rtl_check                # both
make formal_check             # Verilator lint of axi4lite_formal_props.sv
make formal_prove             # SymbiYosys bmc + cover (fast)
make formal_prove_all         # bmc + cover + k-induction (all passing, ~15s)

# Multi-initiator test (§2.10 — arbiter + two active agents)
make multi_test

# Coverage report (Xcelium imc)
make cov_report
```

## Test inventory

| Test class                  | What it covers                                    |
|-----------------------------|---------------------------------------------------|
| `axi4lite_smoke_test`       | Write + readback REG0                             |
| `axi4lite_oob_test`         | Out-of-range writes and reads return SLVERR       |
| `axi4lite_rand_test`        | 50 random accesses with randcase weighting        |
| `axi4lite_ro_test`          | REG2 ignores writes, returns reset value          |
| `axi4lite_w1c_test`         | W1C bits + clear-on-read behavior                 |
| `axi4lite_strb_test`        | All byte-lane strobe combinations                 |
| `axi4lite_ral_test`         | RAL hw_reset + bit_bash + custom RAL sequence     |
| `axi4lite_stress_test`      | Virtual sequence: concurrent fork-join_any        |
| `axi4lite_override_test`    | Factory type override → err_seq_item (SLVERR)     |
| `axi4lite_callback_test`    | Error-injection callback, random delay injection  |
| `axi4lite_priority_test`    | Sequencer lock/grab with background traffic       |
| `axi4lite_coverage_test`    | CDV loop: `$get_coverage()` until 90% goal        |
| `axi4lite_perf_test`        | SLA latency tracking via `axi4lite_perf_monitor`  |
| `axi4lite_lib_test`         | `uvm_sequence_library` random selection (20–40 sequences)   |
| `axi4lite_backpressure_test` | `BP_RANDOM` on B-channel + `BP_NEVER_READY` on R-channel    |
| `axi4lite_proto_err_test`   | Class-scope enum typedef + `dist` constraint; glitch/corrupt injection |
| `axi4lite_backdoor_test`    | RAL frontdoor/backdoor compare; `poke()` + frontdoor verify; W1C+RC mirror |
| `axi4lite_reset_test`       | Cold/mid-write/glitch/repeated resets via `rst_if`; recovery verified |
| `axi4lite_recording_test`   | `begin_tr`/`end_tr` waveform annotation; `uvm_event_pool` write-done counting |
| `axi4lite_multi_test`       | §2.10: two active agents through arbiter; interleaved traffic via `uvm_barrier`; uses `tb_top_multi` + `xrun_multi.f`; run with `make multi_test` |
