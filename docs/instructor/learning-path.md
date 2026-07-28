# Instructor Learning Path (2–3 Weeks)

A self-study plan for the instructor: a professional engineer who is new to this
exact stack (Croc, OBI, Bender, Yosys/OpenROAD/KLayout, IHP SG13G2) and learning
while building the course. The principle throughout: **do every lab yourself
before students see it, then build the reference TDC implementation as your
answer key.** Budget roughly half a working day per entry; 15 entries fit into
2–3 calendar weeks with slack.

Canonical references you will keep open the whole time:

- [TDC spec](../../docs/design/tdc-spec.md) — the single source of truth for the register map and lab numbering.
- Croc README ([croc/README.md](../../croc/README.md)) and the architecture diagram [croc/doc/croc_arch.svg](../../croc/doc/croc_arch.svg).
- The OBI v1.6.0 spec, linked from the croc README: <https://github.com/openhwgroup/obi/blob/072d9173c1f2d79471d6f2a10eae59ee387d4c6f/OBI-v1.6.0.pdf>.
- ETH VLSI wiki: <https://vlsi.ethz.ch> (VLSI 2 lecture notes and tool pages; content CC BY).
- Hubert Kaeslin, *Top-Down Digital VLSI Design: From Architectures to Gate-Level Circuits and FPGAs*, Morgan Kaufmann, ISBN 978-0-12-800730-3 — the book the ETH course series relies on. It covers the front end (through gate level); for back-end topics you will lean on the ETH wiki lecture notes instead.

## Day 0 — Verilog/SystemVerilog refresher (parallel track)

Design-subset SystemVerilog is what this course needs — not UVM, not the
verification language. Ordered by payoff per hour:

1. **HDLBits** (<https://hdlbits.01xz.net>) — interactive exercises with
   instant feedback, from gates to FSMs. The single best refresher; two or
   three evenings alongside Week 1. Do the *sequential logic* and *FSM*
   tracks at minimum.
2. **Cliff Cummings' SNUG papers** (<http://www.sunburst-design.com/papers/>)
   — the canon. Before Lab 2: *"Nonblocking Assignments in Verilog
   Synthesis, Coding Styles That Kill!"*; before Labs 2/4: his
   clock-domain-crossing papers. These map 1:1 onto the course's sync/edge
   material.
3. **S. Sutherland, "SystemVerilog for Design", 2nd ed.** (Springer) — what
   the synthesizable subset *means*: `always_ff`/`always_comb` semantics,
   packages, interfaces. The book equivalent of the mistakes Lab 2's
   pitfalls list warns about.
4. **lowRISC Verilog style guide**
   (<https://github.com/lowRISC/style-guides>) — the style Ibex/CVE2 and the
   PULP ecosystem follow; skimming it explains why croc code looks the way
   it does (suffixes `_i/_o/_q/_d`, `rst_ni`, one module per file).
5. **chipverify.com SystemVerilog pages** — quick construct-by-construct
   reference when something in croc's RTL looks unfamiliar.
6. **IEEE Std 1800-2017** — free via the IEEE GET program; the authority
   when a tool disagrees with your expectation (reserved words like `dist`
   and `before` included — see the solutions findings log).

## Week 1 — Environment, architecture, front end

### Day 1 — Environment up ([Lab 1](../../labs/lab1-environment.md) as a student)

**Read:** croc README top to bottom; the IIC-OSIC-TOOLS README (github.com/iic-jku/IIC-OSIC-TOOLS); ETH wiki main page and tools pages (Verilator, Yosys, OpenROAD, KLayout, GTKWave).

**Do:** Check `df -h` first — the container needs **at least 20 GB free disk** (the image is ~4.5 GB compressed, `hpretl/iic-osic-tools:2025.12`, the only version croc officially supports). Then:

```sh
git submodule update --init --recursive
./scripts/start_linux.sh        # X11 shell; or ./scripts/start_vnc.sh (browser at localhost, password abc123)
# inside the container, at /fosic/designs/croc:
cd sw && make all
cd ../verilator && ./run_verilator.sh --build --run ../sw/bin/helloworld.hex
```

**You are on track if:** `Hello World from Croc!` appears in `verilator/croc.log`; you know which start script each student OS will use (Linux/macOS X11 or VNC, Windows `start_vnc.bat`); you noted how long the image pull took on your connection.

### Day 2 — Croc architecture on paper

**Read:** Kaeslin Ch. 1 *Introduction to Microelectronics* and Ch. 3 *From Algorithms to Architectures*; [croc/doc/croc_arch.svg](../../croc/doc/croc_arch.svg); then the RTL in this order: [croc/rtl/croc_pkg.sv](../../croc/rtl/croc_pkg.sv) (address map, OBI configs), [croc/rtl/croc_soc.sv](../../croc/rtl/croc_soc.sv), [croc/rtl/croc_domain.sv](../../croc/rtl/croc_domain.sv), [croc/rtl/user_pkg.sv](../../croc/rtl/user_pkg.sv), [croc/rtl/user_domain.sv](../../croc/rtl/user_domain.sv).

**You are on track if:** you can redraw the SoC block diagram from memory and recite the map: SRAM 4 KiB at `0x1000_0000` (boot address), peripherals at `0x0300_xxxx`, user domain `0x2000_0000–0x8000_0000` with the `UserDesign` slot decoding `0x2000_0000–0x3000_0000`; you can explain that the only boot path is JTAG (the testbench preloads programs over it); you know `user_domain.interrupts_o` feeds the core's fast-IRQ lines.

### Day 3 — OBI deep dive

**Read:** OBI v1.6.0 spec, A-channel (req/gnt) and R-channel (rvalid) handshakes; then [croc/rtl/obi/obi_err_sbr.sv](../../croc/rtl/obi/obi_err_sbr.sv) — the minimal subordinate croc instantiates as the user-design placeholder — and the `MgrObiCfg`/`SbrObiCfg` localparams in `croc_pkg.sv`.

**Do:** Read [croc/rtl/test/tb_croc_soc.sv](../../croc/rtl/test/tb_croc_soc.sv) and [croc/rtl/test/croc_vip.sv](../../croc/rtl/test/croc_vip.sv) to see how `jtag_load_hex` boots the sim.

**You are on track if:** you can state, without notes, the three protocol facts every student will trip on: (1) `UseRReady=0` — there is no response backpressure, the manager consumes the response in the cycle `rvalid` is high; (2) `CombGnt=0` — `gnt` must not combinationally depend on `req`; (3) subordinate `IdWidth=3` — you must echo `aid` back as `rid` or the interconnect misroutes responses. Bonus: explain why the default user region returns `0xBADCAB1E` with `err` set.

### Day 4 — RTL warm-up ([Lab 2](../../labs/lab2-rtl-warmup.md) as a student)

**Read:** Kaeslin Ch. 6 *The Case for Synchronous Design*, Ch. 7 *Clocking of Synchronous Circuits*, and especially Ch. 8 *Acquisition of Asynchronous Data* — the 2-FF synchronizer chapter is literally the TDC input stage. Keep Ch. 4 *Circuit Modeling with Hardware Description Languages* as a reference.

**Do:** Lab 2 yourself: free-running counter + 2-FF synchronizer + rising-edge detector as standalone modules with a self-checking testbench; run `verilator --lint-only` and croc's `scripts/run_checks.sh` style checks.

**You are on track if:** your edge detector emits exactly one single-cycle pulse per input edge, behaves at reset with the input already high, and your testbench checks counter wrap-around. Lint is clean.

### Day 5 — TDC spec review and skeleton

**Read:** [TDC spec](../../docs/design/tdc-spec.md) critically, register by register (CTRL `0x00` … COINC_COUNT `0x20`); Kaeslin Ch. 5 *Functional Verification* for how you'll test it.

**Do:** Sketch the `user_tdc` microarchitecture: OBI register file, 16-deep × 32-bit FIFO, 28-bit coarse counter, coincidence compare on ch0/ch1. Start the register-file skeleton. Log spec decisions that need resolving — the known one: the croc README reserves `0x2000_0000–0x2000_1000` for an optional user info ROM, while the spec puts the TDC base at `croc_pkg::UserBaseAddr` (= `0x2000_0000`). Decide and record the resolution **before** Lab 3 material is frozen.

**You are on track if:** you have a one-page block diagram covering all nine registers, and a written list of edge cases (FIFO read-pop returning `0xFFFFFFFF` when empty, sticky OVERFLOW cleared by FIFO_FLUSH, COINC_COUNT cleared on ENABLE 0→1, events on both channels in the same cycle).

## Week 2 — Bus integration, datapath, interrupts

### Days 6–7 — Bus integration ([Lab 3](../../labs/lab3-bus-integration.md) as a student)

**Do:** The full integration loop, exactly as students will:

1. Put the TDC package file at the Bender.yml "packages" insertion point and the module files at the "modules" insertion point (packages must compile before importers).
2. Replace `i_your_design_goes_here` (the `obi_err_sbr`) in `user_domain.sv` with your `user_tdc`, driven by `user_design_obi_req`/`user_design_obi_rsp`.
3. Regenerate **both** file lists — this is the habit to drill:

```sh
cd yosys     && ./run_synthesis.sh --flist
cd ../verilator && ./run_verilator.sh --flist
```

4. Write the driver using croc's software auto-discovery — `sw/lib/src/tdc.c`, `sw/lib/inc/tdc.h`, `sw/test/test_tdc.c` build with zero Makefile edits; use the `*reg32(BASE, OFFSET)` MMIO pattern from `sw/lib/inc/util.h` (model on `sw/lib/src/gpio.c`).
5. `cd sw && make all`, then rebuild and run the full-SoC Verilator sim with your test hex.

**You are on track if:** write-then-readback works from C for CTRL, WINDOW, CH_MASK; STATUS reads FIFO_EMPTY=1 after reset; the OBI response comes one cycle after the accepted request with `rid` echoing `aid`; your diff touches only `Bender.yml`, `rtl/user_domain.sv`, (optionally `rtl/user_pkg.sv`), your new RTL, and `sw/` — and you personally experienced one stale-flist confusion and now recognize its symptoms instantly.

### Day 8 — TDC datapath

**Do:** Counter capture on synchronized rising edges, per-channel enable via CH_MASK, FIFO push with `[31:28]` channel id + `[27:0]` timestamp, read-pop on FIFO_DATA, OVERFLOW semantics (newest event dropped). Decide and implement the event-input wiring the labs will use — the spec's `tdc_event_i[3:0]` can come from dedicated pads or from `gpio_in_sync_i` (already 2-FF-synchronized inside `user_domain`); using GPIO inputs lets software self-stimulate in Lab 4.

**You are on track if:** a full-SoC sim shows events timestamped at the 20 MHz testbench clock (coarse LSB = 50 ns in simulation — worth saying out loud to students expecting picoseconds), FIFO_LEVEL tracks pushes/pops, and overflow behaves per spec.

### Days 9–10 — Coincidence and interrupts ([Lab 4](../../labs/lab4-coincidence-irq.md) as a student)

**Read:** `sw/test/test_interrupts.c` and `sw/lib/inc/util.h`; skim `sw/config.h` for the IRQ numbering convention.

**Do:** Coincidence window compare (|t0 − t1| ≤ WINDOW), IRQ_EN gating, IRQ_STATUS with write-1-to-clear, then drive `interrupts_o[0]`. On the software side: user IRQ 0 is RISC-V fast interrupt **20**, so `set_interrupt_enable(1, 20)`, `set_global_irq_enable(1)`, and override the weak `croc_interrupt_handler(uint32_t cause)` checking `cause == 20` (mirror croc's style with a `#define IRQ_TDC 20`).

**You are on track if:** a software test that generates two events inside the window gets the interrupt, the handler prints, W1C clears IRQ_STATUS and the line drops; events just outside the window do not fire; COINC_COUNT matches the stimulus. Keep this test — it is your Lab 4 grading reference. Watch program size: **all code + stack must fit in 4 KiB SRAM**; `printf` is already a heavyweight.

## Week 3 — Backend, signoff, hardening

### Day 11 — Synthesis ([Lab 5](../../labs/lab5-synthesis-pnr.md), first half)

**Read:** ETH wiki lectures *Netlist/Synthesis*, *Standard cells*, *IC Manufacturing*.

**Do:** `cd yosys && ./run_synthesis.sh --flist && ./run_synthesis.sh --synth`; read `yosys/reports/*.rpt`; find your TDC cells in `yosys/out/croc_yosys.v` (`--open` gives you an interactive session).

**You are on track if:** synthesis completes cleanly with the TDC in and you can answer the questions you'll ask students: roughly what fraction of SoC area is the TDC, and what dominates it (hint: the FIFO).

### Day 12 — Place and route ([Lab 5](../../labs/lab5-synthesis-pnr.md), second half)

**Do:** `cd openroad && ./run_backend.sh --all` — then walk away; this is the long pole (croc's own CI budgets **180 minutes** for the full flow on a 4-vCPU runner). While it runs, read the ETH wiki lectures *Floorplanning*, *Timing*, *Parasitics*, *Back-end design*. Afterwards inspect `logs/`, `reports/`, and reopen a stage checkpoint from `save/*.zip` with `./run_backend.sh --open <script>` in the GUI.

**You are on track if:** the flow completes, you can read the timing report well enough to name the critical path, and you know the per-stage flags (`--floorplan --placement --cts --routing --finishing`) so you can restart from any checkpoint instead of rerunning everything.

### Day 13 — Signoff ([Lab 6](../../labs/lab6-signoff-tapeout.md) as a student)

**Read:** ETH wiki lectures *Testing* and *PPA*; the Tiny Tapeout IHP shuttle pages (tinytapeout.com).

**Do:** `cd klayout && ./run_finishing.sh --gds` → `out/croc.gds.gz`; open it in KLayout with the PDK layer setup; try `--seal` (seal ring from the DEF die area) and understand what `--fill-metal`/`--fill-activ` add. Note the tapeout-path caveat for the capstone: Tiny Tapeout uses its own LibreLane-based tile harness, so a TT submission is a **port of the TDC block**, not the Croc SoC — same PDK, same tools.

**You are on track if:** you have a GDS you can navigate confidently (find the SRAM macros, pads, your TDC region) and you can explain to a student what still separates "GDS produced" from "tapeout-ready".

### Day 14 — CI and class logistics

**Do:** Stand up CI by copying croc's proven pattern (`.github/workflows/short-flow.yml` and `full-flow.yml` with the `free-space` and `oseda-cmd` composite actions): a fast lint tier on every push, a ~30-minute sim + synthesis tier, and a nightly/dispatch full flow capped at 180 minutes. Mitigate Docker Hub pull limits now, not on lab day 1: mirror the image to GHCR or add a `docker login` secret (fork PRs don't get secrets — keep the lint tier secret-free).

**You are on track if:** your repo shows a green run of each tier, with sim log and synthesis reports as artifacts.

### Day 15 — Buffer and dry run

**Do:** Redo the lab you found shakiest, cold, timing yourself (students need roughly 2–3× your time). Finalize the per-lab "done" checklists and your private answer-key branch. Re-read the [TDC spec](../../docs/design/tdc-spec.md) once more against your implementation — the spec is canonical; if the implementation diverged, fix the implementation or change the spec first and propagate.

**You are on track if:** every lab has a checkpoint list you have personally satisfied, and the open questions from Day 5 are resolved in the spec.

## The sharpest risks

Ordered by how much lab time each has historically burned.

### 1. Stale file lists (flist regeneration)

The generated lists (`verilator/croc.f`, `yosys/src/croc.flist`) are **not**
rebuilt by `--build` or `--synth`. Any change to `Bender.yml`, any new RTL file,
any `bender update` (which regenerates `Bender.lock` — croc's README treats that
as equivalent to modifying RTL) requires regenerating **both** lists, and they
use different Bender targets (synthesis adds `-t asic -t ihp13`). Symptoms:
simulation quietly runs last week's design; Yosys can't find a module that
"obviously exists". Rule to drill into students: *touched Bender.yml or added a
file → two `--flist` commands, always both.* Consider a CI lint that fails if
the checked-in flists are out of date.

### 2. OBI response timing (rvalid/gnt/rid)

The three configuration facts from Day 3 are where student register files break:
combinational `rvalid`, `gnt` combinationally derived from `req` (forbidden by
`CombGnt=0`), or a hardwired `rid` (must echo `aid`; `IdWidth=3`). Because
`UseRReady=0`, a response that isn't produced exactly once per accepted request,
one-plus cycles later, hangs or corrupts the bus with **no error message** —
the worst possible debugging experience for a beginner. Mitigation: [Lab 3](../../labs/lab3-bus-integration.md)
ships an annotated waveform of one correct read and one correct write, and the
grading rubric checks the protocol explicitly.

### 3. PnR runtime

The OpenROAD backend is the one step that takes hours, not minutes — croc's CI
allots 180 minutes on hosted runners, and laptops are comparable. Never schedule
"synthesize, PnR, and debug the result" in one session. Structure Lab 5 so
floorplan and placement run live (visual, fast feedback), and the full flow runs
overnight or in CI; teach checkpoint restarts (`save/*.zip` + per-stage flags)
on day one of the backend.

### 4. Docker disk and pull limits

Two distinct failure modes. (a) **Disk:** ~4.5 GB compressed image, ≥20 GB free
disk required after extraction; students with nearly-full SSDs fail mid-pull
with confusing errors — make `df -h` a Lab 1 pre-flight check and put the disk
requirement in the lab-1 prerequisites email. (b) **Pulls:** Docker Hub limits
anonymous pulls to ~10/hour per IPv4; thirty students behind one campus NAT
pulling a 4.5 GB image simultaneously will be throttled. Have students pull at
home before the first session, or mirror `hpretl/iic-osic-tools:2025.12` to
GHCR. And pin the tag: 2025.12 is the only version croc supports — never
`latest`.

### Smaller, still real

- **4 KiB SRAM total** — program plus stack; link errors from `link.ld` when test code grows. Keep drivers minimal.
- **JTAG-only boot** — invisible in simulation (the VIP preloads via JTAG), but relevant the moment anyone asks "how would this run on real silicon".
- **User-ROM reservation** — `0x2000_0000–0x2000_1000` is suggested for a user info ROM in the croc README and collides with the spec's TDC base; resolve per Day 5.
- **Simulated time resolution** — 20 MHz testbench clock means a 50 ns coarse LSB; set expectations before someone asks where the picoseconds went (the fine-interpolation discussion lives in `docs/student/04-tdc-theory.md`).

## See also

- [Course notes](../../docs/instructor/course-notes.md) — pedagogy, SwissChips framing, licensing, costs, assessment.
- [TDC spec](../../docs/design/tdc-spec.md) — canonical register map and lab numbering.
- [Lecture series](../../lectures/README.md) — eight Beamer decks to teach from;
  the README suggests how to interleave them with the labs. Working through a
  deck the evening before its lab slot doubles as your own study path.
