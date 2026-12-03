// tests/defogger/fixtures/cpu/exec_demo.asm — Fixture that execve()s argv[1]
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux

SYS_EXECVE = 59

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    mov r12, qword [rsp]        // argc
    lea r13, [rsp + 8]          // argv
    lea r14, [r13 + r12 * 8 + 8] // envp
    and rsp, -16
    cmp r12, 2
    jb exec_bad
before_exec:
    mov rdi, qword [r13 + 8]    // argv[1]
    lea rsi, [r13 + 8]          // { argv[1], ..., NULL }
    mov rdx, r14                // envp
    mov eax, SYS_EXECVE
    syscall
exec_bad:
    mov edi, 127
    call linux.exit

emit linux.text

align 4096
text_end:
rw_start:
    qword 0
file_end:
