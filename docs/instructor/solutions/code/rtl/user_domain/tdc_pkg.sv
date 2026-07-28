// Copyright (c) 2026 OST - Ostschweizer Fachhochschule (Rapperswil).
// Licensed under the Apache License, Version 2.0.
// SPDX-License-Identifier: Apache-2.0
//
// Lab 3 reference solution.
//
// Register offsets and field constants for user_tdc, per the canonical spec
// docs/design/tdc-spec.md (v0.1). Word offsets from croc_pkg::UserBaseAddr.

package tdc_pkg;

  // Register offsets (byte addresses)
  localparam logic [7:0] TdcCtrlOffset       = 8'h00;
  localparam logic [7:0] TdcStatusOffset     = 8'h04;
  localparam logic [7:0] TdcWindowOffset     = 8'h08;
  localparam logic [7:0] TdcChMaskOffset     = 8'h0C;
  localparam logic [7:0] TdcFifoDataOffset   = 8'h10;
  localparam logic [7:0] TdcIrqEnOffset      = 8'h14;
  localparam logic [7:0] TdcIrqStatusOffset  = 8'h18;
  localparam logic [7:0] TdcFifoThreshOffset = 8'h1C;
  localparam logic [7:0] TdcCoincCountOffset = 8'h20;

  // v0.2 draft extension (Lab 7): fine timestamp via tapped delay line
  localparam logic [7:0] TdcFineCtrlOffset    = 8'h24;
  localparam logic [7:0] TdcFineRawIdxOffset  = 8'h28;
  localparam logic [7:0] TdcFineRawDataOffset = 8'h2C;

  localparam int unsigned FineNumTaps = 30;   // dlygate4sd3 starter chain
  localparam logic [7:0]  FineNone    = 8'hFF;

  // CTRL bits
  localparam int unsigned CtrlEnableBit    = 0;
  localparam int unsigned CtrlFifoFlushBit = 1;
  localparam int unsigned CtrlCoincEnBit   = 2;

  // IRQ bits (IRQ_EN and IRQ_STATUS share this layout)
  localparam int unsigned IrqCoincBit      = 0;
  localparam int unsigned IrqFifoThreshBit = 1;

  // Architecture constants
  localparam int unsigned NumChannels    = 4;
  localparam int unsigned CounterWidth   = 28;
  localparam int unsigned FifoDepth      = 16;

  // FIFO word when empty
  localparam logic [31:0] FifoEmptyWord = 32'hFFFF_FFFF;

endpackage
