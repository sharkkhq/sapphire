// std/bifrost/drivers/metal.asm — Layer 2: Apple Metal 3D + Compute Bifrost Driver (darwin_a64 & darwin_x64)
// Targets: `darwin_a64` (Apple Silicon) & `darwin_x64` (Intel Mac); clean 0-byte-import stub elsewhere.
// Directly drives Metal 3D Graphics + Compute via std/gpu/apple/{metal_rt,metal_gfx,msl}.asm.
// Zero hidden globals, zero libc, 100% PIC, pin-safe (never touches r15/x28/x18).

module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "features.asm" as features
import "std/bifrost/core.asm" as core
import "std/gpu/shader_ir.asm" as shir

// Unimplemented slots use the standard Core status path.
alias dispatch_indirect = core.dispatch_indirect
alias submit_batch = core.submit_batch
alias timestamp = core.timestamp

if_abi darwin
	import "std/gpu/types.asm" as gt
	import "std/gpu/apple/msl.asm" as msl
	import "std/gpu/apple/metal_rt.asm" as mtl
	import "std/gpu/apple/metal_gfx.asm" as mgfx
	import "std/os/vm.asm" as vm
end

MTL_INITIAL_SLABS = 32
MTL_INITIAL_PIPES = 64
MTL_CONST_BYTES   = 4096
MTL_SCRATCH_BYTES = 16384
MTL_GFX_TAG       = 0x4d544c47
MTL_PF_R8_UNORM         = 10 // advise:ignore enum-opportunity
MTL_PF_R32_FLOAT        = 55
MTL_PF_RGBA8_UNORM_SRGB = 71
MTL_PF_RGBA8_SNORM      = 72
MTL_PF_RGBA32_FLOAT     = 125
MTL_PF_BC1_RGBA         = 130
MTL_PF_BC1_RGBA_SRGB    = 131
MTL_PF_BC3_RGBA         = 134
MTL_PF_BC3_RGBA_SRGB    = 135
MTL_PF_BC4_RUNORM       = 140
MTL_PF_BC5_RGUNORM      = 142
MTL_PF_BC6H_RGBUFLOAT   = 150
MTL_PF_BC7_RGBA         = 152
MTL_PF_BC7_RGBA_SRGB    = 153
MTL_PF_ASTC_4X4_LDR     = 186
MTL_PF_ASTC_4X4_SRGB    = 204

// Recorded command stream opcodes (stored inside caller's Cmd IB)
enum MetalPkt
	DISPATCH = 1
	BEGIN_PASS = 2
	VIEWPORT = 3
	SCISSOR = 4
	CONSTANTS = 5
	DRAW = 6
	DRAW_INDIRECT = 7
	END_PASS = 8
	COPY = 9
	BARRIER = 10
end

if_abi darwin

	// Compiled Metal Compute or 3D Graphics Pipeline (128 bytes)
	struct MetalPipe, layout=c
		is_gfx:      u32
		blend:       u32
		cull:        u32
		front:       u32
		depth_cmp:   u32
		depth_write: u32
		vb_stride:   u32
		topology:    u32
		local_x:     u32
		local_y:     u32
		local_z:     u32
		color_count: u32
		color_fmt0:  u32
		color_fmt1:  u32
		depth_fmt:   u32
		_pad0:       u32
		kernel:      mtl.MetalKernel // +64..79  (16B)
		gpipe:       mgfx.MetalGfxPipe // +80..119 (40B)
		_pad1:       u64 // +120..127
	end
	assert MetalPipe.SIZE == 128

	// Growable Metal slab record (24 bytes)
	struct MetalSlabRec, layout=c
		va:  u64
		sz:  u64
		mtl: u64
	end
	assert MetalSlabRec.SIZE == 24

	// Caller-owned Metal Bifrost device state carved from DeviceDesc.mem (272 bytes)
	struct MetalDev, layout=c
		res_tbl:       bt.ResTable // +0..31   (32B; slots pointer is vm.alloc_rw-backed)
		mctx:          mtl.MetalCtx // +32..63  (32B)
		const_buf:     mtl.MetalBuf // +64..87  (24B)
		fence_val:     u64 // +88..95
		pipes_ptr:     u64 // +96..103 (vm.alloc_rw-backed MetalPipe[pipe_cap])
		scratch_ptr:   u64 // +104..111
		scratch_cap:   u64 // +112..119
		pipe_cap:      u32 // +120..123
		pipe_next:     u32 // +124..127
		slab_count:    u32 // +128..131
		pass_active:   u32 // +132..135
		pass_color0:   u64 // +136..143 (ResSlot*)
		pass_color1:   u64 // +144..151 (ResSlot*)
		pass_depth:    u64 // +152..159 (ResSlot*)
		clear_r:       u64 // +160..167 (f64 bits)
		clear_g:       u64 // +168..175 (f64 bits)
		clear_b:       u64 // +176..183 (f64 bits)
		clear_a:       u64 // +184..191 (f64 bits)
		consts_bytes:  u32 // +192..195
		consts_stages: u32 // +196..199
		vp:            bt.Viewport // +200..215 (16B)
		sc:            bt.Rect // +216..231 (16B)
		cached_samp:   u64 // +232..239 (id<MTLSamplerState>)
		cached_skey:   u32 // +240..243 ((wrap<<16)|filter)
		cached_svalid: u32 // +244..247 (1 if cached_samp valid)
		_pad0:         u64 // +248..255 (8B)
		slab_ptr:      u64 // +256..263 (vm.alloc_rw-backed MetalSlabRec[slab_cap])
		slab_cap:      u32 // +264..267
		_pad1:         u32 // +268..271
	end
	assert MetalDev.SIZE == 272
	assert MetalDev.mctx == 32
	assert MetalDev.const_buf == 64
	assert MetalDev.slab_ptr == 256

end

// ---- Public Contracts (all 6 ABIs, <= 4 GP args, pin-safe) ----

// hydro: function get_ops(out_ops: *bt.DriverOps)
contract get_ops
	inputs    abi.arg0
	clobbers  abi.t0, flags
	stack_max 0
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

if_abi darwin

	contract _f32_to_f64_bits
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.arg1, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _fmt_to_mtl_pf
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	contract _find_slab_buf
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg3, abi.arg4, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _find_slab_slice
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.arg4, abi.arg5, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _cmd_alloc
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg3, abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _slot_to_mtex
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	contract _metal_grow_pipes
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	contract _metal_grow_slabs
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	contract _metal_grow_res_tbl
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	contract _metal_table_alloc
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 512
		stack_net 0
	end

	contract open
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 512
		stack_net 0
	end

	contract close
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	contract caps
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	contract alloc_slab
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 384
		stack_net 0
	end

	contract free_slab
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	contract sync_host
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  flags
		stack_max 0
		stack_net 0
	end

	contract new_buffer
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 640
		stack_net 0
	end

	contract free_buffer
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	contract new_texture
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 704
		stack_net 0
	end

	contract free_texture
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 256
		stack_net 0
	end

	contract _metal_lower_prog
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 768
		stack_net 0
	end

	contract new_compute
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 1024
		stack_net 0
	end

	contract new_gfx
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 1280
		stack_net 0
	end

	contract free_pipeline
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	contract begin
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	contract finish
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	contract bind
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  flags
		stack_max 0
		stack_net 0
	end

	contract constants
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	contract begin_pass
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	contract viewport
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	contract scissor
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	contract draw
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 192
		stack_net 0
	end

	contract draw_indirect
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 192
		stack_net 0
	end

	contract end_pass
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 96
		stack_net 0
	end

	contract dispatch
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 192
		stack_net 0
	end

	contract copy
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 128
		stack_net 0
	end

	contract barrier
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 96
		stack_net 0
	end

	contract _exec_draw
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 704
		stack_net 0
	end

	contract _exec_dispatch
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 512
		stack_net 0
	end

	contract submit
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 1024
		stack_net 0
	end

	contract wait
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  flags
		stack_max 0
		stack_net 0
	end

	contract poll
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  flags
		stack_max 0
		stack_net 0
	end

end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

