# UVM on the gate-level PicoRV32, with cell delays

This folder joins two things:

- **A UVM bench:** sequences write the CPU's program, and a reference model checks every result.
- **The CPU as a netlist** of Lattice iCE40 cells, with their delays in ps, as in
  [`../picorv32_ice40_hydra`](../picorv32_ice40_hydra).

The article [Triaging gate-level and UVM failures together](../articles/picorv32-uvm-gate-triage/article.md)
debugs its two failing cases.

UVM drives and checks a CPU made of 3,363 cells, whose outputs change some time *after* the clock
edge. The bench also checks that timing: a test fails if the netlist is too slow for the clock, even
if the program still gives the right answers.

## Run it

It needs Hydra Pro: gate-level simulation, Selective Recording, SystemVerilog and 4-state simulation.

- **In VS Code:** `make vscode`, then **Hydra: Run Simulation**. Pick the test under `plusargs:` in
  `hydra.yaml`.
- **On the command line,** if you have the `hydra` command-line simulator: `make sim-all`, or one
  test: `make sim TEST=gate_irq_test`. This records nothing and takes about half a minute a test.

The netlist, cell models and programs are included: you need Yosys or a RISC-V GCC only to change them.

## The tests

| Test | What runs | Passes when |
|---|---|---|
| `gate_instr_stream_test` (default) | 87 instructions, each a UVM sequence item: clear the registers, print `HI`, `5 + 7`, 10 random instructions, store every register | All 122 trace records and 34 stores match the reference model |
| `gate_hello_test` | `firmware/hello.hex` | The console reads `hello world` |
| `gate_irq_test` | `firmware/irq.hex`, while UVM pulses `irq[4]` or `irq[5]` three times | The console reads `irq!!!`, and the CPU entered its handler three times |

Each also needs the pass magic (123456789 stored to `0x20000000`) and no timing error.

## What "timing aware" means here

**The bench behaves like a neighbouring chip.** A bench for RTL can drive on the falling clock edge. Here
the drivers use clocking blocks: they sample 1 ps before the rising edge, and the CPU's inputs change 1 ns
after it (`GATE_IN_DELAY_PS`).

**`timing_monitor` checks the CPU from outside.** For each group of outputs, it measures the time from the clock
edge to the last change. It reports the worst case, and an error if less than 500 ps
(`+output_setup_ps`) is left before the next edge:

```
[TIMING] AXI valid/ready   settle at most  1460 ps after the clock edge (slack  8040 ps), ...
[TIMING] trace, trap, eoi  settle at most   540 ps after the clock edge (slack  8960 ps), ...
[TIMING] clock period 10000 ps, 836 cycles, timing violations=0, late outputs=0
```

540 ps is a flip-flop's clock-to-output delay. The AXI valid and ready signals also pass through lookup tables.

**The cells check themselves from inside.** Yosys's models have setup checks, which only print a message.
`used_cells.py` makes each one count in `tb_top.tim.timing_violations`, and adds a second check: an
input that changes less than 540 ps after the edge is data from the previous cycle, arriving too late.
`$setup` alone does not see that case. Data later than that is not recognized as late, but usually
breaks the program.

**Missing delays are an error.** If `TIMING` is not defined or the gate-level add-on is not loaded, the monitor
says so instead of passing.

### See it fail

| Command | Result |
|---|---|
| `make sim TEST=gate_hello_test CLK_PERIOD_PS=5500` | Passes |
| `make sim TEST=gate_hello_test CLK_PERIOD_PS=5000` | Data reaches `reg_next_pc` 2 ps after the clock edge, and the program breaks |
| `make sim PLUSARGS="+inject_bug +n_rand=0"` | UVM turns `ADD x3,x1,x2` into `SUB` on its way to the CPU; the scoreboard reports the mismatches |

To debug the failures in VS Code, pick one and then run the simulation:

| Command | What it records |
|---|---|
| `make case CASE=wrong_result` | Reset release (180 to 260 ns), the corrupted `ADD` and the store of its result (3120 to 3440 ns), and the UVM report |
| `make case CASE=fast_clock` | Reset release (90 to 130 ns), the late address bit with the cells of its path (360 to 392 ns), and the UVM report |
| `make case CASE=pass` | The default test, as below |

It copies `cases/<name>.yaml` over `hydra.yaml`; a `hydra.yaml` you changed is kept as `hydra.yaml.bak`.
The run pauses after each region: step past its end, or run the next window, to go on. A run that has
reached its end is simulated again when VS Code is reopened; one paused before that is reloaded. In Claude Code, with the run loaded, ask for instance
`/hydra-cli:debug assess the reset and functionality`.

In `hydra.yaml`, set `CLK_PERIOD_PS` under `defines:`. These are cell delays only: a real FPGA's wiring adds
more, so 5.5 ns is not the speed of a real chip.

## In the waveform

`cases/pass.yaml` records three regions of the default test:

| Region | Time (ns) | What happens |
|---|---|---|
| 1 | 180 to 260 | Reset is released at 201; the first item is fetched at 240 |
| 2 | 3120 to 3340 | `ADDI x2,x0,7`, `ADD x3,x1,x2` and `SW x3,0(x31)`, which stores 12 |
| 3 | 8460 to the end | `EBREAK` raises `trap` at about 8470; UVM reports at 8580 |

The `axi` interface shows each UVM item as a phase. In `gate_instr_stream_test` a phase is named after
its instruction (`OP_ADDI`). In the other two tests the program comes from a file, so each bus access is an
item instead: `BUS_FETCH`, `BUS_LOAD` or `BUS_STORE`, with its address and data. `gate_irq_test` also shows the
interrupt pulses, on `irqs`. Zoom in to a few ns
after a rising edge: `arvalid` and the other outputs change after `clk`, not with it. `tim.settle_ctl` and its
neighbours show by how much.

Only the interfaces, `cpu_pc` and `cpu_state` are recorded. To look inside the netlist, add signals of
`tb_top.uut.picorv32_core` to `record_hierarchy`. Recording is slow with cell delays, so keep the
regions short. Run headless, the three took 2.5 minutes and 710 MB; expect longer in VS Code.

## The netlist

`synth.ys` differs from `picorv32_ice40_hydra`'s in the CPU's settings:

- **Trace port on:** the scoreboard compares it with the reference model.
- **Interrupts on, without the `q` registers:** an interrupt then saves the return address in `x3` and
  the pending lines in `x4`. With `q` registers, Yosys builds the register file from flip-flops instead of block
  RAMs, and the netlist nearly doubles to 6,309 cells.

There is no multiplier, divider or cycle counter.

## Files

| File | What it is |
|---|---|
| `tb_top.sv` | Top module: clock, reset, the netlist, four interfaces, `run_test()` |
| `pico_ifs.svh` | `axi_if`, `irq_if`, `trace_if`, and `timing_if`, which measures the settle times |
| `pico_gate_pkg.svh` | The UVM classes |
| `uvm_pkg/` | Accellera UVM 2020.3.1 (Apache-2.0, see `uvm_pkg/LICENSE`) |
| `netlist/`, `cells/` | Generated by `make synth` |
| `picorv32.v`, `synth.ys`, `used_cells.py` | What they are made from |
| `cases/` | The three `hydra.yaml` settings of `make case` |
| `COPYING` | PicoRV32 licence (ISC) |
| `firmware/` | The two programs: `make firmware` |

Everything is in ps (`` `timescale 1ps/1ps ``), because Hydra uses one time unit for the whole design. Delays in
Hydra's modules must be constants, so the clock period is a define, not a plusarg.
