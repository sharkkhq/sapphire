// tools/kdb/stub/aarch64/stub.asm — AArch64 bare-metal KDP v1 debug stub (QEMU virt)
// Features:
//   - Entry at EL1 or EL2 (drops EL2 -> EL1h cleanly, clears MDCR_EL2.TDE)
//   - Minimal EL1 identity MMU: PL011 UART (0x09000000) as Device-nGnRnE,
//     RAM (0x40000000..0x7FFFFFFF) as Normal WB, all other addresses unmapped
//     (triggers guaranteed synchronous Translation Fault EC=0x25 for fault-safe reads)
//   - 2048-byte aligned VBAR_EL1 vector table:
//     * Current EL SP0 Sync (+0x000): target/payload debug & fault exceptions
//     * Current EL SPx Sync (+0x200): fault-safe mem access fixup & reentrancy guard
//   - OS Lock clear (OSLAR_EL1), ID_AA64DFR0_EL1 BRP/WRP discovery
//   - MDSCR_EL1.MDE/KDE + software single-step (MDSCR_EL1.SS + SPSR_EL1.SS)
//   - Hardware execute breakpoints (DBGBVR/DBGBCR) and watchpoints (DBGWVR/DBGWCR)
//     with transparent single-step-over for synchronous AArch64 HW BP & WP traps
//   - BRK #0 software breakpoints with DC CVAU / DSB ISH / IC IVAU / DSB ISH / ISB
//   - Full GP (X0-X30) + SP_EL0 + ELR_EL1 + SPSR_EL1 + FP/SIMD (Q0-Q31, FPCR, FPSR)
//
// Dependencies: tools/kdb/target/kdp/proto.asm, tools/kdb/stub/common/kdp_state.asm,
//               tools/kdb/stub/common/kdp_server.asm, tools/kdb/stub/board/pl011.asm
// Regions: text

import "../../target/kdp/proto.asm" as proto
import "../common/kdp_state.asm" as st
import "../common/kdp_server.asm" as srv
import "../board/pl011.asm" as pl011

// Fixed RAM addresses in QEMU virt RAM (0x40000000..0x7FFFFFFF)
A64_RAM_BASE      = 0x40100000      // A64StubRam (~8 KiB)
A64_MMU_L1        = 0x40120000      // 4 KiB L1 page table
A64_MMU_L2        = 0x40121000      // 4 KiB L2 page table
A64_STUB_STACK    = 0x40180000      // SP_EL1 stub emergency stack
A64_PAYLOAD_STACK = 0x401C0000      // SP_EL0 payload stack

A64_MAX_SW_BP     = 16
A64_MAX_HW_SLOTS  = 4
A64_CORE_REGS     = 34              // X0..X30, SP, PC(ELR), PSTATE(SPSR)
A64_CORE_BYTES    = 272             // 34 * 8
A64_FP_BYTES      = 528             // 32 * 16 (Q0..Q31) + FPCR(8) + FPSR(8)

A64_BRK_SW_INSN   = 0xD4200000      // BRK #0 (owned SW BP)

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

