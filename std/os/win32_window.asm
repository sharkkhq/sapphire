// std/os/win32_window.asm — Layer 2: Dual-Arch Composable Windows Windowing & Input Pump (USER32.dll)
// Targets: `win64_a64` (and raw `aarch64`) + `win64_x64` (AMD64).
// Dependencies: Layer 0 (std/abi/win32.asm) only — zero KERNEL32 or graphics-API deps.
// Emits 0 bytes on import. Zero hidden mutable globals (caller owns WinWindow & WinInput).
// Caller emits regions explicitly:
//   .text  -> emit wnd.text
//   IAT    -> emit wnd.iat
//   IDT    -> emit wnd.idt
//   .rdata -> emit wnd.rdata

module_version 1, 0, 0

import "../abi/win32.asm" as w32

// Caller-owned live keyboard, mouse, resize & quit state (288 bytes)
// key_down[256] lives at offset 32..287 (1 byte per Win32 VK code).
struct WinInput
	quit_req:      u32
	resized:       u32
	client_w:      u32
	client_h:      u32
	mouse_x:       i32
	mouse_y:       i32
	mouse_buttons: u32          // bit 0=LMB, 1=RMB, 2=MMB, 3=X1/Back, 4=X2/Forward
	_pad0:         u32          // focus state (1=focused, 0=unfocused)
end
assert WinInput.SIZE == 32
WIN_INPUT_KEYS_OFF = 32         // advise:ignore prefix-stutter
WIN_INPUT_SIZE     = 288        // advise:ignore prefix-stutter

// Caller-owned window handle & metadata (32 bytes)
struct WinWindow
	hinst:     u64
	hwnd:      u64
	width:     u32
	height:    u32
	input_ptr: u64
end
assert WinWindow.SIZE == 32

// ============================================================================
// Contracts
// Legacy `--target aarch64` (ABI_NONE) keeps only `key_down` to preserve exact
// contract counts in existing D3D12/Vulkan/Adreno examples; ABI-profiled targets
// (`win64_a64`, `win64_x64`) verify every USER32 wrapper statically.
// ============================================================================
if_abi none
	if_arch aarch64
		contract key_down
			inputs    x0, x1
			outputs   x0
			clobbers  x1
			stack_max 0
			stack_net 0
		end
	end
else
	contract iat_RegisterClassExA
		callback
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end
		contract iat_AdjustWindowRect
			callback
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end
			contract iat_CreateWindowExA
				callback
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end
				contract iat_DestroyWindow
					callback
						inputs    abi.arg0
						outputs   abi.ret0
						clobbers  abi.volatile, flags
						stack_max 0
						stack_net 0
					end
					contract iat_ShowWindow
						callback
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end
						contract iat_SetWindowTextA
							callback
								inputs    abi.arg0, abi.arg1
								outputs   abi.ret0
								clobbers  abi.volatile, flags
								stack_max 0
								stack_net 0
							end
							contract iat_GetClientRect
								callback
									inputs    abi.arg0, abi.arg1
									outputs   abi.ret0
									clobbers  abi.volatile, flags
									stack_max 0
									stack_net 0
								end
								contract iat_PeekMessageA
									callback
										inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
										outputs   abi.ret0
										clobbers  abi.volatile, flags
										stack_max 0
										stack_net 0
									end
									contract iat_GetMessageA
										callback
											inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
											outputs   abi.ret0
											clobbers  abi.volatile, flags
											stack_max 0
											stack_net 0
										end
										contract iat_TranslateMessage
											callback
												inputs    abi.arg0
												outputs   abi.ret0
												clobbers  abi.volatile, flags
												stack_max 0
												stack_net 0
											end
											contract iat_DispatchMessageA
												callback
													inputs    abi.arg0
													outputs   abi.ret0
													clobbers  abi.volatile, flags
													stack_max 0
													stack_net 0
												end
												contract iat_DefWindowProcA
													callback
														inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
														outputs   abi.ret0
														clobbers  abi.volatile, flags
														stack_max 0
														stack_net 0
													end
													contract iat_PostQuitMessage
														callback
															inputs    abi.arg0
															outputs   none
															clobbers  abi.volatile, flags
															stack_max 0
															stack_net 0
														end
														contract iat_SendMessageA
															callback
																inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																outputs   abi.ret0
																clobbers  abi.volatile, flags
																stack_max 0
																stack_net 0
															end
															contract iat_PostMessageA
																callback
																	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																	outputs   abi.ret0
																	clobbers  abi.volatile, flags
																	stack_max 0
																	stack_net 0
																end
																contract iat_SetWindowLongPtrA
																	callback
																		inputs    abi.arg0, abi.arg1, abi.arg2
																		outputs   abi.ret0
																		clobbers  abi.volatile, flags
																		stack_max 0
																		stack_net 0
																	end
																	contract iat_GetWindowLongPtrA
																		callback
																			inputs    abi.arg0, abi.arg1
																			outputs   abi.ret0
																			clobbers  abi.volatile, flags
																			stack_max 0
																			stack_net 0
																		end
																		contract iat_LoadCursorA
																			callback
																				inputs    abi.arg0, abi.arg1
																				outputs   abi.ret0
																				clobbers  abi.volatile, flags
																				stack_max 0
																				stack_net 0
																			end
																			contract iat_GetDC
																				callback
																					inputs    abi.arg0
																					outputs   abi.ret0
																					clobbers  abi.volatile, flags
																					stack_max 0
																					stack_net 0
																				end
																				contract iat_ReleaseDC
																					callback
																						inputs    abi.arg0, abi.arg1
																						outputs   abi.ret0
																						clobbers  abi.volatile, flags
																						stack_max 0
																						stack_net 0
																					end

																					contract key_down
																						inputs    abi.arg0, abi.arg1
																						outputs   abi.ret0
																						clobbers  abi.arg1, flags
																						stack_max 0
																						stack_net 0
																					end
																					contract default_wnd_proc
																						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 96
																						stack_net 0
																					end
																					contract create
																						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 288
																						stack_net 0
																					end
																					contract destroy
																						inputs    abi.arg0
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 64
																						stack_net 0
																					end
																					contract set_title
																						inputs    abi.arg0, abi.arg1
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					contract get_client_size
																						inputs    abi.arg0, abi.arg1, abi.arg2
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 96
																						stack_net 0
																					end
																					contract poll_events
																						inputs    abi.arg0
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 128
																						stack_net 0
																					end
																					contract wait_events
																						inputs    abi.arg0
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 128
																						stack_net 0
																					end
																					contract send_msg
																						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					contract post_msg
																						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					contract get_dc
																						inputs    abi.arg0
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																					contract release_dc
																						inputs    abi.arg0, abi.arg1
																						outputs   abi.ret0
																						clobbers  abi.volatile, abi.lr, flags
																						stack_max 48
																						stack_net 0
																					end
																				end

																				// ============================================================================
																				// Implementation Region
																				// ============================================================================
																				region text, align=16

																				if_arch aarch64

																					// key_down(x0 = WinInput*, w1 = vk_code) -> w0 = 1 if held down, else 0
																					align 4
																					key_down:
																						and w1, w1, 0xFF
																						add x0, x0, WIN_INPUT_KEYS_OFF
																						ldrb w0, [x0, x1]
																						ret

																						// default_wnd_proc(x0=hwnd, w1=msg, x2=wParam, x3=lParam) -> x0
																						// Attaches WinInput* from CREATESTRUCTA.lp_create_params during WM_NCCREATE,
																						// and updates WinInput* for keyboard, mouse, resize, and quit.
																						align 4
																					default_wnd_proc:
																						frame save x29, x30, x19..x22 align 16
																							mov x19, x0                 // hwnd
																							mov w20, w1                 // msg
																							mov x21, x2                 // wParam
																							mov x22, x3                 // lParam

																							// Early attachment during WM_NCCREATE before CreateWindowExA returns
																							cmp w20, w32.WM_NCCREATE
																							b.ne .wp_get_ud
																							cbz x22, .wp_def
																							ldr x2, [x22, w32.CreateStructA.lp_create_params]
																							cbz x2, .wp_def
																							mov x0, x19
																							mov w1, w32.GWLP_USERDATA
																							call [iat_SetWindowLongPtrA] using x8
																							b .wp_def

																						.wp_get_ud:
																							mov x0, x19
																							mov w1, w32.GWLP_USERDATA
																							call [iat_GetWindowLongPtrA] using x8
																							mov x9, x0                  // WinInput* (or 0)

																							cmp w20, w32.WM_DESTROY
																							b.eq .wp_quit
																							cmp w20, w32.WM_KEYDOWN
																							b.eq .wp_keydown
																							cmp w20, w32.WM_KEYUP
																							b.eq .wp_keyup
																							cmp w20, w32.WM_MOUSEMOVE
																							b.eq .wp_mmove
																							cmp w20, w32.WM_LBUTTONDOWN
																							b.eq .wp_lbdn
																							cmp w20, w32.WM_LBUTTONUP
																							b.eq .wp_lbup
																							cmp w20, w32.WM_RBUTTONDOWN
																							b.eq .wp_rbdn
																							cmp w20, w32.WM_RBUTTONUP
																							b.eq .wp_rbup
																							cmp w20, w32.WM_MBUTTONDOWN
																							b.eq .wp_mbdn
																							cmp w20, w32.WM_MBUTTONUP
																							b.eq .wp_mbup
																							cmp w20, 0x020B             // WM_XBUTTONDOWN
																							b.eq .wp_xbdn
																							cmp w20, 0x020C             // WM_XBUTTONUP
																							b.eq .wp_xbup
																							cmp w20, w32.WM_SETFOCUS
																							b.eq .wp_focin
																							cmp w20, w32.WM_KILLFOCUS
																							b.eq .wp_focout
																							cmp w20, w32.WM_SIZE
																							b.eq .wp_size
																							b .wp_def

																						.wp_keydown:
																							cbz x9, .wp_chk_esc
																							and w10, w21, 0xFF
																							add x11, x9, WIN_INPUT_KEYS_OFF
																							mov w12, 1
																							strb w12, [x11, x10]
																						.wp_chk_esc:
																							cmp w21, w32.VK_ESCAPE
																							b.ne .wp_ret0
																						.wp_quit:
																							cbz x9, .wp_pqm
																							mov w10, 1
																							str w10, [x9, WinInput.quit_req]
																						.wp_pqm:
																							mov x0, 0
																							call [iat_PostQuitMessage] using x8
																							b .wp_ret0

																						.wp_keyup:
																							cbz x9, .wp_ret0
																							and w10, w21, 0xFF
																							add x11, x9, WIN_INPUT_KEYS_OFF
																							strb wzr, [x11, x10]
																							b .wp_ret0

																						.wp_mmove:
																							cbz x9, .wp_ret0
																							sxth w10, w22
																							asr w11, w22, 16
																							sxth w11, w11
																							str w10, [x9, WinInput.mouse_x]
																							str w11, [x9, WinInput.mouse_y]
																							b .wp_ret0

																						.wp_lbdn:
																							cbz x9, .wp_ret0
																							ldr w10, [x9, WinInput.mouse_buttons]
																							orr w10, w10, 1
																							str w10, [x9, WinInput.mouse_buttons]
																							b .wp_ret0

																						.wp_lbup:
																							cbz x9, .wp_ret0
																							ldr w10, [x9, WinInput.mouse_buttons]
																							bic w10, w10, 1
																							str w10, [x9, WinInput.mouse_buttons]
																							b .wp_ret0

																						.wp_rbdn:
																							cbz x9, .wp_ret0
																							ldr w10, [x9, WinInput.mouse_buttons]
																							orr w10, w10, 2
																							str w10, [x9, WinInput.mouse_buttons]
																							b .wp_ret0

																						.wp_rbup:
																							cbz x9, .wp_ret0
																							ldr w10, [x9, WinInput.mouse_buttons]
																							bic w10, w10, 2
																							str w10, [x9, WinInput.mouse_buttons]
																							b .wp_ret0

																						.wp_mbdn:
																							cbz x9, .wp_ret0
																							ldr w10, [x9, WinInput.mouse_buttons]
																							orr w10, w10, 4
																							str w10, [x9, WinInput.mouse_buttons]
																							b .wp_ret0

																						.wp_mbup:
																							cbz x9, .wp_ret0
																							ldr w10, [x9, WinInput.mouse_buttons]
																							bic w10, w10, 4
																							str w10, [x9, WinInput.mouse_buttons]
																							b .wp_ret0

																						.wp_xbdn:
																							cbz x9, .wp_ret0
																							lsr w11, w21, 16
																							and w11, w11, 0xFFFF
																							mov w12, 8
																							cmp w11, 1
																							b.eq .wp_xbdn_go
																							mov w12, 16
																						.wp_xbdn_go:
																							ldr w10, [x9, WinInput.mouse_buttons]
																							orr w10, w10, w12
																							str w10, [x9, WinInput.mouse_buttons]
																							b .wp_ret0

																						.wp_xbup:
																							cbz x9, .wp_ret0
																							lsr w11, w21, 16
																							and w11, w11, 0xFFFF
																							mov w12, 8
																							cmp w11, 1
																							b.eq .wp_xbup_go
																							mov w12, 16
																						.wp_xbup_go:
																							ldr w10, [x9, WinInput.mouse_buttons]
																							bic w10, w10, w12
																							str w10, [x9, WinInput.mouse_buttons]
																							b .wp_ret0

																						.wp_focin:
																							cbz x9, .wp_ret0
																							mov w10, 1
																							str w10, [x9, WinInput._pad0]
																							b .wp_ret0

																						.wp_focout:
																							cbz x9, .wp_ret0
																							str wzr, [x9, WinInput._pad0]
																							b .wp_ret0

																						.wp_size:
																							cbz x9, .wp_ret0
																							and w10, w22, 0xFFFF
																							lsr w11, w22, 16
																							and w11, w11, 0xFFFF
																							str w10, [x9, WinInput.client_w]
																							str w11, [x9, WinInput.client_h]
																							mov w12, 1
																							str w12, [x9, WinInput.resized]

																						.wp_ret0:
																							mov x0, 0
																							b .wp_done

																						.wp_def:
																							mov x0, x19
																							mov w1, w20
																							mov x2, x21
																							mov x3, x22
																							call [iat_DefWindowProcA] using x8

																						.wp_done:
																						end
																						ret

																						// create(x0=WinWindow*, x1=hinst, x2=cls_cstr, x3=title_cstr,
																						//            w4=client_w, w5=client_h, w6=show (0/1), x7=WinInput* [optional]) -> x0=hwnd or 0
																						align 4
																					create:
																						frame save x29, x30, x19..x26, outargs 32, locals(rc: u32[4], wc: w32.WndClassExA) align 16
																							mov x19, x0                 // WinWindow*
																							mov x20, x1                 // hinst
																							mov x21, x2                 // cls
																							mov x22, x3                 // title
																							mov w23, w4                 // client_w
																							mov w24, w5                 // client_h
																							mov w25, w6                 // show
																							mov x26, x7                 // WinInput*

																							str x20, [x19, WinWindow.hinst]
																							str xzr, [x19, WinWindow.hwnd]
																							str w23, [x19, WinWindow.width]
																							str w24, [x19, WinWindow.height]
																							str x26, [x19, WinWindow.input_ptr]

																							// Zero caller's WinInput if provided
																							cbz x26, .wc_cls
																							mov x9, x26
																							mov x10, WIN_INPUT_SIZE
																						.wc_zi:
																							str xzr, [x9], 8
																							subs x10, x10, 8
																							b.ne .wc_zi
																							str w23, [x26, WinInput.client_w]
																							str w24, [x26, WinInput.client_h]

																						.wc_cls:
																							add x9, sp, frame.wc
																							mov x10, w32.WndClassExA.SIZE
																						.wc_zc:
																							str xzr, [x9], 8
																							subs x10, x10, 8
																							b.ne .wc_zc

																							mov w9, w32.WndClassExA.SIZE
																							str w9,  [sp, frame.wc + w32.WndClassExA.cb_size]
																							mov w9, w32.CS_HREDRAW | w32.CS_VREDRAW
																							str w9,  [sp, frame.wc + w32.WndClassExA.style]
																							addr x9, default_wnd_proc
																							str x9,  [sp, frame.wc + w32.WndClassExA.lpfn_wnd_proc]
																							str x20, [sp, frame.wc + w32.WndClassExA.h_instance]
																							str x21, [sp, frame.wc + w32.WndClassExA.lpsz_class_name]

																							mov x0, 0
																							mov x1, w32.IDC_ARROW
																							call [iat_LoadCursorA] using x8
																							str x0,  [sp, frame.wc + w32.WndClassExA.h_cursor]

																							add x0, sp, frame.wc
																							call [iat_RegisterClassExA] using x8

																							str wzr, [sp, frame.rc + 0]
																							str wzr, [sp, frame.rc + 4]
																							str w23, [sp, frame.rc + 8]
																							str w24, [sp, frame.rc + 12]
																							add x0, sp, frame.rc
																							mov w1, w32.WS_OVERLAPPEDWINDOW
																							mov x2, 0
																							call [iat_AdjustWindowRect] using x8

																							ldr w6, [sp, frame.rc + 8]
																							ldr w9, [sp, frame.rc + 0]
																							sub w6, w6, w9              // full width
																							ldr w7, [sp, frame.rc + 12]
																							ldr w9, [sp, frame.rc + 4]
																							sub w7, w7, w9              // full height

																							str xzr, [sp, 0]            // hWndParent
																							str xzr, [sp, 8]            // hMenu
																							str x20, [sp, 16]           // hInstance
																							str x26, [sp, 24]           // lpParam = WinInput* (attached in WM_NCCREATE)
																							mov x0, 0
																							mov x1, x21
																							mov x2, x22
																							mov w3, w32.WS_OVERLAPPEDWINDOW
																							mov w4, w32.CW_USEDEFAULT
																							mov w5, w32.CW_USEDEFAULT
																							call [iat_CreateWindowExA] using x8
																							str x0, [x19, WinWindow.hwnd]
																							cbz x0, .wc_ret

																							cbz x26, .wc_show
																							mov w1, w32.GWLP_USERDATA
																							mov x2, x26
																							call [iat_SetWindowLongPtrA] using x8

																						.wc_show:
																							cbz w25, .wc_ok
																							ldr x0, [x19, WinWindow.hwnd]
																							mov w1, w32.SW_SHOW
																							call [iat_ShowWindow] using x8
																						.wc_ok:
																							ldr x0, [x19, WinWindow.hwnd]
																						.wc_ret:
																						end
																						ret

																						// destroy(x0 = WinWindow*) -> x0 = 1/0
																						align 4
																					destroy:
																						frame save x29, x30, x19 align 16
																							mov x19, x0
																							ldr x0, [x19, WinWindow.hwnd]
																							cbz x0, .wd_no
																							call [iat_DestroyWindow] using x8
																							cbz w0, .wd_no
																							str xzr, [x19, WinWindow.hwnd]
																							mov x0, 1
																							b .wd_ret
																						.wd_no:
																							mov x0, 0
																						.wd_ret:
																						end
																						ret

																						// set_title(x0 = WinWindow*, x1 = title_cstr) -> x0 = 1/0
																						align 4
																					set_title:
																						frame save x29, x30 align 16
																							ldr x0, [x0, WinWindow.hwnd]
																							call [iat_SetWindowTextA] using x8
																							cmp w0, 0
																							cset x0, ne
																						end
																						ret

																						// get_client_size(x0 = WinWindow*, x1 = w_out: *u32, x2 = h_out: *u32) -> x0 = 1/0
																						align 4
																					get_client_size:
																						frame save x29, x30, x19, x20, locals(rc: w32.Rect) align 16
																							mov x19, x1
																							mov x20, x2
																							ldr x0, [x0, WinWindow.hwnd]
																							add x1, sp, frame.rc
																							call [iat_GetClientRect] using x8
																							cbz w0, .wgcs_no
																							ldr w9,  [sp, frame.rc + w32.Rect.right]
																							ldr w10, [sp, frame.rc + w32.Rect.left]
																							sub w9, w9, w10
																							str w9, [x19]
																							ldr w9,  [sp, frame.rc + w32.Rect.bottom]
																							ldr w10, [sp, frame.rc + w32.Rect.top]
																							sub w9, w9, w10
																							str w9, [x20]
																							mov x0, 1
																							b .wgcs_ret
																						.wgcs_no:
																							mov x0, 0
																						.wgcs_ret:
																						end
																						ret

																						// poll_events(x0 = WinWindow*) -> w0 = 1 (continue running) or 0 (quit requested)
																						align 4
																					poll_events:
																						frame save x29, x30, x19, locals(msg: w32.Msg) align 16
																							mov x19, x0                 // WinWindow*
																						.wpe_lp:
																							add x0, sp, frame.msg
																							mov x1, 0
																							mov w2, 0
																							mov w3, 0
																							mov w4, w32.PM_REMOVE
																							call [iat_PeekMessageA] using x8
																							cbz w0, .wpe_chk_in
																							ldr w9, [sp, frame.msg + w32.Msg.message]
																							cmp w9, w32.WM_QUIT
																							b.eq .wpe_quit
																							add x0, sp, frame.msg
																							call [iat_TranslateMessage] using x8
																							add x0, sp, frame.msg
																							call [iat_DispatchMessageA] using x8
																							b .wpe_lp
																						.wpe_chk_in:
																							ldr x9, [x19, WinWindow.input_ptr]
																							cbz x9, .wpe_run
																							ldr w10, [x9, WinInput.quit_req]
																							cbnz w10, .wpe_quit
																						.wpe_run:
																							mov w0, 1
																							b .wpe_ret
																						.wpe_quit:
																							mov w0, 0
																						.wpe_ret:
																						end
																						ret

																						// wait_events(x0 = WinWindow*) -> w0 = 1 (message dispatched, continue) or 0 (WM_QUIT / error)
																						align 4
																					wait_events:
																						frame save x29, x30, x19, locals(msg: w32.Msg) align 16
																							mov x19, x0
																							add x0, sp, frame.msg
																							mov x1, 0
																							mov w2, 0
																							mov w3, 0
																							call [iat_GetMessageA] using x8
																							cmp w0, 0
																							b.le .wwe_quit              // 0 = WM_QUIT, -1 = error
																							add x0, sp, frame.msg
																							call [iat_TranslateMessage] using x8
																							add x0, sp, frame.msg
																							call [iat_DispatchMessageA] using x8
																							ldr x9, [x19, WinWindow.input_ptr]
																							cbz x9, .wwe_run
																							ldr w10, [x9, WinInput.quit_req]
																							cbnz w10, .wwe_quit
																						.wwe_run:
																							mov w0, 1
																							b .wwe_ret
																						.wwe_quit:
																							mov w0, 0
																						.wwe_ret:
																						end
																						ret

																						// send_msg(x0=hwnd, w1=msg, x2=wParam, x3=lParam) -> x0=LRESULT
																						align 4
																					send_msg:
																						tail [iat_SendMessageA] using x8

																						// post_msg(x0=hwnd, w1=msg, x2=wParam, x3=lParam) -> x0=1/0
																						align 4
																					post_msg:
																						frame save x29, x30 align 16
																							call [iat_PostMessageA] using x8
																							cmp w0, 0
																							cset x0, ne
																						end
																						ret

																						// get_dc(x0=hwnd) -> x0=hdc
																						align 4
																					get_dc:
																						frame save x29, x30 align 16
																							call [iat_GetDC] using x8
																						end
																						ret

																						// release_dc(x0=hwnd, x1=hdc) -> w0
																						align 4
																					release_dc:
																						frame save x29, x30 align 16
																							call [iat_ReleaseDC] using x8
																						end
																						ret

																					elseif_arch x86_64

																						// key_down(rcx = WinInput*, edx = vk_code) -> eax = 1 if held down, else 0
																						align 16
																					key_down:
																						and edx, 0xFF
																						movzx eax, byte [rcx + rdx + WIN_INPUT_KEYS_OFF]
																						ret

																						// default_wnd_proc(rcx=hwnd, edx=msg, r8=wParam, r9=lParam) -> rax=LRESULT
																						align 16
																					default_wnd_proc:
																						frame save rbx, r12, r13, r14, outargs 32 align 16
																							mov rbx, rcx                // hwnd
																							mov r12d, edx               // msg
																							mov r13, r8                 // wParam
																							mov r14, r9                 // lParam

																							// Early attachment during WM_NCCREATE before CreateWindowExA returns
																							cmp r12d, w32.WM_NCCREATE
																							jne .wp_get_ud
																							test r14, r14
																							jz .wp_def
																							mov r8, [r14 + w32.CreateStructA.lp_create_params]
																							test r8, r8
																							jz .wp_def
																							mov rcx, rbx
																							mov edx, w32.GWLP_USERDATA
																							call [iat_SetWindowLongPtrA] // advise:contract iat_SetWindowLongPtrA
																							jmp .wp_def

																						.wp_get_ud:
																							mov rcx, rbx
																							mov edx, w32.GWLP_USERDATA
																							call [iat_GetWindowLongPtrA] // advise:contract iat_GetWindowLongPtrA
																							mov r9, rax                 // WinInput* (or 0)

																							cmp r12d, w32.WM_DESTROY
																							je .wp_quit
																							cmp r12d, w32.WM_KEYDOWN
																							je .wp_keydown
																							cmp r12d, w32.WM_KEYUP
																							je .wp_keyup
																							cmp r12d, w32.WM_MOUSEMOVE
																							je .wp_mmove
																							cmp r12d, w32.WM_LBUTTONDOWN
																							je .wp_lbdn
																							cmp r12d, w32.WM_LBUTTONUP
																							je .wp_lbup
																							cmp r12d, w32.WM_RBUTTONDOWN
																							je .wp_rbdn
																							cmp r12d, w32.WM_RBUTTONUP
																							je .wp_rbup
																							cmp r12d, w32.WM_MBUTTONDOWN
																							je .wp_mbdn
																							cmp r12d, w32.WM_MBUTTONUP
																							je .wp_mbup
																							cmp r12d, 0x020B            // WM_XBUTTONDOWN
																							je .wp_xbdn
																							cmp r12d, 0x020C            // WM_XBUTTONUP
																							je .wp_xbup
																							cmp r12d, w32.WM_SETFOCUS
																							je .wp_focin
																							cmp r12d, w32.WM_KILLFOCUS
																							je .wp_focout
																							cmp r12d, w32.WM_SIZE
																							je .wp_size
																							jmp .wp_def

																						.wp_keydown:
																							test r9, r9
																							jz .wp_chk_esc
																							mov eax, r13d
																							and eax, 0xFF
																							mov byte [r9 + rax + WIN_INPUT_KEYS_OFF], 1
																						.wp_chk_esc:
																							cmp r13, w32.VK_ESCAPE
																							jne .wp_ret0
																						.wp_quit:
																							test r9, r9
																							jz .wp_pqm
																							mov dword [r9 + WinInput.quit_req], 1
																						.wp_pqm:
																							xor ecx, ecx
																							call [iat_PostQuitMessage] // advise:contract iat_PostQuitMessage
																							jmp .wp_ret0

																						.wp_keyup:
																							test r9, r9
																							jz .wp_ret0
																							mov eax, r13d
																							and eax, 0xFF
																							mov byte [r9 + rax + WIN_INPUT_KEYS_OFF], 0
																							jmp .wp_ret0

																						.wp_mmove:
																							test r9, r9
																							jz .wp_ret0
																							movsx eax, r14w
																							mov [r9 + WinInput.mouse_x], eax
																							mov rax, r14
																							shr rax, 16
																							movsx eax, ax
																							mov [r9 + WinInput.mouse_y], eax
																							jmp .wp_ret0

																						.wp_lbdn:
																							test r9, r9
																							jz .wp_ret0
																							or dword [r9 + WinInput.mouse_buttons], 1
																							jmp .wp_ret0

																						.wp_lbup:
																							test r9, r9
																							jz .wp_ret0
																							and dword [r9 + WinInput.mouse_buttons], -2
																							jmp .wp_ret0

																						.wp_rbdn:
																							test r9, r9
																							jz .wp_ret0
																							or dword [r9 + WinInput.mouse_buttons], 2
																							jmp .wp_ret0

																						.wp_rbup:
																							test r9, r9
																							jz .wp_ret0
																							and dword [r9 + WinInput.mouse_buttons], -3
																							jmp .wp_ret0

																						.wp_mbdn:
																							test r9, r9
																							jz .wp_ret0
																							or dword [r9 + WinInput.mouse_buttons], 4
																							jmp .wp_ret0

																						.wp_mbup:
																							test r9, r9
																							jz .wp_ret0
																							and dword [r9 + WinInput.mouse_buttons], -5
																							jmp .wp_ret0

																						.wp_xbdn:
																							test r9, r9
																							jz .wp_ret0
																							mov rax, r13
																							shr rax, 16
																							and eax, 0xFFFF
																							mov ecx, 8
																							cmp eax, 1
																							je .wp_xbdn_go
																							mov ecx, 16
																						.wp_xbdn_go:
																							or [r9 + WinInput.mouse_buttons], ecx
																							jmp .wp_ret0

																						.wp_xbup:
																							test r9, r9
																							jz .wp_ret0
																							mov rax, r13
																							shr rax, 16
																							and eax, 0xFFFF
																							mov ecx, 8
																							cmp eax, 1
																							je .wp_xbup_go
																							mov ecx, 16
																						.wp_xbup_go:
																							not ecx
																							and [r9 + WinInput.mouse_buttons], ecx
																							jmp .wp_ret0

																						.wp_focin:
																							test r9, r9
																							jz .wp_ret0
																							mov dword [r9 + WinInput._pad0], 1
																							jmp .wp_ret0

																						.wp_focout:
																							test r9, r9
																							jz .wp_ret0
																							mov dword [r9 + WinInput._pad0], 0
																							jmp .wp_ret0

																						.wp_size:
																							test r9, r9
																							jz .wp_ret0
																							mov eax, r14d
																							and eax, 0xFFFF
																							mov [r9 + WinInput.client_w], eax
																							mov eax, r14d
																							shr eax, 16
																							mov [r9 + WinInput.client_h], eax
																							mov dword [r9 + WinInput.resized], 1

																						.wp_ret0:
																							xor eax, eax
																							jmp .wp_done

																						.wp_def:
																							mov rcx, rbx
																							mov edx, r12d
																							mov r8, r13
																							mov r9, r14
																							call [iat_DefWindowProcA] // advise:contract iat_DefWindowProcA

																						.wp_done:
																						end
																						ret

																						// create(rcx=WinWindow*, rdx=hinst, r8=cls, r9=title,
																						//            [rsp+40]=client_w, [rsp+48]=client_h, [rsp+56]=show, [rsp+64]=WinInput*) -> rax=hwnd or 0
																						align 16
																					create:
																						// Capture pointer to stack args 5..8 before frame adjusts rsp
																						lea r10, [rsp + 40]
																						frame save rbx, rbp, rdi, rsi, r12, r13, r14, outargs 96, locals(rc: u32[4], wc: w32.WndClassExA, show_f: u32) align 16
																							mov rbx, rcx                // WinWindow*
																							mov r12, rdx                // hinst
																							mov r13, r8                 // cls
																							mov r14, r9                 // title
																							mov edi, [r10 + 0]          // client_w
																							mov esi, [r10 + 8]          // client_h
																							mov eax, [r10 + 16]         // show
																							mov [rsp + frame.show_f], eax
																							mov rbp, [r10 + 24]         // WinInput*

																							mov [rbx + WinWindow.hinst], r12
																							mov qword [rbx + WinWindow.hwnd], 0
																							mov [rbx + WinWindow.width], edi
																							mov [rbx + WinWindow.height], esi
																							mov [rbx + WinWindow.input_ptr], rbp

																							// Zero WinInput if provided (288B = 36 qwords)
																							test rbp, rbp
																							jz .wc_cls
																							xor ecx, ecx
																						.wc_zi:
																							cmp ecx, 36
																							jae .wc_zid
																							mov qword [rbp + rcx * 8], 0
																							add ecx, 1
																							jmp .wc_zi
																						.wc_zid:
																							mov [rbp + WinInput.client_w], edi
																							mov [rbp + WinInput.client_h], esi

																						.wc_cls:
																							// Zero WndClassExA (80B = 10 qwords)
																							lea r9, [rsp + frame.wc]
																							xor ecx, ecx
																						.wc_zc:
																							cmp ecx, 10
																							jae .wc_zcd
																							mov qword [r9 + rcx * 8], 0
																							add ecx, 1
																							jmp .wc_zc
																						.wc_zcd:
																							mov dword [rsp + frame.wc + w32.WndClassExA.cb_size], w32.WndClassExA.SIZE
																							mov dword [rsp + frame.wc + w32.WndClassExA.style], w32.CS_HREDRAW | w32.CS_VREDRAW
																							lea rax, [rel default_wnd_proc]
																							mov [rsp + frame.wc + w32.WndClassExA.lpfn_wnd_proc], rax
																							mov [rsp + frame.wc + w32.WndClassExA.h_instance], r12
																							mov [rsp + frame.wc + w32.WndClassExA.lpsz_class_name], r13

																							xor ecx, ecx
																							mov edx, w32.IDC_ARROW
																							call [iat_LoadCursorA] // advise:contract iat_LoadCursorA
																							mov [rsp + frame.wc + w32.WndClassExA.h_cursor], rax

																							lea rcx, [rsp + frame.wc]
																							call [iat_RegisterClassExA] // advise:contract iat_RegisterClassExA

																							mov dword [rsp + frame.rc + 0], 0
																							mov dword [rsp + frame.rc + 4], 0
																							mov [rsp + frame.rc + 8], edi
																							mov [rsp + frame.rc + 12], esi
																							lea rcx, [rsp + frame.rc]
																							mov edx, w32.WS_OVERLAPPEDWINDOW
																							xor r8d, r8d
																							call [iat_AdjustWindowRect] // advise:contract iat_AdjustWindowRect

																							mov eax, [rsp + frame.rc + 8]
																							sub eax, [rsp + frame.rc + 0]       // full width
																							mov edx, [rsp + frame.rc + 12]
																							sub edx, [rsp + frame.rc + 4]       // full height

																							// CreateWindowExA(0, cls, title, WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT,
																							//                 full_w, full_h, NULL, NULL, hinst, WinInput*)
																							mov dword [rsp + 32], w32.CW_USEDEFAULT
																							mov dword [rsp + 40], w32.CW_USEDEFAULT
																							mov [rsp + 48], eax
																							mov [rsp + 56], edx
																							mov qword [rsp + 64], 0             // hWndParent
																							mov qword [rsp + 72], 0             // hMenu
																							mov [rsp + 80], r12                 // hInstance
																							mov [rsp + 88], rbp                 // lpParam = WinInput*
																							xor ecx, ecx
																							mov rdx, r13
																							mov r8, r14
																							mov r9d, w32.WS_OVERLAPPEDWINDOW
																							call [iat_CreateWindowExA] // advise:contract iat_CreateWindowExA
																							mov [rbx + WinWindow.hwnd], rax
																							test rax, rax
																							jz .wc_ret

																							test rbp, rbp
																							jz .wc_show
																							mov rcx, rax
																							mov edx, w32.GWLP_USERDATA
																							mov r8, rbp
																							call [iat_SetWindowLongPtrA] // advise:contract iat_SetWindowLongPtrA

																						.wc_show:
																							cmp dword [rsp + frame.show_f], 0
																							jz .wc_ok
																							mov rcx, [rbx + WinWindow.hwnd]
																							mov edx, w32.SW_SHOW
																							call [iat_ShowWindow] // advise:contract iat_ShowWindow
																						.wc_ok:
																							mov rax, [rbx + WinWindow.hwnd]
																						.wc_ret:
																						end
																						ret

																						// destroy(rcx = WinWindow*) -> rax = 1/0
																						align 16
																					destroy:
																						frame save rbx, outargs 32 align 16
																							mov rbx, rcx
																							mov rcx, [rbx + WinWindow.hwnd]
																							test rcx, rcx
																							jz .wd_no
																							call [iat_DestroyWindow] // advise:contract iat_DestroyWindow
																							test eax, eax
																							jz .wd_no
																							mov qword [rbx + WinWindow.hwnd], 0
																							mov eax, 1
																							jmp .wd_ret
																						.wd_no:
																							xor eax, eax
																						.wd_ret:
																						end
																						ret

																						// set_title(rcx = WinWindow*, rdx = title_cstr) -> rax = 1/0
																						align 16
																					set_title:
																						frame outargs 32 align 16
																							mov rcx, [rcx + WinWindow.hwnd]
																							call [iat_SetWindowTextA] // advise:contract iat_SetWindowTextA
																							test eax, eax
																							setnz al
																							movzx eax, al
																						end
																						ret

																						// get_client_size(rcx = WinWindow*, rdx = w_out, r8 = h_out) -> rax = 1/0
																						align 16
																					get_client_size:
																						frame save rbx, r12, outargs 32, locals(rc: w32.Rect) align 16
																							mov rbx, rdx
																							mov r12, r8
																							mov rcx, [rcx + WinWindow.hwnd]
																							lea rdx, [rsp + frame.rc]
																							call [iat_GetClientRect] // advise:contract iat_GetClientRect
																							test eax, eax
																							jz .wgcs_no
																							mov eax, [rsp + frame.rc + w32.Rect.right]
																							sub eax, [rsp + frame.rc + w32.Rect.left]
																							mov [rbx], eax
																							mov eax, [rsp + frame.rc + w32.Rect.bottom]
																							sub eax, [rsp + frame.rc + w32.Rect.top]
																							mov [r12], eax
																							mov eax, 1
																							jmp .wgcs_ret
																						.wgcs_no:
																							xor eax, eax
																						.wgcs_ret:
																						end
																						ret

																						// poll_events(rcx = WinWindow*) -> eax = 1 (continue) or 0 (quit)
																						align 16
																					poll_events:
																						frame save rbx, outargs 48, locals(msg: w32.Msg) align 16
																							mov rbx, rcx
																						.wpe_lp:
																							lea rcx, [rsp + frame.msg]
																							xor edx, edx
																							xor r8d, r8d
																							xor r9d, r9d
																							mov dword [rsp + 32], w32.PM_REMOVE
																							call [iat_PeekMessageA] // advise:contract iat_PeekMessageA
																							test eax, eax
																							jz .wpe_chk_in
																							cmp dword [rsp + frame.msg + w32.Msg.message], w32.WM_QUIT
																							je .wpe_quit
																							lea rcx, [rsp + frame.msg]
																							call [iat_TranslateMessage] // advise:contract iat_TranslateMessage
																							lea rcx, [rsp + frame.msg]
																							call [iat_DispatchMessageA] // advise:contract iat_DispatchMessageA
																							jmp .wpe_lp
																						.wpe_chk_in:
																							mov rax, [rbx + WinWindow.input_ptr]
																							test rax, rax
																							jz .wpe_run
																							cmp dword [rax + WinInput.quit_req], 0
																							jnz .wpe_quit
																						.wpe_run:
																							mov eax, 1
																							jmp .wpe_ret
																						.wpe_quit:
																							xor eax, eax
																						.wpe_ret:
																						end
																						ret

																						// wait_events(rcx = WinWindow*) -> eax = 1 (continue) or 0 (WM_QUIT / error)
																						align 16
																					wait_events:
																						frame save rbx, outargs 32, locals(msg: w32.Msg) align 16
																							mov rbx, rcx
																							lea rcx, [rsp + frame.msg]
																							xor edx, edx
																							xor r8d, r8d
																							xor r9d, r9d
																							call [iat_GetMessageA] // advise:contract iat_GetMessageA
																							test eax, eax
																							jle .wwe_quit
																							lea rcx, [rsp + frame.msg]
																							call [iat_TranslateMessage] // advise:contract iat_TranslateMessage
																							lea rcx, [rsp + frame.msg]
																							call [iat_DispatchMessageA] // advise:contract iat_DispatchMessageA
																							mov rax, [rbx + WinWindow.input_ptr]
																							test rax, rax
																							jz .wwe_run
																							cmp dword [rax + WinInput.quit_req], 0
																							jnz .wwe_quit
																						.wwe_run:
																							mov eax, 1
																							jmp .wwe_ret
																						.wwe_quit:
																							xor eax, eax
																						.wwe_ret:
																						end
																						ret

																						align 16
																					send_msg:
																						frame outargs 32 align 16
																							call [iat_SendMessageA] // advise:contract iat_SendMessageA
																						end
																						ret

																						align 16
																					post_msg:
																						frame outargs 32 align 16
																							call [iat_PostMessageA] // advise:contract iat_PostMessageA
																							test eax, eax
																							setnz al
																							movzx eax, al
																						end
																						ret

																						align 16
																					get_dc:
																						frame outargs 32 align 16
																							call [iat_GetDC] // advise:contract iat_GetDC
																						end
																						ret

																						align 16
																					release_dc:
																						frame outargs 32 align 16
																							call [iat_ReleaseDC] // advise:contract iat_ReleaseDC
																						end
																						ret

																					else
																						assert 0
																				end

																				end

																				// ---- Composable PE32+ Import Regions for USER32.dll (shared by ARM64 & AMD64) ----
																				dll_import u32, "USER32.dll"
																					RegisterClassExA
																					AdjustWindowRect
																					CreateWindowExA
																					DestroyWindow
																					ShowWindow
																					SetWindowTextA
																					GetClientRect
																					PeekMessageA
																					GetMessageA
																					TranslateMessage
																					DispatchMessageA
																					DefWindowProcA
																					PostQuitMessage
																					SendMessageA
																					PostMessageA
																					SetWindowLongPtrA
																					GetWindowLongPtrA
																					LoadCursorA
																					GetDC
																					ReleaseDC
																				end

																				region iat, align=8
																					emit u32_iat
																				end

																				region idt, align=4
																					emit u32_idt
																				end

																				region rdata, align=8
																					emit u32_rdata
																				end
