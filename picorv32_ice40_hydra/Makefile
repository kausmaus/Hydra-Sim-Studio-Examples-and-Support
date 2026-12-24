# picorv32 on Lattice iCE40 cells, set up for Hydra Pro
#
#   make              synthesize picorv32.v to iCE40 cells and build the test program
#   make synth        netlist/picorv32_ice40.v and cells/ice40_cells.v only (needs yosys)
#   make firmware     firmware/hello.hex only (needs a RISC-V GCC)
#   make clean        remove the generated netlist, cell models and program
#   make clean-core   remove Hydra's recording (hydra.core, hydra.db, console file)
#
# To simulate, open this folder in Hydra Pro and run Hydra: Run Simulation.
# The generated files are included, so nothing is rebuilt until you change
# picorv32.v, synth.ys, used_cells.py or firmware/hello.S.
#
# Overrides: make YOSYS=/path/to/yosys   CELLS_SIM=/path/to/ice40/cells_sim.v
#            make TOOLCHAIN_PREFIX=riscv-none-elf-

SHELL            = bash
PYTHON           = python3
YOSYS            = yosys
CELLS_SIM        = $(shell $(YOSYS)-config --datdir)/ice40/cells_sim.v
TOOLCHAIN_PREFIX = riscv64-elf-

NETLIST = netlist/picorv32_ice40.v
CELLS   = cells/ice40_cells.v
FW      = firmware/hello.hex

.PHONY: all synth firmware clean clean-core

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

$(FW): firmware/hello.S firmware/makehex.py
	$(TOOLCHAIN_PREFIX)gcc -mabi=ilp32 -march=rv32ic -ffreestanding -nostdlib \
		-Wl,-Ttext=0,--build-id=none -o firmware/hello.elf $<
	$(TOOLCHAIN_PREFIX)objcopy -O binary firmware/hello.elf firmware/hello.bin
	$(PYTHON) firmware/makehex.py firmware/hello.bin 32768 > $@.tmp && mv $@.tmp $@

# ---- cleanup --------------------------------------------------------------

clean:
	rm -f $(NETLIST) $(CELLS) $(FW) netlist/cells.txt netlist/synth.log firmware/hello.elf firmware/hello.bin

clean-core:
	rm -rf hydra.core hydra.db hydra.db-* hydra_sim_console.txt
