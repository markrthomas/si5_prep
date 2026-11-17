# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repo is

Interview-prep / portfolio repo: an AXI4-Lite slave DUT plus a TileLink TL-UL → AXI4-Lite bridge, each with a full UVM testbench, SVA, and a SymbiYosys formal flow. Primary target simulator is **Cadence Xcelium (`xrun`)**; Questa/VCS filelists exist; Verilator + iverilog are the no-license RTL-check paths. README.md has the canonical feature inventory — when something seems "off scope", check there before assuming it's missing.

## Build / run cheat sheet

All commands work from the repo root (top Makefile delegates to `sim/Makefile`). Override the default test with `TEST=<class>`, seed with `SEED=<n>`, waveform with `WAVES=1`.

| Goal | Command |
|---|---|
| RTL lint+sim with auto-detected tool | `make rtl_test` (or `RTLTOOL=verilator` / `RTLTOOL=iverilog`) |
| Both Verilator lint AND iverilog sim | `make rtl_check` |
| AXI UVM smoke (Xcelium) | `make sim` |
| Specific AXI UVM test | `make sim TEST=axi4lite_rand_test SEED=42` |
| Full AXI regression (18 tests) | `make regression` |
| `rand_test` across N seeds | `make rand_regress N=10` |
| Xcelium with waves | `make waves TEST=axi4lite_stress_test` |
| Multi-initiator (uses `tb_top_multi`) | `make multi_test` |
| Xcelium coverage report | `make cov_report` |
| AXI formal — Verilator lint of props | `make formal_check` |
| AXI formal — SymbiYosys bmc + cover | `make formal_prove` |
| AXI formal — SymbiYosys bmc + cover + k-induction | `make formal_prove_all` |
| Arbiter fairness — SymbiYosys bmc + cover | `make arbiter_formal_all` |
| TL-UL bridge lint | `make tl_lint` |
| TL-UL smoke (iverilog) | `make tl_smoke` |
| TL-UL smoke (Verilator `--binary`) | `make tl_smoke_vlt` |
| TL-UL formal bmc + cover + k-induction | `make tl_formal_all` |
| TL-UL formal at MO=1 (smaller proof) | `make tl_formal_mo1` |
| TL-UL UVM smoke (Xcelium) | `make tl_uvm` |
| TL-UL UVM regression (5 tests) | `make tl_uvm_regress` (override single test with `TL_TEST=<class>`) |
| iverilog smoke + FST wave | `make iverilog_waves` then `gtkwave rtl_smoke.fst` |
| License-free random test (iverilog) | `make iverilog_rand [SEED=<n>] [NTXN=<n>]` — `tb/top/rtl_rand_tb.sv` |
| Random test + FST + GTKWave | `make wave` (fresh seed each run; `SEED=<n>` replays) — layout `sim/rtl_rand.gtkw` |
| Clean everything | `make clean` |

CI (`.github/workflows/rtl-checks.yml`) only runs `make rtl_test RTLTOOL=iverilog` and `make tl_smoke` — i.e. only the license-free paths. Anything Xcelium/Questa/VCS-only must be verified locally.

## Architecture

Two largely independent verification stacks live side-by-side. They share the AXI4-Lite slave DUT but otherwise have separate filelists, top modules, packages, and Makefile targets.

### AXI4-Lite stack
- **DUT** `rtl/axi4lite_slave.sv` — 4-register slave, two FSMs (WS/RS), single `always_ff`. SLVERR on out-of-range (`awaddr[31:4] != 0`). REG3 is W1C+RC with read-priority on simultaneous access.
- **Property modules** are split by tool:
  - `axi4lite_slave_sva.sv` — bound via `tb_top` for simulation.
  - `axi4lite_formal_props.sv` — JasperGold/VC Formal target (`assume` + `assert`); lint-only via `make formal_check`.
  - `axi4lite_yosys_props.sv` + `formal/axi4lite_bind_yosys.sv` — SymbiYosys / yosys-slang target (immediate-assert subset only). All three tasks (bmc, cover, prove) pass; `prove` is full k-induction.
  - `axi4lite_arbiter_props.sv` + `formal/arbiter_bind_yosys.sv` — fairness/no-starvation proof on the round-robin arbiter (`formal/arbiter.sby`, bmc + cover; per-master wait counters bounded by `FAIRNESS_BOUND` under an assumed bounded slave transaction time).
- **TB** `tb/` is canonical UVM hierarchy: `cfg → agents → ral → env (sb + env + multi_env) → sequences → tests`. Tops:
  - `tb_top.sv` — single-agent, SVA bind, DPI import, config_db wiring.
  - `tb_top_multi.sv` — §2.10 multi-initiator: two agents + round-robin `axi4lite_arbiter` + passive monitor (uses `xrun_multi.f`).
  - `rtl_smoke_tb.sv` — non-UVM smoke TB used by Verilator/iverilog RTL flows.
- **Scoreboard split** (`axi4lite_sb_pkg.sv`): `uvm_subscriber` predictor (SV shadow model) + `uvm_scoreboard` checker, joined by a TLM FIFO, wrapped in a nested `uvm_env` (`axi4lite_sb_env`).
- **DPI** `dpi/axi4lite_dpi.c` — C golden model imported via DPI-C; Xcelium links it from the command line, Questa/VCS rules build it as a `.so`.

### TileLink TL-UL stack
- **Bridge** `rtl/tilelink_ul_to_axi4lite.sv` — converts TL-UL (A/D channels) to AXI4-Lite. Per-source FIFOs for request/response, issuer FSM serializes AW+W and waits for B before accepting the next A beat. Single-source bridges are FIFO; multi-source uses source-indexed response buffer.
- **Properties** `rtl/tilelink_ul_props.sv` — Verilator-lintable, bound to bridge via `formal/tilelink_bind_yosys.sv` for SymbiYosys. `formal/tilelink.sby` runs bmc + cover + prove (k-induction) at the production `MAX_OUTSTANDING=2`; `formal/tilelink_mo1.sby` is the same proof at MO=1 (smaller state, faster). The strengthening invariants (n_inflight equation, FSM ↔ AXI master decode, FIFO ptr ↔ count consistency) live in the props module.
- **TB** parallel structure to AXI stack: `tilelink_cfg_pkg`, `tilelink_agent_pkg`, `tilelink_env_pkg`, `tilelink_seq_lib_pkg`, `tilelink_test_pkg`, top `tb_top_tilelink.sv`. Filelist: `xrun_tilelink.f`. Standalone non-UVM smoke at `tb/top/tilelink_smoke_tb.sv`.
- TL-UL has only A and D channels; **per-source** (not per-ID) ordering is the key spec difference vs AXI — see `TILELINK_NOTES.md`.

### Formal flow
- Tool: SymbiYosys via oss-cad-suite, using the **yosys-slang frontend** (stock yosys read_verilog rejects `bind` and most SVA). Each DUT has its own `.sby` (`formal/axi4lite.sby`, `formal/tilelink.sby`) defining bmc/cover/prove tasks.
- The split between simulator-bound SVA, JasperGold-targeted props, and yosys-slang-friendly props is intentional — do not collapse them. Yosys-slang doesn't accept full SVA; JasperGold doesn't need `bind`; the simulator path uses `bind` from `tb_top`.

## Conventions that aren't obvious from reading any single file

- **Filelist ordering matters.** Packages must appear before consumers; TB top (which holds the `bind` statement) is always last. See `sim/xrun.f` and `sim/xrun_tilelink.f`.
- **Test selection** is via `+UVM_TESTNAME=<class>`, set by the Makefile from `TEST=` / `TL_TEST=`. Default tests live in `axi4lite_test_pkg.sv` / `tilelink_test_pkg.sv`.
- **Seeded RNG**: `SEED=` is forwarded as `-svseed`. Use `make rand_regress N=10` for sweep.
- **Coverage data** is written to `xcelium.d/cov_work`; HTML via `make cov_report` (Xcelium `imc`).
- **`make clean` is comprehensive** — it removes work dirs for all four sims plus all formal output trees (`formal/{axi4lite,tilelink}_{bmc,cover,prove}`). Don't `rm -rf` formal subdirs manually; let `make clean` handle it.
- **Status of work in progress:** uncommitted files for the TileLink UVM TB are present (see `git status`); the formal flow's TL-UL piece (`formal/tilelink/`, `tilelink.sby`, `tilelink_bind_yosys.sv`) is newer than the most recent commit.

## Companion docs

- `README.md` — feature inventory (UVM/SV demonstrated, test list, register map).
- `PLAN.md` — the enhancement plan that drove this TB; sections are numbered (§2.10 = multi-initiator) and referenced from code/comments.
- `TILELINK_NOTES.md` — TL spec primer; the right place to look before changing the bridge.
- `BUGS_FOUND.md` / `COVERAGE_NOTES.md` / `RISCV_DV_NOTES.md` / `SIFIVE_PLAN.md` / `TB_README.md` / `CHEATSHEET.md` — narrative / interview-context docs, not authoritative for code.

## UVM on open-source Verilator — TODO (blocked)

