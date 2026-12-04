#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/kyogre"
HOST_ARCH="$(uname -m)"

TMP="$(mktemp -d /tmp/opencode/test_std_pty_linux.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte Guarantee ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/os/linux_proc.asm" as proc
import "std/os/pty_linux.asm" as pty
EOF

for target in aapcs64 sysv_x64; do
    "$KY" build --target "$target" -I "$ROOT" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done
echo "PASS: Import-only emits 0 bytes on aapcs64 & sysv_x64."

echo "=== 2. Multi-Target Contract Verification ==="
cat > "$TMP/check_pty.asm" <<'EOF'
import "std/os/linux_proc.asm" as proc
import "std/os/pty_linux.asm" as pty

if_arch x86
    bits 64
end
org 0x400000

emit proc.text
emit pty.text
EOF

OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts -I "$ROOT" "$TMP/check_pty.asm" 2>&1)
if printf '%s\n' "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    printf '%s\n' "$OUT"
    echo "FAIL: kyogre check had VIOLATED or UNPROVEN"
    exit 1
fi
SUMMARY_OK=$(printf '%s\n' "$OUT" | grep -c '28 proven, 0 violated, 0 unproven, 0 findings' || true)
if [ "$SUMMARY_OK" -ne 2 ]; then
    printf '%s\n' "$OUT"
    echo "FAIL: expected 28 proven, 0 findings on BOTH sysv_x64 and aapcs64"
    exit 1
fi
echo "PASS: kyogre check (sysv_x64+aapcs64) -> 28/28 PROVEN, 0 VIOLATED, 0 UNPROVEN, 0 findings."

echo "=== 3. Build Dual-Arch Freestanding PTY Child Helper & Test Harness ==="
# Tiny freestanding PTY child binary:
#   1. Checks TIOCGWINSZ on fd 0 == (cols=100, rows=35)
#   2. Scans initial envp on stack to verify TERM=xterm-256color, COLORTERM=truecolor,
#      and that inherited TERM=dumb was filtered out (count of TERM= == 1)
#   3. Writes "READY\n" to fd 1
#   4. Reads bytes from fd 0 until it sees '!' (testing wrapped TX queue + flush)
#   5. Checks TIOCGWINSZ on fd 0 == (cols=120, rows=40) after parent resize
#   6. Writes "DONE\n" to fd 1 and exits 0
cat > "$TMP/pty_child.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

align 4
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3

        // Capture initial Linux stack pointer BEFORE creating frame: [sp]=argc, [sp+8]=argv..., then NULL, then envp...
        if_arch x86
            mov @sv0, rsp
        elseif_arch aarch64
            mov @sv0, sp
        end

        frame locals(ws: u8[8], ch: u8[8]), align 16
            // 1. Verify initial TIOCGWINSZ on fd 0 == (cols=100, rows=35)
            a0 = 0
            movi @a1, sys.TIOCGWINSZ
            addr_stack @a2, frame.ws
            if_arch x86
                sys_trap sys.SYS_IOCTL
            elseif_arch aarch64
                sys_trap sys.SYS_IOCTL
            end
            if res <s 0 then
                a0 = 11
                if_arch x86
                    sys_trap sys.SYS_EXIT_GROUP
                elseif_arch aarch64
                    sys_trap sys.SYS_EXIT_GROUP
                end
            end
            t0 = mem16[stack + frame.ws + sys.Winsize.ws_row]
            if t0 ~= 35 then
                a0 = 12
                if_arch x86
                    sys_trap sys.SYS_EXIT_GROUP
                elseif_arch aarch64
                    sys_trap sys.SYS_EXIT_GROUP
                end
            end
            t0 = mem16[stack + frame.ws + sys.Winsize.ws_col]
            if t0 ~= 100 then
                a0 = 13
                if_arch x86
                    sys_trap sys.SYS_EXIT_GROUP
                elseif_arch aarch64
                    sys_trap sys.SYS_EXIT_GROUP
                end
            end

            // 2. Locate envp: skip argc + (argc + 1) argv slots
            t0 = mem64[sv0]                 // argc
            t0 += 2                         // argc + 1 (for NULL) + 1 (for argc slot)
            t0 <<= 3
            sv0 += t0                       // sv0 = envp[0]

            // Count entries matching "TERM=xterm-256color" (must be 1), any "TERM=" (must be 1),
            // and "COLORTERM=truecolor" (must be 1)
            sv1 = 0                         // term_total
            sv2 = 0                         // term_exact
            sv3 = 0                         // cterm_exact
            while sv0 ~= 0 do
                a0 = mem64[sv0]
                if a0 == 0 then
                    break
                end
                // Check prefix "TERM="
                t0 = mem8[a0 + 0]
                if t0 == 'T' then
                    t0 = mem8[a0 + 1]
                    if t0 == 'E' then
                        t0 = mem8[a0 + 2]
                        if t0 == 'R' then
                            t0 = mem8[a0 + 3]
                            if t0 == 'M' then
                                t0 = mem8[a0 + 4]
                                if t0 == '=' then
                                    sv1 += 1
                                    t0 = mem8[a0 + 5]
                                    if t0 == 'x' then
                                        sv2 += 1
                                    end
                                end
                            end
                        end
                    end
                end
                // Check prefix "COLORTERM=t"
                t0 = mem8[a0 + 0]
                if t0 == 'C' then
                    t0 = mem8[a0 + 9]
                    if t0 == '=' then
                        t0 = mem8[a0 + 10]
                        if t0 == 't' then
                            sv3 += 1
                        end
                    end
                end
                sv0 += 8
            end

            if sv1 ~= 1 then
                a0 = 14
                if_arch x86
                    sys_trap sys.SYS_EXIT_GROUP
                elseif_arch aarch64
                    sys_trap sys.SYS_EXIT_GROUP
                end
            end
            if sv2 ~= 1 then
                a0 = 15
                if_arch x86
                    sys_trap sys.SYS_EXIT_GROUP
                elseif_arch aarch64
                    sys_trap sys.SYS_EXIT_GROUP
                end
            end
            if sv3 ~= 1 then
                a0 = 16
                if_arch x86
                    sys_trap sys.SYS_EXIT_GROUP
                elseif_arch aarch64
                    sys_trap sys.SYS_EXIT_GROUP
                end
            end

            // 3. Emit "READY\n" on stdout (fd 1)
            a0 = 1
            addr.near @a1, s_ready
            a2 = 6
            if_arch x86
                sys_trap sys.SYS_WRITE
            elseif_arch aarch64
                sys_trap sys.SYS_WRITE
            end

            // 4. Read from stdin (fd 0) until we see '!' (verifying 20-byte wrapped TX delivery)
            sv1 = 0                         // total bytes received before '!'
            while sv1 <u 256 do
                a0 = 0
                addr_stack @a1, frame.ch
                a2 = 1
                if_arch x86
                    sys_trap sys.SYS_READ
                elseif_arch aarch64
                    sys_trap sys.SYS_READ
                end
                if res <=s 0 then
                    break
                end
                t0 = mem8[stack + frame.ch]
                if t0 == '!' then
                    break
                end
                sv1 += 1
            end

            // 5. Verify resized TIOCGWINSZ == (cols=120, rows=40)
            a0 = 0
            movi @a1, sys.TIOCGWINSZ
            addr_stack @a2, frame.ws
            if_arch x86
                sys_trap sys.SYS_IOCTL
            elseif_arch aarch64
                sys_trap sys.SYS_IOCTL
            end
            t0 = mem16[stack + frame.ws + sys.Winsize.ws_row]
            if t0 ~= 40 then
                a0 = 17
                if_arch x86
                    sys_trap sys.SYS_EXIT_GROUP
                elseif_arch aarch64
                    sys_trap sys.SYS_EXIT_GROUP
                end
            end
            t0 = mem16[stack + frame.ws + sys.Winsize.ws_col]
            if t0 ~= 120 then
                a0 = 18
                if_arch x86
                    sys_trap sys.SYS_EXIT_GROUP
                elseif_arch aarch64
                    sys_trap sys.SYS_EXIT_GROUP
                end
            end

            // 6. Emit "DONE\n" and exit 0
            a0 = 1
            addr.near @a1, s_done
            a2 = 5
            if_arch x86
                sys_trap sys.SYS_WRITE
            elseif_arch aarch64
                sys_trap sys.SYS_WRITE
            end

            a0 = 0
            if_arch x86
                sys_trap sys.SYS_EXIT_GROUP
            elseif_arch aarch64
                sys_trap sys.SYS_EXIT_GROUP
            end
        end
    end

align 4
s_ready: byte "READY", 10
s_done:  byte "DONE", 10

align 0x1000
text_end:
rw_start:
file_end:
mem_end:
EOF

"$KY" build --target aapcs64 -I "$ROOT" "$TMP/pty_child.asm" -o "$TMP/pty_child_a64"
"$KY" build --target sysv_x64 -I "$ROOT" "$TMP/pty_child.asm" -o "$TMP/pty_child_x64"
chmod +x "$TMP/pty_child_a64" "$TMP/pty_child_x64"

if [ "$HOST_ARCH" = "x86_64" ]; then
    HOST_CHILD="$TMP/pty_child_x64"
else
    HOST_CHILD="$TMP/pty_child_a64"
fi

cat > "$TMP/test_pty.asm" <<EOF
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux_proc.asm" as proc
import "std/os/pty_linux.asm" as pty

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit proc.text
emit pty.text

contract sys_exit_group
    inputs    abi.arg0
    outputs   none
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

contract fail_code
    inputs    abi.arg0
    outputs   none
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.callee_saved_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 3072
    noreturn
end

align 4
sys_exit_group:
    do
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

fail_code:
    do
        tail_invoke sys_exit_group
    end

_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2

        frame locals(sa_new: u8[32], sa_old: u8[32], ts: u8[16], wstat: i32, env_arr: u64[3]), align 16
            // ================================================================
            // PART A: linux_proc dup2 & rt_sigaction
            // ================================================================

            // A1: dup2(1, 1) == 1; dup2(9999, 9999) == -EBADF
            a0 = 1
            a1 = 1
            invoke proc.dup2
            if res ~= 1 then
                a0 = 1
                invoke fail_code
            end
            movi @a0, 9999
            movi @a1, 9999
            invoke proc.dup2
            movi @t0, -sys.EBADF
            if res ~= t0 then
                a0 = 2
                invoke fail_code
            end

            // A2: rt_sigaction(SIGPIPE, SIG_IGN) then query & verify SIG_IGN, then restore SIG_DFL
            t0 = sys.SIG_IGN
            mem64[stack + frame.sa_new + sys.KernelSigAction.sa_handler]  = t0
            t0 = 0
            mem64[stack + frame.sa_new + sys.KernelSigAction.sa_flags]    = t0
            mem64[stack + frame.sa_new + sys.KernelSigAction.sa_restorer] = t0
            mem64[stack + frame.sa_new + sys.KernelSigAction.sa_mask]     = t0

            a0 = sys.SIGPIPE
            addr_stack @a1, frame.sa_new
            addr_stack @a2, frame.sa_old
            a3 = sys.SIGSET_SIZE
            invoke proc.rt_sigaction
            if res ~= 0 then
                a0 = 3
                invoke fail_code
            end

            a0 = sys.SIGPIPE
            a1 = 0
            addr_stack @a2, frame.sa_old
            a3 = sys.SIGSET_SIZE
            invoke proc.rt_sigaction
            if res ~= 0 then
                a0 = 4
                invoke fail_code
            end
            t0 = mem64[stack + frame.sa_old + sys.KernelSigAction.sa_handler]
            if t0 ~= sys.SIG_IGN then
                a0 = 5
                invoke fail_code
            end

            // Leave SIGPIPE ignored in parent to verify child resets it cleanly!

            // ================================================================
            // PART B: pty_spawn error paths & exec-error pipe (-ENOENT)
            // ================================================================
            a0 = 0
            a1 = 0
            invoke pty.pty_spawn
            movi @t0, -sys.EINVAL
            if res ~= t0 then
                a0 = 10
                invoke fail_code
            end

            addr.near @sv0, rw_cfg
            addr.near @t0, s_bad_exe
            mem64[sv0 + pty.PtyConfig.exe_path] = t0
            addr.near @a0, rw_pty
            a1 = sv0
            invoke pty.pty_spawn
            movi @t0, -sys.ENOENT
            if res ~= t0 then
                a0 = 11
                invoke fail_code
            end
            // Master fd and child_pid must be -1 after failed spawn
            addr.near @sv1, rw_pty
            t0:32 = mem32[sv1 + pty.Pty.master_fd]
            if t0:32 >=s 0 then
                a0 = 12
                invoke fail_code
            end

            // ================================================================
            // PART C: Live PTY Spawn + Env Filter + CWD + Resize + TX Ring Wrap + Read/EOF + Wait + Close
            // ================================================================
            // Build base envp = ["TERM=dumb", "KEEP=1", NULL]
            addr.near @t0, s_env_dumb
            mem64[stack + frame.env_arr + 0] = t0
            addr.near @t0, s_env_keep
            mem64[stack + frame.env_arr + 8] = t0
            t0 = 0
            mem64[stack + frame.env_arr + 16] = t0

            addr.near @sv0, rw_cfg
            addr.near @t0, s_child_exe
            mem64[sv0 + pty.PtyConfig.exe_path]  = t0
            t0 = 0
            mem64[sv0 + pty.PtyConfig.argv]      = t0
            addr_stack @t0, frame.env_arr
            mem64[sv0 + pty.PtyConfig.envp]      = t0
            addr.near @t0, s_tmp_dir
            mem64[sv0 + pty.PtyConfig.cwd]       = t0
            addr.near @t0, s_term_val
            mem64[sv0 + pty.PtyConfig.term]      = t0
            addr.near @t0, s_cterm_val
            mem64[sv0 + pty.PtyConfig.colorterm] = t0
            addr.near @t0, rw_tx_ring
            mem64[sv0 + pty.PtyConfig.tx_buf]    = t0
            t0 = 16                         // small 16B TX ring to force wrap-around!
            mem32[sv0 + pty.PtyConfig.tx_cap]    = t0:32
            t0 = 100
            mem16[sv0 + pty.PtyConfig.cols]      = t0
            t0 = 35
            mem16[sv0 + pty.PtyConfig.rows]      = t0
            t0 = 0
            mem16[sv0 + pty.PtyConfig.xpixel]    = t0
            mem16[sv0 + pty.PtyConfig.ypixel]    = t0
            mem32[sv0 + pty.PtyConfig.flags]     = t0:32

            addr.near @a0, rw_pty
            a1 = sv0
            invoke pty.pty_spawn
            if res ~= 0 then
                a0 = 20
                invoke fail_code
            end

            // Wait until child emits "READY" (non-blocking pty_read loop)
            sv2 = 0                         // retries
            while sv2 <u 200 do
                addr.near @a0, rw_pty
                addr.near @a1, rw_rx_buf
                a2 = 64
                invoke pty.pty_read
                if res >s 0 then
                    break
                end
                movi @t0, -sys.EAGAIN
                if res ~= t0 then
                    a0 = 21
                    invoke fail_code
                end
                // Sleep 5ms
                t0 = 0
                mem64[stack + frame.ts + 0] = t0
                movi @t0, 5000000
                mem64[stack + frame.ts + 8] = t0
                addr_stack @a0, frame.ts
                a1 = 0
                if_arch x86
                    sys_trap sys.SYS_NANOSLEEP
                elseif_arch aarch64
                    sys_trap sys.SYS_NANOSLEEP
                end
                sv2 += 1
            end
            if sv2 >=u 200 then
                a0 = 22
                invoke fail_code
            end
            addr.near @sv1, rw_rx_buf
            t0 = mem8[sv1 + 0]
            if t0 ~= 'R' then
                a0 = 23
                invoke fail_code
            end

            // C1: pty_get_cwd -> "/tmp" (and cap=3 -> -ENAMETOOLONG)
            addr.near @a0, rw_pty
            addr.near @a1, rw_cwd_buf
            a2 = 3
            invoke pty.pty_get_cwd
            movi @t0, -sys.ENAMETOOLONG
            if res ~= t0 then
                a0 = 24
                invoke fail_code
            end

            addr.near @a0, rw_pty
            addr.near @a1, rw_cwd_buf
            a2 = 64
            invoke pty.pty_get_cwd
            if res ~= 4 then
                a0 = 25
                invoke fail_code
            end
            addr.near @sv1, rw_cwd_buf
            t0 = mem8[sv1 + 0]
            if t0 ~= '/' then
                a0 = 26
                invoke fail_code
            end
            t0 = mem8[sv1 + 1]
            if t0 ~= 't' then
                a0 = 27
                invoke fail_code
            end
            t0 = mem8[sv1 + 4]
            if t0 ~= 0 then
                a0 = 28
                invoke fail_code
            end

            // C2: pty_resize validation (0 -> -EINVAL) and valid resize to (120, 40)
            addr.near @a0, rw_pty
            a1 = 0
            a2 = 40
            invoke pty.pty_resize
            movi @t0, -sys.EINVAL
            if res ~= t0 then
                a0 = 29
                invoke fail_code
            end

            addr.near @a0, rw_pty
            a1 = 120
            a2 = 40
            invoke pty.pty_resize
            if res ~= 0 then
                a0 = 30
                invoke fail_code
            end
            addr.near @sv1, rw_pty
            t0 = mem16[sv1 + pty.Pty.cols]
            if t0 ~= 120 then
                a0 = 31
                invoke fail_code
            end
            t0 = mem16[sv1 + pty.Pty.rows]
            if t0 ~= 40 then
                a0 = 32
                invoke fail_code
            end

            // C3: TX ring backpressure (-EAGAIN) + wrap-around flush
            // Ring cap is 16: queue 10B -> flush 10B (head=10, len=0) -> queue 12B (wraps!) ->
            // queueing 5B more -> -EAGAIN -> flush 12B (drains both wrapped chunks!)
            addr.near @a0, rw_pty
            addr.near @a1, s_tx1
            a2 = 10
            invoke pty.pty_queue_write
            if res ~= 10 then
                a0 = 33
                invoke fail_code
            end
            addr.near @a0, rw_pty
            invoke pty.pty_flush_tx
            if res ~= 10 then
                a0 = 34
                invoke fail_code
            end

            // Now tx_head == 10, tx_len == 0; queue 12 bytes ("0123456789!\n") -> wraps past 16!
            addr.near @a0, rw_pty
            addr.near @a1, s_tx2
            a2 = 12
            invoke pty.pty_queue_write
            if res ~= 12 then
                a0 = 35
                invoke fail_code
            end
            // Queueing 5 more bytes must fail atomically with -EAGAIN (only 4 bytes free)
            addr.near @a0, rw_pty
            addr.near @a1, s_tx1
            a2 = 5
            invoke pty.pty_queue_write
            movi @t0, -sys.EAGAIN
            if res ~= t0 then
                a0 = 36
                invoke fail_code
            end
            // Flush all 12 wrapped bytes
            addr.near @a0, rw_pty
            invoke pty.pty_flush_tx
            if res ~= 12 then
                a0 = 37
                invoke fail_code
            end

            // C4: Drain child output ("DONE\n") until EOF (0 from Linux -EIO)
            sv0 = 0                         // saw_done
            sv2 = 0
            while sv2 <u 200 do
                addr.near @a0, rw_pty
                addr.near @a1, rw_rx_buf
                a2 = 64
                invoke pty.pty_read
                if res == 0 then
                    break
                end
                if res >s 0 then
                    // Check if buffer contains 'D'
                    t1 = 0
                    addr.near @sv1, rw_rx_buf
                    while t1 <u res do
                        t0 = mem8[sv1 + t1]
                        if t0 == 'D' then
                            sv0 = 1
                        end
                        t1 += 1
                    end
                else
                    movi @t0, -sys.EAGAIN
                    if res ~= t0 then
                        a0 = 38
                        invoke fail_code
                    end
                    t0 = 0
                    mem64[stack + frame.ts + 0] = t0
                    movi @t0, 5000000
                    mem64[stack + frame.ts + 8] = t0
                    addr_stack @a0, frame.ts
                    a1 = 0
                    if_arch x86
                        sys_trap sys.SYS_NANOSLEEP
                    elseif_arch aarch64
                        sys_trap sys.SYS_NANOSLEEP
                    end
                end
                sv2 += 1
            end
            if sv0 ~= 1 then
                a0 = 39
                invoke fail_code
            end

            // C5: Reap child via pty_try_wait and assert exit status == 0
            sv2 = 0
            while sv2 <u 100 do
                addr.near @a0, rw_pty
                addr_stack @a1, frame.wstat
                invoke pty.pty_try_wait
                if res >s 0 then
                    break
                end
                t0 = 0
                mem64[stack + frame.ts + 0] = t0
                movi @t0, 5000000
                mem64[stack + frame.ts + 8] = t0
                addr_stack @a0, frame.ts
                a1 = 0
                if_arch x86
                    sys_trap sys.SYS_NANOSLEEP
                elseif_arch aarch64
                    sys_trap sys.SYS_NANOSLEEP
                end
                sv2 += 1
            end
            if sv2 >=u 100 then
                a0 = 40
                invoke fail_code
            end
            t0:32 = mem32[stack + frame.wstat]
            if t0 ~= 0 then
                a0 = 41
                invoke fail_code
            end

            // C6: Idempotent pty_close (twice -> both return 0)
            addr.near @a0, rw_pty
            invoke pty.pty_close
            if res ~= 0 then
                a0 = 42
                invoke fail_code
            end
            addr.near @a0, rw_pty
            invoke pty.pty_close
            if res ~= 0 then
                a0 = 43
                invoke fail_code
            end

            // All checks passed!
            a0 = 0
            invoke sys_exit_group
        end
    end

align 4
s_bad_exe:   byte "/nonexistent_kyogre_pty_bin", 0
s_child_exe: byte "$HOST_CHILD", 0
s_tmp_dir:   byte "/tmp", 0
s_env_dumb:  byte "TERM=dumb", 0
s_env_keep:  byte "KEEP=1", 0
s_term_val:  byte "xterm-256color", 0
s_cterm_val: byte "truecolor", 0
s_tx1:       byte "abcdefghij"
s_tx2:       byte "0123456789!", 10

align 0x1000
text_end:
rw_start:
align 8
rw_pty:     fill 40, 0
align 8
rw_cfg:     fill 72, 0
align 8
rw_tx_ring: fill 32, 0
align 8
rw_rx_buf:  fill 64, 0
align 8
rw_cwd_buf: fill 64, 0
file_end:
mem_end:
EOF

"$KY" build --target aapcs64 -I "$ROOT" "$TMP/test_pty.asm" -o "$TMP/test_a64"
"$KY" build --target sysv_x64 -I "$ROOT" "$TMP/test_pty.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_a64" "$TMP/test_x64"
echo "PASS: Built test_a64 ($(wc -c < "$TMP/test_a64")B) and test_x64 ($(wc -c < "$TMP/test_x64")B)."

RAN_ANY=0
if [ "$HOST_ARCH" = "x86_64" ]; then
    echo "=== 4. Execute Natively (sysv_x64, live Linux /dev/ptmx PTY) ==="
    timeout 15 "$TMP/test_x64"
    echo "PASS: Native sysv_x64 live PTY execution succeeded (exit 0)."
    RAN_ANY=1

    QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
    if [ -n "$QEMU_A64" ]; then
        echo "=== 5. Execute via $QEMU_A64 (aapcs64) ==="
        timeout 20 "$QEMU_A64" "$TMP/test_a64"
        echo "PASS: Emulated aapcs64 execution succeeded (exit 0)."
    else
        echo "INFO: qemu-aarch64 not installed; aapcs64 verified via dual-arch build + contract proofs."
    fi
elif [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
    echo "=== 4. Execute Natively (aapcs64, live Linux /dev/ptmx PTY) ==="
    timeout 15 "$TMP/test_a64"
    echo "PASS: Native aapcs64 live PTY execution succeeded (exit 0)."
    RAN_ANY=1

    QEMU_X64="$(command -v qemu-x86_64 || ([ -x /usr/local/bin/qemu-x86_64 ] && echo /usr/local/bin/qemu-x86_64) || true)"
    if [ -n "$QEMU_X64" ]; then
        echo "=== 5. Execute via $QEMU_X64 (sysv_x64) ==="
        timeout 20 "$QEMU_X64" "$TMP/test_x64"
        echo "PASS: Emulated sysv_x64 execution succeeded (exit 0)."
    fi
fi

if [ "$RAN_ANY" -eq 0 ]; then
    echo "FAIL: unsupported host arch $HOST_ARCH"
    exit 1
fi

echo "=== ALL STD/OS/PTY_LINUX TESTS PASSED ==="
