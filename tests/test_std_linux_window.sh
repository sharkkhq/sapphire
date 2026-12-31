#!/usr/bin/env bash
# tests/test_std_linux_window.sh — Dual-Arch Unified Linux Windowing (Wayland + X11) Verification Suite
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/sapphire"
QEMU_X64="${QEMU_X64:-$(command -v qemu-x86_64 || ([ -x /usr/local/bin/qemu-x86_64 ] && echo /usr/local/bin/qemu-x86_64) || true)}"
QEMU_A64="${QEMU_A64:-$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)}"

TMP="$(mktemp -d /tmp/opencode/test_std_linux_window.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== Stage 1: Import-Only 0-Byte Guarantee & Layout Assertions ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/abi/wayland.asm" as wl
import "std/os/linux_window.asm" as lwin
assert lwin.LinuxWindow.SIZE == 16496
assert wl.LinuxInput.SIZE == 288
EOF

for target in aapcs64 sysv_x64; do
    "$KY" build --target "$target" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done
echo "PASS: Import-only emits 0 bytes and layout asserts pass on aapcs64, sysv_x64."

echo "=== Stage 2: Dual-Arch Contract Verification (sysv_x64, aapcs64) ==="
cat > "$TMP/check_lwin.asm" <<'EOF'
org 0x400000

import "std/mem.hydro" as mem
import "std/os/linux.asm" as linux
import "std/os/wayland.asm" as wayland
import "std/os/x11.asm" as x11c
import "std/os/linux_window.asm" as lwin

emit mem.text
emit linux.text
emit linux.ipc
emit wayland.text
emit x11c.text
emit lwin.text
EOF

OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/check_lwin.asm" 2>&1)
if printf '%s\n' "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    printf '%s\n' "$OUT"
    echo "FAIL: sapphire check had VIOLATED or UNPROVEN on sysv_x64,aapcs64"
    exit 1
fi
SUMMARY_OK=$(printf '%s\n' "$OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)
if [ "$SUMMARY_OK" -ne 2 ]; then
    printf '%s\n' "$OUT"
    echo "FAIL: expected 0 violated, 0 unproven, 0 findings on BOTH targets in sysv_x64,aapcs64"
    exit 1
fi
echo "PASS: All contracts PROVEN (0 violated, 0 unproven, 0 findings) on sysv_x64, aapcs64."

echo "=== Stage 3: Build Dual-Arch Freestanding Protocol Test Binaries ==="
cat > "$TMP/lwin_proto_test.asm" <<'EOF'
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/abi/wayland.asm" as wl
import "std/mem.hydro" as mem
import "std/os/linux.asm" as linux
import "std/os/wayland.asm" as wayland
import "std/os/x11.asm" as x11c
import "std/os/linux_window.asm" as lwin

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit mem.text
emit linux.text
emit linux.ipc
emit wayland.text
emit x11c.text
emit lwin.text

s_wl_title:   byte "TestWL", 0
s_wl_appid:   byte "test.wl", 0
s_x11_title:  byte "TestX11", 0
s_x11_appid:  byte "test.x11", 0
s_km_expect:  byte "xkb_keymap{}", 0
s_disp99:     byte "99", 0
s_cookie_exp: byte 0xde, 0xad, 0xbe, 0xef, 0x01, 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef, 0xfe, 0xed, 0xfa, 0xce

if_arch x86_64

// Helper: exit with code in edi
die:
    call linux.exit

// Helper: pump until 1 event popped into g_ev (fails with code in ebx if >10 pumps)
wl_next_blocking:
    push rbx
    push r12
    mov ebx, edi                    // error code on failure
    mov r12d, 10
.lp:
    lea rdi, [rel g_win]
    lea rsi, [rel g_ev]
    call lwin.next_event
    test rax, rax
    jnz .ok
    lea rdi, [rel g_win]
    mov esi, 500
    call lwin.pump
    test rax, rax
    jnz .fail
    sub r12d, 1
    jnz .lp
.fail:
    mov edi, ebx
    call linux.exit
.ok:
    pop r12
    pop rbx
    ret

_start:
    // Initial Linux stack: [rsp]=argc, [rsp+8]=argv[0], [rsp+16]=argv[1], ..., NULL, envp[0]...
    mov r15, rsp
    mov rax, [r15]                  // argc
    cmp rax, 2
    jae .have_arg
    mov edi, 2
    call die
.have_arg:
    mov r14, [r15 + 16]             // argv[1]
    // Compute envp = r15 + (argc + 2) * 8
    lea r13, [rax + 2]
    shl r13, 3
    add r13, r15                    // r13 = envp
    and rsp, -16                    // 16-byte align stack

    movzx eax, byte [r14]
    cmp al, 'w'
    je test_wl
    cmp al, 'x'
    je test_x11
    cmp al, 'a'
    je test_xauth
    cmp al, 'd'
    je test_x11_size
    cmp al, 'p'
    je test_x11_size
    cmp al, 'n'
    je test_x11_size
    cmp al, 'e'
    je test_x11_size
    cmp al, 'b'
    je test_x11_size
    cmp al, 'f'
    je test_x11_size
    cmp al, 's'
    je test_x11_size
    cmp al, 'z'
    je test_x11_size
    cmp al, 'v'
    je test_x11_size
    cmp al, 'q'
    je test_x11_size
    cmp al, 'o'
    je test_x11_size
    cmp al, 'j'
    je test_x11_size
    mov edi, 3
    call die

// ---- Wayland Desktop Protocol Test ----
test_wl:
    lea rdi, [rel g_win]
    mov esi, wl.WIN_CFG_DESKTOP | wl.WIN_CFG_DEFERRED_ACK
    call lwin.set_config

    lea rdi, [rel g_win]
    lea rsi, [rel s_wl_appid]
    call lwin.set_app_id

    // win_open_fd(win, LINUX_WIN_WAYLAND, 3, 640, 480, "TestWL", &g_inp)
    lea r10, [rel g_inp]
    sub rsp, 8
    push r10
    lea rdi, [rel g_win]
    mov esi, lwin.LINUX_WIN_WAYLAND
    mov edx, 3
    mov ecx, 640
    mov r8d, 480
    lea r9, [rel s_wl_title]
    call lwin.open_fd
    add rsp, 16
    test rax, rax
    jz .wl_opened
    mov edi, 10
    call die
.wl_opened:
    // Verify win_fd == 3, win_has_blur == 1, width == 640, height == 480
    lea rdi, [rel g_win]
    call lwin.fd
    cmp eax, 3
    je .wl_fd_ok
    mov edi, 11
    call die
.wl_fd_ok:
    lea rdi, [rel g_win]
    call lwin.has_blur
    cmp eax, 1
    je .wl_blur_ok
    mov edi, 12
    call die
.wl_blur_ok:
    cmp dword [rel g_win + lwin.LinuxWindow.width], 640
    jne .wl_dim_bad
    cmp dword [rel g_win + lwin.LinuxWindow.height], 480
    je .wl_dim_ok
.wl_dim_bad:
    mov edi, 13
    call die
.wl_dim_ok:
    // Drain initial configure event from open_fd if any
    lea rdi, [rel g_win]
    lea rsi, [rel g_ev]
    call lwin.next_event

    // Pump for deferred configure (800x600, [ACTIVATED, MAXIMIZED], serial=42)
    mov edi, 14
    call wl_next_blocking
    cmp dword [rel g_ev + wl.InputEvent.type], wl.WIN_EV_CONFIGURE
    jne .wl_cfg_bad
    cmp dword [rel g_ev + wl.InputEvent.val], 800
    jne .wl_cfg_bad
    cmp dword [rel g_ev + wl.InputEvent.aux], 600
    je .wl_cfg_ok
.wl_cfg_bad:
    mov edi, 15
    call die
.wl_cfg_ok:
    lea rdi, [rel g_win]
    call lwin.state
    mov ecx, wl.WIN_STATE_ACTIVATED | wl.WIN_STATE_MAXIMIZED | wl.WIN_STATE_ALPHA | wl.WIN_STATE_CSD | wl.WIN_STATE_BLUR
    and eax, ecx
    cmp eax, ecx
    je .wl_st_ok
    mov edi, 16
    call die
.wl_st_ok:
    // Trigger deferred ack_configure(42)
    lea rdi, [rel g_win]
    mov esi, wl.WIN_OP_ACK_CONFIGURE
    xor edx, edx
    xor ecx, ecx
    call lwin.op
    test rax, rax
    jz .wl_ack_ok
    mov edi, 17
    call die
.wl_ack_ok:
    // Pump for seat capabilities -> sends get_keyboard, get_pointer, cursor_shape.get_pointer
    // Then mock sends keymap+memfd, repeat_info, modifiers, key(ESC), enter(77), motion, button(88), axis
    // 1. WIN_EV_KEYMAP (code=1, val=12)
    mov edi, 20
    call wl_next_blocking
    cmp dword [rel g_ev + wl.InputEvent.type], wl.WIN_EV_KEYMAP
    jne .wl_ev_bad
    cmp dword [rel g_ev + wl.InputEvent.val], 12
    jne .wl_ev_bad

    // 2. WIN_EV_REPEAT_INFO (val=25, aux=400)
    mov edi, 21
    call wl_next_blocking
    cmp dword [rel g_ev + wl.InputEvent.type], wl.WIN_EV_REPEAT_INFO
    jne .wl_ev_bad
    cmp dword [rel g_ev + wl.InputEvent.val], 25
    jne .wl_ev_bad
    cmp dword [rel g_ev + wl.InputEvent.aux], 400
    jne .wl_ev_bad

    // 3. WIN_EV_MODIFIERS (mods=4)
    mov edi, 22
    call wl_next_blocking
    cmp dword [rel g_ev + wl.InputEvent.type], wl.WIN_EV_MODIFIERS
    jne .wl_ev_bad
    cmp dword [rel g_ev + wl.InputEvent.mods], 4
    jne .wl_ev_bad

    // 4. WIN_EV_KEY (ESC=1, down=1, mods=4, quit_req==0!)
    mov edi, 23
    call wl_next_blocking
    cmp dword [rel g_ev + wl.InputEvent.type], wl.WIN_EV_KEY
    jne .wl_ev_bad
    cmp dword [rel g_ev + wl.InputEvent.code], wl.LINUX_KEY_ESC
    jne .wl_ev_bad
    cmp dword [rel g_ev + wl.InputEvent.val], 1
    jne .wl_ev_bad
    cmp dword [rel g_ev + wl.InputEvent.mods], 4
    jne .wl_ev_bad
    cmp dword [rel g_inp + wl.LinuxInput.quit_req], 0
    jne .wl_ev_bad

    // 5. WIN_EV_ENTER (serial=77)
    mov edi, 24
    call wl_next_blocking
    cmp dword [rel g_ev + wl.InputEvent.type], wl.WIN_EV_ENTER
    jne .wl_ev_bad
    cmp dword [rel g_ev + wl.InputEvent.time], 77
    jne .wl_ev_bad

    // 6. WIN_EV_MOTION (x=120, y=220)
    mov edi, 25
    call wl_next_blocking
    cmp dword [rel g_ev + wl.InputEvent.type], wl.WIN_EV_MOTION
    jne .wl_ev_bad
    cmp dword [rel g_ev + wl.InputEvent.val], 120
    jne .wl_ev_bad
    cmp dword [rel g_ev + wl.InputEvent.aux], 220
    jne .wl_ev_bad

    // 7. WIN_EV_BUTTON (LMB=1, down=1)
    mov edi, 26
    call wl_next_blocking
    cmp dword [rel g_ev + wl.InputEvent.type], wl.WIN_EV_BUTTON
    jne .wl_ev_bad
    cmp dword [rel g_ev + wl.InputEvent.code], 1
    jne .wl_ev_bad
    cmp dword [rel g_ev + wl.InputEvent.val], 1
    jne .wl_ev_bad

    // 8. WIN_EV_SCROLL (vert=0, val=256)
    mov edi, 27
    call wl_next_blocking
    cmp dword [rel g_ev + wl.InputEvent.type], wl.WIN_EV_SCROLL
    jne .wl_ev_bad
    cmp dword [rel g_ev + wl.InputEvent.code], 0
    jne .wl_ev_bad
    cmp dword [rel g_ev + wl.InputEvent.val], 256
    je .wl_ev_ok
.wl_ev_bad:
    mov edi, 28
    call die
.wl_ev_ok:
    // Verify win_take_keymap_fd returns valid fd with FD_CLOEXEC and "xkb_keymap{}"
    lea rdi, [rel g_win]
    lea rsi, [rel g_km_sz]
    call lwin.take_keymap_fd
    cmp eax, 0
    jl .wl_km_bad
    mov r12d, eax                   // km_fd
    cmp dword [rel g_km_sz], 12
    jne .wl_km_bad
    // Check FD_CLOEXEC via fcntl(km_fd, F_GETFD, 0)
    mov eax, sys.SYS_FCNTL
    mov edi, r12d
    mov esi, sys.F_GETFD
    xor edx, edx
    syscall
    test eax, sys.FD_CLOEXEC
    jz .wl_km_bad
    // Read 12 bytes
    mov edi, r12d
    lea rsi, [rel g_km_buf]
    mov edx, 12
    call linux.read
    cmp rax, 12
    jne .wl_km_bad
    lea rdi, [rel g_km_buf]
    lea rsi, [rel s_km_expect]
    mov edx, 12
    call mem.eq
    test rax, rax
    jz .wl_km_bad
    mov edi, r12d
    call linux.close
    // Second take_keymap_fd must return -1
    lea rdi, [rel g_win]
    xor esi, esi
    call lwin.take_keymap_fd
    cmp eax, -1
    je .wl_km_ok
.wl_km_bad:
    mov edi, 29
    call die
.wl_km_ok:
    // Test win_op: MOVE, RESIZE, MINIMIZE, MAXIMIZE, SET_CURSOR, SET_BLUR(0)
    lea rdi, [rel g_win]
    mov esi, wl.WIN_OP_MOVE
    xor edx, edx
    xor ecx, ecx
    call lwin.op
    test rax, rax
    jnz .wl_op_bad

    lea rdi, [rel g_win]
    mov esi, wl.WIN_OP_RESIZE
    mov edx, wl.XDG_TOPLEVEL_RESIZE_EDGE_BOTTOM_RIGHT
    xor ecx, ecx
    call lwin.op
    test rax, rax
    jnz .wl_op_bad

    lea rdi, [rel g_win]
    mov esi, wl.WIN_OP_MINIMIZE
    xor edx, edx
    xor ecx, ecx
    call lwin.op
    test rax, rax
    jnz .wl_op_bad

    lea rdi, [rel g_win]
    mov esi, wl.WIN_OP_MAXIMIZE
    mov edx, 1
    xor ecx, ecx
    call lwin.op
    test rax, rax
    jnz .wl_op_bad

    lea rdi, [rel g_win]
    mov esi, wl.WIN_OP_SET_CURSOR
    mov edx, wl.WP_CURSOR_SHAPE_POINTER
    xor ecx, ecx
    call lwin.op
    test rax, rax
    jnz .wl_op_bad

    lea rdi, [rel g_win]
    mov esi, wl.WIN_OP_SET_BLUR
    xor edx, edx
    xor ecx, ecx
    call lwin.op
    test rax, rax
    jz .wl_op_ok
.wl_op_bad:
    mov edi, 30
    call die
.wl_op_ok:
    // Triple-buffer rotation: present(buf1), present(buf2), pump for release(buf0), present(buf0)
    lea rdi, [rel g_win]
    lea rsi, [rel g_pixels]
    call lwin.present_argb32
    test rax, rax
    jnz .wl_pres_bad
    lea rdi, [rel g_win]
    lea rsi, [rel g_pixels]
    call lwin.present_argb32
    test rax, rax
    jnz .wl_pres_bad
    // Wait for wl_buffer.release(buf0)
    lea rdi, [rel g_win]
    mov esi, 500
    call lwin.pump
    test rax, rax
    jnz .wl_pres_bad
    // Present again -> must reuse buf0!
    lea rdi, [rel g_win]
    lea rsi, [rel g_pixels]
    call lwin.present_argb32
    test rax, rax
    jz .wl_pres_ok
.wl_pres_bad:
    mov edi, 31
    call die
.wl_pres_ok:
    // Seat hot-plug: verify ESC key is currently down, pump capabilities(0), verify key_down cleared
    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_ESC
    call lwin.key_down
    cmp eax, 1
    jne .wl_hp_bad

    lea rdi, [rel g_win]
    mov esi, 500
    call lwin.pump
    test rax, rax
    jnz .wl_hp_bad

    lea rdi, [rel g_inp]
    mov esi, wl.LINUX_KEY_ESC
    call lwin.key_down
    test eax, eax
    jnz .wl_hp_bad

    // Pump for capabilities(POINTER|KEYBOARD) rebind
    lea rdi, [rel g_win]
    mov esi, 500
    call lwin.pump
    test rax, rax
    jz .wl_hp_ok
.wl_hp_bad:
    mov edi, 32
    call die
.wl_hp_ok:
    lea rdi, [rel g_win]
    call lwin.close
    xor edi, edi
    call die

// ---- X11 Desktop Protocol Test ----
test_x11:
    lea rdi, [rel g_win]
    mov esi, wl.WIN_CFG_DESKTOP
    call lwin.set_config

    lea rdi, [rel g_win]
    lea rsi, [rel s_x11_appid]
    call lwin.set_app_id

    lea r10, [rel g_inp]
    sub rsp, 8
    push r10
    lea rdi, [rel g_win]
    mov esi, lwin.LINUX_WIN_X11
    mov edx, 3
    mov ecx, 320
    mov r8d, 240
    lea r9, [rel s_x11_title]
    call lwin.open_fd
    add rsp, 16
    test rax, rax
    jz .x11_opened
    mov edi, 40
    call die
.x11_opened:
    lea rdi, [rel g_win]
    call lwin.fd
    cmp eax, 3
    jne .x11_meta_bad
    lea rdi, [rel g_win]
    call lwin.has_blur
    cmp eax, 1
    jne .x11_meta_bad
    lea rdi, [rel g_win]
    xor esi, esi
    call lwin.take_keymap_fd
    cmp eax, -1
    jne .x11_meta_bad
    lea rdi, [rel g_win]
    call lwin.state
    mov ecx, wl.WIN_STATE_ALPHA | wl.WIN_STATE_CSD | wl.WIN_STATE_BLUR
    and eax, ecx
    cmp eax, ecx
    je .x11_meta_ok
.x11_meta_bad:
    mov edi, 41
    call die
.x11_meta_ok:
    // Pump 4 events: FocusIn, Expose, KeyPress(ESC+8, mods=4), ButtonPress(4) + ButtonRelease(4)
    mov edi, 42
    call wl_next_blocking
    cmp dword [rel g_ev + wl.InputEvent.type], wl.WIN_EV_FOCUS
    jne .x11_ev_bad
    cmp dword [rel g_ev + wl.InputEvent.val], 1
    jne .x11_ev_bad

    mov edi, 43
    call wl_next_blocking
    cmp dword [rel g_ev + wl.InputEvent.type], wl.WIN_EV_EXPOSE
    jne .x11_ev_bad
    cmp dword [rel g_ev + wl.InputEvent.val], 320
    jne .x11_ev_bad
    cmp dword [rel g_ev + wl.InputEvent.aux], 240
    jne .x11_ev_bad

    mov edi, 44
    call wl_next_blocking
    cmp dword [rel g_ev + wl.InputEvent.type], wl.WIN_EV_KEY
    jne .x11_ev_bad
    cmp dword [rel g_ev + wl.InputEvent.code], wl.LINUX_KEY_ESC
    jne .x11_ev_bad
    cmp dword [rel g_ev + wl.InputEvent.mods], 4
    jne .x11_ev_bad
    cmp dword [rel g_inp + wl.LinuxInput.quit_req], 0
    jne .x11_ev_bad

    mov edi, 45
    call wl_next_blocking
    cmp dword [rel g_ev + wl.InputEvent.type], wl.WIN_EV_SCROLL
    jne .x11_ev_bad
    cmp dword [rel g_ev + wl.InputEvent.code], 0
    jne .x11_ev_bad
    cmp dword [rel g_ev + wl.InputEvent.val], -120
    jne .x11_ev_bad

    // Ensure ButtonRelease(4) did NOT enqueue a duplicate scroll event
    lea rdi, [rel g_win]
    mov esi, 20
    call lwin.pump
    lea rdi, [rel g_win]
    lea rsi, [rel g_ev]
    call lwin.next_event
    test rax, rax
    jz .x11_ev_ok
.x11_ev_bad:
    mov edi, 46
    call die
.x11_ev_ok:
    // win_op: MOVE, MINIMIZE, MAXIMIZE, SET_BLUR(0)
    lea rdi, [rel g_win]
    mov esi, wl.WIN_OP_MOVE
    xor edx, edx
    xor ecx, ecx
    call lwin.op
    test rax, rax
    jnz .x11_op_bad

    lea rdi, [rel g_win]
    mov esi, wl.WIN_OP_MINIMIZE
    xor edx, edx
    xor ecx, ecx
    call lwin.op
    test rax, rax
    jnz .x11_op_bad

    lea rdi, [rel g_win]
    mov esi, wl.WIN_OP_MAXIMIZE
    mov edx, 1
    xor ecx, ecx
    call lwin.op
    test rax, rax
    jnz .x11_op_bad

    lea rdi, [rel g_win]
    mov esi, wl.WIN_OP_SET_BLUR
    xor edx, edx
    xor ecx, ecx
    call lwin.op
    test rax, rax
    jz .x11_op_ok
.x11_op_bad:
    mov edi, 47
    call die
.x11_op_ok:
    // Present 320x240 ARGB32 (depth=32)
    lea rdi, [rel g_win]
    lea rsi, [rel g_pixels]
    call lwin.present_argb32
    test rax, rax
    jz .x11_pres_ok
    mov edi, 48
    call die
.x11_pres_ok:
    // Pump for ClientMessage(WM_DELETE_WINDOW) -> WIN_EV_CLOSE & quit_req==1
    mov edi, 49
    call wl_next_blocking
    cmp dword [rel g_ev + wl.InputEvent.type], wl.WIN_EV_CLOSE
    jne .x11_cl_bad
    cmp dword [rel g_inp + wl.LinuxInput.quit_req], 1
    je .x11_cl_ok
.x11_cl_bad:
    mov edi, 50
    call die
.x11_cl_ok:
    lea rdi, [rel g_win]
    call lwin.close
    xor edi, edi
    call die

// ---- Focused X11 host DPI and logical initial dimensions ----
test_x11_size:
    movzx eax, byte [r14]
    mov dword [rel g_size_mode], eax
    mov esi, wl.WIN_CFG_LOGICAL_SIZE
    cmp al, 'p'
    jne .size_cfg
    xor esi, esi
.size_cfg:
    lea rdi, [rel g_win]
    call lwin.set_config
    lea r10, [rel g_inp]
    sub rsp, 8
    push r10
    lea rdi, [rel g_win]
    mov esi, lwin.LINUX_WIN_X11
    mov edx, 3
    mov ecx, 320
    mov r8d, 240
    lea r9, [rel s_x11_title]
    call lwin.open_fd
    add rsp, 16
    test rax, rax
    jnz .size_bad
    lea rdi, [rel g_win + lwin.LinuxWindow.storage]
    call x11c.scale_q8
    mov edx, 256
    mov ecx, 320
    mov r8d, 240
    mov r9d, dword [rel g_size_mode]
    cmp r9d, 'd'
    je .size_144
    cmp r9d, 'p'
    je .size_144
    cmp r9d, 'e'
    je .size_120
    cmp r9d, 'z'
    je .size_120
    cmp r9d, 'j'
    je .size_120
    cmp r9d, 'f'
    je .size_fraction
    cmp r9d, 's'
    jne .size_expect
    mov edx, 321
    mov ecx, 401
    mov r8d, 301
    jmp .size_expect
.size_fraction:
    mov edx, 386
    mov ecx, 483
    mov r8d, 362
    jmp .size_expect
.size_120:
    mov edx, 320
    mov ecx, 400
    mov r8d, 300
    jmp .size_expect
.size_144:
    mov edx, 384
    cmp r9d, 'p'
    je .size_expect
    mov ecx, 480
    mov r8d, 360
.size_expect:
    cmp eax, edx
    jne .size_bad
    cmp dword [rel g_win + lwin.LinuxWindow.width], ecx
    jne .size_bad
    cmp dword [rel g_win + lwin.LinuxWindow.height], r8d
    jne .size_bad
    cmp dword [rel g_win + lwin.LinuxWindow.storage + x11c.X11Window.width], ecx
    jne .size_bad
    cmp dword [rel g_win + lwin.LinuxWindow.storage + x11c.X11Window.height], r8d
    jne .size_bad
    cmp dword [rel g_inp + wl.LinuxInput.client_w], ecx
    jne .size_bad
    cmp dword [rel g_inp + wl.LinuxInput.client_h], r8d
    jne .size_bad
    xor edi, edi
    call die
.size_bad:
    mov edi, 51
    call die

// ---- Xauthority > 8 KiB Streaming Test ----
test_xauth:
    mov rdi, r13                    // envp
    lea rsi, [rel s_disp99]
    mov edx, 2
    lea rcx, [rel g_cookie]
    call x11c.load_xauth
    cmp rax, 16
    jne .xa_bad
    lea rdi, [rel g_cookie]
    lea rsi, [rel s_cookie_exp]
    mov edx, 16
    call mem.eq
    test rax, rax
    jz .xa_bad
    xor edi, edi
    call die
.xa_bad:
    mov edi, 60
    call die

elseif_arch aarch64

align 4
die:
    b linux.exit

align 4
wl_next_blocking:
    stp x19, x20, [sp, -32]!
    str x30, [sp, 16]
    mov w19, w0
    mov w20, 10
.lp:
    addr x0, g_win
    addr x1, g_ev
    bl lwin.next_event
    cbnz x0, .ok
    addr x0, g_win
    mov w1, 500
    bl lwin.pump
    cbnz x0, .fail
    sub w20, w20, 1
    cbnz w20, .lp
.fail:
    mov w0, w19
    b linux.exit
.ok:
    ldr x30, [sp, 16]
    ldp x19, x20, [sp], 32
    ret

align 4
_start:
    mov x19, sp
    ldr x0, [x19]                   // argc
    cmp x0, 2
    b.hs .have_arg
    mov w0, 2
    b die
.have_arg:
    ldr x20, [x19, 16]              // argv[1]
    add x21, x0, 2
    lsl x21, x21, 3
    add x21, x21, x19               // x21 = envp
    mov x9, sp
    bic x9, x9, 15
    mov sp, x9

    ldrb w0, [x20]
    cmp w0, 'w'
    b.eq test_wl
    cmp w0, 'x'
    b.eq test_x11
    cmp w0, 'a'
    b.eq test_xauth
    cmp w0, 'd'
    b.eq test_x11_size
    cmp w0, 'p'
    b.eq test_x11_size
    cmp w0, 'n'
    b.eq test_x11_size
    cmp w0, 'e'
    b.eq test_x11_size
    cmp w0, 'b'
    b.eq test_x11_size
    cmp w0, 'f'
    b.eq test_x11_size
    cmp w0, 's'
    b.eq test_x11_size
    cmp w0, 'z'
    b.eq test_x11_size
    cmp w0, 'v'
    b.eq test_x11_size
    cmp w0, 'q'
    b.eq test_x11_size
    cmp w0, 'o'
    b.eq test_x11_size
    cmp w0, 'j'
    b.eq test_x11_size
    mov w0, 3
    b die

// ---- Wayland Desktop Protocol Test ----
test_wl:
    addr x0, g_win
    mov w1, wl.WIN_CFG_DESKTOP | wl.WIN_CFG_DEFERRED_ACK
    bl lwin.set_config

    addr x0, g_win
    addr x1, s_wl_appid
    bl lwin.set_app_id

    addr x0, g_win
    mov w1, lwin.LINUX_WIN_WAYLAND
    mov w2, 3
    mov w3, 640
    mov w4, 480
    addr x5, s_wl_title
    addr x6, g_inp
    bl lwin.open_fd
    cbz x0, .wl_opened
    mov w0, 10
    b die
.wl_opened:
    addr x0, g_win
    bl lwin.fd
    cmp w0, 3
    b.eq .wl_fd_ok
    mov w0, 11
    b die
.wl_fd_ok:
    addr x0, g_win
    bl lwin.has_blur
    cmp w0, 1
    b.eq .wl_blur_ok
    mov w0, 12
    b die
.wl_blur_ok:
    addr x9, g_win
    ldr w10, [x9, lwin.LinuxWindow.width]
    cmp w10, 640
    b.ne .wl_dim_bad
    ldr w10, [x9, lwin.LinuxWindow.height]
    cmp w10, 480
    b.eq .wl_dim_ok
.wl_dim_bad:
    mov w0, 13
    b die
.wl_dim_ok:
    addr x0, g_win
    addr x1, g_ev
    bl lwin.next_event

    mov w0, 14
    bl wl_next_blocking
    addr x9, g_ev
    ldr w10, [x9, wl.InputEvent.type]
    cmp w10, wl.WIN_EV_CONFIGURE
    b.ne .wl_cfg_bad
    ldr w10, [x9, wl.InputEvent.val]
    cmp w10, 800
    b.ne .wl_cfg_bad
    ldr w10, [x9, wl.InputEvent.aux]
    cmp w10, 600
    b.eq .wl_cfg_ok
.wl_cfg_bad:
    mov w0, 15
    b die
.wl_cfg_ok:
    addr x0, g_win
    bl lwin.state
    movi w10, wl.WIN_STATE_ACTIVATED | wl.WIN_STATE_MAXIMIZED | wl.WIN_STATE_ALPHA | wl.WIN_STATE_CSD | wl.WIN_STATE_BLUR
    and w0, w0, w10
    cmp w0, w10
    b.eq .wl_st_ok
    mov w0, 16
    b die
.wl_st_ok:
    addr x0, g_win
    mov w1, wl.WIN_OP_ACK_CONFIGURE
    mov x2, 0
    mov x3, 0
    bl lwin.op
    cbz x0, .wl_ack_ok
    mov w0, 17
    b die
.wl_ack_ok:
    // 1. WIN_EV_KEYMAP
    mov w0, 20
    bl wl_next_blocking
    addr x9, g_ev
    ldr w10, [x9, wl.InputEvent.type]
    cmp w10, wl.WIN_EV_KEYMAP
    b.ne .wl_ev_bad
    ldr w10, [x9, wl.InputEvent.val]
    cmp w10, 12
    b.ne .wl_ev_bad

    // 2. WIN_EV_REPEAT_INFO
    mov w0, 21
    bl wl_next_blocking
    addr x9, g_ev
    ldr w10, [x9, wl.InputEvent.type]
    cmp w10, wl.WIN_EV_REPEAT_INFO
    b.ne .wl_ev_bad
    ldr w10, [x9, wl.InputEvent.val]
    cmp w10, 25
    b.ne .wl_ev_bad
    ldr w10, [x9, wl.InputEvent.aux]
    cmp w10, 400
    b.ne .wl_ev_bad

    // 3. WIN_EV_MODIFIERS
    mov w0, 22
    bl wl_next_blocking
    addr x9, g_ev
    ldr w10, [x9, wl.InputEvent.type]
    cmp w10, wl.WIN_EV_MODIFIERS
    b.ne .wl_ev_bad
    ldr w10, [x9, wl.InputEvent.mods]
    cmp w10, 4
    b.ne .wl_ev_bad

    // 4. WIN_EV_KEY (ESC, down, mods=4, quit_req==0)
    mov w0, 23
    bl wl_next_blocking
    addr x9, g_ev
    ldr w10, [x9, wl.InputEvent.type]
    cmp w10, wl.WIN_EV_KEY
    b.ne .wl_ev_bad
    ldr w10, [x9, wl.InputEvent.code]
    cmp w10, wl.LINUX_KEY_ESC
    b.ne .wl_ev_bad
    ldr w10, [x9, wl.InputEvent.val]
    cmp w10, 1
    b.ne .wl_ev_bad
    ldr w10, [x9, wl.InputEvent.mods]
    cmp w10, 4
    b.ne .wl_ev_bad
    addr x9, g_inp
    ldr w10, [x9, wl.LinuxInput.quit_req]
    cbnz w10, .wl_ev_bad

    // 5. WIN_EV_ENTER (serial=77)
    mov w0, 24
    bl wl_next_blocking
    addr x9, g_ev
    ldr w10, [x9, wl.InputEvent.type]
    cmp w10, wl.WIN_EV_ENTER
    b.ne .wl_ev_bad
    ldr w10, [x9, wl.InputEvent.time]
    cmp w10, 77
    b.ne .wl_ev_bad

    // 6. WIN_EV_MOTION (120, 220)
    mov w0, 25
    bl wl_next_blocking
    addr x9, g_ev
    ldr w10, [x9, wl.InputEvent.type]
    cmp w10, wl.WIN_EV_MOTION
    b.ne .wl_ev_bad
    ldr w10, [x9, wl.InputEvent.val]
    cmp w10, 120
    b.ne .wl_ev_bad
    ldr w10, [x9, wl.InputEvent.aux]
    cmp w10, 220
    b.ne .wl_ev_bad

    // 7. WIN_EV_BUTTON (1, 1)
    mov w0, 26
    bl wl_next_blocking
    addr x9, g_ev
    ldr w10, [x9, wl.InputEvent.type]
    cmp w10, wl.WIN_EV_BUTTON
    b.ne .wl_ev_bad
    ldr w10, [x9, wl.InputEvent.code]
    cmp w10, 1
    b.ne .wl_ev_bad
    ldr w10, [x9, wl.InputEvent.val]
    cmp w10, 1
    b.ne .wl_ev_bad

    // 8. WIN_EV_SCROLL (0, 256)
    mov w0, 27
    bl wl_next_blocking
    addr x9, g_ev
    ldr w10, [x9, wl.InputEvent.type]
    cmp w10, wl.WIN_EV_SCROLL
    b.ne .wl_ev_bad
    ldr w10, [x9, wl.InputEvent.code]
    cbnz w10, .wl_ev_bad
    ldr w10, [x9, wl.InputEvent.val]
    cmp w10, 256
    b.eq .wl_ev_ok
.wl_ev_bad:
    mov w0, 28
    b die
.wl_ev_ok:
    addr x0, g_win
    addr x1, g_km_sz
    bl lwin.take_keymap_fd
    tbnz w0, 31, .wl_km_bad
    mov w22, w0
    addr x9, g_km_sz
    ldr w10, [x9]
    cmp w10, 12
    b.ne .wl_km_bad
    // fcntl(km_fd, F_GETFD, 0)
    mov w0, w22
    mov w1, sys.F_GETFD
    mov x2, 0
    mov x8, sys.SYS_FCNTL
    svc 0
    tst w0, sys.FD_CLOEXEC
    b.eq .wl_km_bad
    mov w0, w22
    addr x1, g_km_buf
    mov w2, 12
    bl linux.read
    cmp x0, 12
    b.ne .wl_km_bad
    addr x0, g_km_buf
    addr x1, s_km_expect
    mov w2, 12
    bl mem.eq
    cbz x0, .wl_km_bad
    mov w0, w22
    bl linux.close
    addr x0, g_win
    mov x1, 0
    bl lwin.take_keymap_fd
    cmn w0, 1
    b.eq .wl_km_ok
.wl_km_bad:
    mov w0, 29
    b die
.wl_km_ok:
    addr x0, g_win
    mov w1, wl.WIN_OP_MOVE
    mov x2, 0
    mov x3, 0
    bl lwin.op
    cbnz x0, .wl_op_bad

    addr x0, g_win
    mov w1, wl.WIN_OP_RESIZE
    mov w2, wl.XDG_TOPLEVEL_RESIZE_EDGE_BOTTOM_RIGHT
    mov x3, 0
    bl lwin.op
    cbnz x0, .wl_op_bad

    addr x0, g_win
    mov w1, wl.WIN_OP_MINIMIZE
    mov x2, 0
    mov x3, 0
    bl lwin.op
    cbnz x0, .wl_op_bad

    addr x0, g_win
    mov w1, wl.WIN_OP_MAXIMIZE
    mov w2, 1
    mov x3, 0
    bl lwin.op
    cbnz x0, .wl_op_bad

    addr x0, g_win
    mov w1, wl.WIN_OP_SET_CURSOR
    mov w2, wl.WP_CURSOR_SHAPE_POINTER
    mov x3, 0
    bl lwin.op
    cbnz x0, .wl_op_bad

    addr x0, g_win
    mov w1, wl.WIN_OP_SET_BLUR
    mov x2, 0
    mov x3, 0
    bl lwin.op
    cbz x0, .wl_op_ok
.wl_op_bad:
    mov w0, 30
    b die
.wl_op_ok:
    addr x0, g_win
    addr x1, g_pixels
    bl lwin.present_argb32
    cbnz x0, .wl_pres_bad
    addr x0, g_win
    addr x1, g_pixels
    bl lwin.present_argb32
    cbnz x0, .wl_pres_bad
    addr x0, g_win
    mov w1, 500
    bl lwin.pump
    cbnz x0, .wl_pres_bad
    addr x0, g_win
    addr x1, g_pixels
    bl lwin.present_argb32
    cbz x0, .wl_pres_ok
.wl_pres_bad:
    mov w0, 31
    b die
.wl_pres_ok:
    addr x0, g_inp
    mov w1, wl.LINUX_KEY_ESC
    bl lwin.key_down
    cmp w0, 1
    b.ne .wl_hp_bad
    addr x0, g_win
    mov w1, 500
    bl lwin.pump
    cbnz x0, .wl_hp_bad
    addr x0, g_inp
    mov w1, wl.LINUX_KEY_ESC
    bl lwin.key_down
    cbnz w0, .wl_hp_bad
    addr x0, g_win
    mov w1, 500
    bl lwin.pump
    cbz x0, .wl_hp_ok
.wl_hp_bad:
    mov w0, 32
    b die
.wl_hp_ok:
    addr x0, g_win
    bl lwin.close
    mov w0, 0
    b die

// ---- X11 Desktop Protocol Test ----
test_x11:
    addr x0, g_win
    mov w1, wl.WIN_CFG_DESKTOP
    bl lwin.set_config

    addr x0, g_win
    addr x1, s_x11_appid
    bl lwin.set_app_id

    addr x0, g_win
    mov w1, lwin.LINUX_WIN_X11
    mov w2, 3
    mov w3, 320
    mov w4, 240
    addr x5, s_x11_title
    addr x6, g_inp
    bl lwin.open_fd
    cbz x0, .x11_opened
    mov w0, 40
    b die
.x11_opened:
    addr x0, g_win
    bl lwin.fd
    cmp w0, 3
    b.ne .x11_meta_bad
    addr x0, g_win
    bl lwin.has_blur
    cmp w0, 1
    b.ne .x11_meta_bad
    addr x0, g_win
    mov x1, 0
    bl lwin.take_keymap_fd
    cmn w0, 1
    b.ne .x11_meta_bad
    addr x0, g_win
    bl lwin.state
    movi w10, wl.WIN_STATE_ALPHA | wl.WIN_STATE_CSD | wl.WIN_STATE_BLUR
    and w0, w0, w10
    cmp w0, w10
    b.eq .x11_meta_ok
.x11_meta_bad:
    mov w0, 41
    b die
.x11_meta_ok:
    mov w0, 42
    bl wl_next_blocking
    addr x9, g_ev
    ldr w10, [x9, wl.InputEvent.type]
    cmp w10, wl.WIN_EV_FOCUS
    b.ne .x11_ev_bad
    ldr w10, [x9, wl.InputEvent.val]
    cmp w10, 1
    b.ne .x11_ev_bad

    mov w0, 43
    bl wl_next_blocking
    addr x9, g_ev
    ldr w10, [x9, wl.InputEvent.type]
    cmp w10, wl.WIN_EV_EXPOSE
    b.ne .x11_ev_bad
    ldr w10, [x9, wl.InputEvent.val]
    cmp w10, 320
    b.ne .x11_ev_bad
    ldr w10, [x9, wl.InputEvent.aux]
    cmp w10, 240
    b.ne .x11_ev_bad

    mov w0, 44
    bl wl_next_blocking
    addr x9, g_ev
    ldr w10, [x9, wl.InputEvent.type]
    cmp w10, wl.WIN_EV_KEY
    b.ne .x11_ev_bad
    ldr w10, [x9, wl.InputEvent.code]
    cmp w10, wl.LINUX_KEY_ESC
    b.ne .x11_ev_bad
    ldr w10, [x9, wl.InputEvent.mods]
    cmp w10, 4
    b.ne .x11_ev_bad
    addr x9, g_inp
    ldr w10, [x9, wl.LinuxInput.quit_req]
    cbnz w10, .x11_ev_bad

    mov w0, 45
    bl wl_next_blocking
    addr x9, g_ev
    ldr w10, [x9, wl.InputEvent.type]
    cmp w10, wl.WIN_EV_SCROLL
    b.ne .x11_ev_bad
    ldr w10, [x9, wl.InputEvent.code]
    cbnz w10, .x11_ev_bad
    ldr w10, [x9, wl.InputEvent.val]
    cmn w10, 120
    b.ne .x11_ev_bad

    addr x0, g_win
    mov w1, 20
    bl lwin.pump
    addr x0, g_win
    addr x1, g_ev
    bl lwin.next_event
    cbz x0, .x11_ev_ok
.x11_ev_bad:
    mov w0, 46
    b die
.x11_ev_ok:
    addr x0, g_win
    mov w1, wl.WIN_OP_MOVE
    mov x2, 0
    mov x3, 0
    bl lwin.op
    cbnz x0, .x11_op_bad

    addr x0, g_win
    mov w1, wl.WIN_OP_MINIMIZE
    mov x2, 0
    mov x3, 0
    bl lwin.op
    cbnz x0, .x11_op_bad

    addr x0, g_win
    mov w1, wl.WIN_OP_MAXIMIZE
    mov w2, 1
    mov x3, 0
    bl lwin.op
    cbnz x0, .x11_op_bad

    addr x0, g_win
    mov w1, wl.WIN_OP_SET_BLUR
    mov x2, 0
    mov x3, 0
    bl lwin.op
    cbz x0, .x11_op_ok
.x11_op_bad:
    mov w0, 47
    b die
.x11_op_ok:
    addr x0, g_win
    addr x1, g_pixels
    bl lwin.present_argb32
    cbz x0, .x11_pres_ok
    mov w0, 48
    b die
.x11_pres_ok:
    mov w0, 49
    bl wl_next_blocking
    addr x9, g_ev
    ldr w10, [x9, wl.InputEvent.type]
    cmp w10, wl.WIN_EV_CLOSE
    b.ne .x11_cl_bad
    addr x9, g_inp
    ldr w10, [x9, wl.LinuxInput.quit_req]
    cmp w10, 1
    b.eq .x11_cl_ok
.x11_cl_bad:
    mov w0, 50
    b die
.x11_cl_ok:
    addr x0, g_win
    bl lwin.close
    mov w0, 0
    b die

// ---- Focused X11 host DPI and logical initial dimensions ----
test_x11_size:
    ldrb w0, [x20]
    addr x9, g_size_mode
    str w0, [x9]
    mov w1, wl.WIN_CFG_LOGICAL_SIZE
    cmp w0, 'p'
    b.ne .size_cfg
    mov w1, 0
.size_cfg:
    addr x0, g_win
    bl lwin.set_config
    addr x0, g_win
    mov w1, lwin.LINUX_WIN_X11
    mov w2, 3
    mov w3, 320
    mov w4, 240
    addr x5, s_x11_title
    addr x6, g_inp
    bl lwin.open_fd
    cbnz x0, .size_bad
    addr x0, g_win
    add x0, x0, lwin.LinuxWindow.storage
    bl x11c.scale_q8
    mov w2, 256
    mov w3, 320
    mov w4, 240
    addr x9, g_size_mode
    ldr w5, [x9]
    cmp w5, 'd'
    b.eq .size_144
    cmp w5, 'p'
    b.eq .size_144
    cmp w5, 'e'
    b.eq .size_120
    cmp w5, 'z'
    b.eq .size_120
    cmp w5, 'j'
    b.eq .size_120
    cmp w5, 'f'
    b.eq .size_fraction
    cmp w5, 's'
    b.ne .size_expect
    mov w2, 321
    mov w3, 401
    mov w4, 301
    b .size_expect
.size_fraction:
    mov w2, 386
    mov w3, 483
    mov w4, 362
    b .size_expect
.size_120:
    mov w2, 320
    mov w3, 400
    mov w4, 300
    b .size_expect
.size_144:
    mov w2, 384
    cmp w5, 'p'
    b.eq .size_expect
    mov w3, 480
    mov w4, 360
.size_expect:
    cmp w0, w2
    b.ne .size_bad
    addr x9, g_win
    ldr w10, [x9, lwin.LinuxWindow.width]
    cmp w10, w3
    b.ne .size_bad
    ldr w10, [x9, lwin.LinuxWindow.height]
    cmp w10, w4
    b.ne .size_bad
    ldr w10, [x9, lwin.LinuxWindow.storage + x11c.X11Window.width]
    cmp w10, w3
    b.ne .size_bad
    ldr w10, [x9, lwin.LinuxWindow.storage + x11c.X11Window.height]
    cmp w10, w4
    b.ne .size_bad
    addr x9, g_inp
    ldr w10, [x9, wl.LinuxInput.client_w]
    cmp w10, w3
    b.ne .size_bad
    ldr w10, [x9, wl.LinuxInput.client_h]
    cmp w10, w4
    b.ne .size_bad
    mov w0, 0
    b die
.size_bad:
    mov w0, 51
    b die

// ---- Xauthority > 8 KiB Streaming Test ----
test_xauth:
    mov x0, x21                     // envp
    addr x1, s_disp99
    mov w2, 2
    addr x3, g_cookie
    bl x11c.load_xauth
    cmp x0, 16
    b.ne .xa_bad
    addr x0, g_cookie
    addr x1, s_cookie_exp
    mov w2, 16
    bl mem.eq
    cbz x0, .xa_bad
    mov w0, 0
    b die
.xa_bad:
    mov w0, 60
    b die

end

text_end:
align 4096
rw_start:
file_end:
region bss, address=rw_start
    g_win:     reserve lwin.LinuxWindow, align=16
    g_inp:     reserve wl.LinuxInput, align=8
    g_ev:      reserve wl.InputEvent, align=8
    g_km_sz:   reserve u64, align=8
    g_km_buf:  reserve u8[32], align=8
    g_cookie:  reserve u8[32], align=8
    g_size_mode: reserve u32, align=8
    g_pixels:  reserve u8[640 * 480 * 4], align=16
    mem_end:
end
EOF

"$KY" build --target aapcs64 "$TMP/lwin_proto_test.asm" -o "$TMP/test_a64"
"$KY" build --target sysv_x64 "$TMP/lwin_proto_test.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_a64" "$TMP/test_x64"
echo "PASS: Built freestanding ELF64 test binaries (aapcs64 + sysv_x64)."

echo "=== Stage 4: Run Offline Wayland, X11, and Xauthority Protocol Tests (host-portable) ==="
python3 - "$TMP/test_a64" "$TMP/test_x64" "$QEMU_X64" "$QEMU_A64" "$TMP" <<'PYEOF'
import array
import os
import platform
import select
import socket
import struct
import subprocess
import sys

BIN_A64, BIN_X64, QEMU_X64, QEMU_A64, TMPDIR = sys.argv[1:6]

def spawn_with_fd3(cmd, client_sock, env=None):
    c_fd = client_sock.fileno()
    def _preexec():
        if c_fd != 3:
            os.dup2(c_fd, 3)
            os.close(c_fd)
        os.set_inheritable(3, True)
    return subprocess.Popen(cmd, preexec_fn=_preexec, close_fds=False, env=env)

# ---- Wayland wire helpers ----
def wl_pack_str(s: bytes) -> bytes:
    b = s + b"\x00"
    pad = (-len(b)) & 3
    return struct.pack("<I", len(b)) + b + (b"\x00" * pad)

def wl_msg(obj_id: int, opcode: int, payload: bytes = b"") -> bytes:
    size = 8 + len(payload)
    return struct.pack("<II", obj_id, (size << 16) | opcode) + payload

class WlReader:
    def __init__(self, sock):
        self.sock = sock
        self.buf = bytearray()
        self.fds = []

    def recv_msg(self, timeout=3.0):
        while len(self.buf) < 8:
            r, _, _ = select.select([self.sock], [], [], timeout)
            assert r, "Wayland mock timed out waiting for header"
            data, anc, _, _ = self.sock.recvmsg(4096, socket.CMSG_SPACE(16))
            assert data, "Wayland client disconnected unexpectedly"
            self.buf.extend(data)
            for lvl, typ, cdata in anc:
                if lvl == socket.SOL_SOCKET and typ == socket.SCM_RIGHTS:
                    a = array.array("i")
                    a.frombytes(cdata[:len(cdata) - (len(cdata) % a.itemsize)])
                    self.fds.extend(a)
        obj_id, word1 = struct.unpack_from("<II", self.buf, 0)
        size = word1 >> 16
        opcode = word1 & 0xffff
        while len(self.buf) < size:
            r, _, _ = select.select([self.sock], [], [], timeout)
            assert r, "Wayland mock timed out waiting for payload"
            data, anc, _, _ = self.sock.recvmsg(4096, socket.CMSG_SPACE(16))
            assert data, "Wayland client disconnected mid-message"
            self.buf.extend(data)
            for lvl, typ, cdata in anc:
                if lvl == socket.SOL_SOCKET and typ == socket.SCM_RIGHTS:
                    a = array.array("i")
                    a.frombytes(cdata[:len(cdata) - (len(cdata) % a.itemsize)])
                    self.fds.extend(a)
        payload = bytes(self.buf[8:size])
        del self.buf[:size]
        return obj_id, opcode, payload

def run_wayland_test(label, cmd):
    srv, cli = socket.socketpair(socket.AF_UNIX, socket.SOCK_STREAM)
    proc = spawn_with_fd3(cmd + ["wl"], cli)
    cli.close()
    try:
        rd = WlReader(srv)
        # 1. Expect get_registry(2) + sync(3)
        m1 = rd.recv_msg()
        assert m1 == (1, 1, struct.pack("<I", 2)), f"unexpected m1: {m1}"
        m2 = rd.recv_msg()
        assert m2 == (1, 0, struct.pack("<I", 3)), f"unexpected m2: {m2}"

        # Advertise all 7 globals + callback.done(3)
        globals_list = [
            (1, b"wl_compositor", 4),
            (2, b"wl_shm", 1),
            (3, b"xdg_wm_base", 2),
            (4, b"wl_seat", 5),
            (5, b"zxdg_decoration_manager_v1", 1),
            (6, b"wp_cursor_shape_manager_v1", 1),
            (7, b"org_kde_kwin_blur_manager", 1),
        ]
        out = bytearray()
        for name, iface, ver in globals_list:
            out.extend(wl_msg(2, 0, struct.pack("<I", name) + wl_pack_str(iface) + struct.pack("<I", ver)))
        out.extend(wl_msg(3, 0, struct.pack("<I", 1)))
        srv.sendall(out)

        # Read setup messages until initial wl_surface.commit (obj=7, op=6)
        bound = {}
        decor_id = None
        decor_mode = None
        blur_mgr_id = None
        blur_obj_id = None
        blur_committed = False
        cursor_mgr_id = None
        seat_id = None
        while True:
            obj, op, pl = rd.recv_msg()
            if obj == 2 and op == 0:  # wl_registry.bind
                gname = struct.unpack_from("<I", pl, 0)[0]
                slen = struct.unpack_from("<I", pl, 4)[0]
                iface = pl[8:8 + slen - 1]
                off = 8 + ((slen + 3) & ~3)
                ver, new_id = struct.unpack_from("<II", pl, off)
                bound[iface] = (gname, ver, new_id)
                if iface == b"org_kde_kwin_blur_manager":
                    blur_mgr_id = new_id
                elif iface == b"wp_cursor_shape_manager_v1":
                    cursor_mgr_id = new_id
                elif iface == b"wl_seat":
                    seat_id = new_id
            elif b"zxdg_decoration_manager_v1" in bound and obj == bound[b"zxdg_decoration_manager_v1"][2] and op == 1:
                decor_id = struct.unpack_from("<I", pl, 0)[0]
            elif decor_id is not None and obj == decor_id and op == 1:
                decor_mode = struct.unpack_from("<I", pl, 0)[0]
            elif blur_mgr_id is not None and obj == blur_mgr_id and op == 0:
                blur_obj_id, surf = struct.unpack_from("<II", pl, 0)
                assert surf == 7
            elif blur_obj_id is not None and obj == blur_obj_id and op == 0:
                blur_committed = True
            elif obj == 7 and op == 6:  # wl_surface.commit
                break

        for _, iface, _ in globals_list:
            assert iface in bound, f"{label}: missing bind for {iface}"
        assert decor_mode == 1, f"{label}: expected CSD mode 1, got {decor_mode}"
        assert blur_committed, f"{label}: KDE blur was not created+committed"

        # Send initial configure (640x480, serial=10) so wl_open_fd finishes
        srv.sendall(
            wl_msg(9, 0, struct.pack("<III", 640, 480, 0)) +
            wl_msg(8, 0, struct.pack("<I", 10))
        )

        # Expect create_pool (3 * 640 * 480 * 4), 3x create_buffer (ARGB8888=0), set_opaque_region(0),
        # set_window_geometry, ack_configure(10), attach(buf0), damage, commit
        pool_id = None
        buf_ids = []
        opaque_reg = "unset"
        attached = []
        acked = []
        while True:
            obj, op, pl = rd.recv_msg()
            if obj == 5 and op == 0:  # wl_shm.create_pool
                pool_id, psize = struct.unpack_from("<II", pl, 0)
                assert psize == 3 * 640 * 480 * 4, f"{label}: wrong pool size {psize}"
                assert len(rd.fds) >= 1, f"{label}: missing memfd SCM_RIGHTS"
                os.close(rd.fds.pop(0))
            elif pool_id is not None and obj == pool_id and op == 0:  # create_buffer
                bid, off, w, h, stride, fmt = struct.unpack_from("<IIIIII", pl, 0)
                assert fmt == 0, f"{label}: expected ARGB8888 (0), got {fmt}"
                assert (w, h, stride) == (640, 480, 640 * 4)
                assert off == len(buf_ids) * (640 * 480 * 4)
                buf_ids.append(bid)
            elif obj == 7 and op == 4:  # set_opaque_region
                opaque_reg = struct.unpack_from("<I", pl, 0)[0]
            elif obj == 8 and op == 4:  # ack_configure
                acked.append(struct.unpack_from("<I", pl, 0)[0])
            elif obj == 7 and op == 1:  # attach
                attached.append(struct.unpack_from("<I", pl, 0)[0])
            elif obj == 7 and op == 6:  # commit
                break

        assert len(buf_ids) == 3, f"{label}: expected 3 SHM buffers, got {len(buf_ids)}"
        assert opaque_reg == 0, f"{label}: expected null opaque region (0), got {opaque_reg}"
        assert acked == [10], f"{label}: expected initial ack [10], got {acked}"
        assert attached == [buf_ids[0]], f"{label}: expected initial attach buf0"

        # 2. Send deferred configure (800x600, [ACTIVATED=4, MAXIMIZED=1], serial=42)
        states_arr = struct.pack("<II", 4, 1)
        srv.sendall(
            wl_msg(9, 0, struct.pack("<III", 800, 600, len(states_arr)) + states_arr) +
            wl_msg(8, 0, struct.pack("<I", 42))
        )
        # Expect explicit ack_configure(42) + set_window_geometry(0,0,800,600)
        obj, op, pl = rd.recv_msg()
        assert (obj, op) == (8, 4) and struct.unpack_from("<I", pl, 0)[0] == 42, f"{label}: bad deferred ack {(obj, op, pl)}"
        obj, op, pl = rd.recv_msg()
        assert (obj, op) == (8, 3) and struct.unpack_from("<IIII", pl, 0) == (0, 0, 800, 600)

        # 3. Send wl_seat.capabilities(POINTER|KEYBOARD = 3)
        srv.sendall(wl_msg(seat_id, 0, struct.pack("<I", 3)))
        # Expect get_keyboard, get_pointer, cursor_shape.get_pointer
        obj, op, pl = rd.recv_msg()
        assert (obj, op) == (seat_id, 1)
        kbd_id = struct.unpack_from("<I", pl, 0)[0]
        obj, op, pl = rd.recv_msg()
        assert (obj, op) == (seat_id, 0)
        ptr_id = struct.unpack_from("<I", pl, 0)[0]
        obj, op, pl = rd.recv_msg()
        assert (obj, op) == (cursor_mgr_id, 1)
        cursor_dev_id, p_arg = struct.unpack_from("<II", pl, 0)
        assert p_arg == ptr_id

        # Send keymap with real memfd via SCM_RIGHTS + repeat_info + modifiers + key(ESC) + enter(77) + motion + button(88) + axis
        km_fd = os.memfd_create("test-km", os.MFD_CLOEXEC)
        os.write(km_fd, b"xkb_keymap{}")
        os.lseek(km_fd, 0, os.SEEK_SET)
        km_msg = wl_msg(kbd_id, 0, struct.pack("<II", 1, 12))
        srv.sendmsg([km_msg], [(socket.SOL_SOCKET, socket.SCM_RIGHTS, array.array("i", [km_fd]))])
        os.close(km_fd)

        ev_batch = bytearray()
        ev_batch.extend(wl_msg(kbd_id, 5, struct.pack("<II", 25, 400)))                  # repeat_info
        ev_batch.extend(wl_msg(kbd_id, 4, struct.pack("<IIIII", 50, 4, 0, 0, 0)))        # modifiers
        ev_batch.extend(wl_msg(kbd_id, 3, struct.pack("<IIII", 51, 100, 1, 1)))          # key ESC down
        ev_batch.extend(wl_msg(ptr_id, 0, struct.pack("<IIII", 77, 7, 100 << 8, 200 << 8)))  # enter
        ev_batch.extend(wl_msg(ptr_id, 2, struct.pack("<III", 101, 120 << 8, 220 << 8)))     # motion
        ev_batch.extend(wl_msg(ptr_id, 3, struct.pack("<IIII", 88, 102, 0x110, 1)))          # button LEFT down
        ev_batch.extend(wl_msg(ptr_id, 4, struct.pack("<III", 103, 0, 256)))                 # axis vert 256
        srv.sendall(ev_batch)

        # 4. Verify win_op: MOVE(seat, 88), RESIZE(seat, 88, 10), MINIMIZE, MAXIMIZE, SET_CURSOR(77, 4), SET_BLUR(0)
        obj, op, pl = rd.recv_msg()
        assert (obj, op) == (9, 5) and struct.unpack_from("<II", pl, 0) == (seat_id, 88), f"{label}: bad MOVE"
        obj, op, pl = rd.recv_msg()
        assert (obj, op) == (9, 6) and struct.unpack_from("<III", pl, 0) == (seat_id, 88, 10), f"{label}: bad RESIZE"
        obj, op, pl = rd.recv_msg()
        assert (obj, op) == (9, 13), f"{label}: bad MINIMIZE"
        obj, op, pl = rd.recv_msg()
        assert (obj, op) == (9, 9), f"{label}: bad MAXIMIZE"
        obj, op, pl = rd.recv_msg()
        assert (obj, op) == (7, 6), f"{label}: bad MAXIMIZE COMMIT"
        obj, op, pl = rd.recv_msg()
        assert (obj, op) == (cursor_dev_id, 1) and struct.unpack_from("<II", pl, 0) == (77, 4), f"{label}: bad SET_CURSOR"
        obj, op, pl = rd.recv_msg()
        assert (obj, op) == (blur_mgr_id, 1) and struct.unpack_from("<I", pl, 0)[0] == 7, f"{label}: bad BLUR UNSET"
        obj, op, pl = rd.recv_msg()
        assert (obj, op) == (blur_obj_id, 2), f"{label}: bad BLUR RELEASE"
        obj, op, pl = rd.recv_msg()
        assert (obj, op) == (7, 6), f"{label}: bad BLUR COMMIT"

        # 5. Triple-buffer rotation: expect attach(buf1)+damage+commit, attach(buf2)+damage+commit
        for expected_buf in (buf_ids[1], buf_ids[2]):
            obj, op, pl = rd.recv_msg()
            assert (obj, op) == (7, 1) and struct.unpack_from("<I", pl, 0)[0] == expected_buf
            attached.append(expected_buf)
            assert rd.recv_msg()[:2] == (7, 2)  # damage
            assert rd.recv_msg()[:2] == (7, 6)  # commit

        # Release buf0 -> expect next attach to reuse buf0!
        srv.sendall(wl_msg(buf_ids[0], 0))
        obj, op, pl = rd.recv_msg()
        assert (obj, op) == (7, 1) and struct.unpack_from("<I", pl, 0)[0] == buf_ids[0], f"{label}: expected buf0 reuse"
        attached.append(buf_ids[0])
        assert rd.recv_msg()[:2] == (7, 2)
        assert rd.recv_msg()[:2] == (7, 6)
        assert attached == [buf_ids[0], buf_ids[1], buf_ids[2], buf_ids[0]]

        # 6. Seat hot-plug: capabilities(0) -> expect kbd.release, cursor_dev.destroy, ptr.release
        srv.sendall(wl_msg(seat_id, 0, struct.pack("<I", 0)))
        rel_msgs = [rd.recv_msg()[:2] for _ in range(3)]
        assert (kbd_id, 0) in rel_msgs, f"{label}: missing kbd.release: {rel_msgs}"
        assert (cursor_dev_id, 0) in rel_msgs, f"{label}: missing cursor_dev.destroy: {rel_msgs}"
        assert (ptr_id, 1) in rel_msgs, f"{label}: missing ptr.release: {rel_msgs}"

        # Re-add capabilities(3) -> expect monotonic new IDs!
        srv.sendall(wl_msg(seat_id, 0, struct.pack("<I", 3)))
        obj, op, pl = rd.recv_msg()
        assert (obj, op) == (seat_id, 1)
        new_kbd_id = struct.unpack_from("<I", pl, 0)[0]
        assert new_kbd_id > kbd_id
        obj, op, pl = rd.recv_msg()
        assert (obj, op) == (seat_id, 0)
        new_ptr_id = struct.unpack_from("<I", pl, 0)[0]
        assert new_ptr_id > ptr_id
        obj, op, pl = rd.recv_msg()
        assert (obj, op) == (cursor_mgr_id, 1)
        new_cur_id, new_p_arg = struct.unpack_from("<II", pl, 0)
        assert new_cur_id > cursor_dev_id and new_p_arg == new_ptr_id

        rc = proc.wait(timeout=5)
        assert rc == 0, f"{label}: Wayland client exited with code {rc}"
        print(f"PASS [{label}]: Wayland desktop protocol test (globals, CSD, blur, ARGB8888 3x SHM, deferred ack, keymap SCM_RIGHTS, ops, hot-plug).")
    finally:
        srv.close()
        if proc.poll() is None:
            proc.kill()
            proc.wait()

# ---- X11 wire helpers ----
def recv_exact(sock, n, timeout=3.0):
    buf = bytearray()
    while len(buf) < n:
        r, _, _ = select.select([sock], [], [], timeout)
        assert r, f"X11 mock timed out waiting for {n} bytes (got {len(buf)})"
        chunk = sock.recv(n - len(buf))
        assert chunk, "X11 client disconnected unexpectedly"
        buf.extend(chunk)
    return bytes(buf)

def build_x11_setup_reply():
    # Minimal X11 Setup Reply with root depth=24 (visual 0x21) AND depth=32 TrueColor ARGB visual (0x42)
    vendor = b"MockX11\x00"  # 8 bytes
    fmt = struct.pack("<BBB5x", 32, 32, 32)  # 1 pixmap format (8 bytes)
    # Depth 24 with 1 visual (0x21)
    vis24 = struct.pack("<IBBHIII4x", 0x21, 4, 8, 256, 0x00ff0000, 0x0000ff00, 0x000000ff)
    depth24 = struct.pack("<BxH4x", 24, 1) + vis24
    # Depth 32 with 1 TrueColor ARGB visual (0x42)
    vis32 = struct.pack("<IBBHIII4x", 0x42, 4, 8, 256, 0x00ff0000, 0x0000ff00, 0x000000ff)
    depth32 = struct.pack("<BxH4x", 32, 1) + vis32
    # Screen header (40 bytes)
    screen = struct.pack(
        "<IIIIIHHHHHHIBBBB",
        0x100,    # root_win
        0x101,    # default_colormap
        0xffffff, # white_pixel
        0x000000, # black_pixel
        0,        # current_input_masks
        1920, 1080, 508, 285, 1, 1,
        0x21,     # root_visual (24-bit)
        0, 0,
        24,       # root_depth
        2,        # allowed_depths_len (depth 24 + depth 32)
    ) + depth24 + depth32
    body = struct.pack(
        "<IIIIHHBBBBBBBB4x",
        1,           # release_number
        0x00400000,  # resource_id_base
        0x001fffff,  # resource_id_mask
        0,           # motion_buffer_size
        len(vendor), # vendor_len
        65535,       # maximum_request_length
        1,           # roots_len
        1,           # pixmap_formats_len
        0, 0, 32, 32, 8, 255  # image/bitmap orders + min/max keycode
    ) + vendor + fmt + screen
    assert len(body) % 4 == 0
    hdr = struct.pack("<BBHHH", 1, 0, 11, 0, len(body) // 4)
    return hdr + body

def x11_property_reply(seq, value, after=0, fmt=8, typ=31):
    if value is None:
        return struct.pack("<BBHIIII12x", 1, 0, seq, 0, 0, 0, 0)
    padded = (len(value) + 3) & ~3
    items = len(value) if fmt == 8 else (padded // (fmt // 8))
    return struct.pack("<BBHIIII12x", 1, fmt, seq, padded // 4, typ, after, items) + value + b"\0" * (padded - len(value))

def x11_read_property(srv, seq, payload, value, after=0, fmt=8, typ=31, events=False):
    window, prop, req_type, offset, length = struct.unpack_from("<IIIII", payload)
    assert (window, prop, req_type, length) == (0x100, 23, 31, 3072), (window, prop, req_type, length)
    if events:
        srv.sendall(bytes([12]) + bytes(31) + bytes([0x80 | 28]) + bytes(31))
    reply = x11_property_reply(seq, value, after, fmt, typ)
    srv.sendall(reply[:7])
    srv.sendall(reply[7:32])
    if len(reply) > 32:
        srv.sendall(reply[32:35])
        srv.sendall(reply[35:])
    return offset

def x11_chunk(prefix, suffix):
    return prefix + b"!" + b"x" * (12288 - len(prefix) - len(suffix) - 2) + b"\n" + suffix

def run_x11_size_test(label, cmd, mode):
    values = {"d": b"! Xft.dpi: 96\nXft.dpi: 96\n  Xft.dpi:\t 144\n", "p": b"Xft.dpi: 144", "n": None, "e": b"Xft.dpi: 120\n", "b": b"Xft.dpi: 144junk\nXft.dpi: 0\nXft.dpi: 999999999\n", "f": b"Xft.dpi: 144.75\0", "s": [x11_chunk(b"Xft.dpi: 96\n", b"Xft"), x11_chunk(b".dpi:\t 144.75\n", b"Xft.dpi: 120."), b"5\0"], "z": b"Xft.dpi: 120\0", "v": b"Xft.dpi: 144\n", "q": b"Xft.dpi: 144\n", "o": b"Xft.dpi: 144\n" + b"!" + b"x" * 12320, "j": b"Xft.dpi: +120.\0Xft.dpi: 144junk\nXft.dpi: 960.00001\nXft.dpi: 47.9\n"}
    dims = {"d": (480, 360), "p": (320, 240), "n": (320, 240), "e": (400, 300), "b": (320, 240), "f": (483, 362), "s": (401, 301), "z": (400, 300), "v": (320, 240), "q": (320, 240), "o": (320, 240), "j": (400, 300)}
    srv, cli = socket.socketpair(socket.AF_UNIX, socket.SOCK_STREAM)
    proc = spawn_with_fd3(cmd + [mode], cli)
    cli.close()
    try:
        assert recv_exact(srv, 12)[0:1] == b"l"
        srv.sendall(build_x11_setup_reply())
        seq, atoms, got_property, got_size = 0, {}, False, False
        chunks = values[mode] if mode == "s" else [values[mode]]
        chunk = 0
        while True:
            try:
                op, data1, dwords = struct.unpack("<BBH", recv_exact(srv, 4))
            except AssertionError:
                raise AssertionError((label, mode, chunk, proc.poll()))
            payload = recv_exact(srv, dwords * 4 - 4)
            seq += 1
            if op == 20:
                assert not got_size and chunk < len(chunks), (label, mode, chunk)
                after = sum(map(len, chunks[chunk+1:]))
                fmt, typ = (32, 31) if mode == "v" else ((8, 4) if mode in ("q", "o") else (8, 31))
                offset = x11_read_property(srv, seq, payload, chunks[chunk], after, fmt, typ, events=(mode in ("d", "s")))
                assert offset == (3072 * chunk), (label, mode, offset, chunk)
                chunk += 1
                got_property = chunk == len(chunks)
            elif op == 1:
                assert got_property
                assert struct.unpack_from("<HH", payload, 12) == dims[mode], (label, mode, payload)
                got_size = True
            elif op == 16:
                nlen = struct.unpack_from("<H", payload)[0]
                name = payload[4:4+nlen]
                atom = atoms.setdefault(name, 100 + len(atoms))
                srv.sendall(struct.pack("<BBHII20x", 1, 0, seq, 0, atom))
            elif op == 8:
                break
        assert got_property and got_size, (label, mode, chunk)
        rc = proc.wait(timeout=5)
        assert rc == 0, f"{label}: X11 DPI mode {mode} exited {rc}"
        print(f"PASS [{label}]: X11 DPI mode {mode}.")
    finally:
        srv.close()
        if proc.poll() is None:
            proc.kill()
            proc.wait()

def run_x11_test(label, cmd):
    srv, cli = socket.socketpair(socket.AF_UNIX, socket.SOCK_STREAM)
    proc = spawn_with_fd3(cmd + ["x11"], cli)
    cli.close()
    try:
        # 1. Connection Setup
        setup_req = recv_exact(srv, 12)
        assert setup_req[0:1] == b"l"
        srv.sendall(build_x11_setup_reply())

        # Read X11 requests until MapWindow (opcode 8)
        atoms = {}
        next_atom = 100
        saw_cmap = False
        saw_cw32 = False
        saw_motif = False
        saw_blur = False
        seq = 0
        while True:
            hdr = recv_exact(srv, 4)
            op, data1, req_dwords = struct.unpack("<BBH", hdr)
            payload = recv_exact(srv, req_dwords * 4 - 4)
            seq += 1
            if op == 78:  # CreateColormap
                cid, win, vis = struct.unpack_from("<III", payload, 0)
                assert data1 == 0 and win == 0x100 and vis == 0x42, f"{label}: bad CreateColormap"
                saw_cmap = True
            elif op == 20:  # GetProperty RESOURCE_MANAGER
                x11_read_property(srv, seq, payload, None)
            elif op == 1:  # CreateWindow
                wid, parent = struct.unpack_from("<II", payload, 0)
                vis, vmask = struct.unpack_from("<II", payload, 20)
                assert data1 == 32 and vis == 0x42, f"{label}: expected depth=32, visual=0x42"
                assert vmask == (0x0002 | 0x0008 | 0x0800 | 0x2000), f"{label}: bad CW mask {vmask:#x}"
                saw_cw32 = True
            elif op == 16:  # InternAtom
                nlen = struct.unpack_from("<H", payload, 0)[0]
                name = payload[4:4 + nlen]
                if name not in atoms:
                    atoms[name] = next_atom
                    next_atom += 1
                reply = struct.pack("<BBHI I 20x".replace(" ", ""), 1, 0, seq, 0, atoms[name])
                srv.sendall(reply)
            elif op == 18:  # ChangeProperty
                wid, prop, typ, fmt = struct.unpack_from("<IIIB", payload, 0)
                nitems = struct.unpack_from("<I", payload, 16)[0]
                if prop == atoms.get(b"_MOTIF_WM_HINTS"):
                    vals = struct.unpack_from("<5I", payload, 20)
                    assert vals[0] == 2 and vals[2] == 0, f"{label}: bad _MOTIF_WM_HINTS {vals}"
                    saw_motif = True
                elif prop == atoms.get(b"_KDE_NET_WM_BLUR_BEHIND_REGION"):
                    assert fmt == 32 and nitems == 0, f"{label}: bad blur property"
                    saw_blur = True
            elif op == 8:  # MapWindow
                break

        assert saw_cmap and saw_cw32 and saw_motif and saw_blur, \
            f"{label}: missing setup ops cmap={saw_cmap} cw32={saw_cw32} motif={saw_motif} blur={saw_blur}"

        # 2. Send FocusIn, Expose(320,240), KeyPress(ESC+8=9, state=4, time=500), ButtonPress(4), ButtonRelease(4)
        ev_focus = struct.pack("<B31x", 9)
        ev_expose = struct.pack("<B11xHH16x", 12, 320, 240)
        ev_key = struct.pack("<BBHI20xH2x", 2, 1 + 8, 1, 500, 4)
        ev_bpress4 = struct.pack("<BBHI20xH2x", 4, 4, 2, 501, 0)
        ev_brel4 = struct.pack("<BBHI20xH2x", 5, 4, 3, 502, 0)
        srv.sendall(ev_focus + ev_expose + ev_key + ev_bpress4 + ev_brel4)

        # 3. Expect win_op: MOVE (UngrabPointer + SendEvent _NET_WM_MOVERESIZE), MINIMIZE (WM_CHANGE_STATE),
        #    MAXIMIZE (_NET_WM_STATE), SET_BLUR(0) (DeleteProperty _KDE_NET_WM_BLUR_BEHIND_REGION)
        # UngrabPointer (op 27, 8B)
        hdr = recv_exact(srv, 4)
        op, _, rdw = struct.unpack("<BBH", hdr)
        recv_exact(srv, rdw * 4 - 4)
        assert op == 27, f"{label}: expected UngrabPointer (27), got {op}"

        # SendEvent _NET_WM_MOVERESIZE (op 25, 44B)
        hdr = recv_exact(srv, 4)
        op, _, rdw = struct.unpack("<BBH", hdr)
        pl = recv_exact(srv, rdw * 4 - 4)
        assert op == 25 and struct.unpack_from("<I", pl, 16)[0] == atoms[b"_NET_WM_MOVERESIZE"]

        # SendEvent WM_CHANGE_STATE (op 25, 44B)
        hdr = recv_exact(srv, 4)
        op, _, rdw = struct.unpack("<BBH", hdr)
        pl = recv_exact(srv, rdw * 4 - 4)
        assert op == 25 and struct.unpack_from("<I", pl, 16)[0] == atoms[b"WM_CHANGE_STATE"]
        assert struct.unpack_from("<I", pl, 20)[0] == 3  # IconicState

        # SendEvent _NET_WM_STATE (op 25, 44B)
        hdr = recv_exact(srv, 4)
        op, _, rdw = struct.unpack("<BBH", hdr)
        pl = recv_exact(srv, rdw * 4 - 4)
        assert op == 25 and struct.unpack_from("<I", pl, 16)[0] == atoms[b"_NET_WM_STATE"]
        assert struct.unpack_from("<III", pl, 20) == (1, atoms[b"_NET_WM_STATE_MAXIMIZED_VERT"], atoms[b"_NET_WM_STATE_MAXIMIZED_HORZ"])

        # DeleteProperty _KDE_NET_WM_BLUR_BEHIND_REGION (op 19, 12B)
        hdr = recv_exact(srv, 4)
        op, _, rdw = struct.unpack("<BBH", hdr)
        pl = recv_exact(srv, rdw * 4 - 4)
        assert op == 19 and struct.unpack_from("<I", pl, 4)[0] == atoms[b"_KDE_NET_WM_BLUR_BEHIND_REGION"]

        # 4. Expect PutImage (op 72) strips with depth == 32 covering 320 * 240 * 4 bytes
        total_px_bytes = 0
        expected_px_bytes = 320 * 240 * 4
        while total_px_bytes < expected_px_bytes:
            hdr = recv_exact(srv, 4)
            op, fmt, rdw = struct.unpack("<BBH", hdr)
            pl = recv_exact(srv, rdw * 4 - 4)
            assert op == 72 and fmt == 2, f"{label}: expected PutImage ZPixmap, got op={op} fmt={fmt}"
            depth = pl[17]
            assert depth == 32, f"{label}: expected PutImage depth=32, got {depth}"
            total_px_bytes += len(pl) - 20
        assert total_px_bytes == expected_px_bytes

        # 5. Send ClientMessage(WM_DELETE_WINDOW)
        ev_close = struct.pack("<BBHII I 16x".replace(" ", ""), 33, 32, 4, 0x00400001, atoms[b"WM_PROTOCOLS"], atoms[b"WM_DELETE_WINDOW"])
        srv.sendall(ev_close)

        rc = proc.wait(timeout=5)
        assert rc == 0, f"{label}: X11 client exited with code {rc}"
        print(f"PASS [{label}]: X11 desktop protocol test (32-bit ARGB visual, CreateColormap, Motif CSD, KDE blur, events, ops, PutImage depth=32).")
    finally:
        srv.close()
        if proc.poll() is None:
            proc.kill()
            proc.wait()

def run_xauth_test(label, cmd):
    # Build synthetic > 8 KiB .Xauthority file with matching cookie at ~6 KiB offset
    xauth_path = os.path.join(TMPDIR, f"xauth_{label}")
    def rec(family, addr, disp, name, data):
        return (
            struct.pack(">HH", family, len(addr)) + addr +
            struct.pack(">H", len(disp)) + disp +
            struct.pack(">H", len(name)) + name +
            struct.pack(">H", len(data)) + data
        )
    blob = bytearray()
    for i in range(105):
        blob.extend(rec(256, f"dummyhost-{i:03d}".encode(), str(300 + i).encode(), b"MIT-MAGIC-COOKIE-1", bytes([i & 0xff]) * 16))
    offset_match = len(blob)
    assert offset_match > 5800, f"expected offset ~6 KiB, got {offset_match}"
    cookie = bytes([0xde, 0xad, 0xbe, 0xef, 0x01, 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd, 0xef, 0xfe, 0xed, 0xfa, 0xce])
    blob.extend(rec(256, b"target-host", b"99", b"MIT-MAGIC-COOKIE-1", cookie))
    for i in range(45):
        blob.extend(rec(256, f"tailhost-{i:03d}".encode(), str(200 + i).encode(), b"MIT-MAGIC-COOKIE-1", b"\xaa" * 16))
    assert len(blob) > 8192, f"expected > 8 KiB .Xauthority, got {len(blob)}"
    with open(xauth_path, "wb") as f:
        f.write(blob)

    env = dict(os.environ)
    env["XAUTHORITY"] = xauth_path
    p = subprocess.run(cmd + ["a"], env=env, timeout=5)
    assert p.returncode == 0, f"{label}: x11_load_xauth failed with code {p.returncode}"
    print(f"PASS [{label}]: x11_load_xauth streaming >8 KiB ({len(blob)}B, match at +{offset_match}B).")

arch = platform.machine()
ran_any = False
if arch in ("aarch64", "arm64"):
    run_wayland_test("aapcs64-native", [BIN_A64])
    run_x11_test("aapcs64-native", [BIN_A64])
    for mode in "dpnebfszvqoj": run_x11_size_test("aapcs64-native", [BIN_A64], mode)
    run_xauth_test("aapcs64-native", [BIN_A64])
    ran_any = True
    if QEMU_X64 and os.path.exists(QEMU_X64):
        run_wayland_test("sysv_x64-qemu", [QEMU_X64, BIN_X64])
        run_x11_test("sysv_x64-qemu", [QEMU_X64, BIN_X64])
        for mode in "dpnebfszvqoj": run_x11_size_test("sysv_x64-qemu", [QEMU_X64, BIN_X64], mode)
        run_xauth_test("sysv_x64-qemu", [QEMU_X64, BIN_X64])
elif arch in ("x86_64", "amd64"):
    run_wayland_test("sysv_x64-native", [BIN_X64])
    run_x11_test("sysv_x64-native", [BIN_X64])
    for mode in "dpnebfszvqoj": run_x11_size_test("sysv_x64-native", [BIN_X64], mode)
    run_xauth_test("sysv_x64-native", [BIN_X64])
    ran_any = True
    if QEMU_A64 and os.path.exists(QEMU_A64):
        run_wayland_test("aapcs64-qemu", [QEMU_A64, BIN_A64])
        run_x11_test("aapcs64-qemu", [QEMU_A64, BIN_A64])
        for mode in "dpnebfszvqoj": run_x11_size_test("aapcs64-qemu", [QEMU_A64, BIN_A64], mode)
        run_xauth_test("aapcs64-qemu", [QEMU_A64, BIN_A64])
    else:
        print("INFO: qemu-aarch64 not installed; aapcs64 verified via dual-arch build + contract proofs.")
assert ran_any, f"unsupported host architecture: {arch}"
PYEOF

echo "=== ALL std/os/linux_window.asm TESTS PASSED (aapcs64 + sysv_x64) ==="
