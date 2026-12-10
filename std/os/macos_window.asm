// std/os/macos_window.asm — Layer 2: Dual-Arch macOS AppKit/Cocoa Window, CSD, NSVisualEffectView Blur & CGImage Presenter
// Targets: `darwin_a64` (Apple Silicon ARM64) & `darwin_x64` (macOS x86-64).
// Dependencies: Layer 0 (std/abi/darwin.asm, std/abi/window.asm).
// Zero hidden mutable globals; 100% PIC; 0 bytes emitted on import.
// Calls AppKit/CoreGraphics/libobjc via caller-provided DarwinProcs* table (WinConfig.platform_ctx),
// statically contract-verified across both darwin_a64 and darwin_x64.

module_version 1, 0, 0

import "../abi/darwin.asm" as dar
import "../abi/window.asm" as wabi

if_arch x86
	bits 64
end

// Caller-owned macOS Cocoa window backend state (96 bytes, embedded in Window.backend_storage)
struct MacWindowState, layout=c
	procs:           u64        // +0  const DarwinProcs*
	ns_app:          u64        // +8  NSApplication*
	ns_win:          u64        // +16 NSWindow*
	effect_view:     u64        // +24 NSVisualEffectView* (0 if no backdrop blur)
	content_view:    u64        // +32 child NSView* hosting CALayer for CGImage contents
	content_layer:   u64        // +40 CALayer*
	last_down_event: u64        // +48 retained NSEvent* from last LeftMouseDown (for performWindowDragWithEvent:)
	width:           u32        // +56 client width px
	height:          u32        // +60 client height px
	state:           u32        // +64 WIN_STATE_* bitmask
	blur_active:     u32        // +68 1 if NSVisualEffectView attached
	cfg_flags:       u32        // +72 saved WIN_CFG_*
	backdrop:        u32        // +76 requested WIN_BLUR_*
	sel_send_event:  u64        // +80 cached SEL "sendEvent:"
	sel_next_event:  u64        // +88 cached SEL "nextEventMatchingMask:untilDate:inMode:dequeue:"
end
assert MacWindowState.SIZE == 96
assert MacWindowState.procs == 0
assert MacWindowState.ns_win == 16
assert MacWindowState.content_layer == 40
assert MacWindowState.last_down_event == 48
assert MacWindowState.state == 64
assert MacWindowState.blur_active == 68

