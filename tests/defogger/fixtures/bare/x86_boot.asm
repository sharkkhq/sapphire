// tests/defogger/fixtures/bare/x86_boot.asm — Tiny 16-bit BIOS boot sector for headless qemu-system-x86_64 RSP tests
// Assembled with: ./sapphire build --target x86 tests/defogger/fixtures/bare/x86_boot.asm -o x86_boot.bin
// Loaded by SeaBIOS at 0x7c00 (CS=0, IP=0x7c00). Sets known GP regs, hits bp_here, then stores to [0x0500] in a loop.

bits 16
org 0x7c00

boot_start:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7c00

    mov ax, 0x1234
    mov bx, 0x5678
    mov cx, 0x9abc
    mov dx, 0xdef0

bp_here:
    nop
store_loop:
    mov word [0x0500], ax
    inc ax
    jmp store_loop

// Pad to 510 bytes and emit BIOS boot signature 0xAA55
pad_start:
    fill 510 - 31, 0
    byte 0x55, 0xAA
sig_end:
    assert (sig_end - boot_start) == 512