if_abi darwin

	// Pure GP IEEE-754 f32 -> f64 bit converter (handles 0, normals, inf/nan; 0 FP regs touched)
	_f32_to_f64_bits:
		do
			let fbits @ abi.arg0, exp @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			t0:32 = fbits:32
			t1:32 = t0:32
			t1 &= 0x7fffffff
			if t1 == 0 then
				r0 := t0
				r0 <<= 32
				ret
			end
			// sign bit -> bit 63
			r0 := t0
			r0 >>= 31
			r0 <<= 63
			// exponent
			exp:32 = t0:32
			exp:32 >>= 23
			exp:32 &= 0xff
			t1:32 = t0:32
			t1:32 &= 0x7fffff
			if exp:32 == 0xff then
				movi @t0, 0x7ff
				t0 <<= 52
				r0 |= t0
				t1 <<= 29
				r0 |= t1
				ret
			elseif exp:32 == 0 then
				// subnormal -> clamp to signed zero
				ret
			end
			exp += 896
			exp <<= 52
			r0 |= exp
			t1 <<= 29
			r0 |= t1
			ret
		end

	// Map bt.Format -> MTLPixelFormat (0 if unsupported/NONE)
	_fmt_to_mtl_pf:
		do
			let fmt @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
			t0:32 = fmt:32
			r0 = 0
			match t0
				when bt.Format.RGBA8 then
					r0 = mgfx.MTL_PF_RGBA8_UNORM
				when bt.Format.RGBA8_SRGB then
					r0 = MTL_PF_RGBA8_UNORM_SRGB
				when bt.Format.RGBA8_SNORM then
					r0 = MTL_PF_RGBA8_SNORM
				when bt.Format.BGRA8 then
					r0 = mgfx.MTL_PF_BGRA8_UNORM
				when bt.Format.RGBA16F then
					r0 = mgfx.MTL_PF_RGBA16_FLOAT
				when bt.Format.RGBA32F then
					r0 = MTL_PF_RGBA32_FLOAT
				when bt.Format.R32U then
					r0 = mgfx.MTL_PF_R32_UINT
				when bt.Format.D32F then
					r0 = mgfx.MTL_PF_DEPTH32_FLOAT
				when bt.Format.R8 then
					r0 = MTL_PF_R8_UNORM
				when bt.Format.R32F then
					r0 = MTL_PF_R32_FLOAT
				when bt.Format.BC1 then
					r0 = MTL_PF_BC1_RGBA
				when bt.Format.BC1_SRGB then
					r0 = MTL_PF_BC1_RGBA_SRGB
				when bt.Format.BC3 then
					r0 = MTL_PF_BC3_RGBA
				when bt.Format.BC3_SRGB then
					r0 = MTL_PF_BC3_RGBA_SRGB
				when bt.Format.BC4 then
					r0 = MTL_PF_BC4_RUNORM
				when bt.Format.BC5 then
					r0 = MTL_PF_BC5_RGUNORM
				when bt.Format.BC6H_UF16 then
					r0 = MTL_PF_BC6H_RGBUFLOAT
				when bt.Format.BC7 then
					r0 = MTL_PF_BC7_RGBA
				when bt.Format.BC7_SRGB then
					r0 = MTL_PF_BC7_RGBA_SRGB
				when bt.Format.ASTC_4X4 then
					r0 = MTL_PF_ASTC_4X4_LDR
				when bt.Format.ASTC_4X4_SRGB then
					r0 = MTL_PF_ASTC_4X4_SRGB
			end
			ret
		end

	// _find_slab_buf(st: arg0, va: arg1, out_mbuf: arg2) -> 1 if found, 0 if not
	_find_slab_buf:
		do
			let st @ abi.arg0, va @ abi.arg1, out @ abi.arg2, idx @ abi.arg3, rec @ abi.arg4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			if va == 0 then
				r0 = 0
				ret
			end
			idx = 0
			.lp:
			t1:32 = mem32[st + MetalDev.slab_cap]
			if idx:32 >=u t1:32 then
				r0 = 0
				ret
			end
			rec = mem64[st + MetalDev.slab_ptr]
			t0 = idx
			movi @t1, MetalSlabRec.SIZE
			t0 *= t1
			rec += t0
			t0 = mem64[rec + MetalSlabRec.mtl]
			if t0 ~= 0 then
				mem64[out + mtl.MetalBuf.mtl_buf] = t0
				t1 = mem64[rec + MetalSlabRec.va]
				if va >=u t1 then
					rec = va
					rec -= t1
					t1 = idx
					movi @t0, MetalSlabRec.SIZE
					t1 *= t0
					t0 = mem64[st + MetalDev.slab_ptr]
					t1 += t0
					t1 = mem64[t1 + MetalSlabRec.sz]
					if rec <u t1 then
						mem64[out + mtl.MetalBuf.cpu_ptr] = va
						mem64[out + mtl.MetalBuf.size] = t1
						r0 = 1
						ret
					end
				end
			end
			idx += 1
			goto .lp
		end

	// _find_slab_slice(st: arg0, va: arg1, out_mbuf: arg2, out_off: arg3) -> 1 if found, 0 if not
	_find_slab_slice:
		do
			let st @ abi.arg0, va @ abi.arg1, out @ abi.arg2, out_off @ abi.arg3
			let idx @ abi.arg4, rec @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			if va == 0 then
				r0 = 0
				ret
			end
			idx = 0
			.lp:
			t1:32 = mem32[st + MetalDev.slab_cap]
			if idx:32 >=u t1:32 then
				r0 = 0
				ret
			end
			rec = mem64[st + MetalDev.slab_ptr]
			t0 = idx
			movi @t1, MetalSlabRec.SIZE
			t0 *= t1
			rec += t0
			t0 = mem64[rec + MetalSlabRec.mtl]
			if t0 ~= 0 then
				t1 = mem64[rec + MetalSlabRec.va]
				if va >=u t1 then
					t0 = va
					t0 -= t1
					t1 = mem64[rec + MetalSlabRec.sz]
					if t0 <u t1 then
						mem64[out_off] = t0
						t0 = mem64[rec + MetalSlabRec.mtl]
						mem64[out + mtl.MetalBuf.mtl_buf] = t0
						t0 = mem64[rec + MetalSlabRec.va]
						mem64[out + mtl.MetalBuf.cpu_ptr] = t0
						mem64[out + mtl.MetalBuf.size] = t1
						r0 = 1
						ret
					end
				end
			end
			idx += 1
			goto .lp
		end

	// _cmd_alloc(cmd: arg0, op: arg1, total_bytes: arg2) -> payload_ptr or 0 on overflow
	_cmd_alloc:
		do
			let cmd @ abi.arg0, op @ abi.arg1, nbytes @ abi.arg2, cur @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			cur = mem64[cmd + bt.Cmd.cursor]
			t0 = cur
			t0 += nbytes
			t1 = mem64[cmd + bt.Cmd.ib_cap]
			if t0 >u t1 then
				t1 = bt.Status.OVERFLOW
				mem32[cmd + bt.Cmd.err] = t1:32
				r0 = 0
				ret
			end
			mem64[cmd + bt.Cmd.cursor] = t0
			r0 = mem64[cmd + bt.Cmd.ib_cpu_va]
			r0 += cur
			mem32[r0 + 0] = op:32
			mem32[r0 + 4] = nbytes:32
			r0 += 8
			ret
		end

	// _slot_to_mtex(slot: arg0, out_mtex: arg1) -> 1 if valid, 0 if null
	_slot_to_mtex:
		do
			let sl @ abi.arg0, out @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
			if sl == 0 then
				r0 = 0
				ret
			end
			t0 = mem64[sl + bt.ResSlot.aux0]
			if t0 == 0 then
				r0 = 0
				ret
			end
			mem64[out + mgfx.MetalTex.mtl_tex] = t0
			t0:32 = mem32[sl + bt.ResSlot.w]
			mem32[out + mgfx.MetalTex.width] = t0:32
			t0:32 = mem32[sl + bt.ResSlot.h]
			mem32[out + mgfx.MetalTex.height] = t0:32
			t0 = mem64[sl + bt.ResSlot.aux1]
			t0:32 &= 0xffff
			mem32[out + mgfx.MetalTex.fmt] = t0:32
			t0:32 = mem32[sl + bt.ResSlot.flags]
			t0:32 >>= 8
			t0:32 &= 0xff
			if t0:32 == 0 then
				t0:32 = 1
			end
			mem32[out + mgfx.MetalTex.mip_levels] = t0:32
			r0 = 1
			ret
		end

	// _metal_grow_pipes(st: arg0) -> 0 ok / -1 OOM — doubles dynamic MetalPipe table
	align 4
	_metal_grow_pipes:
		do
			let st @ abi.s0, oldptr @ abi.s1, old_cap @ abi.s2, new_cap @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(new_ptr: u64, old_bytes: u64), align 16
				st := a0
				oldptr = mem64[st + MetalDev.pipes_ptr]
				old_cap:32 = mem32[st + MetalDev.pipe_cap]
				new_cap:32 = old_cap:32
				if new_cap:32 == 0 then
					new_cap:32 = MTL_INITIAL_PIPES
				else
					movi @t0:32, 0x80000000
					if new_cap:32 >=u t0:32 then
						r0 = -1
						goto .done
					end
					new_cap:32 <<= 1
				end
				t0:32 = new_cap:32
				t0 <<= 7 // * MetalPipe.SIZE (128)
				a0 := t0
				invoke vm.alloc_rw
				if r0 == 0 then
					r0 = -1
					goto .done
				end
				mem64[stack + frame.new_ptr] = r0
				if oldptr ~= 0 then
					t0:32 = old_cap:32
					t0 <<= 7
					mem64[stack + frame.old_bytes] = t0
					a0 = mem64[stack + frame.new_ptr]
					a1 := oldptr
					a2 = mem64[stack + frame.old_bytes]
					invoke core._copy
					a0 := oldptr
					a1 = mem64[stack + frame.old_bytes]
					invoke vm.free
				end
				t0 = mem64[stack + frame.new_ptr]
				mem64[st + MetalDev.pipes_ptr] = t0
				mem32[st + MetalDev.pipe_cap] = new_cap:32
				r0 = 0
				.done:
			end
			ret
		end

	// _metal_grow_slabs(st: arg0) -> 0 ok / -1 OOM — doubles dynamic MetalSlabRec table
	align 4
	_metal_grow_slabs:
		do
			let st @ abi.s0, oldptr @ abi.s1, old_cap @ abi.s2, new_cap @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(new_ptr: u64, old_bytes: u64), align 16
				st := a0
				oldptr = mem64[st + MetalDev.slab_ptr]
				old_cap:32 = mem32[st + MetalDev.slab_cap]
				new_cap:32 = old_cap:32
				if new_cap:32 == 0 then
					new_cap:32 = MTL_INITIAL_SLABS
				else
					movi @t0:32, 0x80000000
					if new_cap:32 >=u t0:32 then
						r0 = -1
						goto .done
					end
					new_cap:32 <<= 1
				end
				t0:32 = new_cap:32
				movi @t1, MetalSlabRec.SIZE
				t0 *= t1
				a0 := t0
				invoke vm.alloc_rw
				if r0 == 0 then
					r0 = -1
					goto .done
				end
				mem64[stack + frame.new_ptr] = r0
				if oldptr ~= 0 then
					t0:32 = old_cap:32
					movi @t1, MetalSlabRec.SIZE
					t0 *= t1
					mem64[stack + frame.old_bytes] = t0
					a0 = mem64[stack + frame.new_ptr]
					a1 := oldptr
					a2 = mem64[stack + frame.old_bytes]
					invoke core._copy
					a0 := oldptr
					a1 = mem64[stack + frame.old_bytes]
					invoke vm.free
				end
				t0 = mem64[stack + frame.new_ptr]
				mem64[st + MetalDev.slab_ptr] = t0
				mem32[st + MetalDev.slab_cap] = new_cap:32
				r0 = 0
				.done:
			end
			ret
		end

	// _metal_grow_res_tbl(st: arg0) -> 0 ok / -1 OOM — doubles ResSlot table slots
	align 4
	_metal_grow_res_tbl:
		do
			let st @ abi.s0, oldptr @ abi.s1, old_cap @ abi.s2, new_cap @ abi.s3
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(new_ptr: u64, old_bytes: u64), align 16
				st := a0
				oldptr = mem64[st + MetalDev.res_tbl + bt.ResTable.slots]
				old_cap:32 = mem32[st + MetalDev.res_tbl + bt.ResTable.cap]
				new_cap:32 = old_cap:32
				if new_cap:32 == 0 then
					new_cap:32 = 64
				else
					movi @t0:32, 0x80000000
					if new_cap:32 >=u t0:32 then
						r0 = -1
						goto .done
					end
					new_cap:32 <<= 1
				end
				t0:32 = new_cap:32
				t0 <<= 6 // * bt.ResSlot.SIZE (64)
				a0 := t0
				invoke vm.alloc_rw
				if r0 == 0 then
					r0 = -1
					goto .done
				end
				mem64[stack + frame.new_ptr] = r0
				if oldptr ~= 0 then
					t0:32 = old_cap:32
					t0 <<= 6
					mem64[stack + frame.old_bytes] = t0
					a0 = mem64[stack + frame.new_ptr]
					a1 := oldptr
					a2 = mem64[stack + frame.old_bytes]
					invoke core._copy
					a0 := oldptr
					a1 = mem64[stack + frame.old_bytes]
					invoke vm.free
				end
				t0 = mem64[stack + frame.new_ptr]
				mem64[st + MetalDev.res_tbl + bt.ResTable.slots] = t0
				mem32[st + MetalDev.res_tbl + bt.ResTable.cap] = new_cap:32
				r0 = 0
				.done:
			end
			ret
		end

	// _metal_table_alloc(st: arg0, kind: arg1, out: arg2) -> Status — grows ResTable on demand
	align 4
	_metal_table_alloc:
		do
			let st @ abi.s0, kind @ abi.s1, out @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				st := a0
				kind:32 = a1:32
				out := a2
				a0 := st
				a1:32 = kind:32
				a2 := out
				invoke core.table_alloc
				movi @t0:32, bt.Status.OOM
				if r0 ~= t0 then
					goto .done
				end
				a0 := st
				invoke _metal_grow_res_tbl
				if r0 ~= 0 then
					r0 = bt.Status.OOM
					goto .done
				end
				a0 := st
				a1:32 = kind:32
				a2 := out
				invoke core.table_alloc
				.done:
			end
			ret
		end

	get_ops:
		do
			let out @ abi.arg0, fn_p @ abi.t0
			if out == 0 then
				ret
			end
			addr.near @fn_p, open
			mem64[out + bt.DriverOps.open] = fn_p
			addr.near @fn_p, close
			mem64[out + bt.DriverOps.close] = fn_p
			addr.near @fn_p, caps
			mem64[out + bt.DriverOps.caps] = fn_p
			addr.near @fn_p, alloc_slab
			mem64[out + bt.DriverOps.alloc_slab] = fn_p
			addr.near @fn_p, free_slab
			mem64[out + bt.DriverOps.free_slab] = fn_p
			addr.near @fn_p, sync_host
			mem64[out + bt.DriverOps.sync_host] = fn_p
			addr.near @fn_p, new_buffer
			mem64[out + bt.DriverOps.new_buffer] = fn_p
			addr.near @fn_p, free_buffer
			mem64[out + bt.DriverOps.free_buffer] = fn_p
			addr.near @fn_p, new_texture
			mem64[out + bt.DriverOps.new_texture] = fn_p
			addr.near @fn_p, free_texture
			mem64[out + bt.DriverOps.free_texture] = fn_p
			addr.near @fn_p, new_compute
			mem64[out + bt.DriverOps.new_compute] = fn_p
			addr.near @fn_p, new_gfx
			mem64[out + bt.DriverOps.new_gfx] = fn_p
			addr.near @fn_p, free_pipeline
			mem64[out + bt.DriverOps.free_pipeline] = fn_p
			addr.near @fn_p, begin
			mem64[out + bt.DriverOps.begin] = fn_p
			addr.near @fn_p, finish
			mem64[out + bt.DriverOps.finish] = fn_p
			addr.near @fn_p, bind
			mem64[out + bt.DriverOps.bind] = fn_p
			addr.near @fn_p, constants
			mem64[out + bt.DriverOps.constants] = fn_p
			addr.near @fn_p, begin_pass
			mem64[out + bt.DriverOps.begin_pass] = fn_p
			addr.near @fn_p, viewport
			mem64[out + bt.DriverOps.viewport] = fn_p
			addr.near @fn_p, scissor
			mem64[out + bt.DriverOps.scissor] = fn_p
			addr.near @fn_p, draw
			mem64[out + bt.DriverOps.draw] = fn_p
			addr.near @fn_p, draw_indirect
			mem64[out + bt.DriverOps.draw_indirect] = fn_p
			addr.near @fn_p, end_pass
			mem64[out + bt.DriverOps.end_pass] = fn_p
			addr.near @fn_p, dispatch
			mem64[out + bt.DriverOps.dispatch] = fn_p
			addr.near @fn_p, copy
			mem64[out + bt.DriverOps.copy] = fn_p
			addr.near @fn_p, barrier
			mem64[out + bt.DriverOps.barrier] = fn_p
			addr.near @fn_p, submit
			mem64[out + bt.DriverOps.submit] = fn_p
			addr.near @fn_p, wait
			mem64[out + bt.DriverOps.wait] = fn_p
			addr.near @fn_p, poll
			mem64[out + bt.DriverOps.poll] = fn_p
			ret
		end

	open_device:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let dev @ abi.s0, desc @ abi.s1, ops_p @ abi.s2, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(dcopy: bt.DeviceDesc), align 16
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
				if r0 <u 256 then
					r0 = bt.Status.OOM
					goto .done
				end
				ops_p := t0
				a0 := ops_p
				a1 = bt.DriverOps.SIZE
				invoke core._zero
				a0 := ops_p
				invoke get_ops
				addr_stack @a0, frame.dcopy
				a1 := desc
				a2 = bt.DeviceDesc.SIZE
				invoke core._copy
				t0 = mem64[desc + bt.DeviceDesc.mem]
				t0 += 256
				addr_stack @a1, frame.dcopy
				mem64[a1 + bt.DeviceDesc.mem] = t0
				r0 = mem64[desc + bt.DeviceDesc.mem_bytes]
				r0 -= 256
				mem64[a1 + bt.DeviceDesc.mem_bytes] = r0
				a0 := dev
				a2 := ops_p
				invoke core.open_ops
				.done:
			end
			ret
		end

	open:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let dev @ abi.s0, desc @ abi.s1, st @ abi.s2, cur @ abi.s3, procs @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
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

				// Resolve MetalProcs from desc.user_ctx (supports DarwinCtx or direct *const MetalProcs)
				t0 = mem64[desc + bt.DeviceDesc.user_ctx]
				if t0 == 0 then
					r0 = bt.Status.NO_DEVICE
					goto .done
				end
				t1 = mem64[t0]
				movi @r0, bt.DARWIN_CTX_MAGIC
				if t1 == r0 then
					procs = mem64[t0 + bt.DarwinCtx.metal_procs]
					if procs == 0 then
						r0 = bt.Status.NO_DEVICE
						goto .done
					end
				else
					procs := t0
				end

				t0 = mem64[desc + bt.DeviceDesc.mem]
				t1 = mem64[desc + bt.DeviceDesc.mem_bytes]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				movi @r0, 8192
				if t1 <u r0 then
					r0 = bt.Status.OOM
					goto .done
				end
				st := t0
				a0 := st
				movi @a1, MetalDev.SIZE
				invoke core._zero

				// Initialize Metal device + command queue
				a0 = st
				a0 += MetalDev.mctx
				a1 := procs
				invoke mtl.init
				if r0 ~= 0 then
					r0 = bt.Status.NO_DEVICE
					goto .done
				end

				// Allocate dynamic ResTable slots (64B each, growable, zero cap)
				t0 = 64
				t1:32 = mem32[desc + bt.DeviceDesc.max_buffers]
				if t1:32 >u 0 then
					t0 := t1
					t1:32 = mem32[desc + bt.DeviceDesc.max_textures]
					t0 += t1
					t1:32 = mem32[desc + bt.DeviceDesc.max_pipelines]
					t0 += t1
					t1:32 = mem32[desc + bt.DeviceDesc.max_slabs]
					t0 += t1
				end
				if t0 == 0 then
					t0 = 64
				end
				cur := t0
				t0:32 = cur:32
				t0 <<= 6
				a0 := t0
				invoke vm.alloc_rw
				if r0 == 0 then
					r0 = bt.Status.OOM
					goto .done
				end
				a1 := r0
				a2:32 = cur:32
				a0 := st
				invoke core.table_init

				// Allocate dynamic MetalPipe table (128B each, growable, zero cap)
				t0:32 = mem32[desc + bt.DeviceDesc.max_pipelines]
				if t0:32 == 0 then
					t0:32 = MTL_INITIAL_PIPES
				end
				cur := t0
				t0:32 = cur:32
				t0 <<= 7
				a0 := t0
				invoke vm.alloc_rw
				if r0 == 0 then
					goto .fail_pipes
				end
				mem64[st + MetalDev.pipes_ptr] = r0
				t0:32 = cur:32
				mem32[st + MetalDev.pipe_cap] = t0:32

				// Allocate dynamic MetalSlabRec table (24B each, growable, zero cap)
				t0:32 = mem32[desc + bt.DeviceDesc.max_slabs]
				if t0:32 == 0 then
					t0:32 = MTL_INITIAL_SLABS
				end
				cur := t0
				t0:32 = cur:32
				movi @t1, MetalSlabRec.SIZE
				t0 *= t1
				a0 := t0
				invoke vm.alloc_rw
				if r0 == 0 then
					goto .fail_slabs
				end
				mem64[st + MetalDev.slab_ptr] = r0
				t0:32 = cur:32
				mem32[st + MetalDev.slab_cap] = t0:32

				// Optional MSL scratch buffer carved from remaining DeviceDesc.mem (up to 16 KiB)
				t0 = MetalDev.SIZE + 7
				t0 &= -8
				cur := t0
				t1 = mem64[desc + bt.DeviceDesc.mem_bytes]
				if t1 >u cur then
					t0 = t1
					t0 -= cur
					movi @r0, MTL_SCRATCH_BYTES
					if t0 >u r0 then
						t0 := r0
					end
					if t0 >=u 1024 then
						t1 = st
						t1 += cur
						mem64[st + MetalDev.scratch_ptr] = t1
						mem64[st + MetalDev.scratch_cap] = t0
						cur += t0
					end
				end

				// Allocate 4 KiB shared MetalBuf for push constants / uniforms
				a0 = st
				a0 += MetalDev.mctx
				a1 = st
				a1 += MetalDev.const_buf
				movi @a2, MTL_CONST_BYTES
				invoke mtl.buf_alloc

				mem64[dev + bt.Device.state] = st
				mem64[dev + bt.Device.mem] = st
				t0 = mem64[desc + bt.DeviceDesc.mem_bytes]
				mem64[dev + bt.Device.mem_bytes] = t0
				mem64[dev + bt.Device.mem_used] = cur
				t0 = bt.BackendKind.METAL
				mem32[dev + bt.Device.kind] = t0:32
				mem64[dev + bt.Device.res_table] = st
				t0:32 = mem32[st + MetalDev.res_tbl + bt.ResTable.cap]
				mem32[dev + bt.Device.res_cap] = t0:32
				t0 = 0
				mem32[dev + bt.Device.res_alive] = t0:32
				mem32[dev + bt.Device.lost] = t0:32
				r0 = bt.Status.OK
				goto .done
				.fail_slabs:
				a0 = mem64[st + MetalDev.pipes_ptr]
				t0:32 = mem32[st + MetalDev.pipe_cap]
				t0 <<= 7
				a1 := t0
				invoke vm.free
				.fail_pipes:
				a0 = mem64[st + MetalDev.res_tbl + bt.ResTable.slots]
				t0:32 = mem32[st + MetalDev.res_tbl + bt.ResTable.cap]
				t0 <<= 6
				a1 := t0
				invoke vm.free
				r0 = bt.Status.OOM
				.done:
			end
			ret
		end

	close:
		do
			let dev @ abi.s0, st @ abi.s1, a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				dev := a0
				st = mem64[dev + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.OK
					goto .done
				end
				// Free dynamically grown resource tables
				a0 = mem64[st + MetalDev.slab_ptr]
				if a0 ~= 0 then
					t0:32 = mem32[st + MetalDev.slab_cap]
					movi @t1, MetalSlabRec.SIZE
					t0 *= t1
					a1 := t0
					invoke vm.free
				end
				a0 = mem64[st + MetalDev.pipes_ptr]
				if a0 ~= 0 then
					t0:32 = mem32[st + MetalDev.pipe_cap]
					t0 <<= 7
					a1 := t0
					invoke vm.free
				end
				a0 = mem64[st + MetalDev.res_tbl + bt.ResTable.slots]
				if a0 ~= 0 then
					t0:32 = mem32[st + MetalDev.res_tbl + bt.ResTable.cap]
					t0 <<= 6
					a1 := t0
					invoke vm.free
				end
				t0 = 0
				mem64[dev + bt.Device.state] = t0
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	caps:
		do
			let dev @ abi.arg0, out @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
			if dev == 0 then
				r0 = bt.Status.INVALID
				ret
			end
			if out == 0 then
				r0 = bt.Status.INVALID
				ret
			end
			t0 = bt.BackendKind.METAL
			mem32[out + bt.Caps.kind] = t0:32
			t0 = 0x106b
			mem32[out + bt.Caps.vendor_id] = t0:32
			t0 = 0
			mem32[out + bt.Caps.device_id] = t0:32
			movi @t0, features.METAL
			mem32[out + bt.Caps.flags] = t0:32
			t0 = 0
			mem64[out + bt.Caps.vram_bytes] = t0
			movi @t0, 1000000000
			mem64[out + bt.Caps.clock_hz] = t0
			t0 = 32
			mem32[out + bt.Caps.wave_size] = t0:32
			t0 = 1024
			mem32[out + bt.Caps.max_wg_size] = t0:32
			t0 = 2
			mem32[out + bt.Caps.max_mrts] = t0:32
			t0 = 256
			mem32[out + bt.Caps.max_push_bytes] = t0:32
			t0 = 16
			mem32[out + bt.Caps.min_buf_align] = t0:32
			t0 = 256
			mem32[out + bt.Caps.tex_pitch_align] = t0:32
			t0 = 64
			mem32[out + bt.Caps.shader_align] = t0:32
			t0 = 16
			mem32[out + bt.Caps.max_anisotropy] = t0:32
			r0 = bt.Status.OK
			ret
		end

	alloc_slab:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let dev @ abi.s0, st @ abi.s1, bytes @ abi.s2, out @ abi.s3, slot @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mbuf: mtl.MetalBuf, mflags: u32, _p0: u32), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a3 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				dev := a0
				bytes := a1
				mem32[stack + frame.mflags] = a2:32
				out := a3
				st = mem64[dev + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				// Find free slot in dynamic MetalSlabRec table (grow on exhaustion, zero cap)
				slot = 0
				.scan_lp:
				t0:32 = mem32[st + MetalDev.slab_cap]
				if slot:32 >=u t0:32 then
					a0 := st
					invoke _metal_grow_slabs
					if r0 ~= 0 then
						r0 = bt.Status.OOM
						goto .done
					end
					goto .scan_lp
				end
				t1 = mem64[st + MetalDev.slab_ptr]
				t0 = slot
				t0 <<= 4
				t1 += t0
				t0 = slot
				t0 <<= 3
				t1 += t0
				t0 = mem64[t1 + MetalSlabRec.mtl]
				if t0 == 0 then
					goto .slot_found
				end
				slot += 1
				goto .scan_lp
				.slot_found:
				a0 = st
				a0 += MetalDev.mctx
				addr_stack @a1, frame.mbuf
				a2 := bytes
				invoke mtl.buf_alloc
				if r0 ~= 0 then
					r0 = bt.Status.OOM
					goto .done
				end
				t1 = mem64[st + MetalDev.slab_ptr]
				t0 = slot
				t0 <<= 4
				t1 += t0
				t0 = slot
				t0 <<= 3
				t1 += t0
				t0 = mem64[stack + frame.mbuf + mtl.MetalBuf.cpu_ptr]
				mem64[t1 + MetalSlabRec.va] = t0
				mem64[t1 + MetalSlabRec.sz] = bytes
				t0 = mem64[stack + frame.mbuf + mtl.MetalBuf.mtl_buf]
				mem64[t1 + MetalSlabRec.mtl] = t0
				r0:32 = mem32[st + MetalDev.slab_count]
				r0:32 += 1
				mem32[st + MetalDev.slab_count] = r0:32
				t0 = mem64[stack + frame.mbuf + mtl.MetalBuf.cpu_ptr]

				mem64[out + bt.Slab.gpu_va] = t0
				mem64[out + bt.Slab.cpu_va] = t0
				mem64[out + bt.Slab.size] = bytes
				t0 = slot
				t0 += 1
				mem32[out + bt.Slab.handle] = t0:32
				t0 = 0
				mem32[out + bt.Slab.aux] = t0:32
				t0:32 = mem32[stack + frame.mflags]
				mem32[out + bt.Slab.mem] = t0:32
				t0 = bt.BackendKind.METAL
				mem32[out + bt.Slab.tag] = t0:32
				mem64[out + bt.Slab.owner] = dev
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	free_slab:
		do
			let dev @ abi.arg0, slab @ abi.arg1, st @ abi.s0, slot @ abi.s1, rec @ abi.s2
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				if dev == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if slab == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				st = mem64[dev + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t1:32 = mem32[slab + bt.Slab.handle]
				if t1:32 >u 0 then
					slot:32 = t1:32
					slot:32 -= 1
					t1:32 = mem32[st + MetalDev.slab_cap]
					if slot:32 <u t1:32 then
						rec = mem64[st + MetalDev.slab_ptr]
						t0 = slot
						t0 <<= 4
						rec += t0
						t0 = slot
						t0 <<= 3
						rec += t0
						t0 = 0
						mem64[rec + MetalSlabRec.va] = t0
						mem64[rec + MetalSlabRec.sz] = t0
						mem64[rec + MetalSlabRec.mtl] = t0
						r0:32 = mem32[st + MetalDev.slab_count]
						if r0:32 >u 0 then
							r0:32 -= 1
							mem32[st + MetalDev.slab_count] = r0:32
						end
					end
				end
				t1 = 0
				mem64[slab + bt.Slab.size] = t1
				mem32[slab + bt.Slab.handle] = t1:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	sync_host:
		do
			let r0 @ abi.ret0
			r0 = bt.Status.OK
			ret
		end

	new_buffer:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, st @ abi.s3, slab_p @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_slab: bt.Slab, h: bt.Handle), align 16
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
				t0 = mem64[desc + bt.BufferDesc.size]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				slab_p = mem64[desc + bt.BufferDesc.slab]
				if slab_p == 0 then
					a0 := dev
					a1 := t0
					a2:32 = mem32[desc + bt.BufferDesc.mem]
					addr_stack @a3, frame.tmp_slab
					invoke alloc_slab
					if r0 ~= bt.Status.OK then
						goto .done
					end
					addr_stack @slab_p, frame.tmp_slab
				end
				a0 := st
				a1 = bt.ResKind.BUFFER
				addr_stack @a2, frame.h
				invoke _metal_table_alloc
				if r0 ~= bt.Status.OK then
					goto .done
				end
				t0 = mem64[slab_p + bt.Slab.gpu_va]
				mem64[out + bt.Buffer.gpu_va] = t0
				t0 = mem64[slab_p + bt.Slab.cpu_va]
				mem64[out + bt.Buffer.cpu_va] = t0
				t0 = mem64[desc + bt.BufferDesc.size]
				mem64[out + bt.Buffer.size] = t0
				t1 = 0
				mem64[out + bt.Buffer.offset] = t1
				t0 = mem64[stack + frame.h]
				mem64[out + bt.Buffer.handle] = t0
				t0:32 = mem32[desc + bt.BufferDesc.mem]
				mem32[out + bt.Buffer.mem] = t0:32
				mem32[out + bt.Buffer._pad0] = t1:32
				t0 = mem64[desc + bt.BufferDesc.init_data]
				t1 = mem64[desc + bt.BufferDesc.init_bytes]
				if t0 ~= 0 then
					if t1 >u 0 then
						a0 = mem64[out + bt.Buffer.cpu_va]
						a1 := t0
						a2 := t1
						invoke core._copy
					end
				end
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	free_buffer:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let r0 @ abi.ret0
			frame save abi.lr, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a0 = mem64[a0 + bt.Device.state]
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a1 = mem64[a1 + bt.Buffer.handle]
				a2 = bt.ResKind.BUFFER
				invoke core.table_free
				.done:
			end
			ret
		end

	new_texture:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, st @ abi.s3, pitch @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mtex: mgfx.MetalTex, sl: bt.Slab, h: bt.Handle, bytes: u64, mtl_pf: u32, fmt: u32, owned: u32, mips: u32, is_b4: u32, _p1: u32), align 16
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
				invoke _fmt_to_mtl_pf
				if r0 == 0 then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				mem32[stack + frame.mtl_pf] = r0:32

				a0:32 = mem32[desc + bt.TextureDesc.width]
				a1:32 = mem32[desc + bt.TextureDesc.height]
				a2:32 = mem32[desc + bt.TextureDesc.mip_levels]
				invoke core.resolve_mip_levels
				mem32[stack + frame.mips] = r0:32
				t0:32 = mem32[stack + frame.fmt]
				if t0:32 == bt.Format.D32F then
					if r0:32 >u 1 then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
				end

				a0:32 = mem32[stack + frame.fmt]
				invoke core.format_info
				if r0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				pitch:32 = mem8[r0 + bt.FormatInfo.bytes_per_block]
				r0:32 = mem8[r0 + bt.FormatInfo.block_width]
				r0:32 -= 1
				mem32[stack + frame.is_b4] = r0:32
				if r0 ~= 0 then
					t0:32 = mem32[desc + bt.TextureDesc.width]
					t0 += 3
					t0 >>= 2
					pitch *= t0
					t1:32 = mem32[desc + bt.TextureDesc.height]
					t1 += 3
					t1 >>= 2
				else
					t0:32 = mem32[desc + bt.TextureDesc.width]
					pitch *= t0
					t1:32 = mem32[stack + frame.mips]
					if t1:32 >u 1 then
						pitch += 15
						pitch &= -16
					else
						pitch += 255
						pitch &= -256
					end
					t1:32 = mem32[desc + bt.TextureDesc.height]
				end
				t0:32 = mem32[stack + frame.mips]
				if t0:32 >u 1 then
					a0:32 = mem32[stack + frame.fmt]
					a1:32 = mem32[desc + bt.TextureDesc.width]
					a2:32 = mem32[desc + bt.TextureDesc.height]
					a3 := t0
					a3 <<= 32
					a3 |= 16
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

				// Allocate Metal MTLTexture (pack mip_levels in usage[31:16]; ShaderRead only for BCn/ASTC/multi-mip)
				a0 = st
				a0 += MetalDev.mctx
				addr_stack @a1, frame.mtex
				a2:32 = mem32[desc + bt.TextureDesc.width]
				a3:32 = mem32[desc + bt.TextureDesc.height]
				a4:32 = mem32[stack + frame.mtl_pf]
				a5 = mgfx.MTL_USAGE_READ_RT
				t0:32 = mem32[stack + frame.is_b4]
				if t0:32 ~= 0 then
					a5 = 1 // MTLTextureUsageShaderRead
				end
				t0:32 = mem32[stack + frame.mips]
				if t0:32 >u 1 then
					a5 = 1
					t1 := t0
					t1 <<= 16
					a5 |= t1
				end
				invoke mgfx.tex_alloc
				if r0 ~= 0 then
					r0 = bt.Status.OOM
					goto .done
				end

				// Linear CPU backing buffer for upload/readback (reuse caller slab if given)
				t0 = 0
				mem64[stack + frame.sl + bt.Slab.gpu_va] = t0
				mem64[stack + frame.sl + bt.Slab.cpu_va] = t0
				mem64[stack + frame.sl + bt.Slab.size] = t0
				mem32[stack + frame.sl + bt.Slab.handle] = t0:32
				mem32[stack + frame.owned] = t0:32
				t0 = mem64[desc + bt.TextureDesc.slab]
				if t0 ~= 0 then
					a0 = mem64[t0 + bt.Slab.gpu_va]
					mem64[stack + frame.sl + bt.Slab.gpu_va] = a0
					a0 = mem64[t0 + bt.Slab.cpu_va]
					mem64[stack + frame.sl + bt.Slab.cpu_va] = a0
					a0 = mem64[stack + frame.bytes]
					mem64[stack + frame.sl + bt.Slab.size] = a0
				else
					t1:32 = mem32[stack + frame.fmt]
					if t1:32 ~= bt.Format.D32F then
						a0 := dev
						a1 = mem64[stack + frame.bytes]
						a2:32 = mem32[desc + bt.TextureDesc.mem]
						a2:32 |= bt.Mem.UPLOAD | bt.Mem.READBACK
						addr_stack @a3, frame.sl
						invoke alloc_slab
						if r0 == bt.Status.OK then
							t1 = 1
							mem32[stack + frame.owned] = t1:32
						end
					end
				end

				a0 := st
				a1 = bt.ResKind.TEXTURE
				addr_stack @a2, frame.h
				invoke _metal_table_alloc
				if r0 ~= bt.Status.OK then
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
				t0 = mem64[stack + frame.bytes]
				mem64[r0 + bt.ResSlot.size] = t0
				t0 = mem64[stack + frame.mtex + mgfx.MetalTex.mtl_tex]
				mem64[r0 + bt.ResSlot.aux0] = t0
				// aux1 = mtl_pf[15:0] | (owned << 16) | (slab_handle[7:0] << 24) | (pitch[31:0] << 32)
				t0:32 = mem32[stack + frame.mtl_pf]
				t1:32 = mem32[stack + frame.owned]
				t1:32 <<= 16
				t0:32 |= t1:32
				t1:32 = mem32[stack + frame.sl + bt.Slab.handle]
				t1:32 &= 0xff
				t1:32 <<= 24
				t0:32 |= t1:32
				t1 := pitch
				t1 <<= 32
				t0 |= t1
				mem64[r0 + bt.ResSlot.aux1] = t0
				t0:32 = mem32[desc + bt.TextureDesc.width]
				mem32[r0 + bt.ResSlot.w] = t0:32
				t0:32 = mem32[desc + bt.TextureDesc.height]
				mem32[r0 + bt.ResSlot.h] = t0:32
				// Store mip_levels in ResSlot.flags[15:8] (bit 0 stays 1 = alive, bit 2 = uploaded)
				t0:32 = mem32[stack + frame.mips]
				t0:32 <<= 8
				t0:32 |= 1
				mem32[r0 + bt.ResSlot.flags] = t0:32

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
				t1 >>= 16
				t1 &= 1
				if t1 ~= 0 then
					t0 >>= 24
					t0 &= 0xff
					mem32[stack + frame.sl + bt.Slab.handle] = t0:32
					a0 := dev
					addr_stack @a1, frame.sl
					invoke free_slab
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

	// _metal_lower_prog(prog: arg0, out_prog: arg1, out_alloc: arg2, stage: arg3) -> Status
	// Lowers a ProgramKind.SHADER_IR Program via msl.lower into a dynamically-sized vm buffer
	// (NUL-terminated UTF-8 MSL source). Caller frees out_prog.code_ptr with *out_alloc.
	align 4
	_metal_lower_prog:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let prog @ abi.s0, outp @ abi.s1, allocp @ abi.s2, stage_v @ abi.s3
			let ir @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ir: shir.ShaderIr, art: shir.ShaderArtifact, buf_p: u64, cap: u64, cnt: u64, ret_e: i64), align 16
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
				prog := a0
				outp := a1
				allocp := a2
				stage_v:32 = a3:32
				t0 = 0
				mem64[allocp] = t0
				mem64[stack + frame.buf_p] = t0
				mem64[stack + frame.cap] = t0
				t1 = mem64[prog + bt.Program.code_bytes]
				t1 >>= 3
				if t1 == 0 then
					r0 = bt.Status.INVALID
					goto .done_ret
				end
				mem64[stack + frame.cnt] = t1
				t0 = mem64[prog + bt.Program.code_ptr]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done_ret
				end
				addr_stack @ir, frame.ir
				mem64[ir + shir.ShaderIr.ops] = t0
				mem64[ir + shir.ShaderIr.count] = t1
				mem64[ir + shir.ShaderIr.cap] = t1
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
				// Initial capacity: 256 bytes per IR op + 4 KiB slack (grows on overflow)
				t0 = mem64[stack + frame.cnt]
				t0 <<= 8
				movi @t1, 4096
				t0 += t1
				mem64[stack + frame.cap] = t0
				.retry:
				a0 = mem64[stack + frame.cap]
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
				invoke msl.lower
				if r0 <s 0 then
					mem64[stack + frame.ret_e] = r0
					a0 = mem64[stack + frame.buf_p]
					a1 = mem64[stack + frame.cap]
					invoke vm.free
					t0 = mem64[stack + frame.ret_e]
					movi @t1, -2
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
					r0 = bt.Status.INVALID
					goto .done_ret
				end
				// Guarantee NUL termination for NSString stringWithUTF8String:
				t0 = mem64[stack + frame.art + shir.ShaderArtifact.code_bytes]
				t1 = mem64[stack + frame.cap]
				if t0 <u t1 then
					a0 = mem64[stack + frame.buf_p]
					t1 = 0
					mem8[a0 + t0] = t1
				end
				a0 := outp
				a1 = bt.Program.SIZE
				invoke core._zero
				t0 = bt.ProgramKind.NATIVE
				mem32[outp + bt.Program.kind] = t0:32
				t0 = bt.IsaId.APPLE_MSL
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

	new_compute:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let dev @ abi.s0, prog @ abi.s1, out @ abi.s2, st @ abi.s3, pipe @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(h: bt.Handle, nat_prog: bt.Program, nat_alloc: u64, ret_code: i64), align 16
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
				prog := a1
				out := a2
				st = mem64[dev + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				// Resolve bundle -> APPLE_MSL, else explicit IsaId.SHADER_IR fallback
				a0 := prog
				a1 = bt.IsaId.APPLE_MSL
				a2 = 0
				invoke core.resolve_program
				if r0 == 0 then
					a0 := prog
					a1 = bt.IsaId.SHADER_IR
					a2 = 0
					invoke core.resolve_program
				end
				if r0 == 0 then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				prog := r0

				t0:32 = mem32[st + MetalDev.pipe_next]
				t1:32 = mem32[st + MetalDev.pipe_cap]
				if t0:32 >=u t1:32 then
					a0 := st
					invoke _metal_grow_pipes
					if r0 ~= 0 then
						r0 = bt.Status.OOM
						goto .done
					end
					t0:32 = mem32[st + MetalDev.pipe_next]
				end
				pipe = t0
				pipe <<= 7
				t1 = mem64[st + MetalDev.pipes_ptr]
				pipe += t1
				a0 := pipe
				a1 = MetalPipe.SIZE
				invoke core._zero

				// Lower SHADER_IR -> MSL (dynamic buffer) or use native MSL source directly
				t0:32 = mem32[prog + bt.Program.kind]
				if t0:32 == bt.ProgramKind.SHADER_IR then
					a0 := prog
					addr_stack @a1, frame.nat_prog
					addr_stack @a2, frame.nat_alloc
					a3 = shir.SH_STAGE_COMPUTE
					invoke _metal_lower_prog
					if r0 ~= bt.Status.OK then
						goto .done
					end
					addr_stack @prog, frame.nat_prog
				end
				a2 = mem64[prog + bt.Program.code_ptr]
				if a2 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end

				a0 = st
				a0 += MetalDev.mctx
				a1 = pipe
				a1 += MetalPipe.kernel
				addr.near @a3, _s_sapphire_main
				invoke mtl.compile_msl
				if r0 ~= 0 then
					r0 = bt.Status.INVALID
					goto .done
				end

				t0:32 = mem32[prog + bt.Program.local_x]
				if t0:32 == 0 then
					t0 = 1
				end
				mem32[pipe + MetalPipe.local_x] = t0:32
				t0:32 = mem32[prog + bt.Program.local_y]
				if t0:32 == 0 then
					t0 = 1
				end
				mem32[pipe + MetalPipe.local_y] = t0:32
				t0:32 = mem32[prog + bt.Program.local_z]
				if t0:32 == 0 then
					t0 = 1
				end
				mem32[pipe + MetalPipe.local_z] = t0:32

				a0 := st
				a1 = bt.ResKind.PIPELINE
				addr_stack @a2, frame.h
				invoke _metal_table_alloc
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
				mem64[r0 + bt.ResSlot.aux0] = pipe
				t0 = 0
				mem64[r0 + bt.ResSlot.aux1] = t0
				t0:32 = mem32[st + MetalDev.pipe_next]
				t0:32 += 1
				mem32[st + MetalDev.pipe_next] = t0:32
				t0 = mem64[stack + frame.h]
				mem64[out] = t0
				r0 = bt.Status.OK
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
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, st @ abi.s3, pipe @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(h: bt.Handle, vs_msl: u64, fs_msl: u64, cfmt: u64, dfmt: u64, vs_nat: bt.Program, fs_nat: bt.Program, vs_alloc: u64, fs_alloc: u64, ret_code: i64), align 16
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

				t0:32 = mem32[st + MetalDev.pipe_next]
				t1:32 = mem32[st + MetalDev.pipe_cap]
				if t0:32 >=u t1:32 then
					a0 := st
					invoke _metal_grow_pipes
					if r0 ~= 0 then
						r0 = bt.Status.OOM
						goto .done
					end
					t0:32 = mem32[st + MetalDev.pipe_next]
				end
				pipe = t0
				pipe <<= 7
				t1 = mem64[st + MetalDev.pipes_ptr]
				pipe += t1
				a0 := pipe
				a1 = MetalPipe.SIZE
				invoke core._zero

				// Resolve & lower VS (APPLE_MSL -> explicit IsaId.SHADER_IR fallback)
				a0 = desc
				a0 += bt.GfxDesc.vs
				a1 = bt.IsaId.APPLE_MSL
				a2 = 0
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
				t0:32 = mem32[r0 + bt.Program.kind]
				if t0:32 == bt.ProgramKind.SHADER_IR then
					a0 := r0
					addr_stack @a1, frame.vs_nat
					addr_stack @a2, frame.vs_alloc
					a3 = shir.SH_STAGE_VERTEX
					invoke _metal_lower_prog
					if r0 ~= bt.Status.OK then
						goto .done
					end
					t0 = mem64[stack + frame.vs_nat + bt.Program.code_ptr]
					mem64[stack + frame.vs_msl] = t0
				else
					t0 = mem64[r0 + bt.Program.code_ptr]
					if t0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					mem64[stack + frame.vs_msl] = t0
				end

				// Resolve & lower optional FS (null allowed for depth-only shadow passes)
				t0 = 0
				mem64[stack + frame.fs_msl] = t0
				a0 = desc
				a0 += bt.GfxDesc.fs
				a1 = bt.IsaId.APPLE_MSL
				a2 = 0
				invoke core.resolve_program
				if r0 == 0 then
					a0 = desc
					a0 += bt.GfxDesc.fs
					a1 = bt.IsaId.SHADER_IR
					a2 = 0
					invoke core.resolve_program
				end
				if r0 ~= 0 then
					t1 = mem64[r0 + bt.Program.code_ptr]
					if t1 ~= 0 then
						t0:32 = mem32[r0 + bt.Program.kind]
						if t0:32 == bt.ProgramKind.SHADER_IR then
							a0 := r0
							addr_stack @a1, frame.fs_nat
							addr_stack @a2, frame.fs_alloc
							a3 = shir.SH_STAGE_FRAGMENT
							invoke _metal_lower_prog
							if r0 ~= bt.Status.OK then
								goto .done
							end
							t1 = mem64[stack + frame.fs_nat + bt.Program.code_ptr]
							mem64[stack + frame.fs_msl] = t1
						else
							mem64[stack + frame.fs_msl] = t1
						end
					end
				end

				// Pack color_fmt[0] | (color_fmt[1] << 16)
				t0:32 = mem32[desc + bt.GfxDesc.color_count]
				if t0:32 == 0 then
					t1:32 = mem32[desc + bt.GfxDesc.color_fmt + 0]
					if t1:32 ~= 0 then
						t0 = 1
					end
				end
				mem32[pipe + MetalPipe.color_count] = t0:32
				if t0:32 == 0 then
					movi @t1, gt.GPU_COLOR_NONE
					mem64[stack + frame.cfmt] = t1
				else
					a0:32 = mem32[desc + bt.GfxDesc.color_fmt + 0]
					mem32[pipe + MetalPipe.color_fmt0] = a0:32
					invoke _fmt_to_mtl_pf
					if r0 == 0 then
						r0 = mgfx.MTL_PF_RGBA8_UNORM
					end
					mem64[stack + frame.cfmt] = r0
					t0:32 = mem32[pipe + MetalPipe.color_count]
					if t0:32 >=u 2 then
						a0:32 = mem32[desc + bt.GfxDesc.color_fmt + 4]
						mem32[pipe + MetalPipe.color_fmt1] = a0:32
						invoke _fmt_to_mtl_pf
						r0 <<= 16
						t1 = mem64[stack + frame.cfmt]
						t1 |= r0
						mem64[stack + frame.cfmt] = t1
					end
				end

				// Depth format & DepthWrite.AUTO resolution
				a0:32 = mem32[desc + bt.GfxDesc.depth_fmt]
				mem32[pipe + MetalPipe.depth_fmt] = a0:32
				invoke _fmt_to_mtl_pf
				mem64[stack + frame.dfmt] = r0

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
				mem32[pipe + MetalPipe.depth_write] = t0:32

				t0 = 1
				mem32[pipe + MetalPipe.is_gfx] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.blend]
				mem32[pipe + MetalPipe.blend] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.cull]
				mem32[pipe + MetalPipe.cull] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.front]
				mem32[pipe + MetalPipe.front] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.depth_cmp]
				mem32[pipe + MetalPipe.depth_cmp] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.topology]
				mem32[pipe + MetalPipe.topology] = t0:32
				t0:32 = mem32[desc + bt.GfxDesc.vb_stride]
				if t0:32 == 0 then
					t0 = 32
				end
				mem32[pipe + MetalPipe.vb_stride] = t0:32

				// Compile Metal RenderPipelineState + DepthStencilState + SamplerState
				a0 = st
				a0 += MetalDev.mctx
				a1 = pipe
				a1 += MetalPipe.gpipe
				a2 = mem64[stack + frame.vs_msl]
				a3 = mem64[stack + frame.fs_msl]
				a4 = mem64[stack + frame.cfmt]
				a5 = mem64[stack + frame.dfmt]
				invoke mgfx.pipe_create
				if r0 ~= 0 then
					r0 = bt.Status.INVALID
					goto .done
				end

				a0 := st
				a1 = bt.ResKind.PIPELINE
				addr_stack @a2, frame.h
				invoke _metal_table_alloc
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
				mem64[r0 + bt.ResSlot.aux0] = pipe
				movi @t0, MTL_GFX_TAG
				mem64[r0 + bt.ResSlot.aux1] = t0
				t0:32 = mem32[st + MetalDev.pipe_next]
				t0:32 += 1
				mem32[st + MetalDev.pipe_next] = t0:32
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

	free_pipeline:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let r0 @ abi.ret0
			frame save abi.lr, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a0 = mem64[a0 + bt.Device.state]
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a2 = bt.ResKind.PIPELINE
				invoke core.table_free
				.done:
			end
			ret
		end

	begin:
		do
			let dev @ abi.arg0, cmd @ abi.arg1, ib @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
			if dev == 0 then
				r0 = bt.Status.INVALID
				ret
			end
			if cmd == 0 then
				r0 = bt.Status.INVALID
				ret
			end
			if ib == 0 then
				r0 = bt.Status.INVALID
				ret
			end
			t0 = mem64[ib + bt.Buffer.cpu_va]
			if t0 == 0 then
				r0 = bt.Status.INVALID
				ret
			end
			mem64[cmd + bt.Cmd.dev] = dev
			t0 = mem64[dev + bt.Device.ops]
			mem64[cmd + bt.Cmd.ops] = t0
			t0 = mem64[ib + bt.Buffer.gpu_va]
			mem64[cmd + bt.Cmd.ib_gpu_va] = t0
			t0 = mem64[ib + bt.Buffer.cpu_va]
			mem64[cmd + bt.Cmd.ib_cpu_va] = t0
			t0 = mem64[ib + bt.Buffer.size]
			mem64[cmd + bt.Cmd.ib_cap] = t0
			t0 = 0
			mem64[cmd + bt.Cmd.cursor] = t0
			mem64[cmd + bt.Cmd.cur_pipe] = t0
			mem32[cmd + bt.Cmd.flags] = t0:32
			mem32[cmd + bt.Cmd.err] = t0:32
			t0 = bt.CmdState.RECORDING
			mem32[cmd + bt.Cmd.state] = t0:32
			r0 = bt.Status.OK
			ret
		end

	finish:
		do
			let cmd @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
			if cmd == 0 then
				r0 = bt.Status.INVALID
				ret
			end
			t0:32 = mem32[cmd + bt.Cmd.err]
			if t0:32 ~= 0 then
				r0 = bt.Status.OVERFLOW
				ret
			end
			t0 = bt.CmdState.FINISHED
			mem32[cmd + bt.Cmd.state] = t0:32
			r0 = bt.Status.OK
			ret
		end

	bind:
		do
			let cmd @ abi.arg0, h @ abi.arg1, r0 @ abi.ret0
			if cmd == 0 then
				r0 = bt.Status.INVALID
				ret
			end
			mem64[cmd + bt.Cmd.cur_pipe] = h
			r0 = bt.Status.OK
			ret
		end

	constants:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let cmd @ abi.s0, stg @ abi.s1, src @ abi.s2, nbytes @ abi.s3
			let t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = a1:32
				t0:32 &= bt.Stage.VS_BUF
				if t0:32 ~= 0 then
					r0 = bt.Status.OK
					goto .done
				end
				if a3:32 == 0 then
					r0 = bt.Status.OK
					goto .done
				end
				if a2 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				stg:32 = a1:32
				src := a2
				nbytes:32 = a3:32
				if nbytes:32 >u 256 then
					nbytes = 256
				end
				a2 := nbytes
				a2 += 23
				a2 &= -8
				a0 := cmd
				a1 = MetalPkt.CONSTANTS
				invoke _cmd_alloc
				if r0 == 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end
				mem32[r0 + 0] = stg:32
				mem32[r0 + 4] = nbytes:32
				a0 := r0
				a0 += 8
				a1 := src
				a2 := nbytes
				invoke core._copy
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	begin_pass:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let cmd @ abi.s0, pass @ abi.s1, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, align 16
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
				t0:32 = mem32[cmd + bt.Cmd.state]
				if t0:32 ~= bt.CmdState.RECORDING then
					r0 = bt.Status.INVALID
					goto .done
				end
				a0 := cmd
				a1 = MetalPkt.BEGIN_PASS
				a2 = 8 + bt.Pass.SIZE
				invoke _cmd_alloc
				if r0 == 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end
				a0 := r0
				a1 := pass
				a2 = bt.Pass.SIZE
				invoke core._copy
				t0 = bt.CmdState.IN_PASS
				mem32[cmd + bt.Cmd.state] = t0:32
				t0:32 = mem32[cmd + bt.Cmd.flags]
				t0:32 |= bt.CMD_FLAG_HAS_GFX
				mem32[cmd + bt.Cmd.flags] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	viewport:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let vp @ abi.s0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				vp := a1
				a1 = MetalPkt.VIEWPORT
				a2 = 8 + bt.Viewport.SIZE
				invoke _cmd_alloc
				if r0 == 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end
				a0 := r0
				a1 := vp
				a2 = bt.Viewport.SIZE
				invoke core._copy
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	scissor:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let sc @ abi.s0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				sc := a1
				a1 = MetalPkt.SCISSOR
				a2 = 8 + bt.Rect.SIZE
				invoke _cmd_alloc
				if r0 == 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end
				a0 := r0
				a1 := sc
				a2 = bt.Rect.SIZE
				invoke core._copy
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	draw:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let cmd @ abi.s0, dr @ abi.s1, pipe_h @ abi.s2, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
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
				t0:32 = mem32[cmd + bt.Cmd.state]
				if t0:32 ~= bt.CmdState.IN_PASS then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[dr + bt.Draw.first_vertex]
				if t0:32 ~= 0 then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				t0:32 = mem32[dr + bt.Draw.first_instance]
				if t0:32 ~= 0 then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				t0:32 = mem32[dr + bt.Draw.idx_type]
				if t0:32 == bt.IndexType.NONE then
					t0:32 = mem32[dr + bt.Draw.first_index]
					if t0:32 ~= 0 then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
					t0:32 = mem32[dr + bt.Draw.vertex_offset]
					if t0:32 ~= 0 then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
				elseif t0:32 == bt.IndexType.U16 then
					t0 = mem64[dr + bt.Draw.ib_va]
					if t0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0 &= 1
					if t0 ~= 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
				elseif t0:32 == bt.IndexType.U32 then
					t0 = mem64[dr + bt.Draw.ib_va]
					if t0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0 &= 3
					if t0 ~= 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
				else
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				pipe_h = mem64[dr + bt.Draw.pipeline]
				if pipe_h ~= 0 then
					mem64[cmd + bt.Cmd.cur_pipe] = pipe_h
				else
					pipe_h = mem64[cmd + bt.Cmd.cur_pipe]
				end
				a0 := cmd
				a1 = MetalPkt.DRAW
				a2 = 16 + bt.Draw.SIZE
				invoke _cmd_alloc
				if r0 == 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end
				mem64[r0 + 0] = pipe_h
				a0 := r0
				a0 += 8
				a1 := dr
				a2 = bt.Draw.SIZE
				invoke core._copy
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	draw_indirect:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let cmd @ abi.s0, idr @ abi.s1, pipe_h @ abi.s2, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				idr := a1
				t0:32 = mem32[cmd + bt.Cmd.state]
				if t0:32 ~= bt.CmdState.IN_PASS then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[idr + bt.IndirectDraw.idx_type]
				if t0:32 ~= bt.IndexType.NONE then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
				t0 = mem64[idr + bt.IndirectDraw.args_va]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				pipe_h = mem64[idr + bt.IndirectDraw.pipeline]
				if pipe_h ~= 0 then
					mem64[cmd + bt.Cmd.cur_pipe] = pipe_h
				else
					pipe_h = mem64[cmd + bt.Cmd.cur_pipe]
				end
				a0 := cmd
				a1 = MetalPkt.DRAW_INDIRECT
				a2 = 16 + bt.IndirectDraw.SIZE
				invoke _cmd_alloc
				if r0 == 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end
				mem64[r0 + 0] = pipe_h
				a0 := r0
				a0 += 8
				a1 := idr
				a2 = bt.IndirectDraw.SIZE
				invoke core._copy
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	end_pass:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let cmd @ abi.s0, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				t0:32 = mem32[cmd + bt.Cmd.state]
				if t0:32 ~= bt.CmdState.IN_PASS then
					r0 = bt.Status.OK
					goto .done
				end
				a1 = MetalPkt.END_PASS
				a2 = 8
				invoke _cmd_alloc
				if r0 == 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end
				t0 = bt.CmdState.RECORDING
				mem32[cmd + bt.Cmd.state] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	dispatch:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let cmd @ abi.s0, disp @ abi.s1, pipe_h @ abi.s2, snap @ abi.s3, pkt @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cmd := a0
				disp := a1
				pipe_h = mem64[disp + bt.Dispatch.pipeline]
				if pipe_h == 0 then
					pipe_h = mem64[cmd + bt.Cmd.cur_pipe]
				end

				// Snapshot inline push bytes into the recorded packet so caller
				// stack/scratch uniforms can be mutated or popped before submit.
				snap:32 = mem32[disp + bt.Dispatch.push_bytes]
				if snap ~= 0 then
					t0 = mem64[disp + bt.Dispatch.push_ptr]
					if t0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					movi @t1, MTL_CONST_BYTES
					if snap >u t1 then
						r0 = bt.Status.OVERFLOW
						goto .done
					end
				end

				a2 := snap
				a2 += 16 + bt.Dispatch.SIZE + 7
				a2 &= -8
				a0 := cmd
				a1 = MetalPkt.DISPATCH
				invoke _cmd_alloc
				if r0 == 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end
				pkt := r0
				t0 = mem64[disp + bt.Dispatch.pipeline]
				if t0 ~= 0 then
					mem64[cmd + bt.Cmd.cur_pipe] = t0
				end
				mem64[pkt + 0] = pipe_h
				a0 := pkt
				a0 += 8
				a1 := disp
				a2 = bt.Dispatch.SIZE
				invoke core._copy
				if snap >u 0 then
					a0 := pkt
					a0 += 8 + bt.Dispatch.SIZE
					a1 = mem64[disp + bt.Dispatch.push_ptr]
					a2 := snap
					invoke core._copy
					t0 := pkt
					t0 += 8 + bt.Dispatch.SIZE
					mem64[pkt + 8 + bt.Dispatch.push_ptr] = t0
					mem32[pkt + 8 + bt.Dispatch.push_bytes] = snap:32
				else
					t0 = 0
					mem64[pkt + 8 + bt.Dispatch.push_ptr] = t0
					mem32[pkt + 8 + bt.Dispatch.push_bytes] = t0:32
				end
				t0:32 = mem32[cmd + bt.Cmd.flags]
				t0:32 |= bt.CMD_FLAG_HAS_COMPUTE
				mem32[cmd + bt.Cmd.flags] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	copy:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let cp @ abi.s0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				cp := a1
				a1 = MetalPkt.COPY
				a2 = 8 + bt.Copy.SIZE
				invoke _cmd_alloc
				if r0 == 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end
				a0 := r0
				a1 := cp
				a2 = bt.Copy.SIZE
				invoke core._copy
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	barrier:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let mask @ abi.s0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				mask:32 = a1:32
				a1 = MetalPkt.BARRIER
				a2 = 16
				invoke _cmd_alloc
				if r0 == 0 then
					r0 = bt.Status.OVERFLOW
					goto .done
				end
				mem32[r0 + 0] = mask:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	// _exec_draw(st: arg0, pipe_h: arg1, dr: arg2) -> Status
	_exec_draw:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let st @ abi.s0, dr @ abi.s1, pipe @ abi.s2, tsl @ abi.s3, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(mdd: mgfx.MetalDrawDesc, mtex0: mgfx.MetalTex, mtex1: mgfx.MetalTex, mtexd: mgfx.MetalTex, msamp0: mgfx.MetalTex, mvb: mtl.MetalBuf, mib: mtl.MetalBuf, mid: mgfx.MetalIndexedDraw, vb_off: u64, ib_off: u64, saved_samp: u64, up_off: u64, up_mip: u32, up_mips: u32, up_w: u32, up_h: u32, up_bpp: u32, up_b4: u32), align 16
				st := a0
				dr := a2
				a2 = bt.ResKind.PIPELINE
				invoke core.table_get
				if r0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				pipe = mem64[r0 + bt.ResSlot.aux0]
				if pipe == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end

				addr_stack @a0, frame.mdd
				a1 = mgfx.MetalDrawDesc.SIZE
				invoke core._zero

				// Color0, optional Color1, optional Depth
				a0 = mem64[st + MetalDev.pass_color0]
				addr_stack @a1, frame.mtex0
				invoke _slot_to_mtex
				if r0 ~= 0 then
					addr_stack @t0, frame.mtex0
					mem64[stack + frame.mdd + mgfx.MetalDrawDesc.color_tex] = t0
				end
				a0 = mem64[st + MetalDev.pass_depth]
				addr_stack @a1, frame.mtexd
				invoke _slot_to_mtex
				if r0 ~= 0 then
					addr_stack @t0, frame.mtexd
					mem64[stack + frame.mdd + mgfx.MetalDrawDesc.depth_tex] = t0
				end

				// Vertex buffer (preserve non-zero slab offset and guard alignment/bounds)
				t0 = 0
				mem64[stack + frame.vb_off] = t0
				a1 = mem64[dr + bt.Draw.vb_va]
				if a1 ~= 0 then
					a0 := st
					addr_stack @a2, frame.mvb
					addr_stack @a3, frame.vb_off
					invoke _find_slab_slice
					if r0 == 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					t0 = mem64[stack + frame.vb_off]
					t0 &= 3
					if t0 ~= 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
					addr_stack @t0, frame.mvb
					mem64[stack + frame.mdd + mgfx.MetalDrawDesc.vb] = t0
				end

				// Optional sampled texture 0 via portable 48B descriptor (+16 = bt.Texture.handle, +36=fmt, +40=filter, +44=wrap|(mips<<16))
				t0 = 0
				mem64[stack + frame.saved_samp] = t0
				t0 = mem64[dr + bt.Draw.tex_table_va]
				if t0 ~= 0 then
					a1 = mem64[t0 + 16]
					if a1 ~= 0 then
						a0 := st
						a2 = bt.ResKind.TEXTURE
						invoke core.table_get
						if r0 ~= 0 then
							tsl := r0
							a0 := tsl
							addr_stack @a1, frame.msamp0
							invoke _slot_to_mtex
							if r0 ~= 0 then
								// Lazily upload CPU data (ALL mip levels!) if not an active pass RT and dirty ((slot.flags & 4) == 0)
								t0 = mem64[st + MetalDev.pass_color0]
								t1 = mem64[st + MetalDev.pass_color1]
								if tsl ~= t0 then
									if tsl ~= t1 then
										t0 = mem64[st + MetalDev.pass_depth]
										if tsl ~= t0 then
											t0:32 = mem32[tsl + bt.ResSlot.flags]
											t0:32 &= 4
											if t0:32 == 0 then
												a2 = mem64[tsl + bt.ResSlot.cpu_va]
												if a2 ~= 0 then
													t0:32 = mem32[tsl + bt.ResSlot.flags]
													t0:32 >>= 8
													t0:32 &= 0xff
													if t0:32 <=u 1 then
														a0 = st
														a0 += MetalDev.mctx
														addr_stack @a1, frame.msamp0
														a3 = mem64[tsl + bt.ResSlot.aux1]
														a3 >>= 32
														invoke mgfx.tex_upload
													else
														// Multi-mip upload: walk 16B-aligned linear chain matching core.tex_mip_layout!
														mem32[stack + frame.up_mips] = t0:32
														t1 = mem64[dr + bt.Draw.tex_table_va]
														a0:32 = mem32[t1 + 36] // bt.Format
														invoke core.format_info
														if r0 == 0 then
															r0 = bt.Status.INVALID
															goto .done
														end
														t0:32 = mem8[r0 + bt.FormatInfo.bytes_per_block]
														mem32[stack + frame.up_bpp] = t0:32
														r0:32 = mem8[r0 + bt.FormatInfo.block_width]
														r0:32 -= 1
														mem32[stack + frame.up_b4] = r0:32
														t0:32 = mem32[tsl + bt.ResSlot.w]
														mem32[stack + frame.up_w] = t0:32
														t0:32 = mem32[tsl + bt.ResSlot.h]
														mem32[stack + frame.up_h] = t0:32
														t0 = 0
														mem64[stack + frame.up_off] = t0
														mem32[stack + frame.up_mip] = t0:32
														.mtl_mip_up:
														t0:32 = mem32[stack + frame.up_mip]
														t1:32 = mem32[stack + frame.up_mips]
														if t0:32 <u t1:32 then
															// Compute row pitch & row count for this mip
															a0:32 = mem32[stack + frame.up_w]
															a1:32 = mem32[stack + frame.up_h]
															t1:32 = mem32[stack + frame.up_b4]
															if t1:32 ~= 0 then
																a0:32 += 3
																a0:32 >>= 2
																a1:32 += 3
																a1:32 >>= 2
															end
															t1:32 = mem32[stack + frame.up_bpp]
															a0:32 *= t1:32
															if t0:32 == 0 then
																a3 = mem64[tsl + bt.ResSlot.aux1]
																a3 >>= 32
																if a3:32 ~= 0 then
																	a0:32 = a3:32
																else
																	a0:32 += 15
																	a0:32 &= -16
																end
															else
																a0:32 += 15
																a0:32 &= -16
															end
															// Pack (mip << 32) | pitch into a3, save mip bytes in t1
															t1 := a0
															t1 *= a1
															a3 := t0
															a3 <<= 32
															a3 |= a0
															a2 = mem64[tsl + bt.ResSlot.cpu_va]
															a0 = mem64[stack + frame.up_off]
															a2 += a0
															a0 += t1
															mem64[stack + frame.up_off] = a0
															a0 = st
															a0 += MetalDev.mctx
															addr_stack @a1, frame.msamp0
															invoke mgfx.tex_upload
															t0:32 = mem32[stack + frame.up_w]
															if t0:32 >u 1 then
																t0:32 >>= 1
															end
															mem32[stack + frame.up_w] = t0:32
															t0:32 = mem32[stack + frame.up_h]
															if t0:32 >u 1 then
																t0:32 >>= 1
															end
															mem32[stack + frame.up_h] = t0:32
															t0:32 = mem32[stack + frame.up_mip]
															t0:32 += 1
															mem32[stack + frame.up_mip] = t0:32
															goto .mtl_mip_up
														end
													end
													t0:32 = mem32[tsl + bt.ResSlot.flags]
													t0:32 |= 4
													mem32[tsl + bt.ResSlot.flags] = t0:32
												end
											end
										end
									end
								end
								addr_stack @t0, frame.msamp0
								mem64[stack + frame.mdd + mgfx.MetalDrawDesc.tex0] = t0
								// Apply portable sampler filter/wrap/mip/aniso from 48B descriptor (+40=filter, +44=wrap)
								t0 = mem64[dr + bt.Draw.tex_table_va]
								a1:32 = mem32[t0 + 40] // filter
								a2:32 = mem32[t0 + 44]
								a2:32 &= 1 // wrap
								t1:32 = a2:32
								t1:32 <<= 16
								t1:32 |= a1:32 // key = (wrap<<16)|filter
								if t1:32 ~= 0 then
									t0:32 = mem32[st + MetalDev.cached_svalid]
									if t0:32 ~= 0 then
										t0:32 = mem32[st + MetalDev.cached_skey]
										if t0:32 == t1:32 then
											goto .mtl_use_csamp
										end
									end
									mem32[st + MetalDev.cached_skey] = t1:32
									a0 = st
									a0 += MetalDev.mctx
									invoke mgfx.sampler_new
									if r0 ~= 0 then
										mem64[st + MetalDev.cached_samp] = r0
										t0:32 = 1
										mem32[st + MetalDev.cached_svalid] = t0:32
									end
									.mtl_use_csamp:
									t0 = mem64[st + MetalDev.cached_samp]
									if t0 ~= 0 then
										t1 = mem64[pipe + MetalPipe.gpipe + mgfx.MetalGfxPipe.samp]
										mem64[stack + frame.saved_samp] = t1
										mem64[pipe + MetalPipe.gpipe + mgfx.MetalGfxPipe.samp] = t0
									end
								end
							end
						end
					end
				end

				// Push constants / uniforms -> st.const_buf
				t0 = mem64[dr + bt.Draw.push_ptr]
				t1:32 = mem32[dr + bt.Draw.push_bytes]
				if t0 ~= 0 then
					if t1:32 >u 0 then
						movi @a0, MTL_CONST_BYTES
						if t1:32 >u a0:32 then
							t1 := a0
						end
						a0 = mem64[st + MetalDev.const_buf + mtl.MetalBuf.cpu_ptr]
						if a0 ~= 0 then
							a1 := t0
							a2 := t1
							invoke core._copy
							t0 = st
							t0 += MetalDev.const_buf
							mem64[stack + frame.mdd + mgfx.MetalDrawDesc.vs_unif] = t0
							mem64[stack + frame.mdd + mgfx.MetalDrawDesc.fs_unif] = t0
						end
					end
				else
					t1:32 = mem32[st + MetalDev.consts_bytes]
					if t1:32 >u 0 then
						t0 = st
						t0 += MetalDev.const_buf
						mem64[stack + frame.mdd + mgfx.MetalDrawDesc.vs_unif] = t0
						mem64[stack + frame.mdd + mgfx.MetalDrawDesc.fs_unif] = t0
					end
				end

				t0:32 = mem32[dr + bt.Draw.vb_stride]
				if t0:32 == 0 then
					t0:32 = mem32[pipe + MetalPipe.vb_stride]
				end
				t0:32 >>= 2
				mem32[stack + frame.mdd + mgfx.MetalDrawDesc.vb_stride_u32] = t0:32
				t0:32 = mem32[dr + bt.Draw.count]
				mem32[stack + frame.mdd + mgfx.MetalDrawDesc.vcount] = t0:32

				t0 = mem64[st + MetalDev.clear_r]
				mem64[stack + frame.mdd + mgfx.MetalDrawDesc.clear_r] = t0
				t0 = mem64[st + MetalDev.clear_g]
				mem64[stack + frame.mdd + mgfx.MetalDrawDesc.clear_g] = t0
				t0 = mem64[st + MetalDev.clear_b]
				mem64[stack + frame.mdd + mgfx.MetalDrawDesc.clear_b] = t0
				t0 = mem64[st + MetalDev.clear_a]
				mem64[stack + frame.mdd + mgfx.MetalDrawDesc.clear_a] = t0

				// Guard unsupported draw offsets/indices in execution path too
				t0:32 = mem32[dr + bt.Draw.first_vertex]
				if t0:32 ~= 0 then
					r0 = bt.Status.UNSUPPORTED
					goto .restore_done
				end
				t0:32 = mem32[dr + bt.Draw.first_instance]
				if t0:32 ~= 0 then
					r0 = bt.Status.UNSUPPORTED
					goto .restore_done
				end

				// Optional MRT1
				tsl = 0
				a0 = mem64[st + MetalDev.pass_color1]
				addr_stack @a1, frame.mtex1
				invoke _slot_to_mtex
				if r0 ~= 0 then
					addr_stack @tsl, frame.mtex1
				end

				t0:32 = mem32[dr + bt.Draw.idx_type]
				if t0:32 == bt.IndexType.NONE then
					t0:32 = mem32[dr + bt.Draw.first_index]
					if t0:32 ~= 0 then
						r0 = bt.Status.UNSUPPORTED
						goto .restore_done
					end
					t0:32 = mem32[dr + bt.Draw.vertex_offset]
					if t0:32 ~= 0 then
						r0 = bt.Status.UNSUPPORTED
						goto .restore_done
					end
					t0 = mem64[stack + frame.vb_off]
					if t0 ~= 0 then
						r0 = bt.Status.UNSUPPORTED
						goto .restore_done
					end
					if tsl ~= 0 then
						a0 = st
						a0 += MetalDev.mctx
						a1 = pipe
						a1 += MetalPipe.gpipe
						addr_stack @a2, frame.mdd
						a3 := tsl
						invoke mgfx.draw_mrt2_sync
					else
						t0:32 = mem32[dr + bt.Draw.instances]
						if t0:32 >u 1 then
							a0 = st
							a0 += MetalDev.mctx
							a1 = pipe
							a1 += MetalPipe.gpipe
							addr_stack @a2, frame.mdd
							a3 = 0
							a4:32 = t0:32
							invoke mgfx.draw_instanced_sync
						else
							a0 = st
							a0 += MetalDev.mctx
							a1 = pipe
							a1 += MetalPipe.gpipe
							addr_stack @a2, frame.mdd
							invoke mgfx.draw_sync
						end
					end
				elseif t0:32 == bt.IndexType.U16 then
					a0 := st
					a1 = mem64[dr + bt.Draw.ib_va]
					addr_stack @a2, frame.mib
					addr_stack @a3, frame.ib_off
					invoke _find_slab_slice
					if r0 == 0 then
						r0 = bt.Status.INVALID
						goto .restore_done
					end
					t0 = mem64[stack + frame.ib_off]
					t1 := t0
					t1 &= 1
					if t1 ~= 0 then
						r0 = bt.Status.INVALID
						goto .restore_done
					end
					a0 = mem64[stack + frame.mib + mtl.MetalBuf.size]
					a0 -= t0
					a1:32 = mem32[dr + bt.Draw.first_index]
					a1 <<= 1
					if a1 >u a0 then
						r0 = bt.Status.INVALID
						goto .restore_done
					end
					a0 -= a1
					a2:32 = mem32[dr + bt.Draw.count]
					a2 <<= 1
					if a2 >u a0 then
						r0 = bt.Status.INVALID
						goto .restore_done
					end
					t0 += a1
					addr_stack @a0, frame.mib
					mem64[stack + frame.mid + mgfx.MetalIndexedDraw.idx_buf] = a0
					mem64[stack + frame.mid + mgfx.MetalIndexedDraw.idx_offset] = t0
					t0 = mem64[stack + frame.vb_off]
					mem64[stack + frame.mid + mgfx.MetalIndexedDraw.vb_offset] = t0
					mem64[stack + frame.mid + mgfx.MetalIndexedDraw.col_tex1] = tsl
					t0 = 0
					mem64[stack + frame.mid + mgfx.MetalIndexedDraw.vs_buf0] = t0
					mem32[stack + frame.mid + mgfx.MetalIndexedDraw.idx_type] = t0:32
					t0:32 = mem32[dr + bt.Draw.instances]
					if t0:32 == 0 then
						t0 = 1
					end
					mem32[stack + frame.mid + mgfx.MetalIndexedDraw.instance_cnt] = t0:32
					t0:32 = mem32[dr + bt.Draw.vertex_offset]
					mem32[stack + frame.mid + mgfx.MetalIndexedDraw.base_vertex] = t0:32
					t0 = 0
					mem32[stack + frame.mid + mgfx.MetalIndexedDraw.base_inst] = t0:32
					a0 = st
					a0 += MetalDev.mctx
					a1 = pipe
					a1 += MetalPipe.gpipe
					addr_stack @a2, frame.mdd
					addr_stack @a3, frame.mid
					invoke mgfx.draw_indexed_sync
				elseif t0:32 == bt.IndexType.U32 then
					a0 := st
					a1 = mem64[dr + bt.Draw.ib_va]
					addr_stack @a2, frame.mib
					addr_stack @a3, frame.ib_off
					invoke _find_slab_slice
					if r0 == 0 then
						r0 = bt.Status.INVALID
						goto .restore_done
					end
					t0 = mem64[stack + frame.ib_off]
					t1 := t0
					t1 &= 3
					if t1 ~= 0 then
						r0 = bt.Status.INVALID
						goto .restore_done
					end
					a0 = mem64[stack + frame.mib + mtl.MetalBuf.size]
					a0 -= t0
					a1:32 = mem32[dr + bt.Draw.first_index]
					a1 <<= 2
					if a1 >u a0 then
						r0 = bt.Status.INVALID
						goto .restore_done
					end
					a0 -= a1
					a2:32 = mem32[dr + bt.Draw.count]
					a2 <<= 2
					if a2 >u a0 then
						r0 = bt.Status.INVALID
						goto .restore_done
					end
					t0 += a1
					addr_stack @a0, frame.mib
					mem64[stack + frame.mid + mgfx.MetalIndexedDraw.idx_buf] = a0
					mem64[stack + frame.mid + mgfx.MetalIndexedDraw.idx_offset] = t0
					t0 = mem64[stack + frame.vb_off]
					mem64[stack + frame.mid + mgfx.MetalIndexedDraw.vb_offset] = t0
					mem64[stack + frame.mid + mgfx.MetalIndexedDraw.col_tex1] = tsl
					t0 = 0
					mem64[stack + frame.mid + mgfx.MetalIndexedDraw.vs_buf0] = t0
					t0 = 1
					mem32[stack + frame.mid + mgfx.MetalIndexedDraw.idx_type] = t0:32
					t0:32 = mem32[dr + bt.Draw.instances]
					if t0:32 == 0 then
						t0 = 1
					end
					mem32[stack + frame.mid + mgfx.MetalIndexedDraw.instance_cnt] = t0:32
					t0:32 = mem32[dr + bt.Draw.vertex_offset]
					mem32[stack + frame.mid + mgfx.MetalIndexedDraw.base_vertex] = t0:32
					t0 = 0
					mem32[stack + frame.mid + mgfx.MetalIndexedDraw.base_inst] = t0:32
					a0 = st
					a0 += MetalDev.mctx
					a1 = pipe
					a1 += MetalPipe.gpipe
					addr_stack @a2, frame.mdd
					addr_stack @a3, frame.mid
					invoke mgfx.draw_indexed_sync
				else
					r0 = bt.Status.UNSUPPORTED
					goto .restore_done
				end
				if r0 ~= 0 then
					r0 = bt.Status.IO
				else
					r0 = bt.Status.OK
				end
				.restore_done:
				t0 = mem64[stack + frame.saved_samp]
				if t0 ~= 0 then
					mem64[pipe + MetalPipe.gpipe + mgfx.MetalGfxPipe.samp] = t0
				end
				.done:
			end
			ret
		end

	// _exec_dispatch(st: arg0, pipe_h: arg1, disp: arg2) -> Status
	_exec_dispatch:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let st @ abi.s0, disp @ abi.s1, pipe @ abi.s2, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(md: mtl.MetalDispatch, b0: mtl.MetalBuf, b1: mtl.MetalBuf, b2: mtl.MetalBuf, b3: mtl.MetalBuf), align 16
				st := a0
				disp := a2
				a2 = bt.ResKind.PIPELINE
				invoke core.table_get
				if r0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				pipe = mem64[r0 + bt.ResSlot.aux0]
				if pipe == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end

				addr_stack @a0, frame.md
				a1 = mtl.MetalDispatch.SIZE
				invoke core._zero

				a0 := st
				a1 = mem64[disp + bt.Dispatch.buf_va + 0]
				addr_stack @a2, frame.b0
				invoke _find_slab_buf
				if r0 ~= 0 then
					addr_stack @t0, frame.b0
					mem64[stack + frame.md + mtl.MetalDispatch.buf0] = t0
				end
				a0 := st
				a1 = mem64[disp + bt.Dispatch.buf_va + 8]
				addr_stack @a2, frame.b1
				invoke _find_slab_buf
				if r0 ~= 0 then
					addr_stack @t0, frame.b1
					mem64[stack + frame.md + mtl.MetalDispatch.buf1] = t0
				end
				a0 := st
				a1 = mem64[disp + bt.Dispatch.buf_va + 16]
				addr_stack @a2, frame.b2
				invoke _find_slab_buf
				if r0 ~= 0 then
					addr_stack @t0, frame.b2
					mem64[stack + frame.md + mtl.MetalDispatch.buf2] = t0
				end
				a0 := st
				a1 = mem64[disp + bt.Dispatch.buf_va + 24]
				addr_stack @a2, frame.b3
				invoke _find_slab_buf
				if r0 ~= 0 then
					addr_stack @t0, frame.b3
					mem64[stack + frame.md + mtl.MetalDispatch.buf3] = t0
				end

				t0 = mem64[disp + bt.Dispatch.push_ptr]
				t1:32 = mem32[disp + bt.Dispatch.push_bytes]
				if t0 ~= 0 then
					if t1:32 >u 0 then
						a0 = mem64[st + MetalDev.const_buf + mtl.MetalBuf.cpu_ptr]
						if a0 == 0 then
							r0 = bt.Status.IO
							goto .done
						else
							a1 := t0
							a2 := t1
							invoke core._copy
							t0 = st
							t0 += MetalDev.const_buf
							mem64[stack + frame.md + mtl.MetalDispatch.unif] = t0
						end
					end
				end

				t0:32 = mem32[disp + bt.Dispatch.gx]
				if t0:32 == 0 then
					t0 = 1
				end
				mem64[stack + frame.md + mtl.MetalDispatch.grid_x] = t0
				t0:32 = mem32[disp + bt.Dispatch.gy]
				if t0:32 == 0 then
					t0 = 1
				end
				mem64[stack + frame.md + mtl.MetalDispatch.grid_y] = t0
				t0:32 = mem32[disp + bt.Dispatch.gz]
				if t0:32 == 0 then
					t0 = 1
				end
				mem64[stack + frame.md + mtl.MetalDispatch.grid_z] = t0
				t0:32 = mem32[pipe + MetalPipe.local_x]
				mem64[stack + frame.md + mtl.MetalDispatch.local_x] = t0
				t0:32 = mem32[pipe + MetalPipe.local_y]
				mem64[stack + frame.md + mtl.MetalDispatch.local_y] = t0
				t0:32 = mem32[pipe + MetalPipe.local_z]
				mem64[stack + frame.md + mtl.MetalDispatch.local_z] = t0

				a0 = st
				a0 += MetalDev.mctx
				a1 = pipe
				a1 += MetalPipe.kernel
				addr_stack @a2, frame.md
				invoke mtl.dispatch_sync
				if r0 ~= 0 then
					r0 = bt.Status.IO
				else
					r0 = bt.Status.OK
				end
				.done:
			end
			ret
		end

	submit:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let st @ abi.s0, cur @ abi.s1, end_p @ abi.s2, out_f @ abi.s3, q @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mtex: mgfx.MetalTex, tmp_dr: bt.Draw, pkt_len: u64, ind_i: u32, ind_n: u32), align 16
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a2 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				if a3 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				st = mem64[a0 + bt.Device.state]
				if st == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				q:32 = a1:32
				out_f := a3
				cur = mem64[a2 + bt.Cmd.ib_cpu_va]
				end_p = mem64[a2 + bt.Cmd.cursor]
				end_p += cur

				while cur <u end_p do
					t0:32 = mem32[cur + 0]
					t1:32 = mem32[cur + 4]
					if t1:32 <u 8 then
						break
					end
					mem64[stack + frame.pkt_len] = t1

					if t0:32 == MetalPkt.BEGIN_PASS then
						// Payload at cur + 8 is bt.Pass
						t0 = 0
						mem64[st + MetalDev.pass_color0] = t0
						mem64[st + MetalDev.pass_color1] = t0
						mem64[st + MetalDev.pass_depth] = t0
						t0:32 = mem32[cur + 8 + bt.Pass.color_count]
						if t0:32 >=u 1 then
							a0 := st
							a1 = mem64[cur + 8 + bt.Pass.color + bt.Attach.tex]
							a2 = bt.ResKind.TEXTURE
							invoke core.table_get
							mem64[st + MetalDev.pass_color0] = r0
							a0:32 = mem32[cur + 8 + bt.Pass.color + bt.Attach.clear_r]
							invoke _f32_to_f64_bits
							mem64[st + MetalDev.clear_r] = r0
							a0:32 = mem32[cur + 8 + bt.Pass.color + bt.Attach.clear_g]
							invoke _f32_to_f64_bits
							mem64[st + MetalDev.clear_g] = r0
							a0:32 = mem32[cur + 8 + bt.Pass.color + bt.Attach.clear_b]
							invoke _f32_to_f64_bits
							mem64[st + MetalDev.clear_b] = r0
							a0:32 = mem32[cur + 8 + bt.Pass.color + bt.Attach.clear_a]
							invoke _f32_to_f64_bits
							mem64[st + MetalDev.clear_a] = r0
						end
						t0:32 = mem32[cur + 8 + bt.Pass.color_count]
						if t0:32 >=u 2 then
							a0 := st
							a1 = mem64[cur + 8 + bt.Pass.color + bt.Attach.SIZE + bt.Attach.tex]
							a2 = bt.ResKind.TEXTURE
							invoke core.table_get
							mem64[st + MetalDev.pass_color1] = r0
						end
						a1 = mem64[cur + 8 + bt.Pass.depth_tex]
						if a1 ~= 0 then
							a0 := st
							a2 = bt.ResKind.TEXTURE
							invoke core.table_get
							mem64[st + MetalDev.pass_depth] = r0
						end
						t0 = 1
						mem32[st + MetalDev.pass_active] = t0:32
					elseif t0:32 == MetalPkt.VIEWPORT then
						a0 = st
						a0 += MetalDev.vp
						a1 = cur
						a1 += 8
						a2 = bt.Viewport.SIZE
						invoke core._copy
					elseif t0:32 == MetalPkt.SCISSOR then
						a0 = st
						a0 += MetalDev.sc
						a1 = cur
						a1 += 8
						a2 = bt.Rect.SIZE
						invoke core._copy
					elseif t0:32 == MetalPkt.CONSTANTS then
						t0:32 = mem32[cur + 8]
						t1:32 = mem32[cur + 12]
						mem32[st + MetalDev.consts_stages] = t0:32
						mem32[st + MetalDev.consts_bytes] = t1:32
						a0 = mem64[st + MetalDev.const_buf + mtl.MetalBuf.cpu_ptr]
						if a0 ~= 0 then
							if t1:32 >u 0 then
								a1 = cur
								a1 += 16
								a2 := t1
								invoke core._copy
							end
						end
					elseif t0:32 == MetalPkt.DRAW then
						a0 := st
						a1 = mem64[cur + 8]
						a2 = cur
						a2 += 16
						invoke _exec_draw
						if r0 ~= bt.Status.OK then
							goto .done
						end
					elseif t0:32 == MetalPkt.DRAW_INDIRECT then
						// Replay IndirectDrawCmds from shared args_va
						t0:32 = mem32[cur + 16 + bt.IndirectDraw.max_draws]
						t1 = mem64[cur + 16 + bt.IndirectDraw.count_va]
						if t1 ~= 0 then
							t1:32 = mem32[t1]
							if t1:32 <u t0:32 then
								t0:32 = t1:32
							end
						end
						mem32[stack + frame.ind_n] = t0:32
						t0 = 0
						mem32[stack + frame.ind_i] = t0:32
						t1:32 = mem32[stack + frame.ind_n]
						while t0:32 <u t1:32 do
							addr_stack @a0, frame.tmp_dr
							a1 = bt.Draw.SIZE
							invoke core._zero
							t0:32 = mem32[cur + 16 + bt.IndirectDraw.stride]
							if t0:32 <u bt.IndirectDrawCmd.SIZE then
								t0 = bt.IndirectDrawCmd.SIZE
							end
							t1:32 = mem32[stack + frame.ind_i]
							t0 *= t1
							t1 = mem64[cur + 16 + bt.IndirectDraw.args_va]
							t0 += t1
							t1:32 = mem32[t0 + bt.IndirectDrawCmd.index_count]
							if t1:32 == 0 then
								goto .next_indirect
							end
							mem32[stack + frame.tmp_dr + bt.Draw.count] = t1:32
							t1:32 = mem32[t0 + bt.IndirectDrawCmd.instance_count]
							if t1:32 == 0 then
								goto .next_indirect
							end
							mem32[stack + frame.tmp_dr + bt.Draw.instances] = t1:32
							t1 = mem64[t0 + bt.IndirectDrawCmd.first_index]
							if t1 ~= 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							t1:32 = mem32[t0 + bt.IndirectDrawCmd.first_instance]
							if t1:32 ~= 0 then
								r0 = bt.Status.UNSUPPORTED
								goto .done
							end
							t1 = mem64[cur + 16 + bt.IndirectDraw.vb_va]
							mem64[stack + frame.tmp_dr + bt.Draw.vb_va] = t1
							t1 = mem64[cur + 16 + bt.IndirectDraw.ib_va]
							mem64[stack + frame.tmp_dr + bt.Draw.ib_va] = t1
							t1 = mem64[cur + 16 + bt.IndirectDraw.tex_table_va]
							mem64[stack + frame.tmp_dr + bt.Draw.tex_table_va] = t1
							t1:32 = mem32[cur + 16 + bt.IndirectDraw.vb_stride]
							mem32[stack + frame.tmp_dr + bt.Draw.vb_stride] = t1:32
							a0 := st
							a1 = mem64[cur + 8]
							addr_stack @a2, frame.tmp_dr
							invoke _exec_draw
							if r0 ~= bt.Status.OK then
								goto .done
							end
							.next_indirect:
							t0:32 = mem32[stack + frame.ind_i]
							t0:32 += 1
							mem32[stack + frame.ind_i] = t0:32
							t1:32 = mem32[stack + frame.ind_n]
						end
					elseif t0:32 == MetalPkt.END_PASS then
						// Sync color0 & color1 back into linear CPU backing buffer if mapped
						a0 = mem64[st + MetalDev.pass_color0]
						if a0 ~= 0 then
							t0 = mem64[a0 + bt.ResSlot.cpu_va]
							if t0 ~= 0 then
								addr_stack @a1, frame.mtex
								invoke _slot_to_mtex
								if r0 ~= 0 then
									t1 = mem64[st + MetalDev.pass_color0]
									a0 = st
									a0 += MetalDev.mctx
									addr_stack @a1, frame.mtex
									a2 = mem64[t1 + bt.ResSlot.cpu_va]
									a3 = mem64[t1 + bt.ResSlot.aux1]
									a3 >>= 32
									invoke mgfx.tex_readback
								end
							end
						end
						a0 = mem64[st + MetalDev.pass_color1]
						if a0 ~= 0 then
							t0 = mem64[a0 + bt.ResSlot.cpu_va]
							if t0 ~= 0 then
								addr_stack @a1, frame.mtex
								invoke _slot_to_mtex
								if r0 ~= 0 then
									t1 = mem64[st + MetalDev.pass_color1]
									a0 = st
									a0 += MetalDev.mctx
									addr_stack @a1, frame.mtex
									a2 = mem64[t1 + bt.ResSlot.cpu_va]
									a3 = mem64[t1 + bt.ResSlot.aux1]
									a3 >>= 32
									invoke mgfx.tex_readback
								end
							end
						end
						t0 = 0
						mem32[st + MetalDev.pass_active] = t0:32
					elseif t0:32 == MetalPkt.DISPATCH then
						a0 := st
						a1 = mem64[cur + 8]
						a2 = cur
						a2 += 16
						invoke _exec_dispatch
						if r0 ~= bt.Status.OK then
							goto .done
						end
					elseif t0:32 == MetalPkt.COPY then
						t0:32 = mem32[cur + 8 + bt.Copy.kind]
						if t0:32 == bt.CopyKind.FILL_U32 then
							a0 = mem64[cur + 8 + bt.Copy.dst_va]
							a1 = mem64[cur + 8 + bt.Copy.src_va]
							a2 = mem64[cur + 8 + bt.Copy.bytes]
							a2 &= -4
							t0 = 0
							while t0 <u a2 do
								mem32[a0 + t0] = a1:32
								t0 += 4
							end
						else
							a0 = mem64[cur + 8 + bt.Copy.dst_va]
							a1 = mem64[cur + 8 + bt.Copy.src_va]
							a2 = mem64[cur + 8 + bt.Copy.bytes]
							if a0 ~= 0 then
								if a1 ~= 0 then
									if a2 >u 0 then
										invoke core._copy
									end
								end
							end
						end
					end

					t1 = mem64[stack + frame.pkt_len]
					cur += t1
				end

				// Advance timeline fence
				t0 = mem64[st + MetalDev.fence_val]
				t0 += 1
				mem64[st + MetalDev.fence_val] = t0
				mem64[out_f + bt.Fence.value] = t0
				t1 = st
				t1 += MetalDev.fence_val
				mem64[out_f + bt.Fence.cpu_va] = t1
				t0 = 0
				mem32[out_f + bt.Fence.sync_obj] = t0:32
				mem32[out_f + bt.Fence.queue] = q:32
				t1 = bt.BackendKind.METAL
				mem32[out_f + bt.Fence.tag] = t1:32
				mem32[out_f + bt.Fence.status] = t0:32
				r0 = bt.Status.OK
				.done:
			end
			ret
		end

	wait:
		do
			let r0 @ abi.ret0
			r0 = bt.Status.OK
			ret
		end

	poll:
		do
			let r0 @ abi.ret0
			r0 = 1
			ret
		end

	_s_sapphire_main: byte "sapphire_main", 0

else

	get_ops:
		do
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

// Composable region emitting Metal driver text (shared vm.text is emitted once by the umbrella/consumer)
region core, align=16
if_abi darwin
	emit_once vm.text
	emit_once msl.text
	emit mtl.text
	emit mgfx.text
end
	emit text
end
