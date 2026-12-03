// tests/defogger/fixtures/contracts/mt_contracts.asm — Multi-threaded x86-64 live contract fixture
// Without args: both main thread and cloned worker thread execute contracted functions
// (shared_add called concurrently by both threads, plus recursive mt_rec on worker) -> OBSERVED_OK.
// With arg 'v': worker thread invokes worker_bad which clobbers rbx -> VIOLATION (gp-clobber reg=rbx).

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

SYS_CLONE      = 56
SYS_EXIT       = 60
SYS_EXIT_GROUP = 231
CLONE_FLAGS    = 0x10f00        // CLONE_VM|CLONE_FS|CLONE_FILES|CLONE_SIGHAND|CLONE_THREAD

contract shared_add
    inputs    rdi, rsi
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract mt_rec
    inputs    rdi
    outputs   rax
    clobbers  flags
    stack_max 64
    stack_net 0
end

contract worker_bad
    inputs    rdi
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

shared_add:
    lea rax, [rdi + rsi]
    ret

mt_rec:
    test rdi, rdi
    jz .rec_base
    push rdi
    dec rdi
    call mt_rec
    pop rdi
    add rax, rdi
    ret
.rec_base:
    xor eax, eax
    ret

worker_bad:
    mov rax, rdi
    xor rbx, 0x1234             // DELIBERATE VIOLATION: rbx not in outputs/clobbers!
    ret

_start:
    // Check if argc >= 2 and argv[1][0] == 'v'
    mov rax, qword [rsp]
    cmp rax, 2
    jb .no_viol
    mov rax, qword [rsp + 16]
    cmp byte [rax], 'v'
    jne .no_viol
    mov qword [g_do_viol], 1
.no_viol:
    and rsp, -16

    // Spawn worker thread via clone
    mov eax, SYS_CLONE
    mov edi, CLONE_FLAGS
    lea rsi, [worker_stack_top]
    xor edx, edx
    xor r10d, r10d
    xor r8d, r8d
    syscall
    test rax, rax
    jz worker_entry

    // Main thread calls shared_add while worker runs concurrently
    mov edi, 100
    mov esi, 23
    call shared_add
    mov edi, 200
    mov esi, 45
    call shared_add

main_wait:
    cmp qword [g_worker_done], 0
    je main_wait

    mov eax, SYS_EXIT_GROUP
    xor edi, edi
    syscall

worker_entry:
    mov edi, 10
    mov esi, 20
    call shared_add

    mov edi, 3
    call mt_rec

    cmp qword [g_do_viol], 0
    je .w_done
    mov edi, 42
    call worker_bad

.w_done:
    mov qword [g_worker_done], 1
    mov eax, SYS_EXIT
    xor edi, edi
    syscall

align 4096
text_end:
rw_start:
g_worker_done:
    qword 0
g_do_viol:
    qword 0
align 16
worker_stack:
    fill 8192, 0
worker_stack_top:
file_end:
