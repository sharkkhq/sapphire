// tests/defogger/fixtures/record/stores_loop.asm — Deterministic loop + stores + stack + SIMD + SYS_WRITE
// Pure Sapphire x86-64 ELF64 fixture for Tier A audit recorder & reverse-debugging oracle tests.

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

align 8
msg_hi: byte "stores_loop ok", 10

align 16
simd_a: qword 0x0000000100000002, 0x0000000300000004
simd_b: qword 0x0000001000000020, 0x0000003000000040

align 16
helper_add:
    push rbp
    mov rbp, rsp
    add rdi, rsi
    mov rax, rdi
    pop rbp
    ret

_start:
    // 1. Loop with 8 stores to target_slot and arr[i]
    xor ecx, ecx
    mov rbx, 0x11110000
    lea r12, [rel target_slot]
    lea r13, [rel arr_buf]
loop_body:
    inc rbx
store_target_pc:
    mov qword [r12], rbx
    mov qword [r13 + rcx * 8], rbx
    inc ecx
    cmp ecx, 8
    jb loop_body

    // 2. Call helper (tests CALL/PUSH/POP/RET stack writes)
    mov rdi, qword [r12]
    mov rsi, 0x100
    call helper_add
store_final_pc:
    mov qword [r12], rax

    // 3. SIMD operations (tests XSTATE delta capture & reverse)
    movdqu xmm0, [rel simd_a]
    movdqu xmm1, [rel simd_b]
    paddq xmm0, xmm1
    lea r14, [rel simd_out]
    movdqu [r14], xmm0

    // 4. SYS_WRITE to stdout
    mov edi, sys.STDOUT
    lea rsi, [rel msg_hi]
    mov edx, 15
    mov eax, sys.SYS_WRITE
    syscall

    // 5. SYS_EXIT_GROUP(0)
    xor edi, edi
    mov eax, sys.SYS_EXIT_GROUP
    syscall

align 4096
text_end:

rw_start:
target_slot: qword 0
arr_buf:     qword 0, 0, 0, 0, 0, 0, 0, 0
simd_out:    qword 0, 0
file_end:

region bss, address=file_end
bss_end: reserve u8[1], align=1
end
