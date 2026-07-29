# Lab 2 — RTL Warm-up: Counter & Synchronizer

Part of the [TDC lab series](README.md). Previous:
[Lab 1](lab1-environment.md) · Next: [Lab 3 — Bus integration](lab3-bus-integration.md).

## Goal

Design and verify the two smallest building blocks of the TDC as standalone
SystemVerilog modules: the free-running timestamp counter and the per-channel
input synchronizer with rising-edge detection. You write your own testbench,
get both modules lint-clean, and in doing so establish the verification habit
(unit test first, integrate later) used for the rest of the series.

## Prerequisites

- [Lab 1](lab1-environment.md) completed: container starts, `helloworld`
  simulates.
- SystemVerilog basics: `always_ff`, non-blocking assignments, parameters.

## Background reading

- [TDC theory](../docs/student/04-tdc-theory.md) — coarse counters,
  metastability, and why a 2-FF synchronizer is mandatory on asynchronous
  inputs. Read the metastability section *before* writing RTL.
- [TDC spec](../docs/design/tdc-spec.md) — architecture overview: 28-bit
  coarse counter, 4 async inputs, "2-FF synchronized, rising-edge detected".

## The module contracts

You write these from scratch. The contracts below are binding — the exact
implementation is up to you. Croc convention (follow it): active-low
asynchronous reset named `rst_ni`, inputs suffixed `_i`, outputs `_o`.

### `tdc_counter` — free-running timestamp counter

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `clk_i` | in | 1 | System clock |
| `rst_ni` | in | 1 | Active-low async reset |
| `en_i` | in | 1 | Count enable |
| `count_o` | out | `Width` | Current timestamp value |

- Parameter `Width`, **default 28** (matches the spec's 28-bit counter; make
  it a parameter so your testbench can verify wrap-around with a small width).
- Reset clears the counter to 0.
- While `en_i` is 1, the counter increments by one every rising clock edge and
  wraps from all-ones to 0 (modulo 2^`Width`).
- While `en_i` is 0, the counter holds its value.

### `tdc_sync_edge` — 2-FF synchronizer + rising-edge detector

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `clk_i` | in | 1 | System clock |
| `rst_ni` | in | 1 | Active-low async reset |
| `async_i` | in | 1 | Asynchronous event input (one detector channel) |
| `sync_o` | out | 1 | Synchronized level of `async_i` |
| `edge_o` | out | 1 | Single-cycle pulse per detected rising edge |

- `async_i` passes through **two flip-flops in series** clocked by `clk_i`;
  `sync_o` is the output of the second one.