if_abi darwin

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
									stack_max 192
									stack_net 0
								end

								contract present
									inputs    abi.arg0, abi.arg1, abi.arg2
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 224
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
									stack_max 128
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

								// open(arg0=MacWindowState*, arg1=const WinConfig*, arg2=WinEventQueue*) -> ret0=WIN_OK / negative err
								open:
									if_arch x86_64
										frame save rbx, r12, r13, r14, r15, locals(pool: u64, style: u64, rect: dar.CGRect), outargs 32, align 16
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
											mov r15, rax
											lea rdi, [rel mac_sel_alloc]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r15
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
											mov r15, rax                                    // alloc'd NSWindow
											test r15, r15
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
											mov rdi, r15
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
											mov r15, rax
											test r15, r15
											jz .mo_io_x64

											// [win setReleasedWhenClosed:NO] so user close does not over-release ns_win
											lea rdi, [rel mac_sel_set_rel_close]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r15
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
											mov rdi, r15
											mov rsi, rax
											mov edx, 1
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3

											lea rdi, [rel mac_sel_set_title_vis]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r15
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
											mov rdi, r15
											mov rsi, rax
											xor edx, edx
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3

											lea rdi, [rel mac_sel_set_content]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r15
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
											mov rdi, r15
											mov rsi, rax
											mov rdx, r14
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3

										.mo_show_x64:
											test dword [rbx + MacWindowState.cfg_flags], wabi.WIN_CFG_HIDDEN
											jnz .mo_ok_x64
											lea rdi, [rel mac_sel_make_key]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r15
											mov rsi, rax
											xor edx, edx
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_3
											or dword [rbx + MacWindowState.state], wabi.WIN_STATE_FOCUSED

										.mo_ok_x64:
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
										frame save rbx, r12, r13, r14, r15, locals(pool: u64, lim: u32, ev_type: u32, ev: u8[32]), align 16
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
											mov r15, [r13 + dar.DarwinProcs.default_run_loop_mode]
											test r15, r15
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
											mov r15, rax
										.mp_mode_ok_x64:
											mov dword [rsp + frame.lim], 128
										.mp_lp_x64:
											mov rdi, [rbx + MacWindowState.ns_app]
											mov rsi, [rbx + MacWindowState.sel_next_event]
											mov rdx, dar.NS_EVENT_MASK_ANY
											xor ecx, ecx                                    // untilDate = nil (non-blocking)
											mov r8, r15
											mov r9d, 1                                      // dequeue = YES
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_6
											test rax, rax
											jz .mp_chk_close_x64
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
											mov rdi, r12
											lea rsi, [rsp + frame.ev]
											call evq_push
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

										.mp_chk_close_x64:
											test r12, r12
											jz .mp_ok_x64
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
										frame save x30, x19, x20, x21, x22, x23, x24, locals(pool: u64, ev_type: u32, ev: u8[32]), align 16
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
											cbz x0, .mp_chk_close_a64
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
											mov x0, x20
											add x1, sp, frame.ev
											bl evq_push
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

										.mp_chk_close_a64:
											cbz x20, .mp_ok_a64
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

									// present(arg0=MacWindowState*, arg1=const Surface*, arg2=const DamageRect*_or_0) -> ret0=WIN_OK / err
									// Presents premultiplied 0xAARRGGBB pixels via CGImageCreate (zero byte-swizzle) -> [content_layer setContents:cgImage].
								present:
									if_arch x86_64
										frame save rbx, r12, r13, r14, r15, locals(cs: u64, prov: u64, img: u64), outargs 48, align 16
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
											cmp qword [r13 + dar.DarwinProcs.cg_color_space_device_rgb], 0
											je .mpr_done_x64
											cmp qword [r13 + dar.DarwinProcs.cg_data_provider_with_data], 0
											je .mpr_done_x64
											cmp qword [r13 + dar.DarwinProcs.cg_image_create], 0
											je .mpr_done_x64

											mov qword [rsp + frame.cs], 0
											mov qword [rsp + frame.prov], 0
											mov qword [rsp + frame.img], 0

											// cs = CGColorSpaceCreateDeviceRGB()
											mov rax, [r13 + dar.DarwinProcs.cg_color_space_device_rgb]
											call rax                                        // advise:contract cb_dar_0
											test rax, rax
											jz .mpr_io_x64
											mov [rsp + frame.cs], rax

											// prov = CGDataProviderCreateWithData(0, pixels, byte_len, 0)
											xor edi, edi
											mov rsi, [r12 + wabi.Surface.pixels]
											mov rdx, [r12 + wabi.Surface.byte_len]
											xor ecx, ecx
											mov rax, [r13 + dar.DarwinProcs.cg_data_provider_with_data]
											call rax                                        // advise:contract cb_dar_4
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
											test rax, rax
											jz .mpr_rel_prov_x64
											call rax                                        // advise:contract cb_dar_1
										.mpr_rel_prov_x64:
											mov rdi, [rsp + frame.prov]
											test rdi, rdi
											jz .mpr_rel_cs_x64
											mov rax, [r13 + dar.DarwinProcs.cg_data_provider_release]
											test rax, rax
											jz .mpr_rel_cs_x64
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
											ldr x9, [x21, dar.DarwinProcs.cg_color_space_device_rgb]
											cbz x9, .mpr_done_a64
											ldr x9, [x21, dar.DarwinProcs.cg_data_provider_with_data]
											cbz x9, .mpr_done_a64
											ldr x9, [x21, dar.DarwinProcs.cg_image_create]
											cbz x9, .mpr_done_a64

											str xzr, [sp, frame.cs]
											str xzr, [sp, frame.prov]
											str xzr, [sp, frame.img]

											ldr x9, [x21, dar.DarwinProcs.cg_color_space_device_rgb]
											blr x9                                          // advise:contract cb_dar_0
											cbz x0, .mpr_io_a64
											str x0, [sp, frame.cs]

											mov x0, 0
											ldr x1, [x20, wabi.Surface.pixels]
											ldr x2, [x20, wabi.Surface.byte_len]
											mov x3, 0
											ldr x9, [x21, dar.DarwinProcs.cg_data_provider_with_data]
											blr x9                                          // advise:contract cb_dar_4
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
											cbz x9, .mpr_rel_prov_a64
											blr x9                                          // advise:contract cb_dar_1
										.mpr_rel_prov_a64:
											ldr x0, [sp, frame.prov]
											cbz x0, .mpr_rel_cs_a64
											ldr x9, [x21, dar.DarwinProcs.cg_data_provider_release]
											cbz x9, .mpr_rel_cs_a64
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
										frame save rbx, r12, r13, r14, align 16
											mov rbx, rdi
											mov r12d, esi                                   // op
											mov r14d, edx                                   // arg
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
											jne .mc_go_x64
											lea r12, [rel mac_sel_cur_ns]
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
											mov r14, rax
											lea rdi, [rel mac_sel_set]
											mov rax, [r13 + dar.DarwinProcs.sel_register_name]
											call rax                                        // advise:contract cb_dar_1
											mov rdi, r14
											mov rsi, rax
											mov rax, [r13 + dar.DarwinProcs.objc_msg_send]
											call rax                                        // advise:contract cb_dar_2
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
										frame save x30, x19, x20, x21, x22, align 16
											mov x19, x0
											mov w20, w1
											mov w22, w2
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
											b.ne .mc_go_a64
											adr x20, mac_sel_cur_ns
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
											mov x22, x0
											adr x0, mac_sel_set
											ldr x9, [x21, dar.DarwinProcs.sel_register_name]
											blr x9                                          // advise:contract cb_dar_1
											mov x1, x0
											mov x0, x22
											ldr x9, [x21, dar.DarwinProcs.objc_msg_send]
											blr x9                                          // advise:contract cb_dar_2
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

									// Immutable PIC Objective-C class & selector strings (inside region text; 0 bytes on import!)
									align 4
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
