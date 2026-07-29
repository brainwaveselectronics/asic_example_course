# Copyright (c) 2026 OST - Ostschweizer Fachhochschule (Rapperswil).
# Licensed under the Apache License, Version 2.0.
# SPDX-License-Identifier: Apache-2.0
#
# cocotb unit bench for tdc_sync_edge: pulse counting, single-cycle pulses,
# 2-3 cycle latency, misaligned stimulus, sub-period pulse behavior.

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

PERIOD_NS = 10


class EdgeMonitor:
    """Counts edge_o pulses; asserts edge_o is never high two cycles in a row."""

    def __init__(self, dut):
        self.dut = dut
        self.pulses = 0
        self._prev = 0
        cocotb.start_soon(self._run())

    async def _run(self):
        while True:
            await RisingEdge(self.dut.clk_i)
            await Timer(1, "ns")
            v = int(self.dut.edge_o.value)
            if v:
                assert not self._prev, "edge_o high two consecutive cycles (level, not pulse)"
                self.pulses += 1
            self._prev = v


async def setup(dut):
    cocotb.start_soon(Clock(dut.clk_i, PERIOD_NS, "ns").start())
    dut.async_i.value = 0
    dut.rst_ni.value = 0
    await Timer(33, "ns")
    dut.rst_ni.value = 1
    mon = EdgeMonitor(dut)
    for _ in range(5):
        await RisingEdge(dut.clk_i)
    return mon


@cocotb.test()
async def no_false_edge_after_reset(dut):
    """Reset decision check: input low through reset -> no pulse."""
    mon = await setup(dut)
    for _ in range(5):
        await RisingEdge(dut.clk_i)
    assert mon.pulses == 0


@cocotb.test()
async def single_edge_latency(dut):
    """One clean rising edge -> exactly one pulse, 2-3 cycles later."""
    mon = await setup(dut)
    await Timer(3, "ns")                     # deliberately mid-cycle
    dut.async_i.value = 1
    lat = 0
    while True:
        await RisingEdge(dut.clk_i)
        await Timer(1, "ns")
        lat += 1
        assert lat <= 5, "edge pulse did not arrive within 5 cycles"
        if int(dut.edge_o.value):
            break
    assert 2 <= lat <= 3, f"detection latency {lat}, expected 2-3"
    for _ in range(20):                      # long high level: still one pulse
        await RisingEdge(dut.clk_i)
    assert mon.pulses == 1
    assert int(dut.sync_o.value) == 1

    dut.async_i.value = 0                    # falling edge: no pulse
    for _ in range(5):
        await RisingEdge(dut.clk_i)
    assert mon.pulses == 1


@cocotb.test()
async def misaligned_edges(dut):
    """Edges deliberately not aligned to the clock: one pulse each."""
    mon = await setup(dut)
    for lo, hi in [(2.31, 3.79), (1.13, 2.57), (4.99, 1.51)]:
        await Timer(round(lo * PERIOD_NS * 10) / 10, "ns")
        dut.async_i.value = 1
        await Timer(round(hi * PERIOD_NS * 10) / 10, "ns")
        dut.async_i.value = 0
    for _ in range(5):
        await RisingEdge(dut.clk_i)
    assert mon.pulses == 3, f"expected 3 pulses, got {mon.pulses}"


@cocotb.test()
async def sub_period_pulse(dut):
    """A pulse shorter than one period yields 0 or 1 pulses - never more."""
    mon = await setup(dut)
    before = mon.pulses
    await Timer(4, "ns")
    dut.async_i.value = 1
    await Timer(3, "ns")                     # 3 ns vs 10 ns period
    dut.async_i.value = 0
    for _ in range(5):
        await RisingEdge(dut.clk_i)
    got = mon.pulses - before
    assert got <= 1, f"short pulse produced {got} pulses"
    dut._log.info(f"short-pulse observation: {got} pulse(s) (0 or 1 both in-contract)")
