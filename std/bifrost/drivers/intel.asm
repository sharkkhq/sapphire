// std/bifrost/drivers/intel.asm — Layer 2: Raw Intel Gen8..Xe3 (i915 + Xe DRM) 3D + Compute Bifrost Driver
// Targets: Linux `sysv_x64` & `aapcs64` (clean 0-byte-import stub on non-Linux ABIs).
// Reuses std/bifrost/drivers/gpu_ops.asm over std/gpu/backend/intel_drm.asm + std/gpu/intel/gfx.asm.

module_version 1, 0, 0

import "std/gpu/types.asm" as gt
import "std/gpu/shader_ir.hydro" as shir
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as core
import "gpu_ops.asm" as br

if_abi linux
	import "std/gpu/intel/mi_regs.asm" as mi
	import "std/gpu/intel/cmd.hydro" as icmd
	import "std/gpu/intel/compute.hydro" as ics
	import "std/gpu/intel/gfx.hydro" as igfx
	import "std/gpu/intel/eu.hydro" as eu
	import "std/gpu/backend/intel_drm.asm" as be
	import "std/os/vm.asm" as vm
end

GFX_TAG = 0x494e5447

// Intel Gen8..Xe3 Graphics Pipeline Record (80 bytes; stored inside gt.GpuPipeline[128] slot)
struct IntelGfxPipe, layout=c
	vs_gpu_va:   u64 // +0
	fs_gpu_va:   u64 // +8
	vs_bytes:    u32 // +16
	fs_bytes:    u32 // +20
	vb_stride:   u32 // +24
	cull_mode:   u32 // +28
	topology:    u32 // +32
	color_fmt:   u32 // +36
	depth_fmt:   u32 // +40
	depth_write: u32 // +44
	blend:       u32 // +48
	depth_cmp:   u32 // +52
	_pad0:       u64[3] // +56..79
end
assert IntelGfxPipe.SIZE == 80

// Active Render Pass State (128 bytes; carved at ops_p + 256 per device — 100% reentrant)
struct IntelPassState, layout=c
	color_gpu_va:  u64 // +0
	color_cpu_va:  u64 // +8
	depth_gpu_va:  u64 // +16
	depth_cpu_va:  u64 // +24
	last_pipe:     u64 // +32
	consts_ptr:    u64 // +40
	color_pitch:   u32 // +48
	depth_pitch:   u32 // +52
	width:         u32 // +56
	height:        u32 // +60
	color_fmt:     u32 // +64
	has_color:     u32 // +68
	has_depth:     u32 // +72
	in_pass:       u32 // +76
	draw_count:    u32 // +80
	consts_bytes:  u32 // +84
	consts_stages: u32 // +88
	clear_color:   u32 // +92
	vp:            bt.Viewport // +96..111
	sc:            bt.Rect // +112..127
end
assert IntelPassState.SIZE == 128

// hydro: function fill_cfg(out_cfg: *br.BridgeCfg): i32
contract fill_cfg
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

// hydro: function open_device(dev: *bt.Device, desc: *const bt.DeviceDesc): i32
contract open_device
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 416
	stack_net 0
end

if_abi linux
	contract new_texture
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 512
		stack_net 0
	end

	contract free_texture
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 512
		stack_net 0
	end

	contract _intel_arena_bump
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg2, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _intel_lower_prog
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 1152
		stack_net 0
	end

	contract new_compute
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 1536
		stack_net 0
	end

	contract new_gfx
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 1536
		stack_net 0
	end

	contract constants
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	contract viewport
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract scissor
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract begin_pass
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 384
		stack_net 0
	end

	contract draw
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 512
		stack_net 0
	end

	contract end_pass
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	contract copy
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end
end

region text, align=16

if_abi linux

	fill_cfg:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let out @ abi.s0, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				out := a0
				a1 = br.BridgeCfg.SIZE
				invoke core._zero
				t0 = bt.BackendKind.INTEL
				mem32[out + br.BridgeCfg.kind] = t0:32
				t0 = 0x8086
				mem32[out + br.BridgeCfg.vendor_id] = t0:32
				t0 = 16
				mem32[out + br.BridgeCfg.wave_size] = t0:32
				t0 = be.GpuDevice.SIZE
				mem32[out + br.BridgeCfg.dev_bytes] = t0:32
				t0 = be.GpuDevice.info
				mem32[out + br.BridgeCfg.info_offset] = t0:32
				t0 = 1
				mem32[out + br.BridgeCfg.poll_takes_dev] = t0:32
				movi @t0, bt.CAP_INDEXED | bt.CapFlags.BDA | bt.CapFlags.BINDLESS | bt.CapFlags.ASYNC_COMPUTE | bt.CapFlags.DMABUF | bt.CapFlags.TIMESTAMPS | bt.CapFlags.GFX | bt.CapFlags.BCN
				mem32[out + br.BridgeCfg.flags] = t0:32
				t0 = 1
				mem32[out + br.BridgeCfg.max_mrts] = t0:32
				a0 = out
				a0 += br.BridgeCfg.gops
				invoke be.fill_ops
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	open_device:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let dev @ abi.s0, desc @ abi.s1, ops_p @ abi.s2, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(cfg: br.BridgeCfg, dcopy: bt.DeviceDesc), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				dev := a0
				desc := a1
				t0 = mem64[desc + bt.DeviceDesc.mem]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				r0 = mem64[desc + bt.DeviceDesc.mem_bytes]
				if r0 <u 384 then
					r0 = bt.Status.OOM
					goto .done
				end
				ops_p := t0
				a0 := ops_p
				a1 = bt.DriverOps.SIZE
				invoke core._zero
				a0 := ops_p
				invoke br.get_ops
				// Wire Intel Gen8..Xe3 3D Graphics DriverOps overrides
				addr.near @t0, new_texture
				mem64[ops_p + bt.DriverOps.new_texture] = t0
				addr.near @t0, free_texture
				mem64[ops_p + bt.DriverOps.free_texture] = t0
				addr.near @t0, new_compute
				mem64[ops_p + bt.DriverOps.new_compute] = t0
				addr.near @t0, new_gfx
				mem64[ops_p + bt.DriverOps.new_gfx] = t0
				addr.near @t0, constants
				mem64[ops_p + bt.DriverOps.constants] = t0
				addr.near @t0, begin_pass
				mem64[ops_p + bt.DriverOps.begin_pass] = t0
				addr.near @t0, viewport
				mem64[ops_p + bt.DriverOps.viewport] = t0
				addr.near @t0, scissor
				mem64[ops_p + bt.DriverOps.scissor] = t0
				addr.near @t0, draw
				mem64[ops_p + bt.DriverOps.draw] = t0
				addr.near @t0, end_pass
				mem64[ops_p + bt.DriverOps.end_pass] = t0
				addr.near @t0, copy
				mem64[ops_p + bt.DriverOps.copy] = t0
				// Zero 128B IntelPassState at ops_p + 256
				a0 = ops_p
				a0 += 256
				a1 = IntelPassState.SIZE
				invoke core._zero
				addr_stack @a0, frame.cfg
				invoke fill_cfg
				addr_stack @a0, frame.dcopy
				a1 := desc
				a2 = bt.DeviceDesc.SIZE
				invoke core._copy
				t0 = mem64[desc + bt.DeviceDesc.mem]
				t0 += 384
				addr_stack @a1, frame.dcopy
				mem64[a1 + bt.DeviceDesc.mem] = t0
				r0 = mem64[desc + bt.DeviceDesc.mem_bytes]
				r0 -= 384
				mem64[a1 + bt.DeviceDesc.mem_bytes] = r0
				addr_stack @t0, frame.cfg
				mem64[a1 + bt.DeviceDesc.user_ctx] = t0
				a0 := dev
				a2 := ops_p
				invoke core.open_ops
				.done:
			end
			ret
		end

	new_texture:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, st @ abi.s3, pitch @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sl: bt.Slab, h: bt.Handle, bytes: u64, owned: u32, fmt: u32, mips: u32, bpp: u32), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a2 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				dev := a0
				desc := a1
				out := a2
				st = mem64[dev + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[desc + bt.TextureDesc.width]
				t1:32 = mem32[desc + bt.TextureDesc.height]
				if t0:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if t1:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a0:32 = mem32[desc + bt.TextureDesc.width]
				a1:32 = mem32[desc + bt.TextureDesc.height]
				a2:32 = mem32[desc + bt.TextureDesc.mip_levels]
				invoke core.resolve_mip_levels
				mem32[stack + frame.mips] = r0:32
				a0:32 = mem32[desc + bt.TextureDesc.format]
				mem32[stack + frame.fmt] = a0:32
				if a0:32 == bt.Format.ASTC_4X4 then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				if a0:32 == bt.Format.ASTC_4X4_SRGB then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				a0 := desc
				a1 = bt.BackendKind.INTEL
				invoke core.validate_texture
				if r0 ~= bt.Status.OK then
					goto .done
				end
				a0:32 = mem32[desc + bt.TextureDesc.format]
				invoke core.format_info
				if r0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem8[r0 + bt.FormatInfo.bytes_per_block]
				mem32[stack + frame.bpp] = t0:32
				r0:32 = mem8[r0 + bt.FormatInfo.block_width]
				r0:32 -= 1
				t0:32 = mem32[desc + bt.TextureDesc.width]
				t1:32 = mem32[desc + bt.TextureDesc.height]
				if r0:32 ~= 0 then
					t0:32 += 3
					t0:32 >>= 2
					t1:32 += 3
					t1:32 >>= 2
				end
				pitch = t0
				t0:32 = mem32[stack + frame.bpp]
				pitch *= t0
				pitch += 255
				pitch &= -256
				t0:32 = mem32[stack + frame.mips]
				if t0:32 >u 1 then
					a0:32 = mem32[stack + frame.fmt]
					a1:32 = mem32[desc + bt.TextureDesc.width]
					a2:32 = mem32[desc + bt.TextureDesc.height]
					a3 := t0
					a3 <<= 32
					a3 |= 256
					invoke core.linear_mip_total_bytes
					if r0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					mem64[stack + frame.bytes] = r0
				else
					t0 = pitch
					t0 *= t1
					mem64[stack + frame.bytes] = t0
				end

				t0 = mem64[desc + bt.TextureDesc.slab]
				if t0 ~= 0 then
					a0 = mem64[t0 + bt.Slab.gpu_va]
					mem64[stack + frame.sl + bt.Slab.gpu_va] = a0
					a0 = mem64[t0 + bt.Slab.cpu_va]
					mem64[stack + frame.sl + bt.Slab.cpu_va] = a0
					a0 = mem64[stack + frame.bytes]
					mem64[stack + frame.sl + bt.Slab.size] = a0
					t1 = 0
					mem32[stack + frame.sl + bt.Slab.handle] = t1:32
					mem32[stack + frame.owned] = t1:32
				else
					a0 := dev
					a1 = mem64[stack + frame.bytes]
					a2:32 = mem32[desc + bt.TextureDesc.mem]
					a2:32 |= bt.Mem.UPLOAD | bt.Mem.READBACK
					addr_stack @a3, frame.sl
					invoke core.alloc_slab
					if r0 ~= bt.Status.OK then
						goto .done
					end
					t1 = 1
					mem32[stack + frame.owned] = t1:32
				end

				a0 := st
				a1 = bt.ResKind.TEXTURE
				addr_stack @a2, frame.h
				invoke core.table_alloc
				if r0 ~= bt.Status.OK then
					t1:32 = mem32[stack + frame.owned]
					if t1:32 ~= 0 then
						a0 := dev
						addr_stack @a1, frame.sl
						invoke core.free_slab
					end
					r0 = bt.Status.OOM
					goto .done
				end
				a0 := st
				a1 = mem64[stack + frame.h]
				a2 = bt.ResKind.TEXTURE
				invoke core.table_get
				if r0 == 0 then
					r0 = bt.Status.IO
					goto .done
				end
				t0 = mem64[stack + frame.sl + bt.Slab.gpu_va]
				mem64[r0 + bt.ResSlot.va] = t0
				t0 = mem64[stack + frame.sl + bt.Slab.cpu_va]
				mem64[r0 + bt.ResSlot.cpu_va] = t0
				t0 = mem64[stack + frame.sl + bt.Slab.size]
				mem64[r0 + bt.ResSlot.size] = t0
				t0:32 = mem32[desc + bt.TextureDesc.width]
				mem32[r0 + bt.ResSlot.w] = t0:32
				t0:32 = mem32[desc + bt.TextureDesc.height]
				mem32[r0 + bt.ResSlot.h] = t0:32
				mem64[r0 + bt.ResSlot.aux0] = pitch
				t0:32 = mem32[stack + frame.fmt]
				t1:32 = mem32[stack + frame.owned]
				t1:32 <<= 8
				t0:32 |= t1:32
				t1:32 = mem32[stack + frame.sl + bt.Slab.handle]
				t1 <<= 32
				t0 |= t1
				mem64[r0 + bt.ResSlot.aux1] = t0

				a0 := out
				a1 = bt.Texture.SIZE
				invoke core._zero
				t0 = mem64[stack + frame.h]
				mem64[out + bt.Texture.handle] = t0
				t0 = mem64[stack + frame.sl + bt.Slab.gpu_va]
				mem64[out + bt.Texture.gpu_va] = t0
				t0 = mem64[stack + frame.sl + bt.Slab.cpu_va]
				mem64[out + bt.Texture.cpu_va] = t0
				t0:32 = mem32[desc + bt.TextureDesc.width]
				mem32[out + bt.Texture.width] = t0:32
				t0:32 = mem32[desc + bt.TextureDesc.height]
				mem32[out + bt.Texture.height] = t0:32
				mem32[out + bt.Texture.pitch] = pitch:32
				t0:32 = mem32[stack + frame.fmt]
				mem32[out + bt.Texture.format] = t0:32
				t0:32 = mem32[stack + frame.mips]
				mem32[out + bt.Texture.mip_levels] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	free_texture:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let dev @ abi.s0, tex @ abi.s1, st @ abi.s2, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(sl: bt.Slab), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				dev := a0
				tex := a1
				st = mem64[dev + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a0 := st
				a1 = mem64[tex + bt.Texture.handle]
				a2 = bt.ResKind.TEXTURE
				invoke core.table_get
				if r0 == 0 then
					r0 = bt.Status.OK
					goto .done
				end
				t0 = mem64[r0 + bt.ResSlot.aux1]
				t1 = t0
				t1 &= 0x100
				if t1 ~= 0 then
					a1 := r0
					t1 = mem64[a1 + bt.ResSlot.va]
					mem64[stack + frame.sl + bt.Slab.gpu_va] = t1
					t1 = mem64[a1 + bt.ResSlot.cpu_va]
					mem64[stack + frame.sl + bt.Slab.cpu_va] = t1
					t1 = mem64[a1 + bt.ResSlot.size]
					mem64[stack + frame.sl + bt.Slab.size] = t1
					t0 >>= 32
					mem32[stack + frame.sl + bt.Slab.handle] = t0:32
					t1 = 0
					mem32[stack + frame.sl + bt.Slab.aux] = t1:32
					a0 := dev
					addr_stack @a1, frame.sl
					invoke core.free_slab
				end
				a0 := st
				a1 = mem64[tex + bt.Texture.handle]
				a2 = bt.ResKind.TEXTURE
				invoke core.table_free
				t0 = 0
				mem64[tex + bt.Texture.handle] = t0
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	_intel_arena_bump:
		do
			let ar @ abi.arg0, sz @ abi.arg1, aln @ abi.arg2, out @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			t0 = mem64[ar + gt.GpuArena.cursor]
			t1 := aln
			t1 -= 1
			t0 += t1
			t1 = ~t1
			t0 &= t1
			t1 := t0
			t1 += sz
			aln = mem64[ar + gt.GpuArena.size]
			if t1 >u aln then
				r0 = -1
				ret
			end
			mem64[ar + gt.GpuArena.cursor] = t1
			aln = mem64[ar + gt.GpuArena.high_water]
			if t1 >u aln then
				mem64[ar + gt.GpuArena.high_water] = t1
			end
			t1 = mem64[ar + gt.GpuArena.slab_gpu_va]
			t1 += t0
			mem64[out + gt.GpuBuffer.gpu_va] = t1
			t1 = mem64[ar + gt.GpuArena.slab_cpu_va]
			t1 += t0
			mem64[out + gt.GpuBuffer.cpu_va] = t1
			mem64[out + gt.GpuBuffer.size] = sz
			r0 = 0
			ret
		end

	// _intel_lower_prog(st: arg0, prog: arg1, out_prog: arg2, out_alloc: arg3, stage: arg4) -> Status
	// Lowers ProgramKind.SHADER_IR via eu.lower_isa selecting active Gen9/Gen12/Xe/Xe2 target,
	// into a dynamically-sized vm buffer. Caller frees out_prog.code_ptr with *out_alloc.
	align 4
	_intel_lower_prog:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let st @ abi.s0, prog @ abi.s1, outp @ abi.s2, allocp @ abi.s3, stage_v @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ir: shir.ShaderIr, art: shir.ShaderArtifact, buf_p: u64, cap: u64, cnt: u64, ret_e: i64, gen: u32, eu_isa: u32, isa_id: u32, _pad0: u32), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done_ret
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done_ret
				end
				if a2 == 0 then
					r0 = bt.Status.INVALID
					goto .done_ret
				end
				if a3 == 0 then
					r0 = bt.Status.INVALID
					goto .done_ret
				end
				st := a0
				prog := a1
				outp := a2
				allocp := a3
				stage_v:32 = a4:32
				t0 = 0
				mem64[allocp] = t0
				mem64[stack + frame.buf_p] = t0
				mem64[stack + frame.cap] = t0
				// Active Intel gen -> EU ISA & bt.IsaId
				t0 = mi.IntelGen.GEN125
				mem32[stack + frame.gen] = t0:32
				t1 = mem64[st + br.BridgeState.gpu_dev_ptr]
				if t1 ~= 0 then
					t0:32 = mem32[t1 + be.GpuDevice.gen]
					if t0:32 ~= 0 then
						mem32[stack + frame.gen] = t0:32
					end
				end
				t0:32 = mem32[stack + frame.gen]
				if t0:32 <=u mi.IntelGen.GEN11 then
					movi @t1:32, eu.ISA_GEN9
					mem32[stack + frame.eu_isa] = t1:32
					t1 = bt.IsaId.INTEL_GEN9
				elseif t0:32 <=u mi.IntelGen.GEN12 then
					movi @t1:32, eu.ISA_GEN12
					mem32[stack + frame.eu_isa] = t1:32
					t1 = bt.IsaId.INTEL_GEN12
				elseif t0:32 <=u mi.IntelGen.GEN127 then
					movi @t1:32, eu.ISA_XE
					mem32[stack + frame.eu_isa] = t1:32
					t1 = bt.IsaId.INTEL_XE
				else
					movi @t1:32, eu.ISA_XE2
					mem32[stack + frame.eu_isa] = t1:32
					t1 = bt.IsaId.INTEL_XE2
				end
				mem32[stack + frame.isa_id] = t1:32
				t0 = mem64[prog + bt.Program.code_bytes]
				t0 >>= 3
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done_ret
				end
				mem64[stack + frame.cnt] = t0
				t1 = mem64[prog + bt.Program.code_ptr]
				if t1 == 0 then
					r0 = bt.Status.INVALID
					goto .done_ret
				end
				mem64[stack + frame.ir + shir.ShaderIr.ops] = t1
				mem64[stack + frame.ir + shir.ShaderIr.count] = t0
				mem64[stack + frame.ir + shir.ShaderIr.cap] = t0
				t0:32 = mem32[prog + bt.Program.local_x]
				if t0:32 == 0 then
					t0 = 1
				end
				mem32[stack + frame.ir + shir.ShaderIr.local_x] = t0:32
				t0:32 = mem32[prog + bt.Program.local_y]
				if t0:32 == 0 then
					t0 = 1
				end
				mem32[stack + frame.ir + shir.ShaderIr.local_y] = t0:32
				t0:32 = mem32[prog + bt.Program.local_z]
				if t0:32 == 0 then
					t0 = 1
				end
				mem32[stack + frame.ir + shir.ShaderIr.local_z] = t0:32
				t0:32 = mem32[prog + bt.Program.num_bufs]
				t0:32 &= 0xff
				t1:32 = stage_v:32
				t1:32 <<= 8
				t0:32 |= t1:32
				mem32[stack + frame.ir + shir.ShaderIr.num_bufs] = t0:32
				t0 = mem64[stack + frame.cnt]
				t0 <<= 8
				movi @t1, 4096
				t0 += t1
				mem64[stack + frame.cap] = t0
				.retry:
				t0 = mem64[stack + frame.cap]
				a0 := t0
				invoke vm.alloc_rw
				if r0 == 0 then
					r0 = bt.Status.OOM
					goto .done_ret
				end
				mem64[stack + frame.buf_p] = r0
				addr_stack @a0, frame.ir
				a1 = mem64[stack + frame.buf_p]
				a2 = mem64[stack + frame.cap]
				addr_stack @a3, frame.art
				t0:32 = mem32[stack + frame.eu_isa]
				a4:32 = t0:32
				invoke eu.lower_isa
				if r0 <s 0 then
					mem64[stack + frame.ret_e] = r0
					a0 = mem64[stack + frame.buf_p]
					a1 = mem64[stack + frame.cap]
					invoke vm.free
					t0 = mem64[stack + frame.ret_e]
					movi @t1, gt.GPU_ERR_OVERFLOW
					if t0 == t1 then
						t1 = mem64[stack + frame.cap]
						t1 <<= 1
						if t1 == 0 then
							r0 = bt.Status.OOM
							goto .done_ret
						end
						mem64[stack + frame.cap] = t1
						goto .retry
					end
					movi @t1, gt.GPU_ERR_UNSUPPORTED
					if t0 == t1 then
						r0 = bt.Status.UNSUPPORTED
						goto .done_ret
					end
					r0 = bt.Status.INVALID
					goto .done_ret
				end
				a0 := outp
				a1 = bt.Program.SIZE
				invoke core._zero
				t0 = bt.ProgramKind.NATIVE
				mem32[outp + bt.Program.kind] = t0:32
				t0:32 = mem32[stack + frame.isa_id]
				mem32[outp + bt.Program.isa_id] = t0:32
				t0 = mem64[stack + frame.buf_p]
				mem64[outp + bt.Program.code_ptr] = t0
				t0 = mem64[stack + frame.art + shir.ShaderArtifact.code_bytes]
				mem64[outp + bt.Program.code_bytes] = t0
				t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.instr_units]
				mem32[outp + bt.Program.instr_units] = t0:32
				t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.full_regs]
				mem32[outp + bt.Program.full_regs] = t0:32
				t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.const_vec4s]
				mem32[outp + bt.Program.const_vec4s] = t0:32
				t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.buf_cbase]
				mem32[outp + bt.Program.buf_cbase] = t0:32
				t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.user_cbase]
				mem32[outp + bt.Program.user_cbase] = t0:32
				t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.flags]
				mem32[outp + bt.Program.branchstack] = t0:32
				t0:32 = mem32[stack + frame.ir + shir.ShaderIr.local_x]
				mem32[outp + bt.Program.local_x] = t0:32
				t0:32 = mem32[stack + frame.ir + shir.ShaderIr.local_y]
				mem32[outp + bt.Program.local_y] = t0:32
				t0:32 = mem32[stack + frame.ir + shir.ShaderIr.local_z]
				mem32[outp + bt.Program.local_z] = t0:32
				t0:32 = mem32[stack + frame.ir + shir.ShaderIr.num_bufs]
				t0:32 &= 0xff
				mem32[outp + bt.Program.num_bufs] = t0:32
				t0 = mem64[stack + frame.cap]
				mem64[allocp] = t0
				r0 = bt.Status.OK
				.done_ret:
			end
			ret
		end

	// new_compute(dev: arg0, desc: arg1, out_handle: arg2) -> Status
	align 4
	new_compute:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, st @ abi.s3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cdesc: bt.ComputeDesc, nat_prog: bt.Program, nat_alloc: u64, ret_code: i64, gen: u32, pri: u32, sec: u32, _pad1: u32, rprog: u64), align 16
				t0 = 0
				mem64[stack + frame.nat_alloc] = t0
				mem64[stack + frame.ret_code] = t0
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a2 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				dev := a0
				desc := a1
				out := a2
				st = mem64[dev + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 = mi.IntelGen.GEN125
				mem32[stack + frame.gen] = t0:32
				t1 = mem64[st + br.BridgeState.gpu_dev_ptr]
				if t1 ~= 0 then
					t0:32 = mem32[t1 + be.GpuDevice.gen]
					if t0:32 ~= 0 then
						mem32[stack + frame.gen] = t0:32
					end
				end
				t0:32 = mem32[stack + frame.gen]
				if t0:32 <=u mi.IntelGen.GEN11 then
					t1 = bt.IsaId.INTEL_GEN9
					mem32[stack + frame.pri] = t1:32
					t1 = bt.IsaId.INTEL_GEN12
				elseif t0:32 <=u mi.IntelGen.GEN12 then
					t1 = bt.IsaId.INTEL_GEN12
					mem32[stack + frame.pri] = t1:32
					t1 = bt.IsaId.INTEL_XE
				elseif t0:32 <=u mi.IntelGen.GEN127 then
					t1 = bt.IsaId.INTEL_XE
					mem32[stack + frame.pri] = t1:32
					t1 = bt.IsaId.INTEL_GEN12
				else
					t1 = bt.IsaId.INTEL_XE2
					mem32[stack + frame.pri] = t1:32
					t1 = bt.IsaId.INTEL_XE
				end
				mem32[stack + frame.sec] = t1:32
				// Resolve bundle -> active ISA, else explicit IsaId.SHADER_IR fallback
				a0 := desc
				a1:32 = mem32[stack + frame.pri]
				a2:32 = mem32[stack + frame.sec]
				invoke core.resolve_program
				if r0 == 0 then
					a0 := desc
					a1 = bt.IsaId.SHADER_IR
					a2 = 0
					invoke core.resolve_program
				end
				if r0 == 0 then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				mem64[stack + frame.rprog] = r0
				// Copy ComputeDesc into local so resolved/lowered Program can be substituted
				addr_stack @a0, frame.cdesc
				a1 := desc
				a2 = bt.ComputeDesc.SIZE
				invoke core._copy
				t0 = mem64[stack + frame.rprog]
				t0:32 = mem32[t0 + bt.Program.kind]
				if t0:32 == bt.ProgramKind.SHADER_IR then
					a0 := st
					a1 = mem64[stack + frame.rprog]
					addr_stack @a2, frame.nat_prog
					addr_stack @a3, frame.nat_alloc
					a4 = shir.SH_STAGE_COMPUTE
					invoke _intel_lower_prog
					if r0 ~= bt.Status.OK then
						goto .done
					end
					addr_stack @a0, frame.cdesc
					addr_stack @a1, frame.nat_prog
					a2 = bt.Program.SIZE
					invoke core._copy
				else
					addr_stack @a0, frame.cdesc
					a1 = mem64[stack + frame.rprog]
					a2 = bt.Program.SIZE
					invoke core._copy
				end
				a0 := dev
				addr_stack @a1, frame.cdesc
				a2 := out
				invoke br.new_compute
				.done:
				mem64[stack + frame.ret_code] = r0
				t0 = mem64[stack + frame.nat_alloc]
				if t0 ~= 0 then
					a0 = mem64[stack + frame.nat_prog + bt.Program.code_ptr]
					a1 := t0
					invoke vm.free
				end
				r0 = mem64[stack + frame.ret_code]
			end
			ret
		end

	new_gfx:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, st @ abi.s3, gp @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(vbuf: gt.GpuBuffer, fbuf: gt.GpuBuffer, h: bt.Handle, vs_p: u64, fs_p: u64, vs_nat: bt.Program, fs_nat: bt.Program, vs_alloc: u64, fs_alloc: u64, pri: u32, sec: u32, gen: u32, _pad0: u32, ret_code: i64, rprog: u64), align 16
				t0 = 0
				mem64[stack + frame.vs_alloc] = t0
				mem64[stack + frame.fs_alloc] = t0
				mem64[stack + frame.ret_code] = t0
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a2 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[a1 + bt.GfxDesc.topology]
				if t0:32 >u bt.Topology.POINTS then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				t0:32 = mem32[a1 + bt.GfxDesc.flags]
				movi @t1:32, bt.GfxFlags.VRS_2X2 | bt.GFX_COLOR_MASK_BITS | bt.GFX_BLEND_BITS | bt.GFX_EQUATION_BITS | bt.GFX_FLAG_CUSTOM_BLEND | bt.GFX_FLAG_LOGIC
				t0:32 &= t1:32
				if t0:32 ~= 0 then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				dev := a0
				desc := a1
				out := a2
				st = mem64[dev + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[st + br.BridgeState.pipe_next]
				t1:32 = mem32[st + br.BridgeState.pipe_cap]
				if t0:32 >=u t1:32 then
					r0 = bt.Status.OOM
					goto .done
				end
				movi @t1, gt.GpuPipeline.SIZE
				gp = t0
				gp *= t1
				t1 = mem64[st + br.BridgeState.pipes_ptr]
				gp += t1
				// Select active Gen9/Gen12/Xe/Xe2 native ISA
				t0 = mi.IntelGen.GEN125
				mem32[stack + frame.gen] = t0:32
				t1 = mem64[st + br.BridgeState.gpu_dev_ptr]
				if t1 ~= 0 then
					t0:32 = mem32[t1 + be.GpuDevice.gen]
					if t0:32 ~= 0 then
						mem32[stack + frame.gen] = t0:32
					end
				end
				t0:32 = mem32[stack + frame.gen]
				if t0:32 <=u mi.IntelGen.GEN11 then
					t1 = bt.IsaId.INTEL_GEN9
					mem32[stack + frame.pri] = t1:32
					t1 = bt.IsaId.INTEL_GEN12
				elseif t0:32 <=u mi.IntelGen.GEN12 then
					t1 = bt.IsaId.INTEL_GEN12
					mem32[stack + frame.pri] = t1:32
					t1 = bt.IsaId.INTEL_XE
				elseif t0:32 <=u mi.IntelGen.GEN127 then
					t1 = bt.IsaId.INTEL_XE
					mem32[stack + frame.pri] = t1:32
					t1 = bt.IsaId.INTEL_GEN12
				else
					t1 = bt.IsaId.INTEL_XE2
					mem32[stack + frame.pri] = t1:32
					t1 = bt.IsaId.INTEL_XE
				end
				mem32[stack + frame.sec] = t1:32

				// Resolve VS program (active ISA -> explicit IsaId.SHADER_IR fallback)
				a0 = desc
				a0 += bt.GfxDesc.vs
				a1:32 = mem32[stack + frame.pri]
				a2:32 = mem32[stack + frame.sec]
				invoke core.resolve_program
				if r0 == 0 then
					a0 = desc
					a0 += bt.GfxDesc.vs
					a1 = bt.IsaId.SHADER_IR
					a2 = 0
					invoke core.resolve_program
				end
				if r0 == 0 then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				mem64[stack + frame.vs_p] = r0
				t0:32 = mem32[r0 + bt.Program.kind]
				if t0:32 == bt.ProgramKind.SHADER_IR then
					a0 := st
					a1 = mem64[stack + frame.vs_p]
					addr_stack @a2, frame.vs_nat
					addr_stack @a3, frame.vs_alloc
					a4 = shir.SH_STAGE_VERTEX
					invoke _intel_lower_prog
					if r0 ~= bt.Status.OK then
						goto .done
					end
					addr_stack @t0, frame.vs_nat
					mem64[stack + frame.vs_p] = t0
				end
				t0 = mem64[stack + frame.vs_p]
				t1 = mem64[t0 + bt.Program.code_ptr]
				if t1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t1 = mem64[t0 + bt.Program.code_bytes]
				if t1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end

				// Upload VS into shader_arena (64B aligned)
				a0 = st
				a0 += br.BridgeState.shader_arena
				a1 := t1
				a2 = 64
				addr_stack @a3, frame.vbuf
				invoke _intel_arena_bump
				if r0 ~= 0 then
					r0 = bt.Status.OOM
					goto .done
				end
				t0 = mem64[stack + frame.vs_p]
				a0 = mem64[stack + frame.vbuf + gt.GpuBuffer.cpu_va]
				a1 = mem64[t0 + bt.Program.code_ptr]
				a2 = mem64[t0 + bt.Program.code_bytes]
				invoke core._copy

				// Resolve & upload optional FS
				t0 = 0
				mem64[stack + frame.fbuf + gt.GpuBuffer.gpu_va] = t0
				mem64[stack + frame.fs_p] = t0
				a0 = desc
				a0 += bt.GfxDesc.fs
				a1:32 = mem32[stack + frame.pri]
				a2:32 = mem32[stack + frame.sec]
				invoke core.resolve_program
				if r0 == 0 then
					a0 = desc
					a0 += bt.GfxDesc.fs
					a1 = bt.IsaId.SHADER_IR
					a2 = 0
					invoke core.resolve_program
				end
				if r0 ~= 0 then
					mem64[stack + frame.rprog] = r0
					t0 = mem64[stack + frame.rprog]
					t0:32 = mem32[t0 + bt.Program.kind]
					if t0:32 == bt.ProgramKind.SHADER_IR then
						a0 := st
						a1 = mem64[stack + frame.rprog]
						addr_stack @a2, frame.fs_nat
						addr_stack @a3, frame.fs_alloc
						a4 = shir.SH_STAGE_FRAGMENT
						invoke _intel_lower_prog
						if r0 ~= bt.Status.OK then
							goto .done
						end
						addr_stack @t0, frame.fs_nat
						mem64[stack + frame.fs_p] = t0
					else
						t0 = mem64[stack + frame.rprog]
						t1 = mem64[t0 + bt.Program.code_ptr]
						if t1 ~= 0 then
							t1 = mem64[t0 + bt.Program.code_bytes]
							if t1 ~= 0 then
								mem64[stack + frame.fs_p] = t0
							end
						end
					end
					t0 = mem64[stack + frame.fs_p]
					if t0 ~= 0 then
						t1 = mem64[t0 + bt.Program.code_ptr]
						if t1 ~= 0 then
							t1 = mem64[t0 + bt.Program.code_bytes]
							if t1 ~= 0 then
								a0 = st
								a0 += br.BridgeState.shader_arena
								a1 := t1
								a2 = 64
								addr_stack @a3, frame.fbuf
								invoke _intel_arena_bump
								if r0 ~= 0 then
									r0 = bt.Status.OOM
									goto .done
								end
								t0 = mem64[stack + frame.fs_p]
								a0 = mem64[stack + frame.fbuf + gt.GpuBuffer.cpu_va]
								a1 = mem64[t0 + bt.Program.code_ptr]
								a2 = mem64[t0 + bt.Program.code_bytes]
								invoke core._copy
							end
						end
					end
				end

				// Populate IntelGfxPipe inside gp[0..79]
				a0 := gp
				a1 = IntelGfxPipe.SIZE
				invoke core._zero
				t0 = mem64[stack + frame.vbuf + gt.GpuBuffer.gpu_va]
				mem64[gp + IntelGfxPipe.vs_gpu_va] = t0
				t0 = mem64[stack + frame.fbuf + gt.GpuBuffer.gpu_va]
				mem64[gp + IntelGfxPipe.fs_gpu_va] = t0
				t0 = mem64[stack + frame.vs_p]
				t1 = mem64[t0 + bt.Program.code_bytes]
				mem32[gp + IntelGfxPipe.vs_bytes] = t1:32
				t0 = mem64[stack + frame.fs_p]
				if t0 ~= 0 then
					t1 = mem64[t0 + bt.Program.code_bytes]
					mem32[gp + IntelGfxPipe.fs_bytes] = t1:32
				end
				t0:32 = mem32[desc + bt.GfxDesc.vb_stride]
				if t0:32 == 0 then
					t0 = 32
				end
				mem32[gp + IntelGfxPipe.vb_stride] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.cull]
				mem32[gp + IntelGfxPipe.cull_mode] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.topology]
				mem32[gp + IntelGfxPipe.topology] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.color_fmt + 0]
				mem32[gp + IntelGfxPipe.color_fmt] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.depth_fmt]
				mem32[gp + IntelGfxPipe.depth_fmt] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.blend]
				mem32[gp + IntelGfxPipe.blend] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.depth_cmp]
				mem32[gp + IntelGfxPipe.depth_cmp] = t0:32

				// Resolve DepthWrite.AUTO rule
				t0:32 = mem32[desc + bt.GfxDesc.depth_write]
				if t0:32 == bt.DepthWrite.AUTO then
					t0:32 = mem32[desc + bt.GfxDesc.depth_fmt]
					t1:32 = mem32[desc + bt.GfxDesc.flags]
					t1:32 &= bt.GfxFlags.DEPTH_NO_WRITE
					if t0:32 ~= bt.Format.NONE then
						if t1:32 == 0 then
							t0 = 1
						else
							t0 = 0
						end
					else
						t0 = 0
					end
				elseif t0:32 == bt.DepthWrite.ON then
					t0 = 1
				else
					t0 = 0
				end
				mem32[gp + IntelGfxPipe.depth_write] = t0:32

				a0 := st
				a1 = bt.ResKind.PIPELINE
				addr_stack @a2, frame.h
				invoke core.table_alloc
				if r0 ~= bt.Status.OK then
					goto .done
				end
				a0 := st
				a1 = mem64[stack + frame.h]
				a2 = bt.ResKind.PIPELINE
				invoke core.table_get
				if r0 == 0 then
					r0 = bt.Status.IO
					goto .done
				end
				mem64[r0 + bt.ResSlot.aux0] = gp
				movi @t0, GFX_TAG
				mem64[r0 + bt.ResSlot.aux1] = t0
				t0:32 = mem32[st + br.BridgeState.pipe_next]
				t0:32 += 1
				mem32[st + br.BridgeState.pipe_next] = t0:32
				t0 = mem64[stack + frame.h]
				mem64[out] = t0
				r0 = bt.Status.OK
				.done:
				mem64[stack + frame.ret_code] = r0
				t0 = mem64[stack + frame.vs_alloc]
				if t0 ~= 0 then
					a0 = mem64[stack + frame.vs_nat + bt.Program.code_ptr]
					a1 := t0
					invoke vm.free
				end
				t0 = mem64[stack + frame.fs_alloc]
				if t0 ~= 0 then
					a0 = mem64[stack + frame.fs_nat + bt.Program.code_ptr]
					a1 := t0
					invoke vm.free
				end
				r0 = mem64[stack + frame.ret_code]
			end
			ret
		end

	constants:
		do
			let cmd @ abi.arg0, stages @ abi.arg1, data @ abi.arg2, bytes @ abi.arg3
			let t0 @ abi.t0, r0 @ abi.ret0
			if cmd == 0 then
				r0 = bt.Status.INVALID
				ret
			end
			t0 = mem64[cmd + bt.Cmd.ops]
			if t0 == 0 then
				r0 = bt.Status.INVALID
				ret
			end
			t0 += 256
			mem64[t0 + IntelPassState.consts_ptr] = data
			mem32[t0 + IntelPassState.consts_bytes] = bytes:32
			mem32[t0 + IntelPassState.consts_stages] = stages:32
			r0 = bt.Status.OK
			ret
		end

	viewport:
		do
			let cmd @ abi.arg0, vp @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			if cmd == 0 then
				r0 = bt.Status.INVALID
				ret
			end
			if vp == 0 then
				r0 = bt.Status.INVALID
				ret
			end
			t0 = mem64[cmd + bt.Cmd.ops]
			if t0 == 0 then
				r0 = bt.Status.INVALID
				ret
			end
			t0 += 256
			t1 = mem64[vp + 0]
			mem64[t0 + IntelPassState.vp + 0] = t1
			t1 = mem64[vp + 8]
			mem64[t0 + IntelPassState.vp + 8] = t1
			r0 = bt.Status.OK
			ret
		end

	scissor:
		do
			let cmd @ abi.arg0, sc @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			if cmd == 0 then
				r0 = bt.Status.INVALID
				ret
			end
			if sc == 0 then
				r0 = bt.Status.INVALID
				ret
			end
			t0 = mem64[cmd + bt.Cmd.ops]
			if t0 == 0 then
				r0 = bt.Status.INVALID
				ret
			end
			t0 += 256
			t1 = mem64[sc + 0]
			mem64[t0 + IntelPassState.sc + 0] = t1
			t1 = mem64[sc + 8]
			mem64[t0 + IntelPassState.sc + 8] = t1
			r0 = bt.Status.OK
			ret
		end

	begin_pass:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let cmd @ abi.s0, pass @ abi.s1, st @ abi.s2, ps @ abi.s3, sl @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stream: icmd.BatchStream), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				pass := a1
				t0:32 = mem32[pass + bt.Pass.flags]
				t0:32 &= bt.PASS_FLAG_MRT8
				if t0:32 ~= 0 then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				t0:32 = mem32[pass + bt.Pass.color_count]
				if t0:32 >u 4 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 = mem64[cmd + bt.Cmd.dev]
				st = mem64[t0 + bt.Device.state]
				ps = mem64[cmd + bt.Cmd.ops]
				ps += 256
				t0:32 = mem32[ps + IntelPassState.in_pass]
				if t0:32 ~= 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 = 0
				mem64[ps + IntelPassState.color_gpu_va] = t0
				mem64[ps + IntelPassState.color_cpu_va] = t0
				mem64[ps + IntelPassState.depth_gpu_va] = t0
				mem64[ps + IntelPassState.depth_cpu_va] = t0
				mem64[ps + IntelPassState.last_pipe] = t0
				mem32[ps + IntelPassState.has_color] = t0:32
				mem32[ps + IntelPassState.has_depth] = t0:32
				mem32[ps + IntelPassState.draw_count] = t0:32

				// Resolve optional color attachment 0
				t0:32 = mem32[pass + bt.Pass.color_count]
				if t0:32 >=u 1 then
					a0 := st
					a1 = mem64[pass + bt.Pass.color + bt.Attach.tex]
					a2 = bt.ResKind.TEXTURE
					invoke core.table_get
					if r0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					sl := r0
					t0 = mem64[sl + bt.ResSlot.va]
					mem64[ps + IntelPassState.color_gpu_va] = t0
					t0 = mem64[sl + bt.ResSlot.cpu_va]
					mem64[ps + IntelPassState.color_cpu_va] = t0
					t0:32 = mem32[sl + bt.ResSlot.w]
					mem32[ps + IntelPassState.width] = t0:32
					t0:32 = mem32[sl + bt.ResSlot.h]
					mem32[ps + IntelPassState.height] = t0:32
					t0 = mem64[sl + bt.ResSlot.aux0]
					mem32[ps + IntelPassState.color_pitch] = t0:32
					t0 = mem64[sl + bt.ResSlot.aux1]
					t0:32 &= 0xff
					mem32[ps + IntelPassState.color_fmt] = t0:32
					t1 = 1
					mem32[ps + IntelPassState.has_color] = t1:32

					a0:32 = t0:32
					a1 = pass
					a1 += bt.Pass.color
					invoke core.pack_clear_color
					mem32[ps + IntelPassState.clear_color] = r0:32

					t0:32 = mem32[pass + bt.Pass.color + bt.Attach.load]
					if t0:32 == bt.LOAD_CLEAR then
						a0 = mem64[sl + bt.ResSlot.cpu_va]
						if a0 ~= 0 then
							a1 = mem64[sl + bt.ResSlot.size]
							a1 &= -4
							a1 += a0
							t1:32 = mem32[ps + IntelPassState.clear_color]
							while a0 <u a1 do
								mem32[a0] = t1:32
								a0 += 4
							end
						end
					end
				end

				// Resolve optional depth attachment
				a1 = mem64[pass + bt.Pass.depth_tex]
				if a1 ~= 0 then
					a0 := st
					a2 = bt.ResKind.TEXTURE
					invoke core.table_get
					if r0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					sl := r0
					t0 = mem64[sl + bt.ResSlot.va]
					mem64[ps + IntelPassState.depth_gpu_va] = t0
					t0 = mem64[sl + bt.ResSlot.cpu_va]
					mem64[ps + IntelPassState.depth_cpu_va] = t0
					t1:32 = mem32[ps + IntelPassState.has_color]
					if t1:32 == 0 then
						t0:32 = mem32[sl + bt.ResSlot.w]
						mem32[ps + IntelPassState.width] = t0:32
						t0:32 = mem32[sl + bt.ResSlot.h]
						mem32[ps + IntelPassState.height] = t0:32
					end
					t0 = mem64[sl + bt.ResSlot.aux0]
					mem32[ps + IntelPassState.depth_pitch] = t0:32
					t1 = 1
					mem32[ps + IntelPassState.has_depth] = t1:32

					t0:32 = mem32[pass + bt.Pass.depth_load]
					if t0:32 == bt.LOAD_CLEAR then
						a0 = mem64[sl + bt.ResSlot.cpu_va]
						if a0 ~= 0 then
							a1 = mem64[sl + bt.ResSlot.size]
							a1 &= -4
							a1 += a0
							t1:32 = mem32[pass + bt.Pass.clear_depth]
							while a0 <u a1 do
								mem32[a0] = t1:32
								a0 += 4
							end
						end
					end
				end

				// Emit PIPELINE_SELECT(3D) + optional 3DSTATE_DEPTH_BUFFER
				t0 = mem64[cmd + bt.Cmd.ib_cpu_va]
				mem64[stack + frame.stream + icmd.BatchStream.base] = t0
				t0 = mem64[cmd + bt.Cmd.cursor]
				t0 >>= 2
				mem64[stack + frame.stream + icmd.BatchStream.dwords] = t0
				t0 = mem64[cmd + bt.Cmd.ib_cap]
				t0 >>= 2
				mem64[stack + frame.stream + icmd.BatchStream.cap] = t0

				addr_stack @a0, frame.stream
				invoke igfx.emit_pipeline_3d
				if r0 ~= 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end

				t0:32 = mem32[ps + IntelPassState.has_depth]
				if t0:32 ~= 0 then
					t1 = mem64[st + br.BridgeState.gpu_dev_ptr]
					a4:32 = mem32[t1 + be.GpuDevice.gen]
					if a4:32 == 0 then
						a4 = mi.IntelGen.GEN125
					end
					a5:32 = mem32[t1 + be.GpuDevice.mocs_wb]
					addr_stack @a0, frame.stream
					a1 = mem64[ps + IntelPassState.depth_gpu_va]
					a2:32 = mem32[ps + IntelPassState.width]
					a3:32 = mem32[ps + IntelPassState.height]
					invoke igfx.emit_depth_buffer_gen
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
				end

				t0 = mem64[stack + frame.stream + icmd.BatchStream.dwords]
				t0 <<= 2
				mem64[cmd + bt.Cmd.cursor] = t0
				t0 = 1
				mem32[ps + IntelPassState.in_pass] = t0:32
				t0:32 = mem32[cmd + bt.Cmd.flags]
				t0:32 |= bt.CMD_FLAG_HAS_GFX
				mem32[cmd + bt.Cmd.flags] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	draw:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let cmd @ abi.s0, dr @ abi.s1, ps @ abi.s2, gp @ abi.s3, st @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stream: icmd.BatchStream, vb: igfx.VertexBufferDesc, dd: igfx.DrawDesc), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				dr := a1
				ps = mem64[cmd + bt.Cmd.ops]
				ps += 256
				t0:32 = mem32[ps + IntelPassState.in_pass]
				if t0:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[dr + bt.Draw.count]
				if t0:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[dr + bt.Draw.idx_type]
				if t0:32 == bt.IndexType.U8 then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				if t0:32 >u bt.IndexType.U8 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 = mem64[cmd + bt.Cmd.dev]
				st = mem64[t0 + bt.Device.state]
				t0 = mem64[dr + bt.Draw.pipeline]
				if t0 ~= 0 then
					mem64[cmd + bt.Cmd.cur_pipe] = t0
				end
				a0 := st
				a1 = mem64[cmd + bt.Cmd.cur_pipe]
				a2 = bt.ResKind.PIPELINE
				invoke core.table_get
				if r0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 = mem64[r0 + bt.ResSlot.aux1]
				movi @t1, GFX_TAG
				if t0 ~= t1 then
					r0 = bt.Status.INVALID
					goto .done
				end
				gp = mem64[r0 + bt.ResSlot.aux0]

				t0 = mem64[cmd + bt.Cmd.ib_cpu_va]
				mem64[stack + frame.stream + icmd.BatchStream.base] = t0
				t0 = mem64[cmd + bt.Cmd.cursor]
				t0 >>= 2
				mem64[stack + frame.stream + icmd.BatchStream.dwords] = t0
				t0 = mem64[cmd + bt.Cmd.ib_cap]
				t0 >>= 2
				mem64[stack + frame.stream + icmd.BatchStream.cap] = t0

				// Emit shader state on first draw or pipeline switch
				t0 = mem64[ps + IntelPassState.last_pipe]
				if t0 ~= gp then
					t1 = mem64[st + br.BridgeState.gpu_dev_ptr]
					a4:32 = mem32[t1 + be.GpuDevice.gen]
					if a4:32 == 0 then
						a4 = mi.IntelGen.GEN125
					end
					addr_stack @a0, frame.stream
					a1 = mem64[gp + IntelGfxPipe.vs_gpu_va]
					a2 = mem64[gp + IntelGfxPipe.fs_gpu_va]
					a3:32 = mem32[gp + IntelGfxPipe.cull_mode]
					invoke igfx.emit_shader_state_gen
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
				end

				// Emit vertex buffer binding if vb_va != 0
				t0 = mem64[dr + bt.Draw.vb_va]
				if t0 ~= 0 then
					mem64[stack + frame.vb + igfx.VertexBufferDesc.gpu_va] = t0
					t0:32 = mem32[dr + bt.Draw.vb_stride]
					if t0:32 == 0 then
						t0:32 = mem32[gp + IntelGfxPipe.vb_stride]
					end
					mem32[stack + frame.vb + igfx.VertexBufferDesc.stride] = t0:32
					t1:32 = mem32[dr + bt.Draw.count]
					t0 *= t1
					if t0 <u 64 then
						t0 = 64
					end
					mem32[stack + frame.vb + igfx.VertexBufferDesc.size_bytes] = t0:32
					t0 = 0
					mem32[stack + frame.vb + igfx.VertexBufferDesc.slot] = t0:32
					mem32[stack + frame.vb + igfx.VertexBufferDesc._pad0] = t0:32
					addr_stack @a0, frame.stream
					addr_stack @a1, frame.vb
					invoke igfx.emit_vertex_buffer
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
				end

				// Optional index buffer binding
				t0 = mem64[dr + bt.Draw.ib_va]
				t1:32 = mem32[dr + bt.Draw.idx_type]
				if t0 ~= 0 then
					if t1:32 ~= bt.IndexType.NONE then
						a2:32 = mem32[dr + bt.Draw.count]
						a3:32 = mem32[dr + bt.Draw.first_index]
						a2 += a3
						if t1:32 == bt.IndexType.U16 then
							a2 <<= 1
							a3 = gt.GPU_IDX_U16
						else
							a2 <<= 2
							a3 = gt.GPU_IDX_U32
						end
						a0 := a2
						a0 >>= 32
						if a0 ~= 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end
						addr_stack @a0, frame.stream
						a1 := t0
						invoke igfx.emit_index_buffer
						if r0 ~= 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end
					end
				end

				// Emit 3DPRIMITIVE
				t0:32 = mem32[gp + IntelGfxPipe.topology]
				t1 = mi.PrimTopology.TRILIST
				if t0:32 == bt.Topology.TRI_STRIP then
					t1 = mi.PrimTopology.TRISTRIP
				elseif t0:32 == bt.Topology.LINES then
					t1 = mi.PrimTopology.LINELIST
				elseif t0:32 == bt.Topology.POINTS then
					t1 = mi.PrimTopology.POINTLIST
				end
				mem32[stack + frame.dd + igfx.DrawDesc.topology] = t1:32
				t0:32 = mem32[dr + bt.Draw.count]
				mem32[stack + frame.dd + igfx.DrawDesc.vertex_count] = t0:32
				t0:32 = mem32[dr + bt.Draw.instances]
				if t0:32 == 0 then
					t0 = 1
				end
				mem32[stack + frame.dd + igfx.DrawDesc.instance_count] = t0:32
				t0:32 = mem32[dr + bt.Draw.first_instance]
				mem32[stack + frame.dd + igfx.DrawDesc.start_instance] = t0:32
				t0 = mem64[dr + bt.Draw.ib_va]
				t1:32 = mem32[dr + bt.Draw.idx_type]
				a0 = 0
				if t0 ~= 0 then
					if t1:32 ~= bt.IndexType.NONE then
						a0 = 1
					end
				end
				mem32[stack + frame.dd + igfx.DrawDesc.indexed] = a0:32
				if a0 ~= 0 then
					t0:32 = mem32[dr + bt.Draw.first_index]
				else
					t0:32 = mem32[dr + bt.Draw.first_vertex]
				end
				mem32[stack + frame.dd + igfx.DrawDesc.start_vertex] = t0:32
				t0:32 = mem32[dr + bt.Draw.vertex_offset]
				mem32[stack + frame.dd + igfx.DrawDesc.base_vertex] = t0:32
				t0 = 0
				mem32[stack + frame.dd + igfx.DrawDesc._pad0] = t0:32

				addr_stack @a0, frame.stream
				addr_stack @a1, frame.dd
				invoke igfx.emit_primitive
				if r0 ~= 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end

				t0 = mem64[stack + frame.stream + icmd.BatchStream.dwords]
				t0 <<= 2
				mem64[cmd + bt.Cmd.cursor] = t0
				mem64[ps + IntelPassState.last_pipe] = gp
				t0:32 = mem32[ps + IntelPassState.draw_count]
				t0:32 += 1
				mem32[ps + IntelPassState.draw_count] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	end_pass:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let cmd @ abi.s0, ps @ abi.s1, st @ abi.s2, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(stream: icmd.BatchStream), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				ps = mem64[cmd + bt.Cmd.ops]
				ps += 256
				t0:32 = mem32[ps + IntelPassState.in_pass]
				if t0:32 == 0 then
					r0 = bt.Status.OK
					goto .done
				end
				t0:32 = mem32[ps + IntelPassState.draw_count]
				if t0:32 ~= 0 then
					t0 = mem64[cmd + bt.Cmd.dev]
					st = mem64[t0 + bt.Device.state]
					t0 = mem64[cmd + bt.Cmd.ib_cpu_va]
					mem64[stack + frame.stream + icmd.BatchStream.base] = t0
					t0 = mem64[cmd + bt.Cmd.cursor]
					t0 >>= 2
					mem64[stack + frame.stream + icmd.BatchStream.dwords] = t0
					t0 = mem64[cmd + bt.Cmd.ib_cap]
					t0 >>= 2
					mem64[stack + frame.stream + icmd.BatchStream.cap] = t0
					t0 = mem64[st + br.BridgeState.gpu_dev_ptr]
					a5:32 = mem32[t0 + be.GpuDevice.gen]
					if a5:32 == 0 then
						a5 = mi.IntelGen.GEN125
					end
					addr_stack @a0, frame.stream
					movi @a1, mi.PC_GFX_FLUSH_FLAGS
					a2 = 0
					a3 = 0
					a4 = 0
					invoke icmd.emit_pipe_control_gen
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					t0 = mem64[stack + frame.stream + icmd.BatchStream.dwords]
					t0 <<= 2
					mem64[cmd + bt.Cmd.cursor] = t0
				end
				t0 = 0
				mem32[ps + IntelPassState.in_pass] = t0:32
				mem32[ps + IntelPassState.draw_count] = t0:32
				mem64[ps + IntelPassState.last_pipe] = t0
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	copy:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[a1 + bt.Copy.kind]
				if t0:32 == bt.CopyKind.FILL_U32 then
					invoke br._fill_u32
					goto .done
				else
					a0 = mem64[a1 + bt.Copy.dst_va]
					a2 = mem64[a1 + bt.Copy.bytes]
					a1 = mem64[a1 + bt.Copy.src_va]
					if a0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					if a1 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					if a2 >u 0 then
						invoke core._copy
					end
				end
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

else

	fill_cfg:
		do
			let r0 @ abi.ret0
			r0 = bt.Status.UNSUPPORTED
			ret
		end

	open_device:
		do
			let r0 @ abi.ret0
			r0 = bt.Status.UNSUPPORTED
			ret
		end

end

end

region core, exec, align=16
if_abi linux
	emit_once br.core
	emit_once vm.text
	emit_once eu.text
	emit icmd.text
	emit ics.text
	emit igfx.text
	emit be.core
	emit be.compute
	emit be.gfx
end
	emit text
end
