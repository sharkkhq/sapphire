// tests/defogger/fixtures/bare/user_a64.asm — Tiny AArch64 Linux ELF for qemu-aarch64 -g RSP tests
// Assembled with: ./sapphire build --target aarch64 --map user_a64.map tests/defogger/fixtures/bare/user_a64.asm -o user_a64

org 0x400000

import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

_start:
    movz x0, #0x7788
    movk x0, #0x5566, lsl #16
    movk x0, #0x3344, lsl #32
    movk x0, #0x1122, lsl #48
    movz x1, #0xbabe
    movk x1, #0xcafe, lsl #16
    movk x1, #0xbeef, lsl #32
    movk x1, #0xdead, lsl #48
    movz x2, #0x42
bp_here:
    nop
    adr x3, g_val
    str x0, [x3]
    add x0, x0, #1
    movz x0, #0
    bl linux.exit

emit linux.text
align 4096
text_end:

rw_start:
    qword 0
file_end:

region bss, address=file_end
    g_val:   reserve u64, align=8
    bss_end: reserve u8[1], align=1
end
