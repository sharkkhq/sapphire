// tests/defogger/fixtures/cpu/trace_demo.asm — Hot function called 10x with distinct int/string args
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    and rsp, -16
    xor r12d, r12d
    lea r13, [str_table]
    lea r14, [g_bytes]
trace_loop:
    mov rdi, r12
    inc rdi
    mov rsi, qword [r13 + r12 * 8]
    mov rdx, r14
    call hot_fn
after_call:
    mov r15, rax
    inc r12
    cmp r12, 10
    jb trace_loop
    mov edi, 0
    call linux.exit

hot_fn:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov qword [rbp - 8], rsi
    mov qword [rbp - 16], rdx
    mov qword [rbp - 24], rdi
    mov qword [rbp - 32], 0
hot_point:
    mov rax, rdi
    add rax, 100
    leave
    ret

s0: byte "hello-0", 0
s1: byte "hello-1", 0
s2: byte "hello-2", 0
s3: byte "hello-3", 0
s4: byte "hello-4", 0
s5: byte "hello-5", 0
s6: byte "hello-6", 0
s7: byte "hello-7", 0
s8: byte "hello-8", 0
s9: byte "hello-9", 0
align 8
str_table:
    qword s0, s1, s2, s3, s4, s5, s6, s7, s8, s9
g_bytes:
    byte 0xde, 0xad, 0xbe, 0xef, 0x01, 0x02, 0x03, 0x04

emit linux.text

align 4096
text_end:
rw_start:
file_end:
