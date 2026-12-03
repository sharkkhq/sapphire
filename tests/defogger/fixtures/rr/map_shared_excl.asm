// tests/defogger/fixtures/rr/map_shared_excl.asm — Exclusive MAP_SHARED via memfd_create + write/mmap
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

_start:
    // Create exclusive memfd
    lea rdi, [s_name]
    xor esi, esi
    mov eax, 319                // SYS_memfd_create
    syscall
    mov r12, rax

    // Write 4096 bytes into memfd so page is backed
    mov rdi, r12
    lea rsi, [init_page]
    mov edx, 4096
    mov eax, 1                  // SYS_write
    syscall

    // mmap(NULL, 4096, PROT_READ|PROT_WRITE, MAP_SHARED, fd, 0) -> allowed (exclusively owned!)
    xor edi, edi
    mov esi, 4096
    mov edx, 3
    mov r10d, 1                 // MAP_SHARED
    mov r8, r12
    xor r9d, r9d
    mov eax, 9                  // SYS_mmap
    syscall
    mov r13, rax

    mov rax, qword [r13]
    add qword [r13 + 8], rax
    mov rdi, qword [r13 + 8]
    and edi, 0x3f

    mov rdi, r12
    mov eax, 3                  // SYS_close
    syscall

    mov rdi, qword [r13 + 8]
    and edi, 0x3f
    mov eax, 60
    syscall

s_name: byte "rr_excl", 0

align 4096
text_end:
rw_start:
init_page:
    qword 0x42, 0x10
file_end:
region bss, address=file_end
    init_pad: reserve u8[4080], align=1
    bss_end:  reserve u8[1], align=1
end
