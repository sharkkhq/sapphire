// tests/defogger/fixtures/cpu/avx.asm — x86-64 fixture: loads known 256-bit values into YMM0/YMM1
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    and rsp, -16
    lea rsi, [vec0]
    vmovdqu ymm0, ymmword [rsi]
    lea rsi, [vec1]
    vmovdqu ymm1, ymmword [rsi]
check_point:
    nop
    vzeroupper
    xor edi, edi
    call linux.exit

emit linux.text

align 32
vec0:
    qword 0x0102030405060708
    qword 0x1112131415161718
    qword 0x2122232425262728
    qword 0x3132333435363738
vec1:
    qword 0xaabbccddeeff0011
    qword 0x2233445566778899
    qword 0xdeadbeefcafebabe
    qword 0x0f1e2d3c4b5a6978

align 4096
text_end:
rw_start:
    qword 0
file_end:
