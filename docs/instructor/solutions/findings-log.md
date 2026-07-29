# Findings Log — Pitfalls & Interesting Facts from the Verification Run

A running log of everything non-obvious hit while actually executing the
labs (2026-07-28, image `2025.12`, Verilator 5.042). Ordered by lab. The
**symptom** column is the important one — it is what a student will show you.

## Lab 1 / environment

| # | Finding | Symptom / detail |
|---|---------|------------------|
| 1.1 | The testbench GPIO loopback ANDs the output with its output-**enable**: `gpio_in_o[7:4] = gpio_out_en_i[3:0] & gpio_out_i[3:0]` (`croc_vip.sv`). | A GPIO pin that is written high but not *enabled* loops back 0 — TDC sees no events, everything else looks fine. Make students call `gpio_enable()` for the **output** pins too. |
| 1.2 | The pinned image ships Verilator **5.042** (2025-11 build) — recent enough for `--timing` with `#`-delays and delayed continuous assigns. | Worth stating in class; much older distro Verilators (e.g. Ubuntu's 5.020) behave differently in timing mode — another reason the container is the reference. |
| 1.3 | First `helloworld` run: 3.5 ms simulated time in ~3 s wall clock; the UART banner appears at simulated t≈3.46 ms. | Sets expectations: full-SoC Verilator is fast enough for software tests, but every printf costs real simulation time (UART at 115200 baud is *slow* in sim-time). |

## Lab 2 / RTL warm-up

| # | Finding | Symptom / detail |
|---|---------|------------------|
| 2.1 | Linting two standalone modules in ONE `verilator --lint-only -Wall` call trips `MULTITOP`, escalated to an error by `-Wall`. | "Multiple top level modules" error on a perfectly fine file. Lint one file per invocation (lab sheet updated). |
| 2.2 | If only the testbench has a `` `timescale ``, Verilator errors with `TIMESCALEMOD` for the RTL modules. | Fix: `--timescale 1ns/1ps` on the command line — do NOT sprinkle `` `timescale `` into synthesizable RTL (lab sheet updated). |
| 2.3 | A comment whose first word is `verilator` is parsed as a Verilator *pragma* → `BADVLTPRAGMA` error. | Innocent header comments like `// verilator --binary ...` break the build. Reword (`$ verilator ...`). |
| 2.4 | `before` is a **reserved keyword** in SystemVerilog (from the sequence/property syntax). | `int unsigned before;` → baffling syntax error pointing at the variable name. |
| 2.5 | Testbench race: code resumed by `@(posedge clk)` reads flip-flop outputs **pre-NBA** (old value) — my first wrap check failed with an off-by-one. | Wrong-by-one register reads that "depend on where you put the check". Idiom: sample at `@(posedge clk); #1;` consistently. Now a lab-sheet pitfall. |
| 2.6 | Synchronizer reset decision: resetting all three stages to **1** provably emits no spurious `edge_o` for any pre-reset input level (input high: stages stay 1; input low: only a falling pattern). Cost: `sync_o` reads 1 for ~2 cycles after reset, and an edge in those cycles is missed. | This is the cleanest answer to the sheet's "decide reset values so no false edge is emitted" — most students will reset to 0 and discover the phantom edge in the bench. |

## Lab 3 / bus integration

| # | Finding | Symptom / detail |
|---|---------|------------------|
| 3.1 | `croc/sw` Makefile auto-discovery puts test binaries in **`bin/test/`** (`test/*.c` keeps its path): the run command is `--run ../sw/bin/test/test_tdc.hex`. | "No such file" on the path the (pre-fix) lab sheet gave. All lab sheets corrected. |
| 3.2 | Meta-lesson from this very run: suppressing build output (`make all >/dev/null`) turned a *path* error into what looked like a *build* error and cost a debugging round. | Tell students: never silence a failing step while debugging; the second run's "Nothing to be done for 'all'" is make saying the build already succeeded. |
| 3.3 | SV portability: selecting bits of a function-call result (`f(x)[15:0]`) is not accepted by all frontends. | Compute into a wire first. Relevant because the byte-enable merge naturally wants that form. |
| 3.4 | The OBI demux in `user_domain.sv` is instantiated with `NumMaxTrans = 2` — the subordinate may see a new A-phase while the previous response is in flight; the `gnt=1` + registered-response pattern handles this naturally (back-to-back reads pop the FIFO every cycle — by design). | Good checkpoint-discussion material: what would break with a combinational `rvalid`. |
| 3.5 | Simultaneous-edge policy needs REAL hardware: 4 edges can arrive in one cycle but the FIFO has one write port. Reference design: per-channel pending registers capturing the timestamp at edge time + a lowest-channel-first arbiter draining one per cycle. Same-cycle events carry identical timestamps but enter the FIFO ordered by channel index. | The spec is silent on purpose; students must document *some* policy. The pending-register pattern is the clean one to steer them toward. |

## Lab 4 / coincidence & interrupts

| # | Finding | Symptom / detail |
|---|---------|------------------|
| 4.1 | `dist` is a **reserved SystemVerilog keyword** (constraint distribution syntax) — and the natural variable name for this exact lab. | `logic [27:0] dist;` → "syntax error, unexpected dist". The Lab 4 sheet's code snippet now warns about it (it originally used `dist` itself — found by compiling). |
| 4.2 | Verilator `-Wall` enforces `DECLFILENAME`: file name must match the module name (`tdc_coinc_check` cannot live in `tdc_coinc.sv`). | One-file-per-module with matching names is the house rule that avoids it. |
| 4.3 | **The best bug of the run** — and it was in the *test*, not the RTL: phase 2's coincidences set `IRQ_STATUS.COINC` with interrupts off; phase 3 enabled `IRQ_EN` → the stale level-IRQ trapped immediately → the handler ran once more than expected → the strict `count == 1` check failed. Symptom: "interrupt never fires" (fail at the wait), while in truth it fired *twice*. | Textbook driver discipline: **clear pending status before enabling an interrupt**. Deliberately kept reachable in the lab; the sheet now warns. Diagnosing it is a perfect sign-off discussion. |
| 4.4 | Croc's `printf` implements **only `%x`** (`sw/lib/src/print.c`) — `%d` silently prints nothing. | "My variable is empty" reports. Debug output in hex, always. |
| 4.5 | Measured: two back-to-back `pulse_pin()` calls (each with a 16-iteration settle loop) are **0x1BE = 446 cycles** apart at the TDC — the self-calibrating window test is essential; nobody would guess that number. | Order of magnitude for the "where do the cycles go" checkpoint question: bus stores, GPIO synchronizers, C loop overhead. |

## Lab 5-6 / backend & signoff

| # | Finding | Symptom / detail |
|---|---------|------------------|
| 5.1 | Full backend on this laptop: **~85 min wall clock** for the whole `--all` run (synthesis alone ~25 min). Timing met: WNS/TNS = 0.00, worst setup slack 1.11 ns at 100 MHz; route DRC report empty. | Sets classroom expectations; per-stage flags + `save/*.zip` checkpoints are the workflow, not restarts. |
| 5.2 | The worst min- AND max-paths both start at `i_rstgen…synch_regs` — the **reset synchronizer/distribution**, ending in UART FIFO / core CSR registers, not in the TDC or the core datapath. | Good discussion: why reset-distribution paths dominate a small SoC, and why the TDC (a few hundred cells) is nowhere near critical. |
| 6.1 | The seal-ring generator needs the PDK's PyCell library, which is a **nested submodule inside the PDK** (`…/klayout/python/pycell4klayout-api`, providing the `cni` module) — not fetched by Lab 1's minimal submodule init. | Symptom: `ModuleNotFoundError: No module named 'cni'` from `sealring.py`, empty `gen_seal.log`, then `--fill-metal` fails to open the missing `croc.sealed.gds.gz`. One `git submodule update --init` fixes it; Lab 6 sheet updated. DEF→GDS itself does NOT need it (croc.gds.gz built fine). |

## Lab 7 / delay line

| # | Finding | Symptom / detail |
|---|---------|------------------|
| 7.1 | `int'(real)` **rounds to nearest** in SystemVerilog; it does not truncate. | The unit bench's expected-bin computation was off by one at bin boundaries until `int'($floor(...))`. A very quotable gotcha. |
| 7.2 | The behavioral transport-delay chain (`always @(a) b <= #(T) a;` per tap) compiles and behaves correctly under Verilator 5.042 `--timing` — including inside the full-SoC build. | The two-implementation (`` `ifdef VERILATOR ``) strategy is viable exactly as the lab sheet describes; 35-point phase sweep passes with ±1-bin tolerance. |
| 7.3 | In full-SoC simulation the fine code came out 30 (saturated): the 30-tap × 1.6 ns behavioral chain (48 ns) nearly equals the 50 ns sim clock period. | The "plumbing, not physics" caveat made concrete — sim fine codes are format checks, not measurements. The unit bench is where the ramp is proven. |
| 7.4 | Test-authoring lesson: an assert `ts > 0x100` failed because enable-to-first-event is only ~250 cycles. | Know the cycle budget or assert the weakest sufficient property; the failing check number (0xd) in croc.log took straight to the line. |
| 7.5 | **Croc's generated *yosys* flist defines `+define+VERILATOR=1`** (so does the verilator flist, unsurprisingly). An `` `ifdef VERILATOR `` sim/synth split therefore feeds the *behavioral* branch to synthesis — slang dies on "unsynthesizable timing control". Only the yosys flist defines `SYNTHESIS`; split on that. | Verified by minimal experiment: slang itself does NOT predefine `VERILATOR`; the define comes from `yosys/src/croc.flist` lines 11–12. The lab sheet originally recommended the `VERILATOR` split — found by running it; sheet fixed. |

## Cross-cutting

| # | Finding | Symptom / detail |
|---|---------|------------------|
| X.1 | `CHECK_ASSERT(code, cond)` in `sw/lib/inc/util.h` returns `code` from `main` on failure; the testbench reads the return value over JTAG and prints SUCCESS/FAILED plus the code in `croc.log`. | Give each check a unique code (10, 11, ... per phase) — the failing check number is then visible directly in the simulation log, no UART needed. |
| X.2 | Croc's own peripherals use `wdata & be_mask` (zeroing unwritten byte lanes) in `soc_ctrl_regs.sv`; the course reference design deliberately implements merge semantics instead — both defensible, must be documented. | If a student copies soc_ctrl verbatim, partial-word writes zero the rest of the register; that IS what the reference file does upstream. Discussion point, not a bug. |

## cocotb track (Option B)

| # | Finding | Symptom / detail |
|---|---------|------------------|
| C.1 | The image ships **cocotb 2.0.1** — the new major version. Makefile variables renamed: `COCOTB_TOPLEVEL` / `COCOTB_TEST_MODULES` (1.x `TOPLEVEL`/`MODULE` are gone). | Most online tutorials still show the 1.x API; students copying them get silent misconfiguration. The primer warns. |
| C.2 | cocotb caches the compiled simulator in `SIM_BUILD`; switching DUTs in one directory reruns the OLD DUT. | `RuntimeError: Can not find root handle '<dut>'`. Course Makefile sets `SIM_BUILD = sim_build_$(DUT)`. |
| C.3 | Icarus enforces the real SV rule that one variable cannot mix continuous and procedural drivers — Verilator tolerated the delay line's behavioral chain (`assign chain[0]` + procedural taps). RTL fixed to all-procedural; both simulators now accept it, full-SoC sim re-verified SUCCESS. | `error: Variable 'chain' cannot be driven by a continuous assignment...`. A genuine portability lesson from running two simulators. |
| C.4 | `$(PWD)` in a cocotb Makefile breaks under `make -C` (CI): PWD is the *caller's* dir. Use `$(CURDIR)`. | `No rule to make target '.../../tdc_counter.sv'` only when invoked from CI, works interactively — the nasty kind. |
| C.5 | Test-design insight: with the double-registered sample, `fine_o` always shows the *previous* edge's snapshot — a one-edge "saturation" test can only ever see ~half the taps (max lead = half a period). Hold the event through two edges. | The cocotb saturation test failed on this premise first; quiz-worthy. |

Verified regression: `make regression` (and `./ci/run.sh unit`) — **13 tests
across 5 DUTs, all pass** on Icarus 13.0 (counter incl. wrap via `-P`
override, sync-edge scenarios, FIFO vs. `deque` model ×400 random ops,
comparator vs. one-line model ×500 vectors, delay-line phase sweep).

*(Log continues as later labs are verified — see the per-lab walkthroughs for
narrative context.)*
