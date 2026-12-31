#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/sapphire"
HOST_ARCH="$(uname -m)"

TMP="$(mktemp -d /tmp/opencode/test_std_window_dpi.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Contract, Lint, Format & Pin-Safety Checks (win64_{x64,a64}, darwin_{x64,a64}) ==="
"$KY" check --target win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/win32_csd.asm" >/dev/null
"$KY" check --target darwin_x64,darwin_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/macos_window.asm" >/dev/null
"$KY" check --target sysv_x64,aapcs64,darwin_x64,darwin_a64,win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/host_exe.asm" >/dev/null

cat > "$TMP/chk_backends.asm" <<'EOF'
import "std/os/window.asm" as win
if_abi win64
	import "std/os/win32_csd.asm" as wcsd
elseif_abi darwin
	import "std/os/macos_window.asm" as mac
end
org 0x400000
emit win.text
if_abi win64
	emit wcsd.text
elseif_abi darwin
	emit mac.text
end
EOF

OUT=$("$KY" check --target win64_x64,win64_a64,darwin_x64,darwin_a64 --contracts --pin-safe "$TMP/chk_backends.asm" 2>&1)
CLEAN_CNT=$(printf '%s\n' "$OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)
if [ "$CLEAN_CNT" -ne 4 ]; then
	printf '%s\n' "$OUT"
	echo "FAIL: expected 4 clean targets (got $CLEAN_CNT)"
	exit 1
fi
echo "PASS: win64_x64, win64_a64, darwin_x64, darwin_a64 contracts, lint, fmt & pin-safety 100% clean."

# ---- 2. Live Mock-Proc Win32 DPI Runtime Payload (win64_x64 & win64_a64) ----
cat > "$TMP/win32_dpi_payload.asm" <<'EOF'
import "std/abi/win32.asm" as w32
import "std/abi/window.asm" as wabi
import "std/os/win32_csd.asm" as wcsd

org 0x500000

entry:
	if_arch x86_64
		jmp run_tests_x64
	elseif_arch aarch64
		b run_tests_a64
	end

emit wcsd.text

// ---- Mock Win32 Procs (win64_x64 & win64_a64) ----
align 16
mock_set_dpi_ctx:
	if_arch x86_64
		inc dword [rel g_dpi_ctx_calls]
		mov eax, 1
		ret
	elseif_arch aarch64
		adr x9, g_dpi_ctx_calls
		ldr w10, [x9]
		add w10, w10, 1
		str w10, [x9]
		mov x0, 1
		ret
	end

align 16
mock_register_class:
	// ATOM RegisterClassExA(const WNDCLASSEXA* wc)
	if_arch x86_64
		mov rax, [rcx + w32.WndClassExA.lpfn_wnd_proc]
		mov [rel g_reg_wnd_proc], rax
		mov eax, 1
		ret
	elseif_arch aarch64
		ldr x10, [x0, w32.WndClassExA.lpfn_wnd_proc]
		adr x9, g_reg_wnd_proc
		str x10, [x9]
		mov x0, 1
		ret
	end

align 16
mock_set_window_long_ptr:
	// LONG_PTR SetWindowLongPtrA(HWND, int idx, LONG_PTR val)
	if_arch x86_64
		cmp edx, w32.GWLP_USERDATA
		jne .mswl_done_x64
		mov [rel g_userdata], r8
	.mswl_done_x64:
		xor eax, eax
		ret
	elseif_arch aarch64
		mov w9, w32.GWLP_USERDATA
		cmp w1, w9
		b.ne .mswl_done_a64
		adr x9, g_userdata
		str x2, [x9]
	.mswl_done_a64:
		mov x0, 0
		ret
	end

align 16
mock_get_window_long_ptr:
	// LONG_PTR GetWindowLongPtrA(HWND, int idx)
	if_arch x86_64
		xor eax, eax
		cmp edx, w32.GWLP_USERDATA
		jne .mgwl_done_x64
		mov rax, [rel g_userdata]
	.mgwl_done_x64:
		ret
	elseif_arch aarch64
		mov x0, 0
		mov w9, w32.GWLP_USERDATA
		cmp w1, w9
		b.ne .mgwl_done_a64
		adr x9, g_userdata
		ldr x0, [x9]
	.mgwl_done_a64:
		ret
	end

align 16
mock_def_window_proc:
	if_arch x86_64
		mov eax, 1
		ret
	elseif_arch aarch64
		mov x0, 1
		ret
	end

align 16
mock_host_wnd_proc:
	// Host WndProc thunk mirroring Milotic's _sp_w32_wnd_proc:
	// routes WM_NCCREATE to wcsd.wnd_proc, and resolves csd via GetWindowLongPtrA for wcsd.wnd_proc_msg.
	if_arch x86_64
		sub rsp, 56
		mov [rsp + 32], rcx
		mov [rsp + 40], rdx
		mov [rsp + 48], r8
		cmp edx, w32.WM_NCCREATE
		jne .mhwp_other_x64
		call wcsd.wnd_proc
		add rsp, 56
		ret
	.mhwp_other_x64:
		mov [rel g_tmp_lp], r9
		mov edx, w32.GWLP_USERDATA
		call mock_get_window_long_ptr
		test rax, rax
		jz .mhwp_fb_x64
		mov rcx, rax
		mov rdx, [rsp + 40]
		mov r8, [rsp + 48]
		mov r9, [rel g_tmp_lp]
		call wcsd.wnd_proc_msg
		add rsp, 56
		ret
	.mhwp_fb_x64:
		mov rcx, [rsp + 32]
		mov rdx, [rsp + 40]
		mov r8, [rsp + 48]
		mov r9, [rel g_tmp_lp]
		call wcsd.wnd_proc
		add rsp, 56
		ret
	elseif_arch aarch64
		stp x29, x30, [sp, -48]!
		mov x29, sp
		stp x19, x20, [sp, 16]
		stp x21, x22, [sp, 32]
		mov w9, w32.WM_NCCREATE
		cmp w1, w9
		b.ne .mhwp_other_a64
		bl wcsd.wnd_proc
		b .mhwp_ret_a64
	.mhwp_other_a64:
		mov x19, x0
		mov w20, w1
		mov x21, x2
		mov x22, x3
		mov w1, w32.GWLP_USERDATA
		bl mock_get_window_long_ptr
		cbz x0, .mhwp_fb_a64
		mov w1, w20
		mov x2, x21
		mov x3, x22
		bl wcsd.wnd_proc_msg
		b .mhwp_ret_a64
	.mhwp_fb_a64:
		mov x0, x19
		mov w1, w20
		mov x2, x21
		mov x3, x22
		bl wcsd.wnd_proc
	.mhwp_ret_a64:
		ldp x21, x22, [sp, 32]
		ldp x19, x20, [sp, 16]
		ldp x29, x30, [sp], 48
		ret
	end

align 16
mock_create_win:
	// CreateWindowExA(..., lpParam=csd): dispatches WM_NCCREATE to registered WndProc like real Win32
	if_arch x86_64
		sub rsp, 40
		mov rax, [rsp + 40 + 96]        // 12th arg: lpParam (csd)
		mov [rel g_cs], rax
		mov rax, [rel g_reg_wnd_proc]
		test rax, rax
		jz .mcw_ret_x64
		mov rcx, 0x12345                // hwnd
		mov edx, w32.WM_NCCREATE
		xor r8d, r8d
		lea r9, [rel g_cs]
		call rax
	.mcw_ret_x64:
		mov rax, 0x12345
		add rsp, 40
		ret
	elseif_arch aarch64
		stp x29, x30, [sp, -16]!
		mov x29, sp
		ldr x10, [sp, 16 + 24]          // 12th arg: lpParam (csd)
		adr x9, g_cs
		str x10, [x9]
		adr x9, g_reg_wnd_proc
		ldr x10, [x9]
		cbz x10, .mcw_ret_a64
		mov x0, 0x1234
		mov w1, w32.WM_NCCREATE
		mov x2, 0
		adr x3, g_cs
		blr x10
	.mcw_ret_a64:
		mov x0, 0x1234
		ldp x29, x30, [sp], 16
		ret
	end

align 16
mock_get_dpi:
	if_arch x86_64
		mov eax, [rel g_mock_dpi]
		ret
	elseif_arch aarch64
		adr x9, g_mock_dpi
		ldr w0, [x9]
		ret
	end

align 16
mock_set_window_pos:
	// BOOL SetWindowPos(HWND, HWND, int x, int y, int cx, int cy, UINT flags)
	if_arch x86_64
		inc dword [rel g_swp_calls]
		mov [rel g_swp_x], r8d
		mov [rel g_swp_y], r9d
		mov eax, [rsp + 40]
		mov [rel g_swp_cx], eax
		mov eax, [rsp + 48]
		mov [rel g_swp_cy], eax
		mov eax, [rsp + 56]
		mov [rel g_swp_flags], eax
		mov eax, 1
		ret
	elseif_arch aarch64
		adr x9, g_swp_calls
		ldr w10, [x9]
		add w10, w10, 1
		str w10, [x9]
		adr x9, g_swp_x
		str w2, [x9]
		adr x9, g_swp_y
		str w3, [x9]
		adr x9, g_swp_cx
		str w4, [x9]
		adr x9, g_swp_cy
		str w5, [x9]
		adr x9, g_swp_flags
		str w6, [x9]
		mov w0, 1
		ret
	end

align 16
mock_peek_msg:
	if_arch x86_64
		xor eax, eax
		ret
	elseif_arch aarch64
		mov x0, 0
		ret
	end

if_arch x86_64
align 16
run_tests_x64:
	sub rsp, 40

	// Wire mock proc tables
	lea rax, [rel mock_create_win]
	mov [rel g_procs + w32.Win32CsdProcs.create_window_ex_a], rax
	lea rax, [rel mock_peek_msg]
	mov [rel g_procs + w32.Win32CsdProcs.peek_message_a], rax

	lea rax, [rel mock_register_class]
	mov [rel g_ext + wcsd.Win32CsdExtProcs.register_class_ex_a], rax
	lea rax, [rel mock_def_window_proc]
	mov [rel g_ext + wcsd.Win32CsdExtProcs.def_window_proc_a], rax
	lea rax, [rel mock_set_window_long_ptr]
	mov [rel g_ext + wcsd.Win32CsdExtProcs.set_window_long_ptr_a], rax
	lea rax, [rel mock_get_window_long_ptr]
	mov [rel g_ext + wcsd.Win32CsdExtProcs.get_window_long_ptr_a], rax
	lea rax, [rel mock_set_dpi_ctx]
	mov [rel g_ext + wcsd.Win32CsdExtProcs.set_dpi_awareness_ctx], rax
	lea rax, [rel mock_get_dpi]
	mov [rel g_ext + wcsd.Win32CsdExtProcs.get_dpi_for_window], rax
	lea rax, [rel mock_set_window_pos]
	mov [rel g_ext + wcsd.Win32CsdExtProcs.set_window_pos], rax

	lea rax, [rel mock_host_wnd_proc]
	mov [rel g_tk + wcsd.Win32CsdToolkitProcs.wnd_proc], rax

	// ---- Test 1: open with WIN_CFG_LOGICAL_SIZE at 144 DPI (1.5x) — full-client CSD (no NC frame inflation) ----
	mov dword [rel g_mock_dpi], 144
	mov dword [rel g_swp_calls], 0
	mov qword [rel g_reg_wnd_proc], 0
	mov qword [rel g_userdata], 0
	mov qword [rel g_csd + wcsd.Win32CsdState.hwnd], 0
	lea rax, [rel g_procs]
	mov [rel g_csd + wcsd.Win32CsdState.procs], rax
	lea rcx, [rel g_csd]
	lea rdx, [rel g_ext]
	call wcsd.set_ext_procs
	lea rcx, [rel g_csd]
	lea rdx, [rel g_tk]
	call wcsd.set_toolkit_procs

	mov dword [rel g_cfg + wabi.WinConfig.size], wabi.WinConfig.SIZE
	mov dword [rel g_cfg + wabi.WinConfig.flags], wabi.WIN_CFG_LOGICAL_SIZE
	mov dword [rel g_cfg + wabi.WinConfig.width], 800
	mov dword [rel g_cfg + wabi.WinConfig.height], 600
	mov dword [rel g_evq + wabi.WinEventQueue.head], 0
	mov dword [rel g_evq + wabi.WinEventQueue.tail], 0
	mov dword [rel g_evq + wabi.WinEventQueue.mask], wabi.WIN_EVQ_MASK

	lea rcx, [rel g_csd]
	lea rdx, [rel g_cfg]
	lea r8, [rel g_evq]
	call wcsd.open
	test rax, rax
	js .fail_1
	cmp dword [rel g_csd + wcsd.Win32CsdState.backing_scale_q8], 384
	jne .fail_2
	cmp dword [rel g_csd + wcsd.Win32CsdState.width], 1200
	jne .fail_3
	cmp dword [rel g_csd + wcsd.Win32CsdState.height], 900
	jne .fail_4
	lea rax, [rel mock_host_wnd_proc]
	cmp [rel g_reg_wnd_proc], rax
	jne .fail_5
	lea rax, [rel g_csd]
	cmp [rel g_userdata], rax
	jne .fail_6
	cmp dword [rel g_swp_calls], 1
	jne .fail_9
	cmp dword [rel g_swp_cx], 1200
	jne .fail_10
	cmp dword [rel g_swp_cy], 900
	jne .fail_11
	cmp dword [rel g_swp_flags], 0x0016
	jne .fail_12

	// ---- Test 2: open with WIN_CFG_LOGICAL_SIZE at 192 DPI (2.0x) without toolkit_procs ----
	mov dword [rel g_mock_dpi], 192
	mov dword [rel g_swp_calls], 0
	mov qword [rel g_reg_wnd_proc], 0
	mov qword [rel g_csd + wcsd.Win32CsdState.hwnd], 0
	lea rcx, [rel g_csd]
	xor edx, edx
	call wcsd.set_toolkit_procs
	lea rcx, [rel g_csd]
	lea rdx, [rel g_cfg]
	lea r8, [rel g_evq]
	call wcsd.open
	test rax, rax
	js .fail_13
	cmp dword [rel g_csd + wcsd.Win32CsdState.backing_scale_q8], 512
	jne .fail_14
	cmp dword [rel g_csd + wcsd.Win32CsdState.width], 1600
	jne .fail_15
	cmp dword [rel g_csd + wcsd.Win32CsdState.height], 1200
	jne .fail_16
	lea rax, [rel wcsd.wnd_proc]
	cmp [rel g_reg_wnd_proc], rax
	jne .fail_7
	cmp dword [rel g_swp_calls], 1
	jne .fail_17
	cmp dword [rel g_swp_cx], 1600
	jne .fail_18
	cmp dword [rel g_swp_cy], 1200
	jne .fail_19

	// ---- Test 3: open WITHOUT WIN_CFG_LOGICAL_SIZE at 144 DPI (legacy physical pixels) ----
	mov dword [rel g_mock_dpi], 144
	mov dword [rel g_swp_calls], 0
	mov qword [rel g_csd + wcsd.Win32CsdState.hwnd], 0
	mov dword [rel g_cfg + wabi.WinConfig.flags], 0
	lea rcx, [rel g_csd]
	lea rdx, [rel g_tk]
	call wcsd.set_toolkit_procs
	lea rcx, [rel g_csd]
	lea rdx, [rel g_cfg]
	lea r8, [rel g_evq]
	call wcsd.open
	test rax, rax
	js .fail_20
	cmp dword [rel g_csd + wcsd.Win32CsdState.backing_scale_q8], 384
	jne .fail_21
	cmp dword [rel g_csd + wcsd.Win32CsdState.width], 800
	jne .fail_22
	cmp dword [rel g_csd + wcsd.Win32CsdState.height], 600
	jne .fail_23
	cmp dword [rel g_swp_calls], 0
	jne .fail_24

	// ---- Test 4: True WndProc WM_DPICHANGED delivery (direct to lpfn_wnd_proc, not dequeued) ----
	// Also verify WM_NCCALCSIZE -> 0 and WM_NCHITTEST -> HTCLIENT via registered WndProc.
	mov rcx, [rel g_csd + wcsd.Win32CsdState.hwnd]
	mov edx, w32.WM_NCCALCSIZE
	xor r8d, r8d
	xor r9d, r9d
	call [rel g_reg_wnd_proc]
	test rax, rax
	jnz .fail_8
	mov rcx, [rel g_csd + wcsd.Win32CsdState.hwnd]
	mov edx, w32.WM_NCHITTEST
	xor r8d, r8d
	xor r9d, r9d
	call [rel g_reg_wnd_proc]
	cmp eax, w32.HTCLIENT
	jne .fail_8

	mov dword [rel g_mock_dpi], 192
	mov dword [rel g_swp_calls], 0
	mov dword [rel g_evq + wabi.WinEventQueue.head], 0
	mov dword [rel g_evq + wabi.WinEventQueue.tail], 0
	mov dword [rel g_rect + 0], 100
	mov dword [rel g_rect + 4], 50
	mov dword [rel g_rect + 8], 1700
	mov dword [rel g_rect + 12], 1250
	mov rcx, [rel g_csd + wcsd.Win32CsdState.hwnd]
	mov edx, wcsd.WM_DPICHANGED
	mov r8, (192 << 16) | 192
	lea r9, [rel g_rect]
	call [rel g_reg_wnd_proc]
	test rax, rax
	jnz .fail_25
	cmp dword [rel g_csd + wcsd.Win32CsdState.backing_scale_q8], 512
	jne .fail_25
	cmp dword [rel g_csd + wcsd.Win32CsdState.width], 1600
	jne .fail_26
	cmp dword [rel g_csd + wcsd.Win32CsdState.height], 1200
	jne .fail_26
	cmp dword [rel g_swp_calls], 1
	jne .fail_26
	cmp dword [rel g_swp_x], 100
	jne .fail_27
	cmp dword [rel g_swp_y], 50
	jne .fail_28
	cmp dword [rel g_swp_cx], 1600
	jne .fail_29
	cmp dword [rel g_swp_cy], 1200
	jne .fail_30
	cmp dword [rel g_swp_flags], 0x0014
	jne .fail_31
	cmp dword [rel g_evq + wabi.WinEventQueue.head], 1
	jne .fail_32
	cmp dword [rel g_evq + wabi.WinEventQueue.events + wabi.InputEvent.kind], wabi.EV_RESIZE
	jne .fail_33
	cmp dword [rel g_evq + wabi.WinEventQueue.events + wabi.InputEvent.a], 1600
	jne .fail_33
	cmp dword [rel g_evq + wabi.WinEventQueue.events + wabi.InputEvent.b], 1200
	jne .fail_33
	cmp dword [rel g_evq + wabi.WinEventQueue.events + wabi.InputEvent.c], 512
	jne .fail_34

	// Pump right after WndProc WM_DPICHANGED at 192 DPI: must NOT duplicate EV_RESIZE
	lea rcx, [rel g_csd]
	lea rdx, [rel g_evq]
	call wcsd.pump
	cmp dword [rel g_evq + wabi.WinEventQueue.head], 1
	jne .fail_34

	// Direct WndProc WM_SIZE syncs client size and emits EV_RESIZE
	mov rcx, [rel g_csd + wcsd.Win32CsdState.hwnd]
	mov edx, w32.WM_SIZE
	xor r8d, r8d
	mov r9, (1080 << 16) | 1920
	call [rel g_reg_wnd_proc]
	cmp dword [rel g_csd + wcsd.Win32CsdState.width], 1920
	jne .fail_34
	cmp dword [rel g_csd + wcsd.Win32CsdState.height], 1080
	jne .fail_34
	cmp dword [rel g_evq + wabi.WinEventQueue.head], 2
	jne .fail_34

	// ---- Test 5: pump polls GetDpiForWindow for scale-only change & does not duplicate ----
	mov dword [rel g_mock_dpi], 288
	mov dword [rel g_evq + wabi.WinEventQueue.head], 0
	mov dword [rel g_evq + wabi.WinEventQueue.tail], 0
	lea rcx, [rel g_csd]
	lea rdx, [rel g_evq]
	call wcsd.pump
	test rax, rax
	jnz .fail_35
	cmp dword [rel g_csd + wcsd.Win32CsdState.backing_scale_q8], 768
	jne .fail_36
	cmp dword [rel g_evq + wabi.WinEventQueue.head], 1
	jne .fail_37
	cmp dword [rel g_evq + wabi.WinEventQueue.events + wabi.InputEvent.kind], wabi.EV_RESIZE
	jne .fail_38
	cmp dword [rel g_evq + wabi.WinEventQueue.events + wabi.InputEvent.c], 768
	jne .fail_39

	// Second pump with unchanged DPI: no duplicate EV_RESIZE
	lea rcx, [rel g_csd]
	lea rdx, [rel g_evq]
	call wcsd.pump
	cmp dword [rel g_evq + wabi.WinEventQueue.head], 1
	jne .fail_40

	xor eax, eax
	add rsp, 40
	ret

.fail_1:  mov eax, 1
	add rsp, 40
	ret
.fail_2:  mov eax, 2
	add rsp, 40
	ret
.fail_3:  mov eax, 3
	add rsp, 40
	ret
.fail_4:  mov eax, 4
	add rsp, 40
	ret
.fail_5:  mov eax, 5
	add rsp, 40
	ret
.fail_6:  mov eax, 6
	add rsp, 40
	ret
.fail_7:  mov eax, 7
	add rsp, 40
	ret
.fail_8:  mov eax, 8
	add rsp, 40
	ret
.fail_9:  mov eax, 9
	add rsp, 40
	ret
.fail_10: mov eax, 10
	add rsp, 40
	ret
.fail_11: mov eax, 11
	add rsp, 40
	ret
.fail_12: mov eax, 12
	add rsp, 40
	ret
.fail_13: mov eax, 13
	add rsp, 40
	ret
.fail_14: mov eax, 14
	add rsp, 40
	ret
.fail_15: mov eax, 15
	add rsp, 40
	ret
.fail_16: mov eax, 16
	add rsp, 40
	ret
.fail_17: mov eax, 17
	add rsp, 40
	ret
.fail_18: mov eax, 18
	add rsp, 40
	ret
.fail_19: mov eax, 19
	add rsp, 40
	ret
.fail_20: mov eax, 20
	add rsp, 40
	ret
.fail_21: mov eax, 21
	add rsp, 40
	ret
.fail_22: mov eax, 22
	add rsp, 40
	ret
.fail_23: mov eax, 23
	add rsp, 40
	ret
.fail_24: mov eax, 24
	add rsp, 40
	ret
.fail_25: mov eax, 25
	add rsp, 40
	ret
.fail_26: mov eax, 26
	add rsp, 40
	ret
.fail_27: mov eax, 27
	add rsp, 40
	ret
.fail_28: mov eax, 28
	add rsp, 40
	ret
.fail_29: mov eax, 29
	add rsp, 40
	ret
.fail_30: mov eax, 30
	add rsp, 40
	ret
.fail_31: mov eax, 31
	add rsp, 40
	ret
.fail_32: mov eax, 32
	add rsp, 40
	ret
.fail_33: mov eax, 33
	add rsp, 40
	ret
.fail_34: mov eax, 34
	add rsp, 40
	ret
.fail_35: mov eax, 35
	add rsp, 40
	ret
.fail_36: mov eax, 36
	add rsp, 40
	ret
.fail_37: mov eax, 37
	add rsp, 40
	ret
.fail_38: mov eax, 38
	add rsp, 40
	ret
.fail_39: mov eax, 39
	add rsp, 40
	ret
.fail_40: mov eax, 40
	add rsp, 40
	ret

elseif_arch aarch64
align 4
run_tests_a64:
	stp x29, x30, [sp, -16]!
	mov x29, sp

	adr x9, g_procs
	adr x10, mock_create_win
	str x10, [x9, w32.Win32CsdProcs.create_window_ex_a]
	adr x10, mock_peek_msg
	str x10, [x9, w32.Win32CsdProcs.peek_message_a]

	adr x9, g_ext
	adr x10, mock_register_class
	str x10, [x9, wcsd.Win32CsdExtProcs.register_class_ex_a]
	adr x10, mock_def_window_proc
	str x10, [x9, wcsd.Win32CsdExtProcs.def_window_proc_a]
	adr x10, mock_set_window_long_ptr
	str x10, [x9, wcsd.Win32CsdExtProcs.set_window_long_ptr_a]
	adr x10, mock_get_window_long_ptr
	str x10, [x9, wcsd.Win32CsdExtProcs.get_window_long_ptr_a]
	adr x10, mock_set_dpi_ctx
	str x10, [x9, wcsd.Win32CsdExtProcs.set_dpi_awareness_ctx]
	adr x10, mock_get_dpi
	str x10, [x9, wcsd.Win32CsdExtProcs.get_dpi_for_window]
	adr x10, mock_set_window_pos
	str x10, [x9, wcsd.Win32CsdExtProcs.set_window_pos]

	adr x9, g_tk
	adr x10, mock_host_wnd_proc
	str x10, [x9, wcsd.Win32CsdToolkitProcs.wnd_proc]

	// ---- Test 1: open with WIN_CFG_LOGICAL_SIZE at 144 DPI (1.5x) — full-client CSD ----
	adr x9, g_mock_dpi
	mov w10, 144
	str w10, [x9]
	adr x9, g_swp_calls
	str wzr, [x9]
	adr x9, g_reg_wnd_proc
	str xzr, [x9]
	adr x9, g_userdata
	str xzr, [x9]
	adr x9, g_csd
	str xzr, [x9, wcsd.Win32CsdState.hwnd]
	adr x10, g_procs
	str x10, [x9, wcsd.Win32CsdState.procs]
	adr x0, g_csd
	adr x1, g_ext
	bl wcsd.set_ext_procs
	adr x0, g_csd
	adr x1, g_tk
	bl wcsd.set_toolkit_procs

	adr x9, g_cfg
	mov w10, wabi.WinConfig.SIZE
	str w10, [x9, wabi.WinConfig.size]
	mov w10, wabi.WIN_CFG_LOGICAL_SIZE
	str w10, [x9, wabi.WinConfig.flags]
	mov w10, 800
	str w10, [x9, wabi.WinConfig.width]
	mov w10, 600
	str w10, [x9, wabi.WinConfig.height]
	adr x9, g_evq
	str wzr, [x9, wabi.WinEventQueue.head]
	str wzr, [x9, wabi.WinEventQueue.tail]
	mov w10, wabi.WIN_EVQ_MASK
	str w10, [x9, wabi.WinEventQueue.mask]

	adr x0, g_csd
	adr x1, g_cfg
	adr x2, g_evq
	bl wcsd.open
	mov x11, 1
	tbnz x0, 63, .fail_a64
	adr x9, g_csd
	ldr w10, [x9, wcsd.Win32CsdState.backing_scale_q8]
	mov x11, 2
	cmp w10, 384
	b.ne .fail_a64
	ldr w10, [x9, wcsd.Win32CsdState.width]
	mov x11, 3
	cmp w10, 1200
	b.ne .fail_a64
	ldr w10, [x9, wcsd.Win32CsdState.height]
	mov x11, 4
	cmp w10, 900
	b.ne .fail_a64
	adr x9, g_reg_wnd_proc
	ldr x10, [x9]
	adr x9, mock_host_wnd_proc
	mov x11, 5
	cmp x10, x9
	b.ne .fail_a64
	adr x9, g_userdata
	ldr x10, [x9]
	adr x9, g_csd
	mov x11, 6
	cmp x10, x9
	b.ne .fail_a64
	adr x9, g_swp_calls
	ldr w10, [x9]
	mov x11, 9
	cmp w10, 1
	b.ne .fail_a64
	adr x9, g_swp_cx
	ldr w10, [x9]
	mov x11, 10
	cmp w10, 1200
	b.ne .fail_a64
	adr x9, g_swp_cy
	ldr w10, [x9]
	mov x11, 11
	cmp w10, 900
	b.ne .fail_a64
	adr x9, g_swp_flags
	ldr w10, [x9]
	mov x11, 12
	cmp w10, 0x0016
	b.ne .fail_a64

	// ---- Test 2: open with WIN_CFG_LOGICAL_SIZE at 192 DPI (2.0x) without toolkit_procs ----
	adr x9, g_mock_dpi
	mov w10, 192
	str w10, [x9]
	adr x9, g_swp_calls
	str wzr, [x9]
	adr x9, g_reg_wnd_proc
	str xzr, [x9]
	adr x9, g_csd
	str xzr, [x9, wcsd.Win32CsdState.hwnd]
	adr x0, g_csd
	mov x1, 0
	bl wcsd.set_toolkit_procs
	adr x0, g_csd
	adr x1, g_cfg
	adr x2, g_evq
	bl wcsd.open
	mov x11, 13
	tbnz x0, 63, .fail_a64
	adr x9, g_csd
	ldr w10, [x9, wcsd.Win32CsdState.backing_scale_q8]
	mov x11, 14
	cmp w10, 512
	b.ne .fail_a64
	ldr w10, [x9, wcsd.Win32CsdState.width]
	mov x11, 15
	cmp w10, 1600
	b.ne .fail_a64
	ldr w10, [x9, wcsd.Win32CsdState.height]
	mov x11, 16
	cmp w10, 1200
	b.ne .fail_a64
	adr x9, g_reg_wnd_proc
	ldr x10, [x9]
	adr x9, wcsd.wnd_proc
	mov x11, 7
	cmp x10, x9
	b.ne .fail_a64
	adr x9, g_swp_calls
	ldr w10, [x9]
	mov x11, 17
	cmp w10, 1
	b.ne .fail_a64
	adr x9, g_swp_cx
	ldr w10, [x9]
	mov x11, 18
	cmp w10, 1600
	b.ne .fail_a64
	adr x9, g_swp_cy
	ldr w10, [x9]
	mov x11, 19
	cmp w10, 1200
	b.ne .fail_a64

	// ---- Test 3: open WITHOUT WIN_CFG_LOGICAL_SIZE at 144 DPI ----
	adr x9, g_mock_dpi
	mov w10, 144
	str w10, [x9]
	adr x9, g_swp_calls
	str wzr, [x9]
	adr x9, g_csd
	str xzr, [x9, wcsd.Win32CsdState.hwnd]
	adr x9, g_cfg
	str wzr, [x9, wabi.WinConfig.flags]
	adr x0, g_csd
	adr x1, g_tk
	bl wcsd.set_toolkit_procs
	adr x0, g_csd
	adr x1, g_cfg
	adr x2, g_evq
	bl wcsd.open
	mov x11, 20
	tbnz x0, 63, .fail_a64
	adr x9, g_csd
	ldr w10, [x9, wcsd.Win32CsdState.backing_scale_q8]
	mov x11, 21
	cmp w10, 384
	b.ne .fail_a64
	ldr w10, [x9, wcsd.Win32CsdState.width]
	mov x11, 22
	cmp w10, 800
	b.ne .fail_a64
	ldr w10, [x9, wcsd.Win32CsdState.height]
	mov x11, 23
	cmp w10, 600
	b.ne .fail_a64
	adr x9, g_swp_calls
	ldr w10, [x9]
	mov x11, 24
	cbnz w10, .fail_a64

	// ---- Test 4: True WndProc WM_DPICHANGED delivery (direct to lpfn_wnd_proc, not dequeued) ----
	adr x9, g_csd
	ldr x0, [x9, wcsd.Win32CsdState.hwnd]
	mov w1, w32.WM_NCCALCSIZE
	mov x2, 0
	mov x3, 0
	adr x9, g_reg_wnd_proc
	ldr x10, [x9]
	blr x10
	mov x11, 8
	cbnz x0, .fail_a64

	adr x9, g_csd
	ldr x0, [x9, wcsd.Win32CsdState.hwnd]
	mov w1, w32.WM_NCHITTEST
	mov x2, 0
	mov x3, 0
	adr x9, g_reg_wnd_proc
	ldr x10, [x9]
	blr x10
	mov x11, 8
	cmp w0, w32.HTCLIENT
	b.ne .fail_a64

	adr x9, g_mock_dpi
	mov w10, 192
	str w10, [x9]
	adr x9, g_swp_calls
	str wzr, [x9]
	adr x9, g_evq
	str wzr, [x9, wabi.WinEventQueue.head]
	str wzr, [x9, wabi.WinEventQueue.tail]
	adr x9, g_rect
	mov w10, 100
	str w10, [x9, 0]
	mov w10, 50
	str w10, [x9, 4]
	mov w10, 1700
	str w10, [x9, 8]
	mov w10, 1250
	str w10, [x9, 12]
	adr x9, g_csd
	ldr x0, [x9, wcsd.Win32CsdState.hwnd]
	mov w1, wcsd.WM_DPICHANGED
	movz x2, 192
	movk x2, 192, lsl 16
	adr x3, g_rect
	adr x9, g_reg_wnd_proc
	ldr x10, [x9]
	blr x10
	mov x11, 25
	cbnz x0, .fail_a64
	adr x9, g_csd
	ldr w10, [x9, wcsd.Win32CsdState.backing_scale_q8]
	mov x11, 25
	cmp w10, 512
	b.ne .fail_a64
	ldr w10, [x9, wcsd.Win32CsdState.width]
	mov x11, 26
	cmp w10, 1600
	b.ne .fail_a64
	ldr w10, [x9, wcsd.Win32CsdState.height]
	mov x11, 26
	cmp w10, 1200
	b.ne .fail_a64
	adr x9, g_swp_calls
	ldr w10, [x9]
	mov x11, 26
	cmp w10, 1
	b.ne .fail_a64
	adr x9, g_swp_x
	ldr w10, [x9]
	mov x11, 27
	cmp w10, 100
	b.ne .fail_a64
	adr x9, g_swp_y
	ldr w10, [x9]
	mov x11, 28
	cmp w10, 50
	b.ne .fail_a64
	adr x9, g_swp_cx
	ldr w10, [x9]
	mov x11, 29
	cmp w10, 1600
	b.ne .fail_a64
	adr x9, g_swp_cy
	ldr w10, [x9]
	mov x11, 30
	cmp w10, 1200
	b.ne .fail_a64
	adr x9, g_swp_flags
	ldr w10, [x9]
	mov x11, 31
	cmp w10, 0x0014
	b.ne .fail_a64
	adr x9, g_evq
	ldr w10, [x9, wabi.WinEventQueue.head]
	mov x11, 32
	cmp w10, 1
	b.ne .fail_a64
	ldr w10, [x9, wabi.WinEventQueue.events + wabi.InputEvent.kind]
	mov x11, 33
	cmp w10, wabi.EV_RESIZE
	b.ne .fail_a64
	ldr w10, [x9, wabi.WinEventQueue.events + wabi.InputEvent.a]
	mov x11, 33
	cmp w10, 1600
	b.ne .fail_a64
	ldr w10, [x9, wabi.WinEventQueue.events + wabi.InputEvent.b]
	mov x11, 33
	cmp w10, 1200
	b.ne .fail_a64
	ldr w10, [x9, wabi.WinEventQueue.events + wabi.InputEvent.c]
	mov x11, 34
	cmp w10, 512
	b.ne .fail_a64

	// Pump right after WndProc WM_DPICHANGED at 192 DPI: must NOT duplicate EV_RESIZE
	adr x0, g_csd
	adr x1, g_evq
	bl wcsd.pump
	adr x9, g_evq
	ldr w10, [x9, wabi.WinEventQueue.head]
	mov x11, 34
	cmp w10, 1
	b.ne .fail_a64

	// Direct WndProc WM_SIZE syncs client size and emits EV_RESIZE
	adr x9, g_csd
	ldr x0, [x9, wcsd.Win32CsdState.hwnd]
	mov w1, w32.WM_SIZE
	mov x2, 0
	movz x3, 1920
	movk x3, 1080, lsl 16
	adr x9, g_reg_wnd_proc
	ldr x10, [x9]
	blr x10
	adr x9, g_csd
	ldr w10, [x9, wcsd.Win32CsdState.width]
	mov x11, 34
	cmp w10, 1920
	b.ne .fail_a64
	ldr w10, [x9, wcsd.Win32CsdState.height]
	mov x11, 34
	cmp w10, 1080
	b.ne .fail_a64
	adr x9, g_evq
	ldr w10, [x9, wabi.WinEventQueue.head]
	mov x11, 34
	cmp w10, 2
	b.ne .fail_a64

	// ---- Test 5: pump polls GetDpiForWindow for scale-only change & no duplicates ----
	adr x9, g_mock_dpi
	mov w10, 288
	str w10, [x9]
	adr x9, g_evq
	str wzr, [x9, wabi.WinEventQueue.head]
	str wzr, [x9, wabi.WinEventQueue.tail]
	adr x0, g_csd
	adr x1, g_evq
	bl wcsd.pump
	mov x11, 35
	cbnz x0, .fail_a64
	adr x9, g_csd
	ldr w10, [x9, wcsd.Win32CsdState.backing_scale_q8]
	mov x11, 36
	cmp w10, 768
	b.ne .fail_a64
	adr x9, g_evq
	ldr w10, [x9, wabi.WinEventQueue.head]
	mov x11, 37
	cmp w10, 1
	b.ne .fail_a64
	ldr w10, [x9, wabi.WinEventQueue.events + wabi.InputEvent.kind]
	mov x11, 38
	cmp w10, wabi.EV_RESIZE
	b.ne .fail_a64
	ldr w10, [x9, wabi.WinEventQueue.events + wabi.InputEvent.c]
	mov x11, 39
	cmp w10, 768
	b.ne .fail_a64

	adr x0, g_csd
	adr x1, g_evq
	bl wcsd.pump
	adr x9, g_evq
	ldr w10, [x9, wabi.WinEventQueue.head]
	mov x11, 40
	cmp w10, 1
	b.ne .fail_a64

	mov x0, 0
	ldp x29, x30, [sp], 16
	ret

.fail_a64:
	mov x0, x11
	ldp x29, x30, [sp], 16
	ret
end

padto 0x20000
g_mock_dpi:      dword 96
g_dpi_ctx_calls: dword 0
g_swp_calls:     dword 0
g_swp_x:         dword 0
g_swp_y:         dword 0
g_swp_cx:        dword 0
g_swp_cy:        dword 0
g_swp_flags:     dword 0
align 16
g_reg_wnd_proc:  qword 0
g_userdata:      qword 0
g_tmp_lp:        qword 0
g_cs:            qword 0
g_rect:          fill 16, 0
g_msg:           fill w32.Msg.SIZE, 0
g_procs:         fill w32.Win32CsdProcs.SIZE, 0
g_ext:           fill wcsd.Win32CsdExtProcs.SIZE, 0
g_tk:            fill wcsd.Win32CsdToolkitProcs.SIZE, 0
g_csd:           fill wcsd.Win32CsdState.SIZE, 0
g_cfg:           fill wabi.WinConfig.SIZE, 0
g_evq:           fill wabi.WinEventQueue.SIZE, 0
EOF

# ---- 3. Live Mock-Proc macOS DPI Runtime Payload (darwin_x64 & darwin_a64) ----
cat > "$TMP/macos_dpi_payload.asm" <<'EOF'
import "std/abi/darwin.asm" as dar
import "std/abi/window.asm" as wabi
import "std/os/macos_window.asm" as mac

org 0x500000

entry:
	if_arch x86_64
		jmp run_tests_x64
	elseif_arch aarch64
		b run_tests_a64
	end

emit mac.text

// Helper: strcmp(arg0=s1, arg1=s2) -> 0 if equal (uses volatile regs only)
align 16
streq:
	if_arch x86_64
		xor eax, eax
	.se_lp_x64:
		movzx ecx, byte [rdi]
		movzx edx, byte [rsi]
		cmp cl, dl
		jne .se_no_x64
		test cl, cl
		jz .se_yes_x64
		inc rdi
		inc rsi
		jmp .se_lp_x64
	.se_yes_x64:
		mov eax, 1
	.se_no_x64:
		ret
	elseif_arch aarch64
	.se_lp_a64:
		ldrb w9, [x0], 1
		ldrb w10, [x1], 1
		cmp w9, w10
		b.ne .se_no_a64
		cbnz w9, .se_lp_a64
		mov x0, 1
		ret
	.se_no_a64:
		mov x0, 0
		ret
	end

// Mock DarwinProcs
align 16
mock_objc_get_class:
	if_arch x86_64
		mov rax, 0x1000
		ret
	elseif_arch aarch64
		mov x0, 0x1000
		ret
	end

align 16
mock_sel_reg:
	// Return the C-string pointer itself as the SEL handle!
	if_arch x86_64
		mov rax, rdi
		ret
	elseif_arch aarch64
		ret
	end

if_arch x86_64
align 16
mock_objc_msg_stret:
	// void objc_msgSend_stret(CGRect* out, id obj, SEL sel)
	xorps xmm0, xmm0
	movsd [rdi + dar.CGRect.x], xmm0
	movsd [rdi + dar.CGRect.y], xmm0
	movsd xmm0, [rel g_bounds_w]
	movsd [rdi + dar.CGRect.width], xmm0
	movsd xmm0, [rel g_bounds_h]
	movsd [rdi + dar.CGRect.height], xmm0
	ret

align 16
mock_objc_msg_send:
	// id objc_msgSend(id obj, SEL sel, ...)
	push rbx
	push r12
	mov rbx, rdi
	mov r12, rsi
	// Save xmm0 in case selector is setContentsScale:
	sub rsp, 16
	movsd [rsp], xmm0

	// Check "initWithContentRect:styleMask:backing:defer:"
	mov rdi, r12
	lea rsi, [rel s_init_rect]
	call streq
	test eax, eax
	jz .m_chk_bs_x64
	// Stack layout: [rsp]=xmm0(16B), [rsp+16]=r12, [rsp+24]=rbx, [rsp+32]=retaddr, [rsp+40..71]=CGRect
	movsd xmm0, [rsp + 40 + dar.CGRect.width]
	movsd [rel g_init_w], xmm0
	movsd xmm0, [rsp + 40 + dar.CGRect.height]
	movsd [rel g_init_h], xmm0
	mov rax, 0x2000
	jmp .m_ret_x64

.m_chk_bs_x64:
	mov rdi, r12
	lea rsi, [rel s_backing_scale]
	call streq
	test eax, eax
	jz .m_chk_scs_x64
	movsd xmm0, [rel g_mock_scale]
	xor eax, eax
	jmp .m_ret_x64

.m_chk_scs_x64:
	mov rdi, r12
	lea rsi, [rel s_set_cscale]
	call streq
	test eax, eax
	jz .m_chk_next_x64
	inc dword [rel g_cscale_calls]
	movsd xmm0, [rsp]
	movsd [rel g_cscale_val], xmm0
	xor eax, eax
	jmp .m_ret_x64

.m_chk_next_x64:
	mov rdi, r12
	lea rsi, [rel s_next_ev]
	call streq
	test eax, eax
	jz .m_chk_vis_x64
	xor eax, eax
	jmp .m_ret_x64

.m_chk_vis_x64:
	mov rdi, r12
	lea rsi, [rel s_is_vis]
	call streq
	test eax, eax
	jz .m_chk_key_x64
	mov eax, 1
	jmp .m_ret_x64

.m_chk_key_x64:
	mov rdi, r12
	lea rsi, [rel s_is_key]
	call streq
	test eax, eax
	jz .m_def_x64
	mov eax, 1
	jmp .m_ret_x64

.m_def_x64:
	mov rax, 0x3000
.m_ret_x64:
	add rsp, 16
	pop r12
	pop rbx
	ret

align 16
run_tests_x64:
	sub rsp, 8

	lea rax, [rel mock_objc_get_class]
	mov [rel g_procs + dar.DarwinProcs.objc_get_class], rax
	lea rax, [rel mock_sel_reg]
	mov [rel g_procs + dar.DarwinProcs.sel_register_name], rax
	lea rax, [rel mock_objc_msg_send]
	mov [rel g_procs + dar.DarwinProcs.objc_msg_send], rax
	lea rax, [rel mock_objc_msg_stret]
	mov [rel g_procs + dar.DarwinProcs.objc_msg_send_stret], rax

	// ---- Test 1: open with WIN_CFG_LOGICAL_SIZE at 2.0x preserves AppKit points ----
	mov rax, 0x4000000000000000     // 2.0
	mov [rel g_mock_scale], rax
	mov rax, 0x4089000000000000     // 800.0
	mov [rel g_bounds_w], rax
	mov rax, 0x4082C00000000000     // 600.0
	mov [rel g_bounds_h], rax
	mov dword [rel g_cscale_calls], 0

	mov dword [rel g_cfg + wabi.WinConfig.size], wabi.WinConfig.SIZE
	mov dword [rel g_cfg + wabi.WinConfig.flags], wabi.WIN_CFG_LOGICAL_SIZE
	mov dword [rel g_cfg + wabi.WinConfig.width], 800
	mov dword [rel g_cfg + wabi.WinConfig.height], 600
	lea rax, [rel g_procs]
	mov [rel g_cfg + wabi.WinConfig.platform_ctx], rax
	mov dword [rel g_evq + wabi.WinEventQueue.head], 0
	mov dword [rel g_evq + wabi.WinEventQueue.tail], 0
	mov dword [rel g_evq + wabi.WinEventQueue.mask], wabi.WIN_EVQ_MASK

	lea rdi, [rel g_mac]
	lea rsi, [rel g_cfg]
	lea rdx, [rel g_evq]
	call mac.open
	test rax, rax
	jnz .fail_1
	cmp dword [rel g_mac + mac.MacWindowState.width], 800
	jne .fail_2
	cmp dword [rel g_mac + mac.MacWindowState.height], 600
	jne .fail_3
	mov rax, 0x4089000000000000     // 800.0
	cmp [rel g_init_w], rax
	jne .fail_4
	mov rax, 0x4082C00000000000     // 600.0
	cmp [rel g_init_h], rax
	jne .fail_5
	cmp dword [rel g_mac + mac.MacWindowState.backing_scale_q8], 512
	jne .fail_6
	cmp dword [rel g_cscale_calls], 1
	jne .fail_7
	mov rax, 0x4000000000000000     // 2.0
	cmp [rel g_cscale_val], rax
	jne .fail_8

	// ---- Test 2: pump with unchanged bounds & scale emits no EV_RESIZE ----
	lea rdi, [rel g_mac]
	lea rsi, [rel g_evq]
	call mac.pump
	test rax, rax
	jnz .fail_9
	cmp dword [rel g_evq + wabi.WinEventQueue.head], 0
	jne .fail_10

	// ---- Test 3: pump with scale-only change (2.0 -> 1.0, bounds unchanged 800x600) ----
	mov rax, 0x3FF0000000000000     // 1.0
	mov [rel g_mock_scale], rax
	lea rdi, [rel g_mac]
	lea rsi, [rel g_evq]
	call mac.pump
	test rax, rax
	jnz .fail_11
	cmp dword [rel g_mac + mac.MacWindowState.backing_scale_q8], 256
	jne .fail_12
	cmp dword [rel g_cscale_calls], 2
	jne .fail_13
	mov rax, 0x3FF0000000000000     // 1.0
	cmp [rel g_cscale_val], rax
	jne .fail_14
	cmp dword [rel g_evq + wabi.WinEventQueue.head], 1
	jne .fail_15
	cmp dword [rel g_evq + wabi.WinEventQueue.events + wabi.InputEvent.kind], wabi.EV_RESIZE
	jne .fail_16
	cmp dword [rel g_evq + wabi.WinEventQueue.events + wabi.InputEvent.a], 800
	jne .fail_17
	cmp dword [rel g_evq + wabi.WinEventQueue.events + wabi.InputEvent.b], 600
	jne .fail_18
	cmp dword [rel g_evq + wabi.WinEventQueue.events + wabi.InputEvent.c], 256
	jne .fail_19

	// Second pump with unchanged scale 1.0: no duplicate
	lea rdi, [rel g_mac]
	lea rsi, [rel g_evq]
	call mac.pump
	cmp dword [rel g_evq + wabi.WinEventQueue.head], 1
	jne .fail_20

	// ---- Test 4: simultaneous bounds + scale change emits ONE coalesced EV_RESIZE ----
	mov rax, 0x408F400000000000     // 1000.0
	mov [rel g_bounds_w], rax
	mov rax, 0x4085E00000000000     // 700.0
	mov [rel g_bounds_h], rax
	mov rax, 0x3FF8000000000000     // 1.5
	mov [rel g_mock_scale], rax
	lea rdi, [rel g_mac]
	lea rsi, [rel g_evq]
	call mac.pump
	cmp dword [rel g_evq + wabi.WinEventQueue.head], 2
	jne .fail_21
	cmp dword [rel g_evq + wabi.WinEventQueue.events + 32 + wabi.InputEvent.kind], wabi.EV_RESIZE
	jne .fail_22
	cmp dword [rel g_evq + wabi.WinEventQueue.events + 32 + wabi.InputEvent.a], 1000
	jne .fail_23
	cmp dword [rel g_evq + wabi.WinEventQueue.events + 32 + wabi.InputEvent.b], 700
	jne .fail_24
	cmp dword [rel g_evq + wabi.WinEventQueue.events + 32 + wabi.InputEvent.c], 384
	jne .fail_25

	call test_snapshot
	add rsp, 8
	ret

.fail_1:  mov eax, 1
	add rsp, 8
	ret
.fail_2:  mov eax, 2
	add rsp, 8
	ret
.fail_3:  mov eax, 3
	add rsp, 8
	ret
.fail_4:  mov eax, 4
	add rsp, 8
	ret
.fail_5:  mov eax, 5
	add rsp, 8
	ret
.fail_6:  mov eax, 6
	add rsp, 8
	ret
.fail_7:  mov eax, 7
	add rsp, 8
	ret
.fail_8:  mov eax, 8
	add rsp, 8
	ret
.fail_9:  mov eax, 9
	add rsp, 8
	ret
.fail_10: mov eax, 10
	add rsp, 8
	ret
.fail_11: mov eax, 11
	add rsp, 8
	ret
.fail_12: mov eax, 12
	add rsp, 8
	ret
.fail_13: mov eax, 13
	add rsp, 8
	ret
.fail_14: mov eax, 14
	add rsp, 8
	ret
.fail_15: mov eax, 15
	add rsp, 8
	ret
.fail_16: mov eax, 16
	add rsp, 8
	ret
.fail_17: mov eax, 17
	add rsp, 8
	ret
.fail_18: mov eax, 18
	add rsp, 8
	ret
.fail_19: mov eax, 19
	add rsp, 8
	ret
.fail_20: mov eax, 20
	add rsp, 8
	ret
.fail_21: mov eax, 21
	add rsp, 8
	ret
.fail_22: mov eax, 22
	add rsp, 8
	ret
.fail_23: mov eax, 23
	add rsp, 8
	ret
.fail_24: mov eax, 24
	add rsp, 8
	ret
.fail_25: mov eax, 25
	add rsp, 8
	ret

elseif_arch aarch64
align 4
mock_objc_msg_send:
	stp x29, x30, [sp, -64]!
	mov x29, sp
	stp x19, x20, [sp, 16]
	str d0, [sp, 32]
	str d2, [sp, 40]
	str d3, [sp, 48]
	mov x19, x0
	mov x20, x1

	mov x0, x20
	adr x1, s_init_rect
	bl streq
	cbz x0, .m_chk_bounds_a64
	ldr d2, [sp, 40]
	ldr d3, [sp, 48]
	adr x9, g_init_w
	str d2, [x9]
	adr x9, g_init_h
	str d3, [x9]
	mov x0, 0x2000
	b .m_ret_a64

.m_chk_bounds_a64:
	mov x0, x20
	adr x1, s_bounds
	bl streq
	cbz x0, .m_chk_bs_a64
	fmov d0, xzr
	fmov d1, xzr
	adr x9, g_bounds_w
	ldr d2, [x9]
	adr x9, g_bounds_h
	ldr d3, [x9]
	mov x0, 0
	b .m_ret_a64

.m_chk_bs_a64:
	mov x0, x20
	adr x1, s_backing_scale
	bl streq
	cbz x0, .m_chk_scs_a64
	adr x9, g_mock_scale
	ldr d0, [x9]
	mov x0, 0
	b .m_ret_a64

.m_chk_scs_a64:
	mov x0, x20
	adr x1, s_set_cscale
	bl streq
	cbz x0, .m_chk_next_a64
	adr x9, g_cscale_calls
	ldr w10, [x9]
	add w10, w10, 1
	str w10, [x9]
	ldr d0, [sp, 32]
	adr x9, g_cscale_val
	str d0, [x9]
	mov x0, 0
	b .m_ret_a64

.m_chk_next_a64:
	mov x0, x20
	adr x1, s_next_ev
	bl streq
	cbz x0, .m_chk_vis_a64
	mov x0, 0
	b .m_ret_a64

.m_chk_vis_a64:
	mov x0, x20
	adr x1, s_is_vis
	bl streq
	cbz x0, .m_chk_key_a64
	mov x0, 1
	b .m_ret_a64

.m_chk_key_a64:
	mov x0, x20
	adr x1, s_is_key
	bl streq
	cbz x0, .m_def_a64
	mov x0, 1
	b .m_ret_a64

.m_def_a64:
	mov x0, 0x3000
.m_ret_a64:
	ldp x19, x20, [sp, 16]
	ldp x29, x30, [sp], 64
	ret

align 4
run_tests_a64:
	stp x29, x30, [sp, -16]!
	mov x29, sp

	adr x9, g_procs
	adr x10, mock_objc_get_class
	str x10, [x9, dar.DarwinProcs.objc_get_class]
	adr x10, mock_sel_reg
	str x10, [x9, dar.DarwinProcs.sel_register_name]
	adr x10, mock_objc_msg_send
	str x10, [x9, dar.DarwinProcs.objc_msg_send]

	// ---- Test 1: open with WIN_CFG_LOGICAL_SIZE at 2.0x preserves AppKit points ----
	adr x9, f64_2_0
	ldr x10, [x9]
	adr x9, g_mock_scale
	str x10, [x9]
	adr x9, f64_800
	ldr x10, [x9]
	adr x9, g_bounds_w
	str x10, [x9]
	adr x9, f64_600
	ldr x10, [x9]
	adr x9, g_bounds_h
	str x10, [x9]
	adr x9, g_cscale_calls
	str wzr, [x9]

	adr x9, g_cfg
	mov w10, wabi.WinConfig.SIZE
	str w10, [x9, wabi.WinConfig.size]
	mov w10, wabi.WIN_CFG_LOGICAL_SIZE
	str w10, [x9, wabi.WinConfig.flags]
	mov w10, 800
	str w10, [x9, wabi.WinConfig.width]
	mov w10, 600
	str w10, [x9, wabi.WinConfig.height]
	adr x10, g_procs
	str x10, [x9, wabi.WinConfig.platform_ctx]
	adr x9, g_evq
	str wzr, [x9, wabi.WinEventQueue.head]
	str wzr, [x9, wabi.WinEventQueue.tail]
	mov w10, wabi.WIN_EVQ_MASK
	str w10, [x9, wabi.WinEventQueue.mask]

	adr x0, g_mac
	adr x1, g_cfg
	adr x2, g_evq
	bl mac.open
	mov x11, 1
	cbnz x0, .fail_a64
	adr x9, g_mac
	ldr w10, [x9, mac.MacWindowState.width]
	mov x11, 2
	cmp w10, 800
	b.ne .fail_a64
	ldr w10, [x9, mac.MacWindowState.height]
	mov x11, 3
	cmp w10, 600
	b.ne .fail_a64
	adr x9, g_init_w
	ldr x10, [x9]
	adr x9, f64_800
	ldr x12, [x9]
	mov x11, 4
	cmp x10, x12
	b.ne .fail_a64
	adr x9, g_init_h
	ldr x10, [x9]
	adr x9, f64_600
	ldr x12, [x9]
	mov x11, 5
	cmp x10, x12
	b.ne .fail_a64
	adr x9, g_mac
	ldr w10, [x9, mac.MacWindowState.backing_scale_q8]
	mov x11, 6
	cmp w10, 512
	b.ne .fail_a64
	adr x9, g_cscale_calls
	ldr w10, [x9]
	mov x11, 7
	cmp w10, 1
	b.ne .fail_a64
	adr x9, g_cscale_val
	ldr x10, [x9]
	adr x9, f64_2_0
	ldr x12, [x9]
	mov x11, 8
	cmp x10, x12
	b.ne .fail_a64

	// ---- Test 2: pump unchanged -> no EV_RESIZE ----
	adr x0, g_mac
	adr x1, g_evq
	bl mac.pump
	mov x11, 9
	cbnz x0, .fail_a64
	adr x9, g_evq
	ldr w10, [x9, wabi.WinEventQueue.head]
	mov x11, 10
	cbnz w10, .fail_a64

	// ---- Test 3: pump with scale-only change (2.0 -> 1.0, bounds unchanged) ----
	adr x9, f64_1_0
	ldr x10, [x9]
	adr x9, g_mock_scale
	str x10, [x9]
	adr x0, g_mac
	adr x1, g_evq
	bl mac.pump
	mov x11, 11
	cbnz x0, .fail_a64
	adr x9, g_mac
	ldr w10, [x9, mac.MacWindowState.backing_scale_q8]
	mov x11, 12
	cmp w10, 256
	b.ne .fail_a64
	adr x9, g_cscale_calls
	ldr w10, [x9]
	mov x11, 13
	cmp w10, 2
	b.ne .fail_a64
	adr x9, g_cscale_val
	ldr x10, [x9]
	adr x9, f64_1_0
	ldr x12, [x9]
	mov x11, 14
	cmp x10, x12
	b.ne .fail_a64
	adr x9, g_evq
	ldr w10, [x9, wabi.WinEventQueue.head]
	mov x11, 15
	cmp w10, 1
	b.ne .fail_a64
	ldr w10, [x9, wabi.WinEventQueue.events + wabi.InputEvent.kind]
	mov x11, 16
	cmp w10, wabi.EV_RESIZE
	b.ne .fail_a64
	ldr w10, [x9, wabi.WinEventQueue.events + wabi.InputEvent.a]
	mov x11, 17
	cmp w10, 800
	b.ne .fail_a64
	ldr w10, [x9, wabi.WinEventQueue.events + wabi.InputEvent.b]
	mov x11, 18
	cmp w10, 600
	b.ne .fail_a64
	ldr w10, [x9, wabi.WinEventQueue.events + wabi.InputEvent.c]
	mov x11, 19
	cmp w10, 256
	b.ne .fail_a64

	// Second pump unchanged -> no duplicate
	adr x0, g_mac
	adr x1, g_evq
	bl mac.pump
	adr x9, g_evq
	ldr w10, [x9, wabi.WinEventQueue.head]
	mov x11, 20
	cmp w10, 1
	b.ne .fail_a64

	// ---- Test 4: simultaneous bounds + scale change -> ONE coalesced EV_RESIZE ----
	adr x9, f64_1000
	ldr x10, [x9]
	adr x9, g_bounds_w
	str x10, [x9]
	adr x9, f64_700
	ldr x10, [x9]
	adr x9, g_bounds_h
	str x10, [x9]
	adr x9, f64_1_5
	ldr x10, [x9]
	adr x9, g_mock_scale
	str x10, [x9]
	adr x0, g_mac
	adr x1, g_evq
	bl mac.pump
	adr x9, g_evq
	ldr w10, [x9, wabi.WinEventQueue.head]
	mov x11, 21
	cmp w10, 2
	b.ne .fail_a64
	ldr w10, [x9, wabi.WinEventQueue.events + 32 + wabi.InputEvent.kind]
	mov x11, 22
	cmp w10, wabi.EV_RESIZE
	b.ne .fail_a64
	ldr w10, [x9, wabi.WinEventQueue.events + 32 + wabi.InputEvent.a]
	mov x11, 23
	cmp w10, 1000
	b.ne .fail_a64
	ldr w10, [x9, wabi.WinEventQueue.events + 32 + wabi.InputEvent.b]
	mov x11, 24
	cmp w10, 700
	b.ne .fail_a64
	ldr w10, [x9, wabi.WinEventQueue.events + 32 + wabi.InputEvent.c]
	mov x11, 25
	cmp w10, 384
	b.ne .fail_a64

	bl test_snapshot
	ldp x29, x30, [sp], 16
	ret

.fail_a64:
	mov x0, x11
	ldp x29, x30, [sp], 16
	ret
end

// Keep the provider alive past present, as a layer does across a resize.
test_snapshot:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0
		let table @ abi.s0, saved @ abi.s1, value @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, align 16
			addr.near @table, g_procs
			addr.near @saved, retained
			addr.near @value, mock_data_message
			mem64[table + dar.DarwinProcs.objc_msg_send] = value
			addr.near @value, mock_provider
			mem64[table + dar.DarwinProcs.cg_data_provider_with_data] = value
			addr.near @value, mock_objc_get_class
			mem64[table + dar.DarwinProcs.cg_color_space_device_rgb] = value
			mem64[table + dar.DarwinProcs.cg_image_create] = value
			mem64[table + dar.DarwinProcs.cg_color_space_release] = value
			mem64[table + dar.DarwinProcs.cg_image_release] = value
			mem64[table + dar.DarwinProcs.cg_data_provider_release] = value
			addr.near @a0, g_mac
			addr.near @a1, test_surface
			addr.near @value, test_pixels
			mem64[a1 + wabi.Surface.pixels] = value
			a2 = 0
			invoke mac.present
			if result ~= 0 then
				goto .failed
			end
			addr.near @value, test_pixels
			a2 = 0
			mem64[value] = a2
			mem64[table + dar.DarwinProcs.objc_msg_send] = a2
			a0 = mem64[saved]
			a1 = mem64[saved + 8]
			a2 = mem64[saved + 16]
			value = mem64[saved + 32]
			if value ~= 0 then
				goto .failed
			end
			if a2 ~= 8 then
				goto .failed
			end
			value = mem64[a1]
			if value ~= 123 then
				goto .failed
			end
			value = mem64[saved + 24]
			if value == 0 then
				goto .failed
			end
			invoke_ind @value
			value = mem64[saved + 32]
			if value ~= 1 then
				goto .failed
			end
			// A failed provider creation leaves ownership with present.
			addr.near @value, mock_data_message
			mem64[table + dar.DarwinProcs.objc_msg_send] = value
			addr.near @a0, g_mac
			addr.near @a1, test_surface
			a2 = 0
			invoke mac.present
			movi @value, wabi.WIN_EIO
			if result ~= value then
				goto .failed
			end
			value = mem64[saved + 32]
			if value ~= 2 then
				goto .failed
			end
			result = 0
			goto .done
			.failed:
			result = 26
			.done:
		end
		ret
	end

mock_provider:
	do
		let info @ abi.arg0, pixels @ abi.arg1, length @ abi.arg2, callback_fn @ abi.arg3, saved @ abi.t0, result @ abi.ret0
		addr.near @saved, retained
		mem64[saved] = info
		mem64[saved + 8] = pixels
		mem64[saved + 16] = length
		mem64[saved + 24] = callback_fn
		result = mem64[pixels]
		ret
	end

mock_data_message:
	do
		let selector @ abi.arg1, source @ abi.arg2, result @ abi.ret0, first @ abi.t0, value @ abi.t1
		first = mem8[selector]
		addr.near @result, test_data
		if first == 105 then // initWithLength:
			mem64[result] = source
		end
		if first == 97 then
			first = mem8[selector + 1]
			if first == 112 then // appendBytes:length:
				value = mem64[source]
				first = mem64[result]
				result += first
				mem64[result] = value
			end
		end
		if first == 114 then // release
			addr.near @result, retained
			value = mem64[result + 32]
			value += 1
			mem64[result + 32] = value
		end
		ret
	end

s_init_rect:     byte "initWithContentRect:styleMask:backing:defer:", 0
s_bounds:        byte "bounds", 0
s_backing_scale: byte "backingScaleFactor", 0
s_set_cscale:    byte "setContentsScale:", 0
s_next_ev:       byte "nextEventMatchingMask:untilDate:inMode:dequeue:", 0
s_is_vis:        byte "isVisible", 0
s_is_key:        byte "isKeyWindow", 0

padto 0x20000
f64_1_0:         qword 0x3FF0000000000000
f64_1_5:         qword 0x3FF8000000000000
f64_2_0:         qword 0x4000000000000000
f64_600:         qword 0x4082C00000000000
f64_700:         qword 0x4085E00000000000
f64_800:         qword 0x4089000000000000
f64_1000:        qword 0x408F400000000000
g_mock_scale:    qword 0x3FF0000000000000
g_bounds_w:      qword 0x4089000000000000
g_bounds_h:      qword 0x4082C00000000000
g_init_w:        qword 0
g_init_h:        qword 0
g_cscale_val:    qword 0
g_cscale_calls:  dword 0
align 16
g_procs:         fill dar.DarwinProcs.SIZE, 0
retained:        fill 40, 0
test_data:       fill 64, 0
test_pixels:     qword 123, 0
test_surface:    qword 0
                 dword 2, 1, 8, 0
                 qword 16
g_mac:           fill mac.MacWindowState.SIZE, 0
g_cfg:           fill wabi.WinConfig.SIZE, 0
g_evq:           fill wabi.WinEventQueue.SIZE, 0
EOF

run_payload() {
	local name="$1"
	local payload_src="$2"
	local payload_tgt="$3"
	local host_tgt="$4"
	local runner_cmd="$5"

	"$KY" build --target "$payload_tgt" "$payload_src" -o "$TMP/${name}_${payload_tgt}.bin"
	cat > "$TMP/run_${name}_${host_tgt}.asm" <<EOF
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as lsys

org 0x400000
emit elf_exe.wx_data(entry=_start, text_end=0x520000, data_end=data_end, mem_end=mem_end)

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame align 16
			invoke payload_entry
			a0 := r0
			sys_trap lsys.SYS_EXIT_GROUP
		end
	end

padto 0x100000
payload_entry:
	incbin "$TMP/${name}_${payload_tgt}.bin"

align 0x1000
data_end:
mem_end:
EOF
	"$KY" build --target "$host_tgt" "$TMP/run_${name}_${host_tgt}.asm" -o "$TMP/run_${name}_${host_tgt}"
	chmod +x "$TMP/run_${name}_${host_tgt}"
	if [ -n "$runner_cmd" ]; then
		"$runner_cmd" "$TMP/run_${name}_${host_tgt}"
	else
		"$TMP/run_${name}_${host_tgt}"
	fi
}

echo "=== 2. Dual-Arch Live Runtime Win32 & macOS DPI Tests ==="
if [ "$HOST_ARCH" = "aarch64" ]; then
	run_payload win32_dpi "$TMP/win32_dpi_payload.asm" win64_a64 aapcs64 ""
	echo "PASS: win64_a64 live Win32 DPI runtime tests passed (native aarch64)."
	run_payload macos_dpi "$TMP/macos_dpi_payload.asm" darwin_a64 aapcs64 ""
	echo "PASS: darwin_a64 live macOS DPI runtime tests passed (native aarch64)."
	if command -v qemu-x86_64 >/dev/null 2>&1; then
		run_payload win32_dpi "$TMP/win32_dpi_payload.asm" win64_x64 sysv_x64 qemu-x86_64
		echo "PASS: win64_x64 live Win32 DPI runtime tests passed (qemu-x86_64)."
		run_payload macos_dpi "$TMP/macos_dpi_payload.asm" darwin_x64 sysv_x64 qemu-x86_64
		echo "PASS: darwin_x64 live macOS DPI runtime tests passed (qemu-x86_64)."
	fi
else
	run_payload win32_dpi "$TMP/win32_dpi_payload.asm" win64_x64 sysv_x64 ""
	echo "PASS: win64_x64 live Win32 DPI runtime tests passed (native x86_64)."
	run_payload macos_dpi "$TMP/macos_dpi_payload.asm" darwin_x64 sysv_x64 ""
	echo "PASS: darwin_x64 live macOS DPI runtime tests passed (native x86_64)."
	if command -v qemu-aarch64 >/dev/null 2>&1; then
		run_payload win32_dpi "$TMP/win32_dpi_payload.asm" win64_a64 aapcs64 qemu-aarch64
		echo "PASS: win64_a64 live Win32 DPI runtime tests passed (qemu-aarch64)."
		run_payload macos_dpi "$TMP/macos_dpi_payload.asm" darwin_a64 aapcs64 qemu-aarch64
		echo "PASS: darwin_a64 live macOS DPI runtime tests passed (qemu-aarch64)."
	fi
fi

source "$ROOT/tests/test_common.sh"
for target in sysv_x64 aapcs64; do
	"$KY" build --prune --target "$target" "$ROOT/tests/wayland_scale.hydro" -o "$TMP/scale-$target"
	chmod +x "$TMP/scale-$target"
	if [[ $target == sysv_x64 ]]; then run_x64 "$TMP/scale-$target"; else
		if [[ $HOST_ARCH != aarch64 && -z $A64_QEMU ]]; then echo 'SKIP: aapcs64 runtime (no qemu-aarch64)'; continue; fi
		run_a64 "$TMP/scale-$target"
	fi
	echo "PASS: $target Wayland viewport, input and WSLg output transitions"
done
