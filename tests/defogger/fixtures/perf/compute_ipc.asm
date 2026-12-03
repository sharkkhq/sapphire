// tests/defogger/fixtures/perf/compute_ipc.asm — High-IPC independent ALU loop fixture
// 4 independent accumulator chains, zero memory traffic, 100% predictable loop branch.

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    mov r8, 1
    mov r9, 2
    mov r10, 3
    mov r11, 4
    mov ecx, 60000000

.ci_loop:
    add r8, 1
    add r9, 3
    add r10, 5
    add r11, 7
    xor r8, r9
    xor r10, r11
    add r8, 11
    add r9, 13
    dec ecx
    jnz .ci_loop

    xor edi, edi
    mov eax, 60                     // SYS_exit
    syscall

align 4096
text_end:
rw_start:
    qword 0
file_end:
