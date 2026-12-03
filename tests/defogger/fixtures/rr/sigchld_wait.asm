// tests/defogger/fixtures/rr/sigchld_wait.asm — fork() + exact SIGCHLD handler delivery + wait4()
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

sig_restorer:
    mov eax, 15                 // SYS_rt_sigreturn
    syscall

sigchld_handler:
    inc qword [sigchld_seen]
    ret

_start:
    // rt_sigaction(SIGCHLD=17, &sa, NULL, 8)
    lea rax, [sigchld_handler]
    mov qword [sa + 0], rax
    mov qword [sa + 8], 0x04000000  // SA_RESTORER
    lea rax, [sig_restorer]
    mov qword [sa + 16], rax
    mov qword [sa + 24], 0

    mov edi, 17                 // SIGCHLD
    lea rsi, [sa]
    xor edx, edx
    mov r10d, 8
    mov eax, 13                 // SYS_rt_sigaction
    syscall
    test rax, rax
    js .fail

    // fork()
    mov eax, 57
    syscall
    test rax, rax
    js .fail
    jz .child

    // ---- Parent ----
    mov r12, rax
    // Spin waiting for SIGCHLD delivery at exact (rcb, rip)!
.spin:
    cmp qword [sigchld_seen], 0
    jne .got_sig
    mov eax, 24                 // sched_yield to let child run & exit
    syscall
    jmp .spin

.got_sig:
    mov rdi, r12
    lea rsi, [wstatus]
    xor edx, edx
    xor r10d, r10d
    mov eax, 61                 // SYS_wait4
    syscall
    cmp rax, r12
    jne .fail

    mov eax, dword [wstatus]
    shr eax, 8
    and eax, 0xff
    cmp eax, 29
    jne .fail

    mov edi, 29
    mov eax, 231
    syscall

.child:
    // Small compute loop before exiting with 29
    mov ecx, 50000
    xor eax, eax
.cloop:
    add eax, ecx
    dec ecx
    jnz .cloop
    mov edi, 29
    mov eax, 231
    syscall

.fail:
    mov edi, 96
    mov eax, 231
    syscall

align 4096
text_end:
rw_start:
    sigchld_seen: qword 0
    wstatus:      dword 0
    align 8
    sa:           qword 0, 0, 0, 0
file_end:
