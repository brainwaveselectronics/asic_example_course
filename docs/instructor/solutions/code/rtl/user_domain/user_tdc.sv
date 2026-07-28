// Copyright (c) 2026 OST - Ostschweizer Fachhochschule (Rapperswil).
// Licensed under the Apache License, Version 2.0.
// SPDX-License-Identifier: Apache-2.0
//
// Lab 3 + Lab 4 reference solution.
//
// user_tdc: memory-mapped TDC peripheral, OBI subordinate in the Croc user
// domain. Register map and behavior per docs/design/tdc-spec.md (v0.1).
//
// DOCUMENTED DESIGN DECISIONS (the spec is deliberately silent on these):
//  1. Simultaneous edges on several enabled channels in the same cycle:
//     every edge is captured into a per-channel pending register with its
//     timestamp; a priority arbiter (channel 0 first) then pushes ONE pending
//     event per cycle into the shared FIFO. Order among same-cycle events is
//     therefore by channel index; their timestamps are identical.
//  2. A new edge on a channel whose previous event is still pending (only
//     possible while the arbiter drains a burst) is DROPPED and the sticky
//     STATUS.OVERFLOW is set - consistent with the spec's drop-newest policy.
//  3. CTRL.ENABLE 0->1 clears COINC_COUNT (spec) but does NOT reset the
//     free-running counter: timestamps stay monotonic across re-enables and
//     the counter is a time base, not a per-run sequence number.
//  4. Byte-enable writes MERGE with the current register value
//     ((wdata & be_mask) | (old & ~be_mask)); partial writes leave untouched
//     lanes intact. (Croc's soc_ctrl_regs instead zeroes unwritten lanes -
//     both are defensible; ours is the documented course choice.)
//  5. Reserved bits of defined registers read 0 and ignore writes; unmapped
//     word offsets inside the 4 KB window read 0 and ignore writes, without
//     a bus error (spec: the window belongs to the TDC).
//  6. Coincidence pairing (Lab 4): the unit keeps the most recent timestamp
//     per channel (0 and 1). An event is CONSUMED by pairing: on a hit both
//     stored timestamps are invalidated, so one event participates in at
//     most one coincidence. Same-cycle edges on ch0+ch1 are a distance-0
//     coincidence by construction.
//  7. ENABLE 0->1 also clears the pairing state (stored timestamps), so a
//     disable/enable cycle gives a clean measurement run.
//  8. FIFO_THRESH interrupt uses CROSSING semantics: IRQ_STATUS.FIFO_THRESH
//     is set by the push that makes the level reach exactly FIFO_THRESH
//     (a threshold of 0 never fires). W1C therefore sticks until the level
//     drops and crosses again - composes cleanly with interrupt handlers.
//  9. A hardware set of an IRQ_STATUS bit in the same cycle as a W1C of that
//     bit wins (the event is not lost).
// 10. A coincidence is counted even if the FIFO is full and the event word
//     itself is dropped: statistics and event data are independent paths.
// 11. Lab 7 (spec v0.2 draft): tapped-delay-line fine timestamps on channels
//     0 and 1 only. With FINE_CTRL.FINE_EN = 0 (reset) everything behaves
//     per v0.1. The fine code latched at the delay line's sample strobe is
//     attached to the channel's next FIFO push; channels 2/3 carry 0xFF.
//     The delay lines see the RAW asynchronous inputs - sub-cycle timing is
//     the entire point; the synchronized path only decides THAT an event
//     happened.

module user_tdc
  import tdc_pkg::*;
