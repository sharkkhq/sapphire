// Handwritten native AArch64 golden for bswap32 (3 instructions, 12 bytes)
bswap32:
    rev w2, w2
    mov x0, x2
    ret
