ENTRY(_start)

MEMORY
{
    RAM (rwx) : ORIGIN = 0x80100000, LENGTH = 0xF00000
}

SECTIONS
{
    .text : ALIGN(16) {
        KEEP(*(.init))
        KEEP(*(.text.init))
        *(.text .text.*)
    } > RAM

    .rodata : ALIGN(16) {
        *(.rodata .rodata.*)
        *(.srodata .srodata.*)
        *(.eh_frame)
    } > RAM

    .data : ALIGN(16) {
        *(.data .data.*)
        *(.sdata .sdata.*)
    } > RAM

    .bss (NOLOAD) : ALIGN(16) {
        _bss_start = .;
        *(.bss .bss.*)
        *(.sbss .sbss.*)
        *(COMMON)
        _bss_end = .;
    } > RAM

    /DISCARD/ : {
        *(.comment)
        *(.note .note.*)
    }

    _STACK_TOP_ = ORIGIN(RAM) + LENGTH(RAM) - 16;
}
