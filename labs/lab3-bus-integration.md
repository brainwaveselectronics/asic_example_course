# Lab 3 — Bus Integration: `user_tdc` on the OBI Bus

Part of the [TDC lab series](README.md). Previous:
[Lab 2](lab2-rtl-warmup.md) · Next: [Lab 4 — Coincidence & interrupts](lab4-coincidence-irq.md).

## Goal

Turn your Lab 2 building blocks into a real memory-mapped peripheral:
implement the TDC register file and timestamp FIFO behind an OBI subordinate
interface, instantiate it in Croc's user domain, and talk to it from a C
program in full-SoC simulation. This is the largest lab of the series — when
it works, you have hardware *and* the software that proves it.

## Prerequisites

- [Lab 2](lab2-rtl-warmup.md) completed: `tdc_counter` and `tdc_sync_edge`
  pass their unit tests, lint-clean.
- Comfortable reading a bus timing description (this sheet walks you through
  OBI's).

## Background reading

- [TDC spec](../docs/design/tdc-spec.md) — the **register map is normative**;
  it is reproduced below for convenience, but the spec wins.
- OBI v1.6.0 standard (linked from the [Croc README](../croc/README.md)):
  <https://github.com/openhwgroup/obi/blob/072d9173c1f2d79471d6f2a10eae59ee387d4c6f/OBI-v1.6.0.pdf>
- Reference implementations in the Croc tree, in order of usefulness:
  [`croc/rtl/soc_ctrl/soc_ctrl_regs.sv`](../croc/rtl/soc_ctrl/soc_ctrl_regs.sv)
  (a single-cycle register-file subordinate — the closest model for what you
  build), [`croc/rtl/obi/obi_err_sbr.sv`](../croc/rtl/obi/obi_err_sbr.sv)
  (the placeholder you will replace),
  [`croc/rtl/user_domain.sv`](../croc/rtl/user_domain.sv) and
  [`croc/rtl/user_pkg.sv`](../croc/rtl/user_pkg.sv) (where you integrate).
- Note: the Croc README suggests an optional user "info ROM" at
  `0x2000_0000`. This project does not implement one — per the
  [spec](../docs/design/tdc-spec.md), that address is the TDC's.

## OBI in five rules

Croc's bus is OBI v1.6.0, configured in `croc/rtl/croc_pkg.sv` as 32-bit
address / 32-bit data, no optional signals, **no R-channel backpressure**
(`UseRReady = 0`). Your subordinate receives a `sbr_obi_req_t` and returns a
`sbr_obi_rsp_t`:

- Request: `req` valid bit plus A-channel `a.addr`, `a.we`, `a.be[3:0]`
  (byte enables), `a.wdata`, `a.aid` (3-bit transaction ID).
- Response: `gnt` (request accepted), and one cycle+ later `rvalid` with
  `r.rdata`, `r.rid`, `r.err`.

The five rules your design must obey:

1. **Grant:** a transaction's address phase completes on the first cycle with
   `req && gnt`. A register file that always responds in one cycle may simply
   tie `gnt = 1'b1` (that is what Croc's own peripherals do).
2. **Exactly one response per granted request — reads AND writes.** Assert
   `rvalid` for exactly one cycle with the response.
3. **`rvalid` must come at least one cycle after the grant** — never
   combinationally in the same cycle. The standard pattern: register
   "granted last cycle" and use it as `rvalid`.
4. **Echo the ID:** `r.rid` must equal the `a.aid` of the request being
   answered. Sample `aid` (and `we`, and the address bits you decode) into
   flip-flops during the A-phase — the `a.*` fields are only valid then.
5. **Hold `rvalid` exactly one cycle.** With no `rready`, the manager accepts
   immediately; a second cycle of `rvalid` counts as a second response and
   corrupts the demultiplexer's in-flight tracking.

## Register map (from the spec — normative copy)

All registers 32-bit, offsets from the base address
`croc_pkg::UserBaseAddr` = `0x2000_0000`:

| Offset | Name        | Access | Description |
|--------|-------------|--------|-------------|
| 0x00   | CTRL        | RW     | bit0 ENABLE, bit1 FIFO_FLUSH (write-1, self-clearing), bit2 COINC_EN |
| 0x04   | STATUS      | RO     | bit0 FIFO_EMPTY, bit1 FIFO_FULL, bit2 OVERFLOW (sticky until FIFO_FLUSH), bits[12:8] FIFO_LEVEL |
| 0x08   | WINDOW      | RW     | bits[15:0] coincidence window in clock cycles |
| 0x0C   | CH_MASK     | RW     | bits[3:0] per-channel event enable |
| 0x10   | FIFO_DATA   | RO     | Read pops one entry: [31:28] channel id, [27:0] timestamp. Reads as 0xFFFFFFFF when empty |
| 0x14   | IRQ_EN      | RW     | bit0 COINC, bit1 FIFO_THRESH |
| 0x18   | IRQ_STATUS  | RW/W1C | Same bit layout as IRQ_EN; write 1 to clear |
| 0x1C   | FIFO_THRESH | RW     | bits[4:0] FIFO level that raises the FIFO_THRESH interrupt |
| 0x20   | COINC_COUNT | RO     | Number of coincidences since ENABLE; cleared on ENABLE 0→1 |

All other offsets in the 4 KB window read as zero and ignore writes (no bus
error within the window).

**Lab 3 scope:** implement the whole register map as storage/status, the event
path (synchronizer → timestamp capture → FIFO), and FIFO semantics.
Coincidence detection, `COINC_COUNT` counting, and the interrupt output are
[Lab 4](lab4-coincidence-irq.md) — in this lab `IRQ_EN`, `IRQ_STATUS`,
`WINDOW`, `FIFO_THRESH` must already read/write correctly, and the IRQ output
stays tied low.

## The `user_tdc` contract

| Port | Dir | Type / width | Description |
|------|-----|--------------|-------------|
| `clk_i` | in | 1 | System clock |
| `rst_ni` | in | 1 | Active-low async reset |
| `obi_req_i` | in | `sbr_obi_req_t` | OBI subordinate request |
| `obi_rsp_o` | out | `sbr_obi_rsp_t` | OBI subordinate response |
| `tdc_event_i` | in | 4 | Asynchronous detector event inputs, channels 0–3 |
| `irq_o` | out | 1 | Interrupt line (tie to 0 internally until Lab 4) |

Pass the OBI struct types as `parameter type` parameters (instantiate with
`croc_pkg::sbr_obi_req_t` / `sbr_obi_rsp_t`), as Croc's own IPs do.

Behavioral requirements (beyond the register map):

- Each `tdc_event_i` channel goes through your `tdc_sync_edge`. On a detected
  rising edge of an **enabled** channel (`CH_MASK` bit set, `CTRL.ENABLE`
  set), capture `{channel_id[3:0], counter[27:0]}` and push it into the FIFO.
- FIFO: depth 16, 32-bit entries. `STATUS.FIFO_LEVEL` reports the current
  fill level (0–16, hence 5 bits). Reading `FIFO_DATA` pops one entry;
  reading while empty returns `0xFFFF_FFFF` and pops nothing.
- Overflow: if an event arrives while the FIFO is full, **drop the newest
  event** (the incoming one) and set the sticky `STATUS.OVERFLOW`; never
  silently reorder. `OVERFLOW` clears only via `CTRL.FIFO_FLUSH`.
- `CTRL.FIFO_FLUSH`: writing 1 empties the FIFO and clears `OVERFLOW`; the
  bit self-clears (always reads 0).
- Reserved bits of defined registers read as 0; writes to them are ignored.
- **Design decisions you must make and document** (the spec is silent):
  simultaneous edges on multiple enabled channels in the same cycle (the FIFO
  gets up to 4 pushes — serialize? multi-push? in what order?), and whether
  the counter restarts on ENABLE 0→1. Write your choices into a comment block
  at the top of `user_tdc.sv`.

## Tasks

### 1. Implement the peripheral RTL

Create in `croc/rtl/user_domain/`:

```
croc/rtl/user_domain/tdc_pkg.sv    # register offsets, field constants (recommended)
croc/rtl/user_domain/tdc_fifo.sv   # depth-16 FIFO (or reuse a common_cells FIFO)
croc/rtl/user_domain/user_tdc.sv   # OBI subordinate + register file, top of the peripheral
```

Reuse `tdc_counter.sv` and `tdc_sync_edge.sv` from Lab 2. Follow the
`soc_ctrl_regs.sv` structure: sample the A-phase into registers, answer one
cycle later, `gnt` tied high. Decode only the low address bits (e.g.
`addr[7:2]` for word offsets) — the demultiplexer already guarantees you are
inside your window.

### 2. Narrow the user address window in `user_pkg.sv`

Edit [`croc/rtl/user_pkg.sv`](../croc/rtl/user_pkg.sv): the default
`UserDesign` rule spans `UserBaseAddr` to `UserBaseAddr + 32'h1000_0000`
(256 MB). Shrink it to the TDC's 4 KB window:

```systemverilog
end_addr: croc_pkg::UserBaseAddr + 32'h0000_1000
```

Everything outside the 4 KB window then falls to the user-domain error
subordinate (reads `0xBADCAB1E` with a bus error) — which makes address
decoding bugs loud instead of silent. This matches the file's own
recommendation to place subordinates at 4 KB boundaries.

Croc files are Solderpad-0.51 licensed: keep the ETH Zürich / University of
Bologna header and add a one-line "modified by …" notice describing your
change (here and in `user_domain.sv`).

### 3. Instantiate `user_tdc` in `user_domain.sv`

Edit [`croc/rtl/user_domain.sv`](../croc/rtl/user_domain.sv):

1. Find the placeholder instance `obi_err_sbr … i_your_design_goes_here`
   (marked "Replace this with your Design") and replace it with your
   `user_tdc`, connected to `user_design_obi_req` / `user_design_obi_rsp`.
2. Connect the event inputs to `gpio_in_sync_i[7:4]`. Why these bits: the
   simulation testbench VIP
   ([`croc/rtl/test/croc_vip.sv`](../croc/rtl/test/croc_vip.sv)) loops GPIO
   *outputs* 0–3 back to GPIO *inputs* 4–7 — so software can generate TDC
   events by driving GPIO pins 0–3. (`gpio_in_sync_i` is already
   synchronized once inside Croc; your `tdc_sync_edge` synchronizes again —
   harmless, and required because on a real board `tdc_event_i` would be truly
   asynchronous.)
3. Leave `assign interrupts_o = '0;` untouched for now — interrupt wiring is
   Lab 4.

### 4. Register the new files with Bender and regenerate the file lists

Croc's file lists are generated by Bender from `croc/Bender.yml`, which has
two marked insertion points:

- After the packages (comment `# add your design files containing anything
  but modules (packages) here`): add `rtl/user_domain/tdc_pkg.sv`. Packages
  must compile before the modules that import them.
- Inside the `- target: not(netlist_yosys)` block after `rtl/user_domain.sv`
  (comment `# add your design files with modules here`): add
  `rtl/user_domain/tdc_counter.sv`, `tdc_sync_edge.sv`, `tdc_fifo.sv`,
  `user_tdc.sv`.

Then regenerate **both** file lists (simulation and synthesis use different
targets):

```sh
cd /fosic/designs/croc/verilator && ./run_verilator.sh --flist
cd ../yosys && ./run_synthesis.sh --flist
```

### 5. Write the C driver

Croc's software build auto-discovers sources: every `sw/lib/src/*.c` joins
the library, every `sw/test/*.c` becomes a program — no Makefile edits
needed. Create:

```
croc/sw/lib/inc/tdc.h
croc/sw/lib/src/tdc.c
```

Use the existing driver style (see `sw/lib/src/gpio.c` and the `reg32`
accessor from `sw/lib/inc/util.h`):

```c
#define TDC_BASE_ADDR 0x20000000
// register offsets per the spec: TDC_CTRL_REG_OFFSET 0x0, ... 
// access pattern: *reg32(TDC_BASE_ADDR, TDC_CTRL_REG_OFFSET) = ...;
```

Suggested API (yours may differ): `tdc_enable`/`tdc_disable`,
`tdc_set_ch_mask`, `tdc_fifo_level`, `tdc_fifo_pop`, `tdc_fifo_flush`,
`tdc_status`. Keep it small — the whole program must fit in 4 KiB of SRAM
together with its stack.

### 6. Write the test program

Create `croc/sw/test/test_tdc.c` (look at `sw/test/test_gpio.c` and friends
for the idiom: `uart_init()`, `printf(...)`, `uart_write_flush()`, return 0
only on success). Test sequence:

1. **Register readback:** write patterns to `WINDOW` and `CH_MASK`, read them
   back; verify read-only registers ignore writes; verify an unmapped offset
   inside the window (e.g. `0x30`) reads 0.
2. **Empty FIFO:** `STATUS` shows `FIFO_EMPTY = 1`, `FIFO_LEVEL = 0`;
   `FIFO_DATA` reads `0xFFFFFFFF`.
3. **Event capture:** enable the TDC and channel 0; configure GPIO pins 0–3
   as outputs (`gpio_set_direction`, `gpio_enable` from `sw/lib/inc/gpio.h`)
   and toggle pin 0 low→high (`gpio_write` or `gpio_pin_set`). The loopback
   makes this a rising edge on `tdc_event_i[0]`. Check `FIFO_LEVEL` becomes
   1, pop the entry, verify channel id = 0 and a plausible timestamp.
4. **Multiple events:** generate several edges, pop all entries, verify
   timestamps are monotonically increasing and the count matches.
5. **Overflow:** generate 17+ events without popping; verify `FIFO_FULL`,
   sticky `OVERFLOW`, level pegged at 16; `FIFO_FLUSH` clears everything.

### 7. Build and simulate

```sh
cd /fosic/designs/croc/sw && make all
cd ../verilator && ./run_verilator.sh --build --run ../sw/bin/test/test_tdc.hex
```

Debug loop: add `printf`s (they are expensive in code size — remove before
final), or rebuild with `-DTRACE_WAVE` (see Lab 1, Task 6) and inspect the
OBI handshake and your FIFO in the waveform.

## Deliverables

- [ ] New RTL: `tdc_pkg.sv`, `tdc_fifo.sv`, `user_tdc.sv` (plus Lab 2
      modules), lint-clean.
- [ ] Modified `user_pkg.sv`, `user_domain.sv`, `Bender.yml` — each Croc file
      with a change notice in its header.
- [ ] Regenerated `verilator/croc.f` and `yosys/src/croc.flist`.
- [ ] Driver (`tdc.h`/`tdc.c`) and `test_tdc.c`.
- [ ] Simulation log (`croc.log`) showing all five test steps passing.
- [ ] The design-decision comment block from `user_tdc.sv` copied into your
      report (simultaneous events, ENABLE semantics).

## Checkpoint questions

1. Why must `rvalid` come a cycle *after* the grant instead of
   combinationally in the same cycle? Name two things that break if you
   violate this.
2. Why does a *write* need a response at all? What is the observable symptom
   in simulation if your subordinate only answers reads?
3. The subordinate-side transaction ID (`aid`/`rid`) is 3 bits while a single
   manager's is 1 bit. Where do the extra bits come from and what problem do
   they solve?
4. Reading `FIFO_DATA` has a side effect (it pops). Why is that a deliberate
   hardware design choice here — and why must software be written carefully
   around it (think: `volatile`, debuggers, reading a register "twice to be
   sure")?
5. After your `user_pkg.sv` change, what exactly happens — in hardware and
   then in software — when the core loads from `0x2000_2000`?

## Common pitfalls

- **Simulation freezes after the first store to the TDC.** You did not
  respond to writes. Every granted request needs exactly one `rvalid`.
- **Combinational `rvalid = req`.** Violates rule 3; the demux's in-flight
  counter and the core's LSU both misbehave.
- **`rvalid` held for multiple cycles.** With no `rready`, each extra cycle
  is one extra (phantom) response.
- **Forgetting to echo `aid` → `rid`**, or using `a.*` fields in the response
  cycle without registering them — they are only valid during the A-phase.
- **Package file added to the modules section of `Bender.yml`** (or vice
  versa): compile-order errors about unknown package `tdc_pkg`.
- **Regenerating only one file list.** Verilator and Yosys use separate
  lists; regenerate both, and never hand-edit `croc.f` / `croc.flist` — they
  are generated.
- **Rebuilding without `--flist` after adding files** — Verilator happily
  rebuilds the old file set and your module "doesn't exist".
- **Double-popping the FIFO from C**, e.g.
  `printf("%x %x", *reg32(...,0x10), *reg32(...,0x10))` reads — and pops —
  twice. Read into a local variable once.
- **Program too big.** 4 KiB SRAM holds code, data, *and* stack. If the sim
  fails in strange ways after adding printfs, check `bin/test/test_tdc.dump` size.
- **Testing only word-aligned full-word writes** and ignoring `a.be`. Decide
  and document your byte-enable handling; the reference `soc_ctrl_regs.sv`
  masks write data with the byte-enable lanes.
