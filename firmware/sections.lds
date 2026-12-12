
/*
 * Firmware memory layout for the RISC-V SoC.
 *
 * Physical RAM: 4 KiB (1024 x 32-bit words)
 * Firmware region: 3 KiB
 * Reserved stack: 1 KiB
 */

MEMORY
{
    firmware (rwx) : ORIGIN = 0x00000000, LENGTH = 3K
}

/* Reserve the upper 1 KiB of RAM for the downward-growing stack. */
__stack_bottom = ORIGIN(firmware) + LENGTH(firmware);
__stack_top    = 0x00001000;

SECTIONS
{
    .memory :
    {
        . = ORIGIN(firmware);

        /* Keep the startup code at address zero. */
        KEEP(*start.o(.text))

        /* Program instructions. */
        *(.text .text.*)

        /* Constant data, including firmware strings. */
        *(.rodata .rodata.*)
        *(.srodata .srodata.*)

        /* Initialized data. */
        *(.data .data.*)
        *(.sdata .sdata.*)

        /* Zero-initialized data. */
        . = ALIGN(4);
        __bss_start = .;

        *(.bss .bss.*)
        *(.sbss .sbss.*)
        *(COMMON)

        . = ALIGN(4);
        __bss_end = .;

        __firmware_end = .;
    } > firmware

    /* Compiler and object-file metadata is not runtime firmware. */
    /DISCARD/ :
    {
        *(.comment)
        *(.note*)
        *(.riscv.attributes)
    }

    ASSERT(__firmware_end <= __stack_bottom,
           "Firmware overlaps reserved stack region")
}
