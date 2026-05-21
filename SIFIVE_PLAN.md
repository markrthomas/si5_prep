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

### T1.2 Real formal flow (not just lint)
Today `make formal_check` runs Verilator lint on `axi4lite_formal_props.sv`.
That's table stakes. Upgrade to actual bounded model checking:

- **`formal/axi4lite.sby`** — SymbiYosys config running `prove` mode on the
  existing formal property module. Document chosen induction depth and why.
- **`make formal_prove`** — top-level target invoking sby.
- Properties already have `assume` (master obligations) / `assert` (DUT
  obligations). Verify they actually prove and surface any holes.

oss-cad-suite is installed (`yosys`, `sby` confirmed at `/home/markt/oss-cad-suite/bin/`),
so this runs locally with no license dependency.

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
- Wire `make tl_smoke` and `make formal_prove` into
  `.github/workflows/rtl-checks.yml`.

## Execution order

```
1. plan doc + cleanup           [this commit]
2. TileLink notes               [docs first; informs RTL naming]
3. TL-UL bridge RTL + interface
4. TL-UL smoke TB + Makefile
5. SymbiYosys formal flow
6. RISC-V notes
7. Bug chronicles
8. Coverage narrative + constraint comments
9. CI wiring
```

Each step is one commit. Steps 2–5 are the SiFive-differentiating ones; if
time runs out, 6–9 are still valuable but shed-able.

## Out of scope (deliberate)

- TL-UH burst handling — TL-UL is enough to demonstrate channel literacy.
- TL-C cache coherence — would require multi-master coherent fabric; way out of
  scope. Cover in the notes instead.
- Spike integration — methodology notes only; actual ISS lockstep is a multi-day
  project.
- AXI4 full (bursts, IDs) — different protocol; not the bottleneck for interview
  positioning.
