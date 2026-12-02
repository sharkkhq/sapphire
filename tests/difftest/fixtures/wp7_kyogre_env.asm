// Minimal kyogre constants environment for WP7 differential testing (elf64_obj + core_gc)
import "std/abi/linux.asm" as lsys

SYS_OPENAT = lsys.SYS_OPENAT
SYS_CLOSE  = lsys.SYS_CLOSE
SYS_READ   = lsys.SYS_READ
SYS_WRITE  = lsys.SYS_WRITE
SYS_EXIT   = lsys.SYS_EXIT
SYS_MMAP   = lsys.SYS_MMAP
AT_FDCWD   = lsys.AT_FDCWD
O_RDONLY   = lsys.O_RDONLY
O_WRCREAT  = lsys.O_WRCREAT

ARCH_AARCH64    = 1
FMT_ELF64_OBJ   = 1
REG_ATTR_NOBITS = 8

// Compact State layout (256 bytes; offsets 0..80 match sys_env.asm)
ST_ARENA_CUR    = 0
ST_ARENA_END    = 8
ST_ERR_COUNT    = 16
ST_OUT_BUF      = 24
ST_OUT_LEN      = 32
ST_OUT_CAP      = 40
ST_DEP_PATH     = 48
ST_DEP_LIST     = 56
ST_DEP_LEN      = 64
ST_DEP_CAP      = 72
ST_DIAG_QUIET   = 80
ST_ARCH         = 88
ST_OUT_FMT      = 96
ST_REGS         = 104
ST_REG_LEN      = 112
ST_SYMS         = 120
ST_SYM_LEN      = 128
ST_STMTS        = 136
ST_STMT_LEN     = 144
ST_MCASES       = 152
ST_MCASE_LEN    = 160
ST_ASSERTS      = 168
ST_ASSERT_LEN   = 176
ST_EXPORTS      = 184
ST_EXPORT_LEN   = 192
ST_MARMS        = 200
ST_MARM_LEN     = 208
ST_GC_KEPT      = 216
ST_GC_PRUNED    = 224
ST_GC_STMTS_RM  = 232
ST_KDBG_PATH    = 240
ST_SIZE         = 248

// RegRec (176 bytes)
RG_MOD        = 0
RG_NAME       = 8
RG_EMITTED    = 16
RG_STMTS      = 24
RG_STMT_LEN   = 32
RG_ASSERTS    = 40
RG_ASRT_LEN   = 48
RG_MCASES     = 56
RG_MCASE_LEN  = 64
RG_ALIGN      = 72
RG_ATTRS      = 80
RG_DATA_BUF   = 88
RG_DATA_LEN   = 96
RG_RELOCS     = 104
RG_RELOC_LEN  = 112
RG_ADDR_EXPR  = 120
RG_ADDR_MOD   = 128
RG_ADDR_SCOPE = 136
RG_PARAMS     = 144
RG_PARAM_LEN  = 152
RG_MARMS      = 160
RG_MARM_LEN   = 168
RG_SIZE       = 176

// RegionParam (48 bytes)
RP_NAME       = 0
RP_DEFAULT    = 8
RP_ARG        = 16
RP_ARG_MOD    = 24
RP_ARG_SCOPE  = 32
RP_ARG_REGION = 40
RP_SIZE       = 48

// ExportDecl (16 bytes)
ED_MOD  = 0
ED_NAME = 8
ED_SIZE = 16

// ObjReloc (32 bytes)
OR_OFFSET = 0
OR_TYPE   = 8
OR_SYM    = 16
OR_ADDEND = 24
OR_SIZE   = 32

// MatchCase (64 bytes)
MC_STMT_IDX = 0
MC_SIZE     = 64

// AssertCheck (64 bytes)
AS_MOD   = 0
AS_SCOPE = 8
AS_STMT  = 16
AS_LHS   = 24
AS_RHS   = 32
AS_SIZE  = 64

// MatchArm (64 bytes)
MAM_CMP_START  = 16
MAM_BODY_START = 24
MAM_BODY_END   = 32
MAM_HAS_EXIT   = 40
MAM_EXIT_IDX   = 48
MAM_SIZE       = 64

// ExprKind & Expr (32 bytes)
EXPR_INT      = 0
EXPR_DOLLAR   = 1
EXPR_SYM      = 2
EXPR_LOCAL    = 3
EXPR_QUAL     = 4
EXPR_UNARY    = 5
EXPR_BINARY   = 6
EXPR_PRIV_SYM = 7
EXPR_RELOC    = 8
EX_KIND = 0
EX_LO   = 8
EX_A    = 16
EX_B    = 24
EX_SIZE = 32

// SymKind & Symbol (96 bytes)
SYM_LABEL  = 0
SYM_CONST  = 1
SYM_EXTERN = 2
SYM_ALIAS  = 3
SM_KIND     = 0
SM_NAME     = 8
SM_MOD      = 16
SM_PARENT   = 24
SM_FILE     = 32
SM_LINE     = 40
SM_ADDR     = 48
SM_ADDR_DEF = 56
SM_CACHE_LO = 64
SM_REG_IDX  = 72
SM_OBJ_META = 80
SM_SYM_SIZE = 88
SM_SIZE     = 96

// StmtKind & Stmt (120 bytes)
STMT_LABEL  = 0
STMT_ANCHOR = 1
STMT_DATA   = 2
STMT_ALIGN  = 3
STMT_INSN   = 4
SN_KIND    = 0
SN_MOD     = 8
SN_SCOPE   = 16
SN_ARG1    = 24
SN_ARG2    = 32
SN_ARG3    = 40
SN_SRC_REG = 48
SN_SIZE    = 120

// DataItem (16 bytes)
DI_KIND = 0
DI_PTR  = 8
DI_SIZE = 16
