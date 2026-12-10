// tests/defogger/fixtures/record/pipe_mmap.asm — SYS_PIPE + SYS_WRITE + SYS_READ + SYS_MMAP + stores
// Pure Sapphire x86-64 ELF64 fixture for syscall output-buffer & mmap page tracking tests.

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

align 8
pipe_payload: byte "KDBREC42"

align 16
_start:
    // 1. pipe(&pipe_fds)
    lea rdi, [rel pipe_fds]
    mov eax, 22                     // SYS_PIPE
    syscall
    test rax, rax
    js .fail

    // 2. write(pipe_fds[1], "KDBREC42", 8)
    mov edi, dword [rel pipe_fds + 4]
    lea rsi, [rel pipe_payload]
    mov edx, 8
    mov eax, sys.SYS_WRITE
    syscall

    // 3. read(pipe_fds[0], &pipe_buf, 8) -> kernel writes 8 bytes into pipe_buf!
    mov edi, dword [rel pipe_fds + 0]
    lea rsi, [rel pipe_buf]
    mov edx, 8
    mov eax, sys.SYS_READ
    syscall

    // 4. mmap(0, 4096, PROT_READ|PROT_WRITE, MAP_PRIVATE|MAP_ANONYMOUS, -1, 0)
    xor edi, edi
    mov esi, 4096
    mov edx, sys.PROT_READ | sys.PROT_WRITE
    mov r10d, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
    mov r8, -1
    xor r9d, r9d
    mov eax, sys.SYS_MMAP
    syscall
    mov r12, rax
    mov qword [rel mmap_ptr], r12

    // 5. Store known values into mmap'd page
    mov rax, 0xdeadbeefcafebabe
    mov qword [r12 + 0], rax
    mov rbx, qword [rel pipe_buf]
    mov qword [r12 + 8], rbx

    // 6. Close pipe fds
    mov edi, dword [rel pipe_fds + 0]
    mov eax, sys.SYS_CLOSE
    syscall
    mov edi, dword [rel pipe_fds + 4]
    mov eax, sys.SYS_CLOSE
    syscall

    xor edi, edi
    mov eax, sys.SYS_EXIT_GROUP
    syscall

.fail:
    mov edi, 1
    mov eax, sys.SYS_EXIT_GROUP
    syscall

align 4096
text_end:

rw_start:
pipe_fds:  dword 0, 0
pipe_buf:  qword 0
mmap_ptr:  qword 0
file_end:

region bss, address=file_end
bss_end: reserve u8[1], align=1
end
