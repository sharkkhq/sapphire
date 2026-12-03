// tests/defogger/fixtures/rr/rdtsc.asm — RDTSC + RDTSCP + CPUID deterministic trap/replay fixture
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys

bits 64
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

_start:
    // 1. Execute RDTSC and branch based on its low bits!
    rdtsc
    shl rdx, 32
    or rax, rdx
    mov r12, rax

    // Conditional loop whose iteration count depends on RDTSC!
    mov rcx, r12
    and ecx, 0xff
    add ecx, 16
    xor r13, r13
.l1:
    add r13, rcx
    dec ecx
    jnz .l1

    // 2. Execute RDTSCP
    rdtscp
    shl rdx, 32
    or rax, rdx
    xor r13, rax
    xor r13, rcx

    // 3. Execute CPUID (leaf 0)
    xor eax, eax
    xor ecx, ecx
    cpuid
    xor r13, rax
    xor r13, rbx
    xor r13, rcx
    xor r13, rdx

    // Exit with (r13 & 0x3f)
    mov rdi, r13
    and edi, 0x3f
    mov eax, sys.SYS_EXIT_GROUP
    syscall

text_end:
align 4096
rw_start:
file_end:
mem_end:
