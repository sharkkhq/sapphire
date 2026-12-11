// std/arch/x86_64.asm — Layer 0: x86-64 Architecture Constants, Control Registers, MSRs, Paging, GDT/IDT/TSS & LAPIC (0 bytes emitted)
// Dependencies: none (genuinely freestanding)

module_version 1, 0, 0

PAGE_SIZE    = 4096
PAGE_SHIFT   = 12
PAGE_MASK    = ~(PAGE_SIZE - 1)
PAGE_SIZE_2M = 2097152
PAGE_SIZE_1G = 1073741824
STACK_ALIGN  = 16
CACHE_LINE   = 64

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
CR0_NE = 1 << 5
CR0_WP = 1 << 16
CR0_NW = 1 << 29
CR0_CD = 1 << 30
CR0_PG = 1 << 31

// CR4 bits
CR4_VME        = 1 << 0
CR4_PVI        = 1 << 1
CR4_TSD        = 1 << 2
CR4_DE         = 1 << 3
CR4_PSE        = 1 << 4
CR4_PAE        = 1 << 5
CR4_MCE        = 1 << 6
CR4_PGE        = 1 << 7
CR4_PCE        = 1 << 8
CR4_OSFXSR     = 1 << 9
CR4_OSXMMEXCPT = 1 << 10
CR4_FSGSBASE   = 1 << 16
CR4_PCIDE      = 1 << 17
CR4_OSXSAVE    = 1 << 18
CR4_SMEP       = 1 << 20
CR4_SMAP       = 1 << 21

// Model-Specific Registers (MSRs)
MSR_APIC_BASE      = 0x0000001b
MSR_PAT            = 0x00000277
MSR_X2APIC_BASE    = 0x00000800
MSR_EFER           = 0xc0000080 // advise:ignore enum-opportunity
MSR_STAR           = 0xc0000081
MSR_LSTAR          = 0xc0000082
MSR_CSTAR          = 0xc0000083
MSR_SFMASK         = 0xc0000084
MSR_FS_BASE        = 0xc0000100
MSR_GS_BASE        = 0xc0000101
MSR_KERNEL_GS_BASE = 0xc0000102

// IA32_EFER bits
EFER_SCE = 1 << 0
EFER_LME = 1 << 8
EFER_LMA = 1 << 10
EFER_NXE = 1 << 11

// 4-Level / 5-Level Page Table Entry Flags
PTE_PRESENT   = 1 << 0
PTE_WRITABLE  = 1 << 1
PTE_USER      = 1 << 2
PTE_PWT       = 1 << 3
PTE_PCD       = 1 << 4
PTE_ACCESSED  = 1 << 5
PTE_DIRTY     = 1 << 6
PTE_HUGE      = 1 << 7
PTE_GLOBAL    = 1 << 8
PTE_NO_EXEC   = 1 << 63
PTE_ADDR_MASK = 0x000ffffffffff000

// IDT Gate Types & Descriptor Flags
IDT_TYPE_INT_GATE  = 0x8e
IDT_TYPE_TRAP_GATE = 0x8f
IDT_TYPE_USER_INT  = 0xee

GDT_ACCESS_PRESENT = 1 << 7
GDT_ACCESS_DPL3    = 3 << 5
GDT_ACCESS_CODE_DR = 1 << 4
GDT_ACCESS_EXEC    = 1 << 3
GDT_ACCESS_RW      = 1 << 1
GDT_FLAG_LONG      = 1 << 5
GDT_FLAG_GRAN_4K   = 1 << 7

// Local APIC MMIO Register Offsets
LAPIC_ID         = 0x020
LAPIC_VERSION    = 0x030
LAPIC_TPR        = 0x080
LAPIC_EOI        = 0x0b0
LAPIC_SVR        = 0x0f0
LAPIC_ESR        = 0x280
LAPIC_ICR_LO     = 0x300
LAPIC_ICR_HI     = 0x310
LAPIC_LVT_TIMER  = 0x320
LAPIC_LVT_LINT0  = 0x350
LAPIC_LVT_LINT1  = 0x360
LAPIC_LVT_ERROR  = 0x370
LAPIC_TIMER_INIT = 0x380
LAPIC_TIMER_CUR  = 0x390
LAPIC_TIMER_DIV  = 0x3e0

// CPU Exception Vectors
VEC_DIVIDE_ERR  = 0 // advise:ignore enum-opportunity
VEC_DEBUG       = 1
VEC_NMI         = 2
VEC_BREAKPOINT  = 3
VEC_OVERFLOW    = 4
VEC_BOUND_RANGE = 5
VEC_INVALID_OP  = 6
VEC_DEVICE_NA   = 7
VEC_DOUBLE_FLT  = 8
VEC_INVALID_TSS = 10 // advise:ignore enum-opportunity
VEC_SEG_NP      = 11
VEC_STACK_FLT   = 12
VEC_GEN_PROT    = 13
VEC_PAGE_FLT    = 14
VEC_X87_FP      = 16 // advise:ignore enum-opportunity
VEC_ALIGN_CHK   = 17
VEC_MACHINE_CHK = 18
VEC_SIMD_FP     = 19

// Hardware Descriptor Structures (wire-packed)
struct DescriptorTableReg
	limit: u16
	base:  u64
end
assert DescriptorTableReg.SIZE == 10

struct IdtEntry64
	offset_lo:  u16
	selector:   u16
	ist:        u8
	type_attr:  u8
	offset_mid: u16
	offset_hi:  u32
	reserved:   u32
end
assert IdtEntry64.SIZE == 16

struct Tss64
	reserved0: u32
	rsp0:      u64
	rsp1:      u64
	rsp2:      u64
	reserved1: u64
	ist1:      u64
	ist2:      u64
	ist3:      u64
	ist4:      u64
	ist5:      u64
	ist6:      u64
	ist7:      u64
	reserved2: u64
	reserved3: u16
	iomap_off: u16
end
assert Tss64.SIZE == 104
