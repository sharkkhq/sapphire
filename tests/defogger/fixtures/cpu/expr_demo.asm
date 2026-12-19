// tests/defogger/fixtures/cpu/expr_demo.asm — Unified register/expression command fixture
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    and rsp, -16
    mov edi, 1
    call cond_fn
    mov edi, 10
    call cond_fn
    call probe_fn
    mov edi, 0
    call linux.exit

cond_fn:
    lea rax, [rdi + 5]
    ret

probe_fn:
    lea r12, [expr_data]
    mov r15, 0x1111111111111111
    mov rdx, 0x1234
    mov rdi, 10
probe_here:
    nop
    mov rax, rdx
    ret

expr_data:
    byte 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88
    byte 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff, 0x00

// Non-x86-register names that are still common target register aliases elsewhere.
pc:
    byte 0xde, 0xad, 0xbe, 0xef
r0:
    byte 0xca, 0xfe, 0xba, 0xbe

emit linux.text

align 4096
text_end:
rw_start:
    qword 0
file_end:
