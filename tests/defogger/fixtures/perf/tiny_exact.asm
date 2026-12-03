// tests/defogger/fixtures/perf/tiny_exact.asm — Tiny deterministic fixture for instruction count exactness
// Executes exactly 2 + 200*3 + 3 = 605 user instructions (including final syscall).

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    xor eax, eax
    mov ecx, 200
.te_loop:
    add rax, rcx
    dec ecx
    jnz .te_loop
    xor edi, edi
    mov eax, 60                     // SYS_exit
    syscall

align 4096
text_end:
rw_start:
    qword 0
file_end:
