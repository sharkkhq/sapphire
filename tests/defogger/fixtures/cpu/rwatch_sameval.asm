// tests/defogger/fixtures/cpu/rwatch_sameval.asm — Fixture for exact rwatch: same-value write must NOT trigger read
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    and rsp, -16
before_test:
    nop
same_val_write:
    mov rax, 0x1122334455667788
    mov qword [g_val], rax          // writes SAME value already in g_val -> NOT a read!
after_same_write:
    nop
real_read:
    mov rcx, qword [g_val]          // actual read -> MUST trigger rwatch!
after_read:
    nop
    mov edi, 0
    call linux.exit

emit linux.text

align 4096
text_end:
rw_start:
align 8
g_val:
    qword 0x1122334455667788
file_end:
