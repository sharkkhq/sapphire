// Handwritten native x86-64 golden for bswap32 (3 instructions, 6 bytes)
bits 64
bswap32:
    bswap edx
    mov rax, rdx
    ret
