// WP10 kyogre constants & State layout for differential testing + contract proofs of src/core_emit.asm
import "tests/difftest/fixtures/wp3_env.asm" as wp3

SYS_OPENAT = wp3.SYS_OPENAT
SYS_CLOSE  = wp3.SYS_CLOSE
SYS_READ   = wp3.SYS_READ
SYS_WRITE  = wp3.SYS_WRITE
SYS_EXIT   = wp3.SYS_EXIT
SYS_MMAP   = wp3.SYS_MMAP

AT_FDCWD   = wp3.AT_FDCWD
O_RDONLY   = wp3.O_RDONLY
O_WRCREAT  = wp3.O_WRCREAT

// State layout (512 bytes, extends wp3_env.asm)
ST_ARENA_CUR      = wp3.ST_ARENA_CUR     // 0
ST_ARENA_END      = wp3.ST_ARENA_END     // 8
ST_ERR_COUNT      = wp3.ST_ERR_COUNT     // 16
ST_OUT_BUF        = wp3.ST_OUT_BUF       // 24
ST_OUT_LEN        = wp3.ST_OUT_LEN       // 32
ST_OUT_CAP        = wp3.ST_OUT_CAP       // 40
ST_DEP_PATH       = wp3.ST_DEP_PATH      // 48
ST_DEP_LIST       = wp3.ST_DEP_LIST      // 56
ST_DEP_LEN        = wp3.ST_DEP_LEN       // 64
ST_DEP_CAP        = wp3.ST_DEP_CAP       // 72
ST_DIAG_QUIET     = wp3.ST_DIAG_QUIET    // 80
ST_TMP_BUF        = wp3.ST_TMP_BUF       // 88
ST_COLLECT_ADV    = wp3.ST_COLLECT_ADV   // 96
ST_ADV_IGNORES    = wp3.ST_ADV_IGNORES   // 104
ST_ADV_IGNORE_LEN = wp3.ST_ADV_IGNORE_LEN // 112
ST_CUR_DOLLAR     = wp3.ST_CUR_DOLLAR    // 120
ST_ALLOW_UNRES    = wp3.ST_ALLOW_UNRES   // 128
ST_LAYOUT_ONLY    = wp3.ST_LAYOUT_ONLY   // 136
ST_DOLLAR_INV     = wp3.ST_DOLLAR_INV    // 144
ST_EV_RSYM        = wp3.ST_EV_RSYM       // 152
ST_EV_RREG        = wp3.ST_EV_RREG       // 160
ST_EV_RADD        = wp3.ST_EV_RADD       // 168
ST_EV_ROP         = wp3.ST_EV_ROP        // 176

struct State
    _pad0:       u64[23]                 // 0..183
    arch:        u64                     // 184
end

ST_ARCH           = State.arch           // 184
ST_ABI            = 192
ST_ABI_NAME       = 200
ST_GPU            = 208
ST_GPU_NAME       = 216
ST_OUT_FMT        = 224
ST_ORG            = 232
ST_ACT_REG        = 240
ST_EMIT_REG       = 248
ST_PINS           = 256
ST_PIN_LEN        = 264
ST_MODS           = 272
ST_MOD_LEN        = 280
ST_SYMS           = 288
ST_SYM_LEN        = 296
ST_STMTS          = 304
ST_STMT_LEN       = 312
ST_REGIONS        = 320
ST_REG_LEN        = 328
ST_SHADERS        = 336
ST_SHADER_LEN     = 344
ST_SHADER_CAP     = 352
ST_EXPORTS        = 360
ST_EXPORT_LEN     = 368
ST_SYM_HT         = 376
ST_LOC_HT         = 384
ST_CUR_MOD        = 392
ST_CUR_SCOPE      = 400
ST_CUR_FILE       = 408
ST_EVAL_REGION    = 416
ST_EVAL_FRAME     = 424
ST_CUR_STMT_OFF   = 432
ST_GC_ENABLED     = 440
ST_GC_KEPT        = 448
ST_GC_PRUNED      = 456
ST_GC_STMTS_RM    = 464
ST_NEXT_MID       = 472
ST_MCASES         = 480
ST_MCASE_LEN      = 488
ST_MCASE_CAP      = 496
// Test-only telemetry slots
ST_TST_CALLS      = 504
ST_WP10_SIZE      = 512

ARCH_X86          = 0
ARCH_AARCH64      = 1
FMT_RAW           = 0
FMT_ELF64_OBJ     = 1

CPU_FEAT_ASIMD    = 1
CPU_FEAT_SSE2     = 2
CPU_FEAT_SSE41    = 4
CPU_FEAT_AVX      = 8
CPU_FEAT_AVX2     = 16
CPU_FEAT_FMA3     = 32
CPU_FEAT_SHANI    = 64

REG_ATTR_NOBITS   = 8
REG_ATTR_ADDRESS  = 64

EVF_ADDR          = 1
EVF_LABEL_DEP     = 2
EVF_UNRES         = 4

enum StmtKind
    LABEL
    ANCHOR
    DATA
    FILL
    ALIGN
    PADTO
    RESERVE
    INSN
end

STMT_LABEL        = StmtKind.LABEL
STMT_ANCHOR       = StmtKind.ANCHOR
STMT_DATA         = StmtKind.DATA
STMT_FILL         = StmtKind.FILL
STMT_ALIGN        = StmtKind.ALIGN
STMT_PADTO        = StmtKind.PADTO
STMT_RESERVE      = StmtKind.RESERVE
STMT_INSN         = StmtKind.INSN

enum SymKind
    LABEL
    LOCAL_LABEL
    CONST
    PRIVATE_LABEL
    EXTERN
    ALIAS
end

SYM_LABEL         = SymKind.LABEL
SYM_LOCAL_LABEL   = SymKind.LOCAL_LABEL
SYM_CONST         = SymKind.CONST
SYM_PRIVATE_LABEL = SymKind.PRIVATE_LABEL
SYM_EXTERN        = SymKind.EXTERN
SYM_ALIAS         = SymKind.ALIAS

struct Module
    path:     u64
    norm:     u64
    name:     u64
    src:      u64
    in_stack: u64
    aliases:  u64
    flags:    u64
end

MOD_PATH  = Module.path
MOD_NAME  = Module.name
MOD_SRC   = Module.src
MOD_SIZE  = Module.SIZE

struct Symbol
    kind:      u64
    name:      u64
    mod_idx:   u64
    parent:    u64
    file:      u64
    line:      u64
    order:     u64
    addr:      u64
    addr_def:  u64
    eval_st:   u64
    cache_lo:  u64
    cache_hi:  u64
    cache_flg: u64
    reg_idx:   u64
    obj_meta:  u64
    sym_size:  u64
end

SM_KIND      = Symbol.kind
SM_NAME      = Symbol.name
SM_MOD       = Symbol.mod_idx
SM_PARENT    = Symbol.parent
SM_FILE      = Symbol.file
SM_LINE      = Symbol.line
SM_ORDER     = Symbol.order
SM_ADDR      = Symbol.addr
SM_ADDR_DEF  = Symbol.addr_def
SM_EVAL_ST   = Symbol.eval_st
SM_CACHE_LO  = Symbol.cache_lo
SM_CACHE_HI  = Symbol.cache_hi
SM_CACHE_FLG = Symbol.cache_flg
SM_REG_IDX   = Symbol.reg_idx
SM_OBJ_META  = Symbol.obj_meta
SM_SYM_SIZE  = Symbol.sym_size
SM_SIZE      = Symbol.SIZE

struct Stmt
    kind:      u64
    file:      u64
    line:      u64
    mod_id:    u64
    scope:     u64
    bits:      u64
    offset:    u64
    size_b:    u64
    arg1:      u64
    arg2:      u64
    arg3:      u64
    src_reg:   u64
    frame_id:  u64
    sugar:     u64
    mech_call: u64
    exp_id:    u64
end

SN_KIND     = Stmt.kind
SN_FILE     = Stmt.file
SN_LINE     = Stmt.line
SN_MOD      = Stmt.mod_id
SN_SCOPE    = Stmt.scope
SN_BITS     = Stmt.bits
SN_OFFSET   = Stmt.offset
SN_SIZE_B   = Stmt.size_b
SN_ARG1     = Stmt.arg1
SN_ARG2     = Stmt.arg2
SN_ARG3     = Stmt.arg3
SN_SRC_REG  = Stmt.src_reg
SN_FRAME_ID = Stmt.frame_id
SN_SUGAR    = Stmt.sugar
SN_SIZE     = Stmt.SIZE

struct RegRec
    mod_idx:     u64
    name:        u64
    emitted:     u64
    stmts:       u64
    stmt_len:    u64
    stmt_cap:    u64
    mcases:      u64
    mcase_len:   u64
    mcase_cap:   u64
    reqs:        u64
    align_v:     u64
    attrs:       u64
    from_import: u64
    data_buf:    u64
    data_len:    u64
    reloc_len:   u64
end

RG_MOD       = RegRec.mod_idx
RG_NAME      = RegRec.name
RG_EMITTED   = RegRec.emitted
RG_STMTS     = RegRec.stmts
RG_STMT_LEN  = RegRec.stmt_len
RG_STMT_CAP  = RegRec.stmt_cap
RG_MCASES    = RegRec.mcases
RG_MCASE_LEN = RegRec.mcase_len
RG_MCASE_CAP = RegRec.mcase_cap
RG_REQS      = RegRec.reqs
RG_ALIGN     = RegRec.align_v
RG_ATTRS     = RegRec.attrs
RG_FROM_IMP  = RegRec.from_import
RG_DATA_BUF  = RegRec.data_buf
RG_DATA_LEN  = RegRec.data_len
RG_RELOC_LEN = RegRec.reloc_len
RG_SIZE      = RegRec.SIZE

struct ExportDecl
    mod_idx: u64
    name:    u64
    meta:    u64
    file:    u64
    line:    u64
end

ED_MOD  = ExportDecl.mod_idx
ED_NAME = ExportDecl.name
ED_META = ExportDecl.meta
ED_FILE = ExportDecl.file
ED_LINE = ExportDecl.line
ED_SIZE = ExportDecl.SIZE

struct DataItem
    kind: u64
    line: u64
    ptr:  u64
    len:  u64
end

DI_KIND = DataItem.kind
DI_LINE = DataItem.line
DI_PTR  = DataItem.ptr
DI_LEN  = DataItem.len
DI_SIZE = DataItem.SIZE

struct MatchCase
    mid:      u64
    mod_idx:  u64
    scope:    u64
    is_zero:  u64
    expr_ptr: u64
    line:     u64
    file:     u64
    stmt_idx: u64
end

MC_MID      = MatchCase.mid
MC_MOD      = MatchCase.mod_idx
MC_SCOPE    = MatchCase.scope
MC_IS_ZERO  = MatchCase.is_zero
MC_EXPR     = MatchCase.expr_ptr
MC_LINE     = MatchCase.line
MC_FILE     = MatchCase.file
MC_STMT_IDX = MatchCase.stmt_idx
MC_SIZE     = MatchCase.SIZE
