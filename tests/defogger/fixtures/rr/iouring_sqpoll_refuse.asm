// tests/defogger/fixtures/rr/iouring_sqpoll_refuse.asm — io_uring_setup(IORING_SETUP_SQPOLL); MUST be refused (exit 2)
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    mov dword [params + 8], 2       // IORING_SETUP_SQPOLL = 2
    mov edi, 8
    lea rsi, [params]
    mov eax, 425                    // SYS_io_uring_setup
    syscall

    xor edi, edi
    mov eax, 231
    syscall

align 4096
text_end:
rw_start:
    params: qword 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
file_end:
