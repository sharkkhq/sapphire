// Minimal kyogre constants environment for differential testing of src/ieee.asm & src/lexer.asm
import "tests/difftest/fixtures/sys_env.asm" as senv

SYS_OPENAT = senv.SYS_OPENAT
SYS_CLOSE  = senv.SYS_CLOSE
SYS_READ   = senv.SYS_READ
SYS_WRITE  = senv.SYS_WRITE
SYS_EXIT   = senv.SYS_EXIT
SYS_MMAP   = senv.SYS_MMAP

AT_FDCWD   = senv.AT_FDCWD
O_RDONLY   = senv.O_RDONLY
O_WRCREAT  = senv.O_WRCREAT

// Compact State layout for difftest (120 bytes; extends sys_env.asm)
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

AI_IGN_FILE = 0
AI_IGN_LINE = 8
AI_IGN_TEXT = 16
AI_IGN_SIZE = 24

TOK_EOF       = 0
TOK_NEWLINE   = 1
TOK_IDENT     = 2
TOK_DOT_IDENT = 3
TOK_INT       = 4
TOK_STRING    = 5
TOK_DOLLAR    = 6
TOK_COLON     = 7
TOK_COMMA     = 8
TOK_LBRACKET  = 9
TOK_RBRACKET  = 10
TOK_LPAREN    = 11
TOK_RPAREN    = 12
TOK_PLUS      = 13
TOK_MINUS     = 14
TOK_STAR      = 15
TOK_TILDE     = 16
TOK_AMP       = 17
TOK_CARET     = 18
TOK_PIPE      = 19
TOK_SHL       = 20
TOK_SHR       = 21
TOK_EQ        = 22
TOK_DOT       = 23
TOK_HASH      = 24
TOK_BANG      = 25
TOK_EQEQ      = 26
TOK_NEQ       = 27
TOK_AT        = 28
TOK_LT        = 29
TOK_LE        = 30
TOK_GT        = 31
TOK_GE        = 32
TOK_PLUSEQ    = 33
TOK_MINUSEQ   = 34
TOK_AMPEQ     = 35
TOK_PIPEEQ    = 36
TOK_SHLEQ     = 37
TOK_SHREQ     = 38
TOK_FLOAT     = 39
TOK_LBRACE    = 40
TOK_RBRACE    = 41
TOK_STAREQ    = 42
TOK_ASHREQ    = 43
TOK_COLONEQ   = 44

TK_KIND = 0
TK_LINE = 8
TK_TEXT = 16
TK_LO   = 24
TK_HI   = 32
TK_SIZE = 40
