// tests/defogger/fixtures/perf/ptr_chase.asm — 64 MiB pseudo-random pointer-chasing fixture
// Designed to exceed Zen 4's 32 MiB L3 cache and trigger dominant L3/DRAM misses on the chase load line.

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=file_end - rw_start)

// 1,048,576 nodes * 64 bytes/node = 64 MiB
NUM_NODES = 1048576
BUF_BYTES = 67108864

_start:
    // mmap(NULL, 64 MiB, PROT_READ|PROT_WRITE, MAP_PRIVATE|MAP_ANONYMOUS, -1, 0)
    xor edi, edi
    mov esi, BUF_BYTES
    mov edx, 3                      // PROT_READ | PROT_WRITE
    mov r10d, 0x22                  // MAP_PRIVATE | MAP_ANONYMOUS
    mov r8, -1
    xor r9d, r9d
    mov eax, 9                      // SYS_mmap
    syscall
    mov rbx, rax                    // base pointer

    // Build full-period Hull-Dobell LCG permutation over 2^20 cache-line-aligned nodes:
    // next(i) = (i * 1664525 + 1013904223) & (NUM_NODES - 1)
    // Store byte offset (next * 64) at base + i * 64.
    xor ecx, ecx                    // i = 0
.init_lp:
    mov rax, rcx
    imul rax, rax, 1664525
    add rax, 1013904223
    and eax, 0xFFFFF
    shl rax, 6                      // byte offset of next node
    mov rdx, rcx
    shl rdx, 6
    mov qword [rbx + rdx], rax
    inc ecx
    cmp ecx, NUM_NODES
    jb .init_lp

    // Hot pointer-chasing loop: 4,000,000 dependent L3/DRAM cache-line loads
    xor eax, eax                    // cur byte offset = 0
    mov ecx, 4000000
.chase_lp:
    mov rax, qword [rbx + rax]      // PTR_CHASE_LOAD_LINE
    dec ecx
    jnz .chase_lp

    // Exit with low byte of rax masked to 0
    xor edi, edi
    mov eax, 60                     // SYS_exit
    syscall

align 4096
text_end:
rw_start:
    qword 0
file_end:
