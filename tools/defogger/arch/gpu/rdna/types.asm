// tools/defogger/arch/gpu/rdna/types.asm — Layer 0: AMD RDNA2 (GFX10.3) & RDNA3 (GFX11) decoder types & constants
// Dependencies: none (0 bytes emitted on import)
// Host ISA: freestanding x86-64 (SysV AMD64 ABI)

// ---- Decode Status Codes ----
RDNA_OK            = 0
RDNA_ERR_TRUNCATED = 1   // Input buffer ended before instruction completed
RDNA_ERR_UNKNOWN   = 2   // Unallocated or unsupported opcode (never guesses)
RDNA_ERR_INVALID   = 3   // Architecturally invalid encoding
RDNA_ERR_BAD_CTX   = 4   // Null ctx, insn, bytes, or unsupported arch

// ---- Target Architectures (RdnaDecodeCtx.arch) ----
RDNA_ARCH_GFX1030  = 1030
RDNA_ARCH_GFX1032  = 1032
RDNA_ARCH_GFX1036  = 1036
RDNA_ARCH_GFX1100  = 1100

// ---- Context Flags (RdnaDecodeCtx.flags) ----
RDNA_FLAG_WAVE64   = 1   // 0 = Wave32 (default), 1 = Wave64

// ---- Format Syntax Modes ----
RDNA_SYNTAX_LLVM   = 0   // llvm-objdump / AMDGPU syntax

// ---- Encoding Classes (RdnaInsn.enc) ----
RENC_NONE    = 0
RENC_SOP1    = 1
RENC_SOP2    = 2
RENC_SOPK    = 3
RENC_SOPC    = 4
RENC_SOPP    = 5
RENC_SMEM    = 6
RENC_VOP1    = 7
RENC_VOP2    = 8
RENC_VOPC    = 9
RENC_VOP3    = 10
RENC_VOP3P   = 11
RENC_VOP3SD  = 12
RENC_VOPD    = 13
RENC_VINTRP  = 14        // GFX10 legacy 32-bit v_interp_*
RENC_VINTERP = 15        // GFX11 64-bit v_interp_*
RENC_LDSDIR  = 16        // GFX11 32-bit lds_param_load / lds_direct_load
RENC_DS      = 17
RENC_FLAT    = 18
RENC_GLOBAL  = 19
RENC_SCRATCH = 20
RENC_MUBUF   = 21
RENC_MTBUF   = 22
RENC_MIMG    = 23
RENC_EXP     = 24

// ---- Control-Flow Classes (RdnaInsn.cf_class) ----
RCF_NONE     = 0
RCF_BRANCH   = 1         // s_branch
RCF_CBRANCH  = 2         // s_cbranch_*
RCF_SETPC    = 3         // s_setpc_b64
RCF_SWAPPC   = 4         // s_swappc_b64
RCF_CALL     = 5         // s_call_b64
RCF_ENDPGM   = 6         // s_endpgm, s_endpgm_saved, s_endpgm_ordered_ps_done
RCF_TRAP     = 7         // s_trap, s_rfe_b64, s_rfe_restore_b64
RCF_BARRIER  = 8         // s_barrier
RCF_WAITCNT  = 9         // s_waitcnt, s_waitcnt_*
RCF_SENDMSG  = 10        // s_sendmsg, s_sendmsghalt

// ---- Memory Access Classes (RdnaInsn.mem_class) ----
RMEM_NONE    = 0
RMEM_SMEM    = 1
RMEM_DS      = 2
RMEM_FLAT    = 3
RMEM_GLOBAL  = 4
RMEM_SCRATCH = 5
RMEM_MUBUF   = 6
RMEM_MTBUF   = 7
RMEM_MIMG    = 8
RMEM_EXP     = 9
RMEM_LDSDIR  = 10

// ---- Memory Read/Write Flags (RdnaInsn.mem_rw) ----
RACC_NONE    = 0
RACC_READ    = 1
RACC_WRITE   = 2
RACC_ATOMIC  = 4

// ---- Waitcnt Counter Bitmask (RdnaInsn.wait_counters) ----
// For memory/export instructions: counters incremented by issuing this instruction.
// For waitcnt instructions (RIF_WAIT_OP set): counters waited on by this instruction.
RCNT_VM      = 1         // vmcnt (vector memory loads / sample / atomic with return)
RCNT_LGKM    = 2         // lgkmcnt (LDS/GDS/SMEM/message/flat)
RCNT_EXP     = 4         // expcnt (export / GDS / v_interp)
RCNT_VS      = 8         // vscnt (vector memory stores / store-only atomics)
RWAIT_NONE   = 0xFF      // Sentinel for wait_vm/wait_lgkm/wait_exp/wait_vs when not waited

// ---- Instruction Flags (RdnaInsn.insn_flags) ----
RIF_HAS_LITERAL = 0x0001
RIF_DPP16       = 0x0002
RIF_DPP8        = 0x0004
RIF_SDWA        = 0x0008
RIF_CLAMP       = 0x0010
RIF_OMOD_SHIFT  = 5      // bits 6:5 = omod (0=none, 1=mul:2, 2=mul:4, 3=div:2)
RIF_GLC         = 0x0080
RIF_SLC         = 0x0100
RIF_DLC         = 0x0200
RIF_WAVE64      = 0x0400
RIF_HAS_TARGET  = 0x0800
RIF_NSA         = 0x1000
RIF_WAIT_OP     = 0x2000 // Instruction is a waitcnt/depctr wait operation
RIF_EXP_DONE    = 0x4000
RIF_EXP_COMPR   = 0x8000

// ---- Operand Kinds (RdnaOperand.kind) ----
ROP_NONE      = 0
ROP_SGPR      = 1        // Scalar register sN or s[N:M]
ROP_VGPR      = 2        // Vector register vN or v[N:M]
ROP_SPECIAL   = 3        // Named special register (vcc_lo, exec_lo, m0, null, scc, ttmpN, etc.)
ROP_IMM_INT   = 4        // Inline integer constant or immediate
ROP_IMM_FLOAT = 5        // Inline FP constant (reg_id = 0xF0..0xF8)
ROP_LITERAL   = 6        // 32-bit literal constant
ROP_OFF       = 7        // `off` sentinel (e.g. saddr=off, vaddr=off, exp off)
ROP_ATTR      = 8        // LDS/interp attribute attrN.x/y/z/w
ROP_REL       = 9        // PC-relative branch target (imm = signed simm16)
ROP_SIMM      = 10       // Signed/unsigned 16-bit immediate (SOPK / SOPP)
ROP_EXP_TGT   = 11       // EXP target (mrt0..7, mrtz, null, pos0..4, param0..31)

// ---- Operand Register Classes (RdnaOperand.reg_class) ----
RRC_NONE      = 0
RRC_SGPR      = 1
RRC_VGPR      = 2
RRC_VCC       = 3
RRC_EXEC      = 4
RRC_M0        = 5
RRC_TTMP      = 6
RRC_NULL      = 7
RRC_SPECIAL   = 8

// ---- Operand Modifiers (RdnaOperand.mods) ----
RMOD_ABS      = 0x01
RMOD_NEG      = 0x02
RMOD_SEXT     = 0x04
RMOD_HI16     = 0x08     // .h (16-bit high half on GFX11 True16 / VOP3 op_sel)
RMOD_LO16     = 0x10     // .l (16-bit low half on GFX11 True16)

// ---- Operand Descriptor Table Entry (4 bytes in tables.asm) ----
// desc = (mnem_id: u16) | (op_shape: u8 << 16) | (meta_flags: u8 << 24)
// meta_flags:
//   bits 3:0 = cf_class (0..10) or mem_rw (for mem ops)
//   bits 7:4 = extra flags (bit 4: dst64, bit 5: src64, bit 6: has_lit32, bit 7: sd_carry)
RDF_DST64     = 0x10
RDF_SRC64     = 0x20
RDF_LIT32     = 0x40
RDF_VOP3SD    = 0x80

// ---- Maximum Operands ----
RDNA_MAX_OPERANDS = 6

// ---- Decode Context (32 bytes) ----
struct RdnaDecodeCtx
    bytes:   u64          // Pointer to instruction byte stream
    avail:   u64          // Remaining bytes available
    address: u64          // Virtual byte address of this instruction
    arch:    u32          // RDNA_ARCH_GFX1030/1032/1036/1100
    flags:   u32          // RDNA_FLAG_WAVE64 (0 = Wave32)
end
assert RdnaDecodeCtx.SIZE == 32

// ---- Decoded Operand (24 bytes) ----
struct RdnaOperand
    kind:      u8
    reg_class: u8
    reg_id:    u16
    count:     u8         // Register count (1, 2, 3, 4, 8, 16)
    mods:      u8         // RMOD_*
    width:     u8         // Bit width (16, 32, 64, ...)
    flags:     u8
    imm:       u64
    extra:     u64
end
assert RdnaOperand.SIZE == 24

// ---- Decoded Instruction (256 bytes) ----
struct RdnaInsn
    status:        u8     // 0: RDNA_OK or RDNA_ERR_*
    length:        u8     // 1: byte length (4, 8, 12, 16, 20)
    enc:           u8     // 2: RENC_*
    op_count:      u8     // 3: 0..6
    cf_class:      u8     // 4: RCF_*
    mem_class:     u8     // 5: RMEM_*
    mem_rw:        u8     // 6: RACC_*
    wait_counters: u8     // 7: RCNT_* bitmask
    opcode:        u16    // 8: raw opcode within encoding
    mnemonic:      u16    // 10: mnemonic ID into tbl_mnem_off
    mnemonic2:     u16    // 12: second mnemonic ID (VOPD OpY)
    insn_flags:    u16    // 14: RIF_*
    wait_vm:       u8     // 16: vmcnt target or RWAIT_NONE
    wait_lgkm:     u8     // 17: lgkmcnt target or RWAIT_NONE
    wait_exp:      u8     // 18: expcnt target or RWAIT_NONE
    wait_vs:       u8     // 19: vscnt target or RWAIT_NONE
    arch:          u32    // 20: target arch from ctx
    raw0:          u32    // 24
    raw1:          u32    // 28
    raw2:          u32    // 32
    raw3:          u32    // 36
    address:       u64    // 40
    branch_target: u64    // 48
    mod_extra:     u64    // 56: packed encoding-specific modifiers (offsets, dmask, dim, dpp, sdwa, etc.)
    mod_extra2:    u64    // 64: secondary packed modifiers (VOPD OpY operands / NSA vaddrs)
    raw4:          u32    // 72: 5th dword (GFX10 MIMG NSA nsize=3)
    _pad0_hi:      u32    // 76
    _pad1:         u64    // 80
    _pad2:         u64    // 88
    _pad3:         u64    // 96
    _pad4:         u64    // 104
    ops:           RdnaOperand[6] // 112..256 (6 * 24 = 144 bytes)
end
assert RdnaInsn.SIZE == 256
