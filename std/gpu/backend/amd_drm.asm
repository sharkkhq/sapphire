// std/gpu/backend/amd_drm.asm — Layer 2: Unified Zero-Cost AMD RDNA 2/3 Backend (Linux /dev/dri/renderD*, Dual-Arch sysv_x64 + aapcs64)
// Dependencies: Layer 0 (abi/drm, gpu/types), Layer 1 (gpu/amd/cmd, gpu/amd/cmd_gfx), Layer 2 (gpu/drm/amdgpu_rt).
// Emits 0 bytes on import, pin-safe. Exact API parity with std/gpu/backend/adreno_dxg.asm!
// All routines are contract-verified by sapphire check --target sysv_x64,aapcs64.
//
// Zero-cost static binding:
//   import "std/gpu/backend/amd_drm.asm" as gpu
//   invoke gpu.dev_open / gpu.slab_alloc / gpu.pipeline_create / gpu.cmd_begin / gpu.cmd_dispatch / gpu.cmd_barrier / gpu.submit / gpu.wait
// Optional runtime dispatch: call `gpu.fill_ops(&ops)` to populate a GpuBackendOps vtable.

module_version 1, 0, 0

if_abi linux

	import "../../abi/drm.asm" as drm
	import "../types.asm" as gt
	import "../amd/cmd.hydro" as acmd
	import "../amd/cmd_gfx.hydro" as agcmd
	import "../drm/amdgpu_rt.asm" as amdgpu

	// Caller-owned unified GPU device state (216 bytes; zero hidden heap allocations)
	struct GpuDevice
		rt:         amdgpu.AmdgpuDevice     // +0..159  (160 B)
		info:       gt.GpuDeviceInfo        // +160..207 (48 B)
		open_flags: u32                     // +208
		_pad0:      u32                     // +212
	end
	assert GpuDevice.SIZE == 216
	assert GpuDevice.info == 160

	// ============================================================================
	// Machine-Checkable Contracts (Portable Linux sysv_x64 & aapcs64)
	// ============================================================================

	contract dev_open
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 1312
		stack_net 0
	end

	// hydro: function dev_close(dev: *GpuDevice): i32
	contract dev_close
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	// hydro: function slab_alloc(dev: *GpuDevice, bytes: u64, flags: u32, out: *gt.GpuSlab): i32
	contract slab_alloc
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 224
		stack_net 0
	end

	// hydro: function slab_free(dev: *GpuDevice, slab: *gt.GpuSlab): i32
	contract slab_free
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 144
		stack_net 0
	end

	contract slab_sync_host
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  flags
		stack_max 0
		stack_net 0
	end

	contract pipeline_create
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 192
		stack_net 0
	end

	contract cmd_begin
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg2, abi.t0, abi.t1, flags
		stack_max 96
		stack_net 0
	end

	contract cmd_dispatch
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 384
		stack_net 0
	end

	contract cmd_barrier
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	contract cmd_write32
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 128
		stack_net 0
	end

	contract cmd_write64
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 128
		stack_net 0
	end

	contract cmd_timestamp
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 192
		stack_net 0
	end

	contract cmd_end
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	contract submit
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 208
		stack_net 0
	end

	contract wait
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 80
		stack_net 0
	end

	contract poll
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 80
		stack_net 0
	end

	contract fill_ops
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function dev_open_path(dev: *GpuDevice, path_cstr: u64): i32
	contract dev_open_path
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 1312
		stack_net 0
	end

	// hydro: function submit_queue(dev: *GpuDevice, cb: *const gt.GpuCmdBuf, queue_id: u32, shared_bo: u32, out_fence: *gt.GpuFence): i32
	contract submit_queue
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 304
		stack_net 0
	end

	// hydro: function wait_fence(dev: *GpuDevice, fence: *const gt.GpuFence, timeout_ns: u64): i32
	contract wait_fence
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 80
		stack_net 0
	end

	// hydro: function poll_fence(dev: *GpuDevice, fence: *const gt.GpuFence): i32
	contract poll_fence
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 80
		stack_net 0
	end

	// hydro: function dma_rings(dev: *const GpuDevice): u32
	contract dma_rings
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  flags
		stack_max 0
		stack_net 0
	end

	// hydro: function vcn_dec_rings(dev: *const GpuDevice): u32
	contract vcn_dec_rings
		inputs abi.arg0
		outputs abi.ret0
		clobbers flags
		stack_max 0
		stack_net 0
	end

	// hydro: function vcn_enc_rings(dev: *const GpuDevice): u32
	contract vcn_enc_rings
		inputs abi.arg0
		outputs abi.ret0
		clobbers flags
		stack_max 0
		stack_net 0
	end

	// hydro: function submit_vcn_dec(dev: *GpuDevice, cb: *const gt.GpuCmdBuf, out_fence: *gt.GpuFence): i32
	contract submit_vcn_dec
		inputs abi.arg0, abi.arg1, abi.arg2
		outputs abi.ret0
		clobbers abi.volatile_gp, flags
		stack_max 224
		stack_net 0
	end

	// hydro: function submit_vcn_enc(dev: *GpuDevice, cb: *const gt.GpuCmdBuf, out_fence: *gt.GpuFence): i32
	contract submit_vcn_enc
		inputs abi.arg0, abi.arg1, abi.arg2
		outputs abi.ret0
		clobbers abi.volatile_gp, flags
		stack_max 224
		stack_net 0
	end

	contract _submit_ring
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs abi.ret0
		clobbers abi.volatile_gp, flags
		stack_max 224
		stack_net 0
	end

	// hydro: function submit_dma(dev: *GpuDevice, cb: *const gt.GpuCmdBuf, ring: u32, out_fence: *gt.GpuFence): i32
	contract submit_dma
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 224
		stack_net 0
	end

	// ============================================================================
	// Implementation
	//   region core    : device open/close, slab alloc/free/sync (shared compute & 3D)
	//   region compute : compute ring submit/wait/poll, GpuBackendOps vtable fill_ops
	//   region gfx     : path-selected open, multi-queue submit_queue, wait_fence, poll_fence
	// ============================================================================

	region core, align=16

	// dev_open(arg0=GpuDevice* dev) -> ret0=GPU_OK / -err
	dev_open:
		do
			let a0 @ abi.arg0
			let dev @ abi.s0, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			frame save abi.lr, abi.s0, align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				dev := a0
				invoke amdgpu.open_auto
				if res ~= 0 then
					goto .done
				end

				// Populate portable GpuDeviceInfo at dev.info (+160)
				t0:32 = gt.GPU_BACKEND_AMD_DRM
				mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.backend_id] = t0:32
				movi @t0:32, 0x1002
				mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.vendor_id] = t0:32
				t0:32 = mem32[dev + GpuDevice.rt + amdgpu.AmdgpuDevice.device_id]
				mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.device_id] = t0:32
				t0:32 = 0
				mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.flags] = t0:32
				t0 = mem64[dev + GpuDevice.rt + amdgpu.AmdgpuDevice.vram_bytes]
				mem64[dev + GpuDevice.info + gt.GpuDeviceInfo.vram_bytes] = t0
				t0:32 = mem32[dev + GpuDevice.rt + amdgpu.AmdgpuDevice.gpu_freq_khz]
				t1 = 1000
				t0 *= t1
				mem64[dev + GpuDevice.info + gt.GpuDeviceInfo.clock_freq_hz] = t0
				t0:32 = 1024
				mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.max_wg_size] = t0:32
				t0:32 = 256
				mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.min_buf_align] = t0:32
				mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.shader_align] = t0:32
				t0:32 = 0
				mem32[dev + GpuDevice.info + gt.GpuDeviceInfo._pad0] = t0:32
				t0:32 = 1
				mem32[dev + GpuDevice.open_flags] = t0:32
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// dev_close(arg0=GpuDevice* dev) -> ret0=GPU_OK / -err
	dev_close:
		do
			let a0 @ abi.arg0
			let dev @ abi.s0, t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				dev := a0
				invoke amdgpu.close
				t0:32 = 0
				mem32[dev + GpuDevice.open_flags] = t0:32
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// slab_alloc(arg0=GpuDevice*, arg1=bytes, arg2=flags, arg3=GpuSlab* out) -> ret0=GPU_OK/-err
		alias slab_alloc = amdgpu.bo_alloc

	// slab_free(arg0=GpuDevice*, arg1=GpuSlab*) -> ret0=GPU_OK/-err
		alias slab_free = amdgpu.bo_free

	// slab_sync_host(arg0=GpuDevice*, arg1=GpuSlab*, arg2=offset, arg3=len) -> ret0=GPU_OK/-err
	// Host-coherent GTT mapping: full memory barrier ensures CPU/WC visibility ordering.
	slab_sync_host:
		do
			let dev @ abi.arg0, slab @ abi.arg1, res @ abi.ret0
			if dev == 0 then
				res = gt.GPU_ERR_INVALID
				ret
			end
			if slab == 0 then
				res = gt.GPU_ERR_INVALID
				ret
			end
			if_arch x86_64
				mfence
			elseif_arch aarch64
				dsb sy
			end
			res = gt.GPU_OK
			ret
		end

	end

	// Layer 1 command/pipeline zero-byte canonical aliases (0 bytes emitted, 0 jump veneers)
	alias pipeline_create = acmd.pipeline_create
	alias cmd_begin       = acmd.begin
	alias cmd_dispatch    = acmd.dispatch
	alias cmd_barrier     = acmd.barrier
	alias cmd_write32     = acmd.write32
	alias cmd_write64     = acmd.write64
	alias cmd_timestamp   = acmd.timestamp
	alias cmd_end         = acmd.finish

	region compute, align=16

	// submit(arg0=GpuDevice* dev, arg1=GpuCmdBuf* cb, arg2=GpuFence* out_fence) -> ret0=GPU_OK/-err
	// Submits recorded compute PM4 command buffer to AMDGPU_HW_IP_COMPUTE ring 0.
	submit:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let out_f @ abi.s0, cb @ abi.s1, t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, locals(seq: u64), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a1 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a2 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				t0:32 = mem32[a1 + gt.GpuCmdBuf.err]
				if t0:32 ~= 0 then
					res = sext32(t0)
					goto .done
				end
				a4 = mem64[a1 + gt.GpuCmdBuf.cursor_bytes]
				if a4 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end

				out_f := a2
				cb := a1
				a3 = mem64[cb + gt.GpuCmdBuf.ib_gpu_va]
				a1 = drm.AMDGPU_HW_IP_COMPUTE
				a2 = 0                      // ring 0
				addr_stack @a5, frame.seq
				invoke amdgpu.submit_ib
				if res ~= 0 then
					goto .done
				end

				t0 = mem64[stack + frame.seq]
				mem64[out_f + gt.GpuFence.value] = t0
				t0 = 0
				mem64[out_f + gt.GpuFence.fence_cpu_va] = t0
				mem32[out_f + gt.GpuFence.sync_obj] = t0:32
				t0:32 = gt.GPU_BACKEND_AMD_DRM
				mem32[out_f + gt.GpuFence.backend_tag] = t0:32
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// wait(arg0=GpuDevice* dev, arg1=GpuFence* fence, arg2=timeout_ns) -> ret0=GPU_OK / GPU_ERR_TIMEOUT / -err
	// Note: pass drm.AMDGPU_TIMEOUT_INFINITE (-1) or 0 for non-blocking; positive values wait infinitely
	// on AMDGPU since DRM_IOCTL_AMDGPU_WAIT_CS expects absolute CLOCK_MONOTONIC ns.
	wait:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let res @ abi.ret0
			if a0 == 0 then
				res = gt.GPU_ERR_INVALID
				ret
			end
			if a1 == 0 then
				res = gt.GPU_ERR_INVALID
				ret
			end
			a3 = mem64[a1 + gt.GpuFence.value]
			a4 := a2
			if a4 ~= 0 then
				a4 = drm.AMDGPU_TIMEOUT_INFINITE
			end
			a1 = drm.AMDGPU_HW_IP_COMPUTE
			a2 = 0
			tail_invoke amdgpu.wait_cs
		end

	// poll(arg0=GpuDevice* dev, arg1=GpuFence* fence) -> ret0=GPU_OK (done) / GPU_ERR_TIMEOUT (busy) / -err
	poll:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let res @ abi.ret0
			if a0 == 0 then
				res = gt.GPU_ERR_INVALID
				ret
			end
			if a1 == 0 then
				res = gt.GPU_ERR_INVALID
				ret
			end
			a3 = mem64[a1 + gt.GpuFence.value]
			a1 = drm.AMDGPU_HW_IP_COMPUTE
			a2 = 0
			a4 = 0                      // timeout = 0 (non-blocking)
			tail_invoke amdgpu.wait_cs
		end

	// fill_ops(arg0=GpuBackendOps* ops) -> ret0=GPU_OK / -err
	fill_ops:
		do
			let ops @ abi.arg0, t0 @ abi.t0, res @ abi.ret0
			if ops == 0 then
				res = gt.GPU_ERR_INVALID
				ret
			end
			addr @t0, dev_open
			mem64[ops + gt.GpuBackendOps.fn_dev_open] = t0
			addr @t0, dev_close
			mem64[ops + gt.GpuBackendOps.fn_dev_close] = t0
			addr @t0, slab_alloc
			mem64[ops + gt.GpuBackendOps.fn_slab_alloc] = t0
			addr @t0, slab_free
			mem64[ops + gt.GpuBackendOps.fn_slab_free] = t0
			addr @t0, slab_sync_host
			mem64[ops + gt.GpuBackendOps.fn_slab_sync_host] = t0
			addr @t0, pipeline_create
			mem64[ops + gt.GpuBackendOps.fn_pipeline_create] = t0
			addr @t0, cmd_begin
			mem64[ops + gt.GpuBackendOps.fn_cmd_begin] = t0
			addr @t0, cmd_dispatch
			mem64[ops + gt.GpuBackendOps.fn_cmd_dispatch] = t0
			addr @t0, cmd_barrier
			mem64[ops + gt.GpuBackendOps.fn_cmd_barrier] = t0
			addr @t0, cmd_write32
			mem64[ops + gt.GpuBackendOps.fn_cmd_write32] = t0
			addr @t0, cmd_write64
			mem64[ops + gt.GpuBackendOps.fn_cmd_write64] = t0
			addr @t0, cmd_timestamp
			mem64[ops + gt.GpuBackendOps.fn_cmd_timestamp] = t0
			addr @t0, cmd_end
			mem64[ops + gt.GpuBackendOps.fn_cmd_end] = t0
			addr.near @t0, submit
			mem64[ops + gt.GpuBackendOps.fn_submit] = t0
			addr.near @t0, wait
			mem64[ops + gt.GpuBackendOps.fn_wait] = t0
			addr.near @t0, poll
			mem64[ops + gt.GpuBackendOps.fn_poll] = t0
			res = gt.GPU_OK
			ret
		end

	end

	// Zero-byte canonical aliases for unified 3D & DMA-BUF graphics API (0 bytes emitted, 0 jump veneers)
	alias slab_export_dmabuf   = amdgpu.bo_export_dmabuf
	alias ctx_query_state2     = amdgpu.ctx_query_state2
	alias recreate_ctx         = amdgpu.recreate_ctx
	alias tex_write_desc       = agcmd.tex_write_desc
	alias cmd_begin_pass       = agcmd.begin_pass
	alias cmd_set_viewport     = agcmd.set_viewport
	alias cmd_bind_index_buf   = agcmd.bind_index_buf
	alias cmd_bind_fs_tex      = agcmd.bind_fs_tex
	alias cmd_bind_vs_vb       = agcmd.bind_vs_vb
	alias cmd_bind_vs_buf      = agcmd.bind_vs_buf
	alias cmd_bind_fs_buf      = agcmd.bind_fs_buf
	alias cmd_draw_fast        = agcmd.draw_fast
	alias cmd_draw_indirect    = agcmd.draw_indirect
	alias cmd_end_pass         = agcmd.end_pass
	alias cmd_gfx_timestamp    = agcmd.gfx_timestamp
	alias cmd_barrier_indirect = agcmd.barrier_indirect

	// Optional `gfx` region: multi-queue submission (GFX + COMPUTE), path-selected device open,
	// and queue-aware fence wait/poll. Compute-only callers emitting only `gpu.text` pay 0 bytes!
	region gfx, align=16

	// dev_open_path(arg0=GpuDevice* dev, arg1=path_cstr_or_null) -> ret0=GPU_OK / -err
	dev_open_path:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let dev @ abi.s0, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
			frame save abi.lr, abi.s0, align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				dev := a0
				if a1 ~= 0 then
					invoke amdgpu.open_path
				else
					invoke amdgpu.open_auto
				end
				if res ~= 0 then
					goto .done
				end
				t0:32 = gt.GPU_BACKEND_AMD_DRM
				mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.backend_id] = t0:32
				movi @t0:32, 0x1002
				mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.vendor_id] = t0:32
				t0:32 = mem32[dev + GpuDevice.rt + amdgpu.AmdgpuDevice.device_id]
				mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.device_id] = t0:32
				t0:32 = 0
				mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.flags] = t0:32
				t0 = mem64[dev + GpuDevice.rt + amdgpu.AmdgpuDevice.vram_bytes]
				mem64[dev + GpuDevice.info + gt.GpuDeviceInfo.vram_bytes] = t0
				t0:32 = mem32[dev + GpuDevice.rt + amdgpu.AmdgpuDevice.gpu_freq_khz]
				t1 = 1000
				t0 *= t1
				mem64[dev + GpuDevice.info + gt.GpuDeviceInfo.clock_freq_hz] = t0
				t0:32 = 1024
				mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.max_wg_size] = t0:32
				t0:32 = 256
				mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.min_buf_align] = t0:32
				mem32[dev + GpuDevice.info + gt.GpuDeviceInfo.shader_align] = t0:32
				t0:32 = 0
				mem32[dev + GpuDevice.info + gt.GpuDeviceInfo._pad0] = t0:32
				t0:32 = 1
				mem32[dev + GpuDevice.open_flags] = t0:32
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// submit_queue(arg0=GpuDevice*, arg1=GpuCmdBuf*, arg2=queue_id(0=GFX,1=COMPUTE), arg3=shared_bo_handle_or_0, arg4=GpuFence*) -> ret0=GPU_OK/-err
	submit_queue:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let out_f @ abi.s0, cb @ abi.s1, ip_t @ abi.s2, sbo @ abi.s3
			let t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(seq: u64), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a1 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a4 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				t0:32 = mem32[a1 + gt.GpuCmdBuf.err]
				if t0:32 ~= 0 then
					res = sext32(t0)
					goto .done
				end
				t0 = mem64[a1 + gt.GpuCmdBuf.cursor_bytes]
				if t0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end

				out_f := a4
				cb := a1
				ip_t = drm.AMDGPU_HW_IP_GFX
				if a2:32 == gt.GPU_QUEUE_COMPUTE then
					ip_t = drm.AMDGPU_HW_IP_COMPUTE
				end
				sbo:32 = a3:32
				if sbo:32 == 0 then
					a1:32 = ip_t:32
					a2 = 0
					a3 = mem64[cb + gt.GpuCmdBuf.ib_gpu_va]
					a4 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
					addr_stack @a5, frame.seq
					invoke amdgpu.submit_ib
				else
					a1:32 = ip_t:32
					a2 = mem64[cb + gt.GpuCmdBuf.ib_gpu_va]
					a3 = mem64[cb + gt.GpuCmdBuf.cursor_bytes]
					a4:32 = sbo:32
					addr_stack @a5, frame.seq
					invoke amdgpu.submit_ib_bo
				end
				if res ~= 0 then
					goto .done
				end
				t0 = mem64[stack + frame.seq]
				mem64[out_f + gt.GpuFence.value] = t0
				t0 = 0
				mem64[out_f + gt.GpuFence.fence_cpu_va] = t0
				mem32[out_f + gt.GpuFence.sync_obj] = ip_t:32
				t0:32 = gt.GPU_BACKEND_AMD_DRM
				mem32[out_f + gt.GpuFence.backend_tag] = t0:32
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	// wait_fence(arg0=GpuDevice*, arg1=GpuFence*, arg2=timeout_ns) -> ret0=GPU_OK / GPU_ERR_TIMEOUT / -err
	// Unpacks sync_obj = (ring << 16) | ip_type (ring=0 for GFX/COMPUTE, ring=0..N for SDMA).
	wait_fence:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let res @ abi.ret0
			if a0 == 0 then
				res = gt.GPU_ERR_INVALID
				ret
			end
			if a1 == 0 then
				res = gt.GPU_ERR_INVALID
				ret
			end
			a4 := a2
			a3 = mem64[a1 + gt.GpuFence.value]
			a1:32 = mem32[a1 + gt.GpuFence.sync_obj]
			a2:32 = a1:32
			a2:32 >>= 16
			a1:32 &= 0xffff
			tail_invoke amdgpu.wait_cs
		end

	// poll_fence(arg0=GpuDevice*, arg1=GpuFence*) -> ret0=GPU_OK / GPU_ERR_TIMEOUT / -err
	poll_fence:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0
			if a0 == 0 then
				res = gt.GPU_ERR_INVALID
				ret
			end
			if a1 == 0 then
				res = gt.GPU_ERR_INVALID
				ret
			end
			a3 = mem64[a1 + gt.GpuFence.value]
			a1:32 = mem32[a1 + gt.GpuFence.sync_obj]
			a2:32 = a1:32
			a2:32 >>= 16
			a1:32 &= 0xffff
			tail_invoke amdgpu.poll_cs
		end

	// dma_rings(arg0=const GpuDevice* dev) -> ret0=available SDMA ring bitmask (0 if null)
	dma_rings:
		do
			let dev @ abi.arg0, res @ abi.ret0
			if dev == 0 then
				res = 0
				ret
			end
			res:32 = mem32[dev + GpuDevice.rt + amdgpu.AmdgpuDevice.dma_rings]
			ret
		end

	// submit_dma(arg0=GpuDevice* dev, arg1=const GpuCmdBuf* cb, arg2=ring_index, arg3=GpuFence* out_fence) -> ret0=GPU_OK / -err
	// Submits a recorded SDMA v5.2 indirect buffer to AMDGPU_HW_IP_DMA on the specified ring (0, 1, ...).
	submit_dma:
		do
			let engine @ abi.arg4
			engine = drm.AMDGPU_HW_IP_DMA
			tail_invoke _submit_ring
		end

	vcn_dec_rings:
		do
			let dev @ abi.arg0, res @ abi.ret0
			if dev == 0 then
				res = 0
				ret
			end
			res:32 = mem16[dev + GpuDevice.rt + amdgpu.AmdgpuDevice.vcn_dec_rings]
			ret
		end

	vcn_enc_rings:
		do
			let dev @ abi.arg0, res @ abi.ret0
			if dev == 0 then
				res = 0
				ret
			end
			res:32 = mem16[dev + GpuDevice.rt + amdgpu.AmdgpuDevice.vcn_enc_rings]
			ret
		end

	submit_vcn_dec:
		do
			let dev @ abi.arg0, ring @ abi.arg2, out_f @ abi.arg3, engine @ abi.arg4, res @ abi.ret0
			if dev == 0 then
				res = gt.GPU_ERR_INVALID
				ret
			end
			out_f := ring
			ring:32 = mem16[dev + GpuDevice.rt + amdgpu.AmdgpuDevice.vcn_dec_rings]
			ring:32 &= 1
			if ring == 0 then
				res = gt.GPU_ERR_UNSUPPORTED
				ret
			end
			ring = 0
			engine = drm.AMDGPU_HW_IP_VCN_DEC
			tail_invoke _submit_ring
		end

	submit_vcn_enc:
		do
			let dev @ abi.arg0, ring @ abi.arg2, out_f @ abi.arg3, engine @ abi.arg4, res @ abi.ret0
			if dev == 0 then
				res = gt.GPU_ERR_INVALID
				ret
			end
			out_f := ring
			ring:32 = mem16[dev + GpuDevice.rt + amdgpu.AmdgpuDevice.vcn_enc_rings]
			ring:32 &= 1
			if ring == 0 then
				res = gt.GPU_ERR_UNSUPPORTED
				ret
			end
			ring = 0
			engine = drm.AMDGPU_HW_IP_VCN_ENC
			tail_invoke _submit_ring
		end

	_submit_ring:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let out_f @ abi.s0, engine @ abi.s1, ring @ abi.s2
			let t0 @ abi.t0, res @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(seq: u64), align 16
				if a0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a1 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				if a3 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .done
				end
				t0:32 = mem32[a1 + gt.GpuCmdBuf.err]
				if t0:32 ~= 0 then
					res = sext32(t0)
					goto .done
				end
				engine := a4
				a4 = mem64[a1 + gt.GpuCmdBuf.cursor_bytes]
				if engine ~= drm.AMDGPU_HW_IP_DMA then
					t0 = mem64[a1 + gt.GpuCmdBuf.ib_gpu_va]
					t0 &= 255
					if t0 ~= 0 then
						res = gt.GPU_ERR_INVALID
						goto .done
					end
					if engine == drm.AMDGPU_HW_IP_VCN_DEC then
						t0 := a4
						t0 &= 63
						if t0 ~= 0 then
							res = gt.GPU_ERR_INVALID
							goto .done
						end
					end
					t0 = mem64[a1 + gt.GpuCmdBuf.ib_cap_bytes]
					if a4 >u t0 then
						res = gt.GPU_ERR_INVALID
						goto .done
					end
					t0 := a4
					t0 >>= 32
					if t0 ~= 0 then
						res = gt.GPU_ERR_INVALID
						goto .done
					end
				end
				ring:32 = a2:32
				out_f := a3
				a3 = mem64[a1 + gt.GpuCmdBuf.ib_gpu_va]
				a1 := engine
				addr_stack @a5, frame.seq
				invoke amdgpu.submit_ib
				if res ~= 0 then
					goto .done
				end

				t0 = mem64[stack + frame.seq]
				mem64[out_f + gt.GpuFence.value] = t0
				t0 = 0
				mem64[out_f + gt.GpuFence.fence_cpu_va] = t0
				t0:32 = ring:32
				t0:32 <<= 16
				t0:32 |= engine:32
				mem32[out_f + gt.GpuFence.sync_obj] = t0:32
				t0:32 = gt.GPU_BACKEND_AMD_DRM
				mem32[out_f + gt.GpuFence.backend_tag] = t0:32
				res = gt.GPU_OK
				.done:
			end
			ret
		end

	end
end
