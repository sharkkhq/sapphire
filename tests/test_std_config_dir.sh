#!/usr/bin/env bash
# tests/test_std_config_dir.sh — Cross-Platform config_dir & POSIX proc_find_on_path Suite
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/kyogre"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_std_config_dir.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import Guarantee Across All 5 Targets ==="
cat > "$TMP/imp_linux.asm" <<'EOF'
import "std/os/linux_proc.asm" as proc
import "std/os/config_dir.asm" as cfg
EOF
for t in sysv_x64 aapcs64; do
    "$KY" build --target "$t" -I "$ROOT" "$TMP/imp_linux.asm" -o "$TMP/imp_${t}.bin"
    test "$(wc -c < "$TMP/imp_${t}.bin")" -eq 0
done

cat > "$TMP/imp_darwin.asm" <<'EOF'
import "std/os/darwin_proc.asm" as dproc
import "std/os/config_dir.asm" as cfg
EOF
"$KY" build --target darwin_a64 -I "$ROOT" "$TMP/imp_darwin.asm" -o "$TMP/imp_darwin_a64.bin"
test "$(wc -c < "$TMP/imp_darwin_a64.bin")" -eq 0

cat > "$TMP/imp_win.asm" <<'EOF'
import "std/os/win32_proc.asm" as wproc
import "std/os/win32_fs.asm" as wfs
import "std/os/config_dir.asm" as cfg
EOF
for t in win64_x64 win64_a64; do
    "$KY" build --target "$t" -I "$ROOT" "$TMP/imp_win.asm" -o "$TMP/imp_${t}.bin"
    test "$(wc -c < "$TMP/imp_${t}.bin")" -eq 0
done
echo "PASS: 0-byte import verified on sysv_x64, aapcs64, darwin_a64, win64_x64, win64_a64."

echo "=== 2. Multi-Target Contract Verification (All 5 Targets) ==="
cat > "$TMP/chk_darwin.asm" <<'EOF'
org 0x100000000
import "std/os/darwin_proc.asm" as dproc
import "std/os/config_dir.asm" as cfg
emit dproc.text
emit cfg.text
EOF
"$KY" check --target darwin_a64 --contracts -I "$ROOT" "$TMP/chk_darwin.asm"

cat > "$TMP/chk_win.asm" <<'EOF'
if_arch x86
    bits 64
end
org 0x1000
import "std/os/win32_proc.asm" as wproc
import "std/os/win32_fs.asm" as wfs
import "std/os/config_dir.asm" as cfg
emit wproc.text
emit wfs.text
emit cfg.text
emit wproc.iat
emit wfs.iat
emit wproc.idt
emit wfs.idt
emit wproc.rdata
emit wfs.rdata
EOF
"$KY" check --target win64_x64,win64_a64 --contracts -I "$ROOT" "$TMP/chk_win.asm"
echo "PASS: darwin_a64, win64_x64, win64_a64 contracts PROVEN."

echo "=== 3. Prepare Filesystem Fixture for Live POSIX Tests ==="
mkdir -p "$TMP/bin_a/mytool" "$TMP/bin_b" "$TMP/cwd_dir" "$TMP/file_clash"
printf '#!/bin/sh\nexit 0\n' > "$TMP/bin_b/mytool"
chmod 755 "$TMP/bin_b/mytool"

printf 'not executable\n' > "$TMP/bin_a/noexec"
chmod 644 "$TMP/bin_a/noexec"
printf '#!/bin/sh\nexit 0\n' > "$TMP/bin_b/noexec"
chmod 755 "$TMP/bin_b/noexec"

printf '#!/bin/sh\nexit 0\n' > "$TMP/cwd_dir/cwd_tool"
chmod 755 "$TMP/cwd_dir/cwd_tool"

# Regular file sitting where a config dir will be ensured (must fail!)
printf 'i am a file\n' > "$TMP/file_clash/myapp"

echo "=== 4. Build Dual-Arch Behavioral Test Fixture (sysv_x64 & aapcs64) ==="
cat > "$TMP/test_cfg_path.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux_proc.asm" as proc
import "std/os/config_dir.asm" as cfg

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit proc.text
emit cfg.text

contract sys_exit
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

// streq(arg0=a, arg1=b) -> ret0=1 if equal else 0
contract streq
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.callee_saved_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 1024
    noreturn
end

align 4
sys_exit:
    do
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

fail_code:
    do
        tail_invoke sys_exit
    end

streq:
    do
        let a @ abi.arg0, b @ abi.arg1, idx @ abi.arg2
        let c1 @ abi.t0, c2 @ abi.t1, res @ abi.ret0
        idx = 0
        repeat
            c1 = mem8[a + idx]
            c2 = mem8[b + idx]
            if c1:32 ~= c2:32 then
                res = 0
                ret
            end
            if c1:32 == 0 then
                res = 1
                ret
            end
            idx += 1
        until idx <s 0
        res = 0
        ret
    end

_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let t0 @ abi.t0
        let len_s @ abi.s0, exp_len @ abi.s1

        frame save abi.lr, abi.s0, abi.s1, locals(buf: u8[512]), align 16

            // ================================================================
            // PART A: proc_find_on_path
            // ================================================================

            // A1. Skips directory bin_a/mytool and finds executable bin_b/mytool
            addr.near @a0, s_mytool
            addr.near @a1, env_path_ab
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke proc.proc_find_on_path
            len_s = res
            if len_s == 0 then
                a0 = 1
                invoke fail_code
            end
            addr_stack @a0, frame.buf
            addr.near @a1, exp_binb_mytool
            invoke streq
            if res ~= 1 then
                a0 = 2
                invoke fail_code
            end
            // Verify returned length matches strlen(exp_binb_mytool)
            addr.near @a0, exp_binb_mytool
            exp_len = 0
            t0 = mem8[a0]
            while t0 ~= 0 do
                exp_len += 1
                t0 = mem8[a0 + exp_len]
            end
            if len_s ~= exp_len then
                a0 = 3
                invoke fail_code
            end

            // A2. Skips non-executable regular file bin_a/noexec and finds bin_b/noexec
            addr.near @a0, s_noexec
            addr.near @a1, env_path_ab
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke proc.proc_find_on_path
            if res == 0 then
                a0 = 4
                invoke fail_code
            end
            addr_stack @a0, frame.buf
            addr.near @a1, exp_binb_noexec
            invoke streq
            if res ~= 1 then
                a0 = 5
                invoke fail_code
            end

            // A3. Trailing slash in PATH component does not produce double '//'
            addr.near @a0, s_mytool
            addr.near @a1, env_path_trail_slash
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke proc.proc_find_on_path
            if res == 0 then
                a0 = 6
                invoke fail_code
            end
            addr_stack @a0, frame.buf
            addr.near @a1, exp_binb_mytool
            invoke streq
            if res ~= 1 then
                a0 = 7
                invoke fail_code
            end

            // A4. Slash-containing executable path succeeds even with empty envp
            addr.near @a0, exp_binb_mytool
            addr.near @a1, env_empty
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke proc.proc_find_on_path
            if res ~= exp_len then
                a0 = 8
                invoke fail_code
            end
            addr_stack @a0, frame.buf
            addr.near @a1, exp_binb_mytool
            invoke streq
            if res ~= 1 then
                a0 = 9
                invoke fail_code
            end

            // A5. Slash-containing directory path is rejected (returns 0)
            addr.near @a0, s_dir_mytool
            addr.near @a1, env_path_ab
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke proc.proc_find_on_path
            if res ~= 0 then
                a0 = 10
                invoke fail_code
            end

            // A6. Missing binary returns 0 and clears dst_buf[0]
            addr.near @a0, s_missing_bin
            addr.near @a1, env_path_ab
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke proc.proc_find_on_path
            if res ~= 0 then
                a0 = 11
                invoke fail_code
            end
            t0 = mem8[stack + frame.buf]
            if t0 ~= 0 then
                a0 = 12
                invoke fail_code
            end

            // A7. Small cap (exact len without NUL, and cap=4, cap=1, cap=0) -> 0
            addr.near @a0, s_mytool
            addr.near @a1, env_path_ab
            addr_stack @a2, frame.buf
            a3 = exp_len
            invoke proc.proc_find_on_path
            if res ~= 0 then
                a0 = 13
                invoke fail_code
            end
            addr.near @a0, s_mytool
            addr.near @a1, env_path_ab
            addr_stack @a2, frame.buf
            a3 = 4
            invoke proc.proc_find_on_path
            if res ~= 0 then
                a0 = 14
                invoke fail_code
            end
            addr.near @a0, s_mytool
            addr.near @a1, env_path_ab
            addr_stack @a2, frame.buf
            a3 = 1
            invoke proc.proc_find_on_path
            if res ~= 0 then
                a0 = 15
                invoke fail_code
            end
            addr.near @a0, s_mytool
            addr.near @a1, env_path_ab
            addr_stack @a2, frame.buf
            a3 = 0
            invoke proc.proc_find_on_path
            if res ~= 0 then
                a0 = 16
                invoke fail_code
            end

            // A8. Empty PATH components (leading ':', trailing ':', middle '::') map to '.'
            addr.near @a0, s_cwd_dir
            if_arch x86
                sys_trap sys.SYS_CHDIR
            elseif_arch aarch64
                sys_trap sys.SYS_CHDIR
            end
            if res ~= 0 then
                a0 = 17
                invoke fail_code
            end

            // Leading ':'
            addr.near @a0, s_cwd_tool
            addr.near @a1, env_path_lead_colon
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke proc.proc_find_on_path
            if res ~= 10 then
                a0 = 18
                invoke fail_code
            end
            addr_stack @a0, frame.buf
            addr.near @a1, exp_dot_cwd_tool
            invoke streq
            if res ~= 1 then
                a0 = 19
                invoke fail_code
            end

            // Trailing ':'
            addr.near @a0, s_cwd_tool
            addr.near @a1, env_path_trail_colon
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke proc.proc_find_on_path
            if res ~= 10 then
                a0 = 20
                invoke fail_code
            end
            addr_stack @a0, frame.buf
            addr.near @a1, exp_dot_cwd_tool
            invoke streq
            if res ~= 1 then
                a0 = 21
                invoke fail_code
            end

            // Middle '::'
            addr.near @a0, s_cwd_tool
            addr.near @a1, env_path_mid_colon
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke proc.proc_find_on_path
            if res ~= 10 then
                a0 = 22
                invoke fail_code
            end
            addr_stack @a0, frame.buf
            addr.near @a1, exp_dot_cwd_tool
            invoke streq
            if res ~= 1 then
                a0 = 23
                invoke fail_code
            end

            // ================================================================
            // PART B: config_dir_resolve
            // ================================================================

            // B1. Absolute XDG_CONFIG_HOME overrides HOME
            addr.near @a0, s_app
            addr.near @a1, env_xdg_abs
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke cfg.config_dir_resolve
            len_s = res
            if len_s == 0 then
                a0 = 30
                invoke fail_code
            end
            addr_stack @a0, frame.buf
            addr.near @a1, exp_xdg_abs
            invoke streq
            if res ~= 1 then
                a0 = 31
                invoke fail_code
            end

            // B2. Lookup-only: config_dir_resolve MUST NOT create directory on disk
            movi @a0, sys.AT_FDCWD
            addr.near @a1, exp_xdg_abs
            a2 = 0
            if_arch x86
                xor r10d, r10d
                sys_trap sys.SYS_FACCESSAT
            elseif_arch aarch64
                mov @a3, 0
                sys_trap sys.SYS_FACCESSAT
            end
            if res == 0 then
                a0 = 32
                invoke fail_code
            end

            // B3. Relative XDG_CONFIG_HOME is IGNORED -> falls back to $HOME/.config/<app>
            addr.near @a0, s_app
            addr.near @a1, env_xdg_rel
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke cfg.config_dir_resolve
            if res == 0 then
                a0 = 33
                invoke fail_code
            end
            addr_stack @a0, frame.buf
            addr.near @a1, exp_home_cfg
            invoke streq
            if res ~= 1 then
                a0 = 34
                invoke fail_code
            end

            // B4. Empty XDG_CONFIG_HOME is IGNORED -> falls back to $HOME/.config/<app>
            addr.near @a0, s_app
            addr.near @a1, env_xdg_empty
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke cfg.config_dir_resolve
            if res == 0 then
                a0 = 35
                invoke fail_code
            end
            addr_stack @a0, frame.buf
            addr.near @a1, exp_home_cfg
            invoke streq
            if res ~= 1 then
                a0 = 36
                invoke fail_code
            end

            // B5. HOME-only fallback (no XDG_CONFIG_HOME)
            addr.near @a0, s_app
            addr.near @a1, env_home_only
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke cfg.config_dir_resolve
            if res == 0 then
                a0 = 37
                invoke fail_code
            end
            addr_stack @a0, frame.buf
            addr.near @a1, exp_home_cfg
            invoke streq
            if res ~= 1 then
                a0 = 38
                invoke fail_code
            end

            // B6. Missing both XDG_CONFIG_HOME and HOME -> 0
            addr.near @a0, s_app
            addr.near @a1, env_empty
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke cfg.config_dir_resolve
            if res ~= 0 then
                a0 = 39
                invoke fail_code
            end

            // B7. Invalid app_name values rejected: "", ".", "..", "../evil", "a/b", "a\\b"
            addr.near @a0, s_bad_empty
            addr.near @a1, env_xdg_abs
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke cfg.config_dir_resolve
            if res ~= 0 then
                a0 = 40
                invoke fail_code
            end
            addr.near @a0, s_bad_dot
            addr.near @a1, env_xdg_abs
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke cfg.config_dir_resolve
            if res ~= 0 then
                a0 = 41
                invoke fail_code
            end
            addr.near @a0, s_bad_dotdot
            addr.near @a1, env_xdg_abs
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke cfg.config_dir_resolve
            if res ~= 0 then
                a0 = 42
                invoke fail_code
            end
            addr.near @a0, s_bad_trav
            addr.near @a1, env_xdg_abs
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke cfg.config_dir_resolve
            if res ~= 0 then
                a0 = 43
                invoke fail_code
            end
            addr.near @a0, s_bad_slash
            addr.near @a1, env_xdg_abs
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke cfg.config_dir_resolve
            if res ~= 0 then
                a0 = 44
                invoke fail_code
            end
            addr.near @a0, s_bad_bslash
            addr.near @a1, env_xdg_abs
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke cfg.config_dir_resolve
            if res ~= 0 then
                a0 = 45
                invoke fail_code
            end

            // B8. Small cap rejected (exact len without NUL, and cap=4)
            addr.near @a0, s_app
            addr.near @a1, env_xdg_abs
            addr_stack @a2, frame.buf
            a3 = len_s
            invoke cfg.config_dir_resolve
            if res ~= 0 then
                a0 = 46
                invoke fail_code
            end
            addr.near @a0, s_app
            addr.near @a1, env_xdg_abs
            addr_stack @a2, frame.buf
            a3 = 4
            invoke cfg.config_dir_resolve
            if res ~= 0 then
                a0 = 47
                invoke fail_code
            end

            // ================================================================
            // PART C: config_dir_ensure (mkdir -p)
            // ================================================================

            // C1. Creates nested $HOME/.config/myapp when parents do not exist
            addr.near @a0, s_app
            addr.near @a1, env_home_only
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke cfg.config_dir_ensure
            len_s = res
            if len_s == 0 then
                a0 = 50
                invoke fail_code
            end
            addr_stack @a0, frame.buf
            addr.near @a1, exp_home_cfg
            invoke streq
            if res ~= 1 then
                a0 = 51
                invoke fail_code
            end
            movi @a0, sys.AT_FDCWD
            addr.near @a1, exp_home_cfg
            a2 = 0
            if_arch x86
                xor r10d, r10d
                sys_trap sys.SYS_FACCESSAT
            elseif_arch aarch64
                mov @a3, 0
                sys_trap sys.SYS_FACCESSAT
            end
            if res ~= 0 then
                a0 = 52
                invoke fail_code
            end

            // C2. Idempotent second call on existing directory succeeds with same len
            addr.near @a0, s_app
            addr.near @a1, env_home_only
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke cfg.config_dir_ensure
            if res ~= len_s then
                a0 = 53
                invoke fail_code
            end

            // C3. Fails (returns 0) when a regular file sits at target config dir path
            addr.near @a0, s_app
            addr.near @a1, env_xdg_clash
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke cfg.config_dir_ensure
            if res ~= 0 then
                a0 = 54
                invoke fail_code
            end

            // C4. Rejects invalid app_name in config_dir_ensure
            addr.near @a0, s_bad_trav
            addr.near @a1, env_xdg_abs
            addr_stack @a2, frame.buf
            movi @a3, 512
            invoke cfg.config_dir_ensure
            if res ~= 0 then
                a0 = 55
                invoke fail_code
            end

            // All checks passed!
            a0 = 0
            invoke sys_exit
        end
    end

s_mytool:        byte "mytool", 0
s_noexec:        byte "noexec", 0
s_cwd_tool:      byte "cwd_tool", 0
s_missing_bin:   byte "kyogre_no_such_binary_xyz", 0
exp_dot_cwd_tool: byte "./cwd_tool", 0
s_app:           byte "myapp", 0
s_bad_empty:     byte 0
s_bad_dot:       byte ".", 0
s_bad_dotdot:    byte "..", 0
s_bad_trav:      byte "../evil", 0
s_bad_slash:     byte "a/b", 0
s_bad_bslash:    byte "a", 92, "b", 0
EOF

cat >> "$TMP/test_cfg_path.asm" <<EOF
s_cwd_dir:       byte "$TMP/cwd_dir", 0
s_dir_mytool:    byte "$TMP/bin_a/mytool", 0
exp_binb_mytool: byte "$TMP/bin_b/mytool", 0
exp_binb_noexec: byte "$TMP/bin_b/noexec", 0
exp_xdg_abs:     byte "$TMP/xdg_abs/myapp", 0
exp_home_cfg:    byte "$TMP/new_home/.config/myapp", 0

e_path_ab:          byte "PATH=$TMP/bin_a:$TMP/bin_b", 0
e_path_trail_slash: byte "PATH=$TMP/bin_b/", 0
e_path_lead_colon:  byte "PATH=:$TMP/bin_a", 0
e_path_trail_colon: byte "PATH=$TMP/bin_a:", 0
e_path_mid_colon:   byte "PATH=$TMP/bin_a::$TMP/bin_b", 0

e_xdg_abs:   byte "XDG_CONFIG_HOME=$TMP/xdg_abs/", 0
e_xdg_rel:   byte "XDG_CONFIG_HOME=relative/xdg", 0
e_xdg_empty: byte "XDG_CONFIG_HOME=", 0
e_xdg_clash: byte "XDG_CONFIG_HOME=$TMP/file_clash", 0
e_home:      byte "HOME=$TMP/new_home/", 0

align 8
env_empty:            qword 0
env_path_ab:          qword e_path_ab, 0
env_path_trail_slash: qword e_path_trail_slash, 0
env_path_lead_colon:  qword e_path_lead_colon, 0
env_path_trail_colon: qword e_path_trail_colon, 0
env_path_mid_colon:   qword e_path_mid_colon, 0
env_xdg_abs:          qword e_xdg_abs, e_home, 0
env_xdg_rel:          qword e_xdg_rel, e_home, 0
env_xdg_empty:        qword e_xdg_empty, e_home, 0
env_home_only:        qword e_home, 0
env_xdg_clash:        qword e_xdg_clash, 0
EOF

cat >> "$TMP/test_cfg_path.asm" <<'EOF'
align 0x1000
text_end:
rw_start:
file_end:
mem_end:
EOF

echo "=== 5. Contract Check Behavioral Test Fixture (sysv_x64 & aapcs64) ==="
"$KY" check --target sysv_x64,aapcs64 --contracts -I "$ROOT" "$TMP/test_cfg_path.asm"

echo "=== 6. Build & Execute Live Behavioral Tests (sysv_x64 & aapcs64) ==="
"$KY" build --target sysv_x64 -I "$ROOT" "$TMP/test_cfg_path.asm" -o "$TMP/test_x64"
"$KY" build --target aapcs64  -I "$ROOT" "$TMP/test_cfg_path.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_x64" "$TMP/test_a64"

if [ "$HOST_ARCH" = "x86_64" ]; then
    rm -rf "$TMP/new_home" "$TMP/xdg_abs"
    "$TMP/test_x64"
    test -d "$TMP/new_home/.config/myapp"
    test ! -e "$TMP/xdg_abs"
    echo "PASS: Native sysv_x64 execution succeeded (exit 0) and verified on-disk directories."

    rm -rf "$TMP/new_home" "$TMP/xdg_abs"
    run_a64 "$TMP/test_a64"
    test -d "$TMP/new_home/.config/myapp"
    test ! -e "$TMP/xdg_abs"
    echo "PASS: Emulated aapcs64 execution succeeded (exit 0) and verified on-disk directories."
else
    rm -rf "$TMP/new_home" "$TMP/xdg_abs"
    "$TMP/test_a64"
    test -d "$TMP/new_home/.config/myapp"
    test ! -e "$TMP/xdg_abs"
    echo "PASS: Native aapcs64 execution succeeded (exit 0) and verified on-disk directories."

    QEMU_X64="$(command -v qemu-x86_64 || echo /usr/local/bin/qemu-x86_64)"
    rm -rf "$TMP/new_home" "$TMP/xdg_abs"
    "$QEMU_X64" "$TMP/test_x64"
    test -d "$TMP/new_home/.config/myapp"
    test ! -e "$TMP/xdg_abs"
    echo "PASS: Emulated sysv_x64 execution succeeded (exit 0) and verified on-disk directories."
fi

echo "=== ALL CONFIG_DIR & PATH LOOKUP TESTS PASSED ==="
