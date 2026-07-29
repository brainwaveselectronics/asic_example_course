# Copyright (c) 2026 OST - Ostschweizer Fachhochschule (Rapperswil).
# Licensed under the Apache License, Version 2.0.
# SPDX-License-Identifier: Apache-2.0
#
# cocotb unit bench for tdc_counter (compiled with Width=8 so wrap-around is
# reachable - the same trick as the SV bench's second instance).

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

WIDTH = 8
MASK = (1 << WIDTH) - 1


async def setup(dut):
    cocotb.start_soon(Clock(dut.clk_i, 10, "ns").start())
    dut.en_i.value = 0
    dut.rst_ni.value = 0
    await Timer(33, "ns")          # async reset release, mid-cycle on purpose
    dut.rst_ni.value = 1
    await RisingEdge(dut.clk_i)


async def sample(dut):
    """Read count_o a moment AFTER the clock edge (post-NBA), consistently.

    Same lesson as the SV bench: reading a flip-flop in the same instant it
    is clocked races with the update.
    """
    await RisingEdge(dut.clk_i)
    await Timer(1, "ns")
    return int(dut.count_o.value)


@cocotb.test()
async def reset_and_hold(dut):
    """Counter is 0 after reset and stays 0 while disabled."""
    await setup(dut)
    for _ in range(5):
        assert await sample(dut) == 0


@cocotb.test()
async def count_hold_resume(dut):
    """Increments once per cycle, holds when disabled, resumes cleanly."""
    await setup(dut)
    dut.en_i.value = 1
    v = None
    for _ in range(10):
        v = await sample(dut)
    assert v == 10, f"expected 10 after 10 enabled cycles, got {v}"

    dut.en_i.value = 0
    held = await sample(dut)
    for _ in range(7):
        assert await sample(dut) == held

    dut.en_i.value = 1
    assert await sample(dut) == held + 1, "counter skipped on resume"


@cocotb.test()
async def wrap_around(dut):
    """All-ones wraps to 0 (Width=8 via parameter override)."""
    await setup(dut)
    dut.en_i.value = 1
    seen_max = False
    for _ in range(2 * (MASK + 1)):
        v = await sample(dut)
        if v == MASK:
            seen_max = True
        elif seen_max:
            assert v == 0, f"wrap {MASK:#x} -> {v}, expected 0"
            return
    raise AssertionError("counter never reached all-ones")
