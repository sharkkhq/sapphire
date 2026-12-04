// std/os/pty_linux.asm — Layer 2: Freestanding Dual-Arch Linux PTY Manager
// Dependencies: Layer 0 (std/abi/linux.asm) only (0 bytes emitted on import)
// Portable dual-arch (`aapcs64`, `sysv_x64`), zero heap allocation, caller-owned buffers.
// Regions: text (0 bytes emitted on import)
//
// Features:
//   - pty_spawn: /dev/ptmx (O_RDWR|O_NOCTTY|O_NONBLOCK|O_CLOEXEC) -> TIOCSPTLCK ->
//     TIOCGPTPEER (with TIOCGPTN + /dev/pts/<N> fallback on -ENOTTY) -> initial TIOCSWINSZ ->
//     O_CLOEXEC exec-error pipe -> fork -> child closes master, resets signals 1..31 to SIG_DFL
//     before unblocking signal mask, setsid + TIOCSCTTY, wires stdio 0/1/2 (clearing FD_CLOEXEC
//     when slave_fd == 0/1/2), optional chdir, filtered TERM/COLORTERM envp injection, execve.
//   - Non-blocking circular TX ring buffer (pty_queue_write / pty_flush_tx) preventing
//     two-process PTY write deadlocks under bursts.
//   - pty_resize (updates cached dims only on ioctl success), pty_read (translates Linux
//     slave-closed -EIO to 0 EOF), pty_get_cwd (/proc/<pid>/cwd), pty_try_wait, idempotent pty_close.

import "../abi/linux.asm" as sys

if_arch x86
    bits 64
end

// ---- Constants ----

PTY_DEFAULT_COLS  = 80
PTY_DEFAULT_ROWS  = 24
PTY_MAX_TERM_LEN  = 120
PTY_MAX_CTERM_LEN = 50
PTY_MAX_ENV_COUNT = 252

// ---- Caller-Owned Structs ----

// Pty handle (40 bytes, align 8)
struct Pty, layout=c
    master_fd: i32          // +0  non-blocking master fd, or -1 when closed
    child_pid: i32          // +4  spawned child pid, or -1 when none/reaped
    cols:      u16          // +8  cached terminal width in columns
    rows:      u16          // +10 cached terminal height in rows
    flags:     u32          // +12 reserved
    tx_buf:    u64          // +16 caller-owned circular TX ring buffer (or 0)
    tx_cap:    u32          // +24 TX ring buffer capacity in bytes
    tx_head:   u32          // +28 read cursor in tx_buf
    tx_len:    u32          // +32 queued bytes awaiting flush
    _pad:      u32          // +36
end

assert Pty.SIZE      == 40
assert Pty.ALIGN     == 8
assert Pty.master_fd == 0
assert Pty.child_pid == 4
assert Pty.cols      == 8
assert Pty.rows      == 10
assert Pty.flags     == 12
assert Pty.tx_buf    == 16
assert Pty.tx_cap    == 24
assert Pty.tx_head   == 28
assert Pty.tx_len    == 32

// Spawn configuration descriptor (72 bytes, align 8)
struct PtyConfig, layout=c
    exe_path:  u64          // +0  required NUL-terminated path to executable
    argv:      u64          // +8  optional NULL-terminated **const u8 (NULL -> [exe_path, NULL])
    envp:      u64          // +16 optional NULL-terminated **const u8 (NULL -> {NULL})
    cwd:       u64          // +24 optional NUL-terminated working directory for chdir
    term:      u64          // +32 optional NUL-terminated TERM value (e.g. "xterm-256color")
    colorterm: u64          // +40 optional NUL-terminated COLORTERM value (e.g. "truecolor")
    tx_buf:    u64          // +48 optional caller-owned TX ring buffer
    tx_cap:    u32          // +56 TX ring capacity in bytes (must be 0 if tx_buf == 0)
    cols:      u16          // +60 initial width (0 -> 80)
    rows:      u16          // +62 initial height (0 -> 24)
    xpixel:    u16          // +64 initial xpixel
    ypixel:    u16          // +66 initial ypixel
    flags:     u32          // +68 reserved (0)
end

assert PtyConfig.SIZE      == 72
assert PtyConfig.ALIGN     == 8
assert PtyConfig.exe_path  == 0
assert PtyConfig.argv      == 8
assert PtyConfig.envp      == 16
assert PtyConfig.cwd       == 24
assert PtyConfig.term      == 32
assert PtyConfig.colorterm == 40
assert PtyConfig.tx_buf    == 48
assert PtyConfig.tx_cap    == 56
assert PtyConfig.cols      == 60
assert PtyConfig.rows      == 62
assert PtyConfig.xpixel    == 64
assert PtyConfig.ypixel    == 66
assert PtyConfig.flags     == 68

// ---- Internal Helper Contracts ----

contract _pty_exit_group
    inputs    abi.arg0
    outputs   none
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

contract _pty_cstr_len
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _pty_has_prefix
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _pty_fmt_u32_dec
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end

// ---- Public Routine Contracts ----

// hydro: function pty_spawn(pty: *Pty, cfg: *const PtyConfig): i64
contract pty_spawn
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 2560
    stack_net 0
end

// hydro: function pty_resize(pty: *Pty, cols: u32, rows: u32): i64
contract pty_resize
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.syscall_clobbers, flags
    stack_max 48
    stack_net 0
end

// hydro: function pty_queue_write(pty: *Pty, src: *const u8, len: usize): isize
contract pty_queue_write
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function pty_flush_tx(pty: *Pty): isize
contract pty_flush_tx
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 48
    stack_net 0
end

// hydro: function pty_read(pty: *Pty, dst: *u8, cap: usize): isize
contract pty_read
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.syscall_clobbers, flags
    stack_max 48
    stack_net 0
end

// hydro: function pty_get_cwd(pty: *const Pty, dst: *u8, cap: usize): isize
contract pty_get_cwd
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 128
    stack_net 0
end

// hydro: function pty_try_wait(pty: *Pty, wstatus_out: *i32): i64
contract pty_try_wait
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
    stack_max 16
    stack_net 0
end

// hydro: function pty_close(pty: *Pty): i64
contract pty_close
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, abi.syscall_clobbers, flags
    stack_max 16
    stack_net 0
end

// ============================================================================
// Region: text (Layer 2 freestanding Linux PTY manager)
// ============================================================================

region text, align=16

// Internal noreturn exit helper for forked child failure paths
_pty_exit_group:
    do
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

// _pty_cstr_len(arg0=s) -> ret0=len (returns 0 if s == 0)
_pty_cstr_len:
    do
        let s @ abi.arg0
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        if s == 0 then
            res = 0
            ret
        end
        t0 = 0
        while t0 >=u 0 do
            t1 = mem8[s + t0]
            if t1 == 0 then
                break
            end
            t0 += 1
        end
        res = t0
        ret
    end

// _pty_has_prefix(arg0=s, arg1=pfx) -> ret0=1 if s starts with NUL-terminated pfx, else 0
_pty_has_prefix:
    do
        let s @ abi.arg0, pfx @ abi.arg1, idx @ abi.arg2
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        idx = 0
        while idx >=u 0 do
            t0 = mem8[pfx + idx]
            if t0 == 0 then
                res = 1
                ret
            end
            t1 = mem8[s + idx]
            if t1 ~= t0 then
                res = 0
                ret
            end
            idx += 1
        end
        res = 0
        ret
    end

// _pty_fmt_u32_dec(arg0=val:u32, arg1=dst) -> ret0=bytes_written (1..10, no NUL)
_pty_fmt_u32_dec:
    do
        let val @ abi.arg0, dst @ abi.arg1
        let q @ abi.arg2, r @ abi.arg3, n @ abi.arg4
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        frame locals(tmp: u8[16]), align 16
            val:32 := val:32
            n = 0
            if val == 0 then
                t0 = '0'
                mem8[dst] = t0
                res = 1
            else
                while val ~= 0 do
                    // q = val / 10, r = val % 10
                    if_arch x86
                        mov eax, edi
                        xor edx, edx
                        mov r10d, 10
                        div r10d
                        mov @q, rax
                        mov @r, rdx
                    elseif_arch aarch64
                        mov @t0, 10
                        udiv @q, @val, @t0
                        msub @r, @q, @t0, @val
                    end
                    r += '0'
                    addr_stack @t0, frame.tmp
                    mem8[t0 + n] = r
                    n += 1
                    val = q
                end
                // Reverse tmp[0..n) into dst[0..n)
                t0 = 0
                addr_stack @q, frame.tmp
                while t0 <u n do
                    t1 = n
                    t1 -= 1
                    t1 -= t0
                    r = mem8[q + t1]
                    mem8[dst + t0] = r
                    t0 += 1
                end
                res = n
            end
        end
        ret
    end

// pty_spawn(arg0=pty, arg1=cfg) -> ret0=0 on success or -errno
pty_spawn:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let pty_s @ abi.s0, cfg_s @ abi.s1, mfd_s @ abi.s2, sfd_s @ abi.s3, pid_s @ abi.s4, err_s @ abi.s5

        if a0 == 0 then
            movi @res, -sys.EINVAL
            ret
        end
        // Immediately initialize Pty to safe closed state before any validation
        movi @t0, -1
        mem32[a0 + Pty.master_fd] = t0:32
        mem32[a0 + Pty.child_pid] = t0:32
        t0 = 0
        mem64[a0 + 8]  = t0
        mem64[a0 + 16] = t0
        mem64[a0 + 24] = t0
        mem64[a0 + 32] = t0

        if a1 == 0 then
            movi @res, -sys.EINVAL
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(ws: u8[8], sa: u8[32], mask_z: u64, ep: i32[2], ptn: u32, ch_err: i32, pts_path: u8[32], term_str: u8[128], cterm_str: u8[64], def_argv: u64[2], empty_env: u64[1], new_envp: u64[256], envp_use: u64, cols_v: u64, rows_v: u64), align 16
            pty_s = a0
            cfg_s = a1
            movi @mfd_s, -1
            movi @sfd_s, -1
            movi @pid_s, -1
            err_s = 0

            // Validate exe_path and tx_buf/tx_cap
            t0 = mem64[cfg_s + PtyConfig.exe_path]
            if t0 == 0 then
                movi @err_s, -sys.EINVAL
            else
                t0:32 = mem32[cfg_s + PtyConfig.tx_cap]
                t1 = mem64[cfg_s + PtyConfig.tx_buf]
                if t0 ~= 0 then
                    if t1 == 0 then
                        movi @err_s, -sys.EINVAL
                    end
                end
            end

            // Build envp_use (filtering TERM= / COLORTERM= if overrides requested) BEFORE fork
            if err_s == 0 then
                t0 = 0
                mem64[stack + frame.empty_env] = t0
                t0 = mem64[cfg_s + PtyConfig.term]
                t1 = mem64[cfg_s + PtyConfig.colorterm]
                if t0 == 0 then
                    if t1 == 0 then
                        // Fast path: pass cfg.envp directly (or empty_env if NULL)
                        t0 = mem64[cfg_s + PtyConfig.envp]
                        if t0 == 0 then
                            addr_stack @t0, frame.empty_env
                        end
                        mem64[stack + frame.envp_use] = t0
                    end
                end

                t0 = mem64[cfg_s + PtyConfig.term]
                t1 = mem64[cfg_s + PtyConfig.colorterm]
                t0 |= t1
                if t0 ~= 0 then
                    // Validate term / colorterm lengths and format "TERM=<v>\0" / "COLORTERM=<v>\0"
                    t0 = mem64[cfg_s + PtyConfig.term]
                    if t0 ~= 0 then
                        a0 = t0
                        invoke _pty_cstr_len
                        if res >u PTY_MAX_TERM_LEN then
                            movi @err_s, -sys.ENAMETOOLONG
                        else
                            addr_stack @a1, frame.term_str
                            t0 = 'T'
                            mem8[a1 + 0] = t0
                            t0 = 'E'
                            mem8[a1 + 1] = t0
                            t0 = 'R'
                            mem8[a1 + 2] = t0
                            t0 = 'M'
                            mem8[a1 + 3] = t0
                            t0 = '='
                            mem8[a1 + 4] = t0
                            a1 += 5
                            a3 = res
                            a0 = mem64[cfg_s + PtyConfig.term]
                            a2 = 0
                            while a2 <=u a3 do
                                t0 = mem8[a0 + a2]
                                mem8[a1 + a2] = t0
                                a2 += 1
                            end
                        end
                    end

                    if err_s == 0 then
                        t0 = mem64[cfg_s + PtyConfig.colorterm]
                        if t0 ~= 0 then
                            a0 = t0
                            invoke _pty_cstr_len
                            if res >u PTY_MAX_CTERM_LEN then
                                movi @err_s, -sys.ENAMETOOLONG
                            else
                                addr_stack @a1, frame.cterm_str
                                t0 = 'C'
                                mem8[a1 + 0] = t0
                                t0 = 'O'
                                mem8[a1 + 1] = t0
                                t0 = 'L'
                                mem8[a1 + 2] = t0
                                t0 = 'O'
                                mem8[a1 + 3] = t0
                                t0 = 'R'
                                mem8[a1 + 4] = t0
                                t0 = 'T'
                                mem8[a1 + 5] = t0
                                t0 = 'E'
                                mem8[a1 + 6] = t0
                                t0 = 'R'
                                mem8[a1 + 7] = t0
                                t0 = 'M'
                                mem8[a1 + 8] = t0
                                t0 = '='
                                mem8[a1 + 9] = t0
                                a1 += 10
                                a3 = res
                                a0 = mem64[cfg_s + PtyConfig.colorterm]
                                a2 = 0
                                while a2 <=u a3 do
                                    t0 = mem8[a0 + a2]
                                    mem8[a1 + a2] = t0
                                    a2 += 1
                                end
                            end
                        end
                    end

                    // Copy filtered base envp entries into new_envp[0..255]
                    if err_s == 0 then
                        // Use mfd_s temporarily as out_idx (0), sfd_s as base_envp cursor
                        mfd_s = 0
                        sfd_s = mem64[cfg_s + PtyConfig.envp]
                        if sfd_s ~= 0 then
                            while sfd_s ~= 0 do
                                pid_s = mem64[sfd_s]
                                if pid_s == 0 then
                                    break
                                end
                                // Skip existing TERM= if cfg.term != 0
                                t0 = mem64[cfg_s + PtyConfig.term]
                                a3 = 0
                                if t0 ~= 0 then
                                    a0 = pid_s
                                    addr.near @a1, _pty_s_term_eq
                                    invoke _pty_has_prefix
                                    if res ~= 0 then
                                        a3 = 1
                                    end
                                end
                                // Skip existing COLORTERM= if cfg.colorterm != 0
                                if a3 == 0 then
                                    t0 = mem64[cfg_s + PtyConfig.colorterm]
                                    if t0 ~= 0 then
                                        a0 = pid_s
                                        addr.near @a1, _pty_s_cterm_eq
                                        invoke _pty_has_prefix
                                        if res ~= 0 then
                                            a3 = 1
                                        end
                                    end
                                end
                                if a3 == 0 then
                                    if mfd_s >=u PTY_MAX_ENV_COUNT then
                                        movi @err_s, -sys.E2BIG
                                        break
                                    end
                                    addr_stack @a0, frame.new_envp
                                    t0 = mfd_s
                                    t0 <<= 3
                                    mem64[a0 + t0] = pid_s
                                    mfd_s += 1
                                end
                                sfd_s += 8
                            end
                        end

                        if err_s == 0 then
                            t0 = mem64[cfg_s + PtyConfig.term]
                            if t0 ~= 0 then
                                addr_stack @a0, frame.new_envp
                                addr_stack @a1, frame.term_str
                                t0 = mfd_s
                                t0 <<= 3
                                mem64[a0 + t0] = a1
                                mfd_s += 1
                            end
                            t0 = mem64[cfg_s + PtyConfig.colorterm]
                            if t0 ~= 0 then
                                addr_stack @a0, frame.new_envp
                                addr_stack @a1, frame.cterm_str
                                t0 = mfd_s
                                t0 <<= 3
                                mem64[a0 + t0] = a1
                                mfd_s += 1
                            end
                            addr_stack @a0, frame.new_envp
                            t0 = mfd_s
                            t0 <<= 3
                            t1 = 0
                            mem64[a0 + t0] = t1
                            mem64[stack + frame.envp_use] = a0
                        end
                        // Restore sentinel -1 values
                        movi @mfd_s, -1
                        movi @sfd_s, -1
                        movi @pid_s, -1
                    end
                end
            end

            // Open /dev/ptmx (O_RDWR | O_NOCTTY | O_NONBLOCK | O_CLOEXEC)
            if err_s == 0 then
                movi @a0, sys.AT_FDCWD
                addr.near @a1, _pty_s_ptmx
                movi @a2, sys.O_RDWR | sys.O_NOCTTY | sys.O_NONBLOCK | sys.O_CLOEXEC
                if_arch x86
                    xor r10d, r10d
                    sys_trap sys.SYS_OPENAT
                elseif_arch aarch64
                    mov @a3, 0
                    sys_trap sys.SYS_OPENAT
                end
                if res <s 0 then
                    err_s = res
                else
                    mfd_s = res
                end
            end

            // Unlock slave: ioctl(master_fd, TIOCSPTLCK, &zero)
            if err_s == 0 then
                t0 = 0
                mem32[stack + frame.ptn] = t0:32
                a0 = mfd_s
                movi @a1, sys.TIOCSPTLCK
                addr_stack @a2, frame.ptn
                if_arch x86
                    sys_trap sys.SYS_IOCTL
                elseif_arch aarch64
                    sys_trap sys.SYS_IOCTL
                end
                if res <s 0 then
                    err_s = res
                end
            end

            // Open slave peer: TIOCGPTPEER(O_RDWR | O_NOCTTY | O_CLOEXEC), fallback to TIOCGPTN + /dev/pts/<N> on -ENOTTY
            if err_s == 0 then
                a0 = mfd_s
                movi @a1, sys.TIOCGPTPEER
                movi @a2, sys.O_RDWR | sys.O_NOCTTY | sys.O_CLOEXEC
                if_arch x86
                    sys_trap sys.SYS_IOCTL
                elseif_arch aarch64
                    sys_trap sys.SYS_IOCTL
                end
                if res >=s 0 then
                    sfd_s = res
                else
                    movi @t0, -sys.ENOTTY
                    if res ~= t0 then
                        err_s = res
                    else
                        // Fallback: TIOCGPTN -> "/dev/pts/<N>\0"
                        a0 = mfd_s
                        movi @a1, sys.TIOCGPTN
                        addr_stack @a2, frame.ptn
                        if_arch x86
                            sys_trap sys.SYS_IOCTL
                        elseif_arch aarch64
                            sys_trap sys.SYS_IOCTL
                        end
                        if res <s 0 then
                            err_s = res
                        else
                            addr_stack @a1, frame.pts_path
                            t0 = '/'
                            mem8[a1 + 0] = t0
                            t0 = 'd'
                            mem8[a1 + 1] = t0
                            t0 = 'e'
                            mem8[a1 + 2] = t0
                            t0 = 'v'
                            mem8[a1 + 3] = t0
                            t0 = '/'
                            mem8[a1 + 4] = t0
                            t0 = 'p'
                            mem8[a1 + 5] = t0
                            t0 = 't'
                            mem8[a1 + 6] = t0
                            t0 = 's'
                            mem8[a1 + 7] = t0
                            t0 = '/'
                            mem8[a1 + 8] = t0

                            a0:32 = mem32[stack + frame.ptn]
                            addr_stack @a1, frame.pts_path
                            a1 += 9
                            invoke _pty_fmt_u32_dec
                            addr_stack @a1, frame.pts_path
                            a1 += 9
                            t0 = 0
                            mem8[a1 + res] = t0
                            addr_stack @a1, frame.pts_path

                            movi @a0, sys.AT_FDCWD
                            movi @a2, sys.O_RDWR | sys.O_NOCTTY | sys.O_CLOEXEC
                            if_arch x86
                                xor r10d, r10d
                                sys_trap sys.SYS_OPENAT
                            elseif_arch aarch64
                                mov @a3, 0
                                sys_trap sys.SYS_OPENAT
                            end
                            if res <s 0 then
                                err_s = res
                            else
                                sfd_s = res
                            end
                        end
                    end
                end
            end

            // Set initial Winsize BEFORE fork
            if err_s == 0 then
                t0 = mem16[cfg_s + PtyConfig.cols]
                if t0 == 0 then
                    t0 = PTY_DEFAULT_COLS
                end
                t1 = mem16[cfg_s + PtyConfig.rows]
                if t1 == 0 then
                    t1 = PTY_DEFAULT_ROWS
                end
                mem64[stack + frame.cols_v] = t0
                mem64[stack + frame.rows_v] = t1

                mem16[stack + frame.ws + sys.Winsize.ws_row] = t1
                mem16[stack + frame.ws + sys.Winsize.ws_col] = t0
                t0 = mem16[cfg_s + PtyConfig.xpixel]
                mem16[stack + frame.ws + sys.Winsize.ws_xpixel] = t0
                t0 = mem16[cfg_s + PtyConfig.ypixel]
                mem16[stack + frame.ws + sys.Winsize.ws_ypixel] = t0

                a0 = mfd_s
                movi @a1, sys.TIOCSWINSZ
                addr_stack @a2, frame.ws
                if_arch x86
                    sys_trap sys.SYS_IOCTL
                elseif_arch aarch64
                    sys_trap sys.SYS_IOCTL
                end
                if res <s 0 then
                    err_s = res
                end
            end

            // Create O_CLOEXEC exec-error pipe
            if err_s == 0 then
                addr_stack @a0, frame.ep
                movi @a1, sys.O_CLOEXEC
                if_arch x86
                    sys_trap sys.SYS_PIPE2
                elseif_arch aarch64
                    sys_trap sys.SYS_PIPE2
                end
                if res <s 0 then
                    err_s = res
                end
            end

            // Fork child via SYS_CLONE(SIGCHLD, 0, 0, 0, 0)
            if err_s == 0 then
                if_arch x86
                    mov edi, sys.SIGCHLD
                    xor esi, esi
                    xor edx, edx
                    xor r10d, r10d
                    xor r8d, r8d
                    sys_trap sys.SYS_CLONE
                elseif_arch aarch64
                    mov x0, sys.SIGCHLD
                    mov x1, 0
                    mov x2, 0
                    mov x3, 0
                    mov x4, 0
                    sys_trap sys.SYS_CLONE
                end

                if res <s 0 then
                    err_s = res
                    // Close exec-error pipe on fork failure
                    a0:32 = mem32[stack + frame.ep + 0]
                    if_arch x86
                        sys_trap sys.SYS_CLOSE
                    elseif_arch aarch64
                        sys_trap sys.SYS_CLOSE
                    end
                    a0:32 = mem32[stack + frame.ep + 4]
                    if_arch x86
                        sys_trap sys.SYS_CLOSE
                    elseif_arch aarch64
                        sys_trap sys.SYS_CLOSE
                    end
                elseif res == 0 then
                    // ===================== CHILD PROCESS =====================
                    // Close err_pipe[0] and master_fd FIRST (master_fd may be <= 2!)
                    a0:32 = mem32[stack + frame.ep + 0]
                    if_arch x86
                        sys_trap sys.SYS_CLOSE
                    elseif_arch aarch64
                        sys_trap sys.SYS_CLOSE
                    end
                    a0 = mfd_s
                    if_arch x86
                        sys_trap sys.SYS_CLOSE
                    elseif_arch aarch64
                        sys_trap sys.SYS_CLOSE
                    end

                    // Keep err_pipe[1] in mfd_s; relocate >= 3 if it landed on 0..2
                    mfd_s:32 = mem32[stack + frame.ep + 4]
                    if mfd_s <=u 2 then
                        a0 = mfd_s
                        movi @a1, sys.F_DUPFD_CLOEXEC
                        a2 = 3
                        if_arch x86
                            sys_trap sys.SYS_FCNTL
                        elseif_arch aarch64
                            sys_trap sys.SYS_FCNTL
                        end
                        if res >=s 0 then
                            pid_s = res
                            a0 = mfd_s
                            if_arch x86
                                sys_trap sys.SYS_CLOSE
                            elseif_arch aarch64
                                sys_trap sys.SYS_CLOSE
                            end
                            mfd_s = pid_s
                        end
                    end

                    // Reset signals 1..31 (except SIGKILL=9, SIGSTOP=19) to SIG_DFL BEFORE unblocking!
                    t0 = 0
                    mem64[stack + frame.sa + 0]  = t0
                    mem64[stack + frame.sa + 8]  = t0
                    mem64[stack + frame.sa + 16] = t0
                    mem64[stack + frame.sa + 24] = t0
                    pid_s = 1
                    while pid_s <=u 31 do
                        if pid_s ~= sys.SIGKILL then
                            if pid_s ~= sys.SIGSTOP then
                                a0 = pid_s
                                addr_stack @a1, frame.sa
                                a2 = 0
                                a3 = sys.SIGSET_SIZE
                                if_arch x86
                                    mov r10, rcx
                                    sys_trap sys.SYS_RT_SIGACTION
                                elseif_arch aarch64
                                    sys_trap sys.SYS_RT_SIGACTION
                                end
                            end
                        end
                        pid_s += 1
                    end

                    // Unblock all signals
                    t0 = 0
                    mem64[stack + frame.mask_z] = t0
                    a0 = sys.SIG_SETMASK
                    addr_stack @a1, frame.mask_z
                    a2 = 0
                    a3 = sys.SIGSET_SIZE
                    if_arch x86
                        mov r10, rcx
                        sys_trap sys.SYS_RT_SIGPROCMASK
                    elseif_arch aarch64
                        sys_trap sys.SYS_RT_SIGPROCMASK
                    end

                    // Become session leader and acquire controlling TTY
                    if_arch x86
                        sys_trap sys.SYS_SETSID
                    elseif_arch aarch64
                        sys_trap sys.SYS_SETSID
                    end
                    if res <s 0 then
                        mem32[stack + frame.ch_err] = res:32
                        a0 = mfd_s
                        addr_stack @a1, frame.ch_err
                        a2 = 4
                        if_arch x86
                            sys_trap sys.SYS_WRITE
                        elseif_arch aarch64
                            sys_trap sys.SYS_WRITE
                        end
                        a0 = 127
                        invoke _pty_exit_group
                    end

                    a0 = sfd_s
                    movi @a1, sys.TIOCSCTTY
                    a2 = 0
                    if_arch x86
                        sys_trap sys.SYS_IOCTL
                    elseif_arch aarch64
                        sys_trap sys.SYS_IOCTL
                    end
                    if res <s 0 then
                        mem32[stack + frame.ch_err] = res:32
                        a0 = mfd_s
                        addr_stack @a1, frame.ch_err
                        a2 = 4
                        if_arch x86
                            sys_trap sys.SYS_WRITE
                        elseif_arch aarch64
                            sys_trap sys.SYS_WRITE
                        end
                        a0 = 127
                        invoke _pty_exit_group
                    end

                    // Wire fds 0, 1, 2 to slave_fd (clearing FD_CLOEXEC if slave_fd == target)
                    pid_s = 0
                    while pid_s <u 3 do
                        if sfd_s == pid_s then
                            a0 = pid_s
                            a1 = sys.F_SETFD
                            a2 = 0
                            if_arch x86
                                sys_trap sys.SYS_FCNTL
                            elseif_arch aarch64
                                sys_trap sys.SYS_FCNTL
                            end
                        else
                            a0 = sfd_s
                            a1 = pid_s
                            a2 = 0
                            if_arch x86
                                sys_trap sys.SYS_DUP3
                            elseif_arch aarch64
                                sys_trap sys.SYS_DUP3
                            end
                        end
                        if res <s 0 then
                            mem32[stack + frame.ch_err] = res:32
                            a0 = mfd_s
                            addr_stack @a1, frame.ch_err
                            a2 = 4
                            if_arch x86
                                sys_trap sys.SYS_WRITE
                            elseif_arch aarch64
                                sys_trap sys.SYS_WRITE
                            end
                            a0 = 127
                            invoke _pty_exit_group
                        end
                        pid_s += 1
                    end

                    // Close original slave_fd only if > 2
                    if sfd_s >u 2 then
                        a0 = sfd_s
                        if_arch x86
                            sys_trap sys.SYS_CLOSE
                        elseif_arch aarch64
                            sys_trap sys.SYS_CLOSE
                        end
                    end

                    // Optional chdir
                    a0 = mem64[cfg_s + PtyConfig.cwd]
                    if a0 ~= 0 then
                        if_arch x86
                            sys_trap sys.SYS_CHDIR
                        elseif_arch aarch64
                            sys_trap sys.SYS_CHDIR
                        end
                        if res <s 0 then
                            mem32[stack + frame.ch_err] = res:32
                            a0 = mfd_s
                            addr_stack @a1, frame.ch_err
                            a2 = 4
                            if_arch x86
                                sys_trap sys.SYS_WRITE
                            elseif_arch aarch64
                                sys_trap sys.SYS_WRITE
                            end
                            a0 = 127
                            invoke _pty_exit_group
                        end
                    end

                    // Exec target program
                    a0 = mem64[cfg_s + PtyConfig.exe_path]
                    a1 = mem64[cfg_s + PtyConfig.argv]
                    if a1 == 0 then
                        mem64[stack + frame.def_argv + 0] = a0
                        t0 = 0
                        mem64[stack + frame.def_argv + 8] = t0
                        addr_stack @a1, frame.def_argv
                    end
                    a2 = mem64[stack + frame.envp_use]
                    if_arch x86
                        sys_trap sys.SYS_EXECVE
                    elseif_arch aarch64
                        sys_trap sys.SYS_EXECVE
                    end

                    // execve failed: write -errno to err_pipe[1] and exit 127
                    mem32[stack + frame.ch_err] = res:32
                    a0 = mfd_s
                    addr_stack @a1, frame.ch_err
                    a2 = 4
                    if_arch x86
                        sys_trap sys.SYS_WRITE
                    elseif_arch aarch64
                        sys_trap sys.SYS_WRITE
                    end
                    a0 = 127
                    invoke _pty_exit_group
                else
                    // ===================== PARENT PROCESS =====================
                    pid_s = res

                    // Immediately close slave_fd and err_pipe[1]
                    a0 = sfd_s
                    if_arch x86
                        sys_trap sys.SYS_CLOSE
                    elseif_arch aarch64
                        sys_trap sys.SYS_CLOSE
                    end
                    movi @sfd_s, -1

                    a0:32 = mem32[stack + frame.ep + 4]
                    if_arch x86
                        sys_trap sys.SYS_CLOSE
                    elseif_arch aarch64
                        sys_trap sys.SYS_CLOSE
                    end

                    // Read exec-error status from err_pipe[0] (EOF == execve succeeded!)
                    t0 = 0
                    mem32[stack + frame.ch_err] = t0:32
                    while pid_s >s 0 do
                        a0:32 = mem32[stack + frame.ep + 0]
                        addr_stack @a1, frame.ch_err
                        a2 = 4
                        if_arch x86
                            sys_trap sys.SYS_READ
                        elseif_arch aarch64
                            sys_trap sys.SYS_READ
                        end
                        movi @t0, -sys.EINTR
                        if res ~= t0 then
                            break
                        end
                    end

                    // Save read result in a4 before closing err_pipe[0]
                    a4 = res
                    a0:32 = mem32[stack + frame.ep + 0]
                    if_arch x86
                        sys_trap sys.SYS_CLOSE
                    elseif_arch aarch64
                        sys_trap sys.SYS_CLOSE
                    end

                    if a4 == 4 then
                        // Child reported setup/execve failure: sign-extend i32 error, reap child
                        t0:32 = mem32[stack + frame.ch_err]
                        if_arch x86
                            movsxd @err_s, r10d
                        elseif_arch aarch64
                            sxtw @err_s, w9
                        end
                        if err_s >=s 0 then
                            movi @err_s, -sys.EIO
                        end
                        a0 = pid_s
                        a1 = 0
                        a2 = 0
                        if_arch x86
                            xor r10d, r10d
                            sys_trap sys.SYS_WAIT4
                        elseif_arch aarch64
                            mov @a3, 0
                            sys_trap sys.SYS_WAIT4
                        end
                        movi @pid_s, -1
                    end
                end
            end

            // Finalize: cleanup fds on error, or commit initialized Pty on success
            if err_s ~= 0 then
                if sfd_s >=s 0 then
                    a0 = sfd_s
                    if_arch x86
                        sys_trap sys.SYS_CLOSE
                    elseif_arch aarch64
                        sys_trap sys.SYS_CLOSE
                    end
                end
                if mfd_s >=s 0 then
                    a0 = mfd_s
                    if_arch x86
                        sys_trap sys.SYS_CLOSE
                    elseif_arch aarch64
                        sys_trap sys.SYS_CLOSE
                    end
                end
                res = err_s
            else
                mem32[pty_s + Pty.master_fd] = mfd_s:32
                mem32[pty_s + Pty.child_pid] = pid_s:32
                t0 = mem64[stack + frame.cols_v]
                mem16[pty_s + Pty.cols] = t0
                t0 = mem64[stack + frame.rows_v]
                mem16[pty_s + Pty.rows] = t0
                t0 = 0
                mem32[pty_s + Pty.flags] = t0:32
                t1 = mem64[cfg_s + PtyConfig.tx_buf]
                mem64[pty_s + Pty.tx_buf] = t1
                t1:32 = mem32[cfg_s + PtyConfig.tx_cap]
                mem32[pty_s + Pty.tx_cap] = t1:32
                mem32[pty_s + Pty.tx_head] = t0:32
                mem32[pty_s + Pty.tx_len]  = t0:32
                res = 0
            end
        end
        ret
    end

// pty_resize(arg0=pty, arg1=cols, arg2=rows) -> ret0=0 or -errno
// Updates cached cols/rows ONLY if TIOCSWINSZ succeeds.
pty_resize:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let res @ abi.ret0
        let t0 @ abi.t0
        let pty_s @ abi.s0, cols_s @ abi.s1, rows_s @ abi.s2

        if a0 == 0 then
            movi @res, -sys.EINVAL
            ret
        end
        if a1 == 0 then
            movi @res, -sys.EINVAL
            ret
        end
        movi @t0, 65535
        if a1 >u t0 then
            movi @res, -sys.EINVAL
            ret
        end
        if a2 == 0 then
            movi @res, -sys.EINVAL
            ret
        end
        if a2 >u t0 then
            movi @res, -sys.EINVAL
            ret
        end
        t0:32 = mem32[a0 + Pty.master_fd]
        if t0:32 <s 0 then
            movi @res, -sys.EBADF
            ret
        end

        frame save abi.s0, abi.s1, abi.s2, locals(ws: u8[8]), align 16
            pty_s  = a0
            cols_s = a1
            rows_s = a2

            mem16[stack + frame.ws + sys.Winsize.ws_row] = rows_s
            mem16[stack + frame.ws + sys.Winsize.ws_col] = cols_s
            t0 = 0
            mem16[stack + frame.ws + sys.Winsize.ws_xpixel] = t0
            mem16[stack + frame.ws + sys.Winsize.ws_ypixel] = t0

            a0:32 = mem32[pty_s + Pty.master_fd]
            movi @a1, sys.TIOCSWINSZ
            addr_stack @a2, frame.ws
            if_arch x86
                sys_trap sys.SYS_IOCTL
            elseif_arch aarch64
                sys_trap sys.SYS_IOCTL
            end
            if res >=s 0 then
                mem16[pty_s + Pty.cols] = cols_s
                mem16[pty_s + Pty.rows] = rows_s
                res = 0
            end
        end
        ret
    end

// pty_queue_write(arg0=pty, arg1=src, arg2=len) -> ret0=len queued, or -EAGAIN/-EINVAL/-EBADF
// Atomic enqueue into caller-owned circular TX ring buffer (no partial escape-sequence tearing).
pty_queue_write:
    do
        let pty @ abi.arg0, src @ abi.arg1, len @ abi.arg2
        let cap @ abi.arg3, tail @ abi.arg4, buf @ abi.arg5
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        if pty == 0 then
            movi @res, -sys.EINVAL
            ret
        end
        t0:32 = mem32[pty + Pty.master_fd]
        if t0:32 <s 0 then
            movi @res, -sys.EBADF
            ret
        end
        if len == 0 then
            res = 0
            ret
        end
        if src == 0 then
            movi @res, -sys.EINVAL
            ret
        end
        buf = mem64[pty + Pty.tx_buf]
        cap:32 = mem32[pty + Pty.tx_cap]
        if buf == 0 then
            movi @res, -sys.ENOSPC
            ret
        end
        if cap == 0 then
            movi @res, -sys.ENOSPC
            ret
        end

        // Check free space: free = cap - tx_len
        t0:32 = mem32[pty + Pty.tx_len]
        if t0 >u cap then
            movi @res, -sys.EINVAL
            ret
        end
        t1 = cap
        t1 -= t0
        if len >u t1 then
            movi @res, -sys.EAGAIN
            ret
        end

        // tail = (tx_head + tx_len) mod cap
        tail:32 = mem32[pty + Pty.tx_head]
        tail += t0
        if tail >=u cap then
            tail -= cap
        end

        // Copy len bytes wrapping around cap
        t1 = 0
        while t1 <u len do
            t0 = mem8[src + t1]
            mem8[buf + tail] = t0
            tail += 1
            if tail == cap then
                tail = 0
            end
            t1 += 1
        end

        t0:32 = mem32[pty + Pty.tx_len]
        t0 += len
        mem32[pty + Pty.tx_len] = t0:32
        res = len
        ret
    end

// pty_flush_tx(arg0=pty) -> ret0=total bytes written (>=0) or -errno (if fatal error with 0 written)
// Drains wrapped TX ring buffer in up to 2 contiguous non-blocking write() calls.
pty_flush_tx:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let pty_s @ abi.s0, tot_s @ abi.s1, chk_s @ abi.s2

        if a0 == 0 then
            movi @res, -sys.EINVAL
            ret
        end
        t0:32 = mem32[a0 + Pty.master_fd]
        if t0:32 <s 0 then
            movi @res, -sys.EBADF
            ret
        end
        t0:32 = mem32[a0 + Pty.tx_len]
        if t0 == 0 then
            res = 0
            ret
        end

        frame save abi.s0, abi.s1, abi.s2, align 16
            pty_s = a0
            tot_s = 0
            res = 0

            while pty_s ~= 0 do
                t0:32 = mem32[pty_s + Pty.tx_len]
                if t0 == 0 then
                    res = tot_s
                    break
                end
                t1:32 = mem32[pty_s + Pty.tx_cap]
                a2:32 = mem32[pty_s + Pty.tx_head]
                t1 -= a2
                if t0 <u t1 then
                    chk_s = t0
                else
                    chk_s = t1
                end

                a0:32 = mem32[pty_s + Pty.master_fd]
                a1 = mem64[pty_s + Pty.tx_buf]
                a1 += a2
                a2 = chk_s
                if_arch x86
                    sys_trap sys.SYS_WRITE
                elseif_arch aarch64
                    sys_trap sys.SYS_WRITE
                end

                if res <s 0 then
                    movi @t0, -sys.EINTR
                    if res == t0 then
                        // retry on EINTR
                    else
                        movi @t0, -sys.EAGAIN
                        if res == t0 then
                            res = tot_s
                            break
                        end
                        if tot_s >u 0 then
                            res = tot_s
                        end
                        break
                    end
                elseif res == 0 then
                    if tot_s >u 0 then
                        res = tot_s
                    else
                        movi @res, -sys.EIO
                    end
                    break
                else
                    // Advance tx_head and decrement tx_len by res
                    t0:32 = mem32[pty_s + Pty.tx_head]
                    t0 += res
                    t1:32 = mem32[pty_s + Pty.tx_cap]
                    if t0 >=u t1 then
                        t0 -= t1
                    end
                    mem32[pty_s + Pty.tx_head] = t0:32

                    t0:32 = mem32[pty_s + Pty.tx_len]
                    t0 -= res
                    mem32[pty_s + Pty.tx_len] = t0:32

                    tot_s += res
                    if res <u chk_s then
                        // Short write: kernel buffer full
                        res = tot_s
                        break
                    end
                end
            end
        end
        ret
    end

// pty_read(arg0=pty, arg1=dst, arg2=cap) -> ret0=bytes read (>0), 0 on EOF/EIO, -EAGAIN, or -errno
pty_read:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let res @ abi.ret0
        let t0 @ abi.t0
        let fd_s @ abi.s0, dst_s @ abi.s1, cap_s @ abi.s2

        if a0 == 0 then
            movi @res, -sys.EINVAL
            ret
        end
        t0:32 = mem32[a0 + Pty.master_fd]
        if t0:32 <s 0 then
            movi @res, -sys.EBADF
            ret
        end
        if a2 == 0 then
            res = 0
            ret
        end
        if a1 == 0 then
            movi @res, -sys.EINVAL
            ret
        end

        frame save abi.s0, abi.s1, abi.s2, align 16
            fd_s  = t0
            dst_s = a1
            cap_s = a2
            res = 0

            while cap_s ~= 0 do
                a0 = fd_s
                a1 = dst_s
                a2 = cap_s
                if_arch x86
                    sys_trap sys.SYS_READ
                elseif_arch aarch64
                    sys_trap sys.SYS_READ
                end
                movi @t0, -sys.EINTR
                if res ~= t0 then
                    // Linux PTY master returns -EIO once all slave fds close -> normalize to 0 (EOF)
                    movi @t0, -sys.EIO
                    if res == t0 then
                        res = 0
                    end
                    break
                end
            end
        end
        ret
    end

// pty_get_cwd(arg0=pty, arg1=dst, arg2=cap) -> ret0=path_len (>=0, NUL-terminated) or -errno
// Resolves /proc/<child_pid>/cwd via readlinkat; returns -ENAMETOOLONG if truncated or no room for NUL.
pty_get_cwd:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let t0 @ abi.t0
        let pid_s @ abi.s0, dst_s @ abi.s1, cap_s @ abi.s2

        if a0 == 0 then
            movi @res, -sys.EINVAL
            ret
        end
        if a1 == 0 then
            movi @res, -sys.EINVAL
            ret
        end
        if a2 <u 2 then
            movi @res, -sys.ENAMETOOLONG
            ret
        end
        t0:32 = mem32[a0 + Pty.child_pid]
        if t0:32 <=s 0 then
            movi @res, -sys.ESRCH
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(path: u8[32]), align 16
            pid_s = t0
            dst_s = a1
            cap_s = a2

            // Format "/proc/<pid>/cwd\0"
            addr_stack @a1, frame.path
            t0 = '/'
            mem8[a1 + 0] = t0
            t0 = 'p'
            mem8[a1 + 1] = t0
            t0 = 'r'
            mem8[a1 + 2] = t0
            t0 = 'o'
            mem8[a1 + 3] = t0
            t0 = 'c'
            mem8[a1 + 4] = t0
            t0 = '/'
            mem8[a1 + 5] = t0

            a0 = pid_s
            addr_stack @a1, frame.path
            a1 += 6
            invoke _pty_fmt_u32_dec

            addr_stack @a1, frame.path
            a1 += 6
            a1 += res
            t0 = '/'
            mem8[a1 + 0] = t0
            t0 = 'c'
            mem8[a1 + 1] = t0
            t0 = 'w'
            mem8[a1 + 2] = t0
            t0 = 'd'
            mem8[a1 + 3] = t0
            t0 = 0
            mem8[a1 + 4] = t0

            // Clamp readlinkat bufsiz <= 0x7fffffff
            a3 = cap_s
            movi @t0, 0x7fffffff
            if a3 >u t0 then
                a3 = t0
            end
            movi @a0, sys.AT_FDCWD
            addr_stack @a1, frame.path
            a2 = dst_s
            if_arch x86
                mov r10, rcx
                sys_trap sys.SYS_READLINKAT
            elseif_arch aarch64
                sys_trap sys.SYS_READLINKAT
            end

            if res >=s 0 then
                if res >=u cap_s then
                    movi @res, -sys.ENAMETOOLONG
                else
                    t0 = 0
                    mem8[dst_s + res] = t0
                end
            end
        end
        ret
    end

// pty_try_wait(arg0=pty, arg1=wstatus_out) -> ret0=pid (>0 if reaped), 0 if still running, or -errno
pty_try_wait:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let t0 @ abi.t0
        let pty_s @ abi.s0

        if a0 == 0 then
            movi @res, -sys.EINVAL
            ret
        end
        t0:32 = mem32[a0 + Pty.child_pid]
        if t0:32 <=s 0 then
            movi @res, -sys.ECHILD
            ret
        end

        frame save abi.s0, align 16
            pty_s = a0
            a0 = t0
            // a1 already holds wstatus_out
            a2 = sys.WNOHANG
            if_arch x86
                xor r10d, r10d
                sys_trap sys.SYS_WAIT4
            elseif_arch aarch64
                mov @a3, 0
                sys_trap sys.SYS_WAIT4
            end
            if res >s 0 then
                movi @t0, -1
                mem32[pty_s + Pty.child_pid] = t0:32
            else
                movi @t0, -sys.ECHILD
                if res == t0 then
                    movi @t0, -1
                    mem32[pty_s + Pty.child_pid] = t0:32
                end
            end
        end
        ret
    end

// pty_close(arg0=pty) -> ret0=0 or -errno (idempotent; closes master_fd and discards queued TX)
pty_close:
    do
        let a0 @ abi.arg0
        let res @ abi.ret0
        let t0 @ abi.t0
        let pty_s @ abi.s0

        if a0 == 0 then
            res = 0
            ret
        end

        t0 = 0
        mem32[a0 + Pty.tx_head] = t0:32
        mem32[a0 + Pty.tx_len]  = t0:32

        t0:32 = mem32[a0 + Pty.master_fd]
        if t0:32 <s 0 then
            res = 0
            ret
        end

        frame save abi.s0, align 16
            pty_s = a0
            movi @a0, -1
            mem32[pty_s + Pty.master_fd] = a0:32
            a0 = t0
            if_arch x86
                sys_trap sys.SYS_CLOSE
            elseif_arch aarch64
                sys_trap sys.SYS_CLOSE
            end
        end
        ret
    end

align 4
_pty_s_ptmx:     byte "/dev/ptmx", 0
_pty_s_term_eq:  byte "TERM=", 0
_pty_s_cterm_eq: byte "COLORTERM=", 0
align 4

end
