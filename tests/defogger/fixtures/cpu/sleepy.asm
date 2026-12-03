// tests/defogger/fixtures/cpu/sleepy.asm — x86-64 fixture: sleeps in a loop for attach/detach testing
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    and rsp, -16
    // Opt in to ptrace attach under Yama ptrace_scope=1: prctl(PR_SET_PTRACER, PR_SET_PTRACER_ANY)
    mov eax, 157                // SYS_PRCTL
    mov edi, 0x59616d61         // PR_SET_PTRACER
    mov rsi, -1                 // PR_SET_PTRACER_ANY
    xor edx, edx
    xor r10d, r10d
    xor r8d, r8d
    syscall
    // Signal readiness to test harness (write "R\n" to stdout)
    mov edi, 1
    lea rsi, [ready_msg]
    mov edx, 2
    call linux.write_all
    mov r12d, 200
spin_lp:
    lea rdi, [ts_50ms]
    xor esi, esi
    mov eax, sys.SYS_NANOSLEEP
    syscall
    dec r12d
    jnz spin_lp
    xor edi, edi
    call linux.exit

emit linux.text

ready_msg:
    byte "R\n"
ts_50ms:
    qword 0                     // tv_sec = 0
    qword 50000000              // tv_nsec = 50ms

align 4096
text_end:
rw_start:
    qword 0
file_end:
