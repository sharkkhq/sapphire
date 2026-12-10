// Difftest sapphire overlay for WP14 (src/shader.asm; canonical constants derived from src/sapphire.asm)
// @extends wp3_env.asm

// Compact State layout (640 bytes; extends wp3_env.asm)
ST_ARCH          = 184
ST_ABI           = 192
ST_ABI_NAME      = 200
ST_GPU           = 208
ST_GPU_NAME      = 216
ST_CUR_EXP       = 384
ST_REG_ARR       = 424
ST_SYM_ARR       = 432
ST_SYM_LEN       = 440
ST_STMT_ARR      = 448
ST_STMT_LEN      = 336
ST_ORG_BLOCKED   = 488

// Shader-specific State fields (offset >= 512)
ST_SHADERS       = 512
ST_SHADER_LEN    = 520
ST_SHADER_CAP    = 528
ST_DEFOGGER_PATH = 536
// Test-only tracking fields
ST_PROV_CALLS    = 544
ST_PROV_LAST_TGT = 552
ST_CONST_CALLS   = 560
ST_CONST_OUT     = 568     // pointer to array of lo values
ST_WP14_SIZE     = 640

// Compact RegRec / Symbol / Stmt / DataItem overrides
RG_ATTRS = 24
RG_SIZE  = 128
SM_SIZE  = 112
SN_ARG1  = 48
SN_ARG2  = 56
SN_ARG3  = 64
DI_SIZE  = 40
