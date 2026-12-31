// std/os/win32_csd.asm — Layer 2: Dual-Arch Win32 DWM CSD, Backdrop Blur & DIB Present Backend
// Targets: `win64_x64` (AMD64) & `win64_a64` (ARM64).
// Dependencies: Layer 0 (std/abi/win32.asm, std/abi/window.asm).
// Zero hidden mutable globals; 0 bytes emitted on import; leaves legacy std/os/win32_window.asm untouched.
// Uses caller-provided Win32CsdProcs* function table (runtime-resolved or statically populated)
// so dwmapi.dll is gracefully optional on Win10/Wine and all call boundaries are statically contract-proven.

module_version 1, 0, 0

import "../abi/win32.asm" as w32
import "../abi/window.asm" as wabi

// Additional Win32 message & DPI/clipboard constants
WM_XBUTTONDOWN              = 0x020B
WM_XBUTTONUP                = 0x020C
WM_SYSKEYDOWN               = 0x0104
WM_SYSKEYUP                 = 0x0105
WM_UNICHAR                  = 0x0109
WM_DPICHANGED               = 0x02E0
DPI_AWARENESS_CONTEXT_PM_V2 = -4
CF_UNICODETEXT              = 13
GMEM_MOVEABLE               = 0x0002
GWL_STYLE                   = -16

// Optional extended Win32 function table (168 bytes; all slots nullable).
// Passed via win32_csd.set_ext_procs() to enable HWND auto-creation, PerMonitorV2 DPI,
// cursor lock/warp, fullscreen style toggle, and CF_UNICODETEXT clipboard without
// breaking legacy 128-byte Win32CsdProcs callers.
struct Win32CsdExtProcs, layout=c
	register_class_ex_a:   u64  // +0   ATOM (*)(const WNDCLASSEXA*)
	def_window_proc_a:     u64  // +8   LRESULT (*)(HWND, UINT, WPARAM, LPARAM)
	set_window_long_ptr_a: u64  // +16  LONG_PTR (*)(HWND, int, LONG_PTR)
	get_window_long_ptr_a: u64  // +24  LONG_PTR (*)(HWND, int)
	get_window_rect:       u64  // +32  BOOL (*)(HWND, RECT*)
	set_window_pos:        u64  // +40  BOOL (*)(HWND, HWND, int, int, int, int, UINT)
	show_cursor:           u64  // +48  int (*)(BOOL)
	clip_cursor:           u64  // +56  BOOL (*)(const RECT*)
	set_cursor_pos:        u64  // +64  BOOL (*)(int, int)
	client_to_screen:      u64  // +72  BOOL (*)(HWND, POINT*)
	get_dpi_for_window:    u64  // +80  UINT (*)(HWND)
	set_dpi_awareness_ctx: u64  // +88  DPI_AWARENESS_CONTEXT (*)(DPI_AWARENESS_CONTEXT)
	open_clipboard:        u64  // +96  BOOL (*)(HWND)
	close_clipboard:       u64  // +104 BOOL (*)(void)
	empty_clipboard:       u64  // +112 BOOL (*)(void)
	set_clipboard_data:    u64  // +120 HANDLE (*)(UINT, HANDLE)
	get_clipboard_data:    u64  // +128 HANDLE (*)(UINT)
	global_alloc:          u64  // +136 HGLOBAL (*)(UINT, SIZE_T)
	global_lock:           u64  // +144 void* (*)(HGLOBAL)
	global_unlock:         u64  // +152 BOOL (*)(HGLOBAL)
	get_module_handle_a:   u64  // +160 HMODULE (*)(LPCSTR)
end
assert Win32CsdExtProcs.SIZE == 168

// Optional Win32 toolkit function table (96 bytes; all slots nullable).
// Passed via win32_csd.set_toolkit_procs() to enable 0%-idle wait_events, TrackMouseEvent,
// SetCapture, custom ARGB cursor creation, and Windows appearance/accent queries without
// changing Win32CsdProcs (128B) or Win32CsdExtProcs (168B).
struct Win32CsdToolkitProcs, layout=c
	msg_wait_for_multiple_objects: u64 // +0   DWORD (*)(DWORD, const HANDLE*, BOOL, DWORD, DWORD)
	wait_message:                  u64 // +8   BOOL (*)(void)
	track_mouse_event:             u64 // +16  BOOL (*)(TRACKMOUSEEVENT*)
	set_capture:                   u64 // +24  HWND (*)(HWND)
	create_dib_section:            u64 // +32  HBITMAP (*)(HDC, const BITMAPINFO*, UINT, void**, HANDLE, DWORD)
	create_bitmap:                 u64 // +40  HBITMAP (*)(int, int, UINT, UINT, const void*)
	create_icon_indirect:          u64 // +48  HICON (*)(ICONINFO*)
	delete_object:                 u64 // +56  BOOL (*)(HGDIOBJ)
	destroy_icon:                  u64 // +64  BOOL (*)(HICON)
	reg_get_value_w:               u64 // +72  LSTATUS (*)(HKEY, LPCWSTR, LPCWSTR, DWORD, LPDWORD, PVOID, LPDWORD)
	dwm_get_colorization_color:    u64 // +80  HRESULT (*)(DWORD*, BOOL*)
	wnd_proc:                      u64 // +88  LRESULT (*)(HWND, UINT, WPARAM, LPARAM) [optional host WndProc]
end
assert Win32CsdToolkitProcs.SIZE == 96

// Caller-owned Win32 CSD backend state (144 bytes, embedded inside Window.backend_storage)
struct Win32CsdState, layout=c
	hwnd:             u64       // +0   Win32 HWND (0 if closed)
	procs:            u64       // +8   const Win32CsdProcs*
	hcursor:          u64       // +16  cached active HCURSOR (for WM_SETCURSOR)
	width:            u32       // +24  client width px
	height:           u32       // +28  client height px
	state:            u32       // +32  WIN_STATE_* bitmask
	blur_active:      u32       // +36  1 if DWM Mica/Acrylic succeeded & usable
	titlebar_h:       u32       // +40  CSD titlebar height px
	border_px:        u32       // +44  CSD resize border width px
	cfg_flags:        u32       // +48  saved WIN_CFG_*
	backdrop:         u32       // +52  requested WIN_BLUR_*
	hinst:            u64       // +56  HINSTANCE (optional)
	ext_procs:        u64       // +64  optional const Win32CsdExtProcs*
	queue_ptr:        u64       // +72  active WinEventQueue*
	backing_scale_q8: u32       // +80  HiDPI backing scale Q24.8 (256=1.0x)
	cursor_mode:      u32       // +84  CURSOR_MODE_* (0=NORMAL, 1=HIDDEN, 2=LOCKED)
	high_surrogate:   u32       // +88  pending UTF-16 high surrogate (0xD800..0xDBFF or 0)
	saved_style:      u32       // +92  saved window style before fullscreen
	saved_rect:       i32[4]    // +96  saved window RECT {l,t,r,b} before fullscreen
	last_mx:          i32       // +112 last client mouse X
	last_my:          i32       // +116 last client mouse Y
	toolkit_procs:    u64       // +120 optional const Win32CsdToolkitProcs*
	custom_hcursor:   u64       // +128 owned HCURSOR from CreateIconIndirect (0 if system)
	tracking_leave:   u32       // +136 1 if TrackMouseEvent(TME_LEAVE) armed
	key_mods:         u32       // +140 active MOD_* bitmask tracked across key events
end
assert Win32CsdState.SIZE == 144
assert Win32CsdState.hwnd == 0
assert Win32CsdState.procs == 8
assert Win32CsdState.hcursor == 16
assert Win32CsdState.state == 32
assert Win32CsdState.blur_active == 36
assert Win32CsdState.ext_procs == 64
assert Win32CsdState.backing_scale_q8 == 80

if_abi win64

	// ---- Typed Win64 Callback Contracts (0/1/2/4/12 args) ----
	contract cb_w32_0
		callback
			inputs    none
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end

		contract cb_w32_1
			callback
				inputs    abi.arg0
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			contract cb_w32_2
				callback
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end

				contract cb_w32_4
					callback
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs   abi.ret0
						clobbers  abi.volatile, flags
						stack_max 0
						stack_net 0
					end

					contract cb_w32_3
						callback
							inputs    abi.arg0, abi.arg1, abi.arg2
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end

						// ---- Internal Ring-Buffer Push & Event Translation Contracts ----
						contract evq_push
							inputs    abi.arg0, abi.arg1
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end

						contract dpi_to_scale_q8
							inputs    abi.arg0
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end

						contract apply_dpi_rect
							inputs    abi.arg0, abi.arg1
							outputs   none
							clobbers  abi.volatile, abi.lr, flags
							stack_max 80
							stack_net 0
						end

						contract translate_msg
							inputs    abi.arg0, abi.arg1, abi.arg2
							outputs   none
							clobbers  abi.volatile, abi.lr, flags
							stack_max 240
							stack_net 0
						end

						// ---- Public Win32 CSD Backend Contracts (all <= 4 GP args!) ----
						contract set_ext_procs
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end

						contract set_toolkit_procs
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end

						contract open
							inputs    abi.arg0, abi.arg1, abi.arg2
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 384
							stack_net 0
						end

						contract wnd_proc
							inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 256
							stack_net 0
						end

						contract wnd_proc_msg
							inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 240
							stack_net 0
						end

						contract enable_dwm
							inputs    abi.arg0, abi.arg1, abi.arg2
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 128
							stack_net 0
						end

						contract op
							inputs    abi.arg0, abi.arg1, abi.arg2
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 320
							stack_net 0
						end

						contract wait_events
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 192
							stack_net 0
						end

						contract system_appearance
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 192
							stack_net 0
						end

						contract clipboard_set
							inputs    abi.arg0, abi.arg1, abi.arg2
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 192
							stack_net 0
						end

						contract clipboard_get
							inputs    abi.arg0, abi.arg1, abi.arg2
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 192
							stack_net 0
						end

						contract set_title
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 96
							stack_net 0
						end

						contract present_dib
							inputs    abi.arg0, abi.arg1, abi.arg2
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 256
							stack_net 0
						end

						contract pump
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 384
							stack_net 0
						end

						contract close
							inputs    abi.arg0
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 96
							stack_net 0
						end

						region text, align=16

						// set_ext_procs(arg0=Win32CsdState*, arg1=const Win32CsdExtProcs*) -> ret0=WIN_OK / WIN_EINVAL
						set_ext_procs:
							if_arch x86_64
								test rcx, rcx
								jz .wsep_bad_x64
								mov [rcx + Win32CsdState.ext_procs], rdx
								xor eax, eax
								ret
							.wsep_bad_x64:
								mov rax, wabi.WIN_EINVAL
								ret
							elseif_arch aarch64
								cbz x0, .wsep_bad_a64
								str x1, [x0, Win32CsdState.ext_procs]
								mov x0, 0
								ret
							.wsep_bad_a64:
								mov x0, wabi.WIN_EINVAL
								ret
							end

							// set_toolkit_procs(arg0=Win32CsdState*, arg1=const Win32CsdToolkitProcs*) -> ret0=WIN_OK / WIN_EINVAL
						set_toolkit_procs:
							do
								let csd @ abi.arg0, tp @ abi.arg1, rv @ abi.ret0
								if csd == 0 then
									rv = wabi.WIN_EINVAL
									ret
								end
								mem64[csd + Win32CsdState.toolkit_procs] = tp
								rv = 0
								ret
							end

						// evq_push(arg0=WinEventQueue*, arg1=const InputEvent*)
						evq_push:
							if_arch x86_64
								test rcx, rcx
								jz .wep_ret_x64
								mov eax, [rcx + wabi.WinEventQueue.head]
								mov r8d, [rcx + wabi.WinEventQueue.tail]
								mov r9d, eax
								sub r9d, r8d
								cmp r9d, wabi.WIN_EVQ_CAP
								jb .wep_fit_x64
								mov r9d, [rcx + wabi.WinEventQueue.drop_count]
								cmp r9d, 0xffffffff
								je .wep_ret_x64
								inc r9d
								mov [rcx + wabi.WinEventQueue.drop_count], r9d
								ret
							.wep_fit_x64:
								mov r8d, [rcx + wabi.WinEventQueue.mask]
								and r8d, eax
								shl r8, 5
								lea r10, [rcx + r8 + wabi.WinEventQueue.events]
								mov r11, [rdx + 0]
								mov [r10 + 0], r11
								mov r11, [rdx + 8]
								mov [r10 + 8], r11
								mov r11, [rdx + 16]
								mov [r10 + 16], r11
								mov r11, [rdx + 24]
								mov [r10 + 24], r11
								inc eax
								mov [rcx + wabi.WinEventQueue.head], eax
							.wep_ret_x64:
								ret
							elseif_arch aarch64
								cbz x0, .wep_ret_a64
								ldr w9, [x0, wabi.WinEventQueue.head]
								ldr w10, [x0, wabi.WinEventQueue.tail]
								sub w11, w9, w10
								cmp w11, wabi.WIN_EVQ_CAP
								b.lo .wep_fit_a64
								ldr w11, [x0, wabi.WinEventQueue.drop_count]
								cmn w11, 1
								b.eq .wep_ret_a64
								add w11, w11, 1
								str w11, [x0, wabi.WinEventQueue.drop_count]
								ret
							.wep_fit_a64:
								ldr w10, [x0, wabi.WinEventQueue.mask]
								and w10, w9, w10
								lsl x10, x10, 5
								add x10, x10, wabi.WinEventQueue.events
								add x10, x0, x10
								ldp x11, x12, [x1, 0]
								stp x11, x12, [x10, 0]
								ldp x11, x12, [x1, 16]
								stp x11, x12, [x10, 16]
								add w9, w9, 1
								str w9, [x0, wabi.WinEventQueue.head]
							.wep_ret_a64:
								ret
							end

							// dpi_to_scale_q8(arg0=dpi) -> ret0=Q24.8 scale ((dpi * 256 + 48) / 96)
						dpi_to_scale_q8:
							if_arch x86_64
								mov eax, ecx
								shl eax, 8
								add eax, 48
								xor edx, edx
								mov r8d, 96
								div r8d
								ret
							elseif_arch aarch64
								lsl w0, w0, 8
								add w0, w0, 48
								mov w9, 96
								udiv w0, w0, w9
								ret
							end

							// apply_dpi_rect(arg0=Win32CsdState*, arg1=const RECT*)
							// Syncs full-client CSD size from Windows's WM_DPICHANGED suggested RECT
							// and applies it via SetWindowPos(SWP_NOZORDER | SWP_NOACTIVATE).
						apply_dpi_rect:
							if_arch x86_64
								frame outargs 64, align 16
									test rcx, rcx
									jz .adr_done_x64
									test rdx, rdx
									jz .adr_done_x64
									mov r8d, [rdx + 0]              // left
									mov r9d, [rdx + 4]              // top
									mov eax, [rdx + 8]              // right
									sub eax, r8d                    // cx = right - left
									jle .adr_done_x64
									mov edx, [rdx + 12]             // bottom
									sub edx, r9d                    // cy = bottom - top
									jle .adr_done_x64
									mov [rcx + Win32CsdState.width], eax
									mov [rcx + Win32CsdState.height], edx
									mov r10, [rcx + Win32CsdState.hwnd]
									test r10, r10
									jz .adr_done_x64
									mov r11, [rcx + Win32CsdState.ext_procs]
									test r11, r11
									jz .adr_done_x64
									mov r11, [r11 + Win32CsdExtProcs.set_window_pos]
									test r11, r11
									jz .adr_done_x64
									mov [rsp + 32], rax             // cx
									mov [rsp + 40], rdx             // cy
									mov qword [rsp + 48], 0x0014    // SWP_NOZORDER | SWP_NOACTIVATE
									mov rcx, r10                    // hwnd
									xor edx, edx                    // hWndInsertAfter = NULL
									call r11                        // advise:contract cb_w32_4
								.adr_done_x64:
								end
								ret
							elseif_arch aarch64
								frame save x30, align 16
									cbz x0, .adr_done_a64
									cbz x1, .adr_done_a64
									ldr w2, [x1, 0]                 // left
									ldr w3, [x1, 4]                 // top
									ldr w4, [x1, 8]                 // right
									subs w4, w4, w2                 // cx = right - left
									b.le .adr_done_a64
									ldr w5, [x1, 12]                // bottom
									subs w5, w5, w3                 // cy = bottom - top
									b.le .adr_done_a64
									str w4, [x0, Win32CsdState.width]
									str w5, [x0, Win32CsdState.height]
									ldr x9, [x0, Win32CsdState.hwnd]
									cbz x9, .adr_done_a64
									ldr x10, [x0, Win32CsdState.ext_procs]
									cbz x10, .adr_done_a64
									ldr x11, [x10, Win32CsdExtProcs.set_window_pos]
									cbz x11, .adr_done_a64
									mov x0, x9                      // hwnd
									mov x1, 0                       // hWndInsertAfter = NULL
									mov w6, 0x0014                  // SWP_NOZORDER | SWP_NOACTIVATE
									blr x11                         // advise:contract cb_w32_4
								.adr_done_a64:
								end
								ret
							end

							// translate_msg(arg0=Win32CsdState*, arg1=WinEventQueue*, arg2=const w32.Msg*)
							// Portable translation of Win32 MSG into canonical wabi.InputEvent (EV_KEY, EV_TEXT w/ UTF-16 surrogates,
							// EV_POINTER_MOTION w/ EVF_RELATIVE, EV_POINTER_BUTTON 1..5, EV_POINTER_AXIS, EV_FOCUS, EV_RESIZE, EV_CLOSE).
						translate_msg:
							do
								let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
								let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
								let csd @ abi.s0, evq @ abi.s1, msgp @ abi.s2, wp @ abi.s3, lp @ abi.s4
								frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ev: wabi.InputEvent, tme: w32.TrackMouseEvent), outargs 32, align 16
									csd = a0
									evq = a1
									msgp = a2
									if csd == 0 then
										goto .tm_done
									end
									if evq == 0 then
										goto .tm_done
									end
									if msgp == 0 then
										goto .tm_done
									end
									wp = mem64[msgp + w32.Msg.w_param]
									lp = mem64[msgp + w32.Msg.l_param]
									t0 = 0
									mem64[stack + frame.ev + 0] = t0
									mem64[stack + frame.ev + 8] = t0
									mem64[stack + frame.ev + 16] = t0
									t1:32 = mem32[msgp + w32.Msg.time]
									mem64[stack + frame.ev + wabi.InputEvent.time_ms] = t1

									t0:32 = mem32[msgp + w32.Msg.message]
									match t0
										when w32.WM_KEYDOWN, w32.WM_KEYUP, WM_SYSKEYDOWN, WM_SYSKEYUP then
											t1 = wabi.EV_KEY
											mem32[stack + frame.ev + wabi.InputEvent.kind] = t1:32
											a2 = 0
											if t0:32 == w32.WM_KEYDOWN then
												a2 = 1
											elseif t0:32 == WM_SYSKEYDOWN then
												a2 = 1
											end
											if a2:32 ~= 0 then
												t1 = wabi.EVF_PRESS
												a0 = lp
												movi @a1, 0x40000000
												a0 &= a1
												if a0 ~= 0 then
													t1 |= wabi.EVF_REPEAT
												end
											else
												t1 = wabi.EVF_RELEASE
											end
											mem32[stack + frame.ev + wabi.InputEvent.flags] = t1:32
											t1 = wp
											t1 &= 0xFF
											a1 = 0
											match t1
												when 0x10, 0xA0, 0xA1 then
													a1 = wabi.MOD_SHIFT
												when 0x11, 0xA2, 0xA3 then
													a1 = wabi.MOD_CTRL
												when 0x12, 0xA4, 0xA5 then
													a1 = wabi.MOD_ALT
												when 0x5B, 0x5C then
													a1 = wabi.MOD_SUPER
											end
											a0:32 = mem32[csd + Win32CsdState.key_mods]
											if a1:32 ~= 0 then
												if a2:32 ~= 0 then
													a0:32 |= a1:32
												else
													movi @t0, 0xFFFFFFFF
													a1:32 ^= t0:32
													a0:32 &= a1:32
												end
												mem32[csd + Win32CsdState.key_mods] = a0:32
											end
											mem32[stack + frame.ev + wabi.InputEvent.b] = a0:32
											addr.near @a0, wcsd_vk_to_evdev
											t1 = mem8[a0 + t1]
											mem32[stack + frame.ev + wabi.InputEvent.a] = t1:32
											goto .tm_push

										when w32.WM_CHAR, WM_UNICHAR then
											// Handle UTF-16 surrogate pairs (WM_CHAR) and direct scalars (WM_UNICHAR)
											t1 = wp
											if t0:32 == w32.WM_CHAR then
												t1 &= 0xFFFF
												a0 = t1
												a0 &= 0xFC00
												movi @a1, 0xD800
												if a0 == a1 then
													mem32[csd + Win32CsdState.high_surrogate] = t1:32
													goto .tm_done
												end
												movi @a1, 0xDC00
												if a0 == a1 then
													a1:32 = mem32[csd + Win32CsdState.high_surrogate]
													a0 = 0
													mem32[csd + Win32CsdState.high_surrogate] = a0:32
													if a1:32 == 0 then
														goto .tm_done
													end
													movi @a0, 0xD800
													a1 -= a0
													a1 <<= 10
													movi @a0, 0xDC00
													t1 -= a0
													t1 += a1
													movi @a0, 0x10000
													t1 += a0
												else
													a0 = 0
													mem32[csd + Win32CsdState.high_surrogate] = a0:32
												end
											else
												t1:32 = t1:32
												movi @a0, 0xFFFF
												if t1:32 == a0:32 then
													goto .tm_done
												end
											end
											if t1:32 >=u 0x20 then
												if t1:32 ~= 0x7F then
													a0 = wabi.EV_TEXT
													mem32[stack + frame.ev + wabi.InputEvent.kind] = a0:32
													mem32[stack + frame.ev + wabi.InputEvent.a] = t1:32
													a0:32 = mem32[csd + Win32CsdState.key_mods]
													mem32[stack + frame.ev + wabi.InputEvent.b] = a0:32
													goto .tm_push
												end
											end

										when w32.WM_MOUSEMOVE then
											// Arm TrackMouseEvent(TME_LEAVE) once per hover entry if toolkit_procs bound
											a0:32 = mem32[csd + Win32CsdState.tracking_leave]
											if a0:32 == 0 then
												a1 = mem64[csd + Win32CsdState.toolkit_procs]
												if a1 ~= 0 then
													t0 = mem64[a1 + Win32CsdToolkitProcs.track_mouse_event]
													if t0 ~= 0 then
														a2 = 1
														mem32[csd + Win32CsdState.tracking_leave] = a2:32
														a2 = w32.TrackMouseEvent.SIZE
														mem32[stack + frame.tme + w32.TrackMouseEvent.cb_size] = a2:32
														a2 = w32.TME_LEAVE
														mem32[stack + frame.tme + w32.TrackMouseEvent.dw_flags] = a2:32
														a2 = mem64[csd + Win32CsdState.hwnd]
														mem64[stack + frame.tme + w32.TrackMouseEvent.hwnd_track] = a2
														a2 = 0
														mem32[stack + frame.tme + w32.TrackMouseEvent.dw_hover_time] = a2:32
														mem32[stack + frame.tme + w32.TrackMouseEvent._pad0] = a2:32
														addr_stack @a0, frame.tme
														invoke_ind @t0 // advise:contract cb_w32_1
													end
												end
											end
											t0 = lp
											t0:32 <<= 16
											t0:32 >>>= 16
											t1 = lp
											t1 >>= 16
											t1:32 <<= 16
											t1:32 >>>= 16
											a0 = wabi.EV_POINTER_MOTION
											mem32[stack + frame.ev + wabi.InputEvent.kind] = a0:32
											mem32[stack + frame.ev + wabi.InputEvent.a] = t0:32
											mem32[stack + frame.ev + wabi.InputEvent.b] = t1:32
											a0:32 = mem32[csd + Win32CsdState.cursor_mode]
											if a0:32 == wabi.CURSOR_MODE_LOCKED then
												a1 = smem32[csd + Win32CsdState.last_mx]
												a2 = smem32[csd + Win32CsdState.last_my]
												a0 = t0
												a0 -= a1
												mem32[stack + frame.ev + wabi.InputEvent.c] = a0:32
												a0 = t1
												a0 -= a2
												mem32[stack + frame.ev + wabi.InputEvent.d] = a0:32
												a0 = wabi.EVF_RELATIVE
												mem32[stack + frame.ev + wabi.InputEvent.flags] = a0:32
											end
											mem32[csd + Win32CsdState.last_mx] = t0:32
											mem32[csd + Win32CsdState.last_my] = t1:32
											goto .tm_push

										when w32.WM_MOUSELEAVE then
											a0 = 0
											mem32[csd + Win32CsdState.tracking_leave] = a0:32
											a0 = wabi.EV_POINTER_LEAVE
											mem32[stack + frame.ev + wabi.InputEvent.kind] = a0:32
											goto .tm_push

										when w32.WM_SETCURSOR then
											// Preserve active cached HCURSOR when pointer is over HTCLIENT
											a0 = lp
											a0 &= 0xFFFF
											if a0 == w32.HTCLIENT then
												a0 = mem64[csd + Win32CsdState.hcursor]
												if a0 ~= 0 then
													a1 = mem64[csd + Win32CsdState.procs]
													if a1 ~= 0 then
														t0 = mem64[a1 + w32.Win32CsdProcs.set_cursor]
														if t0 ~= 0 then
															invoke_ind @t0 // advise:contract cb_w32_1
														end
													end
												end
											end

										when w32.WM_SETTINGCHANGE then
											a0 = wabi.EV_APPEARANCE
											mem32[stack + frame.ev + wabi.InputEvent.kind] = a0:32
											goto .tm_push

										when w32.WM_LBUTTONDOWN, w32.WM_LBUTTONUP, w32.WM_MBUTTONDOWN, w32.WM_MBUTTONUP, w32.WM_RBUTTONDOWN, w32.WM_RBUTTONUP, WM_XBUTTONDOWN, WM_XBUTTONUP then
											a0 = lp
											a0:32 <<= 16
											a0:32 >>>= 16
											a1 = lp
											a1 >>= 16
											a1:32 <<= 16
											a1:32 >>>= 16
											mem32[stack + frame.ev + wabi.InputEvent.a] = a0:32
											mem32[stack + frame.ev + wabi.InputEvent.b] = a1:32
											a0 = wabi.EV_POINTER_BUTTON
											mem32[stack + frame.ev + wabi.InputEvent.kind] = a0:32
											a1 = wabi.EVF_RELEASE
											a2 = wabi.BTN_LEFT
											match t0
												when w32.WM_LBUTTONDOWN then
													a1 = wabi.EVF_PRESS
													a2 = wabi.BTN_LEFT
												when w32.WM_LBUTTONUP then
													a1 = wabi.EVF_RELEASE
													a2 = wabi.BTN_LEFT
												when w32.WM_MBUTTONDOWN then
													a1 = wabi.EVF_PRESS
													a2 = wabi.BTN_MIDDLE
												when w32.WM_MBUTTONUP then
													a1 = wabi.EVF_RELEASE
													a2 = wabi.BTN_MIDDLE
												when w32.WM_RBUTTONDOWN then
													a1 = wabi.EVF_PRESS
													a2 = wabi.BTN_RIGHT
												when w32.WM_RBUTTONUP then
													a1 = wabi.EVF_RELEASE
													a2 = wabi.BTN_RIGHT
												when WM_XBUTTONDOWN, WM_XBUTTONUP then
													if t0:32 == WM_XBUTTONDOWN then
														a1 = wabi.EVF_PRESS
													else
														a1 = wabi.EVF_RELEASE
													end
													t1 = wp
													t1 >>= 16
													t1 &= 0xFFFF
													if t1 == 1 then
														a2 = wabi.BTN_BACK
													else
														a2 = wabi.BTN_FORWARD
													end
											end
											mem32[stack + frame.ev + wabi.InputEvent.flags] = a1:32
											mem32[stack + frame.ev + wabi.InputEvent.c] = a2:32
											a0:32 = mem32[csd + Win32CsdState.key_mods]
											mem32[stack + frame.ev + wabi.InputEvent.d] = a0:32
											goto .tm_push

										when w32.WM_MOUSEWHEEL, w32.WM_MOUSEHWHEEL then
											// Pass signed 16-bit GET_WHEEL_DELTA_WPARAM directly (120 = 1 detent, +down/+right)
											t1 = wp
											t1 >>= 16
											t1:32 <<= 16
											t1:32 >>>= 16
											if t1 ~= 0 then
												if t0:32 == w32.WM_MOUSEWHEEL then
													t1 = -t1
												end
												a0 = wabi.EV_POINTER_AXIS
												mem32[stack + frame.ev + wabi.InputEvent.kind] = a0:32
												if t0:32 == w32.WM_MOUSEWHEEL then
													mem32[stack + frame.ev + wabi.InputEvent.a] = t1:32
												else
													mem32[stack + frame.ev + wabi.InputEvent.b] = t1:32
												end
												a0:32 = mem32[csd + Win32CsdState.key_mods]
												mem32[stack + frame.ev + wabi.InputEvent.d] = a0:32
												goto .tm_push
											end

										when w32.WM_SETFOCUS, w32.WM_KILLFOCUS then
											a1:32 = mem32[csd + Win32CsdState.state]
											if t0:32 == w32.WM_SETFOCUS then
												a1:32 |= wabi.WIN_STATE_FOCUSED
												t1 = 1
											else
												movi @a0, 0xffffffff ^ wabi.WIN_STATE_FOCUSED
												a1:32 &= a0:32
												a0 = 0
												mem32[csd + Win32CsdState.key_mods] = a0:32
												t1 = 0
											end
											mem32[csd + Win32CsdState.state] = a1:32
											a0 = wabi.EV_FOCUS
											mem32[stack + frame.ev + wabi.InputEvent.kind] = a0:32
											mem32[stack + frame.ev + wabi.InputEvent.flags] = t1:32
											goto .tm_push

										when w32.WM_SIZE then
											t0 = lp
											t0 &= 0xFFFF
											t1 = lp
											t1 >>= 16
											t1 &= 0xFFFF
											if t0:32 >u 0 then
												if t1:32 >u 0 then
													mem32[csd + Win32CsdState.width] = t0:32
													mem32[csd + Win32CsdState.height] = t1:32
													a0 = wabi.EV_RESIZE
													mem32[stack + frame.ev + wabi.InputEvent.kind] = a0:32
													mem32[stack + frame.ev + wabi.InputEvent.a] = t0:32
													mem32[stack + frame.ev + wabi.InputEvent.b] = t1:32
													a0:32 = mem32[csd + Win32CsdState.backing_scale_q8]
													if a0:32 == 0 then
														a0 = wabi.WIN_SCALE_1X
													end
													mem32[stack + frame.ev + wabi.InputEvent.c] = a0:32
													goto .tm_push
												end
											end

										when WM_DPICHANGED then
											t0 = wp
											t0 &= 0xFFFF
											if t0:32 >=u 48 then
												if t0:32 <=u 960 then
													a0 := t0
													invoke dpi_to_scale_q8
													t0 := r0
													mem32[csd + Win32CsdState.backing_scale_q8] = t0:32
													if lp ~= 0 then
														a0 = csd
														a1 = lp
														invoke apply_dpi_rect
													end
													a0 = wabi.EV_RESIZE
													mem32[stack + frame.ev + wabi.InputEvent.kind] = a0:32
													a1:32 = mem32[csd + Win32CsdState.width]
													mem32[stack + frame.ev + wabi.InputEvent.a] = a1:32
													a1:32 = mem32[csd + Win32CsdState.height]
													mem32[stack + frame.ev + wabi.InputEvent.b] = a1:32
													a1:32 = mem32[csd + Win32CsdState.backing_scale_q8]
													mem32[stack + frame.ev + wabi.InputEvent.c] = a1:32
													goto .tm_push
												end
											end

										when w32.WM_CLOSE, w32.WM_QUIT then
											a1:32 = mem32[csd + Win32CsdState.state]
											t1:32 = a1:32
											t1:32 &= wabi.WIN_STATE_CLOSE_REQUESTED
											if t1:32 == 0 then
												a1:32 |= wabi.WIN_STATE_CLOSE_REQUESTED
												mem32[csd + Win32CsdState.state] = a1:32
												a0 = wabi.EV_CLOSE
												mem32[stack + frame.ev + wabi.InputEvent.kind] = a0:32
												goto .tm_push
											end
									end
									goto .tm_done
									.tm_push:
									a0 = evq
									addr_stack @a1, frame.ev
									invoke evq_push
									.tm_done:
								end
								ret
							end

						// wnd_proc(arg0=HWND, arg1=UINT msg, arg2=WPARAM, arg3=LPARAM) -> LRESULT
						wnd_proc:
							if_arch x86_64
								frame save rbx, rsi, rdi, r12, r13, outargs 32, align 16
									mov rbx, rcx                    // hwnd
									mov esi, edx                    // msg
									mov rdi, r8                     // wparam
									mov r12, r9                     // lparam
									cmp esi, w32.WM_NCCREATE
									jne .wp_other_x64
									test r12, r12
									jz .wp_nccreate_ok_x64
									mov rax, [r12 + 0]              // csd = CREATESTRUCTA.lpCreateParams
									test rax, rax
									jz .wp_nccreate_ok_x64
									mov [rax + Win32CsdState.hwnd], rbx
									mov r13, [rax + Win32CsdState.ext_procs]
									test r13, r13
									jz .wp_nccreate_ok_x64
									mov r10, [r13 + Win32CsdExtProcs.set_window_long_ptr_a]
									test r10, r10
									jz .wp_nccreate_def_x64
									mov rcx, rbx
									mov rdx, w32.GWLP_USERDATA
									mov r8, rax
									call r10                        // advise:contract cb_w32_3
								.wp_nccreate_def_x64:
									mov r10, [r13 + Win32CsdExtProcs.def_window_proc_a]
									test r10, r10
									jz .wp_nccreate_ok_x64
									mov rcx, rbx
									mov edx, esi
									mov r8, rdi
									mov r9, r12
									call r10                        // advise:contract cb_w32_4
									jmp .wp_done_x64
								.wp_nccreate_ok_x64:
									mov eax, 1                      // TRUE so CreateWindowExA succeeds
									jmp .wp_done_x64
								.wp_other_x64:
									xor eax, eax
									cmp esi, w32.WM_NCHITTEST
									jne .wp_done_x64
									mov eax, w32.HTCLIENT
								.wp_done_x64:
								end
								ret
							elseif_arch aarch64
								frame save x30, x19, x20, x21, x22, x23, align 16
									mov x19, x0                     // hwnd
									mov w20, w1                     // msg
									mov x21, x2                     // wparam
									mov x22, x3                     // lparam
									cmp w20, w32.WM_NCCREATE
									b.ne .wp_other_a64
									cbz x22, .wp_nccreate_ok_a64
									ldr x9, [x22, 0]                // csd = CREATESTRUCTA.lpCreateParams
									cbz x9, .wp_nccreate_ok_a64
									str x19, [x9, Win32CsdState.hwnd]
									ldr x23, [x9, Win32CsdState.ext_procs]
									cbz x23, .wp_nccreate_ok_a64
									ldr x10, [x23, Win32CsdExtProcs.set_window_long_ptr_a]
									cbz x10, .wp_nccreate_def_a64
									mov x0, x19
									mov x1, w32.GWLP_USERDATA
									mov x2, x9
									blr x10                         // advise:contract cb_w32_3
								.wp_nccreate_def_a64:
									ldr x10, [x23, Win32CsdExtProcs.def_window_proc_a]
									cbz x10, .wp_nccreate_ok_a64
									mov x0, x19
									mov w1, w20
									mov x2, x21
									mov x3, x22
									blr x10                         // advise:contract cb_w32_4
									b .wp_done_a64
								.wp_nccreate_ok_a64:
									mov x0, 1                       // TRUE so CreateWindowExA succeeds
									b .wp_done_a64
								.wp_other_a64:
									mov x0, 0
									cmp w20, w32.WM_NCHITTEST
									b.ne .wp_done_a64
									mov x0, w32.HTCLIENT
								.wp_done_a64:
								end
								ret
							end

							// wnd_proc_msg(arg0=Win32CsdState*, arg1=UINT msg, arg2=WPARAM, arg3=LPARAM) -> ret0=LRESULT
							// Handles direct Win32 WndProc messages once the host resolves csd via GWLP_USERDATA.
							// Handles WM_NCHITTEST, WM_NCCALCSIZE (returns 0 -> full-client CSD), WM_DPICHANGED, WM_SIZE,
							// WM_CLOSE (emits EV_CLOSE without auto-destroy), and WM_SETCURSOR (cached client HCURSOR);
							// delegates unhandled messages (WM_WINDOWPOSCHANGED, WM_SYSCOMMAND, WM_PAINT, etc.) to DefWindowProcA.
						wnd_proc_msg:
							do
								let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
								let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
								let csd @ abi.s0, msg @ abi.s1, wp @ abi.s2, lp @ abi.s3
								frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(ev: wabi.InputEvent), outargs 32, align 16
									csd := a0
									msg := a1
									wp := a2
									lp := a3
									if msg:32 == w32.WM_NCHITTEST then
										r0 = w32.HTCLIENT
										goto .wpm_done
									end
									if msg:32 == w32.WM_NCCALCSIZE then
										r0 = 0
										goto .wpm_done
									end
									if csd == 0 then
										r0 = 0
										goto .wpm_done
									end
									if msg:32 == WM_DPICHANGED then
										t0 = wp
										t0 &= 0xFFFF
										if t0:32 >=u 48 then
											if t0:32 <=u 960 then
												a0 := t0
												invoke dpi_to_scale_q8
												mem32[csd + Win32CsdState.backing_scale_q8] = r0:32
												if lp ~= 0 then
													a0 := csd
													a1 := lp
													invoke apply_dpi_rect
												end
												t1 = mem64[csd + Win32CsdState.queue_ptr]
												if t1 ~= 0 then
													a0 = wabi.EV_RESIZE
													mem32[stack + frame.ev + wabi.InputEvent.kind] = a0:32
													a0 = 0
													mem32[stack + frame.ev + wabi.InputEvent.flags] = a0:32
													a0:32 = mem32[csd + Win32CsdState.width]
													mem32[stack + frame.ev + wabi.InputEvent.a] = a0:32
													a0:32 = mem32[csd + Win32CsdState.height]
													mem32[stack + frame.ev + wabi.InputEvent.b] = a0:32
													a0:32 = mem32[csd + Win32CsdState.backing_scale_q8]
													mem32[stack + frame.ev + wabi.InputEvent.c] = a0:32
													a0 = 0
													mem32[stack + frame.ev + wabi.InputEvent.d] = a0:32
													mem64[stack + frame.ev + wabi.InputEvent.time_ms] = a0
													a0 := t1
													addr_stack @a1, frame.ev
													invoke evq_push
												end
											end
										end
										r0 = 0
										goto .wpm_done
									end
									if msg:32 == w32.WM_SIZE then
										t0 = lp
										t0 &= 0xFFFF
										t1 = lp
										t1 >>= 16
										t1 &= 0xFFFF
										if t0:32 >u 0 then
											if t1:32 >u 0 then
												a0:32 = mem32[csd + Win32CsdState.width]
												a1:32 = mem32[csd + Win32CsdState.height]
												if t0:32 ~= a0:32 then
													goto .wpm_size_chg
												end
												if t1:32 == a1:32 then
													r0 = 0
													goto .wpm_done
												end
												.wpm_size_chg:
												mem32[csd + Win32CsdState.width] = t0:32
												mem32[csd + Win32CsdState.height] = t1:32
												a0 = mem64[csd + Win32CsdState.queue_ptr]
												if a0 ~= 0 then
													a1 = wabi.EV_RESIZE
													mem32[stack + frame.ev + wabi.InputEvent.kind] = a1:32
													a1 = 0
													mem32[stack + frame.ev + wabi.InputEvent.flags] = a1:32
													mem32[stack + frame.ev + wabi.InputEvent.a] = t0:32
													mem32[stack + frame.ev + wabi.InputEvent.b] = t1:32
													a1:32 = mem32[csd + Win32CsdState.backing_scale_q8]
													if a1:32 == 0 then
														a1 = wabi.WIN_SCALE_1X
													end
													mem32[stack + frame.ev + wabi.InputEvent.c] = a1:32
													a1 = 0
													mem32[stack + frame.ev + wabi.InputEvent.d] = a1:32
													mem64[stack + frame.ev + wabi.InputEvent.time_ms] = a1
													addr_stack @a1, frame.ev
													invoke evq_push
												end
											end
										end
										r0 = 0
										goto .wpm_done
									end
									if msg:32 == w32.WM_CLOSE then
										a0:32 = mem32[csd + Win32CsdState.state]
										t0:32 = a0:32
										t0:32 &= wabi.WIN_STATE_CLOSE_REQUESTED
										if t0:32 == 0 then
											a0:32 |= wabi.WIN_STATE_CLOSE_REQUESTED
											mem32[csd + Win32CsdState.state] = a0:32
											a0 = mem64[csd + Win32CsdState.queue_ptr]
											if a0 ~= 0 then
												a1 = wabi.EV_CLOSE
												mem32[stack + frame.ev + wabi.InputEvent.kind] = a1:32
												a1 = 0
												mem32[stack + frame.ev + wabi.InputEvent.flags] = a1:32
												mem32[stack + frame.ev + wabi.InputEvent.a] = a1:32
												mem32[stack + frame.ev + wabi.InputEvent.b] = a1:32
												mem32[stack + frame.ev + wabi.InputEvent.c] = a1:32
												mem32[stack + frame.ev + wabi.InputEvent.d] = a1:32
												mem64[stack + frame.ev + wabi.InputEvent.time_ms] = a1
												addr_stack @a1, frame.ev
												invoke evq_push
											end
										end
										r0 = 0
										goto .wpm_done
									end
									if msg:32 == w32.WM_SETCURSOR then
										t0 = lp
										t0 &= 0xFFFF
										if t0 == w32.HTCLIENT then
											a0 = mem64[csd + Win32CsdState.hcursor]
											if a0 ~= 0 then
												a1 = mem64[csd + Win32CsdState.procs]
												if a1 ~= 0 then
													t1 = mem64[a1 + w32.Win32CsdProcs.set_cursor]
													if t1 ~= 0 then
														invoke_ind @t1 // advise:contract cb_w32_1
														r0 = 1
														goto .wpm_done
													end
												end
											end
										end
									end
									if msg:32 == w32.WM_KILLFOCUS then
										a0 = 0
										mem32[csd + Win32CsdState.key_mods] = a0:32
									end
									t0 = mem64[csd + Win32CsdState.hwnd]
									if t0 ~= 0 then
										t1 = mem64[csd + Win32CsdState.ext_procs]
										if t1 ~= 0 then
											t1 = mem64[t1 + Win32CsdExtProcs.def_window_proc_a]
											if t1 ~= 0 then
												a0 := t0
												a1 := msg
												a2 := wp
												a3 := lp
												invoke_ind @t1 // advise:contract cb_w32_4
												goto .wpm_done
											end
										end
									end
									r0 = 0
									.wpm_done:
								end
								ret
							end

						// open(arg0=Win32CsdState*, arg1=const WinConfig*, arg2=WinEventQueue*) -> ret0=blur_active (0|1) or negative err
						// Enables PerMonitorV2 DPI awareness, auto-creates HWND when hwnd == 0 and create_window_ex_a is provided,
						// queries GetDpiForWindow -> backing_scale_q8, and enables DWM CSD + blur.
						open:
							if_arch x86_64
								frame save rbx, rsi, rdi, r12, r13, locals(wc: w32.WndClassExA), outargs 96, align 16
									mov rbx, rcx                    // csd
									mov rsi, rdx                    // cfg
									mov r12, r8                     // queue
									mov rax, wabi.WIN_EINVAL
									test rbx, rbx
									jz .wo_done_x64
									test rsi, rsi
									jz .wo_done_x64
									mov rdi, [rbx + Win32CsdState.procs]
									test rdi, rdi
									jz .wo_done_x64
									mov [rbx + Win32CsdState.queue_ptr], r12
									mov eax, [rsi + wabi.WinConfig.flags]
									mov [rbx + Win32CsdState.cfg_flags], eax
									mov eax, [rsi + wabi.WinConfig.backdrop]
									mov [rbx + Win32CsdState.backdrop], eax
									mov eax, [rsi + wabi.WinConfig.width]
									test eax, eax
									jz .wo_init_s_x64
									mov ecx, [rsi + wabi.WinConfig.height]
									test ecx, ecx
									jz .wo_init_s_x64
									mov [rbx + Win32CsdState.width], eax
									mov [rbx + Win32CsdState.height], ecx
								.wo_init_s_x64:
									mov dword [rbx + Win32CsdState.backing_scale_q8], wabi.WIN_SCALE_1X
									mov dword [rbx + Win32CsdState.cursor_mode], 0
									mov dword [rbx + Win32CsdState.high_surrogate], 0

									// Optional PerMonitorV2 DPI awareness
									mov r13, [rbx + Win32CsdState.ext_procs]
									test r13, r13
									jz .wo_chk_hwnd_x64
									mov rax, [r13 + Win32CsdExtProcs.set_dpi_awareness_ctx]
									test rax, rax
									jz .wo_chk_hwnd_x64
									mov rcx, DPI_AWARENESS_CONTEXT_PM_V2
									call rax                        // advise:contract cb_w32_1

								.wo_chk_hwnd_x64:
									mov qword [rbx + Win32CsdState.custom_hcursor], 0
									mov dword [rbx + Win32CsdState.tracking_leave], 0
									mov dword [rbx + Win32CsdState.key_mods], 0
									cmp qword [rbx + Win32CsdState.hwnd], 0
									jne .wo_dpi_x64
									// Auto-create HWND if procs.create_window_ex_a != 0
									cmp qword [rdi + w32.Win32CsdProcs.create_window_ex_a], 0
									je .wo_dpi_x64
									test r13, r13
									jz .wo_cw_x64
									cmp qword [rbx + Win32CsdState.hinst], 0
									jne .wo_reg_x64
									mov rax, [r13 + Win32CsdExtProcs.get_module_handle_a]
									test rax, rax
									jz .wo_reg_x64
									xor ecx, ecx
									call rax                        // advise:contract cb_w32_1
									mov [rbx + Win32CsdState.hinst], rax
								.wo_reg_x64:
									mov rax, [r13 + Win32CsdExtProcs.register_class_ex_a]
									test rax, rax
									jz .wo_cw_x64
									// Zero WndClassExA (80B) & populate
									xor ecx, ecx
								.wo_zwc_x64:
									mov qword [rsp + frame.wc + rcx], 0
									add ecx, 8
									cmp ecx, w32.WndClassExA.SIZE
									jb .wo_zwc_x64
									mov dword [rsp + frame.wc + w32.WndClassExA.cb_size], w32.WndClassExA.SIZE
									mov dword [rsp + frame.wc + w32.WndClassExA.style], w32.CS_HREDRAW | w32.CS_VREDRAW
									lea rcx, [rel wnd_proc]
									mov rdx, [rbx + Win32CsdState.toolkit_procs]
									test rdx, rdx
									jz .wo_wp_ok_x64
									mov rdx, [rdx + Win32CsdToolkitProcs.wnd_proc]
									test rdx, rdx
									jz .wo_wp_ok_x64
									mov rcx, rdx
								.wo_wp_ok_x64:
									mov [rsp + frame.wc + w32.WndClassExA.lpfn_wnd_proc], rcx
									mov rcx, [rbx + Win32CsdState.hinst]
									mov [rsp + frame.wc + w32.WndClassExA.h_instance], rcx
									lea rcx, [rel wcsd_cls_name]
									mov [rsp + frame.wc + w32.WndClassExA.lpsz_class_name], rcx
									lea rcx, [rsp + frame.wc]
									call rax                        // advise:contract cb_w32_1
								.wo_cw_x64:
									// CreateWindowExA(0, cls, title, style, CW_USEDEFAULT, CW_USEDEFAULT, w, h, 0, 0, hinst, csd)
									xor ecx, ecx
									lea rdx, [rel wcsd_cls_name]
									mov r8, [rsi + wabi.WinConfig.title_utf8_z]
									test r8, r8
									jnz .wo_t_ok_x64
									lea r8, [rel wcsd_def_title]
								.wo_t_ok_x64:
									mov r9d, w32.WS_OVERLAPPEDWINDOW | w32.WS_VISIBLE
									test dword [rsi + wabi.WinConfig.flags], wabi.WIN_CFG_HIDDEN
									jz .wo_vis_ok_x64
									mov r9d, w32.WS_OVERLAPPEDWINDOW
								.wo_vis_ok_x64:
									mov eax, w32.CW_USEDEFAULT
									mov [rsp + 32], rax
									mov [rsp + 40], rax
									mov eax, [rsi + wabi.WinConfig.width]
									mov [rsp + 48], rax
									mov eax, [rsi + wabi.WinConfig.height]
									mov [rsp + 56], rax
									mov qword [rsp + 64], 0
									mov qword [rsp + 72], 0
									mov rax, [rbx + Win32CsdState.hinst]
									mov [rsp + 80], rax
									mov [rsp + 88], rbx
									mov rax, [rdi + w32.Win32CsdProcs.create_window_ex_a]
									call rax                        // advise:contract cb_w32_4
									mov [rbx + Win32CsdState.hwnd], rax
									test rax, rax
									jnz .wo_dpi_x64
									mov rax, wabi.WIN_EIO
									jmp .wo_done_x64

								.wo_dpi_x64:
									mov r12d, 96                    // default DPI = 96 (1.0x)
									cmp qword [rbx + Win32CsdState.hwnd], 0
									je .wo_lsize_x64
									test r13, r13
									jz .wo_lsize_x64
									mov rax, [r13 + Win32CsdExtProcs.get_dpi_for_window]
									test rax, rax
									jz .wo_lsize_x64
									mov rcx, [rbx + Win32CsdState.hwnd]
									call rax                        // advise:contract cb_w32_1
									cmp eax, 48
									jb .wo_lsize_x64
									cmp eax, 960
									ja .wo_lsize_x64
									mov r12d, eax
									mov ecx, eax
									call dpi_to_scale_q8
									mov [rbx + Win32CsdState.backing_scale_q8], eax

								.wo_lsize_x64:
									// With WIN_CFG_LOGICAL_SIZE, scale point width/height to physical client pixels
									// at the window's actual DPI. Full-client CSD uses client size directly (no NC frame inflation).
									test dword [rsi + wabi.WinConfig.flags], wabi.WIN_CFG_LOGICAL_SIZE
									jz .wo_dwm_x64
									mov eax, [rsi + wabi.WinConfig.width]
									test eax, eax
									jz .wo_dwm_x64
									mov ecx, [rsi + wabi.WinConfig.height]
									test ecx, ecx
									jz .wo_dwm_x64
									imul rax, r12
									add rax, 48
									xor edx, edx
									mov r8d, 96
									div r8
									test eax, eax
									jnz .wo_pw_ok_x64
									mov eax, 1
								.wo_pw_ok_x64:
									mov [rbx + Win32CsdState.width], eax
									mov eax, [rsi + wabi.WinConfig.height]
									imul rax, r12
									add rax, 48
									xor edx, edx
									mov r8d, 96
									div r8
									test eax, eax
									jnz .wo_ph_ok_x64
									mov eax, 1
								.wo_ph_ok_x64:
									mov [rbx + Win32CsdState.height], eax

									cmp qword [rbx + Win32CsdState.hwnd], 0
									je .wo_dwm_x64
									test r13, r13
									jz .wo_dwm_x64
									mov rax, [r13 + Win32CsdExtProcs.set_window_pos]
									test rax, rax
									jz .wo_dwm_x64
									mov ecx, [rbx + Win32CsdState.width]
									mov edx, [rbx + Win32CsdState.height]
									cmp ecx, [rsi + wabi.WinConfig.width]
									jne .wo_swp_go_x64
									cmp edx, [rsi + wabi.WinConfig.height]
									je .wo_dwm_x64
								.wo_swp_go_x64:
									mov [rsp + 32], rcx             // cx = phys_w
									mov [rsp + 40], rdx             // cy = phys_h
									mov qword [rsp + 48], 0x0016    // SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE
									mov rcx, [rbx + Win32CsdState.hwnd]
									xor edx, edx
									xor r8d, r8d
									xor r9d, r9d
									call rax                        // advise:contract cb_w32_4

								.wo_dwm_x64:
									mov rcx, rbx
									mov edx, [rsi + wabi.WinConfig.flags]
									mov r8d, [rsi + wabi.WinConfig.backdrop]
									call enable_dwm
								.wo_done_x64:
								end
								ret
							elseif_arch aarch64
								frame save x30, x19, x20, x21, x22, x23, locals(wc: w32.WndClassExA), outargs 32, align 16
									mov x19, x0                     // csd
									mov x20, x1                     // cfg
									mov x22, x2                     // queue
									mov x0, wabi.WIN_EINVAL
									cbz x19, .wo_done_a64
									cbz x20, .wo_done_a64
									ldr x21, [x19, Win32CsdState.procs]
									cbz x21, .wo_done_a64
									str x22, [x19, Win32CsdState.queue_ptr]
									ldr w9, [x20, wabi.WinConfig.flags]
									str w9, [x19, Win32CsdState.cfg_flags]
									ldr w9, [x20, wabi.WinConfig.backdrop]
									str w9, [x19, Win32CsdState.backdrop]
									ldr w9, [x20, wabi.WinConfig.width]
									cbz w9, .wo_init_s_a64
									ldr w10, [x20, wabi.WinConfig.height]
									cbz w10, .wo_init_s_a64
									str w9, [x19, Win32CsdState.width]
									str w10, [x19, Win32CsdState.height]
								.wo_init_s_a64:
									mov w9, wabi.WIN_SCALE_1X
									str w9, [x19, Win32CsdState.backing_scale_q8]
									str wzr, [x19, Win32CsdState.cursor_mode]
									str wzr, [x19, Win32CsdState.high_surrogate]

									ldr x23, [x19, Win32CsdState.ext_procs]
									cbz x23, .wo_chk_hwnd_a64
									ldr x9, [x23, Win32CsdExtProcs.set_dpi_awareness_ctx]
									cbz x9, .wo_chk_hwnd_a64
									mov x0, DPI_AWARENESS_CONTEXT_PM_V2
									blr x9                          // advise:contract cb_w32_1

								.wo_chk_hwnd_a64:
									str xzr, [x19, Win32CsdState.custom_hcursor]
									str wzr, [x19, Win32CsdState.tracking_leave]
									str wzr, [x19, Win32CsdState.key_mods]
									ldr x9, [x19, Win32CsdState.hwnd]
									cbnz x9, .wo_dpi_a64
									ldr x9, [x21, w32.Win32CsdProcs.create_window_ex_a]
									cbz x9, .wo_dpi_a64
									cbz x23, .wo_cw_a64
									ldr x9, [x19, Win32CsdState.hinst]
									cbnz x9, .wo_reg_a64
									ldr x9, [x23, Win32CsdExtProcs.get_module_handle_a]
									cbz x9, .wo_reg_a64
									mov x0, 0
									blr x9                          // advise:contract cb_w32_1
									str x0, [x19, Win32CsdState.hinst]
								.wo_reg_a64:
									ldr x9, [x23, Win32CsdExtProcs.register_class_ex_a]
									cbz x9, .wo_cw_a64
									add x10, sp, frame.wc
									mov x11, w32.WndClassExA.SIZE
								.wo_zwc_a64:
									str xzr, [x10], 8
									subs x11, x11, 8
									b.ne .wo_zwc_a64
									mov w10, w32.WndClassExA.SIZE
									str w10, [sp, frame.wc + w32.WndClassExA.cb_size]
									mov w10, w32.CS_HREDRAW | w32.CS_VREDRAW
									str w10, [sp, frame.wc + w32.WndClassExA.style]
									adr x10, wnd_proc
									ldr x11, [x19, Win32CsdState.toolkit_procs]
									cbz x11, .wo_wp_ok_a64
									ldr x11, [x11, Win32CsdToolkitProcs.wnd_proc]
									cbz x11, .wo_wp_ok_a64
									mov x10, x11
								.wo_wp_ok_a64:
									str x10, [sp, frame.wc + w32.WndClassExA.lpfn_wnd_proc]
									ldr x10, [x19, Win32CsdState.hinst]
									str x10, [sp, frame.wc + w32.WndClassExA.h_instance]
									adr x10, wcsd_cls_name
									str x10, [sp, frame.wc + w32.WndClassExA.lpsz_class_name]
									add x0, sp, frame.wc
									blr x9                          // advise:contract cb_w32_1
								.wo_cw_a64:
									mov x0, 0
									adr x1, wcsd_cls_name
									ldr x2, [x20, wabi.WinConfig.title_utf8_z]
									cbnz x2, .wo_t_ok_a64
									adr x2, wcsd_def_title
								.wo_t_ok_a64:
									mov w3, w32.WS_OVERLAPPEDWINDOW | w32.WS_VISIBLE
									ldr w9, [x20, wabi.WinConfig.flags]
									tst w9, wabi.WIN_CFG_HIDDEN
									b.eq .wo_vis_ok_a64
									mov w3, w32.WS_OVERLAPPEDWINDOW
								.wo_vis_ok_a64:
									mov w4, w32.CW_USEDEFAULT
									mov w5, w32.CW_USEDEFAULT
									ldr w6, [x20, wabi.WinConfig.width]
									ldr w7, [x20, wabi.WinConfig.height]
									str xzr, [sp, 0]
									str xzr, [sp, 8]
									ldr x9, [x19, Win32CsdState.hinst]
									str x9, [sp, 16]
									str x19, [sp, 24]
									ldr x9, [x21, w32.Win32CsdProcs.create_window_ex_a]
									blr x9                          // advise:contract cb_w32_4
									str x0, [x19, Win32CsdState.hwnd]
									cbnz x0, .wo_dpi_a64
									mov x0, wabi.WIN_EIO
									b .wo_done_a64

								.wo_dpi_a64:
									mov w22, 96                     // default DPI = 96 (1.0x)
									ldr x0, [x19, Win32CsdState.hwnd]
									cbz x0, .wo_lsize_a64
									cbz x23, .wo_lsize_a64
									ldr x9, [x23, Win32CsdExtProcs.get_dpi_for_window]
									cbz x9, .wo_lsize_a64
									blr x9                          // advise:contract cb_w32_1
									cmp w0, 48
									b.lo .wo_lsize_a64
									cmp w0, 960
									b.hi .wo_lsize_a64
									mov w22, w0
									bl dpi_to_scale_q8
									str w0, [x19, Win32CsdState.backing_scale_q8]

								.wo_lsize_a64:
									ldr w9, [x20, wabi.WinConfig.flags]
									tst w9, wabi.WIN_CFG_LOGICAL_SIZE
									b.eq .wo_dwm_a64
									ldr w9, [x20, wabi.WinConfig.width]
									cbz w9, .wo_dwm_a64
									ldr w10, [x20, wabi.WinConfig.height]
									cbz w10, .wo_dwm_a64
									mov x11, 96
									mul x9, x9, x22
									add x9, x9, 48
									udiv x9, x9, x11
									cbnz w9, .wo_pw_ok_a64
									mov w9, 1
								.wo_pw_ok_a64:
									str w9, [x19, Win32CsdState.width]
									mul x10, x10, x22
									add x10, x10, 48
									udiv x10, x10, x11
									cbnz w10, .wo_ph_ok_a64
									mov w10, 1
								.wo_ph_ok_a64:
									str w10, [x19, Win32CsdState.height]

									ldr x0, [x19, Win32CsdState.hwnd]
									cbz x0, .wo_dwm_a64
									cbz x23, .wo_dwm_a64
									ldr x11, [x23, Win32CsdExtProcs.set_window_pos]
									cbz x11, .wo_dwm_a64
									ldr w4, [x19, Win32CsdState.width]
									ldr w5, [x19, Win32CsdState.height]
									ldr w9, [x20, wabi.WinConfig.width]
									cmp w4, w9
									b.ne .wo_swp_go_a64
									ldr w9, [x20, wabi.WinConfig.height]
									cmp w5, w9
									b.eq .wo_dwm_a64
								.wo_swp_go_a64:
									mov x1, 0
									mov w2, 0
									mov w3, 0
									mov w6, 0x0016                  // SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE
									blr x11                         // advise:contract cb_w32_4

								.wo_dwm_a64:
									mov x0, x19
									ldr w1, [x20, wabi.WinConfig.flags]
									ldr w2, [x20, wabi.WinConfig.backdrop]
									bl enable_dwm
								.wo_done_a64:
								end
								ret
							end

							// enable_dwm(arg0=Win32CsdState*, arg1=cfg_flags, arg2=backdrop) -> ret0=blur_active (0|1)
							// Applies Windows 10/11 DWM immersive dark mode, rounded corners, Mica/Acrylic system backdrop,
							// and DwmExtendFrameIntoClientArea. Soft non-fatal fallback if dwmapi.dll procs are absent or fail.
						enable_dwm:
							if_arch x86_64
								frame save rbx, rsi, rdi, r12, locals(attr_val: u32, _p0: u32, margins: w32.Margins), outargs 32, align 16
									mov rbx, rcx                            // csd
									mov r12d, edx                           // cfg_flags
									mov esi, r8d                            // backdrop
									xor eax, eax
									test rbx, rbx
									jz .dwm_done_x64
									mov rdi, [rbx + Win32CsdState.procs]
									test rdi, rdi
									jz .dwm_done_x64
									mov rax, [rbx + Win32CsdState.hwnd]
									test rax, rax
									jz .dwm_done_x64

									xor eax, eax
									mov [rbx + Win32CsdState.blur_active], eax

									// 1. Optional DWMWA_USE_IMMERSIVE_DARK_MODE (20)
									mov rax, [rdi + w32.Win32CsdProcs.dwm_set_window_attr]
									test rax, rax
									jz .dwm_margins_x64
									test r12d, wabi.WIN_CFG_DARK_MODE
									jz .dwm_round_x64
									mov dword [rsp + frame.attr_val], 1
									mov rcx, [rbx + Win32CsdState.hwnd]
									mov edx, w32.DWMWA_USE_IMMERSIVE_DARK_MODE
									lea r8, [rsp + frame.attr_val]
									mov r9d, 4
									call rax                                // advise:contract cb_w32_4

								.dwm_round_x64:
									// 2. DWMWA_WINDOW_CORNER_PREFERENCE (33) = DWMWCP_ROUND (2)
									mov dword [rsp + frame.attr_val], w32.DWMWCP_ROUND
									mov rcx, [rbx + Win32CsdState.hwnd]
									mov edx, w32.DWMWA_WINDOW_CORNER_PREFERENCE
									lea r8, [rsp + frame.attr_val]
									mov r9d, 4
									mov rax, [rdi + w32.Win32CsdProcs.dwm_set_window_attr]
									call rax                                // advise:contract cb_w32_4

									// 3. Optional DWMWA_SYSTEMBACKDROP_TYPE (38)
									test esi, esi
									jz .dwm_margins_x64
									mov eax, w32.DWMSBT_TRANSIENTWINDOW
									cmp esi, wabi.WIN_BLUR_MICA
									jne .dwm_chk_tab_x64
									mov eax, w32.DWMSBT_MAINWINDOW
									jmp .dwm_apply_bd_x64
								.dwm_chk_tab_x64:
									cmp esi, wabi.WIN_BLUR_TABBED
									jne .dwm_apply_bd_x64
									mov eax, w32.DWMSBT_TABBEDWINDOW
								.dwm_apply_bd_x64:
									mov [rsp + frame.attr_val], eax
									mov rcx, [rbx + Win32CsdState.hwnd]
									mov edx, w32.DWMWA_SYSTEMBACKDROP_TYPE
									lea r8, [rsp + frame.attr_val]
									mov r9d, 4
									mov rax, [rdi + w32.Win32CsdProcs.dwm_set_window_attr]
									call rax                                // advise:contract cb_w32_4
									test eax, eax
									js .dwm_margins_x64                     // HRESULT < 0 -> soft fallback (no blur)
									mov dword [rbx + Win32CsdState.blur_active], 1

								.dwm_margins_x64:
									// 4. DwmExtendFrameIntoClientArea: {-1,-1,-1,-1} if blur active, else {0,0,1,0}
									mov rax, [rdi + w32.Win32CsdProcs.dwm_extend_frame]
									test rax, rax
									jz .dwm_ret_x64
									cmp dword [rbx + Win32CsdState.blur_active], 0
									je .dwm_opaque_m_x64
									mov dword [rsp + frame.margins + 0], -1
									mov dword [rsp + frame.margins + 4], -1
									mov dword [rsp + frame.margins + 8], -1
									mov dword [rsp + frame.margins + 12], -1
									jmp .dwm_call_ext_x64
								.dwm_opaque_m_x64:
									mov dword [rsp + frame.margins + 0], 0
									mov dword [rsp + frame.margins + 4], 0
									mov dword [rsp + frame.margins + 8], 1
									mov dword [rsp + frame.margins + 12], 0
								.dwm_call_ext_x64:
									mov rcx, [rbx + Win32CsdState.hwnd]
									lea rdx, [rsp + frame.margins]
									call rax                                // advise:contract cb_w32_2
									test eax, eax
									jns .dwm_ret_x64
									mov dword [rbx + Win32CsdState.blur_active], 0

								.dwm_ret_x64:
									mov eax, [rbx + Win32CsdState.blur_active]
								.dwm_done_x64:
								end
								ret
							elseif_arch aarch64
								frame save x30, x19, x20, x21, x22, locals(attr_val: u32, _p0: u32, margins: w32.Margins), align 16
									mov x19, x0                             // csd
									mov w21, w1                             // cfg_flags
									mov w22, w2                             // backdrop
									mov x0, 0
									cbz x19, .dwm_done_a64
									ldr x20, [x19, Win32CsdState.procs]
									cbz x20, .dwm_done_a64
									ldr x9, [x19, Win32CsdState.hwnd]
									cbz x9, .dwm_done_a64

									str wzr, [x19, Win32CsdState.blur_active]

									ldr x9, [x20, w32.Win32CsdProcs.dwm_set_window_attr]
									cbz x9, .dwm_margins_a64
									tst w21, wabi.WIN_CFG_DARK_MODE
									b.eq .dwm_round_a64
									mov w10, 1
									str w10, [sp, frame.attr_val]
									ldr x0, [x19, Win32CsdState.hwnd]
									mov w1, w32.DWMWA_USE_IMMERSIVE_DARK_MODE
									add x2, sp, frame.attr_val
									mov w3, 4
									blr x9                                  // advise:contract cb_w32_4

								.dwm_round_a64:
									mov w10, w32.DWMWCP_ROUND
									str w10, [sp, frame.attr_val]
									ldr x0, [x19, Win32CsdState.hwnd]
									mov w1, w32.DWMWA_WINDOW_CORNER_PREFERENCE
									add x2, sp, frame.attr_val
									mov w3, 4
									ldr x9, [x20, w32.Win32CsdProcs.dwm_set_window_attr]
									blr x9                                  // advise:contract cb_w32_4

									cbz w22, .dwm_margins_a64
									mov w10, w32.DWMSBT_TRANSIENTWINDOW
									cmp w22, wabi.WIN_BLUR_MICA
									b.ne .dwm_chk_tab_a64
									mov w10, w32.DWMSBT_MAINWINDOW
									b .dwm_apply_bd_a64
								.dwm_chk_tab_a64:
									cmp w22, wabi.WIN_BLUR_TABBED
									b.ne .dwm_apply_bd_a64
									mov w10, w32.DWMSBT_TABBEDWINDOW
								.dwm_apply_bd_a64:
									str w10, [sp, frame.attr_val]
									ldr x0, [x19, Win32CsdState.hwnd]
									mov w1, w32.DWMWA_SYSTEMBACKDROP_TYPE
									add x2, sp, frame.attr_val
									mov w3, 4
									ldr x9, [x20, w32.Win32CsdProcs.dwm_set_window_attr]
									blr x9                                  // advise:contract cb_w32_4
									tbnz w0, 31, .dwm_margins_a64
									mov w10, 1
									str w10, [x19, Win32CsdState.blur_active]

								.dwm_margins_a64:
									ldr x9, [x20, w32.Win32CsdProcs.dwm_extend_frame]
									cbz x9, .dwm_ret_a64
									ldr w10, [x19, Win32CsdState.blur_active]
									cbz w10, .dwm_opaque_m_a64
									mov w10, -1
									str w10, [sp, frame.margins + 0]
									str w10, [sp, frame.margins + 4]
									str w10, [sp, frame.margins + 8]
									str w10, [sp, frame.margins + 12]
									b .dwm_call_ext_a64
								.dwm_opaque_m_a64:
									str wzr, [sp, frame.margins + 0]
									str wzr, [sp, frame.margins + 4]
									mov w10, 1
									str w10, [sp, frame.margins + 8]
									str wzr, [sp, frame.margins + 12]
								.dwm_call_ext_a64:
									ldr x0, [x19, Win32CsdState.hwnd]
									add x1, sp, frame.margins
									blr x9                                  // advise:contract cb_w32_2
									tbz w0, 31, .dwm_ret_a64
									str wzr, [x19, Win32CsdState.blur_active]

								.dwm_ret_a64:
									ldr w0, [x19, Win32CsdState.blur_active]
								.dwm_done_a64:
								end
								ret
							end

							// op(arg0=Win32CsdState*, arg1=WIN_OP_*, arg2=arg) -> ret0=WIN_OK / negative error
						op:
							if_arch x86_64
								frame save rbx, rsi, rdi, r12, r13, locals(pt: u32[4], bmi: w32.BitmapInfoHeader, ii: w32.IconInfo, bits: u64, hcol: u64, hmsk: u64), outargs 64, align 16
									mov rbx, rcx                            // csd
									mov esi, edx                            // op
									mov r12, r8                             // arg (64-bit for WARP_POINTER / CURSOR_IMAGE)
									mov rax, wabi.WIN_EINVAL
									test rbx, rbx
									jz .op_done_x64
									mov rdi, [rbx + Win32CsdState.procs]
									test rdi, rdi
									jz .op_done_x64
									mov rax, wabi.WIN_ECLOSED
									cmp qword [rbx + Win32CsdState.hwnd], 0
									je .op_done_x64

									cmp esi, wabi.WIN_OP_START_MOVE
									je .op_move_x64
									cmp esi, wabi.WIN_OP_START_RESIZE
									je .op_resize_x64
									cmp esi, wabi.WIN_OP_MINIMIZE
									je .op_min_x64
									cmp esi, wabi.WIN_OP_TOGGLE_MAX
									je .op_max_x64
									cmp esi, wabi.WIN_OP_SET_CURSOR
									je .op_cur_x64
									cmp esi, wabi.WIN_OP_TOGGLE_FULLSCREEN
									je .op_fs_x64
									cmp esi, wabi.WIN_OP_SET_CURSOR_MODE
									je .op_cmode_x64
									cmp esi, wabi.WIN_OP_WARP_POINTER
									je .op_warp_x64
									cmp esi, wabi.WIN_OP_SET_CURSOR_IMAGE
									je .op_curimg_x64
									cmp esi, wabi.WIN_OP_SET_SIZE
									je .op_setsize_x64
									cmp esi, wabi.WIN_OP_SET_CAPTURE
									je .op_cap_x64
									mov rax, wabi.WIN_EINVAL
									jmp .op_done_x64

								.op_move_x64:
									mov rax, [rdi + w32.Win32CsdProcs.release_capture]
									test rax, rax
									jz .op_move_send_x64
									call rax                                // advise:contract cb_w32_0
								.op_move_send_x64:
									mov rax, [rdi + w32.Win32CsdProcs.send_message_a]
									test rax, rax
									jz .op_unsup_x64
									mov rcx, [rbx + Win32CsdState.hwnd]
									mov edx, w32.WM_SYSCOMMAND
									mov r8d, w32.SC_MOVE | 2
									xor r9d, r9d
									call rax                                // advise:contract cb_w32_4
									xor eax, eax
									jmp .op_done_x64

								.op_resize_x64:
									// Map EDGE_* -> WMSZ_* (1..8)
									xor eax, eax
									cmp r12d, wabi.EDGE_LEFT
									jne .rs1_x64
									mov eax, w32.WMSZ_LEFT
									jmp .rs_go_x64
								.rs1_x64:
									cmp r12d, wabi.EDGE_RIGHT
									jne .rs2_x64
									mov eax, w32.WMSZ_RIGHT
									jmp .rs_go_x64
								.rs2_x64:
									cmp r12d, wabi.EDGE_TOP
									jne .rs3_x64
									mov eax, w32.WMSZ_TOP
									jmp .rs_go_x64
								.rs3_x64:
									cmp r12d, wabi.EDGE_TOP_LEFT
									jne .rs4_x64
									mov eax, w32.WMSZ_TOPLEFT
									jmp .rs_go_x64
								.rs4_x64:
									cmp r12d, wabi.EDGE_TOP_RIGHT
									jne .rs5_x64
									mov eax, w32.WMSZ_TOPRIGHT
									jmp .rs_go_x64
								.rs5_x64:
									cmp r12d, wabi.EDGE_BOTTOM
									jne .rs6_x64
									mov eax, w32.WMSZ_BOTTOM
									jmp .rs_go_x64
								.rs6_x64:
									cmp r12d, wabi.EDGE_BOTTOM_LEFT
									jne .rs7_x64
									mov eax, w32.WMSZ_BOTTOMLEFT
									jmp .rs_go_x64
								.rs7_x64:
									cmp r12d, wabi.EDGE_BOTTOM_RIGHT
									jne .op_inval_x64
									mov eax, w32.WMSZ_BOTTOMRIGHT
								.rs_go_x64:
									mov r12d, eax
									or r12d, w32.SC_SIZE
									mov rax, [rdi + w32.Win32CsdProcs.release_capture]
									test rax, rax
									jz .rs_send_x64
									call rax                                // advise:contract cb_w32_0
								.rs_send_x64:
									mov rax, [rdi + w32.Win32CsdProcs.send_message_a]
									test rax, rax
									jz .op_unsup_x64
									mov rcx, [rbx + Win32CsdState.hwnd]
									mov edx, w32.WM_SYSCOMMAND
									mov r8d, r12d
									xor r9d, r9d
									call rax                                // advise:contract cb_w32_4
									xor eax, eax
									jmp .op_done_x64

								.op_min_x64:
									mov rax, [rdi + w32.Win32CsdProcs.show_window]
									test rax, rax
									jz .op_unsup_x64
									mov rcx, [rbx + Win32CsdState.hwnd]
									mov edx, w32.SW_MINIMIZE
									call rax                                // advise:contract cb_w32_2
									xor eax, eax
									jmp .op_done_x64

								.op_max_x64:
									mov rax, [rdi + w32.Win32CsdProcs.show_window]
									test rax, rax
									jz .op_unsup_x64
									mov r12d, w32.SW_MAXIMIZE
									mov rax, [rdi + w32.Win32CsdProcs.is_zoomed]
									test rax, rax
									jz .max_call_x64
									mov rcx, [rbx + Win32CsdState.hwnd]
									call rax                                // advise:contract cb_w32_1
									test eax, eax
									jz .max_call_x64
									mov r12d, w32.SW_RESTORE
								.max_call_x64:
									mov rax, [rdi + w32.Win32CsdProcs.show_window]
									mov rcx, [rbx + Win32CsdState.hwnd]
									mov edx, r12d
									call rax                                // advise:contract cb_w32_2
									xor eax, eax
									jmp .op_done_x64

								.op_cur_x64:
									cmp r12d, wabi.CURSOR_SHAPE_COUNT
									jae .op_inval_x64
									lea r13, [rel wcsd_cursor_idc_lut]
									movzx edx, word [r13 + r12 * 2]
									mov rax, [rdi + w32.Win32CsdProcs.load_cursor_a]
									test rax, rax
									jz .op_unsup_x64
									xor ecx, ecx
									call rax                                // advise:contract cb_w32_2
									mov [rbx + Win32CsdState.hcursor], rax
									mov rcx, rax
									mov rax, [rdi + w32.Win32CsdProcs.set_cursor]
									test rax, rax
									jz .op_cur_cln_x64
									call rax                                // advise:contract cb_w32_1
								.op_cur_cln_x64:
									mov rcx, [rbx + Win32CsdState.custom_hcursor]
									mov qword [rbx + Win32CsdState.custom_hcursor], 0
									test rcx, rcx
									jz .op_ok_x64
									mov r13, [rbx + Win32CsdState.toolkit_procs]
									test r13, r13
									jz .op_ok_x64
									mov rax, [r13 + Win32CsdToolkitProcs.destroy_icon]
									test rax, rax
									jz .op_ok_x64
									call rax                                // advise:contract cb_w32_1
								.op_ok_x64:
									xor eax, eax
									jmp .op_done_x64

								.op_cap_x64:
									test r12, r12
									jz .op_cap_rel_x64
									mov r13, [rbx + Win32CsdState.toolkit_procs]
									test r13, r13
									jz .op_unsup_x64
									mov rax, [r13 + Win32CsdToolkitProcs.set_capture]
									test rax, rax
									jz .op_unsup_x64
									mov rcx, [rbx + Win32CsdState.hwnd]
									call rax                                // advise:contract cb_w32_1
									xor eax, eax
									jmp .op_done_x64
								.op_cap_rel_x64:
									mov rax, [rdi + w32.Win32CsdProcs.release_capture]
									test rax, rax
									jz .op_ok_x64
									call rax                                // advise:contract cb_w32_0
									xor eax, eax
									jmp .op_done_x64

								.op_curimg_x64:
									test r12, r12
									jnz .op_ci_set_x64
									// arg == 0: revert to IDC_ARROW and destroy owned custom_hcursor
									xor r12d, r12d
									jmp .op_cur_x64
								.op_ci_set_x64:
									cmp qword [r12 + wabi.WinCursorImage.pixels], 0
									je .op_inval_x64
									mov eax, [r12 + wabi.WinCursorImage.width]
									test eax, eax
									jz .op_inval_x64
									cmp eax, 128
									ja .op_inval_x64
									mov ecx, [r12 + wabi.WinCursorImage.height]
									test ecx, ecx
									jz .op_inval_x64
									cmp ecx, 128
									ja .op_inval_x64
									mov edx, [r12 + wabi.WinCursorImage.hot_x]
									test edx, edx
									js .op_inval_x64
									cmp edx, eax
									jae .op_inval_x64
									mov edx, [r12 + wabi.WinCursorImage.hot_y]
									test edx, edx
									js .op_inval_x64
									cmp edx, ecx
									jae .op_inval_x64
									mov r13, [rbx + Win32CsdState.toolkit_procs]
									test r13, r13
									jz .op_unsup_x64
									cmp qword [r13 + Win32CsdToolkitProcs.create_dib_section], 0
									je .op_unsup_x64
									cmp qword [r13 + Win32CsdToolkitProcs.create_bitmap], 0
									je .op_unsup_x64
									cmp qword [r13 + Win32CsdToolkitProcs.create_icon_indirect], 0
									je .op_unsup_x64
									cmp qword [r13 + Win32CsdToolkitProcs.delete_object], 0
									je .op_unsup_x64
									// Fill BitmapInfoHeader (top-down 32bpp BGRA)
									mov dword [rsp + frame.bmi + w32.BitmapInfoHeader.bi_size], w32.BitmapInfoHeader.SIZE
									mov [rsp + frame.bmi + w32.BitmapInfoHeader.bi_width], eax
									neg ecx
									mov [rsp + frame.bmi + w32.BitmapInfoHeader.bi_height], ecx
									mov word [rsp + frame.bmi + w32.BitmapInfoHeader.bi_planes], 1
									mov word [rsp + frame.bmi + w32.BitmapInfoHeader.bi_bit_count], 32
									mov dword [rsp + frame.bmi + w32.BitmapInfoHeader.bi_compression], w32.BI_RGB
									mov dword [rsp + frame.bmi + w32.BitmapInfoHeader.bi_size_image], 0
									mov dword [rsp + frame.bmi + w32.BitmapInfoHeader.bi_x_pels], 0
									mov dword [rsp + frame.bmi + w32.BitmapInfoHeader.bi_y_pels], 0
									mov dword [rsp + frame.bmi + w32.BitmapInfoHeader.bi_clr_used], 0
									mov dword [rsp + frame.bmi + w32.BitmapInfoHeader.bi_clr_important], 0
									mov qword [rsp + frame.bits], 0
									xor ecx, ecx
									lea rdx, [rsp + frame.bmi]
									xor r8d, r8d
									lea r9, [rsp + frame.bits]
									mov qword [rsp + 32], 0
									mov qword [rsp + 40], 0
									mov rax, [r13 + Win32CsdToolkitProcs.create_dib_section]
									call rax                                // advise:contract cb_w32_4
									test rax, rax
									jz .op_io_x64
									mov [rsp + frame.hcol], rax
									mov r9, [rsp + frame.bits]
									test r9, r9
									jz .op_ci_fail_col_x64
									// Copy width * height * 4 bytes into DIB bits
									mov eax, [r12 + wabi.WinCursorImage.width]
									mov ecx, [r12 + wabi.WinCursorImage.height]
									imul rax, rcx
									mov r8, [r12 + wabi.WinCursorImage.pixels]
									xor edx, edx
								.op_ci_cp_x64:
									cmp rdx, rax
									jae .op_ci_msk_x64
									mov ecx, [r8 + rdx * 4]
									mov [r9 + rdx * 4], ecx
									inc rdx
									jmp .op_ci_cp_x64
								.op_ci_msk_x64:
									mov ecx, [r12 + wabi.WinCursorImage.width]
									mov edx, [r12 + wabi.WinCursorImage.height]
									mov r8d, 1
									mov r9d, 1
									mov qword [rsp + 32], 0
									mov rax, [r13 + Win32CsdToolkitProcs.create_bitmap]
									call rax                                // advise:contract cb_w32_4
									test rax, rax
									jz .op_ci_fail_col_x64
									mov [rsp + frame.hmsk], rax
									mov dword [rsp + frame.ii + w32.IconInfo.f_icon], 0
									mov eax, [r12 + wabi.WinCursorImage.hot_x]
									mov [rsp + frame.ii + w32.IconInfo.x_hotspot], eax
									mov eax, [r12 + wabi.WinCursorImage.hot_y]
									mov [rsp + frame.ii + w32.IconInfo.y_hotspot], eax
									mov dword [rsp + frame.ii + w32.IconInfo._pad0], 0
									mov rax, [rsp + frame.hmsk]
									mov [rsp + frame.ii + w32.IconInfo.hbm_mask], rax
									mov rax, [rsp + frame.hcol]
									mov [rsp + frame.ii + w32.IconInfo.hbm_color], rax
									lea rcx, [rsp + frame.ii]
									mov rax, [r13 + Win32CsdToolkitProcs.create_icon_indirect]
									call rax                                // advise:contract cb_w32_1
									mov r12, rax                            // new HCURSOR
									mov rcx, [rsp + frame.hmsk]
									mov rax, [r13 + Win32CsdToolkitProcs.delete_object]
									call rax                                // advise:contract cb_w32_1
									mov rcx, [rsp + frame.hcol]
									mov rax, [r13 + Win32CsdToolkitProcs.delete_object]
									call rax                                // advise:contract cb_w32_1
									test r12, r12
									jz .op_io_x64
									// Destroy previous owned custom cursor, cache & apply new HCURSOR
									mov rcx, [rbx + Win32CsdState.custom_hcursor]
									mov [rbx + Win32CsdState.custom_hcursor], r12
									mov [rbx + Win32CsdState.hcursor], r12
									test rcx, rcx
									jz .op_ci_setc_x64
									mov rax, [r13 + Win32CsdToolkitProcs.destroy_icon]
									test rax, rax
									jz .op_ci_setc_x64
									call rax                                // advise:contract cb_w32_1
								.op_ci_setc_x64:
									mov rcx, r12
									mov rax, [rdi + w32.Win32CsdProcs.set_cursor]
									test rax, rax
									jz .op_ok_x64
									call rax                                // advise:contract cb_w32_1
									xor eax, eax
									jmp .op_done_x64
								.op_ci_fail_col_x64:
									mov rcx, [rsp + frame.hcol]
									mov rax, [r13 + Win32CsdToolkitProcs.delete_object]
									call rax                                // advise:contract cb_w32_1
								.op_io_x64:
									mov rax, wabi.WIN_EIO
									jmp .op_done_x64

								.op_fs_x64:
									xor dword [rbx + Win32CsdState.state], wabi.WIN_STATE_FULLSCREEN
									mov rax, [rdi + w32.Win32CsdProcs.show_window]
									test rax, rax
									jz .op_ok_x64
									mov edx, w32.SW_RESTORE
									test dword [rbx + Win32CsdState.state], wabi.WIN_STATE_FULLSCREEN
									jz .op_fs_go_x64
									mov edx, w32.SW_MAXIMIZE
								.op_fs_go_x64:
									mov rcx, [rbx + Win32CsdState.hwnd]
									call rax                                // advise:contract cb_w32_2
									xor eax, eax
									jmp .op_done_x64

								.op_cmode_x64:
									cmp r12d, wabi.CURSOR_MODE_COUNT
									jae .op_inval_x64
									mov [rbx + Win32CsdState.cursor_mode], r12d
									mov rsi, [rbx + Win32CsdState.ext_procs]
									test rsi, rsi
									jz .op_cm_fb_x64
									mov rax, [rsi + Win32CsdExtProcs.show_cursor]
									test rax, rax
									jz .op_cm_clip_x64
									mov ecx, 1
									test r12d, r12d
									jz .op_cm_sc_x64
									xor ecx, ecx
								.op_cm_sc_x64:
									call rax                                // advise:contract cb_w32_1
								.op_cm_clip_x64:
									mov rax, [rsi + Win32CsdExtProcs.clip_cursor]
									test rax, rax
									jz .op_ok_x64
									cmp r12d, wabi.CURSOR_MODE_LOCKED
									je .op_cm_lk_x64
									xor ecx, ecx
									call rax                                // advise:contract cb_w32_1
									jmp .op_ok_x64
								.op_cm_lk_x64:
									mov rax, [rsi + Win32CsdExtProcs.get_window_rect]
									test rax, rax
									jz .op_ok_x64
									mov rcx, [rbx + Win32CsdState.hwnd]
									lea rdx, [rsp + frame.pt]
									call rax                                // advise:contract cb_w32_2
									mov rax, [rsi + Win32CsdExtProcs.clip_cursor]
									lea rcx, [rsp + frame.pt]
									call rax                                // advise:contract cb_w32_1
									jmp .op_ok_x64
								.op_cm_fb_x64:
									test r12d, r12d
									jz .op_ok_x64
									mov rax, [rdi + w32.Win32CsdProcs.set_cursor]
									test rax, rax
									jz .op_ok_x64
									xor ecx, ecx
									call rax                                // advise:contract cb_w32_1
									jmp .op_ok_x64

								.op_warp_x64:
									mov rsi, [rbx + Win32CsdState.ext_procs]
									test rsi, rsi
									jz .op_unsup_x64
									cmp qword [rsi + Win32CsdExtProcs.set_cursor_pos], 0
									je .op_unsup_x64
									mov [rsp + frame.pt + 0], r12d
									sar r12, 32
									mov [rsp + frame.pt + 4], r12d
									mov rax, [rsi + Win32CsdExtProcs.client_to_screen]
									test rax, rax
									jz .op_warp_go_x64
									mov rcx, [rbx + Win32CsdState.hwnd]
									lea rdx, [rsp + frame.pt]
									call rax                                // advise:contract cb_w32_2
								.op_warp_go_x64:
									mov ecx, [rsp + frame.pt + 0]
									mov edx, [rsp + frame.pt + 4]
									mov rax, [rsi + Win32CsdExtProcs.set_cursor_pos]
									call rax                                // advise:contract cb_w32_2
									xor eax, eax
									jmp .op_done_x64

								.op_setsize_x64:
									test dword [rbx + Win32CsdState.state], wabi.WIN_STATE_MAXIMIZED | wabi.WIN_STATE_FULLSCREEN
									jnz .op_again_x64
									mov eax, r12d
									cmp eax, 64
									jb .op_inval_x64
									cmp eax, 16384
									ja .op_inval_x64
									mov rdx, r12
									shr rdx, 32
									cmp edx, 64
									jb .op_inval_x64
									cmp edx, 16384
									ja .op_inval_x64
									mov rsi, [rbx + Win32CsdState.ext_procs]
									test rsi, rsi
									jz .op_unsup_x64
									mov rax, [rsi + Win32CsdExtProcs.set_window_pos]
									test rax, rax
									jz .op_unsup_x64
									mov ecx, r12d
									mov [rsp + 32], rcx                     // cx = w
									mov [rsp + 40], rdx                     // cy = h
									mov qword [rsp + 48], 0x0016            // SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE
									mov rcx, [rbx + Win32CsdState.hwnd]
									xor edx, edx
									xor r8d, r8d
									xor r9d, r9d
									call rax                                // advise:contract cb_w32_4
									mov eax, r12d
									mov [rbx + Win32CsdState.width], eax
									mov rdx, r12
									shr rdx, 32
									mov [rbx + Win32CsdState.height], edx
									xor eax, eax
									jmp .op_done_x64

								.op_again_x64:
									mov rax, wabi.WIN_EAGAIN
									jmp .op_done_x64
								.op_inval_x64:
									mov rax, wabi.WIN_EINVAL
									jmp .op_done_x64
								.op_unsup_x64:
									mov rax, wabi.WIN_EUNSUPPORTED
								.op_done_x64:
								end
								ret
							elseif_arch aarch64
								frame save x30, x19, x20, x21, x22, x23, locals(pt: u32[4], bmi: w32.BitmapInfoHeader, ii: w32.IconInfo, bits: u64, hcol: u64, hmsk: u64), align 16
									mov x19, x0                             // csd
									mov w21, w1                             // op
									mov x22, x2                             // arg (64-bit for WARP_POINTER / CURSOR_IMAGE)
									mov x0, wabi.WIN_EINVAL
									cbz x19, .op_done_a64
									ldr x20, [x19, Win32CsdState.procs]
									cbz x20, .op_done_a64
									mov x0, wabi.WIN_ECLOSED
									ldr x9, [x19, Win32CsdState.hwnd]
									cbz x9, .op_done_a64

									cmp w21, wabi.WIN_OP_START_MOVE
									b.eq .op_move_a64
									cmp w21, wabi.WIN_OP_START_RESIZE
									b.eq .op_resize_a64
									cmp w21, wabi.WIN_OP_MINIMIZE
									b.eq .op_min_a64
									cmp w21, wabi.WIN_OP_TOGGLE_MAX
									b.eq .op_max_a64
									cmp w21, wabi.WIN_OP_SET_CURSOR
									b.eq .op_cur_a64
									cmp w21, wabi.WIN_OP_TOGGLE_FULLSCREEN
									b.eq .op_fs_a64
									cmp w21, wabi.WIN_OP_SET_CURSOR_MODE
									b.eq .op_cmode_a64
									cmp w21, wabi.WIN_OP_WARP_POINTER
									b.eq .op_warp_a64
									cmp w21, wabi.WIN_OP_SET_CURSOR_IMAGE
									b.eq .op_curimg_a64
									cmp w21, wabi.WIN_OP_SET_SIZE
									b.eq .op_setsize_a64
									cmp w21, wabi.WIN_OP_SET_CAPTURE
									b.eq .op_cap_a64
									mov x0, wabi.WIN_EINVAL
									b .op_done_a64

								.op_move_a64:
									ldr x9, [x20, w32.Win32CsdProcs.release_capture]
									cbz x9, .op_move_send_a64
									blr x9                                  // advise:contract cb_w32_0
								.op_move_send_a64:
									ldr x9, [x20, w32.Win32CsdProcs.send_message_a]
									cbz x9, .op_unsup_a64
									ldr x0, [x19, Win32CsdState.hwnd]
									mov w1, w32.WM_SYSCOMMAND
									mov w2, w32.SC_MOVE | 2
									mov x3, 0
									blr x9                                  // advise:contract cb_w32_4
									mov x0, 0
									b .op_done_a64

								.op_resize_a64:
									mov w9, 0
									cmp w22, wabi.EDGE_LEFT
									b.ne .rs1_a64
									mov w9, w32.WMSZ_LEFT
									b .rs_go_a64
								.rs1_a64:
									cmp w22, wabi.EDGE_RIGHT
									b.ne .rs2_a64
									mov w9, w32.WMSZ_RIGHT
									b .rs_go_a64
								.rs2_a64:
									cmp w22, wabi.EDGE_TOP
									b.ne .rs3_a64
									mov w9, w32.WMSZ_TOP
									b .rs_go_a64
								.rs3_a64:
									cmp w22, wabi.EDGE_TOP_LEFT
									b.ne .rs4_a64
									mov w9, w32.WMSZ_TOPLEFT
									b .rs_go_a64
								.rs4_a64:
									cmp w22, wabi.EDGE_TOP_RIGHT
									b.ne .rs5_a64
									mov w9, w32.WMSZ_TOPRIGHT
									b .rs_go_a64
								.rs5_a64:
									cmp w22, wabi.EDGE_BOTTOM
									b.ne .rs6_a64
									mov w9, w32.WMSZ_BOTTOM
									b .rs_go_a64
								.rs6_a64:
									cmp w22, wabi.EDGE_BOTTOM_LEFT
									b.ne .rs7_a64
									mov w9, w32.WMSZ_BOTTOMLEFT
									b .rs_go_a64
								.rs7_a64:
									cmp w22, wabi.EDGE_BOTTOM_RIGHT
									b.ne .op_inval_a64
									mov w9, w32.WMSZ_BOTTOMRIGHT
								.rs_go_a64:
									mov w10, w32.SC_SIZE
									orr w22, w9, w10
									ldr x9, [x20, w32.Win32CsdProcs.release_capture]
									cbz x9, .rs_send_a64
									blr x9                                  // advise:contract cb_w32_0
								.rs_send_a64:
									ldr x9, [x20, w32.Win32CsdProcs.send_message_a]
									cbz x9, .op_unsup_a64
									ldr x0, [x19, Win32CsdState.hwnd]
									mov w1, w32.WM_SYSCOMMAND
									mov w2, w22
									mov x3, 0
									blr x9                                  // advise:contract cb_w32_4
									mov x0, 0
									b .op_done_a64

								.op_min_a64:
									ldr x9, [x20, w32.Win32CsdProcs.show_window]
									cbz x9, .op_unsup_a64
									ldr x0, [x19, Win32CsdState.hwnd]
									mov w1, w32.SW_MINIMIZE
									blr x9                                  // advise:contract cb_w32_2
									mov x0, 0
									b .op_done_a64

								.op_max_a64:
									ldr x9, [x20, w32.Win32CsdProcs.show_window]
									cbz x9, .op_unsup_a64
									mov w22, w32.SW_MAXIMIZE
									ldr x9, [x20, w32.Win32CsdProcs.is_zoomed]
									cbz x9, .max_call_a64
									ldr x0, [x19, Win32CsdState.hwnd]
									blr x9                                  // advise:contract cb_w32_1
									cbz w0, .max_call_a64
									mov w22, w32.SW_RESTORE
								.max_call_a64:
									ldr x9, [x20, w32.Win32CsdProcs.show_window]
									ldr x0, [x19, Win32CsdState.hwnd]
									mov w1, w22
									blr x9                                  // advise:contract cb_w32_2
									mov x0, 0
									b .op_done_a64

								.op_cur_a64:
									cmp w22, wabi.CURSOR_SHAPE_COUNT
									b.hs .op_inval_a64
									adr x9, wcsd_cursor_idc_lut
									ldrh w1, [x9, x22, lsl 1]
									ldr x9, [x20, w32.Win32CsdProcs.load_cursor_a]
									cbz x9, .op_unsup_a64
									mov x0, 0
									blr x9                                  // advise:contract cb_w32_2
									str x0, [x19, Win32CsdState.hcursor]
									ldr x9, [x20, w32.Win32CsdProcs.set_cursor]
									cbz x9, .op_cur_cln_a64
									blr x9                                  // advise:contract cb_w32_1
								.op_cur_cln_a64:
									ldr x0, [x19, Win32CsdState.custom_hcursor]
									str xzr, [x19, Win32CsdState.custom_hcursor]
									cbz x0, .op_ok_a64
									ldr x23, [x19, Win32CsdState.toolkit_procs]
									cbz x23, .op_ok_a64
									ldr x9, [x23, Win32CsdToolkitProcs.destroy_icon]
									cbz x9, .op_ok_a64
									blr x9                                  // advise:contract cb_w32_1
								.op_ok_a64:
									mov x0, 0
									b .op_done_a64

								.op_cap_a64:
									cbz x22, .op_cap_rel_a64
									ldr x23, [x19, Win32CsdState.toolkit_procs]
									cbz x23, .op_unsup_a64
									ldr x9, [x23, Win32CsdToolkitProcs.set_capture]
									cbz x9, .op_unsup_a64
									ldr x0, [x19, Win32CsdState.hwnd]
									blr x9                                  // advise:contract cb_w32_1
									mov x0, 0
									b .op_done_a64
								.op_cap_rel_a64:
									ldr x9, [x20, w32.Win32CsdProcs.release_capture]
									cbz x9, .op_ok_a64
									blr x9                                  // advise:contract cb_w32_0
									mov x0, 0
									b .op_done_a64

								.op_curimg_a64:
									cbnz x22, .op_ci_set_a64
									mov w22, 0
									b .op_cur_a64
								.op_ci_set_a64:
									ldr x9, [x22, wabi.WinCursorImage.pixels]
									cbz x9, .op_inval_a64
									ldr w9, [x22, wabi.WinCursorImage.width]
									cbz w9, .op_inval_a64
									cmp w9, 128
									b.hi .op_inval_a64
									ldr w10, [x22, wabi.WinCursorImage.height]
									cbz w10, .op_inval_a64
									cmp w10, 128
									b.hi .op_inval_a64
									ldr w11, [x22, wabi.WinCursorImage.hot_x]
									tbnz w11, 31, .op_inval_a64
									cmp w11, w9
									b.hs .op_inval_a64
									ldr w11, [x22, wabi.WinCursorImage.hot_y]
									tbnz w11, 31, .op_inval_a64
									cmp w11, w10
									b.hs .op_inval_a64
									ldr x23, [x19, Win32CsdState.toolkit_procs]
									cbz x23, .op_unsup_a64
									ldr x11, [x23, Win32CsdToolkitProcs.create_dib_section]
									cbz x11, .op_unsup_a64
									ldr x11, [x23, Win32CsdToolkitProcs.create_bitmap]
									cbz x11, .op_unsup_a64
									ldr x11, [x23, Win32CsdToolkitProcs.create_icon_indirect]
									cbz x11, .op_unsup_a64
									ldr x11, [x23, Win32CsdToolkitProcs.delete_object]
									cbz x11, .op_unsup_a64
									mov w11, w32.BitmapInfoHeader.SIZE
									str w11, [sp, frame.bmi + w32.BitmapInfoHeader.bi_size]
									str w9, [sp, frame.bmi + w32.BitmapInfoHeader.bi_width]
									neg w11, w10
									str w11, [sp, frame.bmi + w32.BitmapInfoHeader.bi_height]
									mov w11, 1
									strh w11, [sp, frame.bmi + w32.BitmapInfoHeader.bi_planes]
									mov w11, 32
									strh w11, [sp, frame.bmi + w32.BitmapInfoHeader.bi_bit_count]
									str wzr, [sp, frame.bmi + w32.BitmapInfoHeader.bi_compression]
									str wzr, [sp, frame.bmi + w32.BitmapInfoHeader.bi_size_image]
									str wzr, [sp, frame.bmi + w32.BitmapInfoHeader.bi_x_pels]
									str wzr, [sp, frame.bmi + w32.BitmapInfoHeader.bi_y_pels]
									str wzr, [sp, frame.bmi + w32.BitmapInfoHeader.bi_clr_used]
									str wzr, [sp, frame.bmi + w32.BitmapInfoHeader.bi_clr_important]
									str xzr, [sp, frame.bits]
									mov x0, 0
									add x1, sp, frame.bmi
									mov w2, 0
									add x3, sp, frame.bits
									mov x4, 0
									mov w5, 0
									ldr x9, [x23, Win32CsdToolkitProcs.create_dib_section]
									blr x9                                  // advise:contract cb_w32_4
									cbz x0, .op_io_a64
									str x0, [sp, frame.hcol]
									ldr x10, [sp, frame.bits]
									cbz x10, .op_ci_fail_col_a64
									ldr w9, [x22, wabi.WinCursorImage.width]
									ldr w11, [x22, wabi.WinCursorImage.height]
									mul x9, x9, x11
									ldr x11, [x22, wabi.WinCursorImage.pixels]
									mov x12, 0
								.op_ci_cp_a64:
									cmp x12, x9
									b.hs .op_ci_msk_a64
									ldr w13, [x11, x12, lsl 2]
									str w13, [x10, x12, lsl 2]
									add x12, x12, 1
									b .op_ci_cp_a64
								.op_ci_msk_a64:
									ldr w0, [x22, wabi.WinCursorImage.width]
									ldr w1, [x22, wabi.WinCursorImage.height]
									mov w2, 1
									mov w3, 1
									mov x4, 0
									ldr x9, [x23, Win32CsdToolkitProcs.create_bitmap]
									blr x9                                  // advise:contract cb_w32_4
									cbz x0, .op_ci_fail_col_a64
									str x0, [sp, frame.hmsk]
									str wzr, [sp, frame.ii + w32.IconInfo.f_icon]
									ldr w9, [x22, wabi.WinCursorImage.hot_x]
									str w9, [sp, frame.ii + w32.IconInfo.x_hotspot]
									ldr w9, [x22, wabi.WinCursorImage.hot_y]
									str w9, [sp, frame.ii + w32.IconInfo.y_hotspot]
									str wzr, [sp, frame.ii + w32.IconInfo._pad0]
									ldr x9, [sp, frame.hmsk]
									str x9, [sp, frame.ii + w32.IconInfo.hbm_mask]
									ldr x9, [sp, frame.hcol]
									str x9, [sp, frame.ii + w32.IconInfo.hbm_color]
									add x0, sp, frame.ii
									ldr x9, [x23, Win32CsdToolkitProcs.create_icon_indirect]
									blr x9                                  // advise:contract cb_w32_1
									mov x22, x0                             // new HCURSOR
									ldr x0, [sp, frame.hmsk]
									ldr x9, [x23, Win32CsdToolkitProcs.delete_object]
									blr x9                                  // advise:contract cb_w32_1
									ldr x0, [sp, frame.hcol]
									ldr x9, [x23, Win32CsdToolkitProcs.delete_object]
									blr x9                                  // advise:contract cb_w32_1
									cbz x22, .op_io_a64
									ldr x0, [x19, Win32CsdState.custom_hcursor]
									str x22, [x19, Win32CsdState.custom_hcursor]
									str x22, [x19, Win32CsdState.hcursor]
									cbz x0, .op_ci_setc_a64
									ldr x9, [x23, Win32CsdToolkitProcs.destroy_icon]
									cbz x9, .op_ci_setc_a64
									blr x9                                  // advise:contract cb_w32_1
								.op_ci_setc_a64:
									mov x0, x22
									ldr x9, [x20, w32.Win32CsdProcs.set_cursor]
									cbz x9, .op_ok_a64
									blr x9                                  // advise:contract cb_w32_1
									mov x0, 0
									b .op_done_a64
								.op_ci_fail_col_a64:
									ldr x0, [sp, frame.hcol]
									ldr x9, [x23, Win32CsdToolkitProcs.delete_object]
									blr x9                                  // advise:contract cb_w32_1
								.op_io_a64:
									mov x0, wabi.WIN_EIO
									b .op_done_a64

								.op_fs_a64:
									ldr w9, [x19, Win32CsdState.state]
									eor w9, w9, wabi.WIN_STATE_FULLSCREEN
									str w9, [x19, Win32CsdState.state]
									ldr x10, [x20, w32.Win32CsdProcs.show_window]
									cbz x10, .op_ok_a64
									mov w1, w32.SW_RESTORE
									tst w9, wabi.WIN_STATE_FULLSCREEN
									b.eq .op_fs_go_a64
									mov w1, w32.SW_MAXIMIZE
								.op_fs_go_a64:
									ldr x0, [x19, Win32CsdState.hwnd]
									blr x10                                 // advise:contract cb_w32_2
									mov x0, 0
									b .op_done_a64

								.op_cmode_a64:
									cmp w22, wabi.CURSOR_MODE_COUNT
									b.hs .op_inval_a64
									str w22, [x19, Win32CsdState.cursor_mode]
									ldr x21, [x19, Win32CsdState.ext_procs]
									cbz x21, .op_cm_fb_a64
									ldr x9, [x21, Win32CsdExtProcs.show_cursor]
									cbz x9, .op_cm_clip_a64
									mov w0, 1
									cbz w22, .op_cm_sc_a64
									mov w0, 0
								.op_cm_sc_a64:
									blr x9                                  // advise:contract cb_w32_1
								.op_cm_clip_a64:
									ldr x9, [x21, Win32CsdExtProcs.clip_cursor]
									cbz x9, .op_ok_a64
									cmp w22, wabi.CURSOR_MODE_LOCKED
									b.eq .op_cm_lk_a64
									mov x0, 0
									blr x9                                  // advise:contract cb_w32_1
									b .op_ok_a64
								.op_cm_lk_a64:
									ldr x9, [x21, Win32CsdExtProcs.get_window_rect]
									cbz x9, .op_ok_a64
									ldr x0, [x19, Win32CsdState.hwnd]
									add x1, sp, frame.pt
									blr x9                                  // advise:contract cb_w32_2
									ldr x9, [x21, Win32CsdExtProcs.clip_cursor]
									add x0, sp, frame.pt
									blr x9                                  // advise:contract cb_w32_1
									b .op_ok_a64
								.op_cm_fb_a64:
									cbz w22, .op_ok_a64
									ldr x9, [x20, w32.Win32CsdProcs.set_cursor]
									cbz x9, .op_ok_a64
									mov x0, 0
									blr x9                                  // advise:contract cb_w32_1
									b .op_ok_a64

								.op_warp_a64:
									ldr x21, [x19, Win32CsdState.ext_procs]
									cbz x21, .op_unsup_a64
									ldr x9, [x21, Win32CsdExtProcs.set_cursor_pos]
									cbz x9, .op_unsup_a64
									str w22, [sp, frame.pt + 0]
									asr x10, x22, 32
									str w10, [sp, frame.pt + 4]
									ldr x9, [x21, Win32CsdExtProcs.client_to_screen]
									cbz x9, .op_warp_go_a64
									ldr x0, [x19, Win32CsdState.hwnd]
									add x1, sp, frame.pt
									blr x9                                  // advise:contract cb_w32_2
								.op_warp_go_a64:
									ldr w0, [sp, frame.pt + 0]
									ldr w1, [sp, frame.pt + 4]
									ldr x9, [x21, Win32CsdExtProcs.set_cursor_pos]
									blr x9                                  // advise:contract cb_w32_2
									mov x0, 0
									b .op_done_a64

								.op_setsize_a64:
									ldr w9, [x19, Win32CsdState.state]
									tst w9, wabi.WIN_STATE_MAXIMIZED | wabi.WIN_STATE_FULLSCREEN
									b.ne .op_again_a64
									mov w9, w22
									cmp w9, 64
									b.lo .op_inval_a64
									mov w10, 16384
									cmp w9, w10
									b.hi .op_inval_a64
									lsr x11, x22, 32
									cmp w11, 64
									b.lo .op_inval_a64
									cmp w11, w10
									b.hi .op_inval_a64
									ldr x21, [x19, Win32CsdState.ext_procs]
									cbz x21, .op_unsup_a64
									ldr x9, [x21, Win32CsdExtProcs.set_window_pos]
									cbz x9, .op_unsup_a64
									ldr x0, [x19, Win32CsdState.hwnd]
									mov x1, 0
									mov w2, 0
									mov w3, 0
									mov w4, w22
									lsr x5, x22, 32
									mov w6, 0x0016                          // SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE
									blr x9                                  // advise:contract cb_w32_4
									str w22, [x19, Win32CsdState.width]
									lsr x10, x22, 32
									str w10, [x19, Win32CsdState.height]
									mov x0, 0
									b .op_done_a64

								.op_again_a64:
									mov x0, wabi.WIN_EAGAIN
									b .op_done_a64
								.op_inval_a64:
									mov x0, wabi.WIN_EINVAL
									b .op_done_a64
								.op_unsup_a64:
									mov x0, wabi.WIN_EUNSUPPORTED
								.op_done_a64:
								end
								ret
							end

							// set_title(arg0=Win32CsdState*, arg1=title_utf8_z) -> ret0=WIN_OK / negative error
						set_title:
							if_arch x86_64
								frame save rbx, rsi, outargs 32, align 16
									mov rbx, rcx
									mov rsi, rdx
									mov rax, wabi.WIN_EINVAL
									test rbx, rbx
									jz .st_done_x64
									test rsi, rsi
									jz .st_done_x64
									mov rax, wabi.WIN_ECLOSED
									mov rcx, [rbx + Win32CsdState.hwnd]
									test rcx, rcx
									jz .st_done_x64
									mov rax, [rbx + Win32CsdState.procs]
									test rax, rax
									jz .st_unsup_x64
									mov rax, [rax + w32.Win32CsdProcs.set_window_text_a]
									test rax, rax
									jz .st_unsup_x64
									mov rdx, rsi
									call rax                                // advise:contract cb_w32_2
									xor eax, eax
									jmp .st_done_x64
								.st_unsup_x64:
									mov rax, wabi.WIN_EUNSUPPORTED
								.st_done_x64:
								end
								ret
							elseif_arch aarch64
								frame save x30, x19, x20, align 16
									mov x19, x0
									mov x20, x1
									mov x0, wabi.WIN_EINVAL
									cbz x19, .st_done_a64
									cbz x20, .st_done_a64
									mov x0, wabi.WIN_ECLOSED
									ldr x9, [x19, Win32CsdState.hwnd]
									cbz x9, .st_done_a64
									ldr x10, [x19, Win32CsdState.procs]
									cbz x10, .st_unsup_a64
									ldr x10, [x10, w32.Win32CsdProcs.set_window_text_a]
									cbz x10, .st_unsup_a64
									mov x0, x9
									mov x1, x20
									blr x10                                 // advise:contract cb_w32_2
									mov x0, 0
									b .st_done_a64
								.st_unsup_a64:
									mov x0, wabi.WIN_EUNSUPPORTED
								.st_done_a64:
								end
								ret
							end

							// present_dib(arg0=Win32CsdState*, arg1=const Surface*, arg2=const DamageRect*_or_0) -> ret0=WIN_OK / err
							// Presents top-down 0xAARRGGBB pixels via top-down 32bpp BITMAPINFOHEADER + SetDIBitsToDevice.
						present_dib:
							if_arch x86_64
								frame save rbx, rsi, rdi, r12, r13, locals(bmi: w32.BitmapInfoHeader, ydest: u32, stride_px: u32), outargs 96, align 16
									mov rbx, rcx                            // csd
									mov rsi, rdx                            // surface
									xor eax, eax
									test r8, r8
									jz .pr_yd_x64
									mov eax, [r8 + wabi.DamageRect.y]
									test eax, eax
									jns .pr_yd_x64
									xor eax, eax
								.pr_yd_x64:
									mov [rsp + frame.ydest], eax
									mov rax, wabi.WIN_EINVAL
									test rbx, rbx
									jz .pr_done_x64
									test rsi, rsi
									jz .pr_done_x64
									mov rdi, [rbx + Win32CsdState.procs]
									test rdi, rdi
									jz .pr_unsup_x64
									cmp qword [rbx + Win32CsdState.hwnd], 0
									je .pr_closed_x64
									cmp qword [rdi + w32.Win32CsdProcs.get_dc], 0
									je .pr_unsup_x64
									cmp qword [rdi + w32.Win32CsdProcs.set_di_bits_to_device], 0
									je .pr_unsup_x64

									// Validate 32bpp surface (supports arbitrary 4B-aligned stride_bytes >= w * 4)
									mov r12d, [rsi + wabi.Surface.width]
									mov r13d, [rsi + wabi.Surface.height]
									test r12d, r12d
									jz .pr_inval_x64
									test r13d, r13d
									jz .pr_inval_x64
									mov eax, r12d
									shl eax, 2
									mov ecx, [rsi + wabi.Surface.stride_bytes]
									cmp ecx, eax
									jb .pr_inval_x64
									test ecx, 3
									jnz .pr_inval_x64
									shr ecx, 2
									mov [rsp + frame.stride_px], ecx
									cmp qword [rsi + wabi.Surface.pixels], 0
									je .pr_inval_x64

									// Acquire HDC
									mov rcx, [rbx + Win32CsdState.hwnd]
									mov rax, [rdi + w32.Win32CsdProcs.get_dc]
									call rax                                // advise:contract cb_w32_1
									test rax, rax
									jz .pr_io_x64
									mov dword [rsp + frame.bmi + w32.BitmapInfoHeader.bi_size], w32.BitmapInfoHeader.SIZE
									mov ecx, [rsp + frame.stride_px]
									mov [rsp + frame.bmi + w32.BitmapInfoHeader.bi_width], ecx
									mov ecx, r13d
									neg ecx
									mov [rsp + frame.bmi + w32.BitmapInfoHeader.bi_height], ecx
									mov word [rsp + frame.bmi + w32.BitmapInfoHeader.bi_planes], 1
									mov word [rsp + frame.bmi + w32.BitmapInfoHeader.bi_bit_count], 32
									mov dword [rsp + frame.bmi + w32.BitmapInfoHeader.bi_compression], w32.BI_RGB
									mov dword [rsp + frame.bmi + w32.BitmapInfoHeader.bi_size_image], 0
									mov dword [rsp + frame.bmi + w32.BitmapInfoHeader.bi_x_pels], 0
									mov dword [rsp + frame.bmi + w32.BitmapInfoHeader.bi_y_pels], 0
									mov dword [rsp + frame.bmi + w32.BitmapInfoHeader.bi_clr_used], 0
									mov dword [rsp + frame.bmi + w32.BitmapInfoHeader.bi_clr_important], 0

									// SetDIBitsToDevice(hdc, 0, yDest, w, h, 0, 0, 0, h, pixels, &bmi, DIB_RGB_COLORS)
									mov rcx, rax                            // arg0 = hdc
									mov eax, r12d                           // w
									mov r12, rcx                            // save hdc in r12
									xor edx, edx                            // arg1 = xDest = 0
									mov r8d, [rsp + frame.ydest]            // arg2 = yDest
									mov r9d, eax                            // arg3 = w
									mov [rsp + 32], r13                     // arg4 = h
									mov qword [rsp + 40], 0                 // arg5 = xSrc
									mov qword [rsp + 48], 0                 // arg6 = ySrc
									mov qword [rsp + 56], 0                 // arg7 = startScan
									mov [rsp + 64], r13                     // arg8 = cLines = h
									mov rax, [rsi + wabi.Surface.pixels]
									mov [rsp + 72], rax                     // arg9 = lpvBits
									lea rax, [rsp + frame.bmi]
									mov [rsp + 80], rax                     // arg10 = lpbmi
									mov qword [rsp + 88], w32.DIB_RGB_COLORS // arg11 = colorUse
									mov rax, [rdi + w32.Win32CsdProcs.set_di_bits_to_device]
									call rax                                // advise:contract cb_w32_4
									// ReleaseDC(hwnd, hdc)
									mov rax, [rdi + w32.Win32CsdProcs.release_dc]
									test rax, rax
									jz .pr_ok_x64
									mov rcx, [rbx + Win32CsdState.hwnd]
									mov rdx, r12
									call rax                                // advise:contract cb_w32_2
								.pr_ok_x64:
									xor eax, eax
									jmp .pr_done_x64
								.pr_inval_x64:
									mov rax, wabi.WIN_EINVAL
									jmp .pr_done_x64
								.pr_closed_x64:
									mov rax, wabi.WIN_ECLOSED
									jmp .pr_done_x64
								.pr_unsup_x64:
									mov rax, wabi.WIN_EUNSUPPORTED
									jmp .pr_done_x64
								.pr_io_x64:
									mov rax, wabi.WIN_EIO
								.pr_done_x64:
								end
								ret
							elseif_arch aarch64
								frame save x30, x19, x20, x21, x22, x23, locals(bmi: w32.BitmapInfoHeader, ydest: u32, stride_px: u32), outargs 32, align 16
									mov x19, x0                             // csd
									mov x20, x1                             // surface
									mov w9, 0
									cbz x2, .pr_yd_a64
									ldr w9, [x2, wabi.DamageRect.y]
									tbz w9, 31, .pr_yd_a64
									mov w9, 0
								.pr_yd_a64:
									str w9, [sp, frame.ydest]
									mov x0, wabi.WIN_EINVAL
									cbz x19, .pr_done_a64
									cbz x20, .pr_done_a64
									ldr x21, [x19, Win32CsdState.procs]
									cbz x21, .pr_unsup_a64
									ldr x9, [x19, Win32CsdState.hwnd]
									cbz x9, .pr_closed_a64
									ldr x9, [x21, w32.Win32CsdProcs.get_dc]
									cbz x9, .pr_unsup_a64
									ldr x9, [x21, w32.Win32CsdProcs.set_di_bits_to_device]
									cbz x9, .pr_unsup_a64

									ldr w22, [x20, wabi.Surface.width]
									ldr w23, [x20, wabi.Surface.height]
									cbz w22, .pr_inval_a64
									cbz w23, .pr_inval_a64
									lsl w9, w22, 2
									ldr w10, [x20, wabi.Surface.stride_bytes]
									cmp w10, w9
									b.lo .pr_inval_a64
									tst w10, 3
									b.ne .pr_inval_a64
									lsr w10, w10, 2
									str w10, [sp, frame.stride_px]
									ldr x9, [x20, wabi.Surface.pixels]
									cbz x9, .pr_inval_a64

									ldr x0, [x19, Win32CsdState.hwnd]
									ldr x9, [x21, w32.Win32CsdProcs.get_dc]
									blr x9                                  // advise:contract cb_w32_1
									cbz x0, .pr_io_a64
									mov x9, x0                              // hdc

									mov w10, w32.BitmapInfoHeader.SIZE
									str w10, [sp, frame.bmi + w32.BitmapInfoHeader.bi_size]
									ldr w10, [sp, frame.stride_px]
									str w10, [sp, frame.bmi + w32.BitmapInfoHeader.bi_width]
									neg w10, w23
									str w10, [sp, frame.bmi + w32.BitmapInfoHeader.bi_height]
									mov w10, 1
									strh w10, [sp, frame.bmi + w32.BitmapInfoHeader.bi_planes]
									mov w10, 32
									strh w10, [sp, frame.bmi + w32.BitmapInfoHeader.bi_bit_count]
									str wzr, [sp, frame.bmi + w32.BitmapInfoHeader.bi_compression]
									str wzr, [sp, frame.bmi + w32.BitmapInfoHeader.bi_size_image]
									str wzr, [sp, frame.bmi + w32.BitmapInfoHeader.bi_x_pels]
									str wzr, [sp, frame.bmi + w32.BitmapInfoHeader.bi_y_pels]
									str wzr, [sp, frame.bmi + w32.BitmapInfoHeader.bi_clr_used]
									str wzr, [sp, frame.bmi + w32.BitmapInfoHeader.bi_clr_important]

									// Save hdc in x22 (width already passed in w3!)
									mov x0, x9                              // arg0 = hdc
									mov w3, w22                             // arg3 = w
									mov x22, x9                             // save hdc in x22
									mov w1, 0                               // arg1 = xDest
									ldr w2, [sp, frame.ydest]               // arg2 = yDest
									mov w4, w23                             // arg4 = h
									mov w5, 0                               // arg5 = xSrc
									mov w6, 0                               // arg6 = ySrc
									mov w7, 0                               // arg7 = startScan
									str x23, [sp, 0]                        // arg8 = cLines = h
									ldr x10, [x20, wabi.Surface.pixels]
									str x10, [sp, 8]                        // arg9 = lpvBits
									add x10, sp, frame.bmi
									str x10, [sp, 16]                       // arg10 = lpbmi
									str xzr, [sp, 24]                       // arg11 = DIB_RGB_COLORS (0)
									ldr x9, [x21, w32.Win32CsdProcs.set_di_bits_to_device]
									blr x9                                  // advise:contract cb_w32_4

									ldr x9, [x21, w32.Win32CsdProcs.release_dc]
									cbz x9, .pr_ok_a64
									ldr x0, [x19, Win32CsdState.hwnd]
									mov x1, x22
									blr x9                                  // advise:contract cb_w32_2
								.pr_ok_a64:
									mov x0, 0
									b .pr_done_a64
								.pr_inval_a64:
									mov x0, wabi.WIN_EINVAL
									b .pr_done_a64
								.pr_closed_a64:
									mov x0, wabi.WIN_ECLOSED
									b .pr_done_a64
								.pr_unsup_a64:
									mov x0, wabi.WIN_EUNSUPPORTED
									b .pr_done_a64
								.pr_io_a64:
									mov x0, wabi.WIN_EIO
								.pr_done_a64:
								end
								ret
							end

							// pump(arg0=Win32CsdState*, arg1=WinEventQueue*) -> ret0=WIN_OK / negative error
						pump:
							if_arch x86_64
								frame save rbx, rsi, rdi, r12, r13, locals(msg: w32.Msg), outargs 48, align 16
									mov rbx, rcx
									mov r13, rdx                            // evq
									mov rax, wabi.WIN_EINVAL
									test rbx, rbx
									jz .pmp_done_x64
									mov rdi, [rbx + Win32CsdState.procs]
									test rdi, rdi
									jz .pmp_unsup_x64
									cmp qword [rbx + Win32CsdState.hwnd], 0
									je .pmp_closed_x64
									cmp qword [rdi + w32.Win32CsdProcs.peek_message_a], 0
									je .pmp_unsup_x64
									test r13, r13
									jz .pmp_go_x64
									mov [rbx + Win32CsdState.queue_ptr], r13
								.pmp_go_x64:
									mov r12d, 256                           // bounded messages per pump
								.pmp_lp_x64:
									lea rcx, [rsp + frame.msg]
									xor edx, edx
									xor r8d, r8d
									xor r9d, r9d
									mov qword [rsp + 32], w32.PM_REMOVE
									mov rax, [rdi + w32.Win32CsdProcs.peek_message_a]
									call rax                                // advise:contract cb_w32_4
									test eax, eax
									jz .pmp_ok_x64
									// Translate dequeued Win32 MSG into canonical WinEventQueue
									test r13, r13
									jz .pmp_disp_x64
									mov rcx, rbx
									mov rdx, r13
									lea r8, [rsp + frame.msg]
									call translate_msg
								.pmp_disp_x64:
									mov rax, [rdi + w32.Win32CsdProcs.translate_dispatch_msg]
									test rax, rax
									jz .pmp_nx_x64
									lea rcx, [rsp + frame.msg]
									call rax                                // advise:contract cb_w32_1
								.pmp_nx_x64:
									dec r12d
									jnz .pmp_lp_x64
								.pmp_ok_x64:
									// Poll GetDpiForWindow as fallback when host does not route WndProc WM_DPICHANGED
									test r13, r13
									jz .pmp_ret_ok_x64
									mov rax, [rbx + Win32CsdState.ext_procs]
									test rax, rax
									jz .pmp_ret_ok_x64
									mov rax, [rax + Win32CsdExtProcs.get_dpi_for_window]
									test rax, rax
									jz .pmp_ret_ok_x64
									mov rcx, [rbx + Win32CsdState.hwnd]
									call rax                                // advise:contract cb_w32_1
									cmp eax, 48
									jb .pmp_ret_ok_x64
									cmp eax, 960
									ja .pmp_ret_ok_x64
									mov ecx, eax
									call dpi_to_scale_q8
									cmp eax, [rbx + Win32CsdState.backing_scale_q8]
									je .pmp_ret_ok_x64
									mov [rbx + Win32CsdState.backing_scale_q8], eax
									mov dword [rsp + frame.msg + wabi.InputEvent.kind], wabi.EV_RESIZE
									mov dword [rsp + frame.msg + wabi.InputEvent.flags], 0
									mov ecx, [rbx + Win32CsdState.width]
									mov [rsp + frame.msg + wabi.InputEvent.a], ecx
									mov ecx, [rbx + Win32CsdState.height]
									mov [rsp + frame.msg + wabi.InputEvent.b], ecx
									mov [rsp + frame.msg + wabi.InputEvent.c], eax
									mov dword [rsp + frame.msg + wabi.InputEvent.d], 0
									mov qword [rsp + frame.msg + wabi.InputEvent.time_ms], 0
									mov rcx, r13
									lea rdx, [rsp + frame.msg]
									call evq_push
								.pmp_ret_ok_x64:
									xor eax, eax
									jmp .pmp_done_x64
								.pmp_closed_x64:
									mov rax, wabi.WIN_ECLOSED
									jmp .pmp_done_x64
								.pmp_unsup_x64:
									mov rax, wabi.WIN_EUNSUPPORTED
								.pmp_done_x64:
								end
								ret
							elseif_arch aarch64
								frame save x30, x19, x20, x21, x22, locals(msg: w32.Msg), align 16
									mov x19, x0
									mov x22, x1                             // evq
									mov x0, wabi.WIN_EINVAL
									cbz x19, .pmp_done_a64
									ldr x20, [x19, Win32CsdState.procs]
									cbz x20, .pmp_unsup_a64
									ldr x9, [x19, Win32CsdState.hwnd]
									cbz x9, .pmp_closed_a64
									ldr x9, [x20, w32.Win32CsdProcs.peek_message_a]
									cbz x9, .pmp_unsup_a64
									cbz x22, .pmp_go_a64
									str x22, [x19, Win32CsdState.queue_ptr]
								.pmp_go_a64:
									mov w21, 256
								.pmp_lp_a64:
									add x0, sp, frame.msg
									mov x1, 0
									mov w2, 0
									mov w3, 0
									mov w4, w32.PM_REMOVE
									ldr x9, [x20, w32.Win32CsdProcs.peek_message_a]
									blr x9                                  // advise:contract cb_w32_4
									cbz w0, .pmp_ok_a64
									cbz x22, .pmp_disp_a64
									mov x0, x19
									mov x1, x22
									add x2, sp, frame.msg
									bl translate_msg
								.pmp_disp_a64:
									ldr x9, [x20, w32.Win32CsdProcs.translate_dispatch_msg]
									cbz x9, .pmp_nx_a64
									add x0, sp, frame.msg
									blr x9                                  // advise:contract cb_w32_1
								.pmp_nx_a64:
									subs w21, w21, 1
									b.ne .pmp_lp_a64
								.pmp_ok_a64:
									// Poll GetDpiForWindow as fallback when host does not route WndProc WM_DPICHANGED
									cbz x22, .pmp_ret_ok_a64
									ldr x9, [x19, Win32CsdState.ext_procs]
									cbz x9, .pmp_ret_ok_a64
									ldr x9, [x9, Win32CsdExtProcs.get_dpi_for_window]
									cbz x9, .pmp_ret_ok_a64
									ldr x0, [x19, Win32CsdState.hwnd]
									blr x9                                  // advise:contract cb_w32_1
									cmp w0, 48
									b.lo .pmp_ret_ok_a64
									cmp w0, 960
									b.hi .pmp_ret_ok_a64
									bl dpi_to_scale_q8
									ldr w9, [x19, Win32CsdState.backing_scale_q8]
									cmp w0, w9
									b.eq .pmp_ret_ok_a64
									str w0, [x19, Win32CsdState.backing_scale_q8]
									mov w9, wabi.EV_RESIZE
									str w9, [sp, frame.msg + wabi.InputEvent.kind]
									str wzr, [sp, frame.msg + wabi.InputEvent.flags]
									ldr w9, [x19, Win32CsdState.width]
									str w9, [sp, frame.msg + wabi.InputEvent.a]
									ldr w9, [x19, Win32CsdState.height]
									str w9, [sp, frame.msg + wabi.InputEvent.b]
									str w0, [sp, frame.msg + wabi.InputEvent.c]
									str wzr, [sp, frame.msg + wabi.InputEvent.d]
									str xzr, [sp, frame.msg + wabi.InputEvent.time_ms]
									mov x0, x22
									add x1, sp, frame.msg
									bl evq_push
								.pmp_ret_ok_a64:
									mov x0, 0
									b .pmp_done_a64
								.pmp_closed_a64:
									mov x0, wabi.WIN_ECLOSED
									b .pmp_done_a64
								.pmp_unsup_a64:
									mov x0, wabi.WIN_EUNSUPPORTED
								.pmp_done_a64:
								end
								ret
							end

							// clipboard_set(arg0=Win32CsdState*, arg1=const u8* utf8, arg2=usize len) -> ret0=WIN_OK / err
						clipboard_set:
							do
								let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
								let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
								let csd @ abi.s0, src @ abi.s1, slen @ abi.s2, ext @ abi.s3, hmem @ abi.s4
								frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, outargs 32, align 16
									csd = a0
									src = a1
									slen = a2
									if csd == 0 then
										rv = wabi.WIN_EINVAL
										goto .wcb_s_done
									end
									if slen ~= 0 then
										if src == 0 then
											rv = wabi.WIN_EINVAL
											goto .wcb_s_done
										end
									end
									t0 = mem64[csd + Win32CsdState.hwnd]
									if t0 == 0 then
										rv = wabi.WIN_ECLOSED
										goto .wcb_s_done
									end
									ext = mem64[csd + Win32CsdState.ext_procs]
									if ext == 0 then
										rv = wabi.WIN_EUNSUPPORTED
										goto .wcb_s_done
									end
									t0 = mem64[ext + Win32CsdExtProcs.open_clipboard]
									if t0 == 0 then
										rv = wabi.WIN_EUNSUPPORTED
										goto .wcb_s_done
									end
									t1 = mem64[ext + Win32CsdExtProcs.global_alloc]
									if t1 == 0 then
										rv = wabi.WIN_EUNSUPPORTED
										goto .wcb_s_done
									end
									t1 = mem64[ext + Win32CsdExtProcs.global_lock]
									if t1 == 0 then
										rv = wabi.WIN_EUNSUPPORTED
										goto .wcb_s_done
									end
									t1 = mem64[ext + Win32CsdExtProcs.set_clipboard_data]
									if t1 == 0 then
										rv = wabi.WIN_EUNSUPPORTED
										goto .wcb_s_done
									end
									a0 = mem64[csd + Win32CsdState.hwnd]
									invoke_ind @t0 // advise:contract cb_w32_1
									if rv:32 == 0 then
										rv = wabi.WIN_EIO
										goto .wcb_s_done
									end
									t0 = mem64[ext + Win32CsdExtProcs.empty_clipboard]
									if t0 ~= 0 then
										invoke_ind @t0 // advise:contract cb_w32_0
									end
									// Allocate (slen + 1) * 2 bytes for UTF-16LE NUL-terminated buffer
									a0 = GMEM_MOVEABLE
									a1 = slen
									a1 += 1
									a1 <<= 1
									t0 = mem64[ext + Win32CsdExtProcs.global_alloc]
									invoke_ind @t0 // advise:contract cb_w32_2
									hmem = rv
									if hmem == 0 then
										t0 = mem64[ext + Win32CsdExtProcs.close_clipboard]
										if t0 ~= 0 then
											invoke_ind @t0 // advise:contract cb_w32_0
										end
										rv = wabi.WIN_ENOMEM
										goto .wcb_s_done
									end
									a0 = hmem
									t0 = mem64[ext + Win32CsdExtProcs.global_lock]
									invoke_ind @t0 // advise:contract cb_w32_1
									if rv ~= 0 then
										// Convert UTF-8 bytes (ASCII + BMP) -> UTF-16LE (a2 holds locked ptr; a0 aliases rv on ARM64)
										a2 = rv
										a0 = 0
										a1 = 0
										while a0 <u slen do
											t0 = mem8[src + a0]
											if t0:32 <u 0x80 then
												mem16[a2 + a1] = t0:32
												a0 += 1
												a1 += 2
											else
												t1:32 = t0:32
												t1:32 &= 0xE0
												if t1:32 == 0xC0 then
													t1 = a0
													t1 += 1
													if t1 <u slen then
														t1 = mem8[src + t1]
														t0:32 &= 0x1F
														t0:32 <<= 6
														t1:32 &= 0x3F
														t0:32 |= t1:32
														mem16[a2 + a1] = t0:32
														a0 += 2
														a1 += 2
													else
														break
													end
												else
													t1 = 0xFFFD
													mem16[a2 + a1] = t1:32
													a0 += 1
													a1 += 2
												end
											end
										end
										t0 = 0
										mem16[a2 + a1] = t0:32
										t0 = mem64[ext + Win32CsdExtProcs.global_unlock]
										if t0 ~= 0 then
											a0 = hmem
											invoke_ind @t0 // advise:contract cb_w32_1
										end
									end
									a0 = CF_UNICODETEXT
									a1 = hmem
									t0 = mem64[ext + Win32CsdExtProcs.set_clipboard_data]
									invoke_ind @t0 // advise:contract cb_w32_2
									t0 = mem64[ext + Win32CsdExtProcs.close_clipboard]
									if t0 ~= 0 then
										invoke_ind @t0 // advise:contract cb_w32_0
									end
									rv = 0
									.wcb_s_done:
								end
								ret
							end

						// clipboard_get(arg0=Win32CsdState*, arg1=u8* dst, arg2=usize cap) -> ret0=bytes_copied / err
						clipboard_get:
							do
								let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
								let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
								let csd @ abi.s0, dst @ abi.s1, cap @ abi.s2, ext @ abi.s3, out_n @ abi.s4
								frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, outargs 32, align 16
									csd = a0
									dst = a1
									cap = a2
									out_n = 0
									if csd == 0 then
										rv = wabi.WIN_EINVAL
										goto .wcb_g_done
									end
									if cap ~= 0 then
										if dst == 0 then
											rv = wabi.WIN_EINVAL
											goto .wcb_g_done
										end
									end
									t0 = mem64[csd + Win32CsdState.hwnd]
									if t0 == 0 then
										rv = wabi.WIN_ECLOSED
										goto .wcb_g_done
									end
									ext = mem64[csd + Win32CsdState.ext_procs]
									if ext == 0 then
										rv = wabi.WIN_EUNSUPPORTED
										goto .wcb_g_done
									end
									t0 = mem64[ext + Win32CsdExtProcs.open_clipboard]
									if t0 == 0 then
										rv = wabi.WIN_EUNSUPPORTED
										goto .wcb_g_done
									end
									t1 = mem64[ext + Win32CsdExtProcs.get_clipboard_data]
									if t1 == 0 then
										rv = wabi.WIN_EUNSUPPORTED
										goto .wcb_g_done
									end
									t1 = mem64[ext + Win32CsdExtProcs.global_lock]
									if t1 == 0 then
										rv = wabi.WIN_EUNSUPPORTED
										goto .wcb_g_done
									end
									a0 = mem64[csd + Win32CsdState.hwnd]
									invoke_ind @t0 // advise:contract cb_w32_1
									if rv:32 == 0 then
										rv = 0
										goto .wcb_g_done
									end
									a0 = CF_UNICODETEXT
									t0 = mem64[ext + Win32CsdExtProcs.get_clipboard_data]
									invoke_ind @t0 // advise:contract cb_w32_1
									if rv ~= 0 then
										a0 := rv
										csd = rv                    // save HGLOBAL for unlock
										t0 = mem64[ext + Win32CsdExtProcs.global_lock]
										invoke_ind @t0 // advise:contract cb_w32_1
										if rv ~= 0 then
											a2 = rv
											a0 = 0
											while out_n <u cap do
												t0 = mem16[a2 + a0]
												if t0:32 == 0 then
													break
												end
												a0 += 2
												if t0:32 <u 0x80 then
													mem8[dst + out_n] = t0:32
													out_n += 1
												elseif t0:32 <u 0x800 then
													t1 = out_n
													t1 += 2
													if t1 >u cap then
														break
													end
													t1:32 = t0:32
													t1:32 >>= 6
													t1:32 |= 0xC0
													mem8[dst + out_n] = t1:32
													out_n += 1
													t1:32 = t0:32
													t1:32 &= 0x3F
													t1:32 |= 0x80
													mem8[dst + out_n] = t1:32
													out_n += 1
												else
													t1 = out_n
													t1 += 3
													if t1 >u cap then
														break
													end
													t1:32 = t0:32
													t1:32 >>= 12
													t1:32 |= 0xE0
													mem8[dst + out_n] = t1:32
													out_n += 1
													t1:32 = t0:32
													t1:32 >>= 6
													t1:32 &= 0x3F
													t1:32 |= 0x80
													mem8[dst + out_n] = t1:32
													out_n += 1
													t1:32 = t0:32
													t1:32 &= 0x3F
													t1:32 |= 0x80
													mem8[dst + out_n] = t1:32
													out_n += 1
												end
											end
											t0 = mem64[ext + Win32CsdExtProcs.global_unlock]
											if t0 ~= 0 then
												a0 = csd
												invoke_ind @t0 // advise:contract cb_w32_1
											end
										end
									end
									t0 = mem64[ext + Win32CsdExtProcs.close_clipboard]
									if t0 ~= 0 then
										invoke_ind @t0 // advise:contract cb_w32_0
									end
									rv = out_n
									.wcb_g_done:
								end
								ret
							end

						// close(arg0=Win32CsdState*) -> ret0=WIN_OK (idempotent)
						close:
							if_arch x86_64
								frame save rbx, rsi, outargs 32, align 16
									mov rbx, rcx
									test rbx, rbx
									jz .cl_ok_x64
									mov rsi, [rbx + Win32CsdState.hwnd]
									test rsi, rsi
									jz .cl_ok_x64
									mov qword [rbx + Win32CsdState.hwnd], 0
									mov dword [rbx + Win32CsdState.blur_active], 0
									mov dword [rbx + Win32CsdState.tracking_leave], 0
									mov dword [rbx + Win32CsdState.key_mods], 0
									// Destroy owned custom HCURSOR if any
									mov rcx, [rbx + Win32CsdState.custom_hcursor]
									mov qword [rbx + Win32CsdState.custom_hcursor], 0
									test rcx, rcx
									jz .cl_dw_x64
									mov rax, [rbx + Win32CsdState.toolkit_procs]
									test rax, rax
									jz .cl_dw_x64
									mov rax, [rax + Win32CsdToolkitProcs.destroy_icon]
									test rax, rax
									jz .cl_dw_x64
									call rax                                // advise:contract cb_w32_1
								.cl_dw_x64:
									mov rax, [rbx + Win32CsdState.procs]
									test rax, rax
									jz .cl_ok_x64
									mov rax, [rax + w32.Win32CsdProcs.destroy_window]
									test rax, rax
									jz .cl_ok_x64
									mov rcx, rsi
									call rax                                // advise:contract cb_w32_1
								.cl_ok_x64:
									xor eax, eax
								end
								ret
							elseif_arch aarch64
								frame save x30, x19, x20, align 16
									mov x19, x0
									cbz x19, .cl_ok_a64
									ldr x20, [x19, Win32CsdState.hwnd]
									cbz x20, .cl_ok_a64
									str xzr, [x19, Win32CsdState.hwnd]
									str wzr, [x19, Win32CsdState.blur_active]
									str wzr, [x19, Win32CsdState.tracking_leave]
									str wzr, [x19, Win32CsdState.key_mods]
									ldr x0, [x19, Win32CsdState.custom_hcursor]
									str xzr, [x19, Win32CsdState.custom_hcursor]
									cbz x0, .cl_dw_a64
									ldr x9, [x19, Win32CsdState.toolkit_procs]
									cbz x9, .cl_dw_a64
									ldr x9, [x9, Win32CsdToolkitProcs.destroy_icon]
									cbz x9, .cl_dw_a64
									blr x9                                  // advise:contract cb_w32_1
								.cl_dw_a64:
									ldr x9, [x19, Win32CsdState.procs]
									cbz x9, .cl_ok_a64
									ldr x9, [x9, w32.Win32CsdProcs.destroy_window]
									cbz x9, .cl_ok_a64
									mov x0, x20
									blr x9                                  // advise:contract cb_w32_1
								.cl_ok_a64:
									mov x0, 0
								end
								ret
							end

							// wait_events(arg0=Win32CsdState*, arg1=timeout_ns:u64) -> ret0=WIN_OK / WIN_EAGAIN / err
						wait_events:
							if_arch x86_64
								frame save rbx, rsi, rdi, locals(msg: w32.Msg), outargs 48, align 16
									mov rbx, rcx
									mov rsi, rdx                            // timeout_ns
									mov rax, wabi.WIN_EINVAL
									test rbx, rbx
									jz .wwe_done_x64
									mov rdi, [rbx + Win32CsdState.procs]
									test rdi, rdi
									jz .wwe_unsup_x64
									cmp qword [rbx + Win32CsdState.hwnd], 0
									je .wwe_closed_x64
									// Non-blocking PeekMessageA(..., PM_NOREMOVE) first
									mov rax, [rdi + w32.Win32CsdProcs.peek_message_a]
									test rax, rax
									jz .wwe_chk_tp_x64
									lea rcx, [rsp + frame.msg]
									xor edx, edx
									xor r8d, r8d
									xor r9d, r9d
									mov qword [rsp + 32], w32.PM_NOREMOVE
									call rax                                // advise:contract cb_w32_4
									test eax, eax
									jnz .wwe_ok_x64
								.wwe_chk_tp_x64:
									mov rdi, [rbx + Win32CsdState.toolkit_procs]
									test rdi, rdi
									jz .wwe_unsup_x64
									mov r10, [rdi + Win32CsdToolkitProcs.msg_wait_for_multiple_objects]
									test r10, r10
									jz .wwe_wm_x64
									// timeout_ms: 0 -> INFINITE, else clamp((timeout_ns + 999999)/1000000, 1, 0xFFFFFFFE)
									mov r9d, w32.INFINITE
									test rsi, rsi
									jz .wwe_mwo_x64
									mov rax, 0x00038D7EA4C67FFF             // (0xFFFFFFFE * 1000000) - 999999
									cmp rsi, rax
									jae .wwe_cap_x64
									lea rax, [rsi + 999999]
									xor edx, edx
									mov ecx, 1000000
									div rcx
									mov r9d, eax
									test r9d, r9d
									jnz .wwe_mwo_x64
									mov r9d, 1
									jmp .wwe_mwo_x64
								.wwe_cap_x64:
									mov r9d, 0xFFFFFFFE
								.wwe_mwo_x64:
									xor ecx, ecx
									xor edx, edx
									xor r8d, r8d
									mov qword [rsp + 32], w32.QS_ALLINPUT
									call r10                                // advise:contract cb_w32_4
									cmp eax, w32.WAIT_TIMEOUT
									je .wwe_again_x64
									cmp eax, w32.WAIT_FAILED
									je .wwe_io_x64
								.wwe_ok_x64:
									xor eax, eax
									jmp .wwe_done_x64
								.wwe_wm_x64:
									test rsi, rsi
									jnz .wwe_unsup_x64
									mov rax, [rdi + Win32CsdToolkitProcs.wait_message]
									test rax, rax
									jz .wwe_unsup_x64
									call rax                                // advise:contract cb_w32_0
									test eax, eax
									jnz .wwe_ok_x64
								.wwe_io_x64:
									mov rax, wabi.WIN_EIO
									jmp .wwe_done_x64
								.wwe_again_x64:
									mov rax, wabi.WIN_EAGAIN
									jmp .wwe_done_x64
								.wwe_closed_x64:
									mov rax, wabi.WIN_ECLOSED
									jmp .wwe_done_x64
								.wwe_unsup_x64:
									mov rax, wabi.WIN_EUNSUPPORTED
								.wwe_done_x64:
								end
								ret
							elseif_arch aarch64
								frame save x30, x19, x20, x21, locals(msg: w32.Msg), align 16
									mov x19, x0
									mov x21, x1                             // timeout_ns
									mov x0, wabi.WIN_EINVAL
									cbz x19, .wwe_done_a64
									ldr x20, [x19, Win32CsdState.procs]
									cbz x20, .wwe_unsup_a64
									ldr x9, [x19, Win32CsdState.hwnd]
									cbz x9, .wwe_closed_a64
									ldr x9, [x20, w32.Win32CsdProcs.peek_message_a]
									cbz x9, .wwe_chk_tp_a64
									add x0, sp, frame.msg
									mov x1, 0
									mov w2, 0
									mov w3, 0
									mov w4, w32.PM_NOREMOVE
									blr x9                                  // advise:contract cb_w32_4
									cbnz w0, .wwe_ok_a64
								.wwe_chk_tp_a64:
									ldr x20, [x19, Win32CsdState.toolkit_procs]
									cbz x20, .wwe_unsup_a64
									ldr x10, [x20, Win32CsdToolkitProcs.msg_wait_for_multiple_objects]
									cbz x10, .wwe_wm_a64
									mov w3, w32.INFINITE
									cbz x21, .wwe_mwo_a64
									movz x9, 0x423F
									movk x9, 0x000F, lsl 16
									adds x9, x21, x9
									b.cs .wwe_cap_a64
									movz x11, 0x4240
									movk x11, 0x000F, lsl 16
									udiv x9, x9, x11
									mov x11, 0xFFFFFFFE
									cmp x9, x11
									b.hi .wwe_cap_a64
									mov w3, w9
									cbnz w3, .wwe_mwo_a64
									mov w3, 1
									b .wwe_mwo_a64
								.wwe_cap_a64:
									mov w3, 0xFFFFFFFE
								.wwe_mwo_a64:
									mov w0, 0
									mov x1, 0
									mov w2, 0
									mov w4, w32.QS_ALLINPUT
									blr x10                                 // advise:contract cb_w32_4
									cmp w0, w32.WAIT_TIMEOUT
									b.eq .wwe_again_a64
									cmn w0, 1
									b.eq .wwe_io_a64
								.wwe_ok_a64:
									mov x0, 0
									b .wwe_done_a64
								.wwe_wm_a64:
									cbnz x21, .wwe_unsup_a64
									ldr x9, [x20, Win32CsdToolkitProcs.wait_message]
									cbz x9, .wwe_unsup_a64
									blr x9                                  // advise:contract cb_w32_0
									cbnz w0, .wwe_ok_a64
								.wwe_io_a64:
									mov x0, wabi.WIN_EIO
									b .wwe_done_a64
								.wwe_again_a64:
									mov x0, wabi.WIN_EAGAIN
									b .wwe_done_a64
								.wwe_closed_a64:
									mov x0, wabi.WIN_ECLOSED
									b .wwe_done_a64
								.wwe_unsup_a64:
									mov x0, wabi.WIN_EUNSUPPORTED
								.wwe_done_a64:
								end
								ret
							end

							// system_appearance(arg0=const Win32CsdState*, arg1=WinAppearance* out) -> ret0=WIN_OK / err
						system_appearance:
							if_arch x86_64
								frame save rbx, rsi, rdi, locals(val: u32, cb: u32, col: u32, opq: u32), outargs 64, align 16
									mov rbx, rcx
									mov rsi, rdx                            // out
									mov rax, wabi.WIN_EINVAL
									test rbx, rbx
									jz .wsa_done_x64
									test rsi, rsi
									jz .wsa_done_x64
									mov rax, wabi.WIN_ECLOSED
									cmp qword [rbx + Win32CsdState.hwnd], 0
									je .wsa_done_x64
									mov qword [rsi + 0], 0
									mov qword [rsi + 8], 0
									mov rdi, [rbx + Win32CsdState.toolkit_procs]
									test rdi, rdi
									jz .wsa_ok_x64
									// Query HKCU\...\Personalize\AppsUseLightTheme via RegGetValueW
									mov rax, [rdi + Win32CsdToolkitProcs.reg_get_value_w]
									test rax, rax
									jz .wsa_acc_x64
									mov dword [rsp + frame.val], 0
									mov dword [rsp + frame.cb], 4
									mov ecx, w32.HKEY_CURRENT_USER
									lea rdx, [rel wcsd_reg_personalize_w]
									lea r8, [rel wcsd_reg_light_theme_w]
									mov r9d, w32.RRF_RT_REG_DWORD
									mov qword [rsp + 32], 0
									lea r10, [rsp + frame.val]
									mov [rsp + 40], r10
									lea r10, [rsp + frame.cb]
									mov [rsp + 48], r10
									call rax                                // advise:contract cb_w32_4
									test eax, eax
									jnz .wsa_acc_x64
									mov eax, wabi.WIN_SCHEME_DARK
									cmp dword [rsp + frame.val], 0
									je .wsa_set_sc_x64
									mov eax, wabi.WIN_SCHEME_LIGHT
								.wsa_set_sc_x64:
									mov [rsi + wabi.WinAppearance.scheme], eax
								.wsa_acc_x64:
									mov rax, [rdi + Win32CsdToolkitProcs.dwm_get_colorization_color]
									test rax, rax
									jz .wsa_ok_x64
									mov dword [rsp + frame.col], 0
									mov dword [rsp + frame.opq], 0
									lea rcx, [rsp + frame.col]
									lea rdx, [rsp + frame.opq]
									call rax                                // advise:contract cb_w32_2
									test eax, eax
									js .wsa_ok_x64
									mov eax, [rsp + frame.col]
									mov [rsi + wabi.WinAppearance.accent_argb], eax
								.wsa_ok_x64:
									xor eax, eax
								.wsa_done_x64:
								end
								ret
							elseif_arch aarch64
								frame save x30, x19, x20, x21, locals(val: u32, cb: u32, col: u32, opq: u32), align 16
									mov x19, x0
									mov x20, x1                             // out
									mov x0, wabi.WIN_EINVAL
									cbz x19, .wsa_done_a64
									cbz x20, .wsa_done_a64
									mov x0, wabi.WIN_ECLOSED
									ldr x9, [x19, Win32CsdState.hwnd]
									cbz x9, .wsa_done_a64
									str xzr, [x20, 0]
									str xzr, [x20, 8]
									ldr x21, [x19, Win32CsdState.toolkit_procs]
									cbz x21, .wsa_ok_a64
									ldr x9, [x21, Win32CsdToolkitProcs.reg_get_value_w]
									cbz x9, .wsa_acc_a64
									str wzr, [sp, frame.val]
									mov w10, 4
									str w10, [sp, frame.cb]
									movz x0, 0x0001
									movk x0, 0x8000, lsl 16
									adr x1, wcsd_reg_personalize_w
									adr x2, wcsd_reg_light_theme_w
									mov w3, w32.RRF_RT_REG_DWORD
									mov x4, 0
									add x5, sp, frame.val
									add x6, sp, frame.cb
									blr x9                                  // advise:contract cb_w32_4
									cbnz w0, .wsa_acc_a64
									ldr w10, [sp, frame.val]
									mov w11, wabi.WIN_SCHEME_DARK
									cbz w10, .wsa_set_sc_a64
									mov w11, wabi.WIN_SCHEME_LIGHT
								.wsa_set_sc_a64:
									str w11, [x20, wabi.WinAppearance.scheme]
								.wsa_acc_a64:
									ldr x9, [x21, Win32CsdToolkitProcs.dwm_get_colorization_color]
									cbz x9, .wsa_ok_a64
									str wzr, [sp, frame.col]
									str wzr, [sp, frame.opq]
									add x0, sp, frame.col
									add x1, sp, frame.opq
									blr x9                                  // advise:contract cb_w32_2
									tbnz w0, 31, .wsa_ok_a64
									ldr w10, [sp, frame.col]
									str w10, [x20, wabi.WinAppearance.accent_argb]
								.wsa_ok_a64:
									mov x0, 0
								.wsa_done_a64:
								end
								ret
							end

							align 4
						wcsd_cls_name:  byte "SapphireCsdWnd", 0
						wcsd_def_title: byte "Sapphire", 0
						align 4
						// 24-entry CURSOR_SHAPE_* (0..23) -> Win32 IDC_* resource ID LUT
						wcsd_cursor_idc_lut:
							word w32.IDC_ARROW, w32.IDC_IBEAM, w32.IDC_HAND, w32.IDC_SIZEWE
							word w32.IDC_SIZENS, w32.IDC_SIZENWSE, w32.IDC_SIZENESW, w32.IDC_ARROW
							word w32.IDC_HELP, w32.IDC_APPSTARTING, w32.IDC_WAIT, w32.IDC_CROSS
							word w32.IDC_CROSS, w32.IDC_IBEAM, w32.IDC_HAND, w32.IDC_ARROW
							word w32.IDC_SIZEALL, w32.IDC_NO, w32.IDC_NO, w32.IDC_HAND
							word w32.IDC_HAND, w32.IDC_SIZEALL, w32.IDC_CROSS, w32.IDC_CROSS
							align 4
							// UTF-16LE: "Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"
						wcsd_reg_personalize_w:
							word 83,111,102,116,119,97,114,101,92
							word 77,105,99,114,111,115,111,102,116,92
							word 87,105,110,100,111,119,115,92
							word 67,117,114,114,101,110,116,86,101,114,115,105,111,110,92
							word 84,104,101,109,101,115,92
							word 80,101,114,115,111,110,97,108,105,122,101,0
							// UTF-16LE: "AppsUseLightTheme"
						wcsd_reg_light_theme_w:
							word 65,112,112,115,85,115,101,76,105,103,104,116,84,104,101,109,101,0

							// 256-byte Win32 VK_* -> Linux evdev keycode LUT (0 = unmapped)
							align 8
						wcsd_vk_to_evdev:
							// 0x00..0x0F: BS=14(0x08), Tab=15(0x09), Ret=28(0x0D)
							byte 0, 0, 0, 0, 0, 0, 0, 0, 14, 15, 0, 0, 0, 28, 0, 0
							// 0x10..0x1F: Shift=42(0x10), Ctrl=29(0x11), Alt=56(0x12), Caps=58(0x14), Esc=1(0x1B)
							byte 42, 29, 56, 0, 58, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0
							// 0x20..0x2F: Space=57(0x20), PgUp=104(0x21), PgDn=109(0x22), End=107(0x23), Home=102(0x24), Left=105(0x25), Up=103(0x26), Right=106(0x27), Down=108(0x28), Ins=110(0x2D), Del=111(0x2E)
							byte 57, 104, 109, 107, 102, 105, 103, 106, 108, 0, 0, 0, 0, 110, 111, 0
							// 0x30..0x3F: '0'..'9' -> 11, 2..10
							byte 11, 2, 3, 4, 5, 6, 7, 8, 9, 10, 0, 0, 0, 0, 0, 0
							// 0x40..0x4F: 'A'..'O'
							byte 0, 30, 48, 46, 32, 18, 33, 34, 35, 23, 36, 37, 38, 50, 49, 24
							// 0x50..0x5F: 'P'..'Z'
							byte 25, 16, 19, 31, 20, 22, 47, 17, 45, 21, 44, 125, 126, 0, 0, 0
							// 0x60..0x6F: Numpad
							byte 82, 79, 80, 81, 75, 76, 77, 71, 72, 73, 55, 78, 0, 74, 83, 98
							// 0x70..0x7F: F1..F12
							byte 59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 87, 88, 0, 0, 0, 0
							// 0x80..0x9F: zeros
							fill 32, 0
							// 0xA0..0xAF: LShift=42, RShift=54, LCtrl=29, RCtrl=97, LAlt=56, RAlt=100
							byte 42, 54, 29, 97, 56, 100, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
							// 0xB0..0xBF: OEM_1(0xBA)=';'(39), OEM_PLUS(0xBB)='='(13), OEM_COMMA(0xBC)=','(51), OEM_MINUS(0xBD)='-'(12), OEM_PERIOD(0xBE)='.'(52), OEM_2(0xBF)='/'(53)
							byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 39, 13, 51, 12, 52, 53
							// 0xC0..0xCF: OEM_3(0xC0)='`'(41)
							byte 41, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
							// 0xD0..0xDF: OEM_4(0xDB)='['(26), OEM_5(0xDC)='\\'(43), OEM_6(0xDD)=']'(27), OEM_7(0xDE)='\''(40)
							byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 26, 43, 27, 40, 0
							// 0xE0..0xFF: zeros
							fill 32, 0

						end
					end
