#!/usr/bin/env bash
# tests/test_std_os_dialog.sh — 6-ABI contract proof, zero-byte import, and dual-arch runtime suite
# for std/os/dialog.asm (native file open / save / folder dialogs).
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/sapphire"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_std_os_dialog.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import & Descriptor Layout Across All 6 ABIs ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/os/dialog.asm" as dlg

assert dlg.OK == 0
assert dlg.CANCELLED == 1
assert dlg.ERR_INVALID == -1
assert dlg.ERR_UNSUPPORTED == -2
assert dlg.ERR_BUFFER == -3
assert dlg.ERR_IO == -4
assert dlg.MODE_OPEN_FILE == 0
assert dlg.MODE_SAVE_FILE == 1
assert dlg.MODE_SELECT_FOLDER == 2
assert dlg.FLAG_MULTI == 1
assert dlg.FileDialogDesc.SIZE == 56
assert dlg.FileDialogDesc.ALIGN == 8
assert dlg.FileDialogDesc.mode == 0
assert dlg.FileDialogDesc.flags == 4
assert dlg.FileDialogDesc.title_z == 8
assert dlg.FileDialogDesc.default_path_z == 16
assert dlg.FileDialogDesc.filter_z == 24
assert dlg.FileDialogDesc.envp == 32
assert dlg.FileDialogDesc.out_buf == 40
assert dlg.FileDialogDesc.out_cap == 48
EOF

for tgt in sysv_x64 aapcs64 win64_x64 win64_a64 darwin_x64 darwin_a64; do
    "$KY" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
    sz=$(wc -c < "$TMP/imp_${tgt}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $tgt (expected 0)"
        exit 1
    fi
done
echo "PASS: std/os/dialog.asm emits 0 bytes on import across all 6 ABIs."

echo "=== 2. 6-ABI Standalone Proof (--check-unemitted --std-pin --pin-safe --lint --fmt) ==="
set +e
CHECK_OUT=$("$KY" check --target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 \
    --check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/std/os/dialog.asm" 2>&1)
CHECK_RC=$?
set -e
if [ "$CHECK_RC" -ne 0 ]; then
    printf '%s\n' "$CHECK_OUT"
    echo "FAIL: sapphire check exited with status $CHECK_RC"
    exit 1
fi
if printf '%s\n' "$CHECK_OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    printf '%s\n' "$CHECK_OUT"
    echo "FAIL: contract proof had VIOLATED or UNPROVEN entries"
    exit 1
fi
CLEAN_CNT=$(printf '%s\n' "$CHECK_OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)
if [ "$CLEAN_CNT" -ne 6 ]; then
    printf '%s\n' "$CHECK_OUT"
    echo "FAIL: expected 0 violated/0 unproven/0 findings on all 6 targets (got $CLEAN_CNT)"
    exit 1
fi
echo "PASS: All contracts in std/os/dialog.asm are PROVEN with 0 findings across all 6 ABIs."

echo "=== 3. Build Payloads on All 6 ABIs ==="
cat > "$TMP/pay_linux.asm" <<'EOF'
import "std/os/linux_proc.asm" as proc
import "std/os/dialog.asm" as dlg
org 0x400000
emit proc.text
emit dlg.text
EOF
for tgt in sysv_x64 aapcs64; do
    "$KY" build --target "$tgt" "$TMP/pay_linux.asm" -o "$TMP/pay_${tgt}.bin"
    test "$(wc -c < "$TMP/pay_${tgt}.bin")" -gt 0
done
cat > "$TMP/pay_darwin.asm" <<'EOF'
import "std/os/darwin_proc.asm" as proc
import "std/os/dialog.asm" as dlg
org 0x100000000
emit proc.text
emit dlg.text
EOF
for tgt in darwin_x64 darwin_a64; do
    "$KY" build --target "$tgt" "$TMP/pay_darwin.asm" -o "$TMP/pay_${tgt}.bin"
    test "$(wc -c < "$TMP/pay_${tgt}.bin")" -gt 0
done
cat > "$TMP/pay_win.asm" <<'EOF'
import "std/os/dialog.asm" as dlg
org 0x1000
emit dlg.text
emit dlg.iat
emit dlg.idt
emit dlg.rdata
EOF
for tgt in win64_x64 win64_a64; do
    "$KY" build --target "$tgt" "$TMP/pay_win.asm" -o "$TMP/pay_${tgt}.bin"
    test "$(wc -c < "$TMP/pay_${tgt}.bin")" -gt 0
done
echo "PASS: Built non-empty dialog payloads for all 6 ABIs."

echo "=== 4. Prepare Mock zenity + envp Fixtures ==="
mkdir -p "$TMP/mockbin" "$TMP/emptydir"
cat > "$TMP/mockbin/zenity" <<'EOF'
#!/bin/sh
saw_title=0
saw_file=0
saw_filter=0
saw_save=0
saw_dir=0
saw_multi=0
for arg in "$@"; do
    case "$arg" in
        --title=TestTitle) saw_title=1 ;;
        --filename=/tmp/start.png) saw_file=1 ;;
        --file-filter=*) saw_filter=1 ;;
        --save) saw_save=1 ;;
        --directory) saw_dir=1 ;;
        --multiple) saw_multi=1 ;;
    esac
done
if [ "${MOCK_CHECK:-0}" = "1" ]; then
    if [ "$saw_title" != "1" ] || [ "$saw_file" != "1" ] || [ "$saw_filter" != "1" ]; then
        exit 42
    fi
fi
if [ "${MOCK_CANCEL:-0}" = "1" ]; then
    exit 1
fi
if [ "$saw_dir" = "1" ]; then
    printf '/tmp/dir\n'
    exit 0
fi
if [ "$saw_save" = "1" ]; then
    printf '/tmp/save.txt\n'
    exit 0
fi
if [ "$saw_multi" = "1" ]; then
    printf '/tmp/a.png\n/tmp/b.png\n'
    exit 0
fi
printf '/tmp/open.txt\n'
EOF
chmod +x "$TMP/mockbin/zenity"

echo "=== 5. Dual-Arch Runtime Test (sysv_x64 & aapcs64) ==="
cat > "$TMP/test_dialog.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/str.hydro" as str
import "std/os/linux_proc.asm" as proc
import "std/os/dialog.asm" as dlg

org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit str.text
emit proc.text
emit dlg.text

contract sys_exit
    inputs    abi.arg0
    outputs   none
    clobbers  abi.ret0, abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

contract fail_code
    inputs    abi.arg0
    outputs   none
    clobbers  abi.ret0, abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.callee_saved_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 6144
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

_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, locals(raw_buf: u8[256], out_buf: u8[512], desc: dlg.FileDialogDesc, out_len: u64), align 16
            // ================================================================
            // A. parse_dialog_output pure helper checks
            // ================================================================
            // A1. Single path with trailing LF
            addr.near @a0, raw_single_lf
            movi @a1, raw_single_lf_end - raw_single_lf
            a2 = 0
            addr_stack @a3, frame.out_buf
            movi @a4, 512
            invoke dlg.parse_dialog_output
            if res ~= 11 then
                a0 = 10
                invoke fail_code
            end
            addr_stack @a0, frame.out_buf
            addr.near @a1, s_foo_bar
            invoke str.eq
            if res ~= 1 then
                a0 = 11
                invoke fail_code
            end

            // A2. CRLF trimming
            addr.near @a0, raw_x_ttf_crlf
            movi @a1, raw_x_ttf_crlf_end - raw_x_ttf_crlf
            a2 = 0
            addr_stack @a3, frame.out_buf
            movi @a4, 512
            invoke dlg.parse_dialog_output
            if res ~= 5 then
                a0 = 12
                invoke fail_code
            end
            addr_stack @a0, frame.out_buf
            addr.near @a1, s_x_ttf
            invoke str.eq
            if res ~= 1 then
                a0 = 13
                invoke fail_code
            end

            // A3. Empty / newline-only -> CANCELLED
            addr.near @a0, raw_only_crlf
            movi @a1, raw_only_crlf_end - raw_only_crlf
            a2 = 0
            addr_stack @a3, frame.out_buf
            movi @a4, 512
            invoke dlg.parse_dialog_output
            if res ~= dlg.CANCELLED then
                a0 = 14
                invoke fail_code
            end

            // A4. Multi-select CRLF/LF -> NUL-separated
            addr.near @a0, raw_multi
            movi @a1, raw_multi_end - raw_multi
            a2 = 1
            addr_stack @a3, frame.out_buf
            movi @a4, 512
            invoke dlg.parse_dialog_output
            if res ~= 11 then
                a0 = 15
                invoke fail_code
            end
            addr_stack @a0, frame.out_buf
            addr.near @a1, s_a_png
            invoke str.eq
            if res ~= 1 then
                a0 = 16
                invoke fail_code
            end
            addr_stack @t0, frame.out_buf
            a0 = t0
            a0 += 6
            addr.near @a1, s_b_png
            invoke str.eq
            if res ~= 1 then
                a0 = 17
                invoke fail_code
            end
            addr_stack @t0, frame.out_buf
            a0 = t0
            a0 += 5
            a1 = mem8[a0]
            if a1 ~= 0 then
                a0 = 18
                invoke fail_code
            end
            a0 = t0
            a0 += 11
            a1 = mem8[a0]
            if a1 ~= 0 then
                a0 = 19
                invoke fail_code
            end

            // A5. Overflow -> ERR_BUFFER
            addr.near @a0, raw_single_lf
            movi @a1, raw_single_lf_end - raw_single_lf
            a2 = 0
            addr_stack @a3, frame.out_buf
            a4 = 4
            invoke dlg.parse_dialog_output
            a5 = dlg.ERR_BUFFER
            if res ~= a5 then
                a0 = 20
                invoke fail_code
            end

            // A6. Null raw / tiny cap
            a0 = 0
            a1 = 0
            a2 = 0
            addr_stack @a3, frame.out_buf
            movi @a4, 512
            invoke dlg.parse_dialog_output
            a5 = dlg.ERR_INVALID
            if res ~= a5 then
                a0 = 21
                invoke fail_code
            end
            addr.near @a0, raw_single_lf
            movi @a1, raw_single_lf_end - raw_single_lf
            a2 = 0
            addr_stack @a3, frame.out_buf
            a4 = 1
            invoke dlg.parse_dialog_output
            a5 = dlg.ERR_BUFFER
            if res ~= a5 then
                a0 = 22
                invoke fail_code
            end

            // ================================================================
            // B. run_file_dialog validation checks
            // ================================================================
            // Prepare a valid descriptor in frame locals
            addr_stack @t0, frame.desc
            a0 = dlg.MODE_OPEN_FILE
            mem32[t0 + dlg.FileDialogDesc.mode] = a0:32
            a0 = 0
            mem32[t0 + dlg.FileDialogDesc.flags] = a0:32
            addr.near @a1, s_title
            mem64[t0 + dlg.FileDialogDesc.title_z] = a1
            addr.near @a1, s_default
            mem64[t0 + dlg.FileDialogDesc.default_path_z] = a1
            addr.near @a1, s_filter
            mem64[t0 + dlg.FileDialogDesc.filter_z] = a1
            addr.near @a1, envp_empty
            mem64[t0 + dlg.FileDialogDesc.envp] = a1
            addr_stack @a1, frame.out_buf
            mem64[t0 + dlg.FileDialogDesc.out_buf] = a1
            movi @a1, 512
            mem64[t0 + dlg.FileDialogDesc.out_cap] = a1

            // B1. desc == NULL -> ERR_INVALID and *out_len zeroed
            a0 = 0
            addr_stack @a1, frame.out_len
            invoke dlg.run_file_dialog
            a5 = dlg.ERR_INVALID
            if res ~= a5 then
                a0 = 30
                invoke fail_code
            end
            a0 = mem64[stack + frame.out_len]
            if a0 ~= 0 then
                a0 = 31
                invoke fail_code
            end

            // B2. out_buf == NULL -> ERR_INVALID
            addr_stack @t0, frame.desc
            a0 = 0
            mem64[t0 + dlg.FileDialogDesc.out_buf] = a0
            addr_stack @a0, frame.desc
            addr_stack @a1, frame.out_len
            invoke dlg.run_file_dialog
            a5 = dlg.ERR_INVALID
            if res ~= a5 then
                a0 = 32
                invoke fail_code
            end
            addr_stack @t0, frame.desc
            addr_stack @a1, frame.out_buf
            mem64[t0 + dlg.FileDialogDesc.out_buf] = a1

            // B3. out_cap < 2 -> ERR_INVALID
            a0 = 1
            mem64[t0 + dlg.FileDialogDesc.out_cap] = a0
            addr_stack @a0, frame.desc
            addr_stack @a1, frame.out_len
            invoke dlg.run_file_dialog
            a5 = dlg.ERR_INVALID
            if res ~= a5 then
                a0 = 33
                invoke fail_code
            end
            addr_stack @t0, frame.desc
            movi @a1, 512
            mem64[t0 + dlg.FileDialogDesc.out_cap] = a1

            // B4. invalid mode -> ERR_INVALID
            addr_stack @t0, frame.desc
            a0 = 3
            mem32[t0 + dlg.FileDialogDesc.mode] = a0:32
            addr_stack @a0, frame.desc
            addr_stack @a1, frame.out_len
            invoke dlg.run_file_dialog
            a5 = dlg.ERR_INVALID
            if res ~= a5 then
                a0 = 34
                invoke fail_code
            end

            // B5. missing binary (empty PATH) -> ERR_UNSUPPORTED
            addr_stack @t0, frame.desc
            a0 = dlg.MODE_OPEN_FILE
            mem32[t0 + dlg.FileDialogDesc.mode] = a0:32
            addr.near @a1, envp_empty
            mem64[t0 + dlg.FileDialogDesc.envp] = a1
            addr_stack @a0, frame.desc
            addr_stack @a1, frame.out_len
            invoke dlg.run_file_dialog
            a5 = dlg.ERR_UNSUPPORTED
            if res ~= a5 then
                a0 = 35
                invoke fail_code
            end

            // ================================================================
            // C. Live run_file_dialog with mock zenity on custom PATH
            // ================================================================
            // C1. MODE_OPEN_FILE
            addr_stack @t0, frame.desc
            a0 = dlg.MODE_OPEN_FILE
            mem32[t0 + dlg.FileDialogDesc.mode] = a0:32
            a0 = 0
            mem32[t0 + dlg.FileDialogDesc.flags] = a0:32
            addr.near @a1, envp_mock
            mem64[t0 + dlg.FileDialogDesc.envp] = a1
            addr_stack @a0, frame.desc
            addr_stack @a1, frame.out_len
            invoke dlg.run_file_dialog
            if res ~= dlg.OK then
                a0 = 40
                invoke fail_code
            end
            a0 = mem64[stack + frame.out_len]
            if a0 ~= 13 then
                a0 = 41
                invoke fail_code
            end
            addr_stack @a0, frame.out_buf
            addr.near @a1, s_tmp_open
            invoke str.eq
            if res ~= 1 then
                a0 = 42
                invoke fail_code
            end

            // C2. MODE_SAVE_FILE
            addr_stack @t0, frame.desc
            a0 = dlg.MODE_SAVE_FILE
            mem32[t0 + dlg.FileDialogDesc.mode] = a0:32
            addr_stack @a0, frame.desc
            addr_stack @a1, frame.out_len
            invoke dlg.run_file_dialog
            if res ~= dlg.OK then
                a0 = 43
                invoke fail_code
            end
            a0 = mem64[stack + frame.out_len]
            if a0 ~= 13 then
                a0 = 44
                invoke fail_code
            end
            addr_stack @a0, frame.out_buf
            addr.near @a1, s_tmp_save
            invoke str.eq
            if res ~= 1 then
                a0 = 45
                invoke fail_code
            end

            // C3. MODE_SELECT_FOLDER
            addr_stack @t0, frame.desc
            a0 = dlg.MODE_SELECT_FOLDER
            mem32[t0 + dlg.FileDialogDesc.mode] = a0:32
            addr_stack @a0, frame.desc
            addr_stack @a1, frame.out_len
            invoke dlg.run_file_dialog
            if res ~= dlg.OK then
                a0 = 46
                invoke fail_code
            end
            a0 = mem64[stack + frame.out_len]
            if a0 ~= 8 then
                a0 = 47
                invoke fail_code
            end
            addr_stack @a0, frame.out_buf
            addr.near @a1, s_tmp_dir
            invoke str.eq
            if res ~= 1 then
                a0 = 48
                invoke fail_code
            end

            // C4. MODE_OPEN_FILE | FLAG_MULTI
            addr_stack @t0, frame.desc
            a0 = dlg.MODE_OPEN_FILE
            mem32[t0 + dlg.FileDialogDesc.mode] = a0:32
            a0 = dlg.FLAG_MULTI
            mem32[t0 + dlg.FileDialogDesc.flags] = a0:32
            addr_stack @a0, frame.desc
            addr_stack @a1, frame.out_len
            invoke dlg.run_file_dialog
            if res ~= dlg.OK then
                a0 = 49
                invoke fail_code
            end
            a0 = mem64[stack + frame.out_len]
            if a0 ~= 21 then
                a0 = 50
                invoke fail_code
            end
            addr_stack @a0, frame.out_buf
            addr.near @a1, s_tmp_a
            invoke str.eq
            if res ~= 1 then
                a0 = 51
                invoke fail_code
            end
            addr_stack @a0, frame.out_buf
            a0 += 11
            addr.near @a1, s_tmp_b
            invoke str.eq
            if res ~= 1 then
                a0 = 52
                invoke fail_code
            end

            // C5. User cancel -> CANCELLED
            addr_stack @t0, frame.desc
            a0 = dlg.MODE_OPEN_FILE
            mem32[t0 + dlg.FileDialogDesc.mode] = a0:32
            a0 = 0
            mem32[t0 + dlg.FileDialogDesc.flags] = a0:32
            addr.near @a1, envp_cancel
            mem64[t0 + dlg.FileDialogDesc.envp] = a1
            addr_stack @a0, frame.desc
            addr_stack @a1, frame.out_len
            invoke dlg.run_file_dialog
            if res ~= dlg.CANCELLED then
                a0 = 53
                invoke fail_code
            end
            a0 = mem64[stack + frame.out_len]
            if a0 ~= 0 then
                a0 = 54
                invoke fail_code
            end

            a0 = 0
            invoke sys_exit
        end
    end

// ---- Strings & envp fixtures ----
s_title:      byte "TestTitle", 0
s_default:    byte "/tmp/start.png", 0
s_filter:     byte "*.png *.jpg", 0
s_foo_bar:    byte "foo/bar.png", 0
s_x_ttf:      byte "x.ttf", 0
s_a_png:      byte "a.png", 0
s_b_png:      byte "b.png", 0
s_tmp_open:   byte "/tmp/open.txt", 0
s_tmp_save:   byte "/tmp/save.txt", 0
s_tmp_dir:    byte "/tmp/dir", 0
s_tmp_a:      byte "/tmp/a.png", 0
s_tmp_b:      byte "/tmp/b.png", 0

raw_single_lf:      byte "foo/bar.png", 10
raw_single_lf_end:
raw_x_ttf_crlf:     byte "x.ttf", 13, 10
raw_x_ttf_crlf_end:
raw_only_crlf:      byte 13, 10, 10
raw_only_crlf_end:
raw_multi:          byte "a.png", 13, 10, "b.png", 10
raw_multi_end:

e_path_mock:    byte "PATH=__TMPDIR__/mockbin", 0
e_path_empty:   byte "PATH=__TMPDIR__/emptydir", 0
e_mock_check:   byte "MOCK_CHECK=1", 0
e_mock_cancel:  byte "MOCK_CANCEL=1", 0

align 8
envp_mock:   qword e_path_mock, e_mock_check, 0
envp_cancel: qword e_path_mock, e_mock_check, e_mock_cancel, 0
envp_empty:  qword e_path_empty, 0

align 0x1000
text_end:
rw_start:
out_buf_placeholder:
    fill 512, 0
file_end:
mem_end:
EOF

sed -i "s|__TMPDIR__|$TMP|g" "$TMP/test_dialog.asm"

# Fix up: out_buf is a frame local, no static rw needed; placeholder keeps rw page valid.
"$KY" build --target aapcs64 "$TMP/test_dialog.asm" -o "$TMP/test_a64"
"$KY" build --target sysv_x64 "$TMP/test_dialog.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_a64" "$TMP/test_x64"

echo "=== 6. Execute aapcs64 ==="
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 dialog runtime tests passed (exit 0)."

echo "=== 7. Execute sysv_x64 ==="
run_x64 "$TMP/test_x64"
echo "PASS: sysv_x64 dialog runtime tests passed (exit 0)."

echo "=== ALL TESTS PASSED ==="
