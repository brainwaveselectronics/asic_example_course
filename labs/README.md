# TDC Lab Series — RTL to Tapeout on the Croc SoC

Six labs that take you from an empty checkout to a manufacturable chip layout.
You will design a **Time-to-Digital Converter (TDC) with coincidence detection**
— the core measurement block of a PET (positron emission tomography) scanner —
integrate it into the [Croc SoC](../croc/README.md), drive it from C code, and
push it through a fully open-source ASIC flow (Verilator, Yosys, OpenROAD,
KLayout) targeting the IHP SG13G2 130 nm open PDK.

The single source of truth for the TDC's registers and behavior is the
[TDC specification](../docs/design/tdc-spec.md). When a lab sheet and the spec
disagree, the spec wins — and please report the discrepancy.

## Goals

By the end of the series you can:

- Work inside a reproducible, containerized EDA environment.
- Write synthesizable SystemVerilog with correct clock-domain-crossing handling.
- Attach a memory-mapped peripheral to a real SoC bus (OBI) and debug it in
  full-system simulation.
- Write bare-metal C drivers and interrupt handlers for your own hardware.
- Run synthesis, place-and-route, and timing analysis, and read the reports.
- Produce a final GDS layout and understand the path to actual silicon via a
  Tiny Tapeout IHP shuttle.

## The six-lab arc, mapped to a real tapeout flow

The labs mirror the phases of an industrial ASIC project. Nothing here is
"just an exercise" — every stage exists because real chip teams do it.

| Lab | Sheet | You do | Industry equivalent | Est. hours |
|-----|-------|--------|---------------------|-----------|
| 1 | [Environment & first simulation](lab1-environment.md) | Set up the Docker toolchain, build and simulate Croc `helloworld` | Tool/infrastructure bring-up, "hello world" of the platform | 3–4 |
| 2 | [RTL warm-up](lab2-rtl-warmup.md) | Timestamp counter + input synchronizer/edge detector as standalone modules, own testbench, lint clean | IP block design + unit verification | 4–6 |
| 3 | [Bus integration](lab3-bus-integration.md) | OBI register file + FIFO, `user_tdc` in the SoC, C driver, full-SoC simulation | SoC integration + driver bring-up | 8–12 |
| 4 | [Coincidence & interrupts](lab4-coincidence-irq.md) | Coincidence window logic, IRQ wiring, interrupt-driven software test | Feature completion + system-level verification | 6–10 |
| 5 | [Synthesis & place-and-route](lab5-synthesis-pnr.md) | Yosys + OpenROAD on IHP SG13G2, read timing/area reports | RTL-to-GDS implementation + static timing analysis | 4–6 |
| 6 | [Signoff & tapeout prep](lab6-signoff-tapeout.md) | KLayout GDS finishing, seal ring, fill, DRC, Tiny Tapeout submission plan | Physical signoff + manufacturing handoff | 4–6 |
| 7 *(optional)* | [Fine time: tapped delay line](lab7-fine-tdl.md) | Sub-cycle interpolation in standard cells (~350 ps starter, ~50 ps open-ended), STA characterization, calibration procedure | Mixed-signal block design in a digital flow | 10–15 |

Total: roughly **30–45 hours** for the core series (Labs 1–6), sized for a
semester lab track. The optional Lab 7 adds an advanced-track project
(spec'd as a draft extension in the [TDC spec](../docs/design/tdc-spec.md))
for students who finish early — or a seed for follow-up project work.

## Prerequisites chain

The labs are strictly sequential — each one builds on the artifacts of the
previous one:

```
Lab 1 (working container + simulated helloworld)
  └─> Lab 2 (lint-clean tdc_counter + tdc_sync_edge, unit testbench)
        └─> Lab 3 (user_tdc on the bus + C driver, full-SoC sim passes)
              └─> Lab 4 (coincidence + IRQ, interrupt test passes)
                    └─> Lab 5 (netlist + routed layout, timing met)
                          └─> Lab 6 (finished GDS + tapeout plan)
                                └─> Lab 7 (optional: fine-time delay line)
```

Knowledge you should bring: digital design basics (flip-flops, FSMs, timing),
SystemVerilog or Verilog seen at least once, and enough C to write a small
program. **Zero ASIC or EDA-tool experience is assumed** — that is what the
series teaches. Where physics or bus-protocol background is needed, the lab
sheets link the student docs under `docs/student/`, in particular the
[TDC theory chapter](../docs/student/04-tdc-theory.md).

## Deliverables & grading philosophy

Every lab sheet ends with two sections:

- **Deliverables** — a checklist of concrete artifacts (files, logs, reports)
  you commit or hand in. Rule of thumb: *everything must be reproducible from a
  clean checkout using only commands written in your lab report.* If a result
  cannot be regenerated, it does not count.
- **Checkpoint questions** — conceptual questions with **no published answers**.
  They are the basis of the sign-off discussion with your instructor (or your
  self-check if you work through the series alone). If you can answer them in
  your own words, you understood the lab; if not, revisit the background links.

Where the [spec](../docs/design/tdc-spec.md) is deliberately silent (e.g. what
happens when two channels fire in the same cycle), you must make a design
decision and **document it** — undocumented behavior is treated as a bug, just
like in a real design review.

## How to get help

In this order:

1. The **Common pitfalls** section of the current lab sheet — most problems are
   listed there.
2. The student docs in `docs/student/` and the
   [TDC spec](../docs/design/tdc-spec.md).
3. The [Croc README](../croc/README.md) — it documents the SoC, the memory map,
   and every flow script the labs use.
4. The ETH Zürich VLSI wiki at <https://vlsi.ethz.ch> — the course material
   behind Croc's flow (content licensed CC BY).
5. Your instructor, or an issue in this repository's tracker. Include the exact
   command you ran, the full error output, and which lab step you were on.

## Toolchain at a glance

All tools run inside the **IIC-OSIC-TOOLS** Docker container (maintained by
Harald Pretl, JKU Linz), pinned by `croc/docker-compose.yml` to
`hpretl/iic-osic-tools:2025.12` — the only officially supported version. The
target technology is **IHP SG13G2**, an open-source 130 nm PDK from IHP
(Leibniz Institute for High Performance Microelectronics, Germany), licensed
Apache-2.0. You install nothing on your machine except Docker and git.

## Attribution

- **Croc** is an educational SoC by **ETH Zürich and the University of
  Bologna** (PULP project), licensed under the **Solderpad Hardware License
  0.51** (hardware and scripts) and Apache 2.0 (software). It was first taped
  out in November 2024 as the chip *MLEM* and verified in silicon in early
  2026. When you modify Croc files in these labs, keep the original copyright
  headers and add a note describing your change.
- The teaching approach follows the ETH Zürich VLSI course series
  (<https://vlsi.ethz.ch>, content available under **CC BY**).
- The lab sheets and the TDC design itself are original material of this
  repository.
