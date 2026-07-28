# Lab 5 — Synthesis & Place-and-Route

Part of the [TDC lab series](README.md). Previous:
[Lab 4](lab4-coincidence-irq.md) · Next: [Lab 6 — Signoff & tapeout prep](lab6-signoff-tapeout.md).

## Goal

Turn the SoC you verified in Lab 4 into a placed-and-routed layout on the IHP
SG13G2 130 nm process: synthesize with Yosys, run the full OpenROAD backend,
and — the actual skill of this lab — *read the reports*. At the end you know
your design's clock slack, area, and utilization, you have seen your TDC's
flip-flops as physical standard cells, and you can answer the question every
chip project lives on: **does it meet timing at 100 MHz?**

Nothing about the TDC's behavior changes in this lab. If simulation passed in
Lab 4, you touch no RTL here — only run flows and interpret their output.

## Prerequisites

- [Lab 4](lab4-coincidence-irq.md) completed: `test_tdc_irq` passes; both file
  lists were regenerated after your last RTL file addition.
- Patience: the full backend takes on the order of **an hour or more** on a
  laptop. Plan this lab around the run, not the other way round.

## Background reading

- [Croc README](../croc/README.md), section *Croc flow (RTL-to-GDS)* — one
  paragraph per stage of exactly the flow you are about to run.
- [`croc/openroad/src/constraints.sdc`](../croc/openroad/src/constraints.sdc)
  — the timing constraints. Find `set TCK_SYS 10.0` (the 100 MHz clock), the
  three clocks (`clk_sys`, `clk_jtg`, `clk_rtc`), and note they are declared
  asynchronous to each other (`set_clock_groups -asynchronous`).
- [TDC theory](../docs/student/04-tdc-theory.md), the 100 MHz anchor at the
  top — now it becomes real.
- Optional depth: H. Kaeslin, *Digital Integrated Circuit Design*, on
  synthesis and physical design; and the ETH VLSI wiki (<https://vlsi.ethz.ch>).

## What the flow actually is

```
Bender file list ──> Yosys (yosys-slang frontend)          croc/yosys/
                       parse → elaborate → optimize
                       → map to SG13G2 standard cells
                       └─> out/croc_yosys.v  (gate-level netlist)
                             │  + constraints.sdc + floorplan
                             v
                     OpenROAD                               croc/openroad/
                       01 floorplan + power grid
                       02 placement
                       03 clock-tree synthesis (CTS)
                       04 global + detailed routing
                       05 filler cells + outputs
                       └─> out/croc.def  (placed & routed design)
```

Defaults you rely on: `PROJ_NAME=croc`, `TOP_DESIGN=croc_chip` — the backend's
top is [`croc/rtl/croc_chip.sv`](../croc/rtl/croc_chip.sv), the SoC *plus* the
pad frame, because timing constraints are written against chip pins.

## Tasks

### 1. Confirm your TDC is in the synthesis file list

The synthesis flow reads `yosys/src/croc.flist`, which you regenerated in
Lab 3 / Lab 4. Trust, but verify:

```sh
cd /fosic/designs/croc/yosys
grep tdc src/croc.flist
```

Every TDC source file must appear. If not: `./run_synthesis.sh --flist` and
understand why it was stale before continuing — a netlist without your block
synthesizes and routes *fine*, and you only notice at the end.

### 2. Synthesize

```sh
./run_synthesis.sh --synth
```

This takes some minutes and logs to `yosys/croc.log`. Then work through what
it produced:

- `out/croc_yosys.v` — the gate-level netlist. Search it for `user_tdc`:
  your module boundaries survive (`-norename` hierarchy), but the *contents*
  are now `sg13g2_*` standard cells. Find one flip-flop of your
  `IRQ_STATUS` register and identify its cell type.
- `reports/croc_synth.rpt` — Yosys `check` output. It must not report
  problems; in particular **any inferred latch is a bug** in your RTL
  (incomplete `if`/`case` in combinational logic) — fix it and re-run.
- `reports/croc_abstract.rpt` / `croc_generic.rpt` — `stat` snapshots before
  technology mapping: per-module cell counts. Record the numbers for your
  TDC modules.
- `reports/croc_area.rpt` — the post-mapping area summary (this is the file
  croc's own CI checks). What fraction of the chip's cell area is yours?
- `reports/croc_instances.rpt` — the SRAM macros and other hard IP instances.

### 3. Run the backend

```sh
cd ../openroad
./run_backend.sh --all
```

`--all` runs stages 01–05 in one go and is the right default. Each stage
writes a checkpoint (`save/*.odb`) and reports (`reports/*.rpt`), so if a
stage fails — or you need to stop — you resume with the per-stage flags
(`--floorplan`, `--placement`, `--cts`, `--routing`, `--finishing`) instead
of restarting from scratch. Do not kill a stage mid-run without expecting to
redo it. If you work via VNC, the run survives a closed browser tab; a killed
container does not.

### 4. Read the timing and area reports

The signoff-relevant summary is `reports/05_croc.final.rpt`. Extract and
tabulate for your report:

- **WNS / TNS (setup):** `report_wns` / `report_tns`. WNS ≥ 0 means every
  path makes the 10 ns clock period; TNS sums all violations.
- **Worst hold slack:** the `report_checks -path_delay min` section. Hold
  violations are the expensive kind — they brick silicon at *any* frequency.
- **The critical path:** the `report_checks -path_delay max` section prints
  the full worst path, cell by cell, with slews and fanouts. Identify: which
  module does it start and end in? Is your TDC on it (search for `user_tdc`
  in the path) — and if not, what is?
- **Routing cleanliness:** `reports/04_croc_route_drc.rpt` must be free of
  violations (this is the *router's* DRC; the signoff DRC comes in Lab 6).
- Compare against the earlier snapshots (`03_croc.cts.rpt`,
  `04_croc.routed.rpt`): how did WNS move from CTS to routed? Why would
  routing make timing worse?

### 5. Look at your chip

```sh
./run_backend.sh --open scripts/startup.tcl
```

opens the OpenROAD GUI with the technology loaded; in its Tcl console,
`load_checkpoint` (no argument = latest, from `scripts/checkpoint.tcl`)
restores the finished design. Then explore:

- In the hierarchy browser, select `user_tdc` and highlight it — your
  peripheral, as a cloud of standard cells among the SoC's. Take the
  screenshot for your report.
- Display the clock tree (CTS results) and find one of your TDC flip-flops
  as a leaf.
- Turn on the routing layers one by one: SG13G2's metal stack from Metal1 up
  to TopMetal2, plus the power ring and straps from stage 01.

### 6. (Optional) Break timing on purpose

A design that always meets timing teaches you nothing about slack. In
`openroad/src/constraints.sdc`, set `set TCK_SYS 4.0` (250 MHz), rerun
`--all`, and read the new `05_croc.final.rpt`: negative WNS, a TNS, and a
critical path to explain. Revert the constraint afterwards (`git diff` inside
`croc/` should show only your intended changes — this file belongs to the
flow, not to you).

## Deliverables

- [ ] `yosys/croc.log` plus `reports/croc_synth.rpt` (clean check, no
      latches) and the netlist grep showing `user_tdc` mapped to SG13G2
      cells.
- [ ] A numbers table from `05_croc.final.rpt`: setup WNS and TNS, worst hold
      slack, and the start/end points of the critical path.
- [ ] `04_croc_route_drc.rpt` — zero violations.
- [ ] GUI screenshot with `user_tdc` highlighted in the placed design.
- [ ] Half a page: where the critical path runs and *why* it is plausible
      that this particular path is the slowest; plus (if you did Task 6) what
      changed at 4 ns.

## Checkpoint questions

1. Functional simulation ran at 20 MHz, static timing analysis constrains
   100 MHz, and neither "ran" the other. Why is the combination of the two
   sufficient — and what class of bugs does *neither* of them catch?
2. Setup vs. hold: which violation can you fix by lowering the clock
   frequency of the finished chip, and why is the other one fatal in
   silicon?
3. Why does an incomplete `if` in combinational logic infer a latch, and why
   are unintended latches poison for an STA-based flow?
4. Why is clock-tree synthesis its own stage between placement and routing —
   what is wrong with treating the clock as just another net?
5. Your TDC is (almost certainly) not on the critical path. Where *is* the
   critical path in a small RISC-V SoC like this, typically — and what would
   you try first if you had to close timing at 5 ns anyway?
6. The three clocks are declared asynchronous in the SDC, which disables
   timing checks between their domains. What design discipline (which you
   practiced in Lab 2) makes that safe, and what would silently break if a
   signal crossed `clk_jtg → clk_sys` through plain logic?

## Common pitfalls

- **Stale file list.** The flow happily builds yesterday's design. If
  `croc_instances.rpt` or the netlist has no `tdc` anywhere, your flist
  predates your files (Lab 3, Task 4).
- **Impatience.** Placement and routing legitimately run for tens of minutes
  with sparse console output. Check CPU load before declaring a hang, and
  keep the laptop on mains power.
- **Killing `--all` and restarting from zero.** Checkpoints exist precisely
  so you don't. Resume from the last completed stage's flag.
- **Reading only WNS.** WNS = −0.01 ns with TNS = −0.02 ns is one marginal
  path; WNS = −0.01 ns with TNS = −5 ns is a design-wide problem. Always
  read both.
- **Ignoring hold because "the clock is slow".** Hold checks are
  clock-period-independent. The flow repairs hold during CTS/routing — check
  the min-path report anyway.
- **Confusing router DRC with signoff DRC.** Stage 04's DRC report clean ≠
  manufacturable. The KLayout signoff DRC in Lab 6 is the one that counts.
- **Editing generated files** (`src/croc.flist`) or forgetting to revert the
  Task 6 constraint change. `git status` in `croc/` before you finish the
  lab.
- **Disk.** Backend runs write databases and reports of several GB across
  runs; if the container dies mysteriously, check free disk on the host
  first.
