// Minimal kyogre constants environment for WP19 differential testing (src/a64_simd.asm)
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

FMT_ELF64_OBJ = 1
RELOC_OP_LO12 = 1

// Compact State layout (offsets 0..80 match src/sys.asm)
ST_ARENA_CUR      = 0
ST_ARENA_END      = 8
ST_ERR_COUNT      = 16
ST_OUT_BUF        = 24
ST_OUT_LEN        = 32
ST_OUT_CAP        = 40
ST_DEP_PATH       = 48
ST_DEP_LIST       = 56
ST_DEP_LEN        = 64
ST_DEP_CAP        = 72
ST_DIAG_QUIET     = 80
ST_TMP_BUF        = 88
ST_COLLECT_ADV    = 96
ST_ADV_IGNORES    = 104
ST_ADV_IGNORE_LEN = 112
ST_CUR_DOLLAR     = 120
ST_ALLOW_UNRES    = 128
ST_LAYOUT_ONLY    = 136
ST_DOLLAR_INV     = 144
ST_EV_RSYM        = 152
ST_EV_RREG        = 160
ST_EV_RADD        = 168
ST_EV_ROP         = 176
ST_OUT_FMT        = 184
ST_CUR_STMT_OFF   = 192
ST_ORG            = 200
ST_DIS_SRC        = 208
ST_SIZE           = 216

// Token layout (48 bytes)
TK_KIND = 0
TK_LINE = 8
TK_TEXT = 16
TK_LO   = 24
TK_HI   = 32
TK_SIZE = 48

TOK_EOF      = 0
TOK_NEWLINE  = 1
TOK_IDENT    = 2
TOK_INT      = 3
TOK_STRING   = 4
TOK_COMMA    = 5
TOK_LBRACKET = 6
TOK_RBRACKET = 7
TOK_COLON    = 8
TOK_PLUS     = 9
TOK_MINUS    = 10
TOK_STAR     = 11
TOK_SLASH    = 12
TOK_PERCENT  = 13
TOK_AMP      = 14
TOK_PIPE     = 15
TOK_CARET    = 16
TOK_TILDE    = 17
TOK_LSHIFT   = 18
TOK_RSHIFT   = 19
TOK_LPAREN   = 20
TOK_RPAREN   = 21
TOK_DOT      = 22
TOK_DOLLAR   = 23
TOK_EQ       = 24
TOK_BANG     = 25
TOK_HASH     = 26
TOK_FLOAT    = 27
TOK_LBRACE   = 28
TOK_RBRACE   = 29
