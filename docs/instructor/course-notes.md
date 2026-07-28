# Course Notes — Pedagogy, Alignment, Licensing, Costs

Working material for the Lehrkonzept: why this course is built the way it is,
what it costs, whose work it builds on, and how to assess it. Companion to the
[instructor learning path](../../docs/instructor/learning-path.md); the technical
ground truth is the [TDC spec](../../docs/design/tdc-spec.md).

## Pedagogical rationale: one meaningful peripheral on a working SoC

The course is project-based by design: students carry **one concrete artifact**
— a PET-motivated time-to-digital converter — from specification through RTL,
bus integration, software, synthesis, place-and-route, and GDS signoff. Every
concept from the reading appears within days in the student's own design.

The load-bearing decision is that students **never start from a blank SoC**.
Croc's `croc_domain` (CVE2 core, SRAM, UART, JTAG debug, OBI crossbar) is
known-good and silicon-proven — taped out as the chip MLEM in November 2024 and
verified on real silicon in early 2026. Students own exactly one well-bounded
slot: the `UserDesign` demux port in `user_domain.sv`, a 4 KB register window,
and one interrupt line. Croc was built for this role; its README states it
"forgoes some configurability to increase readability of the RTL and scripts".
The pedagogical payoff:

- **Real integration, bounded blast radius.** Students face a real on-chip bus protocol (OBI v1.6.0), real interrupt plumbing, and real physical design — but a mistake in their block cannot brick the labs, and the diff that matters stays reviewable ([Lab 3](../../labs/lab3-bus-integration.md)).
- **Hardware/software co-design from week one.** The 4 KiB SRAM and JTAG-boot constraints are genuine embedded constraints, not classroom simplifications.
- **An honest domain anchor.** Coincidence detection of gamma-photon pairs is how PET scanners actually work; the coarse-counter TDC is deliberate lab scope, with fine interpolation (delay-line/Vernier) kept as a discussion topic in `docs/student/04-tdc-theory.md`.
- **Calibrated ambition.** MLEM — a full chip, not one peripheral — was completed in eight weeks by two ETHZ bachelor students. One peripheral across six labs is demanding but demonstrably fair.

### The proven model: ETH Zurich, Spring 2025

This is not an untested concept. ETH rebuilt its curricular VLSI 2 course
around Croc and fully open tools; the published outcome (arXiv:2606.25673):

| Metric (Spring 2025, ETH VLSI 2)     | Result |
|--------------------------------------|--------|
| Students completing the course       | 65     |
| Projects completed                   | 33     |
| Projects with manufacturable layouts | 30     |
| Designs selected as tapeout candidates | 18   |
| Designs fabricated                   | 5      |
| Chips already characterized in silicon | 1 (baseline, "microcontroller-class functionality") |

The 65-students/33-projects ratio also validates our default team size of two.
The same paper states the teaching material and tool flow are "freely
accessible under a Creative Commons license, making the approach substantially
more scalable and transferable to other universities and training programs" —
which is precisely what this repository does.

## SwissChips alignment

SwissChips is a three-year transitional measure (2024–2026) jointly led by
CSEM, EPFL and ETH, funded by SERI: CHF 26 million federal plus CHF 7.8 million
from the three institutions, CHF 33.8 million total, headed by Prof. Christoph
Studer. Two facts make it directly relevant to an OST course:

1. **We are explicitly in scope.** Per ETH D-ITET's announcement, SwissChips infrastructure and technology are "available to all Swiss universities, universities of applied sciences and research institutions" — Fachhochschulen included.
2. **This exact stack is a SwissChips product.** Croc's development was "supported through the SwissChips Initiative" (arXiv:2502.05090), ETH's VLSI 2 now runs "mainly open source tools and technologies", and Tiny Tapeout's IHP shuttles — our capstone vehicle — are partially funded by SwissChips.

The framing sentence for the Lehrkonzept: *SwissChips funds open IC-design
education → ETH rebuilt VLSI 2 on open tools and the IHP open PDK around Croc →
the material is CC-licensed and stated to be transferable → OST, via IMES
(which already develops application-specific CMOS circuits professionally),
brings the first fully open RTL-to-GDS teaching flow to the Fachhochschule
level.*

## Why open tools and an open PDK

