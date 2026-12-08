#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/kyogre"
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
    "$KY" build --target "$tgt" -I "$ROOT" "$TMP/imp_zero.asm" -o "$TMP/z_${tgt}.bin"
    sz=$(wc -c < "$TMP/z_${tgt}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $tgt (expected 0)"
        exit 1
    fi
done
echo "PASS: All 6 targets emit 0 bytes on import for std/abi/{window,darwin,win32} & std/os/{win32_csd,macos_window,window}."

echo "=== 2. 6-Target Static Contract Verification ==="
cat > "$TMP/chk_all6.asm" <<'EOF'
import "std/os/window.asm" as win
if_abi linux
    import "std/mem.asm" as mem
    import "std/os/linux.asm" as sys
    import "std/os/wayland.asm" as wl
    import "std/os/x11.asm" as x11_os
    import "std/os/linux_window.asm" as lwin
elseif_abi win64
    import "std/os/win32_csd.asm" as wcsd
elseif_abi darwin
    import "std/os/macos_window.asm" as mac
end
if_arch x86
    bits 64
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

OUT=$("$KY" check --target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 --contracts -I "$ROOT" "$TMP/chk_all6.asm" 2>&1)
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
    "$KY" build --target "$tgt" -I "$ROOT" "$TMP/chk_all6.asm" -o "$TMP/pay_${tgt}.bin"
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
    import "std/mem.asm" as mem
    import "std/os/linux.asm" as sys
    import "std/os/wayland.asm" as wl
    import "std/os/x11.asm" as x11_os
    import "std/os/linux_window.asm" as lwin
end

if_arch x86
    bits 64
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

        frame locals(ev_in: wabi.InputEvent, ev_out: wabi.InputEvent, surf: wabi.Surface, cfg: wabi.WinConfig, w: wabi.Window), align 16
            // ---- Test 1: WinEventQueue 64-slot FIFO fill, overflow, drain, wrap near UINT32_MAX ----
            addr.near @sv0, rw_evq
            a0 = sv0
            invoke win.win_evq_init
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
                invoke win.win_evq_push
                if r0 ~= 1 then
                    a0 = 11
                    invoke fail_at
                end
                sv1 += 1
            end

            // 65th push must return 0 and increment drop_count to 1
            a0 = sv0
            addr_stack @a1, frame.ev_in
            invoke win.win_evq_push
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
                invoke win.win_evq_pop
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
            invoke win.win_evq_pop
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
                invoke win.win_evq_push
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
                invoke win.win_evq_pop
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
            invoke win.win_surface_validate
            if r0 ~= 0 then
                a0 = 20
                invoke fail_at
            end

            // 1 byte too small -> WIN_EINVAL
            t0 = 623
            mem64[stack + frame.surf + wabi.Surface.byte_len] = t0
            addr_stack @a0, frame.surf
            invoke win.win_surface_validate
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
            invoke win.win_surface_validate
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
            invoke win.win_csd_hit_test
            if r0 ~= wabi.EDGE_TOP_LEFT then
                a0 = 30
                invoke fail_at
            end

            // Bottom-right corner (799, 599) -> EDGE_BOTTOM_RIGHT (10)
            addr_stack @a0, frame.w
            a1 = 799
            a2 = 599
            a3 = sv2
            invoke win.win_csd_hit_test
            if r0 ~= wabi.EDGE_BOTTOM_RIGHT then
                a0 = 31
                invoke fail_at
            end

            // Top edge (400, 2) -> EDGE_TOP (1)
            addr_stack @a0, frame.w
            a1 = 400
            a2 = 2
            a3 = sv2
            invoke win.win_csd_hit_test
            if r0 ~= wabi.EDGE_TOP then
                a0 = 32
                invoke fail_at
            end

            // Titlebar caption (400, 20) -> WIN_HIT_CAPTION (17)
            addr_stack @a0, frame.w
            a1 = 400
            a2 = 20
            a3 = sv2
            invoke win.win_csd_hit_test
            if r0 ~= wabi.WIN_HIT_CAPTION then
                a0 = 33
                invoke fail_at
            end

            // Client interior (400, 100) -> WIN_HIT_CLIENT (16)
            addr_stack @a0, frame.w
            a1 = 400
            a2 = 100
            a3 = sv2
            invoke win.win_csd_hit_test
            if r0 ~= wabi.WIN_HIT_CLIENT then
                a0 = 34
                invoke fail_at
            end

            // Outside bounds (-1, 10) and (800, 10) -> WIN_HIT_NONE (0)
            addr_stack @a0, frame.w
            movi @a1, -1
            a2 = 10
            a3 = sv2
            invoke win.win_csd_hit_test
            if r0 ~= wabi.WIN_HIT_NONE then
                a0 = 35
                invoke fail_at
            end
            addr_stack @a0, frame.w
            a1 = 800
            a2 = 10
            a3 = sv2
            invoke win.win_csd_hit_test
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
            invoke win.win_csd_hit_test
            if r0 ~= wabi.WIN_HIT_CAPTION then
                a0 = 37
                invoke fail_at
            end
            addr_stack @a0, frame.w
            a1 = 2
            a2 = 300
            a3 = sv2
            invoke win.win_csd_hit_test
            if r0 ~= wabi.WIN_HIT_CLIENT then
                a0 = 38
                invoke fail_at
            end

            // ---- Test 4: Closed Window Guards & Idempotent Close ----
            addr_stack @a0, frame.w
            invoke win.win_state
            if r0 ~= 0 then
                a0 = 40
                invoke fail_at
            end
            addr_stack @a0, frame.w
            invoke win.win_has_blur
            if r0 ~= 0 then
                a0 = 41
                invoke fail_at
            end
            addr_stack @a0, frame.w
            addr_stack @a1, frame.ev_out
            invoke win.win_next_event
            movi @t0, wabi.WIN_ECLOSED
            if r0 ~= t0 then
                a0 = 42
                invoke fail_at
            end
            addr_stack @a0, frame.w
            invoke win.win_close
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
            invoke win.win_open
            movi @t0, wabi.WIN_ENOMEM
            if r0 ~= t0 then
                a0 = 44
                invoke fail_at
            end

            // 5b: sufficient backend_bytes without WIN_CFG_ALLOW_LEGACY -> WIN_EUNSUPPORTED
            movi @t0, win.WIN_BACKEND_BYTES
            mem64[stack + frame.w + wabi.Window.backend_bytes] = t0
            addr_stack @a0, frame.w
            addr_stack @a1, frame.cfg
            addr.near @a2, rw_evq
            invoke win.win_open
            movi @t0, wabi.WIN_EUNSUPPORTED
            if r0 ~= t0 then
                a0 = 45
                invoke fail_at
            end

            // 5c: WIN_CFG_ALLOW_LEGACY with empty envp -> lwin.win_open receives exact (lw, inp, envp, 640, 480, title)
            // and records width=640, height=480 before returning -ENOENT -> WIN_EIO (would crash/swap if args scrambled!)
            t0 = wabi.WIN_CFG_ALLOW_LEGACY
            mem32[stack + frame.cfg + wabi.WinConfig.flags] = t0:32
            addr_stack @a0, frame.w
            addr_stack @a1, frame.cfg
            addr.near @a2, rw_evq
            invoke win.win_open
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

            a0 = 0
            invoke sys_exit_group
        end
    end

align 8
empty_envp:     qword 0
str_test_title: byte "Win64Test", 0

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

"$KY" build --target sysv_x64 -I "$ROOT" "$TMP/win_rt_test.asm" -o "$TMP/win_rt_x64"
"$KY" build --target aapcs64  -I "$ROOT" "$TMP/win_rt_test.asm" -o "$TMP/win_rt_a64"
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
