.section .text
.globl start

start:
    # Initialize stack pointer to the top of 4 KiB RAM.
    la sp, __stack_top

    # Initialize the BSS section to zero.
    la t0, __bss_start
    la t1, __bss_end

clear_bss:
    bgeu t0, t1, bss_done
    sw zero, 0(t0)
    addi t0, t0, 4
    j clear_bss

bss_done:
    # Enter the C application.
    call main

    # Stop execution if main returns.
    ebreak
