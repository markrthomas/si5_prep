# Top-level Makefile — delegates to sim/Makefile for all targets.
# RTL tool selection: RTLTOOL=verilator (default) or RTLTOOL=iverilog
#
# Quick-start:
#   make rtl_test              # lint/simulate RTL with auto-detected tool
#   make rtl_test RTLTOOL=iverilog
#   make sim TEST=axi4lite_smoke_test
#   make regression

SIMDIR := sim

# ── RTL tool selection ──────────────────────────────────────────────────────
# Default to Verilator; fall back to iverilog if Verilator is not on PATH.
ifeq ($(RTLTOOL),iverilog)
    RTL_TARGET := iverilog_sim
else ifeq ($(RTLTOOL),verilator)
    RTL_TARGET := verilator_check
else
    # Auto-detect: prefer Verilator
    ifneq ($(shell command -v verilator 2>/dev/null),)
        RTL_TARGET := verilator_check
        RTLTOOL    := verilator
    else ifneq ($(shell command -v iverilog 2>/dev/null),)
        RTL_TARGET := iverilog_sim
        RTLTOOL    := iverilog
    else
        RTL_TARGET := _no_rtl_tool
        RTLTOOL    := none
    endif
endif

# Pass through only variables explicitly set by the caller. Passing TEST=
# would override sim/Makefile's defaults with empty values.
SIM_VARS = $(foreach v,TEST SEED WAVES N TIMEOUT NTXN,$(if $($(v)),$(v)=$($(v))))

.PHONY: all rtl_test rtl_check sim \
        regression rand_regress waves iverilog_waves iverilog_rand wave \
        formal_check formal_prove formal_prove_all \
        arbiter_formal_bmc arbiter_formal_cover arbiter_formal_all \
        tl_smoke tl_smoke_vlt tl_lint tl_props_check \
        tl_formal_prove tl_formal_cover tl_formal_kinduct tl_formal_all tl_formal_mo1 \
        tl_uvm tl_uvm_regress \
        multi_test cov_report sva_lint \
        lint regress coverage formal ci stress _iverilog_sim \
        clean help _no_rtl_tool

# ── Default ─────────────────────────────────────────────────────────────────
all: help

# ── RTL test (Verilator lint or iverilog compile+sim) ───────────────────────
rtl_test: _rtl_tool_banner
	$(MAKE) -C $(SIMDIR) $(RTL_TARGET) $(SIM_VARS)

_rtl_tool_banner:
	@echo "==> RTL check with: $(RTLTOOL)  (target: $(RTL_TARGET))"
	@echo "    Override with: make rtl_test RTLTOOL=verilator|iverilog"

_no_rtl_tool:
	@echo "ERROR: Neither verilator nor iverilog found on PATH." >&2
	@echo "       Install one or set RTLTOOL=verilator|iverilog" >&2
	@exit 1

# Both Verilator lint AND iverilog compile+run (mirrors sim/rtl_check)
rtl_check:
	$(MAKE) -C $(SIMDIR) rtl_check $(SIM_VARS)

# ── Formal lint ─────────────────────────────────────────────────────────────
formal_check:
	$(MAKE) -C $(SIMDIR) formal_check $(SIM_VARS)

# ── Formal proof (SymbiYosys / oss-cad-suite) ───────────────────────────────
formal_prove:
	$(MAKE) -C $(SIMDIR) formal_prove $(SIM_VARS)

formal_prove_all:
	$(MAKE) -C $(SIMDIR) formal_prove_all $(SIM_VARS)

# ── Arbiter fairness proof (SymbiYosys, bmc + cover) ────────────────────────
arbiter_formal_bmc:
	$(MAKE) -C $(SIMDIR) arbiter_formal_bmc $(SIM_VARS)

arbiter_formal_cover:
	$(MAKE) -C $(SIMDIR) arbiter_formal_cover $(SIM_VARS)

arbiter_formal_all:
	$(MAKE) -C $(SIMDIR) arbiter_formal_all $(SIM_VARS)

# ── TileLink TL-UL bridge ───────────────────────────────────────────────────
tl_smoke:
	$(MAKE) -C $(SIMDIR) tl_smoke $(SIM_VARS)

tl_smoke_vlt:
	$(MAKE) -C $(SIMDIR) tl_smoke_vlt $(SIM_VARS)

tl_lint:
	$(MAKE) -C $(SIMDIR) tl_lint $(SIM_VARS)

tl_props_check:
	$(MAKE) -C $(SIMDIR) tl_props_check $(SIM_VARS)

tl_formal_prove:
	$(MAKE) -C $(SIMDIR) tl_formal_prove $(SIM_VARS)

tl_formal_cover:
	$(MAKE) -C $(SIMDIR) tl_formal_cover $(SIM_VARS)

tl_formal_kinduct:
	$(MAKE) -C $(SIMDIR) tl_formal_kinduct $(SIM_VARS)

tl_formal_all:
	$(MAKE) -C $(SIMDIR) tl_formal_all $(SIM_VARS)

tl_formal_mo1:
	$(MAKE) -C $(SIMDIR) tl_formal_mo1 $(SIM_VARS)

# TL-UL UVM testbench (requires Xcelium / Questa / VCS).
# Override the test with TL_TEST=tilelink_<class>; defaults to smoke.
tl_uvm:
	$(MAKE) -C $(SIMDIR) tl_uvm $(if $(TL_TEST),TL_TEST=$(TL_TEST)) $(SIM_VARS)

tl_uvm_regress:
	$(MAKE) -C $(SIMDIR) tl_uvm_regress $(SIM_VARS)

# ── UVM simulation (requires Xcelium / Questa / VCS) ────────────────────────
sim:
	@if command -v xrun >/dev/null 2>&1; then \
		$(MAKE) -C $(SIMDIR) xcelium $(SIM_VARS); \
	else \
		echo "[SIM] xrun not found; running the license-free RTL smoke instead (UVM bench needs Xcelium)"; \
		$(MAKE) rtl_test; \
	fi

regression:
	$(MAKE) -C $(SIMDIR) regression $(SIM_VARS)

rand_regress:
	$(MAKE) -C $(SIMDIR) rand_regress $(SIM_VARS)

waves:
	$(MAKE) -C $(SIMDIR) waves $(SIM_VARS)

iverilog_waves:
	$(MAKE) -C $(SIMDIR) iverilog_waves $(SIM_VARS)

iverilog_rand:
	$(MAKE) -C $(SIMDIR) iverilog_rand $(SIM_VARS)

wave:
	$(MAKE) -C $(SIMDIR) wave $(SIM_VARS)

multi_test:
	$(MAKE) -C $(SIMDIR) multi_test $(SIM_VARS)

cov_report:
	$(MAKE) -C $(SIMDIR) cov_report $(SIM_VARS)

# ── SVA linter (Python, stdlib only) ────────────────────────────────────────
SVA_LINT_FILES := \
    rtl/axi4lite_slave_sva.sv \
    rtl/axi4lite_formal_props.sv \
    rtl/tilelink_ul_props.sv \
    rtl/axi4lite_yosys_props.sv

sva_lint:
	python3 tools/sva_lint.py $(SVA_LINT_FILES)

# ── Standard DV targets (DV_STANDARDS.md) ──────────────────────────────────
# License-free only: the Xcelium/Questa/VCS UVM flow stays under sim /
# regression / rand_regress.
lint:
	$(MAKE) -C $(SIMDIR) verilator_check $(SIM_VARS)
	$(MAKE) -C $(SIMDIR) tl_lint $(SIM_VARS)

_iverilog_sim:
	$(MAKE) -C $(SIMDIR) iverilog_sim $(SIM_VARS)

regress: lint _iverilog_sim tl_smoke
	@echo "[REGRESS] lint + iverilog smoke + TL-UL smoke PASSED"

coverage:
	@echo "[COVERAGE] n/a without a licensed simulator: 'make cov_report' needs Xcelium (see COVERAGE_NOTES.md)"

formal:
	@if command -v sby >/dev/null 2>&1; then \
		$(MAKE) formal_check formal_prove_all arbiter_formal_all tl_formal_all; \
	else \
		echo "[FORMAL] sby not found; install SymbiYosys (OSS CAD Suite) to run formal"; \
	fi

ci: regress coverage formal
	@echo "[CI] regress + coverage + formal done"

stress: iverilog_rand

# ── Clean ────────────────────────────────────────────────────────────────────
clean:
	$(MAKE) -C $(SIMDIR) clean

