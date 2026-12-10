// tools/defogger/arch/a64/types.asm — Layer 0: Native AArch64 (A64) decoder types & constants
// Dependencies: none (0 bytes emitted on import)
// Host ISA: freestanding x86-64 (SysV AMD64 ABI)

// ---- Decode Status Codes ----
A64_OK            = 0
A64_ERR_TRUNCATED = 1   // Input buffer has fewer than 4 bytes
A64_ERR_UNKNOWN   = 2   // Unallocated / unrecognized encoding (never guesses)
A64_ERR_RESERVED  = 3   // Architecturally reserved encoding space (distinguished from unallocated)
A64_ERR_BAD_CTX   = 4   // Invalid decode context (null ctx, insn, or bytes)

// ---- Format Syntax Modes ----
A64_SYNTAX_LLVM   = 0   // llvm-objdump / Sapphire AArch64 syntax

// ---- Fixed Instruction Length & Max Operands ----
A64_INSN_LEN      = 4
A64_MAX_OPERANDS = 6

// ---- Control-Flow Classes (A64Insn.cf_class) ----
CF_NONE  = 0
CF_B     = 1            // Unconditional direct branch (b)
CF_BL    = 2            // Direct branch with link (bl)
CF_BCOND = 3            // Conditional direct branch (b.<cond>, bc.<cond>)
CF_CBZ   = 4            // Compare and branch on zero/nonzero (cbz, cbnz)
CF_TBZ   = 5            // Test bit and branch on zero/nonzero (tbz, tbnz)
CF_BR    = 6            // Unconditional indirect branch (br, braa, brab, braaz, brabz)
CF_BLR   = 7            // Indirect branch with link (blr, blraa, blrab, blraaz, blrabz)
CF_RET   = 8            // Return (ret, retaa, retab)
CF_ERET  = 9            // Exception return (eret, eretaa, eretab)
CF_SVC   = 10           // Supervisor call (svc)
CF_HVC   = 11           // Hypervisor call (hvc)
CF_SMC   = 12           // Secure monitor call (smc)
CF_BRK   = 13           // Breakpoint trap (brk)
CF_HLT   = 14           // Halt / external debug trap (hlt)
CF_UDF   = 15           // Permanently undefined trap (udf)
CF_DRPS  = 16           // Debug restore process state (drps)
CF_DCPS  = 17           // Debug change PE state (dcps1/2/3)

// ---- Operand Kinds (A64Operand.kind) ----
OP_NONE    = 0
OP_REG     = 1          // Register (X/W/SP/ZR, B/H/S/D/Q, V.arr, V.el[lane], Z.el, P/z/m)
OP_IMM     = 2          // Integer immediate (optional shift)
OP_FPIMM   = 3          // Floating-point 8-bit immediate (or #0.0)
OP_MEM     = 4          // Memory operand ([base{, #off}], pre/post-index, reg-offset, literal)
OP_REL     = 5          // PC-relative branch/ADR target (imm = resolved 64-bit address)
OP_COND    = 6          // Condition code (imm = 0..15)
OP_SYSREG  = 7          // System register (sysreg_id = (op0<<14)|(op1<<11)|(crn<<7)|(crm<<3)|op2)
OP_BARRIER = 8          // Barrier option (imm = 0..15)
OP_PRFOP   = 9          // Prefetch operation (imm = 0..31)
OP_PSTATE  = 10         // PSTATE field (sysreg_id = pstate field id)
OP_VLIST   = 11         // Vector register list ({ vN.arr, ... } or { vN.el }[lane])
OP_SYSOP   = 12         // SYS alias operation name (sysreg_id = sysop table index)
OP_BTI     = 13         // BTI target (imm = 0=none, 1=c, 2=j, 3=jc)
OP_CR      = 14         // Coprocessor / system register number c0..c15 (imm = 0..15)
OP_ZA_SLICE= 15         // SME ZA tile slice ({za<t><h|v>.<T>[w<rv>, <off>]})
OP_P_IDX   = 16         // SVE/SME indexed predicate: p<reg_id>.<arr>[w<lane+12>, <imm>]
OP_VLX     = 17         // SME2/SVE2.1 predicate-as-counter count: vlx2 (imm=2) / vlx4 (imm=4)
OP_PATTERN = 18         // SVE predicate pattern (pow2/vl1..vl256/mul4/mul3/all or #N)
OP_MUL_IMM = 19         // SVE "mul #0xN" operand for cnt/inc/dec

// ---- Register Classes (A64Operand.reg_class) ----
RC_NONE = 0
RC_X    = 1             // 64-bit GP: x0..x30, xzr (31)
RC_W    = 2             // 32-bit GP: w0..w30, wzr (31)
RC_XSP  = 3             // 64-bit GP: x0..x30, sp (31)
RC_WSP  = 4             // 32-bit GP: w0..w30, wsp (31)
RC_B    = 5             // 8-bit FP/SIMD scalar b0..b31
RC_H    = 6             // 16-bit FP/SIMD scalar h0..h31
RC_S    = 7             // 32-bit FP/SIMD scalar s0..s31
RC_D    = 8             // 64-bit FP/SIMD scalar d0..d31
RC_Q    = 9             // 128-bit FP/SIMD scalar q0..q31
RC_V    = 10            // 128-bit AdvSIMD vector v0..v31 (with arr & optional lane)
RC_Z    = 11            // SVE scalable vector z0..z31 (with arr)
RC_P    = 12            // SVE predicate p0..p15 (with optional /z or /m in arr)
RC_ZA   = 13            // SME ZA tile za0..za15 (with arr .b/.h/.s/.d/.q)
RC_PN   = 14            // SME2/SVE2.1 predicate-as-counter pn0..pn15
RC_ZT0  = 15            // SME2 lookup table register zt0

// ---- Vector Arrangements & Predicate Qualifiers (A64Operand.arr) ----
ARR_NONE = 0
ARR_8B   = 1
ARR_16B  = 2
ARR_4H   = 3
ARR_8H   = 4
ARR_2S   = 5
ARR_4S   = 6
ARR_1D   = 7
ARR_2D   = 8
ARR_1Q   = 9
ARR_B    = 10           // .b (element lane or SVE .b)
ARR_H    = 11           // .h
ARR_S    = 12           // .s
ARR_D    = 13           // .d
ARR_Q    = 14           // .q (SVE)
ARR_P_Z  = 15           // /z (SVE zeroing predicate)
ARR_P_M  = 16           // /m (SVE merging predicate)
ARR_4B   = 17           // .4b (DotProd / I8MM indexed element)
ARR_2B   = 18           // .2b (FP8 FDOT indexed element)
ARR_2H   = 19           // .2h (BFDOT / FDOT indexed element)

// ---- Shift / Extend Types (A64Operand.shift_type) ----
SH_NONE = 0
SH_LSL  = 1
SH_LSR  = 2
SH_ASR  = 3
SH_ROR  = 4
SH_MSL  = 5
SH_UXTB = 6
SH_UXTH = 7
SH_UXTW = 8
SH_UXTX = 9
SH_SXTB = 10
SH_SXTH = 11
SH_SXTW = 12
SH_SXTX = 13

// ---- Register Sentinels ----
REG_NONE = 0xFF
LANE_NONE = 0xFF
SH_OMIT   = 0xFF        // Shift amount omitted (e.g. uxtw with implicit 0)
CC_NONE   = 0xFF

// ---- Memory Addressing Modes (A64Operand.mem_mode) ----
MEM_OFFSET  = 0         // [Xn{, #imm}]
MEM_PRE     = 1         // [Xn, #imm]!
MEM_POST    = 2         // [Xn], #imm  or  [Xn], Xm (when MEMF_POST_REG set)
MEM_REG     = 3         // [Xn, Xm/Wm{, ext {#sh}}]
MEM_LITERAL = 4         // PC-relative literal (imm = resolved target address)

// ---- Memory Operand Flags (A64Operand.mem_flags) ----
MEMF_IDX_32   = 0x01    // Index register is W (32-bit)
MEMF_HAS_IMM  = 0x02    // Explicit immediate offset present
MEMF_EXT_SH   = 0x04    // Print shift amount on extend/lsl
MEMF_POST_REG = 0x08    // Post-index by register [Xn], Xm
MEMF_SVE_IDX  = 0x10    // SVE vector index [Xn, Zm.s/d{, ext #sh}]
MEMF_SVE_BASE = 0x20    // SVE vector base [Zn.s/d{, #imm}] or [Zn.s/d, Xm]

// ---- Operand Formatting / Semantic Flags (A64Operand.flags) ----
OPF_HEX       = 0x0001  // Format immediate in hex (#0x...)
OPF_DEC       = 0x0002  // Format immediate in decimal (#N)
OPF_SIGNED    = 0x0004  // Immediate is signed
OPF_FP_ZERO   = 0x0008  // FP immediate is #0.0 (not 8-bit encoded float)
OPF_VLIST_EL  = 0x0010  // Vector list with element index: { v0.b, v1.b }[lane]
OPF_NO_HASH   = 0x0020  // Omit '#' prefix on immediate
OPF_SYSREG_W  = 0x0040  // System register is written (MSR/MSRR)
OPF_RPRFM     = 0x0080  // OP_PRFOP uses 6-bit RPRFM hint encoding (0..63)
OPF_SYSREG_LO = 0x0100  // System register op0 is 0 or 1 (generic s0_/s1_)
OPF_BANG      = 0x0200  // Print trailing '!' on register operand (MOPS)
OPF_MUL_VL    = 0x0400  // Print ", mul vl" after memory immediate offset (SVE)
OPF_VLIST_RANGE  = 0x0800 // Print "{ zN.t - zM.t }" range when count >= 3
OPF_VLIST_STRIDE = 0x1000 // Strided register list (stride in aux: 4 or 8)
OPF_SVE_PRF      = 0x2000 // SVE 4-bit prfop (0..5=pld, 8..13=pst, else #0xN)

// ---- Access Bitmask (A64Insn.mem_rw / A64Operand.access) ----
ACC_NONE  = 0
ACC_READ  = 1
ACC_WRITE = 2
ACC_RW    = 3

// ---- Memory Attributes (A64Insn.mem_attr) ----
MA_PAIR    = 0x01       // Pair load/store (ldp/stp/ldnp/stnp/ldpsw/casp)
MA_EXCL    = 0x02       // Exclusive (ldxr/stxr/ldxp/stxp/ldaxr/stlxr/...)
MA_ACQ     = 0x04       // Acquire / acquire-PC (ldar/ldaxr/ldapr/cas*a/ld*a)
MA_REL     = 0x08       // Release (stlr/stlxr/cas*l/ld*l/st*l)
MA_ATOMIC  = 0x10       // LSE atomic (cas/swp/ldadd/ldclr/ldeor/ldset/ldsmax/ldsmin/ldumax/ldumin)
MA_NONTEMP = 0x20       // Non-temporal (ldnp/stnp)
MA_UNPRIV  = 0x40       // Unprivileged (ldtr/sttr)
MA_TAG     = 0x80       // MTE memory tag access (stg/ldg/stgp/st2g/...)

// ---- Instruction Flags (A64Insn.insn_flags) ----
IF_HAS_TARGET = 0x0001  // branch_target holds resolved PC-relative target
IF_SETS_FLAGS = 0x0002  // Modifies NZCV condition flags
IF_READS_FLAGS= 0x0004  // Reads NZCV condition flags
IF_COND_SUFFIX= 0x0008  // Format mnemonic with .<cond> suffix (b.eq, bc.eq)
IF_SVE        = 0x0010  // SVE / SVE2 instruction

// ---- Architecture Feature Bitmask (A64Insn.feature, u64) ----
FEAT_BASE    = 0x0000000000000000
FEAT_FP      = 0x0000000000000001
FEAT_ASIMD   = 0x0000000000000002
FEAT_LSE     = 0x0000000000000004
FEAT_PAUTH   = 0x0000000000000008
FEAT_BTI     = 0x0000000000000010
FEAT_MTE     = 0x0000000000000020
FEAT_AES     = 0x0000000000000040
FEAT_SHA1    = 0x0000000000000080
FEAT_SHA2    = 0x0000000000000100
FEAT_SHA3    = 0x0000000000000200
FEAT_SM3     = 0x0000000000000400
FEAT_SM4     = 0x0000000000000800
FEAT_DOTPROD = 0x0000000000001000
FEAT_FP16    = 0x0000000000002000
FEAT_BF16    = 0x0000000000004000
FEAT_I8MM    = 0x0000000000008000
FEAT_SVE     = 0x0000000000010000
FEAT_SVE2    = 0x0000000000020000
FEAT_SME     = 0x0000000000040000
FEAT_CRC32   = 0x0000000000080000
FEAT_RCPC    = 0x0000000000100000
FEAT_RCPC2   = 0x0000000000200000
FEAT_JSCVT   = 0x0000000000400000
FEAT_FCMA    = 0x0000000000800000
FEAT_FRINTTS = 0x0000000001000000
FEAT_FLAGM   = 0x0000000002000000
FEAT_FLAGM2  = 0x0000000004000000
FEAT_RDM     = 0x0000000008000000
FEAT_SB      = 0x0000000010000000
FEAT_LOR     = 0x0000000020000000
FEAT_HBC     = 0x0000000040000000
FEAT_CSSC    = 0x0000000080000000
FEAT_MOPS    = 0x0000000100000000
FEAT_RPRFM   = 0x0000000200000000
FEAT_CPA     = 0x0000000400000000
FEAT_CMPBR   = 0x0000000800000000
FEAT_LSUI    = 0x0000001000000000
FEAT_LSFE    = 0x0000002000000000
FEAT_LUT     = 0x0000004000000000
FEAT_GCS     = 0x0000008000000000
FEAT_THE     = 0x0000010000000000
FEAT_D128    = 0x0000020000000000
FEAT_RCPC3   = 0x0000040000000000
FEAT_SME2    = 0x0000080000000000
FEAT_FP8     = 0x0000100000000000
FEAT_FAMINMAX= 0x0000200000000000

// ---- Input Context Structure (32 bytes) ----
struct A64DecodeCtx
    bytes:    u64       // Pointer to instruction byte buffer (little-endian 32-bit word)
    avail:    u64       // Number of readable bytes at bytes
    address:  u64       // Virtual address (PC) of instruction
    features: u64       // Allowed feature bitmask (0 = allow all)
end
assert A64DecodeCtx.SIZE == 32
assert A64DecodeCtx.bytes == 0
assert A64DecodeCtx.avail == 8
assert A64DecodeCtx.address == 16
assert A64DecodeCtx.features == 24

// ---- Structured Operand (32 bytes) ----
struct A64Operand
    kind:       u8      // OP_NONE..OP_CR
    reg_class:  u8      // RC_NONE..RC_P
    reg_id:     u8      // Register number (0..31)
    arr:        u8      // ARR_NONE..ARR_P_M
    lane:       u8      // Element lane (0..15), vlist count (1..4), or LANE_NONE (0xFF)
    shift_type: u8      // SH_NONE..SH_SXTX
    shift_amt:  u8      // Shift amount (0..63) or SH_OMIT (0xFF)
    access:     u8      // ACC_NONE..ACC_RW
    mem_base:   u8      // Memory base GP reg (0..31, 31=SP) or REG_NONE (0xFF)
    mem_index:  u8      // Memory index reg (0..31) or REG_NONE (0xFF)
    mem_mode:   u8      // MEM_OFFSET..MEM_LITERAL
    mem_flags:  u8      // MEMF_* bitmask
    sysreg_id:  u16     // Encoded sysreg (15-bit), PSTATE field id, or sysop index
    flags:      u16     // OPF_* bitmask
    imm:        i64     // Immediate, signed mem offset, or resolved PC-relative target
    aux:        u64     // Auxiliary value (e.g. 64-bit bitmask imm, vlist lane)
end
assert A64Operand.SIZE == 32
assert A64Operand.kind == 0
assert A64Operand.mem_base == 8
assert A64Operand.sysreg_id == 12
assert A64Operand.flags == 14
assert A64Operand.imm == 16
assert A64Operand.aux == 24

// ---- Decoded Instruction Structure (256 bytes) ----
struct A64Insn
    status:        u8   // A64_OK or A64_ERR_*
    length:        u8   // 4 on A64_OK (or UNKNOWN/RESERVED when avail>=4); 0 on TRUNCATED/BAD_CTX
    op_count:      u8   // Number of explicit operands (0..5)
    cf_class:      u8   // CF_*
    cc:            u8   // Condition code (0..15) or CC_NONE (0xFF)
    mem_size:      u8   // Total memory access size in bytes (0 if none)
    mem_rw:        u8   // ACC_* for memory access
    mem_attr:      u8   // MA_* bitmask
    raw:           u32  // Raw 32-bit instruction word
    mnemonic:      u16  // Mnemonic ID (0 = none/unknown)
    insn_flags:    u16  // IF_* bitmask
    feature:       u64  // FEAT_* bitmask
    address:       u64  // Instruction PC (from ctx.address)
    branch_target: u64  // Resolved target address (valid if IF_HAS_TARGET set)
    pad0:          u64
    pad1:          u64
    pad2:          u64  // Align operands to offset 64
    operands:      u8[192] // 6 * A64Operand (offsets 64, 96, 128, 160, 192, 224)
end
assert A64Insn.SIZE == 256
assert A64Insn.raw == 8
assert A64Insn.mnemonic == 12
assert A64Insn.insn_flags == 14
assert A64Insn.feature == 16
assert A64Insn.address == 24
assert A64Insn.branch_target == 32
assert A64Insn.operands == 64
