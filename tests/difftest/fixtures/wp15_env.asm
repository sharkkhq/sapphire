// Minimal kyogre constants environment for WP15 differential testing (x86_x87 + x86_dis)
import "tests/difftest/fixtures/wp2_env.asm" as wp2

SYS_OPENAT = wp2.SYS_OPENAT
SYS_CLOSE  = wp2.SYS_CLOSE
SYS_READ   = wp2.SYS_READ
SYS_WRITE  = wp2.SYS_WRITE
SYS_EXIT   = wp2.SYS_EXIT
SYS_MMAP   = wp2.SYS_MMAP

AT_FDCWD   = wp2.AT_FDCWD
O_RDONLY   = wp2.O_RDONLY
O_WRCREAT  = wp2.O_WRCREAT

ST_ARENA_CUR      = wp2.ST_ARENA_CUR
ST_ARENA_END      = wp2.ST_ARENA_END
ST_ERR_COUNT      = wp2.ST_ERR_COUNT
ST_OUT_BUF        = wp2.ST_OUT_BUF
ST_OUT_LEN        = wp2.ST_OUT_LEN
ST_OUT_CAP        = wp2.ST_OUT_CAP
ST_DEP_PATH       = wp2.ST_DEP_PATH
ST_DEP_LIST       = wp2.ST_DEP_LIST
ST_DEP_LEN        = wp2.ST_DEP_LEN
ST_DEP_CAP        = wp2.ST_DEP_CAP
ST_DIAG_QUIET     = wp2.ST_DIAG_QUIET
ST_TMP_BUF        = wp2.ST_TMP_BUF
ST_COLLECT_ADV    = wp2.ST_COLLECT_ADV
ST_ADV_IGNORES    = wp2.ST_ADV_IGNORES
ST_ADV_IGNORE_LEN = wp2.ST_ADV_IGNORE_LEN

ST_ORG            = 120
ST_DIS_BITS       = 128
ST_DIS_SRC        = 136
ST_WP15_SIZE      = 144
