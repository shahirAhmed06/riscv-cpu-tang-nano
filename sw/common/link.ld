/* link.ld — tells the linker where things live in OUR memory map.
 *
 * The CPU starts executing at address 0 (the reset vector in cpu.v),
 * so the startup code must be the first thing in RAM. Code, constants,
 * initialized data, and zero-initialized data (.bss) all share the one
 * 32 KB RAM; the stack grows downward from the very top.
 */

ENTRY(_start)

MEMORY
{
    RAM (rwx) : ORIGIN = 0x00000000, LENGTH = 32K
}

SECTIONS
{
    .text : {
        *(.text.start)      /* crt0 first — this is what sits at address 0 */
        *(.text*)
    } > RAM

    .rodata : {
        *(.rodata*)
        *(.srodata*)
    } > RAM

    .data : {
        *(.data*)
        *(.sdata*)
    } > RAM

    .bss (NOLOAD) : {
        . = ALIGN(4);
        _sbss = .;
        *(.bss*)
        *(.sbss*)
        *(COMMON)
        . = ALIGN(4);
        _ebss = .;
    } > RAM

    _end = .;
}

PROVIDE(_stack_top = ORIGIN(RAM) + LENGTH(RAM));
