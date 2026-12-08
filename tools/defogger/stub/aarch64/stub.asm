// tools/defogger/stub/aarch64/stub.asm — AArch64 bare-metal KDP v1 debug stub (QEMU virt, Wave 3 complete)
// Features:
//   - Entry at EL1 or EL2 (drops EL2 -> EL1h cleanly, clears MDCR_EL2.TDE, records PSCI conduit)
//   - Identity MMU: GICD/GICR/PL011 (0x08000000..0x091FFFFF) as Device-nGnRnE,
//     RAM (0x40000000..0x7FFFFFFF) as Normal WB, all other addresses unmapped
//   - SMP up to 4 cores: PSCI CPU_ON (HVC at EL1 / SMC at EL2), per-core contexts & 16 KiB stacks,
//     GICv3 SGI 0 stop-all rendezvous with ack/timeout masks, per-core regs, resume-all & step-one
//   - Interrupt-driven PL011 UART RX break-in via GICv3 SPI 33 (EL1t IRQ vector +0x080)
//   - Full GP (X0-X30, SP, ELR, SPSR) + full FP/SIMD (Q0-Q31, FPCR, FPSR) save/restore & write,
//     plus SVE detection (ID_AA64PFR0_EL1.SVE) and KDP_BANK_SVE (bank 2)
//   - All architectural HW comparators (up to 16 BRPs & 16 WRPs per ID_AA64DFR0_EL1, not capped at 4)
//   - In-stub KSP1 conditional breakpoints (verified on receipt, budgeted, zero host round-trip when false)
//   - Fault-safe memory read/write via EL1h Data Abort fixup & reentrancy guard
//
// Dependencies: tools/defogger/target/kdp/proto.asm, tools/defogger/stub/common/kdp_state.asm,
//               tools/defogger/stub/common/kdp_server.asm, tools/defogger/stub/common/ksp1.asm,
//               tools/defogger/stub/board/pl011.asm
// Regions: text

import "defogger/target/kdp/proto.asm" as proto
import "defogger/stub/common/kdp_state.asm" as st
import "defogger/stub/common/kdp_server.asm" as srv
import "defogger/stub/common/ksp1.asm" as ksp1
import "defogger/stub/board/pl011.asm" as pl011

// Fixed RAM addresses in QEMU virt RAM (0x40000000..0x7FFFFFFF)
A64_RAM_BASE      = 0x40100000      // Global stub state (24 KiB: 0x40100000..0x40105FFF)
A64_CORES_BASE    = 0x40110000      // 4 * 4096 = 16 KiB per-core contexts (0x40110000..0x40113FFF)
A64_MMU_L1        = 0x40120000      // 4 KiB L1 page table
A64_MMU_L2        = 0x40121000      // 4 KiB L2 page table
A64_STUB_STACK    = 0x40180000      // Per-core SP_EL1 stacks: 0x40180000 - core_id * 0x4000
A64_PAYLOAD_STACK = 0x401C0000      // Per-core SP_EL0 stacks: 0x401C0000 - core_id * 0x4000
A64_SVE_BASE      = 0x40400000      // 4 * 128 KiB per-core SVE/SME/ZA/ZT0 save area (0x40400000..0x4047FFFF)

// Per-core SVE/SME area offsets (inside A64_SVE_BASE + (core_id << 17))
SVE_OFF_HDR       = 0x0000          // vl_bytes:u32, flags:u32, Z0..Z31, P0..P15, FFR (max 8744B)
SVE_OFF_SME       = 0x3000          // svcr:u64, svl_bytes:u32, sme_flags:u32 (16B)
SVE_OFF_ZT0       = 0x4000          // SME2 ZT0 (64B, 4KiB aligned)
SVE_OFF_ZA        = 0x5000          // SME ZA array (SVL*SVL bytes, max 65536B, 4KiB aligned)

// QEMU virt GICv3 MMIO bases
GICD_BASE         = 0x08000000
GICR_BASE         = 0x080A0000      // 0x20000 stride per core
A64_IRQ_SGI_STOP  = 0
A64_IRQ_PL011_SPI = 33

A64_MAX_CORES     = 4
A64_CORE_STRIDE   = 4096
A64_MAX_SW_BP     = 16
A64_MAX_HW_SLOTS  = 16              // full architectural 16 BRP / 16 WRP
A64_MAX_COND_BPS  = 8
A64_CORE_REGS     = 34              // X0..X30, SP, PC(ELR), PSTATE(SPSR)
A64_CORE_BYTES    = 272             // 34 * 8
A64_FP_BYTES      = 528             // 32 * 16 (Q0..Q31) + FPCR(8) + FPSR(8)
A64_SVE_BYTES     = 520             // vl_bytes(4) + flags(4) + Z0..Z31(512 at VL=16B)

A64_RENDEZVOUS_TIMEOUT = 2000000

struct A64SwBp
    id:        u32                  // +0  0 = free
    orig_insn: u32                  // +4  saved 32-bit instruction
    addr:      u64                  // +8  4-byte aligned address
end
assert A64SwBp.SIZE == 16

struct A64HwBp
    id:    u32                      // +0  0 = free
    ctrl:  u32                      // +4  DBGBCR value
    addr:  u64                      // +8  DBGBVR value
end
assert A64HwBp.SIZE == 16

struct A64HwWp
    id:    u32                      // +0  0 = free
    ctrl:  u32                      // +4  DBGWCR value
    addr:  u64                      // +8  DBGWVR value (8-byte aligned)
end
assert A64HwWp.SIZE == 16

struct A64BpCond
    bp_id:  u32                     // +0  0 = free
    len:    u32                     // +4  KSP1 byte length
    code:   u8[256]                 // +8  verified KSP1 bytecode
end
assert A64BpCond.SIZE == 264

// Per-core context offsets (inside A64_CORES_BASE + core_id * 4096)
CORE_REGS            = 0            // 272 bytes (X0..X30, SP, ELR, SPSR)
CORE_FPSIMD          = 288          // 528 bytes (16B aligned: Q0..Q31 + FPCR + FPSR)
CORE_ONLINE          = 832          // u32
CORE_STOPPED         = 836          // u32
CORE_RESUME_CMD      = 840          // u32 (0=parked, 1=step, 2=cont, 3=detach)
CORE_STEP_OVER_KIND  = 844          // u32 (0=none, 1=SW_BP, 2=HW_BP, 3=HW_WP)
CORE_STEP_OVER_IDX   = 848          // u32
CORE_CONT_AFTER_STEP = 852          // u32
CORE_AT_WP_HIT       = 856          // u32
CORE_AT_HWBP_HIT     = 860          // u32
CORE_LAST_ESR        = 864          // u64
CORE_LAST_FAR        = 872          // u64

// Global flat offsets inside A64_RAM_BASE (0x40100000..0x40105FFF)
OFF_SW_BPS          = 0             // 16 * 16 = 256 bytes (0..255)
OFF_HW_BPS          = 256           // 16 * 16 = 256 bytes (256..511)
OFF_HW_WPS          = 512           // 16 * 16 = 256 bytes (512..767)
OFF_NEXT_ID         = 768           // u32
OFF_NUM_BRPS        = 772           // u32
OFF_NUM_WRPS        = 776           // u32
OFF_FAULT_ACTIVE    = 780           // u32
OFF_FAULT_OCCURRED  = 784           // u32
OFF_MON_LOCK        = 788           // u32 (0=free, 1=held)
OFF_MON_OWNER       = 792           // i32 (-1=none, else core_id)
OFF_ONLINE_CORES    = 796           // u32
OFF_STEP_ONE_OWNER  = 800           // u32
OFF_PSCI_USE_SMC    = 804           // u32
OFF_GIC_OK          = 808           // u32
OFF_SVE_OK          = 812           // u32
OFF_SVE_VL          = 816           // u32
OFF_INIT_FLAGS      = 820           // u32 (bit0=SMP, bit1=IRQ-enable)
OFF_FAULT_FIXUP_ELR = 824           // u64
OFF_AP_ENTRY        = 832           // u64
OFF_SME_OK          = 840           // u32 (1 if FEAT_SME implemented)
OFF_SME2_OK         = 844           // u32 (1 if FEAT_SME2 / ZT0 implemented)
OFF_SME_FA64        = 848           // u32 (1 if FEAT_SME_FA64 implemented)
OFF_SME_SVL         = 852           // u32 (streaming VL in bytes via RDSVL)
OFF_COND_BPS        = 1024          // 8 * 264 = 2112 bytes (1024..3135)
OFF_KDP             = 0x2000        // 14224 bytes (0x2000..0x578F)
A64_RAM_TOTAL       = 0x6000        // 24576 bytes

// Register offsets inside CORE_REGS
REG_SP              = 31 * 8        // 248
REG_PC              = 32 * 8        // 256 (ELR_EL1)
REG_PSTATE          = 33 * 8        // 264 (SPSR_EL1)

if_arch aarch64
    contract _hw_disable_all
        inputs    none
        outputs   none
        clobbers  x9, x13, flags
        stack_max 0
        stack_net 0
    end
    contract _hw_program_all
        inputs    none
        outputs   none
        clobbers  x0..x18, flags
        stack_max 0
        stack_net 0
    end
    contract _setup_mmu_tables
        inputs    none
        outputs   none
        clobbers  x0..x18, flags
        stack_max 0
        stack_net 0
    end
    contract _enable_mmu_this_core
        inputs    none
        outputs   none
        clobbers  x0..x18, flags
        stack_max 0
        stack_net 0
    end
    contract _init_gicv3_dist
        inputs    none
        outputs   none
        clobbers  x0..x18, flags
        stack_max 0
        stack_net 0
    end
    contract _init_gicv3_cpu
        inputs    x0
        outputs   none
        clobbers  x0..x18, flags
        stack_max 0
        stack_net 0
    end
    contract _find_sw_bp
        inputs    x0
        outputs   x0
        clobbers  x1..x18, flags
        stack_max 0
        stack_net 0
    end
    contract _patch_insn
        inputs    x0, x1
        outputs   none
        clobbers  x2..x18, flags
        stack_max 0
        stack_net 0
    end
    contract _smp_release_others
        inputs    none
        outputs   none
        clobbers  x0..x18, flags
        stack_max 0
        stack_net 0
    end
end

region text
if_arch aarch64
    // ---- 2048-byte Aligned EL1 Exception Vector Table ----
    align 2048
    vector_table:
        // +0x000: Current EL with SP0 — Synchronous (Target/Payload debug & fault)
        b   vec_el1t_sync
        align 128
        // +0x080: Current EL with SP0 — IRQ (PL011 SPI 33 HALT & GICv3 SGI 0 Stop)
        b   vec_el1t_irq
        align 128
        // +0x100: Current EL with SP0 — FIQ
        b   vec_unexpected
        align 128
        // +0x180: Current EL with SP0 — SError
        b   vec_unexpected
        align 128

        // +0x200: Current EL with SPx — Synchronous (Fault-safe mem fixup / reentrancy)
        b   vec_el1h_sync
        align 128
        // +0x280: Current EL with SPx — IRQ
        b   vec_unexpected
        align 128
        // +0x300: Current EL with SPx — FIQ
        b   vec_unexpected
        align 128
        // +0x380: Current EL with SPx — SError
        b   vec_unexpected
        align 128

        // +0x400: Lower EL AArch64 — Sync/IRQ/FIQ/SError
        b   vec_unexpected
        align 128
        b   vec_unexpected
        align 128
        b   vec_unexpected
        align 128
        b   vec_unexpected
        align 128

        // +0x600: Lower EL AArch32 — Sync/IRQ/FIQ/SError
        b   vec_unexpected
        align 128
        b   vec_unexpected
        align 128
        b   vec_unexpected
        align 128
        b   vec_unexpected
        align 128

    vec_unexpected:
        movz x9, #0x4010, lsl #16
        add  x9, x9, #OFF_KDP
        ldr  w10, [x9, #st.KdpStubState.reentry_count]
        add  w10, w10, #1
        str  w10, [x9, #st.KdpStubState.reentry_count]
    .halt:
        wfe
        b   .halt

    // ---- Current EL SPx Sync: Fault-Safe Memory Recovery & Reentrancy Guard ----
    vec_el1h_sync:
        stp  x9, x10, [sp, #-16]!
        movz x9, #0x4010, lsl #16
        ldr  w10, [x9, #OFF_FAULT_ACTIVE]
        cbz  w10, .reentrant
        mov  w10, #1
        str  w10, [x9, #OFF_FAULT_OCCURRED]
        ldr  x10, [x9, #OFF_FAULT_FIXUP_ELR]
        msr  elr_el1, x10
        ldp  x9, x10, [sp], #16
        eret
    .reentrant:
        add  x9, x9, #OFF_KDP
        ldr  w10, [x9, #st.KdpStubState.reentry_count]
        add  w10, w10, #1
        str  w10, [x9, #st.KdpStubState.reentry_count]
        mrs  x9, elr_el1
        add  x9, x9, #4
        msr  elr_el1, x9
        ldp  x9, x10, [sp], #16
        eret

    // ---- Helper: get selected core's A64CoreCtx* in x10 ----
    _sel_core_ptr:
        movz x9, #0x4010, lsl #16
        add  x11, x9, #OFF_KDP
        ldr  w10, [x11, #st.KdpStubState.selected_core]
        cmp  w10, #A64_MAX_CORES
        b.lo .ok
        mov  w10, #0
    .ok:
        movz x11, #0x4011, lsl #16
        add  x10, x11, x10, lsl #12
        ret

    // ---- Helper: I-cache / D-cache maintenance for 4-byte code patch ----
    _patch_insn:
        str  w1, [x0]
        dc   cvau, x0
        dsb  ish
        ic   ivau, x0
        dsb  ish
        isb
        ret

    // ---- Helper: disable ALL architectural HW BP & WP comparators (0..num-1) ----
    _hw_disable_all:
        movz x9, #0x4010, lsl #16
        ldr  w13, [x9, #OFF_NUM_BRPS]
        cbz  w13, .dis_wp
        msr  dbgbcr0_el1, xzr
        cmp  w13, #1
        b.ls .dis_wp
        msr  dbgbcr1_el1, xzr
        cmp  w13, #2
        b.ls .dis_wp
        msr  dbgbcr2_el1, xzr
        cmp  w13, #3
        b.ls .dis_wp
        msr  dbgbcr3_el1, xzr
        cmp  w13, #4
        b.ls .dis_wp
        msr  dbgbcr4_el1, xzr
        cmp  w13, #5
        b.ls .dis_wp
        msr  dbgbcr5_el1, xzr
        cmp  w13, #6
        b.ls .dis_wp
        msr  dbgbcr6_el1, xzr
        cmp  w13, #7
        b.ls .dis_wp
        msr  dbgbcr7_el1, xzr
        cmp  w13, #8
        b.ls .dis_wp
        msr  dbgbcr8_el1, xzr
        cmp  w13, #9
        b.ls .dis_wp
        msr  dbgbcr9_el1, xzr
        cmp  w13, #10
        b.ls .dis_wp
        msr  dbgbcr10_el1, xzr
        cmp  w13, #11
        b.ls .dis_wp
        msr  dbgbcr11_el1, xzr
        cmp  w13, #12
        b.ls .dis_wp
        msr  dbgbcr12_el1, xzr
        cmp  w13, #13
        b.ls .dis_wp
        msr  dbgbcr13_el1, xzr
        cmp  w13, #14
        b.ls .dis_wp
        msr  dbgbcr14_el1, xzr
        cmp  w13, #15
        b.ls .dis_wp
        msr  dbgbcr15_el1, xzr
    .dis_wp:
        ldr  w13, [x9, #OFF_NUM_WRPS]
        cbz  w13, .dis_done
        msr  dbgwcr0_el1, xzr
        cmp  w13, #1
        b.ls .dis_done
        msr  dbgwcr1_el1, xzr
        cmp  w13, #2
        b.ls .dis_done
        msr  dbgwcr2_el1, xzr
        cmp  w13, #3
        b.ls .dis_done
        msr  dbgwcr3_el1, xzr
        cmp  w13, #4
        b.ls .dis_done
        msr  dbgwcr4_el1, xzr
        cmp  w13, #5
        b.ls .dis_done
        msr  dbgwcr5_el1, xzr
        cmp  w13, #6
        b.ls .dis_done
        msr  dbgwcr6_el1, xzr
        cmp  w13, #7
        b.ls .dis_done
        msr  dbgwcr7_el1, xzr
        cmp  w13, #8
        b.ls .dis_done
        msr  dbgwcr8_el1, xzr
        cmp  w13, #9
        b.ls .dis_done
        msr  dbgwcr9_el1, xzr
        cmp  w13, #10
        b.ls .dis_done
        msr  dbgwcr10_el1, xzr
        cmp  w13, #11
        b.ls .dis_done
        msr  dbgwcr11_el1, xzr
        cmp  w13, #12
        b.ls .dis_done
        msr  dbgwcr12_el1, xzr
        cmp  w13, #13
        b.ls .dis_done
        msr  dbgwcr13_el1, xzr
        cmp  w13, #14
        b.ls .dis_done
        msr  dbgwcr14_el1, xzr
        cmp  w13, #15
        b.ls .dis_done
        msr  dbgwcr15_el1, xzr
    .dis_done:
        isb
        ret

    // ---- Helper: program ALL architectural HW BP & WP comparators (0..num-1) ----
    _hw_program_all:
        movz x9, #0x4010, lsl #16
        ldr  w13, [x9, #OFF_NUM_BRPS]
        add  x10, x9, #OFF_HW_BPS
        cbz  w13, .prog_wp
        ldr  x11, [x10, #A64HwBp.addr]
        ldr  w12, [x10, #A64HwBp.ctrl]
        msr  dbgbvr0_el1, x11
        msr  dbgbcr0_el1, x12
        cmp  w13, #1
        b.ls .prog_wp
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwBp.addr]
        ldr  w12, [x10, #A64HwBp.ctrl]
        msr  dbgbvr1_el1, x11
        msr  dbgbcr1_el1, x12
        cmp  w13, #2
        b.ls .prog_wp
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwBp.addr]
        ldr  w12, [x10, #A64HwBp.ctrl]
        msr  dbgbvr2_el1, x11
        msr  dbgbcr2_el1, x12
        cmp  w13, #3
        b.ls .prog_wp
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwBp.addr]
        ldr  w12, [x10, #A64HwBp.ctrl]
        msr  dbgbvr3_el1, x11
        msr  dbgbcr3_el1, x12
        cmp  w13, #4
        b.ls .prog_wp
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwBp.addr]
        ldr  w12, [x10, #A64HwBp.ctrl]
        msr  dbgbvr4_el1, x11
        msr  dbgbcr4_el1, x12
        cmp  w13, #5
        b.ls .prog_wp
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwBp.addr]
        ldr  w12, [x10, #A64HwBp.ctrl]
        msr  dbgbvr5_el1, x11
        msr  dbgbcr5_el1, x12
        cmp  w13, #6
        b.ls .prog_wp
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwBp.addr]
        ldr  w12, [x10, #A64HwBp.ctrl]
        msr  dbgbvr6_el1, x11
        msr  dbgbcr6_el1, x12
        cmp  w13, #7
        b.ls .prog_wp
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwBp.addr]
        ldr  w12, [x10, #A64HwBp.ctrl]
        msr  dbgbvr7_el1, x11
        msr  dbgbcr7_el1, x12
        cmp  w13, #8
        b.ls .prog_wp
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwBp.addr]
        ldr  w12, [x10, #A64HwBp.ctrl]
        msr  dbgbvr8_el1, x11
        msr  dbgbcr8_el1, x12
        cmp  w13, #9
        b.ls .prog_wp
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwBp.addr]
        ldr  w12, [x10, #A64HwBp.ctrl]
        msr  dbgbvr9_el1, x11
        msr  dbgbcr9_el1, x12
        cmp  w13, #10
        b.ls .prog_wp
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwBp.addr]
        ldr  w12, [x10, #A64HwBp.ctrl]
        msr  dbgbvr10_el1, x11
        msr  dbgbcr10_el1, x12
        cmp  w13, #11
        b.ls .prog_wp
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwBp.addr]
        ldr  w12, [x10, #A64HwBp.ctrl]
        msr  dbgbvr11_el1, x11
        msr  dbgbcr11_el1, x12
        cmp  w13, #12
        b.ls .prog_wp
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwBp.addr]
        ldr  w12, [x10, #A64HwBp.ctrl]
        msr  dbgbvr12_el1, x11
        msr  dbgbcr12_el1, x12
        cmp  w13, #13
        b.ls .prog_wp
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwBp.addr]
        ldr  w12, [x10, #A64HwBp.ctrl]
        msr  dbgbvr13_el1, x11
        msr  dbgbcr13_el1, x12
        cmp  w13, #14
        b.ls .prog_wp
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwBp.addr]
        ldr  w12, [x10, #A64HwBp.ctrl]
        msr  dbgbvr14_el1, x11
        msr  dbgbcr14_el1, x12
        cmp  w13, #15
        b.ls .prog_wp
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwBp.addr]
        ldr  w12, [x10, #A64HwBp.ctrl]
        msr  dbgbvr15_el1, x11
        msr  dbgbcr15_el1, x12
    .prog_wp:
        ldr  w13, [x9, #OFF_NUM_WRPS]
        add  x10, x9, #OFF_HW_WPS
        cbz  w13, .prog_done
        ldr  x11, [x10, #A64HwWp.addr]
        ldr  w12, [x10, #A64HwWp.ctrl]
        msr  dbgwvr0_el1, x11
        msr  dbgwcr0_el1, x12
        cmp  w13, #1
        b.ls .prog_done
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwWp.addr]
        ldr  w12, [x10, #A64HwWp.ctrl]
        msr  dbgwvr1_el1, x11
        msr  dbgwcr1_el1, x12
        cmp  w13, #2
        b.ls .prog_done
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwWp.addr]
        ldr  w12, [x10, #A64HwWp.ctrl]
        msr  dbgwvr2_el1, x11
        msr  dbgwcr2_el1, x12
        cmp  w13, #3
        b.ls .prog_done
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwWp.addr]
        ldr  w12, [x10, #A64HwWp.ctrl]
        msr  dbgwvr3_el1, x11
        msr  dbgwcr3_el1, x12
        cmp  w13, #4
        b.ls .prog_done
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwWp.addr]
        ldr  w12, [x10, #A64HwWp.ctrl]
        msr  dbgwvr4_el1, x11
        msr  dbgwcr4_el1, x12
        cmp  w13, #5
        b.ls .prog_done
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwWp.addr]
        ldr  w12, [x10, #A64HwWp.ctrl]
        msr  dbgwvr5_el1, x11
        msr  dbgwcr5_el1, x12
        cmp  w13, #6
        b.ls .prog_done
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwWp.addr]
        ldr  w12, [x10, #A64HwWp.ctrl]
        msr  dbgwvr6_el1, x11
        msr  dbgwcr6_el1, x12
        cmp  w13, #7
        b.ls .prog_done
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwWp.addr]
        ldr  w12, [x10, #A64HwWp.ctrl]
        msr  dbgwvr7_el1, x11
        msr  dbgwcr7_el1, x12
        cmp  w13, #8
        b.ls .prog_done
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwWp.addr]
        ldr  w12, [x10, #A64HwWp.ctrl]
        msr  dbgwvr8_el1, x11
        msr  dbgwcr8_el1, x12
        cmp  w13, #9
        b.ls .prog_done
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwWp.addr]
        ldr  w12, [x10, #A64HwWp.ctrl]
        msr  dbgwvr9_el1, x11
        msr  dbgwcr9_el1, x12
        cmp  w13, #10
        b.ls .prog_done
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwWp.addr]
        ldr  w12, [x10, #A64HwWp.ctrl]
        msr  dbgwvr10_el1, x11
        msr  dbgwcr10_el1, x12
        cmp  w13, #11
        b.ls .prog_done
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwWp.addr]
        ldr  w12, [x10, #A64HwWp.ctrl]
        msr  dbgwvr11_el1, x11
        msr  dbgwcr11_el1, x12
        cmp  w13, #12
        b.ls .prog_done
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwWp.addr]
        ldr  w12, [x10, #A64HwWp.ctrl]
        msr  dbgwvr12_el1, x11
        msr  dbgwcr12_el1, x12
        cmp  w13, #13
        b.ls .prog_done
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwWp.addr]
        ldr  w12, [x10, #A64HwWp.ctrl]
        msr  dbgwvr13_el1, x11
        msr  dbgwcr13_el1, x12
        cmp  w13, #14
        b.ls .prog_done
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwWp.addr]
        ldr  w12, [x10, #A64HwWp.ctrl]
        msr  dbgwvr14_el1, x11
        msr  dbgwcr14_el1, x12
        cmp  w13, #15
        b.ls .prog_done
        add  x10, x10, #16
        ldr  x11, [x10, #A64HwWp.addr]
        ldr  w12, [x10, #A64HwWp.ctrl]
        msr  dbgwvr15_el1, x11
        msr  dbgwcr15_el1, x12
    .prog_done:
        isb
        ret

    // ---- Arch Callbacks for kdp_server ----

    // cb_select_core(w0=core_id) -> x0 (0 or -KDP_ERR_BAD_ARGS)
    cb_select_core:
        movz x9, #0x4010, lsl #16
        ldr  w1, [x9, #OFF_ONLINE_CORES]
        cmp  w0, w1
        b.hs .bad
        mov  x0, #0
        ret
    .bad:
        mov  x0, #-proto.KDP_ERR_BAD_ARGS
        ret

    // Helper: _sel_sve_ptr() -> x10 = A64_SVE_BASE + (selected_core << 17)
    _sel_sve_ptr:
        movz x9, #0x4010, lsl #16
        add  x9, x9, #OFF_KDP
        ldr  w10, [x9, #st.KdpStubState.selected_core]
        cmp  w10, #A64_MAX_CORES
        b.lo .ok
        mov  w10, #0
    .ok:
        movz x9, #0x4040, lsl #16
        add  x10, x9, x10, lsl #17
        ret

    // Helper: _resolve_reg_bank(w0=bank) -> x0=ptr (0 on error), w1=total_bytes (or err_code)
    _resolve_reg_bank:
        stp  x29, x30, [sp, #-16]!
        cbz  w0, .b_core
        cmp  w0, #proto.KDP_BANK_FP
        b.eq .b_fp
        cmp  w0, #proto.KDP_BANK_SVE
        b.eq .b_sve
        cmp  w0, #proto.KDP_BANK_SME
        b.eq .b_sme
        cmp  w0, #proto.KDP_BANK_ZA
        b.eq .b_za
        cmp  w0, #proto.KDP_BANK_ZT0
        b.eq .b_zt0
        mov  x0, #0
        mov  w1, #proto.KDP_ERR_BAD_ARGS
        b    .done
    .b_core:
        bl   _sel_core_ptr
        add  x0, x10, #CORE_REGS
        mov  w1, #A64_CORE_BYTES
        b    .done
    .b_fp:
        bl   _sel_core_ptr
        add  x0, x10, #CORE_FPSIMD
        mov  w1, #A64_FP_BYTES
        b    .done
    .b_sve:
        movz x9, #0x4010, lsl #16
        ldr  w4, [x9, #OFF_SVE_OK]
        cbz  w4, .unsup
        bl   _sel_sve_ptr
        ldr  w2, [x10, #0]              // active vl_bytes
        cbnz w2, .sve_sz
        movz x9, #0x4010, lsl #16
        ldr  w2, [x9, #OFF_SVE_VL]
    .sve_sz:
        // total = 8 + 32*vl + 16*(vl/8) + (vl/8) = 8 + (vl<<5) + (vl<<1) + (vl>>3)
        mov  w1, #8
        add  w1, w1, w2, lsl #5
        add  w1, w1, w2, lsl #1
        add  w1, w1, w2, lsr #3
        mov  x0, x10
        b    .done
    .b_sme:
        movz x9, #0x4010, lsl #16
        ldr  w4, [x9, #OFF_SME_OK]
        cbz  w4, .unsup
        bl   _sel_sve_ptr
        add  x0, x10, #SVE_OFF_SME
        mov  w1, #16
        b    .done
    .b_za:
        movz x9, #0x4010, lsl #16
        ldr  w4, [x9, #OFF_SME_OK]
        cbz  w4, .unsup
        bl   _sel_sve_ptr
        ldr  x4, [x10, #SVE_OFF_SME]    // svcr
        tst  x4, #2                     // SVCR.ZA
        b.eq .unsup
        movz x9, #0x4010, lsl #16
        ldr  w2, [x9, #OFF_SME_SVL]
        mul  w1, w2, w2                 // SVL * SVL
        add  x0, x10, #SVE_OFF_ZA
        b    .done
    .b_zt0:
        movz x9, #0x4010, lsl #16
        ldr  w4, [x9, #OFF_SME2_OK]
        cbz  w4, .unsup
        bl   _sel_sve_ptr
        ldr  x4, [x10, #SVE_OFF_SME]    // svcr
        tst  x4, #2                     // SVCR.ZA
        b.eq .unsup
        add  x0, x10, #SVE_OFF_ZT0
        mov  w1, #64
        b    .done
    .unsup:
        mov  x0, #0
        mov  w1, #proto.KDP_ERR_UNSUP_CAP
    .done:
        ldp  x29, x30, [sp], #16
        ret

    // Helper: _sync_z_to_fpsimd(x0=core_sve, x1=core_ctx) — mirror low 128b of Z0..Z31 -> Q0..Q31
    _sync_z_to_fpsimd:
        ldr  w2, [x0, #0]               // vl_bytes
        cbz  w2, .done
        add  x3, x0, #8                 // Z0
        add  x4, x1, #CORE_FPSIMD
        mov  w5, #32
    .lp:
        ldp  x6, x7, [x3]
        stp  x6, x7, [x4], #16
        add  x3, x3, x2
        subs w5, w5, #1
        b.ne .lp
    .done:
        ret

    // cb_read_regs(w0=bank, x1=dst, w2=cap) -> x0 (bytes or -KDP_ERR_*)
    cb_read_regs:
        stp  x29, x30, [sp, #-32]!
        stp  x19, x20, [sp, #16]
        mov  x19, x1                    // dst
        mov  w20, w2                    // cap
        bl   _resolve_reg_bank          // x0=ptr, w1=total_or_err
        cbz  x0, .err
        cmp  w1, w20
        b.hi .too_small
        mov  w3, w1
        mov  x4, x0
        mov  x5, x19
        cbz  w3, .cp_done
    .cp:
        ldrb w6, [x4], #1
        strb w6, [x5], #1
        subs w3, w3, #1
        b.ne .cp
    .cp_done:
        mov  w0, w1
        b    .ret
    .err:
        neg  x0, x1
        b    .ret
    .too_small:
        mov  x0, #-proto.KDP_ERR_BAD_LEN
    .ret:
        ldp  x19, x20, [sp, #16]
        ldp  x29, x30, [sp], #32
        ret

    // cb_bulk_read_regs(w0=bank, w1=offset, x2=dst, w3=cap, x4=out_total) -> x0 (chunk_len or -err)
    cb_bulk_read_regs:
        stp  x29, x30, [sp, #-48]!
        stp  x19, x20, [sp, #16]
        stp  x21, x22, [sp, #32]
        mov  w19, w1                    // offset
        mov  x20, x2                    // dst
        mov  w21, w3                    // cap
        mov  x22, x4                    // out_total
        bl   _resolve_reg_bank          // x0=ptr, w1=total_or_err
        cbz  x0, .err
        str  w1, [x22]                  // *out_total = total
        cmp  w19, w1
        b.hs .eof
        sub  w2, w1, w19                // rem = total - offset
        cmp  w2, w21
        csel w2, w2, w21, ls            // n = min(rem, cap)
        add  x3, x0, x19                // src = ptr + offset
        mov  x4, x20                    // dst
        mov  w5, w2
        cbz  w5, .done_n
    .cp:
        ldrb w6, [x3], #1
        strb w6, [x4], #1
        subs w5, w5, #1
        b.ne .cp
    .done_n:
        mov  w0, w2
        b    .ret
    .eof:
        mov  x0, #0
        b    .ret
    .err:
        neg  x0, x1
    .ret:
        ldp  x21, x22, [sp, #32]
        ldp  x19, x20, [sp, #16]
        ldp  x29, x30, [sp], #48
        ret

    // cb_bulk_write_regs(w0=bank, w1=offset, x2=src, w3=len) -> x0 (written or -err)
    cb_bulk_write_regs:
        stp  x29, x30, [sp, #-48]!
        stp  x19, x20, [sp, #16]
        stp  x21, x22, [sp, #32]
        mov  w19, w0                    // bank
        mov  w20, w1                    // offset
        mov  x21, x2                    // src
        mov  w22, w3                    // len
        bl   _resolve_reg_bank          // x0=ptr, w1=total_or_err
        cbz  x0, .err
        add  w4, w20, w22
        cmp  w4, w1
        b.hi .bad_len
        cmp  w19, #proto.KDP_BANK_SME
        b.eq .wr_sme
        // Copy bytes (for KDP_BANK_SVE, skip read-only header bytes 0..7)
        mov  w5, #0
    .lp:
        cmp  w5, w22
        b.hs .after_cp
        add  w6, w20, w5                // cur_off
        cmp  w19, #proto.KDP_BANK_SVE
        b.ne .do_st
        cmp  w6, #8
        b.lo .skip_b
    .do_st:
        ldrb w7, [x21, x5]
        strb w7, [x0, x6]
    .skip_b:
        add  w5, w5, #1
        b    .lp
    .after_cp:
        cmp  w19, #proto.KDP_BANK_SVE
        b.ne .chk_fp
        // Re-sync low 128b of Z0..Z31 -> CORE_FPSIMD
        mov  x4, x0
        bl   _sel_core_ptr
        mov  x0, x4
        mov  x1, x10
        bl   _sync_z_to_fpsimd
        b    .ok
    .chk_fp:
        cmp  w19, #proto.KDP_BANK_FP
        b.ne .ok
        movz x9, #0x4010, lsl #16
        ldr  w4, [x9, #OFF_SVE_OK]
        cbz  w4, .ok
        bl   _sel_sve_ptr
        ldr  w2, [x10, #0]              // vl
        cbz  w2, .ok
        add  x3, x10, #8                // Z0
        bl   _sel_core_ptr
        add  x4, x10, #CORE_FPSIMD
        mov  w5, #32
    .fp2z:
        ldp  x6, x7, [x4], #16
        stp  x6, x7, [x3]
        add  x3, x3, x2
        subs w5, w5, #1
        b.ne .fp2z
        b    .ok
    .wr_sme:
        // Allow writing svcr (offset 0, len >= 8); mask to bits [1:0] (SM, ZA)
        cbnz w20, .ok
        cmp  w22, #8
        b.lo .bad_len
        ldr  x4, [x21]
        and  x4, x4, #3
        str  x4, [x0, #0]
        // Update sme_flags bits 3 (ZA active) and 4 (ZT0 active)
        ldr  w5, [x0, #12]
        bic  w5, w5, #0x18
        tst  x4, #2
        b.eq .sme_fl_st
        orr  w5, w5, #8
        tst  w5, #2                     // SME2 present?
        b.eq .sme_fl_st
        orr  w5, w5, #16
    .sme_fl_st:
        str  w5, [x0, #12]
    .ok:
        mov  w0, w22
        b    .ret
    .bad_len:
        mov  x0, #-proto.KDP_ERR_BAD_LEN
        b    .ret
    .err:
        neg  x0, x1
    .ret:
        ldp  x21, x22, [sp, #32]
        ldp  x19, x20, [sp, #16]
        ldp  x29, x30, [sp], #48
        ret

    // cb_write_regs(w0=bank, x1=pairs, w2=count) -> x0 (written or -KDP_ERR_*)
    cb_write_regs:
        stp  x29, x30, [sp, #-16]!
        cmp  w0, #proto.KDP_BANK_CORE
        b.eq .core
        cmp  w0, #proto.KDP_BANK_FP
        b.eq .fp
        mov  x0, #-proto.KDP_ERR_BAD_ARGS
        b    .ret
    .core:
        bl   _sel_core_ptr
        add  x9, x10, #CORE_REGS
        mov  w3, #0
    .lp_c:
        cmp  w3, w2
        b.hs .done
        ldr  w4, [x1, #0]
        cmp  w4, #A64_CORE_REGS
        b.hs .bad
        ldr  x5, [x1, #8]
        str  x5, [x9, x4, lsl #3]
        add  x1, x1, #16
        add  w3, w3, #1
        b    .lp_c
    .fp:
        bl   _sel_core_ptr
        add  x9, x10, #CORE_FPSIMD
        mov  w3, #0
    .lp_f:
        cmp  w3, w2
        b.hs .fp_sync
        ldr  w4, [x1, #0]               // byte offset (8-byte aligned)
        tst  w4, #7
        b.ne .bad
        add  w6, w4, #8
        cmp  w6, #A64_FP_BYTES
        b.hi .bad
        ldr  x5, [x1, #8]
        str  x5, [x9, x4]
        add  x1, x1, #16
        add  w3, w3, #1
        b    .lp_f
    .fp_sync:
        // Mirror Q0..Q31 into low 128b of Z0..Z31 when SVE is active
        mov  x12, x9                    // preserve CORE_FPSIMD across _sel_sve_ptr
        movz x11, #0x4010, lsl #16
        ldr  w4, [x11, #OFF_SVE_OK]
        cbz  w4, .done
        bl   _sel_sve_ptr
        ldr  w4, [x10, #0]              // vl_bytes
        cbz  w4, .done
        add  x11, x10, #8               // Z0
        mov  w5, #32
    .lp_fs:
        ldp  x6, x7, [x12], #16
        stp  x6, x7, [x11]
        add  x11, x11, x4
        subs w5, w5, #1
        b.ne .lp_fs
    .done:
        mov  x0, x3
        b    .ret
    .bad:
        mov  x0, #-proto.KDP_ERR_BAD_ARGS
    .ret:
        ldp  x29, x30, [sp], #16
        ret

    // cb_read_mem(x0=addr, x1=dst, w2=len, x3=out_fault) -> w0 (bytes read)
    cb_read_mem:
        movz x9, #0x4010, lsl #16
        adr  x4, .fault_fixup
        str  x4, [x9, #OFF_FAULT_FIXUP_ELR]
        str  wzr, [x9, #OFF_FAULT_OCCURRED]
        mov  w4, #1
        str  w4, [x9, #OFF_FAULT_ACTIVE]
        dsb  sy
        mov  w5, #0
        cbz  w2, .done
    .lp:
        ldrb w6, [x0], #1
        strb w6, [x1], #1
        add  w5, w5, #1
        subs w2, w2, #1
        b.ne .lp
    .fault_fixup:
    .done:
        str  wzr, [x9, #OFF_FAULT_ACTIVE]
        dsb  sy
        ldr  w4, [x9, #OFF_FAULT_OCCURRED]
        cbz  w4, .no_fault
        mov  w4, #proto.KDP_ERR_FAULT
        str  w4, [x3]
    .no_fault:
        mov  w0, w5
        ret

    // cb_write_mem(x0=addr, x1=src, w2=len, x3=out_fault) -> w0 (bytes written)
    cb_write_mem:
        movz x9, #0x4010, lsl #16
        adr  x4, .fault_fixup
        str  x4, [x9, #OFF_FAULT_FIXUP_ELR]
        str  wzr, [x9, #OFF_FAULT_OCCURRED]
        mov  w4, #1
        str  w4, [x9, #OFF_FAULT_ACTIVE]
        dsb  sy
        mov  w5, #0
        cbz  w2, .done
    .lp:
        ldrb w6, [x1], #1
        strb w6, [x0], #1
        add  w5, w5, #1
        subs w2, w2, #1
        b.ne .lp
    .fault_fixup:
    .done:
        str  wzr, [x9, #OFF_FAULT_ACTIVE]
        dsb  sy
        ldr  w4, [x9, #OFF_FAULT_OCCURRED]
        cbz  w4, .no_fault
        mov  w4, #proto.KDP_ERR_FAULT
        str  w4, [x3]
    .no_fault:
        mov  w0, w5
        ret

    _alloc_id:
        movz x9, #0x4010, lsl #16
        ldr  w0, [x9, #OFF_NEXT_ID]
        add  w0, w0, #1
        str  w0, [x9, #OFF_NEXT_ID]
        ret

    _clear_cond_for_bp:
        movz x9, #0x4010, lsl #16
        add  x10, x9, #OFF_COND_BPS
        mov  w3, #0
    .lp:
        ldr  w4, [x10, #A64BpCond.bp_id]
        cmp  w4, w0
        b.ne .nx
        str  wzr, [x10, #A64BpCond.bp_id]
        str  wzr, [x10, #A64BpCond.len]
    .nx:
        add  x10, x10, #A64BpCond.SIZE
        add  w3, w3, #1
        cmp  w3, #A64_MAX_COND_BPS
        b.lo .lp
        ret

    // cb_bp_set(w0=kind, w1=size, x2=addr) -> x0 (bp_id or -KDP_ERR_*)
    cb_bp_set:
        stp  x29, x30, [sp, #-32]!
        stp  x19, x20, [sp, #16]
        tst  x2, #3
        b.ne .bad_args
        mov  x19, x2
        cmp  w0, #proto.KDP_BP_SW
        b.eq .sw
        cmp  w0, #proto.KDP_BP_HW_EXEC
        b.eq .hw
    .bad_args:
        mov  x0, #-proto.KDP_ERR_BAD_ARGS
        b    .ret
    .sw:
        movz x9, #0x4010, lsl #16
        add  x20, x9, #OFF_SW_BPS
        mov  w3, #0
    .sw_find:
        ldr  w4, [x20, #A64SwBp.id]
        cbz  w4, .sw_found
        add  x20, x20, #A64SwBp.SIZE
        add  w3, w3, #1
        cmp  w3, #A64_MAX_SW_BP
        b.lo .sw_find
        mov  x0, #-proto.KDP_ERR_NO_SLOTS
        b    .ret
    .sw_found:
        adr  x4, .sw_fault
        str  x4, [x9, #OFF_FAULT_FIXUP_ELR]
        str  wzr, [x9, #OFF_FAULT_OCCURRED]
        mov  w4, #1
        str  w4, [x9, #OFF_FAULT_ACTIVE]
        dsb  sy
        ldr  w5, [x19]
        str  w5, [x20, #A64SwBp.orig_insn]
        mov  x0, x19
        movz w1, #0xD420, lsl #16
        bl   _patch_insn
    .sw_fault:
        movz x9, #0x4010, lsl #16
        str  wzr, [x9, #OFF_FAULT_ACTIVE]
        dsb  sy
        ldr  w4, [x9, #OFF_FAULT_OCCURRED]
        cbnz w4, .err_fault
        str  x19, [x20, #A64SwBp.addr]
        bl   _alloc_id
        str  w0, [x20, #A64SwBp.id]
        b    .ret
    .err_fault:
        mov  x0, #-proto.KDP_ERR_FAULT
        b    .ret
    .hw:
        movz x9, #0x4010, lsl #16
        ldr  w5, [x9, #OFF_NUM_BRPS]
        add  x20, x9, #OFF_HW_BPS
        mov  w3, #0
    .hw_find:
        cmp  w3, w5
        b.hs .no_slots
        ldr  w4, [x20, #A64HwBp.id]
        cbz  w4, .hw_found
        add  x20, x20, #A64HwBp.SIZE
        add  w3, w3, #1
        b    .hw_find
    .no_slots:
        mov  x0, #-proto.KDP_ERR_NO_SLOTS
        b    .ret
    .hw_found:
        mov  w4, #0x1E7
        str  w4, [x20, #A64HwBp.ctrl]
        str  x19, [x20, #A64HwBp.addr]
        bl   _alloc_id
        str  w0, [x20, #A64HwBp.id]
    .ret:
        ldp  x19, x20, [sp, #16]
        ldp  x29, x30, [sp], #32
        ret

    // cb_bp_clear(w0=bp_id) -> x0 (0 or -KDP_ERR_NOT_FOUND)
    cb_bp_clear:
        stp  x29, x30, [sp, #-32]!
        stp  x19, x20, [sp, #16]
        mov  w19, w0
        bl   _clear_cond_for_bp
        movz x9, #0x4010, lsl #16
        add  x20, x9, #OFF_SW_BPS
        mov  w3, #0
    .sw_lp:
        ldr  w4, [x20, #A64SwBp.id]
        cmp  w4, w19
        b.eq .sw_rm
        add  x20, x20, #A64SwBp.SIZE
        add  w3, w3, #1
        cmp  w3, #A64_MAX_SW_BP
        b.lo .sw_lp
        add  x20, x9, #OFF_HW_BPS
        mov  w3, #0
    .hw_lp:
        ldr  w4, [x20, #A64HwBp.id]
        cmp  w4, w19
        b.eq .hw_rm
        add  x20, x20, #A64HwBp.SIZE
        add  w3, w3, #1
        cmp  w3, #A64_MAX_HW_SLOTS
        b.lo .hw_lp
        mov  x0, #-proto.KDP_ERR_NOT_FOUND
        b    .ret
    .sw_rm:
        ldr  x0, [x20, #A64SwBp.addr]
        ldr  w1, [x20, #A64SwBp.orig_insn]
        bl   _patch_insn
        str  wzr, [x20, #A64SwBp.id]
        mov  x0, #0
        b    .ret
    .hw_rm:
        str  wzr, [x20, #A64HwBp.id]
        str  wzr, [x20, #A64HwBp.ctrl]
        str  xzr, [x20, #A64HwBp.addr]
        mov  x0, #0
    .ret:
        ldp  x19, x20, [sp, #16]
        ldp  x29, x30, [sp], #32
        ret

    // cb_bp_set_cond(w0=bp_id, x1=ksp_ptr, w2=ksp_len) -> x0 (0 or -KDP_ERR_*)
    cb_bp_set_cond:
        stp  x29, x30, [sp, #-48]!
        stp  x19, x20, [sp, #16]
        str  x21, [sp, #32]
        mov  w19, w0
        mov  x20, x1
        mov  w21, w2
        cbnz w21, .attach
        bl   _clear_cond_for_bp
        mov  x0, #0
        b    .out
    .attach:
        cmp  w21, #ksp1.KSP_MAX_BYTES
        b.hi .bad
        mov  x0, x20
        mov  x1, x21
        bl   ksp1.ksp_verify
        tbnz x0, #63, .bad
        movz x9, #0x4010, lsl #16
        add  x10, x9, #OFF_COND_BPS
        mov  x11, #0
        mov  w3, #0
    .find:
        ldr  w4, [x10, #A64BpCond.bp_id]
        cmp  w4, w19
        b.eq .use_slot
        cbnz w4, .nx
        cbnz x11, .nx
        mov  x11, x10
    .nx:
        add  x10, x10, #A64BpCond.SIZE
        add  w3, w3, #1
        cmp  w3, #A64_MAX_COND_BPS
        b.lo .find
        cbz  x11, .no_slots
        mov  x10, x11
    .use_slot:
        str  w19, [x10, #A64BpCond.bp_id]
        str  w21, [x10, #A64BpCond.len]
        add  x12, x10, #A64BpCond.code
        mov  w3, w21
    .cp:
        ldrb w4, [x20], #1
        strb w4, [x12], #1
        subs w3, w3, #1
        b.ne .cp
        mov  x0, #0
        b    .out
    .bad:
        mov  x0, #-proto.KDP_ERR_BAD_ARGS
        b    .out
    .no_slots:
        mov  x0, #-proto.KDP_ERR_NO_SLOTS
    .out:
        ldr  x21, [sp, #32]
        ldp  x19, x20, [sp, #16]
        ldp  x29, x30, [sp], #48
        ret

    // cb_wp_set(w0=access, w1=size, x2=addr) -> x0 (wp_id or -KDP_ERR_*)
    cb_wp_set:
        stp  x29, x30, [sp, #-32]!
        stp  x19, x20, [sp, #16]
        cmp  w0, #proto.KDP_WP_WRITE
        b.eq .acc_w
        cmp  w0, #proto.KDP_WP_READ
        b.eq .acc_r
        cmp  w0, #proto.KDP_WP_RW
        b.eq .acc_rw
        mov  x0, #-proto.KDP_ERR_BAD_ARGS
        b    .ret
    .acc_w:
        mov  w6, #0x10
        b    .acc_ok
    .acc_r:
        mov  w6, #0x08
        b    .acc_ok
    .acc_rw:
        mov  w6, #0x18
    .acc_ok:
        cmp  w1, #1
        b.lo .bad_sz
        cmp  w1, #8
        b.hi .bad_sz
        and  x7, x2, #7
        add  x8, x7, x1
        cmp  x8, #8
        b.hi .bad_sz
        mov  w8, #1
        lsl  w8, w8, w1
        sub  w8, w8, #1
        lsl  w8, w8, w7
        lsl  w8, w8, #5
        orr  w19, w6, #7
        orr  w19, w19, w8
        bic  x2, x2, #7

        movz x9, #0x4010, lsl #16
        ldr  w5, [x9, #OFF_NUM_WRPS]
        add  x20, x9, #OFF_HW_WPS
        mov  w3, #0
    .find:
        cmp  w3, w5
        b.hs .no_slots
        ldr  w4, [x20, #A64HwWp.id]
        cbz  w4, .found
        add  x20, x20, #A64HwWp.SIZE
        add  w3, w3, #1
        b    .find
    .bad_sz:
        mov  x0, #-proto.KDP_ERR_BAD_ARGS
        b    .ret
    .no_slots:
        mov  x0, #-proto.KDP_ERR_NO_SLOTS
        b    .ret
    .found:
        str  w19, [x20, #A64HwWp.ctrl]
        str  x2, [x20, #A64HwWp.addr]
        bl   _alloc_id
        str  w0, [x20, #A64HwWp.id]
    .ret:
        ldp  x19, x20, [sp, #16]
        ldp  x29, x30, [sp], #32
        ret

    cb_wp_clear:
        movz x9, #0x4010, lsl #16
        add  x10, x9, #OFF_HW_WPS
        mov  w3, #0
    .lp:
        ldr  w4, [x10, #A64HwWp.id]
        cmp  w4, w0
        b.eq .rm
        add  x10, x10, #A64HwWp.SIZE
        add  w3, w3, #1
        cmp  w3, #A64_MAX_HW_SLOTS
        b.lo .lp
        mov  x0, #-proto.KDP_ERR_NOT_FOUND
        ret
    .rm:
        str  wzr, [x10, #A64HwWp.id]
        str  wzr, [x10, #A64HwWp.ctrl]
        str  xzr, [x10, #A64HwWp.addr]
        mov  x0, #0
        ret

    cb_detach:
        stp  x29, x30, [sp, #-32]!
        stp  x19, x20, [sp, #16]
        movz x9, #0x4010, lsl #16
        add  x19, x9, #OFF_SW_BPS
        mov  w20, #0
    .sw_lp:
        ldr  w4, [x19, #A64SwBp.id]
        cbz  w4, .sw_nx
        ldr  x0, [x19, #A64SwBp.addr]
        ldr  w1, [x19, #A64SwBp.orig_insn]
        bl   _patch_insn
        str  wzr, [x19, #A64SwBp.id]
    .sw_nx:
        add  x19, x19, #A64SwBp.SIZE
        add  w20, w20, #1
        cmp  w20, #A64_MAX_SW_BP
        b.lo .sw_lp
        movz x9, #0x4010, lsl #16
        add  x19, x9, #OFF_HW_BPS
        mov  w20, #32                   // 16 HW BPs + 16 HW WPs contiguous
    .hw_lp:
        str  wzr, [x19, #0]
        str  wzr, [x19, #4]
        str  xzr, [x19, #8]
        add  x19, x19, #16
        subs w20, w20, #1
        b.ne .hw_lp
        add  x19, x9, #OFF_COND_BPS
        mov  w20, #A64_MAX_COND_BPS
    .cn_lp:
        str  wzr, [x19, #A64BpCond.bp_id]
        add  x19, x19, #A64BpCond.SIZE
        subs w20, w20, #1
        b.ne .cn_lp
        bl   _hw_disable_all
        ldp  x19, x20, [sp, #16]
        ldp  x29, x30, [sp], #32
        ret

    _find_sw_bp:
        movz x9, #0x4010, lsl #16
        add  x10, x9, #OFF_SW_BPS
        mov  w1, #0
    .lp:
        ldr  w2, [x10, #A64SwBp.id]
        cbz  w2, .nx
        ldr  x3, [x10, #A64SwBp.addr]
        cmp  x3, x0
        b.eq .hit
    .nx:
        add  x10, x10, #A64SwBp.SIZE
        add  w1, w1, #1
        cmp  w1, #A64_MAX_SW_BP
        b.lo .lp
        mov  w0, #-1
        ret
    .hit:
        mov  w0, w1
        ret

    _find_hw_bp:
        movz x9, #0x4010, lsl #16
        add  x10, x9, #OFF_HW_BPS
        mov  w1, #0
    .lp:
        ldr  w2, [x10, #A64HwBp.id]
        cbz  w2, .nx
        ldr  x3, [x10, #A64HwBp.addr]
        cmp  x3, x0
        b.eq .hit
    .nx:
        add  x10, x10, #A64HwBp.SIZE
        add  w1, w1, #1
        cmp  w1, #A64_MAX_HW_SLOTS
        b.lo .lp
        mov  w0, #-1
        ret
    .hit:
        mov  w0, w1
        ret

    // _eval_bp_cond(w0=bp_id, x2=regs_ptr) -> w0 (1=stop, 0=false/skip)
    _eval_bp_cond:
        stp  x29, x30, [sp, #-16]!
        movz x9, #0x4010, lsl #16
        add  x10, x9, #OFF_COND_BPS
        mov  w3, #0
    .find:
        ldr  w4, [x10, #A64BpCond.bp_id]
        cmp  w4, w0
        b.eq .found
        add  x10, x10, #A64BpCond.SIZE
        add  w3, w3, #1
        cmp  w3, #A64_MAX_COND_BPS
        b.lo .find
        mov  w0, #1
        ldp  x29, x30, [sp], #16
        ret
    .found:
        add  x0, x10, #A64BpCond.code
        ldr  w1, [x10, #A64BpCond.len]
        mov  w3, #A64_CORE_REGS
        adr  x4, cb_read_mem
        bl   ksp1.ksp_eval
        cmp  w0, #ksp1.KSP_RES_FALSE
        b.eq .is_false
        mov  w0, #1
        ldp  x29, x30, [sp], #16
        ret
    .is_false:
        // Increment cond_saved_rt atomically
        movz x9, #0x4010, lsl #16
        add  x9, x9, #OFF_KDP
        add  x9, x9, #st.KdpStubState.cond_saved_rt
    .inc_lp:
        ldaxr x1, [x9]
        add   x1, x1, #1
        stlxr w2, x1, [x9]
        cbnz  w2, .inc_lp
        mov  w0, #0
        ldp  x29, x30, [sp], #16
        ret

    // ---- Shared Full Context Save into per-core A64CoreCtx ----
    // Entry: [sp+0]=orig x0, [sp+8]=orig x1, [sp+16]=orig x2, [sp+24]=is_irq(0/1)
    // Leaves: x19=A64_RAM_BASE, x23=A64CoreCtx*, w24=core_id, w25=is_irq
    vec_el1t_sync:
        stp  x0, x1, [sp, #-32]!
        str  x2, [sp, #16]
        str  xzr, [sp, #24]
        b    vec_common_save

    vec_el1t_irq:
        stp  x0, x1, [sp, #-32]!
        str  x2, [sp, #16]
        mov  x0, #1
        str  x0, [sp, #24]

    vec_common_save:
        mrs  x0, mpidr_el1
        and  x0, x0, #0xFF
        cmp  x0, #A64_MAX_CORES
        b.lo .cid_ok
        mov  x0, #0
    .cid_ok:
        movz x1, #0x4011, lsl #16
        add  x1, x1, x0, lsl #12        // x1 = A64CoreCtx*

        // Save X3..X30
        str  x3, [x1, #24]
        stp  x4,  x5,  [x1, #32]
        stp  x6,  x7,  [x1, #48]
        stp  x8,  x9,  [x1, #64]
        stp  x10, x11, [x1, #80]
        stp  x12, x13, [x1, #96]
        stp  x14, x15, [x1, #112]
        stp  x16, x17, [x1, #128]
        stp  x18, x19, [x1, #144]
        stp  x20, x21, [x1, #160]
        stp  x22, x23, [x1, #176]
        stp  x24, x25, [x1, #192]
        stp  x26, x27, [x1, #208]
        stp  x28, x29, [x1, #224]
        str  x30, [x1, #240]

        mov  w24, w0                    // core_id
        mov  x23, x1                    // A64CoreCtx*
        ldp  x2, x3, [sp, #0]           // orig x0, x1
        stp  x2, x3, [x23, #0]
        ldr  x2, [sp, #16]              // orig x2
        str  x2, [x23, #16]
        ldr  x25, [sp, #24]             // is_irq
        add  sp, sp, #32

        // Save SP_EL0, ELR_EL1, SPSR_EL1, ESR_EL1, FAR_EL1
        mrs  x2, sp_el0
        str  x2, [x23, #REG_SP]
        mrs  x2, elr_el1
        str  x2, [x23, #REG_PC]
        mrs  x2, spsr_el1
        str  x2, [x23, #REG_PSTATE]
        mrs  x2, esr_el1
        str  x2, [x23, #CORE_LAST_ESR]
        mrs  x2, far_el1
        str  x2, [x23, #CORE_LAST_FAR]

        // Save FULL FP/SIMD + SVE/SME/ZA/ZT0 state for this core
        mov  w0, w24
        mov  x1, x23
        bl   _save_sve_sme

        movz x19, #0x4010, lsl #16

        // Disable MDSCR_EL1.SS and HW comparators while in monitor
        mrs  x2, mdscr_el1
        bic  x2, x2, #1
        msr  mdscr_el1, x2
        bl   _hw_disable_all

        // Clear SPSR.SS (bit 21) in saved PSTATE
        ldr  x2, [x23, #CORE_REGS + REG_PSTATE]
        bic  x2, x2, #0x00200000
        str  x2, [x23, #CORE_REGS + REG_PSTATE]

        // Handle IRQ path (GICv3 IAR1 -> PL011 SPI 33 or Stop SGI 0)
        cbz  x25, .sync_path
        mrs  x20, S3_0_C12_C12_0        // ICC_IAR1_EL1
        and  w20, w20, #0xFFFFFF
        cmp  w20, #1020
        b.hs _do_eret_regs              // spurious
        cmp  w20, #A64_IRQ_PL011_SPI
        b.eq .irq_pl011
        cmp  w20, #A64_IRQ_SGI_STOP
        b.eq .irq_sgi_stop
        // Other IRQ: EOI and return
        msr  S3_0_C12_C12_1, x20        // ICC_EOIR1_EL1
        isb
        b    restore_core_and_eret

    .irq_pl011:
        bl   pl011.irq_disable
        msr  S3_0_C12_C12_1, x20        // ICC_EOIR1_EL1
        isb
        mov  w1, #proto.KDP_STOP_HALT
        mov  x3, #0
        b    acquire_and_enter

    .irq_sgi_stop:
        msr  S3_0_C12_C12_1, x20        // ICC_EOIR1_EL1
        isb
        b    park_this_core

    .sync_path:
        // Check if we just completed a step-over (SW BP, HW BP, or WP)
        ldr  w20, [x23, #CORE_STEP_OVER_KIND]
        cbz  w20, .classify
        cmp  w20, #1
        b.ne .so_clear
        ldr  w21, [x23, #CORE_STEP_OVER_IDX]
        add  x22, x19, #OFF_SW_BPS
        add  x22, x22, x21, lsl #4
        ldr  w4, [x22, #A64SwBp.id]
        cbz  w4, .so_clear
        ldr  x0, [x22, #A64SwBp.addr]
        movz w1, #0xD420, lsl #16
        bl   _patch_insn
    .so_clear:
        str  wzr, [x23, #CORE_STEP_OVER_KIND]
        ldr  w4, [x23, #CORE_CONT_AFTER_STEP]
        cbz  w4, .so_report_step
        str  wzr, [x23, #CORE_CONT_AFTER_STEP]
        b    restore_core_and_eret
    .so_report_step:
        ldr  w4, [x19, #OFF_MON_OWNER]
        cmp  w4, w24
        b.eq .so_is_owner
        ldr  w4, [x19, #OFF_MON_LOCK]
        cbnz w4, park_this_core
    .so_is_owner:
        mov  w1, #proto.KDP_STOP_STEP
        mov  x3, #0
        b    acquire_and_enter

    .classify:
        str  wzr, [x23, #CORE_AT_WP_HIT]
        str  wzr, [x23, #CORE_AT_HWBP_HIT]
        ldr  x2, [x23, #CORE_LAST_ESR]
        lsr  x3, x2, #26
        and  w3, w3, #0x3F

        cmp  w3, #0x3C                  // BRK
        b.eq .is_brk
        cmp  w3, #0x31                  // HW BP (same EL)
        b.eq .is_hwbp
        cmp  w3, #0x35                  // Watchpoint (same EL)
        b.eq .is_wp
        cmp  w3, #0x33                  // Software Step (same EL)
        b.eq .is_step
        mov  w1, #proto.KDP_STOP_FAULT
        mov  x3, x2
        b    acquire_and_enter

    .is_brk:
        ldr  x0, [x23, #CORE_REGS + REG_PC]
        bl   _find_sw_bp
        tbnz w0, #31, .app_brk
        mov  w21, w0                    // sw_bp idx
        add  x10, x19, #OFF_SW_BPS
        add  x10, x10, x21, lsl #4
        ldr  w22, [x10, #A64SwBp.id]
        mov  w0, w22
        add  x2, x23, #CORE_REGS
        bl   _eval_bp_cond
        cbnz w0, .sw_bp_stop
        // KSP1 condition FALSE -> step over SW BP & resume without host round-trip!
        str  w21, [x23, #CORE_STEP_OVER_IDX]
        mov  w4, #1
        str  w4, [x23, #CORE_STEP_OVER_KIND]
        str  w4, [x23, #CORE_CONT_AFTER_STEP]
        add  x10, x19, #OFF_SW_BPS
        add  x10, x10, x21, lsl #4
        ldr  x0, [x10, #A64SwBp.addr]
        ldr  w1, [x10, #A64SwBp.orig_insn]
        bl   _patch_insn
        b    arm_ss_no_hw
    .sw_bp_stop:
        mov  w1, #proto.KDP_STOP_SW_BP
        mov  x3, x22
        b    acquire_and_enter
    .app_brk:
        mov  w1, #proto.KDP_STOP_APP_TRAP
        ldr  x3, [x23, #CORE_REGS + REG_PC]
        b    acquire_and_enter

    .is_hwbp:
        ldr  x0, [x23, #CORE_REGS + REG_PC]
        bl   _find_hw_bp
        tbnz w0, #31, .hwbp_stop_raw
        add  x10, x19, #OFF_HW_BPS
        add  x10, x10, x0, lsl #4
        ldr  w22, [x10, #A64HwBp.id]
        mov  w0, w22
        add  x2, x23, #CORE_REGS
        bl   _eval_bp_cond
        cbnz w0, .hwbp_stop_id
        // KSP1 condition FALSE -> step 1 insn with HW disabled & resume!
        mov  w4, #2
        str  w4, [x23, #CORE_STEP_OVER_KIND]
        mov  w4, #1
        str  w4, [x23, #CORE_CONT_AFTER_STEP]
        b    arm_ss_no_hw
    .hwbp_stop_id:
        mov  w4, #1
        str  w4, [x23, #CORE_AT_HWBP_HIT]
        mov  w1, #proto.KDP_STOP_HW_BP
        mov  x3, x22
        b    acquire_and_enter
    .hwbp_stop_raw:
        mov  w4, #1
        str  w4, [x23, #CORE_AT_HWBP_HIT]
        mov  w1, #proto.KDP_STOP_HW_BP
        ldr  x3, [x23, #CORE_REGS + REG_PC]
        b    acquire_and_enter

    .is_wp:
        mov  w4, #1
        str  w4, [x23, #CORE_AT_WP_HIT]
        mov  w1, #proto.KDP_STOP_WATCHPOINT
        ldr  x3, [x23, #CORE_LAST_FAR]
        b    acquire_and_enter

    .is_step:
        ldr  w4, [x19, #OFF_MON_OWNER]
        cmp  w4, w24
        b.eq .step_owner
        ldr  w4, [x19, #OFF_MON_LOCK]
        cbnz w4, park_this_core
    .step_owner:
        mov  w1, #proto.KDP_STOP_STEP
        mov  x3, #0

    // ---- Acquire Monitor Lock & SMP Stop-All Rendezvous ----
    acquire_and_enter:
        mov  w20, w1                    // reason
        mov  x21, x3                    // detail

        // Check if owner returning from step-one
        ldr  w4, [x19, #OFF_STEP_ONE_OWNER]
        cbz  w4, .try_lock
        ldr  w4, [x19, #OFF_MON_OWNER]
        cmp  w4, w24
        b.ne .try_lock
        str  wzr, [x19, #OFF_STEP_ONE_OWNER]
        mov  w4, #1
        str  w4, [x23, #CORE_STOPPED]
        b    .enter_mon_loop

    .try_lock:
        add  x5, x19, #OFF_MON_LOCK
    .lock_lp:
        ldaxr w6, [x5]
        cbnz  w6, park_this_core        // another core already owns monitor!
        mov   w6, #1
        stlxr w7, w6, [x5]
        cbnz  w7, .lock_lp

        str  w24, [x19, #OFF_MON_OWNER]
        mov  w4, #1
        str  w4, [x23, #CORE_STOPPED]
        dsb  sy

        bl   pl011.irq_disable
        bl   _smp_stop_others

    .enter_mon_loop:
        add  x8, x19, #OFF_KDP
        str  w24, [x8, #st.KdpStubState.last_stop_core]
        str  w24, [x8, #st.KdpStubState.selected_core]

        mov  x0, x8
        mov  w1, w20
        ldr  x2, [x23, #CORE_REGS + REG_PC]
        mov  x3, x21
        mov  w4, #1
        bl   srv.enter_stop

    owner_handle_resume:
        movz x19, #0x4010, lsl #16
        mov  w20, w0                    // action
        cmp  w20, #st.KDP_ACT_STEP
        b.ne .release_all

        ldr  w4, [x19, #OFF_ONLINE_CORES]
        cmp  w4, #1
        b.ls .release_all
        add  x8, x19, #OFF_KDP
        ldr  w4, [x8, #st.KdpStubState.step_flags]
        tst  w4, #proto.KDP_STEP_FLAG_ONE_CORE
        b.eq .release_all

        ldr  w21, [x8, #st.KdpStubState.selected_core]
        cmp  w21, w24
        b.eq .step_one_self

        // Step parked secondary core w21
        movz x22, #0x4011, lsl #16
        add  x22, x22, x21, lsl #12
        mov  w4, #st.KDP_ACT_STEP
        str  w4, [x22, #CORE_RESUME_CMD]
        dsb  sy
        sev
        mov  w5, #A64_RENDEZVOUS_TIMEOUT & 0xFFFF
        movk w5, #A64_RENDEZVOUS_TIMEOUT >> 16, lsl #16
    .w_ap_go:
        ldr  w4, [x22, #CORE_STOPPED]
        cbz  w4, .w_ap_back
        subs w5, w5, #1
        b.ne .w_ap_go
    .w_ap_back:
        mov  w5, #A64_RENDEZVOUS_TIMEOUT & 0xFFFF
        movk w5, #A64_RENDEZVOUS_TIMEOUT >> 16, lsl #16
    .w_ap_done:
        ldr  w4, [x22, #CORE_STOPPED]
        cbnz w4, .ap_stepped
        subs w5, w5, #1
        b.ne .w_ap_done
    .ap_stepped:
        add  x8, x19, #OFF_KDP
        str  w21, [x8, #st.KdpStubState.last_stop_core]
        mov  x0, x8
        mov  w1, #proto.KDP_STOP_STEP
        ldr  x2, [x22, #CORE_REGS + REG_PC]
        mov  x3, #0
        mov  w4, #1
        bl   srv.enter_stop
        b    owner_handle_resume

    .step_one_self:
        mov  w4, #1
        str  w4, [x19, #OFF_STEP_ONE_OWNER]
        str  wzr, [x23, #CORE_STOPPED]
        mov  w0, #st.KDP_ACT_STEP
        b    prepare_resume_core

    .release_all:
        mov  w0, w20
        bl   _smp_release_others
        str  wzr, [x23, #CORE_STOPPED]
        mov  w4, #-1
        str  w4, [x19, #OFF_MON_OWNER]
        dsb  sy
        str  wzr, [x19, #OFF_MON_LOCK]
        dsb  sy
        mov  w0, w20
        b    prepare_resume_core

    // ---- Parked secondary core wait loop ----
    park_this_core:
        mov  w4, #1
        str  w4, [x23, #CORE_STOPPED]
        dsb  sy
    .park_spin:
        ldr  w0, [x23, #CORE_RESUME_CMD]
        cbnz w0, .park_wake
        wfe
        b    .park_spin
    .park_wake:
        str  wzr, [x23, #CORE_RESUME_CMD]
        str  wzr, [x23, #CORE_STOPPED]
        dsb  sy
        b    prepare_resume_core

    // ---- SMP Rendezvous Helpers ----
    _smp_stop_others:
        ldr  w1, [x19, #OFF_ONLINE_CORES]
        mov  w2, #1
        lsl  w2, w2, w1
        sub  w2, w2, #1                 // online_mask
        cmp  w1, #1
        b.ls .single
        // Broadcast GICv3 SGI 0 to all other PEs (IRM = bit 40, INTID = 0)
        movz x3, #0x0100, lsl #32
        msr  S3_0_C12_C11_5, x3         // ICC_SGI1R_EL1
        isb

        mov  w5, #A64_RENDEZVOUS_TIMEOUT & 0xFFFF
        movk w5, #A64_RENDEZVOUS_TIMEOUT >> 16, lsl #16
    .wait_lp:
        mov  w3, #0                     // ack_mask
        mov  w4, #0                     // core idx
        movz x6, #0x4011, lsl #16
    .chk_lp:
        add  x7, x6, x4, lsl #12
        ldr  w8, [x7, #CORE_STOPPED]
        cbz  w8, .chk_nx
        mov  w9, #1
        lsl  w9, w9, w4
        orr  w3, w3, w9
    .chk_nx:
        add  w4, w4, #1
        cmp  w4, w1
        b.lo .chk_lp
        cmp  w3, w2
        b.eq .all_acked
        subs w5, w5, #1
        b.ne .wait_lp
    .all_acked:
        add  x8, x19, #OFF_KDP
        str  w3, [x8, #st.KdpStubState.ack_mask]
        eor  w4, w2, w3
        str  w4, [x8, #st.KdpStubState.timeout_mask]
        cmp  w4, #0
        cset w4, ne
        str  w4, [x8, #st.KdpStubState.non_atomic]
        ret
    .single:
        add  x8, x19, #OFF_KDP
        mov  w3, #1
        str  w3, [x8, #st.KdpStubState.ack_mask]
        str  wzr, [x8, #st.KdpStubState.timeout_mask]
        str  wzr, [x8, #st.KdpStubState.non_atomic]
        ret

    _smp_release_others:
        ldr  w1, [x19, #OFF_ONLINE_CORES]
        cmp  w1, #1
        b.ls .done
        mov  w2, w0
        cmp  w2, #st.KDP_ACT_DETACH
        b.eq .cmd_ok
        mov  w2, #st.KDP_ACT_CONTINUE
    .cmd_ok:
        mov  w4, #0
        movz x6, #0x4011, lsl #16
    .rel_lp:
        cmp  w4, w24
        b.eq .rel_nx
        add  x7, x6, x4, lsl #12
        ldr  w8, [x7, #CORE_STOPPED]
        cbz  w8, .rel_nx
        str  w2, [x7, #CORE_RESUME_CMD]
    .rel_nx:
        add  w4, w4, #1
        cmp  w4, w1
        b.lo .rel_lp
        dsb  sy
        sev
        mov  w5, #A64_RENDEZVOUS_TIMEOUT & 0xFFFF
        movk w5, #A64_RENDEZVOUS_TIMEOUT >> 16, lsl #16
    .w_lp:
        mov  w4, #0
        mov  w3, #0
    .w_chk:
        cmp  w4, w24
        b.eq .w_nx
        add  x7, x6, x4, lsl #12
        ldr  w8, [x7, #CORE_STOPPED]
        orr  w3, w3, w8
    .w_nx:
        add  w4, w4, #1
        cmp  w4, w1
        b.lo .w_chk
        cbz  w3, .done
        subs w5, w5, #1
        b.ne .w_lp
    .done:
        ret

    // ---- Per-core resume preparation (w0=action, x23=A64CoreCtx*, w24=core_id) ----
    prepare_resume_core:
        movz x19, #0x4010, lsl #16
        mov  w20, w0
        cmp  w20, #st.KDP_ACT_DETACH
        b.eq .do_detach

        ldr  x0, [x23, #CORE_REGS + REG_PC]
        bl   _find_sw_bp
        tbnz w0, #31, .chk_hw_step_over
        mov  w21, w0
        str  w21, [x23, #CORE_STEP_OVER_IDX]
        mov  w4, #1
        str  w4, [x23, #CORE_STEP_OVER_KIND]
        add  x22, x19, #OFF_SW_BPS
        add  x22, x22, x21, lsl #4
        ldr  x0, [x22, #A64SwBp.addr]
        ldr  w1, [x22, #A64SwBp.orig_insn]
        bl   _patch_insn
        b    .arm_step_over

    .chk_hw_step_over:
        ldr  w4, [x23, #CORE_AT_HWBP_HIT]
        cbnz w4, .hw_so
        ldr  w4, [x23, #CORE_AT_WP_HIT]
        cbz  w4, .normal_resume
        mov  w4, #3
        str  w4, [x23, #CORE_STEP_OVER_KIND]
        str  wzr, [x23, #CORE_AT_WP_HIT]
        b    .arm_step_over
    .hw_so:
        mov  w4, #2
        str  w4, [x23, #CORE_STEP_OVER_KIND]
        str  wzr, [x23, #CORE_AT_HWBP_HIT]
    .arm_step_over:
        cmp  w20, #st.KDP_ACT_CONTINUE
        cset w4, eq
        str  w4, [x23, #CORE_CONT_AFTER_STEP]
        b    arm_ss_no_hw

    .normal_resume:
        cmp  w20, #st.KDP_ACT_STEP
        b.eq .arm_ss_with_hw
        b    restore_core_and_eret

    .do_detach:
        str  wzr, [x23, #CORE_STEP_OVER_KIND]
        str  wzr, [x23, #CORE_CONT_AFTER_STEP]
        b    restore_core_and_eret

    .arm_ss_with_hw:
        bl   _hw_program_all
    arm_ss_no_hw:
        mrs  x2, mdscr_el1
        orr  x2, x2, #1
        msr  mdscr_el1, x2
        isb
        ldr  x2, [x23, #CORE_REGS + REG_PSTATE]
        orr  x2, x2, #0x00200000        // SPSR.SS bit 21
        bic  x2, x2, #0x200             // unmask D bit 9
        str  x2, [x23, #CORE_REGS + REG_PSTATE]
        b    _do_eret_regs

    restore_core_and_eret:
        movz x19, #0x4010, lsl #16
        // Re-enable PL011 RX IRQ on core 0 if GICv3 active
        cbnz w24, .no_uart_irq
        ldr  w4, [x19, #OFF_GIC_OK]
        cbz  w4, .no_uart_irq
        bl   pl011.irq_enable
    .no_uart_irq:
        bl   _hw_program_all
        mrs  x2, mdscr_el1
        bic  x2, x2, #1
        msr  mdscr_el1, x2
        isb
        ldr  x2, [x23, #CORE_REGS + REG_PSTATE]
        bic  x2, x2, #0x00200000
        bic  x2, x2, #0x200
        str  x2, [x23, #CORE_REGS + REG_PSTATE]

    _do_eret_regs:
        // Restore FULL FP/SIMD + SVE/SME/ZA/ZT0 state for this core
        mov  w0, w24
        mov  x1, x23
        bl   _restore_sve_sme

        // Restore SP_EL0, ELR_EL1, SPSR_EL1
        add  x1, x23, #CORE_REGS
        ldr  x2, [x1, #REG_SP]
        msr  sp_el0, x2
        ldr  x2, [x1, #REG_PC]
        msr  elr_el1, x2
        ldr  x2, [x1, #REG_PSTATE]
        msr  spsr_el1, x2

        // Restore X0..X30
        ldp  x2,  x3,  [x1, #16]
        ldp  x4,  x5,  [x1, #32]
        ldp  x6,  x7,  [x1, #48]
        ldp  x8,  x9,  [x1, #64]
        ldp  x10, x11, [x1, #80]
        ldp  x12, x13, [x1, #96]
        ldp  x14, x15, [x1, #112]
        ldp  x16, x17, [x1, #128]
        ldp  x18, x19, [x1, #144]
        ldp  x20, x21, [x1, #160]
        ldp  x22, x23, [x1, #176]
        ldp  x24, x25, [x1, #192]
        ldp  x26, x27, [x1, #208]
        ldp  x28, x29, [x1, #224]
        ldr  x30, [x1, #240]
        ldp  x0,  x1,  [x1, #0]
        eret

    // ---- Setup Minimal EL1 Identity MMU (core 0 builds tables, all cores enable) ----
    _setup_mmu_tables:
        movz x0, #0x4012, lsl #16
        mov  w1, #1024
    .z_lp:
        str  xzr, [x0], #8
        subs w1, w1, #1
        b.ne .z_lp

        // L1[0] -> L2 table at 0x40121000 | 3
        movz x0, #0x4012, lsl #16
        movz x1, #0x1003
        movk x1, #0x4012, lsl #16
        str  x1, [x0, #0]

        // L1[1] -> 1 GiB Normal WB RAM block at 0x40000000
        movz x1, #0x0705
        movk x1, #0x4000, lsl #16
        str  x1, [x0, #8]

        // L2[64..72] -> 2 MiB Device-nGnRnE blocks covering 0x08000000..0x091FFFFF
        // (GICD 0x08000000, GICR 0x080A0000..0x081FFFFF, PL011 0x09000000)
        movz x0, #0x1000
        movk x0, #0x4012, lsl #16
        mov  w2, #64
        movz x1, #0x0401
        movk x1, #0x0800, lsl #16
        movz x3, #0x0020, lsl #16       // 2 MiB stride
    .dev_lp:
        str  x1, [x0, x2, lsl #3]
        add  x1, x1, x3
        add  w2, w2, #1
        cmp  w2, #73
        b.lo .dev_lp
        ret

    _enable_mmu_this_core:
        movz x1, #0xFF00
        msr  mair_el1, x1
        movz x1, #0x3519
        movk x1, #0x0080, lsl #16
        movk x1, #0x0002, lsl #32
        msr  tcr_el1, x1
        movz x1, #0x4012, lsl #16
        msr  ttbr0_el1, x1
        dsb  ish
        isb
        mrs  x1, sctlr_el1
        movz x2, #0x1005
        orr  x1, x1, x2
        movz x2, #0x000A
        bic  x1, x1, x2
        bic  x1, x1, #0x00080000
        msr  sctlr_el1, x1
        dsb  ish
        isb
        ret

    // ---- GICv3 Initialization Helpers ----
    // _init_gicv3_dist() — called once on core 0 when ID_AA64PFR0_EL1.GIC != 0
    _init_gicv3_dist:
        movz x0, #0x0800, lsl #16       // GICD_BASE
        mov  w1, #0x12                  // ARE_NS (bit 4) | EnableGrp1NS (bit 1)
        str  w1, [x0, #0x000]           // GICD_CTLR
        // SPI 33 (PL011): word 1, bit 1
        mov  w1, #2
        str  w1, [x0, #0x084]           // GICD_IGROUPR1 |= (1<<1)
        mov  w1, #0x80
        strb w1, [x0, #0x421]           // GICD_IPRIORITYR[33] = 0x80
        // GICD_IROUTER[33] = 0 (route to core 0, offset 0x6000 + 33*8 = 0x6108)
        movz x2, #0x6108
        str  xzr, [x0, x2]
        mov  w1, #2
        str  w1, [x0, #0x104]           // GICD_ISENABLER1 = (1<<1)
        dsb  sy
        ret

    // _init_gicv3_cpu(w0=core_id) — called on every core
    _init_gicv3_cpu:
        // RD_base = GICR_BASE + core_id * 0x20000
        movz x1, #0x080A, lsl #16
        lsl  x2, x0, #17
        add  x1, x1, x2
        // Clear GICR_WAKER.ProcessorSleep (bit 1) at +0x14
        ldr  w3, [x1, #0x14]
        bic  w3, w3, #2
        str  w3, [x1, #0x14]
    .w_wake:
        ldr  w3, [x1, #0x14]
        tbnz w3, #2, .w_wake            // wait until ChildrenAsleep == 0
        // SGI_base = RD_base + 0x10000
        add  x1, x1, #0x10, lsl #12
        mov  w3, #-1
        str  w3, [x1, #0x080]           // GICR_IGROUPR0 = 0xFFFFFFFF (Group 1 NS)
        mov  w3, #0x80808080
        str  w3, [x1, #0x400]           // GICR_IPRIORITYR0 = 0x80
        mov  w3, #1
        str  w3, [x1, #0x100]           // GICR_ISENABLER0 = bit 0 (SGI 0)
        dsb  sy
        // CPU interface system registers
        mov  x3, #7
        msr  S3_0_C12_C12_5, x3         // ICC_SRE_EL1 = SRE | DFB | DIB
        isb
        mov  x3, #0xFF
        msr  S3_0_C4_C6_0, x3           // ICC_PMR_EL1 = 0xFF
        msr  S3_0_C12_C12_3, xzr        // ICC_BPR1_EL1 = 0
        mov  x3, #1
        msr  S3_0_C12_C12_7, x3         // ICC_IGRPEN1_EL1 = 1
        isb
        ret

    // ---- Full SVE/SME/SME2 Save & Restore Helpers (any VL/SVL: 128..2048 bits) ----
    // _save_sve_sme(w0=core_id, x1=core_ctx)
    _save_sve_sme:
        add  x8, x1, #CORE_FPSIMD
        mrs  x2, fpcr
        str  x2, [x8, #512]
        mrs  x2, fpsr
        str  x2, [x8, #520]

        movz x9, #0x4010, lsl #16
        ldr  w2, [x9, #OFF_SVE_OK]
        cbnz w2, .save_sve
        // Fallback: pure FPSIMD (Q0..Q31)
        stp  q0,  q1,  [x8, #0]
        stp  q2,  q3,  [x8, #32]
        stp  q4,  q5,  [x8, #64]
        stp  q6,  q7,  [x8, #96]
        stp  q8,  q9,  [x8, #128]
        stp  q10, q11, [x8, #160]
        stp  q12, q13, [x8, #192]
        stp  q14, q15, [x8, #224]
        stp  q16, q17, [x8, #256]
        stp  q18, q19, [x8, #288]
        stp  q20, q21, [x8, #320]
        stp  q22, q23, [x8, #352]
        stp  q24, q25, [x8, #384]
        stp  q26, q27, [x8, #416]
        stp  q28, q29, [x8, #448]
        stp  q30, q31, [x8, #480]
        ret

    .save_sve:
        movz x10, #0x4040, lsl #16
        add  x10, x10, x0, lsl #17      // x10 = core_sve
        mov  x4, #0                     // default svcr = 0
        ldr  w5, [x9, #OFF_SME_OK]
        cbz  w5, .no_rd_svcr
        mrs  x4, S3_3_C4_C2_2           // SVCR
    .no_rd_svcr:
        dword 0x04BF5022                // rdvl x2, #1 (active VL in bytes)
        str  w2, [x10, #0]              // vl_bytes
        mov  w3, #1                     // flags: bit0 = SVE valid
        tst  x4, #1                     // SVCR.SM?
        b.eq .ffr_ok
        orr  w3, w3, #2                 // bit1 = streaming mode
        ldr  w6, [x9, #OFF_SME_FA64]
        cbz  w6, .st_fl
    .ffr_ok:
        orr  w3, w3, #4                 // bit2 = FFR valid
    .st_fl:
        str  w3, [x10, #4]

        // Store Z0..Z31 at [x10 + 8]
        add  x11, x10, #8
        dword 0xE5804160, 0xE5804561, 0xE5804962, 0xE5804D63, 0xE5805164, 0xE5805565, 0xE5805966, 0xE5805D67
        dword 0xE5814168, 0xE5814569, 0xE581496A, 0xE5814D6B, 0xE581516C, 0xE581556D, 0xE581596E, 0xE5815D6F
        dword 0xE5824170, 0xE5824571, 0xE5824972, 0xE5824D73, 0xE5825174, 0xE5825575, 0xE5825976, 0xE5825D77
        dword 0xE5834178, 0xE5834579, 0xE583497A, 0xE5834D7B, 0xE583517C, 0xE583557D, 0xE583597E, 0xE5835D7F

        // Sync low 128b of Z0..Z31 -> CORE_FPSIMD (x8)
        mov  x12, x11
        mov  x13, x8
        mov  w6, #32
    .z2fp:
        ldp  x14, x15, [x12]
        stp  x14, x15, [x13], #16
        add  x12, x12, x2
        subs w6, w6, #1
        b.ne .z2fp

        // Store P0..P15 at [x10 + 8 + 32*vl]
        add  x11, x11, x2, lsl #5
        dword 0xE5800160, 0xE5800561, 0xE5800962, 0xE5800D63, 0xE5801164, 0xE5801565, 0xE5801966, 0xE5801D67
        dword 0xE5810168, 0xE5810569, 0xE581096A, 0xE5810D6B, 0xE581116C, 0xE581156D, 0xE581196E, 0xE5811D6F

        // Store FFR at [x10 + 8 + 34*vl]
        add  x11, x11, x2, lsl #1
        tst  w3, #4
        b.eq .zero_ffr
        dword 0x2519F000                // rdffr p0.b
        dword 0xE5800160                // str p0, [x11]
        b    .save_sme
    .zero_ffr:
        lsr  w6, w2, #3
    .zf_lp:
        strb wzr, [x11], #1
        subs w6, w6, #1
        b.ne .zf_lp

    .save_sme:
        cbz  w5, .done
        add  x14, x10, #SVE_OFF_SME
        str  x4, [x14, #0]              // svcr
        ldr  w6, [x9, #OFF_SME_SVL]
        str  w6, [x14, #8]              // svl_bytes
        mov  w7, #1                     // bit0 = SME present
        ldr  w12, [x9, #OFF_SME2_OK]
        cbz  w12, .no_s2_fl
        orr  w7, w7, #2
    .no_s2_fl:
        ldr  w13, [x9, #OFF_SME_FA64]
        cbz  w13, .no_fa_fl
        orr  w7, w7, #4
    .no_fa_fl:
        tst  x4, #2                     // SVCR.ZA?
        b.eq .st_sme_fl
        orr  w7, w7, #8                 // bit3 = ZA active
        cbz  w12, .st_sme_fl
        orr  w7, w7, #16                // bit4 = ZT0 active
    .st_sme_fl:
        str  w7, [x14, #12]
        tst  x4, #2
        b.eq .done
        // Save ZA array (svl rows of svl bytes) into [x10 + SVE_OFF_ZA]
        add  x11, x10, #SVE_OFF_ZA
        mov  w12, #0
    .za_sv:
        dword 0xE1200160                // str za[w12, #0], [x11]
        add  x11, x11, x6
        add  w12, w12, #1
        cmp  w12, w6
        b.lo .za_sv
        // Save SME2 ZT0 (64 bytes) if supported
        ldr  w12, [x9, #OFF_SME2_OK]
        cbz  w12, .done
        add  x11, x10, #SVE_OFF_ZT0
        dword 0xE13F8160                // str zt0, [x11]
    .done:
        ret

    // _restore_sve_sme(w0=core_id, x1=core_ctx)
    _restore_sve_sme:
        add  x8, x1, #CORE_FPSIMD
        movz x9, #0x4010, lsl #16
        ldr  w2, [x9, #OFF_SVE_OK]
        cbnz w2, .rest_sve
        // Fallback: pure FPSIMD
        ldp  q0,  q1,  [x8, #0]
        ldp  q2,  q3,  [x8, #32]
        ldp  q4,  q5,  [x8, #64]
        ldp  q6,  q7,  [x8, #96]
        ldp  q8,  q9,  [x8, #128]
        ldp  q10, q11, [x8, #160]
        ldp  q12, q13, [x8, #192]
        ldp  q14, q15, [x8, #224]
        ldp  q16, q17, [x8, #256]
        ldp  q18, q19, [x8, #288]
        ldp  q20, q21, [x8, #320]
        ldp  q22, q23, [x8, #352]
        ldp  q24, q25, [x8, #384]
        ldp  q26, q27, [x8, #416]
        ldp  q28, q29, [x8, #448]
        ldp  q30, q31, [x8, #480]
        ldr  x2, [x8, #512]
        msr  fpcr, x2
        ldr  x2, [x8, #520]
        msr  fpsr, x2
        ret

    .rest_sve:
        movz x10, #0x4040, lsl #16
        add  x10, x10, x0, lsl #17      // x10 = core_sve
        ldr  w5, [x9, #OFF_SME_OK]
        cbz  w5, .rest_zpf
        add  x14, x10, #SVE_OFF_SME
        ldr  x4, [x14, #0]              // desired svcr
        mrs  x5, S3_3_C4_C2_2           // current svcr
        cmp  x4, x5
        b.eq .svcr_ok
        msr  S3_3_C4_C2_2, x4
        isb
    .svcr_ok:
        tst  x4, #2                     // SVCR.ZA?
        b.eq .rest_zpf
        ldr  w6, [x9, #OFF_SME_SVL]
        add  x11, x10, #SVE_OFF_ZA
        mov  w12, #0
    .za_rs:
        dword 0xE1000160                // ldr za[w12, #0], [x11]
        add  x11, x11, x6
        add  w12, w12, #1
        cmp  w12, w6
        b.lo .za_rs
        ldr  w12, [x9, #OFF_SME2_OK]
        cbz  w12, .rest_zpf
        add  x11, x10, #SVE_OFF_ZT0
        dword 0xE11F8160                // ldr zt0, [x11]

    .rest_zpf:
        dword 0x04BF5022                // rdvl x2, #1 (active VL in current mode)
        ldr  w3, [x10, #4]              // flags
        tst  w3, #4                     // FFR valid?
        b.eq .rest_p
        add  x11, x10, #8
        add  x11, x11, x2, lsl #5
        add  x11, x11, x2, lsl #1
        dword 0x85800160                // ldr p0, [x11]
        dword 0x25289000                // wrffr p0.b
    .rest_p:
        add  x11, x10, #8
        add  x11, x11, x2, lsl #5
        dword 0x85800160, 0x85800561, 0x85800962, 0x85800D63, 0x85801164, 0x85801565, 0x85801966, 0x85801D67
        dword 0x85810168, 0x85810569, 0x8581096A, 0x85810D6B, 0x8581116C, 0x8581156D, 0x8581196E, 0x85811D6F
        add  x11, x10, #8
        dword 0x85804160, 0x85804561, 0x85804962, 0x85804D63, 0x85805164, 0x85805565, 0x85805966, 0x85805D67
        dword 0x85814168, 0x85814569, 0x8581496A, 0x85814D6B, 0x8581516C, 0x8581556D, 0x8581596E, 0x85815D6F
        dword 0x85824170, 0x85824571, 0x85824972, 0x85824D73, 0x85825174, 0x85825575, 0x85825976, 0x85825D77
        dword 0x85834178, 0x85834579, 0x8583497A, 0x85834D7B, 0x8583517C, 0x8583557D, 0x8583597E, 0x85835D7F
        ldr  x2, [x8, #512]
        msr  fpcr, x2
        ldr  x2, [x8, #520]
        msr  fpsr, x2
        ret

    // ---- Secondary Core Entry (via PSCI CPU_ON, x0 = core_id) ----
    ap_entry_a64:
        mov  x24, x0                    // core_id (1..3)
        // Drop EL2 -> EL1h if booted at EL2
        mrs  x2, currentel
        lsr  x2, x2, #2
        cmp  x2, #2
        b.ne .ap_el1
        movz x3, #0x8000, lsl #16
        msr  hcr_el2, x3
        msr  mdcr_el2, xzr
        msr  S3_4_C1_C1_2, xzr          // CPTR_EL2 = 0 (untrap FP/SVE/SME)
        isb
        mrs  x3, id_aa64pfr0_el1
        ubfx x3, x3, #32, #4
        cbz  x3, .ap_el2_nosve
        mov  x3, #0xF
        msr  S3_4_C1_C2_0, x3           // ZCR_EL2.LEN = 15 (max VL)
    .ap_el2_nosve:
        mrs  x3, S3_0_C0_C4_1           // ID_AA64PFR1_EL1
        ubfx x3, x3, #24, #4
        cbz  x3, .ap_el2_nosme
        movz x3, #0x000F
        movk x3, #0xC000, lsl #16       // SMCR_EL2: FA64 | EZT0 | LEN=15
        msr  S3_4_C1_C2_6, x3
    .ap_el2_nosme:
        isb
        mov  x3, #0x3C5
        msr  spsr_el2, x3
        adr  x3, .ap_el1
        msr  elr_el2, x3
        eret
    .ap_el1:
        // Set per-core stub stack: A64_STUB_STACK - core_id * 0x4000
        movz x2, #0x4018, lsl #16
        sub  x2, x2, x24, lsl #14
        mov  sp, x2

        // Enable FP/SIMD (+ SVE + SME if detected)
        movz x19, #0x4010, lsl #16
        ldr  w3, [x19, #OFF_SVE_OK]
        ldr  w4, [x19, #OFF_SME_OK]
        movz x2, #0x0030, lsl #16       // FPEN=11
        cbz  w3, .ap_chk_sme
        orr  x2, x2, #0x00030000        // ZEN=11
    .ap_chk_sme:
        cbz  w4, .ap_cpacr
        orr  x2, x2, #0x03000000        // SMEN=11
    .ap_cpacr:
        msr  S3_0_C1_C0_2, x2
        isb
        cbz  w3, .ap_no_zcr
        mov  x2, #0xF
        msr  S3_0_C1_C2_0, x2           // ZCR_EL1.LEN = 15 (max supported VL)
        isb
    .ap_no_zcr:
        cbz  w4, .ap_no_smcr
        movz x2, #0x000F
        ldr  w5, [x19, #OFF_SME2_OK]
        cbz  w5, .ap_no_ezt0
        orr  x2, x2, #0x40000000        // EZT0
    .ap_no_ezt0:
        ldr  w5, [x19, #OFF_SME_FA64]
        cbz  w5, .ap_set_smcr
        orr  x2, x2, #0x80000000        // FA64
    .ap_set_smcr:
        msr  S3_0_C1_C2_6, x2           // SMCR_EL1
        isb
    .ap_no_smcr:
        bl   _enable_mmu_this_core
        adr  x2, vector_table
        msr  vbar_el1, x2
        isb
        msr  oslar_el1, xzr
        isb
        bl   _hw_disable_all
        movz x2, #0xA000
        msr  mdscr_el1, x2
        isb

        // Init GICv3 Redistributor & CPU interface if GICv3 active
        ldr  w3, [x19, #OFF_GIC_OK]
        cbz  w3, .ap_no_gic
        mov  w0, w24
        bl   _init_gicv3_cpu
    .ap_no_gic:
        // Initialize this AP's A64CoreCtx
        movz x23, #0x4011, lsl #16
        add  x23, x23, x24, lsl #12
        ldr  x2, [x19, #OFF_AP_ENTRY]
        str  x2, [x23, #CORE_REGS + REG_PC]
        movz x2, #0x401C, lsl #16
        sub  x2, x2, x24, lsl #14
        str  x2, [x23, #CORE_REGS + REG_SP]
        str  x24, [x23, #CORE_REGS + 0] // X0 = core_id
        mov  x2, #0x144                 // EL1t (0x4) | A(0x100) | F(0x40), I=0, D=0!
        str  x2, [x23, #CORE_REGS + REG_PSTATE]

        // Atomically increment OFF_ONLINE_CORES
        add  x5, x19, #OFF_ONLINE_CORES
    .inc_oc:
        ldaxr w6, [x5]
        add   w6, w6, #1
        stlxr w7, w6, [x5]
        cbnz  w7, .inc_oc

        mov  w4, #1
        str  w4, [x23, #CORE_ONLINE]
        // Park at initial stop until BSP releases
        b    park_this_core

    // ---- init_and_run(x0=payload_entry, x1=payload_stack) ----
    init_and_run:
        mov  x2, #0
        mov  x3, #0
        // fall through to init_and_run_smp

    // ---- init_and_run_smp(x0=bsp_entry, x1=bsp_stack, x2=ap_entry, x3=flags) ----
    // flags: bit0=SMP AP bring-up via PSCI CPU_ON, bit1=unmask IRQ (I=0) in payload PSTATE
    init_and_run_smp:
        mov  x25, x0                    // bsp_entry
        mov  x26, x1                    // bsp_stack
        mov  x27, x2                    // ap_entry
        mov  x28, x3                    // flags
        mov  x22, #0                    // psci_use_smc = 0 (HVC at EL1)

        mrs  x2, currentel
        lsr  x2, x2, #2
        cmp  x2, #2
        b.ne .in_el1
        mov  x22, #1                    // booted at EL2 -> PSCI uses SMC
        movz x3, #0x8000, lsl #16
        msr  hcr_el2, x3
        msr  mdcr_el2, xzr
        msr  S3_4_C1_C1_2, xzr          // CPTR_EL2 = 0 (untrap FP/SVE/SME)
        isb
        mrs  x3, id_aa64pfr0_el1
        ubfx x3, x3, #32, #4
        cbz  x3, .el2_nosve
        mov  x3, #0xF
        msr  S3_4_C1_C2_0, x3           // ZCR_EL2.LEN = 15 (max VL)
    .el2_nosve:
        mrs  x3, S3_0_C0_C4_1           // ID_AA64PFR1_EL1
        ubfx x3, x3, #24, #4
        cbz  x3, .el2_nosme
        movz x3, #0x000F
        movk x3, #0xC000, lsl #16       // SMCR_EL2: FA64 | EZT0 | LEN=15
        msr  S3_4_C1_C2_6, x3
    .el2_nosme:
        isb
        mov  x3, #0x3C5
        msr  spsr_el2, x3
        adr  x3, .in_el1
        msr  elr_el2, x3
        eret

    .in_el1:
        movz x2, #0x4018, lsl #16
        mov  sp, x2

        // Probe SVE, SME, SME2, FA64 & GICv3 from ID_AA64PFR0/PFR1/SMFR0
        mrs  x20, id_aa64pfr0_el1
        ubfx x21, x20, #32, #4          // SVE field
        mrs  x10, S3_0_C0_C4_1          // ID_AA64PFR1_EL1
        ubfx x11, x10, #24, #4          // SME field
        mov  x12, #0                    // SME2 flag
        mov  x13, #0                    // FA64 flag
        mov  x14, #0                    // probed VL
        mov  x15, #0                    // probed SVL

        movz x2, #0x0030, lsl #16       // CPACR_EL1.FPEN = 0b11
        cbz  x21, .chk_sme_en
        orr  x2, x2, #0x00030000        // ZEN = 0b11
    .chk_sme_en:
        cbz  x11, .set_cpacr
        orr  x2, x2, #0x03000000        // SMEN = 0b11
    .set_cpacr:
        msr  S3_0_C1_C0_2, x2
        isb
        cbz  x21, .no_zcr
        mov  x2, #0xF
        msr  S3_0_C1_C2_0, x2           // ZCR_EL1.LEN = 15 (max supported VL)
        isb
        dword 0x04BF5020                // rdvl x0, #1 -> actual max VL in bytes
        mov  x14, x0
    .no_zcr:
        cbz  x11, .no_smcr
        mrs  x3, S3_0_C0_C4_5           // ID_AA64SMFR0_EL1
        ubfx x4, x3, #56, #4            // SMEver (>=1 => SME2 / ZT0)
        cmp  x4, #1
        cset x12, hs
        lsr  x13, x3, #63               // FA64 bit 63
        mov  x2, #0xF                   // SMCR_EL1.LEN = 15 (max supported SVL)
        cbz  x12, .no_ezt0
        orr  x2, x2, #0x40000000        // EZT0 bit 30
    .no_ezt0:
        cbz  x13, .set_smcr
        orr  x2, x2, #0x80000000        // FA64 bit 31
    .set_smcr:
        msr  S3_0_C1_C2_6, x2           // SMCR_EL1
        isb
        dword 0x04BF5820                // rdsvl x0, #1 -> actual max SVL in bytes
        mov  x15, x0
    .no_smcr:
        // Zero global RAM, per-core contexts, and core 0 SVE/SME metadata
        movz x2, #0x4010, lsl #16
        mov  w3, #A64_RAM_TOTAL >> 3
    .zero_ram:
        str  xzr, [x2], #8
        subs w3, w3, #1
        b.ne .zero_ram

        movz x2, #0x4011, lsl #16
        mov  w3, #(A64_MAX_CORES * A64_CORE_STRIDE) >> 3
    .zero_cores:
        str  xzr, [x2], #8
        subs w3, w3, #1
        b.ne .zero_cores

        movz x19, #0x4010, lsl #16
        str  w22, [x19, #OFF_PSCI_USE_SMC]
        str  x27, [x19, #OFF_AP_ENTRY]
        str  w28, [x19, #OFF_INIT_FLAGS]
        mov  w2, #1
        str  w2, [x19, #OFF_ONLINE_CORES]
        str  w2, [x19, #OFF_MON_LOCK]
        str  wzr, [x19, #OFF_MON_OWNER]
        cbz  x21, .no_sve_rec
        str  w2, [x19, #OFF_SVE_OK]
        str  w14, [x19, #OFF_SVE_VL]
        // Seed core 0 SVE header for initial stop inspection
        movz x3, #0x4040, lsl #16
        str  w14, [x3, #0]
        mov  w4, #5                     // SVE valid + FFR valid
        str  w4, [x3, #4]
    .no_sve_rec:
        cbz  x11, .no_sme_rec
        str  w2, [x19, #OFF_SME_OK]
        str  w12, [x19, #OFF_SME2_OK]
        str  w13, [x19, #OFF_SME_FA64]
        str  w15, [x19, #OFF_SME_SVL]
        // Seed core 0 SME metadata for initial stop inspection
        movz x3, #0x4040, lsl #16
        add  x3, x3, #SVE_OFF_SME
        str  xzr, [x3, #0]              // svcr = 0
        str  w15, [x3, #8]              // svl_bytes
        mov  w4, #1
        cbz  x12, .sd_no_s2
        orr  w4, w4, #2
    .sd_no_s2:
        cbz  x13, .sd_no_fa
        orr  w4, w4, #4
    .sd_no_fa:
        str  w4, [x3, #12]
    .no_sme_rec:

        // Setup identity MMU
        bl   _setup_mmu_tables
        bl   _enable_mmu_this_core

        // Install 2048-byte aligned VBAR_EL1
        adr  x2, vector_table
        msr  vbar_el1, x2
        isb

        // Init PL011 UART
        bl   pl011.init

        // Clear OS Lock & discover all architectural BRP / WRP counts
        msr  oslar_el1, xzr
        isb
        mrs  x2, id_aa64dfr0_el1
        ubfx x3, x2, #12, #4
        add  w3, w3, #1
        str  w3, [x19, #OFF_NUM_BRPS]
        ubfx x4, x2, #20, #4
        add  w4, w4, #1
        str  w4, [x19, #OFF_NUM_WRPS]

        bl   _hw_disable_all
        movz x2, #0xA000
        msr  mdscr_el1, x2
        isb

        // Init GICv3 if ID_AA64PFR0_EL1.GIC[27:24] != 0
        ubfx x2, x20, #24, #4
        cbz  x2, .no_gic
        mov  w2, #1
        str  w2, [x19, #OFF_GIC_OK]
        bl   _init_gicv3_dist
        mov  w0, #0
        bl   _init_gicv3_cpu
    .no_gic:

        // Initialize core 0 context
        movz x23, #0x4011, lsl #16
        mov  w2, #1
        str  w2, [x23, #CORE_ONLINE]
        str  w2, [x23, #CORE_STOPPED]
        str  x26, [x23, #CORE_REGS + REG_SP]
        str  x25, [x23, #CORE_REGS + REG_PC]
        mov  x2, #0x1C4                 // EL1t | A | I | F, D=0
        tst  w28, #2                    // flag bit 1: unmask IRQ (I=0)
        b.eq .pstate_ok
        bic  x2, x2, #0x80              // clear I bit 7
    .pstate_ok:
        str  x2, [x23, #CORE_REGS + REG_PSTATE]

        // Bring up secondary cores via PSCI CPU_ON if SMP flag set and ap_entry != 0
        tst  w28, #1
        b.eq .no_smp
        cbz  x27, .no_smp
        mov  w20, #1                    // target_cpu = 1..3
        mov  w21, #1                    // expected_cores = 1
    .psci_lp:
        movz x0, #0x0003
        movk x0, #0xC400, lsl #16       // PSCI_0_2_FN64_CPU_ON
        mov  x1, x20                    // target MPIDR affinity
        adr  x2, ap_entry_a64           // entry point
        mov  x3, x20                    // context_id = core_id
        ldr  w4, [x19, #OFF_PSCI_USE_SMC]
        cbnz w4, .do_smc
        hvc  #0
        b    .psci_ret
    .do_smc:
        smc  #0
    .psci_ret:
        cbnz x0, .psci_done             // non-zero -> no more CPUs
        add  w21, w21, #1
        add  w20, w20, #1
        cmp  w20, #A64_MAX_CORES
        b.lo .psci_lp
    .psci_done:
        // Wait bounded for booted APs to check in and park
        mov  w5, #A64_RENDEZVOUS_TIMEOUT & 0xFFFF
        movk w5, #A64_RENDEZVOUS_TIMEOUT >> 16, lsl #16
    .w_aps:
        ldr  w4, [x19, #OFF_ONLINE_CORES]
        cmp  w4, w21
        b.hs .no_smp
        subs w5, w5, #1
        b.ne .w_aps
    .no_smp:

        // Populate KdpStubState
        add  x8, x19, #OFF_KDP
        mov  x2, #1
        str  x2, [x8, #st.KdpStubState.session_gen]
        mov  w2, #proto.KDP_ARCH_AARCH64
        str  w2, [x8, #st.KdpStubState.arch_id]
        mov  w2, #8
        str  w2, [x8, #st.KdpStubState.ptr_bytes]
        mov  w2, #64
        str  w2, [x8, #st.KdpStubState.mode_bits]
        mov  w2, #1
        str  w2, [x8, #st.KdpStubState.priv_level]
        ldr  w2, [x19, #OFF_NUM_BRPS]
        str  w2, [x8, #st.KdpStubState.hw_bp_slots]
        ldr  w2, [x19, #OFF_NUM_WRPS]
        str  w2, [x8, #st.KdpStubState.hw_wp_slots]
        mov  w2, #A64_CORE_REGS
        str  w2, [x8, #st.KdpStubState.core_reg_count]
        mov  w2, #A64_CORE_BYTES
        str  w2, [x8, #st.KdpStubState.core_reg_bytes]
        mov  w2, #A64_FP_BYTES
        str  w2, [x8, #st.KdpStubState.fp_reg_bytes]
        mov  w2, #2                     // full Q0-Q31 SIMD
        str  w2, [x8, #st.KdpStubState.fp_simd_cap]
        mov  w2, #st.KDP_STUB_MAX_FRAME
        str  w2, [x8, #st.KdpStubState.max_frame]
        ldr  w2, [x19, #OFF_ONLINE_CORES]
        str  w2, [x8, #st.KdpStubState.online_cores]
        mov  w3, #1
        lsl  w3, w3, w2
        sub  w3, w3, #1
        str  w3, [x8, #st.KdpStubState.ack_mask]
        ldr  w2, [x19, #OFF_GIC_OK]
        str  w2, [x8, #st.KdpStubState.irq_halt_cap]
        mov  w2, #1
        str  w2, [x8, #st.KdpStubState.ksp1_cap]

        adr  x2, pl011.putc
        str  x2, [x8, #st.KdpStubState.fn_putc]
        adr  x2, pl011.getc
        str  x2, [x8, #st.KdpStubState.fn_getc]
        adr  x2, pl011.rx_ready
        str  x2, [x8, #st.KdpStubState.fn_rx_ready]
        adr  x2, cb_read_regs
        str  x2, [x8, #st.KdpStubState.fn_read_regs]
        adr  x2, cb_write_regs
        str  x2, [x8, #st.KdpStubState.fn_write_regs]
        adr  x2, cb_read_mem
        str  x2, [x8, #st.KdpStubState.fn_read_mem]
        adr  x2, cb_write_mem
        str  x2, [x8, #st.KdpStubState.fn_write_mem]
        adr  x2, cb_bp_set
        str  x2, [x8, #st.KdpStubState.fn_bp_set]
        adr  x2, cb_bp_clear
        str  x2, [x8, #st.KdpStubState.fn_bp_clear]
        adr  x2, cb_wp_set
        str  x2, [x8, #st.KdpStubState.fn_wp_set]
        adr  x2, cb_wp_clear
        str  x2, [x8, #st.KdpStubState.fn_wp_clear]
        adr  x2, cb_detach
        str  x2, [x8, #st.KdpStubState.fn_detach]
        adr  x2, cb_bp_set_cond
        str  x2, [x8, #st.KdpStubState.fn_bp_set_cond]
        adr  x2, cb_select_core
        str  x2, [x8, #st.KdpStubState.fn_select_core]
        adr  x2, cb_bulk_read_regs
        str  x2, [x8, #st.KdpStubState.fn_bulk_read_regs]
        adr  x2, cb_bulk_write_regs
        str  x2, [x8, #st.KdpStubState.fn_bulk_write_regs]

        // Enter initial stop on core 0 (send_notify=0, wait for host HELLO)
        mov  w24, #0
        mov  x0, x8
        mov  w1, #proto.KDP_STOP_INIT
        mov  x2, x25
        mov  x3, #0
        mov  w4, #0
        bl   srv.enter_stop
        b    owner_handle_resume
end
end
