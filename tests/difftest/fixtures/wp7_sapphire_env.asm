// Difftest sapphire overlay for WP7 (elf64_obj + core_gc; canonical constants derived from src/sapphire.asm)
// @extends sys_env.asm

// Compact State layout (248 bytes; extends sys_env.asm)
ST_ARCH        = 88
ST_OUT_FMT     = 96
ST_REGS        = 104
ST_REG_LEN     = 112
ST_SYMS        = 120
ST_SYM_LEN     = 128
ST_STMTS       = 136
ST_STMT_LEN    = 144
ST_MCASES      = 152
ST_MCASE_LEN   = 160
ST_ASSERTS     = 168
ST_ASSERT_LEN  = 176
ST_EXPORTS     = 184
ST_EXPORT_LEN  = 192
ST_MARMS       = 200
ST_MARM_LEN    = 208
ST_GC_KEPT     = 216
ST_GC_PRUNED   = 224
ST_GC_STMTS_RM = 232
ST_DEFOGGER_PATH = 240
ST_ABI         = 136
// Note: guarded behind ST_OUT_BUF != 0; never read on compact 248B wp7 stubs.
ST_MODS        = 192
ST_MOD_LEN     = 200
ST_SIZE        = 248

MOD_FLAGS      = 48
MOD_SIZE       = 56
MODF_UNIT      = 1

// Compact RegRec (176 bytes)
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
RG_GC_OWNER   = 176
RG_SIZE       = 184

// Compact RegionParam / ExportDecl / MatchCase / AssertCheck / Expr
RP_SIZE     = 48
ED_SIZE     = 16
MC_STMT_IDX = 0
AS_RHS      = 32

EX_LO   = 8
EX_A    = 16
EX_B    = 24
EX_SIZE = 32

// Compact SymKind & Symbol (96 bytes)
SYM_CONST   = 1
SYM_EXTERN  = 2
SYM_ALIAS   = 3
SM_ADDR     = 48
SM_ADDR_DEF = 56
SM_CACHE_LO = 64
SM_REG_IDX  = 72
SM_OBJ_META = 80
SM_SYM_SIZE = 88
SM_SIZE     = 96

// Compact StmtKind & Stmt (120 bytes)
STMT_ALIGN = 3
STMT_INSN  = 4
SN_MOD     = 8
SN_SCOPE   = 16
SN_ARG1    = 24
SN_ARG2    = 32
SN_ARG3    = 40
SN_SRC_REG = 48
SN_FLAGS   = 112
SN_SIZE    = 120

// Compact DataItem (16 bytes)
DI_PTR  = 8
DI_SIZE = 16
