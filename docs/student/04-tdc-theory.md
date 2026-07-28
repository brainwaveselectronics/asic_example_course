# 04 — TDC & PET Theory

This chapter explains *what* we are building and *why it looks the way it does*.
You already know FSMs and some SystemVerilog; you do not need any physics or
instrumentation background — everything required is here. The concrete device
we build is fixed by the [TDC spec](../../docs/design/tdc-spec.md); this chapter gives
you the theory to understand every line of that spec, and to see exactly where
it deliberately falls short of a real medical scanner.

One number anchors everything below: the Croc backend constrains the system
clock to **100 MHz** (`croc/openroad/src/constraints.sdc` sets
`set TCK_SYS 10.0` and creates the clock from it), so **one clock period is
10 ns**. Keep that in your head — it is the resolution of our TDC.

> Heads-up for the labs: the Verilator testbench runs the SoC at 20 MHz
> (`TB_FREQUENCY 20000000` in `croc/sw/config.h`), so in *simulation* one cycle
> is 50 ns. Same architecture, different tick.

---

## 1. The PET story — why anyone builds a TDC

### 1.1 Annihilation and the back-to-back 511 keV photons

Positron Emission Tomography starts with a **radiotracer** — clinically usually
¹⁸F-FDG, a radioactive glucose analogue — injected into the patient. The tracer
nucleus is a **β⁺ emitter**: it decays by emitting a **positron** (e⁺, the
electron's antiparticle). The positron travels a short distance in tissue
(sub-millimeter to a few millimeters), slows down, and **annihilates** with an
ordinary electron.

Annihilation converts the combined rest mass of the e⁺/e⁻ pair into
electromagnetic energy. Conservation of energy and momentum forces a very
specific outcome: **two photons of 511 keV each, emitted back-to-back
(~180° apart)**.

Two facts make this the perfect imaging signature:

- **511 keV is a physical constant** — it is the electron rest energy
  m<sub>e</sub>c², independent of which tracer you use. Every PET scanner on
  Earth looks for the same energy.
- **The two photons define a line.** If you detect both, the annihilation
  happened somewhere on the straight line between the two detection points.
  (The 180° is not perfectly exact — residual momentum of the pair gives an
  **acollinearity** of about 0.25° FWHM, one of PET's fundamental resolution
  limits.)

### 1.2 Coincidence detection — timing *is* the detector

A single detector by itself is nearly useless. It sees a stream of **singles**:
511 keV hits, scattered photons, background — with no way to tell which photon
belongs to which annihilation.

The trick is that an annihilation produces **two** photons that leave **at the
same instant** and strike **two opposing detectors**. So: if two detectors fire
"at the same time", assume they saw the same annihilation, and draw the **Line
Of Response (LOR)** connecting them. Collect millions of LORs and reconstruct
the image tomographically.

But "at the same time" needs a hardware definition, because the photons have a
finite time of flight across the scanner and the detectors have finite timing
jitter. That definition is the **coincidence window**: two singles are accepted
as a coincidence if their timestamps differ by no more than the window:

```
accept  ⇔  |t0 − t1| ≤ window
```

**This comparison is the entire job of our chip.** The TDC produces the
timestamps t0 and t1; the coincidence unit performs the test. Everything else
(FIFO, registers, interrupt) is plumbing to get the results to software.

### 1.3 Why the window is a few nanoseconds

Two effects set the window size:

1. **Photon transit time across the bore.** For a ~0.8 m patient bore, light
   crosses in 0.8 m / 3×10⁸ m/s ≈ **2.7 ns**. A photon pair born near one
   detector arrives with a time difference of up to about that transit time, so
   the window must cover it.
2. **Detector timing resolution** — scintillator decay, photodetector response,
   and electronics jitter all smear the measured arrival times.

Clinical windows were historically ~**10–12 ns**; modern fast systems use
~**4–6 ns**. Remember these numbers — at our 10 ns clock period, a realistic
window is *smaller than one clock cycle*. We will come back to this in §5.

### 1.4 Trues, randoms, and why tighter timing wins

Not every accepted coincidence is real:

- A **true** coincidence: both photons from the same annihilation. Carries
  position information — this is signal.
- A **random** (accidental) coincidence: two *unrelated* singles that happen to
  land inside the window. Carries **no** position information — pure background.

The random rate between two detectors with singles rates S₁ and S₂ is

```
R_random ≈ 2 · τ · S1 · S2
```

where τ is the coincidence resolving time (about half the window). Two things
to notice:

- Randoms grow **linearly with the window width** — halve the window, halve
  the background.
- Randoms grow **quadratically with activity** (S₁·S₂), while trues grow
  linearly — so at high count rates randoms take over.

The field's standard figure of merit folds this together as the **Noise
Equivalent Count rate**:

```
NEC = T² / (T + S + k·R)
```

with T = trues, S = scatter coincidences, R = randoms (k depends on the
randoms-correction method, typically 1 or 2). NEC is the count rate an *ideal*,
background-free scanner would need to match your image quality. Better timing →
narrower window → smaller R → higher NEC. **Timing resolution is directly image
quality.**

### 1.5 Outlook: Time-of-Flight PET

There is a bigger prize. If you measure not just *that* both photons arrived
inside the window but the arrival-time **difference Δt precisely**, you can
localize the annihilation *along* the LOR:

```
Δx = c · Δt / 2
```

To pin the event down to ~7.5 cm you need ~**500 ps** timing resolution; modern
TOF scanners reach ~**200–400 ps FWHM** coincidence timing resolution, i.e. a
few centimeters of localization. TOF doesn't sharpen the image geometrically —
it boosts SNR, with an effective sensitivity gain scaling roughly as bore
diameter over localization width.

Do the math for our chip: 10 ns LSB → Δx ≈ 1.5 m. Larger than any scanner.
**Our TDC is emphatically not TOF-capable** — and that is fine. TOF is the
reason the fine-interpolation architectures in §3 exist, and the honest answer
to "why would anyone ever build a delay-line TDC?"

---

## 2. What a TDC actually is

A **Time-to-Digital Converter** turns a time interval — or an event's arrival
time relative to a reference clock — into a digital number. It is the
time-domain sibling of an ADC, and it is characterized by analogous metrics:

| Metric | Meaning |
|---|---|
| **LSB / resolution** | smallest distinguishable time step |
| **Dynamic range** | longest interval before the output wraps |
| **DNL / INL** | bin-width uniformity — critical for interpolating TDCs, trivial for a pure counter |
| **Single-shot precision** | jitter on one individual measurement |
| **Dead time** | how quickly it can accept back-to-back events |

The central architectural split:

- **Coarse** timing: count clock periods. Cheap; range limited by counter
  width; resolution limited by the clock period.
- **Fine** timing: interpolate *within* one clock period. Expensive; gives
  sub-period resolution.

High-performance TDCs stitch both together — a coarse counter for range plus a
fine interpolator for resolution. **Our device is coarse-only, by design.** The
next section explains why that is not laziness but an engineering conclusion.

---

## 3. The architecture ladder — resolution vs. what the digital flow can build

We rank the classic TDC architectures from *most* to *least* compatible with an
automated standard-cell flow (Yosys synthesis → OpenROAD place-and-route, no
manual placement — exactly the flow you will drive in
[Lab 5](../../labs/lab5-synthesis-pnr.md)). This ranking is the key lesson of the
whole chapter: **the physics wants fine delay lines, but the automated open
flow strongly favors the coarse counter.**

### Rung 1: Coarse counter — resolution = clock period

**How it works.** A free-running binary counter increments every clock cycle.
When an event edge arrives, latch the current count: that *is* the timestamp.

**Resolution.** Exactly one clock period. At Croc's 100 MHz target clock:
**10 ns LSB**.

**Range.** `2^N · T_clk`. Our spec uses a 28-bit counter, so:

```
2^28 · 10 ns = 268,435,456 · 10 ns ≈ 2.68 s
```

before the counter wraps around to zero.

**Flow verdict: trivial.** 100% synthesizable RTL, no placement constraints, no
calibration, fully visible in Verilator. This is what an automated
standard-cell flow does effortlessly — and it is our canonical design.

**The cost.** Resolution is hostage to the clock. You cannot do better than
10 ns without a faster clock or a fine stage.

### Rung 2: Multi-phase clock sampling — resolution = T_clk / N

**How it works.** Generate N evenly spaced phases of the clock (0°, 360°/N, …)
and sample the event input with all N of them. Whichever phase catches the edge
first gives you a fraction-of-a-period fine code on top of the coarse count.

**Resolution at 100 MHz:** 4 phases → 2.5 ns; 8 phases → 1.25 ns; 16 phases →
625 ps. Below ~1 ns you need many phases, and it stops being practical.

**Flow verdict: the digital half is easy, the clock is not.** The sampling
registers are ordinary flip-flops. But clean, equally spaced clock phases come
from a **PLL or DLL** — an analog/mixed-signal hard macro that no RTL flow
produces, and that Croc does not ship. Any skew between phases directly
corrupts the fine code. You would have to integrate and verify a macro:
moderately hard, and outside this course's scope.

### Rung 3: Tapped delay line (TDL) — resolution = one gate delay

**How it works.** Launch the event edge into a long chain of identical
buffer/delay cells. At the next clock edge, latch the output of *every* tap
simultaneously. The edge has propagated partway down the chain; the number of
stages it passed is the fine time. A thermometer-to-binary encoder turns the
tap vector (`111…1000…0`) into a number.

**Resolution.** One delay element. In the IHP SG13G2 130 nm process we target,
a loaded standard-cell buffer/inverter delay is on the order of **20–60 ps** —
roughly 100–1000× finer than our coarse counter. This is what real TOF-grade
ASIC TDCs use.

**Why an automated flow fights you at every step** — this is a genuine lesson
about the limits of the digital methodology, not an excuse:

1. **Synthesis deletes your delay line.** To Yosys/ABC, a chain of buffers
   driving no logic is redundancy to be optimized away. You must protect every
   cell (`dont_touch`-style attributes or hard macros) — you are now fighting
   your own tools.
2. **The router destroys uniformity.** Automated place-and-route scatters the
   cells and routes them with unequal wire lengths. Tap delays become
   non-uniform and even **non-monotonic**: bad DNL/INL, "bubbles" in the
   thermometer code (a 1 after a 0), wrong answers. A working TDL needs its
   elements *physically in order with matched interconnect* — manual or
   relative placement, a hand-built macro, or (on FPGAs) the dedicated carry
   chain primitive.
3. **Gate delay drifts with PVT.** Process, voltage, and temperature all change
   the per-stage delay, so a real TDL needs on-chip **calibration** (e.g.
   statistical code-density binning). That is a whole extra subsystem.
4. **Verilator cannot even see it.** A delay line is a *physical-delay*
   structure; zero-delay RTL simulation models it as a wire. It only "exists"
   after layout, simulated with back-annotated timing. That breaks the
   Verilator-first methodology every lab in this course relies on.

**Flow verdict:** best resolution achievable with standard cells, but
essentially incompatible with a push-button open PnR flow. The spec correctly
keeps it as extension theory.

### Rung 4: Vernier delay line — resolution = τ₁ − τ₂

**How it works.** Two delay lines. The START edge runs down a **slow** line
(per-stage delay τ₁); the STOP edge runs down a **fast** line (τ₂ < τ₁) and
*chases* it, gaining τ₁ − τ₂ per stage. The stage at which STOP catches START
encodes the interval. The LSB is the *difference* τ₁ − τ₂ — a fraction of a
single gate delay, in the single-digit-to-~15 ps range.

**Flow verdict:** everything wrong with the TDL, squared. Two matched delay
lines that must hold a precise, stable *difference* in delay; doubled placement
discipline; doubled calibration; even tighter sensitivity to mismatch. Highest
resolution, least automatable. Pure outlook material.

### The ladder at a glance

| Architecture | Resolution (this process/clock) | Automated digital flow? | Role here |
|---|---|---|---|
| Coarse counter | = T_clk = **10 ns** @ 100 MHz | ✅ trivial, fully synthesizable | **our design** |
| Multi-phase (N phases) | T_clk/N (2.5 ns @ 4φ, 1.25 ns @ 8φ) | ⚠️ needs a PLL/DLL macro | discussed only |
| Tapped delay line | ~20–60 ps (one gate) | ⛔ manual placement + calibration; invisible to Verilator | extension theory |
| Vernier | ~5–15 ps (τ₁ − τ₂) | ⛔⛔ two matched lines | outlook |

**The takeaway:** we trade clinical timing resolution for a design that
actually completes the automated Yosys → OpenROAD → KLayout flow — and now you
know *exactly* what that trade consists of.

---

## 4. Asynchronous inputs and metastability

### 4.1 The problem

Our four detector inputs `tdc_event_i[3:0]` are **asynchronous**: a photon does
not consult our clock before arriving. Whenever a flip-flop samples an input
that changes inside its **setup/hold aperture**, the FF can go **metastable** —
its output hovers between 0 and 1 and resolves to a valid level only after an
unpredictable extra delay. If downstream logic uses that half-resolved value in
the same cycle, different gates may read it differently, and your FSM walks off
into an illegal state.

You cannot prevent metastability. You can only make its *consequences*
astronomically unlikely.

### 4.2 The fix: the 2-flip-flop synchronizer

Put **two flip-flops in series** on each asynchronous input, both clocked by
the system clock:

```
async ──▶ FF1 ──▶ FF2 ──▶ (rest of the design)
           │
           └── may go metastable — but has ~a full clock
               period to settle before FF2 samples it
```

FF1 is the sacrificial stage: it may go metastable, but it then has almost a
full clock period to settle before FF2 samples it. FF2's output is (with
overwhelming probability) a clean, stable level, and **only FF2's output** is
ever used by the rest of the design.

