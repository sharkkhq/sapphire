// tests/defogger/fixtures/record/mt_audit.asm — Multi-threaded Tier A audit recorder fixture
// Spawns 1 worker thread via clone(CLONE_VM|CLONE_FS|CLONE_FILES|CLONE_SIGHAND|CLONE_THREAD).
// Both threads execute arithmetic + memory stores; worker exits, main waits and exits.

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

CLONE_FLAGS = 0x00010F00

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

_start:
    lea rsi, [worker_stack_top]
    mov edi, CLONE_FLAGS
    xor edx, edx
    xor r10d, r10d
    xor r8d, r8d
    mov eax, 56                     // SYS_clone
    syscall
    test rax, rax
    jz .worker

    // Main thread does 20 iterations of arithmetic + store
    mov rax, 10
    mov ecx, 20
.main_lp:
    add rax, 3
    mov qword [main_val], rax
    dec ecx
    jnz .main_lp

    // Spin-yield until worker_done == 1
.wait_w:
    cmp dword [worker_done], 0
    jne .done
    mov eax, 24                     // SYS_sched_yield
    syscall
    jmp .wait_w

.done:
    xor edi, edi
    mov eax, 231                    // SYS_exit_group
    syscall

.worker:
    mov rbx, 100
    mov ecx, 20
.work_lp:
    add rbx, 7
    mov qword [worker_val], rbx
    dec ecx
    jnz .work_lp

    mov dword [worker_done], 1
    xor edi, edi
    mov eax, 60                     // SYS_exit (thread)
    syscall

align 4096
text_end:
rw_start:
    main_val:    qword 0
align 4096
    worker_val:  qword 0
    worker_done: dword 0
file_end:

region bss, address=file_end
    worker_stack:     reserve u8[8192], align=16
    worker_stack_top: reserve u8[16], align=16
    bss_end:          reserve u8[1], align=1
end
