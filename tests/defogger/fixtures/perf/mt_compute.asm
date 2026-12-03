// tests/defogger/fixtures/perf/mt_compute.asm — Multi-threaded compute fixture for defogger-perf
// Spawns 1 worker thread via clone(CLONE_VM|CLONE_FS|CLONE_FILES|CLONE_SIGHAND|CLONE_THREAD).
// Both main thread and worker thread execute distinct hot loops so per-thread ring fan-out
// and inherit counting can be verified by source line and TID count.

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

CLONE_FLAGS = 0x00010F00    // CLONE_VM|CLONE_FS|CLONE_FILES|CLONE_SIGHAND|CLONE_THREAD

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

_start:
    // Spawn worker thread with stack at worker_stack_top
    lea rsi, [worker_stack_top]
    mov edi, CLONE_FLAGS
    xor edx, edx
    xor r10d, r10d
    xor r8d, r8d
    mov eax, 56                     // SYS_clone
    syscall
    test rax, rax
    jz .worker_entry

    // Main thread hot loop (20M iterations)
    mov r8, 1
    mov r9, 2
    mov ecx, 20000000
.main_loop:
    add r8, 3                       // MT_MAIN_HOT_LINE
    xor r8, r9
    add r9, 5
    dec ecx
    jnz .main_loop

    // Wait for worker thread to set worker_done = 1
.wait_worker:
    cmp dword [worker_done], 0
    jne .done
    mov eax, 24                     // SYS_sched_yield
    syscall
    jmp .wait_worker

.done:
    xor edi, edi
    mov eax, 231                    // SYS_exit_group
    syscall

.worker_entry:
    // Worker thread hot loop (20M iterations)
    mov r10, 7
    mov r11, 11
    mov ecx, 20000000
.worker_loop:
    add r10, 13                     // MT_WORKER_HOT_LINE
    xor r10, r11
    add r11, 17
    dec ecx
    jnz .worker_loop

    mov dword [worker_done], 1
    xor edi, edi
    mov eax, 60                     // SYS_exit (thread only)
    syscall

align 4096
text_end:
rw_start:
    worker_done: dword 0
file_end:

region bss, address=file_end
    worker_stack:     reserve u8[16384], align=16
    worker_stack_top: reserve u8[16], align=16
    bss_end:          reserve u8[1], align=1
end
