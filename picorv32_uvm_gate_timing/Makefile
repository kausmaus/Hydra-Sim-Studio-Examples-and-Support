# UVM testbench for the gate-level picorv32 with cell delays, set up for Hydra
#
#   make              synthesize picorv32.v to iCE40 cells and build the test programs
#   make vscode       open this folder in VS Code ("code .");
#                     run the simulation there (Hydra: Run Simulation)
#   make sim          run a test on the command line, without recording:
#                       make sim TEST=gate_irq_test
#                       make sim TEST=gate_hello_test CLK_PERIOD_PS=4000
#                       make sim PLUSARGS="+inject_bug +n_rand=0"
#   make sim-all      the three tests; fails if one reports an error
#   make synth        netlist/picorv32_ice40.v and cells/ice40_cells.v only (needs yosys)
#   make firmware     firmware/*.hex only (needs a RISC-V GCC)
#   make case CASE=wrong_result   set hydra.yaml to a run that fails on purpose, then run it in VS Code:
#                       wrong_result   one instruction reaches the CPU corrupted
#                       fast_clock     a 5 ns clock: one address bit is 2 ps late
#                       pass           the default test, which passes
#   make clean        remove the generated netlist, cell models and programs
#   make clean-core   remove Hydra's recording (hydra.core, hydra.db, console file) and sim_*.log
#
# The generated files are included, so you can simulate without building anything. Run "make" after
# you change picorv32.v, synth.ys, used_cells.py or a program in firmware/.
#
# Overrides: make YOSYS=/path/to/yosys   CELLS_SIM=/path/to/ice40/cells_sim.v
#            make TOOLCHAIN_PREFIX=riscv-none-elf-   CODE=code-insiders
#            make sim HYDRA=/path/to/hydra

SHELL            = bash
PYTHON           = python3
YOSYS            = yosys
CELLS_SIM        = $(shell $(YOSYS)-config --datdir)/ice40/cells_sim.v
TOOLCHAIN_PREFIX = riscv64-elf-
CODE             = code
CASE             =
HYDRA            = hydra

TEST          = gate_instr_stream_test
CLK_PERIOD_PS = 10000
PLUSARGS      =
TESTS         = gate_instr_stream_test gate_hello_test gate_irq_test

NETLIST = netlist/picorv32_ice40.v
CELLS   = cells/ice40_cells.v
FW      = firmware/hello.hex firmware/irq.hex

.PHONY: all synth firmware vscode case sim sim-all clean clean-core

all: synth firmware
synth: $(NETLIST) $(CELLS)
firmware: $(FW)

# ---- synthesis ------------------------------------------------------------

# Yosys names a module with parameters $paramod$<hash>\picorv32; sed restores "picorv32".
$(NETLIST): picorv32.v synth.ys
	mkdir -p netlist
	$(YOSYS) -q -l netlist/synth.log synth.ys
	sed -E 's/\\[$$]paramod[$$][0-9a-f]+\\picorv32 /picorv32 /' $@ > $@.tmp && mv $@.tmp $@

$(CELLS): $(NETLIST) used_cells.py
	mkdir -p cells
	$(PYTHON) used_cells.py $(NETLIST) "$(CELLS_SIM)" > $@.tmp && mv $@.tmp $@

# ---- test program ---------------------------------------------------------

firmware/%.hex: firmware/%.S firmware/makehex.py
	$(TOOLCHAIN_PREFIX)gcc -mabi=ilp32 -march=rv32ic -ffreestanding -nostdlib \
		-Wl,-Ttext=0,--build-id=none -o firmware/$*.elf $<
	$(TOOLCHAIN_PREFIX)objcopy -O binary firmware/$*.elf firmware/$*.bin
	$(PYTHON) firmware/makehex.py firmware/$*.bin 32768 > $@.tmp && mv $@.tmp $@

# ---- simulation -----------------------------------------------------------

vscode:
	$(CODE) .

# cases/$(CASE).yaml becomes hydra.yaml. A hydra.yaml with changes of your own is kept as hydra.yaml.bak.
case:
	@test -f "cases/$(CASE).yaml" || { echo "make case CASE=pass | wrong_result | fast_clock"; exit 1; }
	@for f in cases/*.yaml; do cmp -s $$f hydra.yaml && same=1; done; test -n "$$same" || cp hydra.yaml hydra.yaml.bak
	@cp "cases/$(CASE).yaml" hydra.yaml && echo "hydra.yaml is now cases/$(CASE).yaml: run the simulation in VS Code"

# passes when the UVM report is there and counts no errors
sim:
	$(HYDRA) -q --top tb_top --timescale 1ps/1ps -DTIMING -DICE40_HX -DCLK_PERIOD_PS=$(CLK_PERIOD_PS) \
		-Wno-unconnected-port -Wno-unknown-escape-code -Wno-specify-condition-expr \
		tb_top.sv $(NETLIST) $(CELLS) +UVM_TESTNAME=$(TEST) $(PLUSARGS) > sim_$(TEST).log 2>&1 || true
	@grep -E "CONSOLE\]|TIMING\]|\[TEST\]|\[SB\] items|^UVM_(ERROR|FATAL)|Timing violation" sim_$(TEST).log || true
	@if grep -Eq "^UVM_ERROR : +0$$" sim_$(TEST).log && grep -Eq "^UVM_FATAL : +0$$" sim_$(TEST).log; \
	then echo "$(TEST): PASSED"; else echo "$(TEST): FAILED, see sim_$(TEST).log"; exit 1; fi

sim-all:
	@for t in $(TESTS); do $(MAKE) --no-print-directory sim TEST=$$t || bad=1; done; test -z "$$bad"

# ---- cleanup --------------------------------------------------------------

clean:
	rm -f $(NETLIST) $(CELLS) $(FW) netlist/cells.txt netlist/synth.log firmware/*.elf firmware/*.bin

clean-core:
	rm -rf hydra.core hydra.db hydra.db-* hydra_sim_console.txt sim_*.log
