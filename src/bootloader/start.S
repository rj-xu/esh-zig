/* Stage 2: bootloader, copied to SRAM by the bootrom. */
.section .init, "ax"
.globl _start
_start:
    .option norvc
    la sp, _BOOTLOADER_STACK_TOP_
    call bootmain
1:
    wfi
    j 1b
