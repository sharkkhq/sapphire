// std/gpu/intel/gfx.asm — Layer 1: Freestanding Intel Gen8..Xe3 3D Pipeline State & 3DPRIMITIVE Emitter
// Dependencies: Layer 0 (std/gpu/types.asm, std/gpu/intel/mi_regs.asm), Layer 1 (std/gpu/intel/cmd.asm).
// Strictly freestanding: 0 OS imports, 0 syscalls, 0 bytes emitted on import, dual-arch pin-safe.

module_version 1, 0, 0

import "../types.asm" as gt
import "mi_regs.asm" as mi
import "cmd.asm" as icmd

// Vertex buffer binding descriptor (24 bytes)
struct VertexBufferDesc
	gpu_va:     u64 // +0  vertex buffer GPU virtual address
	size_bytes: u32 // +8  vertex buffer size in bytes
	stride:     u32 // +12 bytes per vertex (pitch)
	slot:       u32 // +16 vertex buffer slot index (0..31)
	_pad0:      u32 // +20
end
assert VertexBufferDesc.SIZE == 24

// 3DPRIMITIVE draw descriptor (32 bytes)
struct DrawDesc
	topology:       u32 // +0  mi.PrimTopology.* (e.g. TRILIST = 4)
	vertex_count:   u32 // +4  vertices (or indices) per instance
	instance_count: u32 // +8  instance count (>= 1)
	start_vertex:   u32 // +12 starting vertex / index location
	start_instance: u32 // +16 starting instance location
	indexed:        u32 // +20 0 = sequential, 1 = random (indexed)
	base_vertex:    i32 // +24 signed base vertex offset
	_pad0:          u32 // +28
end
assert DrawDesc.SIZE == 32

// ============================================================================
// Machine-Checkable Contracts (Portable sysv_x64 & aapcs64, Pin-Safe)
// ============================================================================

// hydro: function emit_pipeline_3d(stream: *u8): i64
contract emit_pipeline_3d
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_viewport_pointers(stream: *u8, cc_offset: u32, sf_clip_offset: u32): i64
contract emit_viewport_pointers
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_vertex_buffer(stream: *u8, vb: *const VertexBufferDesc): i64
contract emit_vertex_buffer
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_index_buffer(stream: *u8, idx_gpu_va: u64, size_bytes: u32, idx_type: u32): i64
contract emit_index_buffer
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_shader_state_gen(stream: *u8, vs_offset: u64, ps_offset: u64, cull_mode: u32, gen: u32): i64
contract emit_shader_state_gen
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function emit_shader_state(stream: *u8, vs_offset: u64, ps_offset: u64, cull_mode: u32): i64
contract emit_shader_state
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_primitive(stream: *u8, draw: *const DrawDesc): i64
contract emit_primitive
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_depth_buffer_gen(stream: *u8, depth_gpu_va: u64, width: u32, height: u32, gen: u32, mocs: u32): i64
contract emit_depth_buffer_gen
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

// hydro: function emit_depth_buffer(stream: *u8, depth_gpu_va: u64, width: u32, height: u32): i64
contract emit_depth_buffer
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

// hydro: function write_rt_surface_state(out_surf: *mi.RenderSurfaceState, pass: *const u8): i64
contract write_rt_surface_state
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_render_pass_gen(stream: *u8, pass: *const u8, gen: u32): i64
contract emit_render_pass_gen
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 176
	stack_net 0
end

// hydro: function emit_render_pass(stream: *u8, pass: *const u8): i64
contract emit_render_pass
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// ============================================================================
// Portable Implementation (0 bytes emitted until caller writes `emit gfx.text`)
// ============================================================================

region text, align=16

// Emits 1-dword PIPELINE_SELECT (3D).
emit_pipeline_3d:
	do
		let st @ abi.arg0, val @ abi.arg1
		movi @val, mi.CMD_PIPELINE_SELECT_3D
		tail_invoke icmd.emit_dword
	end

// Emits 3DSTATE_VIEWPORT_STATE_POINTERS_CC (2 dw) + 3DSTATE_VIEWPORT_STATE_POINTERS_SF_CLIP (2 dw).
emit_viewport_pointers:
	do
		let st @ abi.arg0, cc_off @ abi.arg1, sf_off @ abi.arg2, base @ abi.arg3
		let cur @ abi.t0, cap @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		movi @cap, 0xffffffff
		cc_off = cc_off & cap
		sf_off = sf_off & cap
		cap := cc_off
		cap = cap & 31
		if cap ~= 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		cap := sf_off
		cap = cap & 63
		if cap ~= 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		cur = mem64[st + icmd.BatchStream.dwords]
		cap = mem64[st + icmd.BatchStream.cap]
		base := cap
		base = base - cur
		if base <u 4 then
			res = gt.GPU_ERR_OVERFLOW
			ret
		end
		base = mem64[st + icmd.BatchStream.base]
		movi @cap, mi.CMD_3DSTATE_VP_CC
		mem32[base + cur * 4] = cap
		cur = cur + 1
		mem32[base + cur * 4] = cc_off
		cur = cur + 1
		movi @cap, mi.CMD_3DSTATE_VP_SF_CLIP
		mem32[base + cur * 4] = cap
		cur = cur + 1
		mem32[base + cur * 4] = sf_off
		cur = cur + 1
		mem64[st + icmd.BatchStream.dwords] = cur
		res = gt.GPU_OK
		ret
	end

// Emits 5-dword 3DSTATE_VERTEX_BUFFERS (1 vertex buffer slot, Address Modify Enable set).
emit_vertex_buffer:
	do
		let st @ abi.arg0, vb @ abi.arg1, base @ abi.arg2, val @ abi.arg3
		let cur @ abi.t0, cap @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		if vb == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		cur = mem64[st + icmd.BatchStream.dwords]
		cap = mem64[st + icmd.BatchStream.cap]
		base := cap
		base = base - cur
		if base <u 5 then
			res = gt.GPU_ERR_OVERFLOW
			ret
		end
		base = mem64[st + icmd.BatchStream.base]
		// DW0: 3DSTATE_VERTEX_BUFFERS header (5 dwords)
		movi @cap, mi.CMD_3DSTATE_VERTEX_BUFFERS
		mem32[base + cur * 4] = cap
		cur = cur + 1
		// DW1 (VERTEX_BUFFER_STATE DW0): slot[31:26] | AddressModifyEnable[14] | stride[11:0]
		cap = mem32[vb + VertexBufferDesc.slot]
		cap = cap & 0x3f
		cap = cap << 26
		movi @val, mi.VB_ADDR_MODIFY_ENABLE
		cap = cap | val
		val = mem32[vb + VertexBufferDesc.stride]
		val = val & 0xfff
		cap = cap | val
		mem32[base + cur * 4] = cap
		cur = cur + 1
		// DW2..DW3: 64-bit buffer starting address
		val = mem32[vb + VertexBufferDesc.gpu_va]
		mem32[base + cur * 4] = val
		cur = cur + 1
		val = mem32[vb + VertexBufferDesc.gpu_va + 4]
		mem32[base + cur * 4] = val
		cur = cur + 1
		// DW4: buffer size in bytes
		val = mem32[vb + VertexBufferDesc.size_bytes]
		mem32[base + cur * 4] = val
		cur = cur + 1
		mem64[st + icmd.BatchStream.dwords] = cur
		res = gt.GPU_OK
		ret
	end

// Emits 5-dword 3DSTATE_INDEX_BUFFER.
emit_index_buffer:
	do
		let st @ abi.arg0, va @ abi.arg1, sz @ abi.arg2, itype @ abi.arg3, base @ abi.arg4
		let cur @ abi.t0, cap @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		if va == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		movi @cap, 0xffffffff
		sz = sz & cap
		itype = itype & cap
		if itype == gt.GPU_IDX_U8 then
			res = gt.GPU_ERR_UNSUPPORTED
			ret
		end
		if itype ~= gt.GPU_IDX_U16 then
			if itype ~= gt.GPU_IDX_U32 then
				res = gt.GPU_ERR_INVALID
				ret
			end
		end
		cur = mem64[st + icmd.BatchStream.dwords]
		cap = mem64[st + icmd.BatchStream.cap]
		base := cap
		base = base - cur
		if base <u 5 then
			res = gt.GPU_ERR_OVERFLOW
			ret
		end
		base = mem64[st + icmd.BatchStream.base]
		// DW0: 3DSTATE_INDEX_BUFFER header (5 dwords)
		movi @cap, mi.CMD_3DSTATE_INDEX_BUFFER
		mem32[base + cur * 4] = cap
		cur = cur + 1
		// DW1: index format bits [9:8] (GPU_IDX_U16=1 -> IDX_FMT_U16, GPU_IDX_U32=2 -> IDX_FMT_U32)
		cap = mi.IDX_FMT_U16
		if itype == gt.GPU_IDX_U32 then
			cap = mi.IDX_FMT_U32
		end
		mem32[base + cur * 4] = cap
		cur = cur + 1
		// DW2..DW3: 64-bit index buffer base VA
		mem32[base + cur * 4] = va
		cur = cur + 1
		cap := va
		cap = cap >> 32
		mem32[base + cur * 4] = cap
		cur = cur + 1
		// DW4: index buffer size in bytes
		mem32[base + cur * 4] = sz
		cur = cur + 1
		mem64[st + icmd.BatchStream.dwords] = cur
		res = gt.GPU_OK
		ret
	end

// Emits Gen-aware 3DSTATE_VS (9 dw) + 3DSTATE_RASTER (5 dw) + 3DSTATE_WM (2 dw)
// + 3DSTATE_PS (12 dw) + 3DSTATE_PS_EXTRA (2 dw) = 30 dwords.
// On Xe2/Xe3 (>=200): 3DSTATE_PS enables Kernel 0 in DW1[0] with SIMD16 (DW1[1]=0) instead of DW6[0].
emit_shader_state_gen:
	do
		let st @ abi.arg0, vs_off @ abi.arg1, ps_off @ abi.arg2, cull @ abi.arg3, gen @ abi.arg4
		let base @ abi.s0, cur @ abi.s1, idx @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.lr, align 16
			if st == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			movi @t0, 0xffffffff
			cull = cull & t0
			gen = gen & t0
			t0 := vs_off
			t0 = t0 & 63
			if t0 ~= 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			t0 := ps_off
			t0 = t0 & 63
			if t0 ~= 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			cur = mem64[st + icmd.BatchStream.dwords]
			t0 = mem64[st + icmd.BatchStream.cap]
			t1 := t0
			t1 = t1 - cur
			if t1 <u 30 then
				res = gt.GPU_ERR_OVERFLOW
				goto .done
			end
			base = mem64[st + icmd.BatchStream.base]
			t0 := cur
			t0 = t0 << 2
			base = base + t0

			// Zero all 30 dwords first
			idx = 0
			t0 = 0
			while idx <u 30 do
				mem32[base + idx * 4] = t0
				idx = idx + 1
			end

			// 3DSTATE_VS (DW0..DW8)
			movi @t0, mi.CMD_3DSTATE_VS
			mem32[base] = t0
			mem32[base + 4] = vs_off
			idx := vs_off
			idx = idx >> 32
			mem32[base + 8] = idx
			if gen >=u mi.IntelGen.XE3 then
				// Xe3: DW3[5:0] Registers Per Thread = 3 (128 GRFs)
				idx = 3
				mem32[base + 12] = idx
			end
			// DW7 bit 0 = VS Enable
			idx = 1
			mem32[base + 28] = idx

			// 3DSTATE_RASTER (DW9..DW13)
			movi @idx, mi.CMD_3DSTATE_RASTER
			mem32[base + 36] = idx
			movi @idx, mi.RASTER_CULL_NONE
			if cull == gt.GPU_CULL_BACK then
				movi @idx, mi.RASTER_CULL_BACK
			elseif cull == gt.GPU_CULL_FRONT then
				movi @idx, mi.RASTER_CULL_FRONT
			end
			mem32[base + 40] = idx

			// 3DSTATE_WM (DW14..DW15)
			movi @idx, mi.CMD_3DSTATE_WM
			mem32[base + 56] = idx

			// 3DSTATE_PS (DW16..DW27)
			movi @idx, mi.CMD_3DSTATE_PS
			mem32[base + 64] = idx
			if gen >=u mi.IntelGen.XE2 then
				// Xe2/Xe3: DW1[0] = Kernel 0 Enable, DW1[1] = 0 (SIMD16)
				idx := ps_off
				idx = idx | 1
				mem32[base + 68] = idx
			else
				mem32[base + 68] = ps_off
			end
			idx := ps_off
			idx = idx >> 32
			mem32[base + 72] = idx
			if gen >=u mi.IntelGen.XE3 then
				// Xe3: DW3[5:0] Registers Per Thread = 3 (128 GRFs)
				idx = 3
				mem32[base + 76] = idx
			end
			if gen <u mi.IntelGen.XE2 then
				// Pre-Xe2: DW6 bit 0 = 8-pixel dispatch enable
				idx = 1
				mem32[base + 88] = idx
			end

			// 3DSTATE_PS_EXTRA (DW28..DW29): DW1[31] = Pixel Shader Valid
			movi @idx, mi.CMD_3DSTATE_PS_EXTRA
			mem32[base + 112] = idx
			movi @idx, 1 << 31
			mem32[base + 116] = idx

			cur = cur + 30
			mem64[st + icmd.BatchStream.dwords] = cur
			res = gt.GPU_OK
			.done:
		end
		ret
	end

// Emits 3DSTATE_VS (9 dw) + 3DSTATE_RASTER (5 dw) + 3DSTATE_WM (2 dw) + 3DSTATE_PS (12 dw) = 28 dwords.
emit_shader_state:
	do
		let st @ abi.arg0, vs_off @ abi.arg1, ps_off @ abi.arg2, cull @ abi.arg3
		let base @ abi.arg4, idx @ abi.arg5
		let cur @ abi.t0, cap @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		movi @cap, 0xffffffff
		cull = cull & cap
		cap := vs_off
		cap = cap & 63
		if cap ~= 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		cap := ps_off
		cap = cap & 63
		if cap ~= 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		cur = mem64[st + icmd.BatchStream.dwords]
		cap = mem64[st + icmd.BatchStream.cap]
		base := cap
		base = base - cur
		if base <u 28 then
			res = gt.GPU_ERR_OVERFLOW
			ret
		end
		base = mem64[st + icmd.BatchStream.base]
		cap := cur
		cap = cap << 2
		base = base + cap

		// Zero all 28 dwords first
		idx = 0
		cap = 0
		while idx <u 28 do
			mem32[base + idx * 4] = cap
			idx = idx + 1
		end

		// 3DSTATE_VS (DW0..DW8)
		movi @cap, mi.CMD_3DSTATE_VS
		mem32[base] = cap
		mem32[base + 4] = vs_off
		idx := vs_off
		idx = idx >> 32
		mem32[base + 8] = idx
		// DW7 bit 0 = VS Enable
		idx = 1
		mem32[base + 28] = idx

		// 3DSTATE_RASTER (DW9..DW13)
		movi @idx, mi.CMD_3DSTATE_RASTER
		mem32[base + 36] = idx
		movi @idx, mi.RASTER_CULL_NONE
		if cull == gt.GPU_CULL_BACK then
			movi @idx, mi.RASTER_CULL_BACK
		elseif cull == gt.GPU_CULL_FRONT then
			movi @idx, mi.RASTER_CULL_FRONT
		end
		mem32[base + 40] = idx

		// 3DSTATE_WM (DW14..DW15)
		movi @idx, mi.CMD_3DSTATE_WM
		mem32[base + 56] = idx

		// 3DSTATE_PS (DW16..DW27)
		movi @idx, mi.CMD_3DSTATE_PS
		mem32[base + 64] = idx
		mem32[base + 68] = ps_off
		idx := ps_off
		idx = idx >> 32
		mem32[base + 72] = idx
		// DW22 (PS DW6) bit 0 = 8-pixel dispatch enable
		idx = 1
		mem32[base + 88] = idx

		cur = cur + 28
		mem64[st + icmd.BatchStream.dwords] = cur
		res = gt.GPU_OK
		ret
	end

// Emits 7-dword Gen12/Xe 3DPRIMITIVE command (DW1 bit 8 = RANDOM/indexed).
emit_primitive:
	do
		let st @ abi.arg0, draw @ abi.arg1, base @ abi.arg2, val @ abi.arg3
		let cur @ abi.t0, cap @ abi.t1, res @ abi.ret0
		if st == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		if draw == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		cur = mem64[st + icmd.BatchStream.dwords]
		cap = mem64[st + icmd.BatchStream.cap]
		base := cap
		base = base - cur
		if base <u 7 then
			res = gt.GPU_ERR_OVERFLOW
			ret
		end
		base = mem64[st + icmd.BatchStream.base]
		// DW0: 3DPRIMITIVE header (7 dwords)
		movi @cap, mi.CMD_3DPRIMITIVE_HDR
		mem32[base + cur * 4] = cap
		cur = cur + 1
		// DW1: topology[5:0] | vertex_access_type[8]
		cap = mem32[draw + DrawDesc.topology]
		cap = cap & 0x3f
		val = mem32[draw + DrawDesc.indexed]
		if val ~= 0 then
			cap = cap | mi.PRIM_ACCESS_RANDOM
		end
		mem32[base + cur * 4] = cap
		cur = cur + 1
		// DW2: Vertex Count Per Instance
		val = mem32[draw + DrawDesc.vertex_count]
		mem32[base + cur * 4] = val
		cur = cur + 1
		// DW3: Start Vertex Location
		val = mem32[draw + DrawDesc.start_vertex]
		mem32[base + cur * 4] = val
		cur = cur + 1
		// DW4: Instance Count
		val = mem32[draw + DrawDesc.instance_count]
		if val == 0 then
			val = 1
		end
		mem32[base + cur * 4] = val
		cur = cur + 1
		// DW5: Start Instance Location
		val = mem32[draw + DrawDesc.start_instance]
		mem32[base + cur * 4] = val
		cur = cur + 1
		// DW6: Base Vertex Location
		val = mem32[draw + DrawDesc.base_vertex]
		mem32[base + cur * 4] = val
		cur = cur + 1
		mem64[st + icmd.BatchStream.dwords] = cur
		res = gt.GPU_OK
		ret
	end

