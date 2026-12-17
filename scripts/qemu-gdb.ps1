param([string]$WorkspaceFolder)

$qemu = 'C:\Users\Rongj\scoop\apps\qemu\current\qemu-system-riscv64.exe'
$flash = Join-Path $WorkspaceFolder 'zig-out/bin/flash.bin'
$blockdev = "node-name=pflash0,driver=file,read-only=on,filename=$flash"

Start-Process -FilePath $qemu -ArgumentList @('-M', 'virt,pflash0=pflash0', '-bios', 'none', '-blockdev', $blockdev, '-nographic', '-monitor', 'none', '-S', '-gdb', 'tcp::1234') -PassThru | Out-Null
Write-Host 'QEMU_GDB_READY'
