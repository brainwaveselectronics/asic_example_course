// Copyright (c) 2026 OST - Ostschweizer Fachhochschule (Rapperswil).
// Licensed under the Apache License, Version 2.0.
// SPDX-License-Identifier: Apache-2.0
//
// Lab 2 reference solution.
//
// tdc_sync_edge: 2-FF synchronizer + rising-edge detector for one
// asynchronous detector channel.
//
// DOCUMENTED DESIGN DECISION (Lab 2, "no false edge after reset"):
// All three stages reset to 1, not 0. Consequences, by case:
//  - async_i high at reset release: stages stay 1 -> no edge. Correct: a
//    level that predates the reset is not an edge.
//  - async_i low at reset release: stages drain 1->0 (a falling pattern,
//    never sync high with prev low) -> no edge. A genuine rising edge later
//    is detected normally.
// Cost: sync_o reads 1 for up to 2 cycles after reset even if the input is
// low, and a real edge inside those ~2 cycles is missed. Both are harmless
// for the TDC (STATUS/timestamps only react to edge_o) and are documented
// course behavior.
//
// No combinational path exists from async_i to any output: async_i is only
// ever sampled by the first flip-flop.

module tdc_sync_edge (
  input  logic clk_i,
  input  logic rst_ni,
  input  logic async_i,
  output logic sync_o,
  output logic edge_o
);

  // meta_q: first synchronizer stage - the ONLY flip-flop fed by async_i.
  // sync_q: second stage; prev_q: previous cycle of sync_q for edge detect.
  logic meta_q, sync_q, prev_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      meta_q <= 1'b1;
      sync_q <= 1'b1;
      prev_q <= 1'b1;
    end else begin
      meta_q <= async_i;
      sync_q <= meta_q;
      prev_q <= sync_q;
    end
  end

  assign sync_o = sync_q;
  assign edge_o = sync_q & ~prev_q;  // exactly one cycle per observed rising edge

endmodule