This is exactly what the spec's "2-FF synchronized, rising-edge detected"
means. One rule follows immediately: **edge detection runs on the synchronized
signal** (`sync_q & ~sync_q_delayed`), never on the raw asynchronous pin. You
will build precisely this in [Lab 2](../../labs/lab2-rtl-warmup.md).

### 4.3 MTBF — the number that justifies "two is enough"

The standard model for synchronizer reliability is the Mean Time Between
(synchronization) Failures:

```
        exp( t_r / τ )
MTBF = ─────────────────
        T0 · f_clk · f_data
```

- `t_r` — **resolving time** available for metastability to settle: about one
  clock period minus FF2's setup time (≈ 10 ns here).
- `τ` — the FF's **metastability time constant** (how fast it exits
  metastability; process-dependent, on the order of tens of ps in this class
  of node).
- `T0` — the FF's **susceptibility/aperture constant**.
- `f_clk`, `f_data` — clock rate and event-edge rate.

The intuition to internalize: MTBF depends **exponentially** on `t_r / τ`.
Every extra bit of settling time — a slower clock, or one more synchronizer
stage adding a whole extra period — multiplies MTBF by enormous factors.
Because our event rate is low (detector pulses, not a saturated data bus) and
the clock is a modest 100 MHz, a 2-FF synchronizer already gives an MTBF
ranging from "years" to "longer than the age of the universe" for typical
constants. That is why 2-FF is the textbook default and is sufficient here;
a third stage would be belt-and-braces.

