// Kyogre Assembly Toolchain (Self-Hosting AArch64 Linux ELF64)
// Supports x86 (16/32/64-bit) and AArch64 following bare-metal-assembly.md

if_arch aarch64
else
    assert 0
end

import "../std/abi/elf64.asm" as elf
import "../std/abi/linux.asm" as lsys
import "../std/gpu/shader_ir.asm" as shir
import "../std/gpu/adreno/ir3.asm" as gpu_ir3
import "../std/gpu/spirv.asm" as gpu_spv
import "../std/gpu/amd/rdna.asm" as gpu_rdna

bits 64
org 0x400000

// ---- ELF64 Header ----
ehdr:
    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
    fill 8, 0
    word elf.ET_EXEC            // ET_EXEC
    word elf.EM_AARCH64         // EM_AARCH64
    dword elf.EV_CURRENT        // EV_CURRENT
    qword _start                // e_entry
    qword phdr - ehdr           // e_phoff
    qword 0                     // e_shoff
    dword 0                     // e_flags
    word elf.Elf64Ehdr.SIZE     // e_ehsize
    word elf.Elf64Phdr.SIZE     // e_phentsize
    word 1                      // e_phnum
    word 0, 0, 0

assert $ - ehdr == elf.Elf64Ehdr.SIZE

phdr:
    dword elf.PT_LOAD           // PT_LOAD
    dword elf.PF_R | elf.PF_X   // PF_R | PF_X
    qword 0                     // p_offset
    qword ehdr                  // p_vaddr
    qword ehdr                  // p_paddr
    qword file_end - ehdr       // p_filesz
    qword file_end - ehdr       // p_memsz
    qword 0x1000                // p_align

assert $ - phdr == elf.Elf64Phdr.SIZE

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
end
assert State.SIZE == 952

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
end
assert Tok.COUNT == 44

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

// ---- Entry Point ----
align 4
_start:
    // Linux AArch64 ABI on entry: [sp] = argc, [sp+8] = argv[0], ...
    ldr x19, [sp]               // x19 = argc
    add x20, sp, 8              // x20 = argv

    // Allocate the bump arena via mmap(NULL, ARENA_SIZE, PROT_RW=3, MAP_PRIV_ANON=0x22, -1, 0)
    mov x0, 0
    mov x1, ARENA_SIZE
    mov x2, 3
    mov x3, 0x22
    mov x4, -1
    mov x5, 0
    mov x8, SYS_MMAP
    svc 0
    cmn x0, 4096
    b.hi .oom

    // Initialize State at base of mmap
    mov x28, x0
    add x1, x0, ST_SIZE
    str x1, [x28, ST_ARENA_CUR]
    mov x2, ARENA_SIZE
    add x2, x0, x2
    str x2, [x28, ST_ARENA_END]
    mov x2, -1
    str x2, [x28, ST_EVAL_REGION]

    // Allocate output buffer (4 MiB) and tmp buffer (4 KiB)
    mov x0, OUT_CAP
    bl sys.alloc
    str x0, [x28, ST_OUT_BUF]
    mov x0, OUT_CAP
    str x0, [x28, ST_OUT_CAP]
    mov x0, 4096
    bl sys.alloc
    str x0, [x28, ST_TMP_BUF]

    // Need at least 2 args (prog + subcommand)
    cmp x19, 2
    b.lt .usage_err

    ldr x0, [x20, 8]            // argv[1]
    adr x1, str_as
    bl sys.streq
    cbnz x0, .do_as

    ldr x0, [x20, 8]
    adr x1, str_asm
    bl sys.streq
    cbnz x0, .do_as

    ldr x0, [x20, 8]
    adr x1, str_dis
    bl sys.streq
    cbnz x0, .do_dis

    ldr x0, [x20, 8]
    adr x1, str_advise
    bl sys.streq
    cbnz x0, .do_advise

    ldr x0, [x20, 8]
    adr x1, str_h
    bl sys.streq
    cbnz x0, .usage_ok
    ldr x0, [x20, 8]
    adr x1, str_help
    bl sys.streq
    cbnz x0, .usage_ok

    mov x0, 2
    adr x1, msg_bad_sub
    bl sys.write_cstr
    b .exit_err

.usage_ok:
    mov x0, 1
    adr x1, msg_usage
    bl sys.write_cstr
    mov x0, 0
    bl sys.exit

.usage_err:
    mov x0, 2
    adr x1, msg_usage
    bl sys.write_cstr
    b .exit_err

.oom:
    mov x0, 2
    adr x1, msg_oom
    bl sys.write_cstr
    b .exit_err

// ---- Subcommand: as ----
.do_as:
    // Defaults: arch=ARCH_X86, in_path=0 (x21), out_path=0 (x22)
    mov x21, 0
    mov x22, 0
    mov x23, 2                  // i = 2
.as_arg_loop:
    cmp x23, x19
    b.ge .as_arg_done
    ldr x24, [x20, x23, lsl 3]  // arg = argv[i]

    mov x0, x24
    adr x1, str_raw
    bl sys.streq
    cbnz x0, .as_next

    mov x0, x24
    adr x1, str_h
    bl sys.streq
    cbnz x0, .usage_ok
    mov x0, x24
    adr x1, str_help
    bl sys.streq
    cbnz x0, .usage_ok

    mov x0, x24
    adr x1, str_a
    bl sys.streq
    cbnz x0, .as_opt_arch
    mov x0, x24
    adr x1, str_arch
    bl sys.streq
    cbnz x0, .as_opt_arch

    mov x0, x24
    adr x1, str_abi
    bl sys.streq
    cbnz x0, .as_opt_abi

    mov x0, x24
    adr x1, str_gpu
    bl sys.streq
    cbnz x0, .as_opt_gpu

    mov x0, x24
    adr x1, str_o
    bl sys.streq
    cbnz x0, .as_opt_out

    mov x0, x24
    adr x1, str_map
    bl sys.streq
    cbnz x0, .as_opt_map

    mov x0, x24
    adr x1, str_list
    bl sys.streq
    cbnz x0, .as_opt_list

    mov x0, x24
    adr x1, str_kdbg
    bl sys.streq
    cbnz x0, .as_opt_kdbg

    mov x0, x24
    adr x1, str_depfile
    bl sys.streq
    cbnz x0, .as_opt_depfile

    mov x0, x24
    adr x1, str_pmap
    bl sys.streq
    cbnz x0, .as_opt_pmap

    mov x0, x24
    bl debug_info.is_pmap_eq_opt
    cbnz x0, .as_opt_pmap_eq

    mov x0, x24
    adr x1, str_expand
    bl sys.streq
    cbnz x0, .as_opt_expand

    mov x0, x24
    adr x1, str_gc
    bl sys.streq
    cbnz x0, .as_opt_gc

    mov x0, x24
    adr x1, str_format
    bl sys.streq
    cbnz x0, .as_opt_fmt

    // -I <dir> or -I<dir>
    ldrb w0, [x24]
    cmp w0, '-'
    b.ne .as_pos_arg
    ldrb w1, [x24, 1]
    cmp w1, 'I'
    b.eq .as_opt_inc
    cmp w1, 'D'
    b.eq .as_opt_def
    b .bad_opt

.as_pos_arg:
    cbnz x21, .bad_opt
    mov x21, x24
    b .as_next

.as_opt_inc:
    ldrb w2, [x24, 2]
    cbnz w2, .as_inc_attached
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x0, [x20, x23, lsl 3]
    b .as_inc_add
.as_inc_attached:
    add x0, x24, 2
.as_inc_add:
    bl core_decl.add_inc_dir
    b .as_next

.as_opt_def:
    ldrb w2, [x24, 2]
    cbnz w2, .as_def_attached
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x0, [x20, x23, lsl 3]
    b .as_def_add
.as_def_attached:
    add x0, x24, 2
.as_def_add:
    bl core_decl.add_cli_define
    cbz x0, .bad_opt
    b .as_next

.as_opt_arch:
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x0, [x20, x23, lsl 3]
    bl parse_arch_arg
    cmn x0, 1
    b.eq .bad_arch
    str x0, [x28, ST_ARCH]
    mov x1, 1
    str x1, [x28, ST_ARCH_EXPLICIT]
    b .as_next

.as_opt_abi:
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x0, [x20, x23, lsl 3]
    str x0, [x28, ST_ABI_NAME]
    b .as_next

.as_opt_gpu:
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x0, [x20, x23, lsl 3]
    str x0, [x28, ST_GPU_NAME]
    b .as_next

.as_opt_out:
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x22, [x20, x23, lsl 3]
    b .as_next

.as_opt_map:
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x0, [x20, x23, lsl 3]
    str x0, [x28, ST_MAP_PATH]
    b .as_next

.as_opt_list:
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x0, [x20, x23, lsl 3]
    str x0, [x28, ST_LIST_PATH]
    b .as_next

.as_opt_kdbg:
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x0, [x20, x23, lsl 3]
    str x0, [x28, ST_KDBG_PATH]
    b .as_next

.as_opt_depfile:
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x0, [x20, x23, lsl 3]
    str x0, [x28, ST_DEP_PATH]
    b .as_next

.as_opt_pmap:
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x0, [x20, x23, lsl 3]
    bl debug_info.add_path_prefix_map
    cbz x0, .bad_opt
    b .as_next

.as_opt_pmap_eq:
    add x0, x24, 18
    bl debug_info.add_path_prefix_map
    cbz x0, .bad_opt
    b .as_next

.as_opt_expand:
    mov x0, 1
    str x0, [x28, ST_SHOW_EXPAND]
    b .as_next

.as_opt_gc:
    mov x0, 1
    str x0, [x28, ST_GC_ENABLED]
    b .as_next

.as_opt_fmt:
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x25, [x20, x23, lsl 3]
    mov x0, x25
    adr x1, str_fmt_raw
    bl sys.streq
    cbnz x0, .fmt_is_raw
    mov x0, x25
    adr x1, str_fmt_elfobj
    bl sys.streq
    cbz x0, .bad_opt
    mov x0, FMT_ELF64_OBJ
    str x0, [x28, ST_OUT_FMT]
    b .as_next
.fmt_is_raw:
    str xzr, [x28, ST_OUT_FMT]

.as_next:
    add x23, x23, 1
    b .as_arg_loop

.as_arg_done:
    bl finalize_abi_opt
    cbz x0, .bad_abi
    bl finalize_gpu_opt
    cbz x0, .bad_gpu
    cbz x21, .missing_in
    cbnz x22, .as_have_out
    ldr x0, [x28, ST_OUT_FMT]
    adr x22, str_default_out
    adr x1, str_default_obj
    cmp x0, FMT_ELF64_OBJ
    csel x22, x1, x22, eq
.as_have_out:
    mov x0, x21
    bl core_emit.assemble_file
    cbz x0, .exit_err

    // Write output binary
    mov x0, x22
    ldp x1, x2, [x28, ST_OUT_BUF]
    bl sys.write_file
    cbnz x0, .write_err

    // Optional --kdbg <file> provenance sidecar (runs before --expand/--list/--map while ST_OUT_BUF holds exact binary)
    ldr x0, [x28, ST_KDBG_PATH]
    cbz x0, .as_chk_expand
    bl debug_info.write_kdbg_file
    cbnz x0, .write_err
.as_chk_expand:
    // Optional --expand output to stdout (restores ST_OUT_BUF/ST_OUT_LEN for --list/--map)
    ldr x0, [x28, ST_SHOW_EXPAND]
    cbz x0, .as_chk_list
    bl core_emit.write_expand_stdout
.as_chk_list:
    // Optional --list <file> output (runs before --map so binary bytes are still in ST_OUT_BUF)
    ldr x0, [x28, ST_LIST_PATH]
    cbz x0, .as_chk_map
    bl core_emit.write_list_file
    cbnz x0, .write_err
.as_chk_map:
    // Optional --map <file> output
    ldr x0, [x28, ST_MAP_PATH]
    cbz x0, .as_chk_dep
    bl core_emit.write_map_file
    cbnz x0, .write_err
.as_chk_dep:
    // Optional --depfile <file> Makefile dependency output
    ldr x0, [x28, ST_DEP_PATH]
    cbz x0, .as_ok_exit
    mov x1, x22
    bl core_emit.write_depfile
    cbnz x0, .write_err
.as_ok_exit:
    mov x0, 0
    bl sys.exit

// ---- Subcommand: dis ----
.do_dis:
    mov x0, 64
    str x0, [x28, ST_DIS_BITS]
    str xzr, [x28, ST_DIS_SRC]
    str xzr, [x28, ST_ORG]
    mov x21, 0                  // in_path
    mov x22, 0                  // out_path
    mov x23, 2
.dis_arg_loop:
    cmp x23, x19
    b.ge .dis_arg_done
    ldr x24, [x20, x23, lsl 3]

    mov x0, x24
    adr x1, str_a
    bl sys.streq
    cbnz x0, .dis_opt_arch
    mov x0, x24
    adr x1, str_arch
    bl sys.streq
    cbnz x0, .dis_opt_arch

    mov x0, x24
    adr x1, str_b
    bl sys.streq
    cbnz x0, .dis_opt_bits
    mov x0, x24
    adr x1, str_bits
    bl sys.streq
    cbnz x0, .dis_opt_bits

    mov x0, x24
    adr x1, str_org
    bl sys.streq
    cbnz x0, .dis_opt_org

    mov x0, x24
    adr x1, str_s
    bl sys.streq
    cbnz x0, .dis_opt_src
    mov x0, x24
    adr x1, str_source
    bl sys.streq
    cbnz x0, .dis_opt_src

    mov x0, x24
    adr x1, str_o
    bl sys.streq
    cbnz x0, .dis_opt_out

    mov x0, x24
    adr x1, str_h
    bl sys.streq
    cbnz x0, .usage_ok
    mov x0, x24
    adr x1, str_help
    bl sys.streq
    cbnz x0, .usage_ok

    ldrb w0, [x24]
    cmp w0, '-'
    b.eq .bad_opt

    cbnz x21, .bad_opt
    mov x21, x24
    b .dis_next

.dis_opt_arch:
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x0, [x20, x23, lsl 3]
    bl parse_arch_arg
    cmn x0, 1
    b.eq .bad_arch
    str x0, [x28, ST_ARCH]
    b .dis_next

.dis_opt_bits:
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x0, [x20, x23, lsl 3]
    bl sys.parse_u64
    cbz x1, .bad_opt
    cmp x0, 16
    b.eq .dis_bits_ok
    cmp x0, 32
    b.eq .dis_bits_ok
    cmp x0, 64
    b.ne .bad_opt
.dis_bits_ok:
    str x0, [x28, ST_DIS_BITS]
    b .dis_next

.dis_opt_org:
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x0, [x20, x23, lsl 3]
    bl sys.parse_u64
    cbz x1, .bad_opt
    str x0, [x28, ST_ORG]
    b .dis_next

.dis_opt_src:
    mov x0, 1
    str x0, [x28, ST_DIS_SRC]
    b .dis_next

.dis_opt_out:
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x22, [x20, x23, lsl 3]

.dis_next:
    add x23, x23, 1
    b .dis_arg_loop

.dis_arg_done:
    cbz x21, .missing_in
    mov x0, x21
    bl sys.read_file
    cbz x0, .read_err
    mov x24, x0                 // buf
    mov x25, x1                 // len

    str xzr, [x28, ST_OUT_LEN]
    ldr x2, [x28, ST_ARCH]
    cmp x2, ARCH_AARCH64
    b.eq .dis_run_a64
    mov x0, x24
    mov x1, x25
    bl x86_dis.disasm_buffer
    b .dis_finish
.dis_run_a64:
    mov x0, x24
    mov x1, x25
    bl a64_dis.disasm_buffer

.dis_finish:
    cbnz x22, .dis_write_file
    mov x0, 1
    ldp x1, x2, [x28, ST_OUT_BUF]
    bl sys.write_fd
    mov x0, 0
    bl sys.exit

.dis_write_file:
    mov x0, x22
    ldp x1, x2, [x28, ST_OUT_BUF]
    bl sys.write_file
    cbnz x0, .write_err
    mov x0, 0
    bl sys.exit

// ---- Subcommand: advise ----
.do_advise:
    mov x0, 1
    str x0, [x28, ST_COLLECT_ADV]
    mov x21, 0                  // in_path
    mov x23, 2                  // i = 2
.adv_arg_loop:
    cmp x23, x19
    b.ge .adv_arg_done
    ldr x24, [x20, x23, lsl 3]

    mov x0, x24
    adr x1, str_h
    bl sys.streq
    cbnz x0, .usage_ok
    mov x0, x24
    adr x1, str_help
    bl sys.streq
    cbnz x0, .usage_ok

    mov x0, x24
    adr x1, str_a
    bl sys.streq
    cbnz x0, .adv_opt_arch
    mov x0, x24
    adr x1, str_arch
    bl sys.streq
    cbnz x0, .adv_opt_arch

    mov x0, x24
    adr x1, str_abi
    bl sys.streq
    cbnz x0, .adv_opt_abi

    mov x0, x24
    adr x1, str_gpu
    bl sys.streq
    cbnz x0, .adv_opt_gpu

    mov x0, x24
    adr x1, str_format
    bl sys.streq
    cbnz x0, .adv_opt_fmt

    mov x0, x24
    adr x1, str_contracts
    bl sys.streq
    cbnz x0, .adv_opt_contracts

    mov x0, x24
    adr x1, str_explain
    bl sys.streq
    cbnz x0, .adv_opt_explain

    mov x0, x24
    adr x1, str_intent
    bl sys.streq
    cbnz x0, .adv_opt_intent

    mov x0, x24
    adr x1, str_strict
    bl sys.streq
    cbnz x0, .adv_opt_strict

    mov x0, x24
    adr x1, str_hide
    bl sys.streq
    cbnz x0, .adv_opt_hide

    mov x0, x24
    adr x1, str_gc
    bl sys.streq
    cbnz x0, .adv_opt_gc

    ldrb w0, [x24]
    cmp w0, '-'
    b.ne .adv_pos_arg
    ldrb w1, [x24, 1]
    cmp w1, 'I'
    b.eq .adv_opt_inc
    cmp w1, 'D'
    b.eq .adv_opt_def
    b .bad_opt

.adv_pos_arg:
    cbnz x21, .bad_opt
    mov x21, x24
    b .adv_next

.adv_opt_inc:
    ldrb w2, [x24, 2]
    cbnz w2, .adv_inc_att
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x0, [x20, x23, lsl 3]
    b .adv_inc_add
.adv_inc_att:
    add x0, x24, 2
.adv_inc_add:
    bl core_decl.add_inc_dir
    b .adv_next

.adv_opt_def:
    ldrb w2, [x24, 2]
    cbnz w2, .adv_def_att
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x0, [x20, x23, lsl 3]
    b .adv_def_add
.adv_def_att:
    add x0, x24, 2
.adv_def_add:
    bl core_decl.add_cli_define
    cbz x0, .bad_opt
    b .adv_next

.adv_opt_arch:
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x0, [x20, x23, lsl 3]
    bl parse_arch_arg
    cmn x0, 1
    b.eq .bad_arch
    str x0, [x28, ST_ARCH]
    mov x1, 1
    str x1, [x28, ST_ARCH_EXPLICIT]
    b .adv_next

.adv_opt_abi:
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x0, [x20, x23, lsl 3]
    str x0, [x28, ST_ABI_NAME]
    b .adv_next

.adv_opt_gpu:
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x0, [x20, x23, lsl 3]
    str x0, [x28, ST_GPU_NAME]
    b .adv_next

.adv_opt_fmt:
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x25, [x20, x23, lsl 3]
    mov x0, x25
    adr x1, str_fmt_raw
    bl sys.streq
    cbnz x0, .adv_fmt_raw
    mov x0, x25
    adr x1, str_fmt_elfobj
    bl sys.streq
    cbz x0, .bad_opt
    mov x0, FMT_ELF64_OBJ
    str x0, [x28, ST_OUT_FMT]
    b .adv_next
.adv_fmt_raw:
    str xzr, [x28, ST_OUT_FMT]
    b .adv_next

.adv_opt_contracts:
    ldr x0, [x28, ST_ADV_FLAGS]
    orr x0, x0, ADVF_CONTRACTS
    str x0, [x28, ST_ADV_FLAGS]
    b .adv_next

.adv_opt_explain:
    ldr x0, [x28, ST_ADV_FLAGS]
    orr x0, x0, ADVF_EXPLAIN
    str x0, [x28, ST_ADV_FLAGS]
    b .adv_next

.adv_opt_intent:
    ldr x0, [x28, ST_ADV_FLAGS]
    orr x0, x0, ADVF_INTENT
    str x0, [x28, ST_ADV_FLAGS]
    b .adv_next

.adv_opt_strict:
    ldr x0, [x28, ST_ADV_FLAGS]
    orr x0, x0, ADVF_STRICT
    str x0, [x28, ST_ADV_FLAGS]
    b .adv_next

.adv_opt_gc:
    mov x0, 1
    str x0, [x28, ST_GC_ENABLED]
    b .adv_next

.adv_opt_hide:
    add x23, x23, 1
    cmp x23, x19
    b.ge .bad_opt
    ldr x25, [x20, x23, lsl 3]
    ldr x1, [x28, ST_ADV_HIDES]
    cbnz x1, .adv_hide_have
    mov x0, 64 * 8
    bl sys.alloc
    mov x1, x0
    str x1, [x28, ST_ADV_HIDES]
.adv_hide_have:
    ldr x2, [x28, ST_ADV_HIDE_LEN]
    cmp x2, 64
    b.ge .adv_next
    str x25, [x1, x2, lsl 3]
    add x2, x2, 1
    str x2, [x28, ST_ADV_HIDE_LEN]

.adv_next:
    add x23, x23, 1
    b .adv_arg_loop

.adv_arg_done:
    bl finalize_abi_opt
    cbz x0, .bad_abi
    bl finalize_gpu_opt
    cbz x0, .bad_gpu
    cbz x21, .missing_in
    mov x0, x21
    bl core_emit.assemble_file
    cbz x0, .exit_err

    bl advise.run_advise
    mov x19, x0
    ldp x1, x2, [x28, ST_OUT_BUF]
    cbz x2, .adv_exit_ok
    mov x0, 1
    bl sys.write_fd
.adv_exit_ok:
    mov x0, x19
    bl sys.exit

.missing_in:
    mov x0, 2
    adr x1, msg_missing_in
    bl sys.write_cstr
    b .exit_err
.bad_opt:
    mov x0, 2
    adr x1, msg_bad_opt
    bl sys.write_cstr
    b .exit_err
.bad_arch:
    mov x0, 2
    adr x1, msg_bad_arch
    bl sys.write_cstr
    b .exit_err
.bad_abi:
    mov x0, 2
    adr x1, msg_bad_abi
    bl sys.write_cstr
    b .exit_err
.bad_gpu:
    mov x0, 2
    adr x1, msg_bad_gpu
    bl sys.write_cstr
    b .exit_err
.read_err:
    mov x0, 2
    adr x1, msg_read_err
    bl sys.write_cstr
    b .exit_err
.write_err:
    mov x0, 2
    adr x1, msg_write_err
    bl sys.write_cstr
.exit_err:
    mov x0, 1
    bl sys.exit

// parse_arch_arg(x0=str) -> x0 = ARCH_X86 / ARCH_AARCH64 / -1
parse_arch_arg:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    adr x1, str_x86
    bl sys.strcaseeq
    cbnz x0, .pa_x86
    mov x0, x19
    adr x1, str_x86_64
    bl sys.strcaseeq
    cbnz x0, .pa_x86
    mov x0, x19
    adr x1, str_x86d64
    bl sys.strcaseeq
    cbnz x0, .pa_x86
    mov x0, x19
    adr x1, str_amd64
    bl sys.strcaseeq
    cbnz x0, .pa_x86
    mov x0, x19
    adr x1, str_aarch64
    bl sys.strcaseeq
    cbnz x0, .pa_a64
    mov x0, x19
    adr x1, str_arm64
    bl sys.strcaseeq
    cbnz x0, .pa_a64
    mov x0, -1
    b .pa_ret
.pa_x86:
    mov x0, ARCH_X86
    b .pa_ret
.pa_a64:
    mov x0, ARCH_AARCH64
.pa_ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// lookup_abi_tag(x0=str) -> x0=tag (0=none, 1..6=exact ABI, 10=sysv/linux, 11=win64/windows, 12=darwin/macos, 13=lp64, 14=llp64, -1=unknown)
lookup_abi_tag:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    adr x20, abi_name_tbl
.lat_lp:
    ldr x1, [x20, 0]
    cbz x1, .lat_none
    mov x0, x19
    bl sys.strcaseeq
    cbnz x0, .lat_hit
    add x20, x20, 16
    b .lat_lp
.lat_hit:
    ldr x0, [x20, 8]
    b .lat_ret
.lat_none:
    mov x0, -1
.lat_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// finalize_abi_opt() -> x0=1 (ok) / 0 (invalid or incompatible with --arch)
finalize_abi_opt:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    ldr x0, [x28, ST_ABI_NAME]
    cbz x0, .fao_ok
    ldr x19, [x28, ST_ARCH]
    ldr x20, [x28, ST_ARCH_EXPLICIT]
    bl lookup_abi_tag
    cmp x0, 0
    b.lt .fao_bad
    cbz x0, .fao_none
    cmp x0, 6
    b.le .fao_have_id
    // Arch-relative shorthands: 10=sysv/linux, 11=win64/windows, 12=darwin/macos
    cmp x0, 10
    b.eq .fao_fam_sysv
    cmp x0, 11
    b.eq .fao_fam_win64
    cmp x0, 12
    b.ne .fao_bad
    cmp x19, ARCH_AARCH64
    mov x1, ABI_DARWIN_A64
    mov x2, ABI_DARWIN_X64
    csel x0, x1, x2, eq
    b .fao_have_id
.fao_fam_sysv:
    cmp x19, ARCH_AARCH64
    mov x1, ABI_AAPCS64
    mov x2, ABI_SYSV_X64
    csel x0, x1, x2, eq
    b .fao_have_id
.fao_fam_win64:
    cmp x19, ARCH_AARCH64
    mov x1, ABI_WIN64_A64
    mov x2, ABI_WIN64_X64
    csel x0, x1, x2, eq
.fao_have_id:
    // Map ABI ID (1..6) -> canonical name ptr (x1) & required arch (x2)
    adr x3, abi_canon_tbl
    sub x4, x0, 1
    lsl x4, x4, 4
    add x3, x3, x4
    ldp x1, x2, [x3]
    cbz x20, .fao_apply
    cmp x19, x2
    b.ne .fao_bad
.fao_apply:
    str x2, [x28, ST_ARCH]
    str x0, [x28, ST_ABI]
    str x1, [x28, ST_ABI_NAME]
    b .fao_ok
.fao_none:
    str xzr, [x28, ST_ABI]
    str xzr, [x28, ST_ABI_NAME]
.fao_ok:
    mov x0, 1
    b .fao_ret
.fao_bad:
    mov x0, 0
.fao_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// lookup_gpu_tag(x0=str) -> x0=tag (0=none, 1..5=exact GPU, 10=amd/rdna, -1=unknown)
lookup_gpu_tag:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    adr x20, gpu_name_tbl
.lgt_lp:
    ldr x1, [x20, 0]
    cbz x1, .lgt_none
    mov x0, x19
    bl sys.strcaseeq
    cbnz x0, .lgt_hit
    add x20, x20, 16
    b .lgt_lp
.lgt_hit:
    ldr x0, [x20, 8]
    b .lgt_ret
.lgt_none:
    mov x0, -1
.lgt_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// finalize_gpu_opt() -> x0=1 (ok) / 0 (invalid)
finalize_gpu_opt:
    stp x29, x30, [sp, -16]!
    ldr x0, [x28, ST_GPU_NAME]
    cbz x0, .fgo_ok
    bl lookup_gpu_tag
    cmp x0, 0
    b.lt .fgo_bad
    cbz x0, .fgo_none
    cmp x0, 5
    b.gt .fgo_bad
    adr x1, gpu_canon_tbl
    sub x2, x0, 1
    ldr x1, [x1, x2, lsl 3]
    str x0, [x28, ST_GPU]
    str x1, [x28, ST_GPU_NAME]
    b .fgo_ok
.fgo_none:
    str xzr, [x28, ST_GPU]
    str xzr, [x28, ST_GPU_NAME]
.fgo_ok:
    mov x0, 1
    b .fgo_ret
.fgo_bad:
    mov x0, 0
.fgo_ret:
    ldp x29, x30, [sp], 16
    ret

// ---- CLI String Constants ----
str_as:          byte "as", 0
str_asm:         byte "asm", 0
str_dis:         byte "dis", 0
str_advise:      byte "advise", 0
str_contracts:   byte "--contracts", 0
str_explain:     byte "--explain", 0
str_intent:      byte "--intent", 0
str_strict:      byte "--strict", 0
str_hide:        byte "--hide", 0
str_h:           byte "-h", 0
str_help:        byte "--help", 0
str_raw:         byte "--raw", 0
str_a:           byte "-a", 0
str_arch:        byte "--arch", 0
str_abi:         byte "--abi", 0
str_gpu:         byte "--gpu", 0
str_gpu_a7xx:    byte "adreno_a7xx", 0
str_gpu_adreno:  byte "adreno", 0
str_gpu_a7:      byte "a7xx", 0
str_gpu_rdna2:   byte "amd_rdna2", 0
str_gpu_r2:      byte "rdna2", 0
str_gpu_g1030:   byte "gfx1030", 0
str_gpu_rdna3:   byte "amd_rdna3", 0
str_gpu_r3:      byte "rdna3", 0
str_gpu_g1100:   byte "gfx1100", 0
str_gpu_spv:     byte "spirv10", 0
str_gpu_spirv:   byte "spirv", 0
str_gpu_vk:      byte "vulkan", 0
str_gpu_ir:      byte "shader_ir", 0
str_gpu_amd:     byte "amd", 0
str_gpu_rdna:    byte "rdna", 0
str_abi_none:          byte "none", 0
str_abi_sysv:          byte "sysv", 0
str_abi_linux:         byte "linux", 0
str_abi_win64:         byte "win64", 0
str_abi_windows:       byte "windows", 0
str_abi_darwin:        byte "darwin", 0
str_abi_macos:         byte "macos", 0
str_abi_sysv_x64:      byte "sysv_x64", 0
str_abi_linux_x86_64:  byte "linux_x86_64", 0
str_abi_sysv_amd64:    byte "sysv_amd64", 0
str_abi_win64_x64:     byte "win64_x64", 0
str_abi_windows_x86_64: byte "windows_x86_64", 0
str_abi_darwin_x64:    byte "darwin_x64", 0
str_abi_macos_x86_64:  byte "macos_x86_64", 0
str_abi_aapcs64:       byte "aapcs64", 0
str_abi_linux_a64:     byte "linux_aarch64", 0
str_abi_sysv_a64:      byte "sysv_aarch64", 0
str_abi_win64_a64:     byte "win64_a64", 0
str_abi_windows_a64:   byte "windows_aarch64", 0
str_abi_win_arm64:     byte "win_arm64", 0
str_abi_darwin_a64:    byte "darwin_a64", 0
str_abi_macos_a64:     byte "macos_aarch64", 0
str_abi_lp64:          byte "lp64", 0
str_abi_llp64:         byte "llp64", 0
align 8
abi_name_tbl:
    qword str_abi_none, 0
    qword str_abi_sysv_x64, ABI_SYSV_X64
    qword str_abi_linux_x86_64, ABI_SYSV_X64
    qword str_abi_sysv_amd64, ABI_SYSV_X64
    qword str_abi_win64_x64, ABI_WIN64_X64
    qword str_abi_windows_x86_64, ABI_WIN64_X64
    qword str_abi_aapcs64, ABI_AAPCS64
    qword str_abi_linux_a64, ABI_AAPCS64
    qword str_abi_sysv_a64, ABI_AAPCS64
    qword str_abi_win64_a64, ABI_WIN64_A64
    qword str_abi_windows_a64, ABI_WIN64_A64
    qword str_abi_win_arm64, ABI_WIN64_A64
    qword str_abi_darwin_a64, ABI_DARWIN_A64
    qword str_abi_macos_a64, ABI_DARWIN_A64
    qword str_abi_darwin_x64, ABI_DARWIN_X64
    qword str_abi_macos_x86_64, ABI_DARWIN_X64
    qword str_abi_sysv, 10
    qword str_abi_linux, 10
    qword str_abi_win64, 11
    qword str_abi_windows, 11
    qword str_abi_darwin, 12
    qword str_abi_macos, 12
    qword str_abi_lp64, 13
    qword str_abi_llp64, 14
    qword 0, 0
abi_canon_tbl:
    qword str_abi_sysv_x64, ARCH_X86
    qword str_abi_win64_x64, ARCH_X86
    qword str_abi_aapcs64, ARCH_AARCH64
    qword str_abi_win64_a64, ARCH_AARCH64
    qword str_abi_darwin_a64, ARCH_AARCH64
    qword str_abi_darwin_x64, ARCH_X86
gpu_name_tbl:
    qword str_abi_none, 0
    qword str_gpu_a7xx, GPU_ADRENO_A7XX
    qword str_gpu_adreno, GPU_ADRENO_A7XX
    qword str_gpu_a7, GPU_ADRENO_A7XX
    qword str_gpu_rdna2, GPU_AMD_RDNA2
    qword str_gpu_r2, GPU_AMD_RDNA2
    qword str_gpu_g1030, GPU_AMD_RDNA2
    qword str_gpu_rdna3, GPU_AMD_RDNA3
    qword str_gpu_r3, GPU_AMD_RDNA3
    qword str_gpu_g1100, GPU_AMD_RDNA3
    qword str_gpu_spv, GPU_SPIRV10
    qword str_gpu_spirv, GPU_SPIRV10
    qword str_gpu_vk, GPU_SPIRV10
    qword str_gpu_ir, GPU_SHADER_IR
    qword str_gpu_amd, 10
    qword str_gpu_rdna, 10
    qword 0, 0
gpu_canon_tbl:
    qword str_gpu_a7xx, str_gpu_rdna2, str_gpu_rdna3, str_gpu_spv, str_gpu_ir
str_b:           byte "-b", 0
str_bits:        byte "--bits", 0
str_org:         byte "--org", 0
str_s:           byte "-s", 0
str_source:      byte "--source", 0
str_o:           byte "-o", 0
str_map:         byte "--map", 0
str_list:        byte "--list", 0
str_kdbg:        byte "--kdbg", 0
str_depfile:     byte "--depfile", 0
str_pmap:        byte "--path-prefix-map", 0
str_expand:      byte "--expand", 0
str_gc:          byte "--gc", 0
str_format:      byte "--format", 0
str_fmt_raw:     byte "raw", 0
str_fmt_elfobj:  byte "elf64-obj", 0
str_default_out: byte "a.bin", 0
str_default_obj: byte "a.o", 0
str_x86:         byte "x86", 0
str_x86_64:      byte "x86_64", 0
str_x86d64:      byte "x86-64", 0
str_amd64:       byte "amd64", 0
str_aarch64:     byte "aarch64", 0
str_arm64:       byte "arm64", 0

msg_usage:
    byte "Kyogre Assembly Toolchain\n"
    byte "Usage:\n"
    byte "  kyogre as|asm [--arch x86|aarch64] [--abi <profile>] [--gpu <target>] [-I <dir>]... [-D <NAME[=VAL]>]... [--raw] [--gc] [--expand] [--format raw|elf64-obj] [--map <file>] [--list <file>] [--kdbg <file>] [--depfile <file>] [--path-prefix-map OLD=NEW]... <input.asm> [-o <output.bin>]\n"
    byte "  kyogre dis [--arch x86|aarch64] [--bits 16|32|64] [--org <addr>] [--source] <input.bin> [-o <output.asm>]\n"
    byte "  kyogre advise [--arch x86|aarch64] [--abi <profile>] [--gpu <target>] [-I <dir>]... [-D <NAME[=VAL]>]... [--gc] [--contracts] [--strict] [--explain] [--intent] [--hide <rule>]... <input.asm>\n", 0
msg_oom:        byte "fatal: mmap failed\n", 0
msg_bad_sub:    byte "error: unknown subcommand (expected 'as', 'asm', 'dis', or 'advise')\n", 0
msg_missing_in: byte "error: missing input file\n", 0
msg_bad_opt:    byte "error: invalid option or missing option argument\n", 0
msg_bad_arch:   byte "error: unknown architecture\n", 0
msg_bad_abi:    byte "error: unknown or arch-incompatible ABI profile\n", 0
msg_bad_gpu:    byte "error: unknown GPU target profile\n", 0
msg_read_err:   byte "error: cannot read input file\n", 0
msg_write_err:  byte "error: cannot write output file\n", 0

align 4
include once "sys.asm"
align 4
include once "lexer.asm"
align 4
include once "expr.asm"
align 4
include once "core.asm"
align 4
include once "core_emit.asm"
align 4
include once "core_gc.asm"
align 4
include once "core_decl.asm"
align 4
include once "core_abi.asm"
align 4
include once "shader.asm" as shdr
emit gpu_ir3.text
emit gpu_spv.text
emit gpu_rdna.text
include once "ext.asm"
align 4
include once "frames.asm"
align 4
include once "ieee.asm"
align 4
include once "a64_enc.asm"
align 4
include once "a64_simd.asm"
align 4
include once "a64_dis.asm"
align 4
include once "x86_enc.asm"
align 4
include once "x86_simd.asm"
include once "x86_x87.asm"
align 4
include once "x86_dis.asm"
align 4
include once "elf64_obj.asm"
align 4
include once "debug_info.asm"
align 4
include once "advise.asm"
align 4
include once "advise_contracts.asm"
align 4
include once "advise_rules.asm"
align 4
include once "advise_intent.asm"

align 8
file_end:
assert file_end - ehdr <= 512 * 1024
