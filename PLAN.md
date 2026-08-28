# TB Enhancement Plan — AXI4-Lite Slave UVM Testbench

**Date:** 2026-05-15  
**Scope:** UVM/SV enhancements only (RTL is stable)  
**Goal:** Production-quality verification environment demonstrating full
industry-standard DV methodology for Olix interview.

---

## 1. Current State Assessment

### What exists

| Layer | Classes / Files | Gaps |
|---|---|---|
| Agent | `axi4lite_seq_item`, driver, monitor, agent | No back-pressure control; driver drives AW+W simultaneously only |
| Config | `axi4lite_agent_cfg` | No per-field coverage enable/disable |
| Env | Scoreboard (shadow + DPI), coverage, virtual sequencer, RAL predictor | Scoreboard is monolithic; no predictor/checker split |
| RAL | reg0–3 classes, reg_block, adapter | No backdoor access; W1C+RC combined type not modeled; no field-level coverage |
| Sequences | write/read/rand/strb/ral/virtual/priority | No reset sequence; no back-pressure seq; no out-of-range seq; `randsequence` not used |
| Tests | 10 tests covering main scenarios | No coverage-closure-driven test; no multi-reset test; no performance test |
| SVA | 13 assertions + cover points | No liveness properties; no performance bounds; no state-machine properties |
| DPI | Shadow register model | No backdoor force/release path; not wired to RAL backdoor |

### What is NOT present (targeted by this plan)

- Coverage-driven verification (CDV) framework — explicit closure loop
- Checker / predictor scoreboard split (TLM-based)
- `uvm_sequence_library` with weighted selection
- `randsequence` block
- Back-pressure sequences (toggling `bready` / `rready`)
- Protocol-error injection (drop `awvalid` mid-handshake)
- Mid-simulation reset sequence
- RAL backdoor access via DPI
- Custom RAL field access type for W1C+RC
- Performance measurement (latency, throughput) inside the monitor
- `uvm_transaction` recording / wave annotation
- Custom phase domain for "drain" control
- Liveness SVA (`|-> ##[1:N]` with must-fire semantics)
- Formal-extraction-ready property package
- `uvm_algorithmic_comparator` for scoreboard
- Multiple-initiator scenario (two active agents)

---

## 2. Prioritized Enhancement Areas

Each item includes: what to build, files to create or modify, the specific
SV/UVM features it exercises, and an effort estimate in half-days.

---

### 2.1 Scoreboard: Checker / Predictor Split  *(P1 — 1 day)* ✓ DONE (commit c89711b)

**Motivation.** The current scoreboard combines prediction and checking in one
class. Industry practice separates them so each can be tested, reused, and
swapped independently. This is a common interview architecture question.

**Current:** `axi4lite_scoreboard` maintains a shadow model and checks in the
same `write()` / `check_*()` functions.

**Target architecture:**

```
                     analysis port (from monitor)
                             │
                    ┌────────┴────────┐
                    ▼                 ▼
           axi4lite_predictor    axi4lite_checker
         (maintains shadow;     (receives expected
          writes expected        from predictor via
          item to FIFO)          TLM FIFO; compares
                    │            with actual from
                    └────►FIFO──►monitor)
```

**New classes** (`tb/env/axi4lite_sb_pkg.sv`):

- `axi4lite_predictor extends uvm_subscriber #(axi4lite_seq_item)`
  - Maintains shadow register model (same logic as current scoreboard)
  - On each observed transaction, computes the *expected* response and writes
    it to a `uvm_tlm_fifo #(axi4lite_seq_item)` shared with the checker
  - Uses `uvm_analysis_imp_decl` to fan-in write and read transactions on
    separate `write_wr()` / `write_rd()` imps (demonstrates `_decl` macro)

- `axi4lite_checker extends uvm_scoreboard`
  - Two `uvm_analysis_imp`: one from monitor (actual), one from predictor (expected)
  - Queues both streams; pairs by sequencing; compares using a custom
    `uvm_comparer` that reports field-level differences
  - Exposes `int unsigned pass_count, fail_count` for test-level checks

- `axi4lite_sb_env extends uvm_env`
  - Replaces the current monolithic scoreboard in `axi4lite_env`
  - Demonstrates nested `uvm_env` composition

**SV/UVM features exercised:**
`uvm_analysis_imp_decl`, `uvm_tlm_fifo`, `uvm_comparer`, nested env,
fan-out analysis port, `uvm_in_order_comparator`

**Files modified:** `tb/env/axi4lite_env_pkg.sv` (swap scoreboard for sb_env),
`sim/xrun.f` (add new file)

---

### 2.2 Coverage Model: Closure-Driven Framework  *(P1 — 1 day)* ✓ DONE

**Motivation.** Coverage-driven verification is a core competency. The current
coverage class samples transactions but has no mechanism to drive the test
toward uncovered holes.

#### 2.2.1 Enhanced Covergroups

Extend `axi4lite_coverage` (`tb/env/axi4lite_env_pkg.sv`):

```systemverilog
// Protocol-timing coverage: cycles between AW and W
cp_aw_w_gap: coverpoint timing.aw_to_w_cycles {
    bins same_cycle = {0};
    bins one        = {1};
    bins two_four   = {[2:4]};
    bins five_plus  = {[5:$]};
}

// Back-to-back transactions (no idle between B/R and next AW/AR)
cp_back_to_back: coverpoint timing.idle_after_resp {
    bins back_to_back = {0};
    bins one_gap      = {1};
    bins gapped       = {[2:$]};
}

// Response type crossed with address
cx_resp_addr: cross cp_resp, cp_addr;

// Reset during active transfer
cp_rst_during_txn: coverpoint reset_events.rst_during_aw;
cp_rst_during_txn_w: coverpoint reset_events.rst_during_w;
```

New struct in `axi4lite_coverage`:
```systemverilog
typedef struct {
    int unsigned aw_to_w_cycles;
    int unsigned idle_after_resp;
} axi4lite_timing_t;
```

The monitor must be enhanced (§2.4) to measure and report these timing values
alongside each transaction.

#### 2.2.2 Coverage Closure Test

New test `axi4lite_coverage_test` (`tb/tests/axi4lite_test_pkg.sv`):

```systemverilog
class axi4lite_coverage_test extends axi4lite_base_test;
    // Runs stimulus in a loop; after each batch, samples coverage;
    // continues until goal is met or iteration limit is exceeded.
    int unsigned goal_pct    = 90;
    int unsigned max_iter    = 20;
    int unsigned batch_size  = 25;

    task run_phase(uvm_phase phase);
        int iter = 0;
        real cov;
        phase.raise_objection(this);
        do begin
            // Re-randomize the sequence seed each iteration
            run_rand_batch(batch_size);
            cov = $get_coverage();  // or covergroup API
            `uvm_info("CDV", $sformatf("Iter %0d: coverage = %.1f%%", iter, cov), UVM_NONE)
            iter++;
        end while (cov < goal_pct && iter < max_iter);
        if (cov < goal_pct)
            `uvm_warning("CDV", $sformatf("Coverage goal %.0f%% not met: %.1f%%", goal_pct, cov))
        phase.drop_objection(this);
    endtask
endclass
```

**SV/UVM features:** `$get_coverage()`, `option.goal`, `option.per_instance`,
covergroup with timing coverpoints, loop-based CDV, cross with `ignore_bins`

**Files modified:** `tb/env/axi4lite_env_pkg.sv`, `tb/tests/axi4lite_test_pkg.sv`

---

### 2.3 Sequence Library: Weighted & Directed Enhancements  *(P1 — 1 day)* ✓ DONE

#### 2.3.1 `uvm_sequence_library`

Replace `axi4lite_rand_seq` ad-hoc loop with a proper UVM sequence library
(`tb/sequences/axi4lite_seq_lib_pkg.sv`):

```systemverilog
class axi4lite_seq_library extends uvm_sequence_library #(axi4lite_seq_item);
    `uvm_object_utils(axi4lite_seq_library)
    `uvm_sequence_library_utils(axi4lite_seq_library)

    function new(string name = "axi4lite_seq_library");
        super.new(name);
        init_sequence_library();
    endfunction
endclass
```

Register member sequences with weights:
```systemverilog
// In each sequence class:
`uvm_add_to_seq_lib(axi4lite_write_seq,    axi4lite_seq_library)  // weight=1
`uvm_add_to_seq_lib(axi4lite_read_seq,     axi4lite_seq_library)  // weight=1
`uvm_add_to_seq_lib(axi4lite_wr_rd_seq,    axi4lite_seq_library)  // weight=2
`uvm_add_to_seq_lib(axi4lite_strb_seq,     axi4lite_seq_library)  // weight=1
```

Test that exercises the library:
```systemverilog
class axi4lite_lib_test extends axi4lite_base_test;
    task run_phase(uvm_phase phase);
        axi4lite_seq_library lib;
        phase.raise_objection(this);
        lib = axi4lite_seq_library::type_id::create("lib");
        lib.selection_mode = UVM_SEQ_LIB_RAND;  // or RANDC, ITEM, DEFAULT
        lib.min_random_count = 20;
        lib.max_random_count = 40;
        lib.start(env.agent.sqr);
        phase.drop_objection(this);
    endtask
endclass
```

#### 2.3.2 `randsequence` Block

Add `axi4lite_directed_seq` that uses `randsequence` to build complex, state-aware
stimulus patterns:

```systemverilog
task body();
    // randsequence: like a weighted BNF grammar for stimulus
    randsequence (main)
        main    : repeat ($urandom_range(3,8)) txn;
        txn     : WRITE := 3 | READ := 2 | WR_THEN_RD := 4 | CORNER := 1;
        WRITE   : { write_reg(pick_rw_addr(), $urandom(), 4'hF); };
        READ    : { read_reg(pick_any_addr(), rval); };
        WR_THEN_RD : { write_reg(pick_rw_addr(), $urandom(), 4'hF);
                       read_reg(pick_rw_addr(), rval); };
        CORNER  : { write_reg(32'hC, 32'hFFFF_FFFF, 4'hF);  // W1C all
                    read_reg(32'hC, rval); };                 // expect 0 (W1C+RC)
    endsequence
endtask
```

`randsequence` is a pure SV feature rarely demonstrated but highly valued in
interviews — it shows grammar-based stimulus generation.

#### 2.3.3 Directed Corner-Case Sequences

New file `tb/sequences/axi4lite_corner_seqs_pkg.sv`:

| Sequence | What it tests |
|---|---|
| `axi4lite_reset_seq` | Assert `aresetn=0` mid-transfer, then re-release; verifies DUT FSM returns to IDLE cleanly |
| `axi4lite_oob_addr_seq` | Walks through many out-of-range addresses; expects SLVERR each time |
| `axi4lite_back2back_seq` | Deasserts `bready`/`rready` for 0 cycles between each transaction |
| `axi4lite_aw_before_w_seq` | Drives AW, waits N cycles, then drives W (WS_AW path coverage) |
| `axi4lite_w_before_aw_seq` | Drives W, waits N cycles, then drives AW (WS_W path coverage) |
| `axi4lite_max_delay_seq` | Holds `bready`/`rready` deasserted for TIMEOUT-1 cycles |
| `axi4lite_all_zeros_seq` | Writes 0x00000000 to all RW registers; verifies read-zero |
| `axi4lite_all_ones_seq` | Writes 0xFFFFFFFF to all RW registers; verifies read-ones |

The reset sequence requires driver-level cooperation (see §2.4):

```systemverilog
class axi4lite_reset_seq extends axi4lite_vseq_base;
    task body();
        axi4lite_write_seq wr;
        // Start a write but interrupt it with reset
        fork
            begin : drive_write
                wr = axi4lite_write_seq::type_id::create("wr");
                wr.addr = 32'h0; wr.data = 32'hDEADBEEF; wr.strb = 4'hF;
                start_on_axi(wr);
            end
            begin : inject_reset
                // After AW fires but before B response
                @(p_sequencer.axi_sqr);  // detect AW handshake via event
                repeat (2) @(posedge p_sequencer.axi_sqr.clk);
                p_sequencer.rst_vif.aresetn = 0;
                repeat (3) @(posedge p_sequencer.axi_sqr.clk);
                p_sequencer.rst_vif.aresetn = 1;
            end
        join
    endtask
endclass
```

This requires the virtual sequencer to hold a `rst_vif` handle (see §2.6).

**SV/UVM features:** `uvm_sequence_library`, `uvm_add_to_seq_lib`,
`UVM_SEQ_LIB_RAND`/`RANDC`, `randsequence`, virtual sequences with reset
control, `fork-join`

---

### 2.4 Monitor Enhancement: Timing Metrics & Performance  *(P1 — 0.5 days)* ✓ DONE

**Motivation.** The current monitor collects transactions but discards timing.
A production monitor captures latency so the scoreboard can enforce
performance requirements.

**Changes to `axi4lite_monitor`** (`tb/agents/axi4lite_agent_pkg.sv`):

Add fields to `axi4lite_seq_item`:
```systemverilog
longint unsigned start_time_ps;   // time of AW/AR handshake
longint unsigned end_time_ps;     // time of B/R handshake
int unsigned     aw_to_w_cycles;  // cycles between AW and W handshakes
int unsigned     idle_before_cycles; // cycles of inactivity before AW/AR
```

In `monitor_writes()`:
```systemverilog
@(vif.monitor_cb iff (vif.monitor_cb.awvalid && vif.monitor_cb.awready));
item.start_time_ps = $realtime * 1000;
aw_cycle = $time / CLK_PERIOD;

@(vif.monitor_cb iff (vif.monitor_cb.wvalid && vif.monitor_cb.wready));
item.aw_to_w_cycles = ($time / CLK_PERIOD) - aw_cycle;

@(vif.monitor_cb iff (vif.monitor_cb.bvalid && vif.monitor_cb.bready));
item.end_time_ps = $realtime * 1000;
```

New `axi4lite_perf_monitor extends uvm_subscriber #(axi4lite_seq_item)`
(`tb/env/axi4lite_env_pkg.sv`):
```systemverilog
class axi4lite_perf_monitor extends uvm_subscriber #(axi4lite_seq_item);
    longint unsigned  total_write_latency_ps = 0;
    longint unsigned  total_read_latency_ps  = 0;
    int unsigned      write_count = 0, read_count = 0;
    int unsigned      max_write_lat_ps = 0, max_read_lat_ps = 0;

    // Configurable SLA (set by test via config_db)
    int unsigned      write_sla_ps = 200_000;  // 200 ns
    int unsigned      read_sla_ps  = 100_000;  // 100 ns

    function void write(axi4lite_seq_item t);
        longint unsigned lat = t.end_time_ps - t.start_time_ps;
        if (t.access == UVM_WRITE) begin
            total_write_latency_ps += lat;
            write_count++;
            if (lat > max_write_lat_ps) max_write_lat_ps = lat;
            if (lat > write_sla_ps)
                `uvm_warning("PERF", $sformatf("Write SLA violation: %0d ps", lat))
        end else begin
            total_read_latency_ps += lat;
            read_count++;
            if (lat > max_read_lat_ps) max_read_lat_ps = lat;
            if (lat > read_sla_ps)
                `uvm_warning("PERF", $sformatf("Read SLA violation: %0d ps", lat))
        end
    endfunction

    function void report_phase(uvm_phase phase);
        if (write_count > 0)
            `uvm_info("PERF", $sformatf(
                "Write: count=%0d avg=%0d ps max=%0d ps",
                write_count,
                total_write_latency_ps / write_count,
                max_write_lat_ps), UVM_NONE)
        if (read_count > 0)
            `uvm_info("PERF", $sformatf(
                "Read:  count=%0d avg=%0d ps max=%0d ps",
                read_count,
                total_read_latency_ps / read_count,
                max_read_lat_ps), UVM_NONE)
    endfunction
endclass
```

Wire into env's `connect_phase`: `agent.ap.connect(perf_mon.analysis_export)`.

**SV/UVM features:** `$realtime`, latency fields on seq_item, performance
subscriber pattern, SLA assertion via `uvm_warning`

---

### 2.5 Driver Enhancement: Back-Pressure & Protocol Error Injection  *(P2 — 1 day)* ✓ DONE

#### 2.5.1 Back-Pressure Control

The current driver holds `bready=1` and `rready=1` at all times. This leaves
the DUT's response-channel stall logic untested.

Add to `axi4lite_agent_cfg`:
```systemverilog
// Back-pressure policy
typedef enum { BP_ALWAYS_READY, BP_RANDOM, BP_NEVER_READY } bp_mode_e;
rand bp_mode_e   bready_mode = BP_ALWAYS_READY;
rand bp_mode_e   rready_mode = BP_RANDOM;
int unsigned     bp_deassert_cycles = 3;  // for BP_NEVER_READY mode
```

In driver's `do_write()`:
```systemverilog
task handle_b_channel(inout axi4lite_seq_item rsp);
    case (cfg.bready_mode)
        BP_ALWAYS_READY: /* bready already 1 */ ;
        BP_RANDOM: begin
            // Randomly toggle bready while waiting for bvalid
            vif.driver_cb.bready <= ($urandom_range(1));
            while (!vif.driver_cb.bvalid) begin
                @(vif.driver_cb);
                vif.driver_cb.bready <= ($urandom_range(1));
            end
            vif.driver_cb.bready <= 1;
        end
        BP_NEVER_READY: begin
            vif.driver_cb.bready <= 0;
            while (!vif.driver_cb.bvalid) @(vif.driver_cb);
            repeat (cfg.bp_deassert_cycles) @(vif.driver_cb);
            vif.driver_cb.bready <= 1;
        end
    endcase
    while (!vif.driver_cb.bvalid) @(vif.driver_cb);
    rsp.resp = vif.driver_cb.bresp;
    @(vif.driver_cb);
endtask
```

New sequence `axi4lite_bp_seq` (`tb/sequences/axi4lite_corner_seqs_pkg.sv`):
```systemverilog
// Overrides cfg back-pressure mode for duration of sequence
class axi4lite_bp_seq extends axi4lite_vseq_base;
    axi4lite_cfg_pkg::axi4lite_agent_cfg::bp_mode_e bp_mode = BP_RANDOM;
    task body();
        // Save + override cfg, run traffic, restore
        ...
    endtask
endclass
```

New test: `axi4lite_backpressure_test` — runs full regression under each
`bready_mode` / `rready_mode` combination.

#### 2.5.2 Protocol Error Injection Callback

New concrete callback class `axi4lite_proto_err_cbs` (`tb/env/axi4lite_env_pkg.sv`):

```systemverilog
// Intentionally violates AXI4-Lite protocol to test DUT robustness.
// SVA assertions WILL fire; report_catcher is pre-configured to allow.
class axi4lite_proto_err_cbs extends axi4lite_drv_cbs;
    typedef enum { ERR_NONE, ERR_DROP_AWVALID, ERR_CHANGE_ADDR,
                   ERR_CHANGE_DATA } proto_err_e;
    rand proto_err_e err_type = ERR_NONE;
    constraint c_rare { err_type dist { ERR_NONE := 8, [ERR_DROP_AWVALID:ERR_CHANGE_DATA] := 2 }; }

    virtual task pre_drive(axi4lite_seq_item item);
        case (err_type)
            ERR_DROP_AWVALID:
                item.inject_delay = 100;  // force awvalid to drop (SVA should fire)
            ERR_CHANGE_ADDR:
                item.addr ^= 32'h10;      // change addr after AW seen
            default: ;
        endcase
    endtask
endclass
```

Used in a `axi4lite_proto_err_test` that deliberately triggers SVA violations,
counts them via `report_catcher`, and confirms the count is in expected range.

**SV/UVM features:** enum typedef inside class, `dist` constraint, back-pressure
state machine, `rand_mode`/`constraint_mode` toggling

---

### 2.6 RAL Enhancement: Backdoor Access & Custom Access Type  *(P2 — 1 day)* ✓ DONE

#### 2.6.1 DPI Backdoor Path

UVM RAL supports backdoor register access (reads/writes that bypass the bus
and go directly to RTL state via `uvm_mem_backdoor` or `force`). Wire the DPI
shadow as a software-backdoor and add a hardware backdoor via Xcelium HDL
path access.

In `axi4lite_ral_pkg.sv`, add to `axi4lite_reg_block.build()`:

```systemverilog
// Register HDL paths for backdoor (Xcelium syntax)
reg0.add_hdl_path_slice("tb_top.dut.reg0", 0, 32);
reg1.add_hdl_path_slice("tb_top.dut.reg1", 0, 32);
reg3.add_hdl_path_slice("tb_top.dut.reg3", 0, 32);
```

In a new sequence `axi4lite_backdoor_seq`:
```systemverilog
task body();
    uvm_status_e status;
    uvm_reg_data_t bd_val, fr_val;

    // Write via frontdoor, read via backdoor — compare
    regblock.reg0.write(status, 32'hFEED_FACE, .parent(this));
    regblock.reg0.read(status, fr_val, .path(UVM_FRONTDOOR), .parent(this));
    regblock.reg0.read(status, bd_val, .path(UVM_BACKDOOR));

    if (fr_val !== bd_val)
        `uvm_error("BD", $sformatf("Frontdoor 0x%h != backdoor 0x%h", fr_val, bd_val))

    // Write via backdoor (poke), verify frontdoor read reflects it
    regblock.reg1.poke(status, 32'hC0DE_C0DE);
    regblock.reg1.read(status, fr_val, .path(UVM_FRONTDOOR), .parent(this));
endtask
```

The `poke` / `peek` methods use HDL path access — requires the simulator to
support PLI/DPI force-release semantics.

#### 2.6.2 Custom W1C+RC Field Access Type

The current RAL models REG3 as pure `W1C`, losing the clear-on-read behavior.
Add a custom access type via `uvm_reg_field`:

```systemverilog
// In axi4lite_ral_pkg.sv:
class axi4lite_w1c_rc_field extends uvm_reg_field;
    `uvm_object_utils(axi4lite_w1c_rc_field)

    // Override post_read to clear the shadow after every read
    virtual function void post_read(uvm_reg_item rw);
        if (rw.status == UVM_IS_OK)
            set(0);  // mirror the clear-on-read side-effect
    endfunction
endclass
```

Register this field type in REG3's `build()` and use it instead of the
stock `uvm_reg_field`. This is a precise demo of RAL field customization.

#### 2.6.3 Coverage-Integrated RAL

Enable built-in RAL coverage model and add field-level coverage:

```systemverilog
class axi4lite_reg_block extends uvm_reg_block;
    function new(...);
        super.new(name, UVM_CVR_ALL);  // enable all built-in coverage
    endfunction
```

Add explicit covergroup inside each register class:
```systemverilog
class axi4lite_reg0 extends uvm_reg;
    covergroup reg0_cg with function sample(uvm_reg_data_t data, bit is_read);
        cp_access: coverpoint is_read { bins wr = {0}; bins rd = {1}; }
        cp_data: coverpoint data {
            bins zero      = {32'h0};
            bins all_ones  = {32'hFFFF_FFFF};
            bins walking1  = {32'h1, 32'h2, 32'h4, 32'h8, 32'h10, 32'h20,
                              32'h40, 32'h80, 32'h100 /* ... */};
            bins others    = default;
        }
    endgroup
    ...
endclass
```

**SV/UVM features:** `UVM_FRONTDOOR`/`UVM_BACKDOOR`, `poke()`/`peek()`,
`add_hdl_path_slice`, virtual method override on `uvm_reg_field`, `UVM_CVR_ALL`,
per-register covergroup

---

### 2.7 SVA Enhancement: Liveness, State-Machine & Formal Properties  *(P2 — 1 day)*  ✓ DONE

#### 2.7.1 Liveness Properties

Current SVA checks stability ("if X, then X stays"). Add liveness: "X must
eventually occur."

In `axi4lite_slave_sva.sv`:

```systemverilog
// AW channel: if awvalid is seen, awready MUST assert within TIMEOUT cycles.
// (Current property checks B arrives; this checks the DUT is responsive on AW itself.)
property p_aw_must_be_accepted;
    @(posedge aclk) disable iff (rst)
    awvalid |-> ##[1:TIMEOUT] awready;
endproperty

property p_w_must_be_accepted;
    @(posedge aclk) disable iff (rst)
    wvalid |-> ##[1:TIMEOUT] wready;
endproperty

property p_ar_must_be_accepted;
    @(posedge aclk) disable iff (rst)
    arvalid |-> ##[1:TIMEOUT] arready;
endproperty
```

#### 2.7.2 Write FSM State-Machine Properties

Assert that the DUT's write FSM progresses through its states correctly.
These use internal RTL signals (accessed via `bind`):

```systemverilog
// After accepting AW without W, DUT must stay in WS_AW until W arrives
property p_ws_aw_stable;
    @(posedge aclk) disable iff (rst)
    (wr_state == WS_AW && !wvalid) |=> (wr_state == WS_AW);
endproperty

// Once bvalid is asserted, wr_state must be WS_RESP
property p_bvalid_implies_resp;
    @(posedge aclk) disable iff (rst)
    bvalid |-> (wr_state == WS_RESP);
endproperty

// After B handshake, must return to IDLE next cycle
property p_b_handshake_to_idle;
    @(posedge aclk) disable iff (rst)
    (bvalid && bready) |=> (wr_state == WS_IDLE);
endproperty
```

These are only possible via `bind` because they reference `wr_state` inside
the DUT — demonstrates the power of bound assertions vs. external monitors.

#### 2.7.3 Performance Bound Assertions

```systemverilog
// Write transaction must complete (AW→B) within 8 cycles
property p_write_perf_bound;
    @(posedge aclk) disable iff (rst)
    (awvalid && awready) |-> ##[1:8] (bvalid && bready);
endproperty

// Read transaction (AR→R) within 4 cycles
property p_read_perf_bound;
    @(posedge aclk) disable iff (rst)
    (arvalid && arready) |-> ##[1:4] (rvalid && rready);
endproperty
```

#### 2.7.4 Formal Extraction Package

Create `rtl/axi4lite_formal_props.sv` — a standalone property module with no
`disable iff` and no clocking blocks, suitable for direct import into
JasperGold or VC Formal without modification:

```systemverilog
// Formal-ready: no UVM, no clocking blocks, no $time
module axi4lite_formal_props (input clk, rst_n, /* all DUT ports */);
    default clocking cb @(posedge clk); endclocking
    default disable iff (!rst_n);

    // Subset of safety + liveness properties with formal-compatible syntax
    AW_STABLE:  assert property (awvalid && !awready |=> awvalid);
    AW_ACCEPTS: assert property (awvalid |-> ##[1:32] awready);
    ...
endmodule
```

This demonstrates awareness of formal verification methodology and the
difference between simulation assertions and formal properties.

**SV/UVM features:** liveness properties, internal-signal bind assertions,
`##[m:n]` implication, repetition operators, formal-compatible property module

---

### 2.8 Reset Verification  *(P2 — 0.5 days)*  ✓ DONE

**Files to create:** `tb/sequences/axi4lite_corner_seqs_pkg.sv` (continued)

#### 2.8.1 Virtual Sequencer Reset Interface

Add `virtual interface` handle to `axi4lite_vsequencer` for reset control:
```systemverilog
class axi4lite_vsequencer extends uvm_sequencer;
    uvm_sequencer #(axi4lite_seq_item) axi_sqr;
    virtual rst_if                     rst_vif;  // NEW: controls aresetn
endclass
```

Create `tb/interfaces/rst_if.sv`:
```systemverilog
interface rst_if(input clk);
    logic aresetn;
    task assert_reset(int cycles);
        aresetn = 0;
        repeat (cycles) @(posedge clk);
        aresetn = 1;
    endtask
endinterface
```

The reset interface is a separate SV interface to demonstrate that reset
is its own verification concern, independent of the data interface.

#### 2.8.2 Reset Scenarios

| Scenario | Where reset falls | Expected DUT behavior |
|---|---|---|
| Cold reset | Before any traffic | All outputs de-asserted; FSM in IDLE |
| Reset during write address | AW accepted, W pending | FSM returns to IDLE; no B response |
| Reset during write data | W accepted, AW pending | FSM returns to IDLE; no B response |
| Reset during response | bvalid=1, bready=0 | bvalid de-asserted; no B handshake |
| Reset during read | rvalid=1, rready=0 | rvalid de-asserted |
| Glitch reset (1 cycle) | During normal operation | Must handle; outputs correct after |
| Repeated resets | Every 20 cycles | Stress DUT reset logic |

New test `axi4lite_reset_test`:
```systemverilog
task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    foreach (scenario) begin
        setup_scenario(scenario);
        inject_reset(scenario.reset_point);
        verify_recovery();
    end
    phase.drop_objection(this);
endtask
```

**SV/UVM features:** separate reset interface, interface task, virtual
sequencer with multiple vif handles, scenario-parameterized testing

---

### 2.9 `uvm_transaction` Recording & Wave Annotation  *(P3 — 0.5 days)*  ✓ DONE

**Motivation.** Transaction recording annotates waveforms with abstract-level
transaction boundaries — invaluable for debug. Rarely implemented but impressive.

In `axi4lite_monitor.run_phase()`:
```systemverilog
task monitor_writes();
    forever begin
        axi4lite_seq_item item;
        uvm_transaction_recorder rec;

        @(... AW handshake ...);
        item = axi4lite_seq_item::type_id::create("mon_wr");

        // Begin recording — creates a waveform stream visible in SimVision / DVE
        void'(begin_tr(item, "AXI4L_WRITE"));

        // ... collect W and B ...

        end_tr(item);  // closes the waveform transaction marker
        ap.write(item);
    end
endtask
```

For Xcelium: the `$shm_open` + recording calls produce SimVision transaction
streams. For Questa: use `$dumpports` or ModelSim wave streaming API.

Also add `uvm_event`-based notification:
```systemverilog
// Publish "write_done" event to global pool when B is received
uvm_event_pool::get_global("axi4l_write_done").trigger(item);
```

Tests and sequences can wait on `uvm_event_pool::get_global("axi4l_write_done")`
instead of polling the scoreboard — demonstrates event-driven synchronization.

**SV/UVM features:** `begin_tr()`, `end_tr()`, `uvm_transaction` recording,
event-based inter-component notification via global event pool

---

### 2.10 Multiple-Initiator Scenario  *(P3 — 1 day)*  ✓ DONE

**Motivation.** Real AXI4-Lite fabrics have multiple masters. Demonstrating a
multi-master TB setup shows understanding of arbitration and the agent
topology needed to handle it.

For this DUT (single-slave, no arbiter), create a **stimulus-side multi-agent**
setup where two agents drive from the same initiator port, with an external
arbiter instantiated in `tb_top`. This exercises:

- Multiple agent instances in one environment
- Agent configuration isolation (separate cfg objects)
- Virtual sequencer coordinating multiple `sqr` handles
- Arbitration sequence that interleaves traffic from both agents
- Coverage of interleaved vs. sequential access patterns

New env class `axi4lite_multi_env extends uvm_env`:
```systemverilog
class axi4lite_multi_env extends uvm_env;
    axi4lite_agent  mst0;        // active agent
    axi4lite_agent  mst1;        // active agent
    axi4lite_agent  monitor_ag;  // passive — watches DUT output
    axi4lite_vsequencer vseqr;
    // ...
endclass
```

New virtual sequencer with two `axi_sqr` handles:
```systemverilog
class axi4lite_multi_vseqr extends uvm_sequencer;
    uvm_sequencer #(axi4lite_seq_item) sqr0, sqr1;
endclass
```

New virtual sequence `axi4lite_interleave_vseq`:
```systemverilog
// Runs seq0 and seq1 concurrently on separate sequencers;
// uvm_barrier ensures they both complete before reporting
task body();
    uvm_barrier bar = new("bar", 2);
    fork
        begin seq0.start(p_sequencer.sqr0, this); bar.wait_for(); end
        begin seq1.start(p_sequencer.sqr1, this); bar.wait_for(); end
    join
endtask
```

**SV/UVM features:** multiple agent instances, passive agent, multi-handle
virtual sequencer, barrier synchronization, separate cfg objects per agent

---

## 3. Enhancement Dependency Graph

```
§2.4 Monitor timing           ──► §2.2.1 Timing coverpoints
§2.4 Monitor timing           ──► §2.9 Transaction recording
§2.1 Checker/predictor split  ──► §2.2.2 CDV loop (uses checker API)
§2.5.1 Back-pressure          ──► §2.3.3 BP sequence / BP test
§2.6.1 Backdoor               ──► §2.3.3 Backdoor sequence
§2.3.3 Reset sequence         ──► §2.8 Reset tests (uses rst_if)
§2.8 rst_if                   ──► §2.10 Multi-agent (passive monitor needs clean reset)
§2.7.4 Formal props           ──► formal tool (independent of rest)
```

Items with no upstream dependencies (can start anytime):
§2.3.2 `randsequence`, §2.7 SVA liveness, §2.6.2 Custom field type

## 3. Deep Research & Stability Fixes *(2026-05-16)*

The following critical stability and methodology fixes were identified and applied during final environment validation:

- **RTL: REG3 Simultaneous Access Priority:** Fixed a race condition where simultaneous W1C and RC accesses to REG3 resulted in non-deterministic behavior. Updated RTL to ensure RC (Read-Clear) has ultimate priority, clearing all bits even if a W1C write occurs in the same cycle.
- **TB: Monitor Deterministic Ordering:** Refactored `axi4lite_monitor` to use a unified `publish_transactions` task with internal mailboxes. This ensures that if a Read and Write complete in the same cycle, the Read is always published to the scoreboard first, matching the DUT's Read-before-Write update priority and eliminating scoreboard race conditions.
- **SVA/Formal: Verilator Compatibility:** Updated all performance bound properties from `##[0:N]` to `##[1:N]`. This maintains Verilator/Formal compatibility (which lacks support for `##0` in ranges) while remaining correct for the registered, FSM-based DUT.
- **Validation:** Created `tb/top/rtl_simul_tb.sv` to empirically verify the simultaneous access behavior and confirm the fix.

---

## 4. Milestone Schedule

| Milestone | Items | Target |
|---|---|---|
| M1: Scoreboard & coverage foundation | §2.1, §2.2.1 | Day 1 |
| M2: Sequence richness | §2.3.1, §2.3.2, §2.3.3 (directed only) | Day 2 |
| M3: Driver/monitor completeness | §2.4, §2.5.1 | Day 3 |
| M4: RAL completeness | §2.6.1, §2.6.2, §2.6.3 | Day 4 |
| M5: SVA + formal | §2.7 (all) | Day 5 |
| M6: Reset + protocol error | §2.8, §2.5.2 | Day 6 |
| M7: Recording + CDV loop | §2.9, §2.2.2 | Day 7 |
| M8: Multi-initiator | §2.10 | Day 8 |

---

## 5. Feature-to-File Mapping

| New / changed file | What goes in it |
|---|---|
| `tb/env/axi4lite_sb_pkg.sv` | `axi4lite_predictor`, `axi4lite_checker`, `axi4lite_sb_env` |
| `tb/env/axi4lite_env_pkg.sv` | Add `axi4lite_perf_monitor`, `axi4lite_proto_err_cbs`, swap scoreboard for sb_env |
| `tb/sequences/axi4lite_corner_seqs_pkg.sv` | `axi4lite_reset_seq`, `axi4lite_oob_addr_seq`, `axi4lite_bp_seq`, `axi4lite_back2back_seq`, `axi4lite_aw_before_w_seq`, `axi4lite_w_before_aw_seq`, `axi4lite_directed_seq` (randsequence) |
| `tb/sequences/axi4lite_seq_lib_pkg.sv` | Add `axi4lite_seq_library`, register member seqs with `uvm_add_to_seq_lib` |
| `tb/tests/axi4lite_test_pkg.sv` | Add `axi4lite_coverage_test`, `axi4lite_backpressure_test`, `axi4lite_reset_test`, `axi4lite_proto_err_test`, `axi4lite_lib_test`, `axi4lite_perf_test` |
| `tb/ral/axi4lite_ral_pkg.sv` | Add `axi4lite_w1c_rc_field`, add HDL paths, enable `UVM_CVR_ALL`, per-reg covergroups |
| `tb/interfaces/rst_if.sv` | Reset interface with `assert_reset` task |
| `tb/env/axi4lite_multi_env_pkg.sv` | `axi4lite_multi_env`, `axi4lite_multi_vseqr`, `axi4lite_interleave_vseq` |
| `rtl/axi4lite_slave_sva.sv` | Add liveness props, state-machine props, perf bounds |
| `rtl/axi4lite_formal_props.sv` | Formal-ready property module (no simulation dependencies) |
| `tb/agents/axi4lite_agent_pkg.sv` | Add timing fields to seq_item, back-pressure cfg, `handle_b_channel()` |
| `tb/cfg/axi4lite_cfg_pkg.sv` | Add `bp_mode_e` enum, `bready_mode`, `rready_mode`, `write_sla_ps`, `read_sla_ps` |
| `sim/Makefile` | Add `formal_check` target (JasperGold / VC Formal), `perf_test` target |
| `sim/xrun.f` | Add new pkg files |

---

## 6. SV / UVM Feature Coverage After All Enhancements

### SystemVerilog

| Feature | Item |
|---|---|
| Interfaces / clocking blocks | existing |
| Virtual interfaces | existing |
| SVA concurrent properties | existing + §2.7 |
| SVA sequences with `[*]`, `[->]`, `[=]` | §2.7.2 |
| SVA liveness (`\|-> ##[m:n]`) | §2.7.1 |
| `bind` | existing |
| DPI-C | existing |
| Packed struct / union | existing + §2.4 |
| FSM enums | existing |
| Dynamic arrays, queues | existing |
| Associative arrays | existing |
| `solve...before` | existing |
| `rand_mode()` | existing |
| `constraint_mode()` | §2.5.2 |
| `randcase` | existing |
| `randsequence` | §2.3.2 |
| `fork-join{_any,_none}` | existing |
| `disable fork` | existing |
| Semaphore | existing |
| Mailbox (typed) | §2.8 (reset flow) |
| `uvm_event` + `uvm_event_pool` | existing + §2.9 |
| `$realtime` / `$time` | §2.4 |
| `$get_coverage()` | §2.2.2 |
| `$cast` | existing |
| `$value$plusargs` | existing |
| Interface task | §2.8 (`rst_if.assert_reset`) |

### UVM

| Feature | Item |
|---|---|
| Factory | existing |
| `config_db` + config object | existing |
| Phases (all 12) | existing + §2.2.2 |
| `uvm_sequence` / `uvm_sequencer` | existing |
| `uvm_sequence_library` | §2.3.1 |
| `uvm_driver` (req+rsp) | existing |
| `uvm_monitor` | existing |
| `uvm_agent` | existing |
| `uvm_env` (nested) | §2.1 |
| Analysis port fan-out | existing + §2.1 |
| `uvm_tlm_analysis_fifo` | existing |
| `uvm_tlm_fifo` (req/rsp) | §2.1 |
| `uvm_analysis_imp_decl` | §2.1 |
| `uvm_in_order_comparator` | §2.1 |
| `uvm_algorithmic_comparator` | §2.1 (alternative) |
| `uvm_comparer` (custom) | §2.1 |
| Callbacks | existing |
| Virtual sequencer / p_sequencer | existing |
| `uvm_barrier` | existing + §2.10 |
| `uvm_report_catcher` | existing |
| RAL: reg / field / block / map | existing |
| RAL: adapter / predictor | existing |
| RAL: backdoor (`poke`/`peek`) | §2.6.1 |
| RAL: `add_hdl_path_slice` | §2.6.1 |
| RAL: custom field access type | §2.6.2 |
| RAL: built-in sequences | existing |
| RAL: `UVM_CVR_ALL` | §2.6.3 |
| `uvm_transaction` recording | §2.9 |
| `begin_tr` / `end_tr` | §2.9 |
| `lock` / `grab` | existing |
| CDV (`$get_coverage` loop) | §2.2.2 |
| Performance SLA monitoring | §2.4 |
| Multiple active agents | §2.10 |
| Passive agent | §2.10 |

---

## 7. Open Questions / Decisions Needed

1. **Checker/predictor split (§2.1):** Move existing scoreboard to new
   `axi4lite_sb_pkg.sv` or keep it inline in `axi4lite_env_pkg.sv`?
   Separate file is cleaner but adds a compilation unit.

2. **`randsequence` placement (§2.3.2):** Inside `axi4lite_rand_seq` (replacing
   the current `randcase`) or as a separate `axi4lite_directed_seq`?
   Separate sequence keeps the random one intact for comparison.

3. **Multi-master scope (§2.10):** Requires RTL changes (AXI4-Lite arbiter DUT)
   or stays purely stimulus-side (two agents feeding same interface, round-robin)?
   Stimulus-side is faster to implement and sufficient to demonstrate the
   multi-agent pattern.

4. **Formal property module (§2.7.4):** Standalone `rtl/axi4lite_formal_props.sv`
   is clean but means maintaining two copies of each property (one in the SVA
   bind module, one in the formal module). A `\`include`-based sharing approach
   avoids duplication.

5. **`uvm_transaction` recording (§2.9):** Xcelium supports it via `$shm_open`;
   Questa requires a different API. Worth writing a `\`ifdef XCELIUM` wrapper or
   accept it as Xcelium-only given the interview target.

## Task — OSS Verilator UVM port (license-free CI) — BLOCKED, needs refactor

**Added 2026-08-28.** Goal: run this UVM env under open-source Verilator 5.050
(+ bundled Accellera UVM) in CI, as done for the sibling bridge repos, so the
bench runs without an Xcelium/VCS/Questa license. Pattern: add `sim/vlt/`
(Makefile + empty `uvm_macros.svh` include-shim) + a GitHub Actions workflow that
builds Verilator from source, installs **z3** (Verilator's SMT solver for
`randomize()` — without it constrained randomize returns 0) and `ccache`, then
`--lint-only` + a `--binary` smoke run.

**Blocked on Verilator-incompatible source (Xcelium tolerates, Verilator rejects).**
A discovery lint of the axi4lite top surfaced:
- **Reserved keywords used as identifiers:** a class/member named `checker`
  (`tb/env/axi4lite_sb_pkg.sv`) and a `strong` identifier
  (`tb/env/axi4lite_env_pkg.sv`) — `checker`/`strong` are reserved SV words.
  Rename (e.g. `checker`→`chk`) across the shared env (also compiles under the
  commercial sims).
- **`import "DPI-C"` inside a class** (`axi4lite_sb_pkg` DPI golden model) —
  Verilator wants DPI imports at package/$unit scope; hoist them out of the class.
- **`$get_coverage`** (`tb/tests/axi4lite_test_pkg.sv:376`) — unsupported by
  Verilator; guard with `` `ifndef VERILATOR `` (coverage stays commercial-sim only).

**Exit:** `make -C sim/vlt lint` clean, then a `--binary` smoke reaching a clean
`$finish` with `UVM_ERROR==0 && UVM_FATAL==0` in CI. Repo is on GitHub
(`markrthomas/si5_prep`, private) so Actions can run once the above is fixed.
