#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/sapphire"
HOST_ARCH="$(uname -m)"

TMP="$(mktemp -d /tmp/opencode/test_std_window.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import Guarantee Across All 6 Targets ==="
cat > "$TMP/imp_zero.asm" <<'EOF'
import "std/abi/window.asm" as wabi
import "std/abi/darwin.asm" as dar
import "std/abi/win32.asm" as w32
import "std/os/win32_csd.asm" as wcsd
import "std/os/macos_window.asm" as mac
import "std/os/window.asm" as win
EOF
for tgt in sysv_x64 aapcs64 win64_x64 win64_a64 darwin_x64 darwin_a64; do
    "$KY" build --target "$tgt" "$TMP/imp_zero.asm" -o "$TMP/z_${tgt}.bin"
    sz=$(wc -c < "$TMP/z_${tgt}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $tgt (expected 0)"
        exit 1
    fi
done
echo "PASS: All 6 targets emit 0 bytes on import for std/abi/{window,darwin,win32} & std/os/{win32_csd,macos_window,window}."

echo "=== 2. 6-Target Static Contract & Pin-Safety Verification ==="
cat > "$TMP/chk_all6.asm" <<'EOF'
import "std/os/window.asm" as win
if_abi linux
    pin rt @ sysv_x64:r15, aapcs64:x28
    import "std/mem.hydro" as mem
    import "std/os/linux.asm" as sys
    import "std/os/wayland.asm" as wl
    import "std/os/x11.asm" as x11_os
    import "std/os/linux_window.asm" as lwin
elseif_abi win64
    import "std/os/win32_csd.asm" as wcsd
elseif_abi darwin
    import "std/os/macos_window.asm" as mac
end
org 0x400000
emit win.text
if_abi linux
    emit mem.text
    emit sys.text
    emit sys.ipc
    emit sys.net
    emit wl.text
    emit x11_os.text
    emit lwin.text
elseif_abi win64
    emit wcsd.text
elseif_abi darwin
    emit mac.text
end
EOF

OUT=$("$KY" check --target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 --contracts "$TMP/chk_all6.asm" 2>&1)
if printf '%s\n' "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    printf '%s\n' "$OUT"
    echo "FAIL: contract violation or unproven on one or more targets"
    exit 1
fi
CLEAN_CNT=$(printf '%s\n' "$OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)
if [ "$CLEAN_CNT" -ne 6 ]; then
    printf '%s\n' "$OUT"
    echo "FAIL: expected 0 violated, 0 unproven, 0 findings on ALL 6 targets (got $CLEAN_CNT)"
    exit 1
fi
echo "PASS: All 6 targets (sysv_x64, aapcs64, win64_x64, win64_a64, darwin_x64, darwin_a64) -> 100% PROVEN, 0 findings."

echo "=== 3. Win64 & Darwin Multi-Arch Flat Payload Codegen Check ==="
for tgt in win64_x64 win64_a64 darwin_x64 darwin_a64; do
    "$KY" build --target "$tgt" "$TMP/chk_all6.asm" -o "$TMP/pay_${tgt}.bin"
    test "$(wc -c < "$TMP/pay_${tgt}.bin")" -gt 0
done
echo "PASS: Built win64_x64, win64_a64, darwin_x64, darwin_a64 window + backend payloads cleanly."

echo "=== 4. Dual-Arch Live Runtime Test (InputEvent FIFO, Surface Validation, CSD Hit-Test & Window Guards) ==="
cat > "$TMP/win_rt_test.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as lsys
import "std/abi/window.asm" as wabi
import "std/os/window.asm" as win
if_abi linux
    import "std/abi/wayland.asm" as wl_abi
    import "std/mem.hydro" as mem
    import "std/os/linux.asm" as sys
    import "std/os/wayland.asm" as wl
    import "std/os/x11.asm" as x11_os
    import "std/os/linux_window.asm" as lwin
end

org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit win.text
if_abi linux
    emit mem.text
    emit sys.text
    emit sys.ipc
    emit sys.net
    emit wl.text
    emit x11_os.text
    emit lwin.text
end

contract sys_exit_group
    inputs    abi.arg0
    outputs   none
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

align 4
sys_exit_group:
    do
        if_arch x86
            sys_trap lsys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap lsys.SYS_EXIT_GROUP
        end
    end

align 4
fail_at:
    do
        invoke sys_exit_group
    end

_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2

        frame locals(ev_in: wabi.InputEvent, ev_out: wabi.InputEvent, surf: wabi.Surface, cfg: wabi.WinConfig, w: wabi.Window, app: wabi.WinAppearance), align 16
            // ---- Test 1: WinEventQueue 64-slot FIFO fill, overflow, drain, wrap near UINT32_MAX ----
            addr.near @sv0, rw_evq
            a0 = sv0
            invoke win.evq_init
            if r0 ~= 0 then
                a0 = 10
                invoke fail_at
            end

            // Push 64 events (kind=EV_KEY, a=1..64)
            sv1 = 1
            while sv1 <=u 64 do
                t0:32 = wabi.EV_KEY
                mem32[stack + frame.ev_in + wabi.InputEvent.kind] = t0:32
                t0:32 = wabi.EVF_PRESS
                mem32[stack + frame.ev_in + wabi.InputEvent.flags] = t0:32
                mem32[stack + frame.ev_in + wabi.InputEvent.a] = sv1:32
                t0:32 = 0
                mem32[stack + frame.ev_in + wabi.InputEvent.b] = t0:32
                mem32[stack + frame.ev_in + wabi.InputEvent.c] = t0:32
                mem32[stack + frame.ev_in + wabi.InputEvent.d] = t0:32
                mem64[stack + frame.ev_in + wabi.InputEvent.time_ms] = sv1
                a0 = sv0
                addr_stack @a1, frame.ev_in
                invoke win.evq_push
                if r0 ~= 1 then
                    a0 = 11
                    invoke fail_at
                end
                sv1 += 1
            end

            // 65th push must return 0 and increment drop_count to 1
            a0 = sv0
            addr_stack @a1, frame.ev_in
            invoke win.evq_push
            if r0 ~= 0 then
                a0 = 12
                invoke fail_at
            end
            t0:32 = mem32[sv0 + wabi.WinEventQueue.drop_count]
            if t0:32 ~= 1 then
                a0 = 13
                invoke fail_at
            end

            // Pop all 64 events in exact FIFO order (a == 1..64)
            sv1 = 1
            while sv1 <=u 64 do
                a0 = sv0
                addr_stack @a1, frame.ev_out
                invoke win.evq_pop
                if r0 ~= 1 then
                    a0 = 14
                    invoke fail_at
                end
                t0:32 = mem32[stack + frame.ev_out + wabi.InputEvent.a]
                if t0:32 ~= sv1:32 then
                    a0 = 15
                    invoke fail_at
                end
                sv1 += 1
            end
            // 65th pop must return 0 (empty)
            a0 = sv0
            addr_stack @a1, frame.ev_out
            invoke win.evq_pop
            if r0 ~= 0 then
                a0 = 16
                invoke fail_at
            end

            // Test wrapping u32 counters across UINT32_MAX -> 0
            movi @t0:32, 0xFFFFFFFE
            mem32[sv0 + wabi.WinEventQueue.head] = t0:32
            mem32[sv0 + wabi.WinEventQueue.tail] = t0:32
            sv1 = 100
            while sv1 <u 105 do
                mem32[stack + frame.ev_in + wabi.InputEvent.a] = sv1:32
                a0 = sv0
                addr_stack @a1, frame.ev_in
                invoke win.evq_push
                if r0 ~= 1 then
                    a0 = 17
                    invoke fail_at
                end
                sv1 += 1
            end
            sv1 = 100
            while sv1 <u 105 do
                a0 = sv0
                addr_stack @a1, frame.ev_out
                invoke win.evq_pop
                if r0 ~= 1 then
                    a0 = 18
                    invoke fail_at
                end
                t0:32 = mem32[stack + frame.ev_out + wabi.InputEvent.a]
                if t0:32 ~= sv1:32 then
                    a0 = 19
                    invoke fail_at
                end
                sv1 += 1
            end

            // ---- Test 2: Surface Validation ----
            addr.near @sv1, rw_pixels
            mem64[stack + frame.surf + wabi.Surface.pixels] = sv1
            t0:32 = 16
            mem32[stack + frame.surf + wabi.Surface.width] = t0:32
            t0:32 = 8
            mem32[stack + frame.surf + wabi.Surface.height] = t0:32
            t0:32 = 80                                  // padded stride >= 16*4=64
            mem32[stack + frame.surf + wabi.Surface.stride_bytes] = t0:32
            t0:32 = 0
            mem32[stack + frame.surf + wabi.Surface._reserved] = t0:32
            t0 = 624                                    // exact min = 7*80 + 64 = 624
            mem64[stack + frame.surf + wabi.Surface.byte_len] = t0
            addr_stack @a0, frame.surf
            invoke win.surface_validate
            if r0 ~= 0 then
                a0 = 20
                invoke fail_at
            end

            // 1 byte too small -> WIN_EINVAL
            t0 = 623
            mem64[stack + frame.surf + wabi.Surface.byte_len] = t0
            addr_stack @a0, frame.surf
            invoke win.surface_validate
            if r0 >=s 0 then
                a0 = 21
                invoke fail_at
            end

            // Misaligned pixels (+2) -> WIN_EINVAL
            t0 = 1024
            mem64[stack + frame.surf + wabi.Surface.byte_len] = t0
            t1 = sv1
            t1 += 2
            mem64[stack + frame.surf + wabi.Surface.pixels] = t1
            addr_stack @a0, frame.surf
            invoke win.surface_validate
            if r0 >=s 0 then
                a0 = 22
                invoke fail_at
            end

            // ---- Test 3: CSD Hit-Testing (corners, edges, caption, client, maximized suppression) ----
            t0:32 = 800
            mem32[stack + frame.w + wabi.Window.client_w] = t0:32
            t0:32 = 600
            mem32[stack + frame.w + wabi.Window.client_h] = t0:32
            t0:32 = wabi.WIN_STATE_CSD
            mem32[stack + frame.w + wabi.Window.state] = t0:32
            t0:32 = 0
            mem32[stack + frame.w + wabi.Window.backend_id] = t0:32
            movi @sv2:32, 6 | (36 << 16)                // border=6, titlebar=36

            // Top-left corner (0,0) -> EDGE_TOP_LEFT (5)
            addr_stack @a0, frame.w
            a1 = 0
            a2 = 0
            a3 = sv2
            invoke win.csd_hit_test
            if r0 ~= wabi.EDGE_TOP_LEFT then
                a0 = 30
                invoke fail_at
            end

            // Bottom-right corner (799, 599) -> EDGE_BOTTOM_RIGHT (10)
            addr_stack @a0, frame.w
            a1 = 799
            a2 = 599
            a3 = sv2
            invoke win.csd_hit_test
            if r0 ~= wabi.EDGE_BOTTOM_RIGHT then
                a0 = 31
                invoke fail_at
            end

            // Top edge (400, 2) -> EDGE_TOP (1)
            addr_stack @a0, frame.w
            a1 = 400
            a2 = 2
            a3 = sv2
            invoke win.csd_hit_test
            if r0 ~= wabi.EDGE_TOP then
                a0 = 32
                invoke fail_at
            end

            // Titlebar caption (400, 20) -> WIN_HIT_CAPTION (17)
            addr_stack @a0, frame.w
            a1 = 400
            a2 = 20
            a3 = sv2
            invoke win.csd_hit_test
            if r0 ~= wabi.WIN_HIT_CAPTION then
                a0 = 33
                invoke fail_at
            end

            // Client interior (400, 100) -> WIN_HIT_CLIENT (16)
            addr_stack @a0, frame.w
            a1 = 400
            a2 = 100
            a3 = sv2
            invoke win.csd_hit_test
            if r0 ~= wabi.WIN_HIT_CLIENT then
                a0 = 34
                invoke fail_at
            end

            // Outside bounds (-1, 10) and (800, 10) -> WIN_HIT_NONE (0)
            addr_stack @a0, frame.w
            movi @a1, -1
            a2 = 10
            a3 = sv2
            invoke win.csd_hit_test
            if r0 ~= wabi.WIN_HIT_NONE then
                a0 = 35
                invoke fail_at
            end
            addr_stack @a0, frame.w
            a1 = 800
            a2 = 10
            a3 = sv2
            invoke win.csd_hit_test
            if r0 ~= wabi.WIN_HIT_NONE then
                a0 = 36
                invoke fail_at
            end

            // Maximized suppresses resize edges: (0,0) -> WIN_HIT_CAPTION, (2,300) -> WIN_HIT_CLIENT
            t0:32 = wabi.WIN_STATE_CSD | wabi.WIN_STATE_MAXIMIZED
            mem32[stack + frame.w + wabi.Window.state] = t0:32
            addr_stack @a0, frame.w
            a1 = 0
            a2 = 0
            a3 = sv2
            invoke win.csd_hit_test
            if r0 ~= wabi.WIN_HIT_CAPTION then
                a0 = 37
                invoke fail_at
            end
            addr_stack @a0, frame.w
            a1 = 2
            a2 = 300
            a3 = sv2
            invoke win.csd_hit_test
            if r0 ~= wabi.WIN_HIT_CLIENT then
                a0 = 38
                invoke fail_at
            end

            // ---- Test 4: Closed Window Guards & Idempotent Close ----
            addr_stack @a0, frame.w
            invoke win.state
            if r0 ~= 0 then
                a0 = 40
                invoke fail_at
            end
            addr_stack @a0, frame.w
            invoke win.has_blur
            if r0 ~= 0 then
                a0 = 41
                invoke fail_at
            end
            addr_stack @a0, frame.w
            addr_stack @a1, frame.ev_out
            invoke win.next_event
            movi @t0, wabi.WIN_ECLOSED
            if r0 ~= t0 then
                a0 = 42
                invoke fail_at
            end
            addr_stack @a0, frame.w
            invoke win.close
            if r0 ~= 0 then
                a0 = 43
                invoke fail_at
            end

            // ---- Test 5: Linux win_open arg-order & storage guards (sysv_x64 & aapcs64, Issue #64) ----
            t0 = wabi.WinConfig.SIZE
            mem32[stack + frame.cfg + wabi.WinConfig.size] = t0:32
            t0 = 640
            mem32[stack + frame.cfg + wabi.WinConfig.width] = t0:32
            t0 = 480
            mem32[stack + frame.cfg + wabi.WinConfig.height] = t0:32
            t0 = 0
            mem32[stack + frame.cfg + wabi.WinConfig.flags] = t0:32
            mem32[stack + frame.cfg + wabi.WinConfig.backdrop] = t0:32
            mem32[stack + frame.cfg + wabi.WinConfig.titlebar_h] = t0:32
            addr.near @t0, str_test_title
            mem64[stack + frame.cfg + wabi.WinConfig.title_utf8_z] = t0
            addr.near @t0, empty_envp
            mem64[stack + frame.cfg + wabi.WinConfig.platform_ctx] = t0

            // 5a: undersized backend_bytes -> WIN_ENOMEM
            addr.near @t0, rw_backend
            mem64[stack + frame.w + wabi.Window.backend_storage] = t0
            t0 = 64
            mem64[stack + frame.w + wabi.Window.backend_bytes] = t0
            addr_stack @a0, frame.w
            addr_stack @a1, frame.cfg
            addr.near @a2, rw_evq
            invoke win.open
            movi @t0, wabi.WIN_ENOMEM
            if r0 ~= t0 then
                a0 = 44
                invoke fail_at
            end

            // 5b: sufficient backend_bytes without WIN_CFG_ALLOW_LEGACY (#142) -> proceeds to lwin.open -> WIN_EIO on empty envp
            movi @t0, win.WIN_BACKEND_BYTES
            mem64[stack + frame.w + wabi.Window.backend_bytes] = t0
            addr_stack @a0, frame.w
            addr_stack @a1, frame.cfg
            addr.near @a2, rw_evq
            invoke win.open
            movi @t0, wabi.WIN_EIO
            if r0 ~= t0 then
                a0 = 45
                invoke fail_at
            end

            // 5c: WIN_CFG_ALLOW_LEGACY with empty envp -> lwin.open receives exact (lw, inp, envp, 640, 480, title)
            // and records width=640, height=480 before returning -ENOENT -> WIN_EIO (would crash/swap if args scrambled!)
            t0 = wabi.WIN_CFG_ALLOW_LEGACY
            mem32[stack + frame.cfg + wabi.WinConfig.flags] = t0:32
            addr_stack @a0, frame.w
            addr_stack @a1, frame.cfg
            addr.near @a2, rw_evq
            invoke win.open
            movi @t0, wabi.WIN_EIO
            if r0 ~= t0 then
                a0 = 46
                invoke fail_at
            end
            addr.near @sv1, rw_backend
            t0:32 = mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.width]
            if t0:32 ~= 640 then
                a0 = 47
                invoke fail_at
            end
            t0:32 = mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.height]
            if t0:32 ~= 480 then
                a0 = 48
                invoke fail_at
            end

            // ---- Test 6: WIN_CFG_NO_ESC_QUIT, app_id_utf8_z, set_config, check_resize & EV_RESIZE (Issue #85) ----
            // 6a: open forwards WIN_CFG_NO_ESC_QUIT and app_id_utf8_z to LinuxWindow
            t0 = wabi.WIN_CFG_ALLOW_LEGACY | wabi.WIN_CFG_NO_ESC_QUIT
            mem32[stack + frame.cfg + wabi.WinConfig.flags] = t0:32
            addr.near @t0, str_test_app_id
            mem64[stack + frame.cfg + wabi.WinConfig.app_id_utf8_z] = t0
            addr_stack @a0, frame.w
            addr_stack @a1, frame.cfg
            addr.near @a2, rw_evq
            invoke win.open
            movi @t0, wabi.WIN_EIO
            if r0 ~= t0 then
                a0 = 50
                invoke fail_at
            end
            t0:32 = mem32[stack + frame.w + wabi.Window.cfg_flags]
            if t0:32 ~= wabi.WIN_CFG_ALLOW_LEGACY | wabi.WIN_CFG_NO_ESC_QUIT then
                a0 = 51
                invoke fail_at
            end
            addr.near @sv1, rw_backend
            t0:32 = mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.cfg_flags]
            if t0:32 ~= wl_abi.WIN_CFG_NO_ESC_QUIT | wl_abi.WIN_CFG_CSD then
                a0 = 52
                invoke fail_at
            end
            addr.near @sv2, str_test_app_id
            t0 = sv1
            t0 += win.LinuxWinAdapter.lw + lwin.LinuxWindow.storage + x11_os.X11Window.app_id_ptr
            t0 = mem64[t0]
            if t0 ~= sv2 then
                a0 = 54
                invoke fail_at
            end

            // 6b: set_config null guard + live toggle of WIN_CFG_NO_ESC_QUIT & WIN_CFG_SSD
            a0 = 0
            a1 = 0
            invoke win.set_config
            movi @t0, wabi.WIN_EINVAL
            if r0 ~= t0 then
                a0 = 55
                invoke fail_at
            end
            addr_stack @a0, frame.w
            a1 = wabi.WIN_CFG_ALLOW_LEGACY | wabi.WIN_CFG_SSD
            invoke win.set_config
            if r0 ~= 0 then
                a0 = 56
                invoke fail_at
            end
            t0:32 = mem32[stack + frame.w + wabi.Window.cfg_flags]
            if t0:32 ~= wabi.WIN_CFG_ALLOW_LEGACY | wabi.WIN_CFG_SSD then
                a0 = 57
                invoke fail_at
            end
            t0:32 = mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.cfg_flags]
            if t0:32 ~= 0 then
                a0 = 58
                invoke fail_at
            end
            addr_stack @a0, frame.w
            a1 = wabi.WIN_CFG_NO_ESC_QUIT | wabi.WIN_CFG_SSD
            invoke win.set_config
            if r0 ~= 0 then
                a0 = 59
                invoke fail_at
            end
            t0:32 = mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.cfg_flags]
            if t0:32 ~= wl_abi.WIN_CFG_NO_ESC_QUIT then
                a0 = 60
                invoke fail_at
            end

            // 6c: check_resize guards + resize + clamp + no-op
            a0 = 0
            a1 = 1920
            a2 = 1080
            invoke win.check_resize
            movi @t0, wabi.WIN_EINVAL
            if r0 ~= t0 then
                a0 = 61
                invoke fail_at
            end
            addr_stack @a0, frame.w
            a1 = 1920
            a2 = 1080
            invoke win.check_resize
            movi @t0, wabi.WIN_ECLOSED
            if r0 ~= t0 then
                a0 = 62
                invoke fail_at
            end

            // Simulate an open X11 window (fd=-1 so x11c.poll returns immediately without I/O)
            t0 = wabi.WIN_BACKEND_X11
            mem32[stack + frame.w + wabi.Window.backend_id] = t0:32
            t0 = 640
            mem32[stack + frame.w + wabi.Window.client_w] = t0:32
            mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.width] = t0:32
            t0 = 480
            mem32[stack + frame.w + wabi.Window.client_h] = t0:32
            mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.height] = t0:32
            t0 = lwin.LINUX_WIN_X11
            mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.backend] = t0:32
            movi @t0, -1
            mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.storage + x11_os.X11Window.fd] = t0:32

            // max_w == 0 -> WIN_EINVAL
            addr_stack @a0, frame.w
            a1 = 0
            a2 = 1080
            invoke win.check_resize
            movi @t0, wabi.WIN_EINVAL
            if r0 ~= t0 then
                a0 = 63
                invoke fail_at
            end

            // No resize pending -> returns 0
            movi @t1, win.LinuxWinAdapter.inp
            t1 += sv1
            t0 = 0
            mem32[t1 + wl_abi.LinuxInput.resized] = t0:32
            mem32[t1 + wl_abi.LinuxInput.quit_req] = t0:32
            addr_stack @a0, frame.w
            a1 = 1920
            a2 = 1080
            invoke win.check_resize
            if r0 ~= 0 then
                a0 = 64
                invoke fail_at
            end

            // Pending resize 1024x768 -> check_resize returns 1 and updates Window.client_w/client_h
            movi @t1, win.LinuxWinAdapter.inp
            t1 += sv1
            t0 = 1
            mem32[t1 + wl_abi.LinuxInput.resized] = t0:32
            t0 = 1024
            mem32[t1 + wl_abi.LinuxInput.client_w] = t0:32
            t0 = 768
            mem32[t1 + wl_abi.LinuxInput.client_h] = t0:32
            addr_stack @a0, frame.w
            a1 = 1920
            a2 = 1080
            invoke win.check_resize
            if r0 ~= 1 then
                a0 = 65
                invoke fail_at
            end
            t0:32 = mem32[stack + frame.w + wabi.Window.client_w]
            if t0:32 ~= 1024 then
                a0 = 66
                invoke fail_at
            end
            t0:32 = mem32[stack + frame.w + wabi.Window.client_h]
            if t0:32 ~= 768 then
                a0 = 67
                invoke fail_at
            end

            // Second call with no new resize -> returns 0
            addr_stack @a0, frame.w
            a1 = 1920
            a2 = 1080
            invoke win.check_resize
            if r0 ~= 0 then
                a0 = 68
                invoke fail_at
            end

            // Pending resize 3000x2000 clamped to max 1280x720 -> returns 1
            movi @t1, win.LinuxWinAdapter.inp
            t1 += sv1
            t0 = 1
            mem32[t1 + wl_abi.LinuxInput.resized] = t0:32
            t0 = 3000
            mem32[t1 + wl_abi.LinuxInput.client_w] = t0:32
            t0 = 2000
            mem32[t1 + wl_abi.LinuxInput.client_h] = t0:32
            addr_stack @a0, frame.w
            a1 = 1280
            a2 = 720
            invoke win.check_resize
            if r0 ~= 1 then
                a0 = 69
                invoke fail_at
            end
            t0:32 = mem32[stack + frame.w + wabi.Window.client_w]
            if t0:32 ~= 1280 then
                a0 = 70
                invoke fail_at
            end
            t0:32 = mem32[stack + frame.w + wabi.Window.client_h]
            if t0:32 ~= 720 then
                a0 = 71
                invoke fail_at
            end

            // 6d: pump handles pending resize 960x540, updates client_w/client_h, and emits EV_RESIZE
            addr.near @a0, rw_evq
            invoke win.evq_init
            movi @t1, win.LinuxWinAdapter.inp
            t1 += sv1
            t0 = 1
            mem32[t1 + wl_abi.LinuxInput.resized] = t0:32
            t0 = 960
            mem32[t1 + wl_abi.LinuxInput.client_w] = t0:32
            t0 = 540
            mem32[t1 + wl_abi.LinuxInput.client_h] = t0:32
            addr_stack @a0, frame.w
            invoke win.pump
            if r0 ~= 0 then
                a0 = 72
                invoke fail_at
            end
            t0:32 = mem32[stack + frame.w + wabi.Window.client_w]
            if t0:32 ~= 960 then
                a0 = 73
                invoke fail_at
            end
            t0:32 = mem32[stack + frame.w + wabi.Window.client_h]
            if t0:32 ~= 540 then
                a0 = 74
                invoke fail_at
            end
            addr_stack @a0, frame.w
            addr_stack @a1, frame.ev_out
            invoke win.next_event
            if r0 ~= 1 then
                a0 = 75
                invoke fail_at
            end
            t0:32 = mem32[stack + frame.ev_out + wabi.InputEvent.kind]
            if t0:32 ~= wabi.EV_RESIZE then
                a0 = 76
                invoke fail_at
            end
            t0:32 = mem32[stack + frame.ev_out + wabi.InputEvent.a]
            if t0:32 ~= 960 then
                a0 = 77
                invoke fail_at
            end
            t0:32 = mem32[stack + frame.ev_out + wabi.InputEvent.b]
            if t0:32 ~= 540 then
                a0 = 78
                invoke fail_at
            end
            addr_stack @a0, frame.w
            addr_stack @a1, frame.ev_out
            invoke win.next_event
            if r0 ~= 0 then
                a0 = 79
                invoke fail_at
            end

            // ---- Test 7: Issue #197 (wait_events, system_appearance, EV_POINTER_LEAVE, EV_APPEARANCE, 120-unit scroll, 24 cursors, SET_CAPTURE) ----
            // 7a: wait_events null/closed guards & immediate return on queued event
            a0 = 0
            a1 = 0
            invoke win.wait_events
            movi @t0, wabi.WIN_EINVAL
            if r0 ~= t0 then
                a0 = 80
                invoke fail_at
            end
            // Push 1 event into rw_evq -> wait_events(open_win, 0) must return WIN_OK (0) immediately without blocking!
            t0:32 = wabi.EV_APPEARANCE
            mem32[stack + frame.ev_in + wabi.InputEvent.kind] = t0:32
            addr.near @a0, rw_evq
            addr_stack @a1, frame.ev_in
            invoke win.evq_push
            addr_stack @a0, frame.w
            a1 = 0
            invoke win.wait_events
            if r0 ~= 0 then
                a0 = 81
                invoke fail_at
            end
            // Drain the queued EV_APPEARANCE event and verify kind == 12
            addr_stack @a0, frame.w
            addr_stack @a1, frame.ev_out
            invoke win.next_event
            if r0 ~= 1 then
                a0 = 82
                invoke fail_at
            end
            t0:32 = mem32[stack + frame.ev_out + wabi.InputEvent.kind]
            if t0:32 ~= wabi.EV_APPEARANCE then
                a0 = 83
                invoke fail_at
            end

            // 7b: system_appearance null guards + valid WinAppearance probe on open window
            a0 = 0
            addr_stack @a1, frame.app
            invoke win.system_appearance
            movi @t0, wabi.WIN_EINVAL
            if r0 ~= t0 then
                a0 = 84
                invoke fail_at
            end
            addr_stack @a0, frame.w
            a1 = 0
            invoke win.system_appearance
            movi @t0, wabi.WIN_EINVAL
            if r0 ~= t0 then
                a0 = 85
                invoke fail_at
            end
            addr_stack @a0, frame.w
            addr_stack @a1, frame.app
            invoke win.system_appearance
            if r0 ~= 0 then
                a0 = 86
                invoke fail_at
            end
            t0:32 = mem32[stack + frame.app + wabi.WinAppearance.scheme]
            if t0:32 >u wabi.WIN_SCHEME_LIGHT then
                a0 = 87
                invoke fail_at
            end

            // 7c: EV_POINTER_LEAVE & 120-unit EV_POINTER_AXIS translation through win.pump
            // Seed X11Window backend FIFO with 3 events: WIN_EV_LEAVE, 120-unit vertical scroll, legacy 24.8 horizontal scroll
            movi @t1, win.LinuxWinAdapter.lw + lwin.LinuxWindow.storage
            t1 += sv1
            t0 = 0
            mem32[t1 + x11_os.X11Window.ev_head] = t0:32
            t0 = 3
            mem32[t1 + x11_os.X11Window.ev_tail] = t0:32
            mem32[t1 + x11_os.X11Window.ev_count] = t0:32
            // Slot 0: WIN_EV_LEAVE
            t0 = wl_abi.WIN_EV_LEAVE
            mem32[t1 + x11_os.X11Window.ev_fifo + 0 + wl_abi.InputEvent.type] = t0:32
            // Slot 1: WIN_EV_SCROLL (axis=0 vert, val=120, aux=1 already 120-unit)
            t0 = wl_abi.WIN_EV_SCROLL
            mem32[t1 + x11_os.X11Window.ev_fifo + 24 + wl_abi.InputEvent.type] = t0:32
            t0 = 0
            mem32[t1 + x11_os.X11Window.ev_fifo + 24 + wl_abi.InputEvent.code] = t0:32
            t0 = 120
            mem32[t1 + x11_os.X11Window.ev_fifo + 24 + wl_abi.InputEvent.val] = t0:32
            t0 = 1
            mem32[t1 + x11_os.X11Window.ev_fifo + 24 + wl_abi.InputEvent.aux] = t0:32
            // Slot 2: WIN_EV_SCROLL (axis=1 horiz, val=-2560 legacy 24.8 -> -120, aux=0)
            t0 = wl_abi.WIN_EV_SCROLL
            mem32[t1 + x11_os.X11Window.ev_fifo + 48 + wl_abi.InputEvent.type] = t0:32
            t0 = 1
            mem32[t1 + x11_os.X11Window.ev_fifo + 48 + wl_abi.InputEvent.code] = t0:32
            movi @t0, -2560
            mem32[t1 + x11_os.X11Window.ev_fifo + 48 + wl_abi.InputEvent.val] = t0:32
            t0 = 0
            mem32[t1 + x11_os.X11Window.ev_fifo + 48 + wl_abi.InputEvent.aux] = t0:32

            addr_stack @a0, frame.w
            invoke win.pump
            if r0 ~= 0 then
                a0 = 88
                invoke fail_at
            end
            // Pop 1: EV_POINTER_LEAVE
            addr_stack @a0, frame.w
            addr_stack @a1, frame.ev_out
            invoke win.next_event
            if r0 ~= 1 then
                a0 = 89
                invoke fail_at
            end
            t0:32 = mem32[stack + frame.ev_out + wabi.InputEvent.kind]
            if t0:32 ~= wabi.EV_POINTER_LEAVE then
                a0 = 90
                invoke fail_at
            end
            // Pop 2: EV_POINTER_AXIS (a == 120, b == 0)
            addr_stack @a0, frame.w
            addr_stack @a1, frame.ev_out
            invoke win.next_event
            if r0 ~= 1 then
                a0 = 91
                invoke fail_at
            end
            t0:32 = mem32[stack + frame.ev_out + wabi.InputEvent.kind]
            if t0:32 ~= wabi.EV_POINTER_AXIS then
                a0 = 92
                invoke fail_at
            end
            t0 = smem32[stack + frame.ev_out + wabi.InputEvent.a]
            if t0 ~= 120 then
                a0 = 93
                invoke fail_at
            end
            // Pop 3: EV_POINTER_AXIS (a == 0, b == -120)
            addr_stack @a0, frame.w
            addr_stack @a1, frame.ev_out
            invoke win.next_event
            if r0 ~= 1 then
                a0 = 94
                invoke fail_at
            end
            t0 = smem32[stack + frame.ev_out + wabi.InputEvent.b]
            movi @t1, -120
            if t0 ~= t1 then
                a0 = 95
                invoke fail_at
            end

            // 7d: 24 CSS CURSOR_SHAPE_* bounds check + WIN_OP_SET_CAPTURE
            addr_stack @a0, frame.w
            a1 = wabi.WIN_OP_SET_CURSOR
            a2 = wabi.CURSOR_SHAPE_COUNT
            invoke win.op
            movi @t0, wabi.WIN_EINVAL
            if r0 ~= t0 then
                a0 = 96
                invoke fail_at
            end
            addr_stack @a0, frame.w
            a1 = wabi.WIN_OP_SET_CAPTURE
            a2 = 1
            invoke win.op
            if r0 ~= 0 then
                a0 = 97
                invoke fail_at
            end
            addr_stack @a0, frame.w
            a1 = wabi.WIN_OP_SET_CAPTURE
            a2 = 0
            invoke win.op
            if r0 ~= 0 then
                a0 = 98
                invoke fail_at
            end

            // Idle Wayland socket stand-in: no data will wake poll before the repeat.
            addr_stack @a0, frame.ev_in
            a1 = 0
            sys_trap lsys.SYS_PIPE2
            if r0 ~= 0 then
                a0 = 101
                invoke fail_at
            end
            a0 = sv1
            movi @a1, win.WIN_BACKEND_BYTES
            invoke mem.zero
            t0 = wabi.WIN_BACKEND_WAYLAND
            mem32[stack + frame.w + wabi.Window.backend_id] = t0:32
            t0 = lwin.LINUX_WIN_WAYLAND
            mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.backend] = t0:32
            sv2 = sv1
            sv2 += win.LinuxWinAdapter.lw + lwin.LinuxWindow.storage
            t0 = mem32[stack + frame.ev_in]
            mem32[sv2 + wl.WlWindow.fd] = t0:32
            t0 = 90
            mem32[sv2 + wl.WlWindow.kbd_id] = t0:32
            t0 = wl_abi.WIN_STATE_FOCUSED
            mem32[sv2 + wl.WlWindow.win_state] = t0:32
            a0 = sv2
            addr.near @a1, repeat_info
            a2 = 16
            invoke wl.dispatch_one
            a0 = sv2
            addr.near @a1, back_down
            a2 = 24
            invoke wl.dispatch_one
            t0 = mem64[sv2 + wl.WlWindow.repeat_interval]
            movi @t1, 1000000000
            if t0 ~= t1 then
                a0 = 102
                invoke fail_at
            end
            t0 = mem64[sv2 + wl.WlWindow.repeat_deadline]
            t1 = mem64[sv2 + wl.WlWindow.repeat_start]
            t0 -= t1
            movi @t1, 20000000
            if t0 ~= t1 then
                a0 = 103
                invoke fail_at
            end
            // Drain repeat_info and press; evaluate one ns before the deadline.
            t0 = mem32[sv2 + wl.WlWindow.ev_tail]
            mem32[sv2 + wl.WlWindow.ev_head] = t0:32
            a0 = sv2
            a1 = mem64[sv2 + wl.WlWindow.repeat_deadline]
            a1 -= 1
            invoke wl._repeat_due
            t0 = mem32[sv2 + wl.WlWindow.ev_tail]
            if t0 ~= 2 then
                a0 = 104
                invoke fail_at
            end
            addr_stack @a0, frame.w
            movi @a1, 500000000
            invoke win.wait_events
            if r0 ~= 0 then
                a0 = 105
                invoke fail_at
            end
            addr_stack @a0, frame.w
            invoke win.pump
            addr_stack @a0, frame.w
            addr_stack @a1, frame.ev_out
            invoke win.next_event
            t0 = mem32[stack + frame.ev_out + wabi.InputEvent.flags]
            t1 = mem32[stack + frame.ev_out + wabi.InputEvent.a]
            if t0 ~= wabi.EVF_REPEAT then
                a0 = 106
                invoke fail_at
            end
            if t1 ~= 14 then
                a0 = 107
                invoke fail_at
            end
            // Replace Backspace with A; releasing the old key must not cancel A.
            a0 = sv2
            addr.near @a1, letter_down
            a2 = 24
            invoke wl.dispatch_one
            a0 = sv2
            addr.near @a1, back_up
            a2 = 24
            invoke wl.dispatch_one
            t0 = mem32[sv2 + wl.WlWindow.ev_tail]
            mem32[sv2 + wl.WlWindow.ev_head] = t0:32
            t0 = 1
            mem32[sv2 + wl.WlWindow.kbd_mods] = t0:32
            a0 = sv2
            a1 = mem64[sv2 + wl.WlWindow.repeat_deadline]
            invoke wl._repeat_due
            addr_stack @a0, frame.w
            invoke win.pump
            sv0 = wabi.EV_KEY
            while sv0 ~= 0 do
                addr_stack @a0, frame.w
                addr_stack @a1, frame.ev_out
                invoke win.next_event
                if r0 ~= 1 then
                    a0 = 108
                    invoke fail_at
                end
                t0 = mem32[stack + frame.ev_out + wabi.InputEvent.kind]
                if t0 ~= sv0 then
                    a0 = 109
                    invoke fail_at
                end
                t0 = mem32[stack + frame.ev_out + wabi.InputEvent.flags]
                if t0 ~= wabi.EVF_REPEAT then
                    a0 = 110
                    invoke fail_at
                end
                if sv0 == wabi.EV_TEXT then
                    t0 = mem32[stack + frame.ev_out + wabi.InputEvent.a]
                    if t0 ~= 65 then
                        a0 = 111
                        invoke fail_at
                    end
                    break
                end
                sv0 = wabi.EV_TEXT
            end
            a0 = sv2
            addr.near @a1, letter_up
            a2 = 24
            invoke wl.dispatch_one
            t0 = mem64[sv2 + wl.WlWindow.repeat_deadline]
            if t0 ~= 0 then
                a0 = 112
                invoke fail_at
            end
            a0 = sv2
            addr.near @a1, back_down
            a2 = 24
            invoke wl.dispatch_one
            a0 = sv2
            addr.near @a1, keyboard_leave
            a2 = 16
            invoke wl.dispatch_one
            t0 = mem64[sv2 + wl.WlWindow.repeat_deadline]
            if t0 ~= 0 then
                a0 = 113
                invoke fail_at
            end
            t0 = wl_abi.WIN_STATE_FOCUSED
            mem32[sv2 + wl.WlWindow.win_state] = t0:32
            // Escape, Tab, Enter and Insert must cancel the old repeat without
            // arming a second activation. No compositor tick is needed here.
            addr.near @sv0, one_shots
            repeat
                a0 = sv2
                addr.near @a1, back_down
                a2 = 24
                invoke wl.dispatch_one
                t0 = mem64[sv2 + wl.WlWindow.repeat_deadline]
                if t0 == 0 then
                    a0 = 115
                    invoke fail_at
                end
                a0 = sv2
                a1 = sv0
                a2 = 24
                invoke wl.dispatch_one
                t0 = mem64[sv2 + wl.WlWindow.repeat_deadline]
                if t0 ~= 0 then
                    a0 = 116
                    invoke fail_at
                end
                sv0 += 24
                addr.near @t0, one_shots_end
            until sv0 == t0
            // A seat losing its keyboard cancels a running repeat too.
            a0 = sv2
            addr.near @a1, back_down
            a2 = 24
            invoke wl.dispatch_one
            t0 = 91
            mem32[sv2 + wl.WlWindow.seat_id] = t0:32
            a0 = sv2
            addr.near @a1, keyboard_removed
            a2 = 12
            invoke wl.dispatch_one
            t0 = mem64[sv2 + wl.WlWindow.repeat_deadline]
            t1 = mem32[sv2 + wl.WlWindow.kbd_id]
            t0 |= t1
            if t0 ~= 0 then
                a0 = 117
                invoke fail_at
            end
            t0 = 90
            mem32[sv2 + wl.WlWindow.kbd_id] = t0:32
            t0 = wl_abi.WIN_STATE_FOCUSED
            mem32[sv2 + wl.WlWindow.win_state] = t0:32
            a0 = sv2
            addr.near @a1, repeat_off
            a2 = 16
            invoke wl.dispatch_one
            a0 = sv2
            addr.near @a1, back_down
            a2 = 24
            invoke wl.dispatch_one
            t0 = mem64[sv2 + wl.WlWindow.repeat_deadline]
            if t0 ~= 0 then
                a0 = 114
                invoke fail_at
            end

            // 7e: Closed-window guards for wait_events & system_appearance
            t0 = wabi.WIN_BACKEND_NONE
            mem32[stack + frame.w + wabi.Window.backend_id] = t0:32
            addr_stack @a0, frame.w
            a1 = 0
            invoke win.wait_events
            movi @t0, wabi.WIN_ECLOSED
            if r0 ~= t0 then
                a0 = 99
                invoke fail_at
            end
            addr_stack @a0, frame.w
            addr_stack @a1, frame.app
            invoke win.system_appearance
            movi @t0, wabi.WIN_ECLOSED
            if r0 ~= t0 then
                a0 = 100
                invoke fail_at
            end

            a0 = 0
            invoke sys_exit_group
        end
    end

align 8
repeat_info: dword 90, 0x100005, 1, 20
repeat_off: dword 90, 0x100005, 0, 20
back_down: dword 90, 0x180003, 1, 100, 14, 1
back_up: dword 90, 0x180003, 2, 200, 14, 0
letter_down: dword 90, 0x180003, 3, 300, 30, 1
letter_up: dword 90, 0x180003, 4, 400, 30, 0
keyboard_leave: dword 90, 0x100002, 5, 3
one_shots:
    dword 90, 0x180003, 6, 500, 1, 1
    dword 90, 0x180003, 7, 600, 15, 1
    dword 90, 0x180003, 8, 700, 28, 1
    dword 90, 0x180003, 9, 800, 110, 1
one_shots_end:
keyboard_removed: dword 91, 0xc0000, 0
align 8
empty_envp:      qword 0
str_test_title:  byte "Win64Test", 0
str_test_app_id: byte "org.sapphire.WindowTest", 0

align 0x1000
text_end:
rw_start:
file_end:
align 16
rw_evq:     fill wabi.WinEventQueue.SIZE, 0
align 16
rw_pixels:  fill 2048, 0
align 16
rw_backend: fill win.WIN_BACKEND_BYTES, 0
mem_end:
EOF

"$KY" build --target sysv_x64 "$TMP/win_rt_test.asm" -o "$TMP/win_rt_x64"
"$KY" build --target aapcs64  "$TMP/win_rt_test.asm" -o "$TMP/win_rt_a64"
chmod +x "$TMP/win_rt_x64" "$TMP/win_rt_a64"

if [ "$HOST_ARCH" = "x86_64" ]; then
    "$TMP/win_rt_x64"
    echo "PASS: Native sysv_x64 live runtime tests passed (FIFO + wrap + Surface + CSD hit-test + Window guards)."
    QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
    if [ -n "$QEMU_A64" ]; then
        "$QEMU_A64" "$TMP/win_rt_a64"
        echo "PASS: Emulated aapcs64 live runtime tests passed."
    fi
elif [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
    "$TMP/win_rt_a64"
    echo "PASS: Native aapcs64 live runtime tests passed."
fi

echo "=== ALL STD/OS/WINDOW (#24) CROSS-PLATFORM TESTS PASSED ==="
