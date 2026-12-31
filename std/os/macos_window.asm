// std/os/macos_window.asm — Layer 2: Dual-Arch macOS AppKit/Cocoa Window, CSD, NSVisualEffectView Blur & CGImage Presenter
// Targets: `darwin_a64` (Apple Silicon ARM64) & `darwin_x64` (macOS x86-64).
// Dependencies: Layer 0 (std/abi/darwin.asm, std/abi/window.asm).
// Zero hidden mutable globals; 100% PIC; 0 bytes emitted on import.
// Calls AppKit/CoreGraphics/libobjc via caller-provided DarwinProcs* table (WinConfig.platform_ctx),
// statically contract-verified across both darwin_a64 and darwin_x64.

module_version 1, 0, 0

import "../abi/darwin.asm" as dar
import "../abi/window.asm" as wabi

// Optional extended CoreGraphics function table (48 bytes; all slots nullable).
// Passed via macos_window.set_ext_procs() to enable sRGB CGColorSpace, cursor lock, and pointer warp
// while keeping legacy 112-byte DarwinProcs callers 100% backwards-compatible.
struct MacExtProcs, layout=c
	cg_color_space_create_with_name: u64 // +0  CGColorSpaceRef (*)(CFStringRef name)
	k_cg_color_space_srgb:           u64 // +8  const CFStringRef* (address of _kCGColorSpaceSRGB global; nullable; falls back to NSString "kCGColorSpaceSRGB")
	cg_associate_mouse:              u64 // +16 CGError (*)(boolean_t connected)
	cg_warp_mouse:                   u64 // +24 CGError (*)(CGPoint newCursorPosition)
	cg_display_hide_cursor:          u64 // +32 CGError (*)(CGDirectDisplayID)
	cg_display_show_cursor:          u64 // +40 CGError (*)(CGDirectDisplayID)
end
assert MacExtProcs.SIZE == 48

// Caller-owned macOS Cocoa window backend state (128 bytes, embedded in Window.backend_storage)
struct MacWindowState, layout=c
	procs:            u64       // +0  const DarwinProcs*
	ns_app:           u64       // +8  NSApplication*
	ns_win:           u64       // +16 NSWindow*
	effect_view:      u64       // +24 NSVisualEffectView* (0 if no backdrop blur)
	content_view:     u64       // +32 child NSView* hosting CALayer for CGImage contents
	content_layer:    u64       // +40 CALayer*
	last_down_event:  u64       // +48 retained NSEvent* from last LeftMouseDown (for performWindowDragWithEvent:)
	width:            u32       // +56 client width px
	height:           u32       // +60 client height px
	state:            u32       // +64 WIN_STATE_* bitmask
	blur_active:      u32       // +68 1 if NSVisualEffectView attached
	cfg_flags:        u32       // +72 saved WIN_CFG_*
	backdrop:         u32       // +76 requested WIN_BLUR_*
	sel_send_event:   u64       // +80 cached SEL "sendEvent:"
	sel_next_event:   u64       // +88 cached SEL "nextEventMatchingMask:untilDate:inMode:dequeue:"
	ext_procs:        u64       // +96 optional const MacExtProcs* (nullable)
	backing_scale_q8: u32       // +104 HiDPI backing scale Q24.8 (256=1.0x, 512=2.0x)
	cursor_mode:      u32       // +108 CURSOR_MODE_* (0=NORMAL, 1=HIDDEN, 2=LOCKED)
	last_mx:          i32       // +112 last pointer X (top-left client coords)
	last_my:          i32       // +116 last pointer Y (top-left client coords)
	custom_cursor:    u64       // +120 retained custom NSCursor* (0 if none)
end
assert MacWindowState.SIZE == 128
assert MacWindowState.procs == 0
assert MacWindowState.ns_win == 16
assert MacWindowState.content_layer == 40
assert MacWindowState.last_down_event == 48
assert MacWindowState.state == 64
assert MacWindowState.blur_active == 68
assert MacWindowState.ext_procs == 96
assert MacWindowState.backing_scale_q8 == 104

if_abi darwin

	struct _Snapshot, layout=c
		owner: u64
		send: u64
		release_sel: u64
	end

	// ---- Typed Darwin Callback Contracts ----
	contract cb_dar_0
		callback
			inputs    none
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end

		contract cb_dar_1
			callback
				inputs    abi.arg0
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			contract cb_dar_2
				callback
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end

				contract cb_dar_3
					callback
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   abi.ret0
						clobbers  abi.volatile, flags
						stack_max 0
						stack_net 0
					end

					contract cb_dar_4
						callback
							inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end

						contract cb_dar_5
							callback
								inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
								outputs   abi.ret0
								clobbers  abi.volatile, flags
								stack_max 0
								stack_net 0
							end

							contract cb_dar_6
								callback
									inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
									outputs   abi.ret0
									clobbers  abi.volatile, flags
									stack_max 0
									stack_net 0
								end

								// ---- Internal Ring-Buffer Push Contract ----
								contract evq_push
									inputs    abi.arg0, abi.arg1
									clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, flags
									stack_max 0
									stack_net 0
								end

								// ---- Public macOS Backend Contracts (all <= 4 GP args!) ----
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
									stack_max 224
									stack_net 0
								end

								contract pump
									inputs    abi.arg0, abi.arg1
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 256
									stack_net 0
								end

								contract _snapshot_provider
									inputs abi.arg0, abi.arg1
									outputs abi.ret0
									clobbers abi.volatile, abi.lr, flags
									stack_max 96
									stack_net 0
								end

								contract _release_snapshot
									inputs abi.arg0, abi.arg1, abi.arg2
									clobbers abi.volatile, abi.lr, flags
									stack_max 32
									stack_net 0
								end
								contract present
									inputs    abi.arg0, abi.arg1, abi.arg2
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 256
									stack_net 0
								end

								contract set_title
									inputs    abi.arg0, abi.arg1
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 128
									stack_net 0
								end

								contract op
									inputs    abi.arg0, abi.arg1, abi.arg2
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 256
									stack_net 0
								end

								contract wait_events
									inputs    abi.arg0, abi.arg1
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 160
									stack_net 0
								end

								contract system_appearance
									inputs    abi.arg0, abi.arg1
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 160
									stack_net 0
								end

								contract clipboard_set
									inputs    abi.arg0, abi.arg1, abi.arg2
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 160
									stack_net 0
								end

								contract clipboard_get
									inputs    abi.arg0, abi.arg1, abi.arg2
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 160
									stack_net 0
								end

								contract close
									inputs    abi.arg0
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 112
									stack_net 0
								end

								region text, align=16

								// set_ext_procs(arg0=MacWindowState*, arg1=const MacExtProcs*) -> ret0=WIN_OK / WIN_EINVAL
								set_ext_procs:
									if_arch x86_64
										test rdi, rdi
										jz .msep_bad_x64
										mov [rdi + MacWindowState.ext_procs], rsi
										xor eax, eax
										ret
									.msep_bad_x64:
										mov rax, wabi.WIN_EINVAL
										ret
									elseif_arch aarch64
										cbz x0, .msep_bad_a64
										str x1, [x0, MacWindowState.ext_procs]
										mov x0, 0
										ret
									.msep_bad_a64:
										mov x0, wabi.WIN_EINVAL
										ret
									end

									// open(arg0=MacWindowState*, arg1=const WinConfig*, arg2=WinEventQueue*) -> ret0=WIN_OK / negative err
								open:
									if_arch x86_64
										frame save rbx, rbp, r12, r13, r14, locals(pool: u64, style: u64, rect: dar.CGRect), outargs 32, align 16
											mov rbx, rdi                                    // mac_win
											mov r12, rsi                                    // cfg
											mov rax, wabi.WIN_EINVAL
											test rbx, rbx
											jz .mo_done_x64
											test r12, r12
											jz .mo_done_x64
											mov r13, [r12 + wabi.WinConfig.platform_ctx]    // procs = DarwinProcs*
											test r13, r13
											jz .mo_done_x64
											cmp qword [r13 + dar.DarwinProcs.objc_get_class], 0
											je .mo_done_x64
											cmp qword [r13 + dar.DarwinProcs.sel_register_name], 0
											je .mo_done_x64
											cmp qword [r13 + dar.DarwinProcs.objc_msg_send], 0
											je .mo_done_x64

											// Zero MacWindowState & store procs/dims/cfg
											mov [rbx + MacWindowState.procs], r13
											mov qword [rbx + MacWindowState.ns_app], 0
											mov qword [rbx + MacWindowState.ns_win], 0
											mov qword [rbx + MacWindowState.effect_view], 0
											mov qword [rbx + MacWindowState.content_view], 0
											mov qword [rbx + MacWindowState.content_layer], 0
											mov qword [rbx + MacWindowState.last_down_event], 0
											mov eax, [r12 + wabi.WinConfig.width]
											mov [rbx + MacWindowState.width], eax
											mov ecx, [r12 + wabi.WinConfig.height]
											mov [rbx + MacWindowState.height], ecx
											mov eax, [r12 + wabi.WinConfig.flags]
											mov [rbx + MacWindowState.cfg_flags], eax
											mov eax, [r12 + wabi.WinConfig.backdrop]
											mov [rbx + MacWindowState.backdrop], eax
											mov dword [rbx + MacWindowState.blur_active], 0
											mov dword [rbx + MacWindowState.state], wabi.WIN_STATE_CSD
											mov dword [rbx + MacWindowState.backing_scale_q8], wabi.WIN_SCALE_1X
											mov dword [rbx + MacWindowState.cursor_mode], 0
											mov dword [rbx + MacWindowState.last_mx], 0
											mov dword [rbx + MacWindowState.last_my], 0
											mov qword [rbx + MacWindowState.custom_cursor], 0

											// Optional autorelease pool push
											mov qword [rsp + frame.pool], 0
											mov rax, [r13 + dar.DarwinProcs.autorelease_pool_push]
											test rax, rax
											jz .mo_app_x64
											call rax                                        // advise:contract cb_dar_0
											mov [rsp + frame.pool], rax

										.mo_app_x64:
											// ns_app = [NSApplication sharedApplication]
											lea rdi, [rel mac_cls_nsapp]
											mov rax, [r13 + dar.DarwinProcs.objc_get_class]
											call rax                                        // advise:contract cb_dar_1
											mov r14, rax
											lea rdi, [rel mac_sel_shared_app]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											mov [rbx + MacWindowState.ns_app], rax
											mov r14, rax                                    // ns_app
											test r14, r14
											jz .mo_io_x64

											// [ns_app setActivationPolicy:0]; [ns_app finishLaunching]
											lea rdi, [rel mac_sel_set_act_pol]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											xor edx, edx
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3

											lea rdi, [rel mac_sel_finish_launch]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2

											// Cache sendEvent: and nextEventMatchingMask:untilDate:inMode:dequeue:
											lea rdi, [rel mac_sel_send_event]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov [rbx + MacWindowState.sel_send_event], rax

											lea rdi, [rel mac_sel_next_event]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov [rbx + MacWindowState.sel_next_event], rax

											// Build CGRect(0.0, 0.0, (f64)width, (f64)height) on stack
											xorps xmm0, xmm0
											movsd [rsp + frame.rect + dar.CGRect.x], xmm0
											movsd [rsp + frame.rect + dar.CGRect.y], xmm0
											mov eax, [rbx + MacWindowState.width]
											cvtsi2sd xmm0, rax
											movsd [rsp + frame.rect + dar.CGRect.width], xmm0
											mov eax, [rbx + MacWindowState.height]
											cvtsi2sd xmm0, rax
											movsd [rsp + frame.rect + dar.CGRect.height], xmm0

											// win = [[NSWindow alloc] initWithContentRect:rect styleMask:style backing:2 defer:0]
											lea rdi, [rel mac_cls_nswin]
											mov rax, [r13 + dar.DarwinProcs.objc_get_class]
											call rax                                        // advise:contract cb_dar_1
											mov rbp, rax
											lea rdi, [rel mac_sel_alloc]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											mov rbp, rax                                    // alloc'd NSWindow
											test rbp, rbp
											jz .mo_io_x64

											lea rdi, [rel mac_sel_init_rect]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											// darwin_x64 ABI: 32-byte CGRect passed by value on outgoing stack [rsp+0..31]!
											mov rcx, [rsp + frame.rect + 0]
											mov [rsp + 0], rcx
											mov rcx, [rsp + frame.rect + 8]
											mov [rsp + 8], rcx
											mov rcx, [rsp + frame.rect + 16]
											mov [rsp + 16], rcx
											mov rcx, [rsp + frame.rect + 24]
											mov [rsp + 24], rcx
											mov rdi, rbp
											mov rsi, rax
											mov edx, dar.NS_WINDOW_STYLE_CSD_DEFAULT
											test dword [rbx + MacWindowState.cfg_flags], wabi.WIN_CFG_SSD
											jz .mo_style_ok_x64
											mov edx, dar.NS_WINDOW_STYLE_TITLED | dar.NS_WINDOW_STYLE_CLOSABLE | dar.NS_WINDOW_STYLE_MINIATURIZABLE | dar.NS_WINDOW_STYLE_RESIZABLE
											mov dword [rbx + MacWindowState.state], 0
										.mo_style_ok_x64:
											mov ecx, dar.NS_BACKING_STORE_BUFFERED
											xor r8d, r8d
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_5
											mov [rbx + MacWindowState.ns_win], rax
											mov rbp, rax
											test rbp, rbp
											jz .mo_io_x64

											// [win setReleasedWhenClosed:NO] so user close does not over-release ns_win
											lea rdi, [rel mac_sel_set_rel_close]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											xor edx, edx
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3

											// CSD chrome: transparent titlebar + hidden title
											test dword [rbx + MacWindowState.state], wabi.WIN_STATE_CSD
											jz .mo_blur_x64
											lea rdi, [rel mac_sel_set_tb_trans]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											mov edx, 1
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3

											lea rdi, [rel mac_sel_set_title_vis]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											mov edx, dar.NS_WINDOW_TITLE_HIDDEN
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3

										.mo_blur_x64:
											// Optional NSVisualEffectView backdrop blur
											cmp dword [rbx + MacWindowState.backdrop], wabi.WIN_BLUR_NONE
											je .mo_content_x64
											lea rdi, [rel mac_cls_nsvev]
											mov rax, [r13 + dar.DarwinProcs.objc_get_class]
											call rax                                        // advise:contract cb_dar_1
											test rax, rax
											jz .mo_content_x64
											mov r14, rax
											lea rdi, [rel mac_sel_alloc]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											mov r14, rax
											lea rdi, [rel mac_sel_init_frame]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rcx, [rsp + frame.rect + 0]
											mov [rsp + 0], rcx
											mov rcx, [rsp + frame.rect + 8]
											mov [rsp + 8], rcx
											mov rcx, [rsp + frame.rect + 16]
											mov [rsp + 16], rcx
											mov rcx, [rsp + frame.rect + 24]
											mov [rsp + 24], rcx
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											mov [rbx + MacWindowState.effect_view], rax
											mov r14, rax
											test r14, r14
											jz .mo_content_x64

											// [vev setBlendingMode:BehindWindow(0)]; [vev setState:Active(1)]; [vev setMaterial:...]
											lea rdi, [rel mac_sel_set_blend]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											xor edx, edx
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3

											lea rdi, [rel mac_sel_set_state]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov edx, dar.NS_VISUAL_EFFECT_STATE_ACTIVE
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3

											lea rdi, [rel mac_sel_set_material]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov edx, dar.NS_VISUAL_EFFECT_MATERIAL_HUD_WINDOW
											cmp dword [rbx + MacWindowState.backdrop], wabi.WIN_BLUR_MICA
											jne .mo_mat_chk_x64
											mov edx, dar.NS_VISUAL_EFFECT_MATERIAL_UNDER_WINDOW
											jmp .mo_mat_go_x64
										.mo_mat_chk_x64:
											cmp dword [rbx + MacWindowState.backdrop], wabi.WIN_BLUR_TABBED
											jne .mo_mat_go_x64
											mov edx, dar.NS_VISUAL_EFFECT_MATERIAL_SIDEBAR
										.mo_mat_go_x64:
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3

											// [win setOpaque:NO]; [win setContentView:vev]
											lea rdi, [rel mac_sel_set_opaque]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											xor edx, edx
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3

											lea rdi, [rel mac_sel_set_content]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											mov rdx, r14
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
											mov dword [rbx + MacWindowState.blur_active], 1

										.mo_content_x64:
											// Create layer-backed content NSView (on top of NSVisualEffectView if blur active)
											lea rdi, [rel mac_cls_nsview]
											mov rax, [r13 + dar.DarwinProcs.objc_get_class]
											call rax                                        // advise:contract cb_dar_1
											mov r14, rax
											lea rdi, [rel mac_sel_alloc]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											mov r14, rax
											lea rdi, [rel mac_sel_init_frame]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rcx, [rsp + frame.rect + 0]
											mov [rsp + 0], rcx
											mov rcx, [rsp + frame.rect + 8]
											mov [rsp + 8], rcx
											mov rcx, [rsp + frame.rect + 16]
											mov [rsp + 16], rcx
											mov rcx, [rsp + frame.rect + 24]
											mov [rsp + 24], rcx
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											mov [rbx + MacWindowState.content_view], rax
											mov r14, rax

											// [content_view setWantsLayer:YES]; layer = [content_view layer]
											lea rdi, [rel mac_sel_wants_layer]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov edx, 1
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3

											lea rdi, [rel mac_sel_layer]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											mov [rbx + MacWindowState.content_layer], rax

											// Attach content_view either as subview of effect_view or as window contentView
											cmp qword [rbx + MacWindowState.effect_view], 0
											je .mo_set_cv_x64
											lea rdi, [rel mac_sel_add_subview]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, [rbx + MacWindowState.effect_view]
											mov rsi, rax
											mov rdx, r14
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
											jmp .mo_show_x64
										.mo_set_cv_x64:
											lea rdi, [rel mac_sel_set_content]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											mov rdx, r14
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3

										.mo_show_x64:
											// Attach NSTrackingArea (options=0x221) on content_view for EV_POINTER_LEAVE
											lea rdi, [rel mac_cls_nstrack]
											mov rax, [r13 + dar.DarwinProcs.objc_get_class]
											call rax                                        // advise:contract cb_dar_1
											test rax, rax
											jz .mo_ta_done_x64
											mov r12, rax
											lea rdi, [rel mac_sel_alloc]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r12
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											test rax, rax
											jz .mo_ta_done_x64
											mov r12, rax
											lea rdi, [rel mac_sel_init_ta]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											xor ecx, ecx
											mov [rsp + 0], rcx
											mov [rsp + 8], rcx
											mov [rsp + 16], rcx
											mov [rsp + 24], rcx
											mov rdi, r12
											mov rsi, rax
											mov edx, dar.NS_TRACKING_AREA_DEFAULT
											mov rcx, [rbx + MacWindowState.content_view]
											xor r8d, r8d
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_5
											test rax, rax
											jz .mo_ta_done_x64
											mov r12, rax
											lea rdi, [rel mac_sel_add_ta]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, [rbx + MacWindowState.content_view]
											mov rsi, rax
											mov rdx, r12
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
											lea rdi, [rel mac_sel_release]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r12
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
										.mo_ta_done_x64:
											test dword [rbx + MacWindowState.cfg_flags], wabi.WIN_CFG_HIDDEN
											jnz .mo_ok_x64
											lea rdi, [rel mac_sel_make_key]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											xor edx, edx
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
											or dword [rbx + MacWindowState.state], wabi.WIN_STATE_FOCUSED

										.mo_ok_x64:
											// Query initial [ns_win backingScaleFactor] -> backing_scale_q8 (256=1.0x)
											lea rdi, [rel mac_sel_backing_scale]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											movsd [rsp + frame.rect], xmm0
											mov eax, 256
											cvtsi2sd xmm1, rax
											mulsd xmm0, xmm1
											cvtsd2si eax, xmm0
											cmp eax, 64
											jb .mo_sc_def_x64
											cmp eax, 2048
											ja .mo_sc_def_x64
											mov [rbx + MacWindowState.backing_scale_q8], eax
											cmp qword [rbx + MacWindowState.content_layer], 0
											je .mo_sc_def_x64
											lea rdi, [rel mac_sel_set_cscale]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, [rbx + MacWindowState.content_layer]
											mov rsi, rax
											movsd xmm0, [rsp + frame.rect]
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
										.mo_sc_def_x64:
											xor eax, eax
											jmp .mo_pop_x64
										.mo_io_x64:
											mov rax, wabi.WIN_EIO
										.mo_pop_x64:
											mov r14, rax
											mov rdi, [rsp + frame.pool]
											test rdi, rdi
											jz .mo_ret_x64
											mov rax, [r13 + dar.DarwinProcs.autorelease_pool_pop]
											test rax, rax
											jz .mo_ret_x64
											call rax                                        // advise:contract cb_dar_1
										.mo_ret_x64:
											mov rax, r14
										.mo_done_x64:
										end
										ret
									elseif_arch aarch64
										frame save x30, x19, x20, x21, x22, x23, locals(pool: u64, rect: dar.CGRect), align 16
											mov x19, x0                                     // mac_win
											mov x20, x1                                     // cfg
											mov x0, wabi.WIN_EINVAL
											cbz x19, .mo_done_a64
											cbz x20, .mo_done_a64
											ldr x21, [x20, wabi.WinConfig.platform_ctx]     // procs
											cbz x21, .mo_done_a64
											ldr x9, [x21, dar.DarwinProcs.objc_get_class]
											cbz x9, .mo_done_a64
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											cbz x9, .mo_done_a64
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											cbz x9, .mo_done_a64

											str x21, [x19, MacWindowState.procs]
											str xzr, [x19, MacWindowState.ns_app]
											str xzr, [x19, MacWindowState.ns_win]
											str xzr, [x19, MacWindowState.effect_view]
											str xzr, [x19, MacWindowState.content_view]
											str xzr, [x19, MacWindowState.content_layer]
											str xzr, [x19, MacWindowState.last_down_event]
											ldr w9, [x20, wabi.WinConfig.width]
											str w9, [x19, MacWindowState.width]
											ldr w9, [x20, wabi.WinConfig.height]
											str w9, [x19, MacWindowState.height]
											ldr w9, [x20, wabi.WinConfig.flags]
											str w9, [x19, MacWindowState.cfg_flags]
											ldr w9, [x20, wabi.WinConfig.backdrop]
											str w9, [x19, MacWindowState.backdrop]
											str wzr, [x19, MacWindowState.blur_active]
											mov w9, wabi.WIN_STATE_CSD
											str w9, [x19, MacWindowState.state]
											mov w9, wabi.WIN_SCALE_1X
											str w9, [x19, MacWindowState.backing_scale_q8]
											str wzr, [x19, MacWindowState.cursor_mode]
											str wzr, [x19, MacWindowState.last_mx]
											str wzr, [x19, MacWindowState.last_my]
											str xzr, [x19, MacWindowState.custom_cursor]

											str xzr, [sp, frame.pool]
											ldr x9, [x21, dar.DarwinProcs.autorelease_pool_push]
											cbz x9, .mo_app_a64
											blr x9                                          // advise:contract cb_dar_0
											str x0, [sp, frame.pool]

										.mo_app_a64:
											adr x0, mac_cls_nsapp
											ldr x9, [x21, dar.DarwinProcs.objc_get_class]
											blr x9                                          // advise:contract cb_dar_1
											mov x22, x0
											adr x0, mac_sel_shared_app
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											str x0, [x19, MacWindowState.ns_app]
											mov x22, x0
											cbz x22, .mo_io_a64

											adr x0, mac_sel_set_act_pol
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											mov x2, 0
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3

											adr x0, mac_sel_finish_launch
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2

											adr x0, mac_sel_send_event
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											str x0, [x19, MacWindowState.sel_send_event]

											adr x0, mac_sel_next_event
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											str x0, [x19, MacWindowState.sel_next_event]

											// Populate CGRect(0, 0, (f64)width, (f64)height) in frame.rect
											str xzr, [sp, frame.rect + dar.CGRect.x]
											str xzr, [sp, frame.rect + dar.CGRect.y]
											ldr w9, [x19, MacWindowState.width]
											ucvtf d0, w9
											str d0, [sp, frame.rect + dar.CGRect.width]
											ldr w9, [x19, MacWindowState.height]
											ucvtf d0, w9
											str d0, [sp, frame.rect + dar.CGRect.height]

											adr x0, mac_cls_nswin
											ldr x9, [x21, dar.DarwinProcs.objc_get_class]
											blr x9                                          // advise:contract cb_dar_1
											mov x23, x0
											adr x0, mac_sel_alloc
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x23
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											mov x23, x0
											cbz x23, .mo_io_a64

											adr x0, mac_sel_init_rect
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x23
											// darwin_a64 ABI: CGRect passed as HFA in d0..d3; integer args stay in x2..x4!
											ldr d0, [sp, frame.rect + 0]
											ldr d1, [sp, frame.rect + 8]
											ldr d2, [sp, frame.rect + 16]
											ldr d3, [sp, frame.rect + 24]
											mov x2, dar.NS_WINDOW_STYLE_CSD_DEFAULT
											ldr w9, [x19, MacWindowState.cfg_flags]
											tst w9, wabi.WIN_CFG_SSD
											b.eq .mo_style_ok_a64
											mov x2, dar.NS_WINDOW_STYLE_TITLED | dar.NS_WINDOW_STYLE_CLOSABLE | dar.NS_WINDOW_STYLE_MINIATURIZABLE | dar.NS_WINDOW_STYLE_RESIZABLE
											str wzr, [x19, MacWindowState.state]
										.mo_style_ok_a64:
											mov x3, dar.NS_BACKING_STORE_BUFFERED
											mov x4, 0
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_5
											str x0, [x19, MacWindowState.ns_win]
											mov x23, x0
											cbz x23, .mo_io_a64

											// [win setReleasedWhenClosed:NO] so user close does not over-release ns_win
											adr x0, mac_sel_set_rel_close
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x23
											mov x2, 0
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3

											ldr w9, [x19, MacWindowState.state]
											tst w9, wabi.WIN_STATE_CSD
											b.eq .mo_blur_a64
											adr x0, mac_sel_set_tb_trans
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x23
											mov x2, 1
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3

											adr x0, mac_sel_set_title_vis
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x23
											mov x2, dar.NS_WINDOW_TITLE_HIDDEN
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3

										.mo_blur_a64:
											ldr w9, [x19, MacWindowState.backdrop]
											cbz w9, .mo_content_a64
											adr x0, mac_cls_nsvev
											ldr x9, [x21, dar.DarwinProcs.objc_get_class]
											blr x9                                          // advise:contract cb_dar_1
											cbz x0, .mo_content_a64
											mov x22, x0
											adr x0, mac_sel_alloc
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											mov x22, x0
											adr x0, mac_sel_init_frame
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr d0, [sp, frame.rect + 0]
											ldr d1, [sp, frame.rect + 8]
											ldr d2, [sp, frame.rect + 16]
											ldr d3, [sp, frame.rect + 24]
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											str x0, [x19, MacWindowState.effect_view]
											mov x22, x0
											cbz x22, .mo_content_a64

											adr x0, mac_sel_set_blend
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											mov x2, 0
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3

											adr x0, mac_sel_set_state
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											mov x2, dar.NS_VISUAL_EFFECT_STATE_ACTIVE
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3

											adr x0, mac_sel_set_material
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											mov x2, dar.NS_VISUAL_EFFECT_MATERIAL_HUD_WINDOW
											ldr w9, [x19, MacWindowState.backdrop]
											cmp w9, wabi.WIN_BLUR_MICA
											b.ne .mo_mat_chk_a64
											mov x2, dar.NS_VISUAL_EFFECT_MATERIAL_UNDER_WINDOW
											b .mo_mat_go_a64
										.mo_mat_chk_a64:
											cmp w9, wabi.WIN_BLUR_TABBED
											b.ne .mo_mat_go_a64
											mov x2, dar.NS_VISUAL_EFFECT_MATERIAL_SIDEBAR
										.mo_mat_go_a64:
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3

											adr x0, mac_sel_set_opaque
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x23
											mov x2, 0
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3

											adr x0, mac_sel_set_content
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x23
											mov x2, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3
											mov w9, 1
											str w9, [x19, MacWindowState.blur_active]

										.mo_content_a64:
											adr x0, mac_cls_nsview
											ldr x9, [x21, dar.DarwinProcs.objc_get_class]
											blr x9                                          // advise:contract cb_dar_1
											mov x22, x0
											adr x0, mac_sel_alloc
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											mov x22, x0
											adr x0, mac_sel_init_frame
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr d0, [sp, frame.rect + 0]
											ldr d1, [sp, frame.rect + 8]
											ldr d2, [sp, frame.rect + 16]
											ldr d3, [sp, frame.rect + 24]
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											str x0, [x19, MacWindowState.content_view]
											mov x22, x0

											adr x0, mac_sel_wants_layer
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											mov x2, 1
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3

											adr x0, mac_sel_layer
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											str x0, [x19, MacWindowState.content_layer]

											ldr x9, [x19, MacWindowState.effect_view]
											cbz x9, .mo_set_cv_a64
											adr x0, mac_sel_add_subview
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											ldr x0, [x19, MacWindowState.effect_view]
											mov x2, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3
											b .mo_show_a64
										.mo_set_cv_a64:
											adr x0, mac_sel_set_content
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x23
											mov x2, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3

										.mo_show_a64:
											// Attach NSTrackingArea (options=0x221) on content_view for EV_POINTER_LEAVE
											adr x0, mac_cls_nstrack
											ldr x9, [x21, dar.DarwinProcs.objc_get_class]
											blr x9                                          // advise:contract cb_dar_1
											cbz x0, .mo_ta_done_a64
											mov x20, x0
											adr x0, mac_sel_alloc
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x20
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											cbz x0, .mo_ta_done_a64
											mov x20, x0
											adr x0, mac_sel_init_ta
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x20
											fmov d0, xzr
											fmov d1, xzr
											fmov d2, xzr
											fmov d3, xzr
											mov x2, dar.NS_TRACKING_AREA_DEFAULT
											ldr x3, [x19, MacWindowState.content_view]
											mov x4, 0
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_5
											cbz x0, .mo_ta_done_a64
											mov x20, x0
											adr x0, mac_sel_add_ta
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											ldr x0, [x19, MacWindowState.content_view]
											mov x2, x20
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3
											adr x0, mac_sel_release
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x20
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
										.mo_ta_done_a64:
											ldr w9, [x19, MacWindowState.cfg_flags]
											tst w9, wabi.WIN_CFG_HIDDEN
											b.ne .mo_ok_a64
											adr x0, mac_sel_make_key
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x23
											mov x2, 0
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3
											ldr w9, [x19, MacWindowState.state]
											orr w9, w9, wabi.WIN_STATE_FOCUSED
											str w9, [x19, MacWindowState.state]

										.mo_ok_a64:
											// Query initial [ns_win backingScaleFactor] -> backing_scale_q8 (256=1.0x)
											adr x0, mac_sel_backing_scale
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x23
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											str d0, [sp, frame.rect]
											mov w9, 256
											ucvtf d1, w9
											fmul d0, d0, d1
											fcvtnu w9, d0
											cmp w9, 64
											b.lo .mo_sc_def_a64
											cmp w9, 2048
											b.hi .mo_sc_def_a64
											str w9, [x19, MacWindowState.backing_scale_q8]
											ldr x9, [x19, MacWindowState.content_layer]
											cbz x9, .mo_sc_def_a64
											adr x0, mac_sel_set_cscale
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											ldr x0, [x19, MacWindowState.content_layer]
											ldr d0, [sp, frame.rect]
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
										.mo_sc_def_a64:
											mov x22, 0
											b .mo_pop_a64
										.mo_io_a64:
											mov x22, wabi.WIN_EIO
										.mo_pop_a64:
											ldr x0, [sp, frame.pool]
											cbz x0, .mo_ret_a64
											ldr x9, [x21, dar.DarwinProcs.autorelease_pool_pop]
											cbz x9, .mo_ret_a64
											blr x9                                          // advise:contract cb_dar_1
										.mo_ret_a64:
											mov x0, x22
										.mo_done_a64:
										end
										ret
									end

									// evq_push(arg0=WinEventQueue*, arg1=const InputEvent*)
								evq_push:
									if_arch x86_64
										test rdi, rdi
										jz .mep_ret_x64
										mov eax, [rdi + wabi.WinEventQueue.head]
										mov ecx, [rdi + wabi.WinEventQueue.tail]
										mov edx, eax
										sub edx, ecx
										cmp edx, wabi.WIN_EVQ_CAP
										jb .mep_fit_x64
										mov edx, [rdi + wabi.WinEventQueue.drop_count]
										cmp edx, 0xffffffff
										je .mep_ret_x64
										inc edx
										mov [rdi + wabi.WinEventQueue.drop_count], edx
										ret
									.mep_fit_x64:
										mov ecx, [rdi + wabi.WinEventQueue.mask]
										and ecx, eax
										shl rcx, 5
										lea r8, [rdi + rcx + wabi.WinEventQueue.events]
										mov r9, [rsi + 0]
										mov [r8 + 0], r9
										mov r9, [rsi + 8]
										mov [r8 + 8], r9
										mov r9, [rsi + 16]
										mov [r8 + 16], r9
										mov r9, [rsi + 24]
										mov [r8 + 24], r9
										inc eax
										mov [rdi + wabi.WinEventQueue.head], eax
									.mep_ret_x64:
										ret
									elseif_arch aarch64
										cbz x0, .mep_ret_a64
										ldr w2, [x0, wabi.WinEventQueue.head]
										ldr w3, [x0, wabi.WinEventQueue.tail]
										sub w4, w2, w3
										cmp w4, wabi.WIN_EVQ_CAP
										b.lo .mep_fit_a64
										ldr w4, [x0, wabi.WinEventQueue.drop_count]
										cmn w4, 1
										b.eq .mep_ret_a64
										add w4, w4, 1
										str w4, [x0, wabi.WinEventQueue.drop_count]
										ret
									.mep_fit_a64:
										ldr w3, [x0, wabi.WinEventQueue.mask]
										and w3, w2, w3
										lsl x3, x3, 5
										add x3, x3, wabi.WinEventQueue.events
										add x3, x0, x3
										ldp x4, x5, [x1, 0]
										stp x4, x5, [x3, 0]
										ldp x4, x5, [x1, 16]
										stp x4, x5, [x3, 16]
										add w2, w2, 1
										str w2, [x0, wabi.WinEventQueue.head]
									.mep_ret_a64:
										ret
									end

									// pump(arg0=MacWindowState*, arg1=WinEventQueue*) -> ret0=WIN_OK / err
									// Non-blocking pump of pending NSEvents (bounded <= 128), retaining last LeftMouseDown
									// for drag move and translating EV_KEY / EV_CLOSE into WinEventQueue.
								pump:
									if_arch x86_64
										frame save rbx, rbp, r12, r13, r14, locals(pool: u64, lim: u32, ev_type: u32, ev: u8[32], rect: dar.CGRect), align 16
											mov rbx, rdi                                    // mac_win
											mov r12, rsi                                    // evq
											mov rax, wabi.WIN_EINVAL
											test rbx, rbx
											jz .mp_done_x64
											mov r13, [rbx + MacWindowState.procs]
											test r13, r13
											jz .mp_done_x64
											mov rax, wabi.WIN_ECLOSED
											cmp qword [rbx + MacWindowState.ns_win], 0
											je .mp_done_x64

											mov qword [rsp + frame.pool], 0
											mov rax, [r13 + dar.DarwinProcs.autorelease_pool_push]
											test rax, rax
											jz .mp_lp_init_x64
											call rax                                        // advise:contract cb_dar_0
											mov [rsp + frame.pool], rax

										.mp_lp_init_x64:
											mov rbp, [r13 + dar.DarwinProcs.default_run_loop_mode]
											test rbp, rbp
											jnz .mp_mode_ok_x64
											lea rdi, [rel mac_cls_nsstr]
											mov rax, [r13 + dar.DarwinProcs.objc_get_class]
											call rax                                        // advise:contract cb_dar_1
											mov r14, rax
											lea rdi, [rel mac_sel_str_utf8]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											lea rdx, [rel mac_str_rl_default]
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
											mov rbp, rax
										.mp_mode_ok_x64:
											mov dword [rsp + frame.lim], 128
										.mp_lp_x64:
											mov rdi, [rbx + MacWindowState.ns_app]
											mov rsi, [rbx + MacWindowState.sel_next_event]
											mov rdx, dar.NS_EVENT_MASK_ANY
											xor ecx, ecx                                    // untilDate = nil (non-blocking)
											mov r8, rbp
											mov r9d, 1                                      // dequeue = YES
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_6
											test rax, rax
											jz .mp_after_lp_x64
											mov r14, rax                                    // NSEvent*

											// Query [event type]
											lea rdi, [rel mac_sel_type]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											mov dword [rsp + frame.ev_type], eax
											cmp rax, dar.NS_EVENT_LEFT_MOUSE_DOWN
											je .mp_lmb_x64
											cmp rax, dar.NS_EVENT_LEFT_MOUSE_UP
											je .mp_btn_x64
											cmp rax, dar.NS_EVENT_RIGHT_MOUSE_DOWN
											je .mp_btn_x64
											cmp rax, dar.NS_EVENT_RIGHT_MOUSE_UP
											je .mp_btn_x64
											cmp rax, dar.NS_EVENT_OTHER_MOUSE_DOWN
											je .mp_btn_x64
											cmp rax, dar.NS_EVENT_OTHER_MOUSE_UP
											je .mp_btn_x64
											cmp rax, dar.NS_EVENT_MOUSE_MOVED
											je .mp_mot_x64
											cmp rax, dar.NS_EVENT_LEFT_MOUSE_DRAGGED
											je .mp_mot_x64
											cmp rax, dar.NS_EVENT_RIGHT_MOUSE_DRAGGED
											je .mp_mot_x64
											cmp rax, dar.NS_EVENT_OTHER_MOUSE_DRAGGED
											je .mp_mot_x64
											cmp rax, dar.NS_EVENT_MOUSE_EXITED
											je .mp_leave_x64
											cmp rax, dar.NS_EVENT_SCROLL_WHEEL
											je .mp_scroll_x64
											cmp rax, dar.NS_EVENT_KEY_DOWN
											je .mp_key_x64
											cmp rax, dar.NS_EVENT_KEY_UP
											je .mp_key_x64
											jmp .mp_send_x64

										.mp_lmb_x64:
											mov rdi, [rbx + MacWindowState.last_down_event]
											test rdi, rdi
											jz .mp_ret_ev_x64
											lea rdi, [rel mac_sel_release]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, [rbx + MacWindowState.last_down_event]
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
										.mp_ret_ev_x64:
											lea rdi, [rel mac_sel_retain]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											mov [rbx + MacWindowState.last_down_event], rax

										.mp_btn_x64:
											test r12, r12
											jz .mp_send_x64
											// [ev locationInWindow] -> CGPoint(xmm0=x, xmm1=y), flip Y against live height
											lea rdi, [rel mac_sel_loc_in_win]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											cvttsd2si eax, xmm0
											cvttsd2si ecx, xmm1
											mov edx, [rbx + MacWindowState.height]
											sub edx, ecx
											mov [rbx + MacWindowState.last_mx], eax
											mov [rbx + MacWindowState.last_my], edx
											mov [rsp + frame.ev + wabi.InputEvent.a], eax
											mov [rsp + frame.ev + wabi.InputEvent.b], edx
											// Determine canonical button (1=L, 2=M, 3=R, 4=Back, 5=Forward) & press/release flag
											mov eax, [rsp + frame.ev_type]
											mov ecx, wabi.BTN_LEFT
											mov edx, wabi.EVF_PRESS
											cmp eax, dar.NS_EVENT_LEFT_MOUSE_DOWN
											je .mp_bt_ok_x64
											mov edx, wabi.EVF_RELEASE
											cmp eax, dar.NS_EVENT_LEFT_MOUSE_UP
											je .mp_bt_ok_x64
											mov ecx, wabi.BTN_RIGHT
											mov edx, wabi.EVF_PRESS
											cmp eax, dar.NS_EVENT_RIGHT_MOUSE_DOWN
											je .mp_bt_ok_x64
											mov edx, wabi.EVF_RELEASE
											cmp eax, dar.NS_EVENT_RIGHT_MOUSE_UP
											je .mp_bt_ok_x64
											// OtherMouseDown / Up -> query [ev buttonNumber]
											lea rdi, [rel mac_sel_btn_num]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											mov ecx, wabi.BTN_MIDDLE
											cmp eax, 2
											je .mp_bt_oth_f_x64
											mov ecx, wabi.BTN_BACK
											cmp eax, 3
											je .mp_bt_oth_f_x64
											mov ecx, wabi.BTN_FORWARD
											cmp eax, 4
											je .mp_bt_oth_f_x64
											jmp .mp_send_x64
										.mp_bt_oth_f_x64:
											mov edx, wabi.EVF_RELEASE
											cmp dword [rsp + frame.ev_type], dar.NS_EVENT_OTHER_MOUSE_DOWN
											jne .mp_bt_ok_x64
											mov edx, wabi.EVF_PRESS
										.mp_bt_ok_x64:
											mov dword [rsp + frame.ev + wabi.InputEvent.kind], wabi.EV_POINTER_BUTTON
											mov [rsp + frame.ev + wabi.InputEvent.flags], edx
											mov [rsp + frame.ev + wabi.InputEvent.c], ecx
											mov dword [rsp + frame.ev + wabi.InputEvent.d], 0
											mov qword [rsp + frame.ev + wabi.InputEvent.time_ms], 0
											mov rdi, r12
											lea rsi, [rsp + frame.ev]
											call evq_push
											jmp .mp_send_x64

										.mp_mot_x64:
											test r12, r12
											jz .mp_send_x64
											cmp dword [rbx + MacWindowState.cursor_mode], wabi.CURSOR_MODE_LOCKED
											je .mp_mot_rel_x64
											lea rdi, [rel mac_sel_loc_in_win]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											cvttsd2si eax, xmm0
											cvttsd2si ecx, xmm1
											mov edx, [rbx + MacWindowState.height]
											sub edx, ecx
											mov [rbx + MacWindowState.last_mx], eax
											mov [rbx + MacWindowState.last_my], edx
											mov dword [rsp + frame.ev + wabi.InputEvent.kind], wabi.EV_POINTER_MOTION
											mov dword [rsp + frame.ev + wabi.InputEvent.flags], 0
											mov [rsp + frame.ev + wabi.InputEvent.a], eax
											mov [rsp + frame.ev + wabi.InputEvent.b], edx
											mov dword [rsp + frame.ev + wabi.InputEvent.c], 0
											mov dword [rsp + frame.ev + wabi.InputEvent.d], 0
											mov qword [rsp + frame.ev + wabi.InputEvent.time_ms], 0
											mov rdi, r12
											lea rsi, [rsp + frame.ev]
											call evq_push
											jmp .mp_send_x64

										.mp_mot_rel_x64:
											lea rdi, [rel mac_sel_delta_x]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											cvttsd2si eax, xmm0
											mov [rsp + frame.ev + wabi.InputEvent.c], eax
											lea rdi, [rel mac_sel_delta_y]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											cvttsd2si eax, xmm0
											mov [rsp + frame.ev + wabi.InputEvent.d], eax
											mov dword [rsp + frame.ev + wabi.InputEvent.kind], wabi.EV_POINTER_MOTION
											mov dword [rsp + frame.ev + wabi.InputEvent.flags], wabi.EVF_RELATIVE
											mov eax, [rbx + MacWindowState.last_mx]
											mov [rsp + frame.ev + wabi.InputEvent.a], eax
											mov eax, [rbx + MacWindowState.last_my]
											mov [rsp + frame.ev + wabi.InputEvent.b], eax
											mov qword [rsp + frame.ev + wabi.InputEvent.time_ms], 0
											mov rdi, r12
											lea rsi, [rsp + frame.ev]
											call evq_push
											jmp .mp_send_x64

										.mp_leave_x64:
											test r12, r12
											jz .mp_send_x64
											mov dword [rsp + frame.ev + wabi.InputEvent.kind], wabi.EV_POINTER_LEAVE
											mov dword [rsp + frame.ev + wabi.InputEvent.flags], 0
											mov qword [rsp + frame.ev + wabi.InputEvent.a], 0
											mov qword [rsp + frame.ev + wabi.InputEvent.c], 0
											mov qword [rsp + frame.ev + wabi.InputEvent.time_ms], 0
											mov rdi, r12
											lea rsi, [rsp + frame.ev]
											call evq_push
											jmp .mp_send_x64

										.mp_scroll_x64:
											test r12, r12
											jz .mp_send_x64
											// Query [ev hasPreciseScrollingDeltas] -> scale 12.0 (trackpad) vs 120.0 (wheel)
											lea rdi, [rel mac_sel_has_precise]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											mov ecx, 120
											test al, al
											jz .mp_sc_sc_x64
											mov ecx, 12
										.mp_sc_sc_x64:
											mov [rsp + frame.ev_type], ecx                  // reuse ev_type spill for scale (12 or 120)
											lea rdi, [rel mac_sel_scroll_dy]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											mov eax, [rsp + frame.ev_type]
											cvtsi2sd xmm1, rax
											mulsd xmm0, xmm1
											cvttsd2si eax, xmm0
											neg eax                                         // Cocoa +up -> canonical +down
											mov [rsp + frame.ev + wabi.InputEvent.a], eax
											lea rdi, [rel mac_sel_scroll_dx]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											mov eax, [rsp + frame.ev_type]
											cvtsi2sd xmm1, rax
											mulsd xmm0, xmm1
											cvttsd2si eax, xmm0
											neg eax                                         // Cocoa +left -> canonical +right
											mov [rsp + frame.ev + wabi.InputEvent.b], eax
											mov dword [rsp + frame.ev + wabi.InputEvent.kind], wabi.EV_POINTER_AXIS
											mov dword [rsp + frame.ev + wabi.InputEvent.flags], 0
											mov dword [rsp + frame.ev + wabi.InputEvent.c], 0
											mov dword [rsp + frame.ev + wabi.InputEvent.d], 0
											mov qword [rsp + frame.ev + wabi.InputEvent.time_ms], 0
											mov rdi, r12
											lea rsi, [rsp + frame.ev]
											call evq_push
											jmp .mp_send_x64

										.mp_key_x64:
											test r12, r12
											jz .mp_send_x64
											// [ev keyCode] -> u16 -> evdev via 128B LUT
											lea rdi, [rel mac_sel_keycode]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											movzx ecx, ax
											xor edx, edx
											cmp ecx, 128
											jae .mp_vk_ok_x64
											lea r8, [rel mac_vk_to_evdev]
											movzx edx, byte [r8 + rcx]
										.mp_vk_ok_x64:
											mov dword [rsp + frame.ev + wabi.InputEvent.a], edx
											// [ev modifierFlags] -> translate NS_MOD_* to MOD_*
											lea rdi, [rel mac_sel_modflags]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											xor edx, edx
											test rax, dar.NS_MOD_SHIFT
											jz .mp_m1_x64
											or edx, wabi.MOD_SHIFT
										.mp_m1_x64:
											test rax, dar.NS_MOD_CAPS_LOCK
											jz .mp_m2_x64
											or edx, wabi.MOD_CAPS
										.mp_m2_x64:
											test rax, dar.NS_MOD_CONTROL
											jz .mp_m3_x64
											or edx, wabi.MOD_CTRL
										.mp_m3_x64:
											test rax, dar.NS_MOD_OPTION
											jz .mp_m4_x64
											or edx, wabi.MOD_ALT
										.mp_m4_x64:
											test rax, dar.NS_MOD_COMMAND
											jz .mp_m5_x64
											or edx, wabi.MOD_SUPER
										.mp_m5_x64:
											mov dword [rsp + frame.ev + wabi.InputEvent.kind], wabi.EV_KEY
											mov ecx, wabi.EVF_RELEASE
											cmp dword [rsp + frame.ev_type], dar.NS_EVENT_KEY_DOWN
											jne .mp_kf_ok_x64
											mov ecx, wabi.EVF_PRESS
										.mp_kf_ok_x64:
											mov dword [rsp + frame.ev + wabi.InputEvent.flags], ecx
											mov dword [rsp + frame.ev + wabi.InputEvent.b], edx
											mov dword [rsp + frame.ev + wabi.InputEvent.c], 0
											mov dword [rsp + frame.ev + wabi.InputEvent.d], 0
											mov qword [rsp + frame.ev + wabi.InputEvent.time_ms], 0
											// On KEY_DOWN without Ctrl/Super, query [ev characters] -> UTF-8 scalar for EV_KEY.c & EV_TEXT
											cmp dword [rsp + frame.ev_type], dar.NS_EVENT_KEY_DOWN
											jne .mp_push_key_x64
											test edx, wabi.MOD_CTRL | wabi.MOD_SUPER
											jnz .mp_push_key_x64
											lea rdi, [rel mac_sel_chars]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											test rax, rax
											jz .mp_push_key_x64
											mov rdi, rax
											push rdi
											lea rdi, [rel mac_sel_utf8_str]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											pop rdi
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											test rax, rax
											jz .mp_push_key_x64
											movzx ecx, byte [rax]
											cmp ecx, 0x20
											jb .mp_push_key_x64
											cmp ecx, 0x7F
											je .mp_push_key_x64
											cmp ecx, 0x80
											jb .mp_txt_sc_x64
											// Decode 2..4 byte UTF-8 first scalar
											mov edx, ecx
											and edx, 0xE0
											cmp edx, 0xC0
											jne .mp_u3_x64
											movzx edx, byte [rax + 1]
											and ecx, 0x1F
											shl ecx, 6
											and edx, 0x3F
											or ecx, edx
											jmp .mp_txt_sc_x64
										.mp_u3_x64:
											mov edx, ecx
											and edx, 0xF0
											cmp edx, 0xE0
											jne .mp_push_key_x64
											movzx edx, byte [rax + 1]
											movzx r8d, byte [rax + 2]
											and ecx, 0x0F
											shl ecx, 12
											and edx, 0x3F
											shl edx, 6
											and r8d, 0x3F
											or ecx, edx
											or ecx, r8d
											// Skip Cocoa PUA function key range 0xF700..0xF8FF
											cmp ecx, 0xF700
											jb .mp_txt_sc_x64
											cmp ecx, 0xF8FF
											jbe .mp_push_key_x64
										.mp_txt_sc_x64:
											mov [rsp + frame.ev + wabi.InputEvent.c], ecx
										.mp_push_key_x64:
											mov rdi, r12
											lea rsi, [rsp + frame.ev]
											call evq_push
											// Emit EV_TEXT if scalar != 0
											mov ecx, [rsp + frame.ev + wabi.InputEvent.c]
											test ecx, ecx
											jz .mp_key_beep_x64
											mov dword [rsp + frame.ev + wabi.InputEvent.kind], wabi.EV_TEXT
											mov dword [rsp + frame.ev + wabi.InputEvent.flags], 0
											mov [rsp + frame.ev + wabi.InputEvent.a], ecx
											mov dword [rsp + frame.ev + wabi.InputEvent.c], 0
											mov rdi, r12
											lea rsi, [rsp + frame.ev]
											call evq_push
										.mp_key_beep_x64:
											// Suppress NSBeep() on plain KEY_DOWN without Cmd
											cmp dword [rsp + frame.ev_type], dar.NS_EVENT_KEY_DOWN
											jne .mp_send_x64
											test dword [rsp + frame.ev + wabi.InputEvent.b], wabi.MOD_SUPER
											jz .mp_next_x64

										.mp_send_x64:
											mov rdi, [rbx + MacWindowState.ns_app]
											mov rsi, [rbx + MacWindowState.sel_send_event]
											mov rdx, r14
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
										.mp_next_x64:
											dec dword [rsp + frame.lim]
											jnz .mp_lp_x64

										.mp_after_lp_x64:
											test r12, r12
											jz .mp_ok_x64
											xor r14d, r14d                                  // resized / scale-changed flag
											// Poll live [content_view bounds] in AppKit points via objc_msgSend_stret (if available)
											cmp qword [rbx + MacWindowState.content_view], 0
											je .mp_chk_scale_x64
											cmp qword [r13 + dar.DarwinProcs.objc_msg_send_stret], 0
											je .mp_chk_scale_x64
											lea rdi, [rel mac_sel_bounds]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											lea rdi, [rsp + frame.rect]
											mov rsi, [rbx + MacWindowState.content_view]
											mov rdx, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send_stret]
											call rax                                        // advise:contract cb_dar_3
											movsd xmm0, [rsp + frame.rect + dar.CGRect.width]
											cvttsd2si eax, xmm0
											movsd xmm1, [rsp + frame.rect + dar.CGRect.height]
											cvttsd2si ecx, xmm1
											test eax, eax
											jle .mp_chk_scale_x64
											test ecx, ecx
											jle .mp_chk_scale_x64
											cmp eax, [rbx + MacWindowState.width]
											jne .mp_upd_sz_x64
											cmp ecx, [rbx + MacWindowState.height]
											je .mp_chk_scale_x64
										.mp_upd_sz_x64:
											mov [rbx + MacWindowState.width], eax
											mov [rbx + MacWindowState.height], ecx
											mov r14d, 1

										.mp_chk_scale_x64:
											// Always poll [ns_win backingScaleFactor] so scale-only display moves emit EV_RESIZE
											lea rdi, [rel mac_sel_backing_scale]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, [rbx + MacWindowState.ns_win]
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											movsd [rsp + frame.rect], xmm0
											mov eax, 256
											cvtsi2sd xmm1, rax
											mulsd xmm0, xmm1
											cvtsd2si eax, xmm0
											cmp eax, 64
											jb .mp_chk_emit_res_x64
											cmp eax, 2048
											ja .mp_chk_emit_res_x64
											cmp eax, [rbx + MacWindowState.backing_scale_q8]
											je .mp_chk_emit_res_x64
											mov [rbx + MacWindowState.backing_scale_q8], eax
											mov r14d, 1
											cmp qword [rbx + MacWindowState.content_layer], 0
											je .mp_chk_emit_res_x64
											lea rdi, [rel mac_sel_set_cscale]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, [rbx + MacWindowState.content_layer]
											mov rsi, rax
											movsd xmm0, [rsp + frame.rect]
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2

										.mp_chk_emit_res_x64:
											test r14d, r14d
											jz .mp_chk_focus_x64
											mov dword [rsp + frame.ev + wabi.InputEvent.kind], wabi.EV_RESIZE
											mov dword [rsp + frame.ev + wabi.InputEvent.flags], 0
											mov eax, [rbx + MacWindowState.width]
											mov [rsp + frame.ev + wabi.InputEvent.a], eax
											mov eax, [rbx + MacWindowState.height]
											mov [rsp + frame.ev + wabi.InputEvent.b], eax
											mov eax, [rbx + MacWindowState.backing_scale_q8]
											mov [rsp + frame.ev + wabi.InputEvent.c], eax
											mov dword [rsp + frame.ev + wabi.InputEvent.d], 0
											mov qword [rsp + frame.ev + wabi.InputEvent.time_ms], 0
											mov rdi, r12
											lea rsi, [rsp + frame.ev]
											call evq_push

										.mp_chk_focus_x64:
											// Issue #131: Poll [ns_win isKeyWindow] -> emit EV_FOCUS on transition
											lea rdi, [rel mac_sel_is_key]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, [rbx + MacWindowState.ns_win]
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											movzx ecx, al
											test ecx, ecx
											setnz cl
											mov edx, [rbx + MacWindowState.state]
											shr edx, 3                                      // bit 3 = WIN_STATE_FOCUSED
											and edx, 1
											cmp cl, dl
											je .mp_chk_close_x64
											test cl, cl
											jz .mp_foc_off_x64
											or dword [rbx + MacWindowState.state], wabi.WIN_STATE_FOCUSED
											jmp .mp_foc_push_x64
										.mp_foc_off_x64:
											and dword [rbx + MacWindowState.state], 0xffffffff ^ wabi.WIN_STATE_FOCUSED
										.mp_foc_push_x64:
											mov dword [rsp + frame.ev + wabi.InputEvent.kind], wabi.EV_FOCUS
											mov [rsp + frame.ev + wabi.InputEvent.flags], ecx
											mov qword [rsp + frame.ev + wabi.InputEvent.a], 0
											mov qword [rsp + frame.ev + wabi.InputEvent.c], 0
											mov qword [rsp + frame.ev + wabi.InputEvent.time_ms], 0
											mov rdi, r12
											lea rsi, [rsp + frame.ev]
											call evq_push

										.mp_chk_close_x64:
											test dword [rbx + MacWindowState.cfg_flags], wabi.WIN_CFG_HIDDEN
											jnz .mp_ok_x64
											test dword [rbx + MacWindowState.state], wabi.WIN_STATE_CLOSE_REQUESTED
											jnz .mp_ok_x64
											lea rdi, [rel mac_sel_is_visible]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, [rbx + MacWindowState.ns_win]
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											test al, al
											jnz .mp_ok_x64
											or dword [rbx + MacWindowState.state], wabi.WIN_STATE_CLOSE_REQUESTED
											mov dword [rsp + frame.ev + wabi.InputEvent.kind], wabi.EV_CLOSE
											mov dword [rsp + frame.ev + wabi.InputEvent.flags], 0
											mov qword [rsp + frame.ev + wabi.InputEvent.a], 0
											mov qword [rsp + frame.ev + wabi.InputEvent.c], 0
											mov qword [rsp + frame.ev + wabi.InputEvent.time_ms], 0
											mov rdi, r12
											lea rsi, [rsp + frame.ev]
											call evq_push

										.mp_ok_x64:
											mov rdi, [rsp + frame.pool]
											test rdi, rdi
											jz .mp_ret0_x64
											mov rax, [r13 + dar.DarwinProcs.autorelease_pool_pop]
											test rax, rax
											jz .mp_ret0_x64
											call rax                                        // advise:contract cb_dar_1
										.mp_ret0_x64:
											xor eax, eax
										.mp_done_x64:
										end
										ret
									elseif_arch aarch64
										frame save x30, x19, x20, x21, x22, x23, x24, locals(pool: u64, ev_type: u32, ev: u8[32], scale_f64: u64), align 16
											mov x19, x0                                     // mac_win
											mov x20, x1                                     // evq
											mov x0, wabi.WIN_EINVAL
											cbz x19, .mp_done_a64
											ldr x21, [x19, MacWindowState.procs]
											cbz x21, .mp_done_a64
											mov x0, wabi.WIN_ECLOSED
											ldr x9, [x19, MacWindowState.ns_win]
											cbz x9, .mp_done_a64

											str xzr, [sp, frame.pool]
											ldr x9, [x21, dar.DarwinProcs.autorelease_pool_push]
											cbz x9, .mp_lp_init_a64
											blr x9                                          // advise:contract cb_dar_0
											str x0, [sp, frame.pool]

										.mp_lp_init_a64:
											ldr x24, [x21, dar.DarwinProcs.default_run_loop_mode]
											cbnz x24, .mp_mode_ok_a64
											adr x0, mac_cls_nsstr
											ldr x9, [x21, dar.DarwinProcs.objc_get_class]
											blr x9                                          // advise:contract cb_dar_1
											mov x22, x0
											adr x0, mac_sel_str_utf8
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											adr x2, mac_str_rl_default
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3
											mov x24, x0
										.mp_mode_ok_a64:
											mov w23, 128
										.mp_lp_a64:
											ldr x0, [x19, MacWindowState.ns_app]
											ldr x1, [x19, MacWindowState.sel_next_event]
											mov x2, dar.NS_EVENT_MASK_ANY
											mov x3, 0
											mov x4, x24
											mov x5, 1
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_6
											cbz x0, .mp_after_lp_a64
											mov x22, x0                                     // NSEvent*

											adr x0, mac_sel_type
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											str w0, [sp, frame.ev_type]
											cmp x0, dar.NS_EVENT_LEFT_MOUSE_DOWN
											b.eq .mp_lmb_a64
											cmp x0, dar.NS_EVENT_LEFT_MOUSE_UP
											b.eq .mp_btn_a64
											cmp x0, dar.NS_EVENT_RIGHT_MOUSE_DOWN
											b.eq .mp_btn_a64
											cmp x0, dar.NS_EVENT_RIGHT_MOUSE_UP
											b.eq .mp_btn_a64
											cmp x0, dar.NS_EVENT_OTHER_MOUSE_DOWN
											b.eq .mp_btn_a64
											cmp x0, dar.NS_EVENT_OTHER_MOUSE_UP
											b.eq .mp_btn_a64
											cmp x0, dar.NS_EVENT_MOUSE_MOVED
											b.eq .mp_mot_a64
											cmp x0, dar.NS_EVENT_LEFT_MOUSE_DRAGGED
											b.eq .mp_mot_a64
											cmp x0, dar.NS_EVENT_RIGHT_MOUSE_DRAGGED
											b.eq .mp_mot_a64
											cmp x0, dar.NS_EVENT_OTHER_MOUSE_DRAGGED
											b.eq .mp_mot_a64
											cmp x0, dar.NS_EVENT_MOUSE_EXITED
											b.eq .mp_leave_a64
											cmp x0, dar.NS_EVENT_SCROLL_WHEEL
											b.eq .mp_scroll_a64
											cmp x0, dar.NS_EVENT_KEY_DOWN
											b.eq .mp_key_a64
											cmp x0, dar.NS_EVENT_KEY_UP
											b.eq .mp_key_a64
											b .mp_send_a64

										.mp_lmb_a64:
											ldr x0, [x19, MacWindowState.last_down_event]
											cbz x0, .mp_ret_ev_a64
											adr x0, mac_sel_release
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											ldr x0, [x19, MacWindowState.last_down_event]
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
										.mp_ret_ev_a64:
											adr x0, mac_sel_retain
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											str x0, [x19, MacWindowState.last_down_event]

										.mp_btn_a64:
											cbz x20, .mp_send_a64
											adr x0, mac_sel_loc_in_win
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											fcvtzs w9, d0
											fcvtzs w10, d1
											ldr w11, [x19, MacWindowState.height]
											sub w10, w11, w10
											str w9, [x19, MacWindowState.last_mx]
											str w10, [x19, MacWindowState.last_my]
											str w9, [sp, frame.ev + wabi.InputEvent.a]
											str w10, [sp, frame.ev + wabi.InputEvent.b]
											ldr w9, [sp, frame.ev_type]
											mov w10, wabi.BTN_LEFT
											mov w11, wabi.EVF_PRESS
											cmp w9, dar.NS_EVENT_LEFT_MOUSE_DOWN
											b.eq .mp_bt_ok_a64
											mov w11, wabi.EVF_RELEASE
											cmp w9, dar.NS_EVENT_LEFT_MOUSE_UP
											b.eq .mp_bt_ok_a64
											mov w10, wabi.BTN_RIGHT
											mov w11, wabi.EVF_PRESS
											cmp w9, dar.NS_EVENT_RIGHT_MOUSE_DOWN
											b.eq .mp_bt_ok_a64
											mov w11, wabi.EVF_RELEASE
											cmp w9, dar.NS_EVENT_RIGHT_MOUSE_UP
											b.eq .mp_bt_ok_a64
											adr x0, mac_sel_btn_num
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											mov w10, wabi.BTN_MIDDLE
											cmp w0, 2
											b.eq .mp_bt_oth_f_a64
											mov w10, wabi.BTN_BACK
											cmp w0, 3
											b.eq .mp_bt_oth_f_a64
											mov w10, wabi.BTN_FORWARD
											cmp w0, 4
											b.eq .mp_bt_oth_f_a64
											b .mp_send_a64
										.mp_bt_oth_f_a64:
											ldr w9, [sp, frame.ev_type]
											mov w11, wabi.EVF_RELEASE
											cmp w9, dar.NS_EVENT_OTHER_MOUSE_DOWN
											b.ne .mp_bt_ok_a64
											mov w11, wabi.EVF_PRESS
										.mp_bt_ok_a64:
											mov w9, wabi.EV_POINTER_BUTTON
											str w9, [sp, frame.ev + wabi.InputEvent.kind]
											str w11, [sp, frame.ev + wabi.InputEvent.flags]
											str w10, [sp, frame.ev + wabi.InputEvent.c]
											str wzr, [sp, frame.ev + wabi.InputEvent.d]
											str xzr, [sp, frame.ev + wabi.InputEvent.time_ms]
											mov x0, x20
											add x1, sp, frame.ev
											bl evq_push
											b .mp_send_a64

										.mp_mot_a64:
											cbz x20, .mp_send_a64
											ldr w9, [x19, MacWindowState.cursor_mode]
											cmp w9, wabi.CURSOR_MODE_LOCKED
											b.eq .mp_mot_rel_a64
											adr x0, mac_sel_loc_in_win
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											fcvtzs w9, d0
											fcvtzs w10, d1
											ldr w11, [x19, MacWindowState.height]
											sub w10, w11, w10
											str w9, [x19, MacWindowState.last_mx]
											str w10, [x19, MacWindowState.last_my]
											mov w11, wabi.EV_POINTER_MOTION
											str w11, [sp, frame.ev + wabi.InputEvent.kind]
											str wzr, [sp, frame.ev + wabi.InputEvent.flags]
											str w9, [sp, frame.ev + wabi.InputEvent.a]
											str w10, [sp, frame.ev + wabi.InputEvent.b]
											str wzr, [sp, frame.ev + wabi.InputEvent.c]
											str wzr, [sp, frame.ev + wabi.InputEvent.d]
											str xzr, [sp, frame.ev + wabi.InputEvent.time_ms]
											mov x0, x20
											add x1, sp, frame.ev
											bl evq_push
											b .mp_send_a64

										.mp_mot_rel_a64:
											adr x0, mac_sel_delta_x
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											fcvtzs w9, d0
											str w9, [sp, frame.ev + wabi.InputEvent.c]
											adr x0, mac_sel_delta_y
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											fcvtzs w9, d0
											str w9, [sp, frame.ev + wabi.InputEvent.d]
											mov w9, wabi.EV_POINTER_MOTION
											str w9, [sp, frame.ev + wabi.InputEvent.kind]
											mov w9, wabi.EVF_RELATIVE
											str w9, [sp, frame.ev + wabi.InputEvent.flags]
											ldr w9, [x19, MacWindowState.last_mx]
											str w9, [sp, frame.ev + wabi.InputEvent.a]
											ldr w9, [x19, MacWindowState.last_my]
											str w9, [sp, frame.ev + wabi.InputEvent.b]
											str xzr, [sp, frame.ev + wabi.InputEvent.time_ms]
											mov x0, x20
											add x1, sp, frame.ev
											bl evq_push
											b .mp_send_a64

										.mp_leave_a64:
											cbz x20, .mp_send_a64
											mov w9, wabi.EV_POINTER_LEAVE
											str w9, [sp, frame.ev + wabi.InputEvent.kind]
											str wzr, [sp, frame.ev + wabi.InputEvent.flags]
											str xzr, [sp, frame.ev + wabi.InputEvent.a]
											str xzr, [sp, frame.ev + wabi.InputEvent.c]
											str xzr, [sp, frame.ev + wabi.InputEvent.time_ms]
											mov x0, x20
											add x1, sp, frame.ev
											bl evq_push
											b .mp_send_a64

										.mp_scroll_a64:
											cbz x20, .mp_send_a64
											// Query [ev hasPreciseScrollingDeltas] -> scale 12.0 (trackpad) vs 120.0 (wheel)
											adr x0, mac_sel_has_precise
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											mov w9, 120
											tst w0, 0xff
											b.eq .mp_sc_sc_a64
											mov w9, 12
										.mp_sc_sc_a64:
											str w9, [sp, frame.ev_type]
											adr x0, mac_sel_scroll_dy
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											ldr w9, [sp, frame.ev_type]
											ucvtf d1, w9
											fmul d0, d0, d1
											fcvtzs w9, d0
											neg w9, w9
											str w9, [sp, frame.ev + wabi.InputEvent.a]
											adr x0, mac_sel_scroll_dx
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											ldr w9, [sp, frame.ev_type]
											ucvtf d1, w9
											fmul d0, d0, d1
											fcvtzs w9, d0
											neg w9, w9
											str w9, [sp, frame.ev + wabi.InputEvent.b]
											mov w9, wabi.EV_POINTER_AXIS
											str w9, [sp, frame.ev + wabi.InputEvent.kind]
											str wzr, [sp, frame.ev + wabi.InputEvent.flags]
											str wzr, [sp, frame.ev + wabi.InputEvent.c]
											str wzr, [sp, frame.ev + wabi.InputEvent.d]
											str xzr, [sp, frame.ev + wabi.InputEvent.time_ms]
											mov x0, x20
											add x1, sp, frame.ev
											bl evq_push
											b .mp_send_a64

										.mp_key_a64:
											cbz x20, .mp_send_a64
											// [ev keyCode] -> u16 -> evdev via 128B LUT
											adr x0, mac_sel_keycode
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											and w9, w0, 0xffff
											mov w10, 0
											cmp w9, 128
											b.hs .mp_vk_ok_a64
											adr x11, mac_vk_to_evdev
											ldrb w10, [x11, x9]
										.mp_vk_ok_a64:
											str w10, [sp, frame.ev + wabi.InputEvent.a]

											// [ev modifierFlags] -> translate NS_MOD_* to MOD_*
											adr x0, mac_sel_modflags
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											mov w10, 0
											tst x0, dar.NS_MOD_SHIFT
											b.eq .mp_m1_a64
											orr w10, w10, wabi.MOD_SHIFT
										.mp_m1_a64:
											tst x0, dar.NS_MOD_CAPS_LOCK
											b.eq .mp_m2_a64
											orr w10, w10, wabi.MOD_CAPS
										.mp_m2_a64:
											tst x0, dar.NS_MOD_CONTROL
											b.eq .mp_m3_a64
											orr w10, w10, wabi.MOD_CTRL
										.mp_m3_a64:
											tst x0, dar.NS_MOD_OPTION
											b.eq .mp_m4_a64
											orr w10, w10, wabi.MOD_ALT
										.mp_m4_a64:
											tst x0, dar.NS_MOD_COMMAND
											b.eq .mp_m5_a64
											orr w10, w10, wabi.MOD_SUPER
										.mp_m5_a64:
											mov w9, wabi.EV_KEY
											str w9, [sp, frame.ev + wabi.InputEvent.kind]
											ldr w11, [sp, frame.ev_type]
											mov w9, wabi.EVF_RELEASE
											cmp w11, dar.NS_EVENT_KEY_DOWN
											b.ne .mp_kf_ok_a64
											mov w9, wabi.EVF_PRESS
										.mp_kf_ok_a64:
											str w9, [sp, frame.ev + wabi.InputEvent.flags]
											str w10, [sp, frame.ev + wabi.InputEvent.b]
											str wzr, [sp, frame.ev + wabi.InputEvent.c]
											str wzr, [sp, frame.ev + wabi.InputEvent.d]
											str xzr, [sp, frame.ev + wabi.InputEvent.time_ms]
											// On KEY_DOWN without Ctrl/Super, query [ev characters] -> UTF-8 scalar
											cmp w11, dar.NS_EVENT_KEY_DOWN
											b.ne .mp_push_key_a64
											mov w9, wabi.MOD_CTRL | wabi.MOD_SUPER
											tst w10, w9
											b.ne .mp_push_key_a64
											adr x0, mac_sel_chars
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											cbz x0, .mp_push_key_a64
											str x0, [sp, frame.ev + wabi.InputEvent.time_ms] // temp spill NSString*
											adr x0, mac_sel_utf8_str
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											ldr x0, [sp, frame.ev + wabi.InputEvent.time_ms]
											str xzr, [sp, frame.ev + wabi.InputEvent.time_ms]
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											cbz x0, .mp_push_key_a64
											ldrb w9, [x0]
											cmp w9, 0x20
											b.lo .mp_push_key_a64
											cmp w9, 0x7F
											b.eq .mp_push_key_a64
											cmp w9, 0x80
											b.lo .mp_txt_sc_a64
											and w10, w9, 0xE0
											cmp w10, 0xC0
											b.ne .mp_u3_a64
											ldrb w10, [x0, 1]
											and w9, w9, 0x1F
											lsl w9, w9, 6
											and w10, w10, 0x3F
											orr w9, w9, w10
											b .mp_txt_sc_a64
										.mp_u3_a64:
											and w10, w9, 0xF0
											cmp w10, 0xE0
											b.ne .mp_push_key_a64
											ldrb w10, [x0, 1]
											ldrb w11, [x0, 2]
											and w9, w9, 0x0F
											lsl w9, w9, 12
											and w10, w10, 0x3F
											lsl w10, w10, 6
											and w11, w11, 0x3F
											orr w9, w9, w10
											orr w9, w9, w11
											mov w10, 0xF700
											cmp w9, w10
											b.lo .mp_txt_sc_a64
											mov w10, 0xF8FF
											cmp w9, w10
											b.ls .mp_push_key_a64
										.mp_txt_sc_a64:
											str w9, [sp, frame.ev + wabi.InputEvent.c]
										.mp_push_key_a64:
											mov x0, x20
											add x1, sp, frame.ev
											bl evq_push
											ldr w9, [sp, frame.ev + wabi.InputEvent.c]
											cbz w9, .mp_key_beep_a64
											mov w10, wabi.EV_TEXT
											str w10, [sp, frame.ev + wabi.InputEvent.kind]
											str wzr, [sp, frame.ev + wabi.InputEvent.flags]
											str w9, [sp, frame.ev + wabi.InputEvent.a]
											str wzr, [sp, frame.ev + wabi.InputEvent.c]
											mov x0, x20
											add x1, sp, frame.ev
											bl evq_push
										.mp_key_beep_a64:
											// Suppress NSBeep() on plain KEY_DOWN without Cmd
											ldr w11, [sp, frame.ev_type]
											cmp w11, dar.NS_EVENT_KEY_DOWN
											b.ne .mp_send_a64
											ldr w10, [sp, frame.ev + wabi.InputEvent.b]
											tst w10, wabi.MOD_SUPER
											b.eq .mp_next_a64

										.mp_send_a64:
											ldr x0, [x19, MacWindowState.ns_app]
											ldr x1, [x19, MacWindowState.sel_send_event]
											mov x2, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3
										.mp_next_a64:
											subs w23, w23, 1
											b.ne .mp_lp_a64

										.mp_after_lp_a64:
											cbz x20, .mp_ok_a64
											mov w23, 0                                      // resized / scale-changed flag
											// Poll live [content_view bounds] in AppKit points -> HFA CGRect in d0..d3 (d2=w, d3=h)
											ldr x9, [x19, MacWindowState.content_view]
											cbz x9, .mp_chk_scale_a64
											adr x0, mac_sel_bounds
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											ldr x0, [x19, MacWindowState.content_view]
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											fcvtzs w9, d2
											fcvtzs w10, d3
											cmp w9, 0
											b.le .mp_chk_scale_a64
											cmp w10, 0
											b.le .mp_chk_scale_a64
											ldr w11, [x19, MacWindowState.width]
											cmp w9, w11
											b.ne .mp_upd_sz_a64
											ldr w11, [x19, MacWindowState.height]
											cmp w10, w11
											b.eq .mp_chk_scale_a64
										.mp_upd_sz_a64:
											str w9, [x19, MacWindowState.width]
											str w10, [x19, MacWindowState.height]
											mov w23, 1

										.mp_chk_scale_a64:
											// Always poll [ns_win backingScaleFactor] so scale-only display moves emit EV_RESIZE
											adr x0, mac_sel_backing_scale
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											ldr x0, [x19, MacWindowState.ns_win]
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											str d0, [sp, frame.scale_f64]
											mov w9, 256
											ucvtf d1, w9
											fmul d0, d0, d1
											fcvtnu w9, d0
											cmp w9, 64
											b.lo .mp_chk_emit_res_a64
											cmp w9, 2048
											b.hi .mp_chk_emit_res_a64
											ldr w10, [x19, MacWindowState.backing_scale_q8]
											cmp w9, w10
											b.eq .mp_chk_emit_res_a64
											str w9, [x19, MacWindowState.backing_scale_q8]
											mov w23, 1
											ldr x9, [x19, MacWindowState.content_layer]
											cbz x9, .mp_chk_emit_res_a64
											adr x0, mac_sel_set_cscale
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											ldr x0, [x19, MacWindowState.content_layer]
											ldr d0, [sp, frame.scale_f64]
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2

										.mp_chk_emit_res_a64:
											cbz w23, .mp_chk_focus_a64
											mov w9, wabi.EV_RESIZE
											str w9, [sp, frame.ev + wabi.InputEvent.kind]
											str wzr, [sp, frame.ev + wabi.InputEvent.flags]
											ldr w9, [x19, MacWindowState.width]
											str w9, [sp, frame.ev + wabi.InputEvent.a]
											ldr w9, [x19, MacWindowState.height]
											str w9, [sp, frame.ev + wabi.InputEvent.b]
											ldr w9, [x19, MacWindowState.backing_scale_q8]
											str w9, [sp, frame.ev + wabi.InputEvent.c]
											str wzr, [sp, frame.ev + wabi.InputEvent.d]
											str xzr, [sp, frame.ev + wabi.InputEvent.time_ms]
											mov x0, x20
											add x1, sp, frame.ev
											bl evq_push

										.mp_chk_focus_a64:
											// Issue #131: Poll [ns_win isKeyWindow] -> emit EV_FOCUS on transition
											adr x0, mac_sel_is_key
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											ldr x0, [x19, MacWindowState.ns_win]
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											tst w0, 0xff
											cset w9, ne
											ldr w10, [x19, MacWindowState.state]
											ubfx w11, w10, 3, 1                             // bit 3 = WIN_STATE_FOCUSED
											cmp w9, w11
											b.eq .mp_chk_close_a64
											cbz w9, .mp_foc_off_a64
											orr w10, w10, wabi.WIN_STATE_FOCUSED
											b .mp_foc_push_a64
										.mp_foc_off_a64:
											bic w10, w10, wabi.WIN_STATE_FOCUSED
										.mp_foc_push_a64:
											str w10, [x19, MacWindowState.state]
											mov w11, wabi.EV_FOCUS
											str w11, [sp, frame.ev + wabi.InputEvent.kind]
											str w9, [sp, frame.ev + wabi.InputEvent.flags]
											str xzr, [sp, frame.ev + wabi.InputEvent.a]
											str xzr, [sp, frame.ev + wabi.InputEvent.c]
											str xzr, [sp, frame.ev + wabi.InputEvent.time_ms]
											mov x0, x20
											add x1, sp, frame.ev
											bl evq_push

										.mp_chk_close_a64:
											ldr w9, [x19, MacWindowState.cfg_flags]
											tst w9, wabi.WIN_CFG_HIDDEN
											b.ne .mp_ok_a64
											ldr w9, [x19, MacWindowState.state]
											tst w9, wabi.WIN_STATE_CLOSE_REQUESTED
											b.ne .mp_ok_a64
											adr x0, mac_sel_is_visible
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											ldr x0, [x19, MacWindowState.ns_win]
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											tst w0, 0xff
											b.ne .mp_ok_a64
											ldr w9, [x19, MacWindowState.state]
											orr w9, w9, wabi.WIN_STATE_CLOSE_REQUESTED
											str w9, [x19, MacWindowState.state]
											mov w9, wabi.EV_CLOSE
											str w9, [sp, frame.ev + wabi.InputEvent.kind]
											str wzr, [sp, frame.ev + wabi.InputEvent.flags]
											str xzr, [sp, frame.ev + wabi.InputEvent.a]
											str xzr, [sp, frame.ev + wabi.InputEvent.c]
											str xzr, [sp, frame.ev + wabi.InputEvent.time_ms]
											mov x0, x20
											add x1, sp, frame.ev
											bl evq_push

										.mp_ok_a64:
											ldr x0, [sp, frame.pool]
											cbz x0, .mp_ret0_a64
											ldr x9, [x21, dar.DarwinProcs.autorelease_pool_pop]
											cbz x9, .mp_ret0_a64
											blr x9                                          // advise:contract cb_dar_1
										.mp_ret0_a64:
											mov x0, 0
										.mp_done_a64:
										end
										ret
									end

									// CALayer can keep the image after the surface, window and procs are gone.
									// Build a private data object once; after publication even its header is immutable.
								_release_snapshot:
									do
										let info @ abi.arg0, selector @ abi.arg1, send @ abi.t0
										frame save abi.lr, align 16
											send = mem64[info + _Snapshot.send]
											selector = mem64[info + _Snapshot.release_sel]
											info = mem64[info + _Snapshot.owner]
											invoke_ind @send // advise:contract cb_dar_2
										end
										ret
									end

								_snapshot_provider:
									do
										let procs @ abi.s0, surface @ abi.s1, owner @ abi.s2, length @ abi.s3, release_sel @ abi.s4
										let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0, fn @ abi.t0
										frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
											procs = a0
											surface = a1
											// Don't copy spare capacity after a scale decrease or assume final row padding.
											length = mem32[surface + wabi.Surface.stride_bytes]
											fn = mem32[surface + wabi.Surface.height]
											length *= fn
											fn = mem64[surface + wabi.Surface.byte_len]
											if length >u fn then
												length = fn
											end
											addr.near @a0, mac_cls_data
											fn = mem64[procs + dar.DarwinProcs.objc_get_class]
											invoke_ind @fn // advise:contract cb_dar_1
											owner = result
											addr.near @a0, mac_sel_alloc
											fn = mem64[procs + dar.DarwinProcs.sel_register_name]
											invoke_ind @fn // advise:contract cb_dar_1
											a1 = result
											a0 = owner
											fn = mem64[procs + dar.DarwinProcs.objc_msg_send]
											invoke_ind @fn // advise:contract cb_dar_2
											owner = result
											addr.near @a0, mac_sel_init_length
											fn = mem64[procs + dar.DarwinProcs.sel_register_name]
											invoke_ind @fn // advise:contract cb_dar_1
											a1 = result
											a0 = owner
											a2 = _Snapshot.SIZE
											fn = mem64[procs + dar.DarwinProcs.objc_msg_send]
											invoke_ind @fn // advise:contract cb_dar_3
											if result == 0 then
												goto .done
											end
											owner = result
											addr.near @a0, mac_sel_release
											fn = mem64[procs + dar.DarwinProcs.sel_register_name]
											invoke_ind @fn // advise:contract cb_dar_1
											release_sel = result
											addr.near @a0, mac_sel_append_bytes
											fn = mem64[procs + dar.DarwinProcs.sel_register_name]
											invoke_ind @fn // advise:contract cb_dar_1
											a1 = result
											a0 = owner
											a2 = mem64[surface + wabi.Surface.pixels]
											a3 = length
											fn = mem64[procs + dar.DarwinProcs.objc_msg_send]
											invoke_ind @fn // advise:contract cb_dar_4
											addr.near @a0, mac_sel_mutable_bytes
											fn = mem64[procs + dar.DarwinProcs.sel_register_name]
											invoke_ind @fn // advise:contract cb_dar_1
											a1 = result
											a0 = owner
											fn = mem64[procs + dar.DarwinProcs.objc_msg_send]
											invoke_ind @fn // advise:contract cb_dar_2
											if result ~= 0 then
												fn = mem64[procs + dar.DarwinProcs.objc_msg_send]
												mem64[result + _Snapshot.owner] = owner
												mem64[result + _Snapshot.send] = fn
												mem64[result + _Snapshot.release_sel] = release_sel
												a0 := result
												a1 = result
												a1 += _Snapshot.SIZE
												a2 = length
												addr.near @a3, _release_snapshot
												fn = mem64[procs + dar.DarwinProcs.cg_data_provider_with_data]
												invoke_ind @fn // advise:contract cb_dar_4
												if result ~= 0 then
													goto .done
												end
											end
											a0 = owner
											a1 = release_sel
											fn = mem64[procs + dar.DarwinProcs.objc_msg_send]
											invoke_ind @fn // advise:contract cb_dar_2
											result = 0
											.done:
										end
										ret
									end
								// present(arg0=MacWindowState*, arg1=const Surface*, arg2=const DamageRect*_or_0) -> ret0=WIN_OK / err
								// Presents premultiplied 0xAARRGGBB pixels via CGImageCreate (zero byte-swizzle) -> [content_layer setContents:cgImage].
								present:
									if_arch x86_64
										frame save rbx, r12, r13, r14, locals(cs: u64, prov: u64, img: u64), outargs 48, align 16
											mov rbx, rdi                                    // mac_win
											mov r12, rsi                                    // surface
											mov rax, wabi.WIN_EINVAL
											test rbx, rbx
											jz .mpr_done_x64
											test r12, r12
											jz .mpr_done_x64
											mov r13, [rbx + MacWindowState.procs]
											test r13, r13
											jz .mpr_done_x64
											mov rax, wabi.WIN_ECLOSED
											cmp qword [rbx + MacWindowState.content_layer], 0
											je .mpr_done_x64
											mov rax, wabi.WIN_EUNSUPPORTED
											cmp qword [r13 + dar.DarwinProcs.cg_data_provider_with_data], 0
											je .mpr_done_x64
											cmp qword [r13 + dar.DarwinProcs.cg_image_release], 0
											je .mpr_done_x64
											cmp qword [r13 + dar.DarwinProcs.cg_data_provider_release], 0
											je .mpr_done_x64
											cmp qword [r13 + dar.DarwinProcs.cg_image_create], 0
											je .mpr_done_x64

											mov qword [rsp + frame.cs], 0
											mov qword [rsp + frame.prov], 0
											mov qword [rsp + frame.img], 0

											// Issue #123: Prefer sRGB CGColorSpaceCreateWithName(kCGColorSpaceSRGB) if ext_procs provides it,
											// falling back cleanly to CGColorSpaceCreateDeviceRGB().
											mov r14, [rbx + MacWindowState.ext_procs]
											test r14, r14
											jz .mpr_dev_rgb_x64
											cmp qword [r14 + MacExtProcs.cg_color_space_create_with_name], 0
											je .mpr_dev_rgb_x64
											mov rdi, [r14 + MacExtProcs.k_cg_color_space_srgb]
											test rdi, rdi
											jz .mpr_srgb_nsstr_x64
											mov rdi, [rdi]
											test rdi, rdi
											jnz .mpr_srgb_call_x64
										.mpr_srgb_nsstr_x64:
											// Toll-free bridged NSString @"kCGColorSpaceSRGB" as CFStringRef
											lea rdi, [rel mac_cls_nsstr]
											mov rax, [r13 + dar.DarwinProcs.objc_get_class]
											call rax                                        // advise:contract cb_dar_1
											mov r14, rax
											lea rdi, [rel mac_sel_str_utf8]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											lea rdx, [rel mac_str_cs_srgb]
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
											mov rdi, rax
											mov r14, [rbx + MacWindowState.ext_procs]
										.mpr_srgb_call_x64:
											test rdi, rdi
											jz .mpr_dev_rgb_x64
											mov rax, [r14 + MacExtProcs.cg_color_space_create_with_name]
											call rax                                        // advise:contract cb_dar_1
											test rax, rax
											jnz .mpr_cs_ok_x64
										.mpr_dev_rgb_x64:
											mov rax, [r13 + dar.DarwinProcs.cg_color_space_device_rgb]
											test rax, rax
											jz .mpr_unsup_x64
											call rax                                        // advise:contract cb_dar_0
											test rax, rax
											jz .mpr_io_x64
										.mpr_cs_ok_x64:
											mov [rsp + frame.cs], rax

											mov rdi, r13
											mov rsi, r12
											call _snapshot_provider
											test rax, rax
											jz .mpr_cleanup_io_x64
											mov [rsp + frame.prov], rax

											// img = CGImageCreate(w, h, 8, 32, stride_bytes, cs, CG_BITMAP_ARGB8888_PREMUL, prov, 0, 0, 0)
											mov edi, [r12 + wabi.Surface.width]
											mov esi, [r12 + wabi.Surface.height]
											mov edx, 8
											mov ecx, 32
											mov r8d, [r12 + wabi.Surface.stride_bytes]
											mov r9, [rsp + frame.cs]
											mov qword [rsp + 0], dar.CG_BITMAP_ARGB8888_PREMUL
											mov [rsp + 8], rax
											mov qword [rsp + 16], 0
											mov qword [rsp + 24], 0
											mov qword [rsp + 32], dar.CG_COLOR_RENDERING_INTENT_DEFAULT
											mov rax, [r13 + dar.DarwinProcs.cg_image_create]
											call rax                                        // advise:contract cb_dar_6
											test rax, rax
											jz .mpr_cleanup_io_x64
											mov [rsp + frame.img], rax

											// [content_layer setContents:img]
											lea rdi, [rel mac_sel_set_contents]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, [rbx + MacWindowState.content_layer]
											mov rsi, rax
											mov rdx, [rsp + frame.img]
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
											xor r14d, r14d
											jmp .mpr_cleanup_x64

										.mpr_cleanup_io_x64:
											mov r14, wabi.WIN_EIO
										.mpr_cleanup_x64:
											mov rdi, [rsp + frame.img]
											test rdi, rdi
											jz .mpr_rel_prov_x64
											mov rax, [r13 + dar.DarwinProcs.cg_image_release]
											call rax                                        // advise:contract cb_dar_1
										.mpr_rel_prov_x64:
											mov rdi, [rsp + frame.prov]
											test rdi, rdi
											jz .mpr_rel_cs_x64
											mov rax, [r13 + dar.DarwinProcs.cg_data_provider_release]
											call rax                                        // advise:contract cb_dar_1
										.mpr_rel_cs_x64:
											mov rdi, [rsp + frame.cs]
											test rdi, rdi
											jz .mpr_ret_x64
											mov rax, [r13 + dar.DarwinProcs.cg_color_space_release]
											test rax, rax
											jz .mpr_ret_x64
											call rax                                        // advise:contract cb_dar_1
										.mpr_ret_x64:
											mov rax, r14
											jmp .mpr_done_x64
										.mpr_io_x64:
											mov rax, wabi.WIN_EIO
											jmp .mpr_done_x64
										.mpr_unsup_x64:
											mov rax, wabi.WIN_EUNSUPPORTED
										.mpr_done_x64:
										end
										ret
									elseif_arch aarch64
										frame save x30, x19, x20, x21, x22, x23, locals(cs: u64, prov: u64, img: u64), outargs 32, align 16
											mov x19, x0                                     // mac_win
											mov x20, x1                                     // surface
											mov x0, wabi.WIN_EINVAL
											cbz x19, .mpr_done_a64
											cbz x20, .mpr_done_a64
											ldr x21, [x19, MacWindowState.procs]
											cbz x21, .mpr_done_a64
											mov x0, wabi.WIN_ECLOSED
											ldr x9, [x19, MacWindowState.content_layer]
											cbz x9, .mpr_done_a64
											mov x0, wabi.WIN_EUNSUPPORTED
											ldr x9, [x21, dar.DarwinProcs.cg_data_provider_with_data]
											cbz x9, .mpr_done_a64
											ldr x9, [x21, dar.DarwinProcs.cg_image_release]
											cbz x9, .mpr_done_a64
											ldr x9, [x21, dar.DarwinProcs.cg_data_provider_release]
											cbz x9, .mpr_done_a64
											ldr x9, [x21, dar.DarwinProcs.cg_image_create]
											cbz x9, .mpr_done_a64

											str xzr, [sp, frame.cs]
											str xzr, [sp, frame.prov]
											str xzr, [sp, frame.img]

											// Issue #123: Prefer sRGB CGColorSpaceCreateWithName(kCGColorSpaceSRGB) if ext_procs provides it,
											// falling back cleanly to CGColorSpaceCreateDeviceRGB().
											ldr x23, [x19, MacWindowState.ext_procs]
											cbz x23, .mpr_dev_rgb_a64
											ldr x9, [x23, MacExtProcs.cg_color_space_create_with_name]
											cbz x9, .mpr_dev_rgb_a64
											ldr x0, [x23, MacExtProcs.k_cg_color_space_srgb]
											cbz x0, .mpr_srgb_nsstr_a64
											ldr x0, [x0]
											cbnz x0, .mpr_srgb_call_a64
										.mpr_srgb_nsstr_a64:
											adr x0, mac_cls_nsstr
											ldr x9, [x21, dar.DarwinProcs.objc_get_class]
											blr x9                                          // advise:contract cb_dar_1
											mov x22, x0
											adr x0, mac_sel_str_utf8
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											adr x2, mac_str_cs_srgb
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3
										.mpr_srgb_call_a64:
											cbz x0, .mpr_dev_rgb_a64
											ldr x9, [x23, MacExtProcs.cg_color_space_create_with_name]
											blr x9                                          // advise:contract cb_dar_1
											cbnz x0, .mpr_cs_ok_a64
										.mpr_dev_rgb_a64:
											ldr x9, [x21, dar.DarwinProcs.cg_color_space_device_rgb]
											cbz x9, .mpr_unsup_a64
											blr x9                                          // advise:contract cb_dar_0
											cbz x0, .mpr_io_a64
										.mpr_cs_ok_a64:
											str x0, [sp, frame.cs]

											mov x0, x21
											mov x1, x20
											bl _snapshot_provider
											cbz x0, .mpr_cleanup_io_a64
											str x0, [sp, frame.prov]

											// CGImageCreate(w, h, 8, 32, stride_bytes, cs, CG_BITMAP_ARGB8888_PREMUL, prov, 0, 0, 0)
											// Darwin ARM64 packs non-8B stack args to natural alignment: decode@+0, bool@+8, int32 intent@+12!
											mov x7, x0                                      // arg7 = prov
											ldr w0, [x20, wabi.Surface.width]
											ldr w1, [x20, wabi.Surface.height]
											mov x2, 8
											mov x3, 32
											ldr w4, [x20, wabi.Surface.stride_bytes]
											ldr x5, [sp, frame.cs]
											mov w6, dar.CG_BITMAP_ARGB8888_PREMUL
											str xzr, [sp, 0]                                // arg8 = decode (const CGFloat*)
											strb wzr, [sp, 8]                               // arg9 = shouldInterpolate (bool)
											str wzr, [sp, 12]                               // arg10 = intent (CGColorRenderingIntent / int32)
											ldr x9, [x21, dar.DarwinProcs.cg_image_release]
											cbz x9, .mpr_done_a64
											ldr x9, [x21, dar.DarwinProcs.cg_data_provider_release]
											cbz x9, .mpr_done_a64
											ldr x9, [x21, dar.DarwinProcs.cg_image_create]
											blr x9                                          // advise:contract cb_dar_6
											cbz x0, .mpr_cleanup_io_a64
											str x0, [sp, frame.img]

											adr x0, mac_sel_set_contents
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											ldr x0, [x19, MacWindowState.content_layer]
											ldr x2, [sp, frame.img]
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3
											mov x22, 0
											b .mpr_cleanup_a64

										.mpr_cleanup_io_a64:
											mov x22, wabi.WIN_EIO
										.mpr_cleanup_a64:
											ldr x0, [sp, frame.img]
											cbz x0, .mpr_rel_prov_a64
											ldr x9, [x21, dar.DarwinProcs.cg_image_release]
											blr x9                                          // advise:contract cb_dar_1
										.mpr_rel_prov_a64:
											ldr x0, [sp, frame.prov]
											cbz x0, .mpr_rel_cs_a64
											ldr x9, [x21, dar.DarwinProcs.cg_data_provider_release]
											blr x9                                          // advise:contract cb_dar_1
										.mpr_rel_cs_a64:
											ldr x0, [sp, frame.cs]
											cbz x0, .mpr_ret_a64
											ldr x9, [x21, dar.DarwinProcs.cg_color_space_release]
											cbz x9, .mpr_ret_a64
											blr x9                                          // advise:contract cb_dar_1
										.mpr_ret_a64:
											mov x0, x22
											b .mpr_done_a64
										.mpr_io_a64:
											mov x0, wabi.WIN_EIO
											b .mpr_done_a64
										.mpr_unsup_a64:
											mov x0, wabi.WIN_EUNSUPPORTED
										.mpr_done_a64:
										end
										ret
									end

									// set_title(arg0=MacWindowState*, arg1=title_utf8_z) -> ret0=WIN_OK / err
								set_title:
									if_arch x86_64
										frame save rbx, r12, r13, r14, align 16
											mov rbx, rdi
											mov r12, rsi
											mov rax, wabi.WIN_EINVAL
											test rbx, rbx
											jz .mst_done_x64
											test r12, r12
											jz .mst_done_x64
											mov r13, [rbx + MacWindowState.procs]
											test r13, r13
											jz .mst_done_x64
											mov rax, wabi.WIN_ECLOSED
											cmp qword [rbx + MacWindowState.ns_win], 0
											je .mst_done_x64

											// nsstr = [NSString stringWithUTF8String:title_utf8_z]
											lea rdi, [rel mac_cls_nsstr]
											mov rax, [r13 + dar.DarwinProcs.objc_get_class]
											call rax                                        // advise:contract cb_dar_1
											mov r14, rax
											lea rdi, [rel mac_sel_str_utf8]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rdx, r12
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
											mov r14, rax

											lea rdi, [rel mac_sel_set_title]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, [rbx + MacWindowState.ns_win]
											mov rsi, rax
											mov rdx, r14
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
											xor eax, eax
										.mst_done_x64:
										end
										ret
									elseif_arch aarch64
										frame save x30, x19, x20, x21, x22, align 16
											mov x19, x0
											mov x20, x1
											mov x0, wabi.WIN_EINVAL
											cbz x19, .mst_done_a64
											cbz x20, .mst_done_a64
											ldr x21, [x19, MacWindowState.procs]
											cbz x21, .mst_done_a64
											mov x0, wabi.WIN_ECLOSED
											ldr x9, [x19, MacWindowState.ns_win]
											cbz x9, .mst_done_a64

											adr x0, mac_cls_nsstr
											ldr x9, [x21, dar.DarwinProcs.objc_get_class]
											blr x9                                          // advise:contract cb_dar_1
											mov x22, x0
											adr x0, mac_sel_str_utf8
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											mov x2, x20
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3
											mov x22, x0

											adr x0, mac_sel_set_title
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											ldr x0, [x19, MacWindowState.ns_win]
											mov x2, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3
											mov x0, 0
										.mst_done_a64:
										end
										ret
									end

									// op(arg0=MacWindowState*, arg1=WIN_OP_*, arg2=arg) -> ret0=WIN_OK / err
								op:
									if_arch x86_64
										frame save rbx, r12, r13, r14, locals(cs: u64, prov: u64, img: u64, nsimg: u64), outargs 48, align 16
											mov rbx, rdi
											mov r12d, esi                                   // op
											mov r14, rdx                                    // arg (64-bit for WARP_POINTER / CURSOR_IMAGE)
											mov rax, wabi.WIN_EINVAL
											test rbx, rbx
											jz .mop_done_x64
											mov r13, [rbx + MacWindowState.procs]
											test r13, r13
											jz .mop_done_x64
											mov rax, wabi.WIN_ECLOSED
											cmp qword [rbx + MacWindowState.ns_win], 0
											je .mop_done_x64

											cmp r12d, wabi.WIN_OP_START_MOVE
											je .mop_move_x64
											cmp r12d, wabi.WIN_OP_START_RESIZE
											je .mop_unsup_x64
											cmp r12d, wabi.WIN_OP_MINIMIZE
											je .mop_min_x64
											cmp r12d, wabi.WIN_OP_TOGGLE_MAX
											je .mop_zoom_x64
											cmp r12d, wabi.WIN_OP_SET_CURSOR
											je .mop_cur_x64
											cmp r12d, wabi.WIN_OP_TOGGLE_FULLSCREEN
											je .mop_fs_x64
											cmp r12d, wabi.WIN_OP_SET_CURSOR_MODE
											je .mop_cmode_x64
											cmp r12d, wabi.WIN_OP_WARP_POINTER
											je .mop_warp_x64
											cmp r12d, wabi.WIN_OP_SET_CURSOR_IMAGE
											je .mop_curimg_x64
											cmp r12d, wabi.WIN_OP_SET_SIZE
											je .mop_setsize_x64
											cmp r12d, wabi.WIN_OP_SET_CAPTURE
											je .mop_ok_x64
											mov rax, wabi.WIN_EINVAL
											jmp .mop_done_x64

										.mop_move_x64:
											mov r14, [rbx + MacWindowState.last_down_event]
											test r14, r14
											jz .mop_again_x64
											lea rdi, [rel mac_sel_drag_win]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, [rbx + MacWindowState.ns_win]
											mov rsi, rax
											mov rdx, r14
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
											xor eax, eax
											jmp .mop_done_x64

										.mop_min_x64:
											lea rdi, [rel mac_sel_miniaturize]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, [rbx + MacWindowState.ns_win]
											mov rsi, rax
											xor edx, edx
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
											xor eax, eax
											jmp .mop_done_x64

										.mop_zoom_x64:
											lea rdi, [rel mac_sel_zoom]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, [rbx + MacWindowState.ns_win]
											mov rsi, rax
											xor edx, edx
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
											xor eax, eax
											jmp .mop_done_x64

										.mop_cur_x64:
											cmp r14d, wabi.CURSOR_SHAPE_COUNT
											jae .mop_inval_x64
											lea r12, [rel mac_sel_cur_arrow]
											cmp r14d, wabi.CURSOR_SHAPE_TEXT
											jne .mc1_x64
											lea r12, [rel mac_sel_cur_ibeam]
											jmp .mc_go_x64
										.mc1_x64:
											cmp r14d, wabi.CURSOR_SHAPE_POINTER
											jne .mc2_x64
											lea r12, [rel mac_sel_cur_hand]
											jmp .mc_go_x64
										.mc2_x64:
											cmp r14d, wabi.CURSOR_SHAPE_EW
											jne .mc3_x64
											lea r12, [rel mac_sel_cur_ew]
											jmp .mc_go_x64
										.mc3_x64:
											cmp r14d, wabi.CURSOR_SHAPE_NS
											jne .mc4_x64
											lea r12, [rel mac_sel_cur_ns]
											jmp .mc_go_x64
										.mc4_x64:
											cmp r14d, wabi.CURSOR_SHAPE_CONTEXT_MENU
											jne .mc5_x64
											lea r12, [rel mac_sel_cur_ctx]
											jmp .mc_go_x64
										.mc5_x64:
											cmp r14d, wabi.CURSOR_SHAPE_CELL
											je .mc_cross_x64
											cmp r14d, wabi.CURSOR_SHAPE_CROSSHAIR
											je .mc_cross_x64
											cmp r14d, wabi.CURSOR_SHAPE_NWSE
											je .mc_cross_x64
											cmp r14d, wabi.CURSOR_SHAPE_NESW
											jne .mc6_x64
										.mc_cross_x64:
											lea r12, [rel mac_sel_cur_cross]
											jmp .mc_go_x64
										.mc6_x64:
											cmp r14d, wabi.CURSOR_SHAPE_VERTICAL_TEXT
											jne .mc7_x64
											lea r12, [rel mac_sel_cur_vibeam]
											jmp .mc_go_x64
										.mc7_x64:
											cmp r14d, wabi.CURSOR_SHAPE_ALIAS
											jne .mc8_x64
											lea r12, [rel mac_sel_cur_link]
											jmp .mc_go_x64
										.mc8_x64:
											cmp r14d, wabi.CURSOR_SHAPE_COPY
											jne .mc9_x64
											lea r12, [rel mac_sel_cur_copy]
											jmp .mc_go_x64
										.mc9_x64:
											cmp r14d, wabi.CURSOR_SHAPE_NO_DROP
											je .mc_no_x64
											cmp r14d, wabi.CURSOR_SHAPE_NOT_ALLOWED
											jne .mc10_x64
										.mc_no_x64:
											lea r12, [rel mac_sel_cur_notallow]
											jmp .mc_go_x64
										.mc10_x64:
											cmp r14d, wabi.CURSOR_SHAPE_GRAB
											je .mc_grab_x64
											cmp r14d, wabi.CURSOR_SHAPE_MOVE
											je .mc_grab_x64
											cmp r14d, wabi.CURSOR_SHAPE_ALL_SCROLL
											jne .mc11_x64
										.mc_grab_x64:
											lea r12, [rel mac_sel_cur_openhand]
											jmp .mc_go_x64
										.mc11_x64:
											cmp r14d, wabi.CURSOR_SHAPE_GRABBING
											jne .mc_go_x64
											lea r12, [rel mac_sel_cur_closedhand]
										.mc_go_x64:
											lea rdi, [rel mac_cls_nscursor]
											mov rax, [r13 + dar.DarwinProcs.objc_get_class]
											call rax                                        // advise:contract cb_dar_1
											mov r14, rax
											mov rdi, r12
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											test rax, rax
											jz .mop_ok_x64
											mov r14, rax
											lea rdi, [rel mac_sel_set]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
										.mop_ok_x64:
											xor eax, eax
											jmp .mop_done_x64

										.mop_curimg_x64:
											test r14, r14
											jnz .mop_ci_set_x64
											// arg == 0: release cached custom NSCursor* and revert to arrowCursor
											mov r12, [rbx + MacWindowState.custom_cursor]
											mov qword [rbx + MacWindowState.custom_cursor], 0
											test r12, r12
											jz .mop_ci_rev_x64
											lea rdi, [rel mac_sel_release]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r12
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
										.mop_ci_rev_x64:
											lea r12, [rel mac_sel_cur_arrow]
											jmp .mc_go_x64
										.mop_ci_set_x64:
											cmp qword [r14 + wabi.WinCursorImage.pixels], 0
											je .mop_inval_x64
											mov eax, [r14 + wabi.WinCursorImage.width]
											test eax, eax
											jz .mop_inval_x64
											cmp eax, 128
											ja .mop_inval_x64
											mov ecx, [r14 + wabi.WinCursorImage.height]
											test ecx, ecx
											jz .mop_inval_x64
											cmp ecx, 128
											ja .mop_inval_x64
											mov edx, [r14 + wabi.WinCursorImage.hot_x]
											test edx, edx
											js .mop_inval_x64
											cmp edx, eax
											jae .mop_inval_x64
											mov edx, [r14 + wabi.WinCursorImage.hot_y]
											test edx, edx
											js .mop_inval_x64
											cmp edx, ecx
											jae .mop_inval_x64
											cmp qword [r13 + dar.DarwinProcs.cg_color_space_device_rgb], 0
											je .mop_unsup_x64
											cmp qword [r13 + dar.DarwinProcs.cg_data_provider_with_data], 0
											je .mop_unsup_x64
											cmp qword [r13 + dar.DarwinProcs.cg_image_create], 0
											je .mop_unsup_x64
											mov qword [rsp + frame.cs], 0
											mov qword [rsp + frame.prov], 0
											mov qword [rsp + frame.img], 0
											mov qword [rsp + frame.nsimg], 0
											mov rax, [r13 + dar.DarwinProcs.cg_color_space_device_rgb]
											call rax                                        // advise:contract cb_dar_0
											test rax, rax
											jz .mop_ci_io_x64
											mov [rsp + frame.cs], rax
											mov eax, [r14 + wabi.WinCursorImage.width]
											mov ecx, [r14 + wabi.WinCursorImage.height]
											imul rax, rcx
											shl rax, 2
											xor edi, edi
											mov rsi, [r14 + wabi.WinCursorImage.pixels]
											mov rdx, rax
											xor ecx, ecx
											mov rax, [r13 + dar.DarwinProcs.cg_data_provider_with_data]
											call rax                                        // advise:contract cb_dar_4
											test rax, rax
											jz .mop_ci_io_x64
											mov [rsp + frame.prov], rax
											mov edi, [r14 + wabi.WinCursorImage.width]
											mov esi, [r14 + wabi.WinCursorImage.height]
											mov edx, 8
											mov ecx, 32
											mov r8d, edi
											shl r8d, 2
											mov r9, [rsp + frame.cs]
											mov qword [rsp + 0], dar.CG_BITMAP_ARGB8888_PREMUL
											mov [rsp + 8], rax
											mov qword [rsp + 16], 0
											mov qword [rsp + 24], 0
											mov qword [rsp + 32], dar.CG_COLOR_RENDERING_INTENT_DEFAULT
											mov rax, [r13 + dar.DarwinProcs.cg_image_create]
											call rax                                        // advise:contract cb_dar_6
											test rax, rax
											jz .mop_ci_io_x64
											mov [rsp + frame.img], rax
											// nsimg = [[NSImage alloc] initWithCGImage:img size:CGSize(w, h)]
											lea rdi, [rel mac_cls_nsimage]
											mov rax, [r13 + dar.DarwinProcs.objc_get_class]
											call rax                                        // advise:contract cb_dar_1
											test rax, rax
											jz .mop_ci_io_x64
											mov r12, rax
											lea rdi, [rel mac_sel_alloc]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r12
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											test rax, rax
											jz .mop_ci_io_x64
											mov r12, rax
											lea rdi, [rel mac_sel_init_cgimg]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov ecx, [r14 + wabi.WinCursorImage.width]
											cvtsi2sd xmm0, rcx
											mov ecx, [r14 + wabi.WinCursorImage.height]
											cvtsi2sd xmm1, rcx
											mov rdi, r12
											mov rsi, rax
											mov rdx, [rsp + frame.img]
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
											test rax, rax
											jz .mop_ci_io_x64
											mov [rsp + frame.nsimg], rax
											// cur = [[NSCursor alloc] initWithImage:nsimg hotSpot:CGPoint(hx, hy)]
											lea rdi, [rel mac_cls_nscursor]
											mov rax, [r13 + dar.DarwinProcs.objc_get_class]
											call rax                                        // advise:contract cb_dar_1
											test rax, rax
											jz .mop_ci_io_x64
											mov r12, rax
											lea rdi, [rel mac_sel_alloc]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r12
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											test rax, rax
											jz .mop_ci_io_x64
											mov r12, rax
											lea rdi, [rel mac_sel_init_curimg]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											movsxd rcx, dword [r14 + wabi.WinCursorImage.hot_x]
											cvtsi2sd xmm0, rcx
											movsxd rcx, dword [r14 + wabi.WinCursorImage.hot_y]
											cvtsi2sd xmm1, rcx
											mov rdi, r12
											mov rsi, rax
											mov rdx, [rsp + frame.nsimg]
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
											test rax, rax
											jz .mop_ci_io_x64
											mov r12, rax                                    // new NSCursor*
											// Release previous custom_cursor and cache new one
											mov r14, [rbx + MacWindowState.custom_cursor]
											mov [rbx + MacWindowState.custom_cursor], r12
											test r14, r14
											jz .mop_ci_apply_x64
											lea rdi, [rel mac_sel_release]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
										.mop_ci_apply_x64:
											lea rdi, [rel mac_sel_set]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r12
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											xor r14d, r14d
											jmp .mop_ci_cln_x64
										.mop_ci_io_x64:
											mov r14, wabi.WIN_EIO
										.mop_ci_cln_x64:
											mov rdi, [rsp + frame.nsimg]
											test rdi, rdi
											jz .mop_ci_ri_x64
											lea rdi, [rel mac_sel_release]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, [rsp + frame.nsimg]
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
										.mop_ci_ri_x64:
											mov rdi, [rsp + frame.img]
											test rdi, rdi
											jz .mop_ci_rp_x64
											mov rax, [r13 + dar.DarwinProcs.cg_image_release]
											test rax, rax
											jz .mop_ci_rp_x64
											call rax                                        // advise:contract cb_dar_1
										.mop_ci_rp_x64:
											mov rdi, [rsp + frame.prov]
											test rdi, rdi
											jz .mop_ci_rc_x64
											mov rax, [r13 + dar.DarwinProcs.cg_data_provider_release]
											test rax, rax
											jz .mop_ci_rc_x64
											call rax                                        // advise:contract cb_dar_1
										.mop_ci_rc_x64:
											mov rdi, [rsp + frame.cs]
											test rdi, rdi
											jz .mop_ci_ret_x64
											mov rax, [r13 + dar.DarwinProcs.cg_color_space_release]
											test rax, rax
											jz .mop_ci_ret_x64
											call rax                                        // advise:contract cb_dar_1
										.mop_ci_ret_x64:
											mov rax, r14
											jmp .mop_done_x64

										.mop_fs_x64:
											lea rdi, [rel mac_sel_toggle_fs]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, [rbx + MacWindowState.ns_win]
											mov rsi, rax
											xor edx, edx
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
											xor dword [rbx + MacWindowState.state], wabi.WIN_STATE_FULLSCREEN
											xor eax, eax
											jmp .mop_done_x64

										.mop_cmode_x64:
											cmp r14d, wabi.CURSOR_MODE_COUNT
											jae .mop_inval_x64
											mov [rbx + MacWindowState.cursor_mode], r14d
											lea rdi, [rel mac_cls_nscursor]
											mov rax, [r13 + dar.DarwinProcs.objc_get_class]
											call rax                                        // advise:contract cb_dar_1
											mov r12, rax
											lea rdi, [rel mac_sel_unhide]
											test r14d, r14d
											jz .mop_cm_s_x64
											lea rdi, [rel mac_sel_hide]
										.mop_cm_s_x64:
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r12
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											mov r12, [rbx + MacWindowState.ext_procs]
											test r12, r12
											jz .mop_cm_ok_x64
											mov rax, [r12 + MacExtProcs.cg_associate_mouse]
											test rax, rax
											jz .mop_cm_ok_x64
											mov edi, 1
											cmp r14d, wabi.CURSOR_MODE_LOCKED
											jne .mop_cm_assoc_x64
											xor edi, edi
										.mop_cm_assoc_x64:
											call rax                                        // advise:contract cb_dar_1
										.mop_cm_ok_x64:
											xor eax, eax
											jmp .mop_done_x64

										.mop_warp_x64:
											mov r12, [rbx + MacWindowState.ext_procs]
											test r12, r12
											jz .mop_unsup_x64
											mov rax, [r12 + MacExtProcs.cg_warp_mouse]
											test rax, rax
											jz .mop_unsup_x64
											movsxd rcx, r14d                                // x
											sar r14, 32                                     // y
											cvtsi2sd xmm0, rcx
											cvtsi2sd xmm1, r14
											call rax                                        // advise:contract cb_dar_0
											xor eax, eax
											jmp .mop_done_x64

										.mop_setsize_x64:
											test dword [rbx + MacWindowState.state], wabi.WIN_STATE_MAXIMIZED | wabi.WIN_STATE_FULLSCREEN
											jnz .mop_again_x64
											mov eax, r14d
											cmp eax, 64
											jb .mop_inval_x64
											cmp eax, 16384
											ja .mop_inval_x64
											mov rcx, r14
											shr rcx, 32
											cmp ecx, 64
											jb .mop_inval_x64
											cmp ecx, 16384
											ja .mop_inval_x64
											lea rdi, [rel mac_sel_set_csize]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rsi, rax
											mov rdi, [rbx + MacWindowState.ns_win]
											mov eax, r14d
											mov rcx, r14
											shr rcx, 32
											cvtsi2sd xmm0, rax
											cvtsi2sd xmm1, rcx
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											cmp qword [rbx + MacWindowState.effect_view], 0
											je .mop_ss_save_x64
											cmp qword [rbx + MacWindowState.content_view], 0
											je .mop_ss_save_x64
											lea rdi, [rel mac_sel_set_fsize]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rsi, rax
											mov rdi, [rbx + MacWindowState.content_view]
											mov eax, r14d
											mov rcx, r14
											shr rcx, 32
											cvtsi2sd xmm0, rax
											cvtsi2sd xmm1, rcx
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
										.mop_ss_save_x64:
											mov eax, r14d
											mov [rbx + MacWindowState.width], eax
											mov rcx, r14
											shr rcx, 32
											mov [rbx + MacWindowState.height], ecx
											xor eax, eax
											jmp .mop_done_x64

										.mop_inval_x64:
											mov rax, wabi.WIN_EINVAL
											jmp .mop_done_x64
										.mop_again_x64:
											mov rax, wabi.WIN_EAGAIN
											jmp .mop_done_x64
										.mop_unsup_x64:
											mov rax, wabi.WIN_EUNSUPPORTED
										.mop_done_x64:
										end
										ret
									elseif_arch aarch64
										frame save x30, x19, x20, x21, x22, locals(cs: u64, prov: u64, img: u64, nsimg: u64), outargs 16, align 16
											mov x19, x0
											mov w20, w1
											mov x22, x2                                     // arg (64-bit for WARP_POINTER / CURSOR_IMAGE)
											mov x0, wabi.WIN_EINVAL
											cbz x19, .mop_done_a64
											ldr x21, [x19, MacWindowState.procs]
											cbz x21, .mop_done_a64
											mov x0, wabi.WIN_ECLOSED
											ldr x9, [x19, MacWindowState.ns_win]
											cbz x9, .mop_done_a64

											cmp w20, wabi.WIN_OP_START_MOVE
											b.eq .mop_move_a64
											cmp w20, wabi.WIN_OP_START_RESIZE
											b.eq .mop_unsup_a64
											cmp w20, wabi.WIN_OP_MINIMIZE
											b.eq .mop_min_a64
											cmp w20, wabi.WIN_OP_TOGGLE_MAX
											b.eq .mop_zoom_a64
											cmp w20, wabi.WIN_OP_SET_CURSOR
											b.eq .mop_cur_a64
											cmp w20, wabi.WIN_OP_TOGGLE_FULLSCREEN
											b.eq .mop_fs_a64
											cmp w20, wabi.WIN_OP_SET_CURSOR_MODE
											b.eq .mop_cmode_a64
											cmp w20, wabi.WIN_OP_WARP_POINTER
											b.eq .mop_warp_a64
											cmp w20, wabi.WIN_OP_SET_CURSOR_IMAGE
											b.eq .mop_curimg_a64
											cmp w20, wabi.WIN_OP_SET_SIZE
											b.eq .mop_setsize_a64
											cmp w20, wabi.WIN_OP_SET_CAPTURE
											b.eq .mop_ok_a64
											mov x0, wabi.WIN_EINVAL
											b .mop_done_a64

										.mop_move_a64:
											ldr x22, [x19, MacWindowState.last_down_event]
											cbz x22, .mop_again_a64
											adr x0, mac_sel_drag_win
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											ldr x0, [x19, MacWindowState.ns_win]
											mov x2, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3
											mov x0, 0
											b .mop_done_a64

										.mop_min_a64:
											adr x0, mac_sel_miniaturize
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											ldr x0, [x19, MacWindowState.ns_win]
											mov x2, 0
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3
											mov x0, 0
											b .mop_done_a64

										.mop_zoom_a64:
											adr x0, mac_sel_zoom
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											ldr x0, [x19, MacWindowState.ns_win]
											mov x2, 0
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3
											mov x0, 0
											b .mop_done_a64

										.mop_cur_a64:
											cmp w22, wabi.CURSOR_SHAPE_COUNT
											b.hs .mop_inval_a64
											adr x20, mac_sel_cur_arrow
											cmp w22, wabi.CURSOR_SHAPE_TEXT
											b.ne .mc1_a64
											adr x20, mac_sel_cur_ibeam
											b .mc_go_a64
										.mc1_a64:
											cmp w22, wabi.CURSOR_SHAPE_POINTER
											b.ne .mc2_a64
											adr x20, mac_sel_cur_hand
											b .mc_go_a64
										.mc2_a64:
											cmp w22, wabi.CURSOR_SHAPE_EW
											b.ne .mc3_a64
											adr x20, mac_sel_cur_ew
											b .mc_go_a64
										.mc3_a64:
											cmp w22, wabi.CURSOR_SHAPE_NS
											b.ne .mc4_a64
											adr x20, mac_sel_cur_ns
											b .mc_go_a64
										.mc4_a64:
											cmp w22, wabi.CURSOR_SHAPE_CONTEXT_MENU
											b.ne .mc5_a64
											adr x20, mac_sel_cur_ctx
											b .mc_go_a64
										.mc5_a64:
											cmp w22, wabi.CURSOR_SHAPE_CELL
											b.eq .mc_cross_a64
											cmp w22, wabi.CURSOR_SHAPE_CROSSHAIR
											b.eq .mc_cross_a64
											cmp w22, wabi.CURSOR_SHAPE_NWSE
											b.eq .mc_cross_a64
											cmp w22, wabi.CURSOR_SHAPE_NESW
											b.ne .mc6_a64
										.mc_cross_a64:
											adr x20, mac_sel_cur_cross
											b .mc_go_a64
										.mc6_a64:
											cmp w22, wabi.CURSOR_SHAPE_VERTICAL_TEXT
											b.ne .mc7_a64
											adr x20, mac_sel_cur_vibeam
											b .mc_go_a64
										.mc7_a64:
											cmp w22, wabi.CURSOR_SHAPE_ALIAS
											b.ne .mc8_a64
											adr x20, mac_sel_cur_link
											b .mc_go_a64
										.mc8_a64:
											cmp w22, wabi.CURSOR_SHAPE_COPY
											b.ne .mc9_a64
											adr x20, mac_sel_cur_copy
											b .mc_go_a64
										.mc9_a64:
											cmp w22, wabi.CURSOR_SHAPE_NO_DROP
											b.eq .mc_no_a64
											cmp w22, wabi.CURSOR_SHAPE_NOT_ALLOWED
											b.ne .mc10_a64
										.mc_no_a64:
											adr x20, mac_sel_cur_notallow
											b .mc_go_a64
										.mc10_a64:
											cmp w22, wabi.CURSOR_SHAPE_GRAB
											b.eq .mc_grab_a64
											cmp w22, wabi.CURSOR_SHAPE_MOVE
											b.eq .mc_grab_a64
											cmp w22, wabi.CURSOR_SHAPE_ALL_SCROLL
											b.ne .mc11_a64
										.mc_grab_a64:
											adr x20, mac_sel_cur_openhand
											b .mc_go_a64
										.mc11_a64:
											cmp w22, wabi.CURSOR_SHAPE_GRABBING
											b.ne .mc_go_a64
											adr x20, mac_sel_cur_closedhand
										.mc_go_a64:
											adr x0, mac_cls_nscursor
											ldr x9, [x21, dar.DarwinProcs.objc_get_class]
											blr x9                                          // advise:contract cb_dar_1
											mov x22, x0
											mov x0, x20
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											cbz x0, .mop_ok_a64
											mov x22, x0
											adr x0, mac_sel_set
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
										.mop_ok_a64:
											mov x0, 0
											b .mop_done_a64

										.mop_curimg_a64:
											cbnz x22, .mop_ci_set_a64
											ldr x20, [x19, MacWindowState.custom_cursor]
											str xzr, [x19, MacWindowState.custom_cursor]
											cbz x20, .mop_ci_rev_a64
											adr x0, mac_sel_release
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x20
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
										.mop_ci_rev_a64:
											adr x20, mac_sel_cur_arrow
											b .mc_go_a64
										.mop_ci_set_a64:
											ldr x9, [x22, wabi.WinCursorImage.pixels]
											cbz x9, .mop_inval_a64
											ldr w9, [x22, wabi.WinCursorImage.width]
											cbz w9, .mop_inval_a64
											cmp w9, 128
											b.hi .mop_inval_a64
											ldr w10, [x22, wabi.WinCursorImage.height]
											cbz w10, .mop_inval_a64
											cmp w10, 128
											b.hi .mop_inval_a64
											ldr w11, [x22, wabi.WinCursorImage.hot_x]
											tbnz w11, 31, .mop_inval_a64
											cmp w11, w9
											b.hs .mop_inval_a64
											ldr w11, [x22, wabi.WinCursorImage.hot_y]
											tbnz w11, 31, .mop_inval_a64
											cmp w11, w10
											b.hs .mop_inval_a64
											ldr x9, [x21, dar.DarwinProcs.cg_color_space_device_rgb]
											cbz x9, .mop_unsup_a64
											ldr x9, [x21, dar.DarwinProcs.cg_data_provider_with_data]
											cbz x9, .mop_unsup_a64
											ldr x9, [x21, dar.DarwinProcs.cg_image_create]
											cbz x9, .mop_unsup_a64
											str xzr, [sp, frame.cs]
											str xzr, [sp, frame.prov]
											str xzr, [sp, frame.img]
											str xzr, [sp, frame.nsimg]
											ldr x9, [x21, dar.DarwinProcs.cg_color_space_device_rgb]
											blr x9                                          // advise:contract cb_dar_0
											cbz x0, .mop_ci_io_a64
											str x0, [sp, frame.cs]
											ldr w9, [x22, wabi.WinCursorImage.width]
											ldr w10, [x22, wabi.WinCursorImage.height]
											mul x2, x9, x10
											lsl x2, x2, 2
											mov x0, 0
											ldr x1, [x22, wabi.WinCursorImage.pixels]
											mov x3, 0
											ldr x9, [x21, dar.DarwinProcs.cg_data_provider_with_data]
											blr x9                                          // advise:contract cb_dar_4
											cbz x0, .mop_ci_io_a64
											str x0, [sp, frame.prov]
											mov x7, x0                                      // arg7 = prov
											ldr w0, [x22, wabi.WinCursorImage.width]
											ldr w1, [x22, wabi.WinCursorImage.height]
											mov x2, 8
											mov x3, 32
											lsl w4, w0, 2                                   // bytesPerRow = w * 4
											ldr x5, [sp, frame.cs]
											mov w6, dar.CG_BITMAP_ARGB8888_PREMUL
											str xzr, [sp, 0]                                // decode
											strb wzr, [sp, 8]                               // shouldInterpolate
											str wzr, [sp, 12]                               // intent
											ldr x9, [x21, dar.DarwinProcs.cg_image_create]
											blr x9                                          // advise:contract cb_dar_6
											cbz x0, .mop_ci_io_a64
											str x0, [sp, frame.img]
											// nsimg = [[NSImage alloc] initWithCGImage:img size:CGSize(w, h)]
											adr x0, mac_cls_nsimage
											ldr x9, [x21, dar.DarwinProcs.objc_get_class]
											blr x9                                          // advise:contract cb_dar_1
											cbz x0, .mop_ci_io_a64
											mov x20, x0
											adr x0, mac_sel_alloc
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x20
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											cbz x0, .mop_ci_io_a64
											mov x20, x0
											adr x0, mac_sel_init_cgimg
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x20
											ldr x2, [sp, frame.img]
											ldr w9, [x22, wabi.WinCursorImage.width]
											ucvtf d0, w9
											ldr w9, [x22, wabi.WinCursorImage.height]
											ucvtf d1, w9
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3
											cbz x0, .mop_ci_io_a64
											str x0, [sp, frame.nsimg]
											// cur = [[NSCursor alloc] initWithImage:nsimg hotSpot:CGPoint(hx, hy)]
											adr x0, mac_cls_nscursor
											ldr x9, [x21, dar.DarwinProcs.objc_get_class]
											blr x9                                          // advise:contract cb_dar_1
											cbz x0, .mop_ci_io_a64
											mov x20, x0
											adr x0, mac_sel_alloc
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x20
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											cbz x0, .mop_ci_io_a64
											mov x20, x0
											adr x0, mac_sel_init_curimg
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x20
											ldr x2, [sp, frame.nsimg]
											ldrsw x9, [x22, wabi.WinCursorImage.hot_x]
											scvtf d0, x9
											ldrsw x9, [x22, wabi.WinCursorImage.hot_y]
											scvtf d1, x9
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3
											cbz x0, .mop_ci_io_a64
											mov x20, x0                                     // new NSCursor*
											ldr x22, [x19, MacWindowState.custom_cursor]
											str x20, [x19, MacWindowState.custom_cursor]
											cbz x22, .mop_ci_apply_a64
											adr x0, mac_sel_release
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
										.mop_ci_apply_a64:
											adr x0, mac_sel_set
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x20
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											mov x22, 0
											b .mop_ci_cln_a64
										.mop_ci_io_a64:
											mov x22, wabi.WIN_EIO
										.mop_ci_cln_a64:
											ldr x0, [sp, frame.nsimg]
											cbz x0, .mop_ci_ri_a64
											adr x0, mac_sel_release
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											ldr x0, [sp, frame.nsimg]
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
										.mop_ci_ri_a64:
											ldr x0, [sp, frame.img]
											cbz x0, .mop_ci_rp_a64
											ldr x9, [x21, dar.DarwinProcs.cg_image_release]
											cbz x9, .mop_ci_rp_a64
											blr x9                                          // advise:contract cb_dar_1
										.mop_ci_rp_a64:
											ldr x0, [sp, frame.prov]
											cbz x0, .mop_ci_rc_a64
											ldr x9, [x21, dar.DarwinProcs.cg_data_provider_release]
											cbz x9, .mop_ci_rc_a64
											blr x9                                          // advise:contract cb_dar_1
										.mop_ci_rc_a64:
											ldr x0, [sp, frame.cs]
											cbz x0, .mop_ci_ret_a64
											ldr x9, [x21, dar.DarwinProcs.cg_color_space_release]
											cbz x9, .mop_ci_ret_a64
											blr x9                                          // advise:contract cb_dar_1
										.mop_ci_ret_a64:
											mov x0, x22
											b .mop_done_a64

										.mop_fs_a64:
											adr x0, mac_sel_toggle_fs
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											ldr x0, [x19, MacWindowState.ns_win]
											mov x2, 0
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3
											ldr w9, [x19, MacWindowState.state]
											eor w9, w9, wabi.WIN_STATE_FULLSCREEN
											str w9, [x19, MacWindowState.state]
											mov x0, 0
											b .mop_done_a64

										.mop_cmode_a64:
											cmp w22, wabi.CURSOR_MODE_COUNT
											b.hs .mop_inval_a64
											str w22, [x19, MacWindowState.cursor_mode]
											adr x0, mac_cls_nscursor
											ldr x9, [x21, dar.DarwinProcs.objc_get_class]
											blr x9                                          // advise:contract cb_dar_1
											mov x20, x0
											adr x0, mac_sel_unhide
											cbz w22, .mop_cm_s_a64
											adr x0, mac_sel_hide
										.mop_cm_s_a64:
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x20
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											ldr x20, [x19, MacWindowState.ext_procs]
											cbz x20, .mop_cm_ok_a64
											ldr x9, [x20, MacExtProcs.cg_associate_mouse]
											cbz x9, .mop_cm_ok_a64
											mov w0, 1
											cmp w22, wabi.CURSOR_MODE_LOCKED
											b.ne .mop_cm_assoc_a64
											mov w0, 0
										.mop_cm_assoc_a64:
											blr x9                                          // advise:contract cb_dar_1
										.mop_cm_ok_a64:
											mov x0, 0
											b .mop_done_a64

										.mop_warp_a64:
											ldr x20, [x19, MacWindowState.ext_procs]
											cbz x20, .mop_unsup_a64
											ldr x9, [x20, MacExtProcs.cg_warp_mouse]
											cbz x9, .mop_unsup_a64
											sxtw x10, w22                                   // x
											asr x11, x22, 32                                // y
											scvtf d0, x10
											scvtf d1, x11
											blr x9                                          // advise:contract cb_dar_0
											mov x0, 0
											b .mop_done_a64

										.mop_setsize_a64:
											ldr w9, [x19, MacWindowState.state]
											tst w9, wabi.WIN_STATE_MAXIMIZED | wabi.WIN_STATE_FULLSCREEN
											b.ne .mop_again_a64
											mov w9, w22
											cmp w9, 64
											b.lo .mop_inval_a64
											mov w10, 16384
											cmp w9, w10
											b.hi .mop_inval_a64
											lsr x11, x22, 32
											cmp w11, 64
											b.lo .mop_inval_a64
											cmp w11, w10
											b.hi .mop_inval_a64
											adr x0, mac_sel_set_csize
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											ldr x0, [x19, MacWindowState.ns_win]
											mov w9, w22
											lsr x10, x22, 32
											ucvtf d0, w9
											ucvtf d1, w10
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											ldr x9, [x19, MacWindowState.effect_view]
											cbz x9, .mop_ss_save_a64
											ldr x9, [x19, MacWindowState.content_view]
											cbz x9, .mop_ss_save_a64
											adr x0, mac_sel_set_fsize
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											ldr x0, [x19, MacWindowState.content_view]
											mov w9, w22
											lsr x10, x22, 32
											ucvtf d0, w9
											ucvtf d1, w10
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
										.mop_ss_save_a64:
											str w22, [x19, MacWindowState.width]
											lsr x10, x22, 32
											str w10, [x19, MacWindowState.height]
											mov x0, 0
											b .mop_done_a64

										.mop_inval_a64:
											mov x0, wabi.WIN_EINVAL
											b .mop_done_a64
										.mop_again_a64:
											mov x0, wabi.WIN_EAGAIN
											b .mop_done_a64
										.mop_unsup_a64:
											mov x0, wabi.WIN_EUNSUPPORTED
										.mop_done_a64:
										end
										ret
									end

									// clipboard_set(arg0=MacWindowState*, arg1=const u8* utf8, arg2=usize len) -> ret0=WIN_OK / err
								clipboard_set:
									if_arch x86_64
										frame save rbx, rbp, r12, r13, r14, align 16
											mov rbx, rdi                                    // mac_win
											mov r12, rsi                                    // utf8
											mov r14, rdx                                    // len
											mov rax, wabi.WIN_EINVAL
											test rbx, rbx
											jz .mcb_s_done_x64
											test r14, r14
											jz .mcb_s_pchk_x64
											test r12, r12
											jz .mcb_s_done_x64
										.mcb_s_pchk_x64:
											mov r13, [rbx + MacWindowState.procs]
											test r13, r13
											jz .mcb_s_done_x64
											mov rax, wabi.WIN_ECLOSED
											cmp qword [rbx + MacWindowState.ns_win], 0
											je .mcb_s_done_x64

											// pb = [NSPasteboard generalPasteboard]
											lea rdi, [rel mac_cls_nspb]
											mov rax, [r13 + dar.DarwinProcs.objc_get_class]
											call rax                                        // advise:contract cb_dar_1
											test rax, rax
											jz .mcb_s_io_x64
											mov rbp, rax
											lea rdi, [rel mac_sel_gen_pb]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											test rax, rax
											jz .mcb_s_io_x64
											mov rbp, rax                                    // pb

											// [pb clearContents]
											lea rdi, [rel mac_sel_clear_pb]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2

											// nsstr = [[NSString alloc] initWithBytes:utf8 length:len encoding:4]
											lea rdi, [rel mac_cls_nsstr]
											mov rax, [r13 + dar.DarwinProcs.objc_get_class]
											call rax                                        // advise:contract cb_dar_1
											mov rbx, rax                                    // NSString class
											lea rdi, [rel mac_sel_alloc]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbx
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											mov rbx, rax
											lea rdi, [rel mac_sel_init_bytes]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbx
											mov rsi, rax
											mov rdx, r12
											mov rcx, r14
											mov r8d, 4                                      // NSUTF8StringEncoding
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_5
											mov r12, rax                                    // nsstr

											// ptype = [NSString stringWithUTF8String:"public.utf8-plain-text"]
											lea rdi, [rel mac_cls_nsstr]
											mov rax, [r13 + dar.DarwinProcs.objc_get_class]
											call rax                                        // advise:contract cb_dar_1
											mov rbx, rax
											lea rdi, [rel mac_sel_str_utf8]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbx
											mov rsi, rax
											lea rdx, [rel mac_str_pb_utf8]
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
											mov r14, rax                                    // ptype

											// [pb setString:nsstr forType:ptype]
											lea rdi, [rel mac_sel_set_str_type]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											mov rdx, r12
											mov rcx, r14
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_4

											// [nsstr release]
											test r12, r12
											jz .mcb_s_ok_x64
											lea rdi, [rel mac_sel_release]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r12
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
										.mcb_s_ok_x64:
											xor eax, eax
											jmp .mcb_s_done_x64
										.mcb_s_io_x64:
											mov rax, wabi.WIN_EIO
										.mcb_s_done_x64:
										end
										ret
									elseif_arch aarch64
										frame save x30, x19, x20, x21, x22, x23, x24, align 16
											mov x19, x0                                     // mac_win
											mov x20, x1                                     // utf8
											mov x22, x2                                     // len
											mov x0, wabi.WIN_EINVAL
											cbz x19, .mcb_s_done_a64
											cbz x22, .mcb_s_pchk_a64
											cbz x20, .mcb_s_done_a64
										.mcb_s_pchk_a64:
											ldr x21, [x19, MacWindowState.procs]
											cbz x21, .mcb_s_done_a64
											mov x0, wabi.WIN_ECLOSED
											ldr x9, [x19, MacWindowState.ns_win]
											cbz x9, .mcb_s_done_a64

											adr x0, mac_cls_nspb
											ldr x9, [x21, dar.DarwinProcs.objc_get_class]
											blr x9                                          // advise:contract cb_dar_1
											cbz x0, .mcb_s_io_a64
											mov x23, x0
											adr x0, mac_sel_gen_pb
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x23
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											cbz x0, .mcb_s_io_a64
											mov x23, x0                                     // pb

											adr x0, mac_sel_clear_pb
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x23
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2

											adr x0, mac_cls_nsstr
											ldr x9, [x21, dar.DarwinProcs.objc_get_class]
											blr x9                                          // advise:contract cb_dar_1
											mov x24, x0
											adr x0, mac_sel_alloc
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x24
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											mov x24, x0
											adr x0, mac_sel_init_bytes
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x24
											mov x2, x20
											mov x3, x22
											mov x4, 4                                       // NSUTF8StringEncoding
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_5
											mov x24, x0                                     // nsstr

											adr x0, mac_cls_nsstr
											ldr x9, [x21, dar.DarwinProcs.objc_get_class]
											blr x9                                          // advise:contract cb_dar_1
											mov x20, x0
											adr x0, mac_sel_str_utf8
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x20
											adr x2, mac_str_pb_utf8
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3
											mov x20, x0                                     // ptype

											adr x0, mac_sel_set_str_type
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x23
											mov x2, x24
											mov x3, x20
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_4

											cbz x24, .mcb_s_ok_a64
											adr x0, mac_sel_release
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x24
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
										.mcb_s_ok_a64:
											mov x0, 0
											b .mcb_s_done_a64
										.mcb_s_io_a64:
											mov x0, wabi.WIN_EIO
										.mcb_s_done_a64:
										end
										ret
									end

									// clipboard_get(arg0=MacWindowState*, arg1=u8* dst, arg2=usize cap) -> ret0=bytes_copied / err
								clipboard_get:
									if_arch x86_64
										frame save rbx, rbp, r12, r13, r14, align 16
											mov rbx, rdi                                    // mac_win
											mov r12, rsi                                    // dst
											mov r14, rdx                                    // cap
											mov rax, wabi.WIN_EINVAL
											test rbx, rbx
											jz .mcb_g_done_x64
											test r14, r14
											jz .mcb_g_pchk_x64
											test r12, r12
											jz .mcb_g_done_x64
										.mcb_g_pchk_x64:
											mov r13, [rbx + MacWindowState.procs]
											test r13, r13
											jz .mcb_g_done_x64
											mov rax, wabi.WIN_ECLOSED
											cmp qword [rbx + MacWindowState.ns_win], 0
											je .mcb_g_done_x64

											// pb = [NSPasteboard generalPasteboard]
											lea rdi, [rel mac_cls_nspb]
											mov rax, [r13 + dar.DarwinProcs.objc_get_class]
											call rax                                        // advise:contract cb_dar_1
											test rax, rax
											jz .mcb_g_z_x64
											mov rbp, rax
											lea rdi, [rel mac_sel_gen_pb]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											test rax, rax
											jz .mcb_g_z_x64
											mov rbp, rax                                    // pb

											// ptype = [NSString stringWithUTF8String:"public.utf8-plain-text"]
											lea rdi, [rel mac_cls_nsstr]
											mov rax, [r13 + dar.DarwinProcs.objc_get_class]
											call rax                                        // advise:contract cb_dar_1
											mov rbx, rax
											lea rdi, [rel mac_sel_str_utf8]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbx
											mov rsi, rax
											lea rdx, [rel mac_str_pb_utf8]
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
											mov rbx, rax                                    // ptype

											// nsstr = [pb stringForType:ptype]
											lea rdi, [rel mac_sel_str_for_type]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											mov rdx, rbx
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
											test rax, rax
											jz .mcb_g_z_x64
											mov rbp, rax

											// cstr = [nsstr UTF8String]
											lea rdi, [rel mac_sel_utf8_str]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											test rax, rax
											jz .mcb_g_z_x64

											// Copy up to cap bytes from cstr -> dst
											xor ecx, ecx
										.mcb_g_cp_x64:
											cmp rcx, r14
											jae .mcb_g_ret_x64
											mov dl, [rax + rcx]
											test dl, dl
											jz .mcb_g_ret_x64
											mov [r12 + rcx], dl
											inc rcx
											jmp .mcb_g_cp_x64
										.mcb_g_ret_x64:
											mov rax, rcx
											jmp .mcb_g_done_x64
										.mcb_g_z_x64:
											xor eax, eax
										.mcb_g_done_x64:
										end
										ret
									elseif_arch aarch64
										frame save x30, x19, x20, x21, x22, x23, align 16
											mov x19, x0                                     // mac_win
											mov x20, x1                                     // dst
											mov x22, x2                                     // cap
											mov x0, wabi.WIN_EINVAL
											cbz x19, .mcb_g_done_a64
											cbz x22, .mcb_g_pchk_a64
											cbz x20, .mcb_g_done_a64
										.mcb_g_pchk_a64:
											ldr x21, [x19, MacWindowState.procs]
											cbz x21, .mcb_g_done_a64
											mov x0, wabi.WIN_ECLOSED
											ldr x9, [x19, MacWindowState.ns_win]
											cbz x9, .mcb_g_done_a64

											adr x0, mac_cls_nspb
											ldr x9, [x21, dar.DarwinProcs.objc_get_class]
											blr x9                                          // advise:contract cb_dar_1
											cbz x0, .mcb_g_z_a64
											mov x23, x0
											adr x0, mac_sel_gen_pb
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x23
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											cbz x0, .mcb_g_z_a64
											mov x23, x0                                     // pb

											adr x0, mac_cls_nsstr
											ldr x9, [x21, dar.DarwinProcs.objc_get_class]
											blr x9                                          // advise:contract cb_dar_1
											mov x19, x0
											adr x0, mac_sel_str_utf8
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x19
											adr x2, mac_str_pb_utf8
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3
											mov x19, x0                                     // ptype

											adr x0, mac_sel_str_for_type
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x23
											mov x2, x19
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3
											cbz x0, .mcb_g_z_a64
											mov x23, x0

											adr x0, mac_sel_utf8_str
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x23
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											cbz x0, .mcb_g_z_a64

											mov x9, 0
										.mcb_g_cp_a64:
											cmp x9, x22
											b.hs .mcb_g_ret_a64
											ldrb w10, [x0, x9]
											cbz w10, .mcb_g_ret_a64
											strb w10, [x20, x9]
											add x9, x9, 1
											b .mcb_g_cp_a64
										.mcb_g_ret_a64:
											mov x0, x9
											b .mcb_g_done_a64
										.mcb_g_z_a64:
											mov x0, 0
										.mcb_g_done_a64:
										end
										ret
									end

									// close(arg0=MacWindowState*) -> ret0=WIN_OK (idempotent)
								close:
									if_arch x86_64
										frame save rbx, r12, r13, r14, align 16
											mov rbx, rdi
											test rbx, rbx
											jz .mcl_ok_x64
											mov r12, [rbx + MacWindowState.ns_win]
											test r12, r12
											jz .mcl_ok_x64
											mov r14, [rbx + MacWindowState.last_down_event]
											mov qword [rbx + MacWindowState.ns_win], 0
											mov qword [rbx + MacWindowState.content_layer], 0
											mov qword [rbx + MacWindowState.last_down_event], 0
											mov dword [rbx + MacWindowState.blur_active], 0
											mov r13, [rbx + MacWindowState.procs]
											test r13, r13
											jz .mcl_ok_x64
											test r14, r14
											jz .mcl_win_x64
											lea rdi, [rel mac_sel_release]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
										.mcl_win_x64:
											mov r14, [rbx + MacWindowState.custom_cursor]
											mov qword [rbx + MacWindowState.custom_cursor], 0
											test r14, r14
											jz .mcl_win2_x64
											lea rdi, [rel mac_sel_release]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
										.mcl_win2_x64:
											lea rdi, [rel mac_sel_close]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r12
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											lea rdi, [rel mac_sel_release]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r12
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
										.mcl_ok_x64:
											xor eax, eax
										end
										ret
									elseif_arch aarch64
										frame save x30, x19, x20, x21, x22, align 16
											mov x19, x0
											cbz x19, .mcl_ok_a64
											ldr x20, [x19, MacWindowState.ns_win]
											cbz x20, .mcl_ok_a64
											ldr x22, [x19, MacWindowState.last_down_event]
											str xzr, [x19, MacWindowState.ns_win]
											str xzr, [x19, MacWindowState.content_layer]
											str xzr, [x19, MacWindowState.last_down_event]
											str wzr, [x19, MacWindowState.blur_active]
											ldr x21, [x19, MacWindowState.procs]
											cbz x21, .mcl_ok_a64
											cbz x22, .mcl_win_a64
											adr x0, mac_sel_release
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
										.mcl_win_a64:
											ldr x22, [x19, MacWindowState.custom_cursor]
											str xzr, [x19, MacWindowState.custom_cursor]
											cbz x22, .mcl_win2_a64
											adr x0, mac_sel_release
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
										.mcl_win2_a64:
											adr x0, mac_sel_close
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x20
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											adr x0, mac_sel_release
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x20
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
										.mcl_ok_a64:
											mov x0, 0
										end
										ret
									end

									// wait_events(arg0=MacWindowState*, arg1=timeout_ns:u64) -> ret0=WIN_OK / WIN_EAGAIN / err
								wait_events:
									if_arch x86_64
										frame save rbx, rbp, r12, r13, r14, locals(pool: u64, mode: u64), align 16
											mov rbx, rdi
											mov r14, rsi                                    // timeout_ns
											mov rax, wabi.WIN_EINVAL
											test rbx, rbx
											jz .mwe_done_x64
											mov r13, [rbx + MacWindowState.procs]
											test r13, r13
											jz .mwe_done_x64
											mov rax, wabi.WIN_ECLOSED
											cmp qword [rbx + MacWindowState.ns_win], 0
											je .mwe_done_x64
											cmp qword [rbx + MacWindowState.ns_app], 0
											je .mwe_done_x64

											mov qword [rsp + frame.pool], 0
											mov rax, [r13 + dar.DarwinProcs.autorelease_pool_push]
											test rax, rax
											jz .mwe_mode_x64
											call rax                                        // advise:contract cb_dar_0
											mov [rsp + frame.pool], rax
										.mwe_mode_x64:
											mov rax, [r13 + dar.DarwinProcs.default_run_loop_mode]
											test rax, rax
											jnz .mwe_mode_ok_x64
											lea rdi, [rel mac_cls_nsstr]
											mov rax, [r13 + dar.DarwinProcs.objc_get_class]
											call rax                                        // advise:contract cb_dar_1
											mov rbp, rax
											lea rdi, [rel mac_sel_str_utf8]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											lea rdx, [rel mac_str_rl_default]
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
										.mwe_mode_ok_x64:
											mov [rsp + frame.mode], rax

											// Build NSDate*: distantFuture if timeout_ns == 0, else dateWithTimeIntervalSinceNow:(timeout_ns/1e9)
											lea rdi, [rel mac_cls_nsdate]
											mov rax, [r13 + dar.DarwinProcs.objc_get_class]
											call rax                                        // advise:contract cb_dar_1
											mov rbp, rax
											test r14, r14
											jnz .mwe_timed_x64
											lea rdi, [rel mac_sel_dist_future]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											jmp .mwe_wait_x64
										.mwe_timed_x64:
											lea rdi, [rel mac_sel_date_since_now]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov r12, rax
											mov rax, 0x7FFFFFFFFFFFFFFF
											cmp r14, rax
											jbe .mwe_cvt_x64
											mov r14, rax
										.mwe_cvt_x64:
											cvtsi2sd xmm0, r14
											divsd xmm0, [rel mac_f64_1e9]
											mov rdi, rbp
											mov rsi, r12
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
										.mwe_wait_x64:
											mov rcx, rax                                    // untilDate
											mov rdi, [rbx + MacWindowState.ns_app]
											mov rsi, [rbx + MacWindowState.sel_next_event]
											mov rdx, dar.NS_EVENT_MASK_ANY
											mov r8, [rsp + frame.mode]
											xor r9d, r9d                                    // dequeue: NO
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_6
											mov r12, wabi.WIN_EAGAIN
											test rax, rax
											jz .mwe_pop_x64
											xor r12d, r12d                                  // WIN_OK
										.mwe_pop_x64:
											mov rdi, [rsp + frame.pool]
											test rdi, rdi
											jz .mwe_ret_x64
											mov rax, [r13 + dar.DarwinProcs.autorelease_pool_pop]
											test rax, rax
											jz .mwe_ret_x64
											call rax                                        // advise:contract cb_dar_1
										.mwe_ret_x64:
											mov rax, r12
										.mwe_done_x64:
										end
										ret
									elseif_arch aarch64
										frame save x30, x19, x20, x21, x22, x23, locals(pool: u64, mode: u64), align 16
											mov x19, x0
											mov x22, x1                                     // timeout_ns
											mov x0, wabi.WIN_EINVAL
											cbz x19, .mwe_done_a64
											ldr x21, [x19, MacWindowState.procs]
											cbz x21, .mwe_done_a64
											mov x0, wabi.WIN_ECLOSED
											ldr x9, [x19, MacWindowState.ns_win]
											cbz x9, .mwe_done_a64
											ldr x9, [x19, MacWindowState.ns_app]
											cbz x9, .mwe_done_a64

											str xzr, [sp, frame.pool]
											ldr x9, [x21, dar.DarwinProcs.autorelease_pool_push]
											cbz x9, .mwe_mode_a64
											blr x9                                          // advise:contract cb_dar_0
											str x0, [sp, frame.pool]
										.mwe_mode_a64:
											ldr x0, [x21, dar.DarwinProcs.default_run_loop_mode]
											cbnz x0, .mwe_mode_ok_a64
											adr x0, mac_cls_nsstr
											ldr x9, [x21, dar.DarwinProcs.objc_get_class]
											blr x9                                          // advise:contract cb_dar_1
											mov x20, x0
											adr x0, mac_sel_str_utf8
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x20
											adr x2, mac_str_rl_default
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3
										.mwe_mode_ok_a64:
											str x0, [sp, frame.mode]

											adr x0, mac_cls_nsdate
											ldr x9, [x21, dar.DarwinProcs.objc_get_class]
											blr x9                                          // advise:contract cb_dar_1
											mov x20, x0
											cbnz x22, .mwe_timed_a64
											adr x0, mac_sel_dist_future
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x20
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											b .mwe_wait_a64
										.mwe_timed_a64:
											adr x0, mac_sel_date_since_now
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x20
											ucvtf d0, x22
											adr x9, mac_f64_1e9
											ldr d1, [x9]
											fdiv d0, d0, d1
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
										.mwe_wait_a64:
											mov x3, x0                                      // untilDate
											ldr x0, [x19, MacWindowState.ns_app]
											ldr x1, [x19, MacWindowState.sel_next_event]
											mov x2, dar.NS_EVENT_MASK_ANY
											ldr x4, [sp, frame.mode]
											mov x5, 0                                       // dequeue: NO
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_6
											mov x23, wabi.WIN_EAGAIN
											cbz x0, .mwe_pop_a64
											mov x23, 0
										.mwe_pop_a64:
											ldr x0, [sp, frame.pool]
											cbz x0, .mwe_ret_a64
											ldr x9, [x21, dar.DarwinProcs.autorelease_pool_pop]
											cbz x9, .mwe_ret_a64
											blr x9                                          // advise:contract cb_dar_1
										.mwe_ret_a64:
											mov x0, x23
										.mwe_done_a64:
										end
										ret
									end

									// system_appearance(arg0=const MacWindowState*, arg1=WinAppearance* out) -> ret0=WIN_OK / err
								system_appearance:
									if_arch x86_64
										frame save rbx, rbp, r12, r13, r14, align 16
											mov rbx, rdi
											mov r12, rsi                                    // out
											mov rax, wabi.WIN_EINVAL
											test rbx, rbx
											jz .msa_done_x64
											test r12, r12
											jz .msa_done_x64
											mov r13, [rbx + MacWindowState.procs]
											test r13, r13
											jz .msa_done_x64
											mov rax, wabi.WIN_ECLOSED
											cmp qword [rbx + MacWindowState.ns_app], 0
											je .msa_done_x64
											mov qword [r12 + 0], 0
											mov qword [r12 + 8], 0

											// Query [ns_app effectiveAppearance] -> [app name] -> UTF8String
											lea rdi, [rel mac_sel_eff_app]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, [rbx + MacWindowState.ns_app]
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											test rax, rax
											jz .msa_acc_x64
											mov rbp, rax
											lea rdi, [rel mac_sel_name]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											test rax, rax
											jz .msa_acc_x64
											mov rbp, rax
											lea rdi, [rel mac_sel_utf8_str]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											test rax, rax
											jz .msa_acc_x64
											// Scan cstr for "Dark"
											mov dword [r12 + wabi.WinAppearance.scheme], wabi.WIN_SCHEME_LIGHT
										.msa_scan_x64:
											mov cl, [rax]
											test cl, cl
											jz .msa_acc_x64
											cmp cl, 68                                      // 'D'
											jne .msa_snx_x64
											cmp byte [rax + 1], 97                          // 'a'
											jne .msa_snx_x64
											cmp byte [rax + 2], 114                         // 'r'
											jne .msa_snx_x64
											cmp byte [rax + 3], 107                         // 'k'
											jne .msa_snx_x64
											mov dword [r12 + wabi.WinAppearance.scheme], wabi.WIN_SCHEME_DARK
											jmp .msa_acc_x64
										.msa_snx_x64:
											inc rax
											jmp .msa_scan_x64

										.msa_acc_x64:
											// Optional accent color via [NSColor controlAccentColor] (guarded by respondsToSelector:)
											lea rdi, [rel mac_cls_nscolor]
											mov rax, [r13 + dar.DarwinProcs.objc_get_class]
											call rax                                        // advise:contract cb_dar_1
											test rax, rax
											jz .msa_ok_x64
											mov rbp, rax                                    // NSColor class
											lea rdi, [rel mac_sel_ctrl_accent]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov r14, rax                                    // sel controlAccentColor
											lea rdi, [rel mac_sel_resp_sel]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											mov rdx, r14
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
											test al, al
											jz .msa_ok_x64
											mov rdi, rbp
											mov rsi, r14
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											test rax, rax
											jz .msa_ok_x64
											mov rbp, rax                                    // NSColor*
											lea rdi, [rel mac_cls_nscspace]
											mov rax, [r13 + dar.DarwinProcs.objc_get_class]
											call rax                                        // advise:contract cb_dar_1
											test rax, rax
											jz .msa_ok_x64
											mov r14, rax
											lea rdi, [rel mac_sel_srgb_cs]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											test rax, rax
											jz .msa_ok_x64
											mov r14, rax                                    // sRGB NSColorSpace*
											lea rdi, [rel mac_sel_col_using_cs]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											mov rdx, r14
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
											test rax, rax
											jz .msa_ok_x64
											mov rbp, rax                                    // sRGB NSColor*
											mov r14d, 0xFF000000
											lea rdi, [rel mac_sel_red_comp]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											mulsd xmm0, [rel mac_f64_255]
											cvttsd2si eax, xmm0
											and eax, 0xFF
											shl eax, 16
											or r14d, eax
											lea rdi, [rel mac_sel_green_comp]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											mulsd xmm0, [rel mac_f64_255]
											cvttsd2si eax, xmm0
											and eax, 0xFF
											shl eax, 8
											or r14d, eax
											lea rdi, [rel mac_sel_blue_comp]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, rbp
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											mulsd xmm0, [rel mac_f64_255]
											cvttsd2si eax, xmm0
											and eax, 0xFF
											or r14d, eax
											mov [r12 + wabi.WinAppearance.accent_argb], r14d
										.msa_ok_x64:
											xor eax, eax
										.msa_done_x64:
										end
										ret
									elseif_arch aarch64
										frame save x30, x19, x20, x21, x22, x23, align 16
											mov x19, x0
											mov x20, x1                                     // out
											mov x0, wabi.WIN_EINVAL
											cbz x19, .msa_done_a64
											cbz x20, .msa_done_a64
											ldr x21, [x19, MacWindowState.procs]
											cbz x21, .msa_done_a64
											mov x0, wabi.WIN_ECLOSED
											ldr x9, [x19, MacWindowState.ns_app]
											cbz x9, .msa_done_a64
											str xzr, [x20, 0]
											str xzr, [x20, 8]

											adr x0, mac_sel_eff_app
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											ldr x0, [x19, MacWindowState.ns_app]
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											cbz x0, .msa_acc_a64
											mov x22, x0
											adr x0, mac_sel_name
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											cbz x0, .msa_acc_a64
											mov x22, x0
											adr x0, mac_sel_utf8_str
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											cbz x0, .msa_acc_a64
											mov w9, wabi.WIN_SCHEME_LIGHT
											str w9, [x20, wabi.WinAppearance.scheme]
										.msa_scan_a64:
											ldrb w9, [x0]
											cbz w9, .msa_acc_a64
											cmp w9, 68                                      // 'D'
											b.ne .msa_snx_a64
											ldrb w9, [x0, 1]
											cmp w9, 97                                      // 'a'
											b.ne .msa_snx_a64
											ldrb w9, [x0, 2]
											cmp w9, 114                                     // 'r'
											b.ne .msa_snx_a64
											ldrb w9, [x0, 3]
											cmp w9, 107                                     // 'k'
											b.ne .msa_snx_a64
											mov w9, wabi.WIN_SCHEME_DARK
											str w9, [x20, wabi.WinAppearance.scheme]
											b .msa_acc_a64
										.msa_snx_a64:
											add x0, x0, 1
											b .msa_scan_a64

										.msa_acc_a64:
											adr x0, mac_cls_nscolor
											ldr x9, [x21, dar.DarwinProcs.objc_get_class]
											blr x9                                          // advise:contract cb_dar_1
											cbz x0, .msa_ok_a64
											mov x22, x0
											adr x0, mac_sel_ctrl_accent
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x23, x0
											adr x0, mac_sel_resp_sel
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											mov x2, x23
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3
											tst w0, 0xff
											b.eq .msa_ok_a64
											mov x0, x22
											mov x1, x23
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											cbz x0, .msa_ok_a64
											mov x22, x0
											adr x0, mac_cls_nscspace
											ldr x9, [x21, dar.DarwinProcs.objc_get_class]
											blr x9                                          // advise:contract cb_dar_1
											cbz x0, .msa_ok_a64
											mov x23, x0
											adr x0, mac_sel_srgb_cs
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x23
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											cbz x0, .msa_ok_a64
											mov x23, x0
											adr x0, mac_sel_col_using_cs
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											mov x2, x23
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_3
											cbz x0, .msa_ok_a64
											mov x22, x0
											mov w23, 0xFF000000
											adr x0, mac_sel_red_comp
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											adr x9, mac_f64_255
											ldr d1, [x9]
											fmul d0, d0, d1
											fcvtzu w9, d0
											and w9, w9, 0xFF
											orr w23, w23, w9, lsl 16
											adr x0, mac_sel_green_comp
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											adr x9, mac_f64_255
											ldr d1, [x9]
											fmul d0, d0, d1
											fcvtzu w9, d0
											and w9, w9, 0xFF
											orr w23, w23, w9, lsl 8
											adr x0, mac_sel_blue_comp
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
											adr x9, mac_f64_255
											ldr d1, [x9]
											fmul d0, d0, d1
											fcvtzu w9, d0
											and w9, w9, 0xFF
											orr w23, w23, w9
											str w23, [x20, wabi.WinAppearance.accent_argb]
										.msa_ok_a64:
											mov x0, 0
										.msa_done_a64:
										end
										ret
									end

									// Immutable PIC Objective-C class & selector strings (inside region text; 0 bytes on import!)
									align 4
								mac_cls_data:          byte "NSMutableData", 0
								mac_sel_init_length:   byte "initWithLength:", 0
								mac_sel_append_bytes:  byte "appendBytes:length:", 0
								mac_sel_mutable_bytes: byte "mutableBytes", 0
								mac_cls_nsapp:         byte "NSApplication", 0
								mac_cls_nswin:         byte "NSWindow", 0
								mac_cls_nsvev:         byte "NSVisualEffectView", 0
								mac_cls_nsview:        byte "NSView", 0
								mac_cls_nsstr:         byte "NSString", 0
								mac_cls_nscursor:      byte "NSCursor", 0
								mac_sel_shared_app:    byte "sharedApplication", 0
								mac_sel_set_act_pol:   byte "setActivationPolicy:", 0
								mac_sel_finish_launch: byte "finishLaunching", 0
								mac_sel_alloc:         byte "alloc", 0
								mac_sel_init_rect:     byte "initWithContentRect:styleMask:backing:defer:", 0
								mac_sel_init_frame:    byte "initWithFrame:", 0
								mac_sel_set_tb_trans:  byte "setTitlebarAppearsTransparent:", 0
								mac_sel_set_title_vis: byte "setTitleVisibility:", 0
								mac_sel_set_blend:     byte "setBlendingMode:", 0
								mac_sel_set_state:     byte "setState:", 0
								mac_sel_set_material:  byte "setMaterial:", 0
								mac_sel_set_opaque:    byte "setOpaque:", 0
								mac_sel_set_content:   byte "setContentView:", 0
								mac_sel_wants_layer:   byte "setWantsLayer:", 0
								mac_sel_layer:         byte "layer", 0
								mac_sel_add_subview:   byte "addSubview:", 0
								mac_sel_make_key:      byte "makeKeyAndOrderFront:", 0
								mac_sel_send_event:    byte "sendEvent:", 0
								mac_sel_next_event:    byte "nextEventMatchingMask:untilDate:inMode:dequeue:", 0
								mac_sel_type:          byte "type", 0
								mac_sel_set_contents:  byte "setContents:", 0
								mac_sel_str_utf8:      byte "stringWithUTF8String:", 0
								mac_sel_set_title:     byte "setTitle:", 0
								mac_sel_drag_win:      byte "performWindowDragWithEvent:", 0
								mac_sel_miniaturize:   byte "miniaturize:", 0
								mac_sel_zoom:          byte "zoom:", 0
								mac_sel_close:         byte "close", 0
								mac_sel_cur_arrow:     byte "arrowCursor", 0
								mac_sel_cur_ibeam:     byte "IBeamCursor", 0
								mac_sel_cur_hand:      byte "pointingHandCursor", 0
								mac_sel_cur_ew:        byte "resizeLeftRightCursor", 0
								mac_sel_cur_ns:        byte "resizeUpDownCursor", 0
								mac_sel_set_rel_close: byte "setReleasedWhenClosed:", 0
								mac_sel_retain:        byte "retain", 0
								mac_sel_release:       byte "release", 0
								mac_sel_keycode:       byte "keyCode", 0
								mac_sel_modflags:      byte "modifierFlags", 0
								mac_sel_is_visible:    byte "isVisible", 0
								mac_str_rl_default:    byte "kCFRunLoopDefaultMode", 0
								mac_sel_set:           byte "set", 0
								mac_sel_bounds:        byte "bounds", 0
								mac_sel_backing_scale: byte "backingScaleFactor", 0
								mac_sel_set_cscale:    byte "setContentsScale:", 0
								mac_sel_loc_in_win:    byte "locationInWindow", 0
								mac_sel_btn_num:       byte "buttonNumber", 0
								mac_sel_delta_x:       byte "deltaX", 0
								mac_sel_delta_y:       byte "deltaY", 0
								mac_sel_scroll_dx:     byte "scrollingDeltaX", 0
								mac_sel_scroll_dy:     byte "scrollingDeltaY", 0
								mac_sel_chars:         byte "characters", 0
								mac_sel_utf8_str:      byte "UTF8String", 0
								mac_sel_is_key:        byte "isKeyWindow", 0
								mac_sel_toggle_fs:     byte "toggleFullScreen:", 0
								mac_sel_set_csize:     byte "setContentSize:", 0
								mac_sel_set_fsize:     byte "setFrameSize:", 0
								mac_sel_hide:          byte "hide", 0
								mac_sel_unhide:        byte "unhide", 0
								mac_cls_nspb:          byte "NSPasteboard", 0
								mac_sel_gen_pb:        byte "generalPasteboard", 0
								mac_sel_clear_pb:      byte "clearContents", 0
								mac_sel_init_bytes:    byte "initWithBytes:length:encoding:", 0
								mac_sel_set_str_type:  byte "setString:forType:", 0
								mac_sel_str_for_type:  byte "stringForType:", 0
								mac_str_pb_utf8:       byte "public.utf8-plain-text", 0
								mac_str_cs_srgb:       byte "kCGColorSpaceSRGB", 0
								mac_cls_nsdate:        byte "NSDate", 0
								mac_cls_nsimage:       byte "NSImage", 0
								mac_cls_nstrack:       byte "NSTrackingArea", 0
								mac_cls_nscolor:       byte "NSColor", 0
								mac_cls_nscspace:      byte "NSColorSpace", 0
								mac_sel_dist_future:   byte "distantFuture", 0
								mac_sel_date_since_now: byte "dateWithTimeIntervalSinceNow:", 0
								mac_sel_init_ta:       byte "initWithRect:options:owner:userInfo:", 0
								mac_sel_add_ta:        byte "addTrackingArea:", 0
								mac_sel_has_precise:   byte "hasPreciseScrollingDeltas", 0
								mac_sel_init_cgimg:    byte "initWithCGImage:size:", 0
								mac_sel_init_curimg:   byte "initWithImage:hotSpot:", 0
								mac_sel_cur_ctx:       byte "contextualMenuCursor", 0
								mac_sel_cur_cross:     byte "crosshairCursor", 0
								mac_sel_cur_vibeam:    byte "IBeamCursorForVerticalLayout", 0
								mac_sel_cur_link:      byte "dragLinkCursor", 0
								mac_sel_cur_copy:      byte "dragCopyCursor", 0
								mac_sel_cur_notallow:  byte "operationNotAllowedCursor", 0
								mac_sel_cur_openhand:  byte "openHandCursor", 0
								mac_sel_cur_closedhand: byte "closedHandCursor", 0
								mac_sel_eff_app:       byte "effectiveAppearance", 0
								mac_sel_name:          byte "name", 0
								mac_sel_ctrl_accent:   byte "controlAccentColor", 0
								mac_sel_resp_sel:      byte "respondsToSelector:", 0
								mac_sel_srgb_cs:       byte "sRGBColorSpace", 0
								mac_sel_col_using_cs:  byte "colorUsingColorSpace:", 0
								mac_sel_red_comp:      byte "redComponent", 0
								mac_sel_green_comp:    byte "greenComponent", 0
								mac_sel_blue_comp:     byte "blueComponent", 0
								align 8
								mac_f64_1e9:           qword 0x41CDCD6500000000
								mac_f64_255:           qword 0x406FE00000000000

								// 128-byte macOS kVK_* -> Linux evdev keycode lookup table (0 = unmapped)
								align 8
								mac_vk_to_evdev:
									//  0..15:  A=30, S=31, D=32, F=33, H=35, G=34, Z=44, X=45, C=46, V=47, 10=0, B=48, Q=16, W=17, E=18, R=19
									byte 30, 31, 32, 33, 35, 34, 44, 45, 46, 47,  0, 48, 16, 17, 18, 19
									// 16..31:  Y=21, T=20, 1=2, 2=3, 3=4, 4=5, 6=7, 5=6, '='=13, 9=10, 7=8, '-'=12, 8=9, 0=11, ']'=27, O=24
									byte 21, 20,  2,  3,  4,  5,  7,  6, 13, 10,  8, 12,  9, 11, 27, 24
									// 32..47:  U=22, '['=26, I=23, P=25, Ret=28, L=38, J=36, '\''=40, K=37, ';'=39, '\\'=43, ','=51, '/'=53, N=49, M=50, '.'=52
									byte 22, 26, 23, 25, 28, 38, 36, 40, 37, 39, 43, 51, 53, 49, 50, 52
									// 48..63:  Tab=15, Space=57, '`'=41, BS=14, 52=0, Esc=1
									byte 15, 57, 41, 14,  0,  1,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
									// 64..79
									byte  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
									// 80..95
									byte  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
									// 96..111
									byte  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0
									// 112..127: Home=102(115), PgUp=104(116), Del=111(117), End=107(119), PgDn=109(121), Left=105(123), Right=106(124), Down=108(125), Up=103(126)
									byte  0,  0,  0,102,104,111,  0,107,  0,109,  0,105,106,108,103,  0

								end
							end
