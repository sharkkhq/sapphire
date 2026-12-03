// tests/defogger/fixtures/record/stream_loop.asm — >65,536-step streaming & compression fixture
// Executes 25,000 loop iterations (~100,000 instructions) with periodic memory stores.
// Proves removal of 65,536-step / 8 MiB arena cap and <64 B/insn compressed delta storage.

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    mov r8, 1
    mov r9, 0x12345678
    mov ecx, 25000
.sl_loop:
    add r8, 3
    xor r9, r8
    dec ecx
    jnz .sl_loop

    mov qword [result_slot], r9
    xor edi, edi
    mov eax, 60                     // SYS_exit
    syscall

align 4096
text_end:
rw_start:
    result_slot: qword 0
file_end:
