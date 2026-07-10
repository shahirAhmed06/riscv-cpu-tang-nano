# A RISC-V CPU, from scratch

A complete RV32I computer — CPU core, RAM, UART, GPIO — written in Verilog,
targeting the Sipeed Tang Nano 9K FPGA board (~$20). It runs real C programs
compiled with stock gcc.

## Specs

| | |
|---|---|
| ISA | RISC-V RV32I (machine mode, no CSRs yet) |
| Microarchitecture | multi-cycle, 3–5 clocks per instruction |
| Clock | 27 MHz (timing closes at 52+ MHz) |
| Memory | 32 KB block RAM, program preloaded at bitstream build |
| I/O | UART 115200 (USB serial to your PC), 6 LEDs, 2 buttons, 64-bit cycle counter |
| Size | ~3,500 LUTs — 41% of the GW1NR-9 |

## Quick start

Toolchains live in `~/opt` (oss-cad-suite + xpack riscv-none-elf-gcc); paths
are set in the Makefile.

```sh
make sim                   # run sw/hello on the simulated CPU
make sim PROG=blink        # any other program in sw/
make sim PLUSARGS=+vcd     # also dump a waveform; view with `make waves`
make disasm                # see the RISC-V assembly gcc generated
make bit                   # synthesize the Tang Nano 9K bitstream
make flash                 # load onto the board (SRAM, until power-off)
make flash-perm            # write to on-board flash (persists)
```

## Layout

```
rtl/cpu.v          the CPU core — the point of the whole project
rtl/soc.v          RAM + peripherals + bus glue around the core
rtl/uart.v         serial port TX/RX
sim/tb_soc.v       simulation testbench (printf appears in your terminal)
sw/common/         linker script, startup code, mini runtime (printf etc.)
sw/hello/          first test program        sw/blink/  hardware bring-up
boards/tangnano9k/ board pin map + top-level wrapper
tests/             RISC-V instruction test suite harness
```

## Status

- [x] CPU core: full RV32I, traps on illegal/misaligned
- [x] Runs compiled C in simulation (primes + printf demo)
- [x] Bitstream builds, timing met at 27 MHz
- [ ] Official RISC-V instruction tests
- [ ] Hardware bring-up (waiting on board)
- [ ] v2: RV32M multiply/divide, interrupts, UART bootloader, HDMI