# ── Help ─────────────────────────────────────────────────────────────────────
help:
	@echo "============================================================"
	@echo " AXI4-Lite UVM TB — top-level Makefile"
	@echo "============================================================"
	@echo " Standard targets (license-free; see DV_STANDARDS.md):"
	@echo "   lint               Verilator lint of AXI4-Lite + TL-UL RTL"
	@echo "   sim                Xcelium UVM run if xrun is on PATH, else license-free RTL smoke"
	@echo "   regress            lint + iverilog smoke + TL-UL smoke (fast gate)"
	@echo "   coverage           n/a stub (cov_report needs Xcelium)"
	@echo "   formal             SymbiYosys proofs (stub message if sby is absent)"
	@echo "   ci                 regress + coverage + formal"
	@echo "   stress             iverilog constrained-random test (SEED=<n> NTXN=<n>)"
	@echo ""
	@echo " RTL checks (no simulator license needed):"
	@echo "   rtl_test           Lint/sim with auto-detected tool ($(RTLTOOL))"
	@echo "   rtl_test RTLTOOL=verilator   Force Verilator lint"
	@echo "   rtl_test RTLTOOL=iverilog    Force iverilog compile + smoke sim"
	@echo "   rtl_check          Both Verilator lint AND iverilog sim"
	@echo "   iverilog_waves     iverilog smoke sim + FST waveform (gtkwave rtl_smoke.fst)"
	@echo "   iverilog_rand      license-free constrained-random test (SEED=<n> NTXN=<n>)"
	@echo "   wave               iverilog_rand w/ fresh random seed + FST, open in GTKWave"
	@echo "   formal_check       Verilator lint of rtl/axi4lite_formal_props.sv"
	@echo "   formal_prove       SymbiYosys bmc + cover (oss-cad-suite required)"
	@echo "   formal_prove_all   bmc + cover + k-induction (all passing)"
	@echo "   arbiter_formal_all bmc + cover of arbiter fairness (no-starvation)"
	@echo "   tl_smoke           iverilog compile + run of TL-UL → AXI4-Lite smoke TB"
	@echo "   tl_smoke_vlt       Verilator --binary build + run of the same smoke TB"
	@echo "   tl_lint            Verilator lint of TL-UL bridge"
	@echo "   tl_props_check     Verilator lint of TL-UL SVA property module"
	@echo "   tl_formal_cover    SymbiYosys cover (reachability witnesses)"
	@echo "   tl_formal_prove    SymbiYosys BMC for the TL-UL bridge"
	@echo "   tl_formal_all      cover + BMC together"
	@echo "   sva_lint           Python SVA style/correctness linter (tools/sva_lint.py)"
	@echo ""
	@echo " UVM simulations (requires Xcelium / Questa / VCS license):"
	@echo "   sim                Xcelium run (TEST=$(TEST)  SEED=$(SEED))"
	@echo "   multi_test         §2.10 multi-initiator (arbiter + 2 agents)"
	@echo "   regression         All 18 tests, one seed"
	@echo "   rand_regress       rand_test across N seeds (default N=5)"
	@echo "   tl_uvm             TL-UL UVM smoke (override with TL_TEST=<class>)"
	@echo "   tl_uvm_regress     5-test TL-UL UVM regression (smoke/rand/multisrc/denied/bp)"
	@echo "   waves              Xcelium with waveform dump"
	@echo "   cov_report         Generate HTML coverage report"
	@echo ""
	@echo " Variables:"
	@echo "   RTLTOOL=verilator|iverilog   RTL tool for rtl_test"
	@echo "   TEST=<classname>             UVM test (default: axi4lite_smoke_test)"
	@echo "   SEED=<n>                     Random seed (default: 1)"
	@echo "   WAVES=1                      Enable waveform dump"
	@echo "   N=<n>                        Seeds for rand_regress"
	@echo "   TIMEOUT=<ns>                 Sim timeout in ns"
	@echo ""
	@echo " Clean:"
	@echo "   clean              Remove all build artifacts"
	@echo "============================================================"
	@echo "  swarm      Swarm A (verification) via Claude Code; swarm-rr = Swarm B (random regression); swarm-dry = show the command"
	@echo "  batch      the Railway batch (docker/entrypoint.sh ci); board = swarm status; heavy T=<t> = one heavy target at a time"
	@echo "  swarm-profile / swarm-kit-check   print .claude/swarm.env / check kit drift (shared kit: markrthomas/dv-swarm-kit)"

# shared swarm/infra targets (markrthomas/dv-swarm-kit)
include swarm.mk
