// tests/defogger/fixtures/rr/big_read.asm — 512 KiB single-syscall read (tests >256 KiB KTR streaming)
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

BUF_SIZE = 524288               // 512 KiB (2x old 256 KiB cap)

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

_start:
    // mmap 512 KiB anonymous buffer
    xor edi, edi
    mov esi, BUF_SIZE
    mov edx, 3                  // PROT_READ | PROT_WRITE
    mov r10d, 0x22              // MAP_PRIVATE | MAP_ANONYMOUS
    mov r8, -1
    xor r9d, r9d
    mov eax, 9                  // SYS_mmap
    syscall
    mov r12, rax                // buf

    // Open /dev/urandom
    mov edi, -100               // AT_FDCWD
    lea rsi, [s_urandom]
    xor edx, edx                // O_RDONLY
    xor r10d, r10d
    mov eax, 257                // SYS_openat
    syscall
    mov r13, rax                // fd

    // Single 512 KiB read()!
    mov rdi, r13
    mov rsi, r12
    mov edx, BUF_SIZE
    xor eax, eax                // SYS_read
    syscall
    mov r14, rax                // bytes read

    mov rdi, r13
    mov eax, 3                  // SYS_close
    syscall

    // Hash all 512 KiB bytes
    xor r8d, r8d
    xor ecx, ecx
.h_lp:
    cmp rcx, r14
    jae .h_done
    xor r8, qword [r12 + rcx]
    add r8, 17
    add rcx, 8
    jmp .h_lp
.h_done:
    mov rdi, r8
    and edi, 0x3f
    mov eax, 60                 // SYS_exit
    syscall

s_urandom: byte "/dev/urandom", 0

align 4096
text_end:
rw_start:
    qword 0
file_end:
