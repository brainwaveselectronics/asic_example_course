// Copyright (c) 2026 OST - Ostschweizer Fachhochschule (Rapperswil).
// Licensed under the Apache License, Version 2.0.
// SPDX-License-Identifier: Apache-2.0
//
// Lab 3 reference solution: full-SoC test of user_tdc (register file, event
// path, FIFO semantics). Events are generated via the testbench GPIO
// loopback: outputs 0-3 feed TDC channels 0-3.
//
// Return value = 0 on success; any other value is the number of the failed
// check (read out over JTAG by the testbench -> "SUCCESS"/"FAILED" in croc.log).

#include "util.h"
#include "gpio.h"
#include "tdc.h"
#include "print.h"
#include "uart.h"
#include "config.h"

// A few dead cycles so a GPIO edge can travel pad -> loopback -> synchronizers
// -> pending -> FIFO before we look at STATUS (about 8 cycles in hardware).
static void settle(void) {
    for (volatile int i = 0; i < 16; i++) { }
}

static void pulse_ch0(void) {
    gpio_pin_set(0);
    settle();
    gpio_pin_clear(0);
    settle();
}

int main() {
    uint32_t v, w;

    uart_init();

    // ---- Phase 1: register readback -------------------------------------
    tdc_set_window(0xABCD);
    CHECK_ASSERT(10, *reg32(TDC_BASE_ADDR, TDC_WINDOW_REG_OFFSET) == 0xABCD);
    tdc_set_window(0);  // restore

    tdc_set_ch_mask(0x5);
    CHECK_ASSERT(11, *reg32(TDC_BASE_ADDR, TDC_CH_MASK_REG_OFFSET) == 0x5);
    *reg32(TDC_BASE_ADDR, TDC_CH_MASK_REG_OFFSET) = 0xFF;  // only [3:0] exist
    CHECK_ASSERT(12, *reg32(TDC_BASE_ADDR, TDC_CH_MASK_REG_OFFSET) == 0x0F);

    // read-only registers ignore writes
    v = tdc_status();
    *reg32(TDC_BASE_ADDR, TDC_STATUS_REG_OFFSET) = 0xFFFFFFFF;
    CHECK_ASSERT(13, tdc_status() == v);
    *reg32(TDC_BASE_ADDR, TDC_COINC_COUNT_REG_OFFSET) = 0xFFFFFFFF;
    CHECK_ASSERT(14, tdc_coinc_count() == 0);

    // unmapped offset inside the 4 KB window: reads 0, write ignored
    *reg32(TDC_BASE_ADDR, 0x30) = 0xDEADBEEF;
    CHECK_ASSERT(15, *reg32(TDC_BASE_ADDR, 0x30) == 0);

    printf("P1 ok\n");

    // ---- Phase 2: empty FIFO --------------------------------------------
    v = tdc_status();
    CHECK_ASSERT(20, (v & TDC_STATUS_FIFO_EMPTY) != 0);
    CHECK_ASSERT(21, TDC_STATUS_LEVEL(v) == 0);
    CHECK_ASSERT(22, tdc_fifo_pop() == TDC_FIFO_EMPTY_WORD);

    printf("P2 ok\n");

    // ---- Phase 3: single event capture ----------------------------------
    // GPIO pins 0-3 as outputs, low; enable 0-7 (inputs 4-7 are the loopback).
    gpio_set_direction(0x00FF, 0x000F);
    gpio_enable(0x00FF);
    gpio_write(0x0);
    settle();

    tdc_set_ch_mask(0x1);   // channel 0 only
    tdc_enable();
    pulse_ch0();

    v = tdc_status();
    CHECK_ASSERT(30, TDC_STATUS_LEVEL(v) == 1);
    w = tdc_fifo_pop();
    CHECK_ASSERT(31, TDC_FIFO_CHANNEL(w) == 0);
    CHECK_ASSERT(32, TDC_FIFO_TS(w) > 0);           // counter was running
    CHECK_ASSERT(33, (tdc_status() & TDC_STATUS_FIFO_EMPTY) != 0);

    printf("P3 ok\n");

    // ---- Phase 4: multiple events, monotonic timestamps ------------------
    {
        uint32_t last_ts = 0;
        pulse_ch0();
        pulse_ch0();
        pulse_ch0();
        CHECK_ASSERT(40, tdc_fifo_level() == 3);
        for (int i = 0; i < 3; i++) {
            w = tdc_fifo_pop();
            CHECK_ASSERT(41, TDC_FIFO_CHANNEL(w) == 0);
            CHECK_ASSERT(42, TDC_FIFO_TS(w) > last_ts);
            last_ts = TDC_FIFO_TS(w);
        }
        CHECK_ASSERT(43, tdc_fifo_level() == 0);
    }

    printf("P4 ok\n");

    // ---- Phase 5: overflow + flush --------------------------------------
    for (int i = 0; i < 20; i++) pulse_ch0();       // 20 events into depth 16

    v = tdc_status();
    CHECK_ASSERT(50, TDC_STATUS_LEVEL(v) == 16);
    CHECK_ASSERT(51, (v & TDC_STATUS_FIFO_FULL) != 0);
    CHECK_ASSERT(52, (v & TDC_STATUS_OVERFLOW) != 0);   // sticky

    w = tdc_fifo_pop();                              // drain one -> not full,
    v = tdc_status();                                // but OVERFLOW stays
    CHECK_ASSERT(53, (v & TDC_STATUS_FIFO_FULL) == 0);
    CHECK_ASSERT(54, (v & TDC_STATUS_OVERFLOW) != 0);

    tdc_fifo_flush();
    v = tdc_status();
    CHECK_ASSERT(55, (v & TDC_STATUS_FIFO_EMPTY) != 0);
    CHECK_ASSERT(56, TDC_STATUS_LEVEL(v) == 0);
    CHECK_ASSERT(57, (v & TDC_STATUS_OVERFLOW) == 0);   // cleared by flush

    tdc_disable();
    printf("P5 ok\n");
    uart_write_flush();

    return 0;
}
