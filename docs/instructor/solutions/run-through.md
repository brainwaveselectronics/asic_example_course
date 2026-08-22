# The Complete Run-Through — All Labs, Step by Step, with Solutions

One sequential document: from an empty machine to a sealed GDS and the fine-
timestamp extension, with every command, every solution file, and the result
you must see at each step. All numbers below are from the verified execution
run of 2026-07-28 (image `2025.12`, Verilator 5.042, cocotb 2.0.1, Icarus
13.0). Detail per lab lives in the [walkthroughs](README.md); pitfalls in the
[findings log](findings-log.md).

**Two ways to use this document:**

- **Review mode** (your machine, today): the solution files are already
  applied in the `croc/` working tree — skip every "put the solution in
  place" step and just run the commands.
- **Student mode** (fresh run): reset croc to pristine first —
  `git -C croc checkout . && git -C croc clean -fd rtl/user_domain sw` —
  then at each lab copy the listed files from
  [`code/`](code/) into `croc/` (paths map 1:1) and apply
  [`croc-changes.patch`](croc-changes.patch) once at Lab 3.

---

## Step 0 — Machine preparation (once; ~30 min plus downloads)

1. Install Docker (Engine + compose on Linux) and git. ~50–80 GB free disk.
2. Clone and initialize (three submodule levels — the third one is the
   lesson of finding 6.1):

   ```sh
   git clone git@github.com:brainwaveselectronics/asic_example_course.git
   cd asic_example_course
   git submodule update --init croc
   cd croc && git submodule update --init ihp13/pdk
   cd ihp13/pdk && git submodule update --init \
     ihp-sg13g2/libs.tech/klayout/python/pycell4klayout-api \
     ihp-sg13g2/libs.tech/klayout/python/pypreprocessor
   ```

3. Pull the container and smoke-check (from `croc/`):
   `./scripts/start_linux.sh`, then `verilator --version` inside.
   First pull: ~4.5 GB compressed, 15.8 GB unpacked.

Everything below runs **inside the container** at `/fosic/designs/croc`
unless marked *(host)*.

---

## Lab 1 — Environment & first simulation (~30 min)

No solution files — this lab is mechanical by design.

```sh
cd sw && make all
cd ../verilator && ./run_verilator.sh --build --run ../sw/bin/helloworld.hex
```

**Must see** (in the console and `verilator/croc.log`):

```
[UART] Hello World from Croc!
[JTAG] Simulation finished: SUCCESS
```

(One-shot equivalent from the host: `./ci/run.sh sim`.) While it builds,
read `rtl/croc_pkg.sv` (`UserBaseAddr = 0x2000_0000`) and `sw/config.h`
(`TB_FREQUENCY 20000000`) — both are lab deliverable questions.

## Lab 2 — RTL warm-up (~half a day as a student; 1 h as review)

**Solution files** → `croc/rtl/user_domain/`:
`tdc_counter.sv`, `tdc_sync_edge.sv`, `tb_tdc_units.sv`.
The design decision to know: **all three synchronizer stages reset to 1**,
which provably emits no spurious edge for any pre-reset input level
(walkthrough has the case analysis).

```sh
cd rtl/user_domain
verilator --lint-only -Wall tdc_counter.sv          # clean, file by file!
verilator --lint-only -Wall tdc_sync_edge.sv
verilator --binary --timing --timescale 1ns/1ps -j 0 \
  --top tb_tdc_units tdc_counter.sv tdc_sync_edge.sv tdc_coinc_check.sv tb_tdc_units.sv
./obj_dir/Vtb_tdc_units
```

**Must see:** `[tb] short-pulse observation: 0 pulse(s) …` then `PASS`.
(In student mode before Lab 4 exists, drop `tdc_coinc_check.sv` from the
command and comment the bench's Lab-4 block.)

**Option B (cocotb):** `cd cocotb && make DUT=tdc_counter` — result table,
3/3 PASS.

## Lab 3 — Bus integration (~1–2 days as a student; 1 h as review)

**Solution files** → `croc/rtl/user_domain/`: `tdc_pkg.sv`, `tdc_fifo.sv`,
`user_tdc.sv`; → `croc/sw/`: `lib/inc/tdc.h`, `lib/src/tdc.c`,
`test/test_tdc.c`. **Modified croc files** (the patch): `rtl/user_pkg.sv`
(window narrowed to 4 KB), `rtl/user_domain.sv` (TDC instantiated, events
from `gpio_in_sync_i[7:4]`), `Bender.yml` (package + modules registered).

Solution ideas to review: the OBI five rules implemented soc_ctrl-style
(`gnt=1`, registered A-phase, `rvalid` one cycle later); per-channel
*pending* registers + lowest-channel-first arbiter for simultaneous edges;
byte-enable **merge** semantics (documented deviation from upstream).

```sh
cd verilator && ./run_verilator.sh --flist
cd ../yosys   && ./run_synthesis.sh --flist       # BOTH lists, always
grep -c tdc ../verilator/croc.f src/croc.flist    # sanity: >0 in both
cd ../sw && make all                              # -> bin/test/test_tdc.hex
cd ../verilator && ./run_verilator.sh --build --run ../sw/bin/test/test_tdc.hex
```

**Must see:** `P1 ok` … `P5 ok`, then `SUCCESS`. The five phases: register
readback, empty-FIFO semantics, single event via GPIO loopback, monotonic
timestamps, overflow-sticky + flush.

## Lab 4 — Coincidence & interrupts (~1 day as a student; 1 h as review)

**Solution files:** `tdc_coinc_check.sv` (new, wrap-correct comparator),
extensions inside `user_tdc.sv` (pairing state, unified IRQ set/clear,
`irq_o` as a level), `user_domain.sv` interrupt wiring
(`interrupts_o = {3'b000, tdc_irq}`), `sw/test/test_tdc_irq.c`.

Facts to have ready: user IRQ 0 = **RISC-V fast interrupt 20** (`mie` bit
20); CVE2 fast IRQs are **level-sensitive** → the handler must W1C the
peripheral first; and the run's best story — the **stale-status bug**
(clear `IRQ_STATUS` *before* enabling, or an old bit traps instantly).

```sh
cd verilator && ./run_verilator.sh --flist && cd ../yosys && ./run_synthesis.sh --flist
cd ../sw && make all
cd ../verilator && ./run_verilator.sh --build --run ../sw/bin/test/test_tdc_irq.hex
```

**Must see:** `P1 ok`, `d=1BE`, `P2 ok`, `P3 ok`, `P4 ok`, `SUCCESS` —
polling coincidence (same-cycle events, identical timestamps), the
self-calibrated window (446 cycles measured, then both sides of the
window), the real interrupt through the bootrom chain (exactly one), and
threshold-crossing semantics.

**Option B:** `cd rtl/user_domain/cocotb && make DUT=tdc_coinc_check` —
one-line Python model vs. 500 random vectors.

## Lab 5 — Synthesis & place-and-route (~2 h machine time)

No new files. Two commands, then read reports:

```sh
cd yosys    && ./run_synthesis.sh --synth      # ~25 min
cd ../openroad && ./run_backend.sh --all       # ~85 min
```

**Must see:**

- `yosys/reports/croc_synth.rpt`: **"Found and reported 0 problems."**
- `yosys/reports/croc_area.rpt` tail: chip area ≈ **1.68 mm²** (croc_chip
  incl. pads), ~14.8% sequential.
- `openroad/reports/05_croc.final.rpt`: `tns max 0.00`, `wns max 0.00`,
  `worst slack max 1.11` → **timing met at 100 MHz**; hold MET
  (+0.03 ns worst).
- `openroad/reports/04_croc_route_drc.rpt`: **empty** (zero violations).
- Talking point: the critical paths start at the **reset synchronizer**
  (`i_rstgen…synch_regs`), not in the TDC or the core.

GUI tour: `./run_backend.sh --open scripts/startup.tcl`, then
`load_checkpoint` (no argument = newest `save/*.zip`), highlight
`user_tdc` in the hierarchy browser.

## Lab 6 — Signoff & tapeout prep (~30 min machine time)

Requires the nested PyCell submodules from Step 0 (otherwise:
`ModuleNotFoundError: No module named 'cni'` at the seal step).

```sh
cd klayout
./run_finishing.sh --gds          # -> out/croc.gds.gz        (14.3 MB)
./run_finishing.sh --seal         # -> out/croc.sealed.gds.gz
./run_finishing.sh --fill-metal   # -> out/croc.metfilled.gds.gz (15.3 MB)
klayout out/croc.metfilled.gds.gz # look at it - die 1916 x 1916 um
```

DRC decks to point students at:
`ihp13/pdk/ihp-sg13g2/libs.tech/klayout/tech/drc/rule_decks/`
(`sg13g2_maximal.drc`, `antenna.drc`, `density.drc`). The written
deliverable's reference: [tapeout-plan-sample.md](tapeout-plan-sample.md).

## Lab 7 — Fine time: tapped delay line (optional; ~1–2 h as review)

**Solution files:** `tdc_delay_line.sv` (chain + double-register + popcount
encoder), `tb_tdc_delay_line.sv`, v0.2 registers in
`tdc_pkg.sv`/`user_tdc.sv`, `sw/test/test_tdc_fine.c`, cocotb bench.
The finding to remember: the sim/synth split is `` `ifdef SYNTHESIS `` —
**not** `VERILATOR`, which croc's yosys flist also defines (finding 7.5).

```sh
# 1. Unit bench (the physics: 35-point phase sweep)
cd rtl/user_domain
verilator --binary --timing --timescale 1ns/1ps -j 0 \
  --top tb_tdc_delay_line tdc_delay_line.sv tb_tdc_delay_line.sv
./obj_dir/Vtb_tdc_delay_line                   # -> PASS
cd cocotb && make DUT=tdc_delay_line           # same, in Python

# 2. Full-SoC plumbing (format switch, raw readout)
cd ../../../verilator && ./run_verilator.sh --flist
cd ../yosys && ./run_synthesis.sh --flist
cd ../sw && make all
cd ../verilator && ./run_verilator.sh --build --run ../sw/bin/test/test_tdc_fine.hex
#   -> P1 ok, fine=1E, P3 ok, P4 ok (raw 0x3FFFFFFF), P5 ok, SUCCESS

# 3. The chain survives synthesis
cd ../yosys && ./run_synthesis.sh --synth
grep -c 'sg13g2_dlygate4sd3_1' out/croc_yosys.v   # -> exactly 60 (2 x 30)
```

---

## The one-table summary (for the application)

| Stage | Verified result |
|-------|-----------------|
| Simulation (Labs 1–4, 7) | 5 programs, every check green, JTAG-boot `SUCCESS` |
| Unit verification | SV benches PASS + 13 cocotb tests / 5 DUTs PASS |
| Synthesis | 0 problems, TDC hierarchy preserved, 1.68 mm² |
| Place & route | Timing met at 100 MHz (WNS 0.00, slack 1.11 ns), route DRC clean |
| Signoff | Sealed, metal-filled GDS, die 1916 × 1916 µm |
| Extension | 30-tap delay line: unit + plumbing + 60 protected cells in netlist |

Fourteen findings from executing the labs are folded back into the lab
sheets and cataloged in [findings-log.md](findings-log.md) — the strongest
evidence in the Lehrkonzept that this course is *tested*, not just written.

Before students ever see the repository: move this `solutions/` directory
somewhere private.
