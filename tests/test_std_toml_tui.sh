#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

KY="./sapphire"
QEMU_X64="/usr/local/bin/qemu-x86_64"
if [ ! -x "$QEMU_X64" ]; then
    QEMU_X64="$(command -v qemu-x86_64 || true)"
fi

TMP="$(mktemp -d /tmp/opencode/test_toml_tui.XXXXXX 2>/dev/null || mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import Check & Layer 1 Freestanding Boundary ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/toml.hydro" as toml
import "std/tui/term.hydro" as term
EOF

for target in aapcs64 sysv_x64; do
    "$KY" build --target "$target" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz="$(wc -c < "$TMP/imp_${target}.bin")"
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: importing std/toml.hydro + std/tui/term.hydro emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done

for mod in std/toml.hydro std/tui/term.hydro; do
    if grep -rnE '(os/linux|abi/linux|sys_trap|syscall|\bsvc\b|^\s*pin\b|region\s+(data|bss))' "$mod"; then
        echo "FAIL: $mod violates Layer 1 freestanding boundary"
        exit 1
    fi
done
echo "PASS: 0 bytes on import (aapcs64 & sysv_x64) and Layer 1 freestanding boundary verified."

echo "=== 2. Dual-Target Contract Verification (sysv_x64, aapcs64) ==="
cat > "$TMP/check_both.asm" <<'EOF'
import "std/toml.hydro" as toml
import "std/tui/ansi.hydro" as ansi
import "std/tui/term.hydro" as term

org 0x400000
emit toml.text
emit ansi.text
emit term.text
EOF

CHECK_OUT="$("$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/check_both.asm")"
echo "$CHECK_OUT"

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
import "std/toml.hydro" as toml
import "std/tui/ansi.hydro" as ansi
import "std/tui/term.hydro" as term


org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit toml.text
emit ansi.text
emit term.text

// Helper: fail_exit(code: arg0) -> exit_group(code)
fail_exit:
    do
        let code @ abi.arg0
        if_arch aarch64
            sys_trap lsys.SYS_EXIT_GROUP
        elseif_arch x86
            sys_trap lsys.SYS_EXIT_GROUP
        end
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

// ---- TOML Test Fixtures ----
toml_doc:
    byte "# Leading comment", 13, 10
    byte 13, 10
    byte "[packages]", 13, 10
    byte "name = \"a\\\"b\\\\c\\nd\\re\\tf\" # inline comment", 10
    byte "lit = 'raw\\n\\t'", 10
    byte "[section.sub]", 10
    byte "pos = 123", 10
    byte "neg = -42", 10
    byte "hex = 0x1f", 10
    byte "under = 1_000", 10
    byte "flag_t = true", 10
    byte "flag_f = false", 10
toml_doc_end:

toml_bad_str:
    byte "[ok]", 10
    byte "bad = \"unterminated", 10
toml_bad_str_end:

toml_bad_brk:
    byte "# comment", 10
    byte "[broken", 10
toml_bad_brk_end:

toml_bad_trail:
    byte "a = 1", 10
    byte "b = true garbage", 10
toml_bad_trail_end:

toml_bad_esc:
    byte "a = 1", 10
    byte "esc = \"bad\\x\"", 10
toml_bad_esc_end:

exp_packages:    byte "packages"
exp_name:        byte "name"
exp_raw_str:     byte "a\\\"b\\\\c\\nd\\re\\tf"
exp_unesc_str:   byte "a\"b\\c", 10, "d", 13, "e", 9, "f"
exp_lit_key:     byte "lit"
exp_lit_val:     byte "raw\\n\\t"
exp_sec_sub:     byte "section.sub"

// ---- TUI Test Fixtures ----
str_hello:       byte "HELLO"
exp_diff_1cell:  byte 27, "[3;4HX"
exp_diff_5char:  byte 27, "[2;2HHELLO"
exp_diff_style:  byte 27, "[1;1H", 27, "[1m", 27, "[38;2;255;128;0m", 27, "[48;2;16;32;48mZ", 27, "[0m"

// ---- Key Input Fixtures ----
k_up:     byte 27, "[A"
k_down:   byte 27, "[B"
k_right:  byte 27, "[C"
k_left:   byte 27, "[D"
k_home:   byte 27, "[H"
k_end:    byte 27, "[F"
k_del:    byte 27, "[3~"
k_pgup:   byte 27, "[5~"
k_pgdn:   byte 27, "[6~"
k_esc:    byte 27
k_cr:     byte 13
k_lf:     byte 10
k_tab:    byte 9
k_bs7f:   byte 127
k_bs08:   byte 8
k_ctrlc:  byte 3
k_ascii:  byte "A"

align 4
_start:
if_arch x86
    and rsp, -16
end
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let p @ abi.s0, ev @ abi.s1, grid @ abi.s2, outbuf @ abi.s3, kev @ abi.s4
        let t0 @ abi.t0, t1 @ abi.t1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            addr.near @p, toml_parser_buf
            addr.near @ev, toml_event_buf
            addr.near @grid, term_grid_buf
            addr.near @outbuf, term_out_buf
            addr.near @kev, key_ev_buf

            // ================================================================
            // PART A: TOML Parser Tests
            // ================================================================
            a0 = p
            addr.near @a1, toml_doc
            addr.near @a2, toml_doc_end
            a2 -= a1
            invoke toml.init

            // 1. [packages] on line 3
            a0 = p
            a1 = ev
            invoke toml.next
            if r0 ~= toml.TOML_TABLE then
                a0 = 10
                invoke fail_exit
            end
            t0 = mem64[ev + toml.TomlEvent.line]
            if t0 ~= 3 then
                a0 = 11
                invoke fail_exit
            end
            t0 = mem64[ev + toml.TomlEvent.key_len]
            if t0 ~= 8 then
                a0 = 12
                invoke fail_exit
            end
            a0 = mem64[ev + toml.TomlEvent.key_ptr]
            addr.near @a1, exp_packages
            a2 = 8
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 13
                invoke fail_exit
            end

            // 2. name = "a\"b\\c\nd\re\tf" # inline comment (line 4)
            a0 = p
            a1 = ev
            invoke toml.next
            if r0 ~= toml.TOML_KV_STR then
                a0 = 14
                invoke fail_exit
            end
            t0 = mem64[ev + toml.TomlEvent.line]
            if t0 ~= 4 then
                a0 = 15
                invoke fail_exit
            end
            t0 = mem64[ev + toml.TomlEvent.val_len]
            if t0 ~= 16 then
                a0 = 16
                invoke fail_exit
            end
            a0 = mem64[ev + toml.TomlEvent.val_ptr]
            addr.near @a1, exp_raw_str
            a2 = 16
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 17
                invoke fail_exit
            end

            // Test toml.unescape on that basic string -> 11 bytes
            a0 = mem64[ev + toml.TomlEvent.val_ptr]
            a1 = mem64[ev + toml.TomlEvent.val_len]
            a2 = outbuf
            a3 = 64
            invoke toml.unescape
            if r1 ~= 1 then
                a0 = 18
                invoke fail_exit
            end
            if r0 ~= 11 then
                a0 = 19
                invoke fail_exit
            end
            a0 = outbuf
            addr.near @a1, exp_unesc_str
            a2 = 11
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 20
                invoke fail_exit
            end

            // toml.unescape cap too small (cap=10) -> ok=0
            a0 = mem64[ev + toml.TomlEvent.val_ptr]
            a1 = mem64[ev + toml.TomlEvent.val_len]
            a2 = outbuf
            a3 = 10
            invoke toml.unescape
            if r1 ~= 0 then
                a0 = 21
                invoke fail_exit
            end

            // 3. lit = 'raw\n\t' (line 5)
            a0 = p
            a1 = ev
            invoke toml.next
            if r0 ~= toml.TOML_KV_STR then
                a0 = 22
                invoke fail_exit
            end
            t0 = mem64[ev + toml.TomlEvent.val_len]
            if t0 ~= 7 then
                a0 = 23
                invoke fail_exit
            end
            a0 = mem64[ev + toml.TomlEvent.val_ptr]
            addr.near @a1, exp_lit_val
            a2 = 7
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 24
                invoke fail_exit
            end

            // 4. [section.sub] (line 6)
            a0 = p
            a1 = ev
            invoke toml.next
            if r0 ~= toml.TOML_TABLE then
                a0 = 25
                invoke fail_exit
            end
            t0 = mem64[ev + toml.TomlEvent.key_len]
            if t0 ~= 11 then
                a0 = 26
                invoke fail_exit
            end
            a0 = mem64[ev + toml.TomlEvent.key_ptr]
            addr.near @a1, exp_sec_sub
            a2 = 11
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 27
                invoke fail_exit
            end

            // 5. pos = 123
            a0 = p
            a1 = ev
            invoke toml.next
            if r0 ~= toml.TOML_KV_INT then
                a0 = 28
                invoke fail_exit
            end
            t0 = mem64[ev + toml.TomlEvent.int_val]
            if t0 ~= 123 then
                a0 = 29
                invoke fail_exit
            end

            // 6. neg = -42
            a0 = p
            a1 = ev
            invoke toml.next
            if r0 ~= toml.TOML_KV_INT then
                a0 = 30
                invoke fail_exit
            end
            t0 = mem64[ev + toml.TomlEvent.int_val]
            t1 = -42
            if t0 ~= t1 then
                a0 = 31
                invoke fail_exit
            end

            // 7. hex = 0x1f (31)
            a0 = p
            a1 = ev
            invoke toml.next
            if r0 ~= toml.TOML_KV_INT then
                a0 = 32
                invoke fail_exit
            end
            t0 = mem64[ev + toml.TomlEvent.int_val]
            if t0 ~= 31 then
                a0 = 33
                invoke fail_exit
            end

            // 8. under = 1_000 (1000)
            a0 = p
            a1 = ev
            invoke toml.next
            if r0 ~= toml.TOML_KV_INT then
                a0 = 34
                invoke fail_exit
            end
            t0 = mem64[ev + toml.TomlEvent.int_val]
            if t0 ~= 1000 then
                a0 = 35
                invoke fail_exit
            end

            // 9. flag_t = true
            a0 = p
            a1 = ev
            invoke toml.next
            if r0 ~= toml.TOML_KV_BOOL then
                a0 = 36
                invoke fail_exit
            end
            t0 = mem64[ev + toml.TomlEvent.int_val]
            if t0 ~= 1 then
                a0 = 37
                invoke fail_exit
            end

            // 10. flag_f = false
            a0 = p
            a1 = ev
            invoke toml.next
            if r0 ~= toml.TOML_KV_BOOL then
                a0 = 38
                invoke fail_exit
            end
            t0 = mem64[ev + toml.TomlEvent.int_val]
            if t0 ~= 0 then
                a0 = 39
                invoke fail_exit
            end

            // 11. TOML_EOF
            a0 = p
            a1 = ev
            invoke toml.next
            if r0 ~= toml.TOML_EOF then
                a0 = 40
                invoke fail_exit
            end

            // ---- TOML Malformed Error Tests (each must fail on line 2) ----
            // Err 1: unterminated string
            a0 = p
            addr.near @a1, toml_bad_str
            addr.near @a2, toml_bad_str_end
            a2 -= a1
            invoke toml.init
            a0 = p
            a1 = ev
            invoke toml.next
            if r0 ~= toml.TOML_TABLE then
                a0 = 41
                invoke fail_exit
            end
            a0 = p
            a1 = ev
            invoke toml.next
            t0 = toml.TOML_ERR
            if r0 ~= t0 then
                a0 = 42
                invoke fail_exit
            end
            t0 = mem64[ev + toml.TomlEvent.line]
            if t0 ~= 2 then
                a0 = 43
                invoke fail_exit
            end

            // Err 2: unterminated bracket
            a0 = p
            addr.near @a1, toml_bad_brk
            addr.near @a2, toml_bad_brk_end
            a2 -= a1
            invoke toml.init
            a0 = p
            a1 = ev
            invoke toml.next
            t0 = toml.TOML_ERR
            if r0 ~= t0 then
                a0 = 44
                invoke fail_exit
            end
            t0 = mem64[ev + toml.TomlEvent.line]
            if t0 ~= 2 then
                a0 = 45
                invoke fail_exit
            end

            // Err 3: trailing garbage
            a0 = p
            addr.near @a1, toml_bad_trail
            addr.near @a2, toml_bad_trail_end
            a2 -= a1
            invoke toml.init
            a0 = p
            a1 = ev
            invoke toml.next
            if r0 ~= toml.TOML_KV_INT then
                a0 = 46
                invoke fail_exit
            end
            a0 = p
            a1 = ev
            invoke toml.next
            t0 = toml.TOML_ERR
            if r0 ~= t0 then
                a0 = 47
                invoke fail_exit
            end
            t0 = mem64[ev + toml.TomlEvent.line]
            if t0 ~= 2 then
                a0 = 48
                invoke fail_exit
            end

            // Err 4: invalid escape
            a0 = p
            addr.near @a1, toml_bad_esc
            addr.near @a2, toml_bad_esc_end
            a2 -= a1
            invoke toml.init
            a0 = p
            a1 = ev
            invoke toml.next
            if r0 ~= toml.TOML_KV_INT then
                a0 = 49
                invoke fail_exit
            end
            a0 = p
            a1 = ev
            invoke toml.next
            t0 = toml.TOML_ERR
            if r0 ~= t0 then
                a0 = 50
                invoke fail_exit
            end
            t0 = mem64[ev + toml.TomlEvent.line]
            if t0 ~= 2 then
                a0 = 51
                invoke fail_exit
            end

            // ================================================================
            // PART B: Double-Buffered TUI Engine Tests
            // ================================================================
            // 1. term.init 8x4 grid
            a0 = grid
            addr.near @a1, front_cells
            addr.near @a2, back_cells
            a3 = 8
            a4 = 4
            invoke term.init
            if r0 ~= 1 then
                a0 = 60
                invoke fail_exit
            end

            // 2. Initial full redraw -> 4 rows * (6-byte cursor_to + 8 spaces) = 56 bytes
            a0 = grid
            a1 = outbuf
            a2 = 512
            invoke term.render_diff
            if r0 ~= 56 then
                a0 = 61
                invoke fail_exit
            end

            // 3. Identical second redraw -> MUST emit 0 bytes!
            a0 = grid
            a1 = outbuf
            a2 = 512
            invoke term.render_diff
            if r0 ~= 0 then
                a0 = 62
                invoke fail_exit
            end

            // 4. Single cell change at col=3, row=2 -> ESC[3;4HX (7 bytes)
            a0 = grid
            a1 = 3
            a2 = 2
            a3 = 88     // 'X'
            a4 = 0
            a5 = 0
            if_arch aarch64
                mov w6, 0
                bl term.set_cell
            elseif_arch x86
                sub rsp, 16
                mov qword [rsp], 0
                call term.set_cell
                add rsp, 16
            end

            a0 = grid
            a1 = outbuf
            a2 = 512
            invoke term.render_diff
            if r0 ~= 7 then
                a0 = 63
                invoke fail_exit
            end
            a0 = outbuf
            addr.near @a1, exp_diff_1cell
            a2 = 7
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 64
                invoke fail_exit
            end

            // 5. Identical redraw after single cell change -> 0 bytes
            a0 = grid
            a1 = outbuf
            a2 = 512
            invoke term.render_diff
            if r0 ~= 0 then
                a0 = 65
                invoke fail_exit
            end

            // 6. Contiguous 5-char change at col=1, row=1: "HELLO" -> ESC[2;2HHELLO (11 bytes, 1 cursor_to!)
            a0 = grid
            a1 = 1
            a2 = 1
            addr.near @a3, str_hello
            a4 = 5
            a5 = 0
            if_arch aarch64
                mov w6, 0
                mov w7, 0
                bl term.draw_string
            elseif_arch x86
                sub rsp, 16
                mov qword [rsp], 0
                mov qword [rsp + 8], 0
                call term.draw_string
                add rsp, 16
            end

            a0 = grid
            a1 = outbuf
            a2 = 512
            invoke term.render_diff
            if r0 ~= 11 then
                a0 = 66
                invoke fail_exit
            end
            a0 = outbuf
            addr.near @a1, exp_diff_5char
            a2 = 11
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 67
                invoke fail_exit
            end

            // 7. Styled cell at (0,0) with BOLD | FG_RGB(255,128,0) | BG_RGB(16,32,48)
            a0 = grid
            a1 = 0
            a2 = 0
            a3 = 90     // 'Z'
            movi @a4, 0x00FF8000
            movi @a5, 0x00102030
            if_arch aarch64
                mov w6, 7
                bl term.set_cell
            elseif_arch x86
                sub rsp, 16
                mov qword [rsp], 7
                call term.set_cell
                add rsp, 16
            end

            // First test ENOSPC when cap=10
            a0 = grid
            a1 = outbuf
            a2 = 10
            invoke term.render_diff
            t0 = term.TERM_ENOSPC
            if r0 ~= t0 then
                a0 = 68
                invoke fail_exit
            end

            // Now render with plenty of cap -> exact 48 bytes
            a0 = grid
            a1 = outbuf
            a2 = 512
            invoke term.render_diff
            if r0 ~= 48 then
                a0 = 69
                invoke fail_exit
            end
            a0 = outbuf
            addr.near @a1, exp_diff_style
            a2 = 48
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 70
                invoke fail_exit
            end

            // ================================================================
            // PART C: Key Parser Tests (term.parse_key)
            // ================================================================
            // UP
            addr.near @a0, k_up
            a1 = 3
            a2 = kev
            invoke term.parse_key
            if r0 ~= 1 then
                a0 = 80
                invoke fail_exit
            end
            t0:32 = mem32[kev + term.KeyEvent.kind]
            t1:32 = mem32[kev + term.KeyEvent.consumed]
            if t0 ~= term.KEY_UP then
                a0 = 81
                invoke fail_exit
            end
            if t1 ~= 3 then
                a0 = 82
                invoke fail_exit
            end

            // DOWN
            addr.near @a0, k_down
            a1 = 3
            a2 = kev
            invoke term.parse_key
            t0:32 = mem32[kev + term.KeyEvent.kind]
            if t0 ~= term.KEY_DOWN then
                a0 = 83
                invoke fail_exit
            end

            // RIGHT
            addr.near @a0, k_right
            a1 = 3
            a2 = kev
            invoke term.parse_key
            t0:32 = mem32[kev + term.KeyEvent.kind]
            if t0 ~= term.KEY_RIGHT then
                a0 = 84
                invoke fail_exit
            end

            // LEFT
            addr.near @a0, k_left
            a1 = 3
            a2 = kev
            invoke term.parse_key
            t0:32 = mem32[kev + term.KeyEvent.kind]
            if t0 ~= term.KEY_LEFT then
                a0 = 85
                invoke fail_exit
            end

            // HOME
            addr.near @a0, k_home
            a1 = 3
            a2 = kev
            invoke term.parse_key
            t0:32 = mem32[kev + term.KeyEvent.kind]
            if t0 ~= term.KEY_HOME then
                a0 = 86
                invoke fail_exit
            end

            // END
            addr.near @a0, k_end
            a1 = 3
            a2 = kev
            invoke term.parse_key
            t0:32 = mem32[kev + term.KeyEvent.kind]
            if t0 ~= term.KEY_END then
                a0 = 87
                invoke fail_exit
            end

            // DEL (ESC[3~)
            addr.near @a0, k_del
            a1 = 4
            a2 = kev
            invoke term.parse_key
            t0:32 = mem32[kev + term.KeyEvent.kind]
            t1:32 = mem32[kev + term.KeyEvent.consumed]
            if t0 ~= term.KEY_DEL then
                a0 = 88
                invoke fail_exit
            end
            if t1 ~= 4 then
                a0 = 89
                invoke fail_exit
            end

            // PGUP (ESC[5~)
            addr.near @a0, k_pgup
            a1 = 4
            a2 = kev
            invoke term.parse_key
            t0:32 = mem32[kev + term.KeyEvent.kind]
            t1:32 = mem32[kev + term.KeyEvent.consumed]
            if t0 ~= term.KEY_PGUP then
                a0 = 90
                invoke fail_exit
            end
            if t1 ~= 4 then
                a0 = 91
                invoke fail_exit
            end

            // PGDN (ESC[6~)
            addr.near @a0, k_pgdn
            a1 = 4
            a2 = kev
            invoke term.parse_key
            t0:32 = mem32[kev + term.KeyEvent.kind]
            t1:32 = mem32[kev + term.KeyEvent.consumed]
            if t0 ~= term.KEY_PGDN then
                a0 = 92
                invoke fail_exit
            end
            if t1 ~= 4 then
                a0 = 93
                invoke fail_exit
            end

            // Bare ESC
            addr.near @a0, k_esc
            a1 = 1
            a2 = kev
            invoke term.parse_key
            t0:32 = mem32[kev + term.KeyEvent.kind]
            if t0 ~= term.KEY_ESC then
                a0 = 94
                invoke fail_exit
            end

            // Enter (\r and \n)
            addr.near @a0, k_cr
            a1 = 1
            a2 = kev
            invoke term.parse_key
            t0:32 = mem32[kev + term.KeyEvent.kind]
            if t0 ~= term.KEY_ENTER then
                a0 = 95
                invoke fail_exit
            end
            addr.near @a0, k_lf
            a1 = 1
            a2 = kev
            invoke term.parse_key
            t0:32 = mem32[kev + term.KeyEvent.kind]
            if t0 ~= term.KEY_ENTER then
                a0 = 96
                invoke fail_exit
            end

            // Tab
            addr.near @a0, k_tab
            a1 = 1
            a2 = kev
            invoke term.parse_key
            t0:32 = mem32[kev + term.KeyEvent.kind]
            if t0 ~= term.KEY_TAB then
                a0 = 97
                invoke fail_exit
            end

            // Backspace (0x7f and 0x08)
            addr.near @a0, k_bs7f
            a1 = 1
            a2 = kev
            invoke term.parse_key
            t0:32 = mem32[kev + term.KeyEvent.kind]
            if t0 ~= term.KEY_BS then
                a0 = 98
                invoke fail_exit
            end
            addr.near @a0, k_bs08
            a1 = 1
            a2 = kev
            invoke term.parse_key
            t0:32 = mem32[kev + term.KeyEvent.kind]
            if t0 ~= term.KEY_BS then
                a0 = 99
                invoke fail_exit
            end

            // Ctrl-C (0x03 -> KEY_CTRL, code='c'=99)
            addr.near @a0, k_ctrlc
            a1 = 1
            a2 = kev
            invoke term.parse_key
            t0:32 = mem32[kev + term.KeyEvent.kind]
            t1:32 = mem32[kev + term.KeyEvent.code]
            if t0 ~= term.KEY_CTRL then
                a0 = 100
                invoke fail_exit
            end
            if t1 ~= 99 then
                a0 = 101
                invoke fail_exit
            end

            // Printable ASCII ('A' -> KEY_CHAR, code=65)
            addr.near @a0, k_ascii
            a1 = 1
            a2 = kev
            invoke term.parse_key
            t0:32 = mem32[kev + term.KeyEvent.kind]
            t1:32 = mem32[kev + term.KeyEvent.code]
            if t0 ~= term.KEY_CHAR then
                a0 = 102
                invoke fail_exit
            end
            if t1 ~= 65 then
                a0 = 103
                invoke fail_exit
            end

            // rgb_to_256 checks (black -> 16, white -> 231, mid-gray 0x808080 -> 243, red 0xFF0000 -> 196)
            a0 = 0
            invoke term.rgb_to_256
            if r0 ~= 16 then
                a0 = 104
                invoke fail_exit
            end
            movi @a0, 0x00FFFFFF
            invoke term.rgb_to_256
            if r0 ~= 231 then
                a0 = 105
                invoke fail_exit
            end
            movi @a0, 0x00808080
            invoke term.rgb_to_256
            if r0 ~= 243 then
                a0 = 106
                invoke fail_exit
            end
            movi @a0, 0x00FF0000
            invoke term.rgb_to_256
            if r0 ~= 196 then
                a0 = 107
                invoke fail_exit
            end

            // All tests passed! Exit 0
            a0 = 0
            invoke fail_exit
        end
    end

text_end:
align 4096
rw_start:
toml_parser_buf: fill 32, 0
toml_event_buf:  fill 56, 0
term_grid_buf:   fill 32, 0
key_ev_buf:      fill 16, 0
front_cells:     fill 512, 0
back_cells:      fill 512, 0
term_out_buf:    fill 512, 0
file_end:
mem_end:
EOF

# Build & run AArch64
"$KY" build --target aapcs64 "$TMP/driver.asm" -o "$TMP/driver_a64"
chmod +x "$TMP/driver_a64"
run_a64 "$TMP/driver_a64"
echo "PASS: aapcs64 runtime verification passed (exit 0)."

# Build & run SysV x86-64 via qemu-x86_64
"$KY" build --target sysv_x64 "$TMP/driver.asm" -o "$TMP/driver_x64"
chmod +x "$TMP/driver_x64"
if [ -z "$QEMU_X64" ]; then
    echo "FAIL: qemu-x86_64 not found for sysv_x64 runtime verification"
    exit 1
fi
"$QEMU_X64" "$TMP/driver_x64"
echo "PASS: sysv_x64 (qemu-x86_64) runtime verification passed (exit 0)."

echo "=== 4. std/tui/term_linux.asm Zero-Byte Import & Dual-Target Contracts ==="
cat > "$TMP/imp_tlin.asm" <<'EOF'
import "std/tui/term_linux.asm" as tlin
EOF
for target in aapcs64 sysv_x64; do
    "$KY" build --target "$target" "$TMP/imp_tlin.asm" -o "$TMP/imp_tlin_${target}.bin"
    sz="$(wc -c < "$TMP/imp_tlin_${target}.bin")"
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: importing std/tui/term_linux.asm emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done
cat > "$TMP/chk_tlin.asm" <<'EOF'
import "std/tui/term_linux.asm" as tlin
org 0x400000
emit tlin.rodata
emit tlin.text
emit tlin.data
EOF
TLIN_OUT="$("$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/chk_tlin.asm")"
TLIN_SUM="$(printf '%s\n' "$TLIN_OUT" | grep -c '^# check summary: [1-9][0-9]* proven, 0 violated, 0 unproven, 0 findings$' || true)"
if [ "$TLIN_SUM" -ne 2 ]; then
    echo "$TLIN_OUT"
    echo "FAIL: expected 2 clean contract summaries for std/tui/term_linux.asm, got $TLIN_SUM"
    exit 1
fi
echo "PASS: std/tui/term_linux.asm 0 bytes on import + 100% PROVEN contracts (sysv_x64 + aapcs64)."

echo "ALL TESTS PASSED: std/toml.hydro + std/tui/term.hydro + std/tui/term_linux.asm (aapcs64 + sysv_x64)"
