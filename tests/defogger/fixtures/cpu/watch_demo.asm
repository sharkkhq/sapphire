// tests/defogger/fixtures/cpu/watch_demo.asm — Fixture for DR0-3 watch/rwatch/awatch and AMD range watchpoints
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    and rsp, -16
before_ops:
    nop
do_write1:
    mov rax, 0x1111222233334444
    mov qword [g_watch8], rax
do_read1:
    mov rcx, qword [g_watch8]
do_write2:
    mov rax, 0x5555666677778888
    mov qword [g_watch8], rax
do_range_write:
    mov rax, 0xdeadbeef00001234
    mov qword [g_range64 + 32], rax
after_ops:
    mov edi, 0
    call linux.exit

emit linux.text

align 4096
text_end:
rw_start:
align 64
g_range64:
    qword 0, 0, 0, 0, 0, 0, 0, 0
align 8
g_watch8:
    qword 0
file_end:
