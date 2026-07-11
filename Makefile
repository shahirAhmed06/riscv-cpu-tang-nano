# ============================================================================
# Makefile — every step of the flow, from C source to a flashed board.
#
#   make sim              build sw/hello + run it on the simulated CPU
#   make sim PROG=blink   same, for another program in sw/
#   make sim PLUSARGS=+vcd   ...and dump build/waves.vcd (view: make waves)
#   make disasm           disassemble the program (see what gcc emitted)
#   make bit              synthesize + place&route the Tang Nano 9K bitstream
#   make flash            load bitstream into FPGA SRAM (gone at power-off)
#   make flash-perm       write bitstream to the board's flash (persists)
#   make test             run the official RISC-V instruction tests
#
# Toolchains default to ~/opt (see README). Override if yours live elsewhere:
#   make sim OSS=/usr/bin RV=riscv64-unknown-elf-
# ============================================================================

OSS ?= $(HOME)/opt/oss-cad-suite/bin
RV  ?= $(HOME)/opt/xpack-riscv-none-elf-gcc-15.2.0-1/bin/riscv-none-elf-

RTL   := rtl/cpu.v rtl/uart.v rtl/soc.v
PROG  ?= hello

CFLAGS := -march=rv32i -mabi=ilp32 -O2 -Wall -ffreestanding -nostdlib -fno-builtin

# ---------------- software ----------------

build/$(PROG).elf: sw/$(PROG)/main.c sw/common/start.S sw/common/runtime.c sw/common/link.ld
	@mkdir -p build
	$(RV)gcc $(CFLAGS) -T sw/common/link.ld \
	    sw/common/start.S sw/common/runtime.c sw/$(PROG)/main.c \
	    -o $@ -lgcc

# .elf -> raw binary padded to the full 32 KB -> hex words for $readmemh
build/$(PROG).hex: build/$(PROG).elf
	$(RV)objcopy -O binary --gap-fill 0 --pad-to 0x8000 $< build/$(PROG).bin
	hexdump -v -e '1/4 "%08x\n"' build/$(PROG).bin > $@

disasm: build/$(PROG).elf
	$(RV)objdump -d $< | less

# ---------------- simulation ----------------

sim: build/$(PROG).hex
	cp build/$(PROG).hex build/firmware.hex
	$(OSS)/iverilog -g2012 -o build/sim.vvp $(RTL) sim/tb_soc.v
	$(OSS)/vvp -N build/sim.vvp $(PLUSARGS)

waves:
	$(OSS)/gtkwave build/waves.vcd &

# ---------------- instruction tests ----------------

test:
	OSS=$(OSS) RV=$(RV) bash tests/run_tests.sh

# ---------------- FPGA bitstream (Tang Nano 9K) ----------------

BOARD_TOP := boards/tangnano9k/top.v
CST       := boards/tangnano9k/tangnano9k.cst
DEVICE    := GW1NR-LV9QN88PC6/I5
FAMILY    := GW1N-9C

build/top.json: $(RTL) $(BOARD_TOP) build/$(PROG).hex
	cp build/$(PROG).hex build/firmware.hex
	$(OSS)/yosys -p "read_verilog $(RTL) $(BOARD_TOP); synth_gowin -top top -json $@"

build/top_pnr.json: build/top.json $(CST)
	$(OSS)/nextpnr-himbaechel --json $< --write $@ --freq 27 \
	    --device $(DEVICE) --vopt family=$(FAMILY) --vopt cst=$(CST)

build/top.fs: build/top_pnr.json
	$(OSS)/gowin_pack -d $(FAMILY) -o $@ $<

bit: build/top.fs

flash: build/top.fs
	$(OSS)/openFPGALoader -b tangnano9k $<

flash-perm: build/top.fs
	$(OSS)/openFPGALoader -b tangnano9k -f $<

clean:
	rm -rf build

.PHONY: sim waves disasm test bit flash flash-perm clean
