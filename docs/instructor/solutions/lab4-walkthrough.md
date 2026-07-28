# Lab 4 Walkthrough — Coincidence & Interrupts (verified)

**Verified result:** `test_tdc_irq` — all 4 phases pass, `SUCCESS`; the unit
bench additionally passes 7 comparator scenarios including both wrap cases.

```
@ 2750700ns | [UART] P1 ok      (polling coincidence, same-cycle distance 0)
@ 3278700ns | [UART] d=1BE     (measured pulse distance: 446 cycles)
@ 3806700ns | [UART] P2 ok      (self-calibrated window, both sides)
@ 4334700ns | [UART] P3 ok      (interrupt via bootrom chain, exactly one)
@ 4862700ns | [UART] P4 ok      (FIFO threshold crossing)
@ 4899200ns | [JTAG] Simulation finished: SUCCESS
```

## What was added

- `tdc_coinc_check.sv` — wrap-correct distance comparator as its own module
  (deliberately: it exercises the add-a-file→Bender→both-flists path, and it
  is unit-testable at Width=8, which is the only way to test the wrap).
  Note the filename: Verilator `-Wall` demands file name == module name.
- `user_tdc.sv` extended: last-timestamp/valid pairing state (consumed on
  pairing; cleared on ENABLE 0→1), unified IRQ set/clear (hardware set wins
  over same-cycle W1C), threshold **crossing** semantics, and
  `irq_o = |(IRQ_STATUS & IRQ_EN)` as a level.
- `user_domain.sv`: `interrupts_o = {3'b000, tdc_irq}` — all four bits driven.
- Driver additions + `test_tdc_irq.c`.

## The instructive failure (keep this story for class)

First run: P1/P2 passed, then "the interrupt never fires" (fail at the wait
check). Diagnosis via `IRQ_STATUS`/`mie`/`mstatus` prints showed everything
enabled and status *already clear* — because the interrupt had fired
**twice**: phase 2's coincidences had left `IRQ_STATUS.COINC` set (hardware
records regardless of `IRQ_EN`), and the stale level-interrupt trapped the
moment `IRQ_EN` was written, before the intended stimulus. The fix is one
line — *clear pending status before enabling* — and the strict
`irq_count == 1` check is what caught it. Both the bug and the diagnosis
path are worth walking through on the board (findings-log 4.3).

Second gotcha en route: `printf("%d")` prints nothing — croc's printf is
`%x`-only (findings-log 4.4).

## Verified numbers worth quoting

- Same-cycle events (one `gpio_write(0x3)`): two FIFO entries, **identical
  timestamps**, `COINC_COUNT == 1` even with `WINDOW == 100`.
- Two separate `pulse_pin()` calls: **446 cycles** apart (d=0x1BE) — the
  self-calibration in phase 2 then proves `WINDOW = d-1` misses and
  `WINDOW = d` hits, exactly the ≤ semantics of the spec.
- The comparator wrap case (`0xFE` vs `0x03` at width 8 → distance 5) is
  covered in the unit bench; it cannot be reached in full-SoC simulation.
