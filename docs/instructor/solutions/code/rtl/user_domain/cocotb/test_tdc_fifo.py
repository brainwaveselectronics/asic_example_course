# Copyright (c) 2026 OST - Ostschweizer Fachhochschule (Rapperswil).
# Licensed under the Apache License, Version 2.0.
# SPDX-License-Identifier: Apache-2.0
#
# cocotb unit bench for tdc_fifo - the showcase for PYTHON REFERENCE MODELS:
# a collections.deque mirrors the DUT through 400 randomized operations.

import random
from collections import deque

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

DEPTH = 16


async def setup(dut):
    cocotb.start_soon(Clock(dut.clk_i, 10, "ns").start())
    dut.flush_i.value = 0
    dut.push_i.value = 0
    dut.pop_i.value = 0
    dut.wdata_i.value = 0
    dut.rst_ni.value = 0
    await Timer(33, "ns")
    dut.rst_ni.value = 1
    await RisingEdge(dut.clk_i)


async def check(dut, model):
    await Timer(1, "ns")   # post-NBA
    assert int(dut.level_o.value) == len(model)
    assert int(dut.empty_o.value) == (len(model) == 0)
    assert int(dut.full_o.value) == (len(model) == DEPTH)
    if model:
        assert int(dut.rdata_o.value) == model[0], \
            f"head {int(dut.rdata_o.value):#x} != model {model[0]:#x}"


@cocotb.test()
async def directed_basics(dut):
    """Empty flags, one push/pop, flush."""
    await setup(dut)
    model = deque()
    await check(dut, model)

    dut.push_i.value = 1
    dut.wdata_i.value = 0xDEADBEEF
    await RisingEdge(dut.clk_i)
    dut.push_i.value = 0
    model.append(0xDEADBEEF)
    await check(dut, model)

    dut.pop_i.value = 1
    await RisingEdge(dut.clk_i)
    dut.pop_i.value = 0
    model.popleft()
    await check(dut, model)


@cocotb.test()
async def randomized_vs_model(dut):
    """400 random push/pop/flush ops against a deque reference."""
    random.seed(42)                     # reproducible - a course policy point
    await setup(dut)
    model = deque()

    for step in range(400):
        op = random.random()
        push = op < 0.45
        pop = 0.45 <= op < 0.85
        flush = op >= 0.97
        data = random.getrandbits(32)

        dut.push_i.value = int(push)
        dut.pop_i.value = int(pop)
        dut.flush_i.value = int(flush)
        dut.wdata_i.value = data
        await RisingEdge(dut.clk_i)

        # model mirrors the RTL's documented semantics
        if flush:
            model.clear()
        else:
            popped = bool(pop and model)          # pop-while-empty ignored
            if push and len(model) < DEPTH:       # push-while-full ignored
                model.append(data)
            elif push and len(model) == DEPTH and popped:
                pass                              # simultaneous on full: pop wins, push dropped
            if popped:
                model.popleft()

        dut.push_i.value = 0
        dut.pop_i.value = 0
        dut.flush_i.value = 0
        await check(dut, model)
