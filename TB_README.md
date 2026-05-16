# TB Architecture Guide — AXI4-Lite Slave UVM Testbench

Detailed reference for every component in the current UVM TB.
Covers class hierarchy, internal mechanics, data flow, design decisions,
and the specific SV/UVM features each piece demonstrates.

---

## Table of Contents

1. [Package Layer Map](#1-package-layer-map)
2. [Component Hierarchy](#2-component-hierarchy)
3. [Data Flow](#3-data-flow)
4. [Interface — `axi4lite_if`](#4-interface--axi4lite_if)
5. [Configuration — `axi4lite_cfg_pkg`](#5-configuration--axi4lite_cfg_pkg)
6. [Agent Package — `axi4lite_agent_pkg`](#6-agent-package--axi4lite_agent_pkg)
   - 6.1 [Sequence Item](#61-sequence-item--axi4lite_seq_item)
   - 6.2 [Error-Injection Item](#62-error-injection-item--axi4lite_err_seq_item)
   - 6.3 [Callback Base — `axi4lite_drv_cbs`](#63-callback-base--axi4lite_drv_cbs)
   - 6.4 [Driver](#64-driver--axi4lite_driver)
   - 6.5 [Monitor](#65-monitor--axi4lite_monitor)
   - 6.6 [Agent](#66-agent--axi4lite_agent)
7. [RAL Package — `axi4lite_ral_pkg`](#7-ral-package--axi4lite_ral_pkg)
   - 7.1 [Register Classes](#71-register-classes)
   - 7.2 [Register Block](#72-register-block--axi4lite_reg_block)
   - 7.3 [Bus Adapter](#73-bus-adapter--axi4lite_reg_adapter)
8. [Scoreboard Package — `axi4lite_sb_pkg`](#8-scoreboard-package--axi4lite_sb_pkg)
   - 8.1 [Predictor](#81-predictor--axi4lite_predictor)
   - 8.2 [Custom Comparer](#82-custom-comparer--axi4lite_seq_item_cmp)
   - 8.3 [Checker](#83-checker--axi4lite_checker)
   - 8.4 [Scoreboard Sub-Env](#84-scoreboard-sub-env--axi4lite_sb_env)
9. [Environment Package — `axi4lite_env_pkg`](#9-environment-package--axi4lite_env_pkg)
   - 9.1 [Error-Injection Callback](#91-error-injection-callback--axi4lite_err_inject_cbs)
   - 9.2 [Report Catcher](#92-report-catcher--axi4lite_report_catcher)
   - 9.3 [Virtual Sequencer](#93-virtual-sequencer--axi4lite_vsequencer)
   - 9.4 [Coverage Collector](#94-coverage-collector--axi4lite_coverage)
   - 9.5 [Performance Monitor](#95-performance-monitor--axi4lite_perf_monitor)
   - 9.6 [Environment](#96-environment--axi4lite_env)
   - 9.7 [Protocol Error Injection Callback](#97-protocol-error-injection-callback--axi4lite_proto_err_cbs)
10. [Corner-Case Sequences — `axi4lite_corner_seqs_pkg`](#10-corner-case-sequences--axi4lite_corner_seqs_pkg)
    - 10.1 [OOB Address Sequence](#101-oob-address-sequence--axi4lite_oob_addr_seq)
    - 10.2 [AW-Before-W Sequence](#102-aw-before-w-sequence--axi4lite_aw_before_w_seq)
    - 10.3 [W-Before-AW Sequence](#103-w-before-aw-sequence--axi4lite_w_before_aw_seq)
    - 10.4 [All-Zeros Sequence](#104-all-zeros-sequence--axi4lite_all_zeros_seq)
    - 10.5 [All-Ones Sequence](#105-all-ones-sequence--axi4lite_all_ones_seq)
11. [Sequence Library — `axi4lite_seq_lib_pkg`](#11-sequence-library--axi4lite_seq_lib_pkg)
    - 11.1 [Sequence Library Class](#111-sequence-library--axi4lite_seq_library)
    - 11.2 [Base Sequence](#112-base-sequence--axi4lite_base_seq)
    - 11.3 [Write Sequence](#113-write-sequence--axi4lite_write_seq)
    - 11.4 [Read Sequence](#114-read-sequence--axi4lite_read_seq)
    - 11.5 [Write-then-Readback Sequence](#115-write-then-readback--axi4lite_wr_rd_seq)
    - 11.6 [Random Sequence](#116-random-sequence--axi4lite_rand_seq)
    - 11.7 [Byte-Lane Stress Sequence](#117-byte-lane-stress--axi4lite_strb_seq)
    - 11.8 [Directed Sequence (randsequence)](#118-directed-sequence--axi4lite_directed_seq)
    - 11.9 [Priority Sequence](#119-priority-sequence--axi4lite_priority_seq)
    - 11.10 [Backdoor Access Sequence](#1110-backdoor-access-sequence--axi4lite_backdoor_seq)
    - 11.11 [RAL Sequence (custom)](#1111-ral-sequence-custom--axi4lite_ral_seq)
    - 11.12 [Virtual Sequence Base](#1112-virtual-sequence-base--axi4lite_vseq_base)
    - 11.13 [Stress Virtual Sequence](#1113-stress-virtual-sequence--axi4lite_stress_vseq)
    - 11.14 [Back-Pressure Virtual Sequence](#1114-back-pressure-virtual-sequence--axi4lite_bp_seq)
    - 11.15 [Reset Virtual Sequence](#1115-reset-virtual-sequence--axi4lite_reset_vseq)
12. [Test Package — `axi4lite_test_pkg`](#12-test-package--axi4lite_test_pkg)
13. [TB Top — `tb_top`](#13-tb-top--tb_top)
14. [DPI-C Golden Model — `axi4lite_dpi.c`](#14-dpi-c-golden-model--axi4lite_dpic)
15. [SVA Protocol Checker — `axi4lite_slave_sva`](#15-sva-protocol-checker--axi4lite_slave_sva)
16. [Multi-Initiator — Arbiter + Multi-Env (§2.10)](#16-multi-initiator--arbiter--multi-env-210)
    - 16.1 [Round-Robin Arbiter — `axi4lite_arbiter`](#161-round-robin-arbiter--axi4lite_arbiter)
    - 16.2 [Multi-Agent Env Package — `axi4lite_multi_env_pkg`](#162-multi-agent-env-package--axi4lite_multi_env_pkg)
    - 16.3 [Multi-Initiator TB Top — `tb_top_multi`](#163-multi-initiator-tb-top--tb_top_multi)
17. [Key Wiring Walkthrough](#17-key-wiring-walkthrough)
18. [Plusarg Reference](#18-plusarg-reference)
19. [SV / UVM Feature Index](#19-sv--uvm-feature-index)

---

## 1. Package Layer Map

Compilation must follow this dependency order (bottom = fewest imports):

```
axi4lite_test_pkg
    ├── axi4lite_multi_env_pkg  ← NEW (§2.10)
    │       └── axi4lite_seq_lib_pkg   (same tree below)
    └── axi4lite_seq_lib_pkg
            ├── axi4lite_corner_seqs_pkg ← (§2.3.3)
            │       └── axi4lite_agent_pkg
            │               └── axi4lite_cfg_pkg
            └── axi4lite_env_pkg
                    ├── axi4lite_sb_pkg          ← (§2.1)
                    │       └── axi4lite_agent_pkg  (same)
                    ├── axi4lite_ral_pkg
                    │       └── axi4lite_agent_pkg  (same)
                    └── axi4lite_agent_pkg  (same)
```

`tb_top` and `tb_top_multi` import every package and are compiled last.
`axi4lite_if` and `rst_if` are bare interfaces (no package), compiled before
anything that references `virtual axi4lite_if.*` or `virtual rst_if.*`.
`axi4lite_multi_env_pkg` must explicitly import `axi4lite_seq_lib_pkg` (and its
transitive deps) because SV package imports are not transitive.

---

## 2. Component Hierarchy

```
uvm_test_top  (axi4lite_*_test)
└── env  (axi4lite_env)
    ├── agent  (axi4lite_agent)
    │   ├── drv  (axi4lite_driver)           [active only]
    │   ├── sqr  (uvm_sequencer)             [active only]
    │   └── mon  (axi4lite_monitor)
    ├── sb_env  (axi4lite_sb_env)            ← nested env (§2.1)
    │   ├── predictor  (axi4lite_predictor)  ← SV shadow → expected items
    │   └── checker    (axi4lite_checker)    ← dual imp; DPI cross-check
    ├── cov      (axi4lite_coverage)
    ├── perf_mon (axi4lite_perf_monitor)     ← latency tracking + SLA (§2.4)
    ├── vseqr    (axi4lite_vsequencer)
    ├── predictor  (uvm_reg_predictor)       ← RAL mirror updater
    └── regblock  (axi4lite_reg_block)       [uvm_object, not a component]
```

`regblock` is a `uvm_object`, not a `uvm_component`, so it has no phase
participation and does not appear in `print_topology()` output. The adapter
(`axi4lite_reg_adapter`) is also a `uvm_object` and is created locally inside
`axi4lite_env.build_phase()`.

---

## 3. Data Flow

### Stimulus path (driver → DUT)

```
test
 └─ seq.start(env.agent.sqr)
         │
         ▼  seq_item_port
      axi4lite_driver
         │  vif.driver_cb (clocking block)
         ▼
      axi4lite_if ──► axi4lite_slave (DUT)
```

### Observation path (DUT → checker/predictor + coverage + RAL predictor)

```
axi4lite_slave (DUT)
         │  vif.monitor_cb (clocking block)
         ▼
      axi4lite_monitor
         │  analysis_port  (fan-out to four destinations)
         │
         ├──► sb_env.predictor.analysis_export   (uvm_subscriber)
         │         SV shadow model computes expected item
         │         predictor.ap ──► checker.expected_imp
         │
         ├──► sb_env.checker.actual_imp           (uvm_analysis_imp_decl(_actual))
         │         actual DUT output queued for pairing
         │         run_phase pairs actual+expected; compares; DPI cross-checks
         │
         ├──► cov.analysis_export                 (uvm_subscriber)
         │         functional coverage sampling (timing coverpoints included)
         │
         ├──► perf_mon.analysis_export            (uvm_subscriber — §2.4)
         │         latency tracking; SLA uvm_warning on violation
         │
         └──► predictor.bus_in                    (uvm_reg_predictor)
                   keeps RAL mirror values in sync
```

### Response path (driver → sequence)

After completing a bus transaction, the driver calls `seq_item_port.item_done(rsp)`
with the response item filled in. The sequence can then call `get_response(rsp)` to
retrieve the bus response (`resp`, `data` for reads) without polling the
scoreboard or monitor.

### RAL path (test → regblock → adapter → sqr → driver → DUT)

```
test
 └─ regblock.reg0.write(status, data, .parent(this))
         │  (RAL frontdoor access)
         ▼
      axi4lite_reg_adapter.reg2bus()   ← converts uvm_reg_bus_op → axi4lite_seq_item
         │
         ▼  queued to agent.sqr
      axi4lite_driver                  ← drives the item on the bus
         │  bus response
         ▼
      axi4lite_reg_adapter.bus2reg()   ← converts response back into uvm_reg_bus_op
         │
         ▼
      RAL mirror updated               ← regblock.reg0.get_mirrored_value() valid
```

Simultaneously, the monitor observes the same transaction and writes it to
`uvm_reg_predictor.bus_in`, which calls the adapter's `bus2reg()` again and
updates the RAL mirror independently. This means the mirror remains accurate
even for transactions initiated outside the RAL (e.g., direct sequence accesses).

---

## 4. Interface — `axi4lite_if`

**File:** `tb/interfaces/axi4lite_if.sv`  
**Parameters:** `ADDR_W=32`, `DATA_W=32`

Declares all five AXI4-Lite channels as flat `logic` signals plus two clocking
blocks and two modports.

### Clocking blocks

| Block | Direction | Skew | Used by |
|---|---|---|---|
| `driver_cb` | Outputs before posedge, inputs after | `output #1`, `input #1step` | `axi4lite_driver` via `driver_mp` |
| `monitor_cb` | All inputs | `input #1step` | `axi4lite_monitor` via `monitor_mp` |

The `#1step` input skew samples signals just before the clock edge (after all
RTL NBA updates settle), which avoids race conditions between driver output and
monitor input in zero-time.

### Modports

- `driver_mp` — clocking block + `input aclk, aresetn`; passed to driver as
  `virtual axi4lite_if.driver_mp`
- `monitor_mp` — clocking block + `input aclk, aresetn`; passed to monitor as
  `virtual axi4lite_if.monitor_mp`

**Why modports?** They enforce directional discipline at the type level. A
driver holding `driver_mp` cannot accidentally read `rdata` outside its
clocking block, and the compiler enforces this.

### Reset interface — `rst_if`

**File:** `tb/interfaces/rst_if.sv`

A separate interface dedicated to reset control, demonstrating that reset is
its own verification concern independent of the AXI data interface.

```systemverilog
interface rst_if(input logic clk);
    logic aresetn;
    task assert_reset(int unsigned cycles = 5);  // synchronous reset for N cycles
    task glitch_reset();                         // single-cycle reset pulse
    modport ctrl_mp(output aresetn, import assert_reset, import glitch_reset);
endinterface
```

`aresetn` is driven by `rst_if_inst` in `tb_top` and connected to the DUT via
`assign aresetn = rst_if_inst.aresetn`. The `ctrl_mp` modport is published via
`config_db` and picked up in `axi4lite_env.connect_phase` where it is wired to
`vseqr.rst_vif`.

The virtual sequencer now holds two handles: `axi_sqr` (the AXI agent
sequencer) and `rst_vif` (the reset interface modport). Reset virtual sequences
access both via `p_sequencer`.

---

## 5. Configuration — `axi4lite_cfg_pkg`

**File:** `tb/cfg/axi4lite_cfg_pkg.sv`  
**Class:** `axi4lite_agent_cfg extends uvm_object`

A single config object replaces multiple individual `config_db` scalar entries.
The entire object is placed in `config_db` once by the test and retrieved once
by the agent, which then re-broadcasts it to its children.

### Fields

| Field | Type | Default | Purpose |
|---|---|---|---|
| `drv_vif` | `virtual axi4lite_if.driver_mp` | null | Driver virtual interface — set by `tb_top` |
| `mon_vif` | `virtual axi4lite_if.monitor_mp` | null | Monitor virtual interface — set by `tb_top` |
| `is_active` | `uvm_active_passive_enum` | `UVM_ACTIVE` | Controls whether driver/sequencer are created |
| `has_coverage` | `bit` | 1 | Coverage enable flag (not yet wired to conditional instantiation) |
| `has_callbacks` | `bit` | 1 | Callback enable flag (informational) |
| `resp_timeout_cycles` | `int unsigned` | 100 | SVA assertion timeout (not currently plumbed to SVA) |
| `drv_idle_cycles` | `int unsigned` | 2 | Idle cycles injected by driver between transactions (not yet used) |
| `bready_mode` | `bp_mode_e` | `BP_ALWAYS_READY` | Back-pressure policy for B channel: `BP_ALWAYS_READY` / `BP_RANDOM` / `BP_NEVER_READY` |
| `rready_mode` | `bp_mode_e` | `BP_ALWAYS_READY` | Back-pressure policy for R channel |
| `bp_deassert_cycles` | `int unsigned` | 3 | Extra stall cycles after `bvalid`/`rvalid` asserts in `BP_NEVER_READY` mode |

The `bp_mode_e` enum is defined at package scope in `axi4lite_cfg_pkg`:
```systemverilog
typedef enum bit [1:0] {
    BP_ALWAYS_READY = 2'b00,  // ready permanently asserted (original behavior)
    BP_RANDOM       = 2'b01,  // random per-cycle bready/rready toggle
    BP_NEVER_READY  = 2'b10   // hold deasserted until bvalid/rvalid, then delay
} bp_mode_e;
```

All fields except the vif handles are registered with `uvm_field_*` macros, so
they participate in `print()`, `copy()`, and `compare()` automatically.

### `check_cfg(string context_str)`

Called by both driver and monitor during `build_phase`. Checks that vif
handles are non-null. Issues `uvm_fatal` with the calling component's path in
the message, which makes the error immediately actionable.

### Config propagation pattern

```
tb_top
  uvm_config_db::set(null, "uvm_test_top", "drv_vif", axi_if.driver_mp)
  uvm_config_db::set(null, "uvm_test_top", "mon_vif", axi_if.monitor_mp)
  → run_test()

axi4lite_base_test.build_phase()
  cfg = axi4lite_agent_cfg::type_id::create("cfg")
  uvm_config_db::get(this, "", "drv_vif", cfg.drv_vif)   // pulls from tb_top
  uvm_config_db::get(this, "", "mon_vif", cfg.mon_vif)
  uvm_config_db::set(this, "env.agent", "cfg", cfg)       // pushes whole obj

axi4lite_agent.build_phase()
  uvm_config_db::get(this, "", "cfg", cfg)                // pulls object
  uvm_config_db::set(this, "*", "cfg", cfg)               // pushes to drv + mon
```

---

## 6. Agent Package — `axi4lite_agent_pkg`

**File:** `tb/agents/axi4lite_agent_pkg.sv`  
**Imports:** `uvm_pkg`, `axi4lite_cfg_pkg`

### Packed struct

```systemverilog
typedef struct packed {
    logic [1:0] bresp;
    logic [1:0] rresp;
} axi4lite_resp_t;
```

Declared at package scope. Not used inside the agent directly but exported for
use by other packages (e.g., callbacks, scoreboard). Demonstrates packed struct
typedef at package scope.

---

### 6.1 Sequence Item — `axi4lite_seq_item`

`extends uvm_sequence_item`

#### Randomizable fields

| Field | Type | Rand | Purpose |
|---|---|---|---|
| `access` | `uvm_access_e` | `rand` | `UVM_READ` or `UVM_WRITE` |
| `addr` | `logic [31:0]` | `rand` | Register offset |
| `data` | `logic [31:0]` | `rand` | Write data (read data filled in by driver) |
| `strb` | `logic [3:0]` | `rand` | Byte enables (ignored for reads) |
| `resp` | `logic [1:0]` | — | Response: `2'b00` = OKAY, `2'b10` = SLVERR; filled by driver |
| `inject_delay` | `int unsigned` | `rand` | Clock cycles of idle before the transaction starts |
| `start_time_ps` | `longint unsigned` | — | Monitor-stamped transaction start time (ps); AW/AR handshake moment |
| `end_time_ps` | `longint unsigned` | — | Monitor-stamped transaction end time (ps); B/R handshake moment |
| `aw_to_w_cycles` | `int unsigned` | — | Cycles between AW and W handshakes (writes only); computed by monitor |

#### Constraints

| Name | Rule | Purpose |
|---|---|---|
| `c_addr_aligned` | `addr[1:0] == 2'b00` | AXI4 requires word-aligned addresses |
| `c_addr_range` | `addr inside {0, 4, 8, 12}` | Limits to the four valid register offsets |
| `c_strb_write` | Write → `strb != 4'h0` | Prevents zero-strobe writes (no-ops) |
| `c_strb_read` | Read → `strb == 4'hF` | Reads are always full-word |
| `c_delay` | `inject_delay inside [0:4]` | Caps random idle cycles |
| `c_solve_order` | `solve access before addr, strb` | Forces access type to be chosen first so addr/strb constraints can depend on it correctly |

#### Overridden methods

- **`do_copy(rhs)`** — Deep copy implementation: explicitly copies each field
  after calling `super.do_copy()`. Uses `$cast` to downcast `uvm_object rhs`
  to `axi4lite_seq_item`, issuing `uvm_fatal` on type mismatch.
- **`do_compare(rhs, comparer)`** — Field-by-field comparison: compares
  `access`, `addr`, `data`, `strb` (deliberately excludes `resp` and
  `inject_delay` since those are not part of stimulus identity).
- **`convert2string()`** — Returns a formatted single-line string for
  `uvm_info` messages: `"WRITE addr=0x00000000 data=0xA5A5A5A5 strb=0xF resp=0x0"`.

The `uvm_field_*` macros in `uvm_object_utils_begin/end` provide automatic
`print()`, `pack()`, `unpack()`, and `record()` for all registered fields.

---

### 6.2 Error-Injection Item — `axi4lite_err_seq_item`

`extends axi4lite_seq_item`

A factory-override subclass. Adds a single constraint `c_addr_oob` that forces
`addr[31:4] != 0` (out-of-range), which the DUT returns as SLVERR. The base
class `c_addr_aligned` still applies, so `addr[1:0]` is always `2'b00`.

Used by `axi4lite_override_test`: the factory is instructed to substitute this
class everywhere `axi4lite_seq_item::type_id::create()` is called, turning the
entire random test into an error-scenario test without changing any sequence code.

---

### 6.3 Callback Base — `axi4lite_drv_cbs`

`extends uvm_callback`

Defines two virtual tasks with empty default implementations:

```systemverilog
virtual task pre_drive(axi4lite_seq_item item);  endtask
virtual task post_drive(axi4lite_seq_item item); endtask
```

Registration on the driver class is done with the macro immediately after
`uvm_component_utils`:
```systemverilog
`uvm_register_cb(axi4lite_driver, axi4lite_drv_cbs)
```

This establishes the (component, callback) type pair in the callback registry.
Concrete callbacks must extend `axi4lite_drv_cbs` and override one or both tasks.
The `item` argument is passed by value; modifications made in `pre_drive` are
visible to the driver because `axi4lite_seq_item` is a class (reference type).

---

### 6.4 Driver — `axi4lite_driver`

`extends uvm_driver #(axi4lite_seq_item, axi4lite_seq_item)`

The second template parameter (`RSP = axi4lite_seq_item`) enables the response
path so `item_done(rsp)` can carry data back to the sequencer.

#### `build_phase`

1. Retrieves `axi4lite_agent_cfg` from `config_db` (fatal if absent).
2. Calls `cfg.check_cfg(get_full_name())` to validate vif handles.
3. Assigns `vif = cfg.drv_vif`.

#### `run_phase`

```
idle_bus()          ← de-asserts all valid signals, asserts bready/rready
wait for aresetn    ← blocks until reset releases

forever:
  get_next_item(req)                            ← blocks until sequence sends item
  uvm_do_callbacks(..., pre_drive(req))         ← calls all registered pre-drive cbs
  rsp = create copy of req                      ← separate object for response
  do_write(req, rsp)  or  do_read(req, rsp)     ← drives bus, fills rsp fields
  uvm_do_callbacks(..., post_drive(rsp))        ← calls all registered post-drive cbs
  item_done(rsp)                                ← returns response to sequencer
```

#### `do_write(req, rsp)`

1. If `req.inject_delay > 0`, idles that many driver clocking-block cycles.
2. Drives `awaddr`, `awprot`, `awvalid`, `wdata`, `wstrb`, `wvalid`
   simultaneously (AXI4-Lite permits simultaneous AW+W).
3. Advances one clocking-block cycle.
4. Polls `awready`; de-asserts `awvalid` on handshake.
5. Polls `wready`; de-asserts `wvalid` on handshake.
6. Calls `handle_b_channel(rsp)` to apply the configured `bready_mode` policy
   and capture `rsp.resp` once the B handshake completes.

#### `do_read(req, rsp)`

1. If `req.inject_delay > 0`, idles that many cycles.
2. Drives `araddr`, `arprot`, `arvalid`.
3. Advances one cycle.
4. Polls `arready`; de-asserts `arvalid`.
5. Calls `handle_r_channel(rsp)` to apply the configured `rready_mode` policy
   and capture `rsp.data` and `rsp.resp` once the R handshake completes.

#### `handle_b_channel(rsp)` / `handle_r_channel(rsp)`

Policy dispatch based on `cfg.bready_mode` / `cfg.rready_mode`:

| Mode | Behavior |
|---|---|
| `BP_ALWAYS_READY` | Asserts `bready`/`rready`=1, waits for `bvalid`/`rvalid`, captures response, advances one cycle |
| `BP_RANDOM` | Toggles `bready`/`rready` randomly each cycle; detects handshake when both are 1; restores to 1 on exit |
| `BP_NEVER_READY` | Deasserts `bready`/`rready`=0 immediately; waits one cycle for deassertion to take effect; waits for `bvalid`/`rvalid`; stalls `bp_deassert_cycles` extra cycles; asserts ready=1; captures response |

The back-pressure policy is read from `cfg` at run-time in each channel task, so
the test can modify `cfg.bready_mode` between transactions (or set it before
`run_phase` in `build_phase`).

#### `idle_bus()`

De-asserts all valid signals, zeroes address/data/strb, asserts `bready` and
`rready`. Called once at startup and implicitly between transactions (the
driver uses clocking-block NBA assignments so the signals go idle after the
last `@(vif.driver_cb)` in `do_write`/`do_read`).

---

### 6.5 Monitor — `axi4lite_monitor`

`extends uvm_monitor`

#### `build_phase`

Creates `ap` (analysis port), retrieves `cfg`, validates, assigns `vif = cfg.mon_vif`.

#### `run_phase`

Spawns two concurrent threads with `fork-join` (both run forever):

```
fork
    monitor_writes()   ← tracks AW → W → B
    monitor_reads()    ← tracks AR → R
join
```

Using `fork-join` (not `fork-join_none`) means `run_phase` itself never
returns, which is correct: `run_phase` must remain alive for the full
simulation run. The `join` is non-returning because both forked tasks run
`forever`.

#### `monitor_writes()`

1. `@(vif.monitor_cb iff (awvalid && awready))` — edge-triggered wait for the
   AW handshake (both sides asserted simultaneously on the monitor sampling edge).
2. Creates a new `axi4lite_seq_item`, sets `access = UVM_WRITE`, captures `awaddr`.
   Stamps `item.start_time_ps = longint'($realtime * 1000.0)` and records
   `aw_time_ns = $realtime` for gap measurement.
3. **§2.9** — `void'(begin_tr(item, "AXI4L_WRITE"))` opens a waveform transaction
   stream named `"AXI4L_WRITE"`. In Xcelium/SimVision this creates an annotated
   transaction bar in the waveform viewer from this point until `end_tr`.
4. `@(vif.monitor_cb iff (wvalid && wready))` — waits for W handshake.
5. Captures `wdata`, `wstrb`. Computes
   `item.aw_to_w_cycles = int'(($realtime - aw_time_ns) / CLK_PERIOD_NS + 0.5)`.
   `CLK_PERIOD_NS` is a `localparam real = 10.0` (one 100 MHz clock period).
6. `@(vif.monitor_cb iff (bvalid && bready))` — waits for B handshake.
7. Captures `bresp`. Stamps `item.end_time_ps = longint'($realtime * 1000.0)`.
8. **§2.9** — `end_tr(item)` closes the waveform transaction bar.
9. `ap.write(item)` fans the completed item to all subscribers.
10. **§2.9** — `uvm_event_pool::get_global("axi4l_write_done").trigger(item)`
    notifies any waiters (tests, sequences) that a write transaction completed.
    The item is attached as trigger data so waiters can inspect it with
    `wait_trigger_data(observed)`.

**Design note:** The monitor collects one complete logical write transaction
(AW + W + B) and emits a single item. This matches what the scoreboard expects:
it sees writes as atomic operations, not three separate channel events.

**Limitation:** If AW and W arrive in different cycles (WS_AW or WS_W paths in
the DUT FSM), the monitor handles them correctly because it waits for each
handshake independently. However, the monitor assumes the DUT processes one write
at a time (no outstanding writes), which is correct for this DUT.

#### `monitor_reads()`

1. Waits for AR handshake; captures `araddr`.
   Stamps `item.start_time_ps = longint'($realtime * 1000.0)`.
2. **§2.9** — `void'(begin_tr(item, "AXI4L_READ"))` opens waveform stream.
3. Waits for R handshake; captures `rdata`, `rresp`.
   Stamps `item.end_time_ps = longint'($realtime * 1000.0)`.
4. **§2.9** — `end_tr(item)` closes the stream.
5. `ap.write(item)`.
6. **§2.9** — `uvm_event_pool::get_global("axi4l_read_done").trigger(item)`.

### §2.9 Transaction recording detail

`begin_tr(item, stream_name)` is defined on `uvm_component`. It:
1. Calls `item.do_begin_tr()` to stamp the start time.
2. Calls `record_event("begin_tr", stream_name)` which — when the simulator has
   a recording database open (e.g., Xcelium `$shm_open`) — writes the event to
   the waveform stream. The result is a named bar in SimVision spanning from the
   `begin_tr` call to the matching `end_tr` call.
3. Returns a handle (ignored with `void'(...)`) for nested/linked recording.

`end_tr(item)` closes the bar and optionally records field values if the
item implements `do_record()`.

**Global event pool usage** (`uvm_event_pool`):

```systemverilog
// Producer (monitor): trigger with attached data
uvm_event_pool::get_global("axi4l_write_done").trigger(item);

// Consumer (test/sequence): wait and retrieve
uvm_event e = uvm_event_pool::get_global("axi4l_write_done");
axi4lite_seq_item observed;
e.wait_trigger_data(observed);
```

`get_global(name)` creates the event on first call and returns the same handle
on all subsequent calls — a global singleton keyed by string. This decouples
producer (monitor) from consumer (test) with no direct handle passing.

---

### 6.6 Agent — `axi4lite_agent`

`extends uvm_agent`

#### `build_phase`

1. Creates `ap` (analysis port, used as a fan-out from monitor's ap).
2. Attempts `config_db::get` for `axi4lite_agent_cfg`. If not found (unusual),
   creates a default config and logs at `UVM_MEDIUM` (not fatal — allows the
   agent to be instantiated in passive mode without explicit config).
3. Re-publishes the config to all children: `config_db::set(this, "*", "cfg", cfg)`.
   The `"*"` wildcard means both `drv` and `mon` will find it when they call `::get`.
4. Always creates `mon`.
5. Only creates `drv` and `sqr` if `cfg.is_active == UVM_ACTIVE`.

#### `connect_phase`

- `mon.ap` → `ap` (agent's own analysis port, re-exported).
- `drv.seq_item_port` → `sqr.seq_item_export` (TLM connection for stimulus).

The agent's `ap` is what the environment connects to the scoreboard, coverage
collector, and RAL predictor. The monitor never connects directly to the
environment — the agent provides the fan-out point.

---

## 7. RAL Package — `axi4lite_ral_pkg`

**File:** `tb/ral/axi4lite_ral_pkg.sv`  
**Imports:** `uvm_pkg`, `axi4lite_agent_pkg`

Implements the UVM Register Abstraction Layer (RAL) for the four DUT registers.

---

### 7.1 Register Classes

All four register classes follow the same pattern: extend `uvm_reg`, override
`build()` to configure a single `uvm_reg_field` named `data_f`.

The `uvm_reg_field.configure()` signature:
```
configure(parent_reg, size, lsb_pos, access_type, volatile, reset,
          has_reset, is_rand, individually_accessible)
```

| Register | Class | Access type | Reset value | `rand` field? |
|---|---|---|---|---|
| REG0 (0x00) | `axi4lite_reg0` | `"RW"` | `32'h0` | Yes |
| REG1 (0x04) | `axi4lite_reg1` | `"RW"` | `32'h0` | Yes |
| REG2 (0x08) | `axi4lite_reg2` | `"RO"` | `32'hDEAD_BEEF` | No |
| REG3 (0x0C) | `axi4lite_reg3` | `"W1C"` | `32'hFFFF_FFFF` | Yes |

Register classes use `UVM_CVR_ALL` in `super.new()` to enable all built-in
coverage types. `axi4lite_reg0` additionally overrides `sample()` with a
per-register covergroup (§2.6.3).

**REG3 custom field type (§2.6.2):** `axi4lite_reg3.build()` creates its field
as `axi4lite_w1c_rc_field` instead of the built-in `uvm_reg_field`. This subclass
overrides `post_read()` to call `predict('0)` after every successful read,
mirroring the DUT's clear-on-read (RC) side effect in the RAL. The scoreboard's
independent shadow model continues to handle RC as before.

### Per-Register Covergroup — `axi4lite_reg0.reg0_cg`

`axi4lite_reg0` demonstrates the per-register coverage pattern (§2.6.3):

```systemverilog
covergroup reg0_cg with function sample(uvm_reg_data_t data, bit is_read);
    option.per_instance = 1;
    cp_access: coverpoint is_read { bins wr = {0}; bins rd = {1}; }
    cp_data: coverpoint data[31:0] {
        bins zero     = {32'h0};
        bins all_ones = {32'hFFFF_FFFF};
        bins others   = default;
    }
endgroup
```

The `sample()` virtual function override is the UVM hook point:
```systemverilog
virtual function void sample(uvm_reg_data_t data, uvm_reg_data_t byte_en,
                              bit is_read, uvm_reg_map map);
    reg0_cg.sample(data, is_read);
endfunction
```

UVM calls `sample()` automatically after each frontdoor access when `UVM_CVR_ALL`
is enabled. The `with function sample(...)` covergroup form allows explicit
argument passing rather than relying on class field sampling.

### HDL Backdoor Paths — `axi4lite_reg_block`

`add_hdl_path_slice()` registered before `lock_model()` (§2.6.1):
```systemverilog
reg0.add_hdl_path_slice("tb_top.dut.reg0", 0, 32);
reg1.add_hdl_path_slice("tb_top.dut.reg1", 0, 32);
reg3.add_hdl_path_slice("tb_top.dut.reg3", 0, 32);
```

The three arguments are: HDL path string, LSB position (0), and width (32).
REG2 has no path because it is a constant (`0xDEAD_BEEF` in RTL combinational
logic, not a register flop). The paths enable `poke()`, `peek()`, and
`.path(UVM_BACKDOOR)` read/write operations in sequences and tests.

---

### 7.2 Register Block — `axi4lite_reg_block`

`extends uvm_reg_block`

#### `build()`

1. Creates each register via factory (`type_id::create`).
2. Calls `reg.configure(this, null, "reg_name")` — `null` parent register file
   means the register is directly under the block.
3. Calls `reg.build()` to construct fields.
4. Creates `axi4lite_map` with:
   - Base address: `32'h0`
   - Byte-address increment: 4 (32-bit bus width → 4 bytes per register)
   - Endianness: `UVM_LITTLE_ENDIAN`
5. Adds all four registers to the map at offsets 0x00–0x0C.
6. Calls `lock_model()` to prevent further structural modifications.

`reg2` (`axi4lite_reg2`) is declared as a plain `axi4lite_reg2` (not `rand`)
because a read-only register cannot be randomized meaningfully.

---

### 7.3 Bus Adapter — `axi4lite_reg_adapter`

`extends uvm_reg_adapter`

Constructor sets:
- `supports_byte_enable = 1` — signals to the RAL that byte enables are
  meaningful; the RAL will pass `rw.byte_en` to `reg2bus()`.
- `provides_responses = 1` — signals that the driver will call `item_done(rsp)`
  with a filled-in response item, enabling the RAL to wait for the response.

#### `reg2bus(rw)`

Converts a `uvm_reg_bus_op` struct (RAL internal representation) to an
`axi4lite_seq_item` (the bus-specific transaction type):

```
rw.kind == UVM_READ  → item.access = UVM_READ,  item.strb = 4'hF
rw.kind == UVM_WRITE → item.access = UVM_WRITE, item.strb = rw.byte_en[3:0]
item.addr = rw.addr
item.data = rw.data
```

The item is created via the factory (`axi4lite_seq_item::type_id::create`), so
a factory type override (e.g., `axi4lite_err_seq_item`) applies to RAL-driven
accesses too.

#### `bus2reg(bus_item, rw)`

Converts the completed bus item back to `uvm_reg_bus_op`. Requires a `$cast`
from `uvm_sequence_item` to `axi4lite_seq_item` — issues `uvm_fatal` on type
mismatch, which would indicate a bug in the adapter's pairing logic.

```
item.resp == 2'b00 → rw.status = UVM_IS_OK
item.resp != 2'b00 → rw.status = UVM_NOT_OK
```

---

## 8. Scoreboard Package — `axi4lite_sb_pkg`

**File:** `tb/env/axi4lite_sb_pkg.sv`  
**Imports:** `uvm_pkg`, `axi4lite_agent_pkg`

Implements the checker/predictor split (§2.1). Contains four classes.
The `uvm_analysis_imp_decl` macros appear at package scope (required):

```systemverilog
`uvm_analysis_imp_decl(_actual)    // generates uvm_analysis_imp_actual class
`uvm_analysis_imp_decl(_expected)  // generates uvm_analysis_imp_expected class
```

These macros cannot be placed inside a class body — they expand to a full class
definition. Each suffix produces a uniquely named class, allowing a component
to hold two separate analysis imports without a naming collision.

---

### 8.1 Predictor — `axi4lite_predictor`

`extends uvm_subscriber #(axi4lite_seq_item)`

Subscribes to the monitor's analysis port (via `uvm_subscriber.analysis_export`).
For every observed transaction it computes the **expected** DUT response using
an independent SV shadow register model, then broadcasts the expected item via
`ap` (an `uvm_analysis_port`) to `checker.expected_imp`.

#### Shadow model

```systemverilog
logic [31:0] shadow[4];   // REG0..REG3 mirrors
```

Initialised by `shadow_reset()` in `build_phase` to reset values.
No DPI calls — the predictor is intentionally isolated from the C golden model
so that the checker's DPI cross-check is a fully independent third opinion.

#### `write(t)`

Called synchronously by the UVM analysis port fan-out from the monitor.

1. Creates a fresh `axi4lite_seq_item` with `new()` (not `type_id::create` —
   avoids contamination from the factory override in `axi4lite_override_test`).
2. Copies `access`, `addr`, `strb` from the observed item.
3. Dispatches to `predict_write()` or `predict_read()`.
4. Calls `ap.write(exp)` to push the expected item to the checker.

#### `predict_write(t, exp)`

- If `t.addr[31:4] != 0`: sets `exp.resp = 2'b10` (SLVERR), returns without
  updating shadow.
- Otherwise: sets `exp.resp = 2'b00` (OKAY) and applies the byte-masked write
  to `shadow[]`, respecting RO (REG2 ignored) and W1C semantics (REG3 bits
  cleared where `data==1`).

#### `predict_read(t, exp)`

- OOB: `exp.resp = 2'b10`, `exp.data = 0`.
- Valid: `exp.resp = 2'b00`, `exp.data = shadow[addr[3:2]]`.
- REG3: additionally clears `shadow[3] = '0` (RC side effect).

---

### 8.2 Custom Comparer — `axi4lite_seq_item_cmp`

`extends uvm_comparer`

A minimal comparer subclass that sets `show_max = 8`, causing the built-in UVM
comparison infrastructure to surface up to 8 field-level differences before
truncating. Instantiated inside `axi4lite_checker.build_phase()` via the factory
and held as `cmp`. Demonstrates the `uvm_comparer` customization point.

---

### 8.3 Checker — `axi4lite_checker`

`extends uvm_scoreboard`

Receives transactions from two sources using the `_decl`-generated imports:

| Import | Type | Source | Purpose |
|---|---|---|---|
| `actual_imp` | `uvm_analysis_imp_actual` | monitor (via `env.connect_phase`) | DUT-observed item |
| `expected_imp` | `uvm_analysis_imp_expected` | predictor's `ap` (via `sb_env.connect_phase`) | shadow-predicted item |

#### Queue pairing

Both `write_actual(t)` and `write_expected(t)` push items to in-order queues
(`actual_q[$]`, `expected_q[$]`). Because both are called synchronously within
the same `agent.ap.write()` fan-out chain (write_actual first, then predictor
fires and cascades write_expected), both queues accumulate items in chronological
order.

```
run_phase — forever:
    wait (actual_q.size() > 0 && expected_q.size() > 0)
    act = actual_q.pop_front()
    exp = expected_q.pop_front()
    check_pair(act, exp)
```

`wait(condition)` re-evaluates the expression each time the queue sizes change,
blocking cheaply between transactions.

#### `check_pair(act, exp)`

1. **Pairing sanity**: verifies `act.access == exp.access && act.addr == exp.addr`.
   A mismatch here indicates a queue ordering bug — not a DUT error.
2. **Response check**: compares `act.resp` vs `exp.resp` on all transactions.
   This is the key check for SLVERR on OOB addresses and OKAY on valid ones.
3. **Read data check**: for `UVM_READ`, compares `act.data` vs `exp.data`
   (predictor's shadow value).
4. **DPI tertiary check**: for reads, calls `dpi_check_read(addr, act.data)`.
   The C golden model tracks state independently and this verifies the shadow
   predictor itself has no bugs. For writes with `resp==OKAY`, calls
   `dpi_reg_write(addr, data, strb)` to keep the C model current.

#### Transaction log

```systemverilog
string txn_log[string];   // key = "wr/rd_<time>"
```

Every passing transaction is logged here. `report_phase` iterates with
`foreach(txn_log[k])` and dumps at `UVM_DEBUG` verbosity, then prints a
`PASS/FAIL` summary.

---

### 8.4 Scoreboard Sub-Env — `axi4lite_sb_env`

`extends uvm_env`

A nested `uvm_env` that owns `predictor` and `checker` and manages the
internal `predictor.ap → checker.expected_imp` connection.

```
build_phase:
    predictor = axi4lite_predictor::type_id::create("predictor", this)
    checker   = axi4lite_checker::type_id::create("checker",     this)

connect_phase:
    predictor.ap.connect(checker.expected_imp)
```

The outer `axi4lite_env` connects the monitor's analysis port to both
sub-components directly:
```
agent.ap.connect(sb_env.predictor.analysis_export)
agent.ap.connect(sb_env.checker.actual_imp)
```

This demonstrates nested `uvm_env` composition — a common industry pattern for
building reusable scoreboard blocks that can be swapped independently.

---

## 9. Environment Package — `axi4lite_env_pkg`

**File:** `tb/env/axi4lite_env_pkg.sv`  
**Imports:** `uvm_pkg`, `axi4lite_cfg_pkg`, `axi4lite_agent_pkg`, `axi4lite_ral_pkg`,
`axi4lite_sb_pkg`

---

### 9.1 Error-Injection Callback — `axi4lite_err_inject_cbs`

`extends axi4lite_drv_cbs`

A concrete callback used by `axi4lite_callback_test` to inject random inter-channel
idle cycles into driver transactions.

#### Fields

| Field | Purpose |
|---|---|
| `inject_pct` (20) | Probability (0–99) that any given transaction receives a delay injection |
| `throttle` | `semaphore(1)` — ensures only one callback fires at a time if multiple callbacks are registered |

#### `pre_drive(item)`

1. Calls `$urandom_range(99)` and compares against `inject_pct`.
2. If hit: acquires `throttle`, calls `item.inject_delay.rand_mode(0)` to
   **disable** the `inject_delay` constraint so the forced value is not
   overridden if the item is later re-randomized. Assigns a random delay in
   `[1, 8]` cycles, then releases `throttle`.

The `rand_mode(0)` call demonstrates an important SV pattern: temporarily
removing a constraint from an object you don't own, so your forced value survives.
Without it, if the sequencer called `randomize()` on the item again, the
constraint would restore `inject_delay` to `[0:4]`.

---

### 9.2 Report Catcher — `axi4lite_report_catcher`

`extends uvm_report_catcher`

Installed globally by `axi4lite_base_test` via `uvm_report_cb::add(null, catcher)`.
The `null` context means it catches messages from **all** components.

#### `catch()` logic

1. On `UVM_ERROR`:
   - Increments `error_count`.
   - If the message text is identical to `last_message` (duplicate), downgrades
     severity to `UVM_INFO` with `UVM_HIGH` verbosity — the message is still
     logged but no longer counted as an error by the default report server.
   - Updates `last_message`.
   - If `error_count > max_errors`: issues `uvm_fatal` to abort simulation.
2. Returns `THROW` in all cases — the message continues through the normal
   report server pipeline.

This gives tests control over how many errors are tolerable and prevents log
files from being overwhelmed by repeated identical failures (common when a
register is mis-wired and every read fails).

---

### 9.3 Virtual Sequencer — `axi4lite_vsequencer`

`extends uvm_sequencer`

Has a single handle: `uvm_sequencer #(axi4lite_seq_item) axi_sqr`. This is
**not** an agent-level sequencer — it is a plain UVM component with a pointer
to the real sequencer. It is set in `axi4lite_env.connect_phase()`:
```
vseqr.axi_sqr = agent.sqr;
```

Virtual sequences use the `p_sequencer` mechanism (declared with
`\`uvm_declare_p_sequencer(axi4lite_vsequencer)`) to reach `axi_sqr`:
```
p_sequencer.axi_sqr  ← the real sequencer
```

The virtual sequencer has no `seq_item_port` itself; it is only a coordination
hub. Subsequences call `seq.start(p_sequencer.axi_sqr, this)`.

---

### 9.4 Coverage Collector — `axi4lite_coverage`

`extends uvm_subscriber #(axi4lite_seq_item)`

`uvm_subscriber` is a convenience class that pre-wires `analysis_export` and
defines a pure virtual `write()` method. The class itself has an analysis
export that the env connects to.

#### Covergroup `axi4lite_cg`

Declared with the `with function sample(...)` form, which allows the covergroup
to be sampled explicitly with specific values rather than automatically
sampling class fields. This is the preferred style when the values to cover
come from a method argument rather than class state.

```
option.per_instance = 1    ← separate coverage db entry per class instance
option.goal         = 90   ← 90% coverage goal
```

Sample signature (§2.4 extended):
```systemverilog
with function sample(
    uvm_access_e     access,
    logic [1:0]      addr_idx,
    logic [3:0]      strb,
    logic [1:0]      resp,
    int unsigned     delay,
    int unsigned     aw_to_w,       // cycles between AW and W handshakes
    longint unsigned latency_ps     // end-to-end transaction latency
)
```

**Coverpoints:**

| Name | Covers |
|---|---|
| `cp_access` | Write vs. read (2 bins) |
| `cp_addr` | All 4 register offsets as individual named bins |
| `cp_strb` | Full-word (0xF), each individual byte lane (0x1/2/4/8), and all other multi-byte combos (1 `mixed` bin) |
| `cp_resp` | OKAY (`2'b00`) vs. SLVERR (`2'b10`) |
| `cp_delay` | Zero delay, low (1–2), high (3+) |
| `cp_aw_w_gap` | AW-to-W gap: same cycle (0), 1 cycle, 2–4 cycles, 5+ cycles — exercises both WS_AW and WS_W FSM paths |
| `cp_latency` | End-to-end latency: fast (≤50 ns), medium (51–200 ns), slow (>200 ns) |

**Crosses:**

| Name | What it crosses | Notes |
|---|---|---|
| `cx_access_addr` | `cp_access × cp_addr` | 8 bins: every register seen by both read and write |
| `cx_wr_strb` | `cp_access × cp_strb` | `ignore_bins rd_strb = binsof(cp_access.rd)` — suppresses all read bins from the strb cross since byte enables are irrelevant for reads |
| `cx_resp_addr` | `cp_resp × cp_addr` | Ensures SLVERR is not only tested at one address; verifies OOB response coverage |

`get_inst_coverage()` is called in `extract_phase` to report the final
functional coverage percentage. `extract_phase` is the correct phase for
collecting final metrics — it runs after all `run_phase` activity has finished.

---

### 9.5 Performance Monitor — `axi4lite_perf_monitor`

`extends uvm_subscriber #(axi4lite_seq_item)`

Subscribes to the monitor's analysis port. For every completed transaction it
updates running latency statistics and fires a `uvm_warning` when the DUT
response exceeds a configurable SLA threshold. Reports aggregate results in
`report_phase`.

#### Fields

| Field | Default | Purpose |
|---|---|---|
| `write_sla_ps` | 200,000 ps (200 ns) | Write transaction SLA; override via `config_db` |
| `read_sla_ps` | 100,000 ps (100 ns) | Read transaction SLA; override via `config_db` |
| `total_write_lat_ps` | 0 | Accumulated write latency for average computation |
| `total_read_lat_ps` | 0 | Accumulated read latency for average computation |
| `max_write_lat_ps` | 0 | Peak observed write latency |
| `max_read_lat_ps` | 0 | Peak observed read latency |
| `write_count` / `read_count` | 0 | Transaction counts per direction |

#### `build_phase`

Reads `write_sla_ps` and `read_sla_ps` from `config_db` using `void'(get(...))`.
The `void'()` cast silently ignores a config miss (the defaults remain intact).

#### `write(t)`

Skips items where `t.end_time_ps == 0 || t.start_time_ps == 0` (timing was not
captured, e.g., items from before timing support was added). Otherwise:

```
lat = t.end_time_ps - t.start_time_ps
if UVM_WRITE: accumulate total, update max, uvm_warning if lat > write_sla_ps
if UVM_READ:  accumulate total, update max, uvm_warning if lat > read_sla_ps
```

#### `report_phase`

Prints one line per direction (if count > 0):
```
[PERF] Write: count=N  avg=X ps  max=Y ps  SLA=200000 ps
[PERF] Read:  count=N  avg=X ps  max=Y ps  SLA=100000 ps
```

Average is computed as integer division `total / count` — sufficient precision
for this diagnostic purpose.

**SLA configurability:** Override thresholds from the test:
```systemverilog
uvm_config_db #(int unsigned)::set(this, "env.perf_mon", "write_sla_ps", 100_000);
```

---

### 9.6 Environment — `axi4lite_env`

`extends uvm_env`

#### `build_phase`

Creates all components and wires the RAL:

```systemverilog
adapter   = axi4lite_reg_adapter::type_id::create("adapter");
predictor = uvm_reg_predictor #(axi4lite_seq_item)::type_id::create("predictor", this);
predictor.map     = regblock.axi4lite_map;
predictor.adapter = adapter;
regblock.axi4lite_map.set_sequencer(agent.sqr, adapter);
```

`set_sequencer(agent.sqr, adapter)` tells the RAL map which sequencer to use
when the test calls `regblock.reg0.write(...)`. The adapter is used by both
`set_sequencer` (for frontdoor drives) and `predictor` (for mirror updates
from observed traffic).

Note: `adapter` is created as a local variable in `build_phase` — it escapes
via the assignments to `predictor.adapter` and `regblock.axi4lite_map`. This
is safe because `uvm_reg_adapter` extends `uvm_object` (garbage-collected by
reference counting once the references in predictor/map are established).

#### `connect_phase`

```
agent.ap → sb_env.predictor.analysis_export   (uvm_subscriber — shadow predictor)
agent.ap → sb_env.checker.actual_imp          (uvm_analysis_imp_actual)
agent.ap → cov.analysis_export                (uvm_subscriber — functional coverage)
agent.ap → perf_mon.analysis_export           (uvm_subscriber — latency/SLA tracking)
agent.ap → predictor.bus_in                   (uvm_reg_predictor — RAL mirror)
vseqr.axi_sqr = agent.sqr                     (virtual sequencer pointer)
```

Analysis ports support multiple connections (fan-out). All five connections
from `agent.ap` are active simultaneously. The internal `predictor.ap →
checker.expected_imp` connection is established in `axi4lite_sb_env.connect_phase`.

#### `start_of_simulation_phase`

Calls `uvm_top.print_topology()` at `UVM_MEDIUM` verbosity. This prints the
full component tree to the log, which is useful for verifying that the
expected hierarchy was built.

---

### 9.7 Protocol Error Injection Callback — `axi4lite_proto_err_cbs`

`extends axi4lite_drv_cbs`

A concrete callback used by `axi4lite_proto_err_test` to randomly inject
protocol variations during driver transactions. Demonstrates two §2.5.2 features:
**class-scope enum typedef** and **`dist` constraint on an enum field**.

#### Class-scope typedef

```systemverilog
class axi4lite_proto_err_cbs extends axi4lite_drv_cbs;
    typedef enum bit [1:0] {
        ERR_NONE    = 2'b00,
        ERR_GLITCH  = 2'b01,
        ERR_CORRUPT = 2'b10
    } proto_err_e;
    rand proto_err_e inject_err;
    ...
endclass
```

The `typedef` is inside the class body — `proto_err_e` is only visible within
the class. This is legal in SystemVerilog and contrasts with the package-scope
`bp_mode_e` in `axi4lite_cfg_pkg`, demonstrating both scoping rules.

#### `dist` constraint

```systemverilog
constraint c_err_dist {
    inject_err dist {
        ERR_NONE    := 60,
        ERR_GLITCH  := 30,
        ERR_CORRUPT := 10
    };
}
```

`dist` with `:=` assigns non-normalized weights: 60% `ERR_NONE`, 30% glitch,
10% corrupt. (`:=` distributes the weight equally across each individual item in
the bin; `:` would distribute proportionally across the range.) For single-value
bins the two are equivalent.

#### `pre_drive(item)`

| Mode | Injection |
|---|---|
| `ERR_NONE` | Pass-through — no modification |
| `ERR_GLITCH` | Calls `item.inject_delay.rand_mode(0)` and forces `inject_delay` to `$urandom_range(5,15)` — extended idle between AW+W and the next transaction |
| `ERR_CORRUPT` | On writes: calls `item.strb.rand_mode(0)` and forces `strb = 4'hA` (partial-lane pattern that exercises non-standard byte lane combinations) |

`this.randomize()` is called each invocation to re-pick `inject_err`. The
`rand_mode(0)` pattern (same as `axi4lite_err_inject_cbs`) prevents the forced
value from being overridden by subsequent randomization.

---

## 10. Corner-Case Sequences — `axi4lite_corner_seqs_pkg`

**File:** `tb/sequences/axi4lite_corner_seqs_pkg.sv`  
**Imports:** `uvm_pkg`, `axi4lite_agent_pkg`

Directed corner-case sequences (§2.3.3). Compiled before `axi4lite_seq_lib_pkg`
so the sequence library can register them with `uvm_add_to_seq_lib`. All classes
extend `uvm_sequence #(axi4lite_seq_item)` directly to avoid importing the
sequence library package (which would create a circular dependency).

All sequences use the explicit `start_item(item)` → `item.randomize() with {...}`
→ `finish_item(item)` flow rather than `uvm_do_with`, giving full control over
which constraints are active.

---

### 10.1 OOB Address Sequence — `axi4lite_oob_addr_seq`

Sends `num_txns` (default 8) writes to out-of-range addresses and expects
`SLVERR` on each. Uses `axi4lite_err_seq_item` directly (constructed via
`type_id::create`, not via a global factory override) so the `c_addr_oob`
constraint (`addr[31:4] != 0`) is always active regardless of the current
test's factory state.

```
start_item(err_item)
err_item.randomize() with { access==UVM_WRITE; strb==4'hF; }
finish_item(err_item)
get_response(rsp)   ← checks rsp.resp == 2'b10
```

**Why create `axi4lite_err_seq_item` directly?** The factory override mechanism
used by `axi4lite_override_test` is a global substitution. Using it here would
also override items in the predictor and RAL adapter. Direct construction keeps
the override contained to this sequence.

---

### 10.2 AW-Before-W Sequence — `axi4lite_aw_before_w_seq`

Sends `num_txns` writes with `inject_delay = gap_cycles` (default 3). The
driver idles `gap_cycles` cycles before driving AW+W. With the §2.5 driver
enhancement (true channel separation), this would assert AW first and W
`gap_cycles` later, exercising the `WS_AW` FSM path in the DUT. Currently
demonstrates the `inject_delay` mechanism and the `start_item/randomize/finish_item`
explicit flow with `addr inside {32'h0, 32'h4}` inline constraint.

---

### 10.3 W-Before-AW Sequence — `axi4lite_w_before_aw_seq`

Symmetrical to §10.2. `inject_delay inside {[1:5]}` randomized each transaction.
Demonstrates using a range inline constraint on a `rand` field that already has
`c_delay` (`inside {[0:4]}`). The inline constraint is compatible with the
existing constraint (1–4 is a subset of 0–4), so no contradiction.

---

### 10.4 All-Zeros Sequence — `axi4lite_all_zeros_seq`

Writes `32'h0` to REG0 and REG1 (`addr inside {32'h0, 32'h4}`) using the
inline constraint `data == 32'h0`. Since `data` has no class-level value
constraint (only type constraint), this is satisfiable. Reads back both
registers. Demonstrates passing a fixed `data` value through the constraint
solver rather than using a direct field assignment before `uvm_send`.

Iterates using `foreach (addrs[i])` on a fixed-size array
`logic [31:0] addrs[2] = '{32'h0, 32'h4}` — shows fixed-size unpacked array
initialization with the `'{...}` literal syntax.

---

### 10.5 All-Ones Sequence — `axi4lite_all_ones_seq`

Identical structure to §10.4 but uses `data == 32'hFFFF_FFFF`. REG0 and REG1
are fully RW, so the readback should return `0xFFFF_FFFF`. The predictor
correctly models this; the checker verifies actual vs. expected.

---

## 11. Sequence Library — `axi4lite_seq_lib_pkg`

**File:** `tb/sequences/axi4lite_seq_lib_pkg.sv`  
**Imports:** `uvm_pkg`, `axi4lite_cfg_pkg`, `axi4lite_agent_pkg`, `axi4lite_ral_pkg`,
`axi4lite_env_pkg`, `axi4lite_corner_seqs_pkg`

`axi4lite_cfg_pkg` is imported explicitly (§2.5.1) because `axi4lite_bp_seq`
references `axi4lite_agent_cfg` and calls `.name()` on `bp_mode_e` enum fields.
SV package imports are NOT transitive: even though `axi4lite_agent_pkg` itself
imports `axi4lite_cfg_pkg`, those names are not visible in `axi4lite_seq_lib_pkg`
without an explicit re-import.

---

### 11.1 Sequence Library — `axi4lite_seq_library`

`extends uvm_sequence_library #(axi4lite_seq_item)`

Declared at the top of the package so subsequent `uvm_add_to_seq_lib` macro
invocations have a valid type to register against.

```systemverilog
`uvm_object_utils(axi4lite_seq_library)
`uvm_sequence_library_utils(axi4lite_seq_library)

function new(string name = "axi4lite_seq_library");
    super.new(name);
    init_sequence_library();  // populates the internal sequence list from registrations
endfunction
```

**Registration** (at package scope, after all sequence definitions):
```systemverilog
`uvm_add_to_seq_lib(axi4lite_write_seq,    axi4lite_seq_library)
`uvm_add_to_seq_lib(axi4lite_read_seq,     axi4lite_seq_library)
`uvm_add_to_seq_lib(axi4lite_wr_rd_seq,    axi4lite_seq_library)
`uvm_add_to_seq_lib(axi4lite_rand_seq,     axi4lite_seq_library)
`uvm_add_to_seq_lib(axi4lite_strb_seq,     axi4lite_seq_library)
`uvm_add_to_seq_lib(axi4lite_directed_seq, axi4lite_seq_library)
`uvm_add_to_seq_lib(axi4lite_oob_addr_seq, axi4lite_seq_library)
`uvm_add_to_seq_lib(axi4lite_all_zeros_seq, axi4lite_seq_library)
`uvm_add_to_seq_lib(axi4lite_all_ones_seq,  axi4lite_seq_library)
```

`uvm_add_to_seq_lib` is a package-level macro that expands to a static variable
initialization, executed once at elaboration. It registers the sequence type
with the library's internal type table.

**Selection modes** (set by the test before calling `lib.start()`):
- `UVM_SEQ_LIB_RAND` — purely random, each sequence equally probable
- `UVM_SEQ_LIB_RANDC` — random without replacement until all sequences run once
- `UVM_SEQ_LIB_ITEM` — drive individual items directly
- `UVM_SEQ_LIB_DEFAULT` — default library behavior

`min_random_count` and `max_random_count` control how many sequences are run
before the library sequence completes. Used by `axi4lite_lib_test`.

---

### 11.2 Base Sequence — `axi4lite_base_seq`

`extends uvm_sequence #(axi4lite_seq_item)`

Provides two helper tasks used by all derived sequences:

#### `write_reg(addr, data, strb=4'hF)`

```systemverilog
`uvm_create(item)   // allocates via factory, sets m_sequencer context
item.access = UVM_WRITE; item.addr = addr; item.data = data; item.strb = strb;
`uvm_send(item)     // calls start_item + randomize(with constraints) + finish_item
```

Uses `uvm_create` + field assignment + `uvm_send` rather than `uvm_do_with`.
This pattern gives full control over field values without constraint overhead.

#### `read_reg(addr, output data)`

Same pattern but sets `access = UVM_READ`, then calls `get_response(item)` to
retrieve the driver's response. The returned `item.data` is the read value.

The `get_response()` call works because the driver calls `item_done(rsp)` with
a filled-in response. The sequencer buffers this response and delivers it on
the `get_response()` call.

---

### 11.3 Write Sequence — `axi4lite_write_seq`

Randomizable fields: `addr`, `data`, `strb`.  
Constraints: `addr inside {0,4,8,12}`, `strb != 4'h0`,
`solve strb before data` (so that data randomization can compose cleanly with
strb if a derived class adds data-depends-on-strb constraints).

Uses `uvm_do_with` to drive one item with inline constraints forcing the item's
fields to match the sequence's own randomized fields:
```systemverilog
`uvm_do_with(req, {
    access == UVM_WRITE;
    req.addr == local::addr;   // local:: scopes to the sequence's rand field
    req.data == local::data;
    req.strb == local::strb;
})
```

The `local::` qualifier is required to disambiguate from the item's own fields
of the same name inside the inline constraint block.

---

### 11.4 Read Sequence — `axi4lite_read_seq`

Randomizable: `addr`. Non-rand output: `rdata`.

Uses `uvm_do_with` to constrain `access == UVM_READ` and `addr`. After
`uvm_do_with` returns (after `finish_item`), calls `get_response(rsp)` to
get the read data back from the driver:

```systemverilog
`uvm_do_with(req, { access == UVM_READ; req.addr == local::addr; })
get_response(rsp);
rdata = rsp.data;
```

The response is logged at `UVM_HIGH` (visible with `+UVM_VERBOSITY=UVM_HIGH`).

---

### 11.5 Write-then-Readback — `axi4lite_wr_rd_seq`

Iterates over REG0 and REG1 (indices 0 and 1). For each:
1. Generates a random 32-bit value with `$urandom()`.
2. Calls `write_reg(addr, val, 4'hF)` (base class helper).
3. Calls `read_reg(addr, rval)`.
4. Logs MATCH or MISMATCH at `UVM_MEDIUM`.

The sequence itself does not assert — it relies on the scoreboard for pass/fail.
The informational log is for human inspection of the waveform alongside the log.

---

### 11.6 Random Sequence — `axi4lite_rand_seq`

`num_txns` (default 20) fully random transactions. Uses `randcase` for 2:1
write/read weighting:

```systemverilog
randcase
    2: `uvm_do_with(item, { access == UVM_WRITE; })
    1: `uvm_do_with(item, { access == UVM_READ;  })
endcase
```

`randcase` is a SV construct that selects a branch with probability proportional
to the integer weight. Unlike `case` + `$urandom_range`, `randcase` participates
in the SV constraint solver and is seeded by the simulation seed (`-svseed`).

---

### 11.7 Byte-Lane Stress — `axi4lite_strb_seq`

Demonstrates SV queue syntax:

```systemverilog
logic [3:0] strb_vals[$] = '{4'h1, 4'h2, 4'h4, 4'h8, 4'h3, 4'h5, 4'hA, 4'hF};
```

Iterates the queue with `foreach`, writing REG0 with each strobe pattern and a
random data value. Finishes with a single read of REG0 to verify the cumulative
effect. The scoreboard handles the per-byte-lane prediction accurately because
`apply_shadow_write` respects the strobe mask.

---

### 11.8 Directed Sequence — `axi4lite_directed_seq`

`extends axi4lite_base_seq`

Demonstrates `randsequence` — a SystemVerilog construct for grammar-based
weighted stimulus generation. `randsequence` is rarely shown in interview
examples but directly demonstrates understanding of advanced SV stimulus
generation beyond simple `randcase`.

#### `randsequence` structure

```systemverilog
randsequence (main)
    main       : repeat ($urandom_range(3, 6)) txn;
    txn        : WRITE := 3 | READ := 2 | WR_THEN_RD := 4 | W1C_CORNER := 1;
    WRITE      : { write_reg(...); };
    READ       : { read_reg(...); };
    WR_THEN_RD : { write_reg(32'h0, ...); read_reg(32'h0, rval); };
    W1C_CORNER : { write_reg(32'hC, 32'h0000_FFFF, 4'hF); read_reg(32'hC, rval); };
endsequence
```

Each production (`main`, `txn`, etc.) maps to either a sequence of items or a
weighted alternative list. The `:=` weights are integer proportional: `WRITE(3)`,
`READ(2)`, `WR_THEN_RD(4)`, `W1C_CORNER(1)` — the grammar fires each at
3/10, 2/10, 4/10, 1/10 probability respectively.

**`randsequence` vs `randcase`:**
- `randcase` picks one branch per call — single-level selection
- `randsequence` models a full grammar with recursive productions, repetitions,
  and named alternatives — multi-level, state-aware stimulus

The outer `repeat (num_rounds)` loop re-executes the grammar `num_rounds` times
(default 5), each run selecting 3–6 inner transactions. This demonstrates that
`randsequence` can appear inside a loop and will use the simulation seed for
reproducibility.

---

### 11.9 Priority Sequence — `axi4lite_priority_seq`

Demonstrates `m_sequencer.lock(this)` / `m_sequencer.unlock(this)`:

- `lock()` grants exclusive arbitration — after calling lock, the calling
  sequence is guaranteed to be the only one able to drive items on the
  sequencer until it calls `unlock()`.
- Two directed writes to REG0 and REG1 execute with no interleaving possible.

Used by `axi4lite_priority_test`, which starts background random traffic in a
`fork-join_none` thread and then starts this sequence. Without the lock, the
two sequences would interleave. With the lock, the priority sequence runs
atomically to completion before the background traffic resumes.

---

### 11.10 Backdoor Access Sequence — `axi4lite_backdoor_seq`

`extends uvm_sequence` (no item parameter — RAL sequences run on any sequencer)

Demonstrates `UVM_FRONTDOOR` vs `UVM_BACKDOOR` (§2.6.1) in two patterns:

1. **Frontdoor write → backdoor read**: Writes `0xFEED_FACE` to `reg0` via the
   bus (`UVM_FRONTDOOR`), then reads back via HDL path (`UVM_BACKDOOR`). Compares
   the two values and issues `uvm_error` on mismatch.

2. **Backdoor poke → frontdoor read**: Calls `regblock.reg1.poke(status, 32'hC0DE_C0DE)`
   — a direct HDL force-release that bypasses the bus entirely. Then reads via
   frontdoor and verifies the poked value is visible. This confirms that poke
   reaches the physical RTL and is not just a mirror update.

`poke()` is the counterpart to `write()`: it uses the `add_hdl_path_slice` path
registered in the block's `build()` to directly force the RTL signal value
without consuming any simulation cycles on the bus.

---

### 11.11 RAL Sequence (custom) — `axi4lite_ral_seq`

`extends uvm_sequence` (not parameterized — RAL sequences start on any sequencer).

Requires `regblock` (an `axi4lite_reg_block` handle) to be set by the test
before calling `start()`. Issues `uvm_fatal` if null.

Operations performed:
1. `regblock.reg0.write(status, 32'hFACE_F00D, .parent(this))` — RAL frontdoor write.
2. `regblock.reg0.read(status, rdata, .parent(this))` — RAL frontdoor read; then logs
   both `get_mirrored_value()` (RAL's prediction) and the actual read-back value.
3. `regblock.reg2.read(...)` — reads the RO register (always 0xDEAD_BEEF).
4. W1C exercise on REG3: write `0x0000_FFFF` (clear lower 16 bits), then read back.

The `.parent(this)` argument links this sequence as the parent of the RAL
internal sequence, which is required for proper objection and phase management.

---

### 11.12 Virtual Sequence Base — `axi4lite_vseq_base`

`extends uvm_sequence`  
`\`uvm_declare_p_sequencer(axi4lite_vsequencer)`

The `uvm_declare_p_sequencer` macro declares a typed `p_sequencer` handle and
adds a cast from the untyped `m_sequencer` in the `body()` prologue. If the
virtual sequence is started on a sequencer that is NOT an `axi4lite_vsequencer`,
the cast fails with `uvm_fatal` at runtime.

#### `start_on_axi(seq)`

```systemverilog
task start_on_axi(uvm_sequence #(axi4lite_seq_item) seq);
    seq.start(p_sequencer.axi_sqr, this);
endtask
```

Starts a typed subsequence on the real AXI4-Lite sequencer, using `this` as
the parent sequence. The parent link is important for objection propagation:
the virtual sequence holds the objection, and the subsequence runs under it.

---

### 11.13 Stress Virtual Sequence — `axi4lite_stress_vseq`

`extends axi4lite_vseq_base`

`rounds` (default 3) iterations, each iteration running two subsequences with
`fork-join_any` + `disable fork`.

#### `uvm_event` usage

```systemverilog
uvm_event start_ev = uvm_event_pool::get_global("stress_start");
start_ev.trigger();  // fires at the start of each round
```

`uvm_event_pool::get_global("name")` returns (or creates) a named event in a
simulation-wide pool. Any other component holding the same name can listen with
`start_ev.wait_trigger()`. In this TB the event is triggered but not consumed
(no listener registered) — it demonstrates the API for documentation purposes.
`axi4lite_stress_test` retrieves `"stress_done"` from the pool and triggers it
after the vseq finishes.

#### `uvm_barrier` usage

```systemverilog
uvm_barrier sync_bar = new("sync_bar", rounds);
```

A barrier with a threshold of `rounds`. Both threads call `sync_bar.wait_for()`
after completing their subsequence. When the threshold number of threads have
called `wait_for()`, all are simultaneously released.

**Current interaction with `fork-join_any`:** The `fork-join_any` causes the
`body()` to continue after the **first** of the two forked threads completes.
`disable fork` then cancels the second thread. The `sync_bar.wait_for()` inside
each thread will only be reached if the thread completes its sequence first. In
practice one thread will finish first, trigger `join_any`, and the second will
be killed — the barrier threshold may never be reached in this round. The
barrier correctly demonstrates the API; its interaction with `disable fork` is
a known simplification.

---

### 11.14 Back-Pressure Virtual Sequence — `axi4lite_bp_seq`

`extends axi4lite_vseq_base`

A virtual sequence (§2.5.1) that drives mixed traffic under whatever back-pressure
policy the test configured on `cfg`. Its key role is to log the active bp settings
at the start of the body — demonstrating `config_db` lookup from within a sequence
and calling `.name()` on the `bp_mode_e` enum value.

#### `body()`

```systemverilog
task body();
    axi4lite_agent_cfg cfg;
    if (uvm_config_db #(axi4lite_agent_cfg)::get(p_sequencer, "", "cfg", cfg))
        `uvm_info("BP_SEQ", $sformatf(
            "bready_mode=%s  rready_mode=%s  bp_deassert=%0d",
            cfg.bready_mode.name(), cfg.rready_mode.name(),
            cfg.bp_deassert_cycles), UVM_MEDIUM)
    ...
    start_on_axi(rseq);   // rand_seq for mixed reads/writes
    start_on_axi(wrrd);   // write-then-readback
endtask
```

The sequence does not modify `cfg` — the test sets `cfg.bready_mode = BP_RANDOM`
etc. in its `build_phase` before `run_phase` starts. This is the correct pattern:
stimulus policy belongs in the test; the sequence exercises the policy.

**Why get cfg from `p_sequencer`?** The virtual sequencer is a child of the env,
which inherits the config from the agent. The `p_sequencer` context path resolves
to the cfg set for `"env.agent"`. This demonstrates that config_db is accessible
from any component in the hierarchy, including virtual sequences, given the right
context handle.

### 11.15 Reset Virtual Sequence — `axi4lite_reset_vseq`

`extends axi4lite_vseq_base`

A virtual sequence (§2.8) that drives `aresetn` via `p_sequencer.rst_vif` and
verifies DUT recovery after each scenario. It demonstrates the virtual sequencer
holding **two** virtual interface handles: `axi_sqr` (AXI traffic) and `rst_vif`
(reset control).

#### Reset scenarios

| Scenario | `pre_reset_op` | `hold_cycles` | Verifies |
|---|---|---|---|
| `cold_reset` | none | 5 | All registers at reset values |
| `reset_during_full_wr` | full write to REG0 | 5 | REG0 reset to 0 after reset |
| `glitch_reset` | full write to REG0 | 1 | Single-cycle reset still takes effect |
| `repeated_resets` | none | 3 | 10× repeated resets at 20-cycle intervals |

After each scenario the sequence reads REG0 (expects `0`) and REG3 (expects
`0xFFFF_FFFF`) to confirm the DUT returned to reset state.

#### Repeated-reset stress

```systemverilog
fork
    begin rseq.start(p_sequencer.axi_sqr, this); end  // 3 random txns
    begin
        repeat (interval_cycles) @(posedge p_sequencer.rst_vif.clk);
        p_sequencer.rst_vif.assert_reset(3);
    end
join_any
disable fork;  // kill whichever branch is still running
```

The `join_any` + `disable fork` pattern ensures the main sequence always makes
progress even if the AXI traffic blocks on a reset-induced stall.

---

## 12. Test Package — `axi4lite_test_pkg`

**File:** `tb/tests/axi4lite_test_pkg.sv`

### `axi4lite_base_test`

All tests extend this class. Key responsibilities:

#### `build_phase`

1. Reads `+MAX_ERRORS=N` plusarg; updates `max_errors` (default 5).
2. Creates `axi4lite_agent_cfg`, retrieves both vif handles from `config_db`
   (`"drv_vif"` and `"mon_vif"` placed by `tb_top`), then places the complete
   cfg object at `"env.agent"`.
3. Creates `axi4lite_report_catcher`, sets `max_errors` on it, installs it
   globally with `uvm_report_cb::add(null, catcher)`.
4. Creates `env`.

#### `end_of_elaboration_phase`

```systemverilog
uvm_factory::get().print(1);
```

Prints the factory state (registered types and any active overrides) to the
log. The argument `1` means "print all registered types". This runs after all
components are built but before the first simulation cycle — useful to confirm
that factory overrides (e.g., in `axi4lite_override_test`) were applied.

#### `start_of_simulation_phase`

Logs the test name at `UVM_NONE` so it always appears in the log regardless of
verbosity setting.

#### Helper tasks

- `run_seq(seq)` — `seq.start(env.agent.sqr)` with no parent (test is the
  implicit parent via objection).
- `run_vseq(vseq)` — `vseq.start(env.vseqr)` — starts a virtual sequence on
  the virtual sequencer.

#### `report_phase`

Reports the number of errors caught by `axi4lite_report_catcher`.

---

### Test inventory

| Test class | Sequences used | Key behaviors |
|---|---|---|
| `axi4lite_smoke_test` | `write_seq`, `read_seq` | One write (0xA5A5A5A5 to REG0), one readback; simplest possible pass/fail |
| `axi4lite_rand_test` | `rand_seq(50)` | 50 random transactions, `randcase` 2:1 write:read; scoreboard validates all |
| `axi4lite_ro_test` | `write_seq(REG2)`, `read_seq(REG2)` | Write to RO register; scoreboard expects 0xDEAD_BEEF unchanged |
| `axi4lite_w1c_test` | `write_seq(REG3)`, `read_seq(REG3)` × 2 | Clears lower half, reads back upper half; second read expects 0x0 (clear-on-read) |
| `axi4lite_strb_test` | `strb_seq` | 8 byte-lane combinations to REG0; final read checks cumulative result |
| `axi4lite_ral_test` | `hw_reset_seq`, `bit_bash_seq`, `ral_seq` | Built-in reset check + bit-walking; custom RAL W1C exercise |
| `axi4lite_stress_test` | `stress_vseq(5 rounds)` | Virtual sequence with concurrent `rand_seq` + `strb_seq` via `fork-join_any`; triggers `"stress_done"` event |
| `axi4lite_override_test` | `rand_seq(10)` | Factory type override applied in `build_phase`; all items get `err_seq_item` → SLVERR addresses |
| `axi4lite_callback_test` | `rand_seq(30)` | `err_inject_cbs` registered with 30% injection rate; driver delays are randomly added |
| `axi4lite_priority_test` | `priority_seq`, `rand_seq(20)` | Background traffic in `fork-join_none`; priority sequence acquires lock; `wait fork` ensures completion |
| `axi4lite_coverage_test` | `rand_seq(batch_size)` × N | CDV loop: repeats 25-txn random batches calling `$get_coverage()` until ≥90% or 20 iterations |
| `axi4lite_perf_test` | `rand_seq(100)` | 100 random transactions; `perf_mon.report_phase` prints avg/max latency and SLA results |
| `axi4lite_lib_test` | `axi4lite_seq_library` (20–40 runs) | `UVM_SEQ_LIB_RAND` mode; randomly selects from 9 registered sequences including corner cases |
| `axi4lite_backpressure_test` | `axi4lite_bp_seq` (40 txns) | Sets `BP_RANDOM` on B-channel, `BP_NEVER_READY` on R-channel in `build_phase`; `handle_b/r_channel` tasks apply stall policy |
| `axi4lite_proto_err_test` | `axi4lite_rand_seq(40)` | Registers `axi4lite_proto_err_cbs`; 30% glitch + 10% strb-corrupt injection; demonstrates class-scope enum typedef and `dist` constraint |
| `axi4lite_backdoor_test` | `axi4lite_backdoor_seq`, inline RAL ops | Frontdoor→backdoor compare; `poke()` verify; REG3 W1C+RC `post_read` mirror check |
| `axi4lite_reset_test` | `axi4lite_reset_vseq` | cold/mid-write/glitch/repeated reset scenarios via `rst_if.assert_reset()`; REG0/REG3 recovery verification |
| `axi4lite_recording_test` | `axi4lite_write_seq` × 10 | drives 10 writes; background thread counts `axi4l_write_done` events via `uvm_event_pool`; verifies `begin_tr`/`end_tr` annotation |
| `axi4lite_multi_test` | `axi4lite_interleave_vseq` | extends `uvm_test` directly (not base_test); builds `axi4lite_multi_env`; 20 txns per agent interleaved via `uvm_barrier`; run via `make multi_test` with `tb_top_multi` |

#### `axi4lite_ral_test` — built-in sequence detail

- **`uvm_reg_hw_reset_seq`** — Iterates all registers in the model; reads each via
  frontdoor and compares to the `reset` value configured in the field's
  `configure()` call. Fails if any register does not match its reset value.
- **`uvm_reg_bit_bash_seq`** — For each RW register: writes a walking-ones pattern
  (0x1, 0x2, 0x4, ...), reads back, verifies each bit. Skips RO and W1C
  registers automatically.

#### `axi4lite_override_test` — factory override detail

```systemverilog
function void build_phase(uvm_phase phase);
    axi4lite_seq_item::type_id::set_type_override(
        axi4lite_err_seq_item::get_type());
    super.build_phase(phase);   // ← env built AFTER override is registered
endfunction
```

The override is registered before `super.build_phase()` (which builds the env
and all child components). Every subsequent call to
`axi4lite_seq_item::type_id::create(...)` — in the driver, in the adapter, in
all sequences — will silently return an `axi4lite_err_seq_item` instead.

#### `axi4lite_callback_test` — callback registration detail

```systemverilog
function void start_of_simulation_phase(uvm_phase phase);
    axi4lite_err_inject_cbs cb = axi4lite_err_inject_cbs::type_id::create("err_cb");
    cb.inject_pct = 30;
    uvm_callbacks #(axi4lite_driver, axi4lite_drv_cbs)::add(env.agent.drv, cb);
endfunction
```

Registration happens in `start_of_simulation_phase` (after `build_phase` and
`connect_phase` have completed, so `env.agent.drv` is guaranteed to exist).
The typed `uvm_callbacks #(T, CB)::add(component, cb)` call adds `cb` to the
callback list for the specific driver instance `env.agent.drv`.

---

## 13. TB Top — `tb_top`

**File:** `tb/top/tb_top.sv`

`tb_top` is a plain SV module (not a UVM component). Its responsibilities:

### DPI-C imports (module scope)

```systemverilog
import "DPI-C" function void         dpi_reg_reset();
import "DPI-C" function void         dpi_reg_write(int unsigned, int unsigned, int unsigned);
import "DPI-C" function int unsigned dpi_reg_read(int unsigned);
import "DPI-C" function int unsigned dpi_check_read(int unsigned, int unsigned);
```

Declared at module scope (outside the module body), making them available in
all initial/always blocks in `tb_top`. These are imported by the scoreboard
package as well (via its own import declarations inside the package).

### Clock generation

```systemverilog
logic aclk = 0;
always #5 aclk = ~aclk;   // 10 ns period → 100 MHz
```

### Reset generation

```systemverilog
initial begin
    int rst_cycles = 5;
    if ($value$plusargs("RST_CYCLES=%d", rst_cycles)) ...
    aresetn = 0;
    repeat (rst_cycles) @(posedge aclk);
    @(negedge aclk);    // de-assert on negedge to avoid metastability with edge-triggered logic
    aresetn = 1;
    dpi_reg_reset();    // synchronize the C shadow model with the hardware reset
end
```

The `@(negedge aclk)` before de-asserting `aresetn` ensures the reset release
is not coincident with a rising clock edge, which prevents the DUT from seeing
an ambiguous reset/non-reset state on the same edge.

### SVA bind

```systemverilog
bind axi4lite_slave axi4lite_slave_sva #(
    .ADDR_W(ADDR_W), .DATA_W(DATA_W)
) u_sva (
    .aclk(aclk), .aresetn(aresetn),
    .awaddr(awaddr), .awprot(awprot), .awvalid(awvalid), .awready(awready),
    .wdata(wdata),   .wstrb(wstrb),   .wvalid(wvalid),   .wready(wready),
    .bresp(bresp),   .bvalid(bvalid), .bready(bready),
    .araddr(araddr), .arprot(arprot), .arvalid(arvalid), .arready(arready),
    .rdata(rdata),   .rresp(rresp),   .rvalid(rvalid),   .rready(rready),
    .wr_state(wr_state), .rd_state(rd_state)
);
```

The `bind` statement instantiates `axi4lite_slave_sva` inside every instance
of `axi4lite_slave`. Ports are connected explicitly so that `wr_state` and
`rd_state` (the DUT's internal FSM registers) are passed through for
FSM state-machine properties. Since the DUT parameters `ADDR_W` and `DATA_W`
are visible inside the bind scope, they are passed directly.

### `config_db` wiring

Two separate `config_db::set` calls publish the driver and monitor modports
using the path `"uvm_test_top"` as the context — this means the test object
(`uvm_test_top`) can retrieve them:

```systemverilog
uvm_config_db #(virtual axi4lite_if.driver_mp)::set(null, "uvm_test_top", "drv_vif", ...);
uvm_config_db #(virtual axi4lite_if.monitor_mp)::set(null, "uvm_test_top", "mon_vif", ...);
```

The test retrieves them and stores them in the cfg object, which is then placed
in config_db for the agent to find.

### Waveform dump

`ifdef XCELIUM` branches to `$shm_open` / `$shm_probe("AS")` (Xcelium
SHMAX/SimVision native format). All other simulators fall through to
`$dumpfile` / `$dumpvars` (standard VCD). Triggered only when
`+WAVES` plusarg is present.

### Simulation timeout

```systemverilog
initial begin
    int timeout_ns = 1_000_000;
    if ($value$plusargs("TIMEOUT_NS=%d", timeout_ns)) ...
    #(timeout_ns);
    `uvm_fatal("TIMEOUT", ...)
end
```

A separate initial block that issues `uvm_fatal` if the simulation is still
running after `TIMEOUT_NS` nanoseconds (default 1 ms). This prevents hung
simulations from consuming resources indefinitely.

---

## 14. DPI-C Golden Model — `axi4lite_dpi.c`

**File:** `dpi/axi4lite_dpi.c`

A stateful C model that tracks the expected register state independently of
the SV scoreboard's shadow model. Provides a second opinion on read values.

### State

```c
static uint32_t shadow[4] = {0, 0, 0xDEADBEEFu, 0xFFFFFFFFu};
```

File-static array — one copy per simulation (not per-instance).

### Functions

| Function | Signature | Behavior |
|---|---|---|
| `dpi_reg_reset` | `void ()` | Restores all four shadow values to reset state |
| `dpi_reg_write` | `void (unsigned reg_idx, unsigned data, unsigned strb)` | Applies byte-masked write; REG2 is ignored (RO); REG3 applies W1C logic |
| `dpi_reg_read` | `unsigned (unsigned reg_idx)` | Returns expected value; clears REG3 to 0 on read (RC side-effect) |
| `dpi_reg_peek` | `unsigned (unsigned reg_idx)` | Non-destructive read — does NOT apply clear-on-read. Not currently called from SV but available |
| `dpi_check_read` | `int (unsigned reg_idx, unsigned actual)` | Calls `dpi_reg_read` internally; prints a mismatch message to stdout and returns 0 on failure, 1 on match |

`dpi_reg_write` computes a byte mask from `strb`:
```c
for (i=0; i<4; i++) if (strb & (1u<<i)) mask |= (0xFF << (i*8));
```

This mirrors the DUT's byte-enable logic exactly.

`axi4lite_checker` calls `dpi_reg_reset()` in its `build_phase` (before any
transactions) and `dpi_reg_reset()` is also called from `tb_top`'s reset
initial block after `aresetn` is released — ensuring the C model is
synchronized with the hardware reset regardless of which order the initial
blocks fire.

---

## 15. SVA Protocol Checker — `axi4lite_slave_sva`

**File:** `rtl/axi4lite_slave_sva.sv`

A separate module with no internal state — all logic is concurrent SVA
properties. Bound to the DUT via `bind` in `tb_top`. The module receives two
extra ports `wr_state` and `rd_state` (the DUT's internal FSM registers) so
that FSM state-machine properties can reference them without relying on
implicit scope visibility.

All properties use `disable iff (rst)` where `rst = !aresetn` to suppress
false failures during reset.

### Assertion summary

#### Safety — handshake stability (§A3.2.1)

| Label | What it checks |
|---|---|
| `AW_VALID_STABLE` | `awvalid` must not deassert before `awready` |
| `W_VALID_STABLE` | `wvalid` must not deassert before `wready` |
| `AR_VALID_STABLE` | `arvalid` must not deassert before `arready` |
| `AW_ADDR_STABLE` | `awaddr`/`awprot` must not change while `awvalid` held |
| `W_DATA_STABLE` | `wdata`/`wstrb` must not change while `wvalid` held |
| `AR_ADDR_STABLE` | `araddr` must not change while `arvalid` held |
| `B_VALID_STABLE` | `bvalid` must not deassert before `bready` |
| `R_VALID_STABLE` | `rvalid` must not deassert before `rready` |
| `R_DATA_STABLE` | `rdata` must not change while `rvalid` held |
| `OKAY_ON_VALID_WR` | `bresp` must be OKAY on in-range write addresses |
| `OKAY_ON_VALID_RD` | `rresp` must be OKAY on in-range read addresses |

#### Liveness — responses must arrive (§2.7.1)

| Label | What it checks |
|---|---|
| `B_RESP_ARRIVES` | `bvalid` within `TIMEOUT=32` cycles after W handshake |
| `R_RESP_ARRIVES` | `rvalid` within `TIMEOUT=32` cycles after AR handshake |
| `AW_MUST_ACCEPT` | `awready` asserted within `TIMEOUT` cycles of `awvalid` |
| `W_MUST_ACCEPT`  | `wready` asserted within `TIMEOUT` cycles of `wvalid` |
| `AR_MUST_ACCEPT` | `arready` asserted within `TIMEOUT` cycles of `arvalid` |

#### FSM state-machine (§2.7.2)

| Label | What it checks |
|---|---|
| `WS_AW_NO_AWREADY` | In `WS_AW`, `awready` must be deasserted (addr already latched) |
| `WS_W_NO_WREADY` | In `WS_W`, `wready` must be deasserted (data already latched) |
| `BVALID_IN_RESP` | `bvalid` is only asserted in `WS_RESP` state |
| `B_HS_TO_IDLE` | B-channel handshake must transition FSM to `WS_IDLE` next cycle |
| `RVALID_IN_DATA` | `rvalid` is only asserted in `RS_DATA` state |
| `R_HS_TO_IDLE` | R-channel handshake must transition FSM to `RS_IDLE` next cycle |

#### Performance bounds (§2.7.3)

| Label | What it checks |
|---|---|
| `WR_PERF_BOUND` | Write response `bvalid && bready` within `PERF_BOUND=8` cycles of AW handshake |
| `RD_PERF_BOUND` | Read response `rvalid && rready` within `PERF_BOUND=8` cycles of AR handshake |

### Cover points

Ten `COV_*` cover directives ensure assertions are reachable and FSM states
are exercised: `AW_HANDSHAKE`, `W_HANDSHAKE`, `AR_HANDSHAKE`, `B_RESP`,
`R_RESP`, `BSLVERR`, `WS_AW`, `WS_W`, `WS_RESP`, `RS_DATA`.

### Standalone formal module — `axi4lite_formal_props`

**File:** `rtl/axi4lite_formal_props.sv`

A companion module for JasperGold / VC Formal use. It has identical port
declarations to `axi4lite_slave_sva` but adds `assume` directives to
constrain the environment (master-side obligations) in addition to the DUT
`assert` properties. Key assumptions:

- Master must not withdraw `xVALID` before `xREADY` (same as simulation properties)
- `bready` / `rready` must eventually be asserted within `TIMEOUT` cycles
- Payload must remain stable while `xVALID` held

This module is not included in the UVM filelist. Lint it separately with:

```bash
cd sim && make formal_check
```

---

## 16. Multi-Initiator — Arbiter + Multi-Env (§2.10)

This section covers the three new components added in §2.10: the round-robin
AXI4-Lite arbiter RTL, the multi-agent environment package, and the separate
TB top that wires them together.

### 16.1 Round-Robin Arbiter — `axi4lite_arbiter`

**File:** `rtl/axi4lite_arbiter.sv`

A 2:1 AXI4-Lite mux-arbiter that serializes two master interfaces onto one
slave interface. It is instantiated in `tb_top_multi` so that two independent
UVM active agents can drive the single-slave DUT concurrently.

#### Arbitration policy

```
sel (combinatorial RR selection):
    if last_grant == 0  → prefer master 1 (then fall back to 0)
    if last_grant == 1  → prefer master 0 (then fall back to 1)

eff_grant = busy ? grant : sel   // locked during transaction
```

Once a transaction starts (`busy=1`), `grant` is frozen until the response
handshake completes (`bvalid && bready` or `rvalid && rready`). This prevents
mid-transaction grant switching which would violate AXI ordering.

#### Key signals

| Signal | Description |
|---|---|
| `busy` | 1 while a transaction is in flight |
| `grant` | Registered grant: 0 = master 0 owns the bus, 1 = master 1 |
| `last_grant` | Which master was granted last (used for RR decision) |
| `eff_grant` | Combinatorial: `busy ? grant : sel` — used for address channel mux |

#### Stability note

B/R valid gating uses the registered `grant` (not `eff_grant`):
```systemverilog
assign m0_bvalid = (!grant) & s_bvalid & busy;
assign m1_bvalid =   grant  & s_bvalid & busy;
```
Using `eff_grant` here would glitch during the cycle before `busy` asserts,
momentarily gating a slave B/R response to both masters at once.

---

### 16.2 Multi-Agent Env Package — `axi4lite_multi_env_pkg`

**File:** `tb/env/axi4lite_multi_env_pkg.sv`  
**Imports:** `uvm_pkg`, `axi4lite_cfg_pkg`, `axi4lite_agent_pkg`, `axi4lite_sb_pkg`,
`axi4lite_env_pkg`, `axi4lite_seq_lib_pkg`

Contains three classes: the multi-handle virtual sequencer, the interleave
virtual sequence, and the multi-agent environment.

#### `axi4lite_multi_vseqr extends uvm_sequencer`

Holds three handles set during `axi4lite_multi_env.connect_phase`:

| Handle | Type | What it points to |
|---|---|---|
| `sqr0` | `uvm_sequencer #(axi4lite_seq_item)` | `mst0.sqr` — master 0 agent sequencer |
| `sqr1` | `uvm_sequencer #(axi4lite_seq_item)` | `mst1.sqr` — master 1 agent sequencer |
| `rst_vif` | `virtual rst_if.ctrl_mp` | reset interface modport from config_db |

#### `axi4lite_interleave_vseq extends uvm_sequence`

```systemverilog
`uvm_declare_p_sequencer(axi4lite_multi_vseqr)
int unsigned num_txns = 20;

task body();
    axi4lite_rand_seq seq0, seq1;
    uvm_barrier bar = new("interleave_bar", 2);
    seq0.num_txns = num_txns;  seq1.num_txns = num_txns;
    fork
        begin seq0.start(p_sequencer.sqr0, this); bar.wait_for(); end
        begin seq1.start(p_sequencer.sqr1, this); bar.wait_for(); end
    join
endtask
```

Both `seq0` and `seq1` run in parallel. The `uvm_barrier` with threshold=2
means neither branch can release the `fork` until both sequences complete,
preventing the join from exiting prematurely.

`uvm_declare_p_sequencer` binds the `p_sequencer` handle to
`axi4lite_multi_vseqr` specifically — if the sequence is accidentally started
on a different sequencer type, UVM issues `uvm_fatal` with a clear message.

#### `axi4lite_multi_env extends uvm_env`

```
build_phase:
    mst0    = axi4lite_agent::type_id::create("mst0", this)   ← UVM_ACTIVE
    mst1    = axi4lite_agent::type_id::create("mst1", this)   ← UVM_ACTIVE
    mon_ag  = axi4lite_agent::type_id::create("mon_ag", this) ← UVM_PASSIVE
    vseqr   = axi4lite_multi_vseqr::type_id::create("vseqr", this)
    sb_env  = axi4lite_sb_env::type_id::create("sb_env", this)
    cov     = axi4lite_coverage::type_id::create("cov", this)

connect_phase:
    mon_ag.ap.connect(sb_env.predictor.analysis_export)
    mon_ag.ap.connect(sb_env.checker.actual_imp)
    mon_ag.ap.connect(cov.analysis_export)
    sb_env.predictor.ap.connect(sb_env.checker.expected_imp)
    vseqr.sqr0 = mst0.sqr;  vseqr.sqr1 = mst1.sqr
    uvm_config_db::get(..., "rst_vif", vseqr.rst_vif)
```

`mon_ag` is configured with `cfg_mon.is_active = UVM_PASSIVE` before creation
so only its monitor is instantiated (no driver or sequencer). It observes the
DUT-side interface (`dut_if.monitor_mp`) and drives the scoreboard and coverage
collectors exactly as in the single-agent environment.

The two active agents (`mst0`, `mst1`) use per-agent config_db paths set by
`tb_top_multi` (see §16.3) so each retrieves its own interface modport.

---

### 16.3 Multi-Initiator TB Top — `tb_top_multi`

**File:** `tb/top/tb_top_multi.sv`

A separate top module (not `tb_top`) that instantiates three AXI4-Lite
interface instances and wires the arbiter between them:

```
mst0_if  ──┐
            ├── u_arb (axi4lite_arbiter) ──► dut_if ──► u_dut (axi4lite_slave)
mst1_if  ──┘
```

#### Per-agent config_db paths

```systemverilog
// mst0 driver — path scoped to the mst0 agent component
uvm_config_db #(virtual axi4lite_if.driver_mp)::set(
    null, "uvm_test_top.env.mst0", "drv_vif", mst0_if.driver_mp);

// mst1 driver
uvm_config_db #(virtual axi4lite_if.driver_mp)::set(
    null, "uvm_test_top.env.mst1", "drv_vif", mst1_if.driver_mp);

// passive monitor — watches DUT-side interface
uvm_config_db #(virtual axi4lite_if.monitor_mp)::set(
    null, "uvm_test_top.env.mon_ag", "mon_vif", dut_if.monitor_mp);
```

Using component-specific paths (rather than the wildcard `"*"`) prevents a
second `config_db::get` match from returning the wrong interface to an agent.

#### SVA bind

`tb_top_multi` repeats the same `bind axi4lite_slave axi4lite_slave_sva ...`
statement as `tb_top`. Because a `bind` in a separately compiled module applies
to all instances of the target globally, having both tops in the same compilation
unit would cause a double-bind. `xrun_multi.f` excludes `tb_top.sv` to avoid
this.

#### Simulation entry point

```bash
make multi_test
# Internally: xrun -f sim/xrun_multi.f -top tb_top_multi +UVM_TESTNAME=axi4lite_multi_test
```

---

## 17. Key Wiring Walkthrough

### How a single write transaction flows end to end

```
1. Test creates axi4lite_write_seq, sets addr=0x0, data=0xDEAD, strb=0xF
2. test.run_seq(wr) → wr.start(env.agent.sqr)
3. axi4lite_write_seq.body():
   `uvm_do_with(req, { access==UVM_WRITE; addr==32'h0; data==32'hDEAD; strb==4'hF; })
   - factory creates an axi4lite_seq_item (or err_seq_item if overridden)
   - randomize() applies constraints; directed fields override random values
   - finish_item() blocks until driver calls item_done()

4. axi4lite_driver.run_phase():
   - get_next_item(req) unblocks
   - uvm_do_callbacks(pre_drive)    ← err_inject_cbs may modify inject_delay
   - rsp = create copy of req
   - do_write(req, rsp):
     drives awaddr=0x0, awvalid=1, wdata=0xDEAD, wstrb=0xF, wvalid=1
     waits for awready, de-asserts awvalid
     waits for wready, de-asserts wvalid
     waits for bvalid, captures bresp → rsp.resp = 2'b00
   - uvm_do_callbacks(post_drive)
   - item_done(rsp)   ← signals finish_item() to unblock; queues response

5. axi4lite_write_seq.body() returns (if using write_reg helper, get_response
   is not called; the item falls away)

6. axi4lite_monitor.monitor_writes():
   - @(monitor_cb iff (awvalid && awready)) fires → captures addr=0x0
   - @(monitor_cb iff (wvalid && wready)) fires → captures data, strb
   - @(monitor_cb iff (bvalid && bready)) fires → captures bresp
   - ap.write(item) → fans out to four destinations in the same call chain:
     a) sb_env.predictor.write(item):
          predict_write() → exp.resp=OKAY; shadow[0] updated
          predictor.ap.write(exp) → calls checker.write_expected(exp)
          expected_q now has one item
     b) sb_env.checker.write_actual(item):
          actual_q now has one item
     c) cov.write()   (sampled immediately in monitor's thread context)
     d) predictor.bus_in   (RAL predictor processes the item)

7. axi4lite_checker.run_phase():
   - wait(actual_q.size()>0 && expected_q.size()>0) unblocks
   - act = actual_q.pop_front(); exp = expected_q.pop_front()
   - check_pair():
     access+addr match → pairing OK
     act.resp(OKAY) == exp.resp(OKAY) → resp check passes
     access==UVM_WRITE → dpi_reg_write(0, 0xDEAD, 0xF) — C model updated
     pass_count++

8. SVA bind (concurrent, in simulation time):
   AW_VALID_STABLE fires on the cycle awvalid was held
   B_RESP_ARRIVES fires once B channel completes
   OKAY_ON_VALID_WR fires when bvalid && bready
   All assertions pass (OKAY response, no protocol violations)
```

---

## 18. Plusarg Reference

| Plusarg | Type | Default | Set by | Purpose |
|---|---|---|---|---|
| `+UVM_TESTNAME=<name>` | string | — | Makefile | Test class to run |
| `+UVM_VERBOSITY=<level>` | enum | `UVM_MEDIUM` | Makefile | UVM message verbosity |
| `+MAX_ERRORS=<n>` | int | 5 | user | Max errors before report_catcher aborts |
| `+RST_CYCLES=<n>` | int | 5 | user | Clock cycles of reset at startup |
| `+TIMEOUT_NS=<n>` | int | 1,000,000 | Makefile | Simulation wall-clock timeout in ns |
| `+WAVES` | flag | off | user / `make waves` | Enables waveform dump |

---

## 19. SV / UVM Feature Index

Where to find each feature in the current codebase:

### SystemVerilog

| Feature | File : line range |
|---|---|
| Clocking block (driver) | `tb/interfaces/axi4lite_if.sv:33–45` |
| Clocking block (monitor) | `tb/interfaces/axi4lite_if.sv:47–54` |
| Modports | `tb/interfaces/axi4lite_if.sv:56–57` |
| Virtual interface | `tb/agents/axi4lite_agent_pkg.sv` (driver/monitor vif field) |
| Packed struct typedef | `tb/agents/axi4lite_agent_pkg.sv:12–15` |
| Constrained random class | `tb/agents/axi4lite_agent_pkg.sv:20–78` |
| `solve...before` | `tb/agents/axi4lite_agent_pkg.sv:45` |
| `do_copy` / `$cast` | `tb/agents/axi4lite_agent_pkg.sv:52–57` |
| `do_compare` | `tb/agents/axi4lite_agent_pkg.sv:64–71` |
| `rand_mode(0)` | `tb/env/axi4lite_env_pkg.sv:31` |
| `semaphore` | `tb/env/axi4lite_env_pkg.sv:19,29–36` |
| `fork-join` (monitor) | `tb/agents/axi4lite_agent_pkg.sv:234–239` |
| `fork-join_none` (priority test) | `tb/tests/axi4lite_test_pkg.sv:316` |
| `fork-join_any` + `disable fork` | `tb/sequences/axi4lite_seq_lib_pkg.sv:258–270` |
| `wait fork` | `tb/tests/axi4lite_test_pkg.sv:324` |
| Queue literal + `foreach` | `tb/sequences/axi4lite_seq_lib_pkg.sv:146–153` |
| Associative array + `foreach` | `tb/env/axi4lite_env_pkg.sv:112,206` |
| `randcase` | `tb/sequences/axi4lite_seq_lib_pkg.sv:125–134` |
| `$urandom`, `$urandom_range` | throughout |
| `$value$plusargs` | `tb/top/tb_top.sv:32,118`, `tb/tests/axi4lite_test_pkg.sv:35` |
| `$test$plusargs` | `tb/top/tb_top.sv:100` |
| `$sformatf` | throughout |
| DPI-C `import "DPI-C"` | `tb/top/tb_top.sv:3–10`, `tb/env/axi4lite_sb_pkg.sv:axi4lite_checker` |
| SVA concurrent property | `rtl/axi4lite_slave_sva.sv` |
| SVA `\|=>` (next-cycle) | `rtl/axi4lite_slave_sva.sv` (stability properties) |
| SVA `\|-> ##[m:n]` (liveness) | `rtl/axi4lite_slave_sva.sv` (liveness + perf bound properties) |
| SVA `disable iff` | `rtl/axi4lite_slave_sva.sv` (all properties) |
| SVA cover | `rtl/axi4lite_slave_sva.sv` (COV_* directives) |
| SVA FSM state properties | `rtl/axi4lite_slave_sva.sv` (§2.7.2 — BVALID_IN_RESP, B_HS_TO_IDLE, etc.) |
| SVA `assume` (formal env) | `rtl/axi4lite_formal_props.sv` (AXI_A_* assumptions) |
| Standalone formal props module | `rtl/axi4lite_formal_props.sv` |
| `bind` with explicit ports | `tb/top/tb_top.sv` (passes wr_state, rd_state) |
| Covergroup with `sample()` | `tb/env/axi4lite_env_pkg.sv:223–259` |
| `cross` with `ignore_bins` | `tb/env/axi4lite_env_pkg.sv:258` |
| `get_inst_coverage()` | `tb/env/axi4lite_env_pkg.sv:272` |
| `option.per_instance`, `option.goal` | `tb/env/axi4lite_env_pkg.sv:230–231` |
| `$get_coverage()` (CDV loop) | `tb/tests/axi4lite_test_pkg.sv:axi4lite_coverage_test` |
| `$realtime` (ns → ps timing) | `tb/agents/axi4lite_agent_pkg.sv:axi4lite_monitor` |
| `randsequence` | `tb/sequences/axi4lite_seq_lib_pkg.sv:axi4lite_directed_seq` |
| Fixed-size unpacked array `'{...}` | `tb/sequences/axi4lite_corner_seqs_pkg.sv:axi4lite_all_zeros_seq` |
| `constraint_mode` (via err_seq_item) | `tb/sequences/axi4lite_corner_seqs_pkg.sv:axi4lite_oob_addr_seq` |
| FSM enum typedef | `rtl/axi4lite_slave.sv:24–28, 33–36` |
| Package-scope enum typedef (`bp_mode_e`) | `tb/cfg/axi4lite_cfg_pkg.sv:13–17` |
| Class-scope enum typedef (`proto_err_e`) | `tb/env/axi4lite_env_pkg.sv:axi4lite_proto_err_cbs` |
| `dist` constraint on enum field | `tb/env/axi4lite_env_pkg.sv:axi4lite_proto_err_cbs.c_err_dist` |
| Back-pressure state machine tasks | `tb/agents/axi4lite_agent_pkg.sv:handle_b_channel, handle_r_channel` |
| Interface task | `tb/interfaces/rst_if.sv:assert_reset, glitch_reset` |
| Interface `modport` with task import | `tb/interfaces/rst_if.sv:ctrl_mp` |
| Multiple `virtual` vif handles in vseqr | `tb/env/axi4lite_env_pkg.sv:axi4lite_vsequencer` |
| Scenario-parameterized testing (`struct`) | `tb/sequences/axi4lite_seq_lib_pkg.sv:axi4lite_reset_vseq` |
| Round-robin arbiter (`always_comb` + `always_ff`) | `rtl/axi4lite_arbiter.sv` |
| Per-agent `config_db` scoped paths | `tb/top/tb_top_multi.sv` |
| Multiple `virtual` vif handles in multi vseqr | `tb/env/axi4lite_multi_env_pkg.sv:axi4lite_multi_vseqr` |

### UVM

| Feature | File : class |
|---|---|
| `uvm_object_utils_begin/end` | `tb/cfg/axi4lite_cfg_pkg.sv:axi4lite_agent_cfg` |
| `uvm_field_*` macros | `tb/cfg/axi4lite_cfg_pkg.sv`, `tb/agents/axi4lite_agent_pkg.sv:seq_item` |
| `uvm_component_utils` | all component classes |
| `config_db::set/get` | `tb/top/tb_top.sv`, `tb/tests/axi4lite_test_pkg.sv`, `tb/agents/axi4lite_agent_pkg.sv` |
| Config object pattern | `tb/cfg/axi4lite_cfg_pkg.sv:axi4lite_agent_cfg` |
| Factory `type_id::create` | throughout |
| Factory `set_type_override` | `tb/tests/axi4lite_test_pkg.sv:axi4lite_override_test` |
| Factory `print(1)` | `tb/tests/axi4lite_test_pkg.sv:end_of_elaboration_phase` |
| `get_type()` | `tb/tests/axi4lite_test_pkg.sv:256` |
| `uvm_report_catcher` | `tb/env/axi4lite_env_pkg.sv:axi4lite_report_catcher` |
| `uvm_report_cb::add` | `tb/tests/axi4lite_test_pkg.sv:52` |
| `uvm_callback` base | `tb/agents/axi4lite_agent_pkg.sv:axi4lite_drv_cbs` |
| `uvm_register_cb` | `tb/agents/axi4lite_agent_pkg.sv:108` |
| `uvm_do_callbacks` | `tb/agents/axi4lite_agent_pkg.sv:132,142` |
| `uvm_callbacks::add` | `tb/tests/axi4lite_test_pkg.sv:285` |
| `uvm_driver #(REQ,RSP)` | `tb/agents/axi4lite_agent_pkg.sv:106` |
| `item_done(rsp)` (response) | `tb/agents/axi4lite_agent_pkg.sv:145` |
| `get_response()` | `tb/sequences/axi4lite_seq_lib_pkg.sv:37,86` |
| `uvm_analysis_imp_decl(_actual/_expected)` | `tb/env/axi4lite_sb_pkg.sv:9–10` |
| `uvm_analysis_imp_actual` / `_expected` | `tb/env/axi4lite_sb_pkg.sv:axi4lite_checker` |
| `uvm_comparer` (custom `show_max`) | `tb/env/axi4lite_sb_pkg.sv:axi4lite_seq_item_cmp` |
| Nested `uvm_env` | `tb/env/axi4lite_sb_pkg.sv:axi4lite_sb_env` |
| `uvm_subscriber` (predictor) | `tb/env/axi4lite_sb_pkg.sv:axi4lite_predictor` |
| `uvm_subscriber` (coverage) | `tb/env/axi4lite_env_pkg.sv:axi4lite_coverage` |
| `uvm_subscriber` (SLA monitor) | `tb/env/axi4lite_env_pkg.sv:axi4lite_perf_monitor` |
| `uvm_sequence_library` | `tb/sequences/axi4lite_seq_lib_pkg.sv:axi4lite_seq_library` |
| `uvm_add_to_seq_lib` | `tb/sequences/axi4lite_seq_lib_pkg.sv` (package scope) |
| `UVM_SEQ_LIB_RAND` selection mode | `tb/tests/axi4lite_test_pkg.sv:axi4lite_lib_test` |
| `uvm_reg_predictor` | `tb/env/axi4lite_env_pkg.sv:axi4lite_env.build_phase` |
| `print_topology()` | `tb/env/axi4lite_env_pkg.sv:start_of_simulation_phase` |
| `uvm_reg`, `uvm_reg_field` | `tb/ral/axi4lite_ral_pkg.sv` |
| `uvm_reg_block`, `uvm_reg_map` | `tb/ral/axi4lite_ral_pkg.sv:axi4lite_reg_block` |
| `uvm_reg_adapter` | `tb/ral/axi4lite_ral_pkg.sv:axi4lite_reg_adapter` |
| `reg2bus` / `bus2reg` | `tb/ral/axi4lite_ral_pkg.sv:139,150` |
| `supports_byte_enable`, `provides_responses` | `tb/ral/axi4lite_ral_pkg.sv:134–135` |
| `get_mirrored_value()` | `tb/sequences/axi4lite_seq_lib_pkg.sv:201` |
| `uvm_reg_hw_reset_seq` | `tb/tests/axi4lite_test_pkg.sv:207` |
| `uvm_reg_bit_bash_seq` | `tb/tests/axi4lite_test_pkg.sv:212` |
| `UVM_CVR_ALL` (reg coverage enable) | `tb/ral/axi4lite_ral_pkg.sv:axi4lite_reg_block.new()` |
| `uvm_reg.sample()` override | `tb/ral/axi4lite_ral_pkg.sv:axi4lite_reg0` |
| Per-register covergroup (`with function sample`) | `tb/ral/axi4lite_ral_pkg.sv:axi4lite_reg0.reg0_cg` |
| `add_hdl_path_slice` | `tb/ral/axi4lite_ral_pkg.sv:axi4lite_reg_block.build()` |
| `UVM_FRONTDOOR` / `UVM_BACKDOOR` | `tb/sequences/axi4lite_seq_lib_pkg.sv:axi4lite_backdoor_seq` |
| `poke()` / `peek()` | `tb/sequences/axi4lite_seq_lib_pkg.sv:axi4lite_backdoor_seq` |
| `uvm_reg_field` virtual method override (`post_read`) | `tb/ral/axi4lite_ral_pkg.sv:axi4lite_w1c_rc_field` |
| Virtual sequencer | `tb/env/axi4lite_env_pkg.sv:axi4lite_vsequencer` |
| `uvm_declare_p_sequencer` | `tb/sequences/axi4lite_seq_lib_pkg.sv:221` |
| `uvm_event_pool::get_global` | `tb/sequences/axi4lite_seq_lib_pkg.sv`, `tb/tests/axi4lite_test_pkg.sv` |
| `begin_tr` / `end_tr` | `tb/agents/axi4lite_agent_pkg.sv:monitor_writes, monitor_reads` |
| `uvm_event.trigger(data)` / `wait_trigger_data` | `tb/agents/axi4lite_agent_pkg.sv` → `tb/tests/axi4lite_test_pkg.sv:axi4lite_recording_test` |
| `uvm_barrier` | `tb/sequences/axi4lite_seq_lib_pkg.sv:248,262–267`; `tb/env/axi4lite_multi_env_pkg.sv:axi4lite_interleave_vseq` |
| Sequencer `lock/unlock` | `tb/sequences/axi4lite_seq_lib_pkg.sv:166,173` |
| `uvm_do_with` | `tb/sequences/axi4lite_seq_lib_pkg.sv:60–65,84` |
| `uvm_create` + `uvm_send` | `tb/sequences/axi4lite_seq_lib_pkg.sv:21–27,31–38` |
| `raise_objection` with message | `tb/tests/axi4lite_test_pkg.sv` (all tests) |
| Phases used: build, connect, end_of_elab, start_of_sim, run, extract, report | throughout |
| Multiple active agents + passive agent (`UVM_PASSIVE`) | `tb/env/axi4lite_multi_env_pkg.sv:axi4lite_multi_env` |
| `uvm_declare_p_sequencer` (multi vseqr) | `tb/env/axi4lite_multi_env_pkg.sv:axi4lite_interleave_vseq` |
| Nested multi-env (`uvm_env` composition) | `tb/env/axi4lite_multi_env_pkg.sv:axi4lite_multi_env` |
