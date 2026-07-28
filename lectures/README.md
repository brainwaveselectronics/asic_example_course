# Lecture Series — Open-Source ASIC Design

Eight LaTeX Beamer decks (Warsaw theme, 16:9) that carry the theory
lectures accompanying the [lab series](../labs/README.md): from "what is an
ASIC" through technology, the tool landscape, and the flow stages, to the
production line your GDS would enter. Every deck cites its sources — papers,
tool documentation, and, for course-specific numbers, the file in this
repository (or the croc/PDK submodules) where the fact can be verified.

## The decks

| # | Deck | Covers | Companion labs |
|---|------|--------|----------------|
| 1 | [l1-asic-intro.tex](l1-asic-intro.tex) | What an ASIC is, ASIC vs FPGA/MCU, abstraction stack, project phases, the open-silicon moment (SwissChips, ETH course) | overview of all |
| 2 | [l2-technology.tex](l2-technology.tex) | CMOS, wafers/layers, why 130 nm, IHP SG13G2, inside the PDK, standard cells and liberty timing tables | Labs 2, 5, 7 |
| 3 | [l3-commercial-eda.tex](l3-commercial-eda.tex) | The commercial EDA landscape: vendors, the reference flow tool-by-tool, what signoff guarantees, commercial↔open mapping | context for all |
| 4 | [l4-open-flow.tex](l4-open-flow.tex) | Our stack: IIC-OSIC-TOOLS, Verilator, Yosys, OpenROAD, KLayout — and the Croc SoC anatomy | Labs 1, 3, 4 |
| 5 | [l5-synthesis.tex](l5-synthesis.tex) | Synthesis in depth: elaboration, optimization, ABC mapping, liberty NLDM, croc's synthesis reports | Labs 5, 7 |
| 6 | [l6-place-route.tex](l6-place-route.tex) | Backend: floorplan, power, placement, CTS, routing, STA (WNS/TNS, setup/hold), utilization | Lab 5 |
| 7 | [l7-signoff.tex](l7-signoff.tex) | Signoff: DRC, LVS, antenna, density/fill, seal ring, corners/PVT, the tapeout checklist | Lab 6 |
| 8 | [l8-production.tex](l8-production.tex) | Production: masks, lithography, FEOL/BEOL, test, packaging, yield, MPW shuttles, bring-up | Labs 6, 7 |

A natural pairing for a semester: lectures 1–2 before Lab 1, lecture 3–4
around Labs 1–2, lecture 5 before Lab 5, lecture 6 alongside Lab 5,
lecture 7 before Lab 6, lecture 8 to close the course.

## Building

```sh
cd lectures
make            # builds every l*.tex -> PDF (two pdflatex passes each)
make clean      # remove aux files
```

Requires a TeX Live installation with `beamer` (Warsaw theme), `listings`,
`booktabs`, and `tikz` — on Debian/Ubuntu:
`sudo apt install texlive texlive-latex-extra texlive-pictures`.
The decks are plain pdflatex: no shell-escape, no external images, no bib
tool run (references use embedded `thebibliography`).

## Conventions

- Shared preamble: [common/preamble.tex](common/preamble.tex) — theme,
  listings style, TikZ flow-diagram styles, and the `\labref{…}` /
  `\repofile{…}` helpers. Decks set only title/subtitle/date.
- Frames with code listings are `[fragile]`.
- Claims carry references: `\footnote` citations on the frame, plus a
  closing References frame per deck. Numbers measured from this repository
  (cell delays, report names, flow behavior) cite the repo path instead of
  literature.

## Licensing

Like all documentation in this repository: **CC BY 4.0** (© OST —
Ostschweizer Fachhochschule). Third-party figures are not used; diagrams are
original TikZ.
