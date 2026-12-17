const std = @import("std");
const uart = @import("uart.zig");
const shell = @import("root.zig");

extern var _bss_start: u8;
extern var _bss_end: u8;

pub const std_options: std.Options = .{
    .logFn = uartLogFn,
};

pub const panic = std.debug.FullPanic(firmwarePanic);

/// Called by src/start.S after it sets up the stack.
export fn kmain() noreturn {
    clearBss();
    uart.init();

    const io = shell.IO{
        .readByte = uart.getByte,
        .writeByte = uart.putByte,
    };
    shell.run(io);
}

fn clearBss() void {
    var cursor: [*]u8 = @ptrCast(&_bss_start);
    const end: [*]u8 = @ptrCast(&_bss_end);
    while (@intFromPtr(cursor) < @intFromPtr(end)) : (cursor += 1) cursor[0] = 0;
}

fn writeUart(bytes: []const u8) void {
    for (bytes) |byte| uart.putByte(byte);
}

fn uartLogFn(
    comptime level: std.log.Level,
    comptime scope: @EnumLiteral(),
    comptime format: []const u8,
    args: anytype,
) void {
    _ = level;
    _ = scope;
    var buffer: [256]u8 = undefined;
    const message = std.fmt.bufPrint(&buffer, format, args) catch "log message truncated\r\n";
    writeUart(message);
}

fn firmwarePanic(message: []const u8, _: ?usize) noreturn {
    writeUart("panic: ");
    writeUart(message);
    writeUart("\r\n");
    while (true) {}
}