- `edge_o` is high for **exactly one clock cycle** when a rising edge is
  observed on the *synchronized* signal (i.e. current synchronized value is 1
  and the previous cycle's was 0). Edge detection must never look at
  `async_i` directly.
- There must be no combinational path from `async_i` to any output.
- Consequences you must be able to explain (and your testbench must show):
  detection latency is 2–3 clock cycles; an input pulse shorter than one clock
  period may be missed entirely; the detected edge time carries ±1 cycle of
  uncertainty.

## Tasks

### 1. Create the RTL

Croc reserves `croc/rtl/user_domain/` for user RTL — it currently contains
only a `.gitkeep`. Create:

```
croc/rtl/user_domain/tdc_counter.sv
croc/rtl/user_domain/tdc_sync_edge.sv
```

Do **not** touch `Bender.yml` yet — these modules are simulated standalone in
this lab; SoC integration is [Lab 3](lab3-bus-integration.md).

### 2. Write a self-checking testbench

Create `croc/rtl/user_domain/tb_tdc_units.sv` that instantiates both modules,
generates a clock and reset, and **checks results itself** (with
`if (...) $fatal(...)` or assertions — visual waveform inspection is not
verification). Minimum scenarios:

1. Counter is 0 after reset and stays 0 while `en_i` is low.
2. Counter increments once per cycle when enabled, holds when disabled, and
   resumes without skipping.
3. Counter wrap-around: instantiate a second counter with a small `Width`
   (e.g. 4) and check the all-ones → 0 transition.
4. A clean rising edge on `async_i` produces exactly one `edge_o` pulse, 2–3
   cycles later; a falling edge produces none.
5. A long high level produces exactly one pulse (not one per cycle).
6. Two rising edges several cycles apart produce two pulses.
7. Drive `async_i` with edges deliberately *not* aligned to the clock (the
   testbench clock and stimulus can use different delays — build the bench
   with Verilator's `--timing` mode so `#` delays work).

Print `PASS` as the last line only if every check succeeded.

### 3. Lint

Inside the container:

```sh
cd /fosic/designs/croc/rtl/user_domain
verilator --lint-only -Wall tdc_counter.sv
verilator --lint-only -Wall tdc_sync_edge.sv
```

(One file per invocation: linting two independent modules together makes
Verilator complain about *multiple top-level modules* — `MULTITOP` — which
`-Wall` escalates to an error.)

Fix every warning or document (in a comment) why a specific waiver is
justified. "It's just a warning" is not a justification.

### 4. Build and run the unit simulation

Same flags Croc's own flow uses, applied to your standalone bench:

```sh
verilator --binary --timing --timescale 1ns/1ps -j 0 --trace-fst \
  --top tb_tdc_units tdc_counter.sv tdc_sync_edge.sv tb_tdc_units.sv
./obj_dir/Vtb_tdc_units
```

(`--timescale` supplies the default for the RTL modules: if only the bench
declares a `` `timescale ``, Verilator stops with `TIMESCALEMOD`.)

Verilator emits the simulator as `obj_dir/Vtb_tdc_units`. If you call
`$dumpfile`/`$dumpvars` in the bench you get an FST waveform to inspect.

### 4b. Option B — the same tests in Python (cocotb)

The reference repository carries the same unit tests as **cocotb** benches
(`croc/rtl/user_domain/cocotb/`, run with `make DUT=tdc_counter` etc. —
see the [cocotb primer](../docs/student/06-cocotb.md)). For *this* lab the
SystemVerilog bench remains the deliverable — writing it is how you learn
the language your RTL is in — but run the Python version once and compare:
same scenarios, same post-edge sampling discipline, different language.
From Lab 4 on, you may choose either style for unit-level work.

### 5. Stress the edge detector

Add one more scenario: an `async_i` pulse **shorter than one clock period**.
Observe (and record in your report) what happens, and reconcile it with the
contract — is losing such a pulse a bug? Why or why not?

## Deliverables

- [ ] `tdc_counter.sv`, `tdc_sync_edge.sv` — contract-compliant, lint-clean
      (`verilator --lint-only -Wall` output attached).
- [ ] `tb_tdc_units.sv` — self-checking, covering at least the seven scenarios
      above.
- [ ] Simulation log ending in `PASS`.
- [ ] Short write-up (max half a page): your short-pulse observation from
      Task 5, and the documented behavior choice for it.

## Checkpoint questions

1. What physically happens inside a flip-flop when its data input changes
   within the setup/hold window, and why can that corrupt downstream logic?
2. Why do *two* flip-flops make synchronization failure astronomically
   unlikely, when one flip-flop does not? What quantity improves, and how does
   it scale?
3. Suppose a colleague "optimizes" your design by running the edge detector
   directly on `async_i` and only synchronizing `edge_o`. What can go wrong?
4. The synchronizer makes it fundamentally impossible for this TDC to resolve
   event times finer than one clock period. Explain why — and what a
   fine-resolution TDC architecture must therefore do differently.
5. At the ASIC's 100 MHz clock, how long until the 28-bit counter wraps, and
   which later part of the design ([Lab 4](lab4-coincidence-irq.md)) has to
   care about that wrap?

## Common pitfalls

- **Edge detection on the raw input.** The classic CDC bug. Every flip-flop
  fed by `async_i` other than the first synchronizer stage is a defect.
- **`edge_o` as a level, not a pulse.** A held-high input must yield exactly
  one pulse. Check scenario 5 carefully.
- **Blocking assignments (`=`) in `always_ff`.** Use non-blocking (`<=`) for
  all sequential state, or the synchronizer stages can collapse into one.
- **Missing reset on the synchronizer/edge FFs.** Un-reset state produces a
  spurious `edge_o` pulse right after reset. Decide the reset values so that
  no false edge is emitted.
- **Testing wrap only at `Width = 28`.** 2^28 cycles is far too long to
  simulate — that is exactly why the width is a parameter.
- **Forgetting `--timing`.** Without it, Verilator rejects the `#` delays your
  testbench needs for misaligned stimulus.
- **Silent testbenches.** A bench that prints nothing on failure and `PASS`
  unconditionally is worse than no bench. Make failures loud (`$fatal`).
- **Sampling a flip-flop in the same instant it is clocked.** Testbench code
  resumed by `@(posedge clk)` reads the *pre-update* register value (the NBA
  hasn't executed yet) — a classic off-by-one race. Sample a moment after
  the edge (`@(posedge clk); #1;`), consistently.
- **Surprising reserved words and pragma comments.** `before` is a reserved
  SystemVerilog keyword (don't name a variable that), and a comment whose
  first word is `verilator` is parsed as a Verilator pragma — reword such
  comments.
