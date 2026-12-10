// tools/defogger/arch/x86/types.asm — Layer 0: Native x86 16/32/64 decoder types & constants
// Dependencies: none (0 bytes emitted on import)
// Target: freestanding x86-64 (SysV AMD64 ABI)

// ---- Decode Status Codes ----
X86_OK            = 0
X86_ERR_TRUNCATED = 1   // Input buffer ended before instruction completed
X86_ERR_UNKNOWN   = 2   // Unrecognized or unsupported encoding (never guesses)
X86_ERR_INVALID   = 3   // Architecturally invalid encoding (e.g. >15B, bad mode/ModRM/VEX/EVEX)
X86_ERR_BAD_CTX   = 4   // Invalid decode context (null pointer or mode not 16/32/64)

// ---- Format Syntax Modes ----
X86_SYNTAX_INTEL  = 0   // Intel / Sapphire disassembler syntax

// ---- Maximum Instruction Length & Operands ----
X86_MAX_INSN_LEN  = 15
X86_MAX_OPERANDS  = 4

// ---- Control-Flow Classes (X86Insn.cf_class) ----
CF_NONE    = 0
CF_JMP     = 1          // Unconditional jump (direct/indirect/far)
CF_JCC     = 2          // Conditional jump
CF_CALL    = 3          // Call (direct/indirect/far)
CF_RET     = 4          // Return (ret, retf)
CF_SYSCALL = 5          // syscall, sysret, sysenter, sysexit
CF_INT     = 6          // Software interrupt (int imm8)
CF_IRET    = 7          // Interrupt return (iret/iretd/iretq)
CF_TRAP    = 8          // Trap / fault (int3, int1/icebp, into, ud2, hlt)
CF_LOOP    = 9          // Loop / jcxz / jecxz / jrcxz

// ---- Opcode Maps (X86Insn.opcode_map) ----
MAP_1B      = 0         // Primary 1-byte opcode map
MAP_0F      = 1         // 2-byte 0F escape map
MAP_0F38    = 2         // 3-byte 0F 38 escape map
MAP_0F3A    = 3         // 3-byte 0F 3A escape map
MAP_3DNOW   = 4         // 3DNow! 0F 0F suffix-opcode map
MAP_EVEX_M5 = 5         // EVEX map 5 (AVX512-FP16 / AVX10.2)
MAP_EVEX_M6 = 6         // EVEX map 6 (AVX512-FP16 / AVX10.2)
MAP_X87     = 7         // x87 FPU D8..DF escape map
MAP_EVEX_M4 = 8         // EVEX map 4 (APX extended legacy)
MAP_XOP_M8  = 9         // AMD XOP map 8
MAP_XOP_M9  = 10        // AMD XOP map 9 (incl. TBM/LWP)
MAP_XOP_MA  = 11        // AMD XOP map A (incl. TBM/LWP)

// ---- Prefix & Decode Flags (X86Insn.prefixes) ----
PFX_LOCK       = 0x00000001   // F0
PFX_REP        = 0x00000002   // F3 (REP / REPE)
PFX_REPNE      = 0x00000004   // F2 (REPNE)
PFX_OSIZE      = 0x00000008   // 66
PFX_ASIZE      = 0x00000010   // 67
PFX_REX        = 0x00000020   // 40..4F (64-bit mode)
PFX_VEX2       = 0x00000040   // C5
PFX_VEX3       = 0x00000080   // C4
PFX_EVEX       = 0x00000100   // 62
PFX_MODRM      = 0x00000200   // ModRM byte present
PFX_SIB        = 0x00000400   // SIB byte present
PFX_SEG        = 0x00000800   // Segment override present
PFX_HAS_TARGET = 0x00001000   // branch_target is valid (direct rel target)
PFX_EVEX_Z     = 0x00002000   // EVEX zeroing-masking (z=1)
PFX_EVEX_B     = 0x00004000   // EVEX broadcast / SAE / ER (b=1)
PFX_REX_W      = 0x00008000   // Effective W=1 (REX.W / VEX.W / EVEX.W)
PFX_REX_R      = 0x00010000   // Effective R=1
PFX_REX_X      = 0x00020000   // Effective X=1
PFX_REX_B      = 0x00040000   // Effective B=1
PFX_EVEX_RP    = 0x00080000   // EVEX R'=1 (reg bit 4)
PFX_EVEX_VP    = 0x00100000   // EVEX V'=1 (vvvv bit 4)
PFX_MAND_PP    = 0x00200000   // 66/F2/F3 consumed as mandatory opcode prefix (not printed as rep)
PFX_REX2       = 0x00400000   // APX REX2 prefix (0xD5)
PFX_APX_X4     = 0x00800000   // APX X4=1 (SIB index bit 4)
PFX_APX_B4     = 0x01000000   // APX B4=1 (rm/base/opreg bit 4)
PFX_XOP        = 0x02000000   // AMD XOP prefix (0x8F)

// ---- Segment Override Values (X86Insn.seg_override / X86Operand.mem_seg) ----
SEG_NONE = 0
SEG_ES   = 1
SEG_CS   = 2
SEG_SS   = 3
SEG_DS   = 4
SEG_FS   = 5
SEG_GS   = 6

// ---- Operand Kinds (X86Operand.kind) ----
OP_NONE = 0
OP_REG  = 1
OP_MEM  = 2
OP_IMM  = 3
OP_REL  = 4             // Relative branch target (imm_or_disp = resolved target address)
OP_PTR  = 5             // Far pointer seg:off (imm_or_disp low32=offset, bits 32..47=seg)

// ---- Register Classes (X86Operand.reg_class) ----
RC_NONE  = 0
RC_GP    = 1            // General-purpose (size 1/2/4/8; 1-byte uses spl/bpl/sil/dil for 4..7)
RC_GP_HI = 2            // Legacy high 8-bit GP: 4=ah, 5=ch, 6=dh, 7=bh
RC_SEG   = 3            // Segment register: 0=es, 1=cs, 2=ss, 3=ds, 4=fs, 5=gs
RC_CR    = 4            // Control register: cr0..cr15
RC_DR    = 5            // Debug register: dr0..dr15
RC_XMM   = 6            // 128-bit XMM0..XMM31
RC_YMM   = 7            // 256-bit YMM0..YMM31
RC_ZMM   = 8            // 512-bit ZMM0..ZMM31
RC_MM    = 9            // 64-bit MM0..MM7
RC_ST    = 10           // 80-bit x87 ST(0)..ST(7)
RC_K     = 11           // AVX-512 opmask K0..K7
RC_RIP   = 12           // RIP / EIP
RC_TMM   = 13           // AMX tile registers TMM0..TMM7
RC_TR    = 14           // 386/486 test registers TR0..TR7

// ---- Memory Operand Special Base/Index Sentinels ----
REG_NONE = 0xFF
REG_RIP  = 0xFE

// ---- Memory Operand Flags (X86Operand.mem_flags) ----
MEM_HAS_DISP = 0x01     // Displacement present
MEM_RIP_REL  = 0x02     // RIP/EIP-relative addressing (rip_target is resolved)
MEM_VSIB_XMM = 0x04     // SIB index is XMM register
MEM_VSIB_YMM = 0x08     // SIB index is YMM register
MEM_VSIB_ZMM = 0x10     // SIB index is ZMM register
MEM_BCAST    = 0x20     // EVEX broadcast memory operand
MEM_RM16     = 0x40     // 16-bit addressing mode (mem_rm16 = 0..7)
MEM_NO_SZ    = 0x80     // Omit size qualifier when formatting (e.g. LEA, INVLPG, PREFETCH)

// ---- Access Bitmask (X86Insn.mem_rw / X86Operand.access) ----
ACC_NONE  = 0
ACC_READ  = 1
ACC_WRITE = 2
ACC_RW    = 3

// ---- CPU Feature Bitmask (X86Insn.feature) ----
FEAT_BASE    = 0x00000000
FEAT_CMOV    = 0x00000001
FEAT_X87     = 0x00000002
FEAT_MMX     = 0x00000004
FEAT_SSE     = 0x00000008
FEAT_SSE2    = 0x00000010
FEAT_SSE3    = 0x00000020
FEAT_SSSE3   = 0x00000040
FEAT_SSE41   = 0x00000080
FEAT_SSE42   = 0x00000100
FEAT_POPCNT  = 0x00000200
FEAT_LZCNT   = 0x00000400
FEAT_AVX     = 0x00000800
FEAT_AVX2    = 0x00001000
FEAT_FMA3    = 0x00002000
FEAT_BMI1    = 0x00004000
FEAT_BMI2    = 0x00008000
FEAT_ADX     = 0x00010000
FEAT_AES     = 0x00020000
FEAT_PCLMUL  = 0x00040000
FEAT_AVX512F = 0x00080000
FEAT_AVX512BW= 0x00100000
FEAT_AVX512DQ= 0x00200000
FEAT_AVX512VL= 0x00400000
FEAT_XSAVE   = 0x00800000
FEAT_SYSCALL = 0x01000000
FEAT_RDTSCP  = 0x02000000
FEAT_CET     = 0x04000000
FEAT_MOVBE   = 0x08000000
FEAT_F16C    = 0x10000000
FEAT_SHA     = 0x20000000
FEAT_RDRAND  = 0x40000000
FEAT_CLFLUSH = 0x80000000

