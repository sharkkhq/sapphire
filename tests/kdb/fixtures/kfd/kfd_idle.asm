// tests/kdb/fixtures/kfd/kfd_idle.asm — Minimal KFD-only inferior (no queues)
// Opens /dev/kfd, writes "READY\n" to stdout, waits up to 5s on stdin via poll, closes /dev/kfd, exits 0.

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "tools/kdb/target/kfd/sys.asm" as ksys

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

contract _start
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    noreturn
end

_start:
    and rsp, -16
    sub rsp, 32

    // Allow sibling test tracer under Yama ptrace_scope=1: prctl(PR_SET_PTRACER, PR_SET_PTRACER_ANY)
    mov eax, 157                        // SYS_prctl
    mov edi, 0x59616D61                 // PR_SET_PTRACER
    mov rsi, -1                         // PR_SET_PTRACER_ANY
    xor edx, edx
    xor r10d, r10d
    xor r8d, r8d
    syscall

    // Open /dev/kfd
    mov edi, sys.AT_FDCWD
    lea rsi, [rel s_kfd]
    mov edx, sys.O_RDWR | sys.O_CLOEXEC
    xor ecx, ecx
    call ksys.kfd_openat
    test rax, rax
    js .fail_open
    mov r12d, eax

    // Signal READY on stdout
    mov edi, sys.STDOUT
    lea rsi, [rel s_ready]
    mov edx, 6
    call linux.write_all

    // Bounded poll(stdin, POLLIN, 5000ms)
    mov dword [rsp + 0], sys.STDIN
    mov word [rsp + 4], sys.POLLIN
    mov word [rsp + 6], 0
    mov rdi, rsp
    mov esi, 1
    mov edx, 5000
    call ksys.kfd_poll

    // Close /dev/kfd and exit 0
    mov edi, r12d
    call ksys.kfd_close
    xor edi, edi
    call linux.exit

.fail_open:
    mov edi, 2
    call linux.exit

emit ksys.text
emit linux.text

s_kfd:   byte "/dev/kfd", 0
s_ready: byte "READY", 10
text_end:

align 4096
rw_start:
file_end:
bss_end:
