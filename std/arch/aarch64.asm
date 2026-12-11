// std/arch/aarch64.asm — Layer 0: AArch64 Architecture Constants, System Registers, Translation Descriptors, GIC & Vector Offsets (0 bytes emitted)
// Dependencies: none (genuinely freestanding)

module_version 1, 0, 0

PAGE_SIZE     = 4096
PAGE_SHIFT    = 12
PAGE_MASK     = ~(PAGE_SIZE - 1)
PAGE_SIZE_16K = 16384
PAGE_SIZE_64K = 65536
BLOCK_SIZE_2M = 2097152
BLOCK_SIZE_1G = 1073741824
STACK_ALIGN   = 16
INSN_SIZE     = 4
CACHE_LINE    = 64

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

// Exception Levels & SPSR_EL1 Mode Values
EL_SHIFT  = 2
EL_MASK   = 0x3
SPSR_EL0T = 0x0
SPSR_EL1T = 0x4
SPSR_EL1H = 0x5
SPSR_EL2H = 0x9

// SCTLR_EL1 Control Bits
SCTLR_M   = 1 << 0
SCTLR_A   = 1 << 1
SCTLR_C   = 1 << 2
SCTLR_SA  = 1 << 3
SCTLR_I   = 1 << 12
SCTLR_WXN = 1 << 19
SCTLR_EE  = 1 << 25
SCTLR_UCI = 1 << 26

// TCR_EL1 Fields (4KB Granule Defaults)
TCR_T0SZ_SHIFT  = 0
TCR_IRGN0_WBWA  = 1 << 8
TCR_ORGN0_WBWA  = 1 << 10
TCR_SH0_INNER   = 3 << 12
TCR_TG0_4K      = 0 << 14
TCR_T1SZ_SHIFT  = 16
TCR_IRGN1_WBWA  = 1 << 24
TCR_ORGN1_WBWA  = 1 << 26
TCR_SH1_INNER   = 3 << 28
TCR_TG1_4K      = 2 << 30
TCR_IPS_48BIT   = 5 << 32

// MAIR_EL1 Memory Attribute Encodings
MAIR_DEVICE_NGNRNE = 0x00
MAIR_DEVICE_NGNRE  = 0x04
MAIR_NORMAL_NC     = 0x44
MAIR_NORMAL_WB     = 0xff

// Stage-1 Translation Table Descriptor Bits
DESC_VALID     = 1 << 0
DESC_TABLE     = 3
DESC_PAGE      = 3
DESC_BLOCK     = 1
DESC_AP_RW_EL1 = 0 << 6
DESC_AP_RW_ALL = 1 << 6
DESC_AP_RO_EL1 = 2 << 6
DESC_AP_RO_ALL = 3 << 6
DESC_SH_OUTER  = 2 << 8
DESC_SH_INNER  = 3 << 8
DESC_AF        = 1 << 10
DESC_NG        = 1 << 11
DESC_PXN       = 1 << 53
DESC_UXN       = 1 << 54
DESC_ADDR_MASK = 0x0000fffffffff000

// ESR_EL1 Exception Classes
ESR_EC_SHIFT    = 26
ESR_EC_MASK     = 0x3f
ESR_EC_UNKNOWN  = 0x00
ESR_EC_SVC64    = 0x15
ESR_EC_IABT_LO  = 0x20
ESR_EC_IABT_CUR = 0x21
ESR_EC_DABT_LO  = 0x24
ESR_EC_DABT_CUR = 0x25
ESR_EC_BRK64    = 0x3c

// GICv2 / GICv3 Register Offsets
GICD_CTLR       = 0x0000
GICD_TYPER      = 0x0004
GICD_ISENABLER  = 0x0100
GICD_ICENABLER  = 0x0180
GICD_ISPENDR    = 0x0200
GICD_ICPENDR    = 0x0280
GICD_IPRIORITYR = 0x0400
GICD_ITARGETSR  = 0x0800
GICD_ICFGR      = 0x0c00
GICD_IROUTER    = 0x6000
GICR_WAKER      = 0x0014
GICR_SGI_BASE   = 0x10000
GICC_CTLR       = 0x0000
GICC_PMR        = 0x0004
GICC_IAR        = 0x000c
GICC_EOIR       = 0x0010

// Exception Vector Table Offsets (VBAR_EL1)
VBAR_SYNC_SP0 = 0x000
VBAR_IRQ_SP0  = 0x080
VBAR_FIQ_SP0  = 0x100
VBAR_SERR_SP0 = 0x180
VBAR_SYNC_SPX = 0x200
VBAR_IRQ_SPX  = 0x280
VBAR_FIQ_SPX  = 0x300
VBAR_SERR_SPX = 0x380
VBAR_SYNC_A64 = 0x400
VBAR_IRQ_A64  = 0x480
VBAR_FIQ_A64  = 0x500
VBAR_SERR_A64 = 0x580
