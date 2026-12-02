// WP9 kyogre constants & ABI/GPU tag lookups for differential testing of core_abi + core_decl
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
ST_ARENA_CUR      = wp3.ST_ARENA_CUR
ST_ARENA_END      = wp3.ST_ARENA_END
ST_ERR_COUNT      = wp3.ST_ERR_COUNT
ST_OUT_BUF        = wp3.ST_OUT_BUF
ST_OUT_LEN        = wp3.ST_OUT_LEN
ST_OUT_CAP        = wp3.ST_OUT_CAP
ST_DEP_PATH       = wp3.ST_DEP_PATH
ST_DEP_LIST       = wp3.ST_DEP_LIST
ST_DEP_LEN        = wp3.ST_DEP_LEN
ST_DEP_CAP        = wp3.ST_DEP_CAP
ST_DIAG_QUIET     = wp3.ST_DIAG_QUIET
ST_TMP_BUF        = wp3.ST_TMP_BUF
ST_COLLECT_ADV    = wp3.ST_COLLECT_ADV
ST_ADV_IGNORES    = wp3.ST_ADV_IGNORES
ST_ADV_IGNORE_LEN = wp3.ST_ADV_IGNORE_LEN
ST_CUR_DOLLAR     = wp3.ST_CUR_DOLLAR
ST_ALLOW_UNRES    = wp3.ST_ALLOW_UNRES
ST_LAYOUT_ONLY    = wp3.ST_LAYOUT_ONLY
ST_DOLLAR_INV     = wp3.ST_DOLLAR_INV
ST_EV_RSYM        = wp3.ST_EV_RSYM
ST_EV_RREG        = wp3.ST_EV_RREG
ST_EV_RADD        = wp3.ST_EV_RADD
ST_EV_ROP         = wp3.ST_EV_ROP

ST_ARCH           = 184
ST_ABI            = 192
ST_ABI_NAME       = 200
ST_GPU            = 208
ST_GPU_NAME       = 216
ST_OUT_FMT        = 224
ST_ORG            = 232
ST_ACT_REG        = 240
ST_CONTRACTS      = 248
ST_CONTRACT_LEN   = 256
ST_PINS           = 264
ST_PIN_LEN        = 272
ST_INC_DIRS       = 280
ST_INC_LEN        = 288
ST_CLI_DEFS       = 296
ST_CLI_DEF_LEN    = 304
ST_ASSERTS        = 312
ST_ASSERT_LEN     = 320
ST_ASSERT_CAP     = 328
ST_STMT_LEN       = 336
ST_CUR_MOD        = 344
ST_CUR_SCOPE      = 352
ST_CUR_FILE       = 360
ST_EVAL_FRAME     = 368
ST_REG_LEN        = 376
ST_CUR_EXP        = 384
ST_MCASES         = 392
ST_MCASE_LEN      = 400
ST_MARMS          = 408
ST_MARM_LEN       = 416
ST_REG_ARR        = 424     // test-only backing array for RegRec*
ST_SYM_ARR        = 432     // test-only backing array for Symbol*
ST_SYM_LEN        = 440     // test-only symbol count
ST_STMT_ARR       = 448     // test-only backing array for Stmt*
ST_PFT_CALLS      = 456     // test-only counter for core.parse_file_tokens
ST_CB_CALLS       = 464     // test-only counter for advise_contracts.maybe_record_cb_field
ST_RMC_CALLS      = 472     // test-only counter for core_emit.record_match_case
ST_RMC_LAST_FILE  = 480     // test-only last 7th arg passed to record_match_case
ST_ORG_BLOCKED    = 488     // test-only flag for mark_org_blocked
ST_WP9_SIZE       = 512

AI_IGN_FILE = wp3.AI_IGN_FILE
AI_IGN_LINE = wp3.AI_IGN_LINE
AI_IGN_TEXT = wp3.AI_IGN_TEXT
AI_IGN_SIZE = wp3.AI_IGN_SIZE

TOK_EOF       = wp3.TOK_EOF
TOK_NEWLINE   = wp3.TOK_NEWLINE
TOK_IDENT     = wp3.TOK_IDENT
TOK_DOT_IDENT = wp3.TOK_DOT_IDENT
TOK_INT       = wp3.TOK_INT
TOK_STRING    = wp3.TOK_STRING
TOK_DOLLAR    = wp3.TOK_DOLLAR
TOK_COLON     = wp3.TOK_COLON
TOK_COMMA     = wp3.TOK_COMMA
TOK_LBRACKET  = wp3.TOK_LBRACKET
TOK_RBRACKET  = wp3.TOK_RBRACKET
TOK_LPAREN    = wp3.TOK_LPAREN
TOK_RPAREN    = wp3.TOK_RPAREN
TOK_PLUS      = wp3.TOK_PLUS
TOK_MINUS     = wp3.TOK_MINUS
TOK_STAR      = wp3.TOK_STAR
TOK_TILDE     = wp3.TOK_TILDE
TOK_AMP       = wp3.TOK_AMP
TOK_CARET     = wp3.TOK_CARET
TOK_PIPE      = wp3.TOK_PIPE
TOK_SHL       = wp3.TOK_SHL
TOK_SHR       = wp3.TOK_SHR
TOK_EQ        = wp3.TOK_EQ
TOK_DOT       = wp3.TOK_DOT
TOK_HASH      = wp3.TOK_HASH
TOK_BANG      = wp3.TOK_BANG
TOK_EQEQ      = wp3.TOK_EQEQ
TOK_NEQ       = wp3.TOK_NEQ
TOK_AT        = wp3.TOK_AT
TOK_LT        = wp3.TOK_LT
TOK_LE        = wp3.TOK_LE
TOK_GT        = wp3.TOK_GT
TOK_GE        = wp3.TOK_GE
TOK_PLUSEQ    = wp3.TOK_PLUSEQ
TOK_MINUSEQ   = wp3.TOK_MINUSEQ
TOK_AMPEQ     = wp3.TOK_AMPEQ
TOK_PIPEEQ    = wp3.TOK_PIPEEQ
TOK_SHLEQ     = wp3.TOK_SHLEQ
TOK_SHREQ     = wp3.TOK_SHREQ
TOK_FLOAT     = wp3.TOK_FLOAT
TOK_LBRACE    = wp3.TOK_LBRACE
TOK_RBRACE    = wp3.TOK_RBRACE
TOK_STAREQ    = wp3.TOK_STAREQ
TOK_ASHREQ    = wp3.TOK_ASHREQ
TOK_COLONEQ   = wp3.TOK_COLONEQ

TK_KIND = wp3.TK_KIND
TK_LINE = wp3.TK_LINE
TK_TEXT = wp3.TK_TEXT
TK_LO   = wp3.TK_LO
TK_HI   = wp3.TK_HI
TK_SIZE = wp3.TK_SIZE

RELOC_OP_NONE       = wp3.RELOC_OP_NONE
RELOC_OP_LO12       = wp3.RELOC_OP_LO12
RELOC_OP_GOT        = wp3.RELOC_OP_GOT
RELOC_OP_GOT_LO12   = wp3.RELOC_OP_GOT_LO12
RELOC_OP_TPREL_HI12 = wp3.RELOC_OP_TPREL_HI12
RELOC_OP_TPREL_LO12 = wp3.RELOC_OP_TPREL_LO12
RELOC_OP_GOTPCREL   = wp3.RELOC_OP_GOTPCREL
RELOC_OP_PLT        = wp3.RELOC_OP_PLT
RELOC_OP_TPOFF      = wp3.RELOC_OP_TPOFF

EXPR_INT      = wp3.EXPR_INT
EXPR_DOLLAR   = wp3.EXPR_DOLLAR
EXPR_SYM      = wp3.EXPR_SYM
EXPR_LOCAL    = wp3.EXPR_LOCAL
EXPR_QUAL     = wp3.EXPR_QUAL
EXPR_UNARY    = wp3.EXPR_UNARY
EXPR_BINARY   = wp3.EXPR_BINARY
EXPR_PRIV_SYM = wp3.EXPR_PRIV_SYM
EXPR_RELOC    = wp3.EXPR_RELOC

EX_KIND = wp3.EX_KIND
EX_LINE = wp3.EX_LINE
EX_LO   = wp3.EX_LO
EX_HI   = wp3.EX_HI
EX_A    = wp3.EX_A
EX_B    = wp3.EX_B
EX_OP   = wp3.EX_OP
EX_FILE = wp3.EX_FILE
EX_SIZE = wp3.EX_SIZE

EVF_ADDR      = wp3.EVF_ADDR
EVF_LABEL_DEP = wp3.EVF_LABEL_DEP
EVF_UNRES     = wp3.EVF_UNRES

ARCH_X86      = 0
ARCH_AARCH64  = 1

ABI_SYSV_X64   = 1
ABI_WIN64_X64  = 2
ABI_AAPCS64    = 3
ABI_WIN64_A64  = 4
ABI_DARWIN_A64 = 5
ABI_DARWIN_X64 = 6

GPU_ADRENO_A7XX = 1
GPU_AMD_RDNA2   = 2
GPU_AMD_RDNA3   = 3
GPU_SPIRV10     = 4
GPU_SHADER_IR   = 5

FMT_FLAT      = 0
FMT_ELF64_OBJ = 1

CPU_FEAT_ASIMD = 1
CPU_FEAT_SSE2  = 2
CPU_FEAT_SSE41 = 4
CPU_FEAT_AVX   = 8
CPU_FEAT_AVX2  = 16
CPU_FEAT_FMA3  = 32
CPU_FEAT_SHANI = 64

REG_ATTR_ALLOC        = 1
REG_ATTR_WRITE        = 2
REG_ATTR_EXEC         = 4
REG_ATTR_NOBITS       = 8
REG_ATTR_HAS_REQUIRES = 16
REG_ATTR_ADDRESS      = 64

CT_MOD        = 0
CT_NAME       = 8
CT_FILE       = 16
CT_LINE       = 24
CT_IN_MASK    = 32
CT_IN_VEC     = 40
CT_OUT_MASK   = 48
CT_OUT_VEC    = 56
CT_CLOB_MASK  = 64
CT_CLOB_VEC   = 72
CT_STACK_MAX  = 80
CT_STACK_NET  = 88
CT_FLAGS      = 96
CT_SIZE       = 104

CT_FLG_CLOB_FLAGS = 1
CT_FLG_HAS_SMAX   = 2
CT_FLG_HAS_SNET   = 4
CT_FLG_NORETURN   = 8
CT_FLG_CALLBACK   = 16

AS_MOD   = 0
AS_SCOPE = 8
AS_STMT  = 16
AS_LHS   = 24
AS_OP    = 32
AS_RHS   = 40
AS_LINE  = 48
AS_FILE  = 56
AS_SIZE  = 64

MC_MID      = 0
MC_MOD      = 8
MC_SCOPE    = 16
MC_IS_ZERO  = 24
MC_EXPR     = 32
MC_LINE     = 40
MC_FILE     = 48
MC_STMT_IDX = 56
MC_SIZE     = 64

MAM_FILE       = 0
MAM_LINE       = 8
MAM_CMP_START  = 16
MAM_BODY_START = 24
MAM_BODY_END   = 32
MAM_HAS_EXIT   = 40
MAM_EXIT_IDX   = 48
MAM_MOD        = 56
MAM_SIZE       = 64

RP_NAME       = 0
RP_DEFAULT    = 8
RP_ARG        = 16
RP_ARG_MOD    = 24
RP_ARG_SCOPE  = 32
RP_ARG_REGION = 40
RP_EVAL       = 48
RP_SIZE       = 56

RG_MOD       = 0
RG_NAME      = 8
RG_ALIGN     = 16
RG_EMITTED   = 24
RG_STMTS     = 32
RG_STMT_LEN  = 40
RG_ASSERTS   = 48
RG_ASRT_LEN  = 56
RG_ASRT_CAP  = 64
RG_MCASES    = 72
RG_MCASE_LEN = 80
RG_MARMS     = 88
RG_MARM_LEN  = 96
RG_PARAMS    = 104
RG_PARAM_LEN = 112
RG_SIZE      = 128

SM_KIND     = 0
SM_NAME     = 8
SM_MOD      = 16
SM_SCOPE    = 24
SM_ADDR     = 32
SM_ADDR_DEF = 40
SM_REG_IDX  = 48
SM_SIZE     = 64

SYM_LABEL = 0
SYM_CONST = 1

SN_KIND      = 0
SN_FILE      = 8
SN_LINE      = 16
SN_MOD       = 24
SN_SCOPE     = 32
SN_BITS      = 40
SN_OFFSET    = 48
SN_SIZE_B    = 56
SN_ARG1      = 64
SN_ARG2      = 72
SN_ARG3      = 80
SN_SRC_REG   = 88
SN_FRAME_ID  = 96
SN_SUGAR     = 104
SN_MECH_CALL = 112
SN_EXP_ID    = 120
SN_SIZE      = 128

STMT_LABEL  = 0
STMT_ALIGN  = 1
STMT_ANCHOR = 2

contract lookup_abi_tag
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
    stack_max 64
    stack_net 0
end

contract lookup_gpu_tag
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
    stack_max 64
    stack_net 0
end

align 4
lookup_abi_tag:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let name @ abi.s0, tbl @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            name = a0
            addr.near @tbl, .abi_tbl
        .lp:
            a1 = mem64[tbl]
            if a1 == 0 then
                r0 = -1
                goto .ret
            end
            a0 = name
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = mem64[tbl + 8]
                goto .ret
            end
            tbl += 16
            goto .lp
        .ret:
        end
        ret
    end
.ab_none:   byte "none", 0
.ab_sx64:   byte "sysv_x64", 0
.ab_wx64:   byte "win64_x64", 0
.ab_a64:    byte "aapcs64", 0
.ab_wa64:   byte "win64_a64", 0
.ab_da64:   byte "darwin_a64", 0
.ab_dx64:   byte "darwin_x64", 0
.ab_sysv:   byte "sysv", 0
.ab_win64:  byte "win64", 0
.ab_darwin: byte "darwin", 0
.ab_lp64:   byte "lp64", 0
.ab_llp64:  byte "llp64", 0
align 8
.abi_tbl:
    qword .ab_none, 0, .ab_sx64, 1, .ab_wx64, 2, .ab_a64, 3
    qword .ab_wa64, 4, .ab_da64, 5, .ab_dx64, 6
    qword .ab_sysv, 10, .ab_win64, 11, .ab_darwin, 12, .ab_lp64, 13, .ab_llp64, 14
    qword 0, 0

align 4
lookup_gpu_tag:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let name @ abi.s0, tbl @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            name = a0
            addr.near @tbl, .gpu_tbl
        .lp:
            a1 = mem64[tbl]
            if a1 == 0 then
                r0 = -1
                goto .ret
            end
            a0 = name
            invoke sys.strcaseeq
            if r0 ~= 0 then
                r0 = mem64[tbl + 8]
                goto .ret
            end
            tbl += 16
            goto .lp
        .ret:
        end
        ret
    end
.gp_none: byte "none", 0
.gp_a7xx: byte "adreno_a7xx", 0
.gp_r2:   byte "amd_rdna2", 0
.gp_r3:   byte "amd_rdna3", 0
.gp_spv:  byte "spirv10", 0
.gp_ir:   byte "shader_ir", 0
.gp_amd:  byte "amd", 0
.gp_rdna: byte "rdna", 0
align 8
.gpu_tbl:
    qword .gp_none, 0, .gp_a7xx, 1, .gp_r2, 2, .gp_r3, 3, .gp_spv, 4, .gp_ir, 5
    qword .gp_amd, 10, .gp_rdna, 10, 0, 0
