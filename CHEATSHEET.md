# Interview Cheat Sheet — AXI4-Lite UVM TB

One-sentence explanation for each major feature, with the file to point at.
Organized by likely interview question angle.

---

## "Walk me through your testbench architecture."

| What | File | One sentence |
|---|---|---|
| Agent/env/test hierarchy | `tb/agents/axi4lite_agent_pkg.sv`, `tb/env/axi4lite_env_pkg.sv` | Standard UVM layering: agent owns driver+monitor+sequencer; env owns agents, scoreboard, coverage, virtual sequencer, and RAL |
| Nested env (scoreboard) | `tb/env/axi4lite_sb_pkg.sv` | Predictor and checker live in their own `axi4lite_sb_env` so they can be swapped or reused independently — standard industry pattern |
| Config object | `tb/cfg/axi4lite_cfg_pkg.sv` | One `axi4lite_agent_cfg` object passed through config_db rather than N scalar entries; driver, monitor, and env read it with one `get()` call |
| Virtual sequencer | `tb/env/axi4lite_env_pkg.sv` | `axi4lite_vsequencer` is a plain component with handles to the real agent sequencer and the reset interface — no `seq_item_port` of its own |
| RAL | `tb/ral/axi4lite_ral_pkg.sv` | reg0–3 + reg_block + adapter + explicit predictor; mirrors update on every observed bus transaction regardless of whether the RAL initiated it |

---

## "How does your scoreboard work?"

| What | File | One sentence |
|---|---|---|
| Checker/predictor split | `tb/env/axi4lite_sb_pkg.sv` | Monitor fans out to both predictor (computes expected item from SV shadow) and checker (queues actual DUT output); checker pairs them in FIFO order |
| `uvm_analysis_imp_decl` | `tb/env/axi4lite_sb_pkg.sv:9–10` | Macro generates distinct `write_actual()` and `write_expected()` methods on the checker so both streams arrive on separate named ports |
| DPI cross-check | `dpi/axi4lite_dpi.c`, `tb/env/axi4lite_sb_pkg.sv` | C golden model tracks state independently; checker calls `dpi_check_read()` on every read to verify SV shadow and DUT against a third reference |
| Custom comparer | `tb/env/axi4lite_sb_pkg.sv:axi4lite_seq_item_cmp` | Sets `show_max=8` so UVM surfaces up to 8 field-level diffs per comparison rather than stopping at the first |

---

## "Tell me about your sequence strategy."

| What | File | One sentence |
|---|---|---|
| Base helper tasks | `tb/sequences/axi4lite_seq_lib_pkg.sv:axi4lite_base_seq` | `write_reg(addr,data,strb)` and `read_reg(addr,data)` using `uvm_create`+`uvm_send` — full control over fields without constraint overhead |
| `randcase` weighting | `tb/sequences/axi4lite_seq_lib_pkg.sv:axi4lite_rand_seq` | `randcase 2: write / 1: read` — seeded by `-svseed` so it's reproducible, unlike ad-hoc `$urandom_range` |
| `randsequence` | `tb/sequences/axi4lite_seq_lib_pkg.sv:axi4lite_directed_seq` | Grammar-based weighted stimulus: `txn: WRITE:=3 \| READ:=2 \| WR_THEN_RD:=4 \| W1C_CORNER:=1` — rarely shown, demonstrates BNF-style generation |
| Sequence library | `tb/sequences/axi4lite_seq_lib_pkg.sv:axi4lite_seq_library` | `uvm_sequence_library` with 9 registered sequences; test sets `UVM_SEQ_LIB_RAND` and `min/max_random_count` — random selection without writing a loop |
| Virtual sequences | `tb/sequences/axi4lite_seq_lib_pkg.sv:axi4lite_stress_vseq` | `fork-join_any` runs `rand_seq` + `strb_seq` concurrently; whichever finishes first wins; `disable fork` kills the loser |
| `lock` / `grab` | `tb/sequences/axi4lite_seq_lib_pkg.sv:axi4lite_priority_seq` | `lock()` waits politely for all current items to drain; `grab()` preempts immediately — shown together so the interviewer can ask about the difference |
| `uvm_do_with` vs `uvm_create`+`uvm_send` | throughout | `uvm_do_with` — factory + randomize + send in one macro; `uvm_create`+`uvm_send` — explicit field assignment, no constraint overhead |

---

## "How do you test reset?"

| What | File | One sentence |
|---|---|---|
| Reset interface | `tb/interfaces/rst_if.sv` | Separate interface (`rst_if`) with `assert_reset(cycles)` task and `ctrl_mp` modport — reset is its own verification concern, not embedded in the AXI interface |
| Interface task import in modport | `tb/interfaces/rst_if.sv:ctrl_mp` | `modport ctrl_mp(output aresetn, import assert_reset, import glitch_reset)` — only components holding `ctrl_mp` can call reset tasks |
| Reset virtual sequence | `tb/sequences/axi4lite_seq_lib_pkg.sv:axi4lite_reset_vseq` | Four scenarios: cold reset, mid-write reset, glitch reset (1 cycle), repeated resets every N cycles; verifies REG0=0 and REG3=0xFFFF_FFFF after recovery |
| `fork-join_any` + `disable fork` | `tb/sequences/axi4lite_seq_lib_pkg.sv` | Repeated-reset stress runs AXI traffic and a reset timer concurrently; `join_any` fires when either completes; `disable fork` kills the survivor |
| Release on negedge | `tb/interfaces/rst_if.sv:assert_reset` | De-asserts `aresetn` on falling edge to give DUT a clean rising edge after reset — avoids setup violations |

---

## "What SVA properties did you write?"

| Category | Label | One sentence |
|---|---|---|
| Safety — stability | `AW_VALID_STABLE` etc. | AXI §A3.2.1: once `xVALID` asserts, it must not drop before `xREADY`; payload must not change while held |
| Liveness | `AW_MUST_ACCEPT`, `B_RESP_ARRIVES` | `\|-> ##[1:TIMEOUT]` — the DUT *must* accept the address and *must* send a response within 32 cycles; simulation can't just hang |
| FSM state-machine | `BVALID_IN_RESP`, `B_HS_TO_IDLE` | Internal `wr_state` passed through `bind` port list; asserts `bvalid` is only ever asserted in `WS_RESP`, and B-handshake must return FSM to `WS_IDLE` next cycle |
| Performance bounds | `WR_PERF_BOUND`, `RD_PERF_BOUND` | `(AW handshake) \|-> ##[0:8] (B handshake)` — write must complete within 8 cycles; tighter than TIMEOUT, catches latency regressions |
| Formal module | `rtl/axi4lite_formal_props.sv` | Standalone module with `assume` (master obligations) + `assert` (DUT obligations); no UVM/clocking-block deps; lint with `make formal_check` |

---

## "How do you use the RAL?"

| What | File | One sentence |
|---|---|---|
| Adapter | `tb/ral/axi4lite_ral_pkg.sv:axi4lite_reg_adapter` | `reg2bus()` converts `uvm_reg_bus_op` to `axi4lite_seq_item`; `bus2reg()` converts the response back; the adapter is the only RAL-specific code |
| Explicit predictor | `tb/env/axi4lite_env_pkg.sv` | `uvm_reg_predictor` wired to `agent.ap`; keeps mirror values current from observed bus traffic — works even for sequences that bypass the RAL |
| Backdoor | `tb/sequences/axi4lite_seq_lib_pkg.sv:axi4lite_backdoor_seq` | `add_hdl_path_slice` registers the HDL paths; frontdoor write then backdoor read verifies the two paths agree; `poke()` writes via HDL path, then frontdoor read verifies |
| Custom field type | `tb/ral/axi4lite_ral_pkg.sv:axi4lite_w1c_rc_field` | Extends `uvm_reg_field` and overrides `post_read()` to zero the mirror on every read — exactly models the W1C+RC side-effect without simulator hacks |
| Per-register covergroup | `tb/ral/axi4lite_ral_pkg.sv:axi4lite_reg0` | `covergroup reg0_cg with function sample(data, is_read)` inside the register class; `UVM_CVR_ALL` in `reg_block.new()` enables the built-in RAL coverage |

---

## "How do you handle back-pressure and protocol errors?"

| What | File | One sentence |
|---|---|---|
| `bp_mode_e` | `tb/cfg/axi4lite_cfg_pkg.sv` | Package-scope enum: `BP_ALWAYS_READY` / `BP_RANDOM` / `BP_NEVER_READY` — set per channel in the cfg object |
| B/R channel tasks | `tb/agents/axi4lite_agent_pkg.sv:handle_b_channel` | Driver dispatches to `handle_b_channel()` / `handle_r_channel()` after AW+W or AR; each task applies the configured stall policy |
| Protocol error callback | `tb/env/axi4lite_env_pkg.sv:axi4lite_proto_err_cbs` | `pre_drive()` randomly injects glitches (1-cycle awvalid drop) or strobe corruption; SVA fires; `report_catcher` counts and the test verifies the count is in range |
| `dist` constraint | `tb/env/axi4lite_env_pkg.sv:c_err_dist` | `err_type dist { ERR_NONE := 8, [ERR_DROP_AWVALID:ERR_CHANGE_DATA] := 2 }` — 80% clean, 20% error, class-scope `typedef enum` for the error type |

---

## "Tell me about your coverage strategy."

| What | File | One sentence |
|---|---|---|
| Functional coverage | `tb/env/axi4lite_env_pkg.sv:axi4lite_coverage` | Coverpoints for access type, address, strobe, response, timing (AW-to-W gap, idle after resp); `cross` of resp × address with `ignore_bins` for impossible combinations |
| CDV loop | `tb/tests/axi4lite_test_pkg.sv:axi4lite_coverage_test` | `do { run batch; cov=$get_coverage(); } while (cov<90 && iter<20)` — classic CDV pattern; logs coverage after each batch |
| `has_coverage` cfg flag | `tb/cfg/axi4lite_cfg_pkg.sv` | Set to 0 to skip creating `cov` and `perf_mon` in the env — useful for the multi-initiator env's passive monitor where coverage is on the DUT-side agent |
| RAL coverage | `tb/ral/axi4lite_ral_pkg.sv` | `UVM_CVR_ALL` enables built-in register coverage; per-register `reg0_cg` adds explicit walking-ones and access-type coverpoints |

---

## "Describe your multi-initiator setup."

| What | File | One sentence |
|---|---|---|
| Round-robin arbiter | `rtl/axi4lite_arbiter.sv` | 2:1 mux-arbiter with `busy`/`grant`/`last_grant` state; grant is locked during a transaction (AW/AR accepted → B/R complete) to prevent mid-transaction switching |
| Passive agent | `tb/env/axi4lite_multi_env_pkg.sv:axi4lite_multi_env` | `cfg_mon.is_active = UVM_PASSIVE` before creating `mon_ag` — only monitor is instantiated; watches the DUT-side interface and drives scoreboard and coverage |
| Per-agent config_db paths | `tb/top/tb_top_multi.sv` | `config_db::set(null, "uvm_test_top.env.mst0", "drv_vif", ...)` scopes each interface to its specific agent — prevents the second `get()` from matching the wrong interface |
| Multi-handle vseqr | `tb/env/axi4lite_multi_env_pkg.sv:axi4lite_multi_vseqr` | `sqr0`, `sqr1`, and `rst_vif` handles on one sequencer; `uvm_declare_p_sequencer` binds `p_sequencer` to this type — fatal at elaboration if started on wrong sequencer |
| `uvm_barrier` interleave | `tb/env/axi4lite_multi_env_pkg.sv:axi4lite_interleave_vseq` | Threshold=2 barrier: both fork branches call `bar.wait_for()` after their sequence completes; neither releases the join until both are done |
| Separate filelist | `sim/xrun_multi.f` | Excludes `tb_top.sv` to prevent a double `bind` — a `bind` compiled in any module applies globally to all instances of the target |

---

## "What transaction recording / debug visibility do you have?"

| What | File | One sentence |
|---|---|---|
| `begin_tr` / `end_tr` | `tb/agents/axi4lite_agent_pkg.sv:monitor_writes/reads` | Called on every monitored item; Xcelium SimVision renders these as named transaction streams in the waveform viewer alongside signal-level activity |
| `uvm_event_pool` | `tb/agents/axi4lite_agent_pkg.sv` → `tb/tests/axi4lite_test_pkg.sv` | Monitor calls `get_global("axi4l_write_done").trigger(item)` after B handshake; `axi4lite_recording_test` counts arrivals with `wait_trigger_data()` in a background `fork-join_none` |
| Print topology | `tb/env/axi4lite_env_pkg.sv:start_of_simulation_phase` | `uvm_top.print_topology()` dumps the full component tree to the log at the start of every simulation |
| Factory print | `tb/tests/axi4lite_test_pkg.sv:end_of_elaboration_phase` | `uvm_factory::get().print(1)` logs all registered types and active overrides — confirms factory substitutions were applied before the first simulation cycle |

---

## Quick reference: which test exercises what

| Feature to demo | Test to run |
|---|---|
| Basic sanity | `axi4lite_smoke_test` |
| Constrained random | `axi4lite_rand_test` |
| W1C + clear-on-read | `axi4lite_w1c_test` |
| Factory override | `axi4lite_override_test` |
| Callbacks | `axi4lite_callback_test` |
| Sequencer lock/grab | `axi4lite_priority_test` |
| RAL (hw_reset, bit_bash, backdoor) | `axi4lite_ral_test`, `axi4lite_backdoor_test` |
| Sequence library | `axi4lite_lib_test` |
| Coverage-driven loop | `axi4lite_coverage_test` |
| Back-pressure | `axi4lite_backpressure_test` |
| Protocol error inject | `axi4lite_proto_err_test` |
| Performance SLA | `axi4lite_perf_test` |
| Reset scenarios | `axi4lite_reset_test` |
| Transaction recording | `axi4lite_recording_test` |
| Multi-initiator | `axi4lite_multi_test` (`make multi_test`) |

---

## "What's `randc`, `mailbox`, `pure virtual`?"

| Keyword | File | One sentence |
|---|---|---|
| `randc` | `tb/sequences/axi4lite_seq_lib_pkg.sv:axi4lite_strb_cycler` | Unlike `rand` (may repeat), `randc` cycles through all values in the domain before repeating — `strb_cycler.randomize()` called 15 times gives all 15 non-zero byte-lane patterns |
| `mailbox #(T)` | `tb/agents/axi4lite_agent_pkg.sv:axi4lite_monitor` | Typed built-in FIFO channel; `collect_writes()` puts completed items; `publish_writes()` gets and fans out — decouples collection timing from scoreboard fan-out |
| `virtual class` | `tb/agents/axi4lite_agent_pkg.sv:axi4lite_drv_cbs` | Abstract class that cannot be instantiated; forces every concrete callback to implement `cbs_kind()` via `pure virtual function` |
| `pure virtual` | `tb/agents/axi4lite_agent_pkg.sv:axi4lite_drv_cbs` | Omits a body — derived class MUST override or it is also abstract; `axi4lite_err_inject_cbs` and `axi4lite_proto_err_cbs` both implement it |
| `$rose` / `$fell` / `$past` | `rtl/axi4lite_slave_sva.sv` | Temporal sample functions; `$rose(awvalid)` detects first assertion; `$fell(aresetn)` catches reset falling edge; `$past(wr_state)` looks back one cycle at FSM state |
| `[*N]` consecutive repetition | `rtl/axi4lite_slave_sva.sv:s_bvalid_held_until_bready` | `bvalid [*1:TIMEOUT] ##0 (bvalid&&bready)` — bvalid true for 1..N consecutive cycles ending when bready fires |
| `[->N]` goto repetition | `rtl/axi4lite_slave_sva.sv:s_w_after_aw` | `(wvalid&&wready)[->1]` — matches the first occurrence of W handshake (non-consecutive; skips cycles where the condition is false) |
| `[=N]` non-consecutive | `rtl/axi4lite_slave_sva.sv:COV_BPRESSURE_1` | `bready_low[=1]` — bready de-asserted exactly once in the window; unlike `[->]` the sequence does not end at the match point; requires Xcelium/VCS/Questa (not Verilator) |

---

## "What are the three forms of zero-delay / end-of-sim assertions?"

Three distinct `assert` forms, each evaluated in a different SV scheduler region.

| Form | Syntax | When it fires | File / location |
|---|---|---|---|
| Immediate | `assert (expr)` | Active region at the procedural evaluation point — no scheduling delay | `tb/agents/axi4lite_agent_pkg.sv:collect_writes,collect_reads` |
| Deferred immediate | `assert #0 (expr)` | NBA (Non-Blocking Assignment) region at the end of the current time step — after all Active/Re-Active updates settle | `tb/env/axi4lite_sb_pkg.sv:check_pair` |
| End-of-simulation | `assert final (expr)` | Observed region after the very last time step — no more simulation can happen | `tb/top/tb_top.sv:final` |

**Why three forms instead of one?**

- **Immediate** is used in the monitor to catch protocol violations (mis-aligned address, illegal response code, zero wstrb) at the cycle they occur — the waveform timestamp matches exactly.
- **Deferred** (`#0`) is used in `check_pair()` for the queue-ordering sanity check — the expression reads class-object fields that could theoretically be written by another process in the same time step; `#0` guarantees a stable read after all Active updates.
- **`assert final`** is used at simulation end to catch forgotten in-flight transactions — any `xvalid` still high when the test calls `$finish` means a channel was started but never completed.

**In-code summary:**
```systemverilog
// 1. Immediate — fires right here, right now
assert (vif.monitor_cb.awaddr[1:0] == 2'b00)
    else `uvm_error("MON", "AW addr not word-aligned")

// 2. Deferred immediate — evaluates after all Active-region writes settle
assert #0 (act.access === exp.access && act.addr === exp.addr)
    else `uvm_error("CHK", "Queue pairing error")

// 3. End-of-simulation — fires once, after $finish, in Observed region
final begin
    assert final (!axi_if.awvalid) else $error("awvalid still high at end of sim");
end
```

**Interviewer follow-up gotchas:**
- `assert #0` is NOT allowed in a pure `function` body unless that function is called from a procedural context (task / initial / always). In this TB `check_pair()` is a function called from `run_phase` — that qualifies.
- `assert final` inside a `final` block is legal and idiomatic; a plain `assert` inside `final` would also work since `final` runs at simulation end anyway — but naming it `assert final` documents intent.
- An immediate `assert` in an `always_comb` is re-evaluated every time inputs change; an `assert #0` there waits for the end of the entire delta cycle — useful for multi-driver nets where intermediate glitches would cause false fires.

---

## Things to say up front about what this can't run without

- **Xcelium / Questa / VCS license** — all UVM tests require one; RTL-only checks (`make rtl_test`) need only Verilator or iverilog
- **Formal tool** — `axi4lite_formal_props.sv` is lint-only via Verilator; actual formal verification needs JasperGold or VC Formal
- **Backdoor HDL paths** — `add_hdl_path_slice` paths are Xcelium-syntax; `poke()`/`peek()` need PLI/DPI force-release support from the simulator
- **SimVision transaction streams** — `begin_tr`/`end_tr` produce waveform annotations only in Xcelium's native SHMAX format
