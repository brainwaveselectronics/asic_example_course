// Copyright (c) 2026 OST - Ostschweizer Fachhochschule (Rapperswil).
// Licensed under the Apache License, Version 2.0.
// SPDX-License-Identifier: Apache-2.0
//
// Lab 3/4 reference solution: driver for the user_tdc peripheral.
// Register map per docs/design/tdc-spec.md (v0.1).

#pragma once

#include <stdint.h>

#define TDC_BASE_ADDR 0x20000000  // croc_pkg::UserBaseAddr

// Register offsets
#define TDC_CTRL_REG_OFFSET        0x00
#define TDC_STATUS_REG_OFFSET      0x04
#define TDC_WINDOW_REG_OFFSET      0x08
#define TDC_CH_MASK_REG_OFFSET     0x0C
#define TDC_FIFO_DATA_REG_OFFSET   0x10
#define TDC_IRQ_EN_REG_OFFSET      0x14
#define TDC_IRQ_STATUS_REG_OFFSET  0x18
#define TDC_FIFO_THRESH_REG_OFFSET 0x1C
#define TDC_COINC_COUNT_REG_OFFSET 0x20

// CTRL bits
#define TDC_CTRL_ENABLE     (1u << 0)
#define TDC_CTRL_FIFO_FLUSH (1u << 1)
#define TDC_CTRL_COINC_EN   (1u << 2)

// STATUS bits
#define TDC_STATUS_FIFO_EMPTY (1u << 0)
#define TDC_STATUS_FIFO_FULL  (1u << 1)
#define TDC_STATUS_OVERFLOW   (1u << 2)
#define TDC_STATUS_LEVEL(s)   (((s) >> 8) & 0x1Fu)

// IRQ bits (IRQ_EN and IRQ_STATUS)
#define TDC_IRQ_COINC       (1u << 0)
#define TDC_IRQ_FIFO_THRESH (1u << 1)

// FIFO word: [31:28] channel id, [27:0] timestamp
#define TDC_FIFO_EMPTY_WORD  0xFFFFFFFFu
#define TDC_FIFO_CHANNEL(w)  (((w) >> 28) & 0xFu)
#define TDC_FIFO_TS(w)       ((w) & 0x0FFFFFFFu)

// v0.2 draft extension (Lab 7): fine timestamp
#define TDC_FINE_CTRL_REG_OFFSET     0x24
#define TDC_FINE_RAW_IDX_REG_OFFSET  0x28
#define TDC_FINE_RAW_DATA_REG_OFFSET 0x2C
#define TDC_FINE_CTRL_EN     (1u << 0)
#define TDC_FINE_CTRL_RAW_CH (1u << 1)
#define TDC_FINE_NONE        0xFFu
// FIFO word in fine mode: [31:28] ch, [27:20] fine bin, [19:0] coarse
#define TDC_FIFO_FINE(w)     (((w) >> 20) & 0xFFu)
#define TDC_FIFO_COARSE20(w) ((w) & 0x000FFFFFu)

// The TDC drives user-domain interrupt 0 = RISC-V fast interrupt 20
// (croc: user IRQs enter at interrupts[4], CVE2 irq_fast maps to IRQ 16+n).
#define IRQ_TDC 20

// Control
void     tdc_enable(void);
void     tdc_disable(void);
void     tdc_coinc_enable(int enable);   // preserves ENABLE
void     tdc_set_window(uint16_t cycles);
void     tdc_set_ch_mask(uint8_t mask);

// Status / FIFO
uint32_t tdc_status(void);
uint32_t tdc_fifo_level(void);
uint32_t tdc_fifo_pop(void);             // pops one entry (side effect!)
void     tdc_fifo_flush(void);           // also clears STATUS.OVERFLOW

// Coincidence / interrupts (Lab 4)
uint32_t tdc_coinc_count(void);
void     tdc_set_fifo_thresh(uint8_t level);
void     tdc_irq_enable(uint32_t mask);  // TDC_IRQ_* bits
uint32_t tdc_irq_status(void);
void     tdc_irq_clear(uint32_t mask);   // W1C
