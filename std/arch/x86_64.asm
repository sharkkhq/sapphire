// std/arch/x86_64.asm — Layer 0: x86-64 architecture constants (0 bytes emitted)
// Dependencies: none (genuinely freestanding)

module_version 1, 0, 0

PAGE_SIZE   = 4096
PAGE_SHIFT  = 12
PAGE_MASK   = ~(PAGE_SIZE - 1)
STACK_ALIGN = 16
CACHE_LINE  = 64

// RFLAGS bits
RFLAGS_CF = 1 << 0
RFLAGS_PF = 1 << 2
RFLAGS_AF = 1 << 4
RFLAGS_ZF = 1 << 6
RFLAGS_SF = 1 << 7
RFLAGS_TF = 1 << 8
RFLAGS_IF = 1 << 9
RFLAGS_DF = 1 << 10
RFLAGS_OF = 1 << 11

// CR0 bits
CR0_PE = 1 << 0
CR0_MP = 1 << 1
CR0_EM = 1 << 2
CR0_TS = 1 << 3
CR0_WP = 1 << 16
CR0_PG = 1 << 31
