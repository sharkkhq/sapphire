// tests/defogger/fixtures/rr/vfork_exec.asm — vfork() + execve(argv[1]) + waitid()
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    // argv[1] = path to exec_helper
    mov rax, qword [rsp]
    cmp rax, 2
    jb .fail
    mov r13, qword [rsp + 16]   // argv[1]
    mov qword [child_argv + 0], r13
    mov qword [child_argv + 8], 0

    // vfork()
    mov eax, 58                 // SYS_vfork
    syscall
    test rax, rax
    js .fail
    jz .child

    // ---- Parent ----
    mov r12, rax                // child_pid
    // waitid(P_PID=1, child_pid, &siginfo, WEXITED=4, NULL)
    mov edi, 1                  // P_PID
    mov rsi, r12
    lea rdx, [siginfo]
    mov r10d, 4                 // WEXITED
    xor r8d, r8d
    mov eax, 247                // SYS_waitid
    syscall
    test rax, rax
    jnz .fail

    // siginfo_t.si_status is at offset +24 on x86-64
    mov edi, dword [siginfo + 24]
    cmp edi, 33
    jne .fail
    mov eax, 231
    syscall

.child:
    mov rdi, r13
    lea rsi, [child_argv]
    lea rdx, [child_envp]
    mov eax, 59                 // SYS_execve
    syscall
    mov edi, 127
    mov eax, 231
    syscall

.fail:
    mov edi, 98
    mov eax, 231
    syscall

align 4096
text_end:
rw_start:
    child_argv: qword 0, 0
    child_envp: qword 0
    siginfo:    qword 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
file_end:
