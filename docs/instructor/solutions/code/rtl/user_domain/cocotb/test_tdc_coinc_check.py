# Copyright (c) 2026 OST - Ostschweizer Fachhochschule (Rapperswil).
# Licensed under the Apache License, Version 2.0.
# SPDX-License-Identifier: Apache-2.0
#
# cocotb unit bench for tdc_coinc_check (combinational, Width=28).
# The reference model is three lines of Python - the argument for this
# testbench style in one screenful.

import random

import cocotb
from cocotb.triggers import Timer

W = 28
MOD = 1 << W


def model(a, b, win):
    d = min((a - b) % MOD, (b - a) % MOD)
    return int(d <= win)


async def drive(dut, a, b, win):
    dut.ts_a_i.value = a
    dut.ts_b_i.value = b
    dut.window_i.value = win
    await Timer(1, "ns")
    got = int(dut.hit_o.value)
    exp = model(a, b, win)
    assert got == exp, f"a={a:#x} b={b:#x} win={win}: hit={got}, expected {exp}"


@cocotb.test()
async def directed(dut):
    """The Lab 4 scenarios, including both wrap cases and the boundary."""
    await drive(dut, 10, 12, 2)          # in window
    await drive(dut, 12, 10, 2)          # reversed
    await drive(dut, 10, 13, 2)          # out of window
    await drive(dut, 5, 5, 0)            # distance 0, window 0
    await drive(dut, MOD - 2, 3, 5)      # wrap: true distance 5
    await drive(dut, MOD - 2, 3, 4)      # wrap: 5 > 4
    await drive(dut, 10, 14, 4)          # boundary: dist == window counts


@cocotb.test()
async def randomized(dut):
    """500 random vectors against the model, biased toward the wrap."""
    random.seed(7)
    for _ in range(500):
        if random.random() < 0.3:        # bias: timestamps near the wrap
            a = random.choice([0, 1, 2, MOD - 1, MOD - 2, MOD - 3])
            b = random.getrandbits(3)
        else:
            a = random.getrandbits(W)
            b = random.getrandbits(W)
        win = random.getrandbits(16) if random.random() < 0.5 else random.getrandbits(4)
        await drive(dut, a, b, win)