// ---- Extended CPU Feature Bitmask (X86Insn.feature_ext, high 32 bits) ----
FEAT2_NONE          = 0x00000000
FEAT2_APX           = 0x00000001  // Intel APX (REX2, EGPR, NDD, NF, PUSH2/POP2, CCMP/CTEST, CFCMOV, JMPABS)
FEAT2_AVX10_2       = 0x00000002  // Intel AVX10.2 (MINMAX, saturating converts, BF16 map5/6)
FEAT2_AMX_COMPLEX   = 0x00000004  // AMX-COMPLEX (TCMMIMFP16PS, TCMMRLFP16PS)
FEAT2_AMX_FP8       = 0x00000008  // AMX-FP8 (TDPBF8PS, TDPBHF8PS, TDPHBF8PS, TDPHF8PS)
FEAT2_AMX_TF32      = 0x00000010  // AMX-TF32 (TMMULTF32PS)
FEAT2_AVX512ER      = 0x00000020  // Xeon Phi AVX-512ER (VEXP2*, VRCP28*, VRSQRT28*)
FEAT2_AVX512PF      = 0x00000040  // Xeon Phi AVX-512PF (VGATHERPF*, VSCATTERPF*)
FEAT2_AVX512_4FMAPS = 0x00000080  // Xeon Phi AVX-512_4FMAPS (V4FMADD*, V4FNMADD*)
FEAT2_AVX512_4VNNIW = 0x00000100  // Xeon Phi AVX-512_4VNNIW (VP4DPWSSD, VP4DPWSSDS)
FEAT2_VMX           = 0x00000200  // Intel VT-x (VMREAD, VMWRITE, etc.)
FEAT2_XOP           = 0x00000400  // AMD XOP / FMA4
FEAT2_TBM           = 0x00000800  // AMD TBM / LWP
FEAT2_SM3           = 0x00001000  // Intel SM3
FEAT2_SM4           = 0x00002000  // Intel SM4
FEAT2_SHA512        = 0x00004000  // Intel SHA512
FEAT2_AVX_VNNI_INT  = 0x00008000  // Intel AVX-VNNI-INT8 / INT16
FEAT2_AVX_NE_CONVERT= 0x00010000  // Intel AVX-NE-CONVERT
FEAT2_CMPCCXADD     = 0x00020000  // Intel CMPccXADD
FEAT2_AVX_IFMA      = 0x00040000  // Intel AVX-IFMA

// ---- APX Flags (X86Insn.apx_flags) ----
APX_ND  = 0x01          // New Data Destination (3-operand NDD)
APX_NF  = 0x02          // No Flags ({nf})
APX_ZU  = 0x04          // Zero Upper (IMULZU / SETZUcc)
APX_DFV = 0x08          // CCMP/CTEST default flags value valid in apx_dfv

// ---- RFLAGS Bitmask (X86Insn.flags_read / flags_written) ----
RFL_CF = 0x0001         // bit 0: Carry
RFL_PF = 0x0004         // bit 2: Parity
RFL_AF = 0x0010         // bit 4: Adjust
RFL_ZF = 0x0040         // bit 6: Zero
RFL_SF = 0x0080         // bit 7: Sign
RFL_TF = 0x0100         // bit 8: Trap
RFL_IF = 0x0200         // bit 9: Interrupt enable
RFL_DF = 0x0400         // bit 10: Direction
RFL_OF = 0x0800         // bit 11: Overflow
RFL_OSZAPC = 0x08D5     // OF|SF|ZF|AF|PF|CF
RFL_OSZAP  = 0x08D4     // OF|SF|ZF|AF|PF
RFL_SZP    = 0x00C4     // SF|ZF|PF

// ---- Internal Table Dispatch Kinds (OpDesc bits 12..15) ----
DK_INVALID = 0
DK_NORMAL  = 1
DK_GROUP   = 2
DK_PP      = 3
DK_VEX_PP  = 4
DK_MODE     = 5
DK_SPECIAL  = 6
DK_EVEX_PPW = 7         // EVEX (pp*2 + W) 8-entry dispatch table

// ---- EVEX Tuple Types (OpDesc bits 48..51) for disp8*N scaling ----
TUP_NONE    = 0         // No scaling (N=1)
TUP_FV      = 1         // Full Vector: bcast ? elem : VL
TUP_HV      = 2         // Half Vector: bcast ? elem : VL/2
TUP_FVM     = 3         // Full Vector Mem: VL
TUP_T1S     = 4         // Tuple1 Scalar: elem (2/4/8)
TUP_T1S8    = 5         // Tuple1 Scalar 8-bit: 1
TUP_T1S16   = 6         // Tuple1 Scalar 16-bit: 2
TUP_T1F32   = 7         // Tuple1 Fixed 32-bit: 4
TUP_T1F64   = 8         // Tuple1 Fixed 64-bit: 8
TUP_T2      = 9         // Tuple2: W ? 16 : 8
TUP_T4      = 10        // Tuple4: W ? 32 : 16
TUP_T8      = 11        // Tuple8: 32
TUP_HVM     = 12        // Half Mem: VL/2
TUP_QVM     = 13        // Quarter Mem: VL/4
TUP_OVM     = 14        // Eighth Mem: VL/8
TUP_M128    = 15        // Mem128: 16 (or MOVDDUP if EV_MOVDDUP set)

// ---- EVEX Flags (OpDesc bits 52..59) ----
EV_BCAST    = 0x01      // bit 52: supports memory broadcast {1toN}
EV_ER       = 0x02      // bit 53: supports embedded rounding {rn/rd/ru/rz-sae}
EV_SAE      = 0x04      // bit 54: supports {sae}
EV_FP16     = 0x08      // bit 55: 16-bit element size (FP16/BF16/word)
EV_MOVDDUP  = 0x10      // bit 56: MOVDDUP tuple (VL=128->8, 256->32, 512->64)
EV_ELEM64   = 0x20      // bit 57: fixed 64-bit element size regardless of W
EV_ELEM32   = 0x40      // bit 58: fixed 32-bit element size regardless of W

// ---- EVEX Rounding / SAE Mode (X86Insn.evex_rc) ----
EVEX_RC_NONE = 0
EVEX_RC_SAE  = 1        // {sae}
EVEX_RC_RN   = 2        // {rn-sae}
EVEX_RC_RD   = 3        // {rd-sae}
EVEX_RC_RU   = 4        // {ru-sae}
EVEX_RC_RZ   = 5        // {rz-sae}

// ---- OpDesc Extra Flags (OpDesc bits 40..47) ----
EX_MODRM    = 0x01      // Has ModRM byte
EX_MEM_R    = 0x02      // Memory operand is read
EX_MEM_W    = 0x04      // Memory operand is written
EX_DEF64    = 0x08      // Default 64-bit operand size in 64-bit mode
EX_LOCK_OK  = 0x10      // LOCK prefix permitted on memory destination
EX_CC_LOW4  = 0x20      // Condition code is opcode & 0x0F
EX_SCALAR   = 0x40      // Scalar SSE/AVX (mem size 4 for ss, 8 for sd)
EX_NO_64    = 0x80      // Invalid in 64-bit mode

// ---- Input Context Structure (32 bytes) ----
struct X86DecodeCtx
    bytes:   u64        // Pointer to instruction byte buffer
    avail:   u64        // Number of readable bytes at bytes
    address: u64        // Virtual address (RIP/EIP/IP) of instruction
    mode:    u8         // CPU mode: 16, 32, or 64
    flags:   u8         // Reserved (must be 0)
    pad0:    u16
    pad1:    u32
end
assert X86DecodeCtx.SIZE == 32
assert X86DecodeCtx.bytes == 0
assert X86DecodeCtx.avail == 8
assert X86DecodeCtx.address == 16
assert X86DecodeCtx.mode == 24

// ---- Structured Operand (32 bytes) ----
struct X86Operand
    kind:        u8     // OP_NONE..OP_PTR
    size:        u8     // Operand size in bytes (0,1,2,4,6,8,10,16,32,64)
    reg_class:   u8     // RC_NONE..RC_RIP
    reg_id:      u8     // Register index (0..31)
    mem_base:    u8     // GP base reg (0..15), REG_NONE (0xFF), or REG_RIP (0xFE)
    mem_index:   u8     // Index reg (0..31) or REG_NONE (0xFF)
    mem_scale:   u8     // SIB scale (0, 1, 2, 4, 8)
    mem_seg:     u8     // Segment override (SEG_NONE..SEG_GS)
    mem_asize:   u8     // Address size in bytes (2, 4, 8)
    mem_flags:   u8     // MEM_* bitmask
    access:      u8     // ACC_* bitmask
    mem_rm16:    u8     // 16-bit RM base encoding (0..7) when MEM_RM16 set
    pad:         u32
    imm_or_disp: i64    // Immediate, signed disp, resolved OP_REL target, or OP_PTR
    rip_target:  u64    // Resolved RIP/EIP-relative address when MEM_RIP_REL set
end
assert X86Operand.SIZE == 32
assert X86Operand.kind == 0
assert X86Operand.mem_base == 4
assert X86Operand.imm_or_disp == 16
assert X86Operand.rip_target == 24

// ---- Decoded Instruction Structure (192 bytes) ----
struct X86Insn
    status:        u8   // X86_OK or X86_ERR_*
    length:        u8   // Decoded instruction length in bytes (1..15 on OK)
    mode:          u8   // CPU mode (16, 32, 64)
    op_count:      u8   // Number of explicit operands (0..4)
    cf_class:      u8   // CF_*
    opcode_map:    u8   // MAP_*
    opcode:        u8   // Primary opcode byte
    modrm:         u8   // Raw ModRM byte (valid if PFX_MODRM set)
    prefixes:      u32  // PFX_* bitmask
    seg_override:  u8   // SEG_*
    rex:           u8   // Raw REX byte (0x40..0x4F if PFX_REX set)
    vex_l:         u8   // Vector length: 0=128, 1=256, 2=512
    vex_w:         u8   // W bit (0 or 1)
    vex_pp:        u8   // Mandatory prefix: 0=none, 1=66, 2=F3, 3=F2
    vex_vvvv:      u8   // Non-destructive source reg (0..31)
    evex_aaa:      u8   // EVEX opmask register (0..7)
    osize:         u8   // Effective operand size in bytes (1, 2, 4, 8)
    asize:         u8   // Effective address size in bytes (2, 4, 8)
    mem_size:      u8   // Memory operand access size in bytes (0 if none)
    mem_rw:        u8   // ACC_* for memory operand
    cc:            u8   // Condition code (0..15) or 0xFF if none
    mnemonic:      u16  // Mnemonic ID (0 = none/unknown)
    evex_rc:       u8   // EVEX_RC_* (0=none, 1=sae, 2=rn, 3=rd, 4=ru, 5=rz)
    evex_bcast:    u8   // EVEX broadcast factor N (0=none, else 2/4/8/16/32)
    feature:       u32  // FEAT_* bitmask
    flags_read:    u32  // RFL_* bitmask
    flags_written: u32  // RFL_* bitmask
    address:       u64  // Instruction address (from ctx.address)
    branch_target: u64  // Direct branch target (valid if PFX_HAS_TARGET set)
    feature_ext:   u32  // FEAT2_* extended feature bitmask (high 32 bits)
    apx_flags:     u8   // APX_* bitmask (ND/NF/ZU/DFV)
    apx_dfv:       u8   // APX CCMP/CTEST default flags value (0..15: OF:SF:ZF:CF)
    rex2:          u8   // Raw REX2 payload byte (valid if PFX_REX2 set)
    pad1:          u8   // Align operands to offset 64
    operands:      u8[128] // 4 * X86Operand (offsets 64, 96, 128, 160)
end
assert X86Insn.SIZE == 192
assert X86Insn.prefixes == 8
assert X86Insn.mnemonic == 24
assert X86Insn.feature == 28
assert X86Insn.flags_read == 32
assert X86Insn.flags_written == 36
assert X86Insn.address == 40
assert X86Insn.branch_target == 48
assert X86Insn.feature_ext == 56
assert X86Insn.operands == 64
