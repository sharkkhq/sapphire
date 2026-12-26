// Minimal host spine test image exercising src/spine.asm + src/sys.asm
// on both x86-64 (--target sysv_x64, native) and AArch64 (--target aapcs64, qemu).

org 0x400000
include once "../../src/spine.asm"

import "std/abi/linux.asm" as lsys

SYS_OPENAT     = lsys.SYS_OPENAT
SYS_CLOSE      = lsys.SYS_CLOSE
SYS_READ       = lsys.SYS_READ
SYS_WRITE      = lsys.SYS_WRITE
SYS_EXIT       = lsys.SYS_EXIT
SYS_MMAP       = lsys.SYS_MMAP
SYS_MUNMAP     = lsys.SYS_MUNMAP
SYS_GETCWD     = lsys.SYS_GETCWD
SYS_READLINKAT = lsys.SYS_READLINKAT
SYS_FACCESSAT  = lsys.SYS_FACCESSAT
SYS_GETDENTS64 = lsys.SYS_GETDENTS64

AT_FDCWD         = lsys.AT_FDCWD
O_RDONLY         = lsys.O_RDONLY
O_DIRECTORY      = lsys.O_DIRECTORY
DIRENT_DTYPE_OFF = 18
DIRENT_NAME_OFF  = 19
O_WRCREAT        = lsys.O_WRCREAT
PROT_RW         = 3
MAP_PRIV_ANON   = 0x22
ARENA_SLAB_INIT = 4 * 1024 * 1024
ARENA_SLAB_MIN  = 8 * 1024 * 1024
SLAB_HDR_SIZE   = 24
OUT_INIT_CAP    = 64 * 1024

struct State
	arena_cur:       u64
	arena_end:       u64
	err_count:       u64
	out_buf:         u64
	out_len:         u64
	out_cap:         u64
	tmp_buf:         u64
	eval_region:     u64
	dep_path:        u64
	dep_list:        u64
	dep_len:         u64
	dep_cap:         u64
	diag_quiet:      u64
	slab_head:       u64
	out_mmap:        u64
	cwd_cache:       u64
	intern_tbl:      u64
	lex_scratch:     u64
	lex_scratch_cap: u64
	stdin_buf:       u64
	stdin_len:       u64
	last_err_file:   u64
	last_err_line:   u64
	last_err_msg:    u64
	tools_unown:     u64
end

ST_ARENA_CUR       = State.arena_cur
ST_ARENA_END       = State.arena_end
ST_ERR_COUNT       = State.err_count
ST_OUT_BUF         = State.out_buf
ST_OUT_LEN         = State.out_len
ST_OUT_CAP         = State.out_cap
ST_TMP_BUF         = State.tmp_buf
ST_EVAL_REGION     = State.eval_region
ST_DEP_PATH        = State.dep_path
ST_DEP_LIST        = State.dep_list
ST_DEP_LEN         = State.dep_len
ST_DEP_CAP         = State.dep_cap
ST_DIAG_QUIET      = State.diag_quiet
ST_SLAB_HEAD       = State.slab_head
ST_OUT_MMAP        = State.out_mmap
ST_CWD_CACHE       = State.cwd_cache
ST_INTERN_TBL      = State.intern_tbl
ST_LEX_SCRATCH     = State.lex_scratch
ST_LEX_SCRATCH_CAP = State.lex_scratch_cap
ST_TOOLS_UNOWN     = State.tools_unown
ST_STDIN_BUF       = State.stdin_buf
ST_STDIN_LEN       = State.stdin_len
ST_LAST_ERR_FILE   = State.last_err_file
ST_LAST_ERR_LINE   = State.last_err_line
ST_LAST_ERR_MSG    = State.last_err_msg
ST_SIZE            = State.SIZE
MOD_FLAGS          = 48
MODF_HAS_VER       = 2

align 4
host_main:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let res0 @ abi.ret0, res1 @ abi.ret1
        let argc @ abi.s0, argv @ abi.s1, path @ abi.s2, rbuf @ abi.s3, rlen @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            argc = a0
            argv = a1

            // Require at least 2 args: prog + path (or --exit-code)
            if argc <s 2 then
                a0 = 10
                invoke sys.exit
            end
            path = mem64[argv + 8]

            // Check --exit-code flag to verify non-zero exit propagation
            a0 = path
            addr.near @a1, .s_exit_opt
            invoke sys.streq
            if res0 ~= 0 then
                a0 = 42
                invoke sys.exit
            end

            // Check --out-overflow flag to verify out_overflow_fatal (exit 2 + stderr)
            a0 = path
            addr.near @a1, .s_ovf_opt
            invoke sys.streq
            if res0 ~= 0 then
                invoke sys.out_overflow_fatal
            end

            // 1. Exercise arena allocation (8-byte alignment, zeroed, monotonic)
            a0 = 13
            invoke sys.alloc
            rbuf = res0
            a0 = rbuf
            a0 &= 7
            if a0 ~= 0 then
                a0 = 11
                invoke sys.exit
            end
            a0 = mem64[rbuf]
            if a0 ~= 0 then
                a0 = 12
                invoke sys.exit
            end
            a0 = 24
            invoke sys.alloc
            if res0 <=u rbuf then
                a0 = 13
                invoke sys.exit
            end

            // 2. Format deterministic message into ST_OUT_BUF
            addr.near @a0, .s_prefix
            invoke sys.out_cstr
            a0 = argc
            invoke sys.out_dec
            addr.near @a0, .s_mid
            invoke sys.out_cstr
            a0 = 0x1a2b
            invoke sys.out_hex
            a0:32 = 10
            invoke sys.out_push_byte

            // 3. Write output buffer to file (openat + write_fd + close)
            a0 = path
            a1 = mem64[state + ST_OUT_BUF]
            a2 = mem64[state + ST_OUT_LEN]
            invoke sys.write_file
            if res0 ~= 0 then
                a0 = 14
                invoke sys.exit
            end

            // 4. Read file back into arena (openat + read + close)
            a0 = path
            invoke sys.read_file
            rbuf = res0
            rlen = res1
            if rbuf == 0 then
                a0 = 15
                invoke sys.exit
            end
            a0 = mem64[state + ST_OUT_LEN]
            if rlen ~= a0 then
                a0 = 16
                invoke sys.exit
            end

            // 5. NUL-terminate ST_OUT_BUF and compare with read-back buffer
            a0 = 0
            invoke sys.out_push_byte
            a0 = rbuf
            a1 = mem64[state + ST_OUT_BUF]
            invoke sys.streq
            if res0 == 0 then
                a0 = 17
                invoke sys.exit
            end

            // 6. Write read-back contents to stdout
            a0 = 1
            a1 = rbuf
            a2 = rlen
            invoke sys.write_fd
        end
        ret
    end
.s_exit_opt: byte "--exit-code", 0
.s_ovf_opt:  byte "--out-overflow", 0
.s_prefix:   byte "spine-ok argc=", 0
.s_mid:      byte " hex=", 0

align 4
include once "../../src/sys.asm"

align 8
file_end:
