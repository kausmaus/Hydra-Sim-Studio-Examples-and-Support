# No Timing Violations, yet your processor wont boot !?

*Following a badly timed reset through a synthesized PicoRV32 with Hydra Pro, down to a single lookup table*

**Kaustav Guha**, R. R. Logic Systems India Pvt Ltd

The testbench releases the reset on the positive edge of the clock (period 10ns) despite the signal being essentially asynchronous. The test simulation with the firmware runs cleanly, perfect so far. It will also be reason for the hubris- what could go wrong? Release the same reset 1.2 ns earlier and the RISCV does not respond. The firmware is dead in its track despite there being no violations at all. Your timing may look clean and yet a RISC-V CPU comes out of reset and hangs. Face timing violations and see the CPU trap after four clock cycles not fetching an instruction or fights through the violations and the firmware runs through just fine. Investigating this reset release with rigour would make it clear where the pitfalls lay using Hydra AI/Claude Code agentic debug on a YoSys synthesized RISCV-RV32 netlist over the reset release's entire timing window on Hydra's MCP. 

> A Note- The investigation outcomes is highly dependent on this particular implementation methodology presented here as an example. Only thing that can be generalized is the importance of reset, the verification approach and the readiness of Hydra Pro in serving as debug tool of choice when it comes to gate level simulations. 

Our debug takes us through 106 setup violations uncovered by Hydra Pro gate level simulations. The collateral impact spread over the program counter, the decoder and the memory interface takes us closer to a better appreciation of the RISCV architecture.


## The Suspect
It looks like the reset logic is broken in different ways. It isn't. When sorting the violations into useful categories, it shows that the CPU's reset topology is clean, and traces both failures to their actual cause.

> **Tool used: Hydra Pro.** Everything here depends on simulating real cell delays and timing checks. Gate-level engine is part of Hydra Pro. It is not included in Hydra Sim Studio, the VS Code extension. Hydra Pro is available on request only, through [hydrasim.ai](https://hydrasim.ai).

## The test case

`picorv32_ice40_hydra` is the [PicoRV32](https://github.com/YosysHQ/picorv32) CPU after synthesis. [Yosys](https://github.com/YosysHQ/yosys) turned the Verilog source into 2,520 Lattice iCE40 cells, 501 of them flip-flops. Their models carry delays and setup limits in picoseconds, for example:

| Cell | Timing |
|---|---|
| `SB_LUT4`, input to output | 288 to 449 ps, depending on the input |
| Flip-flop, clock to output | 540 ps |
| Flip-flop, reset pin setup | 203 ps before the clock edge |
| Flip-flop, data pin setup | 21 ps before the clock edge |

The clock period is 10 ns. A short program, `hello.S`, prints `hello world` and passes after 338 cycles.

The test bench releases `resetn` exactly on a clock edge. For this article, one line was changed to release it later in the cycle:

```verilog
#(`RST_OFFSET) resetn <= 1;    // was: resetn <= 1;
```

Nothing else in the CPU or its netlist was touched.

## First question: is the reset clean?

Before blaming the reset logic, check it with the release the testcase ships with. Three results say it is clean:

1. **No violations.** Not one setup limit is broken, at any flip-flop, on any clock edge from reset to the end of the program.
2. **Plenty of margin.** `resetn` feeds logic that reaches about 160 flip-flop pins. The slowest settles 1,685 ps after the release. The next clock edge is 10,000 ps away, so 8.3 ns are left over.
3. **The tightest path is not a reset path.** The smallest margin in the whole run is 970 ps. It belongs to `mem_rdata_q`, a memory data register, because the test bench's memory answers on the falling edge and leaves only half a cycle.

So every flip-flop is reset, and every one sees the release in the same cycle. The netlist needs just one thing from outside: `resetn` must rise at least about 1.7 ns before a clock edge and how did we find out?

## Sweeping the release

The release was moved through the clock cycle, closer and closer to the next edge.

![Program outcome and number of setup violations for reset releases from 2 ns to 0 ns before a clock edge](images/release-window-map.png)
*The closer the release gets to the edge, the more reset paths are caught by it.*

That gives four categories:

| Category | Release before the edge | Violations | What the CPU does |
|---|---|---|---|
| **Clean** | more than 1.69 ns | 0 | Runs |
| **Silent failure** | 1.33 to 1.69 ns | 0 | Hangs: never fetches |
| **Reported, survives** | 0.39 to about 0.77 ns | 1 to 76 | Runs |
| **Reported, fails** | 0.29 to 0.39 ns | 83 to 106 | Traps after 4 cycles |

Between and after these windows the program runs with no violations, but not always the same way. The first fetch can move by a cycle in either direction. The CPU is getting away with it.

The number of violations tells you little about the damage. 76 violations did no harm, and zero violations left a dead CPU.

## Category 1: reported, and fatal

Release reset 0.3 ns before the edge, and Hydra Pro reports 106 violations in `hydra_sim_console.txt`:

```text
"ice40_cells.v", 348: Timing violation in top.uut.picorv32_core.cpu_state_SB_DFFESS_Q
    $setup( S:109988, posedge C &&& E:110000, 203 ) at time 110000
"ice40_cells.v", 190: Timing violation in top.uut.picorv32_core.reg_pc_SB_DFFESR_Q_9
    $setup( R:109988, posedge C &&& E:110000, 203 ) at time 110000
```

Read the first one as: the set pin changed at 109,988 ps, the clock rose at 110,000 ps, and the cell needed 203 ps between them. It got 12.

Grouped by what the flip-flops do:

| Part of the CPU | Violations |
|---|---|
| Program counter (`reg_pc`, `reg_next_pc`) | 62 |
| Instruction decoder (`instr_*`, `is_*`) | 24 |
| CPU state machine (`cpu_state`) | 7 |
| Memory interface (`mem_state`, `mem_valid` and others) | 7 |
| Write-back flags (`latched_*`) | 5 |
| `trap` | 1 |

That looks like a problem everywhere. The timestamps say otherwise: **all 106 pins changed at the same instant, 109,988 ps.** That is 288 ps after the release at 109,700 ps, the delay of one lookup table. This is one event, seen by 106 flip-flops.

Most of them don't care. A program counter bit that was 0 in reset loads 0 on the first cycle anyway. Compared with a healthy start, only four of the 106 ended up with a different value:

- **`cpu_state`, two bits.** The CPU moves from `fetch` to `ld_rs1`, the state that reads an instruction's operands. No instruction has been fetched.
- **`mem_state` and `mem_valid`.** The memory interface starts a fetch one cycle early.

With nothing decoded to execute, the CPU does what it should with an illegal instruction. It traps.

## Category 2: silent, and fatal

Now release reset 1.5 ns before the edge. There are no violations to start from, so start from the symptom. In Hydra Pro's command line, look at the CPU one cycle later:

```text
(hydra_cli) hydra values top.uut.picorv32_core.mem_valid top.uut.picorv32_core.mem_do_rinst ...
step #1006, t = 120540
  top.uut.picorv32_core.mem_valid = 0
  top.uut.picorv32_core.mem_do_rinst = 1
  top.uut.picorv32_core.cpu_state = 64
  top.uut.picorv32_core.resetn = 1
```

The CPU is out of reset, in its `fetch` state (64), and asking for an instruction (`mem_do_rinst`). Yet `mem_valid`, the request to memory, stays at 0.

After the first clock edge, **exactly one of the CPU's 501 flip-flops differs from a healthy start: bit 0 of `mem_state`.** It is 1, which means "a read is in progress". No read was ever sent, so the CPU waits for an answer that can't come.

In the RTL, that combination is impossible. The two registers are written together:

```verilog
mem_valid <= !mem_la_use_prefetched_high_word;   // picorv32.v:584
...
mem_state <= 1;                                  // picorv32.v:587
```

In the netlist, they are separate flip-flops with separate enable pins. The history of the `mem_state` enable shows what went wrong:

```text
(hydra_cli) hydra history top.uut.picorv32_core.mem_state_SB_DFFESR_Q_E
top.uut.picorv32_core.mem_state_SB_DFFESR_Q_E:
  t=108500  step #0    = 1
  t=110185  step #516  = 0
```

It fell 185 ps *after* the clock edge. The enable of `mem_valid` fell 166 ps *before* it. Tracing both back to `resetn` explains the gap:

![Delay of each lookup table from resetn to the two enable pins, relative to the clock edge](images/enable-race.png)
*Both enables share the same four lookup tables. `mem_state` passes through one more.*

- `mem_valid` enable: 288 + 379 + 316 + 351 = **1,334 ps**
- `mem_state` enable: 1,334 + 351 = **1,685 ps**

Those two sums predict the failure window. A release between 1,334 and 1,685 ps before the edge puts the enables on opposite sides of it. In the sweep, the CPU hung at 1,680 ps and at 1,340 ps, and ran at 1,690 ps and at 1,330 ps. This demonstrates how Hydra CLI MCP can serve as a perfect foil in triaging gate level issues that can be difficult to contextualize unless there is a deep understanding of the design. The waveform evidence with the precise context annotation can also corroborate the same 

![Missed window to sample](images/waveform.png)

### Why was nothing reported?

Because no setup check was broken. A `$setup` check looks for a change shortly *before* the clock edge. The iCE40 models allow the enable pin a limit of 0 ps, and this enable changed *after* the edge. That would be a hold question, and these models have no hold checks.

Each flip-flop did its job. They just disagreed about which cycle was the first one.

## The actual cause

Both failures have the same cause, and it is not in the CPU:

> **`resetn` was released without regard to the clock.** Its paths through the netlist take from 288 to 1,685 ps. If a clock edge lands inside that spread, some flip-flops start in this cycle and the rest in the next.

What the evidence rules out:

| Suspect | Why it isn't the cause |
|---|---|
| The CPU's reset logic | No violations and 8.3 ns of margin with a clean release |
| Synthesis | The same netlist passes the whole program |
| 106 separate problems | One arrival time, 288 ps after the release |
| The simulator | A second, independent simulator gave the same outcome at every release time compared |

The violation is real, so it has been left in place here. The CPU, the netlist and the test case are unchanged, and the failure can be reproduced from the one-line edit above.

## What to take from it

- **Check the clean case first.** It tells you whether to look inside the design or at what drives it.
- **Group violations by arrival time, not by register.** 106 lines became one event.
- **Ask which violations changed a value.** Here it was 4 out of 106.
- **An empty log is not a pass.** The hang produced no violations. It took a recorded run to see one flip-flop out of step.
- **RTL simulation can't show this.** Without delays, every register leaves reset on the same edge. Gate level simulation with Agentic AI Debug is indispensible in a verification/debug work flow. 

## Run it in Hydra Pro

1. Open the `picorv32_ice40_hydra` test case. Its cell delays are already on (`TIMING: true`).
2. In `testbench.v`, change `resetn <= 1;` to `#8500 resetn <= 1;` for the hang, or `#9700 resetn <= 1;` for the trap.
3. In `hydra.yaml`, record the release and the clock edge that follows it at 1,010 ns:

   ```yaml
   start_time: 1008ns
   record_regions: 2
   record_start: [1008ns, 1019900ps]
   record_end:   [1012ns, 1022ns]
   ```

4. Run the simulation, look for violations in `hydra_sim_console.txt`, then query the recording from the command line.

With delays on, reaching the reset release takes a few minutes. More about Hydra: [hydrasim.ai](https://hydrasim.ai).

---

*How this was measured.* *The runs used the iCE40 HX cell delays, in 4-state simulation. Wire delays, which are only known after place and route, are not included, so the exact windows would differ on a real FPGA. To save time, reset was held for 10 clock cycles instead of the test case's 100, which is why the times above are near 110 ns and not 1,010 ns; the outcomes are the same with 100. Hydra Pro simulated eight release times through the reset. The fine sweep, the full-program results and the margins come from the second simulator, with the cells' setup limits applied to its waveforms. That method was checked against Hydra Pro's own reports and gave the same counts, 2 and 106. PicoRV32 is by Claire Xenia Wolf, under the ISC licence.*
