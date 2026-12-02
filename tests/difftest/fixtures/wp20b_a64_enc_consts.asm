// Constants-only subset of src/a64_enc.asm for WP20b difftest / standalone contracts
RCLS_NONE = 0
RCLS_X    = 1
RCLS_W    = 2
RCLS_SP   = 3
RCLS_WSP  = 4
RCLS_SYS  = 5
RCLS_B    = 6
RCLS_H    = 7
RCLS_S    = 8
RCLS_D    = 9
RCLS_Q    = 10
RCLS_V    = 11

AOP_NONE    = 0
AOP_REG     = 1
AOP_IMM     = 2
AOP_MEM     = 3
AOP_MOD     = 4
AOP_COND    = 5
AOP_BARRIER = 6
AOP_FIMM    = 7
AOP_VLIST   = 8

AMEM_OFF      = 0
AMEM_PRE      = 1
AMEM_POST     = 2
AMEM_REG      = 3
AMEM_POST_REG = 4

AO_KIND = 0
AO_LINE = 8
AO_A    = 16
AO_B    = 24
AO_C    = 32
AO_D    = 40
AO_E    = 48
AO_F    = 56
AO_G    = 64
AO_SIZE = 72

AI_MNEM = 0
AI_FILE = 8
AI_LINE = 16
AI_NOPS = 24
AI_OPS  = 32
AI_SIZE = 392
