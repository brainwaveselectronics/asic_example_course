// Copyright (c) 2026 OST - Ostschweizer Fachhochschule (Rapperswil).
// Licensed under the Apache License, Version 2.0.
// SPDX-License-Identifier: Apache-2.0
//
// Lab 4 reference solution: coincidence detection and the full interrupt
// path (peripheral -> RISC-V fast IRQ 20 -> bootrom trap handler -> our
// overridden croc_interrupt_handler).
//
// Return 0 = success; nonzero = number of the failed check (JTAG EOC).

#include "util.h"
#include "gpio.h"
#include "tdc.h"
#include "print.h"
#include "uart.h"
#include "config.h"

static void settle(void) {
    for (volatile int i = 0; i < 16; i++) { }
}

// Both channels in ONE 32-bit GPIO write -> same-cycle edges -> distance 0.
static void pulse_both(void) {
    gpio_write(0x3);
    settle();
    gpio_write(0x0);
    settle();
}

static void pulse_pin(uint8_t pin) {
    gpio_pin_set(pin);
    settle();
    gpio_pin_clear(pin);
    settle();
}

// --- interrupt handler (overrides the weak symbol in crt0.S) --------------
static volatile int      tdc_irq_count = 0;
static volatile uint32_t tdc_irq_cause = 0;

void croc_interrupt_handler(uint32_t cause) {
    tdc_irq_cause = cause;
    if (cause == IRQ_TDC) {
        // Clear the PERIPHERAL first - the line is level-sensitive; returning
        // without W1C means immediate re-entry (interrupt storm).
        tdc_irq_clear(TDC_IRQ_COINC | TDC_IRQ_FIFO_THRESH);
        tdc_irq_count++;
    }
}

static int wait_irq(int expected_count) {
    for (volatile int i = 0; i < 20000 && tdc_irq_count < expected_count; i++) { }
    return tdc_irq_count == expected_count;
}

int main() {
    uint32_t v, w0, w1, d;

    uart_init();

    // GPIO pins 0-3 outputs (loop back to TDC channels 0-3), all low
    gpio_set_direction(0x00FF, 0x000F);
    gpio_enable(0x00FF);
    gpio_write(0x0);
    settle();

    // ---- Phase 1: polling coincidence (IRQ disabled) ---------------------
    tdc_set_window(100);
    tdc_set_ch_mask(0x3);
    tdc_coinc_enable(1);
    tdc_enable();

    pulse_both();
    CHECK_ASSERT(10, tdc_fifo_level() == 2);          // both events recorded
    w0 = tdc_fifo_pop();
    w1 = tdc_fifo_pop();
    CHECK_ASSERT(11, TDC_FIFO_CHANNEL(w0) == 0 && TDC_FIFO_CHANNEL(w1) == 1);
    CHECK_ASSERT(12, TDC_FIFO_TS(w0) == TDC_FIFO_TS(w1));   // same cycle
    CHECK_ASSERT(13, tdc_coinc_count() == 1);
    CHECK_ASSERT(14, (tdc_irq_status() & TDC_IRQ_COINC) != 0);  // set w/o IRQ_EN
    tdc_irq_clear(TDC_IRQ_COINC);
    CHECK_ASSERT(15, (tdc_irq_status() & TDC_IRQ_COINC) == 0);  // W1C works

    printf("P1 ok\n");

    // ---- Phase 2: self-calibrated window -------------------------------
    // Restart for a clean pairing run (ENABLE 0->1 clears COINC_COUNT and
    // pairing state), measure the true distance d of two back-to-back
    // single-pin pulses, then check both sides of the window.
    tdc_disable(); tdc_enable();
    pulse_pin(0);
    pulse_pin(1);
    CHECK_ASSERT(20, tdc_fifo_level() == 2);
    w0 = tdc_fifo_pop();
    w1 = tdc_fifo_pop();
    d  = TDC_FIFO_TS(w1) - TDC_FIFO_TS(w0);          // ch1 came later
    CHECK_ASSERT(21, d > 0 && d < 4096);             // sane distance
    printf("d=%x\n", d);                             // croc printf: %x only!

    // window < d -> no coincidence
    tdc_disable();
    tdc_set_window((uint16_t)(d - 1));
    tdc_enable();
    pulse_pin(0);
    pulse_pin(1);
    CHECK_ASSERT(22, tdc_coinc_count() == 0);
    tdc_fifo_flush();

    // window >= d -> coincidence (timing of the two pulse pairs is identical
    // instruction-wise, so d is reproducible)
    tdc_disable();
    tdc_set_window((uint16_t)d);
    tdc_enable();
    pulse_pin(0);
    pulse_pin(1);
    CHECK_ASSERT(23, tdc_coinc_count() == 1);
    tdc_fifo_flush();

    printf("P2 ok\n");

    // ---- Phase 3: the real interrupt ------------------------------------
    tdc_disable();
    tdc_set_window(100);
    tdc_enable();
    // Driver discipline: IRQ_STATUS records events even while IRQ_EN is 0
    // (phase 2's coincidences left COINC set). Clear pending status BEFORE
    // enabling, or the stale bit traps the instant enables align.
    tdc_irq_clear(TDC_IRQ_COINC | TDC_IRQ_FIFO_THRESH);
    tdc_irq_enable(TDC_IRQ_COINC);
    set_interrupt_enable(1, IRQ_TDC);   // mie bit 20
    set_global_irq_enable(1);           // mstatus.MIE

    pulse_both();
    CHECK_ASSERT(30, wait_irq(1));
    CHECK_ASSERT(31, tdc_irq_cause == IRQ_TDC);
    CHECK_ASSERT(32, (tdc_irq_status() & TDC_IRQ_COINC) == 0);  // handler cleared
    settle();
    CHECK_ASSERT(33, tdc_irq_count == 1);            // no storm, no double fire
    CHECK_ASSERT(34, tdc_coinc_count() == 1);

    printf("P3 ok\n");

    // ---- Phase 4: FIFO threshold interrupt ------------------------------
    tdc_disable();
    tdc_coinc_enable(0);
    tdc_set_ch_mask(0x1);
    tdc_fifo_flush();
    tdc_set_fifo_thresh(4);
    tdc_irq_enable(TDC_IRQ_FIFO_THRESH);
    tdc_enable();

    pulse_pin(0);
    pulse_pin(0);
    pulse_pin(0);
    CHECK_ASSERT(40, tdc_irq_count == 1);            // not yet (level 3 < 4)
    pulse_pin(0);                                    // 4th event: crossing
    CHECK_ASSERT(41, wait_irq(2));
    CHECK_ASSERT(42, tdc_fifo_level() == 4);

    // crossing semantics: W1C already done in handler; level still >= thresh
    // but the bit must STAY cleared until the level crosses again
    settle();
    CHECK_ASSERT(43, (tdc_irq_status() & TDC_IRQ_FIFO_THRESH) == 0);
    CHECK_ASSERT(44, tdc_irq_count == 2);            // exactly one more

    // cleanup
    set_global_irq_enable(0);
    set_interrupt_enable(0, IRQ_TDC);
    tdc_disable();

    printf("P4 ok\n");
    uart_write_flush();

    return 0;
}
