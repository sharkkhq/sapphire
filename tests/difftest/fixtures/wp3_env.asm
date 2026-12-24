// Difftest sapphire overlay for src/expr.asm (canonical constants derived from src/sapphire.asm)
// @extends wp2_env.asm
// Frozen expression oracles access the operator as a separate word.
EX_OP = 32
EX_FILE = 40
EX_SIZE = 48

// Compact State layout (184 bytes; extends wp2_env.asm)
ST_CUR_DOLLAR  = 120
ST_ALLOW_UNRES = 128
ST_LAYOUT_ONLY = 136
ST_DOLLAR_INV  = 144
ST_EV_RSYM     = 152
ST_EV_RREG     = 160
ST_EV_RADD     = 168
ST_EV_ROP      = 176
ST_OUT_FMT     = 184
