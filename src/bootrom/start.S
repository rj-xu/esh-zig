/* Stage 1: mask-ROM equivalent, executed in place from pflash at 0x20000000.
 * QEMU's built-in MROM jumps directly to flash offset 0. */
.section .text.bootrom, "ax"
.globl _start
_start:
    .option norvc
    li t0, 0x80000000          /* SRAM destination: bootloader */
    li t1, 0x20100000          /* flash: bootloader image */
    li t2, 262144              /* 1 MiB / 4 */
1:
    lw a0, 0(t1)
    sw a0, 0(t0)
    addi t1, t1, 4
    addi t0, t0, 4
    addi t2, t2, -1
    bnez t2, 1b
    li t0, 0x80000000
    jr t0