### 4.4 The synchronizer's hidden cost — why we cannot beat one clock period

A synchronizer buys reliability by **destroying sub-cycle timing information**:

- It adds 2–3 cycles of latency, and — crucially — **±1 clock cycle of
  quantization uncertainty** in *when* the event is registered.
- Once you synchronize an edge, its arrival is quantized to a clock edge. The
  sub-cycle phase is gone, permanently. **This is the fundamental reason a
  synchronize-then-timestamp design can never resolve better than one clock
  period.** The fine architectures of §3 must tap the *raw asynchronous edge
  before synchronization* — which is exactly why they cannot live inside the
  clean synchronous timing model the digital flow assumes.
- The uncertainty is **per channel**: ch0 and ch1 each carry their own ±1-cycle
  sync uncertainty, so the *measured* Δt between two genuinely coincident
  photons can be off by up to ~2 cycles (~20 ns) from the true Δt. For a
  device that measures in 10 ns units, that is a real, honest limitation —
  and one more reason ours is a pedagogical instrument, not a clinical one.

We synchronize before timestamping because correctness beats resolution: a
metastable timestamp is worse than a coarse one.

---

## 5. Our design, walked through against the numbers

Everything normative lives in the [TDC spec](../../docs/design/tdc-spec.md) — base
address `croc_pkg::UserBaseAddr`, the 0x00–0x20 register map, FIFO word format,
overflow policy. Here we check that the spec's choices are *self-consistent*
and see what they mean quantitatively. (You will implement the bus interface in
[Lab 3](../../labs/lab3-bus-integration.md) and the coincidence/IRQ logic in
[Lab 4](../../labs/lab4-coincidence-irq.md).)

