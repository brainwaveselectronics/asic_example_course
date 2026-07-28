# Lab 1 Walkthrough — Environment & First Simulation (verified)

**Date of run:** 2026-07-28 · **Host:** Linux x86-64, Docker 29.6 ·
**Image:** `hpretl/iic-osic-tools:2025.12` (15.8 GB unpacked) ·
**Verilator in container:** 5.042

## What was run

The one-shot equivalent of the whole lab (build software, build the
Verilator model, run helloworld, check the UART banner) is the CI wrapper:

```sh
./ci/run.sh sim
```

which performs, inside the container, exactly the lab's Tasks 3–5:

```sh
cd /fosic/designs/croc/sw && make all
cd ../verilator && ./run_verilator.sh --build
./run_verilator.sh --run ../sw/bin/helloworld.hex
```

## Verified result

```
@   1423100ns | [JTAG] Halting hart 0...
@   1438750ns | [JTAG] Resumed hart 0
@   3460850ns | [UART] Hello World from Croc!
@   3488000ns | [JTAG] Simulation finished: SUCCESS
- Verilator: $finish at 3ms; walltime 2.967 s
```

Wall-clock costs on this machine: software build seconds; Verilator model
build a few minutes (first time; incremental rebuilds are much faster); the
simulation itself ~3 s for 3.5 ms of simulated time.

## Things to point students at

- The whole boot story is visible in that log: JTAG halts the core, loads
  SRAM, resumes — there is no other boot path (`croc.log` keeps it all).
- `croc/rtl/croc_pkg.sv` → `UserBaseAddr = 32'h2000_0000`;
  `croc/sw/config.h` → `TB_FREQUENCY 20000000` (deliverable questions).
- The testbench GPIO loopback (`croc/rtl/test/croc_vip.sv`, line ~384):
  `gpio_in_o[7:4] = gpio_out_en_i[3:0] & gpio_out_i[3:0]` — note the
  output-**enable** AND: a pin that is set but not enabled loops back 0.
  This becomes load-bearing in Lab 3.

## Findings from this run

- None — the flow works exactly as documented, provided the PDK submodule
  and the pinned image are in place (both are checked by `ci/run.sh`).
