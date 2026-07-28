// Copyright (c) 2026 OST - Ostschweizer Fachhochschule (Rapperswil).
// Licensed under the Apache License, Version 2.0.
// SPDX-License-Identifier: Apache-2.0
//
// Lab 3/4 reference solution: user_tdc driver implementation.

#include "tdc.h"
#include "util.h"

// CTRL is written read-modify-write so ENABLE/COINC_EN survive each other.
// FIFO_FLUSH is self-clearing and always reads 0, so RMW never re-flushes.

void tdc_enable(void) {
    *reg32(TDC_BASE_ADDR, TDC_CTRL_REG_OFFSET) |= TDC_CTRL_ENABLE;
}

void tdc_disable(void) {
    *reg32(TDC_BASE_ADDR, TDC_CTRL_REG_OFFSET) &= ~TDC_CTRL_ENABLE;
}

void tdc_coinc_enable(int enable) {
    if (enable)
        *reg32(TDC_BASE_ADDR, TDC_CTRL_REG_OFFSET) |= TDC_CTRL_COINC_EN;
    else
        *reg32(TDC_BASE_ADDR, TDC_CTRL_REG_OFFSET) &= ~TDC_CTRL_COINC_EN;
}

void tdc_set_window(uint16_t cycles) {
    *reg32(TDC_BASE_ADDR, TDC_WINDOW_REG_OFFSET) = cycles;
}

void tdc_set_ch_mask(uint8_t mask) {
    *reg32(TDC_BASE_ADDR, TDC_CH_MASK_REG_OFFSET) = mask;
}

uint32_t tdc_status(void) {
    return *reg32(TDC_BASE_ADDR, TDC_STATUS_REG_OFFSET);
}

uint32_t tdc_fifo_level(void) {
    return TDC_STATUS_LEVEL(tdc_status());
}

uint32_t tdc_fifo_pop(void) {
    // Exactly one read: reading FIFO_DATA pops. Never read it twice "to be
    // sure" and never put it directly inside a printf argument list twice.
    return *reg32(TDC_BASE_ADDR, TDC_FIFO_DATA_REG_OFFSET);
}

void tdc_fifo_flush(void) {
    *reg32(TDC_BASE_ADDR, TDC_CTRL_REG_OFFSET) |= TDC_CTRL_FIFO_FLUSH;
}

uint32_t tdc_coinc_count(void) {
    return *reg32(TDC_BASE_ADDR, TDC_COINC_COUNT_REG_OFFSET);
}

void tdc_set_fifo_thresh(uint8_t level) {
    *reg32(TDC_BASE_ADDR, TDC_FIFO_THRESH_REG_OFFSET) = level;
}

void tdc_irq_enable(uint32_t mask) {
    *reg32(TDC_BASE_ADDR, TDC_IRQ_EN_REG_OFFSET) = mask;
}

uint32_t tdc_irq_status(void) {
    return *reg32(TDC_BASE_ADDR, TDC_IRQ_STATUS_REG_OFFSET);
}

void tdc_irq_clear(uint32_t mask) {
    *reg32(TDC_BASE_ADDR, TDC_IRQ_STATUS_REG_OFFSET) = mask;  // W1C
}
