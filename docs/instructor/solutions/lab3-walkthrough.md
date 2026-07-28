# Lab 3 Walkthrough — Bus Integration (verified)

**Verified result:** `test_tdc` — all 5 phases pass, `[JTAG] Simulation
finished: SUCCESS`, 4.9 ms simulated in 3.7 s wall clock. The full-SoC
simulation passed **on the first run** after the unit-level work of Lab 2 —
worth telling students: that is the payoff of unit-testing the primitives
first.

## Files (mirrored under [`code/`](code/))

New RTL in `croc/rtl/user_domain/`:

- `tdc_pkg.sv` — register offsets/field constants (packages before modules!)
- `tdc_fifo.sv` — depth-16 ring buffer; push-while-full is *ignored* here —
  the drop-newest + sticky-OVERFLOW **policy** lives in `user_tdc`, keeping
  the FIFO reusable and the spec decision in one place.
- `user_tdc.sv` — OBI subordinate + register file + event path. Follows the
  `soc_ctrl_regs.sv` idiom exactly: `gnt` tied high, A-phase sampled into
  `req_q/we_q/id_q/addr_q`, `rvalid = req_q` one cycle later, writes applied
  in the A-phase.

Modified croc files (in `croc-changes.patch`): `user_pkg.sv` (4 KB window),
`user_domain.sv` (instantiation + `gpio_in_sync_i[7:4]` events),
`Bender.yml` (package + module insertion points).

Software: `sw/lib/inc/tdc.h`, `sw/lib/src/tdc.c`, `sw/test/test_tdc.c` —
auto-discovered by the Makefile, zero Makefile edits, as promised.

## Key design decisions (documented in the `user_tdc.sv` header)

1. **Simultaneous edges:** per-channel *pending* registers capture the
   timestamp at edge time; a lowest-channel-first arbiter drains one event
   per cycle into the single-write-port FIFO. Same-cycle events therefore
   share a timestamp and enter ordered by channel index. This is the pattern
   to steer students toward — a 4-write-port FIFO is the wrong rabbit hole.
2. **Byte enables merge** (`(wdata & mask) | (old & ~mask)`) — deliberately
   different from upstream `soc_ctrl_regs.sv`, which zeroes unwritten lanes.
   Either is fine *if documented*; having the reference differ from the
   upstream example is intentional discussion material.
3. **ENABLE 0→1 does not reset the counter** — it is a time base, not a
   sequence number.

## Verified command sequence

```sh
cd /fosic/designs/croc/verilator && ./run_verilator.sh --flist
cd ../yosys && ./run_synthesis.sh --flist          # BOTH lists, always
cd ../sw && make all                               # -> bin/test/test_tdc.hex
cd ../verilator && ./run_verilator.sh --build --run ../sw/bin/test/test_tdc.hex
```

`grep -c tdc verilator/croc.f` and `grep -c tdc yosys/src/croc.flist` both
returned 5 after regeneration — a quick sanity check worth teaching.

## Log excerpt

```
@ 2539150ns | [UART] P1 ok        (register readback, RO regs, unmapped 0)
@ 3067150ns | [UART] P2 ok        (empty FIFO semantics)
@ 3595150ns | [UART] P3 ok        (single event via GPIO loopback)
@ 4123150ns | [UART] P4 ok        (monotonic timestamps)
@ 4851150ns | [UART] P5 ok        (overflow sticky + flush)
@ 4886300ns | [JTAG] Simulation finished: SUCCESS
```

## Findings from this run

See [findings-log.md](findings-log.md) items 3.1–3.5. The headline one for
class: **test binaries land in `bin/test/`**, and the GPIO loopback requires
the output pins to be *enabled*, not just written (`gpio_enable(0x00FF)`
covers both the output pins and the loopback inputs).
