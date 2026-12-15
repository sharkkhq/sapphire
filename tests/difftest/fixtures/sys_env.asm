// Difftest sapphire overlay for src/sys.asm (canonical constants derived from src/sapphire.asm)
// Compact State layout (120 bytes; matches field offsets in difftest specs)
ST_ARENA_CUR  = 0
ST_ARENA_END  = 8
ST_ERR_COUNT  = 16
ST_OUT_BUF    = 24
ST_OUT_LEN    = 32
ST_OUT_CAP    = 40
ST_DEP_PATH   = 48
ST_DEP_LIST   = 56
ST_DEP_LEN    = 64
ST_DEP_CAP    = 72
ST_DIAG_QUIET    = 80
ST_STDIN_BUF     = 88
ST_STDIN_LEN     = 96
ST_LAST_ERR_FILE = 104
ST_LAST_ERR_LINE = 112
ST_LAST_ERR_MSG  = 120
