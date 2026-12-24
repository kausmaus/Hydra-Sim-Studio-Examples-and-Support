# Watching a RISC-V CPU say "hello world", one event at a time

*Simulating the PicoRV32 RV32 core in Hydra Sim Studio, from the VS Code waveform to the command line*

**Kaustav Guha**, R. R. Logic Systems India Pvt Ltd

A RISC-V CPU prints a newline. In a console, that's one invisible character. In the hardware, it's an `sw` instruction, a memory handshake, an AXI write and a `$write` in the testbench, spread over dozens of nonblocking assignments.

This article follows that one character through a real CPU, running real compiled firmware, without leaving VS Code. The tool is [Hydra Sim Studio](https://hydrasim.ai), a Verilog simulator built as an editor extension. It records every step the simulation kernel takes, so you can move through a run in both directions.

![The PicoRV32 core in the Hydra waveform, storing a newline to the console port](images/waveform-console-store.png)
*The PicoRV32 core at 93 µs, going round its print loop. At 93,120 ns it stores `0000000A` to address `10000000`.*

## The design

[PicoRV32](https://github.com/YosysHQ/picorv32) is a compact, open-source RISC-V core by Claire Xenia Wolf. The example runs its own firmware test:

- The CPU, with its AXI adapter, is connected to a memory model in the testbench.
- The firmware is C and assembly, compiled with a RISC-V GCC and loaded with `$readmemh`.
- It prints `hello world`, runs 45 instruction tests, a prime sieve and a multiply/divide self-test, then ends with `ALL TESTS PASSED.`

The whole test covers about 4.75 ms of simulated time. That's a useful size for a demo: too big to record blindly, and small enough to run on a laptop.

## One configuration file

Hydra reads a single `hydra.yaml` next to the sources. These are the lines that matter here:

```yaml
sources:
  - ./testbench.v
  - ./picorv32.v
defines:
  COMPRESSED_ISA: true
plusargs:
  - firmware=firmware/firmware.hex
working_hierarchy: "testbench"
record_start: 93us
record_end: 124us
max_sim_cycles: 250
```

The record range does the heavy lifting. Hydra simulates from time zero but records only 93–124 µs, starting just before `hello world` finishes. Recording all 45 instruction tests would take about 17 GB; this stretch takes under 1 GB.

`max_sim_cycles` splits the recording into windows of 250 clock cycles. The waveform opens after the first one, and stepping or seeking past the end simulates more. On an Apple silicon MacBook, reaching 93 µs and opening the waveform takes about 16 seconds.

![hydra.yaml next to the firmware's console output](images/config-and-console.png)
*The configuration on the left, and what the firmware printed by 124 µs on the right.*

## In the editor

### Find your way around the CPU

After **Run Simulation**, the Hierarchy view shows the elaborated design: the testbench, the wrapper, the AXI memory, the core and its adapter. Right-click an instance to add it to the waveform. The core alone has 225 signals here, so the snapshots show ten of them, with the rest hidden.

### Read the instruction stream

PicoRV32 keeps the current instruction's name in a debug register, `dbg_ascii_instr`, as ASCII. With the waveform in hex, you can read the program from the trace in the first image:

| `dbg_insn_addr` | `dbg_ascii_instr` | Instruction | What it does |
|---|---|---|---|
| `B32` | `62 6E 65` | `bne` | is there another character? |
| `B36` | `61 64 64 69` | `addi` | move to the next one |
| `B38` | `73 77` | `sw` | store this one to the console port |
| `B3A` | `6A 61 6C` | `jal` | back to the top |
| `B2E` | `6C 62 75` | `lbu` | load the next character |

That's the compiled form of this loop in `firmware/print.c`:

```c
while (*p != 0)
    *((volatile uint32_t*)OUTPORT) = *(p++);
```

During the `sw`, `mem_addr` becomes `10000000`, `mem_wdata` changes from `64` (`d`, the last letter of "world") to `0A` (newline), and `mem_wstrb` goes to `F`.

### See the line that is running

The waveform and the source move together. Step to 93,125 ns and Hydra highlights the testbench line that receives the store and prints it:

![The testbench's $write line highlighted as the active event](images/editor-console-write.png)
*Step 3706: the active event is the `$write` that prints the newline.*

### See the event queues

Most waveform viewers show you the values at the end of a time step. Hydra also shows how the simulator got there. The Verilog standard sorts work into event queues (active, inactive, nonblocking and so on), and Hydra displays them at every step.

One clock edge later, the core is running an `always @(posedge clk)` block. Each `<=` it has executed is waiting in the nonblocking (NBA) queue, highlighted in blue:

![Pending nonblocking assignments highlighted in picorv32.v](images/editor-nonblocking.png)
*Every highlighted line has run, but its new value hasn't been applied yet.*

The waveform shows the same step. Its Queues panel has line 1450 active, 16 assignments pending, and the next clock toggle scheduled for 93,135 ns:

![The waveform's Queues panel with one active event and sixteen pending nonblocking assignments](images/waveform-event-queues.png)
*Step 3750, with the signal values and the event queues side by side.*

If you're learning why `<=` and `=` behave differently, this shows it on a real CPU. If you're debugging, it answers "who was about to write this?"

## From the command line

Everything recorded is also available in a terminal, through the Hydra CLI. It works like GDB, except that the program is your hardware and time runs both ways.

This session opens the same recording and finds the same newline:

![A Hydra CLI session: breakpoint, values, drivers and history](images/cli-session.png)
*A breakpoint on a Verilog line, then the signal's value, drivers and history.*

Step by step:

- **`break testbench.v:412`** and **`continue`** stop at step 3706, the same step the editor showed.
- **`hydra values`** reads the signals there: address 268435456 (`0x10000000`), data 10 (newline).
- **`hydra drivers`** shows that `mem_addr` is computed from `mem_la_addr`.
- **`hydra history`** lists each change of `mem_addr`, with the source line behind it: `picorv32.v:575`.

`reverse_step` and `reverse_continue` go backwards. When you land on a wrong value, you can walk back to its cause without restarting the run.

To list every character the firmware prints, search for the line:

```text
(hydra_cli) hydra find testbench.v:412 max 4
#3706 t=93125000  testbench.v:412  $write("%c", latched_wdata[7:0]);
#18774 t=93675000  testbench.v:412  $write("%c", latched_wdata[7:0]);
#24152 t=93865000  testbench.v:412  $write("%c", latched_wdata[7:0]);
#29529 t=94055000  testbench.v:412  $write("%c", latched_wdata[7:0]);
```

You can open the CLI from the waveform's toolbar, already attached to the running simulation and set to the step you're looking at. It's also an [MCP](https://modelcontextprotocol.io) server (`hydra_cli --mcp`), so an AI assistant that supports MCP can run the same queries on the recording.

## Free, and with add-ons

| | Free extension | With an add-on |
|---|---|---|
| Simulation, waveform, hierarchy, event queues, stepping both ways | Yes | Yes |
| Logic values | 2-state (0, 1) | 4-state (0, 1, X, Z), with the 4-State add-on |
| SystemVerilog testbenches: classes, programs, UVM | – | With the SystemVerilog add-on |
| Hydra CLI and MCP server | – | Unlocked by any add-on |

All the waveform and editor snapshots in this article show the free interface. The simulation is 2-state.

On a CPU, 4-state simulation matters most around reset: an uninitialised register shows up as X instead of quietly reading as 0. PicoRV32 even assigns `'bx` on purpose where a value shouldn't be used, and only a 4-state run makes that visible.

## Try it yourself

1. **Install Hydra Sim Studio** from the [VS Code Marketplace](https://marketplace.visualstudio.com/items?itemName=RRLOGICSYSTEMSPRIVATELIMITED.Hydra-Sim-Studio), or from [Open VSX](https://open-vsx.org/extension/RRLOGICSYSTEMSPRIVATELIMITED/Hydra-Sim-Studio) for Cursor, Windsurf, VSCodium and similar editors. Running a simulation needs a free Hydra account.
2. **Get the example** from [Hydra-Sim-Studio-Examples-and-Support](https://github.com/kausmaus/Hydra-Sim-Studio-Examples-and-Support). It's in the `picorv32_hydra` folder, and its README covers installing the RISC-V compiler on macOS, Linux and Windows.
3. **Build the firmware and open the folder:**

   ```bash
   git clone https://github.com/kausmaus/Hydra-Sim-Studio-Examples-and-Support.git
   cd Hydra-Sim-Studio-Examples-and-Support/picorv32_hydra
   make vscode
   ```

4. **Open `testbench.v`** and choose **Run Simulation** from the Command Palette.
5. **For 4-state simulation and the CLI**, see the add-ons at [hydrasim.ai](https://hydrasim.ai).

> **Version note:** this article uses features newer than Hydra Sim Studio 1.5.2: the record range (`record_start` and `record_end`), and opening the CLI at the waveform's current step.

Then change `record_start` and `record_end` to watch a different part of the test. The multiply/divide self-test starts at about 1.55 ms.

---

*PicoRV32 is by Claire Xenia Wolf and is distributed under the ISC licence. The snapshots come from one recorded run of the example: 894,400 steps between 93 and 124 µs.*
