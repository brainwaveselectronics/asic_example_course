// Copyright (c) 2026 OST - Ostschweizer Fachhochschule (Rapperswil).
// Licensed under the Apache License, Version 2.0.
// SPDX-License-Identifier: Apache-2.0
//
// Lab 3 reference solution.
//
// Simple synchronous FIFO (ring buffer). Push while full and pop while empty
// are ignored here; the overflow POLICY (drop newest + sticky STATUS.OVERFLOW)
// lives in user_tdc, which owns the spec-level behavior.

module tdc_fifo #(
  parameter int unsigned Depth = 16,
  parameter int unsigned Width = 32,
  // derived, do not override
  parameter int unsigned PtrW  = $clog2(Depth),
  parameter int unsigned LvlW  = $clog2(Depth) + 1
) (
  input  logic             clk_i,
  input  logic             rst_ni,
  input  logic             flush_i,
  input  logic             push_i,
  input  logic [Width-1:0] wdata_i,
  input  logic             pop_i,
  output logic [Width-1:0] rdata_o,
  output logic             empty_o,
  output logic             full_o,
  output logic [LvlW-1:0]  level_o
);

  logic [Width-1:0] mem_q [Depth];
  logic [PtrW-1:0]  wptr_q, rptr_q;
  logic [LvlW-1:0]  level_q;

  logic do_push, do_pop;
  assign do_push = push_i && !full_o;
  assign do_pop  = pop_i  && !empty_o;

  assign empty_o = (level_q == '0);
  assign full_o  = (level_q == LvlW'(Depth));
  assign level_o = level_q;
  assign rdata_o = mem_q[rptr_q];

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      wptr_q  <= '0;
      rptr_q  <= '0;
      level_q <= '0;
    end else if (flush_i) begin
      wptr_q  <= '0;
      rptr_q  <= '0;
      level_q <= '0;
    end else begin
      if (do_push) begin
        mem_q[wptr_q] <= wdata_i;
        wptr_q        <= (wptr_q == PtrW'(Depth-1)) ? '0 : wptr_q + PtrW'(1);
      end
      if (do_pop) begin
        rptr_q <= (rptr_q == PtrW'(Depth-1)) ? '0 : rptr_q + PtrW'(1);
      end
      if (do_push && !do_pop)      level_q <= level_q + LvlW'(1);
      else if (!do_push && do_pop) level_q <= level_q - LvlW'(1);
    end
  end

endmodule
