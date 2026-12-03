// tests/defogger/fixtures/rr/map_shared_proc.asm — Cross-process MAP_SHARED (anonymous + memfd_create)
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    // 1. Anonymous MAP_SHARED before fork
    xor edi, edi
    mov esi, 4096
    mov edx, 3                  // PROT_READ|PROT_WRITE
    mov r10d, 0x21              // MAP_SHARED|MAP_ANONYMOUS
    mov r8, -1
    xor r9d, r9d
    mov eax, 9                  // SYS_mmap
    syscall
    test rax, rax
    js .fail
    mov r12, rax                // anon shared page
    mov qword [r12], 0x10

    // 2. Exclusive memfd_create + ftruncate(4096) + MAP_SHARED in parent AND child
    lea rdi, [s_shm]
    xor esi, esi
    mov eax, 319                // SYS_memfd_create
    syscall
    test rax, rax
    js .fail
    mov r13, rax                // memfd

    mov rdi, r13
    mov esi, 4096
    mov eax, 77                 // SYS_ftruncate
    syscall
    test rax, rax
    js .fail

    xor edi, edi
    mov esi, 4096
    mov edx, 3
    mov r10d, 1                 // MAP_SHARED
    mov r8, r13
    xor r9d, r9d
    mov eax, 9                  // SYS_mmap
    syscall
    test rax, rax
    js .fail
    mov r14, rax                // parent memfd mapping
    mov qword [r14], 0x20

    // fork()
    mov eax, 57
    syscall
    test rax, rax
    js .fail
    jz .child

    // ---- Parent ----
    mov r15, rax
    mov rdi, r15
    lea rsi, [wstatus]
    xor edx, edx
    xor r10d, r10d
    mov eax, 61                 // SYS_wait4
    syscall
    cmp rax, r15
    jne .fail

    // Verify child mutations in BOTH anonymous shared page AND memfd shared page!
    mov rax, qword [r12]        // expected 0x10 + 0x15 = 0x25
    cmp rax, 0x25
    jne .fail
    mov rcx, qword [r14]        // expected 0x20 + 0x07 = 0x27
    cmp rcx, 0x27
    jne .fail

    mov rdi, r13
    mov eax, 3                  // close memfd
    syscall

    mov edi, 0x25
    mov eax, 231
    syscall

.child:
    // Mutate anonymous MAP_SHARED page
    add qword [r12], 0x15

    // Independently mmap the inherited memfd with MAP_SHARED and mutate it!
    xor edi, edi
    mov esi, 4096
    mov edx, 3
    mov r10d, 1                 // MAP_SHARED
    mov r8, r13
    xor r9d, r9d
    mov eax, 9                  // SYS_mmap
    syscall
    test rax, rax
    js .fail
    add qword [rax], 0x07

    xor edi, edi
    mov eax, 231
    syscall

.fail:
    mov edi, 95
    mov eax, 231
    syscall

s_shm: byte "rr_proc_shm", 0

align 4096
text_end:
rw_start:
    wstatus: dword 0
file_end:
