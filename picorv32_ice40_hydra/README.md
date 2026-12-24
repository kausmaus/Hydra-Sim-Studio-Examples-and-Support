# PicoRV32 on iCE40 cells in Hydra Pro

This folder simulates the [PicoRV32](https://github.com/YosysHQ/picorv32) RISC-V CPU after
synthesis for a Lattice iCE40 HX FPGA. [Yosys](https://github.com/YosysHQ/yosys) turned
`picorv32.v` into 2,520 iCE40 cells: lookup tables, carry cells, flip-flops and block RAMs.
Hydra Pro runs that netlist with Yosys's own Verilog models of the cells, including their
delays and setup checks. Its gate-level engine is not part of Hydra Sim Studio, the VS Code extension.

A small program, `hello.S`, prints `hello world` and ends the test after 338 clock cycles.
`hydra.yaml` records two regions: the release of reset, and the start of `hello.S` until it prints `h`.

> **The cell delays are on, so this is slow**: about 3 minutes until the reset region opens, then
> a few minutes for each window of the program.
> For a faster run, see [Turning the delays off](#turning-the-delays-off).

## Contents

```
picorv32_ice40_hydra/
├── README.md               this file
├── Makefile                synthesis and test program
├── hydra.yaml              the Hydra configuration
├── testbench.v             top module "testbench": AXI memory, console, program loader
├── netlist/
│   ├── picorv32_ice40.v    the netlist (generated)
│   └── cells.txt           Yosys's cell count for each module (generated)
├── cells/
│   └── ice40_cells.v       models of the 8 cell types the netlist uses, with delays (generated)
├── firmware/
│   ├── hello.S             the test program
│   ├── hello.hex           the same, as $readmemh data (generated)
│   └── makehex.py          converts the program to hello.hex
├── picorv32.v              the RTL: input to synthesis, not simulated here
├── synth.ys                the Yosys script
├── used_cells.py           copies the used models out of Yosys's ice40/cells_sim.v
└── COPYING                 PicoRV32 licence (ISC)
```

The generated files are included, so you can simulate without Yosys or a RISC-V compiler.

## The cells

| Cell | Count | What it is |
|---|---|---|
| `SB_LUT4` | 1767 | 4-input lookup table |
| `SB_CARRY` | 248 | carry logic for adders and comparisons |
| `SB_DFFE` | 216 | flip-flop with enable |
| `SB_DFFESR` | 145 | flip-flop with enable and synchronous reset |
| `SB_DFF` | 131 | flip-flop |
| `SB_DFFSR` | 5 | flip-flop with synchronous reset |
| `SB_DFFESS` | 4 | flip-flop with enable and synchronous set |
| `SB_RAM40_4K` | 4 | 4 Kbit block RAM: the CPU's registers |

This is a small PicoRV32: compressed instructions, but no multiplier, divider, interrupts,
trace or counters. To change that, edit `synth.ys` and run `make synth`.

## Run it

Hydra Pro is available on request only, through [hydrasim.ai](https://hydrasim.ai). You need about
2.4 GB of free memory and a Hydra Pro version with these three features:

- **4-state simulation**
- **Gate-level timing**, which runs the cell delays and setup checks
- **Selective Recording**, which provides `record_regions` and `record_hierarchy`

1. Open this folder in Hydra Pro.
2. Run **Hydra: Run Simulation** from the Command Palette. Keep the computer plugged in and awake.
3. Zoom in to a few hundred picoseconds after a rising clock edge. Flip-flop outputs change after
   the edge, and the logic they drive changes later still.

### What is recorded

| Region | Time (ns) | What happens |
|---|---|---|
| 1. Reset | 980 to 1010 | `resetn` goes high at 1000 |
| 2. `hello.S`, up to `h` | 1015 to 1295 | first instruction fetched at 1020, `h` stored to the console at about 1280 and printed at about 1285 |

Step Forward at the end of the reset region goes to the first instruction. The program region is
simulated one window at a time, when you step into the next one. You can also enter a time from the
table in the time box, but Hydra first simulates and records every window up to it.

To record all of `hello.S`, until `ebreak` raises `trap` at 4370 ns, use the second `record_end` line
in `hydra.yaml`, which is commented out, instead of the first. The other characters are then printed
at these times:

| Printed | Time (ns) | | Printed | Time (ns) |
|---|---|---|---|---|
| `h` | 1285 | | `w` | 2725 |
| `e` | 1525 | | `o` | 2965 |
| `l` | 1765 | | `r` | 3205 |
| `l` | 2005 | | `l` | 3445 |
| `o` | 2245 | | `d` | 3685 |
| space | 2485 | | newline | 3925 |

`record_hierarchy` records only the CPU, `top.uut.picorv32_core`, with all of its cells. The
testbench's own signals, the AXI memory and the AXI adapter are left out, so `resetn` and `trap`
appear as `top.uut.picorv32_core.resetn` and `top.uut.picorv32_core.trap`.

The core holds most of the design's signals, so the tracks stay large: up to about 500 MB for each
window, and an estimated 5 to 13 GB for the region up to `h`. Check the free disk space first.

For a much smaller recording, list single signals of the core instead and set
`max_sim_cycles: 2500`. With 31 entries, measured on an 8 GB Mac with the delays on:

| | Time | Disk |
|---|---|---|
| Reset region | 2.6 minutes | 185 MB |
| Each window of `hello.S` (about 90 ns) | about 3.7 minutes | 125 MB |
| `hello.S` up to `h` (estimate, 4 windows) | about 12 minutes | 500 MB |
| All of `hello.S` (estimate, about 39 windows) | about 2.5 hours | 5 GB |

A recorded run opens again in about a second. A changed list means a new recording.

The run stops at 1295 ns, long before the testbench reports its result at 4480 ns. To see
`ALL TESTS PASSED.` in the simulation console, turn the delays off and change the last
`record_end` to `4490ns`.

### Turning the delays off

In `hydra.yaml`, comment out `TIMING: true`. The gate-level engine is then not needed, and
simulating all of `hello.S` takes about a minute.

### In Hydra Sim Studio

[Hydra Sim Studio](https://hydrasim.ai), the VS Code extension, does not include the gate-level
engine, so it can only run this test case without delays. Besides turning the delays off as above,
remove `record_regions` and `record_hierarchy`, which need the Selective Recording add-on. Then give
`record_start` and `record_end` one time each, and set `max_sim_cycles: 2`. Every signal is then
recorded: a window covers 5 ns and takes about 80 MB on disk, so keep the range short.

## Cell delays

The models carry delays in picoseconds, measured by
[Project IceStorm](https://github.com/YosysHQ/icestorm). For the HX family, for example:

| Path | Rise | Fall |
|---|---|---|
| `SB_LUT4`: `I0` to `O` | 449 | 386 |
| `SB_LUT4`: `I3` to `O` | 316 | 288 |
| `SB_CARRY`: `CI` to `CO` | 126 | 105 |
| Flip-flop: clock to `Q` | 540 | 540 |

The flip-flops also have setup checks. These are cell delays only. The wiring between cells,
often a large part of the total on an FPGA, is known only after place and route. By Yosys's
estimate the longest path through the cells is 6.65 ns, inside the 10 ns clock.

Use 4-state simulation: in 2-state mode Hydra gets the delays of some lookup tables wrong.

With delays, every distinct picosecond at which a cell switches counts as a cycle. That is why
`max_sim_cycles` is 300: with 2, a window would be only a few ps long.

### Keep one time unit

The cell models are written in ps, so `testbench.v` is too (`#5000` is half of the 10 ns clock).
Hydra uses one time unit for the whole design: with a testbench in ns the clock would be 1,000
times too fast.

## Rebuild the netlist

You need Yosys (`brew install yosys`, or your Linux distribution's `yosys` package).

```bash
make synth
```

`make clean` removes the generated files, and `make clean-core` removes Hydra's recording. The
counts in this file are not updated by `make`.

To change the test program, edit `firmware/hello.S` and run `make firmware`. This needs a RISC-V
GCC (`brew install riscv64-elf-gcc`).
