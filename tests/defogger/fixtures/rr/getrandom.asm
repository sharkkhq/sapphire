// tests/defogger/fixtures/rr/getrandom.asm — getrandom + clock_gettime nondeterministic input fixture
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys

bits 64
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

_start:
    sub rsp, 64
    // getrandom(rsp, 32, 0)
    mov rdi, rsp
    mov esi, 32
    xor edx, edx
    mov eax, 318                    // SYS_GETRANDOM
    syscall
    cmp rax, 32
    jne .fail

    // clock_gettime(CLOCK_MONOTONIC, rsp+32)
    mov edi, sys.CLOCK_MONOTONIC
    lea rsi, [rsp + 32]
    mov eax, sys.SYS_CLOCK_GETTIME
    syscall
    test rax, rax
    js .fail

    // Data-dependent branch loop driven by random bytes + monotonic nsec!
    mov r12, qword [rsp + 0]
    xor r12, qword [rsp + 8]
    xor r12, qword [rsp + 16]
    xor r12, qword [rsp + 24]
    xor r12, qword [rsp + 32]       // tv_sec
    xor r12, qword [rsp + 40]       // tv_nsec

    mov rcx, r12
    and ecx, 0x1ff
    add ecx, 32
    xor rbx, rbx
.loop:
    test r12, 1
    jz .b0
    add rbx, rcx
    jmp .b1
.b0:
    xor rbx, rcx
.b1:
    ror r12, 1
    dec ecx
    jnz .loop

    // Exit with (rbx & 0x3f)
    mov rdi, rbx
    and edi, 0x3f
    mov eax, sys.SYS_EXIT_GROUP
    syscall

.fail:
    mov edi, 99
    mov eax, sys.SYS_EXIT_GROUP
    syscall

text_end:
align 4096
rw_start:
file_end:
mem_end:
