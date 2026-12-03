// tests/defogger/fixtures/rr/rseq_det.asm — Emulated SYS_rseq registration + commit + deterministic signal abort
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

sig_restorer:
    mov eax, 15                 // SYS_rt_sigreturn
    syscall

sigalrm_handler:
    inc qword [alrm_seen]
    ret

_start:
    // 1. Register rseq (flags=0) -> emulated virtual CPU 0, returns 0
    lea rdi, [rseq_area]
    mov esi, 32
    xor edx, edx
    mov r10d, 0x53053053
    mov eax, 334                // SYS_rseq
    syscall
    test rax, rax
    jnz rseq_fail
    // Verify cpu_id == 0
    cmp dword [rseq_area + 4], 0
    jne rseq_fail

    // 2. Normal rseq critical section that commits cleanly
    lea rax, [cs_commit]
    mov qword [rseq_area + 8], rax
cs1_start:
    inc qword [counter]
cs1_end:
    mov qword [rseq_area + 8], 0

    // 3. Install SIGALRM handler and arm 2ms ITIMER_REAL to trigger deterministic rseq abort!
    lea rax, [sigalrm_handler]
    mov qword [sa + 0], rax
    mov qword [sa + 8], 0x04000000
    lea rax, [sig_restorer]
    mov qword [sa + 16], rax
    mov qword [sa + 24], 0
    mov edi, 14                 // SIGALRM
    lea rsi, [sa]
    xor edx, edx
    mov r10d, 8
    mov eax, 13                 // SYS_rt_sigaction
    syscall

    // setitimer(ITIMER_REAL=0, &itv, NULL): 2000 us one-shot
    mov qword [itv + 16], 0
    mov qword [itv + 24], 2000
    xor edi, edi
    lea rsi, [itv]
    xor edx, edx
    mov eax, 38                 // SYS_setitimer
    syscall

    // Enter looping rseq critical section with conditional branch so RCB uniquely identifies iteration;
    // SIGALRM will deterministically abort it straight to cs2_abort!
    mov rcx, 0x7fffffff
    lea rax, [cs_abort]
    mov qword [rseq_area + 8], rax
cs2_start:
    inc qword [spin_cnt]
    dec rcx
    jnz cs2_start
cs2_end:

    // 4-byte RSEQ signature immediately before abort_ip
    dword 0x53053053
cs2_abort:
    // Must have cleared rseq_cs and delivered SIGALRM!
    cmp qword [rseq_area + 8], 0
    jne rseq_fail
    cmp qword [alrm_seen], 0
    je rseq_fail

    // 4. Unregister rseq (flags = RSEQ_FLAG_UNREGISTER = 1)
    lea rdi, [rseq_area]
    mov esi, 32
    mov edx, 1
    mov r10d, 0x53053053
    mov eax, 334
    syscall
    test rax, rax
    jnz rseq_fail

    mov edi, 42
    mov eax, 231
    syscall

rseq_fail:
    mov edi, 94
    mov eax, 231
    syscall

align 4096
text_end:
rw_start:
    align 32
    rseq_area: qword 0, 0, 0, 0
    align 32
    cs_commit:
        dword 0, 0
        qword cs1_start
        qword cs1_end - cs1_start
        qword cs2_abort
    align 32
    cs_abort:
        dword 0, 0
        qword cs2_start
        qword cs2_end - cs2_start
        qword cs2_abort
    counter:   qword 0
    spin_cnt:  qword 0
    alrm_seen: qword 0
    sa:        qword 0, 0, 0, 0
    itv:       qword 0, 0, 0, 0
file_end:
