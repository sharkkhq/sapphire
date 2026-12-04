#!/usr/bin/env bash
# tests/test_std_win32_window.sh — Dual-Arch Win32 Windowing & WndProc Callback Suite
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/kyogre"
SEED="$ROOT/bootstrap/kyogre"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_std_win32_window.XXXXXX)"
WIN_TMP=""
cleanup() {
    rm -rf "$TMP"
    if [ -n "$WIN_TMP" ] && [ -d "$WIN_TMP" ]; then
        rm -rf "$WIN_TMP" 2>/dev/null || true
    fi
}
trap cleanup EXIT

echo "=== 1. Zero-Byte Import & 12/12 Dual-Arch Contract Verification ==="
cat > "$TMP/imp_wnd.asm" <<'EOF'
import "std/os/win32_window.asm" as wnd
EOF
for t in win64_a64 win64_x64; do
    "$KY" build --target "$t" "$TMP/imp_wnd.asm" -o "$TMP/imp_${t}.bin"
    "$SEED" build --target "$t" "$TMP/imp_wnd.asm" -o "$TMP/imp_${t}_s.bin"
    test "$(wc -c < "$TMP/imp_${t}.bin")" -eq 0
    test "$(wc -c < "$TMP/imp_${t}_s.bin")" -eq 0
done

cat > "$TMP/chk_wnd.asm" <<'EOF'
if_arch x86
    bits 64
end
org 0x1000
import "std/os/win32_window.asm" as wnd
emit wnd.text
emit wnd.iat
emit wnd.idt
emit wnd.rdata
EOF
"$KY" check --target win64_a64,win64_x64 --contracts "$TMP/chk_wnd.asm"
echo "PASS: 0-byte import & 12/12 contracts PROVEN on win64_a64 & win64_x64."

echo "=== 2. Build Dual-Arch Win32 Windowing Live Test Executable ==="
cat > "$TMP/win32_wnd_test.asm" <<'EOF'
if_arch x86
    bits 64
end
org 0

import "std/abi/pe64.asm" as pe
import "std/abi/win32.asm" as w32
import "std/pe64_exe.asm" as peexe
import "std/os/win32_io.asm" as wio
import "std/os/win32_window.asm" as wnd

emit peexe.headers(machine=pe.PE_HOST_MACHINE, entry=main_entry, text_start=text_start, text_end=text_end, rdata_start=rdata_start, rdata_end=rdata_end, data_start=data_start, data_vsize=0x2000, import_rva=idt_start, import_size=idt_end - idt_start, iat_rva=iat_start, iat_size=iat_end - iat_start)

text_start:
emit wio.text
emit wnd.text

if_arch aarch64
    align 4
    fail:
        b wio.exit_process

    align 4
    main_entry:
        frame save x29, x30, x19..x23, locals(con: wio.WinConsole, win: wnd.WinWindow, cw: u32, ch: u32) align 16
            add x19, sp, frame.con
            mov x0, x19
            bl wio.con_init

            bl wio.get_module_handle
            mov x1, x0
            add x20, sp, frame.win
            addr x21, g_input
            mov x0, x20
            addr x2, s_cls
            addr x3, s_title1
            mov w4, 640
            mov w5, 480
            mov w6, 0                       // hidden window
            mov x7, x21
            bl wnd.win_create
            mov x22, x0                     // hwnd
            cbnz x22, .ok1
            mov w0, 1
            bl fail
        .ok1:
            mov x0, x20
            add x1, sp, frame.cw
            add x2, sp, frame.ch
            bl wnd.win_get_client_size
            cmp x0, 1
            b.eq .ok2
            mov w0, 2
            bl fail
        .ok2:
            ldr w9, [sp, frame.cw]
            cmp w9, 640
            b.eq .ok3
            mov w0, 3
            bl fail
        .ok3:
            ldr w9, [sp, frame.ch]
            cmp w9, 480
            b.eq .ok4
            mov w0, 4
            bl fail
        .ok4:
            mov x0, x20
            addr x1, s_title2
            bl wnd.win_set_title
            cmp x0, 1
            b.eq .ok5
            mov w0, 5
            bl fail
        .ok5:
            mov x0, x22
            bl wnd.win_get_dc
            mov x23, x0
            cbnz x23, .ok6
            mov w0, 6
            bl fail
        .ok6:
            mov x0, x22
            mov x1, x23
            bl wnd.win_release_dc
            cmp w0, 1
            b.eq .ok7
            mov w0, 7
            bl fail
        .ok7:
            // Send WM_KEYDOWN(VK_SPACE) directly to WndProc callback
            mov x0, x22
            mov w1, w32.WM_KEYDOWN
            mov x2, w32.VK_SPACE
            mov x3, 0
            bl wnd.win_send_msg
            mov x0, x21
            mov w1, w32.VK_SPACE
            bl wnd.win_key_down
            cmp w0, 1
            b.eq .ok8
            mov w0, 8
            bl fail
        .ok8:
            mov x0, x22
            mov w1, w32.WM_KEYUP
            mov x2, w32.VK_SPACE
            mov x3, 0
            bl wnd.win_send_msg
            mov x0, x21
            mov w1, w32.VK_SPACE
            bl wnd.win_key_down
            cbz w0, .ok9
            mov w0, 9
            bl fail
        .ok9:
            // Mouse button + position
            mov x0, x22
            mov w1, w32.WM_LBUTTONDOWN
            mov x2, 0
            mov x3, 0
            bl wnd.win_send_msg
            mov x0, x22
            mov w1, w32.WM_MOUSEMOVE
            mov x2, 0
            movi x3, (120 << 16) | 85
            bl wnd.win_send_msg
            ldr w9, [x21, wnd.WinInput.mouse_buttons]
            cmp w9, 1
            b.eq .ok10
            mov w0, 10
            bl fail
        .ok10:
            ldr w9, [x21, wnd.WinInput.mouse_x]
            cmp w9, 85
            b.eq .ok11
            mov w0, 11
            bl fail
        .ok11:
            ldr w9, [x21, wnd.WinInput.mouse_y]
            cmp w9, 120
            b.eq .ok12
            mov w0, 12
            bl fail
        .ok12:
            mov x0, x20
            bl wnd.win_poll_events
            cmp w0, 1
            b.eq .ok13
            mov w0, 13
            bl fail
        .ok13:
            // Post VK_ESCAPE -> win_wait_events processes it & triggers quit
            mov x0, x22
            mov w1, w32.WM_KEYDOWN
            mov x2, w32.VK_ESCAPE
            mov x3, 0
            bl wnd.win_post_msg
            cmp x0, 1
            b.eq .ok14
            mov w0, 14
            bl fail
        .ok14:
            mov x0, x20
            bl wnd.win_wait_events
            cbz w0, .ok15
            mov w0, 15
            bl fail
        .ok15:
            mov x0, x20
            bl wnd.win_poll_events
            cbz w0, .ok16
            mov w0, 16
            bl fail
        .ok16:
            mov x0, x20
            bl wnd.win_destroy
            cmp x0, 1
            b.eq .ok17
            mov w0, 17
            bl fail
        .ok17:
            mov x0, x19
            addr x1, s_pass
            bl wio.con_puts
            mov w0, 0
            bl wio.exit_process
        end
        ret

elseif_arch x86_64
    align 16
    fail:
        sub rsp, 40
        call wio.exit_process

    align 16
    main_entry:
        frame save rbx, r12, r13, r14, outargs 64, locals(con: wio.WinConsole, win: wnd.WinWindow, cw: u32, ch: u32) align 16
            lea rbx, [rsp + frame.con]
            mov rcx, rbx
            call wio.con_init

            call wio.get_module_handle
            mov rdx, rax
            lea r12, [rsp + frame.win]
            lea r13, [rel g_input]
            mov rcx, r12
            lea r8,  [rel s_cls]
            lea r9,  [rel s_title1]
            mov dword [rsp + 32], 640
            mov dword [rsp + 40], 480
            mov dword [rsp + 48], 0
            mov [rsp + 56], r13
            call wnd.win_create
            mov r14, rax
            test r14, r14
            jnz .ok1
            mov ecx, 1
            call fail
        .ok1:
            mov rcx, r12
            lea rdx, [rsp + frame.cw]
            lea r8,  [rsp + frame.ch]
            call wnd.win_get_client_size
            cmp rax, 1
            je .ok2
            mov ecx, 2
            call fail
        .ok2:
            cmp dword [rsp + frame.cw], 640
            je .ok3
            mov ecx, 3
            call fail
        .ok3:
            cmp dword [rsp + frame.ch], 480
            je .ok4
            mov ecx, 4
            call fail
        .ok4:
            mov rcx, r12
            lea rdx, [rel s_title2]
            call wnd.win_set_title
            cmp rax, 1
            je .ok5
            mov ecx, 5
            call fail
        .ok5:
            mov rcx, r14
            call wnd.win_get_dc
            test rax, rax
            jnz .ok6
            mov ecx, 6
            call fail
        .ok6:
            mov rcx, r14
            mov rdx, rax
            call wnd.win_release_dc
            cmp eax, 1
            je .ok7
            mov ecx, 7
            call fail
        .ok7:
            mov rcx, r14
            mov edx, w32.WM_KEYDOWN
            mov r8d, w32.VK_SPACE
            xor r9d, r9d
            call wnd.win_send_msg
            mov rcx, r13
            mov edx, w32.VK_SPACE
            call wnd.win_key_down
            cmp eax, 1
            je .ok8
            mov ecx, 8
            call fail
        .ok8:
            mov rcx, r14
            mov edx, w32.WM_KEYUP
            mov r8d, w32.VK_SPACE
            xor r9d, r9d
            call wnd.win_send_msg
            mov rcx, r13
            mov edx, w32.VK_SPACE
            call wnd.win_key_down
            test eax, eax
            jz .ok9
            mov ecx, 9
            call fail
        .ok9:
            mov rcx, r14
            mov edx, w32.WM_LBUTTONDOWN
            xor r8d, r8d
            xor r9d, r9d
            call wnd.win_send_msg
            mov rcx, r14
            mov edx, w32.WM_MOUSEMOVE
            xor r8d, r8d
            mov r9d, (120 << 16) | 85
            call wnd.win_send_msg
            cmp dword [r13 + wnd.WinInput.mouse_buttons], 1
            je .ok10
            mov ecx, 10
            call fail
        .ok10:
            cmp dword [r13 + wnd.WinInput.mouse_x], 85
            je .ok11
            mov ecx, 11
            call fail
        .ok11:
            cmp dword [r13 + wnd.WinInput.mouse_y], 120
            je .ok12
            mov ecx, 12
            call fail
        .ok12:
            mov rcx, r12
            call wnd.win_poll_events
            cmp eax, 1
            je .ok13
            mov ecx, 13
            call fail
        .ok13:
            mov rcx, r14
            mov edx, w32.WM_KEYDOWN
            mov r8d, w32.VK_ESCAPE
            xor r9d, r9d
            call wnd.win_post_msg
            cmp rax, 1
            je .ok14
            mov ecx, 14
            call fail
        .ok14:
            mov rcx, r12
            call wnd.win_wait_events
            test eax, eax
            jz .ok15
            mov ecx, 15
            call fail
        .ok15:
            mov rcx, r12
            call wnd.win_poll_events
            test eax, eax
            jz .ok16
            mov ecx, 16
            call fail
        .ok16:
            mov rcx, r12
            call wnd.win_destroy
            cmp rax, 1
            je .ok17
            mov ecx, 17
            call fail
        .ok17:
            mov rcx, rbx
            lea rdx, [rel s_pass]
            call wio.con_puts
            xor ecx, ecx
            call wio.exit_process
        end
        ret
end
align 0x1000
text_end:

rdata_start:
iat_start:
emit wio.iat
emit wnd.iat
iat_end:

idt_start:
emit wio.idt
emit wnd.idt
fill 20, 0
idt_end:

emit wio.rdata
emit wnd.rdata

s_cls:    cstr "KyogreWin32TestCls"
s_title1: cstr "Kyogre Test"
s_title2: cstr "Kyogre Dual-Arch Window"
s_pass:   cstr "WIN32_WINDOW_OK\n"
align 0x1000
rdata_end:

data_start:
g_input:
    fill wnd.WIN_INPUT_SIZE, 0
align 0x200
EOF

for t in win64_a64 win64_x64; do
    "$KY" build --target "$t" "$TMP/win32_wnd_test.asm" -o "$TMP/wwnd_${t}.exe"
    "$SEED" build --target "$t" "$TMP/win32_wnd_test.asm" -o "$TMP/wwnd_${t}_s.exe"
    cmp "$TMP/wwnd_${t}.exe" "$TMP/wwnd_${t}_s.exe"
done
echo "PASS: Built win64_a64 & win64_x64 Window test EXEs (C17 vs selfhost byte-identical)."

echo "=== 3. Live Windows Native Execution (win64_a64 & win64_x64) ==="
win64_detect
if [ "$WIN64_A64_CAN_RUN" -eq 1 ] || [ "$WIN64_X64_CAN_RUN" -eq 1 ]; then
    WIN_TMP="$(win64_mktemp_dir kyogre_wwnd)"
    for t in win64_a64 win64_x64; do
        if [ "$t" = "win64_a64" ] && [ "$WIN64_A64_CAN_RUN" -ne 1 ]; then continue; fi
        if [ "$t" = "win64_x64" ] && [ "$WIN64_X64_CAN_RUN" -ne 1 ]; then continue; fi
        cp "$TMP/wwnd_${t}.exe" "$WIN_TMP/wwnd_${t}.exe"
        chmod +x "$WIN_TMP/wwnd_${t}.exe"
        OUT="$("$WIN_TMP/wwnd_${t}.exe" | tr -d '\r')"
        if [ "$OUT" != "WIN32_WINDOW_OK" ]; then
            echo "FAIL ($t): output='$OUT' (expected WIN32_WINDOW_OK)"
            exit 1
        fi
        echo "PASS: Live Windows $t — Window Create, ClientRect, DC, WndProc Callbacks, Input Pump & Destroy!"
    done
else
    echo "INFO: No WSL2 Windows interop detected; live Windows execution skipped."
fi

echo "ALL WIN32 WINDOW TESTS PASSED!"