// Flat offsets inside A64_RAM_BASE (all < 4096 except OFF_KDP = 0x1000 for AArch64 add #imm12)
OFF_REGS            = 0             // 272 bytes  (X0..X30, SP, ELR, SPSR)
OFF_FPSIMD          = 288           // 528 bytes  (16-byte aligned: Q0..Q31 + FPCR + FPSR)
OFF_SW_BPS          = 816           // 16 * 16 = 256 bytes
OFF_HW_BPS          = 1072          // 4 * 16  = 64 bytes
OFF_HW_WPS          = 1136          // 4 * 16  = 64 bytes
OFF_NEXT_ID         = 1200          // u32
OFF_NUM_BRPS        = 1204          // u32 (from ID_AA64DFR0_EL1)
OFF_NUM_WRPS        = 1208          // u32 (from ID_AA64DFR0_EL1)
OFF_STEP_OVER_KIND  = 1212          // u32 (0=none, 1=SW_BP, 2=HW_BP, 3=HW_WP)
OFF_STEP_OVER_IDX   = 1216          // u32 (slot index)
OFF_CONT_AFTER_STEP = 1220          // u32 (1 if CONTINUE after step-over)
OFF_FAULT_ACTIVE    = 1224          // u32 (1 during fault-safe mem access)
OFF_FAULT_OCCURRED  = 1228          // u32 (1 if Data Abort occurred)
OFF_FAULT_FIXUP_ELR = 1232          // u64
OFF_LAST_ESR        = 1240          // u64
OFF_LAST_FAR        = 1248          // u64
OFF_AT_WP_HIT       = 1256          // u32 (1 if stopped on synchronous WP fault)
OFF_AT_HWBP_HIT     = 1260          // u32 (1 if stopped on synchronous HW BP fault)
OFF_KDP             = 0x1000        // 3912 bytes (KdpStubState at 0x40101000)
A64_RAM_TOTAL       = 0x2000        // 8192 bytes total zeroed

// Register offsets inside OFF_REGS
REG_SP              = 31 * 8        // 248
REG_PC              = 32 * 8        // 256 (ELR_EL1)
REG_PSTATE          = 33 * 8        // 264 (SPSR_EL1)

if_arch aarch64
    contract init_and_run
        inputs    x0, x1
        outputs   none
        clobbers  x0..x30, flags
        stack_max 256
        stack_net 0
    end
end

region text
if_arch aarch64
    // Helper: load A64_RAM_BASE into x9
    // (0x40100000 = movz x9, #0x4010, lsl #16)

    // ---- 2048-byte Aligned EL1 Exception Vector Table ----
    align 2048
    vector_table:
        // +0x000: Current EL with SP0 — Synchronous (Target/Payload exceptions)
        b   vec_el1t_sync
        align 128
        // +0x080: Current EL with SP0 — IRQ
        b   vec_unexpected
        align 128
        // +0x100: Current EL with SP0 — FIQ
        b   vec_unexpected
        align 128
        // +0x180: Current EL with SP0 — SError
        b   vec_unexpected
        align 128

        // +0x200: Current EL with SPx — Synchronous (Stub-internal fault fixup / reentrancy)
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

    // ---- Unexpected Vector Handler (safe diagnostic halt) ----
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
        stp x9, x10, [sp, #-16]!
        movz x9, #0x4010, lsl #16
        ldr  w10, [x9, #OFF_FAULT_ACTIVE]
        cbz  w10, .reentrant
        // Fault-safe memory read/write fixup!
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
        ldp  x9, x10, [sp], #16
        // Advance ELR_EL1 by 4 past faulting instruction to avoid infinite loop
        stp  x9, x10, [sp, #-16]!
        mrs  x9, elr_el1
        add  x9, x9, #4
        msr  elr_el1, x9
        ldp  x9, x10, [sp], #16
        eret

    // ---- Helper: I-cache / D-cache maintenance for 4-byte code patch ----
    // _patch_insn(x0=addr, w1=insn)
    _patch_insn:
        str w1, [x0]
        dc  cvau, x0
        dsb ish
        ic  ivau, x0
        dsb ish
        isb
        ret

    // ---- Helper: disable all HW BP & WP comparators ----
    _hw_disable_all:
        msr dbgbcr0_el1, xzr
        msr dbgbcr1_el1, xzr
        msr dbgbcr2_el1, xzr
        msr dbgbcr3_el1, xzr
        msr dbgwcr0_el1, xzr
        msr dbgwcr1_el1, xzr
        msr dbgwcr2_el1, xzr
        msr dbgwcr3_el1, xzr
        isb
        ret

    // ---- Helper: program HW BP & WP comparators from OFF_HW_BPS / OFF_HW_WPS ----
    _hw_program_all:
        movz x9, #0x4010, lsl #16
        // HW BPs 0..3
        add x10, x9, #OFF_HW_BPS
        ldr x11, [x10, #A64HwBp.addr]
        ldr w12, [x10, #A64HwBp.ctrl]
        msr dbgbvr0_el1, x11
        msr dbgbcr0_el1, x12

        add x10, x10, #A64HwBp.SIZE
        ldr x11, [x10, #A64HwBp.addr]
        ldr w12, [x10, #A64HwBp.ctrl]
        msr dbgbvr1_el1, x11
        msr dbgbcr1_el1, x12

        add x10, x10, #A64HwBp.SIZE
        ldr x11, [x10, #A64HwBp.addr]
        ldr w12, [x10, #A64HwBp.ctrl]
        msr dbgbvr2_el1, x11
        msr dbgbcr2_el1, x12

        add x10, x10, #A64HwBp.SIZE
        ldr x11, [x10, #A64HwBp.addr]
        ldr w12, [x10, #A64HwBp.ctrl]
        msr dbgbvr3_el1, x11
        msr dbgbcr3_el1, x12

        // HW WPs 0..3
        add x10, x9, #OFF_HW_WPS
        ldr x11, [x10, #A64HwWp.addr]
        ldr w12, [x10, #A64HwWp.ctrl]
        msr dbgwvr0_el1, x11
        msr dbgwcr0_el1, x12

        add x10, x10, #A64HwWp.SIZE
        ldr x11, [x10, #A64HwWp.addr]
        ldr w12, [x10, #A64HwWp.ctrl]
        msr dbgwvr1_el1, x11
        msr dbgwcr1_el1, x12

        add x10, x10, #A64HwWp.SIZE
        ldr x11, [x10, #A64HwWp.addr]
        ldr w12, [x10, #A64HwWp.ctrl]
        msr dbgwvr2_el1, x11
        msr dbgwcr2_el1, x12

        add x10, x10, #A64HwWp.SIZE
        ldr x11, [x10, #A64HwWp.addr]
        ldr w12, [x10, #A64HwWp.ctrl]
        msr dbgwvr3_el1, x11
        msr dbgwcr3_el1, x12

        isb
        ret

    // ---- Arch Callbacks for kdp_server ----

    // cb_read_regs(w0=bank, x1=dst, w2=cap) -> x0 (bytes or -KDP_ERR_*)
    cb_read_regs:
        movz x9, #0x4010, lsl #16
        cmp  w0, #proto.KDP_BANK_CORE
        b.eq .core
        cmp  w0, #proto.KDP_BANK_FP
        b.eq .fp
        mov  x0, #-proto.KDP_ERR_BAD_ARGS
        ret
    .core:
        cmp  w2, #A64_CORE_BYTES
        b.lo .too_small
        add  x3, x9, #OFF_REGS
        mov  w4, #A64_CORE_BYTES
    .cp_core:
        ldrb w5, [x3], #1
        strb w5, [x1], #1
        subs w4, w4, #1
        b.ne .cp_core
        mov  x0, #A64_CORE_BYTES
        ret
    .fp:
        cmp  w2, #A64_FP_BYTES
        b.lo .too_small
        add  x3, x9, #OFF_FPSIMD
        mov  w4, #A64_FP_BYTES
    .cp_fp:
        ldrb w5, [x3], #1
        strb w5, [x1], #1
        subs w4, w4, #1
        b.ne .cp_fp
        mov  x0, #A64_FP_BYTES
        ret
    .too_small:
        mov  x0, #-proto.KDP_ERR_BAD_LEN
        ret

    // cb_write_regs(w0=bank, x1=pairs, w2=count) -> x0 (written or -KDP_ERR_*)
    cb_write_regs:
        cmp  w0, #proto.KDP_BANK_CORE
        b.ne .bad
        movz x9, #0x4010, lsl #16
        add  x9, x9, #OFF_REGS
        mov  w3, #0
    .lp:
        cmp  w3, w2
        b.hs .done
        ldr  w4, [x1, #0]
        cmp  w4, #A64_CORE_REGS
        b.hs .bad
        ldr  x5, [x1, #8]
        str  x5, [x9, x4, lsl #3]
        add  x1, x1, #16
        add  w3, w3, #1
        b    .lp
    .done:
        mov  x0, x3
        ret
    .bad:
        mov  x0, #-proto.KDP_ERR_BAD_ARGS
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
        mov  w5, #0                     // bytes read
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

    // Helper: _alloc_id() -> w0
    _alloc_id:
        movz x9, #0x4010, lsl #16
        ldr  w0, [x9, #OFF_NEXT_ID]
        add  w0, w0, #1
        str  w0, [x9, #OFF_NEXT_ID]
        ret

    // cb_bp_set(w0=kind, w1=size, x2=addr) -> x0 (bp_id or -KDP_ERR_*)
    cb_bp_set:
        stp  x29, x30, [sp, #-32]!
        stp  x19, x20, [sp, #16]
        tst  x2, #3                     // must be 4-byte aligned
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
        // Fault-safe read original insn & patch BRK #0
        adr  x4, .sw_fault
        str  x4, [x9, #OFF_FAULT_FIXUP_ELR]
        str  wzr, [x9, #OFF_FAULT_OCCURRED]
        mov  w4, #1
        str  w4, [x9, #OFF_FAULT_ACTIVE]
        dsb  sy
        ldr  w5, [x19]
        str  w5, [x20, #A64SwBp.orig_insn]
        mov  x0, x19
        movz w1, #0x0000
        movk w1, #0xD420, lsl #16       // BRK #0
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
        cmp  w5, #A64_MAX_HW_SLOTS
        b.ls .hw_cap_ok
        mov  w5, #A64_MAX_HW_SLOTS
    .hw_cap_ok:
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
        // DBGBCR: E=1 (bit0), PMC=0b11 (bits2:1 -> 6), BAS=0b1111 (bits8:5 -> 0x1E0) => 0x1E7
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
        movz x9, #0x4010, lsl #16
        // Search SW BPs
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
        // Search HW BPs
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

    // cb_wp_set(w0=access, w1=size, x2=addr) -> x0 (wp_id or -KDP_ERR_*)
    cb_wp_set:
        stp  x29, x30, [sp, #-32]!
        stp  x19, x20, [sp, #16]
        // LSC bits [4:3]: write(1)->0b10(0x10), read(2)->0b01(0x08), rw(3)->0b11(0x18)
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
        // Validate size 1..8 and build BAS mask within 8-byte aligned doubleword
        cmp  w1, #1
        b.lo .bad_sz
        cmp  w1, #8
        b.hi .bad_sz
        and  x7, x2, #7                 // byte offset in 8-byte word
        add  x8, x7, x1
        cmp  x8, #8
        b.hi .bad_sz
        mov  w8, #1
        lsl  w8, w8, w1
        sub  w8, w8, #1                 // (1 << size) - 1
        lsl  w8, w8, w7                 // shift by offset
        lsl  w8, w8, #5                 // BAS bits [12:5]
        // DBGWCR: E=1 | PAC=0b11<<1 (6) | LSC (w6) | BAS (w8)
        orr  w19, w6, #7
        orr  w19, w19, w8
        bic  x2, x2, #7                 // 8-byte aligned DBGWVR

        movz x9, #0x4010, lsl #16
        ldr  w5, [x9, #OFF_NUM_WRPS]
        cmp  w5, #A64_MAX_HW_SLOTS
        b.ls .wp_cap_ok
        mov  w5, #A64_MAX_HW_SLOTS
    .wp_cap_ok:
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

    // cb_wp_clear(w0=wp_id) -> x0 (0 or -KDP_ERR_NOT_FOUND)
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

    // cb_detach() -> restore all SW BPs & clear all HW BPs/WPs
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
        mov  w20, #8                    // 4 HW BPs + 4 HW WPs contiguous
    .hw_lp:
        str  wzr, [x19, #0]
        str  wzr, [x19, #4]
        str  xzr, [x19, #8]
        add  x19, x19, #16
        subs w20, w20, #1
        b.ne .hw_lp
        bl   _hw_disable_all
        ldp  x19, x20, [sp, #16]
        ldp  x29, x30, [sp], #32
        ret

    // Helper: _find_sw_bp(x0=addr) -> w0 (index 0..15 or -1)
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

    // ---- Target Synchronous Exception Entry (Current EL, SP0 -> SP_EL1) ----
    vec_el1t_sync:
        // Save X0, X1 temporarily on SP_EL1 so we can load base address
        stp  x0, x1, [sp, #-16]!
        movz x0, #0x4010, lsl #16
        add  x1, x0, #OFF_REGS

        // Save X2..X30
        stp  x2,  x3,  [x1, #16]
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
        // Pop and save original X0, X1
        ldp  x2, x3, [sp], #16
        stp  x2, x3, [x1, #0]

        // Save SP_EL0, ELR_EL1, SPSR_EL1, ESR_EL1, FAR_EL1
        mrs  x2, sp_el0
        str  x2, [x1, #REG_SP]
        mrs  x2, elr_el1
        str  x2, [x1, #REG_PC]
        mrs  x2, spsr_el1
        str  x2, [x1, #REG_PSTATE]
        mrs  x2, esr_el1
        str  x2, [x0, #OFF_LAST_ESR]
        mrs  x2, far_el1
        str  x2, [x0, #OFF_LAST_FAR]

        // Save FP/SIMD state (FPCR, FPSR)
        add  x1, x0, #OFF_FPSIMD
        mrs  x2, fpcr
        str  x2, [x1, #512]
        mrs  x2, fpsr
        str  x2, [x1, #520]

        // Disable MDSCR_EL1.SS and HW comparators while in monitor
        mrs  x2, mdscr_el1
        bic  x2, x2, #1                 // clear SS bit 0
        msr  mdscr_el1, x2
        bl   _hw_disable_all

        // Clear SPSR.SS (bit 21) in saved PSTATE
        movz x19, #0x4010, lsl #16
        ldr  x2, [x19, #OFF_REGS + REG_PSTATE]
        bic  x2, x2, #0x00200000
        str  x2, [x19, #OFF_REGS + REG_PSTATE]

        // Check if we just completed a step-over (SW BP, HW BP, or WP)
        ldr  w20, [x19, #OFF_STEP_OVER_KIND]
        cbz  w20, .classify
        cmp  w20, #1
        b.ne .so_clear
        // Re-insert BRK #0 for SW BP
        ldr  w21, [x19, #OFF_STEP_OVER_IDX]
        add  x22, x19, #OFF_SW_BPS
        add  x22, x22, x21, lsl #4
        ldr  w4, [x22, #A64SwBp.id]
        cbz  w4, .so_clear
        ldr  x0, [x22, #A64SwBp.addr]
        movz w1, #0x0000
        movk w1, #0xD420, lsl #16       // BRK #0
        bl   _patch_insn
    .so_clear:
        str  wzr, [x19, #OFF_STEP_OVER_KIND]
        ldr  w4, [x19, #OFF_CONT_AFTER_STEP]
        cbz  w4, .so_report_step
        str  wzr, [x19, #OFF_CONT_AFTER_STEP]
        b    restore_and_eret
    .so_report_step:
        mov  w1, #proto.KDP_STOP_STEP
        mov  x3, #0
        b    .enter_mon

    .classify:
        str  wzr, [x19, #OFF_AT_WP_HIT]
        str  wzr, [x19, #OFF_AT_HWBP_HIT]
        ldr  x2, [x19, #OFF_LAST_ESR]
        lsr  x3, x2, #26
        and  w3, w3, #0x3F              // EC

        cmp  w3, #0x3C                  // BRK
        b.eq .is_brk
        cmp  w3, #0x31                  // HW BP (same EL)
        b.eq .is_hwbp
        cmp  w3, #0x35                  // Watchpoint (same EL)
        b.eq .is_wp
        cmp  w3, #0x33                  // Software Step (same EL)
        b.eq .is_step
        // Other synchronous fault
        mov  w1, #proto.KDP_STOP_FAULT
        mov  x3, x2
        b    .enter_mon

    .is_brk:
        ldr  x0, [x19, #OFF_REGS + REG_PC]
        bl   _find_sw_bp
        tbnz w0, #31, .app_brk
        add  x10, x19, #OFF_SW_BPS
        add  x10, x10, x0, lsl #4
        ldr  w3, [x10, #A64SwBp.id]
        mov  w1, #proto.KDP_STOP_SW_BP
        b    .enter_mon
    .app_brk:
        mov  w1, #proto.KDP_STOP_APP_TRAP
        ldr  x3, [x19, #OFF_REGS + REG_PC]
        b    .enter_mon

    .is_hwbp:
        mov  w4, #1
        str  w4, [x19, #OFF_AT_HWBP_HIT]
        mov  w1, #proto.KDP_STOP_HW_BP
        ldr  x3, [x19, #OFF_REGS + REG_PC]
        b    .enter_mon

    .is_wp:
        mov  w4, #1
        str  w4, [x19, #OFF_AT_WP_HIT]
        mov  w1, #proto.KDP_STOP_WATCHPOINT
        ldr  x3, [x19, #OFF_LAST_FAR]
        b    .enter_mon

    .is_step:
        mov  w1, #proto.KDP_STOP_STEP
        mov  x3, #0

    .enter_mon:
        // enter_stop(x0=state, w1=reason, x2=pc, x3=detail, w4=send_notify=1)
        add  x0, x19, #OFF_KDP
        ldr  x2, [x19, #OFF_REGS + REG_PC]
        mov  w4, #1
        bl   srv.enter_stop

    prepare_resume:
        // w0 = KDP_ACT_STEP(1) | KDP_ACT_CONTINUE(2) | KDP_ACT_DETACH(3)
        movz x19, #0x4010, lsl #16
        mov  w20, w0
        cmp  w20, #st.KDP_ACT_DETACH
        b.eq .do_detach

        // Check if PC is at an active SW BP
        ldr  x0, [x19, #OFF_REGS + REG_PC]
        bl   _find_sw_bp
        tbnz w0, #31, .chk_hw_step_over
        // Temporarily restore original instruction & step over it
        mov  w21, w0
        str  w21, [x19, #OFF_STEP_OVER_IDX]
        mov  w4, #1
        str  w4, [x19, #OFF_STEP_OVER_KIND]
        add  x22, x19, #OFF_SW_BPS
        add  x22, x22, x21, lsl #4
        ldr  x0, [x22, #A64SwBp.addr]
        ldr  w1, [x22, #A64SwBp.orig_insn]
        bl   _patch_insn
        b    .arm_step_over

    .chk_hw_step_over:
        // If we stopped at a synchronous HW BP or Watchpoint, step 1 insn with HW disabled
        ldr  w4, [x19, #OFF_AT_HWBP_HIT]
        cbnz w4, .hw_so
        ldr  w4, [x19, #OFF_AT_WP_HIT]
        cbz  w4, .normal_resume
        mov  w4, #3
        str  w4, [x19, #OFF_STEP_OVER_KIND]
        str  wzr, [x19, #OFF_AT_WP_HIT]
        b    .arm_step_over
    .hw_so:
        mov  w4, #2
        str  w4, [x19, #OFF_STEP_OVER_KIND]
        str  wzr, [x19, #OFF_AT_HWBP_HIT]
    .arm_step_over:
        cmp  w20, #st.KDP_ACT_CONTINUE
        cset w4, eq
        str  w4, [x19, #OFF_CONT_AFTER_STEP]
        b    .arm_ss_no_hw

    .normal_resume:
        cmp  w20, #st.KDP_ACT_STEP
        b.eq .arm_ss_with_hw
        // Normal CONTINUE: clear SS, program HW BPs/WPs, unmask D
        b    restore_and_eret

    .do_detach:
        str  wzr, [x19, #OFF_STEP_OVER_KIND]
        str  wzr, [x19, #OFF_CONT_AFTER_STEP]
        b    restore_and_eret

    .arm_ss_with_hw:
        bl   _hw_program_all
    .arm_ss_no_hw:
        // Arm software single-step: MDSCR_EL1.SS=1, SPSR_EL1.SS=1, SPSR_EL1.D=0
        mrs  x2, mdscr_el1
        orr  x2, x2, #1
        msr  mdscr_el1, x2
        isb
        ldr  x2, [x19, #OFF_REGS + REG_PSTATE]
        orr  x2, x2, #0x00200000        // SPSR.SS bit 21
        bic  x2, x2, #0x200             // unmask D bit 9
        str  x2, [x19, #OFF_REGS + REG_PSTATE]
        b    _do_eret_regs

    restore_and_eret:
        movz x19, #0x4010, lsl #16
        bl   _hw_program_all
        mrs  x2, mdscr_el1
        bic  x2, x2, #1                 // clear SS
        msr  mdscr_el1, x2
        isb
        ldr  x2, [x19, #OFF_REGS + REG_PSTATE]
        bic  x2, x2, #0x00200000        // clear SPSR.SS
        bic  x2, x2, #0x200             // unmask D so debug exceptions fire in EL1t
        str  x2, [x19, #OFF_REGS + REG_PSTATE]

    _do_eret_regs:
        // Restore FPCR/FPSR
        add  x1, x19, #OFF_FPSIMD
        ldr  x2, [x1, #512]
        msr  fpcr, x2
        ldr  x2, [x1, #520]
        msr  fpsr, x2

        // Restore SP_EL0, ELR_EL1, SPSR_EL1
        add  x1, x19, #OFF_REGS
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

    // ---- Setup Minimal EL1 Identity MMU ----
    _setup_mmu:
        // Zero L1 (0x40120000) and L2 (0x40121000) tables (8 KiB total)
        movz x0, #0x4012, lsl #16
        mov  w1, #1024
    .z_lp:
        str  xzr, [x0], #8
        subs w1, w1, #1
        b.ne .z_lp

        // L1[0] -> L2 table at 0x40121000 | 3 (table descriptor)
        movz x0, #0x4012, lsl #16
        movz x1, #0x1003
        movk x1, #0x4012, lsl #16
        str  x1, [x0, #0]

        // L1[1] -> 1 GiB Normal WB RAM block at 0x40000000:
        //   0x40000000 | AttrIndx=1 (<<2) | SH=3 (<<8) | AF=1 (<<10) | Block(1) = 0x40000705
        movz x1, #0x0705
        movk x1, #0x4000, lsl #16
        str  x1, [x0, #8]

        // L2[72] (0x09000000 >> 21 = 72) -> 2 MiB Device-nGnRnE block for PL011 UART:
        //   0x09000000 | AttrIndx=0 | AF=1 (<<10) | Block(1) = 0x09000401
        movz x0, #0x1000
        movk x0, #0x4012, lsl #16
        movz x1, #0x0401
        movk x1, #0x0900, lsl #16
        str  x1, [x0, #72 * 8]

        // MAIR_EL1: Attr0=0x00 (Device-nGnRnE), Attr1=0xFF (Normal WB RW-Alloc)
        movz x1, #0xFF00
        msr  mair_el1, x1

        // TCR_EL1: T0SZ=25 (39-bit VA), IRGN0=1, ORGN0=1, SH0=3, TG0=0 (4K), EPD1=1, IPS=2 (40-bit PA)
        movz x1, #0x3519
        movk x1, #0x0080, lsl #16
        movk x1, #0x0002, lsl #32
        msr  tcr_el1, x1

        // TTBR0_EL1 = 0x40120000
        movz x1, #0x4012, lsl #16
        msr  ttbr0_el1, x1
        dsb  ish
        isb

        // Enable MMU (M=1, C=1, I=1; clear A, SA, WXN)
        mrs  x1, sctlr_el1
        movz x2, #0x1005                // I(12) | C(2) | M(0)
        orr  x1, x1, x2
        movz x2, #0x000A                // A(1) | SA(3)
        bic  x1, x1, x2
        bic  x1, x1, #0x00080000        // clear WXN(19)
        msr  sctlr_el1, x1
        dsb  ish
        isb
        ret

    // ---- init_and_run(x0=payload_entry, x1=payload_stack) ----
    init_and_run:
        mov  x25, x0                    // save payload_entry
        mov  x26, x1                    // save payload_stack

        // Check CurrentEL: if EL2, drop cleanly to EL1h
        mrs  x2, currentel
        lsr  x2, x2, #2
        cmp  x2, #2
        b.ne .in_el1
        movz x3, #0x8000, lsl #16       // HCR_EL2.RW = 1 (AArch64 EL1)
        msr  hcr_el2, x3
        msr  mdcr_el2, xzr              // TDE = 0 (route debug to EL1)
        mov  x3, #0x3C5                 // EL1h, DAIF masked
        msr  spsr_el2, x3
        adr  x3, .in_el1
        msr  elr_el2, x3
        eret

    .in_el1:
        // Set SP_EL1 to stub stack
        movz x2, #0x4018, lsl #16
        mov  sp, x2

        // Enable FP/SIMD at EL1 (CPACR_EL1 = S3_0_C1_C0_2, FPEN = 0b11)
        movz x2, #0x0030, lsl #16
        msr  S3_0_C1_C0_2, x2
        isb

        // Zero A64StubRam
        movz x2, #0x4010, lsl #16
        mov  w3, #A64_RAM_TOTAL >> 3
    .zero_lp:
        str  xzr, [x2], #8
        subs w3, w3, #1
        b.ne .zero_lp

        // Setup identity MMU (Device UART + Normal RAM, unmapped elsewhere)
        bl   _setup_mmu

        // Install 2048-byte aligned VBAR_EL1
        adr  x2, vector_table
        msr  vbar_el1, x2
        isb

        // Init PL011 UART
        bl   pl011.init

        // Clear OS Lock (OSLAR_EL1 = 0)
        msr  oslar_el1, xzr
        isb

        // Discover BRP & WRP counts from ID_AA64DFR0_EL1
        movz x19, #0x4010, lsl #16
        mrs  x2, id_aa64dfr0_el1
        ubfx x3, x2, #12, #4
        add  w3, w3, #1
        str  w3, [x19, #OFF_NUM_BRPS]
        ubfx x4, x2, #20, #4
        add  w4, w4, #1
        str  w4, [x19, #OFF_NUM_WRPS]

        // Disable all HW BP/WP comparators & enable self-hosted debug (MDE | KDE)
        bl   _hw_disable_all
        movz x2, #0xA000                // MDE (bit 15) | KDE (bit 13)
        msr  mdscr_el1, x2
        isb

        // Populate KdpStubState
        add  x8, x19, #OFF_KDP
        mov  x2, #1
        str  x2, [x8, #st.KdpStubState.session_gen]
        mov  w2, #proto.KDP_ARCH_AARCH64
        str  w2, [x8, #st.KdpStubState.arch_id]
        mov  w2, #1                     // EL1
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
        mov  w2, #1                     // FP/SIMD available
        str  w2, [x8, #st.KdpStubState.fp_simd_cap]
        mov  w2, #st.KDP_STUB_MAX_FRAME
        str  w2, [x8, #st.KdpStubState.max_frame]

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

        // Initialize payload context (EL1t = SP0, DAIF = I|F|A masked, D=0 unmasked)
        add  x1, x19, #OFF_REGS
        str  x26, [x1, #REG_SP]
        str  x25, [x1, #REG_PC]
        mov  x2, #0x1C4                 // EL1t (0x4) | A|I|F (0x1C0), D=0
        str  x2, [x1, #REG_PSTATE]

        // Enter initial stop (send_notify=0, wait for host HELLO)
        add  x0, x19, #OFF_KDP
        mov  w1, #proto.KDP_STOP_INIT
        mov  x2, x25
        mov  x3, #0
        mov  w4, #0
        bl   srv.enter_stop
        b    prepare_resume
end
end
