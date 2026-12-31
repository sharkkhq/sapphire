// std/os/window.asm — Layer 2: Unified Cross-Platform Desktop Window, CSD & Backdrop-Blur Contract
// Targets: ALL 6 profiles (`sysv_x64`, `aapcs64`, `win64_x64`, `win64_a64`, `darwin_x64`, `darwin_a64`).
// Dependencies:
//   - Layer 0: std/abi/window.asm (canonical 32B InputEvent, 2064B WinEventQueue, 32B Surface, 48B WinConfig, 48B Window)
//   - Linux (sysv_x64): std/os/linux_window.asm (+ wayland/x11/linux/mem)
//   - Windows (win64_x64, win64_a64): std/os/win32_csd.asm
//   - macOS (darwin_x64, darwin_a64): std/os/macos_window.asm
// Zero hidden mutable globals; 0 bytes emitted on import; all public functions take <= 4 GP args!
//
// Unified Public API (all <= 4 GP arguments):
//   evq_init(q)                             -> WIN_OK / WIN_EINVAL
//   evq_push(q, ev)                         -> 1 pushed / 0 full (saturates drop_count)
//   evq_pop(q, out_ev)                      -> 1 popped / 0 empty
//   surface_validate(surface)               -> WIN_OK / WIN_EINVAL
//   csd_hit_test(win, x, y, border_px)      -> WIN_HIT_NONE | EDGE_* (1..10) | WIN_HIT_CLIENT | WIN_HIT_CAPTION
//   open(win, cfg, queue)                   -> WIN_OK / negative WIN_E*
//   set_config(win, cfg_flags)              -> WIN_OK / negative WIN_E*
//   poll_fd(win)                            -> fd >= 0 (Linux) / WIN_EUNSUPPORTED (Win32/macOS)
//   pending(win)                            -> 1 queued / 0 empty / negative WIN_E* (no I/O)
//   wait_events(win, timeout_ns)            -> WIN_OK / WIN_EAGAIN / negative WIN_E*
//   pump(win)                               -> WIN_OK / negative WIN_E*
//   check_resize(win, max_w, max_h)         -> 1 resized / 0 unchanged / negative WIN_E*
//   next_event(win, out_ev)                 -> 1 popped / 0 empty / negative WIN_E*
//   present(win, surface, damage, flags)    -> WIN_OK / negative WIN_E*
//   set_title(win, title_utf8_z)            -> WIN_OK / negative WIN_E*
//   state(win)                              -> u32 WIN_STATE_* (0 if closed)
//   has_blur(win)                           -> u32 0 | 1
//   op(win, op, arg)                        -> WIN_OK / negative WIN_E*
//   close(win)                              -> WIN_OK (idempotent)

module_version 1, 0, 0

import "../abi/window.asm" as wabi

if_abi linux
	import "../abi/linux.asm" as lsys
	import "../abi/wayland.asm" as wl_abi
	import "linux_window.asm" as lwin
	import "wayland.asm" as wl_os
	import "x11.asm" as x11_os
	import "linux.asm" as los
	import "../mem.hydro" as mem

	struct LinuxWinAdapter, layout=c
		lw:          lwin.LinuxWindow
		inp:         u8[wl_abi.LinuxInput.SIZE]
		title_h:     u32
		cursor_mode: u32
		clip_len:    u32
		reported_scale: u32
		clip_buf:    u8[4096]
		ime_rect:    wabi.DamageRect
	end
	WIN_BACKEND_BYTES = LinuxWinAdapter.SIZE // advise:ignore prefix-stutter
elseif_abi win64
	import "win32_csd.asm" as wcsd
	WIN_BACKEND_BYTES = wcsd.Win32CsdState.SIZE // advise:ignore prefix-stutter
elseif_abi darwin
	import "macos_window.asm" as mac
	WIN_BACKEND_BYTES = mac.MacWindowState.SIZE // advise:ignore prefix-stutter
else
	WIN_BACKEND_BYTES = 64 // advise:ignore prefix-stutter
end

WIN_BACKEND_ALIGN = 16 // advise:ignore prefix-stutter

// Zero-copy Linux Wayland DMA-BUF buffer descriptor (24 bytes; <= 4 GP args across all 6 ABIs)
struct DmabufDesc, layout=c
	fd:     i32 // +0  exportable DMA-BUF fd
	width:  u32 // +4  width in pixels
	height: u32 // +8  height in pixels
	stride: u32 // +12 row stride in bytes
	fourcc: u32 // +16 DRM fourcc (e.g. 0x34325258 = XRGB8888, 0x34325241 = ARGB8888)
	_pad0:  u32 // +20
end
assert DmabufDesc.SIZE == 24

if_abi none
else

	// ============================================================================
	// Machine-Checkable Contracts + Hydro FFI Annotations (all 6 ABI profiles!)
	// ============================================================================

	// hydro: function evq_init(q: *wabi.WinEventQueue): i64
	contract evq_init
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function evq_push(q: *wabi.WinEventQueue, ev: *const wabi.InputEvent): i64
	contract evq_push
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function evq_pop(q: *wabi.WinEventQueue, out_ev: *wabi.InputEvent): i64
	contract evq_pop
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function surface_validate(surface: *const wabi.Surface): i64
	contract surface_validate
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function csd_hit_test(win: *const wabi.Window, x: i32, y: i32, packed_dims: u32): u32
	contract csd_hit_test
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function evdev_to_hid(evdev: i32): u32
	contract evdev_to_hid
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function uri_list_to_paths(src: *const u8, src_len: usize, dst: *u8, dst_cap: usize): (i64, u32)
	contract uri_list_to_paths
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile_gp, flags
		stack_max 128
		stack_net 0
	end

	// hydro: function evq_push_ime_preedit(q: *wabi.WinEventQueue, cur_start: u32, cur_end: u32, utf8_len: u32): i64
	contract evq_push_ime_preedit
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 80
		stack_net 0
	end

	// hydro: function evq_push_drop_files(q: *wabi.WinEventQueue, x_px: i32, y_px: i32, count_and_bytes: u64): i64
	contract evq_push_drop_files
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 80
		stack_net 0
	end

	// hydro: function ime_rect_get(win: *const wabi.Window, out_rect: *wabi.DamageRect): i64
	contract ime_rect_get
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function state(win: *const wabi.Window): u32
	contract state
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function has_blur(win: *const wabi.Window): u32
	contract has_blur
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function backing_scale(win: *const wabi.Window): u32
	contract backing_scale
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function poll_fd(win: *const wabi.Window): i64
	contract poll_fd
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function next_event(win: *wabi.Window, out_ev: *wabi.InputEvent): i64
	contract next_event
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function native_handle(win: *const wabi.Window, out: *wabi.WinNativeHandle): i64
	contract native_handle
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function has_dmabuf(win: *const wabi.Window): u32
	contract has_dmabuf
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function create_dmabuf_buffer(win: *wabi.Window, desc: *const DmabufDesc): u32
	contract create_dmabuf_buffer
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 512
		stack_net 0
	end

	// hydro: function destroy_dmabuf_buffer(win: *wabi.Window, wl_buf_id: u32): i64
	contract destroy_dmabuf_buffer
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 384
		stack_net 0
	end

	// hydro: function present_dmabuf_buffer(win: *wabi.Window, wl_buf_id: u32): i64
	contract present_dmabuf_buffer
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 384
		stack_net 0
	end

	if_abi sysv_x64
		_WIN_OPEN_STK   = 17328
		_WIN_CFG_STK    = 64
		_WIN_PUMP_STK   = 768
		_WIN_WAIT_STK   = 768
		_WIN_APPEAR_STK = 2816
		_WIN_CHKRES_STK = 512
		_WIN_PRES_STK   = 448
		_WIN_TITLE_STK  = 640
		_WIN_OP_STK     = 640
		_WIN_CLIP_STK   = 128
		_WIN_CLOSE_STK  = 416
	elseif_abi aapcs64
		_WIN_OPEN_STK   = 3024
		_WIN_CFG_STK    = 64
		_WIN_PUMP_STK   = 992
		_WIN_WAIT_STK   = 992
		_WIN_APPEAR_STK = 2816
		_WIN_CHKRES_STK = 672
		_WIN_PRES_STK   = 512
		_WIN_TITLE_STK  = 640
		_WIN_OP_STK     = 640
		_WIN_CLIP_STK   = 128
		_WIN_CLOSE_STK  = 128
	else
		_WIN_OPEN_STK   = 480
		_WIN_CFG_STK    = 64
		_WIN_PUMP_STK   = 448
		_WIN_WAIT_STK   = 256
		_WIN_APPEAR_STK = 256
		_WIN_CHKRES_STK = 64
		_WIN_PRES_STK   = 352
		_WIN_TITLE_STK  = 208
		_WIN_OP_STK     = 384
		_WIN_CLIP_STK   = 288
		_WIN_CLOSE_STK  = 208
	end

	// hydro: function open(win: *wabi.Window, cfg: *const wabi.WinConfig, queue: *wabi.WinEventQueue): i64
	contract open
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max _WIN_OPEN_STK
		stack_net 0
	end

	// hydro: function set_config(win: *wabi.Window, cfg_flags: u32): i64
	contract set_config
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max _WIN_CFG_STK
		stack_net 0
	end

	// hydro: function pump(win: *wabi.Window): i64
	contract pump
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max _WIN_PUMP_STK
		stack_net 0
	end

	// hydro: function pending(win: *const wabi.Window): i64
	contract pending
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, abi.t1, abi.arg2, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function wait_events(win: *wabi.Window, timeout_ns: u64): i64
	contract wait_events
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max _WIN_WAIT_STK
		stack_net 0
	end

	// hydro: function system_appearance(win: *const wabi.Window, out_info: *wabi.WinAppearance): i64
	contract system_appearance
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max _WIN_APPEAR_STK
		stack_net 0
	end

	// hydro: function check_resize(win: *wabi.Window, max_w: u32, max_h: u32): i64
	contract check_resize
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max _WIN_CHKRES_STK
		stack_net 0
	end

	// hydro: function present(win: *wabi.Window, surface: *const wabi.Surface, damage: *const wabi.DamageRect, flags: u32): i64
	contract present
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max _WIN_PRES_STK
		stack_net 0
	end

	// hydro: function set_title(win: *wabi.Window, title_utf8_z: *const u8): i64
	contract set_title
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max _WIN_TITLE_STK
		stack_net 0
	end

	// hydro: function op(win: *wabi.Window, op_code: u32, arg: u64): i64
	contract op
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max _WIN_OP_STK
		stack_net 0
	end

	// hydro: function clipboard_set(win: *wabi.Window, utf8: *const u8, len: usize): i64
	contract clipboard_set
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max _WIN_CLIP_STK
		stack_net 0
	end

	// hydro: function clipboard_get(win: *wabi.Window, dst: *u8, cap: usize): isize
	contract clipboard_get
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max _WIN_CLIP_STK
		stack_net 0
	end

	// hydro: function close(win: *wabi.Window): i64
	contract close
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max _WIN_CLOSE_STK
		stack_net 0
	end

	// ============================================================================
	// Implementation
	// ============================================================================

	region text, align=16

	// ---- 1. Platform-Neutral Ordered 64-Slot InputEvent Ring Buffer ----

	// evq_init(arg0=WinEventQueue*) -> WIN_OK / WIN_EINVAL
	evq_init:
		if_arch x86_64
			if_abi win64_x64
				mov r10, rcx
			else
				mov r10, rdi
			end
			test r10, r10
			jz .eqi_bad_x64
			mov dword [r10 + wabi.WinEventQueue.head], 0
			mov dword [r10 + wabi.WinEventQueue.tail], 0
			mov dword [r10 + wabi.WinEventQueue.mask], wabi.WIN_EVQ_MASK
			mov dword [r10 + wabi.WinEventQueue.drop_count], 0
			xor eax, eax
			ret
		.eqi_bad_x64:
			mov rax, wabi.WIN_EINVAL
			ret
		elseif_arch aarch64
			cbz x0, .eqi_bad_a64
			str wzr, [x0, wabi.WinEventQueue.head]
			str wzr, [x0, wabi.WinEventQueue.tail]
			mov w9, wabi.WIN_EVQ_MASK
			str w9, [x0, wabi.WinEventQueue.mask]
			str wzr, [x0, wabi.WinEventQueue.drop_count]
			mov x0, 0
			ret
		.eqi_bad_a64:
			mov x0, wabi.WIN_EINVAL
			ret
		end

		// evq_push(arg0=WinEventQueue*, arg1=const InputEvent*) -> 1 pushed / 0 full (saturates drop_count)
	evq_push:
		if_arch x86_64
			if_abi win64_x64
				mov r10, rcx
				mov r11, rdx
			else
				mov r10, rdi
				mov r11, rsi
			end
			test r10, r10
			jz .eqp_fail_x64
			test r11, r11
			jz .eqp_fail_x64
			mov eax, [r10 + wabi.WinEventQueue.head]
			mov edx, [r10 + wabi.WinEventQueue.tail]
			mov ecx, eax
			sub ecx, edx                                // wrapping u32 occupancy = (u32)(head - tail)
			cmp ecx, wabi.WIN_EVQ_CAP
			jae .eqp_full_x64
			mov ecx, eax
			and ecx, [r10 + wabi.WinEventQueue.mask]
			shl rcx, 5                                  // slot * 32
			lea r9, [r10 + wabi.WinEventQueue.events]
			add r9, rcx
			mov r8, [r11 + 0]
			mov [r9 + 0], r8
			mov r8, [r11 + 8]
			mov [r9 + 8], r8
			mov r8, [r11 + 16]
			mov [r9 + 16], r8
			mov r8, [r11 + 24]
			mov [r9 + 24], r8
			inc eax
			mov [r10 + wabi.WinEventQueue.head], eax
			mov eax, 1
			ret
		.eqp_full_x64:
			mov eax, [r10 + wabi.WinEventQueue.drop_count]
			cmp eax, 0xFFFFFFFF
			je .eqp_fail_x64
			inc eax
			mov [r10 + wabi.WinEventQueue.drop_count], eax
		.eqp_fail_x64:
			xor eax, eax
			ret
		elseif_arch aarch64
			cbz x0, .eqp_fail_a64
			cbz x1, .eqp_fail_a64
			ldr w9, [x0, wabi.WinEventQueue.head]
			ldr w10, [x0, wabi.WinEventQueue.tail]
			sub w11, w9, w10
			cmp w11, wabi.WIN_EVQ_CAP
			b.hs .eqp_full_a64
			ldr w12, [x0, wabi.WinEventQueue.mask]
			and w11, w9, w12
			lsl x11, x11, 5
			add x12, x0, wabi.WinEventQueue.events
			add x12, x12, x11
			ldr x13, [x1, 0]
			str x13, [x12, 0]
			ldr x13, [x1, 8]
			str x13, [x12, 8]
			ldr x13, [x1, 16]
			str x13, [x12, 16]
			ldr x13, [x1, 24]
			str x13, [x12, 24]
			add w9, w9, 1
			str w9, [x0, wabi.WinEventQueue.head]
			mov x0, 1
			ret
		.eqp_full_a64:
			ldr w9, [x0, wabi.WinEventQueue.drop_count]
			cmn w9, 1
			b.eq .eqp_fail_a64
			add w9, w9, 1
			str w9, [x0, wabi.WinEventQueue.drop_count]
		.eqp_fail_a64:
			mov x0, 0
			ret
		end

		// evq_pop(arg0=WinEventQueue*, arg1=InputEvent* out_ev) -> 1 popped / 0 empty
	evq_pop:
		if_arch x86_64
			if_abi win64_x64
				mov r10, rcx
				mov r11, rdx
			else
				mov r10, rdi
				mov r11, rsi
			end
			test r10, r10
			jz .eqo_empty_x64
			test r11, r11
			jz .eqo_empty_x64
			mov eax, [r10 + wabi.WinEventQueue.head]
			mov edx, [r10 + wabi.WinEventQueue.tail]
			cmp eax, edx
			je .eqo_empty_x64
			mov ecx, edx
			and ecx, [r10 + wabi.WinEventQueue.mask]
			shl rcx, 5
			lea r9, [r10 + wabi.WinEventQueue.events]
			add r9, rcx
			mov r8, [r9 + 0]
			mov [r11 + 0], r8
			mov r8, [r9 + 8]
			mov [r11 + 8], r8
			mov r8, [r9 + 16]
			mov [r11 + 16], r8
			mov r8, [r9 + 24]
			mov [r11 + 24], r8
			inc edx
			mov [r10 + wabi.WinEventQueue.tail], edx
			mov eax, 1
			ret
		.eqo_empty_x64:
			xor eax, eax
			ret
		elseif_arch aarch64
			cbz x0, .eqo_empty_a64
			cbz x1, .eqo_empty_a64
			ldr w9, [x0, wabi.WinEventQueue.head]
			ldr w10, [x0, wabi.WinEventQueue.tail]
			cmp w9, w10
			b.eq .eqo_empty_a64
			ldr w12, [x0, wabi.WinEventQueue.mask]
			and w11, w10, w12
			lsl x11, x11, 5
			add x12, x0, wabi.WinEventQueue.events
			add x12, x12, x11
			ldr x13, [x12, 0]
			str x13, [x1, 0]
			ldr x13, [x12, 8]
			str x13, [x1, 8]
			ldr x13, [x12, 16]
			str x13, [x1, 16]
			ldr x13, [x12, 24]
			str x13, [x1, 24]
			add w10, w10, 1
			str w10, [x0, wabi.WinEventQueue.tail]
			mov x0, 1
			ret
		.eqo_empty_a64:
			mov x0, 0
			ret
		end

		// ---- 2. Surface Validator & CSD Hit-Testing ----

		// surface_validate(arg0=const Surface*) -> WIN_OK / WIN_EINVAL
		// Validates non-null 4B-aligned pixels, width/height > 0 (<= 16384), 4B-aligned stride >= w*4,
		// and overflow-checked (height - 1) * stride_bytes + width * 4 <= byte_len.
	surface_validate:
		if_arch x86_64
			if_abi win64_x64
				mov r10, rcx
			else
				mov r10, rdi
			end
			test r10, r10
			jz .sv_bad_x64
			mov r8, [r10 + wabi.Surface.pixels]
			test r8, r8
			jz .sv_bad_x64
			test r8, 3
			jnz .sv_bad_x64
			mov eax, [r10 + wabi.Surface.width]
			mov edx, [r10 + wabi.Surface.height]
			test eax, eax
			jz .sv_bad_x64
			test edx, edx
			jz .sv_bad_x64
			cmp eax, 16384
			ja .sv_bad_x64
			cmp edx, 16384
			ja .sv_bad_x64
			mov ecx, [r10 + wabi.Surface.stride_bytes]
			test ecx, 3
			jnz .sv_bad_x64
			shl rax, 2                                  // row_bytes = w * 4
			cmp rcx, rax
			jb .sv_bad_x64
			dec rdx                                     // h - 1
			imul rdx, rcx                               // (h - 1) * stride_bytes (cannot overflow: <= 16383 * 4GiB)
			add rdx, rax                                // required_bytes
			jc .sv_bad_x64
			cmp rdx, [r10 + wabi.Surface.byte_len]
			ja .sv_bad_x64
			// Check pointer + byte_len does not wrap 64-bit address space
			add r8, [r10 + wabi.Surface.byte_len]
			jc .sv_bad_x64
			xor eax, eax
			ret
		.sv_bad_x64:
			mov rax, wabi.WIN_EINVAL
			ret
		elseif_arch aarch64
			cbz x0, .sv_bad_a64
			ldr x9, [x0, wabi.Surface.pixels]
			cbz x9, .sv_bad_a64
			tst x9, 3
			b.ne .sv_bad_a64
			ldr w10, [x0, wabi.Surface.width]
			ldr w11, [x0, wabi.Surface.height]
			cbz w10, .sv_bad_a64
			cbz w11, .sv_bad_a64
			cmp w10, 16384
			b.hi .sv_bad_a64
			cmp w11, 16384
			b.hi .sv_bad_a64
			ldr w12, [x0, wabi.Surface.stride_bytes]
			tst w12, 3
			b.ne .sv_bad_a64
			lsl x10, x10, 2                             // row_bytes = w * 4
			cmp x12, x10
			b.lo .sv_bad_a64
			sub x11, x11, 1
			mul x11, x11, x12
			adds x11, x11, x10
			b.cs .sv_bad_a64
			ldr x13, [x0, wabi.Surface.byte_len]
			cmp x11, x13
			b.hi .sv_bad_a64
			adds x9, x9, x13
			b.cs .sv_bad_a64
			mov x0, 0
			ret
		.sv_bad_a64:
			mov x0, wabi.WIN_EINVAL
			ret
		end

		// evdev_to_hid(arg0=evdev:i32) -> ret0=u32 USB HID Usage Page 0x07 (0 if unmapped)
		align 16
	evdev_to_hid:
		do
			let ev @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			t0:32 = ev:32
			if t0:32 <s 0 then
				r0 = 0
				ret
			end
			if t0:32 >=u 128 then
				r0 = 0
				ret
			end
			addr @t1, _evdev_hid_lut
			t1 += t0
			r0:32 = mem8[t1]
			ret
		end

	_evdev_hid_lut:
		// 0..15: 0, Esc, 1..0, -, =, Backspace, Tab
		byte 0x00, 0x29, 0x1E, 0x1F, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x2D, 0x2E, 0x2A, 0x2B
		// 16..31: Q, W, E, R, T, Y, U, I, O, P, [, ], Enter, LCtrl, A, S
		byte 0x14, 0x1A, 0x08, 0x15, 0x17, 0x1C, 0x18, 0x0C, 0x12, 0x13, 0x2F, 0x30, 0x28, 0xE0, 0x04, 0x16
		// 32..47: D, F, G, H, J, K, L, ;, ', `, LShift, \, Z, X, C, V
		byte 0x07, 0x09, 0x0A, 0x0B, 0x0D, 0x0E, 0x0F, 0x33, 0x34, 0x35, 0xE1, 0x31, 0x1D, 0x1B, 0x06, 0x19
		// 48..63: B, N, M, ,, ., /, RShift, KP*, LAlt, Space, CapsLock, F1..F5
		byte 0x05, 0x11, 0x10, 0x36, 0x37, 0x38, 0xE5, 0x55, 0xE2, 0x2C, 0x39, 0x3A, 0x3B, 0x3C, 0x3D, 0x3E
		// 64..79: F6..F10, NumLock, ScrollLock, KP7, KP8, KP9, KP-, KP4, KP5, KP6, KP+, KP1
		byte 0x3F, 0x40, 0x41, 0x42, 0x43, 0x53, 0x47, 0x5F, 0x60, 0x61, 0x56, 0x5C, 0x5D, 0x5E, 0x57, 0x59
		// 80..95: KP2, KP3, KP0, KP., 0, 0, NonUS\, F11, F12, 0..0
		byte 0x5A, 0x5B, 0x62, 0x63, 0x00, 0x00, 0x64, 0x44, 0x45, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
		// 96..111: KPEnter, RCtrl, KP/, SysRq, RAlt, 0, Home, Up, PgUp, Left, Right, End, Down, PgDn, Ins, Del
		byte 0x58, 0xE4, 0x54, 0x46, 0xE6, 0x00, 0x4A, 0x52, 0x4B, 0x50, 0x4F, 0x4D, 0x51, 0x4E, 0x49, 0x4C
		// 112..127: 0..0, LMeta(125), RMeta(126), Compose(127)
		byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xE3, 0xE7, 0x65

		// uri_list_to_paths(src, src_len, dst, dst_cap) -> (written_bytes_or_err: i64, file_count: u32)
		// Parses RFC 2483 / 3986 `text/uri-list` (`file://[localhost]/path%20name\r\n`) into NUL-separated UTF-8 paths.
		align 16
	uri_list_to_paths:
		do
			let src_in @ abi.arg0, slen_in @ abi.arg1, dst_in @ abi.arg2, dcap_in @ abi.arg3
			let r0 @ abi.ret0, r1 @ abi.ret1
			let t0 @ abi.t0, t1 @ abi.t1

			if dst_in == 0 then
				r0 = wabi.WIN_EINVAL
				r1 = 0
				ret
			end
			if dcap_in == 0 then
				r0 = wabi.WIN_ENOMEM
				r1 = 0
				ret
			end
			if slen_in ~= 0 then
				if src_in == 0 then
					r0 = wabi.WIN_EINVAL
					r1 = 0
					ret
				end
			end

			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src: u64, slen: u64, dst: u64, dcap: u64, count: u64), align 16
				let pos @ abi.s0, out_pos @ abi.s1, cur @ abi.s2, nxt @ abi.s3, tmp @ abi.s4
				mem64[stack + frame.src] = src_in
				mem64[stack + frame.slen] = slen_in
				mem64[stack + frame.dst] = dst_in
				mem64[stack + frame.dcap] = dcap_in
				t0 = 0
				mem64[stack + frame.count] = t0
				pos = 0
				out_pos = 0

				while pos <u slen_in do
					// Find end of line (LF or EOF)
					cur := pos
					t0 = mem64[stack + frame.src]
					while cur <u slen_in do
						t1:32 = mem8[t0 + cur]
						if t1:32 == 10 then
							break
						end
						cur += 1
					end
					// Advance nxt past LF; trim trailing CR on [pos..cur)
					nxt := cur
					if nxt <u slen_in then
						nxt += 1
					end
					if cur >u pos then
						t1 := cur
						t1 -= 1
						t1:32 = mem8[t0 + t1]
						if t1:32 == 13 then
							cur -= 1
						end
					end

					// Skip empty lines & '#' comments
					if cur >u pos then
						t1:32 = mem8[t0 + pos]
						if t1:32 ~= '#' then
							// Strip optional "file://" prefix (7 bytes)
							tmp := cur
							tmp -= pos
							if tmp >=u 7 then
								tmp := t0
								tmp += pos
								t1:32 = mem8[tmp]
								if t1:32 == 'f' then
									t1:32 = mem8[tmp + 1]
									if t1:32 == 'i' then
										t1:32 = mem8[tmp + 2]
										if t1:32 == 'l' then
											t1:32 = mem8[tmp + 3]
											if t1:32 == 'e' then
												t1:32 = mem8[tmp + 4]
												if t1:32 == ':' then
													t1:32 = mem8[tmp + 5]
													if t1:32 == '/' then
														t1:32 = mem8[tmp + 6]
														if t1:32 == '/' then
															pos += 7
															// Skip optional host component before '/' (e.g. "localhost")
															if pos <u cur then
																t1:32 = mem8[t0 + pos]
																if t1:32 ~= '/' then
																	while pos <u cur do
																		t1:32 = mem8[t0 + pos]
																		if t1:32 == '/' then
																			break
																		end
																		pos += 1
																	end
																end
															end
														end
													end
												end
											end
										end
									end
								end
							end

							if pos <u cur then
								// Copy line decoding %XX escapes into dst
								while pos <u cur do
									t0 = mem64[stack + frame.src]
									tmp := t0
									tmp += pos
									t1:32 = mem8[tmp]
									if t1:32 == '%' then
										t0 := pos
										t0 += 2
										if t0 <u cur then
											// Decode high hex nibble
											t1:32 = mem8[tmp + 1]
											if t1:32 >=u '0' then
												if t1:32 <=u '9' then
													t1 -= '0'
													goto .ul_hi_ok
												end
											end
											if t1:32 >=u 'A' then
												if t1:32 <=u 'F' then
													t1 -= 'A'
													t1 += 10
													goto .ul_hi_ok
												end
											end
											if t1:32 >=u 'a' then
												if t1:32 <=u 'f' then
													t1 -= 'a'
													t1 += 10
													goto .ul_hi_ok
												end
											end
											t1 = '%'
											goto .ul_emit_ch
											.ul_hi_ok:
											t0 := t1
											t0 <<= 4
											t1:32 = mem8[tmp + 2]
											if t1:32 >=u '0' then
												if t1:32 <=u '9' then
													t1 -= '0'
													goto .ul_lo_ok
												end
											end
											if t1:32 >=u 'A' then
												if t1:32 <=u 'F' then
													t1 -= 'A'
													t1 += 10
													goto .ul_lo_ok
												end
											end
											if t1:32 >=u 'a' then
												if t1:32 <=u 'f' then
													t1 -= 'a'
													t1 += 10
													goto .ul_lo_ok
												end
											end
											t1 = '%'
											goto .ul_emit_ch
											.ul_lo_ok:
											t1 |= t0
											pos += 2
										end
									end
									.ul_emit_ch:
									// Reject embedded NUL bytes inside a single URI path
									if t1:32 ~= 0 then
										t0 = mem64[stack + frame.dcap]
										if out_pos >=u t0 then
											r0 = wabi.WIN_ENOMEM
											r1 = 0
											goto .ul_done
										end
										tmp = mem64[stack + frame.dst]
										mem8[tmp + out_pos] = t1:32
										out_pos += 1
									end
									pos += 1
								end
								// NUL-terminate this path
								t0 = mem64[stack + frame.dcap]
								if out_pos >=u t0 then
									r0 = wabi.WIN_ENOMEM
									r1 = 0
									goto .ul_done
								end
								tmp = mem64[stack + frame.dst]
								t1 = 0
								mem8[tmp + out_pos] = t1:32
								out_pos += 1
								t0 = mem64[stack + frame.count]
								t0 += 1
								mem64[stack + frame.count] = t0
							end
						end
					end
					pos := nxt
					slen_in = mem64[stack + frame.slen]
				end

				if out_pos == 0 then
					tmp = mem64[stack + frame.dst]
					t1 = 0
					mem8[tmp] = t1:32
				end
				r0 := out_pos
				r1 = mem64[stack + frame.count]
				.ul_done:
			end
			ret
		end

	// evq_push_ime_preedit(q, cur_start, cur_end, utf8_len) -> 1 pushed / 0 full / WIN_EINVAL
	align 16
	evq_push_ime_preedit:
		do
			let q @ abi.arg0, cstart @ abi.arg1, cend @ abi.arg2, ulen @ abi.arg3
			let r0 @ abi.ret0, t0 @ abi.t0
			if q == 0 then
				r0 = wabi.WIN_EINVAL
				ret
			end
			frame save abi.lr, locals(ev: wabi.InputEvent), align 16
				t0 = wabi.EV_IME_PREEDIT
				mem32[stack + frame.ev + wabi.InputEvent.kind] = t0:32
				t0 = 0
				mem32[stack + frame.ev + wabi.InputEvent.flags] = t0:32
				mem32[stack + frame.ev + wabi.InputEvent.a] = cstart:32
				mem32[stack + frame.ev + wabi.InputEvent.b] = cend:32
				mem32[stack + frame.ev + wabi.InputEvent.c] = ulen:32
				mem32[stack + frame.ev + wabi.InputEvent.d] = t0:32
				mem64[stack + frame.ev + wabi.InputEvent.time_ms] = t0
				addr_stack @cstart, frame.ev
				invoke evq_push
			end
			ret
		end

	// evq_push_drop_files(q, x_px, y_px, count_and_bytes = count | (bytes << 32)) -> 1 pushed / 0 full / WIN_EINVAL
	align 16
	evq_push_drop_files:
		do
			let q @ abi.arg0, xp @ abi.arg1, yp @ abi.arg2, packed @ abi.arg3
			let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			if q == 0 then
				r0 = wabi.WIN_EINVAL
				ret
			end
			frame save abi.lr, locals(ev: wabi.InputEvent), align 16
				t0 = wabi.EV_DROP_FILES
				mem32[stack + frame.ev + wabi.InputEvent.kind] = t0:32
				t0 = 0
				mem32[stack + frame.ev + wabi.InputEvent.flags] = t0:32
				mem32[stack + frame.ev + wabi.InputEvent.a] = xp:32
				mem32[stack + frame.ev + wabi.InputEvent.b] = yp:32
				mem32[stack + frame.ev + wabi.InputEvent.c] = packed:32
				t1 := packed
				t1 >>= 32
				mem32[stack + frame.ev + wabi.InputEvent.d] = t1:32
				mem64[stack + frame.ev + wabi.InputEvent.time_ms] = t0
				addr_stack @xp, frame.ev
				invoke evq_push
			end
			ret
		end

	// ime_rect_get(win, out_rect) -> WIN_OK / WIN_EINVAL / WIN_ECLOSED / WIN_EUNSUPPORTED
	align 16
	ime_rect_get:
		if_abi linux
			do
				let win @ abi.arg0, out_r @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
				if win == 0 then
					r0 = wabi.WIN_EINVAL
					ret
				end
				if out_r == 0 then
					r0 = wabi.WIN_EINVAL
					ret
				end
				t0:32 = mem32[win + wabi.Window.backend_id]
				if t0:32 == wabi.WIN_BACKEND_NONE then
					r0 = wabi.WIN_ECLOSED
					ret
				end
				t0 = mem64[win + wabi.Window.backend_storage]
				if t0 == 0 then
					r0 = wabi.WIN_EINVAL
					ret
				end
				t1 = mem64[t0 + LinuxWinAdapter.ime_rect]
				mem64[out_r] = t1
				t1 = mem64[t0 + LinuxWinAdapter.ime_rect + 8]
				mem64[out_r + 8] = t1
				r0 = 0
				ret
			end
	else
		do
			let win @ abi.arg0, out_r @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
			if win == 0 then
				r0 = wabi.WIN_EINVAL
				ret
			end
			if out_r == 0 then
				r0 = wabi.WIN_EINVAL
				ret
			end
			t0:32 = mem32[win + wabi.Window.backend_id]
			if t0:32 == wabi.WIN_BACKEND_NONE then
				r0 = wabi.WIN_ECLOSED
				ret
			end
			t0 = 0
			mem64[out_r] = t0
			mem64[out_r + 8] = t0
			r0 = wabi.WIN_EUNSUPPORTED
			ret
		end
		end

		// csd_hit_test(arg0=const Window*, arg1=x:i32, arg2=y:i32, arg3=border_px:u32 | (titlebar_h:u32 << 16))
		// -> ret0 = WIN_HIT_NONE (0) | EDGE_* (1..10) | WIN_HIT_CLIENT (16) | WIN_HIT_CAPTION (17)
		// Half-open bounds [0, w) x [0, h); suppresses resize edges while MAXIMIZED or FULLSCREEN; corners win over edges.
	csd_hit_test:
		if_arch x86_64
			if_abi win64_x64
				mov r10, rcx                            // win
				movsxd rax, edx                         // x
				movsxd r11, r8d                         // y
				mov r8d, r9d                            // packed border | (titlebar_h << 16)
			else
				mov r10, rdi                            // win
				movsxd rax, esi                         // x
				movsxd r11, edx                         // y
				mov r8d, ecx                            // packed
			end
			test r10, r10
			jz .ht_none_x64
			mov ecx, [r10 + wabi.Window.client_w]
			mov edx, [r10 + wabi.Window.client_h]
			test ecx, ecx
			jz .ht_none_x64
			test edx, edx
			jz .ht_none_x64
			test rax, rax
			js .ht_none_x64
			test r11, r11
			js .ht_none_x64
			cmp rax, rcx
			jge .ht_none_x64
			cmp r11, rdx
			jge .ht_none_x64

			mov r9d, r8d
			and r9d, 0xFFFF                             // border_px
			shr r8d, 16                                 // titlebar_h

			// Suppress resize borders when maximized or fullscreen
			test dword [r10 + wabi.Window.state], wabi.WIN_STATE_MAXIMIZED | wabi.WIN_STATE_FULLSCREEN
			jnz .ht_cap_x64
			test r9d, r9d
			jz .ht_cap_x64

			// Build EDGE_* bitmask: TOP=1, BOTTOM=2, LEFT=4, RIGHT=8
			xor r10d, r10d
			cmp r11, r9
			jge .ht_chk_bot_x64
			or r10d, wabi.EDGE_TOP
			jmp .ht_chk_left_x64
		.ht_chk_bot_x64:
			sub rdx, r9
			cmp r11, rdx
			jl .ht_chk_left_x64
			or r10d, wabi.EDGE_BOTTOM
		.ht_chk_left_x64:
			cmp rax, r9
			jge .ht_chk_right_x64
			or r10d, wabi.EDGE_LEFT
			jmp .ht_chk_edge_x64
		.ht_chk_right_x64:
			sub rcx, r9
			cmp rax, rcx
			jl .ht_chk_edge_x64
			or r10d, wabi.EDGE_RIGHT
		.ht_chk_edge_x64:
			test r10d, r10d
			jz .ht_cap_x64
			mov eax, r10d
			ret

		.ht_cap_x64:
			cmp r11, r8
			jge .ht_client_x64
			mov eax, wabi.WIN_HIT_CAPTION
			ret
		.ht_client_x64:
			mov eax, wabi.WIN_HIT_CLIENT
			ret
		.ht_none_x64:
			xor eax, eax
			ret
		elseif_arch aarch64
			cbz x0, .ht_none_a64
			sxtw x9, w1                                 // x
			sxtw x10, w2                                // y
			ldr w11, [x0, wabi.Window.client_w]
			ldr w12, [x0, wabi.Window.client_h]
			cbz w11, .ht_none_a64
			cbz w12, .ht_none_a64
			tbnz x9, 63, .ht_none_a64
			tbnz x10, 63, .ht_none_a64
			cmp x9, x11
			b.ge .ht_none_a64
			cmp x10, x12
			b.ge .ht_none_a64

			and w13, w3, 0xFFFF                         // border_px
			lsr w14, w3, 16                             // titlebar_h

			ldr w15, [x0, wabi.Window.state]
			tst w15, wabi.WIN_STATE_MAXIMIZED | wabi.WIN_STATE_FULLSCREEN
			b.ne .ht_cap_a64
			cbz w13, .ht_cap_a64

			mov w15, 0
			cmp x10, x13
			b.ge .ht_chk_bot_a64
			orr w15, w15, wabi.EDGE_TOP
			b .ht_chk_left_a64
		.ht_chk_bot_a64:
			sub x12, x12, x13
			cmp x10, x12
			b.lt .ht_chk_left_a64
			orr w15, w15, wabi.EDGE_BOTTOM
		.ht_chk_left_a64:
			cmp x9, x13
			b.ge .ht_chk_right_a64
			orr w15, w15, wabi.EDGE_LEFT
			b .ht_chk_edge_a64
		.ht_chk_right_a64:
			sub x11, x11, x13
			cmp x9, x11
			b.lt .ht_chk_edge_a64
			orr w15, w15, wabi.EDGE_RIGHT
		.ht_chk_edge_a64:
			cbz w15, .ht_cap_a64
			mov w0, w15
			ret

		.ht_cap_a64:
			cmp x10, x14
			b.ge .ht_client_a64
			mov x0, wabi.WIN_HIT_CAPTION
			ret
		.ht_client_a64:
			mov x0, wabi.WIN_HIT_CLIENT
			ret
		.ht_none_a64:
			mov x0, 0
			ret
		end

		// ---- 3. Common Accessors ----

		// state(arg0=const Window*) -> u32 WIN_STATE_* (0 if null or closed)
	state:
		if_arch x86_64
			if_abi win64_x64
				mov r10, rcx
			else
				mov r10, rdi
			end
			xor eax, eax
			test r10, r10
			jz .ws_z_x64
			cmp dword [r10 + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
			je .ws_z_x64
			mov eax, [r10 + wabi.Window.state]
		.ws_z_x64:
			ret
		elseif_arch aarch64
			cbz x0, .ws_z_a64
			ldr w9, [x0, wabi.Window.backend_id]
			cbz w9, .ws_z_a64
			ldr w0, [x0, wabi.Window.state]
			ret
		.ws_z_a64:
			mov x0, 0
			ret
		end

		// has_blur(arg0=const Window*) -> u32 0 | 1
	has_blur:
		if_arch x86_64
			if_abi win64_x64
				mov r10, rcx
			else
				mov r10, rdi
			end
			xor eax, eax
			test r10, r10
			jz .wb_z_x64
			cmp dword [r10 + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
			je .wb_z_x64
			mov eax, [r10 + wabi.Window.blur_active]
		.wb_z_x64:
			ret
		elseif_arch aarch64
			cbz x0, .wb_z_a64
			ldr w9, [x0, wabi.Window.backend_id]
			cbz w9, .wb_z_a64
			ldr w0, [x0, wabi.Window.blur_active]
			ret
		.wb_z_a64:
			mov x0, 0
			ret
		end

		// next_event(arg0=Window*, arg1=InputEvent* out_ev) -> 1 popped / 0 empty / negative err
	next_event:
		if_arch x86_64
			if_abi win64_x64
				frame outargs 32, align 16
					mov rax, wabi.WIN_EINVAL
					test rcx, rcx
					jz .wne_done_w64
					test rdx, rdx
					jz .wne_done_w64
					mov rax, wabi.WIN_ECLOSED
					cmp dword [rcx + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					je .wne_done_w64
					mov rcx, [rcx + wabi.Window.queue_ptr]
					call evq_pop
				.wne_done_w64:
				end
				ret
			else
				frame align 16
					mov rax, wabi.WIN_EINVAL
					test rdi, rdi
					jz .wne_done_s64
					test rsi, rsi
					jz .wne_done_s64
					mov rax, wabi.WIN_ECLOSED
					cmp dword [rdi + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					je .wne_done_s64
					mov rdi, [rdi + wabi.Window.queue_ptr]
					call evq_pop
				.wne_done_s64:
				end
				ret
			end
		elseif_arch aarch64
			frame save x30, align 16
				mov x9, x0
				mov x0, wabi.WIN_EINVAL
				cbz x9, .wne_done_a64
				cbz x1, .wne_done_a64
				mov x0, wabi.WIN_ECLOSED
				ldr w10, [x9, wabi.Window.backend_id]
				cbz w10, .wne_done_a64
				ldr x0, [x9, wabi.Window.queue_ptr]
				bl evq_pop
			.wne_done_a64:
			end
			ret
		end

		// ---- 4. Platform-Dispatched Lifecycle, Poll/Pump, Present, Title, Ops & Close ----

		// pending(win) -> 1 queued / 0 empty / negative WIN_E*; never waits or reads a descriptor.
		if_abi linux
		pending:
			do
				let win @ abi.arg0, rv @ abi.ret0, p @ abi.t0, q @ abi.t1, v @ abi.arg2
				if win == 0 then
					rv = wabi.WIN_EINVAL
					ret
				end
				v:32 = mem32[win + wabi.Window.backend_id]
				if v:32 == wabi.WIN_BACKEND_NONE then
					rv = wabi.WIN_ECLOSED
					ret
				end
				p = mem64[win + wabi.Window.queue_ptr]
				if p ~= 0 then
					q:32 = mem32[p + wabi.WinEventQueue.head]
					v:32 = mem32[p + wabi.WinEventQueue.tail]
					if q:32 ~= v:32 then
						rv = 1
						ret
					end
				end
				p = mem64[win + wabi.Window.backend_storage]
				if p == 0 then
					rv = wabi.WIN_EINVAL
					ret
				end
				v:32 = mem32[win + wabi.Window.backend_id]
				if v:32 == wabi.WIN_BACKEND_WAYLAND then
					q:32 = mem32[p + LinuxWinAdapter.lw + lwin.LinuxWindow.storage + wl_os.WlWindow.ev_head]
					v:32 = mem32[p + LinuxWinAdapter.lw + lwin.LinuxWindow.storage + wl_os.WlWindow.ev_tail]
					if q:32 ~= v:32 then
						rv = 1
						ret
					end
				elseif v:32 == wabi.WIN_BACKEND_X11 then
					q:32 = mem32[p + LinuxWinAdapter.lw + lwin.LinuxWindow.storage + x11_os.X11Window.ev_count]
					if q:32 ~= 0 then
						rv = 1
						ret
					end
				end
				movi @q, LinuxWinAdapter.inp + wl_abi.LinuxInput.resized
				q += p
				v:32 = mem32[q]
				if v:32 ~= 0 then
					rv = 1
					ret
				end
				movi @q, LinuxWinAdapter.inp + wl_abi.LinuxInput.quit_req
				q += p
				v:32 = mem32[q]
				if v:32 ~= 0 then
					rv = 1
					ret
				end
				rv = 0
				ret
			end
	else
		pending:
			do
				let win @ abi.arg0, rv @ abi.ret0, p @ abi.t0, q @ abi.t1, v @ abi.arg2
				if win == 0 then
					rv = wabi.WIN_EINVAL
					ret
				end
				v:32 = mem32[win + wabi.Window.backend_id]
				if v:32 == wabi.WIN_BACKEND_NONE then
					rv = wabi.WIN_ECLOSED
					ret
				end
				p = mem64[win + wabi.Window.queue_ptr]
				if p ~= 0 then
					q:32 = mem32[p + wabi.WinEventQueue.head]
					v:32 = mem32[p + wabi.WinEventQueue.tail]
					if q:32 ~= v:32 then
						rv = 1
						ret
					end
				end
				rv = 0
				ret
			end
		end

		if_abi linux

			// Unified Linux Adapter (`sysv_x64` & `aapcs64`) -> std/os/linux_window.asm (Wayland + X11)

			// poll_fd(arg0=const Window*) -> borrowed compositor fd >= 0, or WIN_ECLOSED / WIN_EINVAL
		poll_fd:
			do
				let win @ abi.arg0, r0 @ abi.ret0
				let t0 @ abi.t0, st @ abi.arg2
				if win == 0 then
					r0 = wabi.WIN_EINVAL
					ret
				end
				t0:32 = mem32[win + wabi.Window.backend_id]
				if t0 == 0 then
					r0 = wabi.WIN_ECLOSED
					ret
				end
				st = mem64[win + wabi.Window.backend_storage]
				if st == 0 then
					r0 = wabi.WIN_EINVAL
					ret
				end
				if t0 == wabi.WIN_BACKEND_WAYLAND then
					r0 = smem32[st + LinuxWinAdapter.lw + lwin.LinuxWindow.storage + wl_os.WlWindow.fd]
					ret
				elseif t0 == wabi.WIN_BACKEND_X11 then
					r0 = smem32[st + LinuxWinAdapter.lw + lwin.LinuxWindow.storage + x11_os.X11Window.fd]
					ret
				end
				r0 = wabi.WIN_EUNSUPPORTED
				ret
			end

		// open(arg0=Window*, arg1=const WinConfig*, arg2=WinEventQueue*) -> WIN_OK / negative err
		open:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
				let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
				let win @ abi.s0, cfg @ abi.s1, queue @ abi.s2, adp @ abi.s3
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
					win = a0
					cfg = a1
					queue = a2
					if win == 0 then
						r0 = wabi.WIN_EINVAL
						goto .wo_done
					end
					if cfg == 0 then
						r0 = wabi.WIN_EINVAL
						goto .wo_done
					end
					if queue == 0 then
						r0 = wabi.WIN_EINVAL
						goto .wo_done
					end
					t0:32 = mem32[cfg + wabi.WinConfig.size]
					if t0 ~= wabi.WinConfig.SIZE then
						r0 = wabi.WIN_EINVAL
						goto .wo_done
					end
					t0:32 = mem32[cfg + wabi.WinConfig.width]
					if t0 == 0 then
						r0 = wabi.WIN_EINVAL
						goto .wo_done
					end
					t0:32 = mem32[cfg + wabi.WinConfig.height]
					if t0 == 0 then
						r0 = wabi.WIN_EINVAL
						goto .wo_done
					end
					adp = mem64[win + wabi.Window.backend_storage]
					if adp == 0 then
						r0 = wabi.WIN_EINVAL
						goto .wo_done
					end
					t0 = mem64[win + wabi.Window.backend_bytes]
					movi @t1, WIN_BACKEND_BYTES
					if t0 <u t1 then
						r0 = wabi.WIN_ENOMEM
						goto .wo_done
					end

					// WIN_CFG_ALLOW_LEGACY is retained as a harmless no-op bit for backwards compatibility.
					movi @t1, LinuxWinAdapter.cursor_mode
					t1 += adp
					t0 = 0
					mem32[t1] = t0:32
					mem32[t1 + 4] = t0:32               // clip_len = 0

					a0 = queue
					invoke evq_init
					mem64[win + wabi.Window.queue_ptr] = queue
					t0 = wabi.WIN_BACKEND_NONE
					mem32[win + wabi.Window.backend_id] = t0:32
					t0 = 0
					mem32[win + wabi.Window.blur_active] = t0:32
					mem32[win + wabi.Window.state] = t0:32
					t0:32 = mem32[cfg + wabi.WinConfig.flags]
					mem32[win + wabi.Window.cfg_flags] = t0:32

					// Forward WIN_CFG_NO_ESC_QUIT & !WIN_CFG_SSD -> WIN_CFG_CSD to LinuxWindow before lwin.open
					a1 = 0
					t1:32 = t0:32
					t1:32 &= wabi.WIN_CFG_NO_ESC_QUIT
					if t1:32 ~= 0 then
						a1:32 |= wl_abi.WIN_CFG_NO_ESC_QUIT
					end
					t1:32 = t0:32
					t1:32 &= wabi.WIN_CFG_SSD
					if t1:32 == 0 then
						a1:32 |= wl_abi.WIN_CFG_CSD
					end
					t1:32 = t0:32
					t1:32 &= wabi.WIN_CFG_MAXIMIZED
					if t1:32 ~= 0 then
						a1:32 |= wl_abi.WIN_CFG_MAXIMIZED
					end
					t1:32 = t0:32
					t1:32 &= wabi.WIN_CFG_LOGICAL_SIZE
					if t1:32 ~= 0 then
						a1:32 |= wl_abi.WIN_CFG_LOGICAL_SIZE
					end
					a0 = adp
					a0 += LinuxWinAdapter.lw
					invoke lwin.set_config

					// Forward WinConfig.app_id_utf8_z to LinuxWindow before lwin.open
					a1 = mem64[cfg + wabi.WinConfig.app_id_utf8_z]
					if a1 ~= 0 then
						a0 = adp
						a0 += LinuxWinAdapter.lw
						invoke lwin.set_app_id
					end

					// lwin.open(arg0=&adapter.lw, arg1=&adapter.inp, arg2=envp, arg3=width, arg4=height, arg5=title)
					a0 = adp
					a0 += LinuxWinAdapter.lw
					movi @a1, LinuxWinAdapter.inp
					a1 += adp
					a2 = mem64[cfg + wabi.WinConfig.platform_ctx]
					a3:32 = mem32[cfg + wabi.WinConfig.width]
					a4:32 = mem32[cfg + wabi.WinConfig.height]
					a5 = mem64[cfg + wabi.WinConfig.title_utf8_z]
					if a5 == 0 then
						addr.near @a5, _win_def_title
					end
					invoke lwin.open
					if r0 <s 0 then
						r0 = wabi.WIN_EIO
						goto .wo_done
					end

					t0:32 = mem32[adp + LinuxWinAdapter.lw + lwin.LinuxWindow.width]
					mem32[win + wabi.Window.client_w] = t0:32
					t0:32 = mem32[adp + LinuxWinAdapter.lw + lwin.LinuxWindow.height]
					mem32[win + wabi.Window.client_h] = t0:32
					t0:32 = mem32[adp + LinuxWinAdapter.lw + lwin.LinuxWindow.backend]
					if t0 == lwin.LINUX_WIN_WAYLAND then
						t1 = wabi.WIN_BACKEND_WAYLAND
					else
						t1 = wabi.WIN_BACKEND_X11
					end
					mem32[win + wabi.Window.backend_id] = t1:32
					a0 = win
					invoke backing_scale
					movi @t0, LinuxWinAdapter.reported_scale
					t0 += adp
					mem32[t0] = r0:32
					a0 = adp
					a0 += LinuxWinAdapter.lw
					invoke lwin.state
					t0 = wabi.WIN_STATE_FOCUSED
					t1:32 = r0:32
					t1:32 &= wl_abi.WIN_STATE_CSD
					if t1:32 ~= 0 then
						t0:32 |= wabi.WIN_STATE_CSD
					end
					t1:32 = r0:32
					t1:32 &= wl_abi.WIN_STATE_MAXIMIZED
					if t1:32 ~= 0 then
						t0:32 |= wabi.WIN_STATE_MAXIMIZED
					end
					t1:32 = r0:32
					t1:32 &= wl_abi.WIN_STATE_FULLSCREEN
					if t1:32 ~= 0 then
						t0:32 |= wabi.WIN_STATE_FULLSCREEN
					end
					mem32[win + wabi.Window.state] = t0:32
					r0 = 0
					.wo_done:
				end
				ret
			end

		// set_config(arg0=Window*, arg1=cfg_flags:u32) -> WIN_OK / WIN_EINVAL
		set_config:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
				frame save abi.lr, align 16
					if a0 == 0 then
						r0 = wabi.WIN_EINVAL
						goto .wsc_done
					end
					mem32[a0 + wabi.Window.cfg_flags] = a1:32
					t0 = mem64[a0 + wabi.Window.backend_storage]
					if t0 ~= 0 then
						a0 = t0
						a0 += LinuxWinAdapter.lw
						t0:32 = a1:32
						a1 = 0
						t1:32 = t0:32
						t1:32 &= wabi.WIN_CFG_NO_ESC_QUIT
						if t1:32 ~= 0 then
							a1:32 |= wl_abi.WIN_CFG_NO_ESC_QUIT
						end
						t1:32 = t0:32
						t1:32 &= wabi.WIN_CFG_SSD
						if t1:32 == 0 then
							a1:32 |= wl_abi.WIN_CFG_CSD
						end
						invoke lwin.set_config
					end
					r0 = 0
					.wsc_done:
				end
				ret
			end

		// pump(arg0=Window*) -> WIN_OK / negative err
		pump:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
				let win @ abi.s0, adp @ abi.s1, poll_rc @ abi.s2
				frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ev: wabi.InputEvent, wev: wl_abi.InputEvent, cur_x: u32, cur_y: u32), align 16
					win = a0
					if win == 0 then
						r0 = wabi.WIN_EINVAL
						goto .wp_done
					end
					t0:32 = mem32[win + wabi.Window.backend_id]
					if t0 == wabi.WIN_BACKEND_NONE then
						r0 = wabi.WIN_ECLOSED
						goto .wp_done
					end
					adp = mem64[win + wabi.Window.backend_storage]
					a0 = adp
					a0 += LinuxWinAdapter.lw
					a1 = 0                              // timeout_ms = 0 (non-blocking)
					invoke lwin.poll
					poll_rc = r0

					// Seed tracked pointer coordinates from LinuxInput before draining FIFO
					movi @t0, LinuxWinAdapter.inp + wl_abi.LinuxInput.mouse_x
					t0 += adp
					t1:32 = mem32[t0]
					mem32[stack + frame.cur_x] = t1:32
					movi @t0, LinuxWinAdapter.inp + wl_abi.LinuxInput.mouse_y
					t0 += adp
					t1:32 = mem32[t0]
					mem32[stack + frame.cur_y] = t1:32

					// Drain all queued Wayland/X11 events and translate into canonical 32B wabi.InputEvent
					.wp_drain:
					a0 = adp
					a0 += LinuxWinAdapter.lw
					addr_stack @a1, frame.wev
					invoke lwin.next_event
					if r0 == 0 then
						goto .wp_after_drain
					end

					// Normalize XKB/X11 mods (bits 0..3 direct; bit 6 Mod4 -> MOD_SUPER; drop NumLock/buttons)
					a2:32 = mem32[stack + frame.wev + wl_abi.InputEvent.mods]
					a3:32 = a2:32
					a3:32 &= 0x0f
					t1:32 = a2:32
					t1:32 &= 0x40
					if t1:32 ~= 0 then
						a3:32 |= wabi.MOD_SUPER
					end
					// a3:32 now holds normalized wabi.MOD_*

					t0:32 = mem32[stack + frame.wev + wl_abi.InputEvent.type]
					match t0
						when wl_abi.WIN_EV_KEY then
							t1 = wabi.EV_KEY
							mem32[stack + frame.ev + wabi.InputEvent.kind] = t1:32
							t1:32 = mem32[stack + frame.wev + wl_abi.InputEvent.val]
							if t1:32 == 2 then
								t1 = wabi.EVF_REPEAT
							elseif t1:32 ~= 0 then
								t1 = wabi.EVF_PRESS
							else
								t1 = wabi.EVF_RELEASE
							end
							mem32[stack + frame.ev + wabi.InputEvent.flags] = t1:32
							t1:32 = mem32[stack + frame.wev + wl_abi.InputEvent.code]
							mem32[stack + frame.ev + wabi.InputEvent.a] = t1:32
							mem32[stack + frame.ev + wabi.InputEvent.b] = a3:32
							// Translate evdev keycode + mods -> printable Unicode scalar for EV_KEY.c & EV_TEXT
							a2 = 0
							t0:32 = a3:32
							t0:32 &= wabi.MOD_CTRL | wabi.MOD_SUPER | wabi.MOD_ALT
							if t0:32 == 0 then
								if t1:32 <u 64 then
									t0:32 = a3:32
									t0:32 &= wabi.MOD_SHIFT
									if t0:32 ~= 0 then
										addr.near @a0, _win_evdev_shift
									else
										addr.near @a0, _win_evdev_ascii
									end
									a2 = mem8[a0 + t1]
									// Apply CapsLock toggle for ASCII letters
									t0:32 = a3:32
									t0:32 &= wabi.MOD_CAPS
									if t0:32 ~= 0 then
										if a2:32 >=u 0x61 then
											if a2:32 <=u 0x7A then
												a2:32 -= 0x20
											end
										elseif a2:32 >=u 0x41 then
											if a2:32 <=u 0x5A then
												a2:32 += 0x20
											end
										end
									end
								end
							end
							mem32[stack + frame.ev + wabi.InputEvent.c] = a2:32
							t1 = 0
							mem32[stack + frame.ev + wabi.InputEvent.d] = t1:32
							t1:32 = mem32[stack + frame.wev + wl_abi.InputEvent.time]
							mem64[stack + frame.ev + wabi.InputEvent.time_ms] = t1
							a0 = mem64[win + wabi.Window.queue_ptr]
							addr_stack @a1, frame.ev
							invoke evq_push
							// Printable repeats follow the same layout and modifiers as presses.
							t0:32 = mem32[stack + frame.ev + wabi.InputEvent.flags]
							if t0:32 ~= wabi.EVF_RELEASE then
								t0:32 = mem32[stack + frame.ev + wabi.InputEvent.c]
								if t0:32 ~= 0 then
									t1 = wabi.EV_TEXT
									mem32[stack + frame.ev + wabi.InputEvent.kind] = t1:32
									t1:32 = mem32[stack + frame.ev + wabi.InputEvent.flags]
									t1:32 &= wabi.EVF_REPEAT
									mem32[stack + frame.ev + wabi.InputEvent.flags] = t1:32
									mem32[stack + frame.ev + wabi.InputEvent.a] = t0:32
									t1 = 0
									mem32[stack + frame.ev + wabi.InputEvent.c] = t1:32
									a0 = mem64[win + wabi.Window.queue_ptr]
									addr_stack @a1, frame.ev
									invoke evq_push
								end
							end

						when wl_abi.WIN_EV_MOTION then
							t0:32 = mem32[stack + frame.wev + wl_abi.InputEvent.code]
							if t0:32 == 1 then
								// Relative pointer motion from Wayland zwp_relative_pointer_v1
								t1 = wabi.EV_POINTER_MOTION
								mem32[stack + frame.ev + wabi.InputEvent.kind] = t1:32
								t1 = wabi.EVF_RELATIVE
								mem32[stack + frame.ev + wabi.InputEvent.flags] = t1:32
								t1:32 = mem32[stack + frame.cur_x]
								mem32[stack + frame.ev + wabi.InputEvent.a] = t1:32
								t1:32 = mem32[stack + frame.cur_y]
								mem32[stack + frame.ev + wabi.InputEvent.b] = t1:32
								t1:32 = mem32[stack + frame.wev + wl_abi.InputEvent.val]
								mem32[stack + frame.ev + wabi.InputEvent.c] = t1:32
								t1:32 = mem32[stack + frame.wev + wl_abi.InputEvent.aux]
								mem32[stack + frame.ev + wabi.InputEvent.d] = t1:32
							else
								a2:32 = mem32[stack + frame.cur_x]
								t0:32 = mem32[stack + frame.cur_y]
								t1:32 = mem32[stack + frame.wev + wl_abi.InputEvent.val]
								mem32[stack + frame.cur_x] = t1:32
								mem32[stack + frame.ev + wabi.InputEvent.a] = t1:32
								a2:32 = -a2:32
								a2:32 += t1:32
								t1:32 = mem32[stack + frame.wev + wl_abi.InputEvent.aux]
								mem32[stack + frame.cur_y] = t1:32
								mem32[stack + frame.ev + wabi.InputEvent.b] = t1:32
								t0:32 = -t0:32
								t0:32 += t1:32
								t1 = wabi.EV_POINTER_MOTION
								mem32[stack + frame.ev + wabi.InputEvent.kind] = t1:32
								movi @a0, LinuxWinAdapter.cursor_mode
								a0 += adp
								t1:32 = mem32[a0]
								if t1:32 == wabi.CURSOR_MODE_LOCKED then
									t1 = wabi.EVF_RELATIVE
									mem32[stack + frame.ev + wabi.InputEvent.flags] = t1:32
									mem32[stack + frame.ev + wabi.InputEvent.c] = a2:32
									mem32[stack + frame.ev + wabi.InputEvent.d] = t0:32
								else
									t1 = 0
									mem32[stack + frame.ev + wabi.InputEvent.flags] = t1:32
									mem32[stack + frame.ev + wabi.InputEvent.c] = t1:32
									mem32[stack + frame.ev + wabi.InputEvent.d] = a3:32
								end
							end
							t1:32 = mem32[stack + frame.wev + wl_abi.InputEvent.time]
							mem64[stack + frame.ev + wabi.InputEvent.time_ms] = t1
							a0 = mem64[win + wabi.Window.queue_ptr]
							addr_stack @a1, frame.ev
							invoke evq_push

						when wl_abi.WIN_EV_ENTER then
							t1:32 = mem32[stack + frame.wev + wl_abi.InputEvent.val]
							mem32[stack + frame.cur_x] = t1:32
							mem32[stack + frame.ev + wabi.InputEvent.a] = t1:32
							t1:32 = mem32[stack + frame.wev + wl_abi.InputEvent.aux]
							mem32[stack + frame.cur_y] = t1:32
							mem32[stack + frame.ev + wabi.InputEvent.b] = t1:32
							t1 = wabi.EV_POINTER_MOTION
							mem32[stack + frame.ev + wabi.InputEvent.kind] = t1:32
							t1 = 0
							mem32[stack + frame.ev + wabi.InputEvent.flags] = t1:32
							mem32[stack + frame.ev + wabi.InputEvent.c] = t1:32
							mem32[stack + frame.ev + wabi.InputEvent.d] = a3:32
							t1:32 = mem32[stack + frame.wev + wl_abi.InputEvent.time]
							mem64[stack + frame.ev + wabi.InputEvent.time_ms] = t1
							a0 = mem64[win + wabi.Window.queue_ptr]
							addr_stack @a1, frame.ev
							invoke evq_push

						when wl_abi.WIN_EV_BUTTON then
							// Remap Linux button bitmask (1=L, 2=R, 4=M, 8=Back, 16=Forward) -> wabi (1=L, 2=M, 3=R, 4=Back, 5=Forward)
							t1:32 = mem32[stack + frame.wev + wl_abi.InputEvent.code]
							a2 = 0
							if t1:32 == 1 then
								a2 = wabi.BTN_LEFT
							elseif t1:32 == 4 then
								a2 = wabi.BTN_MIDDLE
							elseif t1:32 == 2 then
								a2 = wabi.BTN_RIGHT
							elseif t1:32 == 8 then
								a2 = wabi.BTN_BACK
							elseif t1:32 == 16 then
								a2 = wabi.BTN_FORWARD
							end
							if a2:32 ~= 0 then
								t1 = wabi.EV_POINTER_BUTTON
								mem32[stack + frame.ev + wabi.InputEvent.kind] = t1:32
								t1:32 = mem32[stack + frame.wev + wl_abi.InputEvent.val]
								if t1:32 ~= 0 then
									t1 = wabi.EVF_PRESS
								else
									t1 = wabi.EVF_RELEASE
								end
								mem32[stack + frame.ev + wabi.InputEvent.flags] = t1:32
								t1:32 = mem32[stack + frame.cur_x]
								mem32[stack + frame.ev + wabi.InputEvent.a] = t1:32
								t1:32 = mem32[stack + frame.cur_y]
								mem32[stack + frame.ev + wabi.InputEvent.b] = t1:32
								mem32[stack + frame.ev + wabi.InputEvent.c] = a2:32
								mem32[stack + frame.ev + wabi.InputEvent.d] = a3:32
								t1:32 = mem32[stack + frame.wev + wl_abi.InputEvent.time]
								mem64[stack + frame.ev + wabi.InputEvent.time_ms] = t1
								a0 = mem64[win + wabi.Window.queue_ptr]
								addr_stack @a1, frame.ev
								invoke evq_push
							end

						when wl_abi.WIN_EV_LEAVE then
							t1 = wabi.EV_POINTER_LEAVE
							mem32[stack + frame.ev + wabi.InputEvent.kind] = t1:32
							t1 = 0
							mem32[stack + frame.ev + wabi.InputEvent.flags] = t1:32
							mem64[stack + frame.ev + wabi.InputEvent.a] = t1
							mem64[stack + frame.ev + wabi.InputEvent.c] = t1
							t1:32 = mem32[stack + frame.wev + wl_abi.InputEvent.time]
							mem64[stack + frame.ev + wabi.InputEvent.time_ms] = t1
							a0 = mem64[win + wabi.Window.queue_ptr]
							addr_stack @a1, frame.ev
							invoke evq_push

						when wl_abi.WIN_EV_SCROLL then
							// 120-unit signed scroll (+down/+right; 120 = 1 detent)
							// aux != 0: already in 120-units (WL axis_value120 or X11 +/-120)
							// aux == 0: legacy WL 24.8 fixed-point -> (val * 120) / 2560 = (val * 3) / 64, preserving +/-1
							a2 = smem32[stack + frame.wev + wl_abi.InputEvent.val]
							if a2 ~= 0 then
								t1:32 = mem32[stack + frame.wev + wl_abi.InputEvent.aux]
								if t1:32 == 0 then
									if a2 >s 0 then
										t0 = a2
										a2 <<= 1
										a2 += t0
										a2 >>= 6
										if a2 == 0 then
											a2 = 1
										end
									else
										a2 = -a2
										t0 = a2
										a2 <<= 1
										a2 += t0
										a2 >>= 6
										if a2 == 0 then
											a2 = 1
										end
										a2 = -a2
									end
								end
								t1 = wabi.EV_POINTER_AXIS
								mem32[stack + frame.ev + wabi.InputEvent.kind] = t1:32
								t1 = 0
								mem32[stack + frame.ev + wabi.InputEvent.flags] = t1:32
								t0:32 = mem32[stack + frame.wev + wl_abi.InputEvent.code]
								if t0:32 == 0 then
									mem32[stack + frame.ev + wabi.InputEvent.a] = a2:32
									mem32[stack + frame.ev + wabi.InputEvent.b] = t1:32
								else
									mem32[stack + frame.ev + wabi.InputEvent.a] = t1:32
									mem32[stack + frame.ev + wabi.InputEvent.b] = a2:32
								end
								mem32[stack + frame.ev + wabi.InputEvent.c] = t1:32
								mem32[stack + frame.ev + wabi.InputEvent.d] = a3:32
								t1:32 = mem32[stack + frame.wev + wl_abi.InputEvent.time]
								mem64[stack + frame.ev + wabi.InputEvent.time_ms] = t1
								a0 = mem64[win + wabi.Window.queue_ptr]
								addr_stack @a1, frame.ev
								invoke evq_push
							end

						when wl_abi.WIN_EV_FOCUS then
							a2:32 = mem32[stack + frame.wev + wl_abi.InputEvent.val]
							t1:32 = mem32[win + wabi.Window.state]
							if a2:32 ~= 0 then
								t1:32 |= wabi.WIN_STATE_FOCUSED
								a2 = 1
							else
								movi @t0, 0xffffffff ^ wabi.WIN_STATE_FOCUSED
								t1:32 &= t0:32
								a2 = 0
							end
							mem32[win + wabi.Window.state] = t1:32
							t1 = wabi.EV_FOCUS
							mem32[stack + frame.ev + wabi.InputEvent.kind] = t1:32
							mem32[stack + frame.ev + wabi.InputEvent.flags] = a2:32
							t1 = 0
							mem64[stack + frame.ev + wabi.InputEvent.a] = t1
							mem64[stack + frame.ev + wabi.InputEvent.c] = t1
							t1:32 = mem32[stack + frame.wev + wl_abi.InputEvent.time]
							mem64[stack + frame.ev + wabi.InputEvent.time_ms] = t1
							a0 = mem64[win + wabi.Window.queue_ptr]
							addr_stack @a1, frame.ev
							invoke evq_push

						when wl_abi.WIN_EV_EXPOSE then
							t1 = wabi.EV_EXPOSE
							mem32[stack + frame.ev + wabi.InputEvent.kind] = t1:32
							t1 = 0
							mem32[stack + frame.ev + wabi.InputEvent.flags] = t1:32
							t1:32 = mem32[stack + frame.wev + wl_abi.InputEvent.val]
							mem32[stack + frame.ev + wabi.InputEvent.a] = t1:32
							t1:32 = mem32[stack + frame.wev + wl_abi.InputEvent.aux]
							mem32[stack + frame.ev + wabi.InputEvent.b] = t1:32
							t1 = 0
							mem64[stack + frame.ev + wabi.InputEvent.c] = t1
							mem64[stack + frame.ev + wabi.InputEvent.time_ms] = t1
							a0 = mem64[win + wabi.Window.queue_ptr]
							addr_stack @a1, frame.ev
							invoke evq_push

						when wl_abi.WIN_EV_CLOSE then
							t1:32 = mem32[win + wabi.Window.state]
							t0:32 = t1:32
							t0:32 &= wabi.WIN_STATE_CLOSE_REQUESTED
							if t0:32 == 0 then
								t1:32 |= wabi.WIN_STATE_CLOSE_REQUESTED
								mem32[win + wabi.Window.state] = t1:32
								t1 = wabi.EV_CLOSE
								mem32[stack + frame.ev + wabi.InputEvent.kind] = t1:32
								t1 = 0
								mem32[stack + frame.ev + wabi.InputEvent.flags] = t1:32
								mem64[stack + frame.ev + wabi.InputEvent.a] = t1
								mem64[stack + frame.ev + wabi.InputEvent.c] = t1
								mem64[stack + frame.ev + wabi.InputEvent.time_ms] = t1
								a0 = mem64[win + wabi.Window.queue_ptr]
								addr_stack @a1, frame.ev
								invoke evq_push
							end
					end
					goto .wp_drain

					.wp_after_drain:
					// Handle pending compositor resize via lwin.check_resize (up to 16384x16384) and emit EV_RESIZE with backing_scale_q8
					a0 = adp
					a0 += LinuxWinAdapter.lw
					movi @a1, LinuxWinAdapter.inp
					a1 += adp
					movi @a2, 16384
					movi @a3, 16384
					invoke lwin.check_resize
					if r0 <s 0 then
						goto .wp_done
					end
					if r0 == 0 then
						a0 = win
						invoke backing_scale
						movi @t0, LinuxWinAdapter.reported_scale
						t0 += adp
						t1 = mem32[t0]
						if r0:32 == t1:32 then
							r0 = 0
						elseif t1:32 == 0 then
							mem32[t0] = r0:32
							r0 = 0
						end
					end
					if r0 >s 0 then
						t0:32 = mem32[adp + LinuxWinAdapter.lw + lwin.LinuxWindow.width]
						mem32[win + wabi.Window.client_w] = t0:32
						mem32[stack + frame.ev + wabi.InputEvent.a] = t0:32
						t0:32 = mem32[adp + LinuxWinAdapter.lw + lwin.LinuxWindow.height]
						mem32[win + wabi.Window.client_h] = t0:32
						mem32[stack + frame.ev + wabi.InputEvent.b] = t0:32
						t0 = wabi.EV_RESIZE
						mem32[stack + frame.ev + wabi.InputEvent.kind] = t0:32
						t0 = 0
						mem32[stack + frame.ev + wabi.InputEvent.flags] = t0:32
						mem32[stack + frame.ev + wabi.InputEvent.d] = t0:32
						mem64[stack + frame.ev + wabi.InputEvent.time_ms] = t0
						a0 = win
						invoke backing_scale
						mem32[stack + frame.ev + wabi.InputEvent.c] = r0:32
						a0 = mem64[win + wabi.Window.queue_ptr]
						addr_stack @a1, frame.ev
						invoke evq_push
						if r0 ~= 0 then
							movi @t0, LinuxWinAdapter.reported_scale
							t0 += adp
							t1 = mem32[stack + frame.ev + wabi.InputEvent.c]
							mem32[t0] = t1:32
						end
					end

					// Sync compositor-driven MAXIMIZED / FULLSCREEN / CSD bits (clear-and-set) into Window.state
					a0 = adp
					a0 += LinuxWinAdapter.lw
					invoke lwin.state
					t0:32 = mem32[win + wabi.Window.state]
					movi @t1, ~(wabi.WIN_STATE_MAXIMIZED | wabi.WIN_STATE_FULLSCREEN | wabi.WIN_STATE_CSD)
					t0:32 &= t1:32
					t1:32 = r0:32
					t1:32 &= wl_abi.WIN_STATE_MAXIMIZED
					if t1:32 ~= 0 then
						t0:32 |= wabi.WIN_STATE_MAXIMIZED
					end
					t1:32 = r0:32
					t1:32 &= wl_abi.WIN_STATE_FULLSCREEN
					if t1:32 ~= 0 then
						t0:32 |= wabi.WIN_STATE_FULLSCREEN
					end
					t1:32 = r0:32
					t1:32 &= wl_abi.WIN_STATE_CSD
					if t1:32 ~= 0 then
						t0:32 |= wabi.WIN_STATE_CSD
					end
					mem32[win + wabi.Window.state] = t0:32

					// Synthesize EV_CLOSE once if legacy quit_req was triggered (e.g. Esc without NO_ESC_QUIT)
					movi @t1, LinuxWinAdapter.inp + wl_abi.LinuxInput.quit_req
					t1 += adp
					t0:32 = mem32[t1]
					if t0 ~= 0 then
						t0 = 0
						mem32[t1] = t0:32
						t1:32 = mem32[win + wabi.Window.state]
						t0:32 = t1:32
						t0:32 &= wabi.WIN_STATE_CLOSE_REQUESTED
						if t0:32 == 0 then
							t1:32 |= wabi.WIN_STATE_CLOSE_REQUESTED
							mem32[win + wabi.Window.state] = t1:32
							t0 = wabi.EV_CLOSE
							mem32[stack + frame.ev + wabi.InputEvent.kind] = t0:32
							t0 = 0
							mem32[stack + frame.ev + wabi.InputEvent.flags] = t0:32
							mem64[stack + frame.ev + wabi.InputEvent.a] = t0
							mem64[stack + frame.ev + wabi.InputEvent.c] = t0
							mem64[stack + frame.ev + wabi.InputEvent.time_ms] = t0
							a0 = mem64[win + wabi.Window.queue_ptr]
							addr_stack @a1, frame.ev
							invoke evq_push
						end
					end
					t0 = -32
					if poll_rc == t0 then
						// Compositor disconnected (-EPIPE): synthesize EV_CLOSE once
						t1:32 = mem32[win + wabi.Window.state]
						t0:32 = t1:32
						t0:32 &= wabi.WIN_STATE_CLOSE_REQUESTED
						if t0:32 == 0 then
							t1:32 |= wabi.WIN_STATE_CLOSE_REQUESTED
							mem32[win + wabi.Window.state] = t1:32
							t0 = wabi.EV_CLOSE
							mem32[stack + frame.ev + wabi.InputEvent.kind] = t0:32
							t0 = 0
							mem32[stack + frame.ev + wabi.InputEvent.flags] = t0:32
							mem64[stack + frame.ev + wabi.InputEvent.a] = t0
							mem64[stack + frame.ev + wabi.InputEvent.c] = t0
							mem64[stack + frame.ev + wabi.InputEvent.time_ms] = t0
							a0 = mem64[win + wabi.Window.queue_ptr]
							addr_stack @a1, frame.ev
							invoke evq_push
						end
					end
					r0 = 0
					.wp_done:
				end
				ret
			end

		// wait_events(arg0=Window*, arg1=timeout_ns:u64) -> WIN_OK / WIN_EAGAIN / err
		wait_events:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
				let win @ abi.s0, adp @ abi.s1
				frame save abi.lr, abi.s0, abi.s1, align 16
					win := a0
					if win == 0 then
						r0 = wabi.WIN_EINVAL
						goto .wwe_done
					end
					t0:32 = mem32[win + wabi.Window.backend_id]
					if t0:32 == wabi.WIN_BACKEND_NONE then
						r0 = wabi.WIN_ECLOSED
						goto .wwe_done
					end
					a0 = win
					invoke pending
					if r0 >s 0 then
						r0 = 0
						goto .wwe_done
					end
					if r0 <s 0 then
						goto .wwe_done
					end
					adp = mem64[win + wabi.Window.backend_storage]

					// Convert timeout_ns: 0 -> -1 (infinite), >0 -> clamp((timeout_ns + 999999)/1000000, 1, 0x7FFFFFFF)
					if a1 == 0 then
						movi @a1, -1
					else
						movi @t0, 0x0001DCD64FF0BDBF            // (0x7FFFFFFF * 1000000) - 999999
						if a1 >=u t0 then
							movi @a1, 0x7FFFFFFF
						else
							movi @t0, 999999
							a1 += t0
							if_arch x86_64
								mov rax, @a1
								xor edx, edx
								mov rcx, 1000000
								div rcx
								mov @a1, rax
							elseif_arch aarch64
								movz x9, 0x4240
								movk x9, 0x000F, lsl 16
								udiv x1, x1, x9
							end
							if a1:32 == 0 then
								a1 = 1
							end
						end
					end

					a0 = adp
					a0 += LinuxWinAdapter.lw
					invoke lwin.poll
					t0 = -32                                    // -EPIPE
					if r0 == t0 then
						r0 = wabi.WIN_ECLOSED
						goto .wwe_done
					end
					t0 = -4                                     // -EINTR: explicitly retryable
					if r0 == t0 then
						goto .wwe_done
					end
					t0 = -11                                    // -EAGAIN
					if r0 == t0 then
						r0 = wabi.WIN_EAGAIN
						goto .wwe_done
					end
					if r0 <s 0 then
						r0 = wabi.WIN_EIO
						goto .wwe_done
					end

					a0 = win
					invoke pending
					if r0 >s 0 then
						r0 = 0
					elseif r0 == 0 then
						r0 = wabi.WIN_EAGAIN
					end
					.wwe_done:
				end
				ret
			end

		// system_appearance(arg0=const Window*, arg1=WinAppearance* out) -> WIN_OK / err
		// Fast, 100% non-blocking, headless-CI-safe probe (never spawns subprocesses or blocks on DBus).
		system_appearance:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
				let out @ abi.s0, hlen @ abi.s1, nread @ abi.s2, idx @ abi.s3, fd @ abi.s4
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf: u8[2048], path: u8[512]), align 16
					if a0 == 0 then
						r0 = wabi.WIN_EINVAL
						goto .wsa_done
					end
					if a1 == 0 then
						r0 = wabi.WIN_EINVAL
						goto .wsa_done
					end
					t0:32 = mem32[a0 + wabi.Window.backend_id]
					if t0:32 == wabi.WIN_BACKEND_NONE then
						r0 = wabi.WIN_ECLOSED
						goto .wsa_done
					end
					out := a1
					t0 = 0
					mem64[out + 0] = t0
					mem64[out + 8] = t0

					// Read /proc/self/environ to locate HOME=
					movi @a0, lsys.AT_FDCWD
					addr.near @a1, _win_proc_environ
					a2 = lsys.O_RDONLY
					a3 = 0
					sys_trap lsys.SYS_OPENAT
					if r0 <s 0 then
						r0 = 0
						goto .wsa_done
					end
					fd := r0
					a0 := fd
					addr_stack @a1, frame.buf
					movi @a2, 2048
					sys_trap lsys.SYS_READ
					nread := r0
					a0 := fd
					sys_trap lsys.SYS_CLOSE
					if nread <=s 0 then
						r0 = 0
						goto .wsa_done
					end

					// Scan buf[0..nread) for "HOME=" at offset 0 or after NUL
					hlen = 0
					idx = 0
					while idx <u nread do
						t0 = idx
						t0 += 5
						if t0 >=u nread then
							break
						end
						addr_stack @a0, frame.buf
						a0 += idx
						t0 = mem8[a0 + 0]
						if t0:32 == 72 then                     // 'H'
							t0 = mem8[a0 + 1]
							if t0:32 == 79 then                 // 'O'
								t0 = mem8[a0 + 2]
								if t0:32 == 77 then             // 'M'
									t0 = mem8[a0 + 3]
									if t0:32 == 69 then         // 'E'
										t0 = mem8[a0 + 4]
										if t0:32 == 61 then     // '='
											idx += 5
											addr_stack @a1, frame.path
											while idx <u nread do
												if hlen >=u 256 then
													break
												end
												addr_stack @a0, frame.buf
												t0 = mem8[a0 + idx]
												if t0:32 == 0 then
													break
												end
												mem8[a1 + hlen] = t0:32
												hlen += 1
												idx += 1
											end
											break
										end
									end
								end
							end
						end
						// Advance past current NUL-terminated env entry
						addr_stack @a0, frame.buf
						while idx <u nread do
							t0 = mem8[a0 + idx]
							idx += 1
							if t0:32 == 0 then
								break
							end
						end
					end

					if hlen == 0 then
						r0 = 0
						goto .wsa_done
					end

					// 1. Check <HOME>/.config/omarchy/current/theme/light.mode
					addr_stack @a0, frame.path
					a0 += hlen
					addr.near @a1, _win_omarchy_light
					idx = 0
					while idx <u 64 do
						t0 = mem8[a1 + idx]
						mem8[a0 + idx] = t0:32
						idx += 1
						if t0:32 == 0 then
							break
						end
					end
					movi @a0, lsys.AT_FDCWD
					addr_stack @a1, frame.path
					a2 = lsys.O_RDONLY
					a3 = 0
					sys_trap lsys.SYS_OPENAT
					if r0 >=s 0 then
						a0 := r0
						sys_trap lsys.SYS_CLOSE
						t0 = wabi.WIN_SCHEME_LIGHT
						mem32[out + wabi.WinAppearance.scheme] = t0:32
						r0 = 0
						goto .wsa_done
					end

					// 2. Check <HOME>/.config/gtk-3.0/settings.ini for "prefer-dark-theme"
					addr_stack @a0, frame.path
					a0 += hlen
					addr.near @a1, _win_gtk3_settings
					idx = 0
					while idx <u 64 do
						t0 = mem8[a1 + idx]
						mem8[a0 + idx] = t0:32
						idx += 1
						if t0:32 == 0 then
							break
						end
					end
					movi @a0, lsys.AT_FDCWD
					addr_stack @a1, frame.path
					a2 = lsys.O_RDONLY
					a3 = 0
					sys_trap lsys.SYS_OPENAT
					if r0 >=s 0 then
						fd := r0
						a0 := fd
						addr_stack @a1, frame.buf
						movi @a2, 1024
						sys_trap lsys.SYS_READ
						nread := r0
						a0 := fd
						sys_trap lsys.SYS_CLOSE
						if nread >s 18 then
							idx = 0
							while idx <u nread do
								t0 = idx
								t0 += 17
								if t0 >=u nread then
									break
								end
								addr_stack @a0, frame.buf
								a0 += idx
								addr.near @a1, _win_gtk_dark_key
								a2 = 0
								while a2 <u 17 do
									t0 = mem8[a0 + a2]
									t1 = mem8[a1 + a2]
									if t0:32 ~= t1:32 then
										break
									end
									a2 += 1
								end
								if a2 == 17 then
									idx += 17
									addr_stack @a0, frame.buf
									// Advance to '='
									while idx <u nread do
										t0 = mem8[a0 + idx]
										idx += 1
										if t0:32 == 61 then     // '='
											break
										end
										if t0:32 == 10 then     // '\n'
											break
										end
									end
									// Skip spaces/tabs
									while idx <u nread do
										t0 = mem8[a0 + idx]
										if t0:32 ~= 32 then
											if t0:32 ~= 9 then
												break
											end
										end
										idx += 1
									end
									if idx <u nread then
										t0 = mem8[a0 + idx]
										if t0:32 == 49 then     // '1'
											t1 = wabi.WIN_SCHEME_DARK
											mem32[out + wabi.WinAppearance.scheme] = t1:32
											r0 = 0
											goto .wsa_done
										elseif t0:32 == 116 then // 't'
											t1 = wabi.WIN_SCHEME_DARK
											mem32[out + wabi.WinAppearance.scheme] = t1:32
											r0 = 0
											goto .wsa_done
										elseif t0:32 == 84 then // 'T'
											t1 = wabi.WIN_SCHEME_DARK
											mem32[out + wabi.WinAppearance.scheme] = t1:32
											r0 = 0
											goto .wsa_done
										elseif t0:32 == 48 then // '0'
											t1 = wabi.WIN_SCHEME_LIGHT
											mem32[out + wabi.WinAppearance.scheme] = t1:32
											r0 = 0
											goto .wsa_done
										elseif t0:32 == 102 then // 'f'
											t1 = wabi.WIN_SCHEME_LIGHT
											mem32[out + wabi.WinAppearance.scheme] = t1:32
											r0 = 0
											goto .wsa_done
										elseif t0:32 == 70 then // 'F'
											t1 = wabi.WIN_SCHEME_LIGHT
											mem32[out + wabi.WinAppearance.scheme] = t1:32
											r0 = 0
											goto .wsa_done
										end
									end
									break
								end
								idx += 1
							end
						end
					end

					// 3. If Omarchy theme directory exists without light.mode -> WIN_SCHEME_DARK
					addr_stack @a0, frame.path
					a0 += hlen
					addr.near @a1, _win_omarchy_colors
					idx = 0
					while idx <u 64 do
						t0 = mem8[a1 + idx]
						mem8[a0 + idx] = t0:32
						idx += 1
						if t0:32 == 0 then
							break
						end
					end
					movi @a0, lsys.AT_FDCWD
					addr_stack @a1, frame.path
					a2 = lsys.O_RDONLY
					a3 = 0
					sys_trap lsys.SYS_OPENAT
					if r0 >=s 0 then
						a0 := r0
						sys_trap lsys.SYS_CLOSE
						t0 = wabi.WIN_SCHEME_DARK
						mem32[out + wabi.WinAppearance.scheme] = t0:32
					end
					r0 = 0
					.wsa_done:
				end
				ret
			end

		// check_resize(arg0=Window*, arg1=max_w:u32, arg2=max_h:u32) -> 1 resized / 0 unchanged / negative err
		check_resize:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let r0 @ abi.ret0, t0 @ abi.t0
				let win @ abi.s0, adp @ abi.s1
				frame save abi.lr, abi.s0, abi.s1, align 16
					win = a0
					if win == 0 then
						r0 = wabi.WIN_EINVAL
						goto .wcr_done
					end
					t0:32 = mem32[win + wabi.Window.backend_id]
					if t0 == wabi.WIN_BACKEND_NONE then
						r0 = wabi.WIN_ECLOSED
						goto .wcr_done
					end
					if a1:32 == 0 then
						r0 = wabi.WIN_EINVAL
						goto .wcr_done
					end
					if a2:32 == 0 then
						r0 = wabi.WIN_EINVAL
						goto .wcr_done
					end
					adp = mem64[win + wabi.Window.backend_storage]
					if adp == 0 then
						r0 = wabi.WIN_EINVAL
						goto .wcr_done
					end
					a3:32 = a2:32
					a2:32 = a1:32
					a0 = adp
					a0 += LinuxWinAdapter.lw
					movi @a1, LinuxWinAdapter.inp
					a1 += adp
					invoke lwin.check_resize
					if r0 <s 0 then
						r0 = wabi.WIN_EIO
						goto .wcr_done
					end
					if r0 >s 0 then
						t0:32 = mem32[adp + LinuxWinAdapter.lw + lwin.LinuxWindow.width]
						mem32[win + wabi.Window.client_w] = t0:32
						t0:32 = mem32[adp + LinuxWinAdapter.lw + lwin.LinuxWindow.height]
						mem32[win + wabi.Window.client_h] = t0:32
						r0 = 1
					end
					.wcr_done:
				end
				ret
			end

		// present(arg0=Window*, arg1=const Surface*, arg2=const DamageRect*_or_0, arg3=flags) -> WIN_OK / err
		// Supports arbitrary 4B-aligned stride_bytes >= width * 4 and vertical CSD offset via damage->y.
		present:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
				let win @ abi.s0, surf @ abi.s1, yoff @ abi.s2, row @ abi.s3, dst @ abi.s4
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src: u64, row_b: u64, stride: u64, sh: u32, cw_b: u64), align 16
					win := a0
					surf := a1
					yoff = 0
					if a2 ~= 0 then
						t0:32 = mem32[a2 + wabi.DamageRect.y]
						if t0:32 >s 0 then
							yoff:32 = t0:32
						end
					end
					if win == 0 then
						r0 = wabi.WIN_EINVAL
						goto .wpr_done
					end
					a0 := surf
					invoke surface_validate
					if r0 <s 0 then
						goto .wpr_done
					end
					t0:32 = mem32[win + wabi.Window.backend_id]
					if t0:32 == wabi.WIN_BACKEND_NONE then
						r0 = wabi.WIN_ECLOSED
						goto .wpr_done
					end
					t0:32 = mem32[surf + wabi.Surface.width]
					t1:32 = mem32[win + wabi.Window.client_w]
					if t0:32 ~= t1:32 then
						r0 = wabi.WIN_EINVAL
						goto .wpr_done
					end
					t0:32 = mem32[surf + wabi.Surface.height]
					t1:32 = t0:32
					t1:32 += yoff:32
					a0:32 = mem32[win + wabi.Window.client_h]
					if t1:32 >u a0:32 then
						r0 = wabi.WIN_EINVAL
						goto .wpr_done
					end
					// Fast path: full client area with tight stride (zero extra work)
					t1:32 = mem32[surf + wabi.Surface.width]
					t1:32 <<= 2
					a1:32 = mem32[surf + wabi.Surface.stride_bytes]
					if yoff:32 == 0 then
						if t0:32 == a0:32 then
							if t1:32 == a1:32 then
								a0 = mem64[win + wabi.Window.backend_storage]
								a0 += LinuxWinAdapter.lw
								a1 = mem64[surf + wabi.Surface.pixels]
								invoke lwin.present_xrgb32
								if r0 <s 0 then
									r0 = wabi.WIN_EIO
								else
									r0 = 0
								end
								goto .wpr_done
							end
						end
					end

					// Strided and/or y-offset (chrome_h) presentation
					t0:32 = mem32[win + wabi.Window.backend_id]
					if t0:32 == wabi.WIN_BACKEND_WAYLAND then
						a0 = mem64[win + wabi.Window.backend_storage]
						a0 += LinuxWinAdapter.lw
						invoke lwin.backbuf_ptr
						if r0 == 0 then
							r0 = wabi.WIN_EIO
							goto .wpr_done
						end
						dst := r0
						t0:32 = mem32[surf + wabi.Surface.width]
						t0 <<= 2
						mem64[stack + frame.row_b] = t0
						mem64[stack + frame.cw_b] = t0
						t1:32 = mem32[surf + wabi.Surface.stride_bytes]
						mem64[stack + frame.stride] = t1
						t1:32 = mem32[surf + wabi.Surface.height]
						mem32[stack + frame.sh] = t1:32
						t1 := yoff
						t1 *= t0
						dst += t1
						t0 = mem64[surf + wabi.Surface.pixels]
						mem64[stack + frame.src] = t0
						row = 0
						.wl_row_lp:
						t0:32 = mem32[stack + frame.sh]
						if row:32 <u t0:32 then
							t0 = mem64[stack + frame.src]
							a1 = mem64[stack + frame.row_b]
							a2 := a1
							a2 &= -8
							a0 = 0
							while a0 <u a2 do
								t1 = mem64[t0 + a0]
								mem64[dst + a0] = t1
								a0 += 8
							end
							if a0 <u a1 then
								t1:32 = mem32[t0 + a0]
								mem32[dst + a0] = t1:32
							end
							t1 = mem64[stack + frame.stride]
							t0 += t1
							mem64[stack + frame.src] = t0
							t1 = mem64[stack + frame.cw_b]
							dst += t1
							row:32 += 1
							goto .wl_row_lp
						end
						a0 = mem64[win + wabi.Window.backend_storage]
						a0 += LinuxWinAdapter.lw
						invoke lwin.commit_backbuf
						if r0 <s 0 then
							r0 = wabi.WIN_EIO
						else
							r0 = 0
						end
						goto .wpr_done
					end

					// X11 strided / y-offset PutImage path
					a0 = mem64[win + wabi.Window.backend_storage]
					a0 += LinuxWinAdapter.lw + lwin.LinuxWindow.storage
					a1 = mem64[surf + wabi.Surface.pixels]
					a2:32 = mem32[surf + wabi.Surface.stride_bytes]
					a3:32 = mem32[surf + wabi.Surface.height]
					a3:32 <<= 16
					t0:32 = yoff:32
					t0:32 &= 0xffff
					a3:32 |= t0:32
					invoke x11_os.present_xrgb32_rect
					if r0 <s 0 then
						r0 = wabi.WIN_EIO
					else
						r0 = 0
					end
					.wpr_done:
				end
				ret
			end

		// set_title(arg0=Window*, arg1=const char*) -> WIN_OK / negative err
		set_title:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let r0 @ abi.ret0, t0 @ abi.t0
				frame save abi.lr, align 16
					if a0 == 0 then
						r0 = wabi.WIN_EINVAL
						goto .wst_done
					end
					if a1 == 0 then
						r0 = wabi.WIN_EINVAL
						goto .wst_done
					end
					t0:32 = mem32[a0 + wabi.Window.backend_id]
					if t0 == wabi.WIN_BACKEND_NONE then
						r0 = wabi.WIN_ECLOSED
						goto .wst_done
					end
					a2 = a1
					a0 = mem64[a0 + wabi.Window.backend_storage]
					a0 += LinuxWinAdapter.lw
					a1 = wl_abi.WIN_OP_SET_TITLE
					a3 = 0
					invoke lwin.op
					if r0 <s 0 then
						r0 = wabi.WIN_EIO
					else
						r0 = 0
					end
					.wst_done:
				end
				ret
			end

		// op(arg0=Window*, arg1=WIN_OP_*, arg2=arg) -> WIN_OK / negative err
		op:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
				let win @ abi.s0, op @ abi.s1, arg @ abi.s2
				frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
					win = a0
					op = a1
					arg = a2
					if win == 0 then
						r0 = wabi.WIN_EINVAL
						goto .wop_done
					end
					t0:32 = mem32[win + wabi.Window.backend_id]
					if t0 == wabi.WIN_BACKEND_NONE then
						r0 = wabi.WIN_ECLOSED
						goto .wop_done
					end
					a0 = mem64[win + wabi.Window.backend_storage]
					a0 += LinuxWinAdapter.lw
					a3 = 0
					op:32 = op:32
					match op
						when wabi.WIN_OP_START_MOVE then
							a1 = wl_abi.WIN_OP_MOVE
							a2 = 0
							invoke lwin.op
						when wabi.WIN_OP_START_RESIZE then
							a1 = wl_abi.WIN_OP_RESIZE
							a2 = arg
							invoke lwin.op
						when wabi.WIN_OP_MINIMIZE then
							a1 = wl_abi.WIN_OP_MINIMIZE
							a2 = 0
							invoke lwin.op
						when wabi.WIN_OP_TOGGLE_MAX then
							a1 = wl_abi.WIN_OP_MAXIMIZE
							a2 = 2
							invoke lwin.op
						when wabi.WIN_OP_SET_CURSOR then
							a1 = wl_abi.WIN_OP_SET_CURSOR
							movi @t0, 0xffffffff
							if arg:32 == t0:32 then
								a2 = 0
							else
								if arg:32 >=u wabi.CURSOR_SHAPE_COUNT then
									r0 = wabi.WIN_EINVAL
									goto .wop_done
								end
								addr.near @t1, _win_wl_cursor_lut
								arg:32 = arg:32
								a2 = mem8[t1 + arg]
							end
							invoke lwin.op
						when wabi.WIN_OP_TOGGLE_FULLSCREEN then
							a1 = wl_abi.WIN_OP_FULLSCREEN
							a2 = 2
							invoke lwin.op
							if r0 >=s 0 then
								t0:32 = mem32[win + wabi.Window.state]
								t0:32 ^= wabi.WIN_STATE_FULLSCREEN
								mem32[win + wabi.Window.state] = t0:32
							end
						when wabi.WIN_OP_SET_CURSOR_MODE then
							if arg:32 >=u wabi.CURSOR_MODE_COUNT then
								r0 = wabi.WIN_EINVAL
								goto .wop_done
							end
							t0 = mem64[win + wabi.Window.backend_storage]
							movi @a0, LinuxWinAdapter.cursor_mode
							a0 += t0
							mem32[a0] = arg:32
							t1:32 = mem32[win + wabi.Window.backend_id]
							a0 = t0
							a0 += LinuxWinAdapter.lw + lwin.LinuxWindow.storage
							a1 = arg
							if t1:32 == wabi.WIN_BACKEND_WAYLAND then
								invoke wl_os.set_cursor_mode
							elseif t1:32 == wabi.WIN_BACKEND_X11 then
								invoke x11_os.set_cursor_mode
							else
								r0 = 0
							end
						when wabi.WIN_OP_WARP_POINTER then
							t1:32 = mem32[win + wabi.Window.backend_id]
							if t1:32 == wabi.WIN_BACKEND_X11 then
								a0 = mem64[win + wabi.Window.backend_storage]
								a0 += LinuxWinAdapter.lw + lwin.LinuxWindow.storage
								a1:32 = arg:32
								a2 = arg
								a2 >>>= 32
								invoke x11_os.warp_pointer
							else
								r0 = wabi.WIN_EUNSUPPORTED
								goto .wop_done
							end
						when wabi.WIN_OP_SET_CURSOR_IMAGE then
							t1:32 = mem32[win + wabi.Window.backend_id]
							if t1:32 == wabi.WIN_BACKEND_WAYLAND then
								a0 = mem64[win + wabi.Window.backend_storage]
								a0 += LinuxWinAdapter.lw + lwin.LinuxWindow.storage
								a1 = arg
								invoke wl_os.set_cursor_image
							else
								r0 = wabi.WIN_EUNSUPPORTED
								goto .wop_done
							end
						when wabi.WIN_OP_SET_SIZE then
							t0:32 = arg:32
							t1 = arg
							t1 >>>= 32
							if t0:32 <u 64 then
								r0 = wabi.WIN_EINVAL
								goto .wop_done
							end
							if t1:32 <u 64 then
								r0 = wabi.WIN_EINVAL
								goto .wop_done
							end
							movi @a1, 16384
							if t0:32 >u a1:32 then
								r0 = wabi.WIN_EINVAL
								goto .wop_done
							end
							if t1:32 >u a1:32 then
								r0 = wabi.WIN_EINVAL
								goto .wop_done
							end
							op:32 = t0:32
							arg:32 = t1:32
							t0:32 = mem32[win + wabi.Window.state]
							t0:32 &= wabi.WIN_STATE_MAXIMIZED | wabi.WIN_STATE_FULLSCREEN
							if t0:32 ~= 0 then
								r0 = wabi.WIN_EAGAIN
								goto .wop_done
							end
							invoke lwin.state
							r0:32 &= wl_abi.WIN_STATE_MAXIMIZED | wl_abi.WIN_STATE_FULLSCREEN
							if r0:32 ~= 0 then
								r0 = wabi.WIN_EAGAIN
								goto .wop_done
							end
							t1:32 = mem32[win + wabi.Window.backend_id]
							if t1:32 == wabi.WIN_BACKEND_WAYLAND then
								a0 = mem64[win + wabi.Window.backend_storage]
								a0 += LinuxWinAdapter.lw
								a1:32 = op:32
								a2:32 = arg:32
								invoke lwin.resize
								if r0 >=s 0 then
									mem32[win + wabi.Window.client_w] = op:32
									mem32[win + wabi.Window.client_h] = arg:32
								end
							elseif t1:32 == wabi.WIN_BACKEND_X11 then
								a0 = mem64[win + wabi.Window.backend_storage]
								a0 += LinuxWinAdapter.lw + lwin.LinuxWindow.storage
								a1:32 = op:32
								a2:32 = arg:32
								invoke x11_os.set_size
								if r0 >=s 0 then
									t0 = mem64[win + wabi.Window.backend_storage]
									mem32[t0 + LinuxWinAdapter.lw + lwin.LinuxWindow.width] = op:32
									mem32[t0 + LinuxWinAdapter.lw + lwin.LinuxWindow.height] = arg:32
									mem32[win + wabi.Window.client_w] = op:32
									mem32[win + wabi.Window.client_h] = arg:32
								end
							else
								r0 = wabi.WIN_EUNSUPPORTED
								goto .wop_done
							end
						when wabi.WIN_OP_SET_CAPTURE then
							r0 = 0
							goto .wop_done
						when wabi.WIN_OP_SET_IME_RECT then
							if arg == 0 then
								r0 = wabi.WIN_EINVAL
								goto .wop_done
							end
							t0 = mem64[win + wabi.Window.backend_storage]
							if t0 == 0 then
								r0 = wabi.WIN_EINVAL
								goto .wop_done
							end
							t1 = mem64[arg]
							mem64[t0 + LinuxWinAdapter.ime_rect] = t1
							t1 = mem64[arg + 8]
							mem64[t0 + LinuxWinAdapter.ime_rect + 8] = t1
							r0 = 0
							goto .wop_done
						else
							r0 = wabi.WIN_EUNSUPPORTED
							goto .wop_done
					end
					if r0 <s 0 then
						r0 = wabi.WIN_EIO
					else
						r0 = 0
					end
					.wop_done:
				end
				ret
			end

		// backing_scale(arg0=const Window*) -> u32 Q24.8 scale (256=1.0x; 0 if null/closed)
		backing_scale:
			do
				let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
				frame save abi.lr, align 16
					if a0 == 0 then
						r0 = 0
						goto .wbs_done
					end
					t0:32 = mem32[a0 + wabi.Window.backend_id]
					if t0:32 == wabi.WIN_BACKEND_NONE then
						r0 = 0
						goto .wbs_done
					end
					a0 = mem64[a0 + wabi.Window.backend_storage]
					if a0 == 0 then
						r0 = wabi.WIN_SCALE_1X
						goto .wbs_done
					end
					a0 += LinuxWinAdapter.lw + lwin.LinuxWindow.storage
					if t0:32 == wabi.WIN_BACKEND_WAYLAND then
						invoke wl_os.scale_q8
					elseif t0:32 == wabi.WIN_BACKEND_X11 then
						invoke x11_os.scale_q8
					else
						r0 = wabi.WIN_SCALE_1X
					end
					.wbs_done:
				end
				ret
			end

		// native_handle(arg0=const Window*, arg1=WinNativeHandle* out) -> WIN_OK / err
		native_handle:
			do
				let win @ abi.arg0, out @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, st @ abi.arg2
				if win == 0 then
					r0 = wabi.WIN_EINVAL
					ret
				end
				if out == 0 then
					r0 = wabi.WIN_EINVAL
					ret
				end
				t0:32 = mem32[win + wabi.Window.backend_id]
				if t0:32 == wabi.WIN_BACKEND_NONE then
					r0 = wabi.WIN_ECLOSED
					ret
				end
				st = mem64[win + wabi.Window.backend_storage]
				if st == 0 then
					r0 = wabi.WIN_EINVAL
					ret
				end
				mem32[out + wabi.WinNativeHandle.backend_id] = t0:32
				r0 = 0
				mem32[out + wabi.WinNativeHandle._pad0] = r0:32
				mem64[out + wabi.WinNativeHandle.extra] = r0
				if t0:32 == wabi.WIN_BACKEND_WAYLAND then
					t0 = smem32[st + LinuxWinAdapter.lw + lwin.LinuxWindow.storage + wl_os.WlWindow.fd]
					mem64[out + wabi.WinNativeHandle.display] = t0
					t0 = wl_abi.WL_ID_SURFACE
					mem64[out + wabi.WinNativeHandle.window] = t0
				elseif t0:32 == wabi.WIN_BACKEND_X11 then
					t0 = smem32[st + LinuxWinAdapter.lw + lwin.LinuxWindow.storage + x11_os.X11Window.fd]
					mem64[out + wabi.WinNativeHandle.display] = t0
					t0:32 = mem32[st + LinuxWinAdapter.lw + lwin.LinuxWindow.storage + x11_os.X11Window.wid]
					mem64[out + wabi.WinNativeHandle.window] = t0
					t0:32 = mem32[st + LinuxWinAdapter.lw + lwin.LinuxWindow.storage + x11_os.X11Window.root_win]
					mem64[out + wabi.WinNativeHandle.extra] = t0
				else
					r0 = wabi.WIN_EUNSUPPORTED
					ret
				end
				r0 = 0
				ret
			end

		// clipboard_set(arg0=Window*, arg1=const u8* utf8, arg2=usize len) -> WIN_OK / err
		clipboard_set:
			do
				let win @ abi.arg0, src @ abi.arg1, slen @ abi.arg2, r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1, dst @ abi.arg3
				if win == 0 then
					r0 = wabi.WIN_EINVAL
					ret
				end
				if slen ~= 0 then
					if src == 0 then
						r0 = wabi.WIN_EINVAL
						ret
					end
				end
				t0:32 = mem32[win + wabi.Window.backend_id]
				if t0:32 == wabi.WIN_BACKEND_NONE then
					r0 = wabi.WIN_ECLOSED
					ret
				end
				movi @t0, 4096
				if slen >u t0 then
					r0 = wabi.WIN_ENOMEM
					ret
				end
				dst = mem64[win + wabi.Window.backend_storage]
				if dst == 0 then
					r0 = wabi.WIN_EINVAL
					ret
				end
				movi @t0, LinuxWinAdapter.clip_len
				t0 += dst
				mem32[t0] = slen:32
				movi @t0, LinuxWinAdapter.clip_buf
				dst += t0
				t0 = 0
				while t0 <u slen do
					t1 = mem8[src + t0]
					mem8[dst + t0] = t1:32
					t0 += 1
				end
				r0 = 0
				ret
			end

		// clipboard_get(arg0=Window*, arg1=u8* dst, arg2=usize cap) -> isize bytes_copied / err
		clipboard_get:
			do
				let win @ abi.arg0, dst @ abi.arg1, cap @ abi.arg2, r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1, src @ abi.arg3
				if win == 0 then
					r0 = wabi.WIN_EINVAL
					ret
				end
				if cap ~= 0 then
					if dst == 0 then
						r0 = wabi.WIN_EINVAL
						ret
					end
				end
				t0:32 = mem32[win + wabi.Window.backend_id]
				if t0:32 == wabi.WIN_BACKEND_NONE then
					r0 = wabi.WIN_ECLOSED
					ret
				end
				src = mem64[win + wabi.Window.backend_storage]
				if src == 0 then
					r0 = wabi.WIN_EINVAL
					ret
				end
				movi @t0, LinuxWinAdapter.clip_len
				t0 += src
				r0:32 = mem32[t0]
				if r0 >u cap then
					r0 = cap
				end
				movi @t0, LinuxWinAdapter.clip_buf
				src += t0
				t0 = 0
				while t0 <u r0 do
					t1 = mem8[src + t0]
					mem8[dst + t0] = t1:32
					t0 += 1
				end
				ret
			end

		// close(arg0=Window*) -> WIN_OK (idempotent)
		close:
			do
				let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
				let win @ abi.s0
				frame save abi.lr, abi.s0, align 16
					win = a0
					if win ~= 0 then
						t0:32 = mem32[win + wabi.Window.backend_id]
						if t0 ~= wabi.WIN_BACKEND_NONE then
							t0 = wabi.WIN_BACKEND_NONE
							mem32[win + wabi.Window.backend_id] = t0:32
							t0 = 0
							mem32[win + wabi.Window.state] = t0:32
							mem32[win + wabi.Window.blur_active] = t0:32
							a0 = mem64[win + wabi.Window.backend_storage]
							a0 += LinuxWinAdapter.lw
							invoke lwin.close
						end
					end
					r0 = 0
				end
				ret
			end

		align 4
		_win_def_title:      byte "Sapphire", 0
		_win_proc_environ:   byte "/proc/self/environ", 0
		_win_omarchy_light:  byte "/.config/omarchy/current/theme/light.mode", 0
		_win_omarchy_colors: byte "/.config/omarchy/current/theme/colors.toml", 0
		_win_gtk3_settings:  byte "/.config/gtk-3.0/settings.ini", 0
		_win_gtk_dark_key:   byte "prefer-dark-theme", 0
		align 4
		// 24-entry CURSOR_SHAPE_* (0..23) -> wp_cursor_shape_v1 enum LUT
		_win_wl_cursor_lut:
			byte wl_abi.WP_CURSOR_SHAPE_DEFAULT, wl_abi.WP_CURSOR_SHAPE_TEXT, wl_abi.WP_CURSOR_SHAPE_POINTER, wl_abi.WP_CURSOR_SHAPE_EW_RESIZE
			byte wl_abi.WP_CURSOR_SHAPE_NS_RESIZE, wl_abi.WP_CURSOR_SHAPE_NWSE_RESIZE, wl_abi.WP_CURSOR_SHAPE_NESW_RESIZE, wl_abi.WP_CURSOR_SHAPE_CONTEXT_MENU
			byte wl_abi.WP_CURSOR_SHAPE_HELP, wl_abi.WP_CURSOR_SHAPE_PROGRESS, wl_abi.WP_CURSOR_SHAPE_WAIT, wl_abi.WP_CURSOR_SHAPE_CELL
			byte wl_abi.WP_CURSOR_SHAPE_CROSSHAIR, wl_abi.WP_CURSOR_SHAPE_VERTICAL_TEXT, wl_abi.WP_CURSOR_SHAPE_ALIAS, wl_abi.WP_CURSOR_SHAPE_COPY
			byte wl_abi.WP_CURSOR_SHAPE_MOVE, wl_abi.WP_CURSOR_SHAPE_NO_DROP, wl_abi.WP_CURSOR_SHAPE_NOT_ALLOWED, wl_abi.WP_CURSOR_SHAPE_GRAB
			byte wl_abi.WP_CURSOR_SHAPE_GRABBING, wl_abi.WP_CURSOR_SHAPE_ALL_SCROLL, wl_abi.WP_CURSOR_SHAPE_ZOOM_IN, wl_abi.WP_CURSOR_SHAPE_ZOOM_OUT
			align 8
			// Compact US-ANSI evdev (0..63) -> printable ASCII tables for EV_KEY.c & EV_TEXT
		_win_evdev_ascii:
			//  0..15:  0, Esc, '1'..'0', '-', '=', BS, Tab
			byte 0, 0, 49, 50, 51, 52, 53, 54, 55, 56, 57, 48, 45, 61, 0, 0
			// 16..31:  q..p, '[', ']', Ret, LCtrl, a, s
			byte 113, 119, 101, 114, 116, 121, 117, 105, 111, 112, 91, 93, 0, 0, 97, 115
			// 32..47:  d..l, ';', '\'', '`', LShift, '\\', z, x, c, v
			byte 100, 102, 103, 104, 106, 107, 108, 59, 39, 96, 0, 92, 122, 120, 99, 118
			// 48..63:  b, n, m, ',', '.', '/', RShift, '*', LAlt, ' ', ...
			byte 98, 110, 109, 44, 46, 47, 0, 42, 0, 32, 0, 0, 0, 0, 0, 0
		_win_evdev_shift:
			//  0..15:  0, Esc, '!'..')', '_', '+', BS, Tab
			byte 0, 0, 33, 64, 35, 36, 37, 94, 38, 42, 40, 41, 95, 43, 0, 0
			// 16..31:  Q..P, '{', '}', Ret, LCtrl, A, S
			byte 81, 87, 69, 82, 84, 89, 85, 73, 79, 80, 123, 125, 0, 0, 65, 83
			// 32..47:  D..L, ':', '"', '~', LShift, '|', Z, X, C, V
			byte 68, 70, 71, 72, 74, 75, 76, 58, 34, 126, 0, 124, 90, 88, 67, 86
			// 48..63:  B, N, M, '<', '>', '?', RShift, '*', LAlt, ' ', ...
			byte 66, 78, 77, 60, 62, 63, 0, 42, 0, 32, 0, 0, 0, 0, 0, 0

		has_dmabuf:
			do
				let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
				frame save abi.lr, align 16
					if a0 == 0 then
						r0 = 0
						goto .done
					end
					t0:32 = mem32[a0 + wabi.Window.backend_id]
					if t0:32 ~= wabi.WIN_BACKEND_WAYLAND then
						r0 = 0
						goto .done
					end
					a0 = mem64[a0 + wabi.Window.backend_storage]
					a0 += LinuxWinAdapter.lw
					invoke lwin.has_dmabuf
					.done:
				end
				ret
			end

		create_dmabuf_buffer:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
				let r0 @ abi.ret0, t0 @ abi.t0, d @ abi.s0
				frame save abi.lr, abi.s0, align 16
					if a0 == 0 then
						r0 = 0
						goto .done
					end
					if a1 == 0 then
						r0 = 0
						goto .done
					end
					t0:32 = mem32[a0 + wabi.Window.backend_id]
					if t0:32 ~= wabi.WIN_BACKEND_WAYLAND then
						r0 = 0
						goto .done
					end
					d := a1
					a0 = mem64[a0 + wabi.Window.backend_storage]
					a0 += LinuxWinAdapter.lw
					a1:32 = mem32[d + DmabufDesc.fd]
					a2:32 = mem32[d + DmabufDesc.width]
					a3:32 = mem32[d + DmabufDesc.height]
					a4:32 = mem32[d + DmabufDesc.stride]
					a5:32 = mem32[d + DmabufDesc.fourcc]
					invoke lwin.create_dmabuf_buffer
					.done:
				end
				ret
			end

		destroy_dmabuf_buffer:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
				frame save abi.lr, align 16
					if a0 == 0 then
						r0 = wabi.WIN_EINVAL
						goto .done
					end
					t0:32 = mem32[a0 + wabi.Window.backend_id]
					if t0:32 ~= wabi.WIN_BACKEND_WAYLAND then
						r0 = wabi.WIN_EUNSUPPORTED
						goto .done
					end
					a0 = mem64[a0 + wabi.Window.backend_storage]
					a0 += LinuxWinAdapter.lw
					invoke lwin.destroy_buffer
					.done:
				end
				ret
			end

		present_dmabuf_buffer:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
				frame save abi.lr, align 16
					if a0 == 0 then
						r0 = wabi.WIN_EINVAL
						goto .done
					end
					t0:32 = mem32[a0 + wabi.Window.backend_id]
					if t0:32 ~= wabi.WIN_BACKEND_WAYLAND then
						r0 = wabi.WIN_EUNSUPPORTED
						goto .done
					end
					a0 = mem64[a0 + wabi.Window.backend_storage]
					a0 += LinuxWinAdapter.lw
					invoke lwin.present_buffer
					if r0 <s 0 then
						r0 = wabi.WIN_EIO
					else
						r0 = 0
					end
					.done:
				end
				ret
			end

	elseif_abi win64

		// ---- Windows (win64_x64 & win64_a64) Unified Dispatch -> std/os/win32_csd.asm ----

		poll_fd:
			if_arch x86_64
				mov rax, wabi.WIN_EUNSUPPORTED
				ret
			elseif_arch aarch64
				mov x0, wabi.WIN_EUNSUPPORTED
				ret
			end

			// open(arg0=Window*, arg1=const WinConfig*, arg2=WinEventQueue*) -> WIN_OK / negative err
			// Expects Win32CsdState.hwnd pre-populated (or initialized with procs from cfg->platform_ctx) and enables DWM CSD + blur.
		open:
			if_arch x86_64
				frame save rbx, rsi, rdi, r12, outargs 32, align 16
					mov rbx, rcx                            // win
					mov rsi, rdx                            // cfg
					mov rdi, r8                             // queue
					mov rax, wabi.WIN_EINVAL
					test rbx, rbx
					jz .w64o_done
					test rsi, rsi
					jz .w64o_done
					test rdi, rdi
					jz .w64o_done
					cmp dword [rsi + wabi.WinConfig.size], wabi.WinConfig.SIZE
					jne .w64o_done
					cmp dword [rsi + wabi.WinConfig.width], 0
					je .w64o_done
					cmp dword [rsi + wabi.WinConfig.height], 0
					je .w64o_done
					mov r12, [rbx + wabi.Window.backend_storage]
					test r12, r12
					jz .w64o_done
					mov rax, wabi.WIN_ENOMEM
					cmp qword [rbx + wabi.Window.backend_bytes], WIN_BACKEND_BYTES
					jb .w64o_done
					mov rax, wabi.WIN_EINVAL
					mov rcx, [rsi + wabi.WinConfig.platform_ctx]
					test rcx, rcx
					jz .w64o_done

					mov [r12 + wcsd.Win32CsdState.procs], rcx
					mov eax, [rsi + wabi.WinConfig.width]
					mov [r12 + wcsd.Win32CsdState.width], eax
					mov [rbx + wabi.Window.client_w], eax
					mov eax, [rsi + wabi.WinConfig.height]
					mov [r12 + wcsd.Win32CsdState.height], eax
					mov [rbx + wabi.Window.client_h], eax
					mov eax, [rsi + wabi.WinConfig.flags]
					mov [r12 + wcsd.Win32CsdState.cfg_flags], eax
					mov [rbx + wabi.Window.cfg_flags], eax
					mov eax, [rsi + wabi.WinConfig.backdrop]
					mov [r12 + wcsd.Win32CsdState.backdrop], eax
					mov eax, [rsi + wabi.WinConfig.titlebar_h]
					test eax, eax
					jnz .w64o_th
					mov eax, 36
				.w64o_th:
					mov [r12 + wcsd.Win32CsdState.titlebar_h], eax
					mov dword [r12 + wcsd.Win32CsdState.border_px], 6

					mov rcx, rdi
					call evq_init
					mov [rbx + wabi.Window.queue_ptr], rdi
					mov dword [rbx + wabi.Window.backend_id], wabi.WIN_BACKEND_WIN32
					mov eax, wabi.WIN_STATE_CSD
					test dword [rsi + wabi.WinConfig.flags], wabi.WIN_CFG_SSD
					jz .w64o_st
					xor eax, eax
				.w64o_st:
					mov [r12 + wcsd.Win32CsdState.state], eax
					mov [rbx + wabi.Window.state], eax

					// Auto-create HWND if hwnd==0, enable PerMonitorV2 DPI & DWM CSD + Mica/Acrylic blur
					mov rcx, r12
					mov rdx, rsi
					mov r8, rdi
					call wcsd.open
					test rax, rax
					js .w64o_fail
					mov [rbx + wabi.Window.blur_active], eax
					mov eax, [r12 + wcsd.Win32CsdState.width]
					mov [rbx + wabi.Window.client_w], eax
					mov eax, [r12 + wcsd.Win32CsdState.height]
					mov [rbx + wabi.Window.client_h], eax
					xor eax, eax
					jmp .w64o_done
				.w64o_fail:
					mov dword [rbx + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
				.w64o_done:
				end
				ret
			elseif_arch aarch64
				frame save x30, x19, x20, x21, x22, align 16
					mov x19, x0                             // win
					mov x20, x1                             // cfg
					mov x21, x2                             // queue
					mov x0, wabi.WIN_EINVAL
					cbz x19, .wa64o_done
					cbz x20, .wa64o_done
					cbz x21, .wa64o_done
					ldr w9, [x20, wabi.WinConfig.size]
					cmp w9, wabi.WinConfig.SIZE
					b.ne .wa64o_done
					ldr w9, [x20, wabi.WinConfig.width]
					cbz w9, .wa64o_done
					ldr w9, [x20, wabi.WinConfig.height]
					cbz w9, .wa64o_done
					ldr x22, [x19, wabi.Window.backend_storage]
					cbz x22, .wa64o_done
					mov x0, wabi.WIN_ENOMEM
					ldr x9, [x19, wabi.Window.backend_bytes]
					cmp x9, WIN_BACKEND_BYTES
					b.lo .wa64o_done
					mov x0, wabi.WIN_EINVAL
					ldr x9, [x20, wabi.WinConfig.platform_ctx]
					cbz x9, .wa64o_done

					str x9, [x22, wcsd.Win32CsdState.procs]
					ldr w9, [x20, wabi.WinConfig.width]
					str w9, [x22, wcsd.Win32CsdState.width]
					str w9, [x19, wabi.Window.client_w]
					ldr w9, [x20, wabi.WinConfig.height]
					str w9, [x22, wcsd.Win32CsdState.height]
					str w9, [x19, wabi.Window.client_h]
					ldr w9, [x20, wabi.WinConfig.flags]
					str w9, [x22, wcsd.Win32CsdState.cfg_flags]
					str w9, [x19, wabi.Window.cfg_flags]
					ldr w9, [x20, wabi.WinConfig.backdrop]
					str w9, [x22, wcsd.Win32CsdState.backdrop]
					ldr w9, [x20, wabi.WinConfig.titlebar_h]
					cbnz w9, .wa64o_th
					mov w9, 36
				.wa64o_th:
					str w9, [x22, wcsd.Win32CsdState.titlebar_h]
					mov w9, 6
					str w9, [x22, wcsd.Win32CsdState.border_px]

					mov x0, x21
					bl evq_init
					str x21, [x19, wabi.Window.queue_ptr]
					mov w9, wabi.WIN_BACKEND_WIN32
					str w9, [x19, wabi.Window.backend_id]
					mov w9, wabi.WIN_STATE_CSD
					ldr w10, [x20, wabi.WinConfig.flags]
					tst w10, wabi.WIN_CFG_SSD
					b.eq .wa64o_st
					mov w9, 0
				.wa64o_st:
					str w9, [x22, wcsd.Win32CsdState.state]
					str w9, [x19, wabi.Window.state]

					mov x0, x22
					mov x1, x20
					mov x2, x21
					bl wcsd.open
					tbnz x0, 63, .wa64o_fail
					str w0, [x19, wabi.Window.blur_active]
					ldr w9, [x22, wcsd.Win32CsdState.width]
					str w9, [x19, wabi.Window.client_w]
					ldr w9, [x22, wcsd.Win32CsdState.height]
					str w9, [x19, wabi.Window.client_h]
					mov x0, 0
					b .wa64o_done
				.wa64o_fail:
					mov w9, wabi.WIN_BACKEND_NONE
					str w9, [x19, wabi.Window.backend_id]
				.wa64o_done:
				end
				ret
			end

		set_config:
			if_arch x86_64
				mov rax, wabi.WIN_EINVAL
				test rcx, rcx
				jz .w64sc_done
				mov [rcx + wabi.Window.cfg_flags], edx
				mov r10, [rcx + wabi.Window.backend_storage]
				test r10, r10
				jz .w64sc_ok
				mov [r10 + wcsd.Win32CsdState.cfg_flags], edx
			.w64sc_ok:
				xor eax, eax
			.w64sc_done:
				ret
			elseif_arch aarch64
				cbz x0, .wa64sc_bad
				str w1, [x0, wabi.Window.cfg_flags]
				ldr x9, [x0, wabi.Window.backend_storage]
				cbz x9, .wa64sc_ok
				str w1, [x9, wcsd.Win32CsdState.cfg_flags]
			.wa64sc_ok:
				mov x0, 0
				ret
			.wa64sc_bad:
				mov x0, wabi.WIN_EINVAL
				ret
			end

		check_resize:
			if_arch x86_64
				mov rax, wabi.WIN_EINVAL
				test rcx, rcx
				jz .w64cr_done
				mov rax, wabi.WIN_ECLOSED
				cmp dword [rcx + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
				je .w64cr_done
				mov rax, wabi.WIN_EINVAL
				test edx, edx
				jz .w64cr_done
				test r8d, r8d
				jz .w64cr_done
				xor eax, eax
			.w64cr_done:
				ret
			elseif_arch aarch64
				cbz x0, .wa64cr_bad
				ldr w9, [x0, wabi.Window.backend_id]
				cbz w9, .wa64cr_closed
				cbz w1, .wa64cr_bad
				cbz w2, .wa64cr_bad
				mov x0, 0
				ret
			.wa64cr_closed:
				mov x0, wabi.WIN_ECLOSED
				ret
			.wa64cr_bad:
				mov x0, wabi.WIN_EINVAL
				ret
			end

		pump:
			if_arch x86_64
				frame save rbx, outargs 32, align 16
					mov rbx, rcx
					mov rax, wabi.WIN_EINVAL
					test rbx, rbx
					jz .w64p_done
					mov rax, wabi.WIN_ECLOSED
					cmp dword [rbx + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					je .w64p_done
					mov rdx, [rbx + wabi.Window.queue_ptr]
					mov rcx, [rbx + wabi.Window.backend_storage]
					call wcsd.pump
					mov r10, [rbx + wabi.Window.backend_storage]
					mov r11d, [r10 + wcsd.Win32CsdState.width]
					mov [rbx + wabi.Window.client_w], r11d
					mov r11d, [r10 + wcsd.Win32CsdState.height]
					mov [rbx + wabi.Window.client_h], r11d
					mov r11d, [r10 + wcsd.Win32CsdState.state]
					mov [rbx + wabi.Window.state], r11d
				.w64p_done:
				end
				ret
			elseif_arch aarch64
				frame save x30, x19, align 16
					mov x19, x0
					mov x0, wabi.WIN_EINVAL
					cbz x19, .wa64p_done
					mov x0, wabi.WIN_ECLOSED
					ldr w10, [x19, wabi.Window.backend_id]
					cbz w10, .wa64p_done
					ldr x0, [x19, wabi.Window.backend_storage]
					ldr x1, [x19, wabi.Window.queue_ptr]
					bl wcsd.pump
					ldr x9, [x19, wabi.Window.backend_storage]
					ldr w10, [x9, wcsd.Win32CsdState.width]
					str w10, [x19, wabi.Window.client_w]
					ldr w10, [x9, wcsd.Win32CsdState.height]
					str w10, [x19, wabi.Window.client_h]
					ldr w10, [x9, wcsd.Win32CsdState.state]
					str w10, [x19, wabi.Window.state]
				.wa64p_done:
				end
				ret
			end

		wait_events:
			if_arch x86_64
				frame outargs 32, align 16
					mov rax, wabi.WIN_EINVAL
					test rcx, rcx
					jz .w64we_done
					mov rax, wabi.WIN_ECLOSED
					cmp dword [rcx + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					je .w64we_done
					mov r10, [rcx + wabi.Window.queue_ptr]
					test r10, r10
					jz .w64we_go
					mov r11d, [r10 + wabi.WinEventQueue.head]
					cmp r11d, [r10 + wabi.WinEventQueue.tail]
					je .w64we_go
					xor eax, eax
					jmp .w64we_done
				.w64we_go:
					mov rcx, [rcx + wabi.Window.backend_storage]
					call wcsd.wait_events
				.w64we_done:
				end
				ret
			elseif_arch aarch64
				frame save x30, align 16
					mov x9, x0
					mov x0, wabi.WIN_EINVAL
					cbz x9, .wa64we_done
					mov x0, wabi.WIN_ECLOSED
					ldr w10, [x9, wabi.Window.backend_id]
					cbz w10, .wa64we_done
					ldr x10, [x9, wabi.Window.queue_ptr]
					cbz x10, .wa64we_go
					ldr w11, [x10, wabi.WinEventQueue.head]
					ldr w12, [x10, wabi.WinEventQueue.tail]
					cmp w11, w12
					b.eq .wa64we_go
					mov x0, 0
					b .wa64we_done
				.wa64we_go:
					ldr x0, [x9, wabi.Window.backend_storage]
					bl wcsd.wait_events
				.wa64we_done:
				end
				ret
			end

		system_appearance:
			if_arch x86_64
				frame outargs 32, align 16
					mov rax, wabi.WIN_EINVAL
					test rcx, rcx
					jz .w64sa_done
					test rdx, rdx
					jz .w64sa_done
					mov rax, wabi.WIN_ECLOSED
					cmp dword [rcx + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					je .w64sa_done
					mov rcx, [rcx + wabi.Window.backend_storage]
					call wcsd.system_appearance
				.w64sa_done:
				end
				ret
			elseif_arch aarch64
				frame save x30, align 16
					mov x9, x0
					mov x0, wabi.WIN_EINVAL
					cbz x9, .wa64sa_done
					cbz x1, .wa64sa_done
					mov x0, wabi.WIN_ECLOSED
					ldr w10, [x9, wabi.Window.backend_id]
					cbz w10, .wa64sa_done
					ldr x0, [x9, wabi.Window.backend_storage]
					bl wcsd.system_appearance
				.wa64sa_done:
				end
				ret
			end

		present:
			if_arch x86_64
				frame save rbx, rsi, rdi, outargs 32, align 16
					mov rbx, rcx
					mov rsi, rdx
					mov rdi, r8
					mov rax, wabi.WIN_EINVAL
					test rbx, rbx
					jz .w64pr_done
					mov rcx, rsi
					call surface_validate
					test rax, rax
					js .w64pr_done
					mov rax, wabi.WIN_ECLOSED
					cmp dword [rbx + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					je .w64pr_done
					mov rcx, [rbx + wabi.Window.backend_storage]
					mov rdx, rsi
					mov r8, rdi
					call wcsd.present_dib
				.w64pr_done:
				end
				ret
			elseif_arch aarch64
				frame save x30, x19, x20, x21, align 16
					mov x19, x0
					mov x20, x1
					mov x21, x2
					mov x0, wabi.WIN_EINVAL
					cbz x19, .wa64pr_done
					mov x0, x20
					bl surface_validate
					tbnz x0, 63, .wa64pr_done
					mov x0, wabi.WIN_ECLOSED
					ldr w9, [x19, wabi.Window.backend_id]
					cbz w9, .wa64pr_done
					ldr x0, [x19, wabi.Window.backend_storage]
					mov x1, x20
					mov x2, x21
					bl wcsd.present_dib
				.wa64pr_done:
				end
				ret
			end

		set_title:
			if_arch x86_64
				frame outargs 32, align 16
					mov rax, wabi.WIN_EINVAL
					test rcx, rcx
					jz .w64st_done
					mov rax, wabi.WIN_ECLOSED
					cmp dword [rcx + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					je .w64st_done
					mov rcx, [rcx + wabi.Window.backend_storage]
					call wcsd.set_title
				.w64st_done:
				end
				ret
			elseif_arch aarch64
				frame save x30, align 16
					mov x9, x0
					mov x0, wabi.WIN_EINVAL
					cbz x9, .wa64st_done
					mov x0, wabi.WIN_ECLOSED
					ldr w10, [x9, wabi.Window.backend_id]
					cbz w10, .wa64st_done
					ldr x0, [x9, wabi.Window.backend_storage]
					bl wcsd.set_title
				.wa64st_done:
				end
				ret
			end

		op:
			if_arch x86_64
				frame save rbx, outargs 32, align 16
					mov rbx, rcx
					mov rax, wabi.WIN_EINVAL
					test rbx, rbx
					jz .w64op_done
					mov rax, wabi.WIN_ECLOSED
					cmp dword [rbx + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					je .w64op_done
					mov rcx, [rbx + wabi.Window.backend_storage]
					call wcsd.op
					mov r10, [rbx + wabi.Window.backend_storage]
					mov r11d, [r10 + wcsd.Win32CsdState.state]
					mov [rbx + wabi.Window.state], r11d
					mov r11d, [r10 + wcsd.Win32CsdState.width]
					mov [rbx + wabi.Window.client_w], r11d
					mov r11d, [r10 + wcsd.Win32CsdState.height]
					mov [rbx + wabi.Window.client_h], r11d
				.w64op_done:
				end
				ret
			elseif_arch aarch64
				frame save x30, x19, align 16
					mov x19, x0
					mov x0, wabi.WIN_EINVAL
					cbz x19, .wa64op_done
					mov x0, wabi.WIN_ECLOSED
					ldr w10, [x19, wabi.Window.backend_id]
					cbz w10, .wa64op_done
					ldr x0, [x19, wabi.Window.backend_storage]
					bl wcsd.op
					ldr x9, [x19, wabi.Window.backend_storage]
					ldr w10, [x9, wcsd.Win32CsdState.state]
					str w10, [x19, wabi.Window.state]
					ldr w10, [x9, wcsd.Win32CsdState.width]
					str w10, [x19, wabi.Window.client_w]
					ldr w10, [x9, wcsd.Win32CsdState.height]
					str w10, [x19, wabi.Window.client_h]
				.wa64op_done:
				end
				ret
			end

		backing_scale:
			do
				let win @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
				if win == 0 then
					r0 = 0
					ret
				end
				t0:32 = mem32[win + wabi.Window.backend_id]
				if t0:32 == wabi.WIN_BACKEND_NONE then
					r0 = 0
					ret
				end
				t0 = mem64[win + wabi.Window.backend_storage]
				if t0 == 0 then
					r0 = wabi.WIN_SCALE_1X
					ret
				end
				r0:32 = mem32[t0 + wcsd.Win32CsdState.backing_scale_q8]
				if r0:32 == 0 then
					r0 = wabi.WIN_SCALE_1X
				end
				ret
			end

		native_handle:
			do
				let win @ abi.arg0, out @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, st @ abi.arg2
				if win == 0 then
					r0 = wabi.WIN_EINVAL
					ret
				end
				if out == 0 then
					r0 = wabi.WIN_EINVAL
					ret
				end
				t0:32 = mem32[win + wabi.Window.backend_id]
				if t0:32 == wabi.WIN_BACKEND_NONE then
					r0 = wabi.WIN_ECLOSED
					ret
				end
				st = mem64[win + wabi.Window.backend_storage]
				if st == 0 then
					r0 = wabi.WIN_EINVAL
					ret
				end
				mem32[out + wabi.WinNativeHandle.backend_id] = t0:32
				r0 = 0
				mem32[out + wabi.WinNativeHandle._pad0] = r0:32
				t0 = mem64[st + wcsd.Win32CsdState.hinst]
				mem64[out + wabi.WinNativeHandle.display] = t0
				t0 = mem64[st + wcsd.Win32CsdState.hwnd]
				mem64[out + wabi.WinNativeHandle.window] = t0
				mem64[out + wabi.WinNativeHandle.extra] = r0
				ret
			end

		clipboard_set:
			if_arch x86_64
				frame outargs 32, align 16
					mov rax, wabi.WIN_EINVAL
					test rcx, rcx
					jz .w64cs_done
					mov rax, wabi.WIN_ECLOSED
					cmp dword [rcx + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					je .w64cs_done
					mov rcx, [rcx + wabi.Window.backend_storage]
					call wcsd.clipboard_set
				.w64cs_done:
				end
				ret
			elseif_arch aarch64
				frame save x30, align 16
					mov x9, x0
					mov x0, wabi.WIN_EINVAL
					cbz x9, .wa64cs_done
					mov x0, wabi.WIN_ECLOSED
					ldr w10, [x9, wabi.Window.backend_id]
					cbz w10, .wa64cs_done
					ldr x0, [x9, wabi.Window.backend_storage]
					bl wcsd.clipboard_set
				.wa64cs_done:
				end
				ret
			end

		clipboard_get:
			if_arch x86_64
				frame outargs 32, align 16
					mov rax, wabi.WIN_EINVAL
					test rcx, rcx
					jz .w64cg_done
					mov rax, wabi.WIN_ECLOSED
					cmp dword [rcx + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					je .w64cg_done
					mov rcx, [rcx + wabi.Window.backend_storage]
					call wcsd.clipboard_get
				.w64cg_done:
				end
				ret
			elseif_arch aarch64
				frame save x30, align 16
					mov x9, x0
					mov x0, wabi.WIN_EINVAL
					cbz x9, .wa64cg_done
					mov x0, wabi.WIN_ECLOSED
					ldr w10, [x9, wabi.Window.backend_id]
					cbz w10, .wa64cg_done
					ldr x0, [x9, wabi.Window.backend_storage]
					bl wcsd.clipboard_get
				.wa64cg_done:
				end
				ret
			end

		close:
			if_arch x86_64
				frame save rbx, outargs 32, align 16
					mov rbx, rcx
					test rbx, rbx
					jz .w64cl_ok
					cmp dword [rbx + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					je .w64cl_ok
					mov dword [rbx + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					mov dword [rbx + wabi.Window.state], 0
					mov dword [rbx + wabi.Window.blur_active], 0
					mov rcx, [rbx + wabi.Window.backend_storage]
					call wcsd.close
				.w64cl_ok:
					xor eax, eax
				end
				ret
			elseif_arch aarch64
				frame save x30, x19, align 16
					mov x19, x0
					cbz x19, .wa64cl_ok
					ldr w9, [x19, wabi.Window.backend_id]
					cbz w9, .wa64cl_ok
					str wzr, [x19, wabi.Window.backend_id]
					str wzr, [x19, wabi.Window.state]
					str wzr, [x19, wabi.Window.blur_active]
					ldr x0, [x19, wabi.Window.backend_storage]
					bl wcsd.close
				.wa64cl_ok:
					mov x0, 0
				end
				ret
			end

		has_dmabuf:
			do
				let r0 @ abi.ret0
				r0 = 0
				ret
			end

		create_dmabuf_buffer:
			do
				let r0 @ abi.ret0
				r0 = 0
				ret
			end

		destroy_dmabuf_buffer:
			do
				let r0 @ abi.ret0
				r0 = wabi.WIN_EUNSUPPORTED
				ret
			end

		present_dmabuf_buffer:
			do
				let r0 @ abi.ret0
				r0 = wabi.WIN_EUNSUPPORTED
				ret
			end

	elseif_abi darwin

		// ---- macOS (darwin_x64 & darwin_a64) Unified Dispatch -> std/os/macos_window.asm ----

		poll_fd:
			if_arch x86_64
				mov rax, wabi.WIN_EUNSUPPORTED
				ret
			elseif_arch aarch64
				mov x0, wabi.WIN_EUNSUPPORTED
				ret
			end

		open:
			if_arch x86_64
				frame save rbx, r12, r13, r14, align 16
					mov rbx, rdi
					mov r12, rsi
					mov r13, rdx
					mov rax, wabi.WIN_EINVAL
					test rbx, rbx
					jz .do_done_x64
					test r12, r12
					jz .do_done_x64
					test r13, r13
					jz .do_done_x64
					cmp dword [r12 + wabi.WinConfig.size], wabi.WinConfig.SIZE
					jne .do_done_x64
					cmp dword [r12 + wabi.WinConfig.width], 0
					je .do_done_x64
					cmp dword [r12 + wabi.WinConfig.height], 0
					je .do_done_x64
					mov r14, [rbx + wabi.Window.backend_storage]
					test r14, r14
					jz .do_done_x64
					mov rax, wabi.WIN_ENOMEM
					cmp qword [rbx + wabi.Window.backend_bytes], WIN_BACKEND_BYTES
					jb .do_done_x64

					mov rdi, r13
					call evq_init
					mov [rbx + wabi.Window.queue_ptr], r13
					mov dword [rbx + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					mov eax, [r12 + wabi.WinConfig.flags]
					mov [rbx + wabi.Window.cfg_flags], eax

					mov rdi, r14
					mov rsi, r12
					mov rdx, r13
					call mac.open
					test rax, rax
					js .do_done_x64

					mov rsi, [r12 + wabi.WinConfig.title_utf8_z]
					test rsi, rsi
					jz .do_no_title_x64
					mov rdi, r14
					call mac.set_title
				.do_no_title_x64:

					mov dword [rbx + wabi.Window.backend_id], wabi.WIN_BACKEND_MACOS
					mov eax, [r14 + mac.MacWindowState.width]
					mov [rbx + wabi.Window.client_w], eax
					mov eax, [r14 + mac.MacWindowState.height]
					mov [rbx + wabi.Window.client_h], eax
					mov eax, [r14 + mac.MacWindowState.state]
					mov [rbx + wabi.Window.state], eax
					mov eax, [r14 + mac.MacWindowState.blur_active]
					mov [rbx + wabi.Window.blur_active], eax
					xor eax, eax
				.do_done_x64:
				end
				ret
			elseif_arch aarch64
				frame save x30, x19, x20, x21, x22, align 16
					mov x19, x0
					mov x20, x1
					mov x21, x2
					mov x0, wabi.WIN_EINVAL
					cbz x19, .do_done_a64
					cbz x20, .do_done_a64
					cbz x21, .do_done_a64
					ldr w9, [x20, wabi.WinConfig.size]
					cmp w9, wabi.WinConfig.SIZE
					b.ne .do_done_a64
					ldr w9, [x20, wabi.WinConfig.width]
					cbz w9, .do_done_a64
					ldr w9, [x20, wabi.WinConfig.height]
					cbz w9, .do_done_a64
					ldr x22, [x19, wabi.Window.backend_storage]
					cbz x22, .do_done_a64
					mov x0, wabi.WIN_ENOMEM
					ldr x9, [x19, wabi.Window.backend_bytes]
					cmp x9, WIN_BACKEND_BYTES
					b.lo .do_done_a64

					mov x0, x21
					bl evq_init
					str x21, [x19, wabi.Window.queue_ptr]
					str wzr, [x19, wabi.Window.backend_id]
					ldr w9, [x20, wabi.WinConfig.flags]
					str w9, [x19, wabi.Window.cfg_flags]

					mov x0, x22
					mov x1, x20
					mov x2, x21
					bl mac.open
					tbnz x0, 63, .do_done_a64

					ldr x1, [x20, wabi.WinConfig.title_utf8_z]
					cbz x1, .do_no_title_a64
					mov x0, x22
					bl mac.set_title
				.do_no_title_a64:

					mov w9, wabi.WIN_BACKEND_MACOS
					str w9, [x19, wabi.Window.backend_id]
					ldr w9, [x22, mac.MacWindowState.width]
					str w9, [x19, wabi.Window.client_w]
					ldr w9, [x22, mac.MacWindowState.height]
					str w9, [x19, wabi.Window.client_h]
					ldr w9, [x22, mac.MacWindowState.state]
					str w9, [x19, wabi.Window.state]
					ldr w9, [x22, mac.MacWindowState.blur_active]
					str w9, [x19, wabi.Window.blur_active]
					mov x0, 0
				.do_done_a64:
				end
				ret
			end

		set_config:
			if_arch x86_64
				mov rax, wabi.WIN_EINVAL
				test rdi, rdi
				jz .dsc_done_x64
				mov [rdi + wabi.Window.cfg_flags], esi
				mov r10, [rdi + wabi.Window.backend_storage]
				test r10, r10
				jz .dsc_ok_x64
				mov [r10 + mac.MacWindowState.cfg_flags], esi
			.dsc_ok_x64:
				xor eax, eax
			.dsc_done_x64:
				ret
			elseif_arch aarch64
				cbz x0, .dsc_bad_a64
				str w1, [x0, wabi.Window.cfg_flags]
				ldr x9, [x0, wabi.Window.backend_storage]
				cbz x9, .dsc_ok_a64
				str w1, [x9, mac.MacWindowState.cfg_flags]
			.dsc_ok_a64:
				mov x0, 0
				ret
			.dsc_bad_a64:
				mov x0, wabi.WIN_EINVAL
				ret
			end

		check_resize:
			if_arch x86_64
				mov rax, wabi.WIN_EINVAL
				test rdi, rdi
				jz .dcr_done_x64
				mov rax, wabi.WIN_ECLOSED
				cmp dword [rdi + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
				je .dcr_done_x64
				mov rax, wabi.WIN_EINVAL
				test esi, esi
				jz .dcr_done_x64
				test edx, edx
				jz .dcr_done_x64
				xor eax, eax
			.dcr_done_x64:
				ret
			elseif_arch aarch64
				cbz x0, .dcr_bad_a64
				ldr w9, [x0, wabi.Window.backend_id]
				cbz w9, .dcr_closed_a64
				cbz w1, .dcr_bad_a64
				cbz w2, .dcr_bad_a64
				mov x0, 0
				ret
			.dcr_closed_a64:
				mov x0, wabi.WIN_ECLOSED
				ret
			.dcr_bad_a64:
				mov x0, wabi.WIN_EINVAL
				ret
			end

		pump:
			if_arch x86_64
				frame save rbx, align 16
					mov rbx, rdi
					mov rax, wabi.WIN_EINVAL
					test rbx, rbx
					jz .dp_done_x64
					mov rax, wabi.WIN_ECLOSED
					cmp dword [rbx + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					je .dp_done_x64
					mov rsi, [rbx + wabi.Window.queue_ptr]
					mov rdi, [rbx + wabi.Window.backend_storage]
					call mac.pump
					mov r10, [rbx + wabi.Window.backend_storage]
					mov r11d, [r10 + mac.MacWindowState.width]
					mov [rbx + wabi.Window.client_w], r11d
					mov r11d, [r10 + mac.MacWindowState.height]
					mov [rbx + wabi.Window.client_h], r11d
					mov r11d, [r10 + mac.MacWindowState.state]
					mov [rbx + wabi.Window.state], r11d
				.dp_done_x64:
				end
				ret
			elseif_arch aarch64
				frame save x30, x19, align 16
					mov x19, x0
					mov x0, wabi.WIN_EINVAL
					cbz x19, .dp_done_a64
					mov x0, wabi.WIN_ECLOSED
					ldr w10, [x19, wabi.Window.backend_id]
					cbz w10, .dp_done_a64
					ldr x0, [x19, wabi.Window.backend_storage]
					ldr x1, [x19, wabi.Window.queue_ptr]
					bl mac.pump
					ldr x9, [x19, wabi.Window.backend_storage]
					ldr w10, [x9, mac.MacWindowState.width]
					str w10, [x19, wabi.Window.client_w]
					ldr w10, [x9, mac.MacWindowState.height]
					str w10, [x19, wabi.Window.client_h]
					ldr w10, [x9, mac.MacWindowState.state]
					str w10, [x19, wabi.Window.state]
				.dp_done_a64:
				end
				ret
			end

		wait_events:
			if_arch x86_64
				frame align 16
					mov rax, wabi.WIN_EINVAL
					test rdi, rdi
					jz .dwe_done_x64
					mov rax, wabi.WIN_ECLOSED
					cmp dword [rdi + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					je .dwe_done_x64
					mov r10, [rdi + wabi.Window.queue_ptr]
					test r10, r10
					jz .dwe_go_x64
					mov r11d, [r10 + wabi.WinEventQueue.head]
					cmp r11d, [r10 + wabi.WinEventQueue.tail]
					je .dwe_go_x64
					xor eax, eax
					jmp .dwe_done_x64
				.dwe_go_x64:
					mov rdi, [rdi + wabi.Window.backend_storage]
					call mac.wait_events
				.dwe_done_x64:
				end
				ret
			elseif_arch aarch64
				frame save x30, align 16
					mov x9, x0
					mov x0, wabi.WIN_EINVAL
					cbz x9, .dwe_done_a64
					mov x0, wabi.WIN_ECLOSED
					ldr w10, [x9, wabi.Window.backend_id]
					cbz w10, .dwe_done_a64
					ldr x10, [x9, wabi.Window.queue_ptr]
					cbz x10, .dwe_go_a64
					ldr w11, [x10, wabi.WinEventQueue.head]
					ldr w12, [x10, wabi.WinEventQueue.tail]
					cmp w11, w12
					b.eq .dwe_go_a64
					mov x0, 0
					b .dwe_done_a64
				.dwe_go_a64:
					ldr x0, [x9, wabi.Window.backend_storage]
					bl mac.wait_events
				.dwe_done_a64:
				end
				ret
			end

		system_appearance:
			if_arch x86_64
				frame align 16
					mov rax, wabi.WIN_EINVAL
					test rdi, rdi
					jz .dsa_done_x64
					test rsi, rsi
					jz .dsa_done_x64
					mov rax, wabi.WIN_ECLOSED
					cmp dword [rdi + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					je .dsa_done_x64
					mov rdi, [rdi + wabi.Window.backend_storage]
					call mac.system_appearance
				.dsa_done_x64:
				end
				ret
			elseif_arch aarch64
				frame save x30, align 16
					mov x9, x0
					mov x0, wabi.WIN_EINVAL
					cbz x9, .dsa_done_a64
					cbz x1, .dsa_done_a64
					mov x0, wabi.WIN_ECLOSED
					ldr w10, [x9, wabi.Window.backend_id]
					cbz w10, .dsa_done_a64
					ldr x0, [x9, wabi.Window.backend_storage]
					bl mac.system_appearance
				.dsa_done_a64:
				end
				ret
			end

		present:
			if_arch x86_64
				frame save rbx, r12, r13, align 16
					mov rbx, rdi
					mov r12, rsi
					mov r13, rdx
					mov rax, wabi.WIN_EINVAL
					test rbx, rbx
					jz .dpr_done_x64
					mov rdi, r12
					call surface_validate
					test rax, rax
					js .dpr_done_x64
					mov rax, wabi.WIN_ECLOSED
					cmp dword [rbx + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					je .dpr_done_x64
					mov rdi, [rbx + wabi.Window.backend_storage]
					mov rsi, r12
					mov rdx, r13
					call mac.present
				.dpr_done_x64:
				end
				ret
			elseif_arch aarch64
				frame save x30, x19, x20, x21, align 16
					mov x19, x0
					mov x20, x1
					mov x21, x2
					mov x0, wabi.WIN_EINVAL
					cbz x19, .dpr_done_a64
					mov x0, x20
					bl surface_validate
					tbnz x0, 63, .dpr_done_a64
					mov x0, wabi.WIN_ECLOSED
					ldr w9, [x19, wabi.Window.backend_id]
					cbz w9, .dpr_done_a64
					ldr x0, [x19, wabi.Window.backend_storage]
					mov x1, x20
					mov x2, x21
					bl mac.present
				.dpr_done_a64:
				end
				ret
			end

		set_title:
			if_arch x86_64
				frame align 16
					mov rax, wabi.WIN_EINVAL
					test rdi, rdi
					jz .dst_done_x64
					mov rax, wabi.WIN_ECLOSED
					cmp dword [rdi + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					je .dst_done_x64
					mov rdi, [rdi + wabi.Window.backend_storage]
					call mac.set_title
				.dst_done_x64:
				end
				ret
			elseif_arch aarch64
				frame save x30, align 16
					mov x9, x0
					mov x0, wabi.WIN_EINVAL
					cbz x9, .dst_done_a64
					mov x0, wabi.WIN_ECLOSED
					ldr w10, [x9, wabi.Window.backend_id]
					cbz w10, .dst_done_a64
					ldr x0, [x9, wabi.Window.backend_storage]
					bl mac.set_title
				.dst_done_a64:
				end
				ret
			end

		op:
			if_arch x86_64
				frame save rbx, align 16
					mov rbx, rdi
					mov rax, wabi.WIN_EINVAL
					test rbx, rbx
					jz .dop_done_x64
					mov rax, wabi.WIN_ECLOSED
					cmp dword [rbx + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					je .dop_done_x64
					mov rdi, [rbx + wabi.Window.backend_storage]
					call mac.op
					mov r10, [rbx + wabi.Window.backend_storage]
					mov r11d, [r10 + mac.MacWindowState.state]
					mov [rbx + wabi.Window.state], r11d
					mov r11d, [r10 + mac.MacWindowState.width]
					mov [rbx + wabi.Window.client_w], r11d
					mov r11d, [r10 + mac.MacWindowState.height]
					mov [rbx + wabi.Window.client_h], r11d
				.dop_done_x64:
				end
				ret
			elseif_arch aarch64
				frame save x30, x19, align 16
					mov x19, x0
					mov x0, wabi.WIN_EINVAL
					cbz x19, .dop_done_a64
					mov x0, wabi.WIN_ECLOSED
					ldr w10, [x19, wabi.Window.backend_id]
					cbz w10, .dop_done_a64
					ldr x0, [x19, wabi.Window.backend_storage]
					bl mac.op
					ldr x9, [x19, wabi.Window.backend_storage]
					ldr w10, [x9, mac.MacWindowState.state]
					str w10, [x19, wabi.Window.state]
					ldr w10, [x9, mac.MacWindowState.width]
					str w10, [x19, wabi.Window.client_w]
					ldr w10, [x9, mac.MacWindowState.height]
					str w10, [x19, wabi.Window.client_h]
				.dop_done_a64:
				end
				ret
			end

		backing_scale:
			do
				let win @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
				if win == 0 then
					r0 = 0
					ret
				end
				t0:32 = mem32[win + wabi.Window.backend_id]
				if t0:32 == wabi.WIN_BACKEND_NONE then
					r0 = 0
					ret
				end
				t0 = mem64[win + wabi.Window.backend_storage]
				if t0 == 0 then
					r0 = wabi.WIN_SCALE_1X
					ret
				end
				r0:32 = mem32[t0 + mac.MacWindowState.backing_scale_q8]
				if r0:32 == 0 then
					r0 = wabi.WIN_SCALE_1X
				end
				ret
			end

		native_handle:
			do
				let win @ abi.arg0, out @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, st @ abi.arg2
				if win == 0 then
					r0 = wabi.WIN_EINVAL
					ret
				end
				if out == 0 then
					r0 = wabi.WIN_EINVAL
					ret
				end
				t0:32 = mem32[win + wabi.Window.backend_id]
				if t0:32 == wabi.WIN_BACKEND_NONE then
					r0 = wabi.WIN_ECLOSED
					ret
				end
				st = mem64[win + wabi.Window.backend_storage]
				if st == 0 then
					r0 = wabi.WIN_EINVAL
					ret
				end
				mem32[out + wabi.WinNativeHandle.backend_id] = t0:32
				r0 = 0
				mem32[out + wabi.WinNativeHandle._pad0] = r0:32
				t0 = mem64[st + mac.MacWindowState.ns_win]
				mem64[out + wabi.WinNativeHandle.display] = t0
				t0 = mem64[st + mac.MacWindowState.content_view]
				mem64[out + wabi.WinNativeHandle.window] = t0
				t0 = mem64[st + mac.MacWindowState.content_layer]
				mem64[out + wabi.WinNativeHandle.extra] = t0
				ret
			end

		clipboard_set:
			if_arch x86_64
				frame align 16
					mov rax, wabi.WIN_EINVAL
					test rdi, rdi
					jz .dcs_done_x64
					mov rax, wabi.WIN_ECLOSED
					cmp dword [rdi + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					je .dcs_done_x64
					mov rdi, [rdi + wabi.Window.backend_storage]
					call mac.clipboard_set
				.dcs_done_x64:
				end
				ret
			elseif_arch aarch64
				frame save x30, align 16
					mov x9, x0
					mov x0, wabi.WIN_EINVAL
					cbz x9, .dcs_done_a64
					mov x0, wabi.WIN_ECLOSED
					ldr w10, [x9, wabi.Window.backend_id]
					cbz w10, .dcs_done_a64
					ldr x0, [x9, wabi.Window.backend_storage]
					bl mac.clipboard_set
				.dcs_done_a64:
				end
				ret
			end

		clipboard_get:
			if_arch x86_64
				frame align 16
					mov rax, wabi.WIN_EINVAL
					test rdi, rdi
					jz .dcg_done_x64
					mov rax, wabi.WIN_ECLOSED
					cmp dword [rdi + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					je .dcg_done_x64
					mov rdi, [rdi + wabi.Window.backend_storage]
					call mac.clipboard_get
				.dcg_done_x64:
				end
				ret
			elseif_arch aarch64
				frame save x30, align 16
					mov x9, x0
					mov x0, wabi.WIN_EINVAL
					cbz x9, .dcg_done_a64
					mov x0, wabi.WIN_ECLOSED
					ldr w10, [x9, wabi.Window.backend_id]
					cbz w10, .dcg_done_a64
					ldr x0, [x9, wabi.Window.backend_storage]
					bl mac.clipboard_get
				.dcg_done_a64:
				end
				ret
			end

		close:
			if_arch x86_64
				frame save rbx, align 16
					mov rbx, rdi
					test rbx, rbx
					jz .dcl_ok_x64
					cmp dword [rbx + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					je .dcl_ok_x64
					mov dword [rbx + wabi.Window.backend_id], wabi.WIN_BACKEND_NONE
					mov dword [rbx + wabi.Window.state], 0
					mov dword [rbx + wabi.Window.blur_active], 0
					mov rdi, [rbx + wabi.Window.backend_storage]
					call mac.close
				.dcl_ok_x64:
					xor eax, eax
				end
				ret
			elseif_arch aarch64
				frame save x30, x19, align 16
					mov x19, x0
					cbz x19, .dcl_ok_a64
					ldr w9, [x19, wabi.Window.backend_id]
					cbz w9, .dcl_ok_a64
					str wzr, [x19, wabi.Window.backend_id]
					str wzr, [x19, wabi.Window.state]
					str wzr, [x19, wabi.Window.blur_active]
					ldr x0, [x19, wabi.Window.backend_storage]
					bl mac.close
				.dcl_ok_a64:
					mov x0, 0
				end
				ret
			end

		has_dmabuf:
			do
				let r0 @ abi.ret0
				r0 = 0
				ret
			end

		create_dmabuf_buffer:
			do
				let r0 @ abi.ret0
				r0 = 0
				ret
			end

		destroy_dmabuf_buffer:
			do
				let r0 @ abi.ret0
				r0 = wabi.WIN_EUNSUPPORTED
				ret
			end

		present_dmabuf_buffer:
			do
				let r0 @ abi.ret0
				r0 = wabi.WIN_EUNSUPPORTED
				ret
			end

		end

	end
end

// Optional dependency bundle for the typed facade; importing still emits no bytes.
region backend, exec, align=16
if_abi linux
	emit mem.text
	emit los.text
	emit los.ipc
	emit los.net
	emit wl_os.text
	emit x11_os.text
	emit lwin.text
elseif_abi win64
	emit wcsd.text
elseif_abi darwin
	emit mac.text
end
end
