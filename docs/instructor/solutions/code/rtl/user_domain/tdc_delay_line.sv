// Copyright (c) 2026 OST - Ostschweizer Fachhochschule (Rapperswil).
// Licensed under the Apache License, Version 2.0.
// SPDX-License-Identifier: Apache-2.0
//
// Lab 7 reference solution.
//
// tdc_delay_line: tapped delay line sampled by the system clock - the ASIC
// analogue of an FPGA carry-chain TDC. Spec: docs/design/tdc-spec.md (v0.2).
//
// Two implementations share the sampling/encoding logic; only the chain
// differs. The discriminator is `SYNTHESIS`, NOT `VERILATOR`: croc's yosys
// file list defines +define+VERILATOR=1 as well (both generated flists do),
// so an ifdef VERILATOR split selects the behavioral branch in synthesis
// and fails. Only the yosys flist defines SYNTHESIS.
//  - Synthesis (SYNTHESIS defined): a generate loop of directly
//    instantiated sg13g2_dlygate4sd3_1 cells, each marked (* keep *).
//    Without keep, the optimizer is ENTITLED to collapse the chain: in
//    zero-delay semantics every tap is the same signal (Lab 7, lecture 5).
//  - Simulation (else-branch): a behavioral chain of transport-delay
//    assignments; TapDelayNs is a parameter so the 20 MHz testbench can use
//    a scaled tap delay and still exercise all codes.
//
// Encoding: population count (number of taps the event edge has passed).
// A popcount is inherently tolerant of the single metastable "bubble" tap:
// it is off by at most 1 bin, never by half the range. The sampled word is
// double-registered before encoding (one flip-flop catches the edge
// mid-flight on EVERY conversion - metastability by design, Lab 2 revisited).

module tdc_delay_line #(
  parameter int unsigned NumTaps   = 30,
  // simulation-only: per-tap delay in ns (real chain: liberty cell delay)
  parameter realtime     TapDelayNs = 1.6
) (
  input  logic               clk_i,
  input  logic               rst_ni,
  input  logic               event_i,
  output logic [NumTaps-1:0] raw_o,        // double-registered tap sample
  output logic [7:0]         fine_o,       // bin index = taps passed; 0xFF = none
  output logic               fine_valid_o  // pulse: raw_o holds a new event sample
);

  // -------------------------------------------------------------------------
  // The chain: tap[k] is event_i delayed by (k+1) tap delays
  // -------------------------------------------------------------------------
  logic [NumTaps-1:0] tap;

`ifdef SYNTHESIS
  // Structural (synthesis): dedicated SG13G2 delay gates, protected by keep.
  logic [NumTaps:0] chain;
  assign chain[0] = event_i;
  for (genvar k = 0; k < NumTaps; k++) begin : gen_chain
    (* keep *) sg13g2_dlygate4sd3_1 i_dly (
      .A (chain[k]),
      .X (chain[k+1])
    );
  end
  assign tap = chain[NumTaps:1];
`else
  // Behavioral (simulation): transport-delay chain, needs --timing.
  // All drivers of `chain` are procedural: mixing a continuous assignment
  // (bit 0) with procedural taps on one variable is illegal SV - Verilator
  // tolerates it, Icarus (cocotb track) correctly rejects it.
  logic [NumTaps:0] chain;
  always @(event_i) chain[0] <= event_i;
  for (genvar k = 0; k < NumTaps; k++) begin : gen_chain
    always @(chain[k]) chain[k+1] <= #(TapDelayNs) chain[k];
  end
  assign tap = chain[NumTaps:1];
`endif

  // -------------------------------------------------------------------------
  // Sample -> double-register -> encode
  // -------------------------------------------------------------------------
  logic [NumTaps-1:0] samp_q, samp2_q;
  logic               armed_q;   // previous accepted sample was all-zero

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      samp_q  <= '0;
      samp2_q <= '0;
    end else begin
      samp_q  <= tap;      // samp_q's first FF rank IS the metastability boundary
      samp2_q <= samp_q;
    end
  end

  // Popcount of the (settled) second-rank sample
  logic [7:0] ones;
  always_comb begin
    ones = 8'd0;
    for (int k = 0; k < NumTaps; k++) begin
      ones = ones + 8'(samp2_q[k]);
    end
  end

  assign raw_o  = samp2_q;
  assign fine_o = (samp2_q == '0) ? 8'hFF : ones;

  // New-event strobe: settled sample went from all-zero to non-zero
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) armed_q <= 1'b1;
    else         armed_q <= (samp2_q == '0);
  end
  assign fine_valid_o = armed_q && (samp2_q != '0);

endmodule