// Emits Gen-aware 3DSTATE_DEPTH_BUFFER (D32_FLOAT, 2D, depth write enabled):
//   Gen12.5/12.7 (125, 127): 10 dwords (0x78050008), DW6 = DEPTH_TILE4.
//   Gen8..12.0 & Xe2/Xe3: 8 dwords (0x78050006); Xe2/Xe3 sets DW6 = DEPTH_TILE4.
//   Gen8/Gen9 (<120): Format in DW1[20:18], Width in DW4[17:4], Height in DW4[31:18].
//   Gen12+ (>=120): Format in DW1[26:24], Width in DW4[14:1], Height in DW4[30:17].
emit_depth_buffer_gen:
	do
		let st @ abi.arg0, va @ abi.arg1, w @ abi.arg2, h @ abi.arg3, gen @ abi.arg4, mocs @ abi.arg5
		let base @ abi.s0, cur @ abi.s1, total_dw @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, abi.lr, align 16
			if st == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if va == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			movi @t0, 0xffffffff
			w = w & t0
			h = h & t0
			gen = gen & t0
			mocs = mocs & 0x3f
			if w == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if h == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if gen == mi.IntelGen.GEN125 then
				total_dw = 10
			elseif gen == mi.IntelGen.GEN127 then
				total_dw = 10
			else
				total_dw = 8
			end

			cur = mem64[st + icmd.BatchStream.dwords]
			t0 = mem64[st + icmd.BatchStream.cap]
			t0 = t0 - cur
			if t0 <u total_dw then
				res = gt.GPU_ERR_OVERFLOW
				goto .done
			end
			base = mem64[st + icmd.BatchStream.base]

			// DW0: 3DSTATE_DEPTH_BUFFER header (8 or 10 dwords)
			if total_dw == 10 then
				movi @t0, mi.CMD_3DSTATE_DEPTH_BUFFER_XE
			else
				movi @t0, mi.CMD_3DSTATE_DEPTH_BUFFER
			end
			mem32[base + cur * 4] = t0
			cur = cur + 1

			// DW1: SURFTYPE_2D(1<<29) | DepthWriteEnable(1<<28) | Format=D32_FLOAT | (pitch-1)[17:0]
			t0 := w
			t0 = t0 << 2
			if gen >=u mi.IntelGen.GEN125 then
				t0 = t0 + 127
				t0 = t0 & -128
			end
			t0 = t0 - 1
			movi @t1, 0x3ffff
			t0 = t0 & t1
			if gen <u mi.IntelGen.GEN12 then
				movi @t1, (1 << 29) | (1 << 28) | (1 << 18)
			else
				movi @t1, (1 << 29) | (1 << 28) | mi.DEPTH_FMT_D32_FLOAT
			end
			t0 = t0 | t1
			mem32[base + cur * 4] = t0
			cur = cur + 1

			// DW2..DW3: 64-bit depth surface base VA
			mem32[base + cur * 4] = va
			cur = cur + 1
			t0 := va
			t0 = t0 >> 32
			mem32[base + cur * 4] = t0
			cur = cur + 1

			// DW4: Width-1 & Height-1 (Gen8/9: [17:4] & [31:18]; Gen12+: [14:1] & [30:17])
			t0 := w
			t0 = t0 - 1
			t0 = t0 & 0x3fff
			t1 := h
			t1 = t1 - 1
			t1 = t1 & 0x3fff
			if gen <u mi.IntelGen.GEN12 then
				t0 = t0 << 4
				t1 = t1 << 18
			else
				t0 = t0 << 1
				t1 = t1 << 17
			end
			t0 = t0 | t1
			mem32[base + cur * 4] = t0
			cur = cur + 1

			// DW5: MOCS [6:0] = (mocs & 0x3f) << 1
			t0 := mocs
			t0 = t0 << 1
			mem32[base + cur * 4] = t0
			cur = cur + 1

			// DW6: Tiled Mode = TILE4 (3<<30) on Gen12.5+/Xe2+
			if gen >=u mi.IntelGen.GEN125 then
				movi @t0, mi.DEPTH_TILE4
			else
				t0 = 0
			end
			mem32[base + cur * 4] = t0
			cur = cur + 1

			// DW7: 0
			t0 = 0
			mem32[base + cur * 4] = t0
			cur = cur + 1

			// DW8..DW9 (Gen12.5/12.7 10-dword packet): 0
			if total_dw == 10 then
				mem32[base + cur * 4] = t0
				cur = cur + 1
				mem32[base + cur * 4] = t0
				cur = cur + 1
			end

			mem64[st + icmd.BatchStream.dwords] = cur
			res = gt.GPU_OK
			.done:
		end
		ret
	end

// Emits 8-dword Gen12 3DSTATE_DEPTH_BUFFER (D32_FLOAT, 2D, depth write enabled).
emit_depth_buffer:
	do
		let gen @ abi.arg4, mocs @ abi.arg5
		gen = mi.IntelGen.GEN12
		mocs = mi.MOCS_GEN12_WB
		tail_invoke emit_depth_buffer_gen
	end

// Writes a 64-byte Gen12/Xe RENDER_SURFACE_STATE for a GpuRenderPass color target
// (RGBA8, BGRA8, RGBA16F, or R32_UINT). Rejects GPU_COLOR_NONE with GPU_ERR_INVALID.
write_rt_surface_state:
	do
		let out @ abi.arg0, pass @ abi.arg1, fmt @ abi.arg2, val @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		if out == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		if pass == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		t0 = mem32[pass + gt.GpuRenderPass.color_swap]
		if t0 == gt.GPU_COLOR_RGBA8 then
			movi @fmt, mi.SURF_FMT_R8G8B8A8_UNORM
		elseif t0 == gt.GPU_COLOR_BGRA8 then
			movi @fmt, mi.SURF_FMT_B8G8R8A8_UNORM
		elseif t0 == gt.GPU_COLOR_RGBA16F then
			movi @fmt, 0x040 << 18
		elseif t0 == gt.GPU_COLOR_R32_UINT then
			movi @fmt, 0x0d7 << 18
		else
			res = gt.GPU_ERR_INVALID
			ret
		end
		t1 = mem64[pass + gt.GpuRenderPass.color_gpu_va]
		if t1 == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		// Zero 64B RenderSurfaceState
		t0 = 0
		val = 0
		while t0 <u 16 do
			mem32[out + t0 * 4] = val
			t0 = t0 + 1
		end
		// DW0: SurfaceType=2D | SurfaceFormat | VALIGN_4 | HALIGN_4
		movi @val, mi.SURF_TYPE_2D | mi.SURF_VALIGN_4 | mi.SURF_HALIGN_4
		val = val | fmt
		mem32[out + mi.RenderSurfaceState.dw0] = val
		// DW1: valid MOCS in bits [30:25] (MOCS_GEN12_WB=2 is WB on Gen9/11/12.0/MTL)
		movi @val, mi.MOCS_GEN12_WB << 25
		mem32[out + mi.RenderSurfaceState.dw1] = val
		// DW2: Height-1[29:16] | Width-1[13:0]
		t0 = mem32[pass + gt.GpuRenderPass.width]
		if t0 == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		val = mem32[pass + gt.GpuRenderPass.height]
		if val == 0 then
			res = gt.GPU_ERR_INVALID
			ret
		end
		t0 = t0 - 1
		t0 = t0 & 0x3fff
		val = val - 1
		val = val & 0x3fff
		val = val << 16
		val = val | t0
		mem32[out + mi.RenderSurfaceState.dw2] = val
		// DW3: (SurfacePitch - 1) & 0x3ffff (explicit color_pitch or width * bpp)
		val = mem32[pass + gt.GpuRenderPass.color_pitch]
		if val == 0 then
			val = mem32[pass + gt.GpuRenderPass.width]
			t0 = mem32[pass + gt.GpuRenderPass.color_swap]
			if t0 == gt.GPU_COLOR_RGBA16F then
				val = val << 3
			else
				val = val << 2
			end
		end
		val = val - 1
		movi @t0, 0x3ffff
		val = val & t0
		mem32[out + mi.RenderSurfaceState.dw3] = val
		// DW7: Identity Shader Channel Select RGBA (0x09770000)
		movi @val, mi.SURF_SCS_RGBA
		mem32[out + mi.RenderSurfaceState.dw7] = val
		// DW8..DW9: 64-bit SurfaceBaseAddress
		mem32[out + mi.RenderSurfaceState.dw8] = t1
		t1 = t1 >> 32
		mem32[out + mi.RenderSurfaceState.dw9] = t1
		res = gt.GPU_OK
		ret
	end

// Gen-aware portable GpuRenderPass emitter (atomic: restores BatchStream.dwords on error/overflow).
//   gen < 90:  PIPELINE_SELECT_3D_GEN8 (0x69040000)
//   gen < 200: PIPELINE_SELECT_3D (0x69040300); omitted on Xe2/Xe3 (>= 200).
//   Uses emit_depth_buffer_gen, emit_shader_state_gen, emit_viewport_pointers, and emit_pipe_control_gen.
emit_render_pass_gen:
	do
		let p_st @ abi.arg0, p_pass @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let st @ abi.s0, pass @ abi.s1, gen @ abi.s2, saved_dw @ abi.s3
		let t0 @ abi.t0, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, locals(vb: VertexBufferDesc, draw: DrawDesc), align 16
			if p_st == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if p_pass == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			movi @t0, 0xffffffff
			a2 = a2 & t0
			st := p_st
			pass := p_pass
			gen := a2
			saved_dw = mem64[st + icmd.BatchStream.dwords]

			// Validate color_swap (RGBA8, BGRA8, RGBA16F, R32_UINT, or COLOR_NONE depth-only)
			t0 = mem32[pass + gt.GpuRenderPass.color_swap]
			movi @a2, gt.GPU_COLOR_NONE
			if t0 == a2 then
				t0 = mem64[pass + gt.GpuRenderPass.depth_gpu_va]
				if t0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .rollback
				end
			elseif t0 >u gt.GPU_COLOR_R32_UINT then
				res = gt.GPU_ERR_INVALID
				goto .rollback
			end

			// PIPELINE_SELECT_3D: Gen8 = 0x69040000, Gen9..Gen12.7 = 0x69040300, omitted on Xe2/Xe3
			if gen <u mi.IntelGen.XE2 then
				p_st := st
				if gen <u mi.IntelGen.GEN9 then
					movi @p_pass, mi.CMD_PIPELINE_SELECT_3D_GEN8
				else
					movi @p_pass, mi.CMD_PIPELINE_SELECT_3D
				end
				invoke icmd.emit_dword
				if res ~= 0 then
					goto .rollback
				end
			end

			// Emit Gen-aware 3DSTATE_DEPTH_BUFFER (D32_FLOAT) when depth_gpu_va != 0
			p_pass = mem64[pass + gt.GpuRenderPass.depth_gpu_va]
			if p_pass ~= 0 then
				p_st := st
				a2 = mem32[pass + gt.GpuRenderPass.width]
				a3 = mem32[pass + gt.GpuRenderPass.height]
				a4 := gen
				if gen <u mi.IntelGen.GEN9 then
					a5 = 0x3c
				elseif gen <u mi.IntelGen.GEN12 then
					a5 = mi.MOCS_GEN9_WB
				elseif gen <u mi.IntelGen.GEN125 then
					a5 = mi.MOCS_GEN12_WB
				elseif gen == mi.IntelGen.GEN127 then
					a5 = mi.MOCS_MTL_WB
				elseif gen <u mi.IntelGen.XE2 then
					a5 = mi.MOCS_DG2_WB
				else
					a5 = mi.MOCS_XE2_WB
				end
				invoke emit_depth_buffer_gen
				if res ~= 0 then
					goto .rollback
				end
			end

			// Emit Gen-aware VS/RASTER/WM/PS/PS_EXTRA state
			p_st := st
			p_pass = mem64[pass + gt.GpuRenderPass.vs_gpu_va]
			a2 = mem64[pass + gt.GpuRenderPass.fs_gpu_va]
			a3 = mem32[pass + gt.GpuRenderPass.cull_mode]
			a4 := gen
			invoke emit_shader_state_gen
			if res ~= 0 then
				goto .rollback
			end

			// Emit viewport state pointers (CC + SF_CLIP at offset 0)
			p_st := st
			p_pass = 0
			a2 = 0
			invoke emit_viewport_pointers
			if res ~= 0 then
				goto .rollback
			end

			// Bind vertex buffer if non-zero
			t0 = mem64[pass + gt.GpuRenderPass.vb_gpu_va]
			if t0 ~= 0 then
				mem64[stack + frame.vb + VertexBufferDesc.gpu_va] = t0
				t0 = mem32[pass + gt.GpuRenderPass.vb_stride]
				mem32[stack + frame.vb + VertexBufferDesc.stride] = t0
				t0 = mem32[pass + gt.GpuRenderPass.vertex_count]
				a2 = mem32[pass + gt.GpuRenderPass.vb_stride]
				t0 = t0 * a2
				mem32[stack + frame.vb + VertexBufferDesc.size_bytes] = t0
				t0 = 0
				mem32[stack + frame.vb + VertexBufferDesc.slot] = t0
				mem32[stack + frame.vb + VertexBufferDesc._pad0] = t0
				p_st := st
				addr_stack @p_pass, frame.vb
				invoke emit_vertex_buffer
				if res ~= 0 then
					goto .rollback
				end
			end

			// Bind index buffer if present (validate non-zero VA; U16 -> <<1, U32 -> <<2)
			t0 = mem32[pass + gt.GpuRenderPass.idx_type]
			if t0 ~= gt.GPU_IDX_NONE then
				p_pass = mem64[pass + gt.GpuRenderPass.idx_gpu_va]
				if p_pass == 0 then
					res = gt.GPU_ERR_INVALID
					goto .rollback
				end
				a2 = mem32[pass + gt.GpuRenderPass.vertex_count]
				if t0 == gt.GPU_IDX_U16 then
					a2 = a2 << 1
				elseif t0 == gt.GPU_IDX_U32 then
					a2 = a2 << 2
				elseif t0 == gt.GPU_IDX_U8 then
					res = gt.GPU_ERR_UNSUPPORTED
					goto .rollback
				else
					res = gt.GPU_ERR_INVALID
					goto .rollback
				end
				p_st := st
				a3 := t0
				invoke emit_index_buffer
				if res ~= 0 then
					goto .rollback
				end
			end

			// Emit 3DPRIMITIVE unless STATE_ONLY
			t0 = mem32[pass + gt.GpuRenderPass.pass_flags]
			t0 = t0 & gt.GPU_PASS_STATE_ONLY
			if t0 == 0 then
				t0 = mi.PrimTopology.TRILIST
				mem32[stack + frame.draw + DrawDesc.topology] = t0
				t0 = mem32[pass + gt.GpuRenderPass.vertex_count]
				mem32[stack + frame.draw + DrawDesc.vertex_count] = t0
				t0 = 1
				mem32[stack + frame.draw + DrawDesc.instance_count] = t0
				t0 = 0
				mem32[stack + frame.draw + DrawDesc.start_vertex] = t0
				mem32[stack + frame.draw + DrawDesc.start_instance] = t0
				mem32[stack + frame.draw + DrawDesc.base_vertex] = t0
				mem32[stack + frame.draw + DrawDesc._pad0] = t0
				t0 = mem32[pass + gt.GpuRenderPass.idx_type]
				if t0 ~= gt.GPU_IDX_NONE then
					t0 = 1
				else
					t0 = 0
				end
				mem32[stack + frame.draw + DrawDesc.indexed] = t0
				p_st := st
				addr_stack @p_pass, frame.draw
				invoke emit_primitive
				if res ~= 0 then
					goto .rollback
				end
			end

			// Optional Gen-aware post-pass PIPE_CONTROL flush
			t0 = mem32[pass + gt.GpuRenderPass.pass_flags]
			t0 = t0 & gt.GPU_PASS_NO_FLUSH
			if t0 == 0 then
				p_st := st
				movi @p_pass, mi.PC_GFX_FLUSH_FLAGS
				a2 = 0
				a3 = 0
				a4 = 0
				a5 := gen
				invoke icmd.emit_pipe_control_gen
				if res ~= 0 then
					goto .rollback
				end
			end

			res = gt.GPU_OK
			goto .done

			.rollback:
			mem64[st + icmd.BatchStream.dwords] = saved_dw
			.done:
		end
		ret
	end

// High-level portable GpuRenderPass emitter (atomic: restores BatchStream.dwords on error/overflow).
emit_render_pass:
	do
		let p_st @ abi.arg0, p_pass @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let st @ abi.s0, pass @ abi.s1, saved_dw @ abi.s2
		let t0 @ abi.t0, res @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, abi.lr, locals(vb: VertexBufferDesc, draw: DrawDesc), align 16
			if p_st == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			if p_pass == 0 then
				res = gt.GPU_ERR_INVALID
				goto .done
			end
			st := p_st
			pass := p_pass
			saved_dw = mem64[st + icmd.BatchStream.dwords]

			// Validate color_swap (RGBA8, BGRA8, RGBA16F, R32_UINT, or COLOR_NONE depth-only)
			t0 = mem32[pass + gt.GpuRenderPass.color_swap]
			movi @a2, gt.GPU_COLOR_NONE
			if t0 == a2 then
				t0 = mem64[pass + gt.GpuRenderPass.depth_gpu_va]
				if t0 == 0 then
					res = gt.GPU_ERR_INVALID
					goto .rollback
				end
			elseif t0 >u gt.GPU_COLOR_R32_UINT then
				res = gt.GPU_ERR_INVALID
				goto .rollback
			end

			invoke emit_pipeline_3d
			if res ~= 0 then
				goto .rollback
			end

			// Emit 3DSTATE_DEPTH_BUFFER (D32_FLOAT) when depth_gpu_va != 0
			p_pass = mem64[pass + gt.GpuRenderPass.depth_gpu_va]
			if p_pass ~= 0 then
				p_st := st
				a2 = mem32[pass + gt.GpuRenderPass.width]
				a3 = mem32[pass + gt.GpuRenderPass.height]
				invoke emit_depth_buffer
				if res ~= 0 then
					goto .rollback
				end
			end

			// Emit VS/PS/RASTER/WM state
			p_st := st
			p_pass = mem64[pass + gt.GpuRenderPass.vs_gpu_va]
			a2 = mem64[pass + gt.GpuRenderPass.fs_gpu_va]
			a3 = mem32[pass + gt.GpuRenderPass.cull_mode]
			invoke emit_shader_state
			if res ~= 0 then
				goto .rollback
			end

			// Bind vertex buffer if non-zero
			t0 = mem64[pass + gt.GpuRenderPass.vb_gpu_va]
			if t0 ~= 0 then
				mem64[stack + frame.vb + VertexBufferDesc.gpu_va] = t0
				t0 = mem32[pass + gt.GpuRenderPass.vb_stride]
				mem32[stack + frame.vb + VertexBufferDesc.stride] = t0
				t0 = mem32[pass + gt.GpuRenderPass.vertex_count]
				a2 = mem32[pass + gt.GpuRenderPass.vb_stride]
				t0 = t0 * a2
				mem32[stack + frame.vb + VertexBufferDesc.size_bytes] = t0
				t0 = 0
				mem32[stack + frame.vb + VertexBufferDesc.slot] = t0
				mem32[stack + frame.vb + VertexBufferDesc._pad0] = t0
				p_st := st
				addr_stack @p_pass, frame.vb
				invoke emit_vertex_buffer
				if res ~= 0 then
					goto .rollback
				end
			end

			// Bind index buffer if present (validate non-zero VA; U16 -> <<1, U32 -> <<2)
			t0 = mem32[pass + gt.GpuRenderPass.idx_type]
			if t0 ~= gt.GPU_IDX_NONE then
				p_pass = mem64[pass + gt.GpuRenderPass.idx_gpu_va]
				if p_pass == 0 then
					res = gt.GPU_ERR_INVALID
					goto .rollback
				end
				a2 = mem32[pass + gt.GpuRenderPass.vertex_count]
				if t0 == gt.GPU_IDX_U16 then
					a2 = a2 << 1
				elseif t0 == gt.GPU_IDX_U32 then
					a2 = a2 << 2
				elseif t0 == gt.GPU_IDX_U8 then
					res = gt.GPU_ERR_UNSUPPORTED
					goto .rollback
				else
					res = gt.GPU_ERR_INVALID
					goto .rollback
				end
				p_st := st
				a3 := t0
				invoke emit_index_buffer
				if res ~= 0 then
					goto .rollback
				end
			end

			// Emit 3DPRIMITIVE unless STATE_ONLY
			t0 = mem32[pass + gt.GpuRenderPass.pass_flags]
			t0 = t0 & gt.GPU_PASS_STATE_ONLY
			if t0 == 0 then
				t0 = mi.PrimTopology.TRILIST
				mem32[stack + frame.draw + DrawDesc.topology] = t0
				t0 = mem32[pass + gt.GpuRenderPass.vertex_count]
				mem32[stack + frame.draw + DrawDesc.vertex_count] = t0
				t0 = 1
				mem32[stack + frame.draw + DrawDesc.instance_count] = t0
				t0 = 0
				mem32[stack + frame.draw + DrawDesc.start_vertex] = t0
				mem32[stack + frame.draw + DrawDesc.start_instance] = t0
				mem32[stack + frame.draw + DrawDesc.base_vertex] = t0
				mem32[stack + frame.draw + DrawDesc._pad0] = t0
				t0 = mem32[pass + gt.GpuRenderPass.idx_type]
				if t0 ~= gt.GPU_IDX_NONE then
					t0 = 1
				else
					t0 = 0
				end
				mem32[stack + frame.draw + DrawDesc.indexed] = t0
				p_st := st
				addr_stack @p_pass, frame.draw
				invoke emit_primitive
				if res ~= 0 then
					goto .rollback
				end
			end

			// Optional post-pass PIPE_CONTROL flush
			t0 = mem32[pass + gt.GpuRenderPass.pass_flags]
			t0 = t0 & gt.GPU_PASS_NO_FLUSH
			if t0 == 0 then
				p_st := st
				movi @p_pass, mi.PC_GFX_FLUSH_FLAGS
				a2 = 0
				a3 = 0
				a4 = 0
				invoke icmd.emit_pipe_control
				if res ~= 0 then
					goto .rollback
				end
			end

			res = gt.GPU_OK
			goto .done

			.rollback:
			mem64[st + icmd.BatchStream.dwords] = saved_dw
			.done:
		end
		ret
	end

end
