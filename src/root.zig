//! Platform-independent core of the eSh-inspired shell.
//!
//! The firmware root (src/main.zig) supplies real byte I/O; unit tests supply
//! a mock. Nothing here depends on an OS, allocator, or libc.

const std = @import("std");

pub const LINE_BUFF_SIZE: usize = 64;
pub const MAX_ARG_COUNT: usize = 16;
pub const HISTORY_COUNT: usize = 8;
pub const PROMPT = "esh> ";

pub const IO = struct {
    readByte: *const fn () u8,
    writeByte: *const fn (u8) void,
};

fn write(io: IO, bytes: []const u8) void {
    for (bytes) |byte| io.writeByte(byte);
}

fn isSpace(byte: u8) bool {
    return byte == ' ' or byte == '\t' or byte == '\r' or byte == '\n';
}

/// Split `line` in place on whitespace, mirroring esh's `parse_line`.
pub fn tokenize(line: []u8, argv: [][]const u8) []const []const u8 {
    var count: usize = 0;
    var i: usize = 0;
    while (i < line.len and count < argv.len) {
        while (i < line.len and isSpace(line[i])) : (i += 1) line[i] = 0;
        if (i >= line.len) break;
        const start = i;
        while (i < line.len and !isSpace(line[i])) : (i += 1) {}
        argv[count] = line[start..i];
        count += 1;
        if (i < line.len) {
            line[i] = 0;
            i += 1;
        }
    }
    return argv[0..count];
}

pub const Shell = struct {
    line: [LINE_BUFF_SIZE]u8 = undefined,
    len: usize = 0,

    history: [HISTORY_COUNT][LINE_BUFF_SIZE]u8 = undefined,
    history_lens: [HISTORY_COUNT]usize = [_]usize{0} ** HISTORY_COUNT,
    history_head: usize = 0,
    history_len: usize = 0,
    /// 0 means the live (possibly edited) line, 1 is the newest history entry.
    history_pos: usize = 0,

    esc_state: EscState = .none,
    last_status: i32 = 0,

    const EscState = enum { none, esc, bracket };

    pub fn prompt(self: *Shell, io: IO) void {
        _ = self;
        write(io, PROMPT);
    }

    /// Feed one byte from the UART into the line editor.
    pub fn feed(self: *Shell, io: IO, byte: u8) void {
        switch (self.esc_state) {
            .none => switch (byte) {
                '\r', '\n' => self.executeLine(io),
                0x7f, 0x08 => self.backspace(io),
                '\t' => self.complete(io),
                0x1b => self.esc_state = .esc,
                else => if (byte >= 0x20 and byte < 0x7f) self.insert(io, byte),
            },
            .esc => {
                self.esc_state = if (byte == '[') .bracket else .none;
            },
            .bracket => {
                self.esc_state = .none;
                switch (byte) {
                    'A' => self.historyUp(io),
                    'B' => self.historyDown(io),
                    // Left/right arrows are ignored, just like esh.
                    else => {},
                }
            },
        }
    }

    fn insert(self: *Shell, io: IO, byte: u8) void {
        if (self.len >= LINE_BUFF_SIZE) return;
        self.line[self.len] = byte;
        self.len += 1;
        io.writeByte(byte);
    }

    fn backspace(self: *Shell, io: IO) void {
        if (self.len == 0) return;
        self.len -= 1;
        write(io, "\x08 \x08");
    }

    fn redraw(self: *Shell, io: IO) void {
        write(io, "\r");
        self.prompt(io);
        write(io, self.line[0..self.len]);
        write(io, "\x1b[K");
    }

    pub fn pushHistory(self: *Shell, text: []const u8) void {
        if (text.len == 0) return;
        const count = @min(text.len, LINE_BUFF_SIZE);
        @memcpy(self.history[self.history_head][0..count], text[0..count]);
        self.history_lens[self.history_head] = count;
        self.history_head = (self.history_head + 1) % HISTORY_COUNT;
        if (self.history_len < HISTORY_COUNT) self.history_len += 1;
    }

    /// `recency` 0 is the most recent entry.
    pub fn historyEntry(self: *const Shell, recency: usize) []const u8 {
        const index = (self.history_head + HISTORY_COUNT - 1 - recency) % HISTORY_COUNT;
        return self.history[index][0..self.history_lens[index]];
    }

    fn loadLine(self: *Shell, text: []const u8) void {
        const count = @min(text.len, LINE_BUFF_SIZE);
        @memcpy(self.line[0..count], text[0..count]);
        self.len = count;
    }

    fn historyUp(self: *Shell, io: IO) void {
        if (self.history_len == 0) return;
        if (self.history_pos < self.history_len) self.history_pos += 1;
        self.loadLine(self.historyEntry(self.history_pos - 1));
        self.redraw(io);
    }

    fn historyDown(self: *Shell, io: IO) void {
        if (self.history_pos == 0) return;
        self.history_pos -= 1;
        if (self.history_pos == 0) {
            self.len = 0;
        } else {
            self.loadLine(self.historyEntry(self.history_pos - 1));
        }
        self.redraw(io);
    }

    fn complete(self: *Shell, io: IO) void {
        const prefix = self.line[0..self.len];
        var matches: usize = 0;
        var last_match: usize = 0;
        for (commands, 0..) |cmd, index| {
            if (std.mem.startsWith(u8, cmd.name, prefix)) {
                matches += 1;
                last_match = index;
            }
        }
        if (matches == 1) {
            self.loadLine(commands[last_match].name);
            self.redraw(io);
        } else if (matches > 1) {
            write(io, "\r\n");
            for (commands) |cmd| {
                if (std.mem.startsWith(u8, cmd.name, prefix)) {
                    write(io, cmd.name);
                    write(io, "  ");
                }
            }
            write(io, "\r\n");
            self.redraw(io);
        }
    }

    fn executeLine(self: *Shell, io: IO) void {
        write(io, "\r\n");
        if (self.len > 0) {
            self.pushHistory(self.line[0..self.len]);
            var argv_buf: [MAX_ARG_COUNT][]const u8 = undefined;
            const argv = tokenize(self.line[0..self.len], &argv_buf);
            if (argv.len > 0) {
                if (findCommand(argv[0])) |index| {
                    self.last_status = commands[index].func(io, self, argv);
                } else {
                    write(io, "command not found: ");
                    write(io, argv[0]);
                    write(io, "\r\n");
                    self.last_status = 1;
                }
            }
        }
        self.len = 0;
        self.history_pos = 0;
        self.prompt(io);
    }
};

pub const CommandFn = *const fn (io: IO, sh: *Shell, args: []const []const u8) i32;

pub const Command = struct {
    name: []const u8,
    help: []const u8,
    func: CommandFn,
};

fn cmdHelp(io: IO, sh: *Shell, args: []const []const u8) i32 {
    _ = sh;
    const verbose = args.len > 1 and std.mem.eql(u8, args[1], "-l");
    for (commands) |cmd| {
        var buffer: [160]u8 = undefined;
        const line = if (verbose)
            std.fmt.bufPrint(&buffer, "{s} - {s}\r\n", .{ cmd.name, cmd.help }) catch cmd.name
        else
            std.fmt.bufPrint(&buffer, "{s}\r\n", .{cmd.name}) catch cmd.name;
        write(io, line);
    }
    return 0;
}

fn cmdStatus(io: IO, sh: *Shell, args: []const []const u8) i32 {
    _ = args;
    var buffer: [32]u8 = undefined;
    write(io, std.fmt.bufPrint(&buffer, "{d}\r\n", .{sh.last_status}) catch "?\r\n");
    return sh.last_status;
}

fn cmdVersion(io: IO, sh: *Shell, args: []const []const u8) i32 {
    _ = sh;
    _ = args;
    write(io, "esh-zig 0.1.0 (riscv64 bare metal)\r\n");
    return 0;
}

fn cmdHistory(io: IO, sh: *Shell, args: []const []const u8) i32 {
    _ = args;
    var recency: usize = sh.history_len;
    var number: usize = 1;
    while (recency > 0) {
        recency -= 1;
        var buffer: [24]u8 = undefined;
        write(io, std.fmt.bufPrint(&buffer, "{d} ", .{number}) catch "");
        write(io, sh.historyEntry(recency));
        write(io, "\r\n");
        number += 1;
    }
    return 0;
}

fn cmdEcho(io: IO, sh: *Shell, args: []const []const u8) i32 {
    _ = sh;
    for (args[1..], 0..) |arg, index| {
        if (index > 0) write(io, " ");
        write(io, arg);
    }
    write(io, "\r\n");
    return 0;
}

fn cmdAdd(io: IO, sh: *Shell, args: []const []const u8) i32 {
    _ = sh;
    if (args.len != 3) {
        write(io, "usage: add <int> <int>\r\n");
        return 1;
    }
    const a = std.fmt.parseInt(i64, args[1], 10) catch {
        write(io, "invalid integer\r\n");
        return 1;
    };
    const b = std.fmt.parseInt(i64, args[2], 10) catch {
        write(io, "invalid integer\r\n");
        return 1;
    };
    var buffer: [48]u8 = undefined;
    write(io, std.fmt.bufPrint(&buffer, "{d}\r\n", .{a + b}) catch "overflow\r\n");
    return 0;
}

pub const commands = [_]Command{
    .{ .name = "help", .help = "list commands (help -l for details)", .func = cmdHelp },
    .{ .name = "status", .help = "show exit status of last command", .func = cmdStatus },
    .{ .name = "version", .help = "show firmware version", .func = cmdVersion },
    .{ .name = "history", .help = "show command history", .func = cmdHistory },
    .{ .name = "echo", .help = "print arguments", .func = cmdEcho },
    .{ .name = "add", .help = "add two integers", .func = cmdAdd },
};

fn findCommand(name: []const u8) ?usize {
    for (commands, 0..) |cmd, index| {
        if (std.mem.eql(u8, name, cmd.name)) return index;
    }
    return null;
}

pub fn run(io: IO) noreturn {
    var shell = Shell{};
    shell.prompt(io);
    while (true) shell.feed(io, io.readByte());
}

const Mock = struct {
    var input: []const u8 = "";
    var pos: usize = 0;
    var output_buf: [2048]u8 = undefined;
    var out_len: usize = 0;

    fn reset(text: []const u8) void {
        input = text;
        pos = 0;
        out_len = 0;
    }

    fn readByte() u8 {
        if (pos >= input.len) return 0;
        defer pos += 1;
        return input[pos];
    }

    fn writeByte(byte: u8) void {
        if (out_len < output_buf.len) {
            output_buf[out_len] = byte;
            out_len += 1;
        }
    }

    fn io() IO {
        return .{ .readByte = readByte, .writeByte = writeByte };
    }

    fn output() []const u8 {
        return output_buf[0..out_len];
    }
};

test "tokenize splits on whitespace" {
    var line: [LINE_BUFF_SIZE]u8 = undefined;
    const text = "  echo   hello\tworld  ";
    @memcpy(line[0..text.len], text);
    var argv: [MAX_ARG_COUNT][]const u8 = undefined;
    const args = tokenize(line[0..text.len], &argv);
    try std.testing.expectEqual(@as(usize, 3), args.len);
    try std.testing.expectEqualStrings("echo", args[0]);
    try std.testing.expectEqualStrings("hello", args[1]);
    try std.testing.expectEqualStrings("world", args[2]);
}

test "known commands execute, unknown commands report an error" {
    Mock.reset("echo hi there\rbogus\rstatus\r");
    var sh = Shell{};
    while (Mock.pos < Mock.input.len) sh.feed(Mock.io(), Mock.readByte());
    const out = Mock.output();
    try std.testing.expect(std.mem.indexOf(u8, out, "hi there") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "command not found: bogus") != null);
    try std.testing.expectEqual(@as(i32, 1), sh.last_status);
}

test "backspace at an empty line is ignored" {
    Mock.reset("");
    var sh = Shell{};
    sh.feed(Mock.io(), 0x7f);
    try std.testing.expectEqual(@as(usize, 0), sh.len);
    try std.testing.expectEqual(@as(usize, 0), Mock.out_len);
}

test "history ring buffer wraps at capacity" {
    var sh = Shell{};
    var i: usize = 0;
    while (i < HISTORY_COUNT + 2) : (i += 1) {
        var buffer: [8]u8 = undefined;
        const text = std.fmt.bufPrint(&buffer, "cmd{d}", .{i}) catch unreachable;
        sh.pushHistory(text);
    }
    try std.testing.expectEqual(HISTORY_COUNT, sh.history_len);
    try std.testing.expectEqualStrings("cmd9", sh.historyEntry(0));
    try std.testing.expectEqualStrings("cmd2", sh.historyEntry(HISTORY_COUNT - 1));
}

test "up arrow walks back through history" {
    Mock.reset("");
    var sh = Shell{};
    sh.pushHistory("echo one");
    sh.pushHistory("echo two");
    sh.feed(Mock.io(), 0x1b);
    sh.feed(Mock.io(), '[');
    sh.feed(Mock.io(), 'A');
    try std.testing.expectEqualStrings("echo two", sh.line[0..sh.len]);
    sh.feed(Mock.io(), 0x1b);
    sh.feed(Mock.io(), '[');
    sh.feed(Mock.io(), 'A');
    try std.testing.expectEqualStrings("echo one", sh.line[0..sh.len]);
}

test "tab completion: unique match fills in, ambiguous match lists" {
    Mock.reset("");
    var sh = Shell{};
    sh.insert(Mock.io(), 'h');
    sh.insert(Mock.io(), 'e');
    sh.feed(Mock.io(), '\t');
    try std.testing.expectEqualStrings("help", sh.line[0..sh.len]);

    Mock.reset("");
    var sh2 = Shell{};
    sh2.insert(Mock.io(), 'h');
    sh2.feed(Mock.io(), '\t');
    const out = Mock.output();
    try std.testing.expect(std.mem.indexOf(u8, out, "help") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "history") != null);
    try std.testing.expectEqualStrings("h", sh2.line[0..sh2.len]);
}

test "add command parses integers" {
    Mock.reset("add 20 22\radd 1 x\rstatus\r");
    var sh = Shell{};
    while (Mock.pos < Mock.input.len) sh.feed(Mock.io(), Mock.readByte());
    const out = Mock.output();
    try std.testing.expect(std.mem.indexOf(u8, out, "42") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "invalid integer") != null);
    try std.testing.expectEqual(@as(i32, 1), sh.last_status);
}
