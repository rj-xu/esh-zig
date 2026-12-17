//! Minimal NS16550A driver for the QEMU `virt` RISC-V machine.
//! The UART is mapped at 0x10000000; registers are byte-wide.

const BASE: usize = 0x10000000;
const REG_THR: usize = 0x00; // Transmit Holding Register (write)
const REG_RBR: usize = 0x00; // Receive Buffer Register (read)
const REG_IER: usize = 0x01; // Interrupt Enable Register
const REG_FCR: usize = 0x02; // FIFO Control Register
const REG_LCR: usize = 0x03; // Line Control Register
const REG_LSR: usize = 0x05; // Line Status Register

const LSR_TX_READY: u8 = 1 << 5;
const LSR_RX_READY: u8 = 1 << 0;

inline fn reg(offset: usize) *volatile u8 {
    return @ptrFromInt(BASE + offset);
}

pub fn init() void {
    // esh uses the QEMU defaults; explicitly disable interrupts/FIFO and
    // select 8-N-1 so the behaviour is the same on real hardware.
    reg(REG_IER).* = 0;
    reg(REG_FCR).* = 0;
    reg(REG_LCR).* = 0x03;
}

pub fn putByte(byte: u8) void {
    while ((reg(REG_LSR).* & LSR_TX_READY) == 0) {}
    reg(REG_THR).* = byte;
}

pub fn getByte() u8 {
    while ((reg(REG_LSR).* & LSR_RX_READY) == 0) {}
    return reg(REG_RBR).*;
}
