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
SIM_VARS = $(foreach v,TEST SEED WAVES N TIMEOUT,$(if $($(v)),$(v)=$($(v))))

.PHONY: all rtl_test rtl_check sim \
        regression rand_regress waves iverilog_waves \
        formal_check formal_prove formal_prove_all tl_smoke tl_lint \
        multi_test cov_report \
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

# ── TileLink TL-UL bridge ───────────────────────────────────────────────────
tl_smoke:
	$(MAKE) -C $(SIMDIR) tl_smoke $(SIM_VARS)

tl_lint:
	$(MAKE) -C $(SIMDIR) tl_lint $(SIM_VARS)

# ── UVM simulation (requires Xcelium / Questa / VCS) ────────────────────────
sim:
	$(MAKE) -C $(SIMDIR) xcelium $(SIM_VARS)

regression:
	$(MAKE) -C $(SIMDIR) regression $(SIM_VARS)

rand_regress:
	$(MAKE) -C $(SIMDIR) rand_regress $(SIM_VARS)

waves:
	$(MAKE) -C $(SIMDIR) waves $(SIM_VARS)

iverilog_waves:
	$(MAKE) -C $(SIMDIR) iverilog_waves $(SIM_VARS)

multi_test:
	$(MAKE) -C $(SIMDIR) multi_test $(SIM_VARS)

cov_report:
	$(MAKE) -C $(SIMDIR) cov_report $(SIM_VARS)

# ── Clean ────────────────────────────────────────────────────────────────────
clean:
	$(MAKE) -C $(SIMDIR) clean

# ── Help ─────────────────────────────────────────────────────────────────────
help:
	@echo "============================================================"
	@echo " AXI4-Lite UVM TB — top-level Makefile"
	@echo "============================================================"
	@echo " RTL checks (no simulator license needed):"
	@echo "   rtl_test           Lint/sim with auto-detected tool ($(RTLTOOL))"
	@echo "   rtl_test RTLTOOL=verilator   Force Verilator lint"
	@echo "   rtl_test RTLTOOL=iverilog    Force iverilog compile + smoke sim"
	@echo "   rtl_check          Both Verilator lint AND iverilog sim"
	@echo "   iverilog_waves     iverilog smoke sim + FST waveform (gtkwave rtl_smoke.fst)"
	@echo "   formal_check       Verilator lint of rtl/axi4lite_formal_props.sv"
	@echo "   formal_prove       SymbiYosys bmc + cover (oss-cad-suite required)"
	@echo "   formal_prove_all   bmc + cover + k-induction (partial)"
	@echo "   tl_smoke           iverilog compile + run of TL-UL → AXI4-Lite smoke TB"
	@echo "   tl_lint            Verilator lint of TL-UL bridge"
	@echo ""
	@echo " UVM simulations (requires Xcelium / Questa / VCS license):"
	@echo "   sim                Xcelium run (TEST=$(TEST)  SEED=$(SEED))"
	@echo "   multi_test         §2.10 multi-initiator (arbiter + 2 agents)"
	@echo "   regression         All 18 tests, one seed"
	@echo "   rand_regress       rand_test across N seeds (default N=5)"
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
