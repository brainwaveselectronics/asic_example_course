# Lab 6 Walkthrough — Signoff & Tapeout Prep (verified)

**Verified result:** complete finishing chain on the routed Lab 5 design —
die 1916 µm × 1916 µm (from the DEF's `DIEAREA`, DEF units 1000/µm):

| Step | Command | Artifact |
|------|---------|----------|
| DEF → GDS merge | `./run_finishing.sh --gds` | `out/croc.gds.gz` (14.3 MB) |
| Seal ring | `./run_finishing.sh --seal` | `out/seal_ring.gds.gz` + `out/croc.sealed.gds.gz` |
| Metal fill | `./run_finishing.sh --fill-metal` | `out/croc.metfilled.gds.gz` (15.3 MB) |

The Activ fill (`--fill`) was skipped per the lab sheet's own guidance
(slow); a real tapeout runs it.

## The instructive failure (now a lab-sheet warning)

The **first** `--seal` run died: `ModuleNotFoundError: No module named
'cni'` out of the PDK's `sealring.py`, an empty `gen_seal.log`, and then
`--fill-metal` failing on the missing `croc.sealed.gds.gz`. Root cause: the
seal-ring generator uses the PDK's PyCell library, and the `cni` module it
imports lives in `pycell4klayout-api` — a **nested submodule inside the
PDK** that the course's minimal Lab 1 checkout deliberately does not fetch.
One command fixes it (now in the Lab 6 sheet):

```sh
cd croc/ihp13/pdk && git submodule update --init \
  ihp-sg13g2/libs.tech/klayout/python/pycell4klayout-api \
  ihp-sg13g2/libs.tech/klayout/python/pypreprocessor
```

Notably, the plain DEF→GDS merge does *not* need it — students only hit
this at the seal step, deep into the lab. Findings-log 6.1.

## Signoff DRC note

The PDK's KLayout rule decks live at
`croc/ihp13/pdk/ihp-sg13g2/libs.tech/klayout/tech/drc/rule_decks/`
(`sg13g2_maximal.drc`, `antenna.drc`, `density.drc`, …) — the lab's
"discover them with `ls`" task lands there. A full `sg13g2_maximal` run on
the filled full-chip GDS is a long, memory-hungry job; for the course
sign-off, the density and antenna decks on the sealed+filled GDS are the
practical scope, with the maximal deck as the "leave it running" option.

## Tapeout plan deliverable

A worked sample (pin budget onto the Tiny Tapeout tile, SPI register bridge,
bring-up sequence reusing the Lab 4 self-calibration) is in
[tapeout-plan-sample.md](tapeout-plan-sample.md) — grading reference, not a
handout.
