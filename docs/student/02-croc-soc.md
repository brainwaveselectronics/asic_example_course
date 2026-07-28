# The Croc SoC: Your Chip's Foundation

Before you design a peripheral, you need to know the system it plugs into.
This primer walks through Croc — the small RISC-V system-on-chip that hosts
your TDC — from block diagram to memory map to the exact files you will edit.
Everything here refers to the copy of Croc in this repository under `croc/`.

> Croc is developed by ETH Zurich and the University of Bologna as part of the
> PULP project. Hardware and scripts are licensed under the Solderpad Hardware
> License 0.51, software under Apache 2.0. This document describes it; the
> design credit is theirs.

## 1. What is Croc?

Croc is an *educational* SoC: a deliberately small, readable microcontroller
platform whose whole point is that one student can understand — and modify —
every part of it, and then carry that design through an entirely open-source
flow to a manufacturable chip layout. It forgoes configurability for
readability: where an industrial SoC generator has parameters, Croc mostly has
one concrete, well-commented choice.

The essentials:

- **Core:** CVE2, a minimal fork of the **Ibex** RISC-V core, running the
  RV32I instruction set (plus the Zicsr CSR extension used by the software).
- **Interconnect:** OBI (Open Bus Interface) v1.6.0, a simple
  request/response bus — much easier to learn than AXI, and the protocol your
  TDC will speak in [Lab 3](../../labs/lab3-bus-integration.md).
- **Technology:** the flow targets IHP's open-source 130 nm process
  (SG13G2), the same one used for the labs' synthesis and layout work.
- **Proven in silicon:** Croc was taped out in November 2024 as the chip
  **MLEM**, designed and prepared for tapeout by ETH Zurich bachelor students.
  MLEM's core functionality was verified on real silicon in early 2026. The
  exact code state of that tapeout is preserved on the `mlem-tapeout` branch
  of the Croc repository.

So when you extend Croc in these labs, you are not working on a toy that only
lives in simulation — you are working on a platform that has already been
manufactured and measured.

## 2. Architecture at a glance

Croc splits into two halves:

- **`croc_domain`** — the fixed system: core, memory, debug, standard
  peripherals. You read this code; you don't change it.
- **`user_domain`** — an empty, pre-wired slot for *your* design. This is
  where the TDC goes.

```mermaid
flowchart LR
    subgraph croc_domain
        CORE["CVE2 core\n(instr + data ports)"]
        DBG["Debug module\n(JTAG)"]
        XBAR["OBI crossbar"]
        SRAM["SRAM\n2 banks x 2 KiB"]
        subgraph peripherals
            UART["UART"]
            GPIO["GPIO"]
            TIMER["Timer"]
            CLINT["CLINT"]
            SOCCTRL["SoC control"]
            BOOTROM["Boot ROM"]
        end
    end
    subgraph user_domain
        TDC["your design\n(user_tdc)"]
    end
    CORE --> XBAR
    DBG --> XBAR
    XBAR --> SRAM
    XBAR --> peripherals
    XBAR --> TDC
    TDC -- "interrupts" --> CORE
```

**Managers and subordinates.** OBI (and Croc's code) uses *manager* for the
side that issues bus transactions and *subordinate* for the side that answers
them. The crossbar in `rtl/croc_pkg.sv` is sized for **4 managers**: the
core's instruction port, the core's data port, the debug module, and a
(currently unused) manager port from the user domain. Its subordinates are an
error responder, the peripheral subsystem, the user domain, and the SRAM
banks.

**Memory.** Two SRAM banks of 512 × 32-bit words each — **4 KiB total**
(`NumSramBanks = 2`, `SramBankNumWords = 512` in `rtl/croc_pkg.sv`). All your
code, data, and stack live there. Keep that number in mind whenever you write
software.

**Peripherals.** A second address decoder inside the peripheral subsystem
fans out to the standard blocks. The subordinate list, verbatim from the
`croc_pkg.sv` enum: `PeriphError`, `PeriphDebug`, `PeriphBootrom`,
`PeriphClint`, `PeriphSocCtrl`, `PeriphUart`, `PeriphGpio`, `PeriphTimer`,
`PeriphiDMA`. Notes on the less obvious ones:

- **CLINT** — the RISC-V Core-Local Interruptor: machine timer
  (`mtime`/`mtimecmp`) and software interrupts. There is no PLIC; peripheral
  interrupts use the core's 16 *fast* interrupt lines instead (see
  [section 4](#interrupts-from-the-user-domain)).
- **SoC control** — chip ID and a `corestatus` register the software uses to
  signal "program finished" to the testbench.
- **iDMA** — a DMA engine that is present in the source but disabled by
  default (`iDMAEnable = 1'b0` in `croc_pkg.sv`).
- **Debug module** — a standard RISC-V debug module reachable over JTAG. It
  can halt the core and read/write memory, which is exactly how programs get
  loaded (section 5).

**The OBI handshake in three sentences.** A manager presents an address
phase (`req` plus address/write-enable/data) and the subordinate accepts it
with `gnt`. At least one cycle later, the subordinate answers with a
one-cycle `rvalid` carrying read data, an error bit, and the transaction ID
(`aid` echoed back as `rid`) — *every* granted request, including writes,
gets exactly one response. Croc configures OBI with 32-bit addresses and
data and without the optional `rready` response backpressure, so the manager
always accepts the response in the cycle `rvalid` is high. You will implement
the subordinate side of this yourself in
[Lab 3](../../labs/lab3-bus-integration.md).

## 3. Memory map

One flat 32-bit address space, decoded in two levels: the main crossbar
(`CrocAddrMap` in `rtl/croc_pkg.sv`) picks peripherals vs. SRAM vs. user
region, and further decoders subdivide inside. Real addresses from
`rtl/croc_pkg.sv` and the Croc README:

| Start         | End           | Size    | Block                              |
|---------------|---------------|---------|------------------------------------|
| `0x0000_0000` | `0x0004_0000` | 256 KiB | Debug module (JTAG)                |
| `0x0200_0000` | `0x0200_4000` | 16 KiB  | Boot ROM                           |
| `0x0204_0000` | `0x0208_0000` | 256 KiB | CLINT                              |
| `0x0300_0000` | `0x0300_1000` | 4 KiB   | SoC control                        |
| `0x0300_2000` | `0x0300_3000` | 4 KiB   | UART                               |
| `0x0300_5000` | `0x0300_6000` | 4 KiB   | GPIO                               |
| `0x0300_A000` | `0x0300_B000` | 4 KiB   | Timer                              |
| `0x0300_B000` | `0x0300_C000` | 4 KiB   | iDMA (optional, disabled)          |
| `0x1000_0000` | `0x1000_1000` | 4 KiB   | SRAM (bank 0 to `0x1000_0800`, bank 1 after) — also the boot address |
| `0x2000_0000` | `0x8000_0000` | 1.5 GiB | **User domain** (your design)      |

Two named constants in `croc_pkg.sv` matter constantly:

```systemverilog
localparam bit [31:0] UserBaseAddr = get_croc_start_addr(XbarUser);  // 32'h2000_0000
localparam bit [31:0] BootAddr     = get_croc_start_addr(XbarBank0); // 32'h1000_0000
```

- **`BootAddr = 0x1000_0000`** — the core starts fetching at the base of
  SRAM.
- **`UserBaseAddr = 0x2000_0000`** — the base of the user region. The
  crossbar forwards the entire `0x2000_0000`–`0x8000_0000` window
  (`0x6000_0000` bytes = 1.5 GiB of address space) to the user domain;
  what answers inside it is up to you. Per the
  [TDC spec](../../docs/design/tdc-spec.md), the TDC's registers sit at
  `UserBaseAddr` itself.

Two conventions from upstream Croc worth knowing:

- Every new subordinate should occupy a **multiple of 4 KiB**
  (`32'h0000_1000`) of address space — that keeps decoders trivial and the
  map tidy.
- The upstream README suggests reserving `0x2000_0000`–`0x2000_1000` for an
  optional read-only "info ROM" with the project and designer names (MLEM
  did this). In this course the TDC occupies that slot instead, as fixed by
  the [TDC spec](../../docs/design/tdc-spec.md).

Addresses you never decode by hand in software: `sw/config.h` provides them
as macros (`UART_BASE_ADDR` at `0x03002000`, `GPIO_BASE_ADDR` at
`0x03005000`, `USER_ROM_BASE_ADDR` at `0x20000000`, and so on).

## 4. The user domain, in depth

This is your corner of the chip. Two files define it, and they are short
enough to read in one sitting.

### `rtl/user_pkg.sv` — the address rules

The package declares which addresses inside the user window belong to which
subordinate. As shipped, there is exactly one design slot:

```systemverilog
typedef enum bit [4:0] {
  UserError  = 0,
  UserDesign = 1
} user_demux_outputs_e;

localparam croc_pkg::addr_map_rule_t [0:0] UserAddrMap = '{
  '{ idx: UserDesign,
     start_addr: croc_pkg::UserBaseAddr,
     end_addr:   croc_pkg::UserBaseAddr + 32'h1000_0000 }
};
localparam int unsigned NumDemuxSbr = $size(UserAddrMap) + 1; // +1 for the error subordinate
```

So accesses to `0x2000_0000`–`0x3000_0000` go to the `UserDesign` slot;
anything else in the user window falls through to `UserError`. The file's own
comment tells you the convention: place subordinates at 4 KiB boundaries
(`32'hXXXX_X000`). Because `NumDemuxSbr` is computed with `$size`, adding a
second subordinate later is just: extend the enum, add a rule to
`UserAddrMap`, done — the demux scales automatically.

### `rtl/user_domain.sv` — the wiring

The module interface (trimmed to the essentials):

```systemverilog
module user_domain import user_pkg::*; import croc_pkg::*; #(
  parameter int unsigned GpioCount       = 16,
  parameter int unsigned NumExternalIrqs = 4
) (
  input  logic clk_i, ref_clk_i, rst_ni, testmode_i,
  input  sbr_obi_req_t user_sbr_obi_req_i,   // bus requests coming IN to your design
  output sbr_obi_rsp_t user_sbr_obi_rsp_o,   // your responses going back OUT
  output mgr_obi_req_t user_mgr_obi_req_o,   // (optional) your design as a bus manager
  input  mgr_obi_rsp_t user_mgr_obi_rsp_i,
  input  logic [GpioCount-1:0]       gpio_in_sync_i, // synchronized GPIO inputs
  output logic [NumExternalIrqs-1:0] interrupts_o    // interrupts to the core
);
```

Inside, an `addr_decode` instance matches the incoming address against
`UserAddrMap`, and an `obi_demux` fans the single bus port out to one
per-slot request/response pair. The `UserDesign` slot's signals are already
named for you: `user_design_obi_req` and `user_design_obi_rsp`.

The slot is currently filled by a placeholder marked
`// Replace this with your Design`:

```systemverilog
obi_err_sbr #(
  .ObiCfg      ( SbrObiCfg     ),
  .obi_req_t   ( sbr_obi_req_t ),
  .obi_rsp_t   ( sbr_obi_rsp_t ),
  .NumMaxTrans ( 1             ),
  .RspData     ( 32'hBADCAB1E  )
) i_your_design_goes_here ( ... );
```

`obi_err_sbr` is a bus-error responder: any read in the region returns the
value `0xBADCAB1E` with the error bit set. If you ever see `BADCAB1E` in a
debugger or waveform, you now know exactly what happened — something accessed
a user-domain address with nothing behind it.

Also note the two tie-offs near the top: `assign interrupts_o = '0;` (no user
interrupts yet) and `assign user_mgr_obi_req_o = '0;` (the user domain never
initiates bus traffic by default). And notice the free gift:
`gpio_in_sync_i[15:0]` gives you the chip's GPIO inputs already 2-FF
synchronized — usable as event sources for the TDC.

### Interrupts from the user domain

`interrupts_o[3:0]` runs from `user_domain` up through `croc_soc` into the
core, where `croc_domain.sv` splices it after the fixed peripherals:

- fast IRQ 16 — timer, 17 — UART, 18 — GPIO, 19 — iDMA
- fast IRQs **20–23** — `interrupts_o[0]` … `interrupts_o[3]` (yours)

CVE2 maps fast IRQ *i* to RISC-V machine interrupt number 16 + *i*, so your
first user interrupt — the TDC's — is **IRQ 20**. Enabling it from C and
writing the handler is the subject of
[Lab 4](../../labs/lab4-coincidence-irq.md).

### What you actually edit to add a peripheral

For the TDC (details in [Lab 3](../../labs/lab3-bus-integration.md)):

1. Put your RTL files in `rtl/user_domain/` — the directory exists as an
   empty placeholder in the tree, waiting for you.
2. In `rtl/user_domain.sv`, replace the `i_your_design_goes_here` instance
   with your module, connected to `user_design_obi_req` /
   `user_design_obi_rsp`, and drive `interrupts_o[0]` from your IRQ line
   instead of `'0`.
3. Only if you add *more than one* subordinate: extend the enum and
   `UserAddrMap` in `rtl/user_pkg.sv`.
4. Register the new files with the build system and regenerate the file
   lists (section 6).

That's the complete integration surface. Nothing in `croc_domain` changes.

## 5. How software runs

### Boot: JTAG only

Croc has exactly one boot path: **JTAG**. There is no flash and no boot
switch. A JTAG host — the Verilator testbench in simulation, a debug probe on
real silicon — talks to the RISC-V debug module, halts the core, writes your
program image into SRAM, and starts execution at `BootAddr = 0x1000_0000`.

In simulation this is automated: the testbench `rtl/test/tb_croc_soc.sv`
takes a `+binary=<file>.hex` plusarg and loads it over (simulated) JTAG via
the verification IP in `rtl/test/croc_vip.sv`. That is what runs when you do:

```sh
cd sw && make all
cd ../verilator && ./run_verilator.sh --build --run ../sw/bin/helloworld.hex
```

You will do exactly this in [Lab 1](../../labs/lab1-environment.md).

A few boot-adjacent facts that will save you confusion later:

- The **boot ROM** (`0x0200_0000`) is not where your program lives — it
  holds trap-handling glue. The core's `mtvec` points at a boot ROM trap
  handler, which reads `mcause` and dispatches through two function pointers
  stored at the start of SRAM.
- The **SRAM vector table** is built by `sw/crt0.S`: word 0 at
  `0x1000_0000` is a `jal x0, _start` (the boot jump), word 1 is the pointer
  to `croc_exception_handler`, word 2 the pointer to
  `croc_interrupt_handler`. Both handlers are *weak* C symbols — define your
  own `void croc_interrupt_handler(uint32_t cause)` and it wins. That is the
  whole interrupt-handler registration mechanism.
- End of program: returning from `main` lands in boot ROM code that reports
  the exit through the SoC-control `corestatus` register, which the
  testbench watches to end the simulation.

### `sw/` layout and the build

```
sw/
├── Makefile        # builds everything below, zero edits needed
├── config.h        # base addresses, IRQ numbers, TB clock/baud
├── crt0.S          # startup + vector table
├── link.ld         # linker script (see below)
├── helloworld.c    # the classic
├── lib/
│   ├── inc/        # headers: util.h, uart.h, gpio.h, clint.h, ...
│   └── src/        # drivers: uart.c, gpio.c, clint.c, ...
└── test/           # one .c per peripheral test (test_uart.c, ...)
```

The Makefile auto-discovers programs: **every** `.c` file in `sw/` (except
startup code) and in `sw/test/` becomes its own executable, linked against
everything in `lib/src/`. `make all` produces, per program, `bin/<name>.elf`,
a disassembly `bin/<name>.dump`, and `bin/<name>.hex` (Verilog hex format via
`objcopy -O verilog` — the format the testbench's JTAG loader expects). So
adding a TDC test is just: drop `test_tdc.c` into `sw/test/`, add
`lib/src/tdc.c` + `lib/inc/tdc.h` for the driver, run `make all`. No
Makefile edits.

The toolchain is `riscv64-unknown-elf-gcc` building for
`-march=rv32i_zicsr -mabi=ilp32`, freestanding (`-nostdlib -ffreestanding`)
— there is no libc; `printf` comes from Croc's own tiny `lib/src/print.c`.

### The linker script and the 4 KiB budget

`sw/link.ld` declares a single memory region:

```
SRAM (rwxail) : ORIGIN = 0x10000000, LENGTH = 4K
```

Code, data, *and* the stack (which starts at the top, `0x1000_1000`, and
grows down) all share those 4 KiB. `printf` fits — `helloworld` proves it —
but be deliberate: no large arrays, no deep recursion, and check the `.dump`
file size when in doubt.

### Talking to hardware: MMIO in C

There are no special instructions for peripheral access — a register is just
a memory address. `sw/lib/inc/util.h` provides the two helpers everything
else is built on:

```c
static inline volatile uint32_t *reg32(const unsigned int base, int offs) {
    return (volatile uint32_t *)(base + offs);
}
// reg8() is the same idea for byte-wide registers
```

`volatile` tells the compiler every access matters — it must not cache,
reorder, or delete them. The GPIO driver shows the resulting idiom in one
line: `*reg32(GPIO_BASE_ADDR, GPIO_OUT_REG_OFFSET) = value;`.

Here is the pattern in the real UART driver (`sw/lib/src/uart.c`,
condensed) — poll a status register, then write a data register:

```c
static inline int __uart_write_ready() {
    return *reg8(UART_BASE_ADDR, UART_LINE_STATUS_REG_OFFSET)
           & (1 << UART_LINE_STATUS_THR_EMPTY_BIT);
}

void uart_write(uint8_t byte) {
    while (!__uart_write_ready())
        ;
    *reg8(UART_BASE_ADDR, UART_THR_REG_OFFSET) = byte;
}
```

Your TDC driver in [Lab 3](../../labs/lab3-bus-integration.md) will look exactly
like this, with `reg32`, a base of `0x2000_0000`, and the offsets from the
[TDC spec](../../docs/design/tdc-spec.md):

```c
#define TDC_BASE_ADDR 0x20000000  // croc_pkg::UserBaseAddr

uint32_t tdc_pop_event() {
    return *reg32(TDC_BASE_ADDR, TDC_FIFO_DATA_REG_OFFSET);  // read pops one FIFO entry
}
```

For simulation-related constants, `sw/config.h` sets `TB_FREQUENCY` to
20 MHz and `TB_BAUDRATE` to 115200 — so one clock cycle, and therefore one
coarse TDC timestamp tick in simulation, is 50 ns.

## 6. How the build knows about your files: Bender

The RTL is spread over many directories with strict compile-order
requirements (packages before the modules that import them). Croc uses
**Bender**, PULP's dependency and source-list manager, to keep that under
control. The key file is `Bender.yml` in the Croc root: it lists every source
file, in order, optionally guarded by *targets* (tags such as `ihp13` for
technology-specific cells, `verilator`/`simulation` for testbench files,
`synthesis` for the ASIC flow).

`Bender.yml` has two clearly marked insertion points for your files:

1. Near the packages (after `croc_pkg.sv`, `user_pkg.sv`):
   `# add your design files containing anything but modules (packages) here`
   — e.g. `rtl/user_domain/tdc_pkg.sv`.
2. After `rtl/user_domain.sv` inside the RTL file group:
   `# add your design files with modules here`
   — e.g. `rtl/user_domain/user_tdc.sv`.

The flows don't read `Bender.yml` directly — each generates a flattened
*file list* from it. **After every `Bender.yml` edit, regenerate both:**

```sh
cd yosys     && ./run_synthesis.sh --flist   # writes src/croc.flist (targets: asic, ihp13, ...)
cd ../verilator && ./run_verilator.sh --flist   # writes croc.f      (targets: verilator, ...)
```

Note that `./run_verilator.sh --build` does *not* regenerate the file list on
its own — forgetting `--flist` after adding a file is the classic
"my module doesn't exist" build error.

Two more Bender facts, for orientation only: `Bender.local` pins all external
IPs (the OBI library, CVE2, `common_cells`, …) to *vendored* copies inside
`rtl/`, so builds are reproducible offline and you can read every dependency's
source right in the tree. And `bender update` regenerates `Bender.lock` —
upstream's warning applies: that is "the same as modifying RTL", so retest
afterwards.

## 7. Repo tour: directories → flow stages

Each top-level directory of `croc/` maps onto a stage of the RTL-to-GDS flow
you'll walk in the labs:

| Directory     | Flow stage | What's inside | Lab |
|---------------|------------|---------------|-----|
| `rtl/`        | Design entry | All SystemVerilog: `croc_pkg.sv`, `croc_soc.sv`, `user_domain.sv`, one subdirectory per IP (`cve2/`, `obi/`, `gpio/`, …), testbench in `rtl/test/`, your files in `rtl/user_domain/` | [Lab 2](../../labs/lab2-rtl-warmup.md), [Lab 3](../../labs/lab3-bus-integration.md) |
| `sw/`         | Software | Bare-metal programs, drivers, linker script (section 5) | [Lab 3](../../labs/lab3-bus-integration.md), [Lab 4](../../labs/lab4-coincidence-irq.md) |
| `verilator/`  | Simulation | `run_verilator.sh` — build and run the open-source full-SoC simulation | [Lab 1](../../labs/lab1-environment.md) onwards |
| `vsim/`       | Simulation (alt.) | Same flow for Questa/ModelSim, if you have a license — optional | — |
| `yosys/`      | Synthesis | `run_synthesis.sh` — RTL → gate-level netlist (`out/croc_yosys.v`), area/timing reports | [Lab 5](../../labs/lab5-synthesis-pnr.md) |
| `openroad/`   | Place & route | `run_backend.sh` — floorplan, placement, clock tree, routing, in numbered stages `01`–`05` | [Lab 5](../../labs/lab5-synthesis-pnr.md) |
| `klayout/`    | GDS finishing | `run_finishing.sh` — merge the routed design into final GDS layout, seal ring, metal fill | [Lab 6](../../labs/lab6-signoff-tapeout.md) |
| `ihp13/`      | Technology | IHP SG13G2 PDK (as a git submodule under `ihp13/pdk/`), technology cell wrappers, bondpads | Labs 5–6 |
| `xilinx/`     | FPGA port | Croc on a Digilent Genesys2 board — not used in this course | — |
| `scripts/`    | Environment | Container start scripts (`start_linux.sh`, `start_vnc.sh`), lint/format checks | [Lab 1](../../labs/lab1-environment.md) |
| `Bender.yml`, `Bender.lock`, `Bender.local` | Build bookkeeping | Source lists and dependency pins (section 6) | Lab 3 onwards |

The tool versions are pinned by the course container
(`hpretl/iic-osic-tools:2025.12` — per the Croc README, the only officially
supported version); [Lab 1](../../labs/lab1-environment.md) sets it up.

## Where to go next

- [Lab 1](../../labs/lab1-environment.md) — get the container running and see
  `helloworld` print over the simulated UART.
- [TDC spec](../../docs/design/tdc-spec.md) — the canonical register map and
  behavior of the peripheral you will build into the user domain.
- `docs/student/04-tdc-theory.md` — why a PET scanner needs a TDC in the
  first place.

---

*Croc: Copyright ETH Zurich and University of Bologna, Solderpad Hardware
License 0.51 (hardware and scripts) / Apache 2.0 (software). Code excerpts
above are quoted from the Croc sources under those licenses. This document is
original course material of the OST Rapperswil lab series.*
