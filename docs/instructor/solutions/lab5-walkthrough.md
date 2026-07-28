# Lab 5 Walkthrough — Synthesis & Place-and-Route (verified)

**Verified result:** full RTL-to-routed-design flow on the Lab 4 design.
**Timing met at 100 MHz**: setup WNS 0.00 / TNS 0.00, worst setup slack
**1.11 ns**; hold repaired (worst min-path slacks +0.03…+0.25 ns, MET);
route DRC report **empty**. Wall clock on the course laptop: synthesis
~25 min, backend `--all` ~85 min. Artifacts: `openroad/out/croc.def`
(50 MB), `croc.odb`, `croc_lvs.v`.

## Commands (inside the container)

```sh
cd /fosic/designs/croc/yosys    && ./run_synthesis.sh --synth
cd /fosic/designs/croc/openroad && ./run_backend.sh --all
```

## Synthesis numbers to expect

- `reports/croc_synth.rpt`: **"Found and reported 0 problems."** — the line
  students must find (any inferred latch shows up here).
- `reports/croc_area.rpt` tail: chip area for `croc_chip` ≈ **1.68 mm²**
  (with pad frame), sequential share ≈ 14.8%, ~5086 flip-flop cells.
- The netlist keeps hierarchy: ~4200 lines mention `tdc` — students can
  find their `IRQ_STATUS` flip-flops as `sg13g2_dfrbp`-family cells inside
  `user_tdc`.

## Reading the final report (`reports/05_croc.final.rpt`)

```
tns max 0.00
wns max 0.00
worst slack max 1.11
```

The instructive part is the critical path: **both** the worst setup and the
worst hold paths start at `i_croc_soc/i_rstgen…synch_regs_q_*` — the reset
synchronizer — ending in a UART FIFO register (min) and a core CSR (max).
The busiest paths in a small SoC are *infrastructure* (reset/clock
distribution), not the shiny new peripheral: the TDC is a few hundred cells
and nowhere near critical. Expect students to be surprised; it is the best
discussion hook of the lab.

Checkpoints land in `openroad/save/` as **`.zip` bundles**
(`01_croc.floorplan.zip` … `05_croc.final.zip`) — `load_checkpoint` with no
argument restores the newest; per-stage reruns resume from these instead of
restarting `--all`.

## Findings from this run

- CPU contention is real: running Verilator builds while the backend places
  slows both noticeably; schedule lab machines accordingly (findings-log 5.1
  for the wall-clock table).
- Everything else behaved exactly per the lab sheet — including the
  stale-flist hazard *not* firing because both flists were regenerated in
  Lab 3/4 (the `grep -c tdc` sanity check is worth 30 seconds of class time).
