// tests/defogger/fixtures/rr/xstate_vec.asm — Exercises XMM/YMM/ZMM + MXCSR across syscalls
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    // Load distinct 128-bit XMM0, 256-bit YMM1, and 512-bit ZMM2 values
    lea rdi, [vec_data]
    movdqu xmm0, [rdi]
    vmovups ymm1, [rdi]
    vpaddd ymm1, ymm1, ymm1
    vmovdqu64 zmm2, [rdi]
    vmovdqu64 zmm16, zmm2

    // Syscall 1: getpid (xstate verified here!)
    mov eax, 39
    syscall

    // Mutate MXCSR (rounding mode) & XMM0
    lea rsi, [mxcsr_slot]
    byte 0x0f, 0xae, 0x1e               // stmxcsr [rsi]
    or dword [rsi], 0x2000              // round down
    byte 0x0f, 0xae, 0x16               // ldmxcsr [rsi]
    paddq xmm0, xmm0

    // Syscall 2: gettid (updated MXCSR + XMM0 + YMM1 + ZMM2 verified here!)
    mov eax, 186
    syscall

    xor edi, edi
    mov eax, 60
    syscall

align 64
vec_data:
    qword 0x1122334455667788, 0x99aabbccddeeff00
    qword 0xdeadbeefcafebabe, 0x0123456789abcdef
    qword 0xfedcba9876543210, 0x55aa55aa55aa55aa
    qword 0x13579bdf2468ace0, 0x0f0f0f0f0f0f0f0f

align 4096
text_end:
rw_start:
    mxcsr_slot: dword 0
file_end:
