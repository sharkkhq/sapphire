// tests/defogger/fixtures/rr/fork_pipe.asm — fork() + internal pipe2() IPC + wait4()
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    // pipe2(&fds, 0)
    lea rdi, [fds]
    xor esi, esi
    mov eax, 293                // SYS_pipe2
    syscall
    test rax, rax
    js .fail

    // fork()
    mov eax, 57                 // SYS_fork
    syscall
    test rax, rax
    js .fail
    jz .child

    // ---- Parent ----
    mov r12, rax                // child_pid
    // close write end
    mov edi, dword [fds + 4]
    mov eax, 3                  // SYS_close
    syscall

    // Blocking read from internal pipe (delivered by kernel re-execution on replay!)
    mov edi, dword [fds + 0]
    lea rsi, [buf]
    mov edx, 16
    xor eax, eax                // SYS_read
    syscall
    cmp rax, 16
    jne .fail

    // close read end
    mov edi, dword [fds + 0]
    mov eax, 3
    syscall

    // wait4(child_pid, &wstatus, 0, NULL)
    mov rdi, r12
    lea rsi, [wstatus]
    xor edx, edx
    xor r10d, r10d
    mov eax, 61                 // SYS_wait4
    syscall
    cmp rax, r12
    jne .fail

    // Check child exit code == 17
    mov eax, dword [wstatus]
    shr eax, 8
    and eax, 0xff
    cmp eax, 17
    jne .fail

    // Checksum received 16 bytes
    lea r8, [buf]
    xor ecx, ecx
    xor edi, edi
.sum:
    movzx eax, byte [r8 + rcx]
    add edi, eax
    inc ecx
    cmp ecx, 16
    jb .sum
    and edi, 0x3f
    mov eax, 231                // SYS_exit_group
    syscall

.child:
    // close read end
    mov edi, dword [fds + 0]
    mov eax, 3
    syscall

    // write 16-byte message to pipe
    mov edi, dword [fds + 4]
    lea rsi, [msg]
    mov edx, 16
    mov eax, 1                  // SYS_write
    syscall

    // close write end
    mov edi, dword [fds + 4]
    mov eax, 3
    syscall

    mov edi, 17
    mov eax, 231
    syscall

.fail:
    mov edi, 99
    mov eax, 231
    syscall

msg: byte "sapphire-ipc-pipe!"

align 4096
text_end:
rw_start:
    fds:     dword 0, 0
    wstatus: dword 0
    buf:     qword 0, 0
file_end:
