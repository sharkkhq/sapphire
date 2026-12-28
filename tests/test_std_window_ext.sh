#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/sapphire"
HOST_ARCH="$(uname -m)"

TMP="$(mktemp -d /tmp/opencode/test_std_window_ext.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Direct --contracts --lint --fmt --pin-safe Across All 7 Windowing Modules ==="
"$KY" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/abi/window.asm" >/dev/null
"$KY" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/window.asm" >/dev/null
"$KY" check --target darwin_a64,darwin_x64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/macos_window.asm" >/dev/null
"$KY" check --target win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/win32_csd.asm" >/dev/null
"$KY" check --target win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/win32_window.asm" >/dev/null
"$KY" check --target sysv_x64,aapcs64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/wayland.asm" >/dev/null
"$KY" check --target sysv_x64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/x11.asm" >/dev/null
echo "PASS: Direct --contracts --lint --fmt --pin-safe clean (0 findings) on all 7 modules."

echo "=== 2. Combined 6-ABI Pin-Safe Contract Proofs ==="
cat > "$TMP/chk_all6.asm" <<'EOF'
import "std/os/window.asm" as win
if_abi linux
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

OUT=$("$KY" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --contracts --pin-safe "$TMP/chk_all6.asm" 2>&1)
CLEAN_CNT=$(printf '%s\n' "$OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)
if [ "$CLEAN_CNT" -ne 6 ]; then
	printf '%s\n' "$OUT"
	echo "FAIL: expected 0 violated, 0 unproven, 0 findings on all 6 ABIs (got $CLEAN_CNT)"
	exit 1
fi
echo "PASS: All 6 ABIs (sysv_x64, aapcs64, darwin_a64, darwin_x64, win64_x64, win64_a64) -> 100% PROVEN, 0 findings."

echo "=== 3. Hydro FFI Verification (./hydro check on all 21 std/os/window.asm functions) ==="
if [ -x "$ROOT/hydro" ]; then
	cat > "$TMP/check_win.hydro" <<'EOF'
import "std/abi/window.asm" as wabi
import "std/os/window.asm" as win

region text
	function smoke_a(w: *wabi.Window, cfg: *const wabi.WinConfig, q: *wabi.WinEventQueue, ev: *wabi.InputEvent): i64
		local r0: i64 = win.evq_init(q)
		local r1: i64 = win.evq_push(q, ev)
		local r2: i64 = win.evq_pop(q, ev)
		local hit: u32 = win.csd_hit_test(w, 10, 10, 6)
		local st: u32 = win.state(w)
		local bl: u32 = win.has_blur(w)
		local sc: u32 = win.backing_scale(w)
		local fd: i64 = win.poll_fd(w)
		local r4: i64 = win.open(w, cfg, q)
		local r5: i64 = win.set_config(w, hit + st + bl + sc)
		local r6: i64 = win.pump(w)
		local r7: i64 = win.check_resize(w, 1920, 1080)
		local r8: i64 = win.next_event(w, ev)
		local r9: i64 = win.close(w)
		return r0 + r1 + r2 + fd + r4 + r5 + r6 + r7 + r8 + r9
	end

	function smoke_b(w: *wabi.Window, surf: *const wabi.Surface, dmg: *const wabi.DamageRect, nh: *wabi.WinNativeHandle, buf: *u8): isize
		local r0: i64 = win.surface_validate(surf)
		local r1: i64 = win.present(w, surf, dmg, 0)
		local r2: i64 = win.set_title(w, buf)
		local r3: i64 = win.op(w, 6, 0)
		local r4: i64 = win.native_handle(w, nh)
		local r5: i64 = win.clipboard_set(w, buf, 4)
		if r0 + r1 + r2 + r3 + r4 + r5 < 0 then
			return -1
		end
		return win.clipboard_get(w, buf, 4)
	end
end
EOF
	hydro_out=$("$ROOT/hydro" check "$TMP/check_win.hydro")
	if [ "$hydro_out" != "ok" ]; then
		echo "FAIL: ./hydro check returned: $hydro_out"
		exit 1
	fi
	echo "PASS: ./hydro check passed for all 21 exported std/os/window.asm functions (ok)!"
fi

echo "=== 4. Dual-Arch Live Runtime Tests (Issues #131 & #142) ==="
cat > "$TMP/win_ext_rt.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as lsys
import "std/abi/wayland.asm" as wl_abi
import "std/abi/window.asm" as wabi
import "std/mem.hydro" as mem
import "std/os/linux.asm" as sys
import "std/os/wayland.asm" as wl
import "std/os/x11.asm" as x11_os
import "std/os/linux_window.asm" as lwin
import "std/os/window.asm" as win

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

emit win.text
emit mem.text
emit sys.text
emit sys.ipc
emit sys.net
emit wl.text
emit x11_os.text
emit lwin.text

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
		sys_trap lsys.SYS_EXIT_GROUP
	end

align 4
fail_at:
	do
		invoke sys_exit_group
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv0 @ abi.s0, sv1 @ abi.s1

		frame locals(cfg: wabi.WinConfig, w: wabi.Window, ev: wabi.InputEvent, nh: wabi.WinNativeHandle, clip_out: u8[64]), align 16
			// ---- Test 1: Linux window.open WITHOUT WIN_CFG_ALLOW_LEGACY (Issue #142) ----
			t0 = wabi.WinConfig.SIZE
			mem32[stack + frame.cfg + wabi.WinConfig.size] = t0:32
			t0 = 800
			mem32[stack + frame.cfg + wabi.WinConfig.width] = t0:32
			t0 = 600
			mem32[stack + frame.cfg + wabi.WinConfig.height] = t0:32
			t0 = 0                                      // flags = 0 (NO WIN_CFG_ALLOW_LEGACY!)
			mem32[stack + frame.cfg + wabi.WinConfig.flags] = t0:32
			mem32[stack + frame.cfg + wabi.WinConfig.backdrop] = t0:32
			mem32[stack + frame.cfg + wabi.WinConfig.titlebar_h] = t0:32
			mem64[stack + frame.cfg + wabi.WinConfig.app_id_utf8_z] = t0
			addr.near @t0, str_title
			mem64[stack + frame.cfg + wabi.WinConfig.title_utf8_z] = t0
			addr.near @t0, empty_envp
			mem64[stack + frame.cfg + wabi.WinConfig.platform_ctx] = t0

			addr.near @sv1, rw_backend
			mem64[stack + frame.w + wabi.Window.backend_storage] = sv1
			movi @t0, win.WIN_BACKEND_BYTES
			mem64[stack + frame.w + wabi.Window.backend_bytes] = t0

			addr_stack @a0, frame.w
			addr_stack @a1, frame.cfg
			addr.near @a2, rw_evq
			invoke win.open
			movi @t0, wabi.WIN_EIO                      // Must NOT be WIN_EUNSUPPORTED!
			if r0 ~= t0 then
				a0 = 10
				invoke fail_at
			end
			t0:32 = mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.width]
			if t0:32 ~= 800 then
				a0 = 11
				invoke fail_at
			end

			// ---- Test 2: Simulated Wayland window -> WinNativeHandle, backing_scale, 5K EV_RESIZE (5120x2880), EV_TEXT, buttons 1..5, scroll, focus, cursor mode & EVF_RELATIVE ----
			addr.near @a0, rw_evq
			invoke win.evq_init
			t0 = wabi.WIN_BACKEND_WAYLAND
			mem32[stack + frame.w + wabi.Window.backend_id] = t0:32
			t0 = 1280
			mem32[stack + frame.w + wabi.Window.client_w] = t0:32
			mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.width] = t0:32
			t0 = 720
			mem32[stack + frame.w + wabi.Window.client_h] = t0:32
			mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.height] = t0:32
			t0 = lwin.LINUX_WIN_WAYLAND
			mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.backend] = t0:32
			movi @t0, -1
			mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.storage + wl.WlWindow.fd] = t0:32
			movi @t0, 512                               // 2.0x HiDPI scale_q8
			movi @t1, win.LinuxWinAdapter.lw + lwin.LinuxWindow.storage + wl.WlWindow.scale_q8
			t1 += sv1
			mem32[t1] = t0:32

			// 2a: native_handle on Wayland
			addr_stack @a0, frame.w
			addr_stack @a1, frame.nh
			invoke win.native_handle
			if r0 ~= 0 then
				a0 = 20
				invoke fail_at
			end
			t0:32 = mem32[stack + frame.nh + wabi.WinNativeHandle.backend_id]
			if t0:32 ~= wabi.WIN_BACKEND_WAYLAND then
				a0 = 21
				invoke fail_at
			end
			t0 = mem64[stack + frame.nh + wabi.WinNativeHandle.window]
			if t0 ~= wl_abi.WL_ID_SURFACE then
				a0 = 22
				invoke fail_at
			end

			// 2b: backing_scale returns 512 (2.0x)
			addr_stack @a0, frame.w
			invoke win.backing_scale
			if r0 ~= 512 then
				a0 = 23
				invoke fail_at
			end

			// 2c: Inject Wayland FIFO events (key 'a' press -> EV_KEY.c='a' + EV_TEXT='a', BTN_BACK(8)->4, BTN_FORWARD(16)->5, scroll, focus out)
			// Use wl.push_ev directly on the embedded WlWindow!
			movi @sv0, win.LinuxWinAdapter.lw + lwin.LinuxWindow.storage
			sv0 += sv1
			t0 = 0
			mem32[sv0 + wl.WlWindow.ev_head] = t0:32
			mem32[sv0 + wl.WlWindow.ev_tail] = t0:32

			// Key 'a' (evdev=30) press, mods=0 -> EV_KEY(a=30, c='a') + EV_TEXT(a='a')
			t0 = wl_abi.WIN_EV_KEY
			mem32[stack + frame.ev + wl_abi.InputEvent.type] = t0:32
			t0 = 30
			mem32[stack + frame.ev + wl_abi.InputEvent.code] = t0:32
			t0 = 1
			mem32[stack + frame.ev + wl_abi.InputEvent.val] = t0:32
			t0 = 0
			mem32[stack + frame.ev + wl_abi.InputEvent.aux] = t0:32
			mem32[stack + frame.ev + wl_abi.InputEvent.mods] = t0:32
			mem32[stack + frame.ev + wl_abi.InputEvent.time] = t0:32
			a0 = sv0
			addr_stack @a1, frame.ev
			invoke wl.push_ev

			// BTN_BACK (bit 8) press -> EV_POINTER_BUTTON(c=4)
			t0 = wl_abi.WIN_EV_BUTTON
			mem32[stack + frame.ev + wl_abi.InputEvent.type] = t0:32
			t0 = 8
			mem32[stack + frame.ev + wl_abi.InputEvent.code] = t0:32
			t0 = 1
			mem32[stack + frame.ev + wl_abi.InputEvent.val] = t0:32
			a0 = sv0
			addr_stack @a1, frame.ev
			invoke wl.push_ev

			// BTN_FORWARD (bit 16) press -> EV_POINTER_BUTTON(c=5)
			t0 = 16
			mem32[stack + frame.ev + wl_abi.InputEvent.code] = t0:32
			a0 = sv0
			addr_stack @a1, frame.ev
			invoke wl.push_ev

			// Vertical scroll (+2560 legacy 24.8 fixed -> +120 = +1 detent down)
			t0 = wl_abi.WIN_EV_SCROLL
			mem32[stack + frame.ev + wl_abi.InputEvent.type] = t0:32
			t0 = 0
			mem32[stack + frame.ev + wl_abi.InputEvent.code] = t0:32
			movi @t0, 2560
			mem32[stack + frame.ev + wl_abi.InputEvent.val] = t0:32
			a0 = sv0
			addr_stack @a1, frame.ev
			invoke wl.push_ev

			// Focus out (val=0)
			t0 = wl_abi.WIN_EV_FOCUS
			mem32[stack + frame.ev + wl_abi.InputEvent.type] = t0:32
			t0 = 0
			mem32[stack + frame.ev + wl_abi.InputEvent.val] = t0:32
			a0 = sv0
			addr_stack @a1, frame.ev
			invoke wl.push_ev

			// Relative motion (code=1, dx=-7, dy=13)
			t0 = wl_abi.WIN_EV_MOTION
			mem32[stack + frame.ev + wl_abi.InputEvent.type] = t0:32
			t0 = 1
			mem32[stack + frame.ev + wl_abi.InputEvent.code] = t0:32
			movi @t0, -7
			mem32[stack + frame.ev + wl_abi.InputEvent.val] = t0:32
			t0 = 13
			mem32[stack + frame.ev + wl_abi.InputEvent.aux] = t0:32
			a0 = sv0
			addr_stack @a1, frame.ev
			invoke wl.push_ev

			// Pump window -> translates all injected events!
			addr_stack @a0, frame.w
			invoke win.pump
			if r0 ~= 0 then
				a0 = 24
				invoke fail_at
			end

			// Pop 1: EV_KEY(a=30, c='a'=97)
			addr_stack @a0, frame.w
			addr_stack @a1, frame.ev
			invoke win.next_event
			if r0 ~= 1 then
				a0 = 25
				invoke fail_at
			end
			t0:32 = mem32[stack + frame.ev + wabi.InputEvent.kind]
			if t0:32 ~= wabi.EV_KEY then
				a0 = 26
				invoke fail_at
			end
			t0:32 = mem32[stack + frame.ev + wabi.InputEvent.c]
			if t0:32 ~= 97 then
				a0 = 27
				invoke fail_at
			end

			// Pop 2: EV_TEXT(a='a'=97)
			addr_stack @a0, frame.w
			addr_stack @a1, frame.ev
			invoke win.next_event
			if r0 ~= 1 then
				a0 = 28
				invoke fail_at
			end
			t0:32 = mem32[stack + frame.ev + wabi.InputEvent.kind]
			if t0:32 ~= wabi.EV_TEXT then
				a0 = 29
				invoke fail_at
			end
			t0:32 = mem32[stack + frame.ev + wabi.InputEvent.a]
			if t0:32 ~= 97 then
				a0 = 30
				invoke fail_at
			end

			// Pop 3: EV_POINTER_BUTTON(c=BTN_BACK=4)
			addr_stack @a0, frame.w
			addr_stack @a1, frame.ev
			invoke win.next_event
			if r0 ~= 1 then
				a0 = 31
				invoke fail_at
			end
			t0:32 = mem32[stack + frame.ev + wabi.InputEvent.c]
			if t0:32 ~= wabi.BTN_BACK then
				a0 = 32
				invoke fail_at
			end

			// Pop 4: EV_POINTER_BUTTON(c=BTN_FORWARD=5)
			addr_stack @a0, frame.w
			addr_stack @a1, frame.ev
			invoke win.next_event
			if r0 ~= 1 then
				a0 = 33
				invoke fail_at
			end
			t0:32 = mem32[stack + frame.ev + wabi.InputEvent.c]
			if t0:32 ~= wabi.BTN_FORWARD then
				a0 = 34
				invoke fail_at
			end

			// Pop 5: EV_POINTER_AXIS(a=120)
			addr_stack @a0, frame.w
			addr_stack @a1, frame.ev
			invoke win.next_event
			if r0 ~= 1 then
				a0 = 35
				invoke fail_at
			end
			t0:32 = mem32[stack + frame.ev + wabi.InputEvent.kind]
			if t0:32 ~= wabi.EV_POINTER_AXIS then
				a0 = 36
				invoke fail_at
			end
			t0:32 = mem32[stack + frame.ev + wabi.InputEvent.a]
			if t0:32 ~= 120 then
				a0 = 37
				invoke fail_at
			end

			// Pop 6: EV_FOCUS(flags=0)
			addr_stack @a0, frame.w
			addr_stack @a1, frame.ev
			invoke win.next_event
			if r0 ~= 1 then
				a0 = 38
				invoke fail_at
			end
			t0:32 = mem32[stack + frame.ev + wabi.InputEvent.kind]
			if t0:32 ~= wabi.EV_FOCUS then
				a0 = 39
				invoke fail_at
			end
			t0:32 = mem32[stack + frame.ev + wabi.InputEvent.flags]
			if t0:32 ~= 0 then
				a0 = 40
				invoke fail_at
			end

			// Pop 7: EV_POINTER_MOTION(flags=EVF_RELATIVE, c=-7, d=13)
			addr_stack @a0, frame.w
			addr_stack @a1, frame.ev
			invoke win.next_event
			if r0 ~= 1 then
				a0 = 41
				invoke fail_at
			end
			t0:32 = mem32[stack + frame.ev + wabi.InputEvent.flags]
			if t0:32 ~= wabi.EVF_RELATIVE then
				a0 = 42
				invoke fail_at
			end
			t0 = smem32[stack + frame.ev + wabi.InputEvent.c]
			movi @t1, -7
			if t0 ~= t1 then
				a0 = 43
				invoke fail_at
			end
			t0 = smem32[stack + frame.ev + wabi.InputEvent.d]
			if t0 ~= 13 then
				a0 = 44
				invoke fail_at
			end

			// ---- Test 3: WIN_OP_SET_CURSOR_MODE, WIN_OP_WARP_POINTER, WIN_OP_TOGGLE_FULLSCREEN & 5K EV_RESIZE on X11 ----
			// Wayland WARP_POINTER -> WIN_EUNSUPPORTED
			addr_stack @a0, frame.w
			a1 = wabi.WIN_OP_WARP_POINTER
			a2 = 100
			invoke win.op
			movi @t0, wabi.WIN_EUNSUPPORTED
			if r0 ~= t0 then
				a0 = 50
				invoke fail_at
			end

			// Invalid cursor mode (99) -> WIN_EINVAL
			addr_stack @a0, frame.w
			a1 = wabi.WIN_OP_SET_CURSOR_MODE
			a2 = 99
			invoke win.op
			movi @t0, wabi.WIN_EINVAL
			if r0 ~= t0 then
				a0 = 51
				invoke fail_at
			end

			// Valid cursor modes (LOCKED=2, NORMAL=0) -> 0
			addr_stack @a0, frame.w
			a1 = wabi.WIN_OP_SET_CURSOR_MODE
			a2 = wabi.CURSOR_MODE_LOCKED
			invoke win.op
			if r0 ~= 0 then
				a0 = 52
				invoke fail_at
			end
			addr_stack @a0, frame.w
			a1 = wabi.WIN_OP_SET_CURSOR_MODE
			a2 = wabi.CURSOR_MODE_NORMAL
			invoke win.op
			if r0 ~= 0 then
				a0 = 53
				invoke fail_at
			end

			// Switch simulated backend to X11 (fd=-1, wid=0x1234, root_win=0x56)
			t0 = wabi.WIN_BACKEND_X11
			mem32[stack + frame.w + wabi.Window.backend_id] = t0:32
			t0 = lwin.LINUX_WIN_X11
			mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.backend] = t0:32
			movi @t0, -1
			mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.storage + x11_os.X11Window.fd] = t0:32
			movi @t0, 0x1234
			mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.storage + x11_os.X11Window.wid] = t0:32
			t0 = 0x56
			mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.storage + x11_os.X11Window.root_win] = t0:32
			t0 = 0
			mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.storage + x11_os.X11Window.ev_count] = t0:32
			mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.storage + x11_os.X11Window.scale_q8] = t0:32

			// X11 native_handle
			addr_stack @a0, frame.w
			addr_stack @a1, frame.nh
			invoke win.native_handle
			if r0 ~= 0 then
				a0 = 54
				invoke fail_at
			end
			t0 = mem64[stack + frame.nh + wabi.WinNativeHandle.window]
			movi @t1, 0x1234
			if t0 ~= t1 then
				a0 = 55
				invoke fail_at
			end
			t0 = mem64[stack + frame.nh + wabi.WinNativeHandle.extra]
			if t0 ~= 0x56 then
				a0 = 56
				invoke fail_at
			end

			// X11 WARP_POINTER (x=320, y=240)
			addr_stack @a0, frame.w
			a1 = wabi.WIN_OP_WARP_POINTER
			movi @a2, (240 << 32) | 320
			invoke win.op
			if r0 ~= 0 then
				a0 = 57
				invoke fail_at
			end
			t0:32 = mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.storage + x11_os.X11Window.last_mx]
			if t0:32 ~= 320 then
				a0 = 58
				invoke fail_at
			end
			t0:32 = mem32[sv1 + win.LinuxWinAdapter.lw + lwin.LinuxWindow.storage + x11_os.X11Window.last_my]
			if t0:32 ~= 240 then
				a0 = 59
				invoke fail_at
			end

			// 5K resize (5120x2880 > old 4096 clamp!) via pump -> EV_RESIZE(a=5120, b=2880, c=256)
			movi @t1, win.LinuxWinAdapter.inp
			t1 += sv1
			t0 = 1
			mem32[t1 + wl_abi.LinuxInput.resized] = t0:32
			movi @t0, 5120
			mem32[t1 + wl_abi.LinuxInput.client_w] = t0:32
			movi @t0, 2880
			mem32[t1 + wl_abi.LinuxInput.client_h] = t0:32
			addr_stack @a0, frame.w
			invoke win.pump
			if r0 ~= 0 then
				a0 = 60
				invoke fail_at
			end
			addr_stack @a0, frame.w
			addr_stack @a1, frame.ev
			invoke win.next_event
			if r0 ~= 1 then
				a0 = 61
				invoke fail_at
			end
			t0:32 = mem32[stack + frame.ev + wabi.InputEvent.kind]
			if t0:32 ~= wabi.EV_RESIZE then
				a0 = 62
				invoke fail_at
			end
			t0:32 = mem32[stack + frame.ev + wabi.InputEvent.a]
			movi @t1, 5120
			if t0:32 ~= t1:32 then
				a0 = 63
				invoke fail_at
			end
			t0:32 = mem32[stack + frame.ev + wabi.InputEvent.b]
			movi @t1, 2880
			if t0:32 ~= t1:32 then
				a0 = 64
				invoke fail_at
			end
			t0:32 = mem32[stack + frame.ev + wabi.InputEvent.c]
			if t0:32 ~= wabi.WIN_SCALE_1X then
				a0 = 65
				invoke fail_at
			end

			// ---- Test 4: UTF-8 clipboard_set / clipboard_get round-trip ----
			addr_stack @a0, frame.w
			addr.near @a1, str_clip
			a2 = 13                                     // "Sapphire UTF8"
			invoke win.clipboard_set
			if r0 ~= 0 then
				a0 = 70
				invoke fail_at
			end
			addr_stack @a0, frame.w
			addr_stack @a1, frame.clip_out
			a2 = 64
			invoke win.clipboard_get
			if r0 ~= 13 then
				a0 = 71
				invoke fail_at
			end
			addr_stack @a0, frame.clip_out
			addr.near @a1, str_clip
			a2 = 13
			invoke mem.eq
			if r0 == 0 then
				a0 = 72
				invoke fail_at
			end

			// Truncated clipboard_get (cap=8) -> returns 8
			addr_stack @a0, frame.w
			addr_stack @a1, frame.clip_out
			a2 = 8
			invoke win.clipboard_get
			if r0 ~= 8 then
				a0 = 73
				invoke fail_at
			end

			a0 = 0
			invoke sys_exit_group
		end
	end

