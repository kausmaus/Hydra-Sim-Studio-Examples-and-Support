# picorv32 firmware test in Hydra Sim Studio

This folder runs the [PicoRV32](https://github.com/YosysHQ/picorv32) RISC-V CPU's
firmware test in the Hydra Sim Studio VS Code extension. The testbench loads
`firmware/firmware.hex` into its memory. The CPU boots it, prints `hello world`,
runs the RISC-V instruction tests (`lui..OK`, `auipc..OK`, …), the multiply/divide
self-test and a prime sieve, and ends with `ALL TESTS PASSED.`

The whole test takes about 4.75 ms of simulated time. Recording all of it would
need far more disk than is practical. So `hydra.yaml` simulates from t = 0 but
records only 93–124 µs. That stretch starts just after `hello world` and covers the
first instruction tests.

## Contents

```
picorv32_hydra/
├── README.md          this file
├── Makefile           builds the firmware; opens the folder in VS Code
├── hydra.yaml         the Hydra configuration: sources, defines, plusargs, record range
├── picorv32.v         the CPU (with its PCPI multiplier/divider)
├── testbench.v        top module "testbench": AXI memory, console, firmware loader
├── COPYING            PicoRV32 licence (ISC)
├── firmware/          the firmware the CPU runs
│   ├── start.S        reset vector, IRQ handler, calls each instruction test
│   ├── custom_ops.S   PicoRV32's custom IRQ instructions
│   ├── firmware.h     shared declarations
│   ├── hello.c        prints "hello world"
│   ├── print.c        console output (stores to 0x10000000, which testbench.v prints)
│   ├── irq.c          interrupt handler
│   ├── multest.c      multiply/divide self-test
│   ├── sieve.c        prime sieve with a checksum
│   ├── stats.c        cycle and instruction counters
│   ├── sections.lds   linker script (96 KB for code and data, of the 128 KB memory)
│   ├── makehex.py     turns firmware.bin into firmware.hex for $readmemh
│   └── README
└── tests/             RISC-V instruction tests (add.S … xori.S), linked into the firmware
    ├── riscv_test.h, test_macros.h
    ├── LICENSE
    └── README
```

Files created by the build and the simulation, all safe to delete:

| File | Made by | Removed by |
|---|---|---|
| `firmware/*.o`, `tests/*.o`, `firmware/firmware.{elf,bin,map,hex}` | `make` | `make clean` |
| `hydra.core/` | the simulation: one `.score` + `.track` per window | `make clean-core` |
| `hydra.db` | the compile: design structure only | `make clean-core` |
| `hydra_sim_console.txt` | the simulation's `$display` / `$write` output | `make clean-core` |

## Install the tools

You need:
- a RISC-V GCC that can build 32-bit (`rv32i`/`ilp32`) code;
- GNU make, bash and Python 3;
- VS Code with the Hydra Sim Studio extension.

The Makefile uses `riscv64-elf-gcc` by default. A toolchain with another name works too: pass its prefix as `TOOLCHAIN_PREFIX`.

### macOS

```bash
xcode-select --install
```
```bash
brew install riscv64-elf-gcc
```

The first command installs make and Python 3 if you don't already have them. The second installs Homebrew's RISC-V GCC, which comes with binutils and the 32-bit libraries. The Makefile's default prefix, `riscv64-elf-`, matches it.

### Linux

**Debian / Ubuntu:**
```bash
sudo apt install make python3 gcc-riscv64-unknown-elf
```
Then build with:
```bash
make TOOLCHAIN_PREFIX=riscv64-unknown-elf-
```

**Arch:**
```bash
sudo pacman -S make python riscv64-elf-gcc riscv64-elf-binutils
```
Arch's prefix is `riscv64-elf-`, the Makefile's default.

**Any distribution:** use the prebuilt
[xPack RISC-V GCC](https://xpack-dev-tools.github.io/riscv-none-elf-gcc-xpack/).
Unpack it, add its `bin` folder to `PATH`, then build with:
```bash
make TOOLCHAIN_PREFIX=riscv-none-elf-
```

### Windows

Use the MSYS2 shell or Git Bash, so that `make` and `bash` are available.

1. Install [MSYS2](https://www.msys2.org/). In its UCRT64 shell, run:
   ```bash
   pacman -S make python
   ```
2. Install the [xPack RISC-V GCC](https://xpack-dev-tools.github.io/riscv-none-elf-gcc-xpack/) for Windows. Unpack it and add its `bin` folder to `PATH`.
3. Build with:
   ```bash
   make TOOLCHAIN_PREFIX=riscv-none-elf-
   ```
4. For `make vscode`, VS Code's `code` command must be on `PATH`. The VS Code installer offers to add it.

### Older toolchains

GCC and binutils releases from 2022 to 2024 may reject the firmware's
`csrr`/`rdcycle` instructions under plain `rv32i`. If the build stops with
"unrecognized opcode", add the Zicsr extension:
```bash
make ISA_EXT=_zicsr
```

### VS Code

Install VS Code and the Hydra Sim Studio extension, either from the Marketplace or from a `.vsix` file:

```bash
code --install-extension Hydra-Sim-Studio-<version>.vsix
```

The record range (`record_start` / `record_end`) needs an extension build that includes it.

## Run it

```bash
make vscode
```

This builds `firmware/firmware.hex` and opens this folder in VS Code. Then:

1. Run **Hydra: Run Simulation** from the Command Palette. The extension reads
   `hydra.yaml` and compiles both sources. It simulates from t = 0 to 93 µs
   without recording, which takes about 16 s, then records the first window and
   opens the waveform at 93 µs.
2. Step, seek or run **Hydra: Run Next Simulation Window** to go further.
   VS Code simulates one window at a time (`max_sim_cycles: 250`, about 0.75 µs).
   The run stops at `record_end` (124 µs).
3. The firmware's output appears in the **Hydra Simulation** output channel and
   in `hydra_sim_console.txt`. Both grow as more windows are simulated:

   ```
   hello world
   lui..OK
   auipc..OK
   j..OK
   jal..OK
   jalr..OK
   beq..OK
   bne..OK
   ```

   `hello world` comes from the unrecorded part of the run, before 93 µs. The
   recording covers the seven tests that finish by 124 µs, `lui` through `bne`
   (`bne..OK` at 123.7 µs).

With all of 93–124 µs simulated, `hydra.core` holds about 41 windows, about 800 MB.

### When the firmware prints what

Measured with every console line time-stamped:

| Stretch of the firmware | Simulated time |
|---|---|
| Boot, then `hello world` | 0 – 93.1 µs |
| The 45 instruction tests (`lui` … `simple`) | 93.1 – 853.7 µs |
| Prime sieve and checksum | 853.7 – 1,552.7 µs |
| Multiply/divide self-test | 1,552.7 – 4,326.9 µs |
| Counters, register dump, `ALL TESTS PASSED.` | 4,326.9 – 4,747.1 µs |

Recording all 45 tests (93–854 µs) would take about 17 GB of `hydra.core`.

Reopening the folder later resumes from `hydra.core` without simulating again,
as long as the sources and `hydra.yaml` options haven't changed.

## Makefile targets

| Target | What it does |
|---|---|
| `make` | builds `firmware/firmware.hex` |
| `make vscode` | builds the firmware, then runs `code .` |
| `make clean` | removes the firmware build |
| `make clean-core` | removes `hydra.core`, `hydra.db` and `hydra_sim_console.txt`, so the next run starts from t = 0 |

| Variable | Default | Use |
|---|---|---|
| `TOOLCHAIN_PREFIX` | `riscv64-elf-` | the RISC-V GCC's prefix (`riscv64-unknown-elf-`, `riscv-none-elf-`, …) |
| `ISA_EXT` | *(empty)* | `_zicsr` for older toolchains |
| `COMPRESSED_ISA` | `C` | empty for a firmware without compressed instructions; also remove `COMPRESSED_ISA` from `defines:` in `hydra.yaml` |
| `CODE` | `code` | the VS Code command (for example `code-insiders`) |

## hydra.yaml settings

| Key | Value | Why |
|---|---|---|
| `sources` | `testbench.v`, `picorv32.v` | the design |
| `working_hierarchy` | `testbench` | the top module |
| `defines` | `COMPRESSED_ISA` | the CPU decodes compressed instructions, matching the firmware |
| `plusargs` | `firmware=firmware/firmware.hex` | read by `$value$plusargs` in `testbench.v`; `vcd`, `trace`, `noerror` and `verbose` are listed commented out |
| `record_start` | `93us` | nothing is recorded before it |
| `record_end` | `124us` | recording, and the simulation, stop here |
| `start_time` | `93 us` | where the waveform opens; a value before `record_start` is raised to it, with a warning |
| `max_sim_time` | `0` | no other time limit |
| `max_sim_cycles` | `250` | clock cycles per `hydra.core` window; see below |

To record a different stretch, change `record_start` and `record_end`. Without
`record_end`, recording continues until the simulation ends. Recording is
roughly 23 MB and 2 s of real time per µs of simulated time; simulating
before `record_start` takes about 0.2 s per µs.

### Choosing max_sim_cycles

Timed for 93–120 µs with the extension's `hydra.node` (simulate from t = 0, then
run every window to the end):

| `max_sim_cycles` | Windows | First window shown | Whole range | Peak memory | `hydra.core` |
|---|---|---|---|---|---|
| **250** | 36 | **15.9 s** | **83.1 s** | **282 MB** | 694 MB |
| 500 | 18 | 17.6 s | 83.3 s | 592 MB | 642 MB |
| 1000 | 9 | 21.3 s | 85.4 s | 767 MB | 617 MB |
| 2000 | 5 | 27.2 s | 85.7 s | 958 MB | 606 MB |

The total time hardly depends on the window size. Smaller windows open the
waveform sooner and use far less memory, at the cost of a little more disk.

Changing these keys, or the sources, makes the next run start again from t = 0.
