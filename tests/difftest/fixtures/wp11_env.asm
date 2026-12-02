// Minimal WP11 environment: constants/structs extracted verbatim from src/kyogre.asm
import "std/abi/linux.asm" as lsys

// ---- Architecture & Mode Constants ----
ARCH_X86     = 0
ARCH_AARCH64 = 1

// ---- Canonical ABI Profile Constants ----
ABI_NONE       = 0
ABI_SYSV_X64   = 1
ABI_WIN64_X64  = 2
ABI_AAPCS64    = 3
ABI_WIN64_A64  = 4
ABI_DARWIN_A64 = 5
ABI_DARWIN_X64 = 6

// ---- Canonical GPU Target Profile Constants ----
GPU_NONE        = 0
GPU_ADRENO_A7XX = 1
GPU_AMD_RDNA2   = 2
GPU_AMD_RDNA3   = 3
GPU_SPIRV10     = 4
GPU_SHADER_IR   = 5

FMT_RAW       = 0
FMT_ELF64_OBJ = 1

// ---- Relocation Operators (for --format elf64-obj) ----
RELOC_OP_NONE       = 0
RELOC_OP_LO12       = 1
RELOC_OP_GOT        = 2
RELOC_OP_GOT_LO12   = 3
RELOC_OP_TPREL_HI12 = 4
RELOC_OP_TPREL_LO12 = 5
RELOC_OP_GOTPCREL   = 6
RELOC_OP_PLT        = 7
RELOC_OP_TPOFF      = 8

// ---- ELF Region Attributes & Symbol Linkage ----
REG_ATTR_ALLOC        = 1
REG_ATTR_WRITE        = 2
REG_ATTR_EXEC         = 4
REG_ATTR_NOBITS       = 8
REG_ATTR_HAS_REQUIRES = 16
REG_ATTR_ADDRESS      = 64

// ---- Advise Flags & Contract Flags ----
ADVF_CONTRACTS    = 1
ADVF_EXPLAIN      = 2
ADVF_INTENT       = 4
ADVF_STRICT       = 8

CT_FLG_CLOB_FLAGS = 1
CT_FLG_HAS_SMAX   = 2
CT_FLG_HAS_SNET   = 4
CT_FLG_NORETURN   = 8
CT_FLG_CALLBACK   = 16

SYM_BIND_LOCAL  = 0
SYM_BIND_GLOBAL = 1
SYM_BIND_WEAK   = 2
SYM_VIS_DEFAULT = 0
SYM_VIS_HIDDEN  = 1
SYM_TYPE_NOTYPE = 0
SYM_TYPE_OBJECT = 1
SYM_TYPE_FUNC   = 2

// ---- Explicit CPU Feature Bits (matching C17 asm_core.h) ----
CPU_FEAT_ASIMD = 1
CPU_FEAT_SSE2  = 2
CPU_FEAT_SSE41 = 4
CPU_FEAT_AVX   = 8
CPU_FEAT_AVX2  = 16
CPU_FEAT_FMA3  = 32
CPU_FEAT_SHANI = 64

// ---- Linux AArch64 Syscalls (from std/abi/linux.asm) ----
SYS_OPENAT = lsys.SYS_OPENAT
SYS_CLOSE  = lsys.SYS_CLOSE
SYS_READ   = lsys.SYS_READ
SYS_WRITE  = lsys.SYS_WRITE
SYS_EXIT   = lsys.SYS_EXIT
SYS_MMAP   = lsys.SYS_MMAP

AT_FDCWD   = lsys.AT_FDCWD
O_RDONLY   = lsys.O_RDONLY
O_WRCREAT  = lsys.O_WRCREAT     // O_WRONLY | O_CREAT | O_TRUNC
ARENA_SIZE = 2 * 1024 * 1024 * 1024 // 2 GiB virtual bump arena (lazy-paged, 0 RSS until touched)
OUT_CAP    = 96 * 1024 * 1024   // 96 MiB output buffer (lazy virtual mmap)

// ---- Global State Struct (pointed to by x28) ----
struct State
    arena_cur:   u64
    arena_end:   u64
    arch:        u64
    org:         u64
    has_org:     u64
    org_blocked: u64
    err_count:   u64
    out_buf:     u64
    out_len:     u64
    out_cap:     u64
    mods:        u64
    mod_len:     u64
    mod_cap:     u64
    syms:        u64
    sym_len:     u64
    sym_cap:     u64
    stmts:       u64
    stmt_len:    u64
    stmt_cap:    u64
    parse_ord:   u64
    dis_bits:    u64
    dis_src:     u64
    dis_fd:      u64
    tmp_buf:     u64
    cur_file:    u64
    cur_mod:     u64
    cur_scope:   u64
    cur_dollar:  u64
    allow_unres: u64
    layout_only: u64
    max_ord:     u64
    had_unres:   u64
    mcases:      u64
    mcase_len:   u64
    mcase_cap:   u64
    next_mid:    u64
    inc_dirs:    u64
    inc_len:     u64
    cli_defs:    u64
    cli_def_len: u64
    asserts:     u64
    assert_len:  u64
    assert_cap:  u64
    regions:     u64
    reg_len:     u64
    act_reg:     u64
    dollar_inv:  u64
    sym_ht:      u64
    loc_ht:      u64
    map_path:    u64
    list_path:   u64
    act_frame:   u64
    eval_frame:  u64
    next_frame:  u64
    frame_consts:    u64
    frame_const_len: u64
    out_fmt:         u64
    emit_reg:        u64
    exports:         u64
    export_len:      u64
    ev_rsym:         u64
    ev_rreg:         u64
    ev_radd:         u64
    ev_rop:          u64
    cur_stmt_off:    u64
    contracts:       u64
    contract_len:    u64
    adv_flags:       u64
    adv_hides:       u64
    adv_hide_len:    u64
    adv_ignores:     u64
    adv_ignore_len:  u64
    collect_adv:     u64
    diag_quiet:      u64
    eval_region:     i64
    shaders:         u64
    shader_len:      u64
    shader_cap:      u64
    show_expand:     u64
    marms:           u64
    marm_len:        u64
    abi:             u64
    abi_name:        u64
    arch_explicit:   u64
    inc_logical:     u64
    gpu:             u64
    gpu_name:        u64
    gc_enabled:      u64
    gc_kept:         u64
    gc_pruned:       u64
    gc_stmts_rm:     u64
    kdbg_path:       u64
    cur_exp:         u64
    exp_buf:         u64
    exp_len:         u64
    exp_cap:         u64
    frames_buf:      u64
    frames_len:      u64
    kdbg_ranges:     u64
    kdbg_rlen:       u64
    kdbg_rcap:       u64
    kdbg_resv:       u64
    kdbg_resv_len:   u64
    kdbg_elf:        u64
    cb_fields:       u64
    cb_field_len:    u64
    pmap_old:        u64
    pmap_new:        u64
    pmap_len:        u64
    kdbg_shaders:    u64
    kdbg_shader_len: u64
    kdbg_shader_cap: u64
    kdbg_flc:        u64
    dep_path:        u64
    dep_list:        u64
    dep_len:         u64
    dep_cap:         u64
    pins:            u64
    pin_len:         u64
    port_chks:       u64
    port_chk_len:    u64
    port_chk_cap:    u64
    expand_notes:    u64
    expand_note_len: u64
    expand_note_cap: u64
end
assert State.SIZE == 1000

ST_ARENA_CUR   = State.arena_cur
ST_ARENA_END   = State.arena_end
ST_ARCH        = State.arch
ST_ORG         = State.org
ST_HAS_ORG     = State.has_org
ST_ORG_BLOCKED = State.org_blocked
ST_ERR_COUNT   = State.err_count
ST_OUT_BUF     = State.out_buf
ST_OUT_LEN     = State.out_len
ST_OUT_CAP     = State.out_cap
ST_MODS        = State.mods
ST_MOD_LEN     = State.mod_len
ST_MOD_CAP     = State.mod_cap
ST_SYMS        = State.syms
ST_SYM_LEN     = State.sym_len
ST_SYM_CAP     = State.sym_cap
ST_STMTS       = State.stmts
ST_STMT_LEN    = State.stmt_len
ST_STMT_CAP    = State.stmt_cap
ST_PARSE_ORD   = State.parse_ord
ST_DIS_BITS    = State.dis_bits
ST_DIS_SRC     = State.dis_src
ST_DIS_FD      = State.dis_fd
ST_TMP_BUF     = State.tmp_buf
ST_CUR_FILE    = State.cur_file
ST_CUR_MOD     = State.cur_mod
ST_CUR_SCOPE   = State.cur_scope
ST_CUR_DOLLAR  = State.cur_dollar
ST_ALLOW_UNRES = State.allow_unres
ST_LAYOUT_ONLY = State.layout_only
ST_MAX_ORD     = State.max_ord
ST_HAD_UNRES   = State.had_unres
ST_MCASES      = State.mcases
ST_MCASE_LEN   = State.mcase_len
ST_MCASE_CAP   = State.mcase_cap
ST_NEXT_MID    = State.next_mid
ST_INC_DIRS    = State.inc_dirs
ST_INC_LEN     = State.inc_len
ST_CLI_DEFS    = State.cli_defs
ST_CLI_DEF_LEN = State.cli_def_len
ST_ASSERTS     = State.asserts
ST_ASSERT_LEN  = State.assert_len
ST_ASSERT_CAP  = State.assert_cap
ST_REGIONS     = State.regions
ST_REG_LEN     = State.reg_len
ST_ACT_REG     = State.act_reg
ST_DOLLAR_INV  = State.dollar_inv
ST_SYM_HT          = State.sym_ht
ST_LOC_HT          = State.loc_ht
ST_MAP_PATH        = State.map_path
ST_LIST_PATH       = State.list_path
ST_DEP_PATH        = State.dep_path
ST_DEP_LIST        = State.dep_list
ST_DEP_LEN         = State.dep_len
ST_DEP_CAP         = State.dep_cap
ST_ACT_FRAME       = State.act_frame
ST_EVAL_FRAME      = State.eval_frame
ST_NEXT_FRAME      = State.next_frame
ST_FRAME_CONSTS    = State.frame_consts
ST_FRAME_CONST_LEN = State.frame_const_len
ST_OUT_FMT         = State.out_fmt
ST_EMIT_REG        = State.emit_reg
ST_EXPORTS         = State.exports
ST_EXPORT_LEN      = State.export_len
ST_EV_RSYM         = State.ev_rsym
ST_EV_RREG         = State.ev_rreg
ST_EV_RADD         = State.ev_radd
ST_EV_ROP          = State.ev_rop
ST_CUR_STMT_OFF    = State.cur_stmt_off
ST_CONTRACTS       = State.contracts
ST_CONTRACT_LEN    = State.contract_len
ST_PINS            = State.pins
ST_PIN_LEN         = State.pin_len
ST_ADV_FLAGS       = State.adv_flags
ST_ADV_HIDES       = State.adv_hides
ST_ADV_HIDE_LEN    = State.adv_hide_len
ST_ADV_IGNORES     = State.adv_ignores
ST_ADV_IGNORE_LEN  = State.adv_ignore_len
ST_CB_FIELDS       = State.cb_fields
ST_CB_FIELD_LEN    = State.cb_field_len
ST_COLLECT_ADV     = State.collect_adv
ST_DIAG_QUIET      = State.diag_quiet
ST_EVAL_REGION     = State.eval_region
ST_SHADERS         = State.shaders
ST_SHADER_LEN      = State.shader_len
ST_SHADER_CAP      = State.shader_cap
ST_SHOW_EXPAND     = State.show_expand
ST_MARMS           = State.marms
ST_MARM_LEN        = State.marm_len
ST_ABI             = State.abi
ST_ABI_NAME        = State.abi_name
ST_ARCH_EXPLICIT   = State.arch_explicit
ST_INC_LOGICAL     = State.inc_logical
ST_GPU             = State.gpu
ST_GPU_NAME        = State.gpu_name
ST_GC_ENABLED      = State.gc_enabled
ST_GC_KEPT         = State.gc_kept
ST_GC_PRUNED       = State.gc_pruned
ST_GC_STMTS_RM     = State.gc_stmts_rm
ST_KDBG_PATH       = State.kdbg_path
ST_CUR_EXP         = State.cur_exp
ST_EXP_BUF         = State.exp_buf
ST_EXP_LEN         = State.exp_len
ST_EXP_CAP         = State.exp_cap
ST_FRAMES_BUF      = State.frames_buf
ST_FRAMES_LEN      = State.frames_len
ST_KDBG_RANGES     = State.kdbg_ranges
ST_KDBG_RLEN       = State.kdbg_rlen
ST_KDBG_RCAP       = State.kdbg_rcap
ST_KDBG_RESV       = State.kdbg_resv
ST_KDBG_RESV_LEN   = State.kdbg_resv_len
ST_KDBG_ELF        = State.kdbg_elf
ST_PMAP_OLD        = State.pmap_old
ST_PMAP_NEW        = State.pmap_new
ST_PMAP_LEN        = State.pmap_len
ST_KDBG_SHADERS    = State.kdbg_shaders
ST_KDBG_SHLEN      = State.kdbg_shader_len
ST_KDBG_SHCAP      = State.kdbg_shader_cap
ST_KDBG_FLC        = State.kdbg_flc
ST_PCHKS           = State.port_chks
ST_PCHK_LEN        = State.port_chk_len
ST_PCHK_CAP        = State.port_chk_cap
ST_EXPAND_NOTES    = State.expand_notes
ST_EXPAND_NOTE_LEN = State.expand_note_len
ST_EXPAND_NOTE_CAP = State.expand_note_cap
ST_SIZE            = State.SIZE

// MatchArmMeta (64 bytes, recorded during --advise for direct-match-dispatch)
MAM_FILE       = 0
MAM_LINE       = 8
MAM_CMP_START  = 16
MAM_BODY_START = 24
MAM_BODY_END   = 32
MAM_HAS_EXIT   = 40
MAM_EXIT_IDX   = 48
MAM_MOD        = 56
MAM_SIZE       = 64

struct ContractDecl
    mod_idx:   u64
    sym_name:  u64
    file:      u64
    line:      u64
    in_mask:   u64
    in_vec:    u64
    out_mask:  u64
    out_vec:   u64
    clob_mask: u64
    clob_vec:  u64
    flags:     u64
    stack_max: u64
    stack_net: u64
end
assert ContractDecl.SIZE == 104
CT_MOD       = ContractDecl.mod_idx
CT_NAME      = ContractDecl.sym_name
CT_FILE      = ContractDecl.file
CT_LINE      = ContractDecl.line
CT_IN_MASK   = ContractDecl.in_mask
CT_IN_VEC    = ContractDecl.in_vec
CT_OUT_MASK  = ContractDecl.out_mask
CT_OUT_VEC   = ContractDecl.out_vec
CT_CLOB_MASK = ContractDecl.clob_mask
CT_CLOB_VEC  = ContractDecl.clob_vec
CT_FLAGS     = ContractDecl.flags
CT_STACK_MAX = ContractDecl.stack_max
CT_STACK_NET = ContractDecl.stack_net
CT_SIZE      = ContractDecl.SIZE

struct AdvIgnore
    file: u64
    line: u64
    text: u64
end
assert AdvIgnore.SIZE == 24
AI_IGN_FILE = AdvIgnore.file
AI_IGN_LINE = AdvIgnore.line
AI_IGN_TEXT = AdvIgnore.text
AI_IGN_SIZE = AdvIgnore.SIZE

struct CbFieldRec
    mod_idx:  u64
    sname:    u64
    fname:    u64
    offset:   u64
    file:     u64
    line:     u64
    cb_text:  u64
    reserved: u64
end
assert CbFieldRec.SIZE == 64
CBF_MOD    = CbFieldRec.mod_idx
CBF_SNAME  = CbFieldRec.sname
CBF_FNAME  = CbFieldRec.fname
CBF_OFF    = CbFieldRec.offset
CBF_FILE   = CbFieldRec.file
CBF_LINE   = CbFieldRec.line
CBF_TEXT   = CbFieldRec.cb_text
CBF_SIZE   = CbFieldRec.SIZE

struct RegRec
    mod_idx:     u64
    name:        u64
    emitted:     u64
    stmts:       u64
    stmt_len:    u64
    stmt_cap:    u64
    asserts:     u64
    asrt_len:    u64
    asrt_cap:    u64
    mcases:      u64
    mcase_len:   u64
    mcase_cap:   u64
    reqs:        u64
    align_v:     u64
    has_attrs:   u64
    attrs:       u64
    from_import: u64
    data_buf:    u64
    data_len:    u64
    relocs:      u64
    reloc_len:   u64
    address_expr: u64
    address_mod: i64
    address_scope: i64
    params:      u64
    param_len:   u64
    marms:       u64
    marm_len:    u64
end
assert RegRec.SIZE == 224

RG_MOD       = RegRec.mod_idx
RG_NAME      = RegRec.name
RG_EMITTED   = RegRec.emitted
RG_STMTS     = RegRec.stmts
RG_STMT_LEN  = RegRec.stmt_len
RG_STMT_CAP  = RegRec.stmt_cap
RG_ASSERTS   = RegRec.asserts
RG_ASRT_LEN  = RegRec.asrt_len
RG_ASRT_CAP  = RegRec.asrt_cap
RG_MCASES    = RegRec.mcases
RG_MCASE_LEN = RegRec.mcase_len
RG_MCASE_CAP = RegRec.mcase_cap
RG_REQS      = RegRec.reqs
RG_ALIGN     = RegRec.align_v
RG_HAS_ATTRS = RegRec.has_attrs
RG_ATTRS     = RegRec.attrs
RG_FROM_IMP  = RegRec.from_import
RG_DATA_BUF  = RegRec.data_buf
RG_DATA_LEN  = RegRec.data_len
RG_RELOCS    = RegRec.relocs
RG_RELOC_LEN = RegRec.reloc_len
RG_ADDR_EXPR = RegRec.address_expr
RG_ADDR_MOD  = RegRec.address_mod
RG_ADDR_SCOPE = RegRec.address_scope
RG_PARAMS    = RegRec.params
RG_PARAM_LEN = RegRec.param_len
RG_MARMS     = RegRec.marms
RG_MARM_LEN  = RegRec.marm_len
RG_SIZE      = RegRec.SIZE

struct RegionParam
    name:      u64
    default_expr: u64
    arg_expr:  u64
    arg_mod:   i64
    arg_scope: i64
    arg_region: i64
    evaluating: u64
end
assert RegionParam.SIZE == 56
RP_NAME = RegionParam.name
RP_DEFAULT = RegionParam.default_expr
RP_ARG = RegionParam.arg_expr
RP_ARG_MOD = RegionParam.arg_mod
RP_ARG_SCOPE = RegionParam.arg_scope
RP_ARG_REGION = RegionParam.arg_region
RP_EVAL = RegionParam.evaluating
RP_SIZE = RegionParam.SIZE

struct ExportDecl
    mod_idx: u64
    name:    u64
    meta:    u64
    file:    u64
    line:    u64
end
assert ExportDecl.SIZE == 40
ED_MOD  = ExportDecl.mod_idx
ED_NAME = ExportDecl.name
ED_META = ExportDecl.meta
ED_FILE = ExportDecl.file
ED_LINE = ExportDecl.line
ED_SIZE = ExportDecl.SIZE

struct ObjReloc
    offset:  u64
    r_type:  u64
    sym_idx: u64
    addend:  u64
end
assert ObjReloc.SIZE == 32
OR_OFFSET = ObjReloc.offset
OR_TYPE   = ObjReloc.r_type
OR_SYM    = ObjReloc.sym_idx
OR_ADDEND = ObjReloc.addend
OR_SIZE   = ObjReloc.SIZE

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
assert MatchCase.SIZE == 64

MC_MID      = MatchCase.mid
MC_MOD      = MatchCase.mod_idx
MC_SCOPE    = MatchCase.scope
MC_IS_ZERO  = MatchCase.is_zero
MC_EXPR     = MatchCase.expr_ptr
MC_LINE     = MatchCase.line
MC_FILE     = MatchCase.file
MC_STMT_IDX = MatchCase.stmt_idx
MC_SIZE     = MatchCase.SIZE

struct AssertCheck
    mod_idx:  u64
    scope:    u64
    stmt_idx: u64
    lhs:      u64
    op:       u64
    rhs:      u64
    line:     u64
    file:     u64
end
assert AssertCheck.SIZE == 64

AS_MOD      = AssertCheck.mod_idx
AS_SCOPE    = AssertCheck.scope
AS_STMT     = AssertCheck.stmt_idx
AS_LHS      = AssertCheck.lhs
AS_OP       = AssertCheck.op
AS_RHS      = AssertCheck.rhs
AS_LINE     = AssertCheck.line
AS_FILE     = AssertCheck.file
AS_SIZE     = AssertCheck.SIZE

// ---- Token Kinds & Struct ----
enum Tok
    EOF
    NEWLINE
    IDENT
    DOT_IDENT
    INT
    STRING
    DOLLAR
    COLON
    COMMA
    LBRACKET
    RBRACKET
    LPAREN
    RPAREN
    PLUS
    MINUS
    STAR
    TILDE
    AMP
    CARET
    PIPE
    SHL
    SHR
    EQ
    DOT
    HASH
    BANG
    EQEQ
    NEQ
    AT
    LT
    LE
    GT
    GE
    PLUSEQ
    MINUSEQ
    AMPEQ
    PIPEEQ
    SHLEQ
    SHREQ
    FLOAT
    LBRACE
    RBRACE
    STAREQ
    ASHREQ
    COLONEQ
end
assert Tok.COUNT == 45

TOK_EOF       = Tok.EOF
TOK_NEWLINE   = Tok.NEWLINE
TOK_IDENT     = Tok.IDENT
TOK_DOT_IDENT = Tok.DOT_IDENT
TOK_INT       = Tok.INT
TOK_STRING    = Tok.STRING
TOK_DOLLAR    = Tok.DOLLAR
TOK_COLON     = Tok.COLON
TOK_COMMA     = Tok.COMMA
TOK_LBRACKET  = Tok.LBRACKET
TOK_RBRACKET  = Tok.RBRACKET
TOK_LPAREN    = Tok.LPAREN
TOK_RPAREN    = Tok.RPAREN
TOK_PLUS      = Tok.PLUS
TOK_MINUS     = Tok.MINUS
TOK_STAR      = Tok.STAR
TOK_TILDE     = Tok.TILDE
TOK_AMP       = Tok.AMP
TOK_CARET     = Tok.CARET
TOK_PIPE      = Tok.PIPE
TOK_SHL       = Tok.SHL
TOK_SHR       = Tok.SHR
TOK_EQ        = Tok.EQ
TOK_DOT       = Tok.DOT
TOK_HASH      = Tok.HASH
TOK_BANG      = Tok.BANG
TOK_EQEQ      = Tok.EQEQ
TOK_NEQ       = Tok.NEQ
TOK_AT        = Tok.AT
TOK_LT        = Tok.LT
TOK_LE        = Tok.LE
TOK_GT        = Tok.GT
TOK_GE        = Tok.GE
TOK_PLUSEQ    = Tok.PLUSEQ
TOK_MINUSEQ   = Tok.MINUSEQ
TOK_AMPEQ     = Tok.AMPEQ
TOK_PIPEEQ    = Tok.PIPEEQ
TOK_SHLEQ     = Tok.SHLEQ
TOK_SHREQ     = Tok.SHREQ
TOK_FLOAT     = Tok.FLOAT
TOK_LBRACE    = Tok.LBRACE
TOK_RBRACE    = Tok.RBRACE
TOK_STAREQ    = Tok.STAREQ
TOK_ASHREQ    = Tok.ASHREQ
TOK_COLONEQ   = Tok.COLONEQ

struct Token
    kind: u64
    line: u64
    text: u64
    lo:   u64
    hi:   u64
end
assert Token.SIZE == 40

TK_KIND = Token.kind
TK_LINE = Token.line
TK_TEXT = Token.text
TK_LO   = Token.lo
TK_HI   = Token.hi
TK_SIZE = Token.SIZE

// ---- Expr Kinds & Struct ----
enum ExprKind
    INT
    DOLLAR
    SYM
    LOCAL
    QUAL
    UNARY
    BINARY
    PRIV_SYM
    RELOC
end
assert ExprKind.COUNT == 9

EXPR_INT      = ExprKind.INT
EXPR_DOLLAR   = ExprKind.DOLLAR
EXPR_SYM      = ExprKind.SYM
EXPR_LOCAL    = ExprKind.LOCAL
EXPR_QUAL     = ExprKind.QUAL
EXPR_UNARY    = ExprKind.UNARY
EXPR_BINARY   = ExprKind.BINARY
EXPR_PRIV_SYM = ExprKind.PRIV_SYM
EXPR_RELOC    = ExprKind.RELOC

struct Expr
    kind: u64
    line: u64
    lo:   u64
    hi:   u64
    a:    u64
    b:    u64
    op:   u64
    file: u64
end
assert Expr.SIZE == 64

EX_KIND = Expr.kind
EX_LINE = Expr.line
EX_LO   = Expr.lo
EX_HI   = Expr.hi
EX_A    = Expr.a
EX_B    = Expr.b
EX_OP   = Expr.op
EX_FILE = Expr.file
EX_SIZE = Expr.SIZE

// EvalResult flags (returned in x2 alongside x0=lo, x1=hi)
EVF_ADDR      = 1
EVF_LABEL_DEP = 2
EVF_UNRES     = 4

// ---- Module Struct ----
struct Module
    path:     u64
    norm:     u64
    name:     u64
    src:      u64
    in_stack: u64
    aliases:  u64
    flags:    u64
end
assert Module.SIZE == 56

MOD_PATH     = Module.path
MOD_NORM     = Module.norm
MOD_NAME     = Module.name
MOD_SRC      = Module.src
MOD_IN_STACK = Module.in_stack
MOD_ALIASES  = Module.aliases
MOD_FLAGS    = Module.flags
MOD_SIZE     = Module.SIZE

MODF_UNIT    = 1

// ---- Per-Module Lexical Alias Entry ----
struct ModAlias
    name:   u64
    target: u64
    next:   u64
end
assert ModAlias.SIZE == 24

MA_NAME   = ModAlias.name
MA_TARGET = ModAlias.target
MA_NEXT   = ModAlias.next
MA_SIZE   = ModAlias.SIZE

// ---- Symbol Kinds & Struct ----
enum SymKind
    LABEL
    LOCAL_LABEL
    CONST
    PRIVATE_LABEL
    EXTERN
    ALIAS
end
assert SymKind.COUNT == 6

SYM_LABEL         = SymKind.LABEL
SYM_LOCAL_LABEL   = SymKind.LOCAL_LABEL
SYM_CONST         = SymKind.CONST
SYM_PRIVATE_LABEL = SymKind.PRIVATE_LABEL
SYM_EXTERN        = SymKind.EXTERN
SYM_ALIAS         = SymKind.ALIAS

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
assert Symbol.SIZE == 128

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

// ---- Stmt Kinds & Struct ----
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
assert StmtKind.COUNT == 8

STMT_LABEL  = StmtKind.LABEL
STMT_ANCHOR = StmtKind.ANCHOR
STMT_DATA   = StmtKind.DATA
STMT_FILL   = StmtKind.FILL
STMT_ALIGN  = StmtKind.ALIGN
STMT_PADTO  = StmtKind.PADTO
STMT_RESERVE = StmtKind.RESERVE
STMT_INSN   = StmtKind.INSN

struct Stmt
    kind:     u64
    file:     u64
    line:     u64
    mod_id:   u64
    scope:    u64
    bits:     u64
    offset:   u64
    size_b:   u64
    arg1:     u64
    arg2:     u64
    arg3:     u64
    src_reg:  u64
    frame_id: u64
    sugar:    u64
    mech_call: u64
    exp_id:   u64
end
assert Stmt.SIZE == 128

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
SN_MECH_CALL = Stmt.mech_call
SN_EXP_ID   = Stmt.exp_id
SN_SIZE     = Stmt.SIZE

struct DataItem
    kind: u64
    line: u64
    ptr:  u64
    len:  u64
end
assert DataItem.SIZE == 32

DI_KIND = DataItem.kind
DI_LINE = DataItem.line
DI_PTR  = DataItem.ptr
DI_LEN  = DataItem.len
DI_SIZE = DataItem.SIZE

