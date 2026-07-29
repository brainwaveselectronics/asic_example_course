# Open ASIC Course — a PET-flavored TDC on the Croc SoC

Design a real peripheral, drive it from C, and carry it through a fully
open-source flow to a manufacturable GDS layout on an open 130 nm process —
using nothing but Docker and this repository.

## What this repo is

This is a hands-on ASIC design course built around
[Croc](https://github.com/pulp-platform/croc), the educational RISC-V SoC from
ETH Zurich and the University of Bologna. Over six labs you extend Croc's user
domain with **`user_tdc`**, a memory-mapped **Time-to-Digital Converter with a
coincidence detection unit** — the digital core of a positron emission
tomography (PET) front end: two detector channels fire when 511 keV gamma
photons arrive, the TDC timestamps each event, and a coincidence unit flags
pairs that fall within a configurable time window.

You take that design through the complete open flow, the same one used at ETH:

- **Simulate** the full SoC with Verilator, running your own C driver on the
  CVE2 RISC-V core
- **Synthesize** with Yosys
- **Place and route** with OpenROAD
- **Finish the layout** with KLayout, producing a GDS on the
  [IHP SG13G2](https://github.com/IHP-GmbH/IHP-Open-PDK) open 130 nm BiCMOS
  process

Everything runs inside one Docker container
([IIC-OSIC-TOOLS](https://github.com/iic-jku/IIC-OSIC-TOOLS)); there are no
tool licenses, no NDAs, and nothing to install on your machine besides Docker.

The single source of truth for the TDC architecture and register map is the
[TDC specification](docs/design/tdc-spec.md). Labs, RTL, and software all
follow it.

## Why this course exists

Chip design education has traditionally been locked behind commercial EDA
licenses and NDA-restricted process kits. That changed:

- The **[SwissChips Initiative](https://swisschips.ethz.ch)** (jointly led by
  CSEM, EPFL and ETH, funded by the State Secretariat for Education, Research
  and Innovation) invests in Swiss IC-design education, and its infrastructure
  is explicitly *"available to all Swiss universities, universities of applied
  sciences and research institutions."*
- ETH Zurich rebuilt its curricular **VLSI course series**
  ([vlsi.ethz.ch](https://vlsi.ethz.ch)) on a predominantly open-source EDA
  flow and the open IHP PDK, with Croc as the SoC used in all exercises. In
  the first open-source run, 65 students completed 33 projects, 30 of which
  produced manufacturable layouts, and five student designs were fabricated
  ([arXiv:2606.25673](https://arxiv.org/abs/2606.25673)); the platform itself
  is described in [arXiv:2502.05090](https://arxiv.org/abs/2502.05090).
- ETH releases its teaching material under a Creative Commons license,
  deliberately making the approach *"transferable to other universities and
  training programs."*

This repository takes them up on that offer. It is a teaching lab developed at
**OST — Ostschweizer Fachhochschule (Rapperswil)** for students at a university
of applied sciences: same container, same tools, same PDK, and same SoC as the
ETH course, but organized around one concrete, physically motivated peripheral
(a PET coincidence TDC) that grows lab by lab from two flip-flops into a
tapeout-ready block. Students who finish the course have touched every stage a
professional digital ASIC goes through — RTL, verification, bus integration,
interrupts, synthesis, place-and-route, and signoff.

## Architecture overview

Croc is split into a fixed `croc_domain` (CVE2 core — a minimal Ibex fork —
SRAM, OBI v1.6.0 crossbar, and standard peripherals) and a `user_domain`
reserved for your design. The crossbar forwards the address range
`0x2000_0000–0x8000_0000` to the user domain, where an OBI demultiplexer
selects your peripheral. The only way to boot is via JTAG: the testbench (and
later, a lab bench) loads programs into SRAM through the debug module.

```
              +----------------------------------------------------------+
              |                         croc_soc                         |
              |  +-------------------- croc_domain -------------------+  |
 JTAG <-----> |  |  CVE2 core     debug        SRAM (2 banks, 4 KiB)  |  |
              |  |  (RV32)        module       @ 0x1000_0000          |  |
              |  |     |             |             |                  |  |
              |  |  +--+-------------+-------------+--+               |  |
              |  |  |            OBI crossbar         |               |  |
              |  |  +---+-------------------------+---+               |  |
              |  |      |                         |                   |  |
 UART <-----> |  |  UART, GPIO, timer,     0x2000_0000 - 0x8000_0000  |  |
 GPIO <-----> |  |  CLINT, SoC ctrl,            |                     |  |
              |  |  bootrom                     |                     |  |
              |  +----------------------------- | --------------------+  |
              |                                 v                        |
              |  +-------------------- user_domain -------------------+  |
 event   ---> |  |  OBI demux --> user_tdc @ 0x2000_0000              |  |
 inputs       |  |                (timestamps + coincidence)  --> IRQ |  |
              |  +----------------------------------------------------+  |
              +----------------------------------------------------------+
```

The TDC you build ([full spec](docs/design/tdc-spec.md)):

- Base address `croc_pkg::UserBaseAddr` = `0x2000_0000`, nine 32-bit registers
  at offsets `0x00`–`0x20` (CTRL, STATUS, WINDOW, CH_MASK, FIFO_DATA, IRQ_EN,
  IRQ_STATUS, FIFO_THRESH, COINC_COUNT)
- 4 asynchronous event inputs, 2-FF synchronized and rising-edge detected
- 28-bit free-running coarse counter; one timestamp LSB = one system clock
  period (the backend constrains the clock to 100 MHz, so 10 ns on silicon;
  the simulation testbench runs at 20 MHz)
- Shared 16-entry timestamp FIFO (channel ID + timestamp per 32-bit word)
- Coincidence unit on channels 0 and 1 with a programmable window
- One interrupt line into the core: user-domain IRQs enter as RISC-V fast
  interrupts 20–23, so the TDC raises IRQ 20

## Repository layout

```
asic_example_course/
|-- croc/       # git submodule: pulp-platform/croc (SoC, flows, sw toolchain, PDK)
|-- docs/
|   |-- design/     # canonical specs, starting with the TDC spec
|   `-- student/    # background reading for the labs
|-- labs/       # the lab handouts (lab1-environment.md ... lab7-fine-tdl.md)
|-- lectures/   # LaTeX Beamer lecture series (8 decks, Warsaw theme, see lectures/README.md)
|-- ci/         # scripts shared between CI and humans (container wrapper)
`-- .github/    # GitHub Actions workflows and composite actions
```

There is no separate top-level `sw/` directory: lab software lives in
`croc/sw/`, whose Makefile auto-discovers every `sw/*.c` and `sw/test/*.c`
file as a program — a new `test_tdc.c` builds with zero Makefile edits.
Likewise, the TDC RTL is added under `croc/rtl/` and registered in Croc's
`Bender.yml`, exactly as the upstream "Building on Croc" instructions intend.

## Quickstart

You need [Docker](https://docs.docker.com/get-docker/) and roughly 50–80 GB of
free disk (see [Prerequisites](#prerequisites)). Then:

```sh
# 1. Clone with the croc submodule (and its nested PDK submodule)
git clone --recurse-submodules https://github.com/brainwaveselectronics/asic_example_course.git
cd asic_example_course

# If you forgot --recurse-submodules:
git submodule update --init --recursive

# 2. Start the tool container (pulls hpretl/iic-osic-tools:2025.12, ~4.5 GB, on first run)
cd croc
./scripts/start_linux.sh        # Linux: shell with X11 GUI pass-through
# ./scripts/start_vnc.sh        # macOS/Linux: desktop in your browser at http://localhost
#                               #   (VNC password: abc123)
# scripts\start_vnc.bat         # Windows: same, via .bat
```

Inside the container you land in `/fosic/designs/croc` (the VNC scripts
instead mount the repo at `/foss/designs`). Smoke-test your setup
by building the bare-metal software and simulating the whole SoC:

```sh
cd sw && make all
cd ../verilator && ./run_verilator.sh --build --run ../sw/bin/helloworld.hex
```

After the Verilator build (a few minutes), the testbench loads the program
over simulated JTAG and you should see `Hello World from Croc!` in the UART
output (also captured in `verilator/croc.log`). That is the end of
[Lab 1](labs/lab1-environment.md).

For the impatient, the full backend flow on the unmodified SoC is three more
commands:

```sh
cd yosys    && ./run_synthesis.sh --synth
cd ../openroad && ./run_backend.sh --all
cd ../klayout  && ./run_finishing.sh --gds     # -> klayout/out/croc.gds.gz
```

## The six labs

| Lab | Title | Goal |
|-----|-------|------|
| [Lab 1](labs/lab1-environment.md) | Environment & first simulation | Set up Docker + IIC-OSIC-TOOLS; build and run Croc `helloworld` on Verilator. |
| [Lab 2](labs/lab2-rtl-warmup.md) | RTL warm-up | Build the timestamp counter and edge detector as standalone modules with their own testbench; lint clean. |
| [Lab 3](labs/lab3-bus-integration.md) | Bus integration | Implement the OBI register file, instantiate `user_tdc` in `user_domain.sv`, write the C driver, simulate the full SoC. |
| [Lab 4](labs/lab4-coincidence-irq.md) | Coincidence & interrupts | Add the coincidence window logic, wire the interrupt, and verify with a software test and stimulus generation. |
| [Lab 5](labs/lab5-synthesis-pnr.md) | Synthesis & place-and-route | Run Yosys and OpenROAD on IHP SG13G2; read and interpret timing and area reports. |
| [Lab 6](labs/lab6-signoff-tapeout.md) | Signoff & tapeout prep | KLayout GDS finishing and DRC; the Tiny Tapeout (IHP shuttle) submission path. |
| [Lab 7](labs/lab7-fine-tdl.md) *(optional)* | Fine time: tapped delay line | Advanced track: sub-cycle interpolation (~350 ps to ~50 ps bins) with standard cells, STA characterization, and a calibration procedure. |

Lab numbering and scope are canonical in the
[TDC spec](docs/design/tdc-spec.md); if a lab and the spec ever disagree, the
spec wins. Labs 1–6 are the core course; Lab 7 is an optional advanced
extension specified as a draft (v0.2) section of the spec.

## Documentation index

| Document | Contents |
|----------|----------|
| [docs/design/tdc-spec.md](docs/design/tdc-spec.md) | **Canonical TDC specification**: register map, behavior, interfaces, and the lab progression. The single source of truth. |
| [docs/student/04-tdc-theory.md](docs/student/04-tdc-theory.md) | TDC and PET theory: why coincidence timing works, what a real coincidence window looks like, and where fine (delay-line / Vernier) interpolation would come in. |
| [lectures/README.md](lectures/README.md) | **Lecture series**: eight Beamer decks — ASIC basics, technology & PDK, commercial EDA, our open stack, synthesis, backend, signoff, production — cross-referenced to the labs. |
| [docs/student/06-cocotb.md](docs/student/06-cocotb.md) | **cocotb primer (Option B)**: Python testbenches for the unit level — reference models, the course Makefile, and the pitfalls already found for you. |

Student-facing background documents live under `docs/student/` and are
referenced from the labs where you need them. Upstream references worth
bookmarking: the [Croc README](croc/README.md) (memory map, flow scripts,
"Building on Croc") and the ETH VLSI wiki at
[vlsi.ethz.ch](https://vlsi.ethz.ch).

## Continuous integration

CI mirrors what you do by hand, using the *same* container image, so green CI
means "it works in the course environment", nothing less.

- **On every push and pull request:**
  - a fast lint tier (Verilator lint + format checks) for quick feedback, and
  - a functional tier modeled on Croc's own `short-flow` workflow: build the
    software, run the Verilator simulation (helloworld plus the TDC tests),
    and run Yosys synthesis inside `hpretl/iic-osic-tools:2025.12`, uploading
    logs and reports as artifacts. Croc runs these as two parallel
    `ubuntu-latest` jobs with a 30-minute timeout each — free GitHub-hosted
    runners handle it fine.
- **Nightly, on pushes to `main`, and on manual dispatch:** the full backend
  (Yosys → OpenROAD → KLayout), publishing the GDS and reports as artifacts.
  Croc's equivalent `full-flow` job budgets 180 minutes.

To reproduce any CI step locally, run the same command CI runs through the
container wrapper in `ci/`:

```sh
./ci/run.sh "cd sw && make all"
```

which does exactly what the workflows do — `docker compose` with the image
pinned in `croc/docker-compose.yml` — or simply start an interactive container
with `croc/scripts/start_linux.sh` and type the commands from the failing job.
There is deliberately no CI-only tooling: one image, one set of scripts.

## Prerequisites

- **Docker** (Docker Desktop on macOS/Windows, Docker Engine + Compose on
  Linux). It is the only thing you install; all EDA tools and the PDK ship
  inside the container.
- **Disk:** plan for **50–80 GB free**. The image is ~4.5 GB compressed and
  needs at least 20 GB once extracted; the repository with the PDK submodule,
  simulation waveforms, and backend build artifacts take the rest.
- **Any host OS**, including **Apple Silicon**: the `2025.12` image is
  multi-arch (native x86_64 and aarch64 builds, since release 2025.01).
  On Linux use `start_linux.sh` (X11); on macOS and Windows use the VNC
  scripts, which serve a full desktop to your browser.
- **Background:** digital-design basics — you have written some
  Verilog/SystemVerilog and know what an FSM is. Zero ASIC or EDA experience
  is assumed; that is what the course is for.

Note that Croc pins IIC-OSIC-TOOLS `2025.12` and states no other version is
officially supported — don't upgrade the tag on your own.

## Acknowledgements & licensing

This course stands on generous open-source work:

- **[Croc](https://github.com/pulp-platform/croc)** — © ETH Zurich and
  University of Bologna (PULP project). Hardware sources and tool scripts are
  licensed under the **Solderpad Hardware License 0.51**, software under
  **Apache 2.0**. Croc files we modify (e.g. `user_domain.sv`, `user_pkg.sv`,
  `Bender.yml`) keep their original headers and license, with change notices.
- **ETH VLSI course wiki** ([vlsi.ethz.ch](https://vlsi.ethz.ch)) — Integrated
  Systems Laboratory, ETH Zürich, content available under **CC BY**; material
  adapted from it is attributed in the files where it appears. If you use
  this course in academic work, please cite
  [arXiv:2502.05090](https://arxiv.org/abs/2502.05090) and
  [arXiv:2606.25673](https://arxiv.org/abs/2606.25673).
- **[IIC-OSIC-TOOLS](https://github.com/iic-jku/IIC-OSIC-TOOLS)** — the
  all-in-one EDA container by Harald Pretl, Johannes Kepler University Linz.
- **[IHP-Open-PDK](https://github.com/IHP-GmbH/IHP-Open-PDK)** — the SG13G2
  open PDK by IHP — Leibniz Institute for High Performance Microelectronics
  (Apache 2.0).

Original material in this repository (© OST — Ostschweizer Fachhochschule):

- **Code** (RTL, testbenches, software, scripts we authored): **Apache
  License 2.0**
- **Documentation and lab handouts** (`docs/`, `labs/`): **Creative Commons
  Attribution 4.0** ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/))

You are welcome — encouraged — to adapt this course for your own institution,
the same way we adapted ETH's.
