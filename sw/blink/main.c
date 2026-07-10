// blink/main.c — hardware bring-up program: LED chaser + UART echo.
// Not useful in simulation (it never exits); flash this to the board
// to prove clocking, LEDs, and both UART directions.

#include "../common/runtime.h"

int main(void)
{
    printf("\nblink: CPU up, echoing UART. type something!\n");

    unsigned pos = 0;
    unsigned long long next = cycles() + 2700000;   // 0.1 s per step

    for (;;) {
        if (cycles() >= next) {
            next += 2700000;
            MMIO(LEDS) = 1u << (pos % 6);
            pos++;
        }
        int c = uart_getc_nonblock();
        if (c >= 0) {
            printf("you typed: '%c' (0x%02x)\n", (char)c, c);
        }
    }
}
