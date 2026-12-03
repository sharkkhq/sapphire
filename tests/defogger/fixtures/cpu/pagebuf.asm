// tests/defogger/fixtures/cpu/pagebuf.asm — x86-64 fixture: 1 mapped page followed by unmapped page
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    and rsp, -16
    // Map 2 contiguous pages (8192 bytes) at deterministic 0x600000
    mov edi, 0x600000
    mov esi, 8192
    mov edx, sys.PROT_READ | sys.PROT_WRITE
    mov ecx, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS | sys.MAP_FIXED
    mov r8, -1
    xor r9d, r9d
    call linux.mmap
    mov r12, rax                // page0 base

    // Unmap the second page so page0+4096 is guaranteed unmapped
    lea rdi, [r12 + 4096]
    mov esi, 4096
    call linux.munmap

    // Write 8 known bytes at the end of page0 (page0 + 4088)
    lea r13, [r12 + 4088]
    mov rax, 0x2211ffeeddccbbaa
    mov qword [r13], rax
    // Store edge address in g_edge_ptr and r13
    lea rdi, [g_edge_ptr]
    mov qword [rdi], r13
ready_point:
    nop
    xor edi, edi
    call linux.exit

emit linux.text

align 4096
text_end:
rw_start:
g_edge_ptr:
    qword 0
file_end:
