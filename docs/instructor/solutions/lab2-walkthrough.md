# Lab 2 Walkthrough — RTL Warm-up (verified)

**Files written** (all in `croc/rtl/user_domain/`, mirrored in
[`code/rtl/user_domain/`](code/rtl/user_domain/)):

- `tdc_counter.sv` — parameterized free-running counter, `Width` default 28.
- `tdc_sync_edge.sv` — 2-FF synchronizer + rising-edge detector. **Design
  decision:** all stages reset to `1`, which provably emits no spurious edge
  for either pre-reset input level (see findings-log 2.6 for the argument).
- `tb_tdc_units.sv` — self-checking bench, all seven required scenarios plus
  the short-pulse stress; a pulse monitor additionally proves `edge_o` is
  never high two cycles in a row.

## Verified commands (inside the container)

```sh
cd /fosic/designs/croc/rtl/user_domain
verilator --lint-only -Wall tdc_counter.sv        # clean
verilator --lint-only -Wall tdc_sync_edge.sv      # clean
verilator --binary --timing --timescale 1ns/1ps -j 0 \
  --top tb_tdc_units tdc_counter.sv tdc_sync_edge.sv tb_tdc_units.sv
./obj_dir/Vtb_tdc_units
```

Result:

```
[tb] short-pulse observation: 0 pulse(s) detected (0 or 1 both in-contract)
PASS
```

(≈1 s wall clock for build + run; the whole lab is compute-trivial.)

## Detection-latency check

The bench measures the latency from a mid-cycle rising edge to the `edge_o`
pulse and asserts it is 2–3 cycles — worth showing in class, because it makes
the ±1-cycle synchronizer quantization *visible* long before Lab 4 has to
reason about it.

## Findings from this run

Four real tool gotchas were hit and are now lab-sheet pitfalls — full detail
in [findings-log.md](findings-log.md) items 2.1–2.5:
`MULTITOP` (lint one file at a time), `TIMESCALEMOD` (use `--timescale`),
comments starting with the word `verilator` are pragmas, `before` is a
reserved keyword, and the `@(posedge clk); #1` sampling idiom for testbench
checks. Expect students to hit at least two of these; all five have
deliberately been left *possible* (the sheet warns, it doesn't prevent).
