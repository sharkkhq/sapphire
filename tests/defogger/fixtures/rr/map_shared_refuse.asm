// tests/defogger/fixtures/rr/map_shared_refuse.asm — Non-exclusive MAP_SHARED MUST be refused (exit 2)
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    // Open existing non-exclusive file /proc/self/exe
    mov edi, -100
    lea rsi, [s_exe]
    xor edx, edx                // O_RDONLY
    xor r10d, r10d
    mov eax, 257                // SYS_openat
    syscall
    mov r12, rax

    // Attempt MAP_SHARED on non-exclusive file -> MUST be refused!
    xor edi, edi
    mov esi, 4096
    mov edx, 1                  // PROT_READ
    mov r10d, 1                 // MAP_SHARED
    mov r8, r12
    xor r9d, r9d
    mov eax, 9                  // SYS_mmap
    syscall

    xor edi, edi
    mov eax, 60
    syscall

s_exe: byte "/proc/self/exe", 0

align 4096
text_end:
rw_start:
    qword 0
file_end:
