#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

KY="./sapphire"
QEMU_X64="/usr/local/bin/qemu-x86_64"
if [ ! -x "$QEMU_X64" ]; then
    QEMU_X64="$(command -v qemu-x86_64 || true)"
fi

TMP="$(mktemp -d /tmp/opencode/test_tui_epoll.XXXXXX 2>/dev/null || mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import Check & Layer 1 Freestanding Boundary ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/tui/ansi.hydro" as ansi
import "std/os/epoll_linux.asm" as ep
EOF

for target in aapcs64 sysv_x64; do
    "$KY" build --target "$target" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz="$(wc -c < "$TMP/imp_${target}.bin")"
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: importing std/tui/ansi.hydro + std/os/epoll_linux.asm emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done

if grep -rnE '(os/linux|abi/linux|sys_trap|syscall|\bsvc\b)' std/tui/ansi.hydro; then
    echo "FAIL: std/tui/ansi.hydro must be Layer 1 freestanding (zero OS deps)"
    exit 1
fi
echo "PASS: 0 bytes on import (aapcs64 & sysv_x64) and Layer 1 freestanding boundary verified."

echo "=== 2. Dual-Target Contract & Pin-Safety Verification (sysv_x64, aapcs64) ==="
cat > "$TMP/check_both.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/tui/ansi.hydro" as ansi
import "std/os/epoll_linux.asm" as ep

org 0x400000
emit ansi.text
emit ep.text
EOF

CHECK_OUT="$("$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/check_both.asm")"
echo "$CHECK_OUT"

# Require exactly 2 summary lines (one per target), each with nonzero proven and 0 violated/unproven/findings
SUM_COUNT="$(printf '%s\n' "$CHECK_OUT" | grep -c '^# check summary: [1-9][0-9]* proven, 0 violated, 0 unproven, 0 findings$' || true)"
if [ "$SUM_COUNT" -ne 2 ]; then
    echo "FAIL: expected 2 clean contract summaries (sysv_x64 + aapcs64), got $SUM_COUNT"
    exit 1
fi
echo "PASS: contracts 100% PROVEN (0 violated, 0 unproven, 0 findings) on both sysv_x64 and aapcs64."

echo "=== 3. Freestanding W^X ELF64 Runtime Verification (aapcs64 + sysv_x64) ==="
cat > "$TMP/driver.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as lsys
import "std/tui/ansi.hydro" as ansi
import "std/os/epoll_linux.asm" as ep


org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit ansi.text
emit ep.text

// Helper: fail(code: arg0) -> exit_group(code)
fail_exit:
    do
        let code @ abi.arg0
        if_arch aarch64
            sys_trap lsys.SYS_EXIT_GROUP
        elseif_arch x86
            sys_trap lsys.SYS_EXIT_GROUP
        end
    end

// Helper: fill_canary(buf: arg0, len: arg1) — fills buffer with 0xA5
fill_canary:
    do
        let p @ abi.arg0, n @ abi.arg1
        let v @ abi.t0
        v = 0xA5
        while n >u 0 do
            mem8[p] = v
            p += 1
            n -= 1
        end
        ret
    end

// Helper: check_canary(buf: arg0, len: arg1) -> ret0=1 if all bytes == 0xA5 else 0
check_canary:
    do
        let p @ abi.arg0, n @ abi.arg1
        let v @ abi.t0
        let res @ abi.ret0
        while n >u 0 do
            v = mem8[p]
            if v ~= 0xA5 then
                res = 0
                ret
            end
            p += 1
            n -= 1
        end
        res = 1
        ret
    end

// Helper: mem_eq(a: arg0, b: arg1, len: arg2) -> ret0=1 if equal else 0
mem_eq:
    do
        let a @ abi.arg0, b @ abi.arg1, n @ abi.arg2
        let va @ abi.t0, vb @ abi.t1
        let res @ abi.ret0
        while n >u 0 do
            va = mem8[a]
            vb = mem8[b]
            if va ~= vb then
                res = 0
                ret
            end
            a += 1
            b += 1
            n -= 1
        end
        res = 1
        ret
    end

// Helper: sys_pipe2(fds: arg0, flags: arg1) -> ret0
sys_pipe2:
    do
        if_arch aarch64
            sys_trap lsys.SYS_PIPE2
        elseif_arch x86
            sys_trap lsys.SYS_PIPE2
        end
        ret
    end

// Helper: sys_write(fd: arg0, buf: arg1, len: arg2) -> ret0
sys_write:
    do
        if_arch aarch64
            sys_trap lsys.SYS_WRITE
        elseif_arch x86
            sys_trap lsys.SYS_WRITE
        end
        ret
    end

// Helper: sys_read(fd: arg0, buf: arg1, len: arg2) -> ret0
sys_read:
    do
        if_arch aarch64
            sys_trap lsys.SYS_READ
        elseif_arch x86
            sys_trap lsys.SYS_READ
        end
        ret
    end

// Helper: sys_close(fd: arg0) -> ret0
sys_close:
    do
        if_arch aarch64
            sys_trap lsys.SYS_CLOSE
        elseif_arch x86
            sys_trap lsys.SYS_CLOSE
        end
        ret
    end

// Expected ANSI byte sequences (no trailing NUL)
exp_cur_1_1:     byte 27, "[1;1H"
exp_cur_42_137:  byte 27, "[42;137H"
exp_cur_9999:    byte 27, "[9999;9999H"
exp_fg_rgb:      byte 27, "[38;2;0;128;255m"
exp_bg_rgb:      byte 27, "[48;2;255;0;42m"
exp_clear_scr:   byte 27, "[2J", 27, "[H"
exp_clear_line:  byte 27, "[2K"
exp_sgr_reset:   byte 27, "[0m"
exp_hide_cur:    byte 27, "[?25l"
exp_show_cur:    byte 27, "[?25h"
pipe_msg:        byte "ping"

align 4
_start:
if_arch x86
    and rsp, -16
end
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0
        let buf @ abi.s0, rfd @ abi.s1, wfd @ abi.s2, epfd @ abi.s3, evbuf @ abi.s4
        let t0 @ abi.t0, t1 @ abi.t1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            addr.near @buf, work_buf

            // ---- Test 1: cursor_to(1, 1) -> ESC[1;1H (6 bytes) ----
            a0 = buf
            a1 = 32
            invoke fill_canary
            a0 = buf
            a1 = 32
            a2 = 1
            a3 = 1
            invoke ansi.cursor_to
            if r0 ~= 6 then
                a0 = 1
                invoke fail_exit
            end
            a0 = buf
            addr.near @a1, exp_cur_1_1
            a2 = 6
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 2
                invoke fail_exit
            end

            // ---- Test 2: cursor_to(42, 137) exact-capacity fit (cap=9) + canary untouched at [9..] ----
            a0 = buf
            a1 = 32
            invoke fill_canary
            a0 = buf
            a1 = 9
            a2 = 42
            a3 = 137
            invoke ansi.cursor_to
            if r0 ~= 9 then
                a0 = 3
                invoke fail_exit
            end
            a0 = buf
            addr.near @a1, exp_cur_42_137
            a2 = 9
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 4
                invoke fail_exit
            end
            a0 = buf
            a0 += 9
            a1 = 23
            invoke check_canary
            if r0 ~= 1 then
                a0 = 5
                invoke fail_exit
            end

            // ---- Test 3: cursor_to(9999, 9999) -> ESC[9999;9999H (12 bytes) ----
            a0 = buf
            a1 = 32
            invoke fill_canary
            a0 = buf
            a1 = 12
            a2 = 9999
            a3 = 9999
            invoke ansi.cursor_to
            if r0 ~= 12 then
                a0 = 6
                invoke fail_exit
            end
            a0 = buf
            addr.near @a1, exp_cur_9999
            a2 = 12
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 7
                invoke fail_exit
            end

            // ---- Test 4: cap-1 returns ENOSPC (-28) with canary untouched ----
            a0 = buf
            a1 = 32
            invoke fill_canary
            a0 = buf
            a1 = 8
            a2 = 42
            a3 = 137
            invoke ansi.cursor_to
            t0 = ansi.ENOSPC
            if r0 ~= t0 then
                a0 = 8
                invoke fail_exit
            end
            a0 = buf
            a1 = 32
            invoke check_canary
            if r0 ~= 1 then
                a0 = 9
                invoke fail_exit
            end

            // ---- Test 5: row=0 -> EINVAL (-22), canary untouched ----
            a0 = buf
            a1 = 32
            a2 = 0
            a3 = 1
            invoke ansi.cursor_to
            t0 = ansi.EINVAL
            if r0 ~= t0 then
                a0 = 10
                invoke fail_exit
            end
            a0 = buf
            a1 = 32
            invoke check_canary
            if r0 ~= 1 then
                a0 = 11
                invoke fail_exit
            end

            // ---- Test 6: col=10000 -> EINVAL (-22), canary untouched ----
            a0 = buf
            a1 = 32
            a2 = 1
            a3 = 10000
            invoke ansi.cursor_to
            t0 = ansi.EINVAL
            if r0 ~= t0 then
                a0 = 12
                invoke fail_exit
            end
            a0 = buf
            a1 = 32
            invoke check_canary
            if r0 ~= 1 then
                a0 = 13
                invoke fail_exit
            end

            // ---- Test 7: fg_rgb(0, 128, 255) -> ESC[38;2;0;128;255m (17 bytes) ----
            a0 = buf
            a1 = 32
            invoke fill_canary
            a0 = buf
            a1 = 17
            a2 = 0
            a3 = 128
            a4 = 255
            invoke ansi.fg_rgb
            if r0 ~= 17 then
                a0 = 14
                invoke fail_exit
            end
            a0 = buf
            addr.near @a1, exp_fg_rgb
            a2 = 17
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 15
                invoke fail_exit
            end
            // cap-1 (16) -> ENOSPC, canary untouched
            a0 = buf
            a1 = 32
            invoke fill_canary
            a0 = buf
            a1 = 16
            a2 = 0
            a3 = 128
            a4 = 255
            invoke ansi.fg_rgb
            t0 = ansi.ENOSPC
            if r0 ~= t0 then
                a0 = 16
                invoke fail_exit
            end
            a0 = buf
            a1 = 32
            invoke check_canary
            if r0 ~= 1 then
                a0 = 17
                invoke fail_exit
            end
            // r=256 -> EINVAL
            a0 = buf
            a1 = 32
            a2 = 256
            a3 = 0
            a4 = 0
            invoke ansi.fg_rgb
            t0 = ansi.EINVAL
            if r0 ~= t0 then
                a0 = 18
                invoke fail_exit
            end

            // ---- Test 8: bg_rgb(255, 0, 42) -> ESC[48;2;255;0;42m (16 bytes) ----
            a0 = buf
            a1 = 32
            invoke fill_canary
            a0 = buf
            a1 = 16
            a2 = 255
            a3 = 0
            a4 = 42
            invoke ansi.bg_rgb
            if r0 ~= 16 then
                a0 = 19
                invoke fail_exit
            end
            a0 = buf
            addr.near @a1, exp_bg_rgb
            a2 = 16
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 20
                invoke fail_exit
            end

            // ---- Test 9: clear_screen (7B) + cap-1 check ----
            a0 = buf
            a1 = 32
            invoke fill_canary
            a0 = buf
            a1 = 6
            invoke ansi.clear_screen
            t0 = ansi.ENOSPC
            if r0 ~= t0 then
                a0 = 21
                invoke fail_exit
            end
            a0 = buf
            a1 = 32
            invoke check_canary
            if r0 ~= 1 then
                a0 = 22
                invoke fail_exit
            end
            a0 = buf
            a1 = 7
            invoke ansi.clear_screen
            if r0 ~= 7 then
                a0 = 23
                invoke fail_exit
            end
            a0 = buf
            addr.near @a1, exp_clear_scr
            a2 = 7
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 24
                invoke fail_exit
            end

            // ---- Test 10: clear_line (4B) ----
            a0 = buf
            a1 = 4
            invoke ansi.clear_line
            if r0 ~= 4 then
                a0 = 25
                invoke fail_exit
            end
            a0 = buf
            addr.near @a1, exp_clear_line
            a2 = 4
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 26
                invoke fail_exit
            end

            // ---- Test 11: sgr_reset (4B) ----
            a0 = buf
            a1 = 4
            invoke ansi.reset_style
            if r0 ~= 4 then
                a0 = 27
                invoke fail_exit
            end
            a0 = buf
            addr.near @a1, exp_sgr_reset
            a2 = 4
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 28
                invoke fail_exit
            end

            // ---- Test 12: hide_cursor (6B) ----
            a0 = buf
            a1 = 6
            invoke ansi.hide_cursor
            if r0 ~= 6 then
                a0 = 29
                invoke fail_exit
            end
            a0 = buf
            addr.near @a1, exp_hide_cur
            a2 = 6
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 30
                invoke fail_exit
            end

            // ---- Test 13: show_cursor (6B) ----
            a0 = buf
            a1 = 6
            invoke ansi.show_cursor
            if r0 ~= 6 then
                a0 = 31
                invoke fail_exit
            end
            a0 = buf
            addr.near @a1, exp_show_cur
            a2 = 6
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 32
                invoke fail_exit
            end

            // ================================================================
            // Epoll + Monotonic Clock Tests
            // ================================================================

            // Create pipe2(pipe_fds, O_CLOEXEC | O_NONBLOCK)
            addr.near @a0, pipe_fds
            movi @a1, lsys.O_CLOEXEC | lsys.O_NONBLOCK
            invoke sys_pipe2
            if r0 ~= 0 then
                a0 = 40
                invoke fail_exit
            end

            // Load rfd, wfd
            addr.near @t0, pipe_fds
            rfd:32 = mem32[t0]
            wfd:32 = mem32[t0 + 4]

            // epfd = epoll_create(EPOLL_CLOEXEC)
            movi @a0, lsys.EPOLL_CLOEXEC
            invoke ep.create
            if r0 <s 0 then
                a0 = 41
                invoke fail_exit
            end
            epfd = r0

            // Register read end with EPOLLIN and tag 0x1122334455667788
            a0 = epfd
            a1 = lsys.EPOLL_CTL_ADD
            a2 = rfd
            a3 = lsys.EPOLLIN
            movi @a4, 0x1122334455667788
            invoke ep.ctl
            if r0 ~= 0 then
                a0 = 42
                invoke fail_exit
            end

            // Register write end with EPOLLOUT and tag 0x99aabbccddeeff01
            a0 = epfd
            a1 = lsys.EPOLL_CTL_ADD
            a2 = wfd
            a3 = lsys.EPOLLOUT
            movi @a4, 0x99aabbccddeeff01
            invoke ep.ctl
            if r0 ~= 0 then
                a0 = 43
                invoke fail_exit
            end

            // epoll_wait should report EPOLLOUT on write end with exact 64-bit tag
            addr.near @evbuf, ev_results
            a0 = epfd
            a1 = evbuf
            a2 = 4
            a3 = 100
            invoke ep.wait
            if r0 ~= 1 then
                a0 = 44
                invoke fail_exit
            end
            t0:32 = mem32[evbuf + ep.EvResult.events]
            t0 &= lsys.EPOLLOUT
            if t0 == 0 then
                a0 = 45
                invoke fail_exit
            end
            t0 = mem64[evbuf + ep.EvResult.data]
            movi @t1, 0x99aabbccddeeff01
            if t0 ~= t1 then
                a0 = 46
                invoke fail_exit
            end

            // Remove write end so only read end is watched
            a0 = epfd
            a1 = lsys.EPOLL_CTL_DEL
            a2 = wfd
            a3 = 0
            a4 = 0
            invoke ep.ctl
            if r0 ~= 0 then
                a0 = 47
                invoke fail_exit
            end

            // With empty pipe, timeout_ms=0 must return 0
            a0 = epfd
            a1 = evbuf
            a2 = 4
            a3 = 0
            invoke ep.wait
            if r0 ~= 0 then
                a0 = 48
                invoke fail_exit
            end

            // Write 4 bytes to pipe
            a0 = wfd
            addr.near @a1, pipe_msg
            a2 = 4
            invoke sys_write
            if r0 ~= 4 then
                a0 = 49
                invoke fail_exit
            end

            // epoll_wait must return 1 with EPOLLIN and exact tag 0x1122334455667788
            a0 = epfd
            a1 = evbuf
            a2 = 4
            a3 = 100
            invoke ep.wait
            if r0 ~= 1 then
                a0 = 50
                invoke fail_exit
            end
            t0:32 = mem32[evbuf + ep.EvResult.events]
            t0 &= lsys.EPOLLIN
            if t0 == 0 then
                a0 = 51
                invoke fail_exit
            end
            t0 = mem64[evbuf + ep.EvResult.data]
            movi @t1, 0x1122334455667788
            if t0 ~= t1 then
                a0 = 52
                invoke fail_exit
            end

            // Drain pipe
            a0 = rfd
            a1 = buf
            a2 = 16
            invoke sys_read
            if r0 ~= 4 then
                a0 = 53
                invoke fail_exit
            end

            // After drain, timeout_ms=0 must return 0
            a0 = epfd
            a1 = evbuf
            a2 = 4
            a3 = 0
            invoke ep.wait
            if r0 ~= 0 then
                a0 = 54
                invoke fail_exit
            end

            // Close fds
            a0 = rfd
            invoke sys_close
            a0 = wfd
            invoke sys_close
            a0 = epfd
            invoke sys_close

            // ---- Clock monotonic test: non-zero and non-decreasing ----
            invoke ep.clock_monotonic_ns
            if r0 == 0 then
                a0 = 60
                invoke fail_exit
            end
            rfd = r0
            invoke ep.clock_monotonic_ns
            if r0 <u rfd then
                a0 = 61
                invoke fail_exit
            end

            // ================================================================
            // Timerfd + Epoll Tests
            // ================================================================

            // Create non-blocking close-on-exec monotonic timerfd
            a0 = lsys.CLOCK_MONOTONIC
            movi @a1, lsys.TFD_NONBLOCK | lsys.TFD_CLOEXEC
            invoke ep.timerfd_create
            if r0 <s 0 then
                a0 = 70
                invoke fail_exit
            end
            rfd = r0                        // tfd

            // Unarmed non-blocking drain must return 0 (EAGAIN)
            a0 = rfd
            invoke ep.timerfd_drain
            if r0 ~= 0 then
                a0 = 71
                invoke fail_exit
            end

            // Create epoll fd and register tfd with EPOLLIN and tag 0xCAFEBABE12345678
            movi @a0, lsys.EPOLL_CLOEXEC
            invoke ep.create
            if r0 <s 0 then
                a0 = 72
                invoke fail_exit
            end
            epfd = r0

            a0 = epfd
            a1 = lsys.EPOLL_CTL_ADD
            a2 = rfd
            a3 = lsys.EPOLLIN
            movi @a4, 0xCAFEBABE12345678
            invoke ep.ctl
            if r0 ~= 0 then
                a0 = 73
                invoke fail_exit
            end

            // Arm 5ms one-shot timer (5_000_000 ns, interval 0)
            a0 = rfd
            movi @a1, 5000000
            a2 = 0
            invoke ep.timerfd_settime_ns
            if r0 ~= 0 then
                a0 = 74
                invoke fail_exit
            end

            // epoll_wait must wake with EPOLLIN and exact tag 0xCAFEBABE12345678
            a0 = epfd
            a1 = evbuf
            a2 = 4
            a3 = 1000
            invoke ep.wait
            if r0 ~= 1 then
                a0 = 75
                invoke fail_exit
            end
            t0:32 = mem32[evbuf + ep.EvResult.events]
            t0 &= lsys.EPOLLIN
            if t0 == 0 then
                a0 = 76
                invoke fail_exit
            end
            t0 = mem64[evbuf + ep.EvResult.data]
            movi @t1, 0xCAFEBABE12345678
            if t0 ~= t1 then
                a0 = 77
                invoke fail_exit
            end

            // timerfd_drain must return >= 1
            a0 = rfd
            invoke ep.timerfd_drain
            if r0 <u 1 then
                a0 = 78
                invoke fail_exit
            end

            // Subsequent non-blocking drain must return 0 (EAGAIN)
            a0 = rfd
            invoke ep.timerfd_drain
            if r0 ~= 0 then
                a0 = 79
                invoke fail_exit
            end

            // Arm with 2ms initial + 1_500_000_000 ns (1.5s) interval to test sec >= 1 split, then disarm
            a0 = rfd
            movi @a1, 2000000
            movi @a2, 1500000000
            invoke ep.timerfd_settime_ns
            if r0 ~= 0 then
                a0 = 80
                invoke fail_exit
            end

            a0 = epfd
            a1 = evbuf
            a2 = 4
            a3 = 1000
            invoke ep.wait
            if r0 ~= 1 then
                a0 = 81
                invoke fail_exit
            end

            a0 = rfd
            invoke ep.timerfd_drain
            if r0 <u 1 then
                a0 = 82
                invoke fail_exit
            end

            // Disarm (0, 0) and verify drain returns 0
            a0 = rfd
            a1 = 0
            a2 = 0
            invoke ep.timerfd_settime_ns
            if r0 ~= 0 then
                a0 = 83
                invoke fail_exit
            end
            a0 = rfd
            invoke ep.timerfd_drain
            if r0 ~= 0 then
                a0 = 84
                invoke fail_exit
            end

            // Close timerfd & epoll fd
            a0 = rfd
            invoke sys_close
            a0 = epfd
            invoke sys_close

            // All tests passed -> exit(0)
            a0 = 0
            invoke fail_exit
        end
    end

text_end:
align 0x1000
rw_start:
pipe_fds:   dword 0, 0
work_buf:   fill 64, 0
ev_results: fill 64, 0
file_end:
mem_end:
EOF

"$KY" build --target aapcs64 "$TMP/driver.asm" -o "$TMP/driver_a64"
chmod +x "$TMP/driver_a64"
run_a64 "$TMP/driver_a64"
echo "PASS: aapcs64 freestanding W^X ELF64 runtime passed (exit 0)."

"$KY" build --target sysv_x64 "$TMP/driver.asm" -o "$TMP/driver_x64"
chmod +x "$TMP/driver_x64"
if [ -n "$QEMU_X64" ] && [ -x "$QEMU_X64" ]; then
    "$QEMU_X64" "$TMP/driver_x64"
    echo "PASS: sysv_x64 freestanding W^X ELF64 runtime passed via $QEMU_X64 (exit 0)."
else
    echo "FAIL: qemu-x86_64 not found to execute sysv_x64 runtime binary"
    exit 1
fi

echo "ALL TESTS PASSED: std/tui/ansi.hydro + std/os/epoll_linux.asm (aapcs64 + sysv_x64)"
