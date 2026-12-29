// std/gpu/rhi/backend_vk13.asm — Layer 2: Vulkan 1.3 Bindless + Dynamic Rendering Backend Adapter
// Targets: `sysv_x64`, `aapcs64`, `win64_x64`, `win64_a64`.
// Dependencies: std/gpu/rhi/device.asm, std/abi/vulkan.asm, std/gpu/vk/rt.asm, std/gpu/vk/linux.asm (Linux).
// Zero hidden mutable globals (caller owns Vk13Ctx & Vk13Procs). Emits 0 bytes on import.
// Pin-safe (never touches r15/x28/x18), <= 4 GP args, // hydro: annotated.

module_version 1, 0, 0

import "std/gpu/rhi/device.asm" as gd
import "std/abi/vulkan.asm" as vk
import "std/gpu/vk/rt.hydro" as vkrt
import "std/gpu/vk/linux.asm" as vkl

// ---- Vulkan 1.3 / VK_KHR_dynamic_rendering / VK_EXT_descriptor_indexing Constants ----
VK_API_VERSION_1_3                             = (1 << 22) | (3 << 12)
VK_STYPE_RENDERING_INFO                        = 1000044000
VK_STYPE_RENDERING_ATTACHMENT_INFO             = 1000044001
VK_STYPE_PIPELINE_RENDERING_CREATE_INFO        = 1000044002
VK_STYPE_DESCRIPTOR_SET_LAYOUT_BINDING_FLAGS   = 1000161000
VK_DESCRIPTOR_BINDING_UPDATE_AFTER_BIND_BIT    = 0x01
VK_DESCRIPTOR_BINDING_PARTIALLY_BOUND_BIT      = 0x04
VK_DESCRIPTOR_BINDING_VARIABLE_COUNT_BIT       = 0x08
VK_DESCRIPTOR_BINDING_BINDLESS_MASK            = 0x0D
VK_PIPELINE_BIND_POINT_COMPUTE                 = 1
VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT           = 0x0800
VK_ACCESS_SHADER_READ_BIT                      = 0x0020
VK_ACCESS_SHADER_WRITE_BIT                     = 0x0040

VK13_MAX_RESOURCES = 64

// ---- Vulkan 1.3 Dynamic Rendering Structs (64-bit LP64 / LLP64) ----

struct VkRenderingAttachmentInfo, layout=c
	s_type:               u32
	_pad0:                u32
	p_next:               u64
	image_view:           u64
	image_layout:         u32
	resolve_mode:         u32
	resolve_image_view:   u64
	resolve_image_layout: u32
	load_op:              u32
	store_op:             u32
	clear_r:              f32
	clear_g:              f32
	clear_b:              f32
	clear_a:              f32
	_pad1:                u32
end
assert VkRenderingAttachmentInfo.SIZE == 72

struct VkRenderingInfo, layout=c
	s_type:               u32
	_pad0:                u32
	p_next:               u64
	flags:                u32
	render_area_x:        i32
	render_area_y:        i32
	render_area_w:        u32
	render_area_h:        u32
	layer_count:          u32
	view_mask:            u32
	color_attach_count:   u32
	p_color_attachments:  u64
	p_depth_attachment:   u64
	p_stencil_attachment: u64
end
assert VkRenderingInfo.SIZE == 72

// ---- Caller-Provided Vulkan 1.3 Function Dispatch Table (112 bytes, 14 slots) ----
struct Vk13Procs, layout=c
	begin_cmd:           u64 // +0  vkBeginCommandBuffer(cb, pBeginInfo)
	end_cmd:             u64 // +8  vkEndCommandBuffer(cb)
	queue_submit:        u64 // +16 vkQueueSubmit(queue, submitCount, pSubmits, fence)
	queue_wait_idle:     u64 // +24 vkQueueWaitIdle(queue)
	cmd_begin_rendering: u64 // +32 vkCmdBeginRendering(cb, pRenderingInfo)
	cmd_end_rendering:   u64 // +40 vkCmdEndRendering(cb)
	cmd_bind_pipeline:   u64 // +48 vkCmdBindPipeline(cb, bindPoint, pipeline)
	cmd_dispatch:        u64 // +56 vkCmdDispatch(cb, gx, gy, gz)
	cmd_draw:            u64 // +64 vkCmdDraw(cb, vcnt, icnt, firstV, firstI)
	cmd_barrier:         u64 // +72 vkCmdPipelineBarrier(...)
	buf_create_cb:       u64 // +80 optional user allocator hook (dev, desc, out_h)
	tex_create_cb:       u64 // +88 optional user allocator hook (dev, desc, out_h)
	pipe_create_cb:      u64 // +96 optional user pipeline hook (dev, desc, out_h)
	linux_procs:         u64 // +104 optional VkLinuxProcs*
end
assert Vk13Procs.SIZE == 112

// ---- Caller-Owned Vulkan 1.3 Backend Context (64 bytes) ----
struct Vk13Ctx, layout=c
	procs:        u64 // +0  const Vk13Procs*
	device:       u64 // +8  VkDevice
	queue:        u64 // +16 VkQueue
	cmd_buf:      u64 // +24 VkCommandBuffer
	fence:        u64 // +32 VkFence
	bindless_set: u64 // +40 VkDescriptorSet (update-after-bind bindless heap)
	width:        u32 // +48
	height:       u32 // +52
	next_id:      u32 // +56
	_pad0:        u32 // +60
end
assert Vk13Ctx.SIZE == 64

// ---- Typed Callback Contracts ----

contract cb_vk13_1
	callback
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract cb_vk13_2
		callback
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end

		contract cb_vk13_3
			callback
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 0
				stack_net 0
			end

			contract cb_vk13_4
				callback
					inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end

				if_abi win64_x64
					contract cb_vk13_5
						callback
							inputs    rcx, rdx, r8, r9
							outputs   rax
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end
					else
						contract cb_vk13_5
							callback
								inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
								outputs   abi.ret0
								clobbers  abi.volatile, flags
								stack_max 0
								stack_net 0
							end
						end

						// ---- Public Contracts (<= 4 GP args, pin-safe) ----

						// hydro: function get_ops(out_ops: *gd.GfxBackendOps)
						contract get_ops
							inputs    abi.arg0
							clobbers  abi.t0, flags
							stack_max 0
							stack_net 0
						end

						// hydro: function dev_init(dev: *gd.GfxDevice, desc: *const gd.GfxDeviceDesc): i32
						contract dev_init
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end

						// hydro: function dev_close(dev: *gd.GfxDevice): i32
						contract dev_close
							inputs    abi.arg0
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 64
							stack_net 0
						end

						// hydro: function buf_create(dev: *gd.GfxDevice, desc: *const gd.GfxBufferDesc, out_h: *gd.GfxHandle): i32
						contract buf_create
							inputs    abi.arg0, abi.arg1, abi.arg2
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 64
							stack_net 0
						end

						// hydro: function buf_destroy(dev: *gd.GfxDevice, handle: u64): i32
						contract buf_destroy
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end

						// hydro: function buf_upload(dev: *gd.GfxDevice, handle: u64, src: *const u8, len: usize): i32
						contract buf_upload
							inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end

						// hydro: function buf_readback(dev: *gd.GfxDevice, handle: u64, dst: *u8, len: usize): i32
						contract buf_readback
							inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end

						// hydro: function tex_create(dev: *gd.GfxDevice, desc: *const gd.GfxTexDesc, out_h: *gd.GfxHandle): i32
						contract tex_create
							inputs    abi.arg0, abi.arg1, abi.arg2
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 64
							stack_net 0
						end

						// hydro: function tex_destroy(dev: *gd.GfxDevice, handle: u64): i32
						contract tex_destroy
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end

						// hydro: function tex_readback(dev: *gd.GfxDevice, handle: u64, dst: *u8, dst_cap: usize): i32
						contract tex_readback
							inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 128
							stack_net 0
						end

						// hydro: function pipe_create(dev: *gd.GfxDevice, desc: *const gd.GfxPipelineDesc, out_h: *gd.GfxHandle): i32
						contract pipe_create
							inputs    abi.arg0, abi.arg1, abi.arg2
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 64
							stack_net 0
						end

						// hydro: function pipe_destroy(dev: *gd.GfxDevice, handle: u64): i32
						contract pipe_destroy
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end

						// hydro: function cmd_begin(dev: *gd.GfxDevice, cmd: *gd.GfxCmdBuf): i32
						contract cmd_begin
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 128
							stack_net 0
						end

						// hydro: function cmd_end(cmd: *gd.GfxCmdBuf): i32
						contract cmd_end
							inputs    abi.arg0
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 64
							stack_net 0
						end

						// hydro: function cmd_submit(dev: *gd.GfxDevice, cmd: *gd.GfxCmdBuf): i32
						contract cmd_submit
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 192
							stack_net 0
						end

						// hydro: function cmd_wait(dev: *gd.GfxDevice, cmd: *gd.GfxCmdBuf): i32
						contract cmd_wait
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 64
							stack_net 0
						end

						// hydro: function cmd_dispatch(cmd: *gd.GfxCmdBuf, desc: *const gd.GfxDispatchDesc): i32
						contract cmd_dispatch
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 96
							stack_net 0
						end

						// hydro: function cmd_begin_pass(cmd: *gd.GfxCmdBuf, desc: *const gd.GfxPassDesc): i32
						contract cmd_begin_pass
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 256
							stack_net 0
						end

						// hydro: function cmd_draw(cmd: *gd.GfxCmdBuf, desc: *const gd.GfxDrawDesc): i32
						contract cmd_draw
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 96
							stack_net 0
						end

						// hydro: function cmd_end_pass(cmd: *gd.GfxCmdBuf): i32
						contract cmd_end_pass
							inputs    abi.arg0
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 64
							stack_net 0
						end

						// hydro: function cmd_barrier(cmd: *gd.GfxCmdBuf, flags: u32): i32
						contract cmd_barrier
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 192
							stack_net 0
						end

						// hydro: function swap_init(dev: *gd.GfxDevice, sc: *gd.GfxSwapchain, desc: *const gd.GfxSwapchainDesc): i32
						contract swap_init
							inputs    abi.arg0, abi.arg1, abi.arg2
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end

						// hydro: function swap_acquire(sc: *gd.GfxSwapchain, out_tex: *gd.GfxHandle): i32
						contract swap_acquire
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end

						// hydro: function swap_present(sc: *gd.GfxSwapchain, tex: u64): i32
						contract swap_present
							inputs    abi.arg0, abi.arg1
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end

						// hydro: function swap_resize(sc: *gd.GfxSwapchain, width: u32, height: u32): i32
						contract swap_resize
							inputs    abi.arg0, abi.arg1, abi.arg2
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 448
							stack_net 0
						end

						// hydro: function swap_destroy(sc: *gd.GfxSwapchain): i32
						contract swap_destroy
							inputs    abi.arg0
							outputs   abi.ret0
							clobbers  abi.volatile, abi.lr, flags
							stack_max 192
							stack_net 0
						end

						region text, align=16

						get_ops:
							do
								let out @ abi.arg0, fn_p @ abi.t0
								if out == 0 then
									ret
								end
								addr.near @fn_p, dev_init
								mem64[out + gd.GfxBackendOps.dev_init] = fn_p
								addr.near @fn_p, dev_close
								mem64[out + gd.GfxBackendOps.dev_close] = fn_p
								addr.near @fn_p, buf_create
								mem64[out + gd.GfxBackendOps.buf_create] = fn_p
								addr.near @fn_p, buf_destroy
								mem64[out + gd.GfxBackendOps.buf_destroy] = fn_p
								addr.near @fn_p, buf_upload
								mem64[out + gd.GfxBackendOps.buf_upload] = fn_p
								addr.near @fn_p, buf_readback
								mem64[out + gd.GfxBackendOps.buf_readback] = fn_p
								addr.near @fn_p, tex_create
								mem64[out + gd.GfxBackendOps.tex_create] = fn_p
								addr.near @fn_p, tex_destroy
								mem64[out + gd.GfxBackendOps.tex_destroy] = fn_p
								addr.near @fn_p, tex_readback
								mem64[out + gd.GfxBackendOps.tex_readback] = fn_p
								addr.near @fn_p, pipe_create
								mem64[out + gd.GfxBackendOps.pipe_create] = fn_p
								addr.near @fn_p, pipe_destroy
								mem64[out + gd.GfxBackendOps.pipe_destroy] = fn_p
								addr.near @fn_p, cmd_begin
								mem64[out + gd.GfxBackendOps.cmd_begin] = fn_p
								addr.near @fn_p, cmd_end
								mem64[out + gd.GfxBackendOps.cmd_end] = fn_p
								addr.near @fn_p, cmd_submit
								mem64[out + gd.GfxBackendOps.cmd_submit] = fn_p
								addr.near @fn_p, cmd_wait
								mem64[out + gd.GfxBackendOps.cmd_wait] = fn_p
								addr.near @fn_p, cmd_dispatch
								mem64[out + gd.GfxBackendOps.cmd_dispatch] = fn_p
								addr.near @fn_p, cmd_begin_pass
								mem64[out + gd.GfxBackendOps.cmd_begin_pass] = fn_p
								addr.near @fn_p, cmd_draw
								mem64[out + gd.GfxBackendOps.cmd_draw] = fn_p
								addr.near @fn_p, cmd_end_pass
								mem64[out + gd.GfxBackendOps.cmd_end_pass] = fn_p
								addr.near @fn_p, cmd_barrier
								mem64[out + gd.GfxBackendOps.cmd_barrier] = fn_p
								addr.near @fn_p, swap_init
								mem64[out + gd.GfxBackendOps.swap_init] = fn_p
								addr.near @fn_p, swap_acquire
								mem64[out + gd.GfxBackendOps.swap_acquire] = fn_p
								addr.near @fn_p, swap_present
								mem64[out + gd.GfxBackendOps.swap_present] = fn_p
								addr.near @fn_p, swap_resize
								mem64[out + gd.GfxBackendOps.swap_resize] = fn_p
								addr.near @fn_p, swap_destroy
								mem64[out + gd.GfxBackendOps.swap_destroy] = fn_p
								ret
							end

						dev_init:
							do
								let dev @ abi.arg0, desc @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
								if dev == 0 then
									r0 = gd.GFX_ERR_INVAL
									ret
								end
								if desc == 0 then
									r0 = gd.GFX_ERR_INVAL
									ret
								end
								t0 = mem64[desc + gd.GfxDeviceDesc.native_ctx]
								if t0 == 0 then
									r0 = gd.GFX_ERR_INVAL
									ret
								end
								mem64[dev + gd.GfxDevice.backend_state] = t0
								mem64[dev + gd.GfxDevice.native_ctx] = t0
								t0 = mem64[desc + gd.GfxDeviceDesc.native_aux]
								mem64[dev + gd.GfxDevice.native_aux] = t0
								t0 = mem64[desc + gd.GfxDeviceDesc.arena_ptr]
								mem64[dev + gd.GfxDevice.arena_ptr] = t0
								t0 = mem64[desc + gd.GfxDeviceDesc.arena_cap]
								mem64[dev + gd.GfxDevice.arena_cap] = t0
								t0 = gd.GFX_BACKEND_VK13
								mem32[dev + gd.GfxDevice.backend_kind] = t0
								r0 = gd.GFX_OK
								ret
							end

						dev_close:
							do
								let dev @ abi.s0, a0 @ abi.arg0, fn_p @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
								frame save abi.s0, abi.lr, align 16
									if a0 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									dev := a0
									t1 = mem64[dev + gd.GfxDevice.backend_state]
									if t1 ~= 0 then
										fn_p = mem64[t1 + Vk13Ctx.procs]
										if fn_p ~= 0 then
											fn_p = mem64[fn_p + Vk13Procs.queue_wait_idle]
											a0 = mem64[t1 + Vk13Ctx.queue]
											if fn_p ~= 0 then
												if a0 ~= 0 then
													invoke_ind @fn_p // advise:contract cb_vk13_1
												end
											end
										end
									end
									t1 = 0
									mem64[dev + gd.GfxDevice.backend_state] = t1
									r0 = gd.GFX_OK
									.done:
								end
								ret
							end

						buf_create:
							do
								let a0 @ abi.arg0, a2 @ abi.arg2, fn_p @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
								frame save abi.lr, align 16
									if a0 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									t1 = mem64[a0 + gd.GfxDevice.backend_state]
									if t1 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									fn_p = mem64[t1 + Vk13Ctx.procs]
									if fn_p ~= 0 then
										fn_p = mem64[fn_p + Vk13Procs.buf_create_cb]
										if fn_p ~= 0 then
											invoke_ind @fn_p // advise:contract cb_vk13_3
											goto .done
										end
									end
									if a2 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									fn_p = mem32[t1 + Vk13Ctx.next_id]
									fn_p += 1
									mem32[t1 + Vk13Ctx.next_id] = fn_p
									mem32[a2 + gd.GfxHandle.id] = fn_p
									fn_p = 1
									mem32[a2 + gd.GfxHandle.gen] = fn_p
									r0 = gd.GFX_OK
									.done:
								end
								ret
							end

						buf_destroy:
							do
								let r0 @ abi.ret0
								r0 = gd.GFX_OK
								ret
							end

						buf_upload:
							do
								let r0 @ abi.ret0
								r0 = gd.GFX_OK
								ret
							end

						buf_readback:
							do
								let r0 @ abi.ret0
								r0 = gd.GFX_OK
								ret
							end

						tex_create:
							do
								let a0 @ abi.arg0, a2 @ abi.arg2, fn_p @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
								frame save abi.lr, align 16
									if a0 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									t1 = mem64[a0 + gd.GfxDevice.backend_state]
									if t1 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									fn_p = mem64[t1 + Vk13Ctx.procs]
									if fn_p ~= 0 then
										fn_p = mem64[fn_p + Vk13Procs.tex_create_cb]
										if fn_p ~= 0 then
											invoke_ind @fn_p // advise:contract cb_vk13_3
											goto .done
										end
									end
									if a2 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									fn_p = mem32[t1 + Vk13Ctx.next_id]
									fn_p += 1
									mem32[t1 + Vk13Ctx.next_id] = fn_p
									mem32[a2 + gd.GfxHandle.id] = fn_p
									fn_p = 1
									mem32[a2 + gd.GfxHandle.gen] = fn_p
									r0 = gd.GFX_OK
									.done:
								end
								ret
							end

						tex_destroy:
							do
								let r0 @ abi.ret0
								r0 = gd.GFX_OK
								ret
							end

						tex_readback:
							do
								let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
								frame save abi.lr, locals(cp: vk.VkBufferImageCopy), align 16
									if a0 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									t0 = mem64[a0 + gd.GfxDevice.backend_state]
									if t0 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									addr_stack @a0, frame.cp
									a1 = mem32[t0 + Vk13Ctx.width]
									a2 = mem32[t0 + Vk13Ctx.height]
									invoke vkrt.fill_buffer_image_copy
									r0 = gd.GFX_OK
									.done:
								end
								ret
							end

						pipe_create:
							do
								let a0 @ abi.arg0, a2 @ abi.arg2, fn_p @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
								frame save abi.lr, align 16
									if a0 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									t1 = mem64[a0 + gd.GfxDevice.backend_state]
									if t1 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									fn_p = mem64[t1 + Vk13Ctx.procs]
									if fn_p ~= 0 then
										fn_p = mem64[fn_p + Vk13Procs.pipe_create_cb]
										if fn_p ~= 0 then
											invoke_ind @fn_p // advise:contract cb_vk13_3
											goto .done
										end
									end
									if a2 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									fn_p = mem32[t1 + Vk13Ctx.next_id]
									fn_p += 1
									mem32[t1 + Vk13Ctx.next_id] = fn_p
									mem32[a2 + gd.GfxHandle.id] = fn_p
									fn_p = 1
									mem32[a2 + gd.GfxHandle.gen] = fn_p
									r0 = gd.GFX_OK
									.done:
								end
								ret
							end

						pipe_destroy:
							do
								let r0 @ abi.ret0
								r0 = gd.GFX_OK
								ret
							end

						cmd_begin:
							do
								let a0 @ abi.arg0, a1 @ abi.arg1, fn_p @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
								frame save abi.lr, locals(bi: vk.VkCommandBufferBeginInfo), align 16
									if a0 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									if a1 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									mem64[a1 + gd.GfxCmdBuf.dev] = a0
									t1 = 1
									mem32[a1 + gd.GfxCmdBuf.in_recording] = t1
									t1 = mem64[a0 + gd.GfxDevice.backend_state]
									if t1 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									fn_p = mem64[t1 + Vk13Ctx.cmd_buf]
									mem64[a1 + gd.GfxCmdBuf.native_cmd] = fn_p
									fn_p = mem64[t1 + Vk13Ctx.procs]
									if fn_p ~= 0 then
										fn_p = mem64[fn_p + Vk13Procs.begin_cmd]
										if fn_p ~= 0 then
											a0 = vk.VK_STYPE_COMMAND_BUFFER_BEGIN_INFO
											mem32[stack + frame.bi + vk.VkCommandBufferBeginInfo.s_type] = a0
											a0 = 0
											mem32[stack + frame.bi + vk.VkCommandBufferBeginInfo._pad0] = a0
											mem64[stack + frame.bi + vk.VkCommandBufferBeginInfo.p_next] = a0
											mem32[stack + frame.bi + vk.VkCommandBufferBeginInfo.flags] = a0
											mem32[stack + frame.bi + vk.VkCommandBufferBeginInfo._pad1] = a0
											mem64[stack + frame.bi + vk.VkCommandBufferBeginInfo.p_inher] = a0
											a0 = mem64[t1 + Vk13Ctx.cmd_buf]
											addr_stack @a1, frame.bi
											invoke_ind @fn_p // advise:contract cb_vk13_2
											goto .done
										end
									end
									r0 = gd.GFX_OK
									.done:
								end
								ret
							end

						cmd_end:
							do
								let a0 @ abi.arg0, fn_p @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
								frame save abi.lr, align 16
									if a0 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									t1 = 0
									mem32[a0 + gd.GfxCmdBuf.in_recording] = t1
									t1 = mem64[a0 + gd.GfxCmdBuf.dev]
									if t1 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									t1 = mem64[t1 + gd.GfxDevice.backend_state]
									if t1 ~= 0 then
										fn_p = mem64[t1 + Vk13Ctx.procs]
										if fn_p ~= 0 then
											fn_p = mem64[fn_p + Vk13Procs.end_cmd]
											if fn_p ~= 0 then
												a0 = mem64[a0 + gd.GfxCmdBuf.native_cmd]
												invoke_ind @fn_p // advise:contract cb_vk13_1
												goto .done
											end
										end
									end
									r0 = gd.GFX_OK
									.done:
								end
								ret
							end

						cmd_submit:
							do
								let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
								let fn_p @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
								frame save abi.lr, locals(si: vk.VkSubmitInfo, cb_h: u64), align 16
									if a0 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									if a1 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									t1 = mem64[a0 + gd.GfxDevice.backend_state]
									if t1 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									fn_p = mem64[t1 + Vk13Ctx.procs]
									if fn_p ~= 0 then
										fn_p = mem64[fn_p + Vk13Procs.queue_submit]
										if fn_p ~= 0 then
											a2 = mem64[a1 + gd.GfxCmdBuf.native_cmd]
											mem64[stack + frame.cb_h] = a2
											a2 = vk.VK_STYPE_SUBMIT_INFO
											mem32[stack + frame.si + vk.VkSubmitInfo.s_type] = a2
											a2 = 0
											mem32[stack + frame.si + vk.VkSubmitInfo._pad0] = a2
											mem64[stack + frame.si + vk.VkSubmitInfo.p_next] = a2
											mem32[stack + frame.si + vk.VkSubmitInfo.wait_sem_count] = a2
											mem32[stack + frame.si + vk.VkSubmitInfo._pad1] = a2
											mem64[stack + frame.si + vk.VkSubmitInfo.p_wait_sems] = a2
											mem64[stack + frame.si + vk.VkSubmitInfo.p_wait_stages] = a2
											a2 = 1
											mem32[stack + frame.si + vk.VkSubmitInfo.cmd_buf_count] = a2
											a2 = 0
											mem32[stack + frame.si + vk.VkSubmitInfo._pad2] = a2
											addr_stack @a2, frame.cb_h
											mem64[stack + frame.si + vk.VkSubmitInfo.p_cmd_bufs] = a2
											a2 = 0
											mem32[stack + frame.si + vk.VkSubmitInfo.sig_sem_count] = a2
											mem32[stack + frame.si + vk.VkSubmitInfo._pad3] = a2
											mem64[stack + frame.si + vk.VkSubmitInfo.p_sig_sems] = a2

											a0 = mem64[t1 + Vk13Ctx.queue]
											a1 = 1
											addr_stack @a2, frame.si
											a3 = mem64[t1 + Vk13Ctx.fence]
											invoke_ind @fn_p // advise:contract cb_vk13_4
											goto .done
										end
									end
									r0 = gd.GFX_OK
									.done:
								end
								ret
							end

						cmd_wait:
							do
								let a0 @ abi.arg0, a1 @ abi.arg1, fn_p @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
								frame save abi.lr, align 16
									if a0 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									if a1 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									t1 = mem64[a0 + gd.GfxDevice.backend_state]
									if t1 ~= 0 then
										fn_p = mem64[t1 + Vk13Ctx.procs]
										if fn_p ~= 0 then
											fn_p = mem64[fn_p + Vk13Procs.queue_wait_idle]
											if fn_p ~= 0 then
												a0 = mem64[t1 + Vk13Ctx.queue]
												invoke_ind @fn_p // advise:contract cb_vk13_1
												goto .done
											end
										end
									end
									r0 = gd.GFX_OK
									.done:
								end
								ret
							end

						cmd_dispatch:
							do
								let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
								let fn_p @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
								frame save abi.lr, align 16
									if a0 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									if a1 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									t1 = mem64[a0 + gd.GfxCmdBuf.dev]
									if t1 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									t1 = mem64[t1 + gd.GfxDevice.backend_state]
									if t1 ~= 0 then
										fn_p = mem64[t1 + Vk13Ctx.procs]
										if fn_p ~= 0 then
											fn_p = mem64[fn_p + Vk13Procs.cmd_dispatch]
											if fn_p ~= 0 then
												a0 = mem64[a0 + gd.GfxCmdBuf.native_cmd]
												a2 = mem32[a1 + gd.GfxDispatchDesc.grid_y]
												a3 = mem32[a1 + gd.GfxDispatchDesc.grid_z]
												a1 = mem32[a1 + gd.GfxDispatchDesc.grid_x]
												invoke_ind @fn_p // advise:contract cb_vk13_4
												r0 = gd.GFX_OK
												goto .done
											end
										end
									end
									r0 = gd.GFX_OK
									.done:
								end
								ret
							end

						cmd_begin_pass:
							do
								let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, fn_p @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
								frame save abi.lr, locals(att: VkRenderingAttachmentInfo, ri: VkRenderingInfo), align 16
									if a0 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									if a1 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									t1 = 1
									mem32[a0 + gd.GfxCmdBuf.in_pass] = t1
									t1 = mem64[a0 + gd.GfxCmdBuf.dev]
									if t1 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									t1 = mem64[t1 + gd.GfxDevice.backend_state]
									if t1 ~= 0 then
										fn_p = mem64[t1 + Vk13Ctx.procs]
										if fn_p ~= 0 then
											fn_p = mem64[fn_p + Vk13Procs.cmd_begin_rendering]
											if fn_p ~= 0 then
												// Zero-init entire VkRenderingAttachmentInfo (72B) so resolve_* fields are 0
												a2 = 0
												mem64[stack + frame.att + 0] = a2
												mem64[stack + frame.att + 8] = a2
												mem64[stack + frame.att + 16] = a2
												mem64[stack + frame.att + 24] = a2
												mem64[stack + frame.att + 32] = a2
												mem64[stack + frame.att + 40] = a2
												mem64[stack + frame.att + 48] = a2
												mem64[stack + frame.att + 56] = a2
												mem64[stack + frame.att + 64] = a2
												movi @a2, VK_STYPE_RENDERING_ATTACHMENT_INFO
												mem32[stack + frame.att + VkRenderingAttachmentInfo.s_type] = a2
												a2 = vk.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL
												mem32[stack + frame.att + VkRenderingAttachmentInfo.image_layout] = a2
												a2 = vk.VK_ATTACHMENT_LOAD_OP_CLEAR
												mem32[stack + frame.att + VkRenderingAttachmentInfo.load_op] = a2
												a2 = vk.VK_ATTACHMENT_STORE_OP_STORE
												mem32[stack + frame.att + VkRenderingAttachmentInfo.store_op] = a2
												a2 = mem32[a1 + gd.GfxPassDesc.clear_r]
												mem32[stack + frame.att + VkRenderingAttachmentInfo.clear_r] = a2
												a2 = mem32[a1 + gd.GfxPassDesc.clear_g]
												mem32[stack + frame.att + VkRenderingAttachmentInfo.clear_g] = a2
												a2 = mem32[a1 + gd.GfxPassDesc.clear_b]
												mem32[stack + frame.att + VkRenderingAttachmentInfo.clear_b] = a2
												a2 = mem32[a1 + gd.GfxPassDesc.clear_a]
												mem32[stack + frame.att + VkRenderingAttachmentInfo.clear_a] = a2

												movi @a2, VK_STYPE_RENDERING_INFO
												mem32[stack + frame.ri + VkRenderingInfo.s_type] = a2
												a2 = 0
												mem64[stack + frame.ri + VkRenderingInfo.p_next] = a2
												mem32[stack + frame.ri + VkRenderingInfo.flags] = a2
												mem32[stack + frame.ri + VkRenderingInfo.render_area_x] = a2
												mem32[stack + frame.ri + VkRenderingInfo.render_area_y] = a2
												a2 = mem32[t1 + Vk13Ctx.width]
												mem32[stack + frame.ri + VkRenderingInfo.render_area_w] = a2
												a2 = mem32[t1 + Vk13Ctx.height]
												mem32[stack + frame.ri + VkRenderingInfo.render_area_h] = a2
												a2 = 1
												mem32[stack + frame.ri + VkRenderingInfo.layer_count] = a2
												mem32[stack + frame.ri + VkRenderingInfo.color_attach_count] = a2
												a2 = 0
												mem32[stack + frame.ri + VkRenderingInfo.view_mask] = a2
												addr_stack @a2, frame.att
												mem64[stack + frame.ri + VkRenderingInfo.p_color_attachments] = a2
												a2 = 0
												mem64[stack + frame.ri + VkRenderingInfo.p_depth_attachment] = a2
												mem64[stack + frame.ri + VkRenderingInfo.p_stencil_attachment] = a2

												a0 = mem64[a0 + gd.GfxCmdBuf.native_cmd]
												addr_stack @a1, frame.ri
												invoke_ind @fn_p // advise:contract cb_vk13_2
												r0 = gd.GFX_OK
												goto .done
											end
										end
									end
									r0 = gd.GFX_OK
									.done:
								end
								ret
							end

						cmd_draw:
							if_abi win64_x64
								frame outargs 48, align 16
									test rcx, rcx
									jz .vkd_inval
									test rdx, rdx
									jz .vkd_inval
									cmp qword [rdx + gd.GfxDrawDesc.index_buf], 0
									je .vkd_sequential
									mov eax, gd.GFX_ERR_UNSUPPORTED
									jmp .vkd_done
								.vkd_sequential:
									mov r11, [rcx + gd.GfxCmdBuf.dev]
									test r11, r11
									jz .vkd_inval
									mov r11, [r11 + gd.GfxDevice.backend_state]
									test r11, r11
									jz .vkd_ok
									mov r10, [r11 + Vk13Ctx.procs]
									test r10, r10
									jz .vkd_ok
									mov r10, [r10 + Vk13Procs.cmd_draw]
									test r10, r10
									jz .vkd_ok
									mov r11, rdx
									mov rcx, [rcx + gd.GfxCmdBuf.native_cmd]
									mov edx, [r11 + gd.GfxDrawDesc.vertex_count]
									mov r8d, [r11 + gd.GfxDrawDesc.instance_count]
									mov r9d, [r11 + gd.GfxDrawDesc.first_vertex]
									mov eax, [r11 + gd.GfxDrawDesc.first_instance]
									mov [rsp + 32], rax
									call r10 // advise:contract cb_vk13_5
								.vkd_ok:
									xor eax, eax
									jmp .vkd_done
								.vkd_inval:
									mov eax, gd.GFX_ERR_INVAL
								.vkd_done:
								end
								ret
							else
								do
									let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
									let fn_p @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
									frame save abi.lr, align 16
										if a0 == 0 then
											r0 = gd.GFX_ERR_INVAL
											goto .done
										end
										if a1 == 0 then
											r0 = gd.GFX_ERR_INVAL
											goto .done
										end
										t1 = mem64[a0 + gd.GfxCmdBuf.dev]
										if t1 == 0 then
											r0 = gd.GFX_ERR_INVAL
											goto .done
										end
										t1 = mem64[t1 + gd.GfxDevice.backend_state]
										if t1 ~= 0 then
											fn_p = mem64[t1 + Vk13Ctx.procs]
											if fn_p ~= 0 then
												t1 = mem64[a1 + gd.GfxDrawDesc.index_buf]
												if t1 ~= 0 then
													r0 = gd.GFX_ERR_UNSUPPORTED
													goto .done
												end
												fn_p = mem64[fn_p + Vk13Procs.cmd_draw]
												if fn_p ~= 0 then
													a0 = mem64[a0 + gd.GfxCmdBuf.native_cmd]
													a2 = mem32[a1 + gd.GfxDrawDesc.instance_count]
													a3 = mem32[a1 + gd.GfxDrawDesc.first_vertex]
													a4 = mem32[a1 + gd.GfxDrawDesc.first_instance]
													a1 = mem32[a1 + gd.GfxDrawDesc.vertex_count]
													invoke_ind @fn_p // advise:contract cb_vk13_5
													r0 = gd.GFX_OK
													goto .done
												end
											end
										end
										r0 = gd.GFX_OK
										.done:
									end
									ret
								end
							end

						cmd_end_pass:
							do
								let a0 @ abi.arg0, fn_p @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
								frame save abi.lr, align 16
									if a0 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									t1 = 0
									mem32[a0 + gd.GfxCmdBuf.in_pass] = t1
									t1 = mem64[a0 + gd.GfxCmdBuf.dev]
									if t1 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									t1 = mem64[t1 + gd.GfxDevice.backend_state]
									if t1 ~= 0 then
										fn_p = mem64[t1 + Vk13Ctx.procs]
										if fn_p ~= 0 then
											fn_p = mem64[fn_p + Vk13Procs.cmd_end_rendering]
											if fn_p ~= 0 then
												a0 = mem64[a0 + gd.GfxCmdBuf.native_cmd]
												invoke_ind @fn_p // advise:contract cb_vk13_1
												r0 = gd.GFX_OK
												goto .done
											end
										end
									end
									r0 = gd.GFX_OK
									.done:
								end
								ret
							end

						cmd_barrier:
							do
								let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
								frame save abi.lr, locals(bar: vk.VkImageMemoryBarrier, bd: vkrt.VkImageBarrierDesc), align 16
									if a0 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									t0 = 0
									mem64[stack + frame.bd + vkrt.VkImageBarrierDesc.image] = t0
									t0 = vk.VK_IMAGE_ASPECT_COLOR_BIT
									mem32[stack + frame.bd + vkrt.VkImageBarrierDesc.aspect_mask] = t0
									t0 = vk.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL
									mem32[stack + frame.bd + vkrt.VkImageBarrierDesc.old_layout] = t0
									mem32[stack + frame.bd + vkrt.VkImageBarrierDesc.new_layout] = t0
									t0 = vk.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT
									mem32[stack + frame.bd + vkrt.VkImageBarrierDesc.src_access] = t0
									t0 = vk.VK_ACCESS_TRANSFER_READ_BIT
									mem32[stack + frame.bd + vkrt.VkImageBarrierDesc.dst_access] = t0
									addr_stack @a0, frame.bar
									addr_stack @a1, frame.bd
									invoke vkrt.fill_image_barrier
									r0 = gd.GFX_OK
									.done:
								end
								ret
							end

						swap_init:
							do
								let dev @ abi.arg0, sc @ abi.arg1, desc @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
								if dev == 0 then
									r0 = gd.GFX_ERR_INVAL
									ret
								end
								if sc == 0 then
									r0 = gd.GFX_ERR_INVAL
									ret
								end
								if desc == 0 then
									r0 = gd.GFX_ERR_INVAL
									ret
								end
								mem64[sc + gd.GfxSwapchain.dev] = dev
								t0 = mem64[dev + gd.GfxDevice.native_aux]
								mem64[sc + gd.GfxSwapchain.native_sc] = t0
								t0 = mem64[desc + gd.GfxSwapchainDesc.win_handle]
								mem64[sc + gd.GfxSwapchain.win_handle] = t0
								t0 = mem64[desc + gd.GfxSwapchainDesc.dpy_handle]
								mem64[sc + gd.GfxSwapchain.dpy_handle] = t0
								t0 = mem32[desc + gd.GfxSwapchainDesc.width]
								mem32[sc + gd.GfxSwapchain.width] = t0
								t0 = mem32[desc + gd.GfxSwapchainDesc.height]
								mem32[sc + gd.GfxSwapchain.height] = t0
								t0 = mem32[desc + gd.GfxSwapchainDesc.format]
								mem32[sc + gd.GfxSwapchain.format] = t0
								r0 = gd.GFX_OK
								ret
							end

						swap_acquire:
							do
								let sc @ abi.arg0, out_t @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
								if sc == 0 then
									r0 = gd.GFX_ERR_INVAL
									ret
								end
								if out_t == 0 then
									r0 = gd.GFX_ERR_INVAL
									ret
								end
								t0 = mem32[sc + gd.GfxSwapchain.cur_index]
								t0 += 1
								mem32[out_t + gd.GfxHandle.id] = t0
								t0 = 1
								mem32[out_t + gd.GfxHandle.gen] = t0
								r0 = gd.GFX_OK
								ret
							end

						swap_present:
							do
								let sc @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
								if sc == 0 then
									r0 = gd.GFX_ERR_INVAL
									ret
								end
								t0 = mem32[sc + gd.GfxSwapchain.cur_index]
								t0 += 1
								mem32[sc + gd.GfxSwapchain.cur_index] = t0
								r0 = gd.GFX_OK
								ret
							end

						swap_resize:
							do
								let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
								let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
								frame save abi.lr, align 16
									if a0 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									mem32[a0 + gd.GfxSwapchain.width] = a1
									mem32[a0 + gd.GfxSwapchain.height] = a2
									t0 = mem64[a0 + gd.GfxSwapchain.dev]
									t1 = mem64[a0 + gd.GfxSwapchain.native_sc]
									if t0 ~= 0 then
										if t1 ~= 0 then
											t0 = mem64[t0 + gd.GfxDevice.backend_state]
											if t0 ~= 0 then
												t0 = mem64[t0 + Vk13Ctx.procs]
												if t0 ~= 0 then
													t0 = mem64[t0 + Vk13Procs.linux_procs]
													if t0 ~= 0 then
														a3 := a2
														a2 := a1
														a1 := t1
														a0 := t0
														invoke vkl.resize
														goto .done
													end
												end
											end
										end
									end
									r0 = gd.GFX_OK
									.done:
								end
								ret
							end

						swap_destroy:
							do
								let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
								frame save abi.lr, align 16
									if a0 == 0 then
										r0 = gd.GFX_ERR_INVAL
										goto .done
									end
									t0 = mem64[a0 + gd.GfxSwapchain.dev]
									t1 = mem64[a0 + gd.GfxSwapchain.native_sc]
									if t0 ~= 0 then
										if t1 ~= 0 then
											t0 = mem64[t0 + gd.GfxDevice.backend_state]
											if t0 ~= 0 then
												t0 = mem64[t0 + Vk13Ctx.procs]
												if t0 ~= 0 then
													t0 = mem64[t0 + Vk13Procs.linux_procs]
													if t0 ~= 0 then
														a0 := t0
														a1 := t1
														invoke vkl.destroy
														goto .done
													end
												end
											end
										end
									end
									r0 = gd.GFX_OK
									.done:
								end
								ret
							end

						end
