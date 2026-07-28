// Copyright (c) 2026 OST - Ostschweizer Fachhochschule (Rapperswil).
// Licensed under the Apache License, Version 2.0.
// SPDX-License-Identifier: Apache-2.0
//
// Lab 2 reference solution: self-checking unit bench for tdc_counter and
// tdc_sync_edge. Build with timing support (note: the tool name must not
// start a comment, Verilator would read it as a pragma):
//   $ verilator --binary --timing -j 0 --top tb_tdc_units \
//       tdc_counter.sv tdc_sync_edge.sv tb_tdc_units.sv
//   $ ./obj_dir/Vtb_tdc_units
// Prints PASS as the last line only if every check succeeded.

`timescale 1ns/1ps

module tb_tdc_units;

  localparam time ClkPeriod = 10ns;

  logic clk = 1'b0;
  logic rst_n;

  always #(ClkPeriod/2) clk = ~clk;

  // ---------------------------------------------------------------------
  // DUTs
  // ---------------------------------------------------------------------
  logic        cnt_en;
  logic [27:0] count28;
  logic [3:0]  count4;    // small width to make wrap testable
  logic        async_in, sync_out, edge_out;

  tdc_counter #(.Width(28)) i_cnt28 (
    .clk_i(clk), .rst_ni(rst_n), .en_i(cnt_en), .count_o(count28));
  tdc_counter #(.Width(4))  i_cnt4  (
    .clk_i(clk), .rst_ni(rst_n), .en_i(cnt_en), .count_o(count4));
  tdc_sync_edge i_sync (
    .clk_i(clk), .rst_ni(rst_n), .async_i(async_in),
    .sync_o(sync_out), .edge_o(edge_out));

  // Lab 4: wrap-correct distance comparator, small width for wrap testing
  logic [7:0]  c_ts_a, c_ts_b;
  logic [15:0] c_window;
  logic        c_hit;
  tdc_coinc_check #(.Width(8)) i_coinc (
    .ts_a_i(c_ts_a), .ts_b_i(c_ts_b), .window_i(c_window), .hit_o(c_hit));

  task automatic check_coinc(input logic [7:0] a, input logic [7:0] b,
                             input logic [15:0] win, input logic expect_hit,
                             input string what);
    c_ts_a = a; c_ts_b = b; c_window = win;
    #1;
    if (c_hit !== expect_hit)
      $fatal(1, "coinc %s: ts_a=%0h ts_b=%0h win=%0d -> hit=%b, expected %b",
             what, a, b, win, c_hit, expect_hit);
  endtask

  // ---------------------------------------------------------------------
  // Edge pulse monitor: counts pulses, verifies single-cycle-ness
  // ---------------------------------------------------------------------
  int unsigned edge_pulses = 0;
  logic edge_prev = 1'b0;

  always @(posedge clk) begin
    if (edge_out) begin
      edge_pulses <= edge_pulses + 1;
      if (edge_prev) $fatal(1, "edge_o high for two consecutive cycles (level, not pulse)");
    end
    edge_prev <= edge_out;
  end

  task automatic expect_pulses(input int unsigned expected, input string what);
    if (edge_pulses != expected)
      $fatal(1, "%s: expected %0d total edge pulses, got %0d", what, expected, edge_pulses);
  endtask

  // ---------------------------------------------------------------------
  // Test sequence
  // ---------------------------------------------------------------------
  initial begin : main
    logic [27:0] snap;
    int unsigned lat;

    cnt_en   = 1'b0;
    async_in = 1'b0;
    rst_n    = 1'b0;
    #(3.3*ClkPeriod);       // async reset release, deliberately mid-cycle
    rst_n    = 1'b1;

    // --- Scenario 1: counter is 0 after reset and stays 0 while disabled;
    //     reset decision check: no false edge pulse right after reset.
    repeat (5) @(posedge clk);
    if (count28 !== '0) $fatal(1, "counter not 0 after reset (%0d)", count28);
    expect_pulses(0, "post-reset (async low)");

    // --- Scenario 2: increments once per cycle when enabled, holds when
    //     disabled, resumes without skipping.
    @(negedge clk) cnt_en = 1'b1;
    repeat (10) @(posedge clk);
    #1;  // sample after the NBA update
    if (count28 !== 28'd10) $fatal(1, "expected 10 after 10 enabled cycles, got %0d", count28);
    @(negedge clk) cnt_en = 1'b0;
    snap = count28;
    repeat (7) @(posedge clk);
    #1;
    if (count28 !== snap) $fatal(1, "counter did not hold while disabled");
    @(negedge clk) cnt_en = 1'b1;
    @(posedge clk); #1;
    if (count28 !== snap + 1) $fatal(1, "counter skipped on resume");

    // --- Scenario 3: wrap-around at Width=4 (all-ones -> 0).
    // Sample consistently AFTER the NBA update (#1 past the edge): reading a
    // flip-flop register in the same Active region as its clock edge returns
    // the pre-update value and causes off-by-one races.
    do begin @(posedge clk); #1; end while (count4 !== 4'hF);
    @(posedge clk); #1;
    if (count4 !== 4'h0) $fatal(1, "4-bit counter did not wrap F->0 (%0h)", count4);

    // --- Scenario 4: clean rising edge -> exactly one pulse, 2-3 cycles later.
    @(negedge clk);
    async_in = 1'b1;
    lat = 0;
    do begin
      @(posedge clk);
      lat++;
      if (lat > 5) $fatal(1, "edge pulse did not arrive within 5 cycles");
    end while (!edge_out);
    if (lat < 2 || lat > 3) $fatal(1, "detection latency %0d, expected 2-3 cycles", lat);
    repeat (3) @(posedge clk);
    expect_pulses(1, "single rising edge");

    // --- Scenario 5: long high level -> still exactly one pulse total.
    repeat (20) @(posedge clk);
    expect_pulses(1, "held-high level");
    if (sync_out !== 1'b1) $fatal(1, "sync_o should follow a held-high input");

    // --- falling edge -> no pulse.
    @(negedge clk) async_in = 1'b0;
    repeat (5) @(posedge clk);
    expect_pulses(1, "falling edge");

    // --- Scenario 6: two rising edges several cycles apart -> two pulses.
    @(negedge clk) async_in = 1'b1;
    repeat (4) @(posedge clk);
    @(negedge clk) async_in = 1'b0;
    repeat (4) @(posedge clk);
    @(negedge clk) async_in = 1'b1;
    repeat (5) @(posedge clk);
    expect_pulses(3, "two separated rising edges");
    @(negedge clk) async_in = 1'b0;
    repeat (4) @(posedge clk);

    // --- Scenario 7: edges deliberately NOT aligned to the clock.
    #(2.31*ClkPeriod) async_in = 1'b1;
    #(3.79*ClkPeriod) async_in = 1'b0;
    #(1.13*ClkPeriod) async_in = 1'b1;
    #(2.57*ClkPeriod) async_in = 1'b0;
    repeat (5) @(posedge clk);
    expect_pulses(5, "misaligned edges");

    // --- Task 5 stress: pulse shorter than one clock period. The 2-FF
    // synchronizer samples at clock edges only; a sub-period pulse may fall
    // entirely between two samples and vanish. Contract: 0 or 1 pulse, never
    // more; losing it is documented, in-contract behavior.
    begin
      int unsigned pulses_before;
      pulses_before = edge_pulses;
      #(0.4*ClkPeriod)  async_in = 1'b1;
      #(0.3*ClkPeriod)  async_in = 1'b0;   // 3 ns pulse vs 10 ns period
      repeat (5) @(posedge clk);
      if (edge_pulses > pulses_before + 1)
        $fatal(1, "short pulse produced multiple edge pulses");
      $display("[tb] short-pulse observation: %0d pulse(s) detected (0 or 1 both in-contract)",
               edge_pulses - pulses_before);
    end

    // --- Lab 4 scenarios: the distance comparator, incl. the wrap case.
    check_coinc(8'd10,  8'd12,  16'd2, 1'b1, "in-window");
    check_coinc(8'd12,  8'd10,  16'd2, 1'b1, "in-window reversed");
    check_coinc(8'd10,  8'd13,  16'd2, 1'b0, "out-of-window");
    check_coinc(8'd5,   8'd5,   16'd0, 1'b1, "distance 0, window 0");
    check_coinc(8'hFE,  8'h03,  16'd5, 1'b1, "wrap: true distance 5");
    check_coinc(8'hFE,  8'h03,  16'd4, 1'b0, "wrap: distance 5 > window 4");
    check_coinc(8'd10,  8'd14,  16'd4, 1'b1, "boundary: dist == window counts");

    $display("PASS");
    $finish;
  end

  // Global watchdog
  initial begin
    #(2000*ClkPeriod);
    $fatal(1, "watchdog timeout");
  end

  // Optional waves: +trace
  initial begin
    if ($test$plusargs("trace")) begin
      $dumpfile("tb_tdc_units.fst");
      $dumpvars(0, tb_tdc_units);
    end
  end

endmodule
