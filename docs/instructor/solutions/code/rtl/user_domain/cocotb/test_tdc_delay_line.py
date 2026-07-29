# Copyright (c) 2026 OST - Ostschweizer Fachhochschule (Rapperswil).
# Licensed under the Apache License, Version 2.0.
# SPDX-License-Identifier: Apache-2.0
#
# cocotb unit bench for tdc_delay_line (behavioral chain; Icarus handles the
# transport delays natively). Sweeps the event lead time across the clock
# period; the fine code must track floor(lead/tau) within +/-1 bin.

import math

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge, Timer

PERIOD_NS = 50          # course testbench clock: 20 MHz
NUM_TAPS = 30
TAU_NS = 1.6            # default TapDelayNs of the RTL
NONE = 0xFF


async def setup(dut):
    cocotb.start_soon(Clock(dut.clk_i, PERIOD_NS, "ns").start())
    dut.event_i.value = 0
    dut.rst_ni.value = 0
    await Timer(163, "ns")
    dut.rst_ni.value = 1
    for _ in range(3):
        await RisingEdge(dut.clk_i)


async def sweep_point(dut, lead_ns):
    """Raise event_i lead_ns before a sampling edge; return the fine code."""
    await FallingEdge(dut.clk_i)
    await Timer(round((PERIOD_NS / 2 - lead_ns) * 1000), "ps")
    dut.event_i.value = 1
    await RisingEdge(dut.clk_i)          # the sampling edge
    await RisingEdge(dut.clk_i)          # double-register latency
    await Timer(1, "ns")
    fine = int(dut.fine_o.value)
    dut.event_i.value = 0                # drain the chain
    for _ in range(4):
        await RisingEdge(dut.clk_i)
    return fine


@cocotb.test()
async def code_ramp(dut):
    """Fine code follows floor(lead/tau) within +/-1 across the period."""
    await setup(dut)
    checked = 0
    lead = 0.4
    while lead < PERIOD_NS / 2 - 1.0:
        fine = await sweep_point(dut, lead)
        expected = min(math.floor(lead / TAU_NS), NUM_TAPS)
        lo, hi = max(expected - 1, 0), min(expected + 1, NUM_TAPS)
        if expected == 0:
            assert fine == NONE or fine <= hi, \
                f"lead {lead:.2f} ns: fine={fine}, expected <= {hi} or 0xFF"
        else:
            assert lo <= fine <= hi, \
                f"lead {lead:.2f} ns: fine={fine}, expected {lo}..{hi}"
        checked += 1
        lead += 0.7
    dut._log.info(f"{checked} sweep points checked")


@cocotb.test()
async def saturation(dut):
    """Event held through two sampling edges: the settled sample shows all
    taps. (One edge is NOT enough: max lead is half a period = ~15 taps -
    the double-register means fine_o always shows the PREVIOUS edge's
    sample. A nice quiz question.)"""
    await setup(dut)
    dut.event_i.value = 1
    for _ in range(3):
        await RisingEdge(dut.clk_i)
    await Timer(1, "ns")
    fine = int(dut.fine_o.value)
    assert fine == NUM_TAPS, f"expected saturation at {NUM_TAPS}, got {fine}"
    dut.event_i.value = 0
