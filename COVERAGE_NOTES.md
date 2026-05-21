# Coverage Closure — What the CDV Loop Actually Targets

The `axi4lite_coverage_test` runs a CDV loop that re-runs random
stimulus until `$get_coverage()` clears 90% or 20 iterations elapse.
This document names the specific holes that loop is built to close
and explains why purely random stimulus reaches some quickly and
others not at all.

## The covergroup

`axi4lite_cg` in `tb/env/axi4lite_env_pkg.sv:233` defines 8 coverpoints
and 3 crosses:

| Coverpoint  | What it samples | Bins of interest |
|---|---|---|
| `cp_access` | UVM_WRITE vs UVM_READ | both — trivial |
| `cp_addr`   | which register (REG0–3) | 4 — easy under random |
| `cp_strb`   | byte-lane combination | `byte0..byte3` (one-hot) + `mixed` |
| `cp_resp`   | OKAY vs SLVERR | `slverr` needs OOB stimulus |
| `cp_delay`  | inject_delay buckets | `zero`, `low`, `high` |
| `cp_aw_w_gap` | cycles between AW and W | `same_cycle`, `one`, `two_four`, `five_plus` |
| `cp_latency` | end-to-end latency bucket | `fast`, `medium`, `slow` |
| `cx_access_addr`, `cx_wr_strb`, `cx_resp_addr` | 2-way crosses |

## What random stimulus alone reaches

Under `axi4lite_rand_test` (50 random transactions, randcase 2:1
write:read), these are reached easily:

- `cp_access` — trivial (both directions stimulated)
- `cp_addr` — REG0/1/2/3 all reached within a few seeds
- `cp_strb.full` — all writes use 4'hF by default, so this fills first
- `cp_resp.okay` — every in-range access
- `cx_access_addr` — 8/8 bins reach within a couple of seeds
- `cp_latency.fast` — the DUT is single-outstanding and shallow

## The holes random stimulus misses, and how they get closed

### Hole 1 — `cp_strb.byte0..byte3` (single-byte strobes)

The default seq_item randomization treats `strb` as a uniform 4-bit
value subject to `strb != 4'h0` on writes. That means each of the 15
non-zero patterns has ~6.7% probability, but the four one-hot
patterns are individually rare and the `byte3` bin specifically
sees ~3 occurrences in 50 transactions on average — often zero on a
given seed.

**Closed by:** `axi4lite_strb_cycler` (in `axi4lite_seq_lib_pkg.sv`)
uses `randc` instead of `rand`. `randc` cycles through every value in
the domain before repeating, so 15 calls guarantees all 15 non-zero
patterns — and the four one-hot bins fill in exactly one batch. This
is why `axi4lite_strb_test` exists as a focused test rather than relying
on the rand loop to backfill.

### Hole 2 — `cp_resp.slverr` and `cx_resp_addr` slverr bins

`cp_addr` only has bins for REG0–3 (addresses 0x0–0xC), so a seq_item
constrained to `addr inside {0, 4, 8, C}` can never produce SLVERR. To
fill the slverr bin you must drive an out-of-range address, which the
base seq_item's constraint forbids.

**Closed by:** the `err_seq_item` subclass (in `axi4lite_corner_seqs_pkg.sv`)
*removes* the address-range constraint via class extension and adds
its own constraint forcing OOB. The factory override mechanism in
`axi4lite_override_test` swaps the base type for the err type, so the
existing rand_seq starts producing OOB traffic without any sequence-side
changes. Hits `cp_resp.slverr` and the four `cx_resp_addr.*_slverr`
crosses in one batch.

### Hole 3 — `cp_aw_w_gap.two_four` and `.five_plus`

The default driver fires AW and W simultaneously, so every transaction
hits `cp_aw_w_gap.same_cycle`. The `one` bin is rare random noise. The
`two_four` and `five_plus` bins are unreachable by default driver behavior
— stimulus has to deliberately stagger the two channels.

**Closed by:** `axi4lite_aw_before_w_seq` and `axi4lite_w_before_aw_seq`
(in `axi4lite_corner_seqs_pkg.sv`) drive AW and W in separate
sub-tasks with parametrized `inject_delay` cycles between them. Running
both with delays in `{0, 1, 3, 8}` covers all four `cp_aw_w_gap` bins
deterministically. Also exercises the DUT's `WS_AW` and `WS_W` FSM
states which the simultaneous case skips entirely.

### Hole 4 — `cp_latency.slow`

Random stimulus produces fast transactions because the DUT is shallow.
The `slow` bucket (>200 ns) requires back-pressure on B or R to delay
completion past 200 ns.

**Closed by:** `axi4lite_backpressure_test` sets
`cfg.bready_mode = BP_NEVER_READY` with `bp_deassert_cycles = 20`.
Every B handshake takes 20+ cycles past the bvalid assertion, pushing
latency into the `slow` bucket. The same `BP_RANDOM` mode generates
`cp_delay.high` traffic.

## How the loop drives closure

`axi4lite_coverage_test` (in `tb/tests/axi4lite_test_pkg.sv`) runs a
`do...while` of randomized batches calling `$get_coverage()` after each.
On any given run it typically hits ~60% on the first batch (the easy
bins), then plateaus until directed corner sequences fire — that
plateau is the signal that random alone is exhausted.

Three improvements to the loop that would land it closer to 100%:

1. **Hole-aware re-seeding.** Inspect `option.weight` per coverpoint
   after each batch and bias the next batch toward sequences that
   target the unfilled bins. (Today the loop is uniform across
   batches.)
2. **Cross-bin priority.** Crosses dominate the percentage because they
   have more bins than the simple points. Weighting the loop by
   *cross* contribution would push it past 90% faster.
3. **Stop on plateau, not on iteration.** If three batches in a row
   move coverage by less than 1%, bail out and report which bins are
   still empty — gives the engineer actionable hole-list output
   instead of a brute-force timeout.

## Bins this TB *cannot* cover

- **`cp_aw_w_gap.five_plus`** is borderline. The DUT's TIMEOUT_NS bound
  and SVA liveness property `b_response_arrives` together cap the AW
  to W gap at ~32 cycles, but the cover bin definition `[5:$]` admits
  any value ≥5. Realistic stimulus rarely goes past 8.
- **Latency `slow` with OKAY response.** Back-pressure produces slow
  latency, but back-pressure tests also drive valid addresses, so
  `slow ∩ slverr` is unreachable without an extra cross.
- **`cp_resp.slverr` for reads from REG2.** REG2 is RO with reset
  `0xDEAD_BEEF`; writes are ignored (OKAY), reads return data (OKAY).
  The only way to get SLVERR on the REG2 line of `cx_resp_addr` is an
  OOB read into a REG2-aliased address, which the (now-fixed) OOB
  range check prevents — exactly as intended.

The last point is itself a coverage-as-documentation observation: a
permanently-empty bin in a coverage matrix is a *good* property if the
DUT spec says that combination is impossible. Listing them explicitly
prevents future engineers from chasing them as "missing coverage."
