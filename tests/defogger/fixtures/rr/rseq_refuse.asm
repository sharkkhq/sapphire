// tests/defogger/fixtures/rr/rseq_refuse.asm — Calls SYS_rseq (334); MUST be refused (exit 2)
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    // Unsupported rseq flags (0x10) -> MUST be refused cleanly (rc=2)
    lea rdi, [rseq_area]
    mov esi, 32
    mov edx, 0x10
    mov r10d, 0x53053053
    mov eax, 334                // SYS_rseq
    syscall

    xor edi, edi
    mov eax, 60
    syscall

align 4096
text_end:
rw_start:
    align 32
    rseq_area: qword 0, 0, 0, 0
file_end:
