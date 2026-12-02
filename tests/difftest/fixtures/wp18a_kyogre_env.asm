// Minimal kyogre constants environment for WP18a differential testing (src/a64_dis.asm)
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

// Compact State layout (104 bytes; offsets 0..80 match src/sys.asm)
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
ST_DIAG_QUIET = 80
ST_ORG        = 88
ST_DIS_SRC    = 96
ST_SIZE       = 104
