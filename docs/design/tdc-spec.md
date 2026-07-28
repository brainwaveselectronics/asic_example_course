# TDC Peripheral Specification (Canonical)

**Status:** Draft v0.1 — this file is the single source of truth for the TDC
register map and architecture. All labs, docs, RTL, and software must match it.
Change it here first, then propagate.

## Overview

`user_tdc` is a memory-mapped Time-to-Digital Converter with a coincidence
detection unit, designed as an OBI subordinate in the Croc SoC user domain
(`rtl/user_domain.sv`, `UserDesign` demux slot). Its application context is
positron emission tomography (PET): two detector channels fire when gamma
photons arrive, and the TDC timestamps each event and flags pairs that fall
within a configurable coincidence window.

- Base address: `croc_pkg::UserBaseAddr` (4 KB-aligned, per `user_pkg.sv` recommendation)
- Clocked from the Croc system clock; coarse timestamp resolution = one clock period
- 4 asynchronous event inputs (`tdc_event_i[3:0]`), 2-FF synchronized, rising-edge detected
- 28-bit free-running coarse counter
- Shared timestamp FIFO, depth 16, one 32-bit word per event
- Coincidence unit on channels 0 and 1
- One interrupt line to the core (coincidence hit and/or FIFO threshold)

## Register map (32-bit registers, offsets from base)

| Offset | Name        | Access | Description |
|--------|-------------|--------|-------------|
| 0x00   | CTRL        | RW     | bit0 ENABLE, bit1 FIFO_FLUSH (write-1, self-clearing), bit2 COINC_EN |
| 0x04   | STATUS      | RO     | bit0 FIFO_EMPTY, bit1 FIFO_FULL, bit2 OVERFLOW (sticky until FIFO_FLUSH), bits[12:8] FIFO_LEVEL |
| 0x08   | WINDOW      | RW     | bits[15:0] coincidence window in clock cycles |
| 0x0C   | CH_MASK     | RW     | bits[3:0] per-channel event enable |
| 0x10   | FIFO_DATA   | RO     | Read pops one entry: [31:28] channel id, [27:0] timestamp. Reads as 0xFFFFFFFF when empty |
| 0x14   | IRQ_EN      | RW     | bit0 COINC, bit1 FIFO_THRESH |
| 0x18   | IRQ_STATUS  | RW/W1C | Same bit layout as IRQ_EN; write 1 to clear |
| 0x1C   | FIFO_THRESH | RW     | bits[4:0] FIFO level that raises the FIFO_THRESH interrupt |
| 0x20   | COINC_COUNT | RO     | Number of coincidences since ENABLE; cleared on ENABLE 0→1 |

All other offsets in the 4 KB window read as zero and ignore writes.

## Behavior notes

- Timestamps are captured on the synchronized rising edge of an enabled channel.
- A coincidence is: events on ch0 and ch1 whose timestamps differ by ≤ WINDOW cycles.
- FIFO overflow drops the newest event and sets STATUS.OVERFLOW; nothing is silently reordered.
- The coarse-only design is deliberate for the labs; fine interpolation
  (delay-line / Vernier) is discussed in `docs/student/04-tdc-theory.md` as an
  extension topic, not implemented in the base design.

## Lab progression (canonical numbering)

1. **Lab 1 — Environment & first simulation:** Docker + IIC-OSIC-TOOLS, build and run Croc `helloworld` on Verilator.
2. **Lab 2 — RTL warm-up:** timestamp counter + edge detector as standalone modules with their own testbench; lint clean.
3. **Lab 3 — Bus integration:** OBI register file, instantiate `user_tdc` in `user_domain.sv`, C driver, full-SoC simulation.
4. **Lab 4 — Coincidence & interrupts:** window logic, IRQ wiring, software test with stimulus generation.
5. **Lab 5 — Synthesis & place-and-route:** Yosys + OpenROAD on IHP SG13G2; read timing/area reports.
6. **Lab 6 — Signoff & tapeout prep:** KLayout GDS finishing, DRC, Tiny Tapeout (IHP shuttle) submission path.
