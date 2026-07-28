# Sample Tapeout Plan — TDC on a Tiny Tapeout IHP Tile (Lab 6 deliverable example)

An instructor's reference for what a good student submission to Lab 6 Task 5
looks like. Do not hand out before grading; the exercise is the thinking.

## 1. Pin budget

Tiny Tapeout tile interface: `clk`, `rst_n`, `ui_in[7:0]`, `uo_out[7:0]`,
`uio[7:0]` (bidirectional).

| Tile pin | TDC function | Why |
|----------|--------------|-----|
| `ui_in[3:0]` | `tdc_event_i[3:0]` | The four detector inputs; on the demo board they are driven by the on-board MCU or header pins. |
| `ui_in[4]` | `arm` (active high) | Replaces the bus-written `CTRL.ENABLE` for standalone bring-up. |
| `uo_out[0]` | `irq` (coincidence flag) | Direct scope/LED visibility of coincidences. |
| `uo_out[1]` | `fifo_nonempty` | Handshake for the readout protocol below. |
| `uo_out[7:2]` | debug: `fifo_level[4:0]`, `overflow` | Free observability — on silicon, every observable wire is precious. |
| `uio[7:0]` | SPI-style register port (`sck`, `cs_n`, `sdi`, `sdo` + 4 spare) | Replaces OBI: a ~60-cell SPI shim maps read/write ops onto the existing register-file interface. |

## 2. Logic changes

- **Unchanged (byte-identical):** `tdc_counter`, `tdc_sync_edge`,
  `tdc_coinc_check`, `tdc_fifo`, `tdc_delay_line` — the payoff of modular
  design; this line is the point of the whole plan.
- **Replaced:** the OBI subordinate front half of `user_tdc` by an SPI
  register bridge (address byte + read/write bit + data). The register map
  and the register-file back half stay identical.
- **Clock:** TT tiles get a shared clock (project-selectable divider);
  constrain the design at 50 MHz to be conservative on a shared die, and
  scale `WINDOW` semantics accordingly (documented in the tile's info.yaml).

## 3. Verification plan

- Reuse the Lab 2/4/7 unit benches unchanged (they never knew about OBI).
- New: a small SPI-bridge bench driving the same registers; then a top-level
  bench replaying the Lab 3 test sequence over SPI instead of OBI.
- Harden through the TT flow (their OpenLane/LibreLane-based hardening for
  IHP) and check the same three reports as Lab 5: WNS/TNS, hold, route DRC.

## 4. Bring-up plan (the demo that proves the chip)

1. Power-on: `arm=0`, check `fifo_nonempty=0`, read STATUS over SPI (empty).
2. Pulse `ui_in[0]` from the board MCU: `fifo_level` on `uo_out` increments —
   first sign of life without any software.
3. The Lab 4 self-calibration, ported: MCU fires pin 0 and pin 1 with a known
   loop delay, reads both timestamps over SPI, computes d, sets WINDOW below
   and above, verifies `COINC_COUNT` behavior. **The number that proves the
   chip works: a measured d consistent with the MCU's programmed delay.**
4. Fine mode (Lab 7 block): MCU sweeps its pulse phase in sub-cycle steps
   (its clock is asynchronous to the tile clock, so phases naturally
   dither), collects the fine-code histogram over SPI, runs the
   code-density calibration - real DNL of real silicon.

## 5. Cost and schedule

Per course policy: quote <https://tinytapeout.com> for the current per-tile
price and next IHP shuttle deadline, **with the date you looked**. Budget
one tile; the design is far below tile capacity (the whole TDC is a few
thousand gates against a tile budget in the tens of thousands).

## If the whole Croc+TDC chip were fabricated instead

The plan flips: pins stop being the problem (a full pad ring exists), the
SPI bridge is deleted (OBI + JTAG boot return), but *silicon area, packaging
and board* become real budget items, and bring-up starts at "does it boot
over JTAG" (croc's silicon-proven path) before any TDC test. Items 3-4 of
the bring-up plan survive unchanged - which is the answer to the lab's last
question about what modular design buys you.
