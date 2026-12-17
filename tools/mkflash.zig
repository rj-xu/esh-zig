//! Assemble the 32 MiB pflash image from the three stage binaries.
const std = @import("std");
const Io = std.Io;

const FLASH_SIZE: usize = 32 * 1024 * 1024;
const BOOTLOADER_OFFSET: u64 = 0x00100000;
const FIRMWARE_OFFSET: u64 = 0x00200000;
const BOOTLOADER_MAX: usize = 0x00100000;
const FIRMWARE_MAX: usize = 0x00400000;

pub fn main(init: std.process.Init) !void {
    const gpa = init.arena.allocator();
    const args = try init.minimal.args.toSlice(gpa);
    if (args.len != 5) return error.Usage;

    const dir = Io.Dir.cwd();
    const bootrom = try dir.readFileAlloc(init.io, args[2], gpa, .unlimited);
    const bootloader = try dir.readFileAlloc(init.io, args[3], gpa, .unlimited);
    const firmware = try dir.readFileAlloc(init.io, args[4], gpa, .unlimited);
    if (bootrom.len > BOOTLOADER_OFFSET) return error.BootromTooLarge;
    if (bootloader.len > BOOTLOADER_MAX) return error.BootloaderTooLarge;
    if (firmware.len > FIRMWARE_MAX) return error.FirmwareTooLarge;

    var file = try dir.createFile(init.io, args[1], .{ .truncate = true });
    defer file.close(init.io);

    var buffer: [64 * 1024]u8 = undefined;
    var writer: Io.File.Writer = .init(file, init.io, &buffer);
    const out = &writer.interface;
    var zeros: [64 * 1024]u8 = undefined;
    @memset(&zeros, 0);

    var remaining = FLASH_SIZE;
    while (remaining > 0) {
        const n = @min(remaining, zeros.len);
        try out.writeAll(zeros[0..n]);
        remaining -= n;
    }

    try writer.seekTo(0);
    try out.writeAll(bootrom);
    try writer.seekTo(BOOTLOADER_OFFSET);
    try out.writeAll(bootloader);
    try writer.seekTo(FIRMWARE_OFFSET);
    try out.writeAll(firmware);
    try out.flush();
}
