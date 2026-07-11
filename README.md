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

You need two toolchains:

- [oss-cad-suite](https://github.com/YosysHQ/oss-cad-suite-build/releases) —
  yosys, nextpnr, iverilog, openFPGALoader (simulation + FPGA flow)
- [xpack riscv-none-elf-gcc](https://github.com/xpack-dev-tools/riscv-none-elf-gcc-xpack/releases)
  — the RISC-V compiler

The Makefile expects both unpacked under `~/opt`. If yours live elsewhere,
override the paths rather than editing files:

```sh
make sim OSS=/path/to/oss-cad-suite/bin RV=/path/to/riscv64-unknown-elf-
```

```sh
make sim                   # run sw/hello on the simulated CPU
make sim PROG=blink        # any other program in sw/
make sim PLUSARGS=+vcd     # also dump a waveform; view with `make waves`
make test                  # run the official RISC-V instruction tests
make disasm                # see the RISC-V assembly gcc generated
make bit                   # synthesize the Tang Nano 9K bitstream
make flash                 # load onto the board (SRAM, until power-off)
make flash-perm            # write to on-board flash (persists)
```

`make test` needs the official RISC-V test suite, which is maintained upstream
and not vendored here. Fetch it once:

```sh
git clone --depth 1 https://github.com/riscv-software-src/riscv-tests \
    tests/riscv-tests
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
- [x] Official RISC-V instruction tests — 41/41 rv32ui passing
- [x] Bitstream builds, timing met at 27 MHz
- [ ] Hardware bring-up on the real board
- [ ] v2: RV32M multiply/divide, interrupts, UART bootloader, HDMI

## License

MIT — see [LICENSE](LICENSE).
