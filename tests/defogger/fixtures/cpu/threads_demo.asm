// tests/defogger/fixtures/cpu/threads_demo.asm — Multi-threaded fixture using raw Linux clone syscall
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

SYS_CLONE      = 56
SYS_EXIT       = 60
SYS_EXIT_GROUP = 231
CLONE_FLAGS    = 0x10f00        // CLONE_VM|CLONE_FS|CLONE_FILES|CLONE_SIGHAND|CLONE_THREAD

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    and rsp, -16
    // clone(flags, child_stack, ptid, ctid, tls)
    mov eax, SYS_CLONE
    mov edi, CLONE_FLAGS
    lea rsi, [worker_stack_top]
    xor edx, edx
    xor r10d, r10d
    xor r8d, r8d
    syscall
    test rax, rax
    jz worker_entry

main_wait:
    cmp qword [g_worker_done], 0
    je main_wait
    mov eax, SYS_EXIT_GROUP
    xor edi, edi
    syscall

worker_entry:
    mov rax, 0x7777
worker_point:
    nop
    mov qword [g_worker_done], 1
    mov eax, SYS_EXIT
    xor edi, edi
    syscall

align 4096
text_end:
rw_start:
g_worker_done:
    qword 0
align 16
worker_stack:
    fill 4096, 0
worker_stack_top:
file_end:
