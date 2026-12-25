// std/bifrost/drivers/nvidia.asm — Layer 2: Raw NVIDIA SM30..SM89 (Nouveau DRM VM_BIND + EXEC) 3D + Compute Bifrost Driver
// Targets: Linux `sysv_x64` & `aapcs64` (clean 0-byte-import stub on non-Linux ABIs).
// Reuses std/bifrost/drivers/gpu_ops.asm over std/gpu/backend/nvidia_drm.asm + std/gpu/nvidia/gfx.asm.

module_version 1, 0, 0

import "std/gpu/types.asm" as gt
import "std/gpu/shader_ir.asm" as shir
import "std/bifrost/types.asm" as bt
import "features.asm" as features
import "std/bifrost/core.asm" as core
import "gpu_ops.asm" as br
import "std/bifrost/drivers/profiles.asm" as prof

if_abi linux
	import "std/gpu/nvidia/regs.asm" as nvr
	import "std/gpu/nvidia/cmd.asm" as nvcmd
	import "std/gpu/nvidia/compute.asm" as nvcs
	import "std/gpu/nvidia/gfx.asm" as nvgfx
	import "std/gpu/nvidia/sass.asm" as sass
	import "std/gpu/nvidia/sass64.asm" as sass64
	import "std/gpu/backend/nvidia_drm.asm" as be
	import "std/os/vm.asm" as vm
end

NV_GFX_TAG = 0x4e564447

// NVIDIA 3D Graphics Pipeline Record (80 bytes; stored inside gt.GpuPipeline[128] slot)
struct NvGfxPipe, layout=c
	vs_gpu_va:   u64 // +0
	fs_gpu_va:   u64 // +8
	vs_regs:     u32 // +16
	fs_regs:     u32 // +20
	vb_stride:   u32 // +24
	cull_mode:   u32 // +28
	topology:    u32 // +32
	color_fmt0:  u32 // +36
	color_fmt1:  u32 // +40
	depth_fmt:   u32 // +44
	depth_write: u32 // +48
	blend:       u32 // +52
	depth_cmp:   u32 // +56
	_pad0:       u32 // +60
	_pad1:       u64[2] // +64..79
end
assert NvGfxPipe.SIZE == 80

// Active Render Pass State (128 bytes; carved at ops_p + bt.DriverOps.SIZE per device — 100% reentrant)
struct NvPassState, layout=c
	color0_va:     u64 // +0
	color1_va:     u64 // +8
	depth_va:      u64 // +16
	last_pipe:     u64 // +24
	consts_ptr:    u64 // +32
	width:         u32 // +40
	height:        u32 // +44
	color0_fmt:    u32 // +48
	color1_fmt:    u32 // +52
	has_color0:    u32 // +56
	has_color1:    u32 // +60
	has_depth:     u32 // +64
	in_pass:       u32 // +68
	draw_count:    u32 // +72
	consts_bytes:  u32 // +76
	consts_stages: u32 // +80
	clear_color:   u32 // +84
	vp:            bt.Viewport // +88..103
	sc:            bt.Rect // +104..119
	_pad0:         u64 // +120..127
end
assert NvPassState.SIZE == 128

// hydro: function fill_cfg(out_cfg: *br.BridgeCfg): i32
contract fill_cfg
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

// hydro: function get_ops(out_ops: *bt.DriverOps)
contract get_ops
	inputs    abi.arg0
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
	contract _nv_ct_fmt
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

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

	contract _nv_arena_bump
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg2, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _nv_lower_prog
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
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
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
		stack_max 384
		stack_net 0
	end

	contract end_pass
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 192
		stack_net 0
	end

	contract _open_stream
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg0, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract copy
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 192
		stack_net 0
	end
end

region text, align=16

if_abi linux

	// get_ops(out_ops: arg0) — bridge DriverOps + NVIDIA 3D gfx verbs + silicon profile
	get_ops:
		do
			let a0 @ abi.arg0, ops_p @ abi.s0, t0 @ abi.t0
			frame save abi.lr, abi.s0, align 16
				if a0 == 0 then
					goto .done
				end
				ops_p := a0
				invoke br.get_ops
				// Wire NVIDIA 3D Graphics DriverOps overrides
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
				addr.near @t0, prof.probe_nvidia
				mem64[ops_p + bt.DriverOps.silicon_profile] = t0
				.done:
			end
			ret
		end

	// Map bt.Format -> NVIDIA CT_FMT_*
	_nv_ct_fmt:
		do
			let fmt @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
			t0:32 = fmt:32
			r0 = nvr.CT_FMT_A8B8G8R8_UNORM
			match t0
				when bt.Format.BGRA8 then
					r0 = nvr.CT_FMT_A8R8G8B8_UNORM
				when bt.Format.RGBA16F then
					r0 = nvr.CT_FMT_R16G16B16A16_FLOAT
				when bt.Format.RGBA32F then
					r0 = nvr.CT_FMT_R32G32B32A32_FLOAT
				when bt.Format.R32U then
					r0 = nvr.CT_FMT_R32_UINT
			end
			ret
		end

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
				t0 = bt.BackendKind.NVIDIA
				mem32[out + br.BridgeCfg.kind] = t0:32
				t0 = 0x10de
				mem32[out + br.BridgeCfg.vendor_id] = t0:32
				t0 = 32
				mem32[out + br.BridgeCfg.wave_size] = t0:32
				t0 = be.GpuDevice.SIZE
				mem32[out + br.BridgeCfg.dev_bytes] = t0:32
				t0 = be.GpuDevice.info
				mem32[out + br.BridgeCfg.info_offset] = t0:32
				t0 = 1
				mem32[out + br.BridgeCfg.poll_takes_dev] = t0:32
				movi @t0, features.NVIDIA
				mem32[out + br.BridgeCfg.flags] = t0:32
				t0 = 2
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
				if r0 <u bt.DriverOps.SIZE + NvPassState.SIZE then
					r0 = bt.Status.OOM
					goto .done
				end
				ops_p := t0
				a0 := ops_p
				a1 = bt.DriverOps.SIZE
				invoke core._zero
				a0 := ops_p
				invoke get_ops
				// Zero 128B NvPassState at ops_p + bt.DriverOps.SIZE
				a0 = ops_p
				a0 += bt.DriverOps.SIZE
				a1 = NvPassState.SIZE
				invoke core._zero
				addr_stack @a0, frame.cfg
				invoke fill_cfg
				addr_stack @a0, frame.dcopy
				a1 := desc
				a2 = bt.DeviceDesc.SIZE
				invoke core._copy
				t0 = mem64[desc + bt.DeviceDesc.mem]
				t0 += bt.DriverOps.SIZE
				t0 += NvPassState.SIZE
				addr_stack @a1, frame.dcopy
				mem64[a1 + bt.DeviceDesc.mem] = t0
				r0 = mem64[desc + bt.DeviceDesc.mem_bytes]
				r0 -= bt.DriverOps.SIZE
				r0 -= NvPassState.SIZE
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
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sl: bt.Slab, h: bt.Handle, bytes: u64, owned: u32, fmt: u32), align 16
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
				a0:32 = mem32[desc + bt.TextureDesc.format]
				mem32[stack + frame.fmt] = a0:32
				invoke core.format_info
				if r0 ~= 0 then
					r0:32 = mem8[r0 + bt.FormatInfo.bytes_per_block]
				end
				if r0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[desc + bt.TextureDesc.width]
				pitch = t0
				pitch *= r0
				pitch += 255
				pitch &= -256
				t1:32 = mem32[desc + bt.TextureDesc.height]
				t0 = pitch
				t0 *= t1
				mem64[stack + frame.bytes] = t0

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

	_nv_arena_bump:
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

	// _nv_lower_prog(st: arg0, prog: arg1, out_prog: arg2, out_alloc: arg3, stage: arg4) -> Status
	// Lowers ProgramKind.SHADER_IR via sass64 (SM30..62) or sass (SM70..89) selecting active
	// device SM, into a dynamically-sized vm buffer. Caller frees out_prog.code_ptr with *out_alloc.
	align 4
	_nv_lower_prog:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let st @ abi.s0, prog @ abi.s1, outp @ abi.s2, allocp @ abi.s3, stage_v @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ir: shir.ShaderIr, art: shir.ShaderArtifact, buf_p: u64, cap: u64, cnt: u64, ret_e: i64, sm: u32, _pad0: u32), align 16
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
				t0 = nvr.SM_AMPERE_80
				mem32[stack + frame.sm] = t0:32
				t1 = mem64[st + br.BridgeState.gpu_dev_ptr]
				if t1 ~= 0 then
					t0:32 = mem32[t1 + be.GpuDevice.sm_ver]
					if t0:32 ~= 0 then
						mem32[stack + frame.sm] = t0:32
					end
				end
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
				t0:32 = mem32[stack + frame.sm]
				a4:32 = t0:32
				if t0:32 <u nvr.SM_VOLTA then
					invoke sass64.lower_sm
				else
					invoke sass.lower_sm
				end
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
				t0 = bt.IsaId.NVIDIA_SM80
				t1:32 = mem32[stack + frame.sm]
				if t1:32 <u nvr.SM_TURING then
					t0 = bt.IsaId.NVIDIA_SM70
				end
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
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cdesc: bt.ComputeDesc, nat_prog: bt.Program, nat_alloc: u64, ret_code: i64, sm: u32, pri: u32, sec: u32, _pad1: u32, rprog: u64), align 16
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
				t0 = nvr.SM_AMPERE_80
				mem32[stack + frame.sm] = t0:32
				t1 = mem64[st + br.BridgeState.gpu_dev_ptr]
				if t1 ~= 0 then
					t0:32 = mem32[t1 + be.GpuDevice.sm_ver]
					if t0:32 ~= 0 then
						mem32[stack + frame.sm] = t0:32
					end
				end
				t0:32 = mem32[stack + frame.sm]
				if t0:32 >=u nvr.SM_TURING then
					t1 = bt.IsaId.NVIDIA_SM80
					mem32[stack + frame.pri] = t1:32
					t1 = bt.IsaId.NVIDIA_SM70
				else
					t1 = bt.IsaId.NVIDIA_SM70
					mem32[stack + frame.pri] = t1:32
					t1 = bt.IsaId.NVIDIA_SM80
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
					invoke _nv_lower_prog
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
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(vbuf: gt.GpuBuffer, fbuf: gt.GpuBuffer, h: bt.Handle, vs_p: u64, fs_p: u64, vs_nat: bt.Program, fs_nat: bt.Program, vs_alloc: u64, fs_alloc: u64, pri: u32, sec: u32, sm: u32, _pad0: u32, ret_code: i64, rprog: u64), align 16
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

				// Select active NVIDIA SM / IsaId
				t0 = nvr.SM_AMPERE_80
				mem32[stack + frame.sm] = t0:32
				t1 = mem64[st + br.BridgeState.gpu_dev_ptr]
				if t1 ~= 0 then
					t0:32 = mem32[t1 + be.GpuDevice.sm_ver]
					if t0:32 ~= 0 then
						mem32[stack + frame.sm] = t0:32
					end
				end
				t0:32 = mem32[stack + frame.sm]
				if t0:32 >=u nvr.SM_TURING then
					t1 = bt.IsaId.NVIDIA_SM80
					mem32[stack + frame.pri] = t1:32
					t1 = bt.IsaId.NVIDIA_SM70
				else
					t1 = bt.IsaId.NVIDIA_SM70
					mem32[stack + frame.pri] = t1:32
					t1 = bt.IsaId.NVIDIA_SM80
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
					invoke _nv_lower_prog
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

				// Upload VS into shader_arena (128B aligned per nvr.SHADER_ALIGN)
				a0 = st
				a0 += br.BridgeState.shader_arena
				a1 := t1
				a2 = nvr.SHADER_ALIGN
				addr_stack @a3, frame.vbuf
				invoke _nv_arena_bump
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
						invoke _nv_lower_prog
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
								a2 = nvr.SHADER_ALIGN
								addr_stack @a3, frame.fbuf
								invoke _nv_arena_bump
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

				// Populate NvGfxPipe inside gp[0..79]
				a0 := gp
				a1 = NvGfxPipe.SIZE
				invoke core._zero
				t0 = mem64[stack + frame.vbuf + gt.GpuBuffer.gpu_va]
				mem64[gp + NvGfxPipe.vs_gpu_va] = t0
				t0 = mem64[stack + frame.fbuf + gt.GpuBuffer.gpu_va]
				mem64[gp + NvGfxPipe.fs_gpu_va] = t0
				t0 = mem64[stack + frame.vs_p]
				t1:32 = mem32[t0 + bt.Program.full_regs]
				if t1:32 == 0 then
					t1 = 16
				end
				mem32[gp + NvGfxPipe.vs_regs] = t1:32
				t0 = mem64[stack + frame.fs_p]
				t1 = 16
				if t0 ~= 0 then
					t1:32 = mem32[t0 + bt.Program.full_regs]
					if t1:32 == 0 then
						t1 = 16
					end
				end
				mem32[gp + NvGfxPipe.fs_regs] = t1:32
				t0:32 = mem32[desc + bt.GfxDesc.vb_stride]
				if t0:32 == 0 then
					t0 = 32
				end
				mem32[gp + NvGfxPipe.vb_stride] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.cull]
				mem32[gp + NvGfxPipe.cull_mode] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.topology]
				mem32[gp + NvGfxPipe.topology] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.color_fmt + 0]
				mem32[gp + NvGfxPipe.color_fmt0] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.color_fmt + 4]
				mem32[gp + NvGfxPipe.color_fmt1] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.depth_fmt]
				mem32[gp + NvGfxPipe.depth_fmt] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.blend]
				mem32[gp + NvGfxPipe.blend] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.depth_cmp]
				mem32[gp + NvGfxPipe.depth_cmp] = t0:32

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
				mem32[gp + NvGfxPipe.depth_write] = t0:32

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
				movi @t0, NV_GFX_TAG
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
			t0 += bt.DriverOps.SIZE
			mem64[t0 + NvPassState.consts_ptr] = data
			mem32[t0 + NvPassState.consts_bytes] = bytes:32
			mem32[t0 + NvPassState.consts_stages] = stages:32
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
			t0 += bt.DriverOps.SIZE
			t1 = mem64[vp + 0]
			mem64[t0 + NvPassState.vp + 0] = t1
			t1 = mem64[vp + 8]
			mem64[t0 + NvPassState.vp + 8] = t1
			r0 = bt.Status.OK
			ret
		end

	// Compute descriptors grow down from the aligned end of the same command slab.
	assert be.NV_DESC_SLOT_BYTES == 1024
	_open_stream:
		do
			let cmd @ abi.arg0, stream @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			t0 = mem64[cmd + bt.Cmd.ib_cpu_va]
			mem64[stream + nvcmd.PushStream.base] = t0
			t0 = mem64[cmd + bt.Cmd.ib_cap]
			t0 &= -256
			t1:32 = mem32[cmd + bt.Cmd.aux0]
			t1 <<= 10
			if t1 >=u t0 then
				r0 = bt.Status.OVERFLOW
				ret
			end
			t0 -= t1
			t1 = mem64[cmd + bt.Cmd.cursor]
			if t1 >=u t0 then
				r0 = bt.Status.OVERFLOW
				ret
			end
			t0 >>= 2
			t1 >>= 2
			mem32[stream + nvcmd.PushStream.cap_dw] = t0:32
			mem32[stream + nvcmd.PushStream.pos_dw] = t1:32
			t0 = 0
			mem32[stream + nvcmd.PushStream.err] = t0:32
			r0 = bt.Status.OK
			ret
		end

	scissor:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let cmd @ abi.s0, sc @ abi.s1, ps @ abi.s2, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(stream: nvcmd.PushStream), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				sc := a1
				ps = mem64[cmd + bt.Cmd.ops]
				if ps == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				ps += bt.DriverOps.SIZE
				t0 = mem64[sc + 0]
				mem64[ps + NvPassState.sc + 0] = t0
				t0 = mem64[sc + 8]
				mem64[ps + NvPassState.sc + 8] = t0

				// Emit hardware 3D scissor methods into PushStream
				a0 := cmd
				addr_stack @a1, frame.stream
				invoke _open_stream
				if r0 ~= bt.Status.OK then
					goto .done
				end

				addr_stack @a0, frame.stream
				a1 = nvr.Subchannel.GRAPHICS
				movi @a2, nvr.MTH_3D_SCISSOR_ENABLE
				a3 = 1
				invoke nvcmd.inc1
				if r0 ~= 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end
				t0:32 = mem32[sc + bt.Rect.x]
				t1:32 = mem32[sc + bt.Rect.w]
				t1:32 += t0:32
				t0:32 &= 0xffff
				t1:32 <<= 16
				a3:32 = t0:32
				a3:32 |= t1:32
				t0:32 = mem32[sc + bt.Rect.y]
				t1:32 = mem32[sc + bt.Rect.h]
				t1:32 += t0:32
				t0:32 &= 0xffff
				t1:32 <<= 16
				a4:32 = t0:32
				a4:32 |= t1:32
				addr_stack @a0, frame.stream
				a1 = nvr.Subchannel.GRAPHICS
				movi @a2, nvr.MTH_3D_SCISSOR_HORIZ
				invoke nvcmd.inc2
				if r0 ~= 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end
				t0:32 = mem32[stack + frame.stream + nvcmd.PushStream.pos_dw]
				t0 <<= 2
				mem64[cmd + bt.Cmd.cursor] = t0
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	begin_pass:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let cmd @ abi.s0, pass @ abi.s1, st @ abi.s2, ps @ abi.s3, sl @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stream: nvcmd.PushStream, ctd: nvgfx.ColorTargetDesc), align 16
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
				t0 = mem64[cmd + bt.Cmd.dev]
				st = mem64[t0 + bt.Device.state]
				ps = mem64[cmd + bt.Cmd.ops]
				ps += bt.DriverOps.SIZE
				t0:32 = mem32[ps + NvPassState.in_pass]
				if t0:32 ~= 0 then
					r0 = bt.Status.INVALID
					goto .done
				end

				t0 = 0
				mem64[ps + NvPassState.color0_va] = t0
				mem64[ps + NvPassState.color1_va] = t0
				mem64[ps + NvPassState.depth_va] = t0
				mem64[ps + NvPassState.last_pipe] = t0
				mem32[ps + NvPassState.has_color0] = t0:32
				mem32[ps + NvPassState.has_color1] = t0:32
				mem32[ps + NvPassState.has_depth] = t0:32
				mem32[ps + NvPassState.draw_count] = t0:32

				// Open PushStream
				a0 := cmd
				addr_stack @a1, frame.stream
				invoke _open_stream
				if r0 ~= bt.Status.OK then
					goto .done
				end

				// Bind hardware 3D class on subchannel 0
				t0 = mem64[st + br.BridgeState.gpu_dev_ptr]
				a2:32 = mem32[t0 + be.GpuDevice.cls_3d]
				if a2:32 == 0 then
					movi @a2, nvr.CLS_AMPERE_3D_A
				end
				addr_stack @a0, frame.stream
				a1 = nvr.Subchannel.GRAPHICS
				invoke nvcmd.set_object
				if r0 ~= 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end

				// Optional color attachment 0 (MRT0)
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
					mem64[ps + NvPassState.color0_va] = t0
					t0:32 = mem32[sl + bt.ResSlot.w]
					mem32[ps + NvPassState.width] = t0:32
					t0:32 = mem32[sl + bt.ResSlot.h]
					mem32[ps + NvPassState.height] = t0:32
					t0 = mem64[sl + bt.ResSlot.aux1]
					t0:32 &= 0xff
					mem32[ps + NvPassState.color0_fmt] = t0:32
					t1 = 1
					mem32[ps + NvPassState.has_color0] = t1:32

					a0:32 = t0:32
					a1 = pass
					a1 += bt.Pass.color
					invoke core.pack_clear_color
					mem32[ps + NvPassState.clear_color] = r0:32

					t0:32 = mem32[pass + bt.Pass.color + bt.Attach.load]
					if t0:32 == bt.LOAD_CLEAR then
						a0 = mem64[sl + bt.ResSlot.cpu_va]
						if a0 ~= 0 then
							a1 = mem64[sl + bt.ResSlot.size]
							a1 &= -4
							a1 += a0
							t1:32 = mem32[ps + NvPassState.clear_color]
							while a0 <u a1 do
								mem32[a0] = t1:32
								a0 += 4
							end
						end
					end

					// Emit CT0 via nvgfx.emit_color_target
					t0 = mem64[sl + bt.ResSlot.va]
					mem64[stack + frame.ctd + nvgfx.ColorTargetDesc.va] = t0
					t0 = mem64[sl + bt.ResSlot.aux0]
					mem32[stack + frame.ctd + nvgfx.ColorTargetDesc.width] = t0:32
					t0:32 = mem32[sl + bt.ResSlot.h]
					mem32[stack + frame.ctd + nvgfx.ColorTargetDesc.height] = t0:32
					a0:32 = mem32[ps + NvPassState.color0_fmt]
					invoke _nv_ct_fmt
					mem32[stack + frame.ctd + nvgfx.ColorTargetDesc.format] = r0:32
					movi @t0, nvr.CT_MEM_LAYOUT_PITCH
					mem32[stack + frame.ctd + nvgfx.ColorTargetDesc.memory] = t0:32
					t0 = 0
					mem32[stack + frame.ctd + nvgfx.ColorTargetDesc.slot] = t0:32
					mem32[stack + frame.ctd + nvgfx.ColorTargetDesc._pad0] = t0:32
					addr_stack @a0, frame.stream
					addr_stack @a1, frame.ctd
					invoke nvgfx.emit_color_target
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
				end

				// Optional color attachment 1 (MRT1)
				t0:32 = mem32[pass + bt.Pass.color_count]
				if t0:32 >=u 2 then
					a0 := st
					a1 = mem64[pass + bt.Pass.color + bt.Attach.SIZE + bt.Attach.tex]
					a2 = bt.ResKind.TEXTURE
					invoke core.table_get
					if r0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					sl := r0
					t0 = mem64[sl + bt.ResSlot.va]
					mem64[ps + NvPassState.color1_va] = t0
					t0 = mem64[sl + bt.ResSlot.aux1]
					t0:32 &= 0xff
					mem32[ps + NvPassState.color1_fmt] = t0:32
					t1 = 1
					mem32[ps + NvPassState.has_color1] = t1:32

					t0:32 = mem32[pass + bt.Pass.color + bt.Attach.SIZE + bt.Attach.load]
					if t0:32 == bt.LOAD_CLEAR then
						a0:32 = mem32[ps + NvPassState.color1_fmt]
						a1 = pass
						a1 += bt.Pass.color + bt.Attach.SIZE
						invoke core.pack_clear_color
						t1:32 = r0:32
						a0 = mem64[sl + bt.ResSlot.cpu_va]
						if a0 ~= 0 then
							a1 = mem64[sl + bt.ResSlot.size]
							a1 &= -4
							a1 += a0
							while a0 <u a1 do
								mem32[a0] = t1:32
								a0 += 4
							end
						end
					end

					t0 = mem64[sl + bt.ResSlot.va]
					mem64[stack + frame.ctd + nvgfx.ColorTargetDesc.va] = t0
					t0 = mem64[sl + bt.ResSlot.aux0]
					mem32[stack + frame.ctd + nvgfx.ColorTargetDesc.width] = t0:32
					t0:32 = mem32[sl + bt.ResSlot.h]
					mem32[stack + frame.ctd + nvgfx.ColorTargetDesc.height] = t0:32
					a0:32 = mem32[ps + NvPassState.color1_fmt]
					invoke _nv_ct_fmt
					mem32[stack + frame.ctd + nvgfx.ColorTargetDesc.format] = r0:32
					movi @t0, nvr.CT_MEM_LAYOUT_PITCH
					mem32[stack + frame.ctd + nvgfx.ColorTargetDesc.memory] = t0:32
					t0 = 1
					mem32[stack + frame.ctd + nvgfx.ColorTargetDesc.slot] = t0:32
					t0 = 0
					mem32[stack + frame.ctd + nvgfx.ColorTargetDesc._pad0] = t0:32
					addr_stack @a0, frame.stream
					addr_stack @a1, frame.ctd
					invoke nvgfx.emit_color_target
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
				end

				// Optional depth attachment (ZT)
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
					mem64[ps + NvPassState.depth_va] = t0
					t1:32 = mem32[ps + NvPassState.has_color0]
					if t1:32 == 0 then
						t0:32 = mem32[sl + bt.ResSlot.w]
						mem32[ps + NvPassState.width] = t0:32
						t0:32 = mem32[sl + bt.ResSlot.h]
						mem32[ps + NvPassState.height] = t0:32
					end
					t1 = 1
					mem32[ps + NvPassState.has_depth] = t1:32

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

					t0 = mem64[sl + bt.ResSlot.va]
					a3 := t0
					a3 >>= 32
					a4:32 = t0:32
					addr_stack @a0, frame.stream
					a1 = nvr.Subchannel.GRAPHICS
					movi @a2, nvr.MTH_3D_ZT_A
					invoke nvcmd.inc2
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					addr_stack @a0, frame.stream
					a1 = nvr.Subchannel.GRAPHICS
					movi @a2, nvr.MTH_3D_ZT_FORMAT
					a3 = nvr.ZT_FMT_Z32_FLOAT
					invoke nvcmd.inc1
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					addr_stack @a0, frame.stream
					a1 = nvr.Subchannel.GRAPHICS
					movi @a2, nvr.MTH_3D_ZT_SELECT
					a3 = 1
					invoke nvcmd.inc1
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
				end

				t0:32 = mem32[stack + frame.stream + nvcmd.PushStream.pos_dw]
				t0 <<= 2
				mem64[cmd + bt.Cmd.cursor] = t0
				t0 = 1
				mem32[ps + NvPassState.in_pass] = t0:32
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
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stream: nvcmd.PushStream), align 16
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
				ps += bt.DriverOps.SIZE
				t0:32 = mem32[ps + NvPassState.in_pass]
				if t0:32 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[dr + bt.Draw.idx_type]
				if t0:32 ~= bt.IndexType.NONE then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				t0:32 = mem32[dr + bt.Draw.instances]
				if t0:32 >u 1 then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				t0:32 = mem32[dr + bt.Draw.count]
				if t0:32 == 0 then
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
				movi @t1, NV_GFX_TAG
				if t0 ~= t1 then
					r0 = bt.Status.INVALID
					goto .done
				end
				gp = mem64[r0 + bt.ResSlot.aux0]

				a0 := cmd
				addr_stack @a1, frame.stream
				invoke _open_stream
				if r0 ~= bt.Status.OK then
					goto .done
				end

				// Bind VS + optional PS on pipeline change
				t0 = mem64[ps + NvPassState.last_pipe]
				if t0 ~= gp then
					addr_stack @a0, frame.stream
					a1 = 1
					a2 = nvr.SphStage.VERTEX
					a3:32 = mem32[gp + NvGfxPipe.vs_regs]
					a4 = mem64[gp + NvGfxPipe.vs_gpu_va]
					invoke nvgfx.emit_bind_shader
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					a4 = mem64[gp + NvGfxPipe.fs_gpu_va]
					if a4 ~= 0 then
						addr_stack @a0, frame.stream
						a1 = 5
						a2 = nvr.SphStage.PIXEL
						a3:32 = mem32[gp + NvGfxPipe.fs_regs]
						invoke nvgfx.emit_bind_shader
						if r0 ~= 0 then
							r0 = bt.Status.OVERFLOW
							goto .done
						end
					end
				end

				// Bind vertex buffer stream 0 if vb_va != 0
				t0 = mem64[dr + bt.Draw.vb_va]
				if t0 ~= 0 then
					a3 := t0
					a3 >>= 32
					a4:32 = t0:32
					addr_stack @a0, frame.stream
					a1 = nvr.Subchannel.GRAPHICS
					movi @a2, nvr.MTH_3D_VERTEX_STREAM_LOC_A
					invoke nvcmd.inc2
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					t0:32 = mem32[dr + bt.Draw.vb_stride]
					if t0:32 == 0 then
						t0:32 = mem32[gp + NvGfxPipe.vb_stride]
					end
					movi @a3, 1 << 12
					a3 |= t0
					addr_stack @a0, frame.stream
					a1 = nvr.Subchannel.GRAPHICS
					movi @a2, nvr.MTH_3D_VERTEX_STREAM_FMT
					invoke nvcmd.inc1
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
				end

				// Emit draw_arrays
				t0:32 = mem32[gp + NvGfxPipe.topology]
				a1 = nvr.PRIM_TRIANGLES
				if t0:32 == bt.Topology.TRI_STRIP then
					a1 = nvr.PRIM_TRIANGLE_STRIP
				elseif t0:32 == bt.Topology.LINES then
					a1 = nvr.PRIM_LINES
				elseif t0:32 == bt.Topology.POINTS then
					a1 = nvr.PRIM_POINTS
				end
				addr_stack @a0, frame.stream
				a2:32 = mem32[dr + bt.Draw.first_vertex]
				a3:32 = mem32[dr + bt.Draw.count]
				invoke nvgfx.emit_draw_arrays
				if r0 ~= 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end

				t0:32 = mem32[stack + frame.stream + nvcmd.PushStream.pos_dw]
				t0 <<= 2
				mem64[cmd + bt.Cmd.cursor] = t0
				mem64[ps + NvPassState.last_pipe] = gp
				t0:32 = mem32[ps + NvPassState.draw_count]
				t0:32 += 1
				mem32[ps + NvPassState.draw_count] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	end_pass:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let cmd @ abi.s0, ps @ abi.s1, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, locals(stream: nvcmd.PushStream), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				ps = mem64[cmd + bt.Cmd.ops]
				ps += bt.DriverOps.SIZE
				t0:32 = mem32[ps + NvPassState.in_pass]
				if t0:32 == 0 then
					r0 = bt.Status.OK
					goto .done
				end
				t0:32 = mem32[ps + NvPassState.draw_count]
				if t0:32 ~= 0 then
					a0 := cmd
					addr_stack @a1, frame.stream
					invoke _open_stream
					if r0 ~= bt.Status.OK then
						goto .done
					end
					addr_stack @a0, frame.stream
					a1 = nvr.Subchannel.GRAPHICS
					movi @a2, nvr.MTH_WAIT_FOR_IDLE
					a3 = 0
					invoke nvcmd.inc1
					if r0 ~= 0 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
					t0:32 = mem32[stack + frame.stream + nvcmd.PushStream.pos_dw]
					t0 <<= 2
					mem64[cmd + bt.Cmd.cursor] = t0
				end
				t0 = 0
				mem32[ps + NvPassState.in_pass] = t0:32
				mem32[ps + NvPassState.draw_count] = t0:32
				mem64[ps + NvPassState.last_pipe] = t0
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	copy:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let cmd @ abi.s0, cp @ abi.s1, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, locals(stream: nvcmd.PushStream), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				cp := a1
				t0:32 = mem32[cp + bt.Copy.kind]
				if t0:32 == bt.CopyKind.FILL_U32 then
					// REPORT_SEMAPHORE_A carries only eight high address bits.
					t0 = mem64[cp + bt.Copy.dst_va]
					a2 = mem64[cp + bt.Copy.bytes]
					t0 += a2
					movi @a2, 0x10000000000
					if t0 >u a2 then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
					invoke br._fill_u32
					goto .done
				end
				// Emit GPU Copy Engine DMA memcpy into PushStream
				a0 := cmd
				addr_stack @a1, frame.stream
				invoke _open_stream
				if r0 ~= bt.Status.OK then
					goto .done
				end
				addr_stack @a0, frame.stream
				a1 = mem64[cp + bt.Copy.src_va]
				a2 = mem64[cp + bt.Copy.dst_va]
				a3 = mem64[cp + bt.Copy.bytes]
				invoke nvcmd.ce_memcpy
				if r0 ~= 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end
				t0:32 = mem32[stack + frame.stream + nvcmd.PushStream.pos_dw]
				t0 <<= 2
				mem64[cmd + bt.Cmd.cursor] = t0
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

else

	get_ops:
		do
			let out @ abi.arg0, fn_p @ abi.t0
			if out == 0 then
				ret
			end
			addr.near @fn_p, open_device
			mem64[out + bt.DriverOps.open] = fn_p
			addr.near @fn_p, prof.probe_nvidia
			mem64[out + bt.DriverOps.silicon_profile] = fn_p
			ret
		end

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

region core, align=16
if_abi linux
	emit_once br.core
	emit_once vm.text
	emit_once sass.text
	emit_once sass64.text
	emit nvcmd.text
	emit nvcs.text
	emit nvgfx.text
	emit be.core
	emit be.compute
	emit be.gfx
end
	emit_once prof.text
	emit text
end
