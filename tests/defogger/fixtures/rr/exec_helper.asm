// tests/defogger/fixtures/rr/exec_helper.asm — Helper binary execve'd by vfork_exec.asm
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    // Exercise RDTSC + CPUID inside execve'd child (verifies post-execve trapping!)
    rdtsc
    mov r12, rax
    mov eax, 1
    xor ecx, ecx
    cpuid
    xor r12, rax

    // clock_gettime(CLOCK_MONOTONIC, &ts)
    mov edi, 1
    lea rsi, [ts]
    mov eax, 228
    syscall

    // Exit with deterministic status 33
    mov edi, 33
    mov eax, 231
    syscall

align 4096
text_end:
rw_start:
    ts: qword 0, 0
file_end:
