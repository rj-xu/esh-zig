/* QEMU's RISC-V `virt` reset vector jumps to 0x80000000, so _start must be
 * the very first thing in the image rather than merely the ELF entry point. */
.section .init, "ax"
.globl _start
_start:
    .option norvc
    la sp, _STACK_TOP_
    call kmain
1:
    wfi
    j 1b
