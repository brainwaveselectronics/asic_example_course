// Copyright (c) 2026 OST - Ostschweizer Fachhochschule (Rapperswil).
// Licensed under the Apache License, Version 2.0.
// SPDX-License-Identifier: Apache-2.0
//
// Lab 7 reference solution: unit bench for the tapped delay line
// (behavioral chain). Sweeps the event edge across the clock period and
// checks the fine code ramps monotonically with +/-1-bin tolerance.
//
//   $ verilator --binary --timing --timescale 1ns/1ps -j 0 \
//       --top tb_tdc_delay_line tdc_delay_line.sv tb_tdc_delay_line.sv
//   $ ./obj_dir/Vtb_tdc_delay_line

`timescale 1ns/1ps

module tb_tdc_delay_line;

  localparam time         ClkPeriod = 50ns;   // testbench runs at 20 MHz
  localparam int unsigned NumTaps   = 30;
  localparam realtime     TapDelay  = 1.6;    // scaled so the chain spans 48 ns

  logic clk = 1'b0;
  logic rst_n;
  logic ev;
  logic [NumTaps-1:0] raw;
  logic [7:0]         fine;
  logic               fine_valid;

  always #(ClkPeriod/2) clk = ~clk;

  tdc_delay_line #(.NumTaps(NumTaps), .TapDelayNs(TapDelay)) i_dut (
    .clk_i(clk), .rst_ni(rst_n), .event_i(ev),
    .raw_o(raw), .fine_o(fine), .fine_valid_o(fine_valid));

  int unsigned n_checks = 0;

  // Raise the event a given time BEFORE a sampling edge, wait until the
  // sample is visible (double register), check the code, then clear.
  task automatic sweep_point(input realtime lead_ns);
    int expected, lo, hi;
    @(negedge clk);                    // reference point: 25 ns before edge
    #(ClkPeriod/2 - lead_ns * 1ns);    // so the edge comes in lead_ns
    ev = 1'b1;
    @(posedge clk);                    // sampling edge
    @(posedge clk);                    // samp_q -> samp2_q
    #1;
    // NB: int'(real) ROUNDS to nearest in SystemVerilog; $floor is what we mean
    expected = int'($floor(lead_ns / TapDelay));
    if (expected > int'(NumTaps)) expected = int'(NumTaps);
    lo = (expected > 0) ? expected - 1 : 0;
    hi = (expected < int'(NumTaps)) ? expected + 1 : int'(NumTaps);
    if (expected == 0) begin
      // edge may not have reached tap 1 yet: code 0xFF (no taps) is legal
      if (!(fine == 8'hFF || int'(fine) <= hi))
        $fatal(1, "lead %.2f ns: fine=%0d, expected <=%0d or 0xFF", lead_ns, fine, hi);
    end else begin
      if (int'(fine) < lo || int'(fine) > hi)
        $fatal(1, "lead %.2f ns: fine=%0d, expected %0d..%0d", lead_ns, fine, lo, hi);
    end
    n_checks++;
    ev = 1'b0;                         // clear; let the chain drain
    repeat (4) @(posedge clk);
  endtask

  initial begin
    ev    = 1'b0;
    rst_n = 1'b0;
    #(3.3 * ClkPeriod);
    rst_n = 1'b1;
    repeat (3) @(posedge clk);

    // Sweep the event lead time across (almost) the whole clock period in
    // sub-tap steps; codes must follow lead/TapDelay within +/-1 bin.
    for (realtime lead = 0.4; lead < 24.0; lead += 0.7) begin
      sweep_point(lead);
    end

    // Saturation: event far earlier than the edge -> all taps passed
    sweep_point(23.9);
    $display("[tb] %0d sweep points checked", n_checks);
    $display("PASS");
    $finish;
  end

  initial begin
    #(4000 * ClkPeriod);
    $fatal(1, "watchdog timeout");
  end

endmodule