A license-free UVM-on-Verilator port (like the sibling bridge repos: a
`.../vlt` Makefile + a GitHub Actions workflow that builds Verilator 5.050 +
installs **z3** for `randomize()`, then lint + a `--binary` smoke) is planned
but **blocked** on Verilator-incompatible source. See the "OSS Verilator UVM
port" task in `PLAN.md` for the specific blockers and the exact recipe.

## Agent swarms (repo notes)
The swarm itself is the shared kit described in the block below; this repo's profile is `.claude/swarm.env`
(envs: `sim tl_smoke tl_uvm`; gate: `make regress`; RTL in `rtl/`; no cross-check target). There is no random regression yet:
`RR_STATUS=bootstrap`, so the first Swarm B run builds `make rr-build/rr/rr-triage/rr-replay` under `tb/random/`
(rr-bootstrap skill) and opens a PR for it.

<!-- swarm-kit:begin (managed by markrthomas/dv-swarm-kit sync.sh — edit the kit, not this block) -->
## Agent swarms, run targets and tokens (swarm-kit)

This repo carries the shared **DV swarm kit** (`markrthomas/dv-swarm-kit`, version in `.claude/swarm-kit.version`).
Its repo-specific settings are **`.claude/swarm.env`** (`make swarm-profile` prints them); everything else in the
kit is identical across repos — change it in the kit and re-sync, never fork it here.

- **Swarm A** — end-to-end re-verification: `make swarm` (`docker/swarm-task.md`; swarm-manager + one
  dv-env-tester per `DV_ENVS` entry + infra-agent + dv-runner).
- **Swarm B** — random regression: `make swarm-rr` (`docker/rr-swarm-task.md`; rr-manager + rr-runner / rr-triage /
  rr-debugger / rr-test-author). With `RR_STATUS=bootstrap` it first builds `make rr-build/rr/rr-triage/rr-replay`
  (the `rr-bootstrap` skill), then flips the flag to `present`.
- **Plan-driven swarm** — write `docs/SWARM_PLAN.md` with front-matter `status: ready` and push it to `main`
  (`.github/workflows/plan-swarm.yml` runs `docker/plan-swarm-task.md`; reset to `status: draft` after it lands).
- Model provider: `SWARM_MODEL_PROVIDER=anthropic` (default) or `kimi` (`docker/provider-env.sh`; kimi sends repo
  contents to Moonshot - never for proprietary IP). One-off headless task: `docker/entrypoint.sh agent "<task>"`.
- Status board: `make board`; workers report via `python3 tools/swarm/board.py` (the `board-report` skill).
- Heavy targets (`HEAVY_TARGETS`) run one at a time: `make heavy T=<target>`. Headless Bash is limited to
  `.claude/settings.json`. `make swarm-dry` shows what a swarm run would execute; `make swarm-kit-check` checks drift.

Doctrine (all agents): verify every claim against a real artifact ("no artifact = not verified"); never weaken or skip
a checker to get green; a skip is "not run", not a pass; keep the RTL assertion-free; DUT behaviour changes are the
owner's call (write them up, don't merge them); branches `swarm/<date>-<topic>`; never push to `main`, never force-push.
Return findings as verdict + evidence (file:line / command + 3-10 line excerpt) + next step — no log dumps.

**Where it runs** (same image everywhere: the Dockerfile `tools` stage, plus the repo for `full`):
| where | how | credentials |
|---|---|---|
| GitHub Actions | Actions → **swarm** → Run workflow (task: Swarm A or B) | repo secret `CLAUDE_CODE_OAUTH_TOKEN` |
| Codespaces | open a Codespace (`.devcontainer/`), then `make swarm`, `make swarm-rr` or `make batch` | Codespaces secret `CLAUDE_CODE_OAUTH_TOKEN`; `GITHUB_TOKEN` is injected |
| Railway | batch service built from `railway.toml` (`docker/Dockerfile.railway` = CI's public `dv-tools:tools-main` toolchain + the repo; on demand: Redeploy, or a non-docs push); swarm service: start command `docker/entrypoint.sh swarm [--task docker/rr-swarm-task.md]` | service variables `CLAUDE_CODE_OAUTH_TOKEN` (swarm only) and `GITHUB_TOKEN` (fine-grained PAT: this repo, Contents read+write) |

Batch results go to the `metrics-data` branch (`runs/<UTC>-<sha>/`), never to `main`: automatically on Railway
(when `GITHUB_TOKEN` is set), elsewhere only with `PUBLISH_METRICS=1`. Tokens live only in
GitHub/Codespaces/Railway secret stores — never in the repo, the image, a log or a chat.
<!-- swarm-kit:end -->
