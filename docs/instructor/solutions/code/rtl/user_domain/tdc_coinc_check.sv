// Copyright (c) 2026 OST - Ostschweizer Fachhochschule (Rapperswil).
// Licensed under the Apache License, Version 2.0.
// SPDX-License-Identifier: Apache-2.0
//
// Lab 4 reference solution.
//
// tdc_coinc_check: wrap-correct timestamp-distance comparator.
// Combinational; Width parameterized so the unit bench can verify the wrap
// case at a small width (full-SoC simulation cannot reach 2^28 cycles).
//
// Distance on the 2^Width ring: both subtractions wrap naturally; the true
// distance is the smaller of the two. Coincidence iff dist <= window
// (the spec's comparison is inclusive).

module tdc_coinc_check #(
  parameter int unsigned Width = 28
) (
  input  logic [Width-1:0] ts_a_i,
  input  logic [Width-1:0] ts_b_i,
  input  logic [15:0]      window_i,
  output logic             hit_o
);

  // Note: `dist` is a reserved SV keyword (constraint syntax) - hence d_min.
  logic [Width-1:0] d_ab, d_ba, d_min;

  assign d_ab  = ts_a_i - ts_b_i;
  assign d_ba  = ts_b_i - ts_a_i;
  assign d_min = (d_ab < d_ba) ? d_ab : d_ba;

  assign hit_o = (32'(d_min) <= 32'(window_i));

endmodule
