// riscv_test.h — our environment for the official riscv-tests suite.
//
// The upstream tests are written against pluggable "environments" (how a
// test starts, and how it reports pass/fail). The standard ones assume CSRs
// and a host interface we don't have; this one targets our SoC instead:
// pass/fail is a store to the SIM_EXIT register (0x100000F0), which the
// testbench turns into [TB] PASS / [TB] FAIL.
//
// The test number lives in gp (set by the TEST_* macros), so a failure's
// exit code tells you exactly which case inside the .S file broke.

#ifndef _ENV_RISCV_TEST_H
#define _ENV_RISCV_TEST_H

#define RVTEST_RV32U
#define RVTEST_RV64U

#define TESTNUM gp

#define RVTEST_CODE_BEGIN         \
    .section .text.start;         \
    .globl _start;                \
_start:

#define RVTEST_CODE_END

#define RVTEST_PASS               \
    li   t0, 0x100000F0;          \
    sw   zero, 0(t0);             \
1:  j    1b;

#define RVTEST_FAIL               \
    li   t0, 0x100000F0;          \
    bnez gp, 1f;                  \
    li   gp, 1;                   \
1:  sw   gp, 0(t0);               \
2:  j    2b;

#define RVTEST_DATA_BEGIN .balign 4;
#define RVTEST_DATA_END

#endif
