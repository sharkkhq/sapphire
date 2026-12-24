// Difftest sapphire overlay for WP10 (src/core_emit.asm; canonical constants derived from src/sapphire.asm)
// @extends wp3_env.asm

// Compact State layout (512 bytes; extends wp3_env.asm)
ST_ARCH         = 184
ST_ABI          = 192
ST_ABI_NAME     = 200
ST_GPU          = 208
ST_GPU_NAME     = 216
ST_OUT_FMT      = 224
ST_ORG          = 232
ST_ACT_REG      = 240
ST_EMIT_REG     = 248
ST_PINS         = 256
ST_PIN_LEN      = 264
ST_MODS         = 272
ST_MOD_LEN      = 280
ST_SYMS         = 288
ST_SYM_LEN      = 296
ST_STMTS        = 304
ST_STMT_LEN     = 312
ST_REGIONS      = 320
ST_REG_LEN      = 328
ST_SHADERS      = 336
ST_SHADER_LEN   = 344
ST_SHADER_CAP   = 352
ST_EXPORTS      = 360
ST_EXPORT_LEN   = 368
ST_SYM_HT       = 376
ST_LOC_HT       = 384
ST_CUR_MOD      = 392
ST_CUR_SCOPE    = 400
ST_CUR_FILE     = 408
ST_EVAL_REGION  = 416
ST_EVAL_FRAME   = 424
ST_CUR_STMT_OFF = 432
ST_GC_ENABLED   = 440
ST_GC_KEPT      = 448
ST_GC_PRUNED    = 456
ST_GC_STMTS_RM  = 464
ST_NEXT_MID     = 472
ST_MCASES       = 480
ST_MCASE_LEN    = 488
ST_MCASE_CAP    = 496
// Test-only telemetry slots
ST_TST_CALLS    = 504
ST_EXPORT_CAP   = 216
ST_REG_CAP      = 200
ST_SYM_CAP      = 200
ST_MOD_CAP      = 200
ST_SYM_HT_MASK  = 496
ST_LOC_HT_MASK  = 496
ST_SYM_HT_CNT   = 496
ST_LOC_HT_CNT   = 496
ST_ADV_FLAGS       = 496
ST_STMT_CAP        = 208
ST_LEX_SCRATCH     = 456
ST_DO_SCRATCH      = 488
ST_DO_SCRATCH_CAP  = 496
ST_FUZZ_COV        = 504
ST_WP10_SIZE       = 512

// Compact Stmt (128 bytes for wp10_write_list_file.spec vectors)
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

// Compact RegRec (128 bytes)
RG_MCASES    = 48
RG_MCASE_LEN = 56
RG_MCASE_CAP = 64
RG_REQS      = 72
RG_ALIGN     = 80
RG_ATTRS     = 88
RG_FROM_IMP  = 96
RG_DATA_BUF  = 104
RG_DATA_LEN  = 112
RG_RELOC_LEN = 120
RG_SIZE      = 128
