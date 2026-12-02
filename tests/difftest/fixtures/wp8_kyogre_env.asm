// Minimal kyogre constants environment for WP8 differential testing (src/debug_info.asm)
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

FMT_ELF64_OBJ    = 1
REG_ATTR_NOBITS  = 8
REG_ATTR_ADDRESS = 64

// Compact State layout (320 bytes; offsets 0..80 match src/sys.asm)
ST_ARENA_CUR     = 0
ST_ARENA_END     = 8
ST_ERR_COUNT     = 16
ST_OUT_BUF       = 24
ST_OUT_LEN       = 32
ST_OUT_CAP       = 40
ST_DEP_PATH      = 48
ST_DEP_LIST      = 56
ST_DEP_LEN       = 64
ST_DEP_CAP       = 72
ST_DIAG_QUIET    = 80
ST_ARCH          = 88
ST_ABI           = 96
ST_OUT_FMT       = 104
ST_ORG           = 112
ST_GC_ENABLED    = 120
ST_MODS          = 128
ST_MOD_LEN       = 136
ST_REGS          = 144
ST_REG_LEN       = 152
ST_SYMS          = 160
ST_SYM_LEN       = 168
ST_CONTRACTS     = 176
ST_CONTRACT_LEN  = 184
ST_KDBG_PATH     = 192
ST_EXP_BUF       = 200
ST_EXP_LEN       = 208
ST_EXP_CAP       = 216
ST_CUR_EXP       = 224
ST_FRAMES_BUF    = 232
ST_FRAMES_LEN    = 240
ST_KDBG_RANGES   = 248
ST_KDBG_RLEN     = 256
ST_KDBG_RCAP     = 264
ST_KDBG_RESV     = 272
ST_KDBG_RESV_LEN = 280
ST_KDBG_ELF      = 288
ST_KDBG_FLC      = 296
ST_KDBG_SHADERS  = 304
ST_KDBG_SHLEN    = 312
ST_KDBG_SHCAP    = 320
ST_PMAP_OLD      = 328
ST_PMAP_NEW      = 336
ST_PMAP_LEN      = 344
ST_SIZE          = 352

// Module (32 bytes)
MOD_PATH = 0
MOD_NORM = 8
MOD_NAME = 16
MOD_SRC  = 24
MOD_SIZE = 32

// RegRec (88 bytes)
RG_MOD      = 0
RG_NAME     = 8
RG_EMITTED  = 16
RG_STMTS    = 24
RG_STMT_LEN = 32
RG_ALIGN    = 40
RG_ATTRS    = 48
RG_DATA_LEN = 56
RG_REQS     = 64
RG_FROM_IMP = 72
RG_SIZE     = 80

// Symbol (88 bytes)
SYM_LABEL         = 0
SYM_CONST         = 1
SYM_ALIAS         = 2
SYM_EXTERN        = 3
SYM_PRIVATE_LABEL = 4

SM_ADDR     = 0
SM_ADDR_DEF = 8
SM_FILE     = 16
SM_KIND     = 24
SM_LINE     = 32
SM_MOD      = 40
SM_NAME     = 48
SM_OBJ_META = 56
SM_PARENT   = 64
SM_REG_IDX  = 72
SM_SYM_SIZE = 80
SM_SIZE     = 88

// Stmt (120 bytes)
STMT_INSN    = 0
STMT_DATA    = 1
STMT_FILL    = 2
STMT_ALIGN   = 3
STMT_PADTO   = 4
STMT_RESERVE = 5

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
SN_SRC_REG   = 80
SN_EXP_ID    = 88
SN_SUGAR     = 96
SN_MECH_CALL = 104
SN_SIZE      = 112

// ContractDecl (112 bytes)
CT_MOD       = 0
CT_NAME      = 8
CT_FILE      = 16
CT_LINE      = 24
CT_FLAGS     = 32
CT_IN_MASK   = 40
CT_IN_VEC    = 48
CT_OUT_MASK  = 56
CT_OUT_VEC   = 64
CT_CLOB_MASK = 72
CT_CLOB_VEC  = 80
CT_STACK_MAX = 88
CT_STACK_NET = 96
CT_SIZE      = 104