align 8
empty_envp: qword 0
str_title:  byte "WinExtTest", 0
str_clip:   byte "Sapphire UTF8", 0

align 0x1000
text_end:
align 16
rw_evq:     fill wabi.WinEventQueue.SIZE, 0
align 16
rw_backend: fill win.WIN_BACKEND_BYTES, 0
mem_end:
EOF

"$KY" build --target sysv_x64 "$TMP/win_ext_rt.asm" -o "$TMP/win_ext_x64"
"$KY" build --target aapcs64  "$TMP/win_ext_rt.asm" -o "$TMP/win_ext_a64"
chmod +x "$TMP/win_ext_x64" "$TMP/win_ext_a64"

if [ "$HOST_ARCH" = "x86_64" ]; then
	"$TMP/win_ext_x64"
	echo "PASS: Native sysv_x64 live runtime tests passed (open w/o legacy flag, WinNativeHandle, 5K EV_RESIZE + backing_scale_q8, EV_TEXT, buttons 1..5, scroll, focus, cursor mode + EVF_RELATIVE, warp, clipboard)."
	QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
	if [ -n "$QEMU_A64" ]; then
		"$QEMU_A64" "$TMP/win_ext_a64"
		echo "PASS: Emulated aapcs64 live runtime tests passed."
	fi
elif [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
	"$TMP/win_ext_a64"
	echo "PASS: Native aapcs64 live runtime tests passed."
fi

echo "=== ALL STD/OS/WINDOW EXTENDED TESTS (#123, #124, #131, #142) PASSED ==="
