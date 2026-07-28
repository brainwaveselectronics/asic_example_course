// Copyright (c) 2026 OST - Ostschweizer Fachhochschule (Rapperswil).
// Licensed under the Apache License, Version 2.0.
// SPDX-License-Identifier: Apache-2.0
//
// Lab 2 reference solution.
//
// tdc_counter: free-running timestamp counter (spec: 28-bit coarse counter).
// Width is a parameter so the testbench can verify wrap-around at a small
// width (2^28 cycles is impractical to simulate).

module tdc_counter #(
  parameter int unsigned Width = 28
) (
  input  logic             clk_i,
  input  logic             rst_ni,
  input  logic             en_i,
  output logic [Width-1:0] count_o
);

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      count_o <= '0;
    end else if (en_i) begin
      count_o <= count_o + Width'(1);  // wraps modulo 2^Width by construction
    end
  end

endmodule
