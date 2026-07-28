# Lab 7 Walkthrough — Tapped Delay Line (verified)

**Verified results:**

- Unit bench `tb_tdc_delay_line`: **35-point phase sweep PASS** — fine codes
  track `floor(lead/τ)` within ±1 bin across the whole clock period,
  saturation at 30 included.
- Full-SoC plumbing test `test_tdc_fine`: **SUCCESS** — v0.1/v0.2 FIFO
  format switch, fine field 1…30 on chain channels, `0xFF` on channels 2/3,
  raw thermometer readout `0x3FFFFFFF` while the input is held high, clean
  drain to 0.
- Synthesis survival: **exactly 60 `sg13g2_dlygate4sd3_1` instances** in
  `out/croc_yosys.v` (2 channels × 30 taps) — the `(* keep *)` chains
  survive slang, opt, and ABC untouched.

## Files (mirrored under [`code/`](code/))

`tdc_delay_line.sv` (chain + double-register + popcount encoder),
`tb_tdc_delay_line.sv`, spec-v0.2 registers in `user_tdc.sv`/`tdc_pkg.sv`,
driver additions in `tdc.h`, `test_tdc_fine.c`.

Design choices worth defending in class:

- **Popcount as the encoder.** Ones-counting is inherently bubble-tolerant:
  the one metastable tap moves the code by at most ±1 bin. No bubble
  correction logic, no pathological half-range jumps.
- **The chains see the RAW async inputs.** Sub-cycle timing is the entire
  point; the synchronized path (Lab 2) only decides *that* an event
  happened. Two views of the same wire with different jobs.
- **Behavioral chain = transport-delay assignments** (`b <= #(T) a` per
  tap), compiled by Verilator 5.042 `--timing` — including inside the
  full-SoC build.

## The headline finding (worth a slide of its own)

The obvious sim/synth split — `` `ifdef VERILATOR `` — **fails in this
flow**: croc's *generated yosys flist* also contains `+define+VERILATOR=1`,
so synthesis compiled the behavioral branch and slang stopped at
"unsynthesizable timing control". Verified by minimal experiment that slang
itself defines nothing — the define genuinely comes from the flist. The
correct discriminator is `` `ifdef SYNTHESIS ``, which only the yosys flist
defines. Full detail: findings-log 7.5. The lab sheet originally recommended
the broken split; executing the lab caught it.

## Honest scope notes (also in the test's header)

- In full-SoC simulation the fine code saturates (~30): the 30×1.6 ns
  behavioral chain spans 48 ns against the 50 ns sim clock. Plumbing test,
  not physics — the ramp lives in the unit bench, the truth in calibration
  on silicon.
- The backend artifacts of Labs 5/6 are from the *Lab 4* design (course
  arc: backend first, then the extension); Lab 7's verification here is
  unit + plumbing + netlist survival. A student taking the TDL to layout
  would rerun `--all` and do the Task 6 STA characterization — budget
  another backend run's wall-clock for that.
