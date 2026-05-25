# SiFive DV Interview — Enhancement Plan

**Date:** 2026-05-21
**Premise:** PLAN.md (§2.1–§2.10) is complete: 18 UVM tests, multi-master arbiter,
formal-ready properties, CDV loop, performance SLA, recording, RAL with backdoor.
The TB framework is interview-grade for a generic AMBA slave. This plan focuses
the repo on **SiFive-specific positioning** — TileLink, formal proofs that
actually run, and RISC-V verification context — plus the polish that separates
"complete framework" from "interview-ready story."

## What this plan does NOT do

- Add more UVM features. We're past the point where another callback hook or
  comparator class adds depth.
- Touch the existing AXI4-Lite slave RTL. It is stable and the bugs caught by
  the TB (commits `63dd822`, `be5105f`) are part of the story.
- Try to stand up a full RISC-V core. Scope-inappropriate; methodology notes
  are the deliverable.

## Tier 1 — SiFive-specific, must-have

### T1.1 TileLink content
SiFive invented TileLink. An interviewer will ask. Two deliverables:

- **`TILELINK_NOTES.md`** — channel model (A/B/C/D/E), TL-UL vs TL-UH vs TL-C,
  source-based ordering, comparison with AXI (no separate AW/W, sink-tagged
  responses), where coherence fits (probe/grant on B/C).
- **`rtl/tilelink_ul_to_axi4lite.sv`** — TL-UL slave port that bridges to the
  existing AXI4-Lite slave. FSM: IDLE → AXI_OUTSTANDING → D_RESP. Single
  outstanding request keeps it tractable; demonstrates I can read the spec.
- **`tb/interfaces/tilelink_ul_if.sv`** — interface with A and D channels.
- **`tb/top/tilelink_smoke_tb.sv`** — non-UVM smoke that drives Get/PutFull/
  PutPartial through the bridge, observes data correctness end-to-end. Runs
  under iverilog and verilator-lint clean.

Why not a full UVM agent? The existing UVM env is complete; bolting a second
protocol agent into it would be a much larger lift with marginal incremental
demo value over the smoke TB.

### T1.2 Real formal flow (not just lint) — ✓ DONE (commit a0c9e4d)
`make formal_check` still runs Verilator lint on `axi4lite_formal_props.sv`
(the JasperGold/VC Formal target). `make formal_prove` / `formal_prove_all`
now run real model checking through SymbiYosys + yosys-slang, against a
separate property module `rtl/axi4lite_yosys_props.sv`.

- **Why two property modules.** yosys-slang only accepts the immediate-assert
  SVA subset and chokes on `property`/`assert property`/most concurrent SVA
  in `axi4lite_formal_props.sv`. The yosys-flavoured module restates the
  same intent in clocked `always_ff` blocks with `assume`/`assert`. The
  JasperGold module is still the right artifact for that toolchain — it's
  not redundant, it's tool-specific.
- **`formal/axi4lite.sby`** — three tasks: `bmc` (depth 20), `cover`
  (depth 20), `prove` (k-induction). Depth 20 clears the bounded-liveness
  horizons (TIMEOUT=32, PERF_BOUND=8). All three pass in ~5 s each.
- **k-induction strengthening.** The DUT doesn't expose enough state for
  spec-only properties to be inductive. The yosys property module adds
  per-FSM-state invariants (awready/wready/bvalid/rvalid per state),
  ghost-address ties (q_wr_addr ↔ wr_addr_lat in WS_AW),
  handshake-seen-flag ties (aw_seen/w_seen per state), and perf-counter
  pinning (wr_perf_active ⇒ WS_RESP ∧ cnt==0). Comment blocks at the
  assertion sites document why each ladder rung is needed.

oss-cad-suite is installed (`yosys`, `sby` at `/home/markt/oss-cad-suite/bin/`),
so this runs locally with no license dependency.

### Tier 1 follow-ups (unlocked by T1.2)

#### T1.4 TL-UL bridge k-induction — ✓ DONE
`formal/tilelink.sby` now runs bmc + cover + prove (k-induction) at the
production `MAX_OUTSTANDING=2`. The MO=1 variant lives at
`formal/tilelink_mo1.sby` as a smaller proof for documentation
(`-G MAX_OUTSTANDING=1` on the slang command). Both converge in seconds.

Strengthening shape (`rtl/tilelink_ul_props.sv`):
- **n_inflight equation** — `n_inflight == req_count + iss_busy + resp_count`,
  computed in a widened intermediate (`SUM_W = INFL_W+2`) so the 1-bit
  operands at MO=1 don't truncate the sum. This single equation is what
  makes the in-flight bound inductive.
- **Pointer/count consistency** — at MO=1, all FIFO ptrs == 0; at MO=2
  (`PTR_W=1`, exact-fit), `(wr_ptr ^ rd_ptr) == count[0]` (ptrs equal
  when empty or full, differ on count==1). Larger MO would need a
  `(wr - rd) mod MO` formulation; documented as out of scope.
- **FSM ↔ AXI master output ties** — awvalid/wvalid/arvalid/bready/rready
  are direct decodes of `iss_state`; re-asserting that decode rules out
  inductive states where outputs contradict the FSM.
- **FSM ↔ cur_opcode ties** — Put-flavoured states (I_AW_W..I_B_WAIT)
  imply cur_opcode is a Put; Get-flavoured states (I_AR..I_R_WAIT) imply
  cur_opcode is Get (with the denied-request bypass exception).
- **d_valid ↔ resp_count** — d_valid is structurally derived but
  re-asserted as ground truth for the props.

Internal signals routed through the bind: `iss_state`, `req_count`,
`resp_count`, all four FIFO pointers, `cur_opcode`, `cur_pre_denied`.

Targets — `make tl_formal_all` (bmc + cover + prove at MO=2),
`make tl_formal_mo1` (MO=1 variant), `make tl_formal_kinduct` (just the
prove task).

#### T1.5 Arbiter fairness — ✓ DONE
`rtl/axi4lite_arbiter_props.sv` bound into `axi4lite_arbiter`; bmc + cover
under `formal/arbiter.sby`. Demonstrates a different flavour of formal
property (fairness/no-starvation) from the protocol-conformance work in
T1.2.

- **Fairness counter per master** — increments while the master is
  requesting (AW or AR valid) but `eff_grant` points to the other side;
  resets on grant. The assertion bounds the counter at `FAIRNESS_BOUND=24`.
- **Bounded-transaction-time assumption** — `busy_cnt < TRANSACTION_BOUND`
  (16). Abstracts both slave latency and granted-master W-after-AW into a
  single bound; without it a stalled slave could starve the other master
  arbitrarily.
- **Sanity invariants** — mutual exclusion on per-channel handshakes,
  grant locked while busy, `eff_grant == grant` while busy.
- **Cover points** — both-masters-contending, grant flips both directions,
  non-trivial waits (`wait_cnt >= FAIRNESS_BOUND/2`). All 9 cover points
  reached, confirming the assumptions don't vacuously model the arbiter.
- **Targets** — `make arbiter_formal_all` (bmc + cover; ~3 s).
- **Why bmc-only** — proving the fairness counter bound by k-induction
  would need invariants tying `busy_cnt` and `m_wait_cnt` together across
  the FSM-style arbiter state; left as a future exercise.

#### T1.6 Register-content properties
Today the scoreboard checks REG0/REG1 read-after-write and REG3 W1C+RC
semantics. Lifting those into the yosys property module makes them
tool-independent silicon-level checks. Lower priority: simulation coverage
is good and the formal version mostly demonstrates breadth.

### T1.3 RISC-V verification methodology notes
**`RISCV_DV_NOTES.md`** — one-pager on the RISC-V DV ecosystem:
RISCV-DV instruction stream generation, Spike as golden ISS, lockstep
co-simulation, riscv-arch-test compliance, how core-level TBs are structured
(retire-stream comparison, deterministic replay, hwconfig.json). Frames the
existing AXI4-Lite work as "the SoC-side verification I'd contribute while
ramping on core-side methodology."

## Tier 2 — Sharpen the existing story

### T2.1 Bug-finding chronicles
**`BUGS_FOUND.md`** — three real bugs this TB caught, drawn from actual commits:

| Bug | Caught by | Commit |
|---|---|---|
| REG3 RC vs W1C race in same cycle | `rtl_simul_tb` empirical comparison | `be5105f` |
| OOB read aliasing into REG0..REG3 | predictor expected SLVERR, DUT returned data | `63dd822` |
| Monitor non-deterministic ordering | scoreboard pair-matching failure | `be5105f` |

Each entry: stimulus that triggered it, which check fired, root cause, fix.
DV interviews always ask "tell me about a bug." This gives three with names.

### T2.2 Coverage closure narrative
Append a "Coverage closure" section to `TB_README.md` (or new
`COVERAGE_NOTES.md`) calling out 3–4 specific holes and the directed sequences
that closed them. The CDV loop is currently mechanical; this gives it a story.

### T2.3 Constraint solver inline notes
Add brief comments where `solve...before` and `dist` constraints live,
explaining the solver conflict each one resolves. Three-line comment blocks,
not essays. Targets:
- `axi4lite_seq_item` (`solve access before addr`)
- `axi4lite_proto_err_cbs` (`dist` constraint on `err_type`)

## Tier 3 — Hygiene (do alongside, not as a phase)

- Delete `rtl/.axi4lite_slave_sva.sv.swp` (stale, pid 27765 long gone).
- Wire formal into `.github/workflows/rtl-checks.yml`:
  - `make formal_prove_all` (~15 s; bmc + cover + k-induction).
  - `make tl_formal_all` (~10 s; bmc + cover only until T1.4 lands).
  - The real lift is installing/caching oss-cad-suite in CI — the Makefile
    glue is already done. `tl_smoke` is already in CI.

## Execution order

```
 1. plan doc + cleanup           ✓ done
 2. TileLink notes               ✓ done
 3. TL-UL bridge RTL + interface ✓ done
 4. TL-UL smoke TB + Makefile    ✓ done
 5. SymbiYosys formal flow       ✓ done (bmc/cover/prove all pass — commit a0c9e4d)
 6. RISC-V notes                 ✓ done
 7. Bug chronicles               ✓ done
 8. Coverage narrative + constraint comments  ✓ done
 9. CI wiring (smoke only)       ✓ done — tl_smoke + rtl_test in CI

10. TL-UL k-induction            ✓ done — commit forthcoming
11. Arbiter fairness             ✓ done — commit 8d1ba93
12. CI wiring (formal)           (T3 — needs oss-cad-suite in CI)
```

Steps 1–9 form the deliverable "story." Steps 10–12 are the follow-ups
unlocked by step 5 landing; each is a separately commitable unit.

## Out of scope (deliberate)

- TL-UH burst handling — TL-UL is enough to demonstrate channel literacy.
- TL-C cache coherence — would require multi-master coherent fabric; way out of
  scope. Cover in the notes instead.
- Spike integration — methodology notes only; actual ISS lockstep is a multi-day
  project.
- AXI4 full (bursts, IDs) — different protocol; not the bottleneck for interview
  positioning.
