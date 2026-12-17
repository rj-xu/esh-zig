# esh-zig

参考 [google/esh](https://github.com/google/esh) 实现的 RISC‑V 64 裸机 UART shell，用 Zig 编写。采用业界常见的三段式启动结构：**bootrom → bootloader → firmware**，镜像从 QEMU `virt` 机器的 pflash 启动，运行时代码放在 SRAM 中。

## 三段式启动与内存布局

QEMU `virt` 的 pflash0 映射在 `0x20000000`，镜像必须正好 32 MiB；内置 MROM 在复位后直接跳到 flash 偏移 0。

| 阶段 | Flash 偏移 | 运行时地址 | 作用 |
| --- | --- | --- | --- |
| bootrom | `0x000000` | 原地执行 (`0x20000000`) | 把 bootloader 从 flash 拷贝到 SRAM `0x80000000` 并跳转 |
| bootloader | `0x100000` | `0x80000000`（1 MiB） | 初始化 UART，把 firmware 从 flash 拷贝到 SRAM `0x80100000` 并跳转 |
| firmware | `0x200000` | `0x80100000` | 交互式 UART shell |
| 保留 | `0x600000` 起 | — | 32 MiB  flash 的剩余空间 |

SRAM 从 `0x80000000` 开始；bootloader 栈在 `0x800FFFF0`，firmware 栈在 `0x80FFFFF0`。UART 仍是 NS16550A，MMIO `0x10000000`。

## 功能

- 三段镜像各自独立链接，由 `tools/mkflash.zig` 打包成 32 MiB pflash 镜像。
- 无 libc、无操作系统依赖；NS16550A 轮询驱动。
- 参考 esh 的核心交互：命令表、空白分词、行编辑（退格、ESC ↑/↓ 历史）、TAB 补全。
- 内建命令：`help [-l]`、`status`、`version`、`history`、`echo`、`add`。
- 平台无关的 shell 核心在 `src/root.zig`，可在主机上直接跑单元测试。

## 环境

- Zig 0.16.0
- QEMU 11.x（`qemu-system-riscv64`）
- 源码级调试：VSCode 的 LLDB DAP 扩展，或 `gdb-multiarch`

## 构建与测试

```powershell
zig build test   # 主机上运行 shell 核心单元测试，不需要 QEMU
zig build        # 生成三段镜像
```

产物在 `zig-out/bin/`：

| 文件 | 说明 |
| --- | --- |
| `flash.bin` | 32 MiB pflash 镜像，QEMU 直接加载 |
| `bootrom.bin` / `bootloader.bin` / `firmware.bin` | 各阶段原始二进制 |
| `bootrom` / `bootloader` / `esh` | 带 DWARF 的 ELF，用于调试 |

## 在 QEMU 中运行

```powershell
zig build run
```

等价于：

```
qemu-system-riscv64 -M virt,pflash0=pflash0 -bios none \
  -blockdev node-name=pflash0,driver=file,read-only=on,filename=zig-out/bin/flash.bin \
  -nographic -monitor none
```

串口会先输出：

```
bootloader: loading firmware
bootloader: jumping to firmware
esh>
```

然后输入命令：

```
help
help -l
status
version
echo hello world
add 20 22
history
```

按键：`Backspace` 删除，`TAB` 补全/列出命令，`↑`/`↓` 翻阅历史，`Enter` 执行。

### QEMU 不在 PATH 时

构建脚本依次查找 `-Dqemu=<路径>`、`QEMU_RISCV`、`QEMU_SYSTEM_RISCV64_PATH`、`PATH`，以及 scoop 目录。例如：

```powershell
zig build run -Dqemu=C:\Users\Rongj\scoop\apps\qemu\current\qemu-system-riscv64.exe
```

## 调试

```powershell
zig build debug
```

QEMU 以 `-S -gdb tcp::1234` 启动并暂停，等待调试器连接。复位时 CPU 在 QEMU 内置 MROM（`0x1000`），随后依次执行 bootrom（`0x20000000`）、bootloader（`0x80000000`）、firmware（`0x80100000`）。三段是独立 ELF、地址不重叠，想调试前两段必须把它们的符号也加载进来，否则 Continue 会一路跑到 firmware。

### VSCode（LLDB DAP）

`.vscode/launch.json` 按阶段提供三个配置，分别加载对应 ELF 并在该阶段入口下**硬件断点**：

- `Debug bootrom (stage 1)`：停在 `0x20000000` 的 `_start`，可单步 `src/bootrom/start.S`。
- `Debug bootloader (stage 2)`：停在 `bootmain`（`src/bootloader/main.zig`）。
- `Debug firmware (stage 3)`：停在 `kmain`（`src/main.zig`）。

硬件断点是必需的：软件断点写进 SRAM 后会被上一阶段的拷贝覆盖，写进 pflash 又会因只读而失效。连接后按 F5 继续即可命中对应阶段的断点。

`tasks.json` 会自动构建、启动 QEMU、调试结束后关闭 QEMU；选好配置按 F5 即可。需要扩展 `llvm-vs-code-extensions.lldb-dap`；本机 scoop 的 `lldb-dap.exe` 依赖 Python，已通过 scoop 安装 Python 并加入 PATH。

### 命令行 GDB

```
gdb-multiarch zig-out/bin/esh
(gdb) set architecture riscv:rv64
(gdb) target remote localhost:1234
(gdb) break kmain
(gdb) continue
```

已验证断点命中 `main.kmain`（`src/main.zig:16`），寄存器与调用栈可正常查看。

## 目录

| 路径 | 说明 |
| --- | --- |
| `build.zig` | 三段目标、镜像打包、QEMU `run` / `debug`、主机测试 |
| `src/bootrom/` | 第一阶段：flash 中原地执行的复位代码 |
| `src/bootloader/` | 第二阶段：加载 firmware 到 SRAM |
| `src/start.S` / `src/main.zig` | 第三阶段 firmware 入口与 `kmain` |
| `src/linker.ld` | firmware 的 SRAM 布局 |
| `src/uart.zig` | NS16550A 驱动 |
| `src/root.zig` | shell 核心与单元测试 |
| `tools/mkflash.zig` | 生成 32 MiB pflash 镜像的构建工具 |
| `scripts/` | QEMU 启动/关闭 PowerShell 脚本 |
| `.vscode/` | LLDB DAP 启动配置与 VSCode 任务定义 |

## 限制

与 esh 一致：不支持引号、转义、管道、重定向或脚本；分词只按空格/TAB 切分，参数上限 16 个，历史默认 8 条。
