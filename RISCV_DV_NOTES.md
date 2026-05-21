# RISC-V Verification Methodology Notes

Context for SiFive interview. This repo verifies an AXI4-Lite peripheral
— a SoC-side artifact — and does not contain a RISC-V core. These notes
document how I would approach RISC-V core / core-complex verification
using the open-source RISC-V DV ecosystem that SiFive (and most of the
RISC-V industry) builds on.

## The four open-source pillars

| Tool | Purpose | Origin |
|---|---|---|
| **RISCV-DV** | UVM-based instruction stream generator | Google, now CHIPS Alliance |
| **Spike** | RISC-V Instruction Set Simulator (ISS) — the golden reference | UC Berkeley |
| **riscv-arch-test** | ISA compliance test suite | RISC-V International |
| **Forrest** | SiFive's own test suite (mostly internal; some public bits) | SiFive |

A typical core-level UVM testbench wires these together: RISCV-DV
generates a constrained-random program, the DUT executes it, Spike
executes it, and a comparator checks that the DUT's retire stream
matches Spike's cycle by instruction.

## RISCV-DV in one diagram

```
   RISCV-DV (UVM)
       │  generates  ▼
   .S asm  ──►  GCC  ──►  ELF + .hex
                              │
                              ├──► Spike ──►  spike trace (golden)
                              │
                              └──►  DUT  ──►  retire stream (RVFI)
                                              │
                                          comparator
                                              │
                                         pass / fail
```

Key knobs in `riscv_instr_pkg.sv` (the generator config):

- `instr_cnt` — number of instructions per program
- `riscv_instr_name_t enabled_instr` — ISA subset (RV32I, M, A, F, D, C, V, etc.)
- `enable_floating_point`, `enable_vector_extension`
- `num_of_sub_program` — call-graph depth
- `enable_interrupt`, `enable_illegal_instr` — exception coverage
- `boot_mode` — m/s/u, vectored vs direct trap handler
- `pmp_cfg` — physical memory protection
- `mstatus`, `mtvec` initialization

The generator emits parameterizable corner cases: load-use hazards,
branch-on-equal-on-same-register, CSR writes from M-mode, illegal CSR
access from U-mode, etc.

## Lockstep co-simulation pattern

The DUT and Spike each produce a stream of `(pc, instr, retire_data,
exception_info)` tuples. A comparator (often called a "step-and-compare"
or "trace comparator") consumes both streams and flags the first
divergence.

Two common interfaces between DUT and comparator:

- **RVFI** (RISC-V Formal Interface) — a publicly-specified port set
  that exposes retire info per instruction. SiFive cores and most
  open-source cores support it.
- **Custom retire bus** — vendor-specific equivalent; common in
  production cores where RVFI would add too many ports.

The comparator is typically a UVM scoreboard with two analysis exports
(one per source). It cannot use a simple in-order comparator because
exceptions, interrupts, and speculative execution can reorder; instead
it uses PC-tagged comparison and tolerates known re-execution patterns.

## What `riscv-arch-test` adds

RISCV-DV gives you depth (millions of random instructions); arch-test
gives you breadth (every architectural corner the ratified ISA mandates).
Each test is a deterministic asm program that exercises one feature
(e.g., `add-01.S`, `srai-01.S`, `csrrw-01.S`) and checks the architectural
state against a signature.

Most companies run arch-test as a quick "is this build broken" gate, then
let RISCV-DV regress overnight at scale (10k+ seeds across all enabled
extensions).

## Where the AXI4-Lite work in this repo fits

A RISC-V SoC has:

- One or more cores (RVFI port for DV)
- Cache hierarchy / coherence fabric (TileLink TL-C inside SiFive)
- Peripheral fabric (TileLink TL-UL / TL-UH, often bridged to AXI4-Lite
  for third-party IP — exactly what this repo's bridge models)
- Boot ROM, CLINT (timer + IPI), PLIC (external interrupts), debug
  module, JTAG

Peripheral verification (this repo) and core verification (RISCV-DV +
Spike) are largely separable. They meet at the bus boundary: a core test
that does a `lw` from a peripheral address exercises both halves at once,
and a coverage cross between "core instruction" × "peripheral response
type" is a useful integration coverage point.

## Coverage closure at the core level

Functional coverage targets at the core level go well beyond what a
peripheral TB covers:

- **Pipeline coverage** — issue-to-retire scenarios per pipeline stage,
  forwarding paths exercised, hazard combinations
- **ISA coverage** — every instruction × every legal operand category
  (zero / max / sign-boundary / random) × every privilege mode allowed
  to execute it
- **Exception coverage** — every trap cause × every instruction that can
  cause it × every privilege mode × interrupt-during-instruction
- **CSR coverage** — every CSR × every access pattern (RW / WS / WC) ×
  every privilege mode (legal/illegal)
- **PMP / virtual memory** — every PMP region overlap, every page-table
  walk depth, every TLB hit/miss pattern

RISCV-DV generates programs that target each of these; closure is
mechanical (regress for more seeds) until you hit the long-tail holes
that need directed corner sequences — same pattern as `axi4lite_coverage_test`
in this repo, just at a larger scale.

## Debug visibility

Production RISC-V DV environments usually log per-instruction:

- Architectural register file delta
- Memory operations (address, size, data)
- CSR writes
- Exception/interrupt events

Spike emits this trace natively (`-l --log-commits`). The DUT exposes the
same via RVFI or a custom trace port. The two logs are diffed at runtime
or post-processed for debug. Waveforms are the second resort — only
opened when the trace diff doesn't pinpoint the bug.

## Formal at the core level

SiFive uses JasperGold extensively. Common formal targets for a RISC-V
core:

- **Decoder correctness** — every legal encoding maps to the right
  pipeline control; every illegal encoding raises ILLEGAL_INSTR
- **CSR access control** — every CSR can only be read/written from the
  appropriate privilege mode
- **PMP enforcement** — no load/store crosses a PMP boundary into
  forbidden region
- **End-to-end equivalence** — register-transfer model of the DUT
  matches a high-level Chisel model (Diplomacy emits formal-friendly
  Verilog from Chisel)

The repo's `axi4lite_yosys_props.sv` + SymbiYosys flow is the small-scale
analogue: ghost-state invariants, master-side assumptions, bounded
liveness via counter form, k-induction with documented gaps. Same
methodology, much smaller surface.

## My ramp plan for SiFive (the interview answer)

1. **Weeks 1–2:** Read the relevant core's spec + Diplomacy graph; run
   the existing RISCV-DV regression and trace a few failures end-to-end.
2. **Weeks 2–4:** Pick up an open bug in the queue — likely something
   small in coverage closure or a flaky test — to learn the tooling.
3. **Month 2:** Take ownership of one verification component
   (e.g., a TLM monitor for a particular bus boundary, or coverage for
   a specific ISA extension).
4. **Month 3+:** Larger contributions — formal proofs for a new feature,
   integration TB for a new IP block, or a new directed test family.

The transferable skills from this AXI4-Lite work: UVM architecture,
RAL, coverage-driven verification, formal flows, multi-master / multi-clock
considerations, bus-protocol literacy. The gap is RISC-V-specific
methodology — covered by reading + the first few weeks of hands-on work.
