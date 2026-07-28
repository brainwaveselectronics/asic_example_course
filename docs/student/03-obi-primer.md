# OBI Primer: Talking to Hardware over a Bus

You have written FSMs and counters. Now your design has to talk to a CPU. This
document explains how that works in the Croc SoC: what a bus is, how the OBI
protocol used by Croc behaves cycle by cycle, and the exact SystemVerilog
pattern you will use to build the TDC's register file in
[Lab 3](../../labs/lab3-bus-integration.md).

No prior bus-protocol knowledge is assumed. You should have skimmed the
[TDC spec](../../docs/design/tdc-spec.md) first, because its register map is what we
are building an interface for.

## 1. Why SoCs use buses: memory-mapped I/O

A RISC-V core only knows two ways to touch the outside world: **load** and
**store** instructions. It has no special "talk to the UART" instruction.
Instead, every peripheral is assigned a range of *addresses*, and its control
registers appear as if they were memory words at those addresses. This is
**memory-mapped I/O (MMIO)**: *a register is just an address*.

Write `0x1` to address `0x2000_0000` and — if the TDC's CTRL register lives
there — the TDC turns on. From software this is a plain pointer dereference.
Croc's software library ([croc/sw/lib/inc/util.h](../../croc/sw/lib/inc/util.h))
wraps it as:

```c
// util.h: returns a volatile pointer to (base + offset)
static inline volatile uint32_t *reg32(const unsigned int base, int offs);

// e.g. the GPIO driver (croc/sw/lib/src/gpio.c):
*reg32(GPIO_BASE_ADDR, GPIO_OUT_REG_OFFSET) = value;   // store  = register write
uint32_t v = *reg32(GPIO_BASE_ADDR, 0x0);              // load   = register read
```

(`volatile` tells the compiler each access really must happen — it must not
cache or reorder them.)

Who decides which address belongs to whom? The **address map**. Croc's map
(from `croc/rtl/croc_pkg.sv` and the README) includes:

| Range | What lives there |
|---|---|
| `0x0300_0000 – 0x0300_1000` | SoC control registers |
| `0x0300_2000 – 0x0300_3000` | UART |
| `0x0300_5000 – 0x0300_6000` | GPIO |
| `0x1000_0000 + SRAM size`   | SRAM (also the boot address) |
| `0x2000_0000 – 0x8000_0000` | **User domain — your design** |

The **bus** is the plumbing that makes this work: it carries each load/store
from the core to whichever peripheral owns that address, and carries the
response back. In Croc the bus protocol is **OBI** (Open Bus Interface), an
OpenHW Group standard; Croc implements **OBI v1.6.0**. A crossbar in
`croc_domain` routes by address, and everything in
`0x2000_0000 – 0x8000_0000` is passed through to `user_domain.sv` — where a
demultiplexer hands it to the `UserDesign` slot your TDC will occupy
(`croc_pkg::UserBaseAddr = 0x2000_0000`).

Terminology you will see everywhere in the code: a **manager** initiates
transactions (the core, the debug module), a **subordinate** responds to them
(SRAM, UART, your TDC). Older texts say master/slave; OBI and Croc use
manager/subordinate.

## 2. OBI in one page

OBI is a **point-to-point** protocol: one manager port wired to one
subordinate port. (Fabrics like Croc's crossbar and the user-domain demux are
built *out of* point-to-point links — your TDC only ever sees its own single
link and never needs to know about the fabric.)

Each transaction has two phases on two channels:

- **A-channel** (address channel, manager → subordinate): "here is a request"
  — address, read-or-write, write data. Handshake: `req` / `gnt`.
- **R-channel** (response channel, subordinate → manager): "here is the
  answer" — read data, error flag. Handshake: `rvalid` (Croc configures OBI
  *without* `rready`, so there is no backpressure on responses).

In the RTL, an entire direction is bundled into one struct. Your TDC's port
list is just:

```systemverilog
input  croc_pkg::sbr_obi_req_t obi_req_i,   // req + A-channel payload
output croc_pkg::sbr_obi_rsp_t obi_rsp_o    // gnt + rvalid + R-channel payload
```

The signals inside, as Croc configures them (`SbrObiCfg` in
`croc/rtl/croc_pkg.sv`: 32-bit address, 32-bit data, 3-bit ID, no `rready`,
no optional signals):

| Struct field | Width | Direction (your view) | Meaning |
|---|---|---|---|
| `req` | 1 | in | A-channel valid: a request is on `a.*` |
| `a.addr` | 32 | in | Byte address of the access |
| `a.we` | 1 | in | 1 = write, 0 = read |
| `a.be` | 4 | in | Byte enables: which of the 4 write lanes are live |
| `a.wdata` | 32 | in | Write data |
| `a.aid` | 3 | in | Transaction ID (echo it back!) |
| `a_optional` | 1 | in | Dummy placeholder, unused in Croc — ignore |
| `gnt` | 1 | out | A-channel ready: you accept the request this cycle |
| `rvalid` | 1 | out | R-channel valid: the response is on `r.*` this cycle |
| `r.rdata` | 32 | out | Read data (don't care for writes) |
| `r.rid` | 3 | out | Must equal the `aid` of the request being answered |
| `r.err` | 1 | out | 1 = bus error (the core takes a load/store fault) |
| `r_optional` | 1 | out | Dummy placeholder — drive 0 |

Note the direction bookkeeping: `gnt` and `rvalid` travel subordinate →
manager, which is why they live in the *response* struct. Byte enables are
called `be` here (AXI calls the same thing `wstrb`), and the error is a single
`err` bit, roughly AXI's `SLVERR`.

The manager-side types (`mgr_obi_req_t`/`mgr_obi_rsp_t`) are identical except
for a 1-bit ID; the crossbar widens IDs to 3 bits so it can route responses
back to the right manager. That is all `aid`/`rid` is for — and all *you* must
do is copy `aid` into `rid`.

## 3. The handshake rules

OBI transactions are two-phase: first the **A-phase** (request is granted),
then the **R-phase** (response is delivered). The rules, numbered so the
diagrams below can refer to them:

1. The manager asserts `req` and holds all `a.*` fields **stable until you
   grant**. The A-phase completes at the first clock edge where
   `req && gnt` are both high.
2. You stall the manager by holding `gnt` low. You may also just tie
   `gnt = 1'b1` permanently — "always ready" — which is what Croc's own
   simple peripherals do, and what your register file will do.
3. Every granted request — **reads AND writes** — must be answered with
   exactly one R-phase: `rvalid` high for **exactly one cycle**, with `rdata`
   (for reads), `rid = aid`, and `err`.
4. The R-phase must begin **no earlier than the clock edge that ended the
   A-phase**. Answering combinationally in the same cycle is illegal. The
   minimal legal (and standard) pattern is one cycle of latency:
   `rvalid <= req && gnt` registered.
5. Croc sets `UseRReady = 0`, so there is **no R-channel handshake**: the
   manager unconditionally accepts whatever is on `r.*` in the cycle `rvalid`
   is high. You cannot stretch a response, and holding `rvalid` two cycles
   counts as *two* responses.
6. Responses go back **in order**. (The user-domain demux even stalls new
   requests that would cross subordinates while up to `NumMaxTrans = 2`
   responses are outstanding — you get in-order behavior for free as long as
   you follow rule 3.)

### Write transaction (subordinate with `gnt` tied high)

One cycle of A-phase, response in the next cycle. `x` marks don't-care.

```
cycle          |    0    |    1    |    2    |    3    |
clk            _/‾‾‾‾\___/‾‾‾‾\___/‾‾‾‾\___/‾‾‾‾\___/‾‾
req            _________/‾‾‾‾‾‾‾‾‾\_____________________
a.addr         xxxxxxxxx<  0x08   >xxxxxxxxxxxxxxxxxxxxx
a.we           _________/‾‾‾‾‾‾‾‾‾\_____________________   (1 = write)
a.be           xxxxxxxxx<  4'hF   >xxxxxxxxxxxxxxxxxxxxx
a.wdata        xxxxxxxxx<  100    >xxxxxxxxxxxxxxxxxxxxx
a.aid          xxxxxxxxx<  3'd5   >xxxxxxxxxxxxxxxxxxxxx
gnt            ‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾   (tied 1: rule 2)
                         ^ A-phase completes here (req && gnt, rule 1)
rvalid         ___________________/‾‾‾‾‾‾‾‾‾\___________   (rules 3+4: one cycle later)
r.rid          xxxxxxxxxxxxxxxxxxx<  3'd5   >xxxxxxxxxxx   (echo of aid)
r.err          _________________________________________   (0 = OK)
```

The register itself updates at the edge between cycle 1 and cycle 2 — but the
transaction is only *finished*, from the core's point of view, when `rvalid`
fires in cycle 2. Yes, **writes get a response too** (rule 3); it just carries
no data.

### Read transaction, with one stall cycle

Here the subordinate keeps `gnt` low for one cycle (a subordinate that can
stall — your TDC won't need to, but you must recognize the pattern). Watch the
manager hold `req` and `a.*` stable across the stall (rule 1).

```
cycle          |    0    |    1    |    2    |    3    |    4    |
clk            _/‾‾‾‾\___/‾‾‾‾\___/‾‾‾‾\___/‾‾‾‾\___/‾‾‾‾\___/‾‾
req            _________/‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾\_____________________
a.addr         xxxxxxxxx<        0x10       >xxxxxxxxxxxxxxxxxxxx
a.we           _________________________________________________   (0 = read)
a.aid          xxxxxxxxx<        3'd2       >xxxxxxxxxxxxxxxxxxxx
gnt            ___________________/‾‾‾‾‾‾‾‾‾\____________________   (low in cycle 1: stall)
                                  ^ A-phase completes here
rvalid         _____________________________/‾‾‾‾‾‾‾‾‾\__________
r.rdata        xxxxxxxxxxxxxxxxxxxxxxxxxxxxx<  data   >xxxxxxxxxx
r.rid          xxxxxxxxxxxxxxxxxxxxxxxxxxxxx<  3'd2   >xxxxxxxxxx
r.err          __________________________________________________
```

Because a new A-phase may overlap the previous R-phase, an always-ready,
one-cycle-latency subordinate is *fully pipelined*: it can accept one request
and deliver one response in every cycle, staggered by one. That is exactly the
subordinate we build next.

## 4. The minimal register-file subordinate

This is the template for the TDC register file, distilled from Croc's own
`soc_ctrl_regs.sv` (its SoC-control register file uses the same structure:
sample the A-phase into flip-flops, answer from those flip-flops one cycle
later, `gnt` tied high). It compiles against Croc's `sbr_obi_req_t` /
`sbr_obi_rsp_t` exactly as `croc_pkg.sv` defines them.

```systemverilog
// Minimal OBI register-file subordinate for the Croc user domain.
// Protocol contract implemented here (croc SbrObiCfg: UseRReady=0, 32b addr/data, 3b id):
//  - gnt is constant 1: every request is accepted immediately (never stalls).
//  - Every granted request (read OR write) gets exactly one rvalid, one cycle later.
//  - rid must echo the request's aid; err flags bad offsets.
`include "common_cells/registers.svh"  // for `FF

module user_regfile #(
  parameter type obi_req_t = logic,   // instantiate with croc_pkg::sbr_obi_req_t
  parameter type obi_rsp_t = logic    // instantiate with croc_pkg::sbr_obi_rsp_t
) (
  input  logic     clk_i,
  input  logic     rst_ni,
  input  obi_req_t obi_req_i,
  output obi_rsp_t obi_rsp_o
);
  // ---- register offsets (word aligned, from the subordinate's base) ----
  localparam logic [7:0] REG0_OFFSET = 8'h00;
  localparam logic [7:0] REG1_OFFSET = 8'h04;

  logic [31:0] reg0_d, reg0_q;
  logic [31:0] reg1_d, reg1_q;
  `FF(reg0_q, reg0_d, '0, clk_i, rst_ni)
  `FF(reg1_q, reg1_d, '0, clk_i, rst_ni)

  // ---- A-phase: capture what the R-phase needs, one cycle later ----
  logic                              req_q;   // "a request was granted last cycle"
  logic                              we_q;
  logic [$bits(obi_req_i.a.aid)-1:0] id_q;
  logic [7:2]                        addr_q;  // word address bits inside our window
  `FF(req_q,  obi_req_i.req,         '0, clk_i, rst_ni)
  `FF(we_q,   obi_req_i.a.we,        '0, clk_i, rst_ni)
  `FF(id_q,   obi_req_i.a.aid,       '0, clk_i, rst_ni)
  `FF(addr_q, obi_req_i.a.addr[7:2], '0, clk_i, rst_ni)

  // byte-enable mask for partial writes
  logic [31:0] be_mask;
  for (genvar i = 0; i < 4; i++) begin : gen_be_mask
    assign be_mask[8*i +: 8] = {8{obi_req_i.a.be[i]}};
  end

  // ---- write path (acts in the A-phase cycle, i.e. when req && gnt) ----
  always_comb begin
    reg0_d = reg0_q;
    reg1_d = reg1_q;
    if (obi_req_i.req && obi_req_i.a.we) begin  // gnt==1, so req means "granted"
      unique case ({obi_req_i.a.addr[7:2], 2'b00})
        REG0_OFFSET: reg0_d = (obi_req_i.a.wdata & be_mask) | (reg0_q & ~be_mask);
        REG1_OFFSET: reg1_d = (obi_req_i.a.wdata & be_mask) | (reg1_q & ~be_mask);
        default: ;  // unmapped: ignore write
      endcase
    end
  end

  // ---- R-phase: respond exactly one cycle after the grant ----
  always_comb begin
    obi_rsp_o        = '0;      // rdata=0, err=0, r_optional=0
    obi_rsp_o.gnt    = 1'b1;    // always ready: single-cycle, never stalls
    obi_rsp_o.rvalid = req_q;   // one response per granted request
    obi_rsp_o.r.rid  = id_q;    // echo the transaction ID
    if (req_q && !we_q) begin
      unique case ({addr_q, 2'b00})
        REG0_OFFSET: obi_rsp_o.r.rdata = reg0_q;
        REG1_OFFSET: obi_rsp_o.r.rdata = reg1_q;
        default:     obi_rsp_o.r.rdata = 32'h0;  // TDC spec: unmapped reads as zero
      endcase
    end
  end
endmodule
```

Read it against the rules from section 3:

- **`gnt = 1'b1`** (rule 2): never stalls, so `req` alone means "granted".
- **`rvalid = req_q`** (rules 3+4): a plain flip-flop delays the grant by one
  cycle to produce exactly one response per request — for writes too.
- **`id_q`, `we_q`, `addr_q`**: the `a.*` fields are only guaranteed valid
  during the A-phase, so everything the R-phase needs is sampled into
  flip-flops.
- **`be_mask` merge**: `(wdata & mask) | (q & ~mask)` updates only the
  enabled byte lanes, so a byte-sized store doesn't clobber its neighbors.
  (Croc's `soc_ctrl_regs` uses a simpler mask-only variant; the merge is the
  more correct habit.)
- **Address decode uses `addr[7:2]` only**: bits [1:0] are the byte offset
  within a word, and the high bits are already guaranteed by the user-domain
  demux — your module only ever sees addresses inside its own window.

In `user_domain.sv` this module replaces the placeholder error subordinate
(instance `i_your_design_goes_here`) on the `UserDesign` demux slot:

```systemverilog
  user_regfile #(
    .obi_req_t ( sbr_obi_req_t ),
    .obi_rsp_t ( sbr_obi_rsp_t )
  ) i_user_design (
    .clk_i,
    .rst_ni,
    .obi_req_i ( user_design_obi_req ),
    .obi_rsp_o ( user_design_obi_rsp )
  );
```

[Lab 3](../../labs/lab3-bus-integration.md) walks through this integration step by
step, including adding the files to `Bender.yml` and regenerating the file
lists (`./run_synthesis.sh --flist` and `./run_verilator.sh --flist`).

Good in-repo reading, ordered by complexity: `croc/rtl/obi/obi_err_sbr.sv`
(respond-with-error), `croc/rtl/soc_ctrl/soc_ctrl_regs.sv` (register file,
closest to what the TDC needs), `croc/rtl/obi_timer/obi_timer.sv` (a complete
small peripheral).

## 5. Common mistakes (each one costs a debugging afternoon)

**Combinational `rvalid`** — `assign rvalid = req;` violates rule 4 (the
R-phase may not start in the A-phase cycle). The demux's in-flight counter
and the core both misbehave. `rvalid` must come from a flip-flop.

**Forgetting to respond to writes** — writes need `rvalid` too. If you only
answer reads, the core's load-store unit waits forever for the write
response. Classic symptom: *simulation freezes right after the first store to
your peripheral*.

**Combinational `gnt` loops** — deriving `gnt` combinationally from signals
that themselves depend on your response (or gating it on `rvalid`) can create
a combinational feedback loop through the interconnect, or a deadlock where
each side waits for the other. Keep `gnt` trivial: constant `1'b1`, or driven
only by internal registered state (e.g. `~busy_q` for a multi-cycle
subordinate).

**Holding `rvalid` for multiple cycles** — with `UseRReady = 0` there is no
`rready` to pace you; every cycle of `rvalid` counts as one response
(rule 5). Hold it exactly one cycle per granted request.

**Not echoing `aid` → `rid`** — response routing through the mux/crossbar
relies on the ID. Even Croc's trivial error subordinate dedicates a FIFO just
to echo IDs correctly. Register `aid`, return it as `rid`.

**Ignoring `be` strobes** — if you write all 32 bits regardless of `be`, a
byte store (`sb`, or C code using `reg8`) silently corrupts the other three
bytes of the register. Expand `be` to a lane mask and merge, as in the
template. (On reads, treat `be` as don't-care: Croc's config makes managers
drive full byte enables anyway, and `be` only qualifies write lanes.)

**Decoding the full 32-bit address** — comparing `a.addr == 32'h2000_0008`
ties your module to one base address and wastes logic. Decode only the low
offset bits (`addr[7:2]` in the template); the demux guarantees the window.

**Using `a.*` fields in the R-phase cycle** — `a.addr`, `a.we`, `a.aid` are
only valid while the request is being presented. By the time your response
goes out, the manager may already be presenting the *next* request. Sample
what you need into `*_q` flip-flops during the A-phase.

**Undefined unmapped-address behavior** — decide what a read/write to an
unused offset inside your 4 KB window does, and implement it deliberately.
Croc's own style (`soc_ctrl_regs`, and the `obi_err_sbr` default subordinate)
is to return `err` with read data `0xBADCAB1E`. The
[TDC spec](../../docs/design/tdc-spec.md) instead mandates: unmapped offsets read
as zero and ignore writes, with no `err`. Follow the spec — but *some*
defined behavior is mandatory either way, because an X on `rdata` or `err`
propagates straight into the core.

## 6. From template to TDC register file

The [TDC spec](../../docs/design/tdc-spec.md) is the single source of truth for the
register map; here is how each register maps onto the template's patterns.
Base address is `croc_pkg::UserBaseAddr = 0x2000_0000` (the `UserDesign`
demux slot), and all offsets fit comfortably in the `addr[7:2]` decode
(which covers offsets `0x00`–`0xFC` of the 4 KB window).

| Offset | Register | Pattern |
|---|---|---|
| `0x00` | `CTRL` | Plain RW flip-flops like `reg0` — **except** bit 1 `FIFO_FLUSH` is write-1, self-clearing: on a write with that bit set, pulse the flush for one cycle and let the stored bit fall back to 0. |
| `0x04` | `STATUS` | Read-only: no write path at all. `rdata` is assembled combinationally from datapath state (FIFO empty/full/level, sticky `OVERFLOW`). Writes to it are ignored. |
| `0x08` | `WINDOW` | Plain RW, bits [15:0] used. |
| `0x0C` | `CH_MASK` | Plain RW, bits [3:0] used. |
| `0x10` | `FIFO_DATA` | Read **with a side effect**: a granted *read* of this offset pops one FIFO entry. Detect it in the A-phase (`req && !a.we && offset == 0x10`) so exactly one pop happens per read, and return the popped word in the R-phase. Reads as `0xFFFFFFFF` when empty. |
| `0x14` | `IRQ_EN` | Plain RW, bits [1:0]. |
| `0x18` | `IRQ_STATUS` | RW/W1C: hardware *sets* bits, and a write clears exactly the bits that are 1 in `wdata` (`q & ~wdata` merged with hardware set) — the standard "write-1-to-clear" interrupt-status idiom. |
| `0x1C` | `FIFO_THRESH` | Plain RW, bits [4:0]. |
| `0x20` | `COINC_COUNT` | Read-only counter maintained by the coincidence unit; cleared by hardware on `ENABLE` 0→1. |
| other  | — | Read as zero, writes ignored, `err = 0` (spec section "Register map"). |

Two registers deserve extra care in [Lab 3](../../labs/lab3-bus-integration.md) and
[Lab 4](../../labs/lab4-coincidence-irq.md): `FIFO_DATA` (the pop must be qualified
with *read*, *grant*, and *this offset* — popping on writes or on every cycle
the address matches is a classic bug) and `IRQ_STATUS` (W1C, so software can
clear one interrupt cause without racing the other).

Once this register file works, the C driver side is just `reg32` accesses,
mirroring Croc's own drivers in `croc/sw/lib/`:

```c
#define TDC_BASE_ADDR 0x20000000   // croc_pkg::UserBaseAddr

*reg32(TDC_BASE_ADDR, 0x08) = 20;             // WINDOW = 20 cycles
*reg32(TDC_BASE_ADDR, 0x00) = 0x1;            // CTRL.ENABLE
uint32_t ev = *reg32(TDC_BASE_ADDR, 0x10);    // pop one FIFO entry
```

## 7. Where to read more

- **The official spec:** OBI v1.6.0, an OpenHW Group standard. The PDF lives
  in the openhwgroup/obi repository:
  <https://github.com/openhwgroup/obi/blob/072d9173c1f2d79471d6f2a10eae59ee387d4c6f/OBI-v1.6.0.pdf>
  (this is the exact link Croc's README points to). Sections on the A/R
  handshake formalize everything in section 3 of this primer.
- **The SystemVerilog OBI IP collection** (mux, demux, crossbar, error
  subordinate, typedef macros): [pulp-platform/obi](https://github.com/pulp-platform/obi),
  vendored into Croc at `croc/rtl/obi/`.
- **Croc's own configuration:** `croc/rtl/croc_pkg.sv` (the `MgrObiCfg` /
  `SbrObiCfg` structs and the fully written-out req/rsp types) and
  `croc/rtl/user_domain.sv` (the demux and the placeholder your TDC
  replaces).
- Next in this series: [TDC theory](../../docs/student/04-tdc-theory.md) — what a
  time-to-digital converter actually measures, and why the coarse counter is
  only the beginning.

---

*Croc and its OBI IPs are by ETH Zurich & University of Bologna, licensed
under Solderpad 0.51; OBI is an OpenHW Group standard. This primer is
original course material.*