#(
  parameter type obi_req_t = logic,
  parameter type obi_rsp_t = logic
) (
  input  logic             clk_i,
  input  logic             rst_ni,
  input  obi_req_t         obi_req_i,
  output obi_rsp_t         obi_rsp_o,
  input  logic [NumChannels-1:0] tdc_event_i,
  output logic             irq_o
);

  // -------------------------------------------------------------------------
  // Registers
  // -------------------------------------------------------------------------
  logic        enable_q, coinc_en_q;
  logic [15:0] window_q;
  logic [NumChannels-1:0] ch_mask_q;
  logic [1:0]  irq_en_q;
  logic [1:0]  irq_status_q;
  logic [4:0]  fifo_thresh_q;
  logic [31:0] coinc_count_q;
  logic        overflow_q;

  // -------------------------------------------------------------------------
  // OBI subordinate: gnt tied high, response registered one cycle after the
  // A-phase (soc_ctrl_regs pattern; see labs/lab3 "OBI in five rules").
  // -------------------------------------------------------------------------
  logic                              req_q, we_q;
  logic [$bits(obi_req_i.a.aid)-1:0] id_q;
  logic [7:2]                        addr_q;      // word offset inside 4 KB window

  logic [31:0] be_mask;
  for (genvar i = 0; i < 4; i++) begin : gen_be_mask
    assign be_mask[8*i +: 8] = {8{obi_req_i.a.be[i]}};
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      req_q  <= 1'b0;
      we_q   <= 1'b0;
      id_q   <= '0;
      addr_q <= '0;
    end else begin
      req_q  <= obi_req_i.req;
      we_q   <= obi_req_i.a.we;
      id_q   <= obi_req_i.a.aid;
      addr_q <= obi_req_i.a.addr[7:2];
    end
  end

  // Decoded A-phase strobes (writes take effect in the A-phase cycle)
  logic wr_en;
  logic [7:2] wr_addr;
  assign wr_en   = obi_req_i.req && obi_req_i.a.we;
  assign wr_addr = obi_req_i.a.addr[7:2];

  logic flush_pulse;
  assign flush_pulse = wr_en && (wr_addr == TdcCtrlOffset[7:2])
                     && obi_req_i.a.wdata[CtrlFifoFlushBit] && obi_req_i.a.be[0];

  // FIFO read-pop: R-phase of a granted read of FIFO_DATA (req_q is exactly
  // one cycle per accepted transaction; back-to-back reads pop every cycle).
  logic rd_fifo;
  assign rd_fifo = req_q && !we_q && (addr_q == TdcFifoDataOffset[7:2]);

  // -------------------------------------------------------------------------
  // Event path: sync + edge detect -> pending capture -> arbiter -> FIFO
  // -------------------------------------------------------------------------
  logic [NumChannels-1:0]    ch_edge;
  logic [CounterWidth-1:0]   count;
  logic [NumChannels-1:0]    pending_q;
  logic [CounterWidth-1:0]   pend_ts_q [NumChannels];

  tdc_counter #(.Width(CounterWidth)) i_counter (
    .clk_i, .rst_ni, .en_i(enable_q), .count_o(count));

  for (genvar ch = 0; ch < NumChannels; ch++) begin : gen_sync
    tdc_sync_edge i_sync (
      .clk_i, .rst_ni,
      .async_i (tdc_event_i[ch]),
      .sync_o  (),
      .edge_o  (ch_edge[ch])
    );
  end

  // Arbiter: lowest pending channel index this cycle
  logic       arb_valid;
  logic [1:0] arb_ch;
  always_comb begin
    arb_valid = 1'b0;
    arb_ch    = 2'd0;
    for (int ch = NumChannels-1; ch >= 0; ch--) begin
      if (pending_q[ch]) begin
        arb_valid = 1'b1;
        arb_ch    = 2'(ch);
      end
    end
  end

  logic fifo_full, fifo_empty;
  logic [4:0] fifo_level;
  logic [31:0] fifo_rdata;

  // ---- Lab 7: fine timestamp (spec v0.2 draft) ----------------------------
  logic       fine_en_q, raw_ch_q;
  logic [3:0] fine_raw_idx_q;

  logic [FineNumTaps-1:0] fine_raw   [2];
  logic [7:0]             fine_code  [2];
  logic                   fine_strobe[2];
  logic [7:0]             fine_hold_q[2];

  for (genvar ch = 0; ch < 2; ch++) begin : gen_fine
    tdc_delay_line #(.NumTaps(FineNumTaps)) i_dly (
      .clk_i, .rst_ni,
      .event_i      (tdc_event_i[ch]),   // RAW input, deliberately unsynchronized
      .raw_o        (fine_raw[ch]),
      .fine_o       (fine_code[ch]),
      .fine_valid_o (fine_strobe[ch])
    );
    always_ff @(posedge clk_i or negedge rst_ni) begin
      if (!rst_ni)              fine_hold_q[ch] <= FineNone;
      else if (fine_strobe[ch]) fine_hold_q[ch] <= fine_code[ch];
    end
  end

  logic [7:0] fine_sel;
  assign fine_sel = (arb_ch == 2'd0) ? fine_hold_q[0]
                  : (arb_ch == 2'd1) ? fine_hold_q[1]
                  :                    FineNone;      // channels 2/3: no chain

  logic fifo_push;
  logic [31:0] fifo_wdata;
  assign fifo_push  = arb_valid && !fifo_full;
  // v0.1: {ch[3:0], ts[27:0]}   v0.2 (FINE_EN): {ch[3:0], fine[7:0], ts[19:0]}
  assign fifo_wdata = fine_en_q
      ? {2'b00, arb_ch, fine_sel, pend_ts_q[arb_ch][19:0]}
      : {2'b00, arb_ch, pend_ts_q[arb_ch]};

  logic capture_overflow, drain_overflow;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      pending_q <= '0;
      for (int ch = 0; ch < NumChannels; ch++) pend_ts_q[ch] <= '0;
    end else begin
      // drain first (so a same-cycle capture on the drained channel wins)
      if (arb_valid) pending_q[arb_ch] <= 1'b0;
      // capture new edges
      for (int ch = 0; ch < NumChannels; ch++) begin
        if (enable_q && ch_mask_q[ch] && ch_edge[ch]) begin
          if (!pending_q[ch] || (arb_valid && arb_ch == 2'(ch))) begin
            pending_q[ch] <= 1'b1;
            pend_ts_q[ch] <= count;
          end
          // else: dropped, overflow set below (decision 2)
        end
      end
      if (flush_pulse) pending_q <= '0;
    end
  end

  always_comb begin
    capture_overflow = 1'b0;
    for (int ch = 0; ch < NumChannels; ch++) begin
      if (enable_q && ch_mask_q[ch] && ch_edge[ch]
          && pending_q[ch] && !(arb_valid && arb_ch == 2'(ch))) begin
        capture_overflow = 1'b1;
      end
    end
  end
  assign drain_overflow = arb_valid && fifo_full;   // drop newest (decision 2)

  tdc_fifo #(.Depth(FifoDepth), .Width(32)) i_fifo (
    .clk_i, .rst_ni,
    .flush_i (flush_pulse),
    .push_i  (fifo_push),
    .wdata_i (fifo_wdata),
    .pop_i   (rd_fifo),
    .rdata_o (fifo_rdata),
    .empty_o (fifo_empty),
    .full_o  (fifo_full),
    .level_o (fifo_level)
  );

  // -------------------------------------------------------------------------
  // Coincidence unit (Lab 4): channels 0 and 1, wrap-correct distance
  // -------------------------------------------------------------------------
  logic [CounterWidth-1:0] last_ts_q [2];
  logic [1:0]              last_valid_q;

  logic ev0, ev1, pair_possible, cmp_valid, cmp_hit, coinc_hit;
  logic [CounterWidth-1:0] cmp_other;

  assign ev0 = enable_q && ch_mask_q[0] && ch_edge[0];
  assign ev1 = enable_q && ch_mask_q[1] && ch_edge[1];
  assign pair_possible = coinc_en_q && ch_mask_q[0] && ch_mask_q[1];

  // At most one non-simultaneous comparison per cycle -> one shared comparator
  assign cmp_other = ev0 ? last_ts_q[1]    : last_ts_q[0];
  assign cmp_valid = ev0 ? last_valid_q[1] : last_valid_q[0];

  tdc_coinc_check #(.Width(CounterWidth)) i_coinc_check (
    .ts_a_i   (count),
    .ts_b_i   (cmp_other),
    .window_i (window_q),
    .hit_o    (cmp_hit)
  );

  always_comb begin
    coinc_hit = 1'b0;
    if (pair_possible) begin
      if (ev0 && ev1)              coinc_hit = 1'b1;      // distance 0 (decision 6)
      else if ((ev0 || ev1) && cmp_valid) coinc_hit = cmp_hit;
    end
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      last_ts_q[0] <= '0;
      last_ts_q[1] <= '0;
      last_valid_q <= '0;
    end else if (enable_rising) begin
      last_valid_q <= '0;                                 // decision 7
    end else if (coinc_hit) begin
      last_valid_q <= '0;                                 // consumed (decision 6)
    end else begin
      if (ev0) begin last_ts_q[0] <= count; last_valid_q[0] <= 1'b1; end
      if (ev1) begin last_ts_q[1] <= count; last_valid_q[1] <= 1'b1; end
    end
  end

  // -------------------------------------------------------------------------
  // Interrupt status set/clear (Lab 4)
  // -------------------------------------------------------------------------
  logic thresh_cross;
  assign thresh_cross = fifo_push && (fifo_thresh_q != '0)
                      && ({1'b0, fifo_level} + 6'd1 == 6'(fifo_thresh_q));  // decision 8

  logic [1:0] irq_set, irq_clr;
  assign irq_set = {thresh_cross, coinc_hit};
  assign irq_clr = (wr_en && (wr_addr == TdcIrqStatusOffset[7:2]) && obi_req_i.a.be[0])
                 ? obi_req_i.a.wdata[1:0] : 2'b00;

  // -------------------------------------------------------------------------
  // Register writes (A-phase), merge semantics (decision 4)
  // -------------------------------------------------------------------------
  // Merged write values (decision 4). Selecting bits of a function-call
  // result is not portable across frontends, so merge via wires instead.
  logic [31:0] window_merged, chmask_merged, irqen_merged, thresh_merged;
  assign window_merged = (obi_req_i.a.wdata & be_mask) | ({16'h0, window_q}       & ~be_mask);
  assign chmask_merged = (obi_req_i.a.wdata & be_mask) | ({28'h0, ch_mask_q}      & ~be_mask);
  assign irqen_merged  = (obi_req_i.a.wdata & be_mask) | ({30'h0, irq_en_q}       & ~be_mask);
  assign thresh_merged = (obi_req_i.a.wdata & be_mask) | ({27'h0, fifo_thresh_q}  & ~be_mask);

  logic enable_rising;
  assign enable_rising = wr_en && (wr_addr == TdcCtrlOffset[7:2]) && obi_req_i.a.be[0]
                       && obi_req_i.a.wdata[CtrlEnableBit] && !enable_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      enable_q       <= 1'b0;
      coinc_en_q     <= 1'b0;
      window_q       <= '0;
      ch_mask_q      <= '0;
      irq_en_q       <= '0;
      irq_status_q   <= '0;
      fifo_thresh_q  <= '0;
      coinc_count_q  <= '0;
      overflow_q     <= 1'b0;
      fine_en_q      <= 1'b0;
      raw_ch_q       <= 1'b0;
      fine_raw_idx_q <= '0;
    end else begin
      // hardware-set sticky flags first; W1C/flush below may override
      if (capture_overflow || drain_overflow) overflow_q <= 1'b1;

      if (wr_en) begin
        unique case ({wr_addr, 2'b00})
          {TdcCtrlOffset[7:2], 2'b00}: begin
            if (obi_req_i.a.be[0]) begin
              enable_q   <= obi_req_i.a.wdata[CtrlEnableBit];
              coinc_en_q <= obi_req_i.a.wdata[CtrlCoincEnBit];
            end
            // FIFO_FLUSH is a self-clearing pulse (flush_pulse), no storage
          end
          {TdcWindowOffset[7:2], 2'b00}:
            window_q <= window_merged[15:0];
          {TdcChMaskOffset[7:2], 2'b00}:
            ch_mask_q <= chmask_merged[NumChannels-1:0];
          {TdcIrqEnOffset[7:2], 2'b00}:
            irq_en_q <= irqen_merged[1:0];
          // (IRQ_STATUS W1C is handled in the unified set/clear below)
          {TdcFifoThreshOffset[7:2], 2'b00}:
            fifo_thresh_q <= thresh_merged[4:0];
          {TdcFineCtrlOffset[7:2], 2'b00}: begin
            if (obi_req_i.a.be[0]) begin
              fine_en_q <= obi_req_i.a.wdata[0];
              raw_ch_q  <= obi_req_i.a.wdata[1];
            end
          end
          {TdcFineRawIdxOffset[7:2], 2'b00}:
            if (obi_req_i.a.be[0]) fine_raw_idx_q <= obi_req_i.a.wdata[3:0];
          default: ;  // RO or unmapped: ignore (decision 5)
        endcase
      end

      // Lab 4: interrupt status - hardware set wins over same-cycle W1C
      // (decision 9); coincidence counted independently of FIFO state
      // (decision 10).
      irq_status_q <= (irq_status_q & ~irq_clr) | irq_set;
      if (coinc_hit)     coinc_count_q <= coinc_count_q + 32'd1;

      if (enable_rising) coinc_count_q <= '0;   // decision 3
      if (flush_pulse)   overflow_q    <= 1'b0; // sticky until flush (spec)
    end
  end

  // -------------------------------------------------------------------------
  // Read mux (R-phase) and OBI response
  // -------------------------------------------------------------------------
  logic [31:0] rdata;
  always_comb begin
    rdata = 32'h0;  // unmapped/reserved offsets read 0 (decision 5)
    unique case ({addr_q, 2'b00})
      {TdcCtrlOffset[7:2],       2'b00}: rdata = {29'h0, coinc_en_q, 1'b0, enable_q};
      {TdcStatusOffset[7:2],     2'b00}: rdata = {19'h0, fifo_level, 5'h0,
                                                  overflow_q, fifo_full, fifo_empty};
      {TdcWindowOffset[7:2],     2'b00}: rdata = {16'h0, window_q};
      {TdcChMaskOffset[7:2],     2'b00}: rdata = {28'h0, ch_mask_q};
      {TdcFifoDataOffset[7:2],   2'b00}: rdata = fifo_empty ? FifoEmptyWord : fifo_rdata;
      {TdcIrqEnOffset[7:2],      2'b00}: rdata = {30'h0, irq_en_q};
      {TdcIrqStatusOffset[7:2],  2'b00}: rdata = {30'h0, irq_status_q};
      {TdcFifoThreshOffset[7:2], 2'b00}: rdata = {27'h0, fifo_thresh_q};
      {TdcCoincCountOffset[7:2], 2'b00}: rdata = coinc_count_q;
      {TdcFineCtrlOffset[7:2],   2'b00}: rdata = {30'h0, raw_ch_q, fine_en_q};
      {TdcFineRawIdxOffset[7:2], 2'b00}: rdata = {28'h0, fine_raw_idx_q};
      {TdcFineRawDataOffset[7:2],2'b00}: rdata = (fine_raw_idx_q == 4'd0)
          ? {{(32-FineNumTaps){1'b0}}, fine_raw[raw_ch_q]}
          : 32'h0;   // taps 32..: none in the 30-tap starter chain
      default: ;
    endcase
  end

  always_comb begin
    obi_rsp_o        = '0;
    obi_rsp_o.gnt    = 1'b1;      // single-cycle subordinate: always ready
    obi_rsp_o.rvalid = req_q;     // exactly one response, one cycle after grant
    obi_rsp_o.r.rid  = id_q;      // echo the transaction ID
    obi_rsp_o.r.err  = 1'b0;      // whole window belongs to the TDC
    if (req_q && !we_q) obi_rsp_o.r.rdata = rdata;
  end

  // Interrupt line: a LEVEL, high while any enabled condition is pending
  // (CVE2 fast interrupts are level-sensitive; software clears via W1C).
  assign irq_o = |(irq_status_q & irq_en_q);

endmodule
