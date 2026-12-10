// Sapphire Source Provenance Sidecar Writer (.defogger v1)
// Written in AArch64 assembly, matching docs/defogger/format.md byte-for-byte.
// Zero effect on emitted binary bytes or default behavior when --defogger is omitted.

DFG_MAGIC       = 0x52474644    // "DFGR" little-endian
DFG_VERSION    = 1
DFG_HDR_SIZE   = 80
DFG_DIR_SIZE   = 32
DFG_NONE       = 0xFFFFFFFF

// Header flags
DFG_FLG_ELF_SECTIONS  = 1
DFG_FLG_GC_ENABLED    = 2
DFG_FLG_HAS_CONTRACTS = 4
DFG_FLG_HAS_FRAMES    = 8
DFG_FLG_HAS_RELOCS    = 16
DFG_FLG_HAS_SHADERS   = 32

// Table kind IDs
DFG_TBL_STRINGS        = 1
DFG_TBL_FILES          = 2
DFG_TBL_REGIONS        = 3
DFG_TBL_EXPANSIONS     = 4
DFG_TBL_RANGES         = 5
DFG_TBL_RESERVATIONS   = 6
DFG_TBL_SYMBOLS        = 7
DFG_TBL_CONTRACTS      = 8
DFG_TBL_FRAMES         = 9
DFG_TBL_SECTIONS       = 10
DFG_TBL_SHADERS        = 11
DFG_TBL_SHADER_RANGES  = 12
DFG_TBL_SHADER_REGS    = 13
DFG_TBL_SHADER_ORIGINS = 14

// Fixed entry sizes
DFG_FILE_SZ     = 48
DFG_REGION_SZ   = 40
DFG_EXP_SZ      = 32
DFG_RANGE_SZ    = 56
DFG_RESV_SZ     = 48
DFG_SYM_SZ      = 56
DFG_CONTRACT_SZ = 96
DFG_FRAME_SZ    = 48
DFG_SECTION_SZ  = 48
DFG_SHADER_SZ   = 80
DFG_SHRANGE_SZ  = 48
DFG_SHREG_SZ    = 32
DFG_SHORIG_SZ   = 24

// Expansion kinds
EXP_NONE         = 0
EXP_INCLUDE      = 1
EXP_REGION_EMIT  = 2
EXP_SCOPED_DO    = 3
EXP_SCOPED_LET   = 4
EXP_SCOPED_IF    = 5
EXP_SCOPED_WHILE = 6
EXP_SCOPED_REPEAT = 7
EXP_SCOPED_MATCH = 8
EXP_FRAME        = 9
EXP_MECH_CALL    = 10
EXP_REGION_PARAM = 11

// Range stmt kinds
RK_INSN      = 1
RK_DATA      = 2
RK_FILL      = 3
RK_ALIGN_PAD = 4
RK_PADTO_PAD = 5
RK_ELF_META  = 6

// Internal recording structs
RE_PARENT = 0
RE_KIND   = 8
RE_FILE   = 16
RE_LINE   = 24
RE_NAME   = 32
RE_DETAIL = 40
RE_SIZE   = 48

RF_FID      = 0
RF_MOD      = 8
RF_SCOPE    = 16
RF_FILE     = 24
RF_LINE     = 32
RF_FRSZ     = 40
RF_LOCSZ    = 48
RF_SAVAREA  = 56
RF_SAVBASE  = 64
RF_GPMASK   = 72
RF_VECMASK  = 80
RF_SIZE     = 88

RR_ADDR    = 0
RR_FOFF    = 8
RR_SIZE_B  = 16
RR_REG     = 24
RR_STMT    = 32
RR_FLAGS   = 40
RR_SIZE    = 48

// ElfSnap (64 bytes)
ELFS_SECS     = 0
ELFS_SEC_LEN  = 8
ELFS_R2S      = 16
ELFS_REG_LEN  = 24
ELFS_SHSTR    = 32
ELFS_SHOFF    = 40
ELFS_TOTLEN   = 48
ELFS_RCNT     = 56
ELFS_SIZE     = 64

// RecShader (128 bytes, stored in ST_DFG_SHADERS)
RS_DATA_ITEM = 0
RS_DECL      = 8
RS_TARGET    = 16
RS_PROV      = 24
RS_EMIT_FILE = 32
RS_EMIT_LINE = 40
RS_EMIT_EXP  = 48
RS_CODE_SIZE = 56
RS_OP_COUNT  = 64
RS_FULLREGS  = 72
RS_CONSTVEC4 = 80
RS_LOCAL_X   = 88
RS_LOCAL_Y   = 96
RS_LOCAL_Z   = 104
RS_BSTACK    = 112
RS_HOST_RNG  = 120
RS_SIZE      = 128

// Growable byte buffer (24 bytes): [0]=ptr, [8]=len, [16]=cap
DB_PTR  = 0
DB_LEN  = 8
DB_CAP  = 16
DB_SIZE = 24

// ============================================================================
// Growable Buffer Helpers
// ============================================================================

align 4
// db_init(x0=db*, x1=cap)
db_init:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    mov x0, x1
    bl sys.alloc
    str x0,  [x19, DB_PTR]
    str xzr, [x19, DB_LEN]
    str x20, [x19, DB_CAP]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// db_ensure(x0=db*, x1=add)
db_ensure:
    ldr x2, [x0, DB_LEN]
    ldr x3, [x0, DB_CAP]
    add x4, x2, x1
    cmp x4, x3
    b.ls .dbe_ok
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0
    mov x20, x3
.dbe_grow:
    lsl x20, x20, 1
    cmp x20, x4
    b.lo .dbe_grow
    mov x0, x20
    bl sys.alloc
    mov x21, x0
    ldr x1, [x19, DB_PTR]
    ldr x2, [x19, DB_LEN]
    mov x3, 0
.dbe_cp:
    cmp x3, x2
    b.ge .dbe_cpd
    ldrb w5, [x1, x3]
    strb w5, [x21, x3]
    add x3, x3, 1
    b .dbe_cp
.dbe_cpd:
    str x21, [x19, DB_PTR]
    str x20, [x19, DB_CAP]
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
.dbe_ok:
    ret

// db_u8(x0=db*, x1=val)
db_u8:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    mov x1, 1
    bl db_ensure
    ldr x2, [x19, DB_PTR]
    ldr x3, [x19, DB_LEN]
    strb w20, [x2, x3]
    add x3, x3, 1
    str x3, [x19, DB_LEN]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// db_u16(x0=db*, x1=val)
db_u16:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    mov x1, 2
    bl db_ensure
    ldr x2, [x19, DB_PTR]
    ldr x3, [x19, DB_LEN]
    add x4, x2, x3
    strb w20, [x4, 0]
    lsr x5, x20, 8
    strb w5, [x4, 1]
    add x3, x3, 2
    str x3, [x19, DB_LEN]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// db_u32(x0=db*, x1=val)
db_u32:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    mov x1, 4
    bl db_ensure
    ldr x2, [x19, DB_PTR]
    ldr x3, [x19, DB_LEN]
    add x4, x2, x3
    strb w20, [x4, 0]
    lsr x5, x20, 8
    strb w5, [x4, 1]
    lsr x5, x20, 16
    strb w5, [x4, 2]
    lsr x5, x20, 24
    strb w5, [x4, 3]
    add x3, x3, 4
    str x3, [x19, DB_LEN]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// db_u64(x0=db*, x1=val)
db_u64:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    mov x1, 8
    bl db_ensure
    ldr x2, [x19, DB_PTR]
    ldr x3, [x19, DB_LEN]
    add x4, x2, x3
    mov x5, 0
.du64_lp:
    lsr x6, x20, x5
    lsr x7, x5, 3
    strb w6, [x4, x7]
    add x5, x5, 8
    cmp x5, 64
    b.lt .du64_lp
    add x3, x3, 8
    str x3, [x19, DB_LEN]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// db_bytes(x0=db*, x1=src, x2=len)
db_bytes:
    cbz x2, .dbb_ret
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x1, x21
    bl db_ensure
    ldr x2, [x19, DB_PTR]
    ldr x3, [x19, DB_LEN]
    add x4, x2, x3
    mov x5, 0
.dbb_lp:
    cmp x5, x21
    b.ge .dbb_done
    ldrb w6, [x20, x5]
    strb w6, [x4, x5]
    add x5, x5, 1
    b .dbb_lp
.dbb_done:
    add x3, x3, x21
    str x3, [x19, DB_LEN]
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
.dbb_ret:
    ret

// db_align8(x0=db*)
db_align8:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
.da8_lp:
    ldr x1, [x19, DB_LEN]
    tst x1, 7
    b.eq .da8_done
    mov x0, x19
    mov x1, 0
    bl db_u8
    b .da8_lp
.da8_done:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// ============================================================================
// FIPS 180-4 SHA-256 (software AArch64)
// sha256_compute(x0=data_ptr, x1=data_len, x2=out32_ptr)
// ============================================================================

align 4
sha256_k:
    dword 0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5
    dword 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5
    dword 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3
    dword 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174
    dword 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc
    dword 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da
    dword 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7
    dword 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967
    dword 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13
    dword 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85
    dword 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3
    dword 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070
    dword 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5
    dword 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3
    dword 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208
    dword 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2

sha256_iv:
    dword 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
    dword 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19

align 4
// sha256_compress(x0=state_u32[8], x1=block64, x2=w_u32[64])
sha256_compress:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0                 // H
    mov x20, x1                 // blk
    mov x21, x2                 // W

    // Load W[0..15] big-endian
    mov x3, 0
.shc_ld:
    lsl x4, x3, 2
    ldrb w5, [x20, x4]
    add x4, x4, 1
    ldrb w6, [x20, x4]
    add x4, x4, 1
    ldrb w7, [x20, x4]
    add x4, x4, 1
    ldrb w8, [x20, x4]
    lsl w5, w5, 24
    orr w5, w5, w6, lsl 16
    orr w5, w5, w7, lsl 8
    orr w5, w5, w8
    str w5, [x21, x3, lsl 2]
    add x3, x3, 1
    cmp x3, 16
    b.lt .shc_ld

    // Expand W[16..63]
.shc_exp:
    sub x4, x3, 15
    ldr w5, [x21, x4, lsl 2]    // W[i-15]
    ror w6, w5, 7
    ror w7, w5, 18
    eor w6, w6, w7
    eor w6, w6, w5, lsr 3       // s0

    sub x4, x3, 2
    ldr w5, [x21, x4, lsl 2]    // W[i-2]
    ror w7, w5, 17
    ror w8, w5, 19
    eor w7, w7, w8
    eor w7, w7, w5, lsr 10      // s1

    sub x4, x3, 16
    ldr w8, [x21, x4, lsl 2]
    sub x4, x3, 7
    ldr w9, [x21, x4, lsl 2]
    add w8, w8, w6
    add w8, w8, w9
    add w8, w8, w7
    str w8, [x21, x3, lsl 2]
    add x3, x3, 1
    cmp x3, 64
    b.lt .shc_exp

    // Load a..h into w22..w27, w14, w15
    ldr w22, [x19, 0]           // a
    ldr w23, [x19, 4]           // b
    ldr w24, [x19, 8]           // c
    ldr w25, [x19, 12]          // d
    ldr w26, [x19, 16]          // e
    ldr w27, [x19, 20]          // f
    ldr w14, [x19, 24]          // g
    ldr w15, [x19, 28]          // h

    adr x12, sha256_k
    mov x3, 0
.shc_rnd:
    // S1 = rotr(e,6) ^ rotr(e,11) ^ rotr(e,25)
    ror w4, w26, 6
    ror w5, w26, 11
    ror w6, w26, 25
    eor w4, w4, w5
    eor w4, w4, w6              // S1
    // ch = (e & f) ^ (~e & g)
    and w5, w26, w27
    bic w6, w14, w26
    eor w5, w5, w6              // ch
    ldr w6, [x12, x3, lsl 2]    // K[i]
    ldr w7, [x21, x3, lsl 2]    // W[i]
    add w8, w15, w4
    add w8, w8, w5
    add w8, w8, w6
    add w8, w8, w7              // temp1

    // S0 = rotr(a,2) ^ rotr(a,13) ^ rotr(a,22)
    ror w4, w22, 2
    ror w5, w22, 13
    ror w6, w22, 22
    eor w4, w4, w5
    eor w4, w4, w6              // S0
    // maj = (a & b) ^ (a & c) ^ (b & c)
    and w5, w22, w23
    and w6, w22, w24
    and w7, w23, w24
    eor w5, w5, w6
    eor w5, w5, w7              // maj
    add w9, w4, w5              // temp2

    mov w15, w14                // h = g
    mov w14, w27                // g = f
    mov w27, w26                // f = e
    add w26, w25, w8            // e = d + temp1
    mov w25, w24                // d = c
    mov w24, w23                // c = b
    mov w23, w22                // b = a
    add w22, w8, w9             // a = temp1 + temp2

    add x3, x3, 1
    cmp x3, 64
    b.lt .shc_rnd

    // Accumulate back into H[0..7]
    ldr w4, [x19, 0]
    add w4, w4, w22
    str w4, [x19, 0]
    ldr w4, [x19, 4]
    add w4, w4, w23
    str w4, [x19, 4]
    ldr w4, [x19, 8]
    add w4, w4, w24
    str w4, [x19, 8]
    ldr w4, [x19, 12]
    add w4, w4, w25
    str w4, [x19, 12]
    ldr w4, [x19, 16]
    add w4, w4, w26
    str w4, [x19, 16]
    ldr w4, [x19, 20]
    add w4, w4, w27
    str w4, [x19, 20]
    ldr w4, [x19, 24]
    add w4, w4, w14
    str w4, [x19, 24]
    ldr w4, [x19, 28]
    add w4, w4, w15
    str w4, [x19, 28]

    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

// sha256_compute(x0=data_ptr, x1=data_len, x2=out32_ptr)
sha256_compute:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]
    // Stack workspace: 32 (H) + 64 (pad block) + 256 (W) = 352 bytes
    sub sp, sp, 352

    mov x19, x0                 // data
    mov x20, x1                 // len
    mov x21, x2                 // out32

    // Init H[0..7]
    adr x3, sha256_iv
    mov x4, 0
.sh_iv:
    ldr w5, [x3, x4, lsl 2]
    str w5, [sp, x4, lsl 2]
    add x4, x4, 1
    cmp x4, 8
    b.lt .sh_iv

    // Process full 64-byte blocks
    mov x22, 0                  // off
.sh_blk:
    add x3, x22, 64
    cmp x3, x20
    b.hi .sh_tail
    mov x0, sp                  // H
    add x1, x19, x22            // blk
    add x2, sp, 96              // W
    bl sha256_compress
    add x22, x22, 64
    b .sh_blk

.sh_tail:
    // Zero 64-byte pad block at [sp+32..sp+95]
    add x23, sp, 32
    mov x3, 0
.sh_z1:
    str xzr, [x23, x3]
    add x3, x3, 8
    cmp x3, 64
    b.lt .sh_z1

    // Copy remaining bytes
    sub x4, x20, x22            // rem = len - off (0..63)
    mov x3, 0
.sh_cp:
    cmp x3, x4
    b.ge .sh_cpd
    add x5, x22, x3
    ldrb w6, [x19, x5]
    strb w6, [x23, x3]
    add x3, x3, 1
    b .sh_cp
.sh_cpd:
    mov w6, 0x80
    strb w6, [x23, x4]

    // If rem >= 56, compress this block and zero a fresh block for length
    cmp x4, 56
    b.lt .sh_len
    mov x0, sp
    mov x1, x23
    add x2, sp, 96
    bl sha256_compress
    mov x3, 0
.sh_z2:
    str xzr, [x23, x3]
    add x3, x3, 8
    cmp x3, 64
    b.lt .sh_z2

.sh_len:
    // Append bit length (big-endian u64) at [x23+56..x23+63]
    lsl x5, x20, 3
    mov x3, 0
.sh_lp:
    mov x6, 56
    sub x6, x6, x3, lsl 3
    lsr x7, x5, x6
    add x8, x3, 56
    strb w7, [x23, x8]
    add x3, x3, 1
    cmp x3, 8
    b.lt .sh_lp

    mov x0, sp
    mov x1, x23
    add x2, sp, 96
    bl sha256_compress

    // Write 32-byte big-endian digest to out32 (x21)
    mov x3, 0
.sh_out:
    ldr w4, [sp, x3, lsl 2]
    lsl x5, x3, 2
    lsr w6, w4, 24
    strb w6, [x21, x5]
    add x5, x5, 1
    lsr w6, w4, 16
    strb w6, [x21, x5]
    add x5, x5, 1
    lsr w6, w4, 8
    strb w6, [x21, x5]
    add x5, x5, 1
    strb w4, [x21, x5]
    add x3, x3, 1
    cmp x3, 8
    b.lt .sh_out

    add sp, sp, 352
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// ============================================================================
// Recording Hooks (no-ops when ST_DEFOGGER_PATH == 0)
// ============================================================================

align 4
// ensure_exp_init() — ensures ST_EXP_BUF exists with root sentinel at index 0
ensure_exp_init:
    ldr x9, [x28, sapphire.ST_EXP_BUF]
    cbnz x9, .eei_ok
    stp x29, x30, [sp, -16]!
    movi x0, 16384 * RE_SIZE
    bl sys.alloc
    str x0, [x28, sapphire.ST_EXP_BUF]
    mov x1, 1
    str x1, [x28, sapphire.ST_EXP_LEN]
    mov x1, 16384
    str x1, [x28, sapphire.ST_EXP_CAP]
    ldp x29, x30, [sp], 16
.eei_ok:
    ret

// push_exp(x0=kind, x1=file_ptr, x2=line, x3=name_ptr, x4=detail) -> x0=old_exp
push_exp:
    ldr x9, [x28, sapphire.ST_DEFOGGER_PATH]
    cbz x9, .pe_noop
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x23, x4
    bl ensure_exp_init
    ldr x5, [x28, sapphire.ST_EXP_LEN]
    ldr x6, [x28, sapphire.ST_EXP_CAP]
    ldr x7, [x28, sapphire.ST_CUR_EXP]
    cmp x5, x6
    b.ge .pe_full
    ldr x8, [x28, sapphire.ST_EXP_BUF]
    mov x9, RE_SIZE
    madd x8, x5, x9, x8
    str x7,  [x8, RE_PARENT]
    str x19, [x8, RE_KIND]
    str x20, [x8, RE_FILE]
    str x21, [x8, RE_LINE]
    str x22, [x8, RE_NAME]
    str x23, [x8, RE_DETAIL]
    add x9, x5, 1
    str x9, [x28, sapphire.ST_EXP_LEN]
    str x5, [x28, sapphire.ST_CUR_EXP]
.pe_full:
    mov x0, x7                  // return old_exp
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret
.pe_noop:
    mov x0, 0
    ret

// pop_exp(x0=old_exp)
pop_exp:
    ldr x9, [x28, sapphire.ST_DEFOGGER_PATH]
    cbz x9, .pop_noop
    str x0, [x28, sapphire.ST_CUR_EXP]
.pop_noop:
    ret

// pop_frame_exp() — if current expansion is EXP_FRAME, pop to its parent
pop_frame_exp:
    ldr x9, [x28, sapphire.ST_DEFOGGER_PATH]
    cbz x9, .pfe_noop
    ldr x10, [x28, sapphire.ST_CUR_EXP]
    cbz x10, .pfe_noop
    ldr x11, [x28, sapphire.ST_EXP_BUF]
    cbz x11, .pfe_noop
    mov x12, RE_SIZE
    madd x13, x10, x12, x11
    ldr x14, [x13, RE_KIND]
    cmp x14, EXP_FRAME
    b.ne .pfe_noop
    ldr x14, [x13, RE_PARENT]
    str x14, [x28, sapphire.ST_CUR_EXP]
.pfe_noop:
    ret

// clone_exp_under(x0=orig_exp, x1=new_parent) -> x0=chained_exp
// Chains orig_exp's ancestor path (up to 16 levels) under new_parent so parent_id < self_id.
clone_exp_under:
    ldr x9, [x28, sapphire.ST_DEFOGGER_PATH]
    cbz x9, .ceu_noop
    cbz x0, .ceu_ret_par
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    sub sp, sp, 128             // up to 16 u64 IDs
    mov x19, x1                 // cur_parent = new_parent
    mov x20, 0                  // depth = 0
    mov x21, x0                 // walk = orig_exp
    ldr x22, [x28, sapphire.ST_EXP_BUF]
.ceu_walk:
    cbz x21, .ceu_replay
    cmp x20, 16
    b.ge .ceu_replay
    str x21, [sp, x20, lsl 3]
    add x20, x20, 1
    mov x9, RE_SIZE
    madd x10, x21, x9, x22
    ldr x21, [x10, RE_PARENT]
    b .ceu_walk
.ceu_replay:
    cbz x20, .ceu_done
    sub x20, x20, 1
    ldr x21, [sp, x20, lsl 3]   // node id to clone
    ldr x5, [x28, sapphire.ST_EXP_LEN]
    ldr x6, [x28, sapphire.ST_EXP_CAP]
    cmp x5, x6
    b.ge .ceu_done
    mov x9, RE_SIZE
    madd x10, x21, x9, x22      // src*
    madd x11, x5,  x9, x22      // dst*
    str x19, [x11, RE_PARENT]
    ldr x4, [x10, RE_KIND]
    str x4, [x11, RE_KIND]
    ldr x4, [x10, RE_FILE]
    str x4, [x11, RE_FILE]
    ldr x4, [x10, RE_LINE]
    str x4, [x11, RE_LINE]
    ldr x4, [x10, RE_NAME]
    str x4, [x11, RE_NAME]
    ldr x4, [x10, RE_DETAIL]
    str x4, [x11, RE_DETAIL]
    add x6, x5, 1
    str x6, [x28, sapphire.ST_EXP_LEN]
    mov x19, x5
    b .ceu_replay
.ceu_done:
    mov x0, x19
    add sp, sp, 128
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret
.ceu_ret_par:
    mov x0, x1
    ret
.ceu_noop:
    mov x0, 0
    ret

// record_frame(x0=ActiveFrame*, x1=mod, x2=scope, x3=file_ptr, x4=open_line)
record_frame:
    ldr x9, [x28, sapphire.ST_DEFOGGER_PATH]
    cbz x9, .rf_noop
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]
    mov x19, x0                 // ActiveFrame*
    mov x20, x1                 // mod
    mov x21, x2                 // scope
    mov x22, x3                 // file
    mov x23, x4                 // line

    ldr x5, [x28, sapphire.ST_FRAMES_BUF]
    cbnz x5, .rf_have
    movi x0, 4096 * RF_SIZE
    bl sys.alloc
    str x0, [x28, sapphire.ST_FRAMES_BUF]
    mov x5, x0
.rf_have:
    ldr x6, [x28, sapphire.ST_FRAMES_LEN]
    cmp x6, 4096
    b.ge .rf_done
    mov x7, RF_SIZE
    madd x8, x6, x7, x5
    ldr x9, [x19, frames.FR_ID]
    str x9,  [x8, RF_FID]
    str x20, [x8, RF_MOD]
    str x21, [x8, RF_SCOPE]
    str x22, [x8, RF_FILE]
    str x23, [x8, RF_LINE]
    ldr x9, [x19, frames.FR_FRAME_SZ]
    str x9, [x8, RF_FRSZ]
    ldr x9, [x19, frames.FR_LOCALS_SZ]
    str x9, [x8, RF_LOCSZ]
    ldr x9, [x19, frames.FR_SAVE_AREA]
    str x9, [x8, RF_SAVAREA]
    ldr x9, [x19, frames.FR_SAVE_BASE]
    str x9, [x8, RF_SAVBASE]

    // Build saved GP mask from save_regs[0..n_saved)
    mov x10, 0
    ldr x11, [x19, frames.FR_NSAVED]
    add x12, x19, frames.FR_SAVED
    mov x13, 0
.rf_gp:
    cmp x13, x11
    b.ge .rf_gpd
    ldrb w14, [x12, x13]
    cmp w14, 63
    b.hi .rf_gpn
    mov x15, 1
    lsl x15, x15, x14
    orr x10, x10, x15
.rf_gpn:
    add x13, x13, 1
    b .rf_gp
.rf_gpd:
    str x10, [x8, RF_GPMASK]

    // Build saved vec mask from save_dregs[0..n_saved_d)
    mov x10, 0
    ldr x11, [x19, frames.FR_NSAVED_D]
    add x12, x19, frames.FR_SAVED_D
    mov x13, 0
.rf_vc:
    cmp x13, x11
    b.ge .rf_vcd
    ldrb w14, [x12, x13]
    cmp w14, 63
    b.hi .rf_vcn
    mov x15, 1
    lsl x15, x15, x14
    orr x10, x10, x15
.rf_vcn:
    add x13, x13, 1
    b .rf_vc
.rf_vcd:
    str x10, [x8, RF_VECMASK]

    add x6, x6, 1
    str x6, [x28, sapphire.ST_FRAMES_LEN]
.rf_done:
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
.rf_noop:
    ret

// push_rec_range(x0=addr, x1=foff, x2=size, x3=reg, x4=stmt, x5=flags)
push_rec_range:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x23, x4
    mov x24, x5

    ldr x6, [x28, sapphire.ST_DFG_RANGES]
    ldr x7, [x28, sapphire.ST_DFG_RLEN]
    ldr x8, [x28, sapphire.ST_DFG_RCAP]
    cmp x7, x8
    b.lt .prr_have
    mov x9, 4096
    lsl x10, x8, 1
    cmp x8, 0
    csel x9, x9, x10, eq        // new_cap
    mov x10, RR_SIZE
    mul x0, x9, x10
    str x9, [sp, -16]!
    bl sys.alloc
    ldr x9, [sp], 16
    mov x11, x0
    ldr x1, [x28, sapphire.ST_DFG_RANGES]
    ldr x2, [x28, sapphire.ST_DFG_RLEN]
    mov x10, RR_SIZE
    mul x2, x2, x10
    cbz x2, .prr_nc
    mov x3, x11
.prr_cp:
    ldr x4, [x1], 8
    str x4, [x3], 8
    sub x2, x2, 8
    cbnz x2, .prr_cp
.prr_nc:
    str x11, [x28, sapphire.ST_DFG_RANGES]
    str x9,  [x28, sapphire.ST_DFG_RCAP]
    mov x6, x11
    ldr x7, [x28, sapphire.ST_DFG_RLEN]
.prr_have:
    mov x10, RR_SIZE
    madd x11, x7, x10, x6
    str x19, [x11, RR_ADDR]
    str x20, [x11, RR_FOFF]
    str x21, [x11, RR_SIZE_B]
    str x22, [x11, RR_REG]
    str x23, [x11, RR_STMT]
    str x24, [x11, RR_FLAGS]
    add x7, x7, 1
    str x7, [x28, sapphire.ST_DFG_RLEN]

    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// push_rec_resv(x0=vaddr, x1=size, x2=reg, x3=stmt, x4=flags)
push_rec_resv:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x23, x4

    ldr x6, [x28, sapphire.ST_DFG_RESV]
    cbnz x6, .prv_have
    movi x0, 16384 * RR_SIZE
    bl sys.alloc
    str x0, [x28, sapphire.ST_DFG_RESV]
    mov x6, x0
.prv_have:
    ldr x7, [x28, sapphire.ST_DFG_RESV_LEN]
    cmp x7, 16384
    b.ge .prv_done
    mov x10, RR_SIZE
    madd x11, x7, x10, x6
    str x19, [x11, RR_ADDR]
    str xzr, [x11, RR_FOFF]
    str x20, [x11, RR_SIZE_B]
    str x21, [x11, RR_REG]
    str x22, [x11, RR_STMT]
    str x23, [x11, RR_FLAGS]
    add x7, x7, 1
    str x7, [x28, sapphire.ST_DFG_RESV_LEN]
.prv_done:
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// record_raw_stmt(x0=Stmt*, x1=off_before, x2=off_after)
record_raw_stmt:
    ldr x9, [x28, sapphire.ST_DEFOGGER_PATH]
    cbz x9, .rrs_noop
    ldr x3, [x0, sapphire.SN_KIND]
    cmp x3, sapphire.STMT_RESERVE
    b.eq .rrs_resv
    cmp x2, x1
    b.ls .rrs_noop
    ldr x4, [x28, sapphire.ST_ORG]
    add x4, x4, x1              // addr = org + off_before
    sub x2, x2, x1              // size = off_after - off_before
    mov x5, x0                  // stmt*
    ldr x3, [x5, sapphire.SN_SRC_REG]
    mov x0, x4                  // addr
    // x1 = off_before (file_off)
    // x2 = size
    // x3 = reg
    mov x4, x5                  // stmt*
    mov x5, 0                   // flags
    b push_rec_range
.rrs_resv:
    ldr x4, [x28, sapphire.ST_ORG]
    ldr x5, [x0, sapphire.SN_OFFSET]
    add x4, x4, x5              // vaddr
    ldr x1, [x0, sapphire.SN_ARG1] // size
    ldr x2, [x0, sapphire.SN_SRC_REG]
    mov x3, x0                  // stmt*
    mov x0, x4                  // vaddr
    mov x4, 0                   // flags
    b push_rec_resv
.rrs_noop:
    ret

// record_obj_stmt(x0=reg_idx, x1=Stmt*, x2=off_before, x3=off_after)
record_obj_stmt:
    ldr x9, [x28, sapphire.ST_DEFOGGER_PATH]
    cbz x9, .ros_noop
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0                 // reg_idx
    mov x20, x1                 // stmt*
    mov x21, x2                 // off_before
    mov x22, x3                 // off_after
    bl core.reg_ptr
    ldr x4, [x0, sapphire.RG_ATTRS]
    tbnz x4, 3, .ros_nobits     // REG_ATTR_NOBITS = 8 (bit 3)
    ldr x5, [x20, sapphire.SN_KIND]
    cmp x5, sapphire.STMT_RESERVE
    b.eq .ros_resv
    cmp x22, x21
    b.ls .ros_done
    mov x0, x21                 // sec-rel addr
    mov x1, 0                   // file_off patched later from ElfSec
    sub x2, x22, x21            // size
    mov x3, x19                 // reg_idx
    mov x4, x20                 // stmt*
    mov x5, 0
    bl push_rec_range
    b .ros_done
.ros_nobits:
    ldr x5, [x20, sapphire.SN_KIND]
    cmp x5, sapphire.STMT_RESERVE
    b.eq .ros_nb_resv
    cmp x22, x21
    b.ls .ros_done
    mov x0, x21
    sub x1, x22, x21
    mov x2, x19
    mov x3, x20
    mov x4, 1                   // NOBITS
    bl push_rec_resv
    b .ros_done
.ros_nb_resv:
    ldr x0, [x20, sapphire.SN_OFFSET]
    ldr x1, [x20, sapphire.SN_ARG1]
    mov x2, x19
    mov x3, x20
    mov x4, 1                   // NOBITS
    bl push_rec_resv
    b .ros_done
.ros_resv:
    ldr x0, [x20, sapphire.SN_OFFSET]
    ldr x1, [x20, sapphire.SN_ARG1]
    mov x2, x19
    mov x3, x20
    mov x4, 0
    bl push_rec_resv
.ros_done:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
.ros_noop:
    ret

// ElfLayoutArgs layout (56 bytes): caller-owned parameter record for record_elf_layout(args*)
ELA_SECS    = 0
ELA_SEC_LEN = 8
ELA_R2S     = 16
ELA_REG_LEN = 24
ELA_SHSTR   = 32
ELA_SHOFF   = 40
ELA_TOTLEN  = 48
ELA_SIZE    = 56

contract record_elf_layout
    inputs    x0, x28
    clobbers  x0..x9, flags
    stack_max 192
    stack_net 0
end

// record_elf_layout(x0=ElfLayoutArgs*)
record_elf_layout:
    ldr x9, [x28, sapphire.ST_DEFOGGER_PATH]
    cbz x9, .rel_noop
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    ldr x19, [x0, ELA_SECS]     // secs_ptr
    ldr x20, [x0, ELA_SEC_LEN]  // sec_len
    ldr x21, [x0, ELA_R2S]      // r2s_ptr
    ldr x22, [x0, ELA_REG_LEN]  // reg_len
    ldr x23, [x0, ELA_SHSTR]    // shstr_ptr
    ldr x24, [x0, ELA_SHOFF]    // shoff
    ldr x25, [x0, ELA_TOTLEN]   // total_len

    mov x0, ELFS_SIZE
    bl sys.alloc
    mov x26, x0
    str x26, [x28, sapphire.ST_DFG_ELF]
    str x19, [x26, ELFS_SECS]
    str x20, [x26, ELFS_SEC_LEN]
    str x21, [x26, ELFS_R2S]
    str x22, [x26, ELFS_REG_LEN]
    str x23, [x26, ELFS_SHSTR]
    str x24, [x26, ELFS_SHOFF]
    str x25, [x26, ELFS_TOTLEN]

    // Allocate reloc_counts[sec_len] (u32 each) and populate from SHT_RELA sections
    add x0, x20, 1
    lsl x0, x0, 2
    bl sys.alloc
    str x0, [x26, ELFS_RCNT]
    mov x7, x0                  // rcnt*
    mov x1, 1
.rel_lp:
    cmp x1, x20
    b.ge .rel_done
    mov x2, elf64_obj.ES_STRUCT_SIZE
    madd x3, x1, x2, x19        // ElfSec*
    ldr x4, [x3, elf64_obj.ES_TYPE]
    cmp x4, elf64_obj.SHT_RELA
    b.ne .rel_nx
    ldr x5, [x3, elf64_obj.ES_INFO] // target shndx
    cmp x5, x20
    b.hs .rel_nx
    ldr x6, [x3, elf64_obj.ES_SIZE_B]
    mov x8, 24
    udiv x6, x6, x8             // count = size / 24
    ldr w9, [x7, x5, lsl 2]
    add w9, w9, w6
    str w9, [x7, x5, lsl 2]
.rel_nx:
    add x1, x1, 1
    b .rel_lp
.rel_done:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
.rel_noop:
    ret

// ============================================================================
// Path Prefix Mapping (--path-prefix-map OLD=NEW)
// ============================================================================

PMAP_MAX = 64

align 4
// is_pmap_eq_opt(x0=arg) -> x0=1 if starts with "--remap-path=", else 0
is_pmap_eq_opt:
    adr x1, .ipm_pfx
    mov x2, 0
.ipm_lp:
    ldrb w3, [x1, x2]
    cbz w3, .ipm_yes
    ldrb w4, [x0, x2]
    cmp w3, w4
    b.ne .ipm_no
    add x2, x2, 1
    b .ipm_lp
.ipm_yes:
    mov x0, 1
    ret
.ipm_no:
    mov x0, 0
    ret
.ipm_pfx: byte "--remap-path=", 0

align 4
// add_path_prefix_map(x0=arg_cstr "OLD=NEW") -> x0=1/0
add_path_prefix_map:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0                 // arg
    // Find first '='
    mov x20, x19
.apm_find:
    ldrb w1, [x20]
    cbz w1, .apm_fail
    cmp w1, '='
    b.eq .apm_eq
    add x20, x20, 1
    b .apm_find
.apm_eq:
    sub x21, x20, x19           // old_len
    cbz x21, .apm_fail
    add x22, x20, 1             // new_ptr (NUL-terminated)

    ldr x2, [x28, sapphire.ST_PMAP_LEN]
    cmp x2, PMAP_MAX
    b.ge .apm_fail
    ldr x3, [x28, sapphire.ST_PMAP_OLD]
    cbnz x3, .apm_have_arr
    mov x0, PMAP_MAX * 8
    bl sys.alloc
    str x0, [x28, sapphire.ST_PMAP_OLD]
    mov x0, PMAP_MAX * 8
    bl sys.alloc
    str x0, [x28, sapphire.ST_PMAP_NEW]
.apm_have_arr:
    mov x0, x19
    mov x1, x21
    bl sys.strndup
    ldr x2, [x28, sapphire.ST_PMAP_LEN]
    ldr x3, [x28, sapphire.ST_PMAP_OLD]
    ldr x4, [x28, sapphire.ST_PMAP_NEW]
    str x0,  [x3, x2, lsl 3]
    str x22, [x4, x2, lsl 3]
    add x2, x2, 1
    str x2, [x28, sapphire.ST_PMAP_LEN]
    mov x0, 1
    b .apm_ret
.apm_fail:
    mov x0, 0
.apm_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

align 4
// map_path(x0=path) -> x0=remapped_path (last matching --path-prefix-map wins)
map_path:
    cbz x0, .mp_fast
    ldr x1, [x28, sapphire.ST_PMAP_LEN]
    cbnz x1, .mp_slow
.mp_fast:
    ret
.mp_slow:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    mov x19, x0                 // path
    mov x20, x1                 // count (iterate down to 0)
    ldr x21, [x28, sapphire.ST_PMAP_OLD]
    ldr x22, [x28, sapphire.ST_PMAP_NEW]
.mp_lp:
    cbz x20, .mp_none
    sub x20, x20, 1
    ldr x23, [x21, x20, lsl 3]  // old
    ldr x24, [x22, x20, lsl 3]  // new
    mov x2, 0
.mp_cmp:
    ldrb w3, [x23, x2]
    cbz w3, .mp_pfx_hit
    ldrb w4, [x19, x2]
    cmp w3, w4
    b.ne .mp_lp
    add x2, x2, 1
    b .mp_cmp
.mp_pfx_hit:
    // Check if old ends with '/'
    sub x3, x2, 1
    ldrb w3, [x23, x3]
    cmp w3, '/'
    b.eq .mp_lit
    // Non-slash old: require path[old_len] == '/' or '\0'
    ldrb w4, [x19, x2]
    cbz w4, .mp_exact
    cmp w4, '/'
    b.ne .mp_lp
    add x25, x19, x2            // tail (starts with '/')
    mov x0, x24
    bl sys.strlen
    mov x26, x0                 // new_len
    cbnz x26, .mp_ns_cat
    // new is empty: strip leading '/' from tail
    add x0, x25, 1
    ldrb w5, [x0]
    cbnz w5, .mp_ret
    adr x0, .mp_dot
    b .mp_ret
.mp_ns_cat:
    // Avoid double '//' if new ends with '/'
    sub x3, x26, 1
    ldrb w5, [x24, x3]
    cmp w5, '/'
    b.ne .mp_concat
    add x25, x25, 1
    b .mp_concat
.mp_exact:
    ldrb w5, [x24]
    cbnz w5, .mp_ret_new
    adr x0, .mp_dot
    b .mp_ret
.mp_ret_new:
    mov x0, x24
    b .mp_ret
.mp_lit:
    add x25, x19, x2            // tail after trailing '/'
    mov x0, x24
    bl sys.strlen
    mov x26, x0                 // new_len
    cbnz x26, .mp_concat
    ldrb w5, [x25]
    cbz w5, .mp_ret_dot
    mov x0, x25
    b .mp_ret
.mp_ret_dot:
    adr x0, .mp_dot
    b .mp_ret
.mp_concat:
    // Allocate new_len + strlen(x25) + 1 and concatenate x24 + x25
    mov x0, x25
    bl sys.strlen
    mov x23, x0                 // tail_len
    add x0, x26, x23
    add x0, x0, 1
    bl sys.alloc
    mov x1, 0
.mp_cp1:
    cmp x1, x26
    b.ge .mp_cp2_init
    ldrb w2, [x24, x1]
    strb w2, [x0, x1]
    add x1, x1, 1
    b .mp_cp1
.mp_cp2_init:
    mov x3, 0
.mp_cp2:
    cmp x3, x23
    b.ge .mp_cp_end
    ldrb w2, [x25, x3]
    add x4, x26, x3
    strb w2, [x0, x4]
    add x3, x3, 1
    b .mp_cp2
.mp_cp_end:
    add x4, x26, x23
    strb wzr, [x0, x4]
    b .mp_ret
.mp_none:
    mov x0, x19
.mp_ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret
.mp_dot: byte ".", 0

// ============================================================================
// String Interning, File Resolution & Source Column Extraction
// ============================================================================

align 4
// str_intern(x0=sbuf*, x1=cstr) -> x0=u32_off
str_intern:
    cbz x1, .si_zero
    ldrb w2, [x1]
    cbz w2, .si_zero
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0                 // sbuf*
    mov x20, x1                 // cstr

    // Linear scan existing strings in sbuf starting at offset 1
    ldr x21, [x19, DB_PTR]
    ldr x22, [x19, DB_LEN]
    mov x3, 1
.si_scan:
    cmp x3, x22
    b.ge .si_add
    add x0, x21, x3
    mov x1, x20
    str x3, [sp, -16]!
    bl sys.streq
    ldr x3, [sp], 16
    cbnz x0, .si_found
    // Advance past NUL
.si_skip:
    ldrb w4, [x21, x3]
    add x3, x3, 1
    cbnz w4, .si_skip
    b .si_scan
.si_found:
    mov x0, x3
    b .si_ret
.si_add:
    mov x0, x20
    bl sys.strlen
    mov x21, x0                 // len
    ldr x22, [x19, DB_LEN]      // result offset
    mov x0, x19
    mov x1, x20
    add x2, x21, 1              // include NUL
    bl db_bytes
    mov x0, x22
.si_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret
.si_zero:
    mov x0, 0
    ret

// resolve_file_id(x0=file_ptr) -> x0=file_id or DFG_NONE
resolve_file_id:
    cbz x0, .rfi_none
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0
    ldr x20, [x28, sapphire.ST_MOD_LEN]
    mov x21, 0
.rfi_lp:
    cmp x21, x20
    b.ge .rfi_str
    mov x0, x21
    bl core.mod_ptr
    ldr x1, [x0, sapphire.MOD_PATH]
    cmp x1, x19
    b.eq .rfi_hit
    add x21, x21, 1
    b .rfi_lp
.rfi_str:
    mov x21, 0
.rfi_lp2:
    cmp x21, x20
    b.ge .rfi_nf
    mov x0, x21
    bl core.mod_ptr
    ldr x0, [x0, sapphire.MOD_PATH]
    mov x1, x19
    bl sys.streq
    cbnz x0, .rfi_hit
    add x21, x21, 1
    b .rfi_lp2
.rfi_hit:
    mov x0, x21
    b .rfi_ret
.rfi_nf:
    mov x0, DFG_NONE
.rfi_ret:
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret
.rfi_none:
    mov x0, DFG_NONE
    ret

// find_line_cols(x0=file_id, x1=line, x2=skip_label) -> x0=col(u16), x1=end_col(u16)
find_line_cols:
    ldr x3, [x28, sapphire.ST_MOD_LEN]
    cmp x0, x3
    b.hs .flc_zero
    cbz x1, .flc_zero
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x21, x0                 // file_id
    mov x19, x1                 // target line
    mov x20, x2                 // skip_label

    // Check monotonic line cache [defogger_flc] = {fid, line, ptr}
    ldr x7, [x28, sapphire.ST_DFG_FLC]
    cbnz x7, .flc_chk_cache
    mov x0, 24
    bl sys.alloc
    mov x7, x0
    mov x4, -1
    str x4, [x7, 0]
    str xzr, [x7, 8]
    str xzr, [x7, 16]
    str x7, [x28, sapphire.ST_DFG_FLC]
.flc_chk_cache:
    ldr x8, [x7, 0]             // cached fid
    cmp x8, x21
    b.ne .flc_from_start
    ldr x5, [x7, 8]             // cached line
    cmp x19, x5
    b.lo .flc_from_start
    ldr x4, [x7, 16]            // cached ptr
    cbnz x4, .flc_seek
.flc_from_start:
    mov x0, x21
    bl core.mod_ptr
    ldr x4, [x0, sapphire.MOD_SRC]
    cbz x4, .flc_zret
    mov x5, 1                   // cur_line
.flc_seek:
    cmp x5, x19
    b.eq .flc_save_at
    ldrb w6, [x4], 1
    cbz w6, .flc_zret
    cmp w6, 10
    b.ne .flc_seek
    add x5, x5, 1
    b .flc_seek
.flc_save_at:
    ldr x7, [x28, sapphire.ST_DFG_FLC]
    str x21, [x7, 0]
    str x5,  [x7, 8]
    str x4,  [x7, 16]
.flc_at:
    // x4 points to start of line. Find effective end before \n, \0, or // (outside quotes)
    mov x6, 0                   // i
    mov x7, 0                   // in_quote (0, '"', '\'')
.flc_len:
    ldrb w8, [x4, x6]
    cbz w8, .flc_lend
    cmp w8, 10
    b.eq .flc_lend
    cbnz x7, .flc_inq
    cmp w8, '"'
    b.eq .flc_oq
    cmp w8, '\''
    b.eq .flc_oq
    cmp w8, '/'
    b.ne .flc_ladv
    add x9, x6, 1
    ldrb w10, [x4, x9]
    cmp w10, '/'
    b.eq .flc_lend
    b .flc_ladv
.flc_oq:
    mov x7, x8
    b .flc_ladv
.flc_inq:
    cmp w8, '\\'
    b.ne .flc_iq2
    add x6, x6, 1
    ldrb w8, [x4, x6]
    cbz w8, .flc_lend
    b .flc_ladv
.flc_iq2:
    cmp w8, w7
    b.ne .flc_ladv
    mov x7, 0
.flc_ladv:
    add x6, x6, 1
    b .flc_len

.flc_lend:
    // x6 = effective line length (excluding // comment and \n)
    // Trim leading spaces/tabs -> x8 = start_idx (0-based)
    mov x8, 0
.flc_lws:
    cmp x8, x6
    b.ge .flc_zret
    ldrb w9, [x4, x8]
    cmp w9, ' '
    b.eq .flc_lwsn
    cmp w9, 9
    b.ne .flc_lwsd
.flc_lwsn:
    add x8, x8, 1
    b .flc_lws
.flc_lwsd:
    // If skip_label != 0, check if line begins with <ident>: followed by more tokens
    cbz x20, .flc_rtrim
    mov x9, x8
.flc_lbl:
    cmp x9, x6
    b.ge .flc_rtrim
    ldrb w10, [x4, x9]
    cmp w10, ':'
    b.eq .flc_lbl_col
    cmp w10, ' '
    b.eq .flc_rtrim
    cmp w10, 9
    b.eq .flc_rtrim
    add x9, x9, 1
    b .flc_lbl
.flc_lbl_col:
    add x10, x9, 1
.flc_lbl_ws:
    cmp x10, x6
    b.ge .flc_rtrim
    ldrb w11, [x4, x10]
    cmp w11, ' '
    b.eq .flc_lbl_wsn
    cmp w11, 9
    b.ne .flc_lbl_use
.flc_lbl_wsn:
    add x10, x10, 1
    b .flc_lbl_ws
.flc_lbl_use:
    mov x8, x10

.flc_rtrim:
    // Trim trailing spaces/tabs/cr -> x6 = end_excl
.flc_rws:
    cmp x6, x8
    b.le .flc_zret
    sub x9, x6, 1
    ldrb w10, [x4, x9]
    cmp w10, ' '
    b.eq .flc_rwsn
    cmp w10, 9
    b.eq .flc_rwsn
    cmp w10, 13
    b.ne .flc_ok
.flc_rwsn:
    mov x6, x9
    b .flc_rws

.flc_ok:
    add x0, x8, 1               // 1-based col
    mov x1, x6                  // 1-based inclusive end_col (== end_excl)
    mov x9, 65535
    cmp x0, x9
    csel x0, x9, x0, hi
    cmp x1, x9
    csel x1, x9, x1, hi
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret
.flc_zret:
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
.flc_zero:
    mov x0, 0
    mov x1, 0
    ret

// ============================================================================
// Helper: emit one 56-byte Range entry into db
// emit_range_row(x0=db*, x1=sbuf*, x2=RecRange*, x3=sec_id, x4=sym_map*)
// ============================================================================

align 4
emit_range_row:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0                 // rdb*
    mov x20, x1                 // sbuf*
    mov x21, x2                 // RecRange*
    mov x22, x3                 // section_id
    mov x23, x4                 // sym_map* (u32[ST_SYM_LEN])

    ldr x24, [x21, RR_STMT]     // Stmt* (may be 0 for ELF_META)

    // If this is a shader STMT_DATA range, record its Defogger range index in matching RecShader
    cbz x24, .err_hdr_emit
    ldr x5, [x28, sapphire.ST_DFG_SHLEN]
    cbz x5, .err_hdr_emit
    ldr x6, [x24, sapphire.SN_KIND]
    cmp x6, sapphire.STMT_DATA
    b.ne .err_hdr_emit
    ldr x6, [x24, sapphire.SN_ARG2]   // DataItem*
    ldr x7, [x28, sapphire.ST_DFG_SHADERS]
    mov x8, 0
.err_sh_lp:
    cmp x8, x5
    b.ge .err_hdr_emit
    lsl x9, x8, 7                   // * 128 (RS_SIZE)
    add x9, x7, x9
    ldr x10, [x9, RS_DATA_ITEM]
    cmp x10, x6
    b.ne .err_sh_nx
    ldr x10, [x19, DB_LEN]
    mov x11, DFG_RANGE_SZ
    udiv x10, x10, x11
    str x10, [x9, RS_HOST_RNG]
    b .err_hdr_emit
.err_sh_nx:
    add x8, x8, 1
    b .err_sh_lp

.err_hdr_emit:
    // 0x00 addr, 0x08 file_off, 0x10 size, 0x14 section_id
    mov x0, x19
    ldr x1, [x21, RR_ADDR]
    bl db_u64
    mov x0, x19
    ldr x1, [x21, RR_FOFF]
    bl db_u64
    mov x0, x19
    ldr x1, [x21, RR_SIZE_B]
    bl db_u32
    mov x0, x19
    mov x1, x22
    bl db_u32

    cbz x24, .err_meta

    // Resolve file_id, line, col, end_col
    ldr x0, [x24, sapphire.SN_FILE]
    bl resolve_file_id
    mov x25, x0                 // file_id
    ldr x26, [x24, sapphire.SN_LINE]
    mov x0, x25
    mov x1, x26
    mov x2, 1                   // skip leading label:
    bl find_line_cols
    mov x27, x0                 // col
    str x1, [sp, -16]!          // save end_col

    // 0x18 file_id, 0x1C line, 0x20 col, 0x22 end_col
    mov x0, x19
    mov x1, x25
    bl db_u32
    mov x0, x19
    mov x1, x26
    bl db_u32
    mov x0, x19
    mov x1, x27
    bl db_u16
    ldr x1, [sp], 16
    mov x0, x19
    bl db_u16

    // 0x24 mod_id, 0x28 region_id
    mov x0, x19
    ldr x1, [x24, sapphire.SN_MOD]
    bl db_u32
    ldr x1, [x21, RR_REG]
    cmp x1, 0
    b.ge .err_reg_ok
    ldr x1, [x24, sapphire.SN_SRC_REG]
    cmp x1, 0
    b.ge .err_reg_ok
    mov x1, DFG_NONE
.err_reg_ok:
    mov x0, x19
    bl db_u32

    // 0x2C expansion_id
    mov x0, x19
    ldr x1, [x24, sapphire.SN_EXP_ID]
    bl db_u32

    // 0x30 scope_sym_id
    ldr x5, [x24, sapphire.SN_SCOPE]
    mov x1, DFG_NONE
    cmp x5, 0
    b.lt .err_scp_wr
    ldr x6, [x28, sapphire.ST_SYM_LEN]
    cmp x5, x6
    b.ge .err_scp_wr
    ldr w1, [x23, x5, lsl 2]
.err_scp_wr:
    mov x0, x19
    bl db_u32

    // 0x34 stmt_kind
    ldr x5, [x24, sapphire.SN_KIND]
    mov x1, RK_DATA
    cmp x5, sapphire.STMT_INSN
    b.ne .err_k1
    mov x1, RK_INSN
    b .err_kwr
.err_k1:
    cmp x5, sapphire.STMT_FILL
    b.ne .err_k2
    mov x1, RK_FILL
    b .err_kwr
.err_k2:
    cmp x5, sapphire.STMT_ALIGN
    b.ne .err_k3
    mov x1, RK_ALIGN_PAD
    b .err_kwr
.err_k3:
    cmp x5, sapphire.STMT_PADTO
    b.ne .err_kwr
    mov x1, RK_PADTO_PAD
.err_kwr:
    mov x0, x19
    bl db_u8

    // 0x35 isa_bits
    ldr x5, [x24, sapphire.SN_KIND]
    mov x1, 0
    cmp x5, sapphire.STMT_INSN
    b.ne .err_bwr
    ldr x1, [x24, sapphire.SN_BITS]
.err_bwr:
    mov x0, x19
    bl db_u8

    // 0x36 flags: bit 0 = SUGAR, bit 1 = MECH_CALL
    mov x1, 0
    ldr x5, [x24, sapphire.SN_SUGAR]
    cbz x5, .err_f1
    orr x1, x1, 1
.err_f1:
    ldr x5, [x24, sapphire.SN_MECH_CALL]
    cbz x5, .err_f2
    orr x1, x1, 2
.err_f2:
    mov x0, x19
    bl db_u16
    b .err_ret

.err_meta:
    // Synthetic ELF_META range: file_id=NONE, line=0, col=0, end_col=0, mod=NONE, reg=NONE, exp=0, scope=NONE, kind=RK_ELF_META, bits=0, flags=0
    mov x0, x19
    mov x1, DFG_NONE
    bl db_u32
    mov x0, x19
    mov x1, 0
    bl db_u32
    mov x0, x19
    mov x1, 0
    bl db_u32                   // col=0, end_col=0
    mov x0, x19
    mov x1, DFG_NONE
    bl db_u32                   // mod_id
    mov x0, x19
    mov x1, DFG_NONE
    bl db_u32                   // region_id
    mov x0, x19
    mov x1, 0
    bl db_u32                   // expansion_id
    mov x0, x19
    mov x1, DFG_NONE
    bl db_u32                   // scope_sym_id
    mov x0, x19
    mov x1, RK_ELF_META
    bl db_u8
    mov x0, x19
    mov x1, 0
    bl db_u8
    mov x0, x19
    mov x1, 0
    bl db_u16

.err_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

// ============================================================================
// GPU Shader Provenance Recording & Table Serialization
// ============================================================================

// record_shader_emit(x0=data_item_ptr, x1=ShaderDecl*, x2=gpu_target_id, x3=ShaderMeta*,
//                    x4=ShaderProvSink*, x5=emit_file, x6=emit_line, x7=emit_exp_id)
align 4
record_shader_emit:
    ldr x9, [x28, sapphire.ST_DEFOGGER_PATH]
    cbz x9, .rse_noop
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0                 // data_item_ptr
    mov x20, x1                 // ShaderDecl*
    mov x21, x2                 // gpu_target_id
    mov x22, x3                 // ShaderMeta*
    mov x23, x4                 // ShaderProvSink*
    mov x24, x5                 // emit_file
    mov x25, x6                 // emit_line
    mov x26, x7                 // emit_exp_id

    ldr x8, [x28, sapphire.ST_DFG_SHADERS]
    cbnz x8, .rse_chk_cap
    mov x0, 32 * RS_SIZE
    bl sys.alloc
    str x0, [x28, sapphire.ST_DFG_SHADERS]
    str xzr, [x28, sapphire.ST_DFG_SHLEN]
    mov x1, 32
    str x1, [x28, sapphire.ST_DFG_SHCAP]
    mov x8, x0
    b .rse_write

.rse_chk_cap:
    ldr x9, [x28, sapphire.ST_DFG_SHLEN]
    ldr x10, [x28, sapphire.ST_DFG_SHCAP]
    cmp x9, x10
    b.lt .rse_write
    lsl x10, x10, 1
    str x10, [x28, sapphire.ST_DFG_SHCAP]
    lsl x0, x10, 7              // * 128 (RS_SIZE)
    bl sys.alloc
    ldr x11, [x28, sapphire.ST_DFG_SHADERS]
    ldr x9, [x28, sapphire.ST_DFG_SHLEN]
    lsl x12, x9, 4              // qwords = len * 16
    mov x13, 0
.rse_cp:
    cmp x13, x12
    b.ge .rse_cpd
    ldr x14, [x11, x13, lsl 3]
    str x14, [x0, x13, lsl 3]
    add x13, x13, 1
    b .rse_cp
.rse_cpd:
    str x0, [x28, sapphire.ST_DFG_SHADERS]
    mov x8, x0

.rse_write:
    ldr x9, [x28, sapphire.ST_DFG_SHLEN]
    lsl x10, x9, 7
    add x27, x8, x10            // RecShader*
    add x9, x9, 1
    str x9, [x28, sapphire.ST_DFG_SHLEN]

    str x19, [x27, RS_DATA_ITEM]
    str x20, [x27, RS_DECL]
    str x21, [x27, RS_TARGET]
    str x23, [x27, RS_PROV]
    str x24, [x27, RS_EMIT_FILE]
    str x25, [x27, RS_EMIT_LINE]
    str x26, [x27, RS_EMIT_EXP]
    ldr x10, [x22, shdr.SMETA_SIZE]
    str x10, [x27, RS_CODE_SIZE]
    ldr x10, [x22, shdr.SMETA_OP_COUNT]
    str x10, [x27, RS_OP_COUNT]
    ldr x10, [x22, shdr.SMETA_FULLREGS]
    str x10, [x27, RS_FULLREGS]
    ldr x10, [x22, shdr.SMETA_CONSTVEC4S]
    str x10, [x27, RS_CONSTVEC4]
    ldr x10, [x22, shdr.SMETA_LOCAL_X]
    str x10, [x27, RS_LOCAL_X]
    ldr x10, [x22, shdr.SMETA_LOCAL_Y]
    str x10, [x27, RS_LOCAL_Y]
    ldr x10, [x22, shdr.SMETA_LOCAL_Z]
    str x10, [x27, RS_LOCAL_Z]
    ldr x10, [x22, shdr.SMETA_BSTACK]
    str x10, [x27, RS_BSTACK]
    mov w10, DFG_NONE
    str x10, [x27, RS_HOST_RNG]

    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
.rse_noop:
    ret

// build_gpu_tables(x0=sbuf*, x1=shbuf*, x2=shrbuf*, x3=shrgbuf*)
//   -> x0=sh_cnt, x1=shr_cnt, x2=shrg_cnt
align 4
build_gpu_tables:
    stp x29, x30, [sp, -224]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    // Locals:
    // [sp,  88] = sbuf*, [sp, 96] = shbuf*, [sp, 104] = shrbuf*, [sp, 112] = shrgbuf*
    // [sp, 120] = sh_cnt, [sp, 128] = shr_cnt, [sp, 136] = shrg_cnt
    // [sp, 144] = decl_file_id, [sp, 152] = range_start, [sp, 160] = reg_start, [sp, 168] = i
    // [sp, 176] = src_ptr (cursor at src_line), [sp, 184] = src_line (1-based)
    // [sp, 192] = cache_line, [sp, 200] = cache_col, [sp, 208] = cache_ecol
    str x0, [sp, 88]
    str x1, [sp, 96]
    str x2, [sp, 104]
    str x3, [sp, 112]
    str xzr, [sp, 120]
    str xzr, [sp, 128]
    str xzr, [sp, 136]
    str xzr, [sp, 168]

.bgt_lp:
    ldr x19, [sp, 168]          // i
    ldr x4, [x28, sapphire.ST_DFG_SHLEN]
    cmp x19, x4
    b.ge .bgt_done
    ldr x5, [x28, sapphire.ST_DFG_SHADERS]
    lsl x6, x19, 7
    add x20, x5, x6             // x20 = RecShader*
    ldr x6, [x20, RS_HOST_RNG]
    mov w7, DFG_NONE
    cmp x6, x7
    b.eq .bgt_nx                // skip GC-pruned / unplaced shader

    ldr x21, [x20, RS_DECL]     // x21 = ShaderDecl*
    ldr x22, [x20, RS_PROV]     // x22 = ShaderProvSink*

    // Resolve decl_file_id and init O(file_size) line cursor for this shader
    ldr x0, [x21, shdr.SD_FILE]
    bl resolve_file_id
    str x0, [sp, 144]           // decl_file_id
    str xzr, [sp, 176]          // src_ptr = 0
    mov x4, 1
    str x4,  [sp, 184]          // src_line = 1
    str xzr, [sp, 192]          // cache_line = 0
    str xzr, [sp, 200]          // cache_col = 0
    str xzr, [sp, 208]          // cache_ecol = 0
    ldr x4, [x28, sapphire.ST_MOD_LEN]
    cmp x0, x4
    b.hs .bgt_src_done
    bl core.mod_ptr
    ldr x4, [x0, sapphire.MOD_SRC]
    str x4, [sp, 176]
.bgt_src_done:

    // Record range_start & reg_start
    ldr x4, [sp, 128]
    str x4, [sp, 152]
    ldr x4, [sp, 136]
    str x4, [sp, 160]

    // ---- Emit SHADER_RANGES for this shader ----
    cbz x22, .bgt_regs
    ldr x23, [x22, shir.ShaderProvSink.recs]
    cbz x23, .bgt_regs
    ldr x24, [x22, shir.ShaderProvSink.rec_cnt]
    mov x25, 0                  // j = 0
.bgt_rlp:
    cmp x25, x24
    b.ge .bgt_regs
    add x26, x23, x25, lsl 4    // ShaderProvRec*
    ldr w27, [x26, shir.ShaderProvRec.ir_op_idx]
    mov w4, DFG_NONE
    cmp w27, w4
    b.eq .bgt_r_gen
    ldr x5, [x21, shdr.SD_OP_LEN]
    cmp x27, x5
    b.hs .bgt_r_gen
    // Valid IR op -> resolve (file_id, line, col, end_col, exp_id) using monotonic line cursor
    ldr x4, [sp, 144]           // file_id
    ldr x5, [x21, shdr.SD_OP_LINES]
    ldr w6, [x5, x27, lsl 2]    // target line
    ldr x7, [sp, 192]           // cache_line
    cmp x6, x7
    b.ne .bgt_r_seek
    ldr x0, [sp, 200]           // cache_col
    ldr x1, [sp, 208]           // cache_ecol
    b .bgt_r_have_cols
.bgt_r_seek:
    ldr x8, [sp, 176]           // src_ptr
    cbz x8, .bgt_r_fallback
    ldr x9, [sp, 184]           // src_line
    cmp x6, x9
    b.lo .bgt_r_fallback
.bgt_r_adv:
    cmp x9, x6
    b.eq .bgt_r_at
    ldrb w10, [x8], 1
    cbz w10, .bgt_r_eof
    cmp w10, 10
    b.ne .bgt_r_adv
    add x9, x9, 1
    b .bgt_r_adv
.bgt_r_eof:
    mov x0, 0
    mov x1, 0
    b .bgt_r_cache
.bgt_r_at:
    str x8, [sp, 176]
    str x9, [sp, 184]
    // Compute 1-based col & end_col on line at x8 (trimming leading/trailing ws and // comments)
    mov x10, 0                  // len
.bgt_r_len:
    ldrb w11, [x8, x10]
    cbz w11, .bgt_r_ld
    cmp w11, 10
    b.eq .bgt_r_ld
    cmp w11, 13
    b.eq .bgt_r_ld
    cmp w11, 47                 // '/'
    b.ne .bgt_r_lnx
    add x12, x10, 1
    ldrb w12, [x8, x12]
    cmp w12, 47
    b.eq .bgt_r_ld
.bgt_r_lnx:
    add x10, x10, 1
    b .bgt_r_len
.bgt_r_ld:
    // Trim trailing spaces/tabs
.bgt_r_tr:
    cbz x10, .bgt_r_eof
    sub x12, x10, 1
    ldrb w11, [x8, x12]
    cmp w11, 32
    b.eq .bgt_r_trd
    cmp w11, 9
    b.ne .bgt_r_st
.bgt_r_trd:
    sub x10, x10, 1
    b .bgt_r_tr
.bgt_r_st:
    // Skip leading spaces/tabs
    mov x12, 0
.bgt_r_sk:
    cmp x12, x10
    b.ge .bgt_r_eof
    ldrb w11, [x8, x12]
    cmp w11, 32
    b.eq .bgt_r_skn
    cmp w11, 9
    b.ne .bgt_r_got
.bgt_r_skn:
    add x12, x12, 1
    b .bgt_r_sk
.bgt_r_got:
    add x0, x12, 1              // 1-based col
    mov x1, x10                 // 1-based inclusive end_col
    b .bgt_r_cache
.bgt_r_fallback:
    str x4, [sp, -16]!
    str x6, [sp, 8]
    mov x0, x4
    mov x1, x6
    mov x2, 0
    bl find_line_cols
    ldr x4, [sp, 0]
    ldr x6, [sp, 8]
    add sp, sp, 16
.bgt_r_cache:
    str x6, [sp, 192]
    str x0, [sp, 200]
    str x1, [sp, 208]
.bgt_r_have_cols:
    str x4, [sp, -32]!
    str x6, [sp, 8]
    str x0, [sp, 16]
    str x1, [sp, 24]
    ldr x19, [sp, 104 + 32]     // shrbuf*
    mov x0, x19
    ldr x1, [sp, 120 + 32]      // shader_id
    bl db_u32                   // 0x00 shader_id
    mov x0, x19
    ldr w1, [x26, shir.ShaderProvRec.byte_off]
    bl db_u32                   // 0x04 byte_off
    mov x0, x19
    ldr w1, [x26, shir.ShaderProvRec.byte_len]
    bl db_u32                   // 0x08 byte_len
    mov x0, x19
    mov w1, w27
    bl db_u32                   // 0x0C ir_op_idx
    mov x0, x19
    ldr x1, [sp, 0]             // file_id
    bl db_u32                   // 0x10 file_id
    mov x0, x19
    ldr x1, [sp, 8]             // line
    bl db_u32                   // 0x14 line
    mov x0, x19
    ldr x1, [sp, 16]            // col
    bl db_u16                   // 0x18 col
    mov x0, x19
    ldr x1, [sp, 24]            // end_col
    bl db_u16                   // 0x1A end_col
    add sp, sp, 32
    mov x0, x19
    ldr x1, [x21, shdr.SD_EXP_ID]
    bl db_u32                   // 0x1C exp_id
    b .bgt_r_tail

.bgt_r_gen:
    ldr x19, [sp, 104]          // shrbuf*
    mov x0, x19
    ldr x1, [sp, 120]           // shader_id
    bl db_u32                   // 0x00 shader_id
    mov x0, x19
    ldr w1, [x26, shir.ShaderProvRec.byte_off]
    bl db_u32                   // 0x04 byte_off
    mov x0, x19
    ldr w1, [x26, shir.ShaderProvRec.byte_len]
    bl db_u32                   // 0x08 byte_len
    mov x0, x19
    mov w1, DFG_NONE
    bl db_u32                   // 0x0C ir_op_idx
    mov x0, x19
    mov w1, DFG_NONE
    bl db_u32                   // 0x10 file_id
    mov x0, x19
    mov x1, 0
    bl db_u32                   // 0x14 line
    mov x0, x19
    mov x1, 0
    bl db_u16                   // 0x18 col
    mov x0, x19
    mov x1, 0
    bl db_u16                   // 0x1A end_col
    mov x0, x19
    mov x1, 0
    bl db_u32                   // 0x1C exp_id

.bgt_r_tail:
    mov x0, x19
    ldr w1, [x26, shir.ShaderProvRec.flags]
    bl db_u32                   // 0x20 flags
    mov x0, x19
    mov x1, 0
    bl db_u32                   // 0x24 origin_set_start
    mov x0, x19
    mov x1, 0
    bl db_u32                   // 0x28 origin_set_count
    mov x0, x19
    mov x1, 0
    bl db_u32                   // 0x2C reserved
    ldr x4, [sp, 128]
    add x4, x4, 1
    str x4, [sp, 128]
    add x25, x25, 1
    b .bgt_rlp

    // ---- Emit SHADER_REGS for this shader ----
.bgt_regs:
    cbz x22, .bgt_sh_row
    ldr x23, [x22, shir.ShaderProvSink.regs]
    cbz x23, .bgt_sh_row
    ldr x24, [x22, shir.ShaderProvSink.reg_cnt]
    mov x25, 0                  // k = 0
.bgt_glp:
    cmp x25, x24
    b.ge .bgt_sh_row
    add x26, x23, x25, lsl 4    // ShaderRegRec*

    // Find optional alias_str for vreg in ShaderDecl.SD_ALIASES
    mov x27, 0                  // alias_str = 0
    ldrh w4, [x26, shir.ShaderRegRec.vreg]
    mov w5, shir.SHREG_VREG_NONE
    cmp w4, w5
    b.eq .bgt_g_emit
    ldr x6, [x21, shdr.SD_ALIASES]
    ldr x7, [x21, shdr.SD_ALIAS_LEN]
    mov x8, 0
    mov x9, shdr.SA_SIZE
.bgt_al_lp:
    cmp x8, x7
    b.ge .bgt_g_emit
    madd x10, x8, x9, x6
    ldr x11, [x10, shdr.SA_KIND]
    cbnz x11, .bgt_al_nx            // SH_ALIAS_VREG == 0
    ldr x11, [x10, shdr.SA_INDEX]
    cmp x11, x4
    b.ne .bgt_al_nx
    ldr x0, [sp, 88]            // sbuf*
    ldr x1, [x10, shdr.SA_NAME]
    bl str_intern
    mov x27, x0
    b .bgt_g_emit
.bgt_al_nx:
    add x8, x8, 1
    b .bgt_al_lp

.bgt_g_emit:
    ldr x19, [sp, 112]          // shrgbuf*
    mov x0, x19
    ldr x1, [sp, 120]           // shader_id
    bl db_u32                   // 0x00 shader_id
    mov x0, x19
    ldr w1, [x26, shir.ShaderRegRec.start_off]
    bl db_u32                   // 0x04 start_off
    mov x0, x19
    ldr w1, [x26, shir.ShaderRegRec.end_off]
    bl db_u32                   // 0x08 end_off
    mov x0, x19
    ldrh w1, [x26, shir.ShaderRegRec.vreg]
    bl db_u16                   // 0x0C vreg
    mov x0, x19
    ldrb w1, [x26, shir.ShaderRegRec.hw_class]
    bl db_u8                    // 0x0E hw_class
    mov x0, x19
    ldrb w1, [x26, shir.ShaderRegRec.flags]
    bl db_u8                    // 0x0F flags
    mov x0, x19
    ldr w1, [x26, shir.ShaderRegRec.hw_reg]
    bl db_u32                   // 0x10 hw_reg
    mov x0, x19
    mov x1, x27
    bl db_u32                   // 0x14 alias_str
    mov x0, x19
    mov w1, DFG_NONE
    bl db_u32                   // 0x18 first_ir_op
    mov x0, x19
    mov w1, DFG_NONE
    bl db_u32                   // 0x1C last_ir_op
    ldr x4, [sp, 136]
    add x4, x4, 1
    str x4, [sp, 136]
    add x25, x25, 1
    b .bgt_glp

    // ---- Emit SHADERS row (80 bytes) ----
.bgt_sh_row:
    // Build qualified name "<mod_name>.<shader_name>"
    ldr x0, [x21, shdr.SD_MOD]
    bl core.mod_ptr
    ldr x0, [x0, sapphire.MOD_NAME]
    ldr x1, [x21, shdr.SD_NAME]
    bl sys.str_join_dot
    mov x1, x0
    ldr x0, [sp, 88]            // sbuf*
    bl str_intern
    mov x25, x0                 // name_str

    ldr x0, [x20, RS_EMIT_FILE]
    bl resolve_file_id
    mov x26, x0                 // emit_file_id

    ldr x19, [sp, 96]           // shbuf*
    mov x0, x19
    ldr x1, [sp, 120]
    bl db_u32                   // 0x00 shader_id
    mov x0, x19
    mov x1, x25
    bl db_u32                   // 0x04 name_str
    mov x0, x19
    ldr x1, [x21, shdr.SD_MOD]
    bl db_u32                   // 0x08 mod_id
    mov x0, x19
    mov x1, x26
    bl db_u32                   // 0x0C emit_file_id
    mov x0, x19
    ldr x1, [x20, RS_EMIT_LINE]
    bl db_u32                   // 0x10 emit_line
    mov x0, x19
    ldr x1, [x20, RS_EMIT_EXP]
    bl db_u32                   // 0x14 emit_exp_id
    mov x0, x19
    ldr x1, [x20, RS_HOST_RNG]
    bl db_u32                   // 0x18 host_range_idx
    mov x0, x19
    ldr w1, [x21, shdr.SD_STAGE]
    bl db_u8                    // 0x1C stage
    mov x0, x19
    ldr x1, [x20, RS_TARGET]
    bl db_u8                    // 0x1D gpu_target
    mov x0, x19
    mov x1, 0
    bl db_u16                   // 0x1E flags
    mov x0, x19
    ldr x1, [x20, RS_CODE_SIZE]
    bl db_u32                   // 0x20 code_size
    mov x0, x19
    ldr x1, [x20, RS_OP_COUNT]
    bl db_u32                   // 0x24 op_count
    mov x0, x19
    ldr x1, [x20, RS_FULLREGS]
    bl db_u32                   // 0x28 full_regs
    mov x0, x19
    ldr x1, [x20, RS_CONSTVEC4]
    bl db_u32                   // 0x2C const_vec4s
    mov x0, x19
    ldr x1, [x20, RS_LOCAL_X]
    bl db_u32                   // 0x30 local_x
    mov x0, x19
    ldr x1, [x20, RS_LOCAL_Y]
    bl db_u32                   // 0x34 local_y
    mov x0, x19
    ldr x1, [x20, RS_LOCAL_Z]
    bl db_u32                   // 0x38 local_z
    mov x0, x19
    ldr x1, [sp, 152]           // range_start
    bl db_u32                   // 0x3C range_start
    mov x0, x19
    ldr x4, [sp, 128]
    ldr x5, [sp, 152]
    sub x1, x4, x5              // range_count
    bl db_u32                   // 0x40 range_count
    mov x0, x19
    ldr x1, [sp, 160]           // reg_start
    bl db_u32                   // 0x44 reg_start
    mov x0, x19
    ldr x4, [sp, 136]
    ldr x5, [sp, 160]
    sub x1, x4, x5              // reg_count
    bl db_u32                   // 0x48 reg_count
    mov x0, x19
    ldr x1, [x20, RS_BSTACK]
    bl db_u32                   // 0x4C branch_stack

    ldr x4, [sp, 120]
    add x4, x4, 1
    str x4, [sp, 120]

.bgt_nx:
    ldr x4, [sp, 168]
    add x4, x4, 1
    str x4, [sp, 168]
    b .bgt_lp

.bgt_done:
    ldr x0, [sp, 120]
    ldr x1, [sp, 128]
    ldr x2, [sp, 136]
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 224
    ret

// ============================================================================
// Main Serializer: write_defogger_file() -> x0=err (0=ok, nonzero=error)
// Runs BEFORE --expand/--list/--map while ST_OUT_BUF holds exact emitted binary.
// ============================================================================

// Local frame layout for write_defogger_file (sp offsets):
//   0..23    : sbuf   (STRINGS)
//   24..47   : fbuf   (FILES)
//   48..71   : rgbuf  (REGIONS)
//   72..95   : ebuf   (EXPANSIONS)
//   96..119  : rnbuf  (RANGES)
//   120..143 : rsbuf  (RESERVATIONS)
//   144..167 : sybuf  (SYMBOLS)
//   168..191 : ctbuf  (CONTRACTS)
//   192..215 : frbuf  (FRAMES)
//   216..239 : scbuf  (SECTIONS)
//   240..263 : outbuf (final Defogger file)
//   264..295 : img_hash[32]
//   296      : sym_map* (u32[ST_SYM_LEN] raw_sym -> dfg_sym_id or DFG_NONE)
//   304      : sym_ct*  (u32[ST_SYM_LEN] raw_sym -> dfg_ct_id or DFG_NONE)
//   312      : sym_cnt  (u64)
//   320      : rng_cnt  (u64)
//   328      : rsv_cnt  (u64)
//   336      : sec_cnt  (u64)
//   344      : hdr_flags (u64)
//   352..399 : tmp_rec (RecRange, 48 bytes)
//   400..527 : tmp_name (128 bytes for qualified symbol names)
//   528..559 : file_hash[32]
// Total local stack = 560 bytes

align 4
write_defogger_file:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    sub sp, sp, 656

    // Ensure expansion table has root sentinel
    bl ensure_exp_init

    // Init all growable buffers
    add x0, sp, 0
    mov x1, 16384
    bl db_init
    add x0, sp, 0
    mov x1, 0                   // leading NUL byte at offset 0
    bl db_u8

    add x0, sp, 24
    mov x1, 4096
    bl db_init
    add x0, sp, 48
    mov x1, 4096
    bl db_init
    add x0, sp, 72
    mov x1, 8192
    bl db_init
    add x0, sp, 96
    mov x1, 32768
    bl db_init
    add x0, sp, 120
    mov x1, 4096
    bl db_init
    add x0, sp, 144
    mov x1, 16384
    bl db_init
    add x0, sp, 168
    mov x1, 4096
    bl db_init
    add x0, sp, 192
    mov x1, 4096
    bl db_init
    add x0, sp, 216
    mov x1, 4096
    bl db_init
    add x0, sp, 240
    mov x1, 65536
    bl db_init
    add x0, sp, 560             // shbuf (SHADERS)
    mov x1, 1024
    bl db_init
    add x0, sp, 584             // shrbuf (SHADER_RANGES)
    mov x1, 4096
    bl db_init
    add x0, sp, 608             // shrgbuf (SHADER_REGS)
    mov x1, 2048
    bl db_init

    str xzr, [sp, 312]          // sym_cnt
    str xzr, [sp, 320]          // rng_cnt
    str xzr, [sp, 328]          // rsv_cnt
    str xzr, [sp, 336]          // sec_cnt
    str xzr, [sp, 344]          // hdr_flags
    str xzr, [sp, 632]          // sh_cnt
    str xzr, [sp, 640]          // shr_cnt
    str xzr, [sp, 648]          // shrg_cnt

    // 1. Compute SHA-256 of emitted binary image ST_OUT_BUF[0..ST_OUT_LEN)
    ldr x0, [x28, sapphire.ST_OUT_BUF]
    ldr x1, [x28, sapphire.ST_OUT_LEN]
    add x2, sp, 264
    bl sha256_compute

    // Allocate sym_map and sym_ct arrays filled with DFG_NONE
    ldr x19, [x28, sapphire.ST_SYM_LEN]
    add x0, x19, 1
    lsl x0, x0, 2
    bl sys.alloc
    str x0, [sp, 296]           // sym_map
    mov x1, x0
    mov w2, DFG_NONE
    mov x3, 0
.wk_im1:
    cmp x3, x19
    b.hi .wk_im1d
    str w2, [x1, x3, lsl 2]
    add x3, x3, 1
    b .wk_im1
.wk_im1d:
    add x0, x19, 1
    lsl x0, x0, 2
    bl sys.alloc
    str x0, [sp, 304]           // sym_ct
    mov x1, x0
    mov w2, DFG_NONE
    mov x3, 0
.wk_im2:
    cmp x3, x19
    b.hi .wk_im2d
    str w2, [x1, x3, lsl 2]
    add x3, x3, 1
    b .wk_im2
.wk_im2d:

    // 2. Build FILES table from ST_MODS[0..ST_MOD_LEN)
    mov x19, 0
    ldr x20, [x28, sapphire.ST_MOD_LEN]
.wk_flp:
    cmp x19, x20
    b.ge .wk_fld
    mov x0, x19
    bl core.mod_ptr
    mov x21, x0                 // Module*

    ldr x0, [x21, sapphire.MOD_PATH]
    bl map_path
    mov x1, x0
    add x0, sp, 0
    bl str_intern
    mov x22, x0
    ldr x0, [x21, sapphire.MOD_NORM]
    bl map_path
    bl sys.path_normalize
    mov x1, x0
    add x0, sp, 0
    bl str_intern
    mov x23, x0
    add x0, sp, 0
    ldr x1, [x21, sapphire.MOD_NAME]
    bl str_intern
    mov x24, x0

    ldr x25, [x21, sapphire.MOD_SRC]
    mov x26, 0
    cbz x25, .wk_fhash
    mov x0, x25
    bl sys.strlen
    mov x26, x0
.wk_fhash:
    mov x0, x25
    mov x1, x26
    add x2, sp, 528
    bl sha256_compute

    add x0, sp, 24
    mov x1, x22
    bl db_u32
    add x0, sp, 24
    mov x1, x23
    bl db_u32
    add x0, sp, 24
    mov x1, x24
    bl db_u32
    add x0, sp, 24
    mov x1, x26
    bl db_u32
    add x0, sp, 24
    add x1, sp, 528
    mov x2, 32
    bl db_bytes

    add x19, x19, 1
    b .wk_flp
.wk_fld:

    // 3. Build REGIONS table from ST_REGIONS[0..ST_REG_LEN)
    mov x19, 0
    ldr x20, [x28, sapphire.ST_REG_LEN]
.wk_rlp:
    cmp x19, x20
    b.ge .wk_rld
    mov x0, x19
    bl core.reg_ptr
    mov x21, x0                 // RegRec*

    add x0, sp, 0
    ldr x1, [x21, sapphire.RG_NAME]
    bl str_intern
    mov x22, x0                 // name_str

    // attrs: bits 0..3 from RG_ATTRS, bit 4 = EMITTED, bit 5 = ADDR_ONLY
    ldr x23, [x21, sapphire.RG_ATTRS]
    and x23, x23, 0x0F
    ldr x4, [x21, sapphire.RG_EMITTED]
    cbz x4, .wk_ra1
    orr x23, x23, 16
