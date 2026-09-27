# ======================================================================
# AXI4-Lite slave UVM TB — multi-simulator Makefile
# Primary: Xcelium (xrun)   Alt: Questa (vlog/vsim), VCS (vlogan/vcs)
# RTL checks: Verilator, iverilog
# ======================================================================

# ---- Tool paths (override from environment if needed) ----------------
XRUN      ?= xrun
VLOG      ?= vlog
VSIM      ?= vsim
VLOGAN    ?= vlogan
VCS_BIN   ?= vcs
VERILATOR ?= verilator
IVERILOG  ?= iverilog
VVP       ?= vvp
GCC       ?= gcc

# ---- Test & seed selection -------------------------------------------
TEST      ?= axi4lite_smoke_test
SEED      ?= 1
WAVES     ?= 0
N         ?= 5           # seeds for rand_regress
TIMEOUT   ?= 5000000     # ns

# ---- Xcelium flags ---------------------------------------------------
XRUN_FLAGS := \
    -sv \
    -uvm \
    -uvmhome CDNS-1.2 \
    -timescale 1ns/1ps \
    -access +rwc \
    -top tb_top \
    -svseed $(SEED) \
    -xmlibdirname xcelium.d \
    -define XCELIUM \
    -coverage all \
    -covoverwrite \
    -covfile coverage.ccf

UVM_FLAGS  := \
    +UVM_TESTNAME=$(TEST) \
    +UVM_VERBOSITY=UVM_MEDIUM \
    +TIMEOUT_NS=$(TIMEOUT)

ifeq ($(WAVES),1)
UVM_FLAGS += +WAVES
endif

# DPI: xrun links C files automatically when listed on command line
DPI_SRC := ../dpi/axi4lite_dpi.c

# ---- Questa flags ----------------------------------------------------
QUESTA_WORK  := questa_work
VLOG_FLAGS   := -sv -uvm -timescale 1ns/1ps -suppress 2583
VSIM_FLAGS   := -uvm -sv_lib ../dpi/axi4lite_dpi \
                +UVM_TESTNAME=$(TEST) +UVM_VERBOSITY=UVM_MEDIUM \
                +TIMEOUT_NS=$(TIMEOUT) \
                -do "run -all; quit -f"
ifeq ($(WAVES),1)
VSIM_FLAGS   += +WAVES
endif

# ---- VCS flags -------------------------------------------------------
VCS_FLAGS    := -full64 -sverilog -ntb_opts uvm-1.2 \
                -timescale=1ns/1ps -CFLAGS "-I$(VCS_HOME)/include"
SIMV_FLAGS   := +UVM_TESTNAME=$(TEST) +UVM_VERBOSITY=UVM_MEDIUM \
                +TIMEOUT_NS=$(TIMEOUT)

# ---- RTL check flags -------------------------------------------------
VLT_FLAGS    := --lint-only --sv --timing --Wall \
                -Wno-UNUSED -Wno-DECLFILENAME

.PHONY: all xcelium questa vcs \
        waves regression rand_regress \
        verilator_check iverilog_check iverilog_sim iverilog_waves iverilog_rand wave \
        formal_check formal_prove formal_prove_all \
        arbiter_formal_bmc arbiter_formal_cover arbiter_formal_all \
        tl_smoke tl_smoke_vlt tl_lint tl_props_check \
        tl_formal_prove tl_formal_cover tl_formal_kinduct tl_formal_all tl_formal_mo1 \
        tl_uvm tl_uvm_regress \
        multi_test cov_report clean help

all: xcelium

# ==================================================================== #
# XCELIUM (primary)                                                     #
# ==================================================================== #
xcelium:
	$(XRUN) $(XRUN_FLAGS) $(DPI_SRC) -f xrun.f $(UVM_FLAGS) \
	    -l $(TEST)_$(SEED).log

waves:
	$(MAKE) xcelium WAVES=1

regression:
	$(MAKE) xcelium TEST=axi4lite_smoke_test         SEED=$(SEED)
	$(MAKE) xcelium TEST=axi4lite_oob_test           SEED=$(SEED)
	$(MAKE) xcelium TEST=axi4lite_rand_test          SEED=$(SEED)
	$(MAKE) xcelium TEST=axi4lite_ro_test            SEED=$(SEED)
	$(MAKE) xcelium TEST=axi4lite_w1c_test           SEED=$(SEED)
	$(MAKE) xcelium TEST=axi4lite_strb_test          SEED=$(SEED)
	$(MAKE) xcelium TEST=axi4lite_ral_test           SEED=$(SEED)
	$(MAKE) xcelium TEST=axi4lite_stress_test        SEED=$(SEED)
	$(MAKE) xcelium TEST=axi4lite_callback_test      SEED=$(SEED)
	$(MAKE) xcelium TEST=axi4lite_priority_test      SEED=$(SEED)
	$(MAKE) xcelium TEST=axi4lite_coverage_test      SEED=$(SEED)
	$(MAKE) xcelium TEST=axi4lite_perf_test          SEED=$(SEED)
	$(MAKE) xcelium TEST=axi4lite_lib_test           SEED=$(SEED)
	$(MAKE) xcelium TEST=axi4lite_backpressure_test  SEED=$(SEED)
	$(MAKE) xcelium TEST=axi4lite_proto_err_test     SEED=$(SEED)
	$(MAKE) xcelium TEST=axi4lite_backdoor_test      SEED=$(SEED)
	$(MAKE) xcelium TEST=axi4lite_reset_test         SEED=$(SEED)
	$(MAKE) xcelium TEST=axi4lite_recording_test     SEED=$(SEED)

rand_regress:
	@for s in $(shell seq 1 $(N)); do \
	    $(MAKE) xcelium TEST=axi4lite_rand_test SEED=$$s || exit 1; \
	done

cov_report:
	imc -load xcelium.d/cov_work -execcmd "report -metrics all -out cov_report.html"

# ==================================================================== #
# QUESTA                                                                #
# ==================================================================== #
questa: questa_compile questa_sim

questa_compile:
	mkdir -p $(QUESTA_WORK)
	$(VLOG) -work $(QUESTA_WORK) $(VLOG_FLAGS) -f questa.f
	$(GCC) -shared -fPIC -o ../dpi/axi4lite_dpi.so ../dpi/axi4lite_dpi.c \
	    $$($(VLOG) -q +define+QUESTA -f questa.f 2>/dev/null | grep -- -I | head -1 || echo "")

questa_sim:
	$(VSIM) -work $(QUESTA_WORK) $(VSIM_FLAGS) tb_top \
	    -l questa_$(TEST)_$(SEED).log

# ==================================================================== #
# VCS                                                                   #
# ==================================================================== #
vcs: vcs_compile vcs_sim

vcs_compile:
	$(VLOGAN) $(VCS_FLAGS) -f vcs.f
	$(GCC) -shared -fPIC -o ../dpi/axi4lite_dpi.so ../dpi/axi4lite_dpi.c \
	    -I$(VCS_HOME)/include
	$(VCS_BIN) $(VCS_FLAGS) -o simv tb_top ../dpi/axi4lite_dpi.so

vcs_sim:
	./simv $(SIMV_FLAGS) -l vcs_$(TEST)_$(SEED).log

# ==================================================================== #
# RTL CHECKS                                                            #
# ==================================================================== #

# Verilator: static lint + synthesizability check on RTL only
verilator_check:
	$(VERILATOR) $(VLT_FLAGS) ../rtl/axi4lite_slave.sv
	$(VERILATOR) $(VLT_FLAGS) ../rtl/axi4lite_arbiter.sv
	@echo "Verilator lint: PASSED"

# iverilog: compile RTL + smoke TB (no UVM) and run simulation
iverilog_check:
	$(IVERILOG) -g2012 -Wall \
	    -o ../rtl_smoke.vvp \
	    ../rtl/axi4lite_slave.sv \
	    ../tb/top/rtl_smoke_tb.sv
	@echo "iverilog compile: PASSED"

iverilog_sim: iverilog_check
	$(VVP) ../rtl_smoke.vvp
	@echo "iverilog simulation complete"

iverilog_waves:
	$(IVERILOG) -g2012 -Wall -DWAVES \
	    -o ../rtl_smoke.vvp \
	    ../rtl/axi4lite_slave.sv \
	    ../tb/top/rtl_smoke_tb.sv
	@echo "iverilog compile: PASSED"
	$(VVP) ../rtl_smoke.vvp
	vcd2fst rtl_smoke.vcd ../rtl_smoke.fst && rm -f rtl_smoke.vcd
	@echo "Waveform written to rtl_smoke.fst  (open with: gtkwave ../rtl_smoke.fst)"

# License-free constrained-random test (tb/top/rtl_rand_tb.sv) — the OSS
# counterpart of axi4lite_rand_test: random R/W, addresses (incl. SLVERR),
# strobes, AW/W ordering and backpressure, scoreboarded against a register
# model. SEED/NTXN pick the run. vvp exits 0 even on $finish(1), so the
# verdict is taken from the log.
NTXN ?= 200
RAND_SRC := ../rtl/axi4lite_slave.sv ../tb/top/rtl_rand_tb.sv
iverilog_rand:
	$(IVERILOG) -g2012 -Wall -o rtl_rand.vvp $(RAND_SRC)
	$(VVP) -n rtl_rand.vvp +seed=$(SEED) +ntxn=$(NTXN) | tee rtl_rand.log
	@grep -q "RAND CHECK PASSED" rtl_rand.log

# `make wave`: one rtl_rand_tb run with a fresh random seed (SEED=<n> to
# replay), dumped to rtl_rand.fst, then opened in GTKWave with the rtl_rand.gtkw
# layout zoomed to fit (zoom_full.tcl). Waves open on a FAIL too — that is when
# you want them. No gtkwave on PATH is a clean skip after the dump.
WAVE_SEED := $(if $(filter command line environment,$(origin SEED)),$(SEED),$(shell echo $$(( $$(od -An -N4 -tu4 /dev/urandom) % 2147483646 + 1 ))))
wave:
	@echo "[WAVE] rtl_rand_tb with random seed: SEED=$(WAVE_SEED)"
	$(IVERILOG) -g2012 -Wall -DWAVES -o rtl_rand.vvp $(RAND_SRC)
	$(VVP) -n rtl_rand.vvp -fst +seed=$(WAVE_SEED) +ntxn=$(NTXN) | tee rtl_rand.log
	@if grep -q "RAND CHECK PASSED" rtl_rand.log; then echo "[WAVE] PASS (SEED=$(WAVE_SEED))"; \
	else echo "[WAVE] *** TEST FAILED (SEED=$(WAVE_SEED)) — opening waves for debug ***"; fi
	@if command -v gtkwave >/dev/null 2>&1; then \
		echo "[WAVE] opening sim/rtl_rand.fst with sim/rtl_rand.gtkw"; \
		exec gtkwave -S zoom_full.tcl rtl_rand.fst rtl_rand.gtkw; \
	else \
		echo "[WAVE] gtkwave not on PATH — dump is at sim/rtl_rand.fst (layout: sim/rtl_rand.gtkw)"; \
	fi

rtl_check: verilator_check iverilog_sim

# Multi-initiator test — separate top (tb_top_multi) + arbiter
multi_test:
	$(XRUN) $(XRUN_FLAGS) $(DPI_SRC) -f xrun_multi.f \
	    -top tb_top_multi \
	    +UVM_TESTNAME=axi4lite_multi_test \
	    +UVM_VERBOSITY=UVM_MEDIUM \
	    +TIMEOUT_NS=$(TIMEOUT) \
	    -l multi_test_$(SEED).log

# Lint formal props module (standalone, no UVM/clocking blocks)
formal_check:
	$(VERILATOR) $(VLT_FLAGS) --top-module axi4lite_formal_props ../rtl/axi4lite_slave.sv ../rtl/axi4lite_formal_props.sv
	@echo "Formal props lint: PASSED"

# SymbiYosys (oss-cad-suite: sby + yosys + slang).
#   formal_prove      — bmc + cover (fast)
#   formal_prove_all  — also runs `prove` (k-induction; passes)
formal_prove:
	cd ../formal && sby -f axi4lite.sby bmc cover

formal_prove_all:
	cd ../formal && sby -f axi4lite.sby

# SymbiYosys: fairness/no-starvation proof on the round-robin arbiter.
# bmc-only — liveness counter induction would be its own exercise.
arbiter_formal_bmc:
	cd ../formal && sby -f arbiter.sby bmc

arbiter_formal_cover:
	cd ../formal && sby -f arbiter.sby cover

arbiter_formal_all:
	cd ../formal && sby -f arbiter.sby

# ==================================================================== #
# TILELINK TL-UL BRIDGE                                                 #
# ==================================================================== #
# Verilator lint of the TL-UL → AXI4-Lite bridge
tl_lint:
	$(VERILATOR) $(VLT_FLAGS) ../rtl/tilelink_ul_to_axi4lite.sv
	@echo "TL-UL bridge lint: PASSED"

# iverilog compile + run of the TL-UL smoke TB
tl_smoke:
	$(IVERILOG) -g2012 -Wall \
	    -o ../tl_smoke.vvp \
	    ../rtl/axi4lite_slave.sv \
	    ../rtl/tilelink_ul_to_axi4lite.sv \
	    ../tb/top/tilelink_smoke_tb.sv
	$(VVP) ../tl_smoke.vvp
	@echo "TL-UL smoke: complete"

# Verilator --binary build + run of the TL-UL smoke TB.
# Provides a second tool-coverage path: Verilator's compiled SV semantics
# catch a different class of bugs than iverilog's event-driven core (e.g.
# zero-time loop hazards, unintended latches, X-propagation differences).
tl_smoke_vlt:
	$(VERILATOR) --binary -sv --timing -j 0 \
	    -Wall -Wno-UNUSED -Wno-DECLFILENAME -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC \
	    -Wno-INITIALDLY -Wno-SYNCASYNCNET -Wno-BLKSEQ -Wno-PROCASSINIT \
	    --top-module tilelink_smoke_tb \
	    --Mdir obj_dir_tl \
	    ../rtl/axi4lite_slave.sv \
	    ../rtl/tilelink_ul_to_axi4lite.sv \
	    ../tb/top/tilelink_smoke_tb.sv
	./obj_dir_tl/Vtilelink_smoke_tb
	@echo "TL-UL Verilator smoke: complete"

# Verilator lint of the standalone property module
tl_props_check:
	$(VERILATOR) $(VLT_FLAGS) --top-module tilelink_ul_props ../rtl/tilelink_ul_props.sv
	@echo "TL-UL props lint: PASSED"

# SymbiYosys: bmc, cover, and k-induction prove for the TL-UL bridge.
# Production config (MAX_OUTSTANDING=2). MO=1 variant lives separately
# at formal/tilelink_mo1.sby as a smaller proof for documentation.
tl_formal_prove:
	cd ../formal && sby -f tilelink.sby bmc

tl_formal_cover:
	cd ../formal && sby -f tilelink.sby cover

tl_formal_kinduct:
	cd ../formal && sby -f tilelink.sby prove

tl_formal_all:
	cd ../formal && sby -f tilelink.sby

tl_formal_mo1:
	cd ../formal && sby -f tilelink_mo1.sby

# ==================================================================== #
# TL-UL UVM TESTBENCH (Xcelium)                                         #
# ==================================================================== #
# Variables:
#   TL_TEST=<classname>   default: tilelink_smoke_test
#   SEED=<n>              default: $(SEED)
TL_TEST  ?= tilelink_smoke_test
TL_XFLAGS := \
    -sv -uvm -uvmhome CDNS-1.2 -timescale 1ns/1ps \
    -access +rwc -top tb_top_tilelink -svseed $(SEED) \
    -xmlibdirname xcelium_tl.d -define XCELIUM

tl_uvm:
	$(XRUN) $(TL_XFLAGS) -f xrun_tilelink.f \
	    +UVM_TESTNAME=$(TL_TEST) +UVM_VERBOSITY=UVM_MEDIUM \
	    +TIMEOUT_NS=$(TIMEOUT) -l tl_$(TL_TEST)_$(SEED).log

tl_uvm_regress:
	$(MAKE) tl_uvm TL_TEST=tilelink_smoke_test         SEED=$(SEED)
	$(MAKE) tl_uvm TL_TEST=tilelink_rand_test          SEED=$(SEED)
	$(MAKE) tl_uvm TL_TEST=tilelink_multisrc_test      SEED=$(SEED)
	$(MAKE) tl_uvm TL_TEST=tilelink_denied_test        SEED=$(SEED)
	$(MAKE) tl_uvm TL_TEST=tilelink_backpressure_test  SEED=$(SEED)

# ==================================================================== #
# CLEAN                                                                 #
# ==================================================================== #
clean:
	rm -rf xcelium.d *.shm *.log *.key *.diag INCA_libs .simvision
	rm -rf $(QUESTA_WORK) transcript *.wlf
	rm -rf simv simv.daidir csrc DVEfiles ucli.key
	rm -rf cov_report.html cov_report.xml
	rm -f ../rtl_smoke.vvp ../rtl_smoke.fst rtl_smoke.vcd ../dpi/axi4lite_dpi.so ../dpi/axi4lite_dpi.o
	rm -f ../tl_smoke.vvp tilelink_smoke.vcd ../tilelink_smoke.fst
	rm -rf obj_dir_tl xcelium_tl.d
	rm -rf ../formal/tilelink_bmc ../formal/tilelink_cover ../formal/tilelink_prove ../formal/tilelink
	rm -rf ../formal/tilelink_mo1_bmc ../formal/tilelink_mo1_cover ../formal/tilelink_mo1_prove ../formal/tilelink_mo1
	rm -rf ../formal/axi4lite_prove ../formal/axi4lite_bmc ../formal/axi4lite_cover
	rm -rf ../formal/arbiter_bmc ../formal/arbiter_cover
	rm -rf obj_dir  # verilator output

# ==================================================================== #
# HELP                                                                  #
# ==================================================================== #
help:
	@echo "============================================================"
	@echo " AXI4-Lite UVM TB — Makefile targets"
	@echo "============================================================"
	@echo " UVM simulations:"
	@echo "   xcelium        Primary: xrun (CDNS Xcelium)"
	@echo "   questa         Compile + sim with Questa"
	@echo "   vcs            Compile + sim with Synopsys VCS"
	@echo "   waves          Xcelium with waveform dump"
	@echo "   regression     All 18 tests, one seed"
	@echo "   rand_regress   rand_test across N seeds (default N=5)"
	@echo "   cov_report     Generate HTML coverage report (Xcelium)"
	@echo ""
	@echo " RTL checks (no simulator license needed):"
	@echo "   verilator_check  Lint with Verilator"
	@echo "   iverilog_check   Compile with iverilog"
	@echo "   iverilog_sim     Compile + run smoke TB"
	@echo "   iverilog_waves   Compile + run smoke TB with FST waveform dump"
	@echo "   rtl_check        Both verilator + iverilog"
	@echo "   formal_check     Verilator lint of formal props module"
	@echo "   formal_prove     SymbiYosys bmc + cover of formal props (passing)"
	@echo "   formal_prove_all bmc + cover + k-induction (all passing)"
	@echo "   arbiter_formal_all  bmc + cover of arbiter fairness (no-starvation)"
	@echo "   tl_lint          Verilator lint of TL-UL → AXI4-Lite bridge"
	@echo "   tl_smoke         iverilog compile + run of TL-UL smoke TB"
	@echo "   multi_test       §2.10 multi-initiator (arbiter + 2 agents)"
	@echo ""
	@echo " Variables:"
	@echo "   TEST=<classname>  UVM test (default: $(TEST))"
	@echo "   SEED=<n>          Random seed (default: $(SEED))"
	@echo "   WAVES=1           Enable waveform dump"
	@echo "   N=<n>             Number of seeds for rand_regress"
	@echo "   TIMEOUT=<ns>      Sim timeout in ns (default: $(TIMEOUT))"
	@echo "============================================================"
