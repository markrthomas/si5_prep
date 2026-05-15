XRUN    := xrun
TOP     := tb_top
TEST    ?= axi4lite_smoke_test
SEED    ?= 1
WAVES   ?= 0

XRUN_FLAGS := \
    -sv \
    -uvm \
    -uvmhome CDNS-1.2 \
    -timescale 1ns/1ps \
    -access +rwc \
    -top $(TOP) \
    -svseed $(SEED) \
    -xmlibdirname xcelium.d

SIM_FLAGS := \
    +UVM_TESTNAME=$(TEST) \
    +UVM_VERBOSITY=UVM_MEDIUM

ifeq ($(WAVES),1)
SIM_FLAGS += +WAVES
endif

.PHONY: all sim waves clean help

all: sim

sim:
	$(XRUN) $(XRUN_FLAGS) -f xrun.f $(SIM_FLAGS) \
	    -l $(TEST)_$(SEED).log

waves:
	$(MAKE) sim WAVES=1

# Run all tests sequentially
regression:
	$(MAKE) sim TEST=axi4lite_smoke_test SEED=$(SEED)
	$(MAKE) sim TEST=axi4lite_rand_test  SEED=$(SEED)
	$(MAKE) sim TEST=axi4lite_ro_test    SEED=$(SEED)
	$(MAKE) sim TEST=axi4lite_w1c_test   SEED=$(SEED)

# Random regression with N seeds
rand_regress:
	@for s in $(shell seq 1 $(or $(N),5)); do \
	    $(MAKE) sim TEST=axi4lite_rand_test SEED=$$s || exit 1; \
	done

clean:
	rm -rf xcelium.d *.shm *.log *.key *.diag INCA_libs .simvision

help:
	@echo "Targets:"
	@echo "  sim           Run TEST (default: $(TEST)) with SEED=$(SEED)"
	@echo "  waves         Run with waveform dump (+WAVES)"
	@echo "  regression    Run all 4 tests"
	@echo "  rand_regress  Random test N seeds (make rand_regress N=10)"
	@echo "  clean         Remove sim artifacts"
	@echo ""
	@echo "Variables:"
	@echo "  TEST=<name>   UVM test class name"
	@echo "  SEED=<n>      Random seed"
	@echo "  WAVES=1       Enable waveform dump"
