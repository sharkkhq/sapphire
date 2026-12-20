// std/arch/riscv64.asm — Layer 0: RISC-V RV64GC+V+H Architectural Constants, CSRs, Sv39/Sv48 PTEs & SBI IDs (0 bytes emitted)
// Dependencies: none (genuinely freestanding)

module_version 1, 0, 0

PAGE_SIZE   = 4096
PAGE_SHIFT  = 12
PAGE_MASK   = ~(PAGE_SIZE - 1)
STACK_ALIGN = 16
CACHE_LINE  = 64

// ---- Privilege Modes ----
PRIV_U = 0
PRIV_S = 1
PRIV_M = 3

// ---- Standard CSR Numbers ----
CSR_FFLAGS   = 0x001
CSR_FRM      = 0x002
CSR_FCSR     = 0x003
CSR_VSTART   = 0x008
CSR_CYCLE    = 0xC00
CSR_TIME     = 0xC01
CSR_INSTRET  = 0xC02
CSR_VL       = 0xC20
CSR_VTYPE    = 0xC21
CSR_VLENB    = 0xC22

CSR_SSTATUS  = 0x100
CSR_SIE      = 0x104
CSR_STVEC    = 0x105
CSR_SSCRATCH = 0x140 // advise:ignore enum-opportunity
CSR_SEPC     = 0x141
CSR_SCAUSE   = 0x142
CSR_STVAL    = 0x143
CSR_SIP      = 0x144
CSR_SATP     = 0x180

CSR_MSTATUS  = 0x300 // advise:ignore enum-opportunity
CSR_MISA     = 0x301
CSR_MEDELEG  = 0x302
CSR_MIDELEG  = 0x303
CSR_MIE      = 0x304
CSR_MTVEC    = 0x305
CSR_MSCRATCH = 0x340 // advise:ignore enum-opportunity
CSR_MEPC     = 0x341
CSR_MCAUSE   = 0x342
CSR_MTVAL    = 0x343
CSR_MIP      = 0x344
CSR_MHARTID  = 0xF14

CSR_VSATP    = 0x280
CSR_HSTATUS  = 0x600
CSR_HGATP    = 0x680

// ---- Sv39 / Sv48 SATP Modes & PTE Flags ----
SATP_MODE_SHIFT = 60
SATP_MODE_BARE  = 0
SATP_MODE_SV39  = 8
SATP_MODE_SV48  = 9
SATP_MODE_SV57  = 10

PTE_V = 1 << 0
PTE_R = 1 << 1
PTE_W = 1 << 2
PTE_X = 1 << 3
PTE_U = 1 << 4
PTE_G = 1 << 5
PTE_A = 1 << 6
PTE_D = 1 << 7

// ---- Synchronous Exception Causes ----
CAUSE_INSN_MISALIGNED  = 0 // advise:ignore enum-opportunity
CAUSE_INSN_ACCESS      = 1
CAUSE_ILLEGAL_INSN     = 2
CAUSE_BREAKPOINT       = 3
CAUSE_LOAD_MISALIGNED  = 4
CAUSE_LOAD_ACCESS      = 5
CAUSE_STORE_MISALIGNED = 6
CAUSE_STORE_ACCESS     = 7
CAUSE_ECALL_U          = 8
CAUSE_ECALL_S          = 9
CAUSE_ECALL_M          = 11
CAUSE_INSN_PF          = 12
CAUSE_LOAD_PF          = 13
CAUSE_STORE_PF         = 15

// ---- OpenSBI v0.2 / v2.0 Extension IDs ----
SBI_EXT_LEGACY_PUTCHAR  = 0x01
SBI_EXT_LEGACY_SHUTDOWN = 0x08
SBI_EXT_BASE            = 0x10
SBI_EXT_TIME            = 0x54494D45
SBI_EXT_SRST            = 0x53525354
SBI_EXT_DBCN            = 0x4442434E
