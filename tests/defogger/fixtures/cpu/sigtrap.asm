// tests/defogger/fixtures/cpu/sigtrap.asm — x86-64 freestanding fixture: deliberate application int3
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    and rsp, -16
    mov rax, 0xdeadbeef
app_trap:
    int3
after_trap:
    mov edi, 7
    call linux.exit

emit linux.text

align 4096
text_end:
rw_start:
    qword 0
file_end:
