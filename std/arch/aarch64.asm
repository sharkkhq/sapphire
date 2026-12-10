// std/arch/aarch64.asm — Layer 0: AArch64 architecture constants (0 bytes emitted)
// Dependencies: none (genuinely freestanding)

module_version 1, 0, 0

PAGE_SIZE   = 4096
PAGE_SHIFT  = 12
PAGE_MASK   = ~(PAGE_SIZE - 1)
STACK_ALIGN = 16
INSN_SIZE   = 4
CACHE_LINE  = 64

// PSTATE NZCV bits
PSTATE_V = 1 << 28
PSTATE_C = 1 << 29
PSTATE_Z = 1 << 30
PSTATE_N = 1 << 31

// PSTATE DAIF interrupt mask bits
DAIF_F = 1 << 6
DAIF_I = 1 << 7
DAIF_A = 1 << 8
DAIF_D = 1 << 9
