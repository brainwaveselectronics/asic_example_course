# 06 — cocotb: Python Testbenches (Option B)

The labs' canonical testbenches are SystemVerilog, and you should write at
least one (Lab 2) — bench-writing teaches language skills your RTL needs.
But this course also carries a **Python track**: the same unit tests, written
with [cocotb](https://www.cocotb.org/). If you are fluent in Python and new
to SV, this is where verification stops being a syntax fight. It is also not
a toy detour: **Tiny Tapeout's submission template tests designs with
cocotb**, so the Lab 6/7 tapeout path speaks it natively.

## 1. What cocotb is

cocotb (coroutine-based cosimulation testbench) drives an ordinary Verilog
simulator through its programming interface (VPI): the RTL compiles
unchanged in the simulator, while your *testbench* is a Python module. Each
test is an `async` function; `await` hands control to the simulator until an
event of interest (a clock edge, a time delay) occurs.

```python
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

@cocotb.test()
async def counts_up(dut):
    cocotb.start_soon(Clock(dut.clk_i, 10, "ns").start())
    dut.rst_ni.value = 0
    await Timer(33, "ns")
    dut.rst_ni.value = 1
    dut.en_i.value = 1
    for expected in range(1, 11):
        await RisingEdge(dut.clk_i)
        await Timer(1, "ns")                  # read AFTER the update (Lab 2!)
        assert int(dut.count_o.value) == expected
```

Signals are attributes of `dut`; `.value` reads/writes them. The
`@cocotb.test()` functions in a module run as a regression, with a result
table at the end.

Our simulator for this track is **Icarus Verilog** (in the course container,
next to Verilator): event-driven, so the delay-line's behavioral `#`-delays
work natively. Verilator also has cocotb support; Icarus is the
lowest-friction default for unit-level work.

## 2. Why bother, when we have SV benches?

- **Reference models are one-liners.** The wrap-correct distance check of
  Lab 4 is `min((a-b)%2**28, (b-a)%2**28) <= win` — and the FIFO's model is
  `collections.deque`. Randomized testing against a model (hundreds of
  vectors) costs a `for` loop; in the SV bench it would be a project.
- **The whole Python ecosystem is in your testbench:** numpy histograms for
  the Lab 7 code-density calibration, matplotlib for DNL plots, pytest-style
  thinking.
- **Industry and community reality:** cocotb is the de-facto verification
  entry of the open-silicon world (Tiny Tapeout included), and cosimulation
  skills transfer to every commercial simulator (VPI/VHPI is standard).
- What it does **not** replace here: the full-SoC tests (Labs 3/4 run C on
  the CVE2 core through the JTAG-boot testbench — that *is* the system test),
  and the one SV bench you write for the craft of it.

## 3. Running the course's cocotb benches

Reference benches live in `croc/rtl/user_domain/cocotb/` (one
`test_<dut>.py` per building block plus a Makefile). Inside the container:

```sh
cd /fosic/designs/croc/rtl/user_domain/cocotb
make DUT=tdc_fifo          # one DUT
make regression            # all five
```

The container ships **cocotb 2.0** — mind the version when reading
tutorials: most online material still shows the 1.x API. The visible
differences for us: Makefile variables are `COCOTB_TOPLEVEL` and
`COCOTB_TEST_MODULES` (the 1.x `TOPLEVEL`/`MODULE` names are gone), and the
runner prints a per-test result table.

## 4. Pitfalls we already hit for you

- **One build directory per DUT.** cocotb caches the compiled simulator in
  `SIM_BUILD`; switching DUTs without separate build dirs reruns the *old*
  DUT ("Can not find root handle …"). The course Makefile sets
  `SIM_BUILD = sim_build_$(DUT)`.
- **The post-edge read.** `await RisingEdge(clk)` resumes *at* the edge —
  read registered outputs after a `Timer(1, "ns")`, or you race the update.
  Same lesson as Lab 2's SV pitfall, same fix, different language.
- **Icarus is stricter than Verilator** about one SV rule that bites this
  course: a variable may not mix continuous and procedural drivers (found in
  the delay-line's behavioral chain; the reference RTL is now clean for
  both).
- **Reproducible randomness:** seed your `random` (`random.seed(42)`) —
  an irreproducible failing test is worthless. Course policy.

## 5. Where to go deeper

- cocotb documentation: <https://docs.cocotb.org/> (2.x! — check the
  version selector) — the *Writing Testbenches* chapter is the tutorial.
- The course reference benches themselves — deliberately written as reading
  material, most heavily commented: `test_tdc_fifo.py` (reference-model
  pattern) and `test_tdc_delay_line.py` (timing-driven stimulus).
- Tiny Tapeout's testing guide: <https://tinytapeout.com/guides/testing/> —
  the same style against their tile template.

## References

- cocotb project, <https://www.cocotb.org/>, docs at
  <https://docs.cocotb.org/> (BSD-3 licensed).
- Icarus Verilog, S. Williams, <http://iverilog.icarus.com/>.
- Tiny Tapeout testing guide, <https://tinytapeout.com/guides/testing/>.
- IIC-OSIC-TOOLS (ships cocotb 2.0.1, Icarus 13.0, Verilator 5.042):
  <https://github.com/iic-jku/IIC-OSIC-TOOLS>.
