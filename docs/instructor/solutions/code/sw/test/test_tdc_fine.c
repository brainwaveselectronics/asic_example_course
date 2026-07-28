// Copyright (c) 2026 OST - Ostschweizer Fachhochschule (Rapperswil).
// Licensed under the Apache License, Version 2.0.
// SPDX-License-Identifier: Apache-2.0
//
// Lab 7 reference solution: PLUMBING test of the fine-timestamp extension
// (spec v0.2 draft). Honest scope note: in full-SoC simulation the GPIO
// event has an essentially fixed phase vs. the clock, so this verifies the
// register interface, FIFO format switch, and raw readout - the *physics*
// (code ramp) is the unit bench tb_tdc_delay_line.sv; the silicon truth is
// calibration (Lab 7 Task 7).
//
// Return 0 = success; nonzero = failed check number.

#include "util.h"
#include "gpio.h"
#include "tdc.h"
#include "print.h"
#include "uart.h"
#include "config.h"

static void settle(void) {
    for (volatile int i = 0; i < 16; i++) { }
}

static void pulse_pin(uint8_t pin) {
    gpio_pin_set(pin);
    settle();
    gpio_pin_clear(pin);
    settle();
}

int main() {
    uint32_t w, v;

    uart_init();

    gpio_set_direction(0x00FF, 0x000F);
    gpio_enable(0x00FF);
    gpio_write(0x0);
    settle();

    // ---- Phase 1: v0.1 format with FINE_EN=0 (default) -------------------
    CHECK_ASSERT(10, *reg32(TDC_BASE_ADDR, TDC_FINE_CTRL_REG_OFFSET) == 0);
    tdc_set_ch_mask(0xF);
    tdc_enable();
    pulse_pin(0);
    CHECK_ASSERT(11, tdc_fifo_level() == 1);
    w = tdc_fifo_pop();
    CHECK_ASSERT(12, TDC_FIFO_CHANNEL(w) == 0);
    CHECK_ASSERT(13, TDC_FIFO_TS(w) > 0);            // coarse counter running
    printf("P1 ok\n");

    // ---- Phase 2: fine mode format on channel 0 --------------------------
    *reg32(TDC_BASE_ADDR, TDC_FINE_CTRL_REG_OFFSET) = TDC_FINE_CTRL_EN;
    CHECK_ASSERT(20, *reg32(TDC_BASE_ADDR, TDC_FINE_CTRL_REG_OFFSET) == 1);
    pulse_pin(0);
    CHECK_ASSERT(21, tdc_fifo_level() == 1);
    w = tdc_fifo_pop();
    CHECK_ASSERT(22, TDC_FIFO_CHANNEL(w) == 0);
    v = TDC_FIFO_FINE(w);
    // behavioral chain, 30 taps: the latched code is 1..30 (never 0xFF for
    // a channel with a chain, never 0 because the strobe requires non-zero)
    CHECK_ASSERT(23, v >= 1 && v <= 30);
    CHECK_ASSERT(24, TDC_FIFO_COARSE20(w) > 0);
    printf("fine=%x\n", v);

    // ---- Phase 3: channel without a chain carries the no-fine marker -----
    pulse_pin(2);
    w = tdc_fifo_pop();
    CHECK_ASSERT(30, TDC_FIFO_CHANNEL(w) == 2);
    CHECK_ASSERT(31, TDC_FIFO_FINE(w) == TDC_FINE_NONE);
    printf("P3 ok\n");

    // ---- Phase 4: raw tap-sample readout ---------------------------------
    // Hold the event high; the sampled thermometer word must be non-zero
    // while high (all taps eventually 1), and drain back to zero after.
    *reg32(TDC_BASE_ADDR, TDC_FINE_RAW_IDX_REG_OFFSET) = 0;
    gpio_pin_set(0);
    settle();
    v = *reg32(TDC_BASE_ADDR, TDC_FINE_RAW_DATA_REG_OFFSET);
    CHECK_ASSERT(40, v != 0);
    CHECK_ASSERT(41, v == 0x3FFFFFFF);               // 30 taps, all passed
    *reg32(TDC_BASE_ADDR, TDC_FINE_RAW_IDX_REG_OFFSET) = 1;
    CHECK_ASSERT(42, *reg32(TDC_BASE_ADDR, TDC_FINE_RAW_DATA_REG_OFFSET) == 0);
    gpio_pin_clear(0);
    settle();
    *reg32(TDC_BASE_ADDR, TDC_FINE_RAW_IDX_REG_OFFSET) = 0;
    CHECK_ASSERT(43, *reg32(TDC_BASE_ADDR, TDC_FINE_RAW_DATA_REG_OFFSET) == 0);
    printf("P4 ok\n");

    // ---- Phase 5: back to v0.1 format ------------------------------------
    *reg32(TDC_BASE_ADDR, TDC_FINE_CTRL_REG_OFFSET) = 0;
    tdc_fifo_flush();
    pulse_pin(0);
    w = tdc_fifo_pop();
    CHECK_ASSERT(50, TDC_FIFO_TS(w) > 0);            // v0.1 format again

    tdc_disable();
    printf("P5 ok\n");
    uart_write_flush();

    return 0;
}
