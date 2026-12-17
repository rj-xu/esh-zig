const std = @import("std");

/// Resolve a host tool, checking -D<name>, the environment, PATH, then the
/// scoop installation directory used on this machine.
fn findTool(b: *std.Build, comptime name: []const u8, scoop_dir: []const u8) []const u8 {
    if (b.option([]const u8, name, "path to " ++ name)) |path| return path;
    const environ: std.process.Environ = .{ .block = .global };
    const env_name = std.fmt.allocPrint(b.allocator, "{s}_PATH", .{name}) catch @panic("OOM");
    if (environ.getAlloc(b.allocator, env_name)) |path| return path else |_| {}
    return b.findProgram(&.{name}, &.{scoop_dir}) catch {
        std.debug.panic("{s} not found; install it or pass -D{s}=<path>", .{ name, name });
    };
}

fn findQemu(b: *std.Build) []const u8 {
    if (b.option([]const u8, "qemu", "path to qemu-system-riscv64")) |path| return path;
    return findTool(b, "qemu-system-riscv64", "C:\\Users\\Rongj\\scoop\\apps\\qemu\\current");
}

fn findObjcopy(b: *std.Build) []const u8 {
    return findTool(b, "llvm-objcopy", "C:\\Users\\Rongj\\scoop\\apps\\llvm\\current\\bin");
}

fn addStageExe(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    name: []const u8,
    root: []const u8,
    asm_file: []const u8,
    script: []const u8,
) *std.Build.Step.Compile {
    const exe = b.addExecutable(.{
        .name = name,
        .root_module = b.createModule(.{
            .root_source_file = b.path(root),
            .target = target,
            .optimize = optimize,
            .strip = false,
            .code_model = .medany,
            .pic = false,
        }),
    });
    exe.entry = .{ .symbol_name = "_start" };
    exe.root_module.addAssemblyFile(b.path(asm_file));
    exe.setLinkerScript(b.path(script));
    return exe;
}

fn toRawBinary(b: *std.Build, exe: *std.Build.Step.Compile, name: []const u8, objcopy: []const u8) std.Build.LazyPath {
    const convert = b.addSystemCommand(&.{ objcopy, "-O", "binary" });
    convert.addFileArg(exe.getEmittedBin());
    return convert.addOutputFileArg(name);
}

pub fn build(b: *std.Build) void {
    const target = b.resolveTargetQuery(.{
        .cpu_arch = .riscv64,
        .os_tag = .freestanding,
        .abi = .none,
    });
    const optimize = b.standardOptimizeOption(.{});

    // Three independent stages, each linked at its own address.
    const bootrom = addStageExe(b, target, optimize, "bootrom", "src/bootrom/root.zig", "src/bootrom/start.S", "src/bootrom/linker.ld");
    const bootloader = addStageExe(b, target, optimize, "bootloader", "src/bootloader/main.zig", "src/bootloader/start.S", "src/bootloader/linker.ld");
    const firmware = addStageExe(b, target, optimize, "esh", "src/main.zig", "src/start.S", "src/linker.ld");

    const uart_mod = b.createModule(.{
        .root_source_file = b.path("src/uart.zig"),
        .target = target,
        .optimize = optimize,
    });
    bootloader.root_module.addImport("uart", uart_mod);

    b.installArtifact(firmware);
    b.installArtifact(bootrom);
    b.installArtifact(bootloader);

    const objcopy = findObjcopy(b);
    const bootrom_bin = toRawBinary(b, bootrom, "bootrom.bin", objcopy);
    const bootloader_bin = toRawBinary(b, bootloader, "bootloader.bin", objcopy);
    const firmware_bin = toRawBinary(b, firmware, "firmware.bin", objcopy);

    const mkflash = b.addExecutable(.{
        .name = "mkflash",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/mkflash.zig"),
            .target = b.graph.host,
            .optimize = optimize,
        }),
    });
    const pack = b.addRunArtifact(mkflash);
    const flash_bin = pack.addOutputFileArg("flash.bin");
    pack.addFileArg(bootrom_bin);
    pack.addFileArg(bootloader_bin);
    pack.addFileArg(firmware_bin);

    const install = b.getInstallStep();
    for ([_]std.Build.LazyPath{ bootrom_bin, bootloader_bin, firmware_bin, flash_bin }, 0..) |file, i| {
        const names = [_][]const u8{ "bootrom.bin", "bootloader.bin", "firmware.bin", "flash.bin" };
        const dest = std.fmt.allocPrint(b.allocator, "bin/{s}", .{names[i]}) catch @panic("OOM");
        install.dependOn(&b.addInstallFile(file, dest).step);
    }

    // Host-side tests for the platform-independent shell core.
    const test_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = b.graph.host,
        .optimize = optimize,
    });
    const test_exe = b.addTest(.{ .root_module = test_mod });
    const test_step = b.step("test", "Run shell core unit tests on the host");
    test_step.dependOn(&b.addRunArtifact(test_exe).step);

    const qemu = findQemu(b);
    const blockdev_prefix = "node-name=pflash0,driver=file,read-only=on,filename=";

    const run_step = b.step("run", "Boot the three-stage image in QEMU (UART on stdio)");
    const run_cmd = b.addSystemCommand(&.{
        qemu, "-M", "virt,pflash0=pflash0", "-bios", "none", "-blockdev",
    });
    run_cmd.addPrefixedFileArg(blockdev_prefix, flash_bin);
    run_cmd.addArgs(&.{ "-nographic", "-monitor", "none" });
    run_cmd.step.dependOn(&pack.step);
    run_step.dependOn(&run_cmd.step);

    const debug_step = b.step("debug", "Boot three-stage image, paused with GDB stub on tcp::1234");
    const debug_cmd = b.addSystemCommand(&.{
        qemu, "-M", "virt,pflash0=pflash0", "-bios", "none", "-blockdev",
    });
    debug_cmd.addPrefixedFileArg(blockdev_prefix, flash_bin);
    debug_cmd.addArgs(&.{ "-nographic", "-monitor", "none", "-S", "-gdb", "tcp::1234" });
    debug_cmd.step.dependOn(&pack.step);
    debug_step.dependOn(&debug_cmd.step);
}
