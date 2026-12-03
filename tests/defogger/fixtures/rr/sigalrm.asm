// tests/defogger/fixtures/rr/sigalrm.asm — Asynchronous SIGALRM delivery via setitimer in a busy loop
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys

bits 64
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

SA_RESTORER = 0x04000000
SIGALRM     = 14
ITIMER_REAL = 0

sig_restorer:
    mov eax, 15                     // SYS_RT_SIGRETURN
    syscall

sig_handler:
    mov qword [rel g_got_alrm], 1
    ret

_start:
    sub rsp, 80
    // Install SIGALRM handler via rt_sigaction(SIGALRM, &act, NULL, 8)
    // struct kernel_sigaction: handler(+0), flags(+8), restorer(+16), mask(+24)
    lea rax, [rel sig_handler]
    mov qword [rsp + 0], rax
    mov qword [rsp + 8], SA_RESTORER
    lea rax, [rel sig_restorer]
    mov qword [rsp + 16], rax
    mov qword [rsp + 24], 0

    mov edi, SIGALRM
    mov rsi, rsp
    xor edx, edx
    mov r10d, 8
    mov eax, 13                     // SYS_RT_SIGACTION
    syscall
    test rax, rax
    js .fail

    // Arm one-shot ITIMER_REAL for 5,000 us (5 ms) via setitimer(0, &itv, NULL)
    // struct itimerval: it_interval(16B) + it_value(16B)
    mov qword [rsp + 32], 0         // it_interval.tv_sec
    mov qword [rsp + 40], 0         // it_interval.tv_usec
    mov qword [rsp + 48], 0         // it_value.tv_sec
    mov qword [rsp + 56], 5000      // it_value.tv_usec = 5ms

    mov edi, ITIMER_REAL
    lea rsi, [rsp + 32]
    xor edx, edx
    mov eax, 38                     // SYS_SETITIMER
    syscall
    test rax, rax
    js .fail

    // Busy loop with conditional branches until SIGALRM arrives!
    xor rbx, rbx
.spin:
    inc rbx
    cmp qword [rel g_got_alrm], 0
    je .spin

    // Exit with (rbx & 0x3f) — proves exact iteration count is preserved on replay!
    mov rdi, rbx
    and edi, 0x3f
    mov eax, sys.SYS_EXIT_GROUP
    syscall

.fail:
    mov edi, 99
    mov eax, sys.SYS_EXIT_GROUP
    syscall

text_end:
align 4096
rw_start:
g_got_alrm: qword 0
file_end:
mem_end:
