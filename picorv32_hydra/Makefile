# picorv32 firmware test, set up for Hydra (VS Code extension, hydra.node)
#
#   make              build firmware/firmware.hex (RISC-V GCC from Homebrew: riscv64-elf-gcc)
#   make vscode       build the firmware, then open this folder in VS Code ("code .");
#                     run the simulation there (Hydra: Run Simulation) with hydra.yaml
#   make clean        remove the firmware build
#   make clean-core   remove Hydra's recording (hydra.core, hydra.db, console file)
#
# hydra.yaml simulates from t=0 and records 90-100 us, where the firmware prints
# "hello world" and its first instruction tests.
#
# Overrides: make TOOLCHAIN_PREFIX=riscv-none-elf-   CODE=code-insiders
#            make ISA_EXT=_zicsr   (older GCC/binutils that reject csr instructions in rv32i)

SHELL            = bash
PYTHON           = python3
TOOLCHAIN_PREFIX = riscv64-elf-
CODE             = code

COMPRESSED_ISA = C
ISA_C          = $(subst C,c,$(COMPRESSED_ISA))$(ISA_EXT)
ISA_EXT        =

FIRMWARE_OBJS = firmware/start.o firmware/irq.o firmware/print.o firmware/hello.o \
                firmware/sieve.o firmware/multest.o firmware/stats.o
TEST_OBJS     = $(addsuffix .o,$(basename $(wildcard tests/*.S)))

GCC_WARNS  = -Werror -Wall -Wextra -Wshadow -Wundef -Wpointer-arith -Wcast-qual -Wcast-align -Wwrite-strings
GCC_WARNS += -Wredundant-decls -Wstrict-prototypes -Wmissing-prototypes -pedantic

FW = firmware/firmware.hex

.PHONY: all firmware vscode check-tools clean clean-core

all: firmware
firmware: $(FW)

check-tools:
	@command -v $(TOOLCHAIN_PREFIX)gcc >/dev/null || { \
	  echo "$(TOOLCHAIN_PREFIX)gcc not found: brew install riscv64-elf-gcc"; exit 1; }

# ---- firmware -------------------------------------------------------------

$(FW): firmware/firmware.bin firmware/makehex.py
	$(PYTHON) firmware/makehex.py $< 32768 > $@

firmware/firmware.bin: firmware/firmware.elf
	$(TOOLCHAIN_PREFIX)objcopy -O binary $< $@
	chmod -x $@

firmware/firmware.elf: $(FIRMWARE_OBJS) $(TEST_OBJS) firmware/sections.lds
	$(TOOLCHAIN_PREFIX)gcc -Os -mabi=ilp32 -march=rv32im$(ISA_C) -ffreestanding -nostdlib -o $@ \
		-Wl,--build-id=none,-Bstatic,-T,firmware/sections.lds,-Map,firmware/firmware.map,--strip-debug \
		$(FIRMWARE_OBJS) $(TEST_OBJS) -lgcc
	chmod -x $@

firmware/start.o: firmware/start.S firmware/custom_ops.S | check-tools
	$(TOOLCHAIN_PREFIX)gcc -c -mabi=ilp32 -march=rv32im$(ISA_C) -o $@ $<

firmware/%.o: firmware/%.c firmware/firmware.h | check-tools
	$(TOOLCHAIN_PREFIX)gcc -c -mabi=ilp32 -march=rv32i$(ISA_C) -Os --std=c99 $(GCC_WARNS) -ffreestanding -nostdlib -o $@ $<

tests/%.o: tests/%.S tests/riscv_test.h tests/test_macros.h | check-tools
	$(TOOLCHAIN_PREFIX)gcc -c -mabi=ilp32 -march=rv32im$(ISA_EXT) -o $@ -DTEST_FUNC_NAME=$(notdir $(basename $<)) \
		-DTEST_FUNC_TXT='"$(notdir $(basename $<))"' -DTEST_FUNC_RET=$(notdir $(basename $<))_ret $<

# ---- simulation -----------------------------------------------------------

# VS Code: the extension reads hydra.yaml (sources, defines, plusargs, record range)
vscode: $(FW)
	$(CODE) .

# ---- cleanup --------------------------------------------------------------

clean:
	rm -f $(FIRMWARE_OBJS) $(TEST_OBJS) firmware/firmware.elf firmware/firmware.bin \
	      $(FW) firmware/firmware.map

clean-core:
	rm -rf hydra.core hydra.db hydra.db-* hydra_sim_console.txt
