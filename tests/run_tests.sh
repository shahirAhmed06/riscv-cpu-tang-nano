#!/bin/bash
# run_tests.sh — build and run every official rv32ui instruction test on the
# simulated CPU. Run from the repo root:  bash tests/run_tests.sh  (or: make test)
#
# The suite is not vendored here. It comes from the official repo and is
# cloned into tests/riscv-tests (gitignored); see the fetch hint below.
#
# Skipped: ma_data (tests misaligned-access *handling*; our v1 core traps on
# misalignment instead, which the base spec permits).
#
# Toolchain paths default to ~/opt and can be overridden from the environment:
#   OSS=/usr/bin RV=riscv64-unknown-elf- bash tests/run_tests.sh

set -u
cd "$(dirname "$0")/.."

RV=${RV:-$HOME/opt/xpack-riscv-none-elf-gcc-15.2.0-1/bin/riscv-none-elf-}
OSS=${OSS:-$HOME/opt/oss-cad-suite/bin}
SUITE=tests/riscv-tests/isa/rv32ui

if [ ! -d "$SUITE" ]; then
    echo "error: the RISC-V test suite is not present at tests/riscv-tests/"
    echo
    echo "It is maintained upstream and not vendored into this repo. Fetch it:"
    echo
    echo "  git clone --depth 1 https://github.com/riscv-software-src/riscv-tests \\"
    echo "      tests/riscv-tests"
    echo
    exit 1
fi

mkdir -p build/tests

# The testbench reads build/firmware.hex at simulation start, so we compile
# the simulator once and just swap the firmware per test.
$OSS/iverilog -g2012 -o build/tests/sim.vvp rtl/cpu.v rtl/uart.v rtl/soc.v sim/tb_soc.v || exit 1

pass=0 fail=0 failed=""

for t in "$SUITE"/*.S; do
    name=$(basename "$t" .S)
    [ "$name" = "ma_data" ] && continue

    if ! $RV\gcc -march=rv32i_zifencei -mabi=ilp32 -nostdlib -ffreestanding \
            -I tests/env -I tests/riscv-tests/isa/macros/scalar \
            -T sw/common/link.ld "$t" -o "build/tests/$name.elf" 2> "build/tests/$name.buildlog"; then
        printf 'BUILD-FAIL %s\n' "$name"
        fail=$((fail+1)); failed="$failed $name"
        continue
    fi

    $RV\objcopy -O binary --gap-fill 0 --pad-to 0x8000 \
        "build/tests/$name.elf" "build/tests/$name.bin"
    hexdump -v -e '1/4 "%08x\n"' "build/tests/$name.bin" > build/firmware.hex

    out=$($OSS/vvp -N build/tests/sim.vvp 2>&1)
    if grep -q '\[TB\] PASS' <<< "$out"; then
        printf 'pass  %s\n' "$name"
        pass=$((pass+1))
    else
        printf 'FAIL  %s\n' "$name"
        grep '\[TB\]' <<< "$out" | head -2
        fail=$((fail+1)); failed="$failed $name"
    fi
done

echo
echo "=== riscv-tests rv32ui: $pass passed, $fail failed${failed:+ (${failed# })}"
[ "$fail" -eq 0 ]
