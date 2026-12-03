// tests/defogger/fixtures/cpu/basic.asm — x86-64 freestanding fixture: loop, call, store, exit 42
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    and rsp, -16
    mov rbx, 0x1122334455667788
    lea rdi, [g_buf]
    mov qword [rdi], rbx
    xor r12d, r12d
    mov r13d, 2
loop_top:
    mov rdi, r12
    call add_ten
    mov r12, rax
    dec r13d
    jnz loop_top
after_loop:
    mov edi, 42
    call linux.exit

add_ten:
    lea rax, [rdi + 10]
    ret

emit linux.text

align 4096
text_end:
rw_start:
g_buf:
    qword 0
file_end:
