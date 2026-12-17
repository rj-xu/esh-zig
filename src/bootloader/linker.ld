ENTRY(_start)

MEMORY
{
    SRAM (rwx) : ORIGIN = 0x80000000, LENGTH = 1M
}

SECTIONS
{
    .text : ALIGN(16) {
        KEEP(*(.init))
        *(.text .text.*)
    } > SRAM

    .rodata : ALIGN(16) {
        *(.rodata .rodata.*)
    } > SRAM

    .data : ALIGN(16) {
        *(.data .data.*)
    } > SRAM

    .bss (NOLOAD) : ALIGN(16) {
        _boot_bss_start = .;
        *(.bss .bss.*)
        *(COMMON)
        _boot_bss_end = .;
    } > SRAM

    /DISCARD/ : {
        *(.comment)
        *(.note .note.*)
        *(.eh_frame*)
    }

    _BOOTLOADER_STACK_TOP_ = ORIGIN(SRAM) + LENGTH(SRAM) - 16;
}