- **Auditability.** Every flow step is a readable, version-controlled script in the repo — Yosys Tcl, five numbered OpenROAD stages, KLayout Python. Students can inspect what the tools do, and results reproduce bit-for-bit in CI on free GitHub-hosted runners (croc's own CI runs the full RTL-to-GDS flow there). None of this is possible with license-locked binaries and NDA decks.
- **Zero license cost, zero gatekeeping.** The ETH course paper is explicit: eliminating "limited tool licenses, NDA-restricted PDKs, and closed-source hardware IPs" removes the administrative and accessibility barriers to hands-on RTL-to-GDS education. No license server, no seat counting, no per-student NDA. Students keep the complete flow on their own laptops after the semester ends.
- **European sovereignty via IHP.** IHP SG13G2 is the only fully open-source PDK (Apache-2.0, no NDA) with a **European fab**: IHP – Leibniz Institute for High Performance Microelectronics, Frankfurt (Oder), Germany. Swiss/EU students can tape out without US foundry paperwork. And it is not a toy node: 130 nm SiGe:C BiCMOS with HBTs up to fT 350 GHz / fmax 450 GHz — the same PDK IMES-adjacent research can use in earnest.

## Attribution and licensing

Summary of whose work is whose. Full obligations follow the Solderpad 0.51
redistribution terms (keep the license text, keep upstream headers, mark
modified files).

| Material | Origin | License | Our handling |
|---|---|---|---|
| Croc RTL + flow scripts (`croc/`) | ETH Zurich & University of Bologna (PULP) | Solderpad Hardware License 0.51 | Keep `LICENSE.md`; never strip copyright/SPDX headers; add a change notice + our copyright line to files we modify (`user_domain.sv`, `user_pkg.sv`, `Bender.yml`) |
| Croc software (`croc/sw/`) | ETH Zurich & University of Bologna | Apache-2.0 | Same header retention for modified files |
| ETH VLSI wiki content we adapt | Integrated Systems Laboratory, ETH Zürich | CC BY (4.0) | TASL attribution (title, author, source, license) + "changes made" note wherever adapted |
| Croc papers | arXiv:2502.05090, arXiv:2606.25673 | — | Cite in course bibliography |
| IHP SG13G2 PDK | IHP GmbH | Apache-2.0 | Consumed as croc submodule, unmodified |
| IIC-OSIC-TOOLS container | JKU Linz (H. Pretl) | Container of open tools | Pulled from registry; we redistribute nothing |
| **Our TDC RTL + scripts** | **OST (this repo)** | **SHL-0.51** (consistency with upstream) | New files, our copyright |
| **Our labs, specs, slides** | **OST (this repo)** | **CC BY 4.0** | Mirrors ETH's CC-licensed-material practice |

Header pattern for modified croc files:

```
// Copyright 2024 ETH Zurich and University of Bologna.
// Copyright 2026 OST - Ostschweizer Fachhochschule.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51
// Modified by OST Rapperswil: <what changed, e.g. added user_tdc subordinate>.
```

## Infrastructure cost

Approximate, per cohort. The point for the Lehrkonzept: the marginal cost of a
seat is a student's own laptop.

| Item | This course (open flow) | Conventional EDA lab |
|---|---|---|
| EDA tools | CHF 0 — IIC-OSIC-TOOLS container (150+ tools: Yosys, OpenROAD, Verilator, KLayout, …) | Commercial licenses: recurring fees, license server, admin overhead |
| PDK | CHF 0 — IHP SG13G2, Apache-2.0, no NDA | NDA-restricted deck, per-student paperwork |
| Compute | Student laptop: ≥20 GB free disk, ~4.5 GB image download; native amd64 **and** arm64 (Apple Silicon works) | Dedicated licensed workstations or VDI |
| Lab room | Any room; VNC mode runs the full desktop in a browser | Fixed lab with licensed seats |
| CI / reproducibility | Free GitHub-hosted runners; full flow fits croc's proven 180-min budget (optional self-hosted runner as accelerator, CHF 0 with existing hardware) | Generally impossible off-site under license terms |
| Silicon (capstone) | Tiny Tapeout IHP tile ~USD 150–300 incl. chip + demo board; extra tiles ~USD 50 | Conventional MPW blocks: orders of magnitude more, plus export/NDA logistics |

One-time instructor cost: the 2–3 week ramp in the
[learning path](../../docs/instructor/learning-path.md).

## Assessment ideas per lab

Assess artifacts, not exams — each lab already produces gradeable evidence.

- **[Lab 1](../../labs/lab1-environment.md)** (pass/fail gate): `Hello World from Croc!` log from the student's own machine + short memory-map quiz (where is the UART? where does the user domain start?). Purpose: flush out environment problems before they cost lab time.
- **[Lab 2](../../labs/lab2-rtl-warmup.md)**: standalone modules + self-checking testbench, lint-clean. Grade the *testbench* as heavily as the RTL: counter wrap tested? edge detector correct when the input is high at reset?
- **[Lab 3](../../labs/lab3-bus-integration.md)**: live demo of register write/readback from C in full-SoC simulation, plus a code review against the OBI rules (gnt not combinational from req, one rvalid per request, `aid` echoed as `rid`). Include diff discipline: only the documented files touched, both flists regenerated. Oral check: "what happens on a read of an unmapped user address, and why?"
- **[Lab 4](../../labs/lab4-coincidence-irq.md)**: short test report with waveforms: coincidence inside / outside / exactly at WINDOW; interrupt latency in cycles; IRQ_STATUS W1C demonstrated; COINC_COUNT vs. stimulus count.
- **[Lab 5](../../labs/lab5-synthesis-pnr.md)**: written interpretation of the reports, not the raw run: the TDC's area share, what dominates it, the critical path and one concrete change that would improve it. This is where report-reading literacy — the actual professional skill — gets graded.
- **[Lab 6](../../labs/lab6-signoff-tapeout.md)**: a GDS the student can navigate live in KLayout + a one-page signoff summary (what was checked, what remains before real tapeout). Optional bonus: a Tiny Tapeout submission dry run.
- **Capstone** (selected teams): a TT-ready port of the TDC that passes the Tiny Tapeout harness build, plus a silicon characterization plan.

Team size: two, per the ETH ratio and the MLEM precedent.

## Tiny Tapeout capstone: how the budget works

- **Vehicle:** Tiny Tapeout shuttles on IHP SG13G2 — same PDK, same open tools as the labs. Roughly **two IHP shuttles per year** (25a/25b/26a pattern). Reference timeline: ttihp26a opened 2025-11-25, closed 2026-03-23, silicon expected around September 2026, delivered boards possibly stretching into early 2027.
- **Cost:** order of ~USD 150–300 for one digital tile *including* the fabricated ASIC and a pre-assembled demo/breakout board; additional digital tiles ~USD 50; analog pins cost extra. **Always verify against the live calculator at tinytapeout.com before publishing numbers to students.** Illustration: sponsoring the three best teams ≈ USD 500–1000 per year — decoration-budget territory, and SwissChips already part-funds the IHP shuttles themselves.
- **Calendar fit:** submit at the end of the spring semester; silicon returns 6–9 months later (up to ~a year including boards) — exactly one semester offset, so chip bring-up and characterization become a follow-on project or thesis. This mirrors the ETH pipeline where student designs proceeded from course to fabricated, characterized silicon.
- **Scope caveat (plan for it, don't discover it):** Tiny Tapeout uses its own LibreLane-based tile harness, so the submission is a **port of the TDC block into the TT template**, not the Croc SoC. The port is [Lab 6](../../labs/lab6-signoff-tapeout.md)'s "tapeout prep" in miniature and a well-scoped capstone task in itself.

## Sources

- Croc repository and README — github.com/pulp-platform/croc (Solderpad 0.51 / Apache-2.0; MLEM history).
- P. Sauter et al., *Croc: An End-to-End Open-Source Extensible RISC-V MCU Platform to Democratize Silicon*, arXiv:2502.05090.
- E. Zelioli et al., *Croc: Training the Next Generation Chip Designers on Domain-Specific End-to-End Open Source Silicon*, arXiv:2606.25673 (Spring 2025 numbers).
- ETH VLSI wiki — vlsi.ethz.ch (CC BY).
- SwissChips — swisschips.ethz.ch; ETH D-ITET news, Feb 2024 (funding, accessibility statement).
- IHP Open PDK — github.com/IHP-GmbH/IHP-Open-PDK.
- Tiny Tapeout — tinytapeout.com (ttihp shuttle pages, price calculator).
