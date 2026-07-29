# Lab 7 (Optional) — Fine Time: a Tapped Delay Line in Standard Cells

Part of the [TDC lab series](README.md). Previous: [Lab 6](lab6-signoff-tapeout.md).
**This lab is optional and advanced** — the course is complete without it.
Scope per the [TDC spec's v0.2 draft extension](../docs/design/tdc-spec.md);
agree on your target (30-tap starter vs. 200-tap chain) with the instructor
before starting.

## Goal

Break the one-clock-period resolution barrier. You build a **tapped delay
line (TDL)**: the event ripples down a chain of identical delay cells, and on
the next system clock edge a bank of flip-flops photographs how far it got —
the position of the edge in that snapshot is the event's *fine* time within
the cycle. A 30-tap chain of dedicated delay gates reaches ~350 ps bins
(~30× finer than the 10 ns coarse tick); the open-ended 200-tap variant with
small buffers reaches ~50 ps — competitive with good FPGA TDCs.

The deeper goal: this is your first block whose *function lives in the
physics of the cells*, not in their logic. Every tool in the flow — quite
correctly, by its own semantics — believes your delay chain is pointless and
tries to remove it. Protecting a structure through synthesis and layout, and
then characterizing it with STA and (on silicon) statistics, is a core
mixed-signal-in-a-digital-flow skill.

## Prerequisites

- [Lab 5](lab5-synthesis-pnr.md) completed — you must be comfortable running
  synthesis + backend and reading timing reports; you will do both here,
  repeatedly. [Lab 6](lab6-signoff-tapeout.md) recommended.
- [TDC theory](../docs/student/04-tdc-theory.md) §3 (the architecture ladder,
  rung 3 is this lab) and §4 (metastability — it returns with teeth).
- The [spec's v0.2 draft section](../docs/design/tdc-spec.md) — the register
  and FIFO-format extension is normative for this lab.

## From FPGA carry chains to standard cells

If you have seen an FPGA TDC: it abuses the carry chain (e.g. Xilinx CARRY4)
because that is the only fabric structure with tens-of-picosecond taps *and*
dedicated, fixed routing the placer cannot scatter. On an ASIC you get to
*build* that structure instead — and it comes out cleaner: uniform cells, a
tap delay you choose, no unequal taps inside a carry primitive, no
clock-region-boundary bins. Everything the FPGA-TDC literature does about
bubble correction and code-density calibration transfers unchanged.

Your raw material, from the PDK's typical-corner liberty file
(`croc/ihp13/pdk/ihp-sg13g2/libs.ref/sg13g2_stdcell/lib/sg13g2_stdcell_typ_1p50V_25C.lib`):

| Cell | Rise delay (min slew/load) | Taps to span 10 ns | Bin width (order of) |
|------|---------------------------|--------------------|----------------------|
| `sg13g2_dlygate4sd3_1` | ~257 ps | ~30 | ~350 ps |
| `sg13g2_dlygate4sd1_1` | ~80 ps  | ~100 | ~100 ps |
| `sg13g2_buf_1`         | ~36 ps  | ~200 | ~50 ps |

Two caveats you must internalize: the liberty *minimum* is not your bin width
(each tap also drives a flip-flop's D pin, and slews are real — expect the
mid-load column, roughly 1.5–4× larger), and typical-corner numbers drift
with process, voltage, and temperature — which is *why* calibration is a
software job, per the spec.

## The contract

`tdc_delay_line` (one instance per fine channel, channels 0 and 1):

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `clk_i` | in | 1 | System clock (samples the taps) |
| `rst_ni` | in | 1 | Active-low async reset |
| `event_i` | in | 1 | The (synchronized-enough, see below) event edge |
| `raw_o` | out | `NumTaps` | Registered raw tap sample (thermometer-ish) |
| `fine_o` | out | 8 | Encoded bin index; `0xFF` = no valid fine value |
| `fine_valid_o` | out | 1 | `fine_o`/`raw_o` correspond to the last captured event |

- Parameter `NumTaps` (default 30). The chain input is `event_i`; tap *k* is
  the output of the *k*-th delay cell; every tap feeds one sampling
  flip-flop.
- **Two implementations in one module, split with `` `ifdef SYNTHESIS ``.**
  Not `` `ifdef VERILATOR `` — a genuine trap: croc's *generated yosys file
  list* defines `+define+VERILATOR=1` as well (check `yosys/src/croc.flist`
  yourself), so a `VERILATOR` split selects your behavioral branch *in
  synthesis* and dies on the timing controls. Only the yosys flist defines
  `SYNTHESIS`.
  - *Structural* (`SYNTHESIS` defined): a generate loop directly
    instantiating the chosen `sg13g2_*` cell, each instance marked
    `(* keep *)` (and the sampling flip-flops' inputs taken from the cell
    outputs). Without `keep`, synthesis is *entitled* to destroy this: in
    zero-delay semantics every tap is the same signal, so the optimizer
    bypasses the buffers and merges all your sampling flip-flops into one.
    That is not a tool bug; it is the semantics gap this lab is about.
  - *Behavioral* (else-branch): a generate chain of `#(TapDelay)` transport
    delays. The full-SoC Verilator build already runs with `--timing`, so
    this compiles and works in croc simulation. Make `TapDelay` a parameter:
    the testbench clock is 20 MHz (50 ns period), so scale τ up (e.g. 1.6 ns
    for 30 taps) or your codes will only ever exercise the bottom fifth of
    the chain.
- **Metastability handling is mandatory:** one sampling flip-flop catches the
  edge mid-flight on *every* conversion. Double-register the sampled word
  before encoding.
- **Encoder:** thermometer-to-binary, tolerant of single bubbles (a `0` below
  the edge or `1` above it from the metastable tap). Define — and document —
  what you emit for an unrecoverable pattern: the spec reserves `0xFF`.
- Integration per the spec: `FINE_CTRL`/`FINE_RAW_IDX`/`FINE_RAW_DATA`
  registers, and the v0.2 FIFO word format when `FINE_EN = 1`. Coincidence
  logic stays coarse-only — do not touch Lab 4's comparator.

## Tasks

### 1. Mine the liberty file

Find the delay cells yourself (the numbers above are checked, but you should
know where they live): locate the `cell (sg13g2_dlygate4sd3_1)` block in the
liberty file, find its `cell_rise` table, and note how delay depends on input
slew (`index_1`) and output load (`index_2`). Record min- and mid-load values
for your chosen cell. This table is the ground truth STA uses in Task 6.

### 2. Behavioral model + unit bench

Standalone bench (like Lab 2, `--timing`): sweep the event edge across a full
clock period in sub-τ steps and check that `fine_o` ramps monotonically
0 → `NumTaps`; inject artificial bubbles into the encoder input and verify
your tolerance policy. Self-checking, `PASS` at the end, as always.

**Option B (cocotb, on Icarus):** the phase sweep is arguably *cleaner* in
Python (`Timer` with picosecond steps, `math.floor` as the model), and the
Task 7 calibration histogram then reuses the same code with numpy. See
`croc/rtl/user_domain/cocotb/test_tdc_delay_line.py`. One strictness note
from the course's own verification run: Icarus rejects mixing continuous
and procedural drivers on one variable — a real SV rule Verilator lets
slide (details in the [cocotb primer](../docs/student/06-cocotb.md)).

### 3. Structural implementation

The `` `ifdef `` split means Verilator never sees the structural branch (so
`--lint-only` covers the behavioral one; the structural branch is checked by
Yosys in Task 5). Add the file to `Bender.yml`, regenerate **both** file
lists (Lab 3, Task 4).

### 4. Integrate and simulate the plumbing

Wire two instances into `user_tdc`, implement the v0.2 registers and FIFO
format, extend the driver, and write `croc/sw/test/test_tdc_fine.c`: format
switches with `FINE_EN`, raw-sample readout through `FINE_RAW_IDX/DATA`,
`fine = 0xFF` on channels 2/3. Be honest about what this verifies: in
full-SoC simulation the GPIO-generated event has an essentially *fixed* phase
relative to the clock, so you are verifying plumbing, not physics — expect a
near-constant fine code. The physics was Task 2; the silicon truth is Task 7.

### 5. Synthesize — and check the chain survived

After `./run_synthesis.sh --synth`:

```sh
grep -c dlygate out/croc_yosys.v    # must equal 2 × NumTaps (+ any others)
```

If the count is wrong, your `keep` attributes did not survive — find out
where (elaborated vs. mapped netlist) before touching the backend. Yosys
`check` stays clean as in Lab 5.

### 6. Backend + STA characterization

Run the backend, then in the OpenROAD GUI (`--open scripts/startup.tcl`,
`load_checkpoint`): a ten-line Tcl `foreach` over your tap flip-flops,
`report_checks -to <tap-FF D pin>`, gives you the *arrival time* at every
tap. Plot arrivals vs. tap index (any tool; export the numbers): the slope is
your real bin width, the deviations from a straight line are your DNL before
you ever have silicon. Compare against the liberty min-load number from
Task 1. Optional stretch: constrain the chain into a placement row and
quantify how much the linearity improves.

### 7. (Open-ended) The 200-tap chain and the calibration procedure

Swap `dlygate4sd3` → `buf_1`, `NumTaps` → ~200 (the spec's `fine` field and
`FINE_RAW` window are sized for it). Re-run Tasks 5–6. Then write the
**calibration procedure** that would run against real silicon: uncorrelated
random events → histogram of fine codes → bin widths proportional to counts
(code density) → cumulative sum = bin edges in ps. Implement the histogram
and the LUT construction in C against synthetic FIFO data now; on a Tiny
Tapeout board (Lab 6's plan) it runs unchanged against reality.

## Deliverables

- [ ] Unit-bench log: monotonic code ramp + bubble-tolerance checks, `PASS`.
- [ ] `tdc_delay_line.sv` with both branches; lint (behavioral) and Yosys
      check (structural) clean; `Bender.yml` + both file lists regenerated.
- [ ] The netlist grep from Task 5 showing the chain intact.
- [ ] Arrival-vs-tap plot from Task 6 with extracted mean bin width and
      worst DNL, compared against the liberty value.
- [ ] `test_tdc_fine.c` and its passing `croc.log`.
- [ ] (If Task 7) the calibration write-up + C implementation.

## Checkpoint questions

1. Explain, in synthesis semantics rather than tool folklore, *why* the
   optimizer is entitled to collapse an unprotected delay chain and merge
   the sampling flip-flops — and why `(* keep *)` is a statement about
   intent, not a bug workaround.
2. In Lab 2, metastability was a rare fault with an MTBF; here one
   flip-flop goes metastable *every conversion*. Why is the TDL still
   usable — what confines the damage to ±1 bin instead of corrupting the
   whole word?
3. Your STA arrival ramp predicts bin widths — name three physical effects
   that make silicon bins differ from it anyway, and which of them
   code-density calibration can and cannot absorb.
4. Define DNL and INL for a TDC. Which one does the placement-row constraint
   in Task 6 mainly improve, and why?
5. Why does the spec keep the coincidence comparison coarse-only? Sketch
   what a *fine*-aware coincidence would require in hardware and argue
   whether it is worth it for a teaching design.
6. The 200-tap variant adds ~400 always-clocked flip-flops per channel.
   Estimate the area from Lab 5's reports and explain where the power goes —
   and why a real PET front end would gate this block.
7. In simulation, why is the fine code nearly constant in Task 4's full-SoC
   test although Task 2's unit bench sweeps beautifully? What would you have
   to change in the *testbench* (not the design) to sweep phase at SoC
   level?

## Common pitfalls

- **The netlist contains one flip-flop where 30 should be.** No `keep` (or
  it got lost in a wrapper); zero-delay equivalence did its job. Task 5's
  grep exists precisely for this — run it *before* burning an hour of
  backend runtime.
- **Encoder assumes a clean thermometer code.** The metastable tap gives you
  bubbles routinely. If your fine codes occasionally jump by half the range,
  your encoder trusted the pattern.
- **Chain shorter than the clock period.** Events landing beyond the last
  tap all read `NumTaps` — a pile-up at the top code. Size the span for the
  *ASIC* period (10 ns), and remember the sim clock is 50 ns (that is the
  `TapDelay` scaling note in the contract).
- **Using the liberty min-load delay as the design bin width.** Each tap
  drives the next cell *plus* a flip-flop; use the mid-load column for
  sizing, and expect STA (Task 6) to be the honest number.
- **Linting the structural branch with Verilator.** It cannot see `sg13g2_*`
  cells and the `` `ifdef `` hides that branch from it by design; its check
  is Yosys elaboration, not `--lint-only`.
- **Forgetting one of the two file lists** after adding the new file —
  Lab 3's classic, back again.
- **Touching the Lab 4 comparator.** Fine time is analysis data; coincidence
  stays in clock cycles per the spec. If your diff touches the coincidence
  unit, you have left the spec.