.wk_ra1:
    ldr x4, [x21, sapphire.RG_ATTRS]
    tst x4, sapphire.REG_ATTR_ADDRESS
    b.eq .wk_ra2
    orr x23, x23, 32
.wk_ra2:

    // elf_shndx
    mov x24, DFG_NONE
    ldr x5, [x28, sapphire.ST_DFG_ELF]
    cbz x5, .wk_rshd
    ldr x6, [x5, ELFS_R2S]
    ldr x7, [x5, ELFS_REG_LEN]
    cmp x19, x7
    b.ge .wk_rshd
    ldr x8, [x6, x19, lsl 3]
    cmp x8, 0
    b.lt .wk_rshd
    mov x24, x8
.wk_rshd:

    // Compute region size: in ELF mode RG_DATA_LEN; in raw mode sum RecRanges for this region
    ldr x25, [x21, sapphire.RG_DATA_LEN]
    ldr x5, [x28, sapphire.ST_OUT_FMT]
    cmp x5, sapphire.FMT_ELF64_OBJ
    b.eq .wk_rszd
    mov x25, 0
    ldr x6, [x28, sapphire.ST_DFG_RANGES]
    ldr x7, [x28, sapphire.ST_DFG_RLEN]
    mov x8, 0
.wk_rsz_lp:
    cmp x8, x7
    b.ge .wk_rszd
    mov x9, RR_SIZE
    madd x10, x8, x9, x6
    ldr x11, [x10, RR_REG]
    cmp x11, x19
    b.ne .wk_rsz_nx
    ldr x12, [x10, RR_SIZE_B]
    add x25, x25, x12
.wk_rsz_nx:
    add x8, x8, 1
    b .wk_rsz_lp
.wk_rszd:

    add x0, sp, 48
    mov x1, x22
    bl db_u32                   // name_str
    add x0, sp, 48
    ldr x1, [x21, sapphire.RG_MOD]
    bl db_u32                   // mod_id
    add x0, sp, 48
    mov x1, x23
    bl db_u32                   // attrs
    add x0, sp, 48
    mov x1, x24
    bl db_u32                   // elf_shndx
    add x0, sp, 48
    ldr x1, [x21, sapphire.RG_ALIGN]
    bl db_u64                   // align_v
    add x0, sp, 48
    mov x1, 0                   // vaddr (0 unless address-only)
    bl db_u64
    add x0, sp, 48
    mov x1, x25
    bl db_u64                   // size

    add x19, x19, 1
    b .wk_rlp
.wk_rld:

    // 4. Build EXPANSIONS table from ST_EXP_BUF[0..ST_EXP_LEN)
    mov x19, 0
    ldr x20, [x28, sapphire.ST_EXP_LEN]
    ldr x21, [x28, sapphire.ST_EXP_BUF]
.wk_elp:
    cmp x19, x20
    b.ge .wk_eld
    mov x9, RE_SIZE
    madd x22, x19, x9, x21      // RecExp*

    ldr x0, [x22, RE_FILE]
    bl resolve_file_id
    mov x23, x0                 // file_id
    ldr x24, [x22, RE_LINE]
    mov x0, x23
    mov x1, x24
    mov x2, 0
    bl find_line_cols
    mov x25, x0                 // col
    mov x26, x1                 // end_col

    ldr x1, [x22, RE_NAME]
    ldr x2, [x22, RE_KIND]
    cmp x2, EXP_INCLUDE
    b.ne .wk_en_int
    mov x0, x1
    bl map_path
    mov x1, x0
.wk_en_int:
    add x0, sp, 0
    bl str_intern
    mov x27, x0                 // name_str

    add x0, sp, 72
    ldr x1, [x22, RE_PARENT]
    bl db_u32                   // parent_id
    add x0, sp, 72
    ldr x1, [x22, RE_KIND]
    bl db_u16                   // kind
    add x0, sp, 72
    mov x1, x25
    bl db_u16                   // col
    add x0, sp, 72
    mov x1, x23
    bl db_u32                   // file_id
    add x0, sp, 72
    mov x1, x24
    bl db_u32                   // line
    add x0, sp, 72
    mov x1, x27
    bl db_u32                   // name_str
    add x0, sp, 72
    mov x1, x26
    bl db_u16                   // end_col
    add x0, sp, 72
    mov x1, 0
    bl db_u16                   // flags
    add x0, sp, 72
    ldr x1, [x22, RE_DETAIL]
    bl db_u64                   // detail

    add x19, x19, 1
    b .wk_elp
.wk_eld:

    // 5a. Pre-pass: assign dfg_sym_id for all emitted/placed symbols & externs
    mov x19, 0
    ldr x20, [x28, sapphire.ST_SYM_LEN]
    ldr x21, [sp, 296]          // sym_map*
    mov x22, 0                  // dfg_sym_id counter
.wk_sm_lp:
    cmp x19, x20
    b.ge .wk_sm_d
    mov x0, x19
    bl core.sym_ptr
    mov x23, x0                 // Symbol*
    ldr x4, [x23, sapphire.SM_KIND]
    cmp x4, sapphire.SYM_CONST
    b.eq .wk_sm_nx              // skip constants from symbol table
    cmp x4, sapphire.SYM_EXTERN
    b.eq .wk_sm_keep
    // Check if placed (addr_def != 0)
    ldr x5, [x23, sapphire.SM_ADDR_DEF]
    cbz x5, .wk_sm_nx
    // If symbol belongs to a region in elf64-obj or unemitted region, check emitted
    ldr x6, [x23, sapphire.SM_REG_IDX]
    cmp x6, 0
    b.lt .wk_sm_keep
    mov x0, x6
    bl core.reg_ptr
    ldr x7, [x0, sapphire.RG_EMITTED]
    cbnz x7, .wk_sm_keep
    ldr x7, [x0, sapphire.RG_ATTRS]
    tst x7, sapphire.REG_ATTR_ADDRESS
    b.eq .wk_sm_nx
.wk_sm_keep:
    str w22, [x21, x19, lsl 2]
    add x22, x22, 1
.wk_sm_nx:
    add x19, x19, 1
    b .wk_sm_lp
.wk_sm_d:
    str x22, [sp, 312]          // sym_cnt

    // 5b. Build CONTRACTS table and record raw_sym -> contract_id in sym_ct
    mov x19, 0
    ldr x20, [x28, sapphire.ST_CONTRACT_LEN]
    cbz x20, .wk_ctd
    ldr x4, [sp, 344]
    orr x4, x4, DFG_FLG_HAS_CONTRACTS
    str x4, [sp, 344]
.wk_ctlp:
    cmp x19, x20
    b.ge .wk_ctd
    ldr x5, [x28, sapphire.ST_CONTRACTS]
    mov x6, sapphire.CT_SIZE
    madd x21, x19, x6, x5       // ContractDecl*

    // Find matching raw symbol by (mod_idx, sym_name)
    ldr x22, [x21, sapphire.CT_MOD]
    ldr x23, [x21, sapphire.CT_NAME]
    mov x24, DFG_NONE          // matched dfg sym_id
    mov x25, 0                  // req_cpu_tier
    mov x26, 0                  // raw sym loop
    ldr x27, [x28, sapphire.ST_SYM_LEN]
.wk_ctf:
    cmp x26, x27
    b.ge .wk_ctfd
    mov x0, x26
    bl core.sym_ptr
    mov x4, x0
    ldr x5, [x4, sapphire.SM_MOD]
    cmp x5, x22
    b.ne .wk_ctfn
    ldr x5, [x4, sapphire.SM_KIND]
    cmp x5, sapphire.SYM_LABEL
    b.ne .wk_ctfn
    ldr x0, [x4, sapphire.SM_NAME]
    mov x1, x23
    str x4, [sp, -16]!
    bl sys.streq
    ldr x4, [sp], 16
    cbz x0, .wk_ctfn
    // Matched raw symbol x26!
    ldr x6, [sp, 296]           // sym_map*
    ldr w24, [x6, x26, lsl 2]
    ldr x6, [sp, 304]           // sym_ct*
    str w19, [x6, x26, lsl 2]
    // Fetch req_cpu_tier from symbol's region if any
    ldr x7, [x4, sapphire.SM_REG_IDX]
    cmp x7, 0
    b.lt .wk_ctfd
    mov x0, x7
    bl core.reg_ptr
    ldr x25, [x0, sapphire.RG_REQS]
    b .wk_ctfd
.wk_ctfn:
    add x26, x26, 1
    b .wk_ctf
.wk_ctfd:
    add x0, sp, 0
    mov x1, x23
    bl str_intern
    mov x26, x0                 // name_str
    ldr x0, [x21, sapphire.CT_FILE]
    bl resolve_file_id
    mov x27, x0                 // file_id

    add x0, sp, 168
    mov x1, x24
    bl db_u32                   // 0x00 sym_id
    add x0, sp, 168
    mov x1, x22
    bl db_u32                   // 0x04 mod_id
    add x0, sp, 168
    mov x1, x26
    bl db_u32                   // 0x08 name_str
    add x0, sp, 168
    mov x1, x27
    bl db_u32                   // 0x0C file_id
    add x0, sp, 168
    ldr x1, [x21, sapphire.CT_LINE]
    bl db_u32                   // 0x10 line
    add x0, sp, 168
    ldr x1, [x21, sapphire.CT_FLAGS]
    bl db_u32                   // 0x14 flags
    add x0, sp, 168
    ldr x1, [x21, sapphire.CT_IN_MASK]
    bl db_u64                   // 0x18 in_gp
    add x0, sp, 168
    ldr x1, [x21, sapphire.CT_IN_VEC]
    bl db_u64                   // 0x20 in_vec
    add x0, sp, 168
    ldr x1, [x21, sapphire.CT_OUT_MASK]
    bl db_u64                   // 0x28 out_gp
    add x0, sp, 168
    ldr x1, [x21, sapphire.CT_OUT_VEC]
    bl db_u64                   // 0x30 out_vec
    add x0, sp, 168
    ldr x1, [x21, sapphire.CT_CLOB_MASK]
    bl db_u64                   // 0x38 clob_gp
    add x0, sp, 168
    ldr x1, [x21, sapphire.CT_CLOB_VEC]
    bl db_u64                   // 0x40 clob_vec
    add x0, sp, 168
    ldr x1, [x21, sapphire.CT_STACK_MAX]
    bl db_u64                   // 0x48 stack_max
    add x0, sp, 168
    ldr x1, [x21, sapphire.CT_STACK_NET]
    bl db_u64                   // 0x50 stack_net
    add x0, sp, 168
    mov x1, x25
    bl db_u64                   // 0x58 req_cpu_tier

    add x19, x19, 1
    b .wk_ctlp
.wk_ctd:

    // 5c. Build SYMBOLS table
    mov x19, 0
    ldr x20, [x28, sapphire.ST_SYM_LEN]
.wk_sylp:
    cmp x19, x20
    b.ge .wk_syd
    ldr x4, [sp, 296]           // sym_map*
    ldr w5, [x4, x19, lsl 2]
    cmn w5, 1
    b.eq .wk_synx

    mov x0, x19
    bl core.sym_ptr
    mov x21, x0                 // Symbol*

    // Compute symbol size: in ELF mode SM_SYM_SIZE; in raw mode distance to next placed SYM_LABEL
    ldr x22, [x21, sapphire.SM_SYM_SIZE]
    ldr x5, [x28, sapphire.ST_OUT_FMT]
    cmp x5, sapphire.FMT_ELF64_OBJ
    b.eq .wk_syszd
    ldr x5, [x21, sapphire.SM_KIND]
    cbnz x5, .wk_syszd          // only SYM_LABEL == 0
    ldr x6, [x21, sapphire.SM_ADDR]
    ldr x7, [x28, sapphire.ST_ORG]
    ldr x8, [x28, sapphire.ST_OUT_LEN]
    add x7, x7, x8              // end_addr = org + image_size
    cmp x6, x7
    b.hs .wk_syszd
    mov x22, x7                 // best_next = end_addr
    mov x9, 0
.wk_sysz_lp:
    cmp x9, x20
    b.ge .wk_sysz_sub
    ldr x10, [sp, 296]
    ldr w11, [x10, x9, lsl 2]
    cmn w11, 1
    b.eq .wk_sysz_n
    mov x0, x9
    stp x6, x7, [sp, -32]!
    str x9, [sp, 16]
    bl core.sym_ptr
    ldr x9, [sp, 16]
    ldp x6, x7, [sp], 32
    ldr x11, [x0, sapphire.SM_KIND]
    cbnz x11, .wk_sysz_n
    ldr x12, [x0, sapphire.SM_ADDR]
    cmp x12, x6
    b.ls .wk_sysz_n
    cmp x12, x22
    b.hs .wk_sysz_n
    mov x22, x12
.wk_sysz_n:
    add x9, x9, 1
    b .wk_sysz_lp
.wk_sysz_sub:
    sub x22, x22, x6
.wk_syszd:

    // Intern short name_str (for PRIVATE_LABEL format ".L<id>")
    ldr x5, [x21, sapphire.SM_KIND]
    cmp x5, sapphire.SYM_PRIVATE_LABEL
    b.eq .wk_sy_priv
    add x0, sp, 0
    ldr x1, [x21, sapphire.SM_NAME]
    bl str_intern
    mov x23, x0                 // name_str

    // Build qual_name_str: "<mod>.<name>" for LABEL/ALIAS, else same as name_str
    ldr x5, [x21, sapphire.SM_KIND]
    cmp x5, sapphire.SYM_LABEL
    b.eq .wk_sy_qual
    cmp x5, sapphire.SYM_ALIAS
    b.ne .wk_sy_noq
.wk_sy_qual:
    ldr x0, [x21, sapphire.SM_MOD]
    bl core.mod_ptr
    ldr x1, [x0, sapphire.MOD_NAME]
    add x2, sp, 400             // tmp_name[128]
    mov x3, 0
.wk_q1:
    cmp x3, 60
    b.ge .wk_q1d
    ldrb w4, [x1, x3]
    cbz w4, .wk_q1d
    strb w4, [x2, x3]
    add x3, x3, 1
    b .wk_q1
.wk_q1d:
    mov w4, '.'
    strb w4, [x2, x3]
    add x3, x3, 1
    ldr x1, [x21, sapphire.SM_NAME]
    mov x5, 0
.wk_q2:
    cmp x3, 126
    b.ge .wk_q2d
    ldrb w4, [x1, x5]
    cbz w4, .wk_q2d
    strb w4, [x2, x3]
    add x3, x3, 1
    add x5, x5, 1
    b .wk_q2
.wk_q2d:
    strb wzr, [x2, x3]
    add x0, sp, 0
    add x1, sp, 400
    bl str_intern
    mov x24, x0                 // qual_name_str
    b .wk_sy_nmd
.wk_sy_noq:
    mov x24, x23
    b .wk_sy_nmd

.wk_sy_priv:
    // Format ".L<x19>" into tmp_name
    add x0, sp, 400
    mov w1, '.'
    strb w1, [x0], 1
    mov w1, 'L'
    strb w1, [x0], 1
    mov x1, x19
    bl frames.buf_u64
    add x0, sp, 0
    add x1, sp, 400
    bl str_intern
    mov x23, x0
    mov x24, x0
.wk_sy_nmd:

    // section_id
    mov x25, 0
    ldr x6, [x21, sapphire.SM_REG_IDX]
    ldr x5, [x28, sapphire.ST_DFG_ELF]
    cbz x5, .wk_sy_secd
    cmp x6, 0
    b.lt .wk_sy_secd
    ldr x7, [x5, ELFS_R2S]
    ldr x8, [x5, ELFS_REG_LEN]
    cmp x6, x8
    b.ge .wk_sy_secd
    ldr x9, [x7, x6, lsl 3]
    cmp x9, 0
    b.lt .wk_sy_secd
    mov x25, x9
.wk_sy_secd:

    ldr x0, [x21, sapphire.SM_FILE]
    bl resolve_file_id
    mov x26, x0                 // file_id

    // Write 56-byte Symbol row
    add x0, sp, 144
    ldr x1, [x21, sapphire.SM_ADDR]
    bl db_u64                   // 0x00 addr
    add x0, sp, 144
    mov x1, x22
    bl db_u64                   // 0x08 size
    add x0, sp, 144
    mov x1, x23
    bl db_u32                   // 0x10 name_str
    add x0, sp, 144
    mov x1, x24
    bl db_u32                   // 0x14 qual_name_str
    add x0, sp, 144
    ldr x1, [x21, sapphire.SM_MOD]
    bl db_u32                   // 0x18 mod_id
    ldr x1, [x21, sapphire.SM_REG_IDX]
    cmp x1, 0
    mov x4, DFG_NONE
    csel x1, x4, x1, lt
    add x0, sp, 144
    bl db_u32                   // 0x1C region_id
    add x0, sp, 144
    mov x1, x25
    bl db_u32                   // 0x20 section_id
    add x0, sp, 144
    mov x1, x26
    bl db_u32                   // 0x24 file_id
    add x0, sp, 144
    ldr x1, [x21, sapphire.SM_LINE]
    bl db_u32                   // 0x28 line
    add x0, sp, 144
    ldr x1, [x21, sapphire.SM_KIND]
    bl db_u8                    // 0x2C kind
    add x0, sp, 144
    ldr x1, [x21, sapphire.SM_OBJ_META]
    and x1, x1, 0x1F
    bl db_u8                    // 0x2D flags
    add x0, sp, 144
    mov x1, 0
    bl db_u16                   // 0x2E reserved

    // 0x30 parent_sym_id
    ldr x5, [x21, sapphire.SM_PARENT]
    mov x1, DFG_NONE
    cmp x5, 0
    b.lt .wk_syp_wr
    cmp x5, x20
    b.ge .wk_syp_wr
    ldr x6, [sp, 296]
    ldr w1, [x6, x5, lsl 2]
.wk_syp_wr:
    add x0, sp, 144
    bl db_u32

    // 0x34 contract_id
    ldr x6, [sp, 304]
    ldr w1, [x6, x19, lsl 2]
    add x0, sp, 144
    bl db_u32

.wk_synx:
    add x19, x19, 1
    b .wk_sylp
.wk_syd:

    // 6. Build FRAMES table from ST_FRAMES_BUF[0..ST_FRAMES_LEN)
    mov x19, 0
    ldr x20, [x28, sapphire.ST_FRAMES_LEN]
    cbz x20, .wk_frd
    ldr x4, [sp, 344]
    orr x4, x4, DFG_FLG_HAS_FRAMES
    str x4, [sp, 344]
    ldr x21, [x28, sapphire.ST_FRAMES_BUF]
.wk_frlp:
    cmp x19, x20
    b.ge .wk_frd
    mov x5, RF_SIZE
    madd x22, x19, x5, x21      // RecFrame*
    ldr x0, [x22, RF_FILE]
    bl resolve_file_id
    mov x23, x0                 // file_id
    ldr x5, [x22, RF_SCOPE]
    mov x24, DFG_NONE
    cmp x5, 0
    b.lt .wk_frs_ok
    ldr x6, [x28, sapphire.ST_SYM_LEN]
    cmp x5, x6
    b.ge .wk_frs_ok
    ldr x7, [sp, 296]
    ldr w24, [x7, x5, lsl 2]
.wk_frs_ok:
    add x0, sp, 192
    ldr x1, [x22, RF_FID]
    bl db_u32
    add x0, sp, 192
    mov x1, x23
    bl db_u32
    add x0, sp, 192
    ldr x1, [x22, RF_LINE]
    bl db_u32
    add x0, sp, 192
    mov x1, x24
    bl db_u32
    add x0, sp, 192
    ldr x1, [x22, RF_FRSZ]
    bl db_u32
    add x0, sp, 192
    ldr x1, [x22, RF_LOCSZ]
    bl db_u32
    add x0, sp, 192
    ldr x1, [x22, RF_SAVAREA]
    bl db_u32
    add x0, sp, 192
    ldr x1, [x22, RF_SAVBASE]
    bl db_u32
    add x0, sp, 192
    ldr x1, [x22, RF_GPMASK]
    bl db_u64
    add x0, sp, 192
    ldr x1, [x22, RF_VECMASK]
    bl db_u64
    add x19, x19, 1
    b .wk_frlp
.wk_frd:

    // 7. Build SECTIONS & RANGES tables
    ldr x5, [x28, sapphire.ST_OUT_FMT]
    cmp x5, sapphire.FMT_ELF64_OBJ
    b.eq .wk_elf_ranges

    // ---- 7a. RAW MODE RANGES ----
    mov x19, 0
    ldr x20, [x28, sapphire.ST_DFG_RLEN]
    ldr x21, [x28, sapphire.ST_DFG_RANGES]
.wk_rr_lp:
    cmp x19, x20
    b.ge .wk_rr_d
    mov x5, RR_SIZE
    madd x2, x19, x5, x21
    add x0, sp, 96              // rnbuf
    add x1, sp, 0               // sbuf
    mov x3, 0                   // section_id = 0
    ldr x4, [sp, 296]           // sym_map*
    bl emit_range_row
    add x19, x19, 1
    b .wk_rr_lp
.wk_rr_d:
    str x20, [sp, 320]          // rng_cnt
    b .wk_resv

    // ---- 7b. ELF64-OBJ SECTIONS + RANGES ----
.wk_elf_ranges:
    ldr x4, [sp, 344]
    orr x4, x4, DFG_FLG_ELF_SECTIONS
    str x4, [sp, 344]
    ldr x21, [x28, sapphire.ST_DFG_ELF]
    cbz x21, .wk_resv

    ldr x22, [x21, ELFS_SECS]
    ldr x23, [x21, ELFS_SEC_LEN]
    ldr x24, [x21, ELFS_R2S]
    ldr x25, [x21, ELFS_REG_LEN]
    ldr x26, [x21, ELFS_SHSTR]
    ldr x27, [x21, ELFS_RCNT]

    // Emit SECTIONS table (shndx 1..sec_len-1)
    mov x19, 1
.wk_sclp:
    cmp x19, x23
    b.ge .wk_scd
    mov x5, elf64_obj.ES_STRUCT_SIZE
    madd x20, x19, x5, x22      // ElfSec*

    // Find reg_id matching shndx == x19
    mov x6, DFG_NONE
    mov x7, 0
.wk_freg:
    cmp x7, x25
    b.ge .wk_fregd
    ldr x8, [x24, x7, lsl 3]
    cmp x8, x19
    b.ne .wk_fregn
    mov x6, x7
    b .wk_fregd
.wk_fregn:
    add x7, x7, 1
    b .wk_freg
.wk_fregd:
    str x6, [sp, -16]!          // save reg_id

    // Intern section name from shstrtab
    ldr x7, [x20, elf64_obj.ES_NAME]
    add x1, x26, x7
    add x0, sp, 16              // sbuf (shifted by +16 due to push)
    bl str_intern
    mov x7, x0                  // name_str
    ldr x6, [sp], 16            // reg_id

    ldr w8, [x27, x19, lsl 2]   // reloc_count
    cbz w8, .wk_sc_nr
    ldr x9, [sp, 344]
    orr x9, x9, DFG_FLG_HAS_RELOCS
    str x9, [sp, 344]
.wk_sc_nr:
    add x0, sp, 216
    mov x1, x19
    bl db_u32                   // shndx
    add x0, sp, 216
    mov x1, x7
    bl db_u32                   // name_str
    add x0, sp, 216
    ldr x1, [x20, elf64_obj.ES_TYPE]
    bl db_u32                   // sh_type
    add x0, sp, 216
    mov x1, x6
    bl db_u32                   // reg_id
    add x0, sp, 216
    ldr x1, [x20, elf64_obj.ES_FLAGS]
    bl db_u64                   // sh_flags
    add x0, sp, 216
    ldr x1, [x20, elf64_obj.ES_OFFSET]
    bl db_u64                   // file_offset
    add x0, sp, 216
    ldr x1, [x20, elf64_obj.ES_SIZE_B]
    bl db_u64                   // size
    add x0, sp, 216
    mov x1, x8
    bl db_u32                   // reloc_count
    add x0, sp, 216
    mov x1, 0
    bl db_u32                   // reserved

    ldr x9, [sp, 336]
    add x9, x9, 1
    str x9, [sp, 336]
    add x19, x19, 1
    b .wk_sclp
.wk_scd:

    // Emit complete file-covering RANGES for ELF64 object
    // Walk sections 1..sec_len-1 (they are in ascending ES_OFFSET order)
    mov x27, 0                  // file cursor = 0
    mov x19, 1                  // shndx
.wk_er_lp:
    cmp x19, x23
    b.ge .wk_er_tail
    mov x5, elf64_obj.ES_STRUCT_SIZE
    madd x20, x19, x5, x22      // ElfSec*
    ldr x6, [x20, elf64_obj.ES_TYPE]
    cmp x6, elf64_obj.SHT_NOBITS
    b.eq .wk_er_nx
    ldr x7, [x20, elf64_obj.ES_SIZE_B]
    cbz x7, .wk_er_nx
    ldr x8, [x20, elf64_obj.ES_OFFSET]

    // Gap before this section (ELF header or inter-section alignment pad)?
    cmp x8, x27
    b.ls .wk_er_sec
    add x2, sp, 352             // tmp_rec
    str x27, [x2, RR_ADDR]
    str x27, [x2, RR_FOFF]
    sub x9, x8, x27
    str x9,  [x2, RR_SIZE_B]
    mov x9, -1
    str x9,  [x2, RR_REG]
    str xzr, [x2, RR_STMT]
    str xzr, [x2, RR_FLAGS]
    add x0, sp, 96
    add x1, sp, 0
    mov x3, 0                   // section_id = 0
    ldr x4, [sp, 296]
    bl emit_range_row
    ldr x9, [sp, 320]
    add x9, x9, 1
    str x9, [sp, 320]
    ldr x27, [x20, elf64_obj.ES_OFFSET]

.wk_er_sec:
    // Check if this section maps to a user region
    mov x6, -1
    mov x7, 0
.wk_er_fr:
    cmp x7, x25
    b.ge .wk_er_frd
    ldr x8, [x24, x7, lsl 3]
    cmp x8, x19
    b.ne .wk_er_frn
    mov x6, x7
    b .wk_er_frd
.wk_er_frn:
    add x7, x7, 1
    b .wk_er_fr
.wk_er_frd:
    cmp x6, 0
    b.lt .wk_er_meta_sec

    // User region x6: emit all recorded RecRanges belonging to region x6
    ldr x8, [x20, elf64_obj.ES_OFFSET] // sec_foff
    ldr x9, [x28, sapphire.ST_DFG_RANGES]
    ldr x10, [x28, sapphire.ST_DFG_RLEN]
    mov x11, 0
.wk_er_ur:
    cmp x11, x10
    b.ge .wk_er_ur_end
    mov x12, RR_SIZE
    madd x13, x11, x12, x9
    ldr x14, [x13, RR_REG]
    cmp x14, x6
    b.ne .wk_er_urn
    // Patch file_off = sec_foff + sec_rel_addr
    ldr x15, [x13, RR_ADDR]
    add x15, x15, x8
    str x15, [x13, RR_FOFF]
    // Emit range row
    stp x6, x8, [sp, -48]!
    stp x9, x10, [sp, 16]
    str x11, [sp, 32]
    add x0, sp, 96 + 48
    add x1, sp, 0 + 48
    mov x2, x13
    mov x3, x19                 // section_id = shndx
    ldr x4, [sp, 296 + 48]
    bl emit_range_row
    ldr x11, [sp, 32]
    ldp x9, x10, [sp, 16]
    ldp x6, x8, [sp], 48
    ldr x12, [sp, 320]
    add x12, x12, 1
    str x12, [sp, 320]
    mov x12, RR_SIZE
    madd x13, x11, x12, x9
    ldr x14, [x13, RR_FOFF]
    ldr x15, [x13, RR_SIZE_B]
    add x27, x14, x15
.wk_er_urn:
    add x11, x11, 1
    b .wk_er_ur
.wk_er_ur_end:
    // Ensure cursor reaches end of section
    ldr x8, [x20, elf64_obj.ES_OFFSET]
    ldr x7, [x20, elf64_obj.ES_SIZE_B]
    add x8, x8, x7
    cmp x8, x27
    b.ls .wk_er_nx
    add x2, sp, 352
    sub x9, x27, x8
    add x9, x9, x7              // sec_rel_off = cursor - sec_foff
    str x9,  [x2, RR_ADDR]
    str x27, [x2, RR_FOFF]
    sub x9, x8, x27
    str x9,  [x2, RR_SIZE_B]
    mov x9, -1
    str x9,  [x2, RR_REG]
    str xzr, [x2, RR_STMT]
    str xzr, [x2, RR_FLAGS]
    add x0, sp, 96
    add x1, sp, 0
    mov x3, x19
    ldr x4, [sp, 296]
    bl emit_range_row
    ldr x9, [sp, 320]
    add x9, x9, 1
    str x9, [sp, 320]
    ldr x8, [x20, elf64_obj.ES_OFFSET]
    ldr x7, [x20, elf64_obj.ES_SIZE_B]
    add x27, x8, x7
    b .wk_er_nx

.wk_er_meta_sec:
    // Synthetic ELF section (.symtab, .strtab, .rela.*, .shstrtab)
    ldr x8, [x20, elf64_obj.ES_OFFSET]
    ldr x7, [x20, elf64_obj.ES_SIZE_B]
    add x2, sp, 352
    str xzr, [x2, RR_ADDR]      // sec_rel_off = 0
    str x8,  [x2, RR_FOFF]
    str x7,  [x2, RR_SIZE_B]
    mov x9, -1
    str x9,  [x2, RR_REG]
    str xzr, [x2, RR_STMT]
    str xzr, [x2, RR_FLAGS]
    add x0, sp, 96
    add x1, sp, 0
    mov x3, x19                 // section_id = shndx
    ldr x4, [sp, 296]
    bl emit_range_row
    ldr x9, [sp, 320]
    add x9, x9, 1
    str x9, [sp, 320]
    ldr x8, [x20, elf64_obj.ES_OFFSET]
    ldr x7, [x20, elf64_obj.ES_SIZE_B]
    add x27, x8, x7

.wk_er_nx:
    add x19, x19, 1
    b .wk_er_lp

.wk_er_tail:
    // Trailing alignment + Section Header Table [cursor, image_size)
    ldr x8, [x28, sapphire.ST_OUT_LEN]
    cmp x8, x27
    b.ls .wk_resv
    add x2, sp, 352
    str x27, [x2, RR_ADDR]
    str x27, [x2, RR_FOFF]
    sub x9, x8, x27
    str x9,  [x2, RR_SIZE_B]
    mov x9, -1
    str x9,  [x2, RR_REG]
    str xzr, [x2, RR_STMT]
    str xzr, [x2, RR_FLAGS]
    add x0, sp, 96
    add x1, sp, 0
    mov x3, 0                   // section_id = 0
    ldr x4, [sp, 296]
    bl emit_range_row
    ldr x9, [sp, 320]
    add x9, x9, 1
    str x9, [sp, 320]

    // 8. Build RESERVATIONS table (first collect REG_ATTR_ADDRESS reserves, then serialize ST_DFG_RESV)
.wk_resv:
    mov x19, 0
    ldr x20, [x28, sapphire.ST_REG_LEN]
.wk_ar_lp:
    cmp x19, x20
    b.ge .wk_ar_d
    mov x0, x19
    bl core.reg_ptr
    mov x21, x0
    ldr x4, [x21, sapphire.RG_ATTRS]
    tst x4, sapphire.REG_ATTR_ADDRESS
    b.eq .wk_ar_nx
    ldr x4, [x21, sapphire.RG_FROM_IMP]
    cbnz x4, .wk_ar_nx
    ldr x22, [x21, sapphire.RG_STMTS]
    ldr x23, [x21, sapphire.RG_STMT_LEN]
    mov x24, 0
.wk_ar_sl:
    cmp x24, x23
    b.ge .wk_ar_nx
    mov x5, sapphire.SN_SIZE
    madd x25, x24, x5, x22
    ldr x6, [x25, sapphire.SN_KIND]
    cmp x6, sapphire.STMT_RESERVE
    b.ne .wk_ar_sn
    ldr x0, [x25, sapphire.SN_OFFSET]
    ldr x1, [x25, sapphire.SN_SIZE_B]
    mov x2, x19
    mov x3, x25
    mov x4, 2                   // ADDR_ONLY
    bl push_rec_resv
.wk_ar_sn:
    add x24, x24, 1
    b .wk_ar_sl
.wk_ar_nx:
    add x19, x19, 1
    b .wk_ar_lp
.wk_ar_d:
    mov x19, 0
    ldr x20, [x28, sapphire.ST_DFG_RESV_LEN]
    ldr x21, [x28, sapphire.ST_DFG_RESV]
.wk_rvlp:
    cmp x19, x20
    b.ge .wk_rvd
    mov x5, RR_SIZE
    madd x22, x19, x5, x21
    ldr x23, [x22, RR_STMT]

    // section_id from reg_idx if ELF
    mov x24, 0
    ldr x6, [x22, RR_REG]
    ldr x5, [x28, sapphire.ST_DFG_ELF]
    cbz x5, .wk_rv_sd
    cmp x6, 0
    b.lt .wk_rv_sd
    ldr x7, [x5, ELFS_R2S]
    ldr x8, [x5, ELFS_REG_LEN]
    cmp x6, x8
    b.ge .wk_rv_sd
    ldr x9, [x7, x6, lsl 3]
    cmp x9, 0
    b.lt .wk_rv_sd
    mov x24, x9
.wk_rv_sd:
    ldr x0, [x23, sapphire.SN_FILE]
    bl resolve_file_id
    mov x25, x0
    ldr x26, [x23, sapphire.SN_LINE]
    mov x0, x25
    mov x1, x26
    mov x2, 1
    bl find_line_cols
    mov x27, x0
    str x1, [sp, -16]!

    add x0, sp, 120 + 16
    ldr x1, [x22, RR_ADDR]
    bl db_u64                   // 0x00 vaddr
    add x0, sp, 120 + 16
    ldr x1, [x22, RR_SIZE_B]
    bl db_u64                   // 0x08 size
    add x0, sp, 120 + 16
    mov x1, x24
    bl db_u32                   // 0x10 section_id
    add x0, sp, 120 + 16
    mov x1, x25
    bl db_u32                   // 0x14 file_id
    add x0, sp, 120 + 16
    mov x1, x26
    bl db_u32                   // 0x18 line
    add x0, sp, 120 + 16
    mov x1, x27
    bl db_u16                   // 0x1C col
    ldr x1, [sp], 16
    add x0, sp, 120
    bl db_u16                   // 0x1E end_col
    add x0, sp, 120
    ldr x1, [x23, sapphire.SN_MOD]
    bl db_u32                   // 0x20 mod_id
    ldr x1, [x22, RR_REG]
    cmp x1, 0
    mov x4, DFG_NONE
    csel x1, x4, x1, lt
    add x0, sp, 120
    bl db_u32                   // 0x24 region_id
    add x0, sp, 120
    ldr x1, [x23, sapphire.SN_EXP_ID]
    bl db_u32                   // 0x28 expansion_id
    add x0, sp, 120
    ldr x1, [x22, RR_FLAGS]
    bl db_u32                   // 0x2C flags

    add x19, x19, 1
    b .wk_rvlp
.wk_rvd:
    str x20, [sp, 328]          // rsv_cnt

    // 8b. Build optional GPU shader provenance tables (SHADERS, SHADER_RANGES, SHADER_REGS)
    add x0, sp, 0
    add x1, sp, 560
    add x2, sp, 584
    add x3, sp, 608
    bl build_gpu_tables
    str x0, [sp, 632]           // sh_cnt
    str x1, [sp, 640]           // shr_cnt
    str x2, [sp, 648]           // shrg_cnt
    cbz x0, .wk_no_sh_flg
    ldr x5, [sp, 344]
    orr x5, x5, DFG_FLG_HAS_SHADERS
    str x5, [sp, 344]
.wk_no_sh_flg:

    // 9. Assemble final Defogger file in outbuf ([sp+240])
    ldr x4, [x28, sapphire.ST_GC_ENABLED]
    cbz x4, .wk_no_gc
    ldr x5, [sp, 344]
    orr x5, x5, DFG_FLG_GC_ENABLED
    str x5, [sp, 344]
.wk_no_gc:

    // Count tables: 6 required (STRINGS, FILES, REGIONS, EXPANSIONS, RANGES, SYMBOLS)
    // + optional RESERVATIONS, CONTRACTS, FRAMES, SECTIONS, SHADERS, SHADER_RANGES, SHADER_REGS
    mov x19, 6                  // table_count
    ldr x4, [sp, 328]           // rsv_cnt
    cbz x4, .wk_tc1
    add x19, x19, 1
.wk_tc1:
    ldr x4, [x28, sapphire.ST_CONTRACT_LEN]
    cbz x4, .wk_tc2
    add x19, x19, 1
.wk_tc2:
    ldr x4, [x28, sapphire.ST_FRAMES_LEN]
    cbz x4, .wk_tc3
    add x19, x19, 1
.wk_tc3:
    ldr x4, [sp, 336]           // sec_cnt
    cbz x4, .wk_tc4
    add x19, x19, 1
.wk_tc4:
    ldr x4, [sp, 632]           // sh_cnt
    cbz x4, .wk_tc5
    add x19, x19, 1
.wk_tc5:
    ldr x4, [sp, 640]           // shr_cnt
    cbz x4, .wk_tc6
    add x19, x19, 1
.wk_tc6:
    ldr x4, [sp, 648]           // shrg_cnt
    cbz x4, .wk_tc7
    add x19, x19, 1
.wk_tc7:

    // Write 80-byte header
    add x0, sp, 240
    movi x1, DFG_MAGIC
    bl db_u32                   // 0x00 magic
    add x0, sp, 240
    mov x1, DFG_VERSION
    bl db_u16                   // 0x04 version
    add x0, sp, 240
    mov x1, DFG_HDR_SIZE
    bl db_u16                   // 0x06 header_size
    add x0, sp, 240
    ldr x1, [sp, 344]
    bl db_u32                   // 0x08 flags
    add x0, sp, 240
    mov x1, x19
    bl db_u32                   // 0x0C table_count
    add x0, sp, 240
    ldr x1, [x28, sapphire.ST_ARCH]
    bl db_u8                    // 0x10 arch
    add x0, sp, 240
    mov x1, 64                  // default bits
    bl db_u8                    // 0x11 bits
    add x0, sp, 240
    ldr x1, [x28, sapphire.ST_ABI]
    bl db_u8                    // 0x12 abi
    add x0, sp, 240
    ldr x1, [x28, sapphire.ST_OUT_FMT]
    bl db_u8                    // 0x13 out_fmt
    add x0, sp, 240
    mov x1, 0
    bl db_u32                   // 0x14 reserved0
    add x0, sp, 240
    ldr x1, [x28, sapphire.ST_ORG]
    ldr x4, [x28, sapphire.ST_OUT_FMT]
    cmp x4, sapphire.FMT_ELF64_OBJ
    csel x1, xzr, x1, eq
    bl db_u64                   // 0x18 image_org
    add x0, sp, 240
    ldr x1, [x28, sapphire.ST_OUT_LEN]
    bl db_u64                   // 0x20 image_size
    add x0, sp, 240
    mov x1, 0                   // 0x28 total_size (patched at end)
    bl db_u64
    add x0, sp, 240
    add x1, sp, 264
    mov x2, 32
    bl db_bytes                 // 0x30 image_hash[32]

    // Compute payload start offset = 80 + table_count * 32 (already 8-byte aligned)
    mov x20, DFG_DIR_SIZE
    madd x20, x19, x20, xzr
    add x20, x20, DFG_HDR_SIZE // cur_off

    // Helper macro-like sequence: emit dir entry for each present table
    // 1. STRINGS
    add x0, sp, 240
    mov x1, DFG_TBL_STRINGS
    mov x2, x20
    ldr x3, [sp, 0 + DB_LEN]
    mov x4, x3                  // count = byte size
    mov x5, 0                   // entry_size = 0
    bl emit_dir_entry
    mov x20, x0

    // 2. FILES
    add x0, sp, 240
    mov x1, DFG_TBL_FILES
    mov x2, x20
    ldr x3, [sp, 24 + DB_LEN]
    ldr x4, [x28, sapphire.ST_MOD_LEN]
    mov x5, DFG_FILE_SZ
    bl emit_dir_entry
    mov x20, x0

    // 3. REGIONS
    add x0, sp, 240
    mov x1, DFG_TBL_REGIONS
    mov x2, x20
    ldr x3, [sp, 48 + DB_LEN]
    ldr x4, [x28, sapphire.ST_REG_LEN]
    mov x5, DFG_REGION_SZ
    bl emit_dir_entry
    mov x20, x0

    // 4. EXPANSIONS
    add x0, sp, 240
    mov x1, DFG_TBL_EXPANSIONS
    mov x2, x20
    ldr x3, [sp, 72 + DB_LEN]
    ldr x4, [x28, sapphire.ST_EXP_LEN]
    mov x5, DFG_EXP_SZ
    bl emit_dir_entry
    mov x20, x0

    // 5. RANGES
    add x0, sp, 240
    mov x1, DFG_TBL_RANGES
    mov x2, x20
    ldr x3, [sp, 96 + DB_LEN]
    ldr x4, [sp, 320]
    mov x5, DFG_RANGE_SZ
    bl emit_dir_entry
    mov x20, x0

    // 6. RESERVATIONS (optional)
    ldr x4, [sp, 328]
    cbz x4, .wk_d_sym
    add x0, sp, 240
    mov x1, DFG_TBL_RESERVATIONS
    mov x2, x20
    ldr x3, [sp, 120 + DB_LEN]
    mov x5, DFG_RESV_SZ
    bl emit_dir_entry
    mov x20, x0

.wk_d_sym:
    // 7. SYMBOLS
    add x0, sp, 240
    mov x1, DFG_TBL_SYMBOLS
    mov x2, x20
    ldr x3, [sp, 144 + DB_LEN]
    ldr x4, [sp, 312]
    mov x5, DFG_SYM_SZ
    bl emit_dir_entry
    mov x20, x0

    // 8. CONTRACTS (optional)
    ldr x4, [x28, sapphire.ST_CONTRACT_LEN]
    cbz x4, .wk_d_fr
    add x0, sp, 240
    mov x1, DFG_TBL_CONTRACTS
    mov x2, x20
    ldr x3, [sp, 168 + DB_LEN]
    mov x5, DFG_CONTRACT_SZ
    bl emit_dir_entry
    mov x20, x0

.wk_d_fr:
    // 9. FRAMES (optional)
    ldr x4, [x28, sapphire.ST_FRAMES_LEN]
    cbz x4, .wk_d_sc
    add x0, sp, 240
    mov x1, DFG_TBL_FRAMES
    mov x2, x20
    ldr x3, [sp, 192 + DB_LEN]
    mov x5, DFG_FRAME_SZ
    bl emit_dir_entry
    mov x20, x0

.wk_d_sc:
    // 10. SECTIONS (optional)
    ldr x4, [sp, 336]
    cbz x4, .wk_d_sh
    add x0, sp, 240
    mov x1, DFG_TBL_SECTIONS
    mov x2, x20
    ldr x3, [sp, 216 + DB_LEN]
    mov x5, DFG_SECTION_SZ
    bl emit_dir_entry
    mov x20, x0

.wk_d_sh:
    // 11. SHADERS (optional)
    ldr x4, [sp, 632]
    cbz x4, .wk_d_shr
    add x0, sp, 240
    mov x1, DFG_TBL_SHADERS
    mov x2, x20
    ldr x3, [sp, 560 + DB_LEN]
    mov x5, DFG_SHADER_SZ
    bl emit_dir_entry
    mov x20, x0

.wk_d_shr:
    // 12. SHADER_RANGES (optional)
    ldr x4, [sp, 640]
    cbz x4, .wk_d_shrg
    add x0, sp, 240
    mov x1, DFG_TBL_SHADER_RANGES
    mov x2, x20
    ldr x3, [sp, 584 + DB_LEN]
    mov x5, DFG_SHRANGE_SZ
    bl emit_dir_entry
    mov x20, x0

.wk_d_shrg:
    // 13. SHADER_REGS (optional)
    ldr x4, [sp, 648]
    cbz x4, .wk_pay
    add x0, sp, 240
    mov x1, DFG_TBL_SHADER_REGS
    mov x2, x20
    ldr x3, [sp, 608 + DB_LEN]
    mov x5, DFG_SHREG_SZ
    bl emit_dir_entry
    mov x20, x0

    // Append table payloads in exact same order, 8-byte aligned
.wk_pay:
    add x0, sp, 240
    ldr x1, [sp, 0 + DB_PTR]
    ldr x2, [sp, 0 + DB_LEN]
    bl db_bytes
    add x0, sp, 240
    bl db_align8

    add x0, sp, 240
    ldr x1, [sp, 24 + DB_PTR]
    ldr x2, [sp, 24 + DB_LEN]
    bl db_bytes
    add x0, sp, 240
    bl db_align8

    add x0, sp, 240
    ldr x1, [sp, 48 + DB_PTR]
    ldr x2, [sp, 48 + DB_LEN]
    bl db_bytes
    add x0, sp, 240
    bl db_align8

    add x0, sp, 240
    ldr x1, [sp, 72 + DB_PTR]
    ldr x2, [sp, 72 + DB_LEN]
    bl db_bytes
    add x0, sp, 240
    bl db_align8

    add x0, sp, 240
    ldr x1, [sp, 96 + DB_PTR]
    ldr x2, [sp, 96 + DB_LEN]
    bl db_bytes
    add x0, sp, 240
    bl db_align8

    ldr x4, [sp, 328]
    cbz x4, .wk_p_sym
    add x0, sp, 240
    ldr x1, [sp, 120 + DB_PTR]
    ldr x2, [sp, 120 + DB_LEN]
    bl db_bytes
    add x0, sp, 240
    bl db_align8

.wk_p_sym:
    add x0, sp, 240
    ldr x1, [sp, 144 + DB_PTR]
    ldr x2, [sp, 144 + DB_LEN]
    bl db_bytes
    add x0, sp, 240
    bl db_align8

    ldr x4, [x28, sapphire.ST_CONTRACT_LEN]
    cbz x4, .wk_p_fr
    add x0, sp, 240
    ldr x1, [sp, 168 + DB_PTR]
    ldr x2, [sp, 168 + DB_LEN]
    bl db_bytes
    add x0, sp, 240
    bl db_align8

.wk_p_fr:
    ldr x4, [x28, sapphire.ST_FRAMES_LEN]
    cbz x4, .wk_p_sc
    add x0, sp, 240
    ldr x1, [sp, 192 + DB_PTR]
    ldr x2, [sp, 192 + DB_LEN]
    bl db_bytes
    add x0, sp, 240
    bl db_align8

.wk_p_sc:
    ldr x4, [sp, 336]
    cbz x4, .wk_p_sh
    add x0, sp, 240
    ldr x1, [sp, 216 + DB_PTR]
    ldr x2, [sp, 216 + DB_LEN]
    bl db_bytes
    add x0, sp, 240
    bl db_align8

.wk_p_sh:
    ldr x4, [sp, 632]
    cbz x4, .wk_p_shr
    add x0, sp, 240
    ldr x1, [sp, 560 + DB_PTR]
    ldr x2, [sp, 560 + DB_LEN]
    bl db_bytes
    add x0, sp, 240
    bl db_align8

.wk_p_shr:
    ldr x4, [sp, 640]
    cbz x4, .wk_p_shrg
    add x0, sp, 240
    ldr x1, [sp, 584 + DB_PTR]
    ldr x2, [sp, 584 + DB_LEN]
    bl db_bytes
    add x0, sp, 240
    bl db_align8

.wk_p_shrg:
    ldr x4, [sp, 648]
    cbz x4, .wk_fin
    add x0, sp, 240
    ldr x1, [sp, 608 + DB_PTR]
    ldr x2, [sp, 608 + DB_LEN]
    bl db_bytes
    add x0, sp, 240
    bl db_align8

.wk_fin:
    // Patch total_size at header offset 0x28
    ldr x1, [sp, 240 + DB_PTR]
    ldr x2, [sp, 240 + DB_LEN]
    str x2, [x1, 0x28]

    // Write file to ST_DEFOGGER_PATH
    ldr x0, [x28, sapphire.ST_DEFOGGER_PATH]
    bl sys.write_file

    add sp, sp, 656
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret

// emit_dir_entry(x0=db*, x1=kind, x2=off, x3=size, x4=count, x5=entry_size) -> x0=next_aligned_off
emit_dir_entry:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x23, x4
    mov x24, x5
    mov x0, x19
    mov x1, x20
    bl db_u32                   // kind
    mov x0, x19
    mov x1, 0
    bl db_u32                   // flags
    mov x0, x19
    mov x1, x21
    bl db_u64                   // offset
    mov x0, x19
    mov x1, x22
    bl db_u64                   // size
    mov x0, x19
    mov x1, x23
    bl db_u32                   // count
    mov x0, x19
    mov x1, x24
    bl db_u32                   // entry_size
    add x0, x21, x22
    add x0, x0, 7
    bic x0, x0, 7
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret
