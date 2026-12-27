// std/gpu/rhi/facade.asm — Layer 2: Unified Portable Cross-API Bindless Graphics Facade (All 6 ABIs)
// Dependencies: std/gpu/rhi/device.asm (Layer 0), std/gpu/rhi/backend_headless.asm (Layer 1).
// Zero hidden mutable globals. Emits 0 bytes on import. Pin-safe (never touches r15/x28/x18).
// All 26 public entry points take <= 4 GP arguments and carry // hydro: FFI annotations.
//
// Callers use dev_init() for automatic/headless initialization or dev_init_ops() to bind any
// pluggable backend (backend_vk13, backend_metal, backend_d3d12, backend_ruby, backend_headless).

module_version 1, 0, 0

import "std/gpu/rhi/device.asm" as gd
import "std/gpu/rhi/backend_headless.hydro" as hl

// ---- Typed Callback Contracts for Pluggable GfxBackendOps Dispatch ----

contract cb_ops_1
	callback
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_net 0
	end

	contract cb_ops_2
		callback
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_net 0
		end

		contract cb_ops_3
			callback
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_net 0
			end

			contract cb_ops_4
				callback
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_net 0
				end

				// ---- Public Facade Contracts (26 functions, all <= 4 GP args, pin-safe) ----

				// hydro: function dev_init(dev: *gd.GfxDevice, desc: *const gd.GfxDeviceDesc): i32
				contract dev_init
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_max 192
					stack_net 0
				end

				// hydro: function dev_init_ops(dev: *gd.GfxDevice, desc: *const gd.GfxDeviceDesc, ops: *const gd.GfxBackendOps): i32
				contract dev_init_ops
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function dev_close(dev: *gd.GfxDevice): i32
				contract dev_close
					inputs    abi.arg0
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function buf_create(dev: *gd.GfxDevice, desc: *const gd.GfxBufferDesc, out_h: *gd.GfxHandle): i32
				contract buf_create
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function buf_destroy(dev: *gd.GfxDevice, handle: u64): i32
				contract buf_destroy
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function buf_upload(dev: *gd.GfxDevice, handle: u64, src: *const u8, len: usize): i32
				contract buf_upload
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function buf_readback(dev: *gd.GfxDevice, handle: u64, dst: *u8, len: usize): i32
				contract buf_readback
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function tex_create(dev: *gd.GfxDevice, desc: *const gd.GfxTexDesc, out_h: *gd.GfxHandle): i32
				contract tex_create
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function tex_destroy(dev: *gd.GfxDevice, handle: u64): i32
				contract tex_destroy
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function tex_readback(dev: *gd.GfxDevice, handle: u64, dst: *u8, dst_cap: usize): i32
				contract tex_readback
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function pipe_create(dev: *gd.GfxDevice, desc: *const gd.GfxPipelineDesc, out_h: *gd.GfxHandle): i32
				contract pipe_create
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function pipe_destroy(dev: *gd.GfxDevice, handle: u64): i32
				contract pipe_destroy
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function cmd_begin(dev: *gd.GfxDevice, cmd: *gd.GfxCmdBuf): i32
				contract cmd_begin
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function cmd_end(cmd: *gd.GfxCmdBuf): i32
				contract cmd_end
					inputs    abi.arg0
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function cmd_submit(dev: *gd.GfxDevice, cmd: *gd.GfxCmdBuf): i32
				contract cmd_submit
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function cmd_wait(dev: *gd.GfxDevice, cmd: *gd.GfxCmdBuf): i32
				contract cmd_wait
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function cmd_dispatch(cmd: *gd.GfxCmdBuf, desc: *const gd.GfxDispatchDesc): i32
				contract cmd_dispatch
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function cmd_begin_pass(cmd: *gd.GfxCmdBuf, desc: *const gd.GfxPassDesc): i32
				contract cmd_begin_pass
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function cmd_draw(cmd: *gd.GfxCmdBuf, desc: *const gd.GfxDrawDesc): i32
				contract cmd_draw
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function cmd_end_pass(cmd: *gd.GfxCmdBuf): i32
				contract cmd_end_pass
					inputs    abi.arg0
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function cmd_barrier(cmd: *gd.GfxCmdBuf, flags: u32): i32
				contract cmd_barrier
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function swap_init(dev: *gd.GfxDevice, sc: *gd.GfxSwapchain, desc: *const gd.GfxSwapchainDesc): i32
				contract swap_init
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function swap_acquire(sc: *gd.GfxSwapchain, out_tex: *gd.GfxHandle): i32
				contract swap_acquire
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function swap_present(sc: *gd.GfxSwapchain, tex: u64): i32
				contract swap_present
					inputs    abi.arg0, abi.arg1
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function swap_resize(sc: *gd.GfxSwapchain, width: u32, height: u32): i32
				contract swap_resize
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// hydro: function swap_destroy(sc: *gd.GfxSwapchain): i32
				contract swap_destroy
					inputs    abi.arg0
					outputs   abi.ret0
					clobbers  abi.volatile, abi.lr, flags
					stack_net 0
				end

				// ============================================================================
				// Implementation
				// ============================================================================

				region text, align=16

				dev_init:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							if a1 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							t0 = mem32[a1 + gd.GfxDeviceDesc.backend_kind]
							if t0 == gd.GFX_BACKEND_HEADLESS then
								invoke hl.dev_init
								goto .done
							end
							if t0 == gd.GFX_BACKEND_AUTO then
								invoke hl.dev_init
								goto .done
							end
							r0 = gd.GFX_ERR_UNSUPPORTED
							.done:
						end
						ret
					end

				dev_init_ops:
					do
						let dev @ abi.s0, ops_s @ abi.s1
						let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
						let fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.s0, abi.s1, abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							if a1 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							if a2 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							dev := a0
							ops_s := a2
							fn_p = mem64[ops_s + gd.GfxBackendOps.dev_init]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							mem64[dev + gd.GfxDevice.ops] = ops_s
							invoke_ind @fn_p // advise:contract cb_ops_2
							if r0 == gd.GFX_OK then
								mem64[dev + gd.GfxDevice.ops] = ops_s
							else
								fn_p = 0
								mem64[dev + gd.GfxDevice.ops] = fn_p
								mem64[dev + gd.GfxDevice.backend_state] = fn_p
							end
							.done:
						end
						ret
					end

				dev_close:
					do
						let dev @ abi.s0, a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.s0, abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							dev := a0
							fn_p = mem64[dev + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.dev_close]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_1
							fn_p = 0
							mem64[dev + gd.GfxDevice.ops] = fn_p
							mem64[dev + gd.GfxDevice.backend_state] = fn_p
							.done:
						end
						ret
					end

				buf_create:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.buf_create]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_3
							.done:
						end
						ret
					end

				buf_destroy:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.buf_destroy]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				buf_upload:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.buf_upload]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_4
							.done:
						end
						ret
					end

				buf_readback:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.buf_readback]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_4
							.done:
						end
						ret
					end

				tex_create:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.tex_create]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_3
							.done:
						end
						ret
					end

				tex_destroy:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.tex_destroy]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				tex_readback:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.tex_readback]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_4
							.done:
						end
						ret
					end

				pipe_create:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.pipe_create]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_3
							.done:
						end
						ret
					end

				pipe_destroy:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.pipe_destroy]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				cmd_begin:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.cmd_begin]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				cmd_end:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxCmdBuf.dev]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.cmd_end]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_1
							.done:
						end
						ret
					end

				cmd_submit:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.cmd_submit]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				cmd_wait:
					do
						let a0 @ abi.arg0, a1 @ abi.arg1, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							if a1 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.cmd_wait]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				cmd_dispatch:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxCmdBuf.dev]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.cmd_dispatch]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				cmd_begin_pass:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxCmdBuf.dev]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.cmd_begin_pass]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				cmd_draw:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxCmdBuf.dev]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.cmd_draw]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				cmd_end_pass:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxCmdBuf.dev]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.cmd_end_pass]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_1
							.done:
						end
						ret
					end

				cmd_barrier:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxCmdBuf.dev]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.cmd_barrier]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				swap_init:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.swap_init]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_3
							.done:
						end
						ret
					end

				swap_acquire:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxSwapchain.dev]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.swap_acquire]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				swap_present:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxSwapchain.dev]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.swap_present]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_2
							.done:
						end
						ret
					end

				swap_resize:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxSwapchain.dev]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.swap_resize]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_3
							.done:
						end
						ret
					end

				swap_destroy:
					do
						let a0 @ abi.arg0, fn_p @ abi.t0, r0 @ abi.ret0
						frame save abi.lr, align 16
							if a0 == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[a0 + gd.GfxSwapchain.dev]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxDevice.ops]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_INVAL
								goto .done
							end
							fn_p = mem64[fn_p + gd.GfxBackendOps.swap_destroy]
							if fn_p == 0 then
								r0 = gd.GFX_ERR_UNSUPPORTED
								goto .done
							end
							invoke_ind @fn_p // advise:contract cb_ops_1
							.done:
						end
						ret
					end

				end