### 5.1 Counter width and wraparound

The 28-bit free-running counter at the 100 MHz target clock wraps every

```
2^28 × 10 ns ≈ 2.68 s
```

and the FIFO word's `[27:0]` timestamp field is exactly 28 bits — the full
counter, no truncation. Clean.

The wrap has one sharp edge: for two events straddling a wrap (t0 near
`0xFFFFFFF`, t1 just past zero), `|t0 − t1|` must be computed in **modular
28-bit arithmetic**. A naive subtract sees a difference of ~2.68 s where the
true gap is a few cycles. Keep this in mind when you write the coincidence
comparison — and when you write the testbench for it.

### 5.2 The coincidence window, in cycles

The spec's `WINDOW` register holds the window in **clock cycles** (16 bits).
Now recall §1.3: a physically meaningful PET window is ~4–12 ns — **less than
two cycles** at 100 MHz. Meanwhile the register can express up to
`65535 × 10 ns ≈ 655 µs`, about five orders of magnitude beyond anything
physical. Realistic settings are `WINDOW = 0` (same-cycle) or `1`.

This is deliberate and worth understanding rather than "fixing": our device
demonstrates the *architecture* of coincidence detection — timestamp, compare,
count, interrupt — in units already coarser than the physical window. The wide
register is what makes the mechanism *testable* in the lab, where your stimulus
generator, not physics, sets the time differences.

### 5.3 FIFO depth vs. event rates

The shared timestamp FIFO is 16 entries deep. Real PET singles rates are
~10⁵–10⁶ events/s per detector, so a shared depth-16 FIFO fills in `16 / R`:

| Singles rate | FIFO fills in |
|---|---|
| 100 kHz | 160 µs |
| 1 MHz | 16 µs |

At realistic rates you would need to drain the FIFO by interrupt within tens of
microseconds, forever. For our *controlled lab stimulus* the depth is plenty —
and the `FIFO_THRESH` interrupt exists precisely so software drains the FIFO
before it fills. When it does overflow, the spec's policy is: **drop the newest
event, set the sticky `OVERFLOW` flag, never silently reorder**. Contrast this
with a drop-oldest policy: drop-newest preserves the already-stored history and
makes the loss *visible*, at the price of losing the most recent data. Which
would a real instrument choose? Worth a minute of thought.

### 5.4 From event to interrupt

Trace one photon through the design:

1. Edge arrives on `tdc_event_i[n]` (asynchronous).
2. 2-FF synchronizer + rising-edge detect (§4) — costs the sub-cycle phase.
3. Current 28-bit count is captured; `{channel id, timestamp}` is pushed into
   the FIFO (if the channel is enabled in `CH_MASK` and the FIFO has room).
4. The coincidence unit compares ch0/ch1 timestamps: `|t0 − t1| ≤ WINDOW`
   (modular arithmetic!). A hit increments `COINC_COUNT` and, if enabled,
   raises the interrupt.
5. In Croc, the TDC's IRQ line drives `user_domain.interrupts_o[0]`, which
   arrives at the CVE2 core as fast interrupt **IRQ 20** — your C handler
   dispatches on that number ([Lab 4](../../labs/lab4-coincidence-irq.md)).
6. Software reads `FIFO_DATA` to pop timestamps and writes 1 to clear
   `IRQ_STATUS`.

That is a complete, miniature coincidence-detection data path — the same shape
as the real thing, ~10⁴× coarser in time.

---

## 6. Extension ideas (if you are ahead)

Ordered roughly by effort; agree on scope with the instructor first.

1. **Wraparound torture test.** Write a directed testbench that places event
   pairs exactly across the 28-bit wrap and proves your coincidence comparison
   is modular. Cheap, high-value, catches a classic bug.
2. **MTBF calculation.** Take the formula in §4.3, plug in a plausible
   τ ≈ 20 ps and T0, and compute MTBF at 100 MHz for event rates of 1 kHz and
   1 MHz. How much does a third synchronizer stage buy? (Answer in orders of
   magnitude.)
3. **Drop-oldest FIFO variant.** Implement the opposite overflow policy behind
   a parameter and write a test that demonstrates the observable difference.
   Argue in one paragraph which policy a clinical instrument should use.
4. **All-pairs coincidence.** The spec's unit watches ch0/ch1 only. Extend the
   comparator to any pair among the four channels, with a pair-select or
   pair-mask register (keep the spec's existing map intact; add above 0x20).
5. **Statistics counters.** Add singles counters per channel and compute the
   expected randoms rate `2·τ·S1·S2` in software; compare against measured
   coincidences when driving the inputs with uncorrelated stimuli. This
   reproduces §1.4 on your own silicon-bound design.
6. **Multi-phase thought experiment (paper only).** Assume a 4-phase clock
   existed. Sketch the sampling registers and the fine-code encoder, and
   identify precisely which piece the digital flow cannot give you.
7. **Delay-line study — now a real build.** Find the actual buffer-cell
   delays in the PDK's liberty file and the timing reports, estimate what LSB
   a TDL would have in this process, and list the reasons from §3 it would
   not survive the flow unprotected. Then go do it for real: this study
   became the optional [Lab 7](../../labs/lab7-fine-tdl.md), with a register-map
   extension drafted in the [spec](../../docs/design/tdc-spec.md) (v0.2).

---

*The Croc SoC used throughout this course is by ETH Zürich and the University
of Bologna, licensed under Solderpad 0.51. This chapter's PET/TDC material is
original course content; the canonical device definition is the
[TDC spec](../../docs/design/tdc-spec.md). Start of the practical track:
[Lab 1](../../labs/lab1-environment.md).*
