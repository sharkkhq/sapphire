// tests/defogger/fixtures/rr/mt_rr.asm — Multi-threaded rr fixture (clone + preemption + sched_yield + futex)
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

CLONE_FLAGS = 0x00010F00        // CLONE_VM|CLONE_FS|CLONE_FILES|CLONE_SIGHAND|CLONE_THREAD
FUTEX_WAIT  = 0
FUTEX_WAKE  = 1

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

_start:
    // Spawn worker thread via clone(CLONE_THREAD)
    lea rsi, [worker_stack_top]
    mov edi, CLONE_FLAGS
    xor edx, edx
    xor r10d, r10d
    xor r8d, r8d
    mov eax, 56                 // SYS_clone
    syscall
    test rax, rax
    jz .worker

    // Main thread compute loop (120,000 RCBs -> triggers PMU overflow preemption!)
    mov r8, 1
    mov ecx, 120000
.main_lp:
    add r8, 3
    dec ecx
    jnz .main_lp

    // Explicit sched_yield
    mov eax, 24                 // SYS_sched_yield
    syscall

    // Wait on futex until worker_flag != 0
.wait_futex:
    cmp dword [worker_flag], 0
    jne .got_worker
    lea rdi, [worker_flag]
    mov esi, FUTEX_WAIT
    xor edx, edx                // expected = 0
    xor r10d, r10d              // timeout = NULL
    xor r8d, r8d
    xor r9d, r9d
    mov eax, 202                // SYS_futex
    syscall
    jmp .wait_futex

.got_worker:
    mov rdi, qword [worker_res]
    add rdi, r8
    and edi, 0x3f
    mov eax, 231                // SYS_exit_group
    syscall

.worker:
    // Worker compute loop (120,000 RCBs -> triggers PMU overflow preemption!)
    mov r9, 7
    mov ecx, 120000
.work_lp:
    add r9, 5
    dec ecx
    jnz .work_lp

    mov qword [worker_res], r9
    mov dword [worker_flag], 1

    // Wake main thread via FUTEX_WAKE
    lea rdi, [worker_flag]
    mov esi, FUTEX_WAKE
    mov edx, 1
    xor r10d, r10d
    xor r8d, r8d
    xor r9d, r9d
    mov eax, 202                // SYS_futex
    syscall

    xor edi, edi
    mov eax, 60                 // SYS_exit (thread only)
    syscall

align 4096
text_end:
rw_start:
    worker_flag: dword 0
    pad_align:   dword 0
    worker_res:  qword 0
file_end:

region bss, address=file_end
    worker_stack:     reserve u8[8192], align=16
    worker_stack_top: reserve u8[16], align=16
    bss_end:          reserve u8[1], align=1
end
