# Bugs Found by This TB

Three real bugs caught during development, with the stimulus that
triggered them, the check that fired, the root cause, and the fix. All
three are in the git history; commit hashes link to the actual changes.

These are the "tell me about a bug you found" stories for the interview.

---

## Bug #1 — REG3 RC vs W1C race in the same cycle

**Commit:** `be5105f` — *fix: deterministic monitor ordering, REG3 priority, and Verilator compatibility*

**Stimulus.** A write to REG3 (W1C) and a read of REG3 (RC) launched
back-to-back so that the DUT sees AW+W and AR fire on the same clock
edge. Constructed in `tb/top/rtl_simul_tb.sv` as a deterministic
two-process drive — easier to reason about than relying on randomized
collision.

**What fired.** Predictor and DUT disagreed on REG3's post-cycle value.
Predictor expected the W1C write to clear the targeted bits, leaving the
rest. The DUT's `reg3` register was actually `'0` (everything cleared).
Caught by `axi4lite_checker`'s pair-match assertion comparing predicted
vs actual.

**Root cause.** The DUT had separate `if` branches for "RC fires" and
"W1C fires" without explicit priority. Synthesis arbitrated based on
ordering in the always_ff, which was implementation-defined and changed
between iverilog and Xcelium. The spec was also ambiguous — the README
didn't state what happens when both fire.

**Fix.** RTL: gave RC ultimate priority (`reading_reg3 ? '0 : W1C
update`). README updated to state the policy explicitly. The predictor
now matches.

**Why this matters.** The bug was simulator-dependent: iverilog gave
one answer, Xcelium another. Without a deterministic test that pinned
down the collision and a third-party reference (the predictor), the
divergence would only surface as flaky regression failures across
toolchains — exactly the class of bug that wastes weeks of debug time.

---

## Bug #2 — OOB read aliasing into valid registers

**Commit:** `63dd822` — *fix: OOB read aliasing + review corrections*

**Stimulus.** Read from address `0x10` (one word past REG3, which lives
at `0x0C`). In `axi4lite_oob_read_seq`.

**What fired.** Predictor expected SLVERR with `rdata == 0`. DUT
returned OKAY with `rdata == 0xDEAD_BEEF` (REG2's reset value). The
scoreboard flagged both response-code mismatch and data mismatch.

**Root cause.** The DUT's read path checked `araddr[31:4] == 0` to
detect in-range, but then the register-select used only `araddr[3:2]`,
which wrapped: `0x10[3:2] = 2'b00` selects REG0, `0x14[3:2] = 2'b01`
selects REG1, etc. So `0x18[3:2] = 2'b10` selected REG2 and returned
its reset value. The OOB check was present but not actually gating the
read result.

**Fix.** RTL: read path now gates on `araddr[31:4] == 0` before
returning data. Out-of-range read returns `rdata = 0` and
`rresp = SLVERR`. Matches the existing write-path policy. Test
`axi4lite_oob_read_seq` upgraded to `uvm_error` on any non-SLVERR
response, not just data mismatch.

**Why this matters.** This is the classic address-decode bug: the
top-bits check is performed but the lower bits feed the mux regardless.
A typical core would never read past the peripheral's intended range,
so this would survive ISA-level testing forever — but a single rogue
load (from a buggy boot-loader, a debug agent, or a misconfigured DMA)
would silently return REG2's value as if it were a real read. Bug
caught at the protocol layer where it belongs.

---

## Bug #3 — Non-deterministic monitor ordering breaks scoreboard pair-match

**Commit:** `be5105f` — same as Bug #1

**Stimulus.** Mixed read and write traffic where a read and write to
the same register completed on the same cycle (different addresses; no
collision at the DUT). The DUT processes the read FIRST (returns OLD
value) and then commits the write — this is the documented
read-before-write priority.

**What fired.** Scoreboard's in-order pair-match failed intermittently
under different simulator seeds. The actual stream from the monitor had
the write and read interleaved in different orders depending on which
forked process the scheduler ran first.

**Root cause.** The original monitor had `collect_writes` and
`collect_reads` as two independent forked threads, each calling
`ap.write(item)` as soon as a B or R handshake completed. The order in
which the analysis port saw the two items was determined by simulator
scheduling — non-deterministic and not aligned with DUT semantics.

**Fix.** Monitor refactored to use a single `publish_transactions` task
fed by per-channel mailboxes. The publisher dequeues with explicit
priority: read items first (matching DUT's read-before-write rule),
then writes. Order on the analysis port is now deterministic and
matches DUT behavior.

**Why this matters.** The classic "fork two parallel collectors → race
in the scoreboard" mistake. Common enough that it's worth catching once
and remembering. The lesson: if the DUT has a documented ordering
guarantee, the monitor must enforce the same ordering on its output
stream — don't rely on simulator scheduling. The cheatsheet entry for
`mailbox #(T)` references this exact refactor.

---

## What the TB *didn't* catch (yet) — honest gaps

For the interview I'd be candid about what hasn't been exercised:

- **Long-burst stress.** Tests run thousands of transactions but not
  millions. Bugs that surface only under prolonged stress (e.g., a
  counter that overflows after 2^N transactions) wouldn't appear.
- **Real silicon timing.** No CDC, no PVT corners, no SDF
  back-annotation. Functional only.
- **Power.** No UPF or low-power testing.
- **Security side-channels.** Not modeled.

All of these are appropriate next steps for the same RTL in a real
project — but out of scope for a single-block interview prep TB.
