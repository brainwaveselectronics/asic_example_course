# Instructor Solutions — Verified Lab Path

This directory documents a **complete, executed walkthrough of all labs**:
every command was actually run, every simulation actually passed, and the
walkthroughs record what happened — including the mistakes worth knowing
about. Reference code lives here in two forms:

- `code/` — a mirror of every file the labs add or modify, in its
  croc-relative location (e.g. `code/rtl/user_domain/user_tdc.sv` belongs at
  `croc/rtl/user_domain/user_tdc.sv`). Includes the cocotb Option-B benches
  (`code/rtl/user_domain/cocotb/`, 13 tests / 5 DUTs, run via
  `./ci/run.sh unit` — findings-log section "cocotb track").
- `croc-changes.patch` — one `git diff` over the croc submodule covering the
  *modifications* to existing croc files (`user_pkg.sv`, `user_domain.sv`,
  `Bender.yml`). Apply with `git -C croc apply
  docs/instructor/solutions/croc-changes.patch`, then copy `code/` over
  `croc/`.

> **Visibility warning.** The lab sheets promise "no published answers" for
> checkpoint questions and expect students to design `user_tdc` themselves.
> If students get access to this repository, move this `solutions/`
> directory to a private location (separate private repo or a branch they
> cannot see) **before** the course starts. Checkpoint questions are
> deliberately *not* answered here, so sign-off discussions stay meaningful.

**For a sequential review, start with [run-through.md](run-through.md)** —
all seven labs in order: solution files, exact commands, and the verified
result at every step, in one document.

**For debugging support, start with [findings-log.md](findings-log.md)** —
every pitfall and interesting fact from the run, in one grep-able table,
keyed by the symptom a student will actually show you.

## Walkthroughs

| Lab | Walkthrough | Verified result |
|-----|-------------|-----------------|
| 1 | [lab1-walkthrough.md](lab1-walkthrough.md) | `Hello World from Croc!` over JTAG-boot + UART in Verilator |
| 2 | [lab2-walkthrough.md](lab2-walkthrough.md) | Unit bench `PASS`, both modules lint-clean |
| 3 | [lab3-walkthrough.md](lab3-walkthrough.md) | `test_tdc` all 5 phases pass in full-SoC simulation |
| 4 | [lab4-walkthrough.md](lab4-walkthrough.md) | `test_tdc_irq` all phases pass; interrupt through the bootrom chain |
| 5 | [lab5-walkthrough.md](lab5-walkthrough.md) | Synthesis + full OpenROAD backend, timing met at 100 MHz |
| 6 | [lab6-walkthrough.md](lab6-walkthrough.md) | Sealed, metal-filled GDS; sample tapeout plan |
| 7 | [lab7-walkthrough.md](lab7-walkthrough.md) | TDL unit bench pass; chain survives synthesis intact |

Each walkthrough lists: the exact commands, the wall-clock cost, the
artifacts to check, the design decisions taken (and why), and a **Findings**
section — real mistakes made during this verification run and their
symptoms, which are the most valuable thing to have in your head when a
student brings you a broken build.

Also here: [tapeout-plan-sample.md](tapeout-plan-sample.md) — a worked
example of the Lab 6 tapeout-plan deliverable (grading reference).

## Where the solution code actually runs

The RTL and software live in the **croc submodule working tree** (that is
where the flows find them); the croc *gitlink* stays pinned at upstream —
this repository cannot commit files inside the submodule. `code/` +
`croc-changes.patch` are therefore the durable copy: a fresh clone
reproduces the solved state with the patch + copy step from the top of this
file, and the nested-PDK submodule init from the Lab 6 walkthrough.
