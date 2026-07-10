#include <stdarg.h>
#include "runtime.h"

void uart_putc(char c)
{
    while (MMIO(UART_STATUS) & 1)
        ;                          // wait for the transmitter to go idle
    MMIO(UART_DATA) = (unsigned char)c;
}

int uart_getc_nonblock(void)
{
    if (MMIO(UART_STATUS) & 2)
        return (int)(MMIO(UART_DATA) & 0xff);
    return -1;
}

int uart_getc(void)
{
    int c;
    while ((c = uart_getc_nonblock()) < 0)
        ;
    return c;
}

void uart_puts(const char *s)
{
    while (*s)
        uart_putc(*s++);
}

unsigned long long cycles(void)
{
    unsigned lo = MMIO(CYCLE_LO);  // reading LO snapshots HI in hardware
    unsigned hi = MMIO(CYCLE_HI);
    return ((unsigned long long)hi << 32) | lo;
}

// ---------------------------------------------------------------------
// printf: just enough for real programs. Note there is no hardware
// divide on RV32I — gcc turns the % and / below into calls into libgcc
// (software division), which is why the Makefile links -lgcc.
// ---------------------------------------------------------------------
static void put_uint(unsigned v, unsigned base, int width, char pad)
{
    char buf[12];
    int n = 0;
    do {
        unsigned d = v % base;
        buf[n++] = (d < 10) ? ('0' + d) : ('a' + d - 10);
        v /= base;
    } while (v);
    while (n < width && n < (int)sizeof(buf))
        buf[n++] = pad;
    while (n--)
        uart_putc(buf[n]);
}

void printf(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    for (; *fmt; fmt++) {
        if (*fmt != '%') {
            if (*fmt == '\n')
                uart_putc('\r');   // terminals want CRLF
            uart_putc(*fmt);
            continue;
        }
        fmt++;
        char pad = ' ';
        int width = 0;
        if (*fmt == '0') { pad = '0'; fmt++; }
        while (*fmt >= '0' && *fmt <= '9') {
            width = width * 10 + (*fmt - '0');
            fmt++;
        }
        switch (*fmt) {
        case 'c': uart_putc((char)va_arg(ap, int)); break;
        case 's': {
            const char *s = va_arg(ap, const char *);
            uart_puts(s ? s : "(null)");
            break;
        }
        case 'd': {
            int v = va_arg(ap, int);
            if (v < 0) { uart_putc('-'); v = -v; }
            put_uint((unsigned)v, 10, width, pad);
            break;
        }
        case 'u': put_uint(va_arg(ap, unsigned), 10, width, pad); break;
        case 'x': put_uint(va_arg(ap, unsigned), 16, width, pad); break;
        case '%': uart_putc('%'); break;
        default:  uart_putc('%'); uart_putc(*fmt); break;
        }
    }
    va_end(ap);
}
