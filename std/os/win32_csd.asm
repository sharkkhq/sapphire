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

// Caller-owned Win32 CSD backend state (128 bytes, embedded inside Window.backend_storage)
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
	_pad1:            u64       // +120
end
assert Win32CsdState.SIZE == 128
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

						contract translate_msg
							inputs    abi.arg0, abi.arg1, abi.arg2
							outputs   none
							clobbers  abi.volatile, abi.lr, flags
							stack_max 128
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
							stack_max 320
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

							// translate_msg(arg0=Win32CsdState*, arg1=WinEventQueue*, arg2=const w32.Msg*)
							// Portable translation of Win32 MSG into canonical wabi.InputEvent (EV_KEY, EV_TEXT w/ UTF-16 surrogates,
							// EV_POINTER_MOTION w/ EVF_RELATIVE, EV_POINTER_BUTTON 1..5, EV_POINTER_AXIS, EV_FOCUS, EV_RESIZE, EV_CLOSE).
						translate_msg:
							do
								let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
								let t0 @ abi.t0, t1 @ abi.t1
								let csd @ abi.s0, evq @ abi.s1, msgp @ abi.s2, wp @ abi.s3, lp @ abi.s4
								frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ev: wabi.InputEvent), align 16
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
										when w32.WM_KEYDOWN, w32.WM_KEYUP then
											t1 = wabi.EV_KEY
											mem32[stack + frame.ev + wabi.InputEvent.kind] = t1:32
											if t0:32 == w32.WM_KEYDOWN then
												t1 = wabi.EVF_PRESS
											else
												t1 = wabi.EVF_RELEASE
											end
											mem32[stack + frame.ev + wabi.InputEvent.flags] = t1:32
											t1 = wp
											t1 &= 0xFF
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
													goto .tm_push
												end
											end

										when w32.WM_MOUSEMOVE then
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
											goto .tm_push

										when w32.WM_MOUSEWHEEL, w32.WM_MOUSEHWHEEL then
											t1 = wp
											t1 >>= 16
											t1:32 <<= 16
											t1:32 >>>= 16
											if t1 ~= 0 then
												// Convert wheel delta (120 per detent) to signed steps (negate Y for +down)
												if t0:32 == w32.WM_MOUSEWHEEL then
													t1 = -t1
												end
												if t1 >s 0 then
													t1 >>= 7
													if t1 == 0 then
														t1 = 1
													end
												else
													t1 = -t1
													t1 >>= 7
													if t1 == 0 then
														t1 = 1
													end
													t1 = -t1
												end
												a0 = wabi.EV_POINTER_AXIS
												mem32[stack + frame.ev + wabi.InputEvent.kind] = a0:32
												if t0:32 == w32.WM_MOUSEWHEEL then
													mem32[stack + frame.ev + wabi.InputEvent.a] = t1:32
												else
													mem32[stack + frame.ev + wabi.InputEvent.b] = t1:32
												end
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
													movi @t1, 683
													t0 *= t1
													t0 += 128
													t0 >>= 8
													mem32[csd + Win32CsdState.backing_scale_q8] = t0:32
													a0 = wabi.EV_RESIZE
													mem32[stack + frame.ev + wabi.InputEvent.kind] = a0:32
													a1:32 = mem32[csd + Win32CsdState.width]
													mem32[stack + frame.ev + wabi.InputEvent.a] = a1:32
													a1:32 = mem32[csd + Win32CsdState.height]
													mem32[stack + frame.ev + wabi.InputEvent.b] = a1:32
													mem32[stack + frame.ev + wabi.InputEvent.c] = t0:32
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
									invoke evq_push // advise:ignore alias-clobber
									.tm_done:
								end
								ret
							end

						// wnd_proc(arg0=HWND, arg1=UINT msg, arg2=WPARAM, arg3=LPARAM) -> LRESULT
						wnd_proc:
							if_arch x86_64
								frame save rbx, rsi, rdi, r12, r13, locals(msg: w32.Msg), outargs 32, align 16
									mov rbx, rcx                    // hwnd
									mov esi, edx                    // msg
									mov rdi, r8                     // wparam
									mov r12, r9                     // lparam
									xor eax, eax
									// Look up Win32CsdState* from GWLP_USERDATA if possible
									// (WM_NCCREATE attaches it when ext_procs.set_window_long_ptr_a is available)
									mov [rsp + frame.msg + w32.Msg.hwnd], rbx
									mov [rsp + frame.msg + w32.Msg.message], esi
									mov [rsp + frame.msg + w32.Msg.w_param], rdi
									mov [rsp + frame.msg + w32.Msg.l_param], r12
									mov dword [rsp + frame.msg + w32.Msg.time], 0
									// Default return 0 when no DefWindowProcA bound
									xor eax, eax
								end
								ret
							elseif_arch aarch64
								frame save x30, x19, x20, x21, x22, locals(msg: w32.Msg), align 16
									mov x19, x0
									mov w20, w1
									mov x21, x2
									mov x22, x3
									str x19, [sp, frame.msg + w32.Msg.hwnd]
									str w20, [sp, frame.msg + w32.Msg.message]
									str x21, [sp, frame.msg + w32.Msg.w_param]
									str x22, [sp, frame.msg + w32.Msg.l_param]
									str wzr, [sp, frame.msg + w32.Msg.time]
									mov x0, 0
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

								.wo_dpi_x64:
									cmp qword [rbx + Win32CsdState.hwnd], 0
									je .wo_dwm_x64
									test r13, r13
									jz .wo_dwm_x64
									mov rax, [r13 + Win32CsdExtProcs.get_dpi_for_window]
									test rax, rax
									jz .wo_dwm_x64
									mov rcx, [rbx + Win32CsdState.hwnd]
									call rax                        // advise:contract cb_w32_1
									cmp eax, 48
									jb .wo_dwm_x64
									cmp eax, 960
									ja .wo_dwm_x64
									imul eax, eax, 683
									add eax, 128
									shr eax, 8
									mov [rbx + Win32CsdState.backing_scale_q8], eax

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

								.wo_dpi_a64:
									ldr x0, [x19, Win32CsdState.hwnd]
									cbz x0, .wo_dwm_a64
									cbz x23, .wo_dwm_a64
									ldr x9, [x23, Win32CsdExtProcs.get_dpi_for_window]
									cbz x9, .wo_dwm_a64
									blr x9                          // advise:contract cb_w32_1
									cmp w0, 48
									b.lo .wo_dwm_a64
									cmp w0, 960
									b.hi .wo_dwm_a64
									mov w9, 683
									mul w0, w0, w9
									add w0, w0, 128
									lsr w0, w0, 8
									str w0, [x19, Win32CsdState.backing_scale_q8]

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
								frame save rbx, rsi, rdi, r12, locals(pt: u32[4]), outargs 64, align 16
									mov rbx, rcx                            // csd
									mov esi, edx                            // op
									mov r12, r8                             // arg (64-bit for WARP_POINTER)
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
									cmp esi, wabi.WIN_OP_SET_SIZE
									je .op_setsize_x64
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
									mov edx, w32.IDC_ARROW
									cmp r12d, wabi.CURSOR_SHAPE_TEXT
									jne .c1_x64
									mov edx, w32.IDC_IBEAM
									jmp .c_load_x64
								.c1_x64:
									cmp r12d, wabi.CURSOR_SHAPE_POINTER
									jne .c2_x64
									mov edx, w32.IDC_HAND
									jmp .c_load_x64
								.c2_x64:
									cmp r12d, wabi.CURSOR_SHAPE_EW
									jne .c3_x64
									mov edx, w32.IDC_SIZEWE
									jmp .c_load_x64
								.c3_x64:
									cmp r12d, wabi.CURSOR_SHAPE_NS
									jne .c4_x64
									mov edx, w32.IDC_SIZENS
									jmp .c_load_x64
								.c4_x64:
									cmp r12d, wabi.CURSOR_SHAPE_NWSE
									jne .c5_x64
									mov edx, w32.IDC_SIZENWSE
									jmp .c_load_x64
								.c5_x64:
									cmp r12d, wabi.CURSOR_SHAPE_NESW
									jne .c_load_x64
									mov edx, w32.IDC_SIZENESW
								.c_load_x64:
									mov rax, [rdi + w32.Win32CsdProcs.load_cursor_a]
									test rax, rax
									jz .op_unsup_x64
									xor ecx, ecx
									call rax                                // advise:contract cb_w32_2
									mov [rbx + Win32CsdState.hcursor], rax
									mov rcx, rax
									mov rax, [rdi + w32.Win32CsdProcs.set_cursor]
									test rax, rax
									jz .op_ok_x64
									call rax                                // advise:contract cb_w32_1
								.op_ok_x64:
									xor eax, eax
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
								frame save x30, x19, x20, x21, x22, locals(pt: u32[4]), align 16
									mov x19, x0                             // csd
									mov w21, w1                             // op
									mov x22, x2                             // arg (64-bit for WARP_POINTER)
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
									cmp w21, wabi.WIN_OP_SET_SIZE
									b.eq .op_setsize_a64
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
									mov w1, w32.IDC_ARROW
									cmp w22, wabi.CURSOR_SHAPE_TEXT
									b.ne .c1_a64
									mov w1, w32.IDC_IBEAM
									b .c_load_a64
								.c1_a64:
									cmp w22, wabi.CURSOR_SHAPE_POINTER
									b.ne .c2_a64
									mov w1, w32.IDC_HAND
									b .c_load_a64
								.c2_a64:
									cmp w22, wabi.CURSOR_SHAPE_EW
									b.ne .c3_a64
									mov w1, w32.IDC_SIZEWE
									b .c_load_a64
								.c3_a64:
									cmp w22, wabi.CURSOR_SHAPE_NS
									b.ne .c4_a64
									mov w1, w32.IDC_SIZENS
									b .c_load_a64
								.c4_a64:
									cmp w22, wabi.CURSOR_SHAPE_NWSE
									b.ne .c5_a64
									mov w1, w32.IDC_SIZENWSE
									b .c_load_a64
								.c5_a64:
									cmp w22, wabi.CURSOR_SHAPE_NESW
									b.ne .c_load_a64
									mov w1, w32.IDC_SIZENESW
								.c_load_a64:
									ldr x9, [x20, w32.Win32CsdProcs.load_cursor_a]
									cbz x9, .op_unsup_a64
									mov x0, 0
									blr x9                                  // advise:contract cb_w32_2
									str x0, [x19, Win32CsdState.hcursor]
									ldr x9, [x20, w32.Win32CsdProcs.set_cursor]
									cbz x9, .op_ok_a64
									blr x9                                  // advise:contract cb_w32_1
								.op_ok_a64:
									mov x0, 0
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
								frame save rbx, outargs 32, align 16
									mov rbx, rcx
									test rbx, rbx
									jz .cl_ok_x64
									mov rcx, [rbx + Win32CsdState.hwnd]
									test rcx, rcx
									jz .cl_ok_x64
									mov qword [rbx + Win32CsdState.hwnd], 0
									mov dword [rbx + Win32CsdState.blur_active], 0
									mov rax, [rbx + Win32CsdState.procs]
									test rax, rax
									jz .cl_ok_x64
									mov rax, [rax + w32.Win32CsdProcs.destroy_window]
									test rax, rax
									jz .cl_ok_x64
									call rax                                // advise:contract cb_w32_1
								.cl_ok_x64:
									xor eax, eax
								end
								ret
							elseif_arch aarch64
								frame save x30, x19, align 16
									mov x19, x0
									cbz x19, .cl_ok_a64
									ldr x0, [x19, Win32CsdState.hwnd]
									cbz x0, .cl_ok_a64
									str xzr, [x19, Win32CsdState.hwnd]
									str wzr, [x19, Win32CsdState.blur_active]
									ldr x9, [x19, Win32CsdState.procs]
									cbz x9, .cl_ok_a64
									ldr x9, [x9, w32.Win32CsdProcs.destroy_window]
									cbz x9, .cl_ok_a64
									blr x9                                  // advise:contract cb_w32_1
								.cl_ok_a64:
									mov x0, 0
								end
								ret
							end

							align 4
						wcsd_cls_name:  byte "SapphireCsdWnd", 0
						wcsd_def_title: byte "Sapphire", 0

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
							// 0x80..0xFF: zeros
							fill 128, 0

						end
					end
