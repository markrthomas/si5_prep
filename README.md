# AXI4-Lite Slave — RTL + UVM TB (Xcelium)

Interview prep: RTL design and full UVM testbench targeting Cadence Xcelium.

## Design

`rtl/axi4lite_slave.sv` — AXI4-Lite register slave with four 32-bit registers:

| Offset | Name    | Type    | Reset       | Notes                    |
|--------|---------|---------|-------------|--------------------------|
| 0x00   | REG0    | R/W     | 0x0         |                          |
| 0x04   | REG1    | R/W     | 0x0         |                          |
| 0x08   | REG2    | RO      | 0xDEAD_BEEF | Writes silently ignored  |
| 0x0C   | REG3    | W1C/RC  | 0xFFFF_FFFF | Write-1 clears; clear on read |

## Testbench structure

```
tb/
  interfaces/   axi4lite_if.sv          — SV interface with driver/monitor clocking blocks
  agents/       axi4lite_agent_pkg.sv   — seq_item, driver, monitor, agent
  env/          axi4lite_env_pkg.sv     — scoreboard (shadow model), coverage, env
  sequences/    axi4lite_seq_lib_pkg.sv — write, read, random, wr-rd sequences
  tests/        axi4lite_test_pkg.sv    — smoke, rand, RO, W1C tests
  top/          tb_top.sv               — DUT instantiation, config_db wiring
sim/
  Makefile      — xrun-based targets
  xrun.f        — compilation filelist
```

## Running simulations

```bash
cd sim

# Smoke test (default)
make sim

# Specific test
make sim TEST=axi4lite_rand_test SEED=42

# All tests
make regression

# Random regression (5 seeds)
make rand_regress N=5

# With waveforms
make waves TEST=axi4lite_smoke_test

# Clean
make clean
```

## UVM test names

| Test class               | What it covers                         |
|--------------------------|----------------------------------------|
| `axi4lite_smoke_test`    | Single write + readback on REG0        |
| `axi4lite_rand_test`     | 50 random read/write transactions      |
| `axi4lite_ro_test`       | RO register ignores writes             |
| `axi4lite_w1c_test`      | W1C bits and clear-on-read behavior    |
