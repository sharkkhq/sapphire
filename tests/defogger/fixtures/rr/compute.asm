// tests/defogger/fixtures/rr/compute.asm — Pure compute loop fixture (for determinism & overhead benchmarks)
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys

bits 64
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

_start:
    // 2,000,000 iterations of deterministic PRNG + conditional branches
    mov ecx, 2000000
    mov rax, 0x123456789abcdef1
    mov r8, 6364136223846793005
    mov r9, 1442695040888963407
    xor rbx, rbx
.loop:
    imul rax, r8
    add rax, r9
    test rax, 1
    jz .even
    add rbx, rax
    jmp .next
.even:
    xor rbx, rax
.next:
    dec ecx
    jnz .loop

    // Exit with (rbx & 0x3f)
    mov rdi, rbx
    and edi, 0x3f
    mov eax, sys.SYS_EXIT_GROUP
    syscall

text_end:
align 4096
rw_start:
file_end:
mem_end:
