// runtime.h — the entire "operating system" of this machine.
//
// There is no OS: programs poke the memory-mapped peripheral registers
// directly. Addresses must match the decode table in rtl/soc.v.

#ifndef RUNTIME_H
#define RUNTIME_H

#define MMIO(addr) (*(volatile unsigned int *)(addr))

#define UART_DATA   0x10000000u  // write: send byte; read: last received byte
#define UART_STATUS 0x10000004u  // bit0: tx busy, bit1: rx byte available
#define LEDS        0x10000010u  // 6 bits
#define BUTTONS     0x10000014u  // 2 bits, 1 = pressed
#define CYCLE_LO    0x10000020u  // 64-bit cycle counter (read LO first)
#define CYCLE_HI    0x10000024u
#define SIM_EXIT    0x100000F0u  // simulation only

void uart_putc(char c);
int  uart_getc(void);            // blocking
int  uart_getc_nonblock(void);   // -1 if nothing waiting
void uart_puts(const char *s);

// Minimal printf: %c %s %d %u %x with optional zero-pad width (e.g. %08x)
void printf(const char *fmt, ...);

unsigned long long cycles(void);

#endif
