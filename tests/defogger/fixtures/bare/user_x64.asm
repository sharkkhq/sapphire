// tests/defogger/fixtures/bare/user_x64.asm — Tiny x86-64 Linux ELF for qemu-x86_64 -g RSP tests
// Assembled with: ./kyogre as --arch x86 --abi sysv_x64 -I . --map user_x64.map tests/defogger/fixtures/bare/user_x64.asm -o user_x64

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

_start:
    mov rax, 0x1122334455667788
    mov rbx, 0xdeadbeefcafebabe
    mov rcx, 0x42
bp_here:
    nop
    lea rdx, [g_val]
    mov qword [rdx], rax
    add rax, 1
    xor edi, edi
    call linux.exit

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
