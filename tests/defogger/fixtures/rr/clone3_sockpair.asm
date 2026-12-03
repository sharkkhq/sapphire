// tests/defogger/fixtures/rr/clone3_sockpair.asm — clone3() process + AF_UNIX socketpair() bidirectional IPC
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    // socketpair(AF_UNIX=1, SOCK_STREAM=1, 0, sv)
    mov edi, 1
    mov esi, 1
    xor edx, edx
    lea r10, [sv]
    mov eax, 53                 // SYS_socketpair
    syscall
    test rax, rax
    js .fail

    // clone3(&cl_args, 88) with exit_signal = SIGCHLD (17)
    mov qword [cl_args + 32], 17
    lea rdi, [cl_args]
    mov esi, 88
    mov eax, 435                // SYS_clone3
    syscall
    test rax, rax
    js .fail
    jz .child

    // ---- Parent ----
    mov r12, rax
    mov edi, dword [sv + 4]
    mov eax, 3                  // close sv[1]
    syscall

    // Read 8 bytes from child via internal socketpair (re-executed on replay!)
    mov edi, dword [sv + 0]
    lea rsi, [buf]
    mov edx, 8
    xor eax, eax
    syscall
    cmp rax, 8
    jne .fail

    // Write 4-byte reply "ACK!" back to child
    mov edi, dword [sv + 0]
    lea rsi, [reply]
    mov edx, 4
    mov eax, 1
    syscall

    mov edi, dword [sv + 0]
    mov eax, 3
    syscall

    // wait4(child, &wstatus, 0, NULL)
    mov rdi, r12
    lea rsi, [wstatus]
    xor edx, edx
    xor r10d, r10d
    mov eax, 61
    syscall
    cmp rax, r12
    jne .fail

    mov eax, dword [wstatus]
    shr eax, 8
    and eax, 0xff
    cmp eax, 21
    jne .fail

    // Checksum buf[0..8)
    lea r8, [buf]
    xor ecx, ecx
    xor edi, edi
.sum:
    movzx eax, byte [r8 + rcx]
    add edi, eax
    inc ecx
    cmp ecx, 8
    jb .sum
    and edi, 0x3f
    mov eax, 231
    syscall

.child:
    mov edi, dword [sv + 0]
    mov eax, 3                  // close sv[0]
    syscall

    mov edi, dword [sv + 4]
    lea rsi, [msg]
    mov edx, 8
    mov eax, 1
    syscall

    mov edi, dword [sv + 4]
    lea rsi, [cbuf]
    mov edx, 4
    xor eax, eax
    syscall
    cmp rax, 4
    jne .fail

    mov edi, dword [sv + 4]
    mov eax, 3
    syscall

    mov edi, 21
    mov eax, 231
    syscall

.fail:
    mov edi, 97
    mov eax, 231
    syscall

msg:   byte "clone3ok"
reply: byte "ACK!"

align 4096
text_end:
rw_start:
    sv:      dword 0, 0
    wstatus: dword 0
    buf:     qword 0
    cbuf:    qword 0
    cl_args: qword 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
file_end:
