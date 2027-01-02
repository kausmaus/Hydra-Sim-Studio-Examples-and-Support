# Triaging gate-level and UVM failures together with Hydra Pro: a picorv32 use case

**Kaustav Guha**, R. R. Logic Systems India Pvt Ltd

Functional and gate-level failures are often debugged apart, for good practical reasons: gate-level runs are slow, come late in a project, and lose some of the signals that a UVM bench relies on. In this use case the two are debugged together in Hydra Pro, with the UVM transactions and the timed gates side by side.

Two different failures of a picorv32 CPU were traced to one cause each this way. UVM said which operation failed. Gate-level tracing then followed the failing bit back to its source: the testbench in one case, and a slow path through 31 cells in the other.

The debugging itself was carried out by Claude Code, Anthropic’s AI coding agent, through the Hydra Debug Skill add-on. Working on the project open in VS Code, it ran the simulations, read the signals and transactions, traced the failing bits, and captured the waveforms shown here. The annotations on them, such as the titles, notes, signal labels and time markers, are made possible by the Waveform feature of Hydra Pro.

| Failure | What the test reported | Cause found |
|---|---|---|
| Wrong result | 16 UVM errors | One instruction reached the CPU as `SUB` instead of `ADD` |
| Clock too fast (5 ns) | 3 UVM errors and a broken program | One address bit arrived 2 ps late, after a 31-cell path with a 27-cell carry chain |

Reloading the recording of a run stopped before its end took 7 s, against 54 s to simulate it again. These are results from one small design, and engineer time was not measured.

## Why UVM and gate-level debug rarely meet

Running UVM tests on a netlist is established practice. Debugging with the full UVM view and the timed gates side by side appears to be much less common. The published accounts cited here point to practical reasons:

- **The goals differ.** In an [Infineon and Verilab project](https://arxiv.org/pdf/2404.15371), gate-level runs confirmed the netlist, its timing constraints and its power. Equivalence checking covered the function.
- **It comes late.** The same paper places gate-level simulation close to tape-out, when time is short. The team sensibly disconnected most UVM interface components, which left fewer nets to find in the netlist.
- **Signals change.** UVM monitors are often attached to internal signals, and an [STMicroelectronics engineer](https://design-reuse.com/articles/38385/reuse-uvm-rtl-verification-tests-for-gate-level-simulation.html) notes that these can vanish or change after implementation.
- **Runs are long.** [Analog Devices](https://dvcon-proceedings.org/wp-content/uploads/gatelevel-simulations-continuing-value-in-functional-simulation.pdf) explains that the number of cells, their delays and the timing checks slow both the simulation and its debug. The team still found gate-level simulation well worth the effort.

A further likely reason, which these accounts do not discuss, is that functional errors and timing violations may go to different specialists, each with their own view of the run.

The changed signals can be avoided by design. **If the UVM bench does no internal monitoring and sees the DUT only through its ports, the same harness can last through to gate-level verification.** Synthesis may rename or remove internal signals, but the ports normally stay. The bench still has to respect real delays: it should drive and sample away from the clock edge.

The building blocks are well established across the industry: debug tools have supported UVM transactions and gate-level netlists for years. This use case looks at what becomes possible when both views stay available during the same triage. There is better opportunity to contextualise an issue across the various abstractions.

A UVM bench knows what the design should do, and a timed netlist shows what the cells really do. Each leaves a gap when it is used alone.

| Approach | What it tells you | What it leaves open |
|---|---|---|
| UVM on RTL | Which instruction went wrong, and the expected value | Nothing about delays: RTL outputs change at the clock edge |
| Gate-level run with a simple testbench | Which cell saw a timing violation | What the design was doing, and whether the violation mattered |
| UVM on the timed netlist | Both, in one run and on one time axis | Finding the cause among thousands of generated cell names |

The last gap is the triage problem. A failing message has to be tied to a transaction, then to a signal, then to a cell. Keeping all three in view lets one person follow that chain from end to end.

## The testcase

[`picorv32_uvm_gate_timing`](../../picorv32_uvm_gate_timing) runs a UVM bench against the [picorv32](https://github.com/YosysHQ/picorv32) CPU, synthesized to 3,363 Lattice iCE40 cells with their delays in picoseconds.

- **Stimulus:** each instruction, or each bus access when a program is loaded from a file, is a UVM sequence item on the AXI interface.
- **Function check:** a scoreboard compares every trace record and store with a reference model.
- **Timing check, outside:** a monitor measures how long the CPU’s outputs take to settle after each clock edge.
- **Timing check, inside:** setup and late-data checks in the cells count as test failures.

The UVM bench drives and checks the CPU only through its ports, which include a trace port. The cells report their own timing violations to it. It was adapted from a bench for the RTL, and no monitor had to be reconnected inside the netlist. What changed was mainly timing: the drivers now follow the clock edge by 1 ns, and a timing monitor was added. The tests were also shortened, and bus accesses became UVM items. Two internal registers appear in the waveform as a debug aid, but no check depends on them.

At the default 10 ns clock, the instruction test passes: 122 trace records and 34 stores match, with no timing violations. The slowest CPU output settles 1,460 ps after the edge.

In the waveforms below, each UVM transaction is named after its instruction or bus access, such as `OP_ADD` or `BUS_FETCH`.

## Check reset first

Reset works in both failing runs, so neither failure starts there. The program counter, CPU state and fetch signals hold known values throughout, and the first fetch goes to address 0.

| Run | Reset released | First fetch request |
|---|---|---|
| Wrong result, 10 ns clock | 201 ns, 1 ns after a clock edge | 220.94 ns |
| Clock too fast, 5 ns clock | 101 ns, 1 ns after a clock edge | 110.94 ns |

## Triage 1: a wrong result

Sixteen UVM errors came from one wrong instruction word, and the first error’s transaction leads straight to it. The fault was injected for this example: the bench flips one bit of the first `ADD` on its way to the CPU.

1. **Start at the first error.** At 3,250 ns the scoreboard reports `ADD x3,x1,x2`: the CPU wrote back `0xfffffffe`, and the model expected `0x0000000c`.
2. **Record around it.** One region, 3,120 to 3,440 ns, covers the failing instruction and its neighbours.
3. **Find the transaction.** The `axi` row shows `OP_ADD` from 3,190 to 3,260 ns, between `OP_ADDI` and `OP_SW`.
4. **Compare intent with the pins.** In that phase the item says `OP_ADD`, but `axi.rdata` changes to `0x402081b3` at 3,191 ns. That word is `SUB x3,x1,x2`.
5. **Check where the bit comes from.** The two words differ in bit 30. Gate-level tracing finds no cell behind that bit: it comes straight from the testbench, and it reaches the CPU’s flip-flop with 8,979 ps to spare.
6. **Conclude.** 5 − 7 is −2, or `0xfffffffe`, so the CPU correctly ran the wrong instruction. The fault is in the stimulus, not in the netlist or its timing.

![Waveform from 3,120 to 3,350 ns. In the OP_ADD phase axi.rdata becomes 0x402081B3, and the trace then reports 0xFFFFFFFE.](images/add-becomes-sub.png)
*Figure 1. The item says OP_ADD while the pins carry SUB. This and the figures below are cropped from Hydra’s waveform view.*

The other 15 errors follow from the same wrong value: nine more trace records and six stores. The cells reported no timing violation, which supports the conclusion.

## Triage 2: a clock that is too fast

At a 5 ns clock the program breaks because one address bit arrives 2 ps after the clock edge. The same test passes at 5.5 ns.

1. **Read both kinds of message.** The console prints `h` instead of `hello world`, and the CPU never reports a pass. The cells report one violation, at the flip-flop `reg_next_pc_SB_DFFESR_Q`.
2. **Rule out the outside.** The CPU’s outputs still settle with 3,040 ps to spare, so the problem is inside the netlist.
3. **Look at the flip-flop.** Its data input settles to 0 at 370,002 ps. The clock edge was at 370,000 ps, so it stored a passing 1 instead.
4. **Tie it to the program.** The next `BUS_FETCH`, at 380 ns, goes to `0x8000000c`. That address left the CPU on time, 540 ps after the clock edge, but it was already wrong. At 5.5 ns the same jump goes to `0x0000000c`, so only the top address bit is wrong.
5. **Follow the late bit back.** Gate-level tracing leads to a flip-flop of the decoded jump offset, 31 cells back, counting that flip-flop. It also shows where the time went, and that the setup check was missed by 23 ps.

![Waveform from 369,990 to 370,010 ps. The clock rises at 370,000 ps and D falls 2 ps later, so the stored bit is 1.](images/two-ps-late.png)
*Figure 2. The data input changes 2 ps after the clock edge, and the flip-flop keeps the wrong 1.*

![Waveform from 362 to 392 ns. The wrong bit is stored at 370 ns, and the BUS_FETCH at 380 ns uses address 0x8000000C.](images/wrong-fetch.png)
*Figure 3. The stored bit becomes the address of the next fetch.*

![Waveform from 364.5 to 370.6 ns. The change moves through the flip-flop and carry cells 1, 9, 18 and 27, and reaches D just after the 370 ns clock edge.](images/late-path.png)
*Figure 4. Nets along the late path. The change uses the whole clock period to reach the last cell.*

| Part of the late path | Cells | Delay |
|---|---|---|
| Flip-flop that starts it | 1 | 540 ps |
| Carry chain of the adder | 27 | 3,535 ps |
| Lookup tables | 3 | 927 ps |
| **Total** | **31** | **5,002 ps** |

The path runs through the adder that computes the next address. With 21 ps of setup time, it needs a clock period of at least 5,023 ps. A fix would shorten that carry chain or slow the clock.

## What Hydra Pro brings to both triages

Hydra Pro brings four capabilities together, and both triages use all of them:

- **Gate-level simulation** runs the synthesized netlist with its cell delays and timing checks.
- **Selective Recording** keeps several separate time ranges of one run, and only the chosen parts of the design.
- **SystemVerilog** runs the UVM bench and shows its transactions beside the signals.
- **4-state simulation** shows unknown (x) and undriven (z) values, not only 0 and 1.

SystemVerilog and 4-state simulation can also be purchased as separate add-ons in Hydra Sim Studio.

| Capability | Triage 1: a wrong result | Triage 2: a clock that is too fast |
|---|---|---|
| **Gate-level simulation** | Shows that the netlist met its timing, with 8,979 ps to spare on the wrong bit. That clears the gates and points to the stimulus. | Makes the failure visible at all: RTL has no cell delays, so a bit that is 2 ps late cannot appear there. |
| **Selective Recording** | Keeps three short ranges: the release of reset, the failing `ADD` with its neighbours, and the end of the run. | Keeps reset, the late bit with the fetch it breaks, and the end of the run. Inside the netlist, it keeps only the cells in question. |
| **SystemVerilog** | Shows the `OP_ADD` item above pins that carry `SUB`. | Shows the `BUS_FETCH` that goes to the wrong address. |
| **4-state simulation** | Confirms that the program counter, CPU state and fetch signals hold no unknown values, which helps rule out reset. | Confirms the same here, so the search can move on to timing. |

The four work together on one time axis. Gate-level simulation produces far more activity than RTL, and Selective Recording keeps that manageable: triage 2 ran and recorded in 50 s.

### Gate-level tracing settled both cases

UVM and the waveform show which bit is wrong and when. Gate-level tracing, part of Hydra Pro’s gate-level simulation, answers the next question: where did that bit come from, and was it late?

- **Triage 1: it cleared the netlist.** No cell lies behind the wrong bit, and the bit arrived with time to spare. The search moved to the stimulus, with no need to inspect the gates.
- **Triage 2: it found the cause.** Of the netlist’s 3,363 cells, 31 lie on the late path. Most of the delay, 3,535 of 5,002 ps, is in one carry chain of the next-address adder, so the engineer knows what to fix.

Without it, triage 2 would stop at a flip-flop with a timing violation. The engineer would still have to work back through generated cell names by hand or with a script.

## Where the time goes

Once a run is recorded, new questions about the recorded signals do not need a new simulation.

| Step | Measured | What it saves |
|---|---|---|
| Simulate and record triage 1’s region | 54 s | Starting point |
| Reload that recording | 7 s | 47 s each time the project is reopened, if the run was stopped before its end |
| Simulate and record triage 2 | 50 s | Starting point |
| Answer a question from a recording | 1 to 7 s | A new simulation for each question |

Inside the CPU, the 5 ns clock period goes mostly to one addition. The carry chain of the RISC-V core’s next-address adder takes 3,535 ps of the 5,002 ps path.

![Time budget of the late path: flip-flop 540 ps, 27 carry cells 3,535 ps, 3 lookup tables 927 ps. The data arrives at 5,002 ps, after the clock edge at 5,000 ps.](images/time-budget.png)
*Time budget of the late path in triage 2.*

Three things helped most:

- **Transactions beside signals** turn “error at 3,250 ns” into “the `OP_ADD` item”, so the search starts in one 70 ns phase.
- **Recording only what matters** keeps a delay-accurate run short enough to repeat with a sharper question.
- **One time axis** for the testbench, the signals and the gates shows whether a timing violation caused a functional error.

## Limits

- **Scope:** one small CPU on one Mac, with both faults known in advance, also to Claude Code. Engineer hours were not measured, and no other simulator was compared. The view of common practice rests on the three accounts cited here, not on a survey.
- **Delays:** the netlist has cell delays only. Real FPGA wiring adds more, so 5,023 ps is not a speed rating.
- **Recording:** the signals and times of interest are chosen before the run, so a new failure can take several runs. An attempt to record the whole CPU core was stopped unfinished after 5 minutes.
- **Reload:** a UVM run that has reached its end is simulated again, not reloaded.

## Reproduce it

Open the [`picorv32_uvm_gate_timing`](../../picorv32_uvm_gate_timing) folder in VS Code with Hydra Pro. Pick a case in that folder, then run **Hydra: Run Simulation**:

```bash
make case CASE=wrong_result
make case CASE=fast_clock
```

Both are meant to fail. `make case CASE=pass` goes back to the passing test.

With the `hydra` command-line simulator, these run without recording, each in under a minute:

```bash
make sim
make sim PLUSARGS="+inject_bug +n_rand=0"
make sim TEST=gate_hello_test CLK_PERIOD_PS=5000
make sim TEST=gate_hello_test CLK_PERIOD_PS=5500
```

The second and third are meant to fail.

## References

1. A. Kumar, M. Litterick and S. Candido (Infineon Technologies, Verilab), [Efficient Verification of a RADAR SoC Using Formal and Simulation-Based Methods](https://arxiv.org/pdf/2404.15371), arXiv:2404.15371, 2024.
2. D. Vincenzoni (STMicroelectronics), [Reuse UVM RTL verification tests for gate level simulation](https://design-reuse.com/articles/38385/reuse-uvm-rtl-verification-tests-for-gate-level-simulation.html), EDN, October 2015.
3. A. Chandran and R. Vincent (Analog Devices), [Gatelevel Simulations: Continuing Value in Functional Simulation](https://dvcon-proceedings.org/wp-content/uploads/gatelevel-simulations-continuing-value-in-functional-simulation.pdf), DVCon India, 2014.
