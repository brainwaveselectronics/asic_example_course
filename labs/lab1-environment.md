# Lab 1 — Environment & First Simulation

Part of the [TDC lab series](README.md). Next: [Lab 2 — RTL warm-up](lab2-rtl-warmup.md).

## Goal

Bring up the complete open-source EDA environment in Docker and prove it works
by building the Croc SoC's `helloworld` program and running it on a
full-system Verilator simulation. At the end you have a known-good baseline:
every later lab starts from exactly this setup.

## Prerequisites

- A computer running Linux, macOS, or Windows with **Docker** installed
  (Docker Engine + the compose plugin on Linux, Docker Desktop otherwise).
- At least **20 GB of free disk space** — the container image is about 4.5 GB
  compressed and unpacks to considerably more.
- `git` installed on the host.
- No EDA knowledge required. This lab is deliberately mechanical; the
  understanding comes from the checkpoint questions.

## Background reading

- [Croc README](../croc/README.md) — sections *Requirements*, *Getting
  started: Simulation*, and *Architecture*. Read at least these before
  starting.
- [TDC spec](../docs/design/tdc-spec.md) — skim the overview so you know
  where the series is heading.
- IIC-OSIC-TOOLS container: <https://github.com/iic-jku/IIC-OSIC-TOOLS>.

## Tasks

### 1. Get the repository and its submodules

Clone this repository, then initialize the `croc` submodule and, inside it,
the IHP PDK submodule:

```sh
git clone <this-repo-url> rappersvil_asic
cd rappersvil_asic
git submodule update --init croc
cd croc
git submodule update --init ihp13/pdk
```

The PDK submodule (`ihp13/pdk`, the IHP-Open-PDK) is required — the flow
scripts locate the technology files through it.

### 2. Start the container

All builds run *inside* the Docker container, which mounts the `croc`
directory at `/fosic/designs/croc`. From the `croc` directory:

```sh
# Linux (X11 GUI forwarding):
./scripts/start_linux.sh

# Linux/macOS via VNC instead:
./scripts/start_vnc.sh
# then connect a VNC client to localhost:5901, or open http://localhost
# in a browser; the VNC password is abc123

# Windows:
scripts\start_vnc.bat
```

The first start pulls the pinned image `hpretl/iic-osic-tools:2025.12`
(~4.5 GB) — plan for a coffee break. You should end up in a shell at
`/fosic/designs/croc`. Sanity-check the tools:

```sh
verilator --version
yosys --version
```

> Note: files *outside* the `croc` directory (like these lab sheets) are not
> visible inside the container. Everything you build lives under `croc/`.

### 3. Build the bare-metal software

Inside the container:

```sh
cd sw
make all
```

This compiles every C program in `sw/` and `sw/test/` with the RISC-V GCC
toolchain and produces, per program, `bin/<name>.elf`, a disassembly
`bin/<name>.dump`, and `bin/<name>.hex` (the format the testbench loads).
Confirm `bin/helloworld.hex` exists.

### 4. Build the Verilator simulation model

```sh
cd ../verilator
./run_verilator.sh --build
```

Verilator compiles the entire SoC RTL (file list `croc.f`, which is checked
in) into a fast C++ simulator binary `obj_dir/Vtb_croc_soc`. The build log is
written to `croc_build.log`. This takes a few minutes.

### 5. Run helloworld

```sh
./run_verilator.sh --run ../sw/bin/helloworld.hex
```

The testbench loads the hex file into the SoC's SRAM **over JTAG** (the only
boot path Croc has), releases the core, and prints the UART output. The run
log is saved to `croc.log`. Success looks like:

```
Hello World from Croc!
```

You can also combine steps: `./run_verilator.sh --build --run ../sw/bin/helloworld.hex`.

### 6. Explore the platform

With the simulation working, spend 30 minutes reading — this pays off in every
later lab:

1. [`croc/rtl/croc_pkg.sv`](../croc/rtl/croc_pkg.sv) — find the SoC address
   map (`CrocAddrMap`). Note `UserBaseAddr = 32'h2000_0000`: that is where
   your TDC will live, and `BootAddr = 32'h1000_0000` (start of the 4 KiB
   SRAM).
2. [`croc/sw/config.h`](../croc/sw/config.h) — the same addresses as seen from
   C, plus `TB_FREQUENCY 20000000`: the simulated system clock is 20 MHz.
3. [`croc/rtl/test/tb_croc_soc.sv`](../croc/rtl/test/tb_croc_soc.sv) — the
   testbench. Find where it loads the binary and where UART output comes from.
4. *(Optional)* Waveforms: dumping is gated by the `TRACE_WAVE` macro in the
   testbench. Add `-DTRACE_WAVE` to the `verilator` flags in
   `verilator/run_verilator.sh`, rebuild, and rerun — you get `croc.fst`,
   which you can open with a waveform viewer (e.g. GTKWave) in the container.

## Deliverables

- [ ] `croc.log` (or a copy) showing `Hello World from Croc!`.
- [ ] A short environment note in your lab report: host OS, Docker version,
      container start script you used.
- [ ] Written answers (2–3 sentences each) locating: the user-domain base
      address in `croc_pkg.sv`, and the line in `sw/config.h` giving the
      simulation clock frequency.

## Checkpoint questions

1. The container image is pinned to version `2025.12` instead of `latest`.
   What could go wrong in a course (or a company) if it weren't?
2. Trace the path of the string `"Hello World from Croc!"` from the C source
   to your terminal. Which hardware blocks and which testbench components does
   it pass through?
3. How does the program get into the SoC's memory in simulation, and why does
   Croc boot *only* via JTAG? What would a standalone product need instead?
4. The simulation clock is 20 MHz, but the ASIC will be constrained to
   100 MHz in Lab 5. Why is it acceptable for these to differ in functional
   simulation?
5. Croc's SRAM is 4 KiB in total. What does that imply for the C programs you
   will write in Labs 3 and 4?

## Common pitfalls

- **Forgotten PDK submodule.** If `ihp13/pdk` is empty, the flow scripts
  can't find the technology files. Run `git submodule update --init ihp13/pdk`
  inside `croc/`.
- **`git submodule update --init --recursive` fails on `artistic`.** That
  optional submodule uses an SSH URL; without GitHub SSH keys the clone fails.
  You don't need it — initialize only `croc` and `ihp13/pdk` as shown above.
- **Docker permission errors on Linux** (`permission denied … docker.sock`):
  your user is not in the `docker` group. Fix that (and re-login) rather than
  running everything as root.
- **Docker Hub pull rate limits.** Anonymous pulls are limited; if the pull
  fails with a rate-limit message, `docker login` with a free account and
  retry.
- **Running scripts from the wrong directory.** All `run_*.sh` scripts are
  meant to be started from their own directory (`verilator/`, `yosys/`, …), as
  in the commands above.
- **Editing RTL and wondering why nothing changed.** `--run` does not
  rebuild. Rerun `--build` after RTL changes; regenerate the file list
  (`--flist`) only when the *set of files* changes (that starts in Lab 3).
