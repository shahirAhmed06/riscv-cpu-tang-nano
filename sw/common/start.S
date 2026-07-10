# start.S — the very first instructions the CPU runs after reset.
#
# C code assumes three things that don't exist yet at power-on:
#   1. a stack pointer          -> point sp at the top of RAM
#   2. zeroed .bss              -> clear it (C globals without initializers)
#   3. somewhere to return to   -> after main() returns, report its exit
#                                  code and halt.
# .data needs no copying here: the whole RAM image (code+data) is loaded
# by the FPGA bitstream / testbench before the first instruction runs.

    .section .text.start
    .globl _start
_start:
    la   sp, _stack_top

    la   a0, _sbss              # zero .bss
    la   a1, _ebss
1:  bgeu a0, a1, 2f
    sw   zero, 0(a0)
    addi a0, a0, 4
    j    1b
2:
    call main

    li   t0, 0x100000F0         # SIM_EXIT: testbench ends the run here
    sw   a0, 0(t0)
3:  ebreak                      # on real hardware: halt (trap state)
    j    3b
