//! Stage 2: minimal bootloader. Copies the firmware image from flash into
//! SRAM and transfers control to it.

const uart = @import("uart");

extern var _boot_bss_start: u8;
extern var _boot_bss_end: u8;

const FIRMWARE_FLASH: usize = 0x20200000;
const FIRMWARE_SRAM: usize = 0x80100000;
const FIRMWARE_WORDS: usize = 0x400000 / 4;

export fn bootmain() noreturn {
    clearBss();
    uart.init();
    write("bootloader: loading firmware\r\n");
    copyFirmware();
    write("bootloader: jumping to firmware\r\n");

    const entry: *const fn () callconv(.c) noreturn = @ptrFromInt(FIRMWARE_SRAM);
    entry();
}

fn clearBss() void {
    var cursor: [*]u8 = @ptrCast(&_boot_bss_start);
    const end: [*]u8 = @ptrCast(&_boot_bss_end);
    while (@intFromPtr(cursor) < @intFromPtr(end)) : (cursor += 1) cursor[0] = 0;
}

fn copyFirmware() void {
    const src: [*]const u32 = @ptrFromInt(FIRMWARE_FLASH);
    const dst: [*]volatile u32 = @ptrFromInt(FIRMWARE_SRAM);
    for (0..FIRMWARE_WORDS) |i| dst[i] = src[i];
}

fn write(bytes: []const u8) void {
    for (bytes) |byte| uart.putByte(byte);
}
