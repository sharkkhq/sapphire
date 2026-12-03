// tests/defogger/fixtures/perf/branch_misp.asm — Unpredictable conditional branch fixture
// Uses xorshift64 to drive a ~50% taken/not-taken unpredictable conditional branch.

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    mov rax, 0x123456789abcdef1     // xorshift64 state
    xor r8d, r8d                    // taken counter
    xor r9d, r9d                    // not-taken counter
    mov ecx, 15000000

.bm_loop:
    mov rdx, rax
    shl rdx, 13
    xor rax, rdx
    mov rdx, rax
    shr rdx, 7
    xor rax, rdx
    mov rdx, rax
    shl rdx, 17
    xor rax, rdx

    test eax, 1
    jz .bm_zero                     // UNPREDICTABLE_BRANCH_LINE
    add r8, 1
    jmp .bm_next
.bm_zero:
    add r9, 1
.bm_next:
    dec ecx
    jnz .bm_loop

    xor edi, edi
    mov eax, 60                     // SYS_exit
    syscall

align 4096
text_end:
rw_start:
    qword 0
file_end:
