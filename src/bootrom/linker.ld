ENTRY(_start)

MEMORY
{
    FLASH (rx) : ORIGIN = 0x20000000, LENGTH = 1M
}

SECTIONS
{
    .text : ALIGN(4) {
        KEEP(*(.text.bootrom))
        *(.text .text.*)
    } > FLASH

    .rodata : ALIGN(4) {
        *(.rodata .rodata.*)
    } > FLASH

    /DISCARD/ : {
        *(.comment)
        *(.note .note.*)
        *(.eh_frame*)
    }
}
