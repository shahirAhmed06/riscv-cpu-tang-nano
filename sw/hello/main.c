// hello/main.c — the first program. If you can read this, the CPU works:
// fetching, decoding, ALU, branches, loads/stores, function calls, the
// stack, memory-mapped I/O, and software division all had to be correct
// for this output to appear.

#include "../common/runtime.h"

static int is_prime(int n)
{
    if (n < 2) return 0;
    for (int d = 2; d * d <= n; d++)
        if (n % d == 0) return 0;
    return 1;
}

int main(void)
{
    printf("\n");
    printf("=====================================\n");
    printf("  hello from your own RV32I CPU!\n");
    printf("=====================================\n\n");

    printf("primes under 100:");
    for (int n = 2; n < 100; n++)
        if (is_prime(n))
            printf(" %d", n);
    printf("\n\n");

    printf("32 * 42 - 1  = %d\n", 32 * 42 - 1);
    printf("0xdeadbeef   = %x\n", 0xdeadbeef);
    printf("-12345       = %d\n", -12345);

    unsigned long long c = cycles();
    printf("\ncycle counter: %u\n", (unsigned)c);

    MMIO(LEDS) = 0x2A;  // pattern 101010 on the LEDs

    return 0;           // exit code 0 -> testbench prints PASS
}
