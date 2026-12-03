// tools/defogger/arch/gpu/ir3/types.asm — Layer 0: Adreno A7xx ir3 decoder types & constants
// Dependencies: none (0 bytes emitted on import)
// Host ISA: freestanding x86-64 (SysV AMD64 ABI)

// ---- Decode Status Codes ----
IR3_OK            = 0
IR3_ERR_TRUNCATED = 1    // avail < 8 bytes
IR3_ERR_UNKNOWN   = 2    // Unallocated / unrecognized opcode
IR3_ERR_INVALID   = 3    // Architecturally invalid encoding
IR3_ERR_BAD_CTX   = 4    // Null ctx, insn, or bytes

// ---- Format Syntax Modes ----
IR3_SYNTAX_MESA   = 0    // Mesa ir3-disasm syntax

// ---- Fixed Instruction Length ----
IR3_INSN_LEN      = 8
IR3_MAX_OPERANDS  = 5

// ---- Control-Flow Classes (Ir3Insn.cf_class) ----
IR3_CF_NONE       = 0
IR3_CF_BRANCH     = 1    // br (conditional predicate branch)
IR3_CF_JUMP       = 2    // jump (unconditional relative jump)
IR3_CF_CALL       = 3    // call
IR3_CF_RET        = 4    // ret
IR3_CF_KILL       = 5    // kill
IR3_CF_END        = 6    // end
IR3_CF_BARRIER    = 7    // bar / fence

// ---- Memory Access Classes (Ir3Insn.mem_class) ----
IR3_MEM_NONE      = 0
IR3_MEM_GLOBAL    = 1    // ldg / stg / atomic.g.*
IR3_MEM_LOCAL     = 2    // ldl / stl / atomic.l.*
IR3_MEM_PRIVATE   = 3    // ldp / stp
IR3_MEM_CONST     = 4    // ldc
IR3_MEM_TEX       = 5    // cat5 sam/isam/gather4/...
IR3_MEM_GENERIC   = 6    // g2l / l2g / ldgb / stgb

// ---- Memory RW Flags ----
IR3_ACC_NONE      = 0
IR3_ACC_READ      = 1
IR3_ACC_WRITE     = 2
IR3_ACC_ATOMIC    = 4

// ---- Instruction Flags (Ir3Insn.flags) ----
IR3F_SY           = 0x0001   // (sy) sync long
IR3F_SS           = 0x0002   // (ss) sync short
IR3F_JP           = 0x0004   // (jp) join point
IR3F_UL           = 0x0008   // (ul) unlock
IR3F_EI           = 0x0010   // (ei) end of interpolation
IR3F_EQ           = 0x0020   // (eq)
IR3F_SAT          = 0x0040   // (sat)
IR3F_FULL         = 0x0080   // Full 32-bit (vs half 16-bit)
IR3F_HAS_TARGET   = 0x0100   // Resolved branch_target valid
IR3F_ROUND_EVEN   = 0x0200   // Cat1 cov round-to-even

// ---- Operand Kinds (Ir3Operand.kind) ----
IOP_NONE          = 0
IOP_REG           = 1        // rN.c, hrN.c, cN.c, hcN.c, p0.c, a0.x
IOP_IMM           = 2        // Immediate integer (imm)
IOP_REL           = 3        // Branch relative offset (imm = signed insn delta)
IOP_MEM           = 4        // g[rN.c+off], l[rN.c+off], p[rN.c+off]
IOP_TEX           = 5        // t#N
IOP_SAMP          = 6        // s#N
IOP_REG_REL       = 7        // r<a0.x + N> or c<a0.x + N>

// ---- Register Files (Ir3Operand.reg_file) ----
IRF_R             = 0        // Full 32-bit GPR (r0.x .. r63.w)
IRF_HR            = 1        // Half 16-bit GPR (hr0.x .. hr63.w)
IRF_C             = 2        // Full 32-bit Const (c0.x .. c511.w)
IRF_HC            = 3        // Half 16-bit Const (hc0.x .. hc511.w)
IRF_P             = 4        // Predicate (p0.x .. p0.w)
IRF_A             = 5        // Address register (a0.x, a1.x)

// ---- Operand Modifiers (Ir3Operand.mods) ----
IMOD_NEG          = 0x01     // (neg)
IMOD_ABS          = 0x02     // (abs)
IMOD_INV          = 0x04     // ! (predicate invert)
IMOD_LAST         = 0x08     // (last)

// ---- ir3 Data Types (0..7) ----
IR3_T_F16         = 0
IR3_T_F32         = 1
IR3_T_U16         = 2
IR3_T_U32         = 3
IR3_T_S16         = 4
IR3_T_S32         = 5
IR3_T_U8          = 6
IR3_T_S8          = 7

// ---- Decode Context (32 bytes) ----
struct Ir3DecodeCtx
    bytes:   u64
    avail:   u64
    address: u64
    gen:     u32          // 700 = Adreno A7xx
    flags:   u32
end
assert Ir3DecodeCtx.SIZE == 32

// ---- Decoded Operand (24 bytes) ----
struct Ir3Operand
    kind:      u8
    reg_file:  u8
    reg_id:    u16        // linear component index (reg = id >> 2, comp = id & 3)
    mods:      u8
    mem_space: u8         // 0='g', 1='l', 2='p'
    _pad0:     u16
    imm:       i64        // immediate / branch delta / mem offset
    extra:     u64
end
assert Ir3Operand.SIZE == 24

// ---- Decoded Instruction (192 bytes) ----
struct Ir3Insn
    status:        u8     // 0
    length:        u8     // 1 (8)
    category:      u8     // 2 (0..7)
    opc:           u8     // 3
    op_count:      u8     // 4 (0..5)
    cf_class:      u8     // 5
    mem_class:     u8     // 6
    mem_rw:        u8     // 7
    flags:         u16    // 8 (IR3F_*)
    rpt:           u8     // 10 (0..7)
    nop:           u8     // 11 (0..7)
    cond:          u8     // 12 (0..7)
    src_type:      u8     // 13 (0..7)
    dst_type:      u8     // 14 (0..7)
    wrmask:        u8     // 15 (cat5 xyzw mask / cat7 glrw scope)
    raw:           u64    // 16
    address:       u64    // 24
    branch_target: u64    // 32
    mnemonic:      u16    // 40
    extra:         u16    // 42 (mem size / etc.)
    _pad0:         u32    // 44
    _pad1:         u64    // 48
    _pad2:         u64    // 56
    ops:           Ir3Operand[5] // 64..184 (5 * 24 = 120 bytes)
    _pad3:         u64    // 184..192
end
assert Ir3Insn.SIZE == 192
