// tests/defogger/fixtures/rr/unsupported.asm — Unsupported syscall fixture (fork -> must be cleanly refused)
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys

bits 64
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

_start:
    // Call shmget (SYS_SHMGET = 29) -> recorder must explicitly refuse!
    xor edi, edi
    mov esi, 4096
    xor edx, edx
    mov eax, 29
    syscall
    xor edi, edi
    mov eax, sys.SYS_EXIT_GROUP
    syscall

text_end:
align 4096
rw_start:
file_end:
mem_end:
