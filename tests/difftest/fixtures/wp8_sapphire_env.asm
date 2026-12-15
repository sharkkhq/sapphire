// Difftest sapphire overlay for WP8 (src/debug_info.asm; canonical constants derived from src/sapphire.asm)
// @extends sys_env.asm

// Compact State layout (352 bytes; extends sys_env.asm)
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
ST_DEFOGGER_PATH = 192
ST_EXP_BUF       = 200
ST_EXP_LEN       = 208
ST_EXP_CAP       = 216
ST_CUR_EXP       = 224
ST_FRAMES_BUF    = 232
ST_FRAMES_LEN    = 240
ST_DFG_RANGES   = 248
ST_DFG_RLEN     = 256
ST_DFG_RCAP     = 264
ST_DFG_RESV     = 272
ST_DFG_RESV_LEN = 280
ST_DFG_ELF      = 288
ST_DFG_FLC      = 296
ST_DFG_SHADERS  = 304
ST_DFG_SHLEN    = 312
ST_DFG_SHCAP    = 320
ST_PMAP_OLD      = 328
ST_PMAP_NEW      = 336
ST_PMAP_LEN      = 344
ST_DFG_HLOCS     = 352
ST_DFG_HLOC_LEN  = 360
ST_DFG_HLOC_CAP  = 368
ST_DFG_HLOCALS   = 376
ST_DFG_HLOCAL_LEN = 384
ST_DFG_HLOCAL_CAP = 392
ST_SIZE          = 400

// Compact Module (32 bytes)
MOD_SIZE = 32

// Compact RegRec (80 bytes)
RG_ALIGN    = 40
RG_ATTRS    = 48
RG_DATA_LEN = 56
RG_REQS     = 64
RG_FROM_IMP = 72
RG_SIZE     = 80

// Compact SymKind & Symbol (88 bytes)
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

// Compact StmtKind & Stmt (112 bytes)
STMT_INSN    = 0
STMT_DATA    = 1
STMT_FILL    = 2
STMT_ALIGN   = 3
STMT_PADTO   = 4
STMT_RESERVE = 5

SN_SRC_REG   = 80
SN_EXP_ID    = 88
SN_SUGAR     = 96
SN_MECH_CALL = 104
SN_SIZE      = 112

// Compact ContractDecl (104 bytes)
CT_FLAGS     = 32
CT_IN_MASK   = 40
CT_IN_VEC    = 48
CT_OUT_MASK  = 56
CT_OUT_VEC   = 64
CT_CLOB_MASK = 72
CT_CLOB_VEC  = 80
