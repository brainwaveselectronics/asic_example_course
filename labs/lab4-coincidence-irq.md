# Lab 4 — Coincidence & Interrupts

Part of the [TDC lab series](README.md). Previous:
[Lab 3](lab3-bus-integration.md) · Next: [Lab 5 — Synthesis & place-and-route](lab5-synthesis-pnr.md).

## Goal

Complete the TDC's feature set: the coincidence unit that pairs events on
channels 0 and 1 inside a programmable time window, the `COINC_COUNT`
statistics register, and — the real subject of this lab — the interrupt path,
all the way from your `irq_o` wire through the SoC into a C interrupt handler.
After this lab the peripheral is *functionally complete*; Labs 5 and 6 change
nothing about its behavior, only its physical realization.

## Prerequisites

- [Lab 3](lab3-bus-integration.md) completed: `test_tdc` passes in full-SoC
  simulation; events reach the FIFO via the GPIO loopback.
- [TDC theory](../docs/student/04-tdc-theory.md) sections 1 (coincidence
  detection), 5.2 (the window in cycles) and 5.4 (from event to interrupt).

## Background reading

- [TDC spec](../docs/design/tdc-spec.md) — `WINDOW`, `CTRL.COINC_EN`,
  `IRQ_EN`, `IRQ_STATUS`, `FIFO_THRESH`, `COINC_COUNT` semantics are normative.
- [`croc/sw/test/test_interrupts.c`](../croc/sw/test/test_interrupts.c) — the
  reference for croc's interrupt-handling idiom; your software follows it.
- [`croc/sw/crt0.S`](../croc/sw/crt0.S) — the SRAM vector table and the weak
  `croc_interrupt_handler` you will override.
- [Croc SoC chapter](../docs/student/02-croc-soc.md), *Interrupts from the
  user domain*.

## The interrupt path, end to end

Every piece below is verifiable in the RTL — trace it once yourself:

```
user_tdc.irq_o
  └─> user_domain.interrupts_o[0]                 (you wire this, this lab)
        └─> croc_domain: interrupts[4+:4] = interrupts_i    (croc_domain.sv)
              └─> core_wrap.irqs_i[4]                        (core_wrap.sv)
                    └─> CVE2 irq_fast_i[4]  =  RISC-V interrupt 20
```

`core_wrap.sv` documents the convention: `irqs_i[15:0]` are the RISC-V *fast*
interrupts 16–31. Croc's own peripherals occupy the low four (`sw/config.h`:
`IRQ_OBI_TIMER` is 16), and the four user-domain lines enter at
`interrupts[4]` — so **user IRQ 0 is RISC-V interrupt 20**: `mie` bit 20,
`mcause` `0x8000_0014` when it traps.

On the software side, croc's bootrom owns the trap vector: `mtvec` points at
the bootrom trap handler (`0x0200_0200`), which reads `mcause`, loads a
function pointer from the SRAM vector table (`0x1000_0008`, placed there by
`crt0.S`), and calls it with the cause as argument. `crt0.S` provides a *weak*
`croc_interrupt_handler` — defining a function of the same name in your C file
overrides it. That is the whole mechanism; `test_interrupts.c` demonstrates it
against the OBI timer.

One consequence you must design for: **CVE2's fast interrupts are
level-sensitive.** Your `irq_o` is not a pulse — it must stay high as long as
an enabled interrupt condition is pending, and it goes low only when software
clears the condition. The handler therefore *must* clear the peripheral
(write-1-to-clear in `IRQ_STATUS`) before returning, or the core re-enters the
handler forever.

## RTL requirements

The binding contract, on top of Lab 3:

- **Interrupt line:** `irq_o = |(IRQ_STATUS & IRQ_EN)` — a level, as argued
  above. `IRQ_STATUS` bits are set by hardware **regardless of `IRQ_EN`**
  (enable gates the line, not the recording — that is what makes polling mode
  possible), and cleared only by writing 1 to them.
- **Coincidence:** with `CTRL.ENABLE`, `CTRL.COINC_EN`, and both channels 0
  and 1 enabled in `CH_MASK`: keep the most recent timestamp of each of the
  two channels (with a valid flag); whenever a new event arrives on either
  one, compare it against the other channel's stored timestamp. It is a
  coincidence when the timestamps lie within `WINDOW` cycles of each other.
- **Wrap-correct distance.** The counter wraps every 2^28 cycles (2.68 s at
  100 MHz), and event pairs can straddle the wrap. A naive `|t0 - t1|` on
  28-bit values is wrong there. Compute the modular distance:

  ```systemverilog
  // distance on the 2^28 ring; coincidence if d_min <= WINDOW
  // (careful: `dist` is a reserved SystemVerilog keyword - don't use it)
  logic [27:0] d01   = t0 - t1;   // wraps naturally in 28 bits
  logic [27:0] d10   = t1 - t0;
  logic [27:0] d_min = (d01 < d10) ? d01 : d10;
  ```

- **On a coincidence:** increment `COINC_COUNT` and set `IRQ_STATUS.COINC`.
  `COINC_COUNT` is cleared on `CTRL.ENABLE` 0→1 (spec).
- **FIFO threshold:** `IRQ_STATUS.FIFO_THRESH` relates to the FIFO level
  reaching `FIFO_THRESH`. The spec does not say whether this is a *level
  condition* (re-arms itself after W1C while the FIFO is still full enough) or
  a *crossing event* (set only by the push that reaches the threshold, so W1C
  sticks until the level drops and crosses again). **Choose, justify, and
  document.** Recommended: the crossing event — it composes cleanly with W1C —
  but a documented level design is acceptable.
- **Design decisions to document** (extend your comment block in
  `user_tdc.sv`): simultaneous edges on ch0 and ch1 in the same cycle must
  count as a coincidence with distance 0 (the software test depends on it);
  can one stored event participate in more than one coincidence, or is it
  consumed by pairing?; is a coincidence still counted when the FIFO is full
  and the event data is dropped?

## Tasks

### 1. Unit-test the distance comparator (before the SoC)

You cannot test counter wrap in full-SoC simulation — 2^28 cycles at the
testbench's 20 MHz is 13.4 s of simulated time. This is exactly why Lab 2
parameterized the counter width. Extend your Lab 2 unit bench (or add a small
`tb_tdc_coinc.sv`) to drive the comparator at a small width (e.g. 8 bits) and
check, self-checking as always:

1. Plain case: distance within / outside `WINDOW`, both orderings of t0/t1.
2. Equal timestamps: distance 0, coincidence for every `WINDOW` including 0.
3. **Wrap case:** e.g. `t0 = 8'hFE`, `t1 = 8'h03` → true distance 5, not 251.
4. The boundary: distance exactly `WINDOW` (spec says ≤, so it counts).

**Option B (cocotb):** this comparator is the poster child for Python
testbenches — the reference model is one line
(`min((a-b) % 2**W, (b-a) % 2**W) <= win`), which buys you hundreds of
randomized vectors against the model for free. See
[the cocotb primer](../docs/student/06-cocotb.md) and
`croc/rtl/user_domain/cocotb/test_tdc_coinc_check.py`. Either style is an
accepted deliverable from this lab on.

### 2. Implement coincidence and interrupt logic

Extend `user_tdc.sv` (a separate `tdc_coinc.sv` is fine too — if you add a
file, register it in `Bender.yml` and regenerate **both** file lists as in
Lab 3, Task 4). Lint stays clean: `verilator --lint-only -Wall`.

### 3. Wire the interrupt in `user_domain.sv`

Replace the placeholder:

```systemverilog
// was: assign interrupts_o = '0;
assign interrupts_o = {3'b000, tdc_irq};
```

Drive **all four bits** — leaving the upper ones unassigned is an X in
simulation and a lint error. Keep the Solderpad header and extend your change
notice.

### 4. Extend the driver

Add to `tdc.h`/`tdc.c`: window and coincidence-enable configuration, reads of
`COINC_COUNT`, and the interrupt API (`tdc_irq_enable`, `tdc_irq_status`,
`tdc_irq_clear`). Also define the interrupt number where your driver's user
can see it:

```c
#define IRQ_TDC 20   // user-domain IRQ 0 = RISC-V fast interrupt 20
```

### 5. Write the interrupt test program

Create `croc/sw/test/test_tdc_irq.c`. The GPIO loopback from Lab 3 is your
stimulus generator; the key trick: **one 32-bit GPIO write that raises pins 0
and 1 together produces edges on both TDC channels in the same cycle**
(distance 0), while two successive `gpio` calls are separated by however many
cycles the store instructions take — a number you *measure*, not assume.
Phases:

1. **Polling coincidence.** `WINDOW = 100`, channels 0+1 enabled,
   `COINC_EN = 1`, `IRQ_EN = 0`. Raise pins 0 and 1 in a single write →
   `COINC_COUNT` reads 1 and `IRQ_STATUS.COINC` reads 1 *even though the
   interrupt is disabled*. Write-1-to-clear it; verify it reads 0.
2. **Self-calibrated window.** Flush; toggle pin 0, then pin 1 with two
   separate calls; pop both FIFO entries and compute the actual distance
   `d` from the timestamps. Verify: with `WINDOW < d` no coincidence is
   counted; with `WINDOW ≥ d` it is. (This is the robust way — hardcoded
   cycle counts break the moment the compiler or the code changes.)
3. **The real interrupt.** Override the handler, croc-style:

   ```c
   static volatile int tdc_irq_fired = 0;

   void croc_interrupt_handler(uint32_t cause) {
       if (cause == IRQ_TDC) {
           tdc_irq_clear(TDC_IRQ_COINC);   // W1C in the peripheral FIRST
           tdc_irq_fired++;
       }
   }
   ```

   **Clear `IRQ_STATUS` before enabling anything** — your earlier phases left
   `COINC` set (hardware records regardless of `IRQ_EN`), and a stale status
   bit traps the instant the enables align, giving you one interrupt more
   than you expect. Then enable `IRQ_EN.COINC`, then
   `set_interrupt_enable(1, IRQ_TDC)` and `set_global_irq_enable(1)` (from
   `util.h`). Fire a coincidence, spin on `tdc_irq_fired` with a bounded
   loop (see `test_interrupts.c`), and check: the flag is exactly 1 (no
   interrupt storm, no stale extra), and `IRQ_STATUS` is clear.
4. **FIFO threshold interrupt.** `FIFO_THRESH = 4`, `IRQ_EN = FIFO_THRESH`
   only. Generate four events → interrupt fires; drain the FIFO and verify
   the level and your documented re-arm semantics behave as written.

### 6. Build and simulate

```sh
cd /fosic/designs/croc/sw && make all
cd ../verilator && ./run_verilator.sh --build --run ../sw/bin/test/test_tdc_irq.hex
```

(Rerun `--build` — Task 2 and 3 changed RTL. New files additionally need the
`--flist` step first.) Keep `croc.log`; every phase must report PASS.

## Deliverables

- [ ] Updated RTL (and `Bender.yml` + regenerated file lists if you added
      files), lint-clean.
- [ ] Unit-test log for the distance comparator including the wrap case.
- [ ] `user_domain.sv` with the interrupt wired and a change notice.
- [ ] Extended driver plus `test_tdc_irq.c`.
- [ ] `croc.log` showing all four phases passing.
- [ ] Updated design-decision block (same-cycle coincidence, event pairing
      policy, FIFO-full coincidence, threshold semantics) in your report.

## Checkpoint questions

1. Your `irq_o` is a level, not a pulse. Walk through what the core does,
   cycle by cycle, if the handler returns *without* clearing
   `IRQ_STATUS` — and what the simulation symptom looks like from the
   outside.
2. Why does hardware set `IRQ_STATUS` bits even when `IRQ_EN` is 0? Name a
   concrete use case that breaks if status were gated by enable.
3. Two separate GPIO writes gave you a distance `d` of several cycles in
   Phase 2. Where do those cycles physically come from? List the stations a
   store passes on its way to the GPIO pads.
4. Each event input carries ±1 cycle of synchronizer quantization
   ([theory §4.4](../docs/student/04-tdc-theory.md)), so a measured distance
   can be off by about ±2 cycles. With `WINDOW = 0`, can two detector pulses
   that are truly simultaneous at the pins be *missed*? What `WINDOW` value
   makes the coincidence decision robust against this jitter?
5. How often does the 28-bit counter wrap at 100 MHz, and what would go wrong
   in a long PET acquisition if you had shipped the naive `|t0 - t1|`
   comparison? Why was this only testable at reduced counter width?
6. `mie` bit 20 enables your interrupt, `mstatus.MIE` enables interrupts
   globally. In which order does your test enable them, in which order does a
   *robust* driver disable them, and what can happen in the gap if you get
   the order wrong?

## Common pitfalls

- **Interrupt storm.** The classic: handler returns without W1C-ing
  `IRQ_STATUS`; the level re-traps immediately and `main` never runs again.
  The simulation doesn't crash — it just stops making progress. If your UART
  output freezes right after "enabling IRQ", look here first.
- **Clearing the flag but not the cause.** `tdc_irq_fired = 0` in C does not
  make `irq_o` go low. Only the peripheral W1C does.
- **Stale status firing on enable.** The mirror image: status set by an
  *earlier* test phase (with interrupts off) traps the moment you enable —
  your handler runs once more than you counted on. Clear before enable,
  always.
- **`printf("%d", …)` prints nothing.** Croc's tiny printf implements only
  `%x` — format your debug output in hex.
- **Non-`volatile` flag.** The compiler hoists the flag read out of your wait
  loop and spins forever on a register. `static volatile int`, exactly like
  `test_interrupts.c`.
- **Using 4 instead of 20.** The *user-domain index* of your line is 0 and it
  sits at `interrupts[4]` inside croc, but the number software cares about —
  the `mie` bit, and `cause` in the handler — is 20.
- **`printf` inside the handler.** It is enormous (4 KiB SRAM!), slow, and
  not reentrant with the `printf` your main loop may be executing. Set flags
  in the handler; print in `main`.
- **Only bit 0 of `interrupts_o` assigned.** Bits [3:1] float → X-propagation
  in simulation and a lint warning. Assign the full vector.
- **Expecting two separate stores to land in the same cycle.** They never do;
  that's Phase 2's entire point. Coincidence at distance 0 needs the
  single-write trick.
- **Threshold interrupt "won't stay cleared".** If you chose the
  level-condition semantics, W1C while the FIFO is still at/above threshold
  re-sets the bit immediately — that is your documented behavior, not a bug;
  drain the FIFO first. If you find yourself surprised here, your
  documentation of Task 5.4 wasn't precise enough.
