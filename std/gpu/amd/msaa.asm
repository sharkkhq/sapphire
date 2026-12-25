// GFX10.3 RGBA8, no compression or metadata. Emit msaa.text only.
// Emitters append to pm4.AmdPm4Stream and return 1 on success, 0 without
// modifying the stream on failure. All arguments occupy native GP slots.
module_version 1, 0, 0
import "pm4.asm" as pm4
import "gfx10_3d_regs.asm" as reg
import "gfx10_regs.asm" as events

_STATE = 29
_COLOR = 18
_PASS = _STATE + 7 + 5 + 4
_RESOLVE = 4 + 2 * _PASS + 3 * _COLOR + 28 + 3 + 8
_LINEAR = 16
_SET = 0xc0016900
_RGBA = (reg.COLOR_8_8_8_8 << reg.CB_COLOR0_INFO_FORMAT_SHIFT) | reg.CB_COLOR0_INFO_BLEND_CLAMP_MASK | reg.CB_COLOR0_INFO_SIMPLE_FLOAT_MASK
_IMAGE = 1 | (1 << reg.CB_COLOR0_ATTRIB3_RESOURCE_TYPE_SHIFT) | (1 << reg.CB_COLOR0_ATTRIB3_RESOURCE_LEVEL_SHIFT)
// On GFX10.3 ATTRIB.TILE_MODE_INDEX is legacy. MSAA needs render-optimized
// 64 KiB blocks in ATTRIB3.COLOR_SW_MODE, not a linear surface.
_RENDER = _IMAGE | (27 << reg.CB_COLOR0_ATTRIB3_COLOR_SW_MODE_SHIFT)

// Only emit_msaa_resolve requires the extended stream. The prefix is a
// pm4.AmdPm4Stream. All GPU resources must be disjoint and live until EOP.
// scratch: msaa_surface_bytes(width,height,4,1), 64 KiB aligned.
// texture: 64-byte, 16-aligned block: nearest-clamp T#/S# for scratch
// (RGBA8, word3 SW_MODE=27, word4=0), plus private fence at byte 48.
// shader_va: upload `emit msaa.detile as amd_rdna2`, aligned to 256.
struct ResolveStream
	commands: pm4.AmdPm4Stream
	scratch: u64
	texture_va: u64
	shader_va: u64
end
assert ResolveStream.SIZE == 48

// The CB has already averaged all samples. This is a 1:1 layout copy.
shader fragment detile
	texture tex0 @ 0
	v4 = bary(0)
	v5 = bary_last(1)
	(v0, v1, v2, v3) = sample2d(tex0, v4, v5)
	end_shader
end

// hydro: function msaa_surface_bytes(width: u64, height: u64, bpp: u64, samples: u64): u64
contract msaa_surface_bytes
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function emit_msaa_state(stream: ptr, samples: u64): u64
contract emit_msaa_state
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function emit_msaa_color0(stream: ptr, address: u64, width: u64, height: u64, samples: u64): u64
if_abi win64_x64
	contract emit_msaa_color0
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs abi.ret0
		clobbers abi.volatile_gp, flags
		stack_max 80
		stack_net 0
	end
else
	contract emit_msaa_color0
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs abi.ret0
		clobbers abi.volatile_gp, flags
		stack_max 80
		stack_net 0
	end

end

// Bind fullscreen triangle VS/VB (param0.xy = normalized top-left UV),
// non-discarding FP16_ABGR PS, viewport and scissor; disable depth, stencil
// and blending. Reserve at least detile.FULLREGS PS VGPRs and six user SGPRs.
// The final draw leaves the linear destination and detile PS bound.
// hydro: function emit_msaa_resolve(stream: ptr, source: u64, destination: u64, width: u64, height: u64, pitch: u64, samples: u64): u64
if_arch aarch64
	contract emit_msaa_resolve
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.arg6
		outputs abi.ret0
		clobbers abi.volatile_gp, flags
		stack_max 112
		stack_net 0
	end
elseif_abi win64_x64
	contract emit_msaa_resolve
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs abi.ret0
		clobbers abi.volatile_gp, flags
		stack_max 112
		stack_net 0
	end
else
	contract emit_msaa_resolve
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs abi.ret0
		clobbers abi.volatile_gp, flags
		stack_max 112
		stack_net 0
	end

end

contract _space
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract _state
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract _color
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract _draw
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract _barrier
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract _flush
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

region text, align=16
msaa_surface_bytes: // advise:ignore prefix-stutter
	do
		let w @ abi.arg0, h @ abi.arg1, bytes @ abi.arg2, n @ abi.arg3, tmp @ abi.t0, result @ abi.ret0
		w -= 1
		h -= 1
		movi @tmp, 16384
		if w >=u tmp then
			goto .bad
		end
		if h >=u tmp then
			goto .bad
		end
		tmp := bytes
		tmp >>= 32
		if tmp ~= 0 then
			goto .bad
		end
		if n >u 8 then
			goto .bad
		end
		tmp := n
		tmp -= 1
		tmp &= n
		if tmp ~= 0 then
			goto .bad
		end
		w >>= 7
		w += 1
		h >>= 7
		h += 1
		w *= h
		w *= bytes
		w *= n
		w += 3
		w >>= 2
		w <<= 16
		result := w
		ret
		.bad:
		result = 0
		ret
	end

// Validate sample count and reserve the entire sequence before any stores.
_space:
	do
		let stream @ abi.arg0, n @ abi.arg1, count @ abi.arg2, used @ abi.arg3, tmp @ abi.t0, base @ abi.t1, result @ abi.ret0
		if stream == 0 then
			goto .bad
		end
		if n == 0 then
			goto .bad
		end
		if n >u 8 then
			goto .bad
		end
		tmp := n
		tmp -= 1
		tmp &= n
		if tmp ~= 0 then
			goto .bad
		end
		base = mem64[stream + pm4.AmdPm4Stream.base]
		if base == 0 then
			goto .bad
		end
		used = mem64[stream + pm4.AmdPm4Stream.dwords]
		tmp = mem64[stream + pm4.AmdPm4Stream.cap]
		if used >u tmp then
			goto .bad
		end
		tmp -= used
		if count >u tmp then
			goto .bad
		end
		count += used
		tmp := count
		tmp >>= 62
		if tmp ~= 0 then
			goto .bad
		end
		mem64[stream + pm4.AmdPm4Stream.dwords] = count
		used <<= 2
		base += used
		result := base
		ret
		.bad:
		result = 0
		ret
	end

emit_msaa_state:
	do
		let p @ abi.arg0, n @ abi.arg1, count @ abi.arg2, saved @ abi.s0, result @ abi.ret0
		frame save abi.lr, abi.s0, align 16
			saved := n
			count = _STATE
			invoke _space
			if result ~= 0 then
				p := result
				n := saved
				invoke _state
				result = 1
			end
		end
		ret
	end

_state:
	do
		let p @ abi.arg0, n @ abi.arg1, lo @ abi.arg2, hi @ abi.arg3, tmp @ abi.t0, config @ abi.t1, result @ abi.ret0
		lo = 0
		hi = 0
		config = 0x10
		// Each byte is signed Y:X in sixteenths relative to pixel center.
		match n
			when 2 then
				movi @lo, 0xcc44
				movi @config, 0x108011
			when 4 then
				movi @lo, 0x622ae6ae
				movi @config, 0x20c012
			when 8 then
				movi @lo, 0xbd153fd1
				movi @hi, 0x9773f95b
				movi @config, 0x30e013
		end
		movi @tmp, _SET
		mem32[p] = tmp:32
		mem32[p + 12] = tmp:32
		mem32[p + 24] = tmp:32
		tmp = (reg.PA_SC_AA_CONFIG - 0x28000) >> 2
		mem32[p + 4] = tmp:32
		mem32[p + 8] = config:32
		tmp = (reg.DB_EQAA - 0x28000) >> 2
		mem32[p + 16] = tmp:32
		config &= 7
		movi @tmp, 0x170000
		tmp |= config
		mem32[p + 20] = tmp:32
		tmp = (reg.PA_SC_MODE_CNTL_0 - 0x28000) >> 2
		mem32[p + 28] = tmp:32
		tmp = 2
		if n >u 1 then
			tmp = 3
		end
		mem32[p + 32] = tmp:32
		movi @tmp, 0xc0126900
		mem32[p + 36] = tmp:32
		tmp = (0x28bf8 - 0x28000) >> 2
		mem32[p + 40] = tmp:32
		p += 44
		n = 4
		tmp = 0
		while n ~= 0 do
			mem32[p] = lo:32
			mem32[p + 4] = hi:32
			mem64[p + 8] = tmp
			p += 16
			n -= 1
		end
		movi @tmp, -1
		mem64[p] = tmp
		p += 8
		result := p
		ret
	end

// Zero selects tiled COLOR1; _LINEAR selects single-sample linear COLOR0.
_color:
	do
		let p @ abi.arg0, address @ abi.arg1, dims @ abi.arg2, n @ abi.arg3, tmp @ abi.t0, slot @ abi.t1, result @ abi.ret0
		movi @tmp, _SET
		mem32[p] = tmp:32
		mem32[p + 12] = tmp:32
		mem32[p + 48] = tmp:32
		mem32[p + 60] = tmp:32
		movi @tmp, 0xc0046900
		mem32[p + 24] = tmp:32
		slot = 0
		if n == 0 then
			slot = 1
		end
		tmp = (reg.CB_COLOR0_BASE_EXT - 0x28000) >> 2
		tmp += slot
		mem32[p + 16] = tmp:32
		tmp += 32
		mem32[p + 52] = tmp:32
		tmp += 8
		mem32[p + 64] = tmp:32
		if slot ~= 0 then
			slot = 15
		end
		tmp = (reg.CB_COLOR0_BASE - 0x28000) >> 2
		tmp += slot
		mem32[p + 4] = tmp:32
		tmp += 3
		mem32[p + 28] = tmp:32
		address >>= 8
		mem32[p + 8] = address:32
		address >>= 32
		mem32[p + 20] = address:32
		tmp = 0
		mem32[p + 32] = tmp:32
		mem32[p + 44] = tmp:32
		movi @tmp, _RGBA
		mem32[p + 36] = tmp:32
		mem32[p + 56] = dims:32
		tmp = 0
		movi @slot, _RENDER
		if n == _LINEAR then
			movi @slot, _IMAGE
		elseif n ~= 0 then
			tmp = 22
			movi @dims, 0x9000
			while n >u 1 do
				tmp += dims
				n >>= 1
			end
		end
		mem32[p + 40] = tmp:32
		mem32[p + 68] = slot:32
		p += 72
		result := p
		ret
	end

emit_msaa_color0:
	if_abi win64_x64
		mov r10, [rsp + 40]
	else
		do
			let saved @ abi.t0, samples @ abi.arg4
			saved := samples
		end
	end
	do
		let p @ abi.arg0, address @ abi.arg1, w @ abi.arg2, h @ abi.arg3, tmp @ abi.t0, result @ abi.ret0
		let va @ abi.s0, dims @ abi.s1, n @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			n := tmp
			va := address
			if va == 0 then
				goto .bad
			end
			tmp := va
			tmp >>= 48
			if tmp ~= 0 then
				goto .bad
			end
			tmp := va
			tmp <<= 48
			if tmp ~= 0 then
				goto .bad
			end
			w -= 1
			h -= 1
			movi @tmp, 16384
			if w >=u tmp then
				goto .bad
			end
			if h >=u tmp then
				goto .bad
			end
			dims := w
			dims <<= 14
			dims |= h
			address := n
			w = _COLOR
			invoke _space
			if result == 0 then
				goto .bad
			end
			p := result
			address := va
			w := dims
			h := n
			invoke _color
			result = 1
			goto .done
			.bad:
			result = 0
			.done:
		end
		ret
	end

_flush:
	do
		let p @ abi.arg0, tmp @ abi.t0, result @ abi.ret0
		movi @tmp, 0xc0004600
		mem32[p] = tmp:32
		mem32[p + 8] = tmp:32
		tmp = 0x400 | events.PS_PARTIAL_FLUSH
		mem32[p + 4] = tmp:32
		tmp = events.FLUSH_AND_INV_CB_PIXEL_DATA
		mem32[p + 12] = tmp:32
		p += 16
		result := p
		ret
	end

// A release with discarded data alone does not stall the following texture
// reads. Reset a private word, wait for the CB EOP write, then invalidate.
_barrier_words:
	dword 0xc0033700, 0x100500, 0, 0, 0
	dword 0xc0064900, 0x300500 | events.CACHE_FLUSH_AND_INV_TS_EVENT, 1 << 29, 0, 0, 1, 0, 0
	dword 0xc0053c00, 0x13, 0, 0, 1, 0xffffffff, 10
	dword 0xc0065800, 0, 0xffffffff, 0xff, 0, 0, 10, 0xc300
	assert $ - _barrier_words == 28 * 4
_barrier:
	do
		let p @ abi.arg0, fence @ abi.arg1, src @ abi.arg2, left @ abi.arg3, tmp @ abi.t0, result @ abi.ret0
		addr.near @src, _barrier_words
		left = 112
		while left ~= 0 do
			left -= 8
			tmp = mem64[src + left]
			mem64[p + left] = tmp
		end
		fence += 48
		mem64[p + 8] = fence
		mem64[p + 32] = fence
		mem64[p + 60] = fence
		p += 112
		result := p
		ret
	end

_draw:
	do
		let p @ abi.arg0, mode @ abi.arg1, tmp @ abi.t0, control @ abi.t1, result @ abi.ret0
		movi @tmp, _SET
		mem32[p] = tmp:32
		tmp = (reg.CB_COLOR_CONTROL - 0x28000) >> 2
		mem32[p + 4] = tmp:32
		tmp := mode
		tmp <<= reg.CB_COLOR_CONTROL_MODE_SHIFT
		movi @control, (reg.ROP3_COPY << reg.CB_COLOR_CONTROL_ROP3_SHIFT) | reg.CB_COLOR_CONTROL_DISABLE_DUAL_QUAD_MASK
		tmp |= control
		mem32[p + 8] = tmp:32
		movi @tmp, 0xc0026900
		mem32[p + 12] = tmp:32
		tmp = (reg.CB_TARGET_MASK - 0x28000) >> 2
		mem32[p + 16] = tmp:32
		tmp = 15
		mem32[p + 24] = tmp:32
		if mode == reg.CB_RESOLVE then
			tmp = 255
		end
		mem32[p + 20] = tmp:32
		movi @tmp, 0xc0002f00
		mem32[p + 28] = tmp:32
		tmp = 1
		mem32[p + 32] = tmp:32
		movi @tmp, 0xc0012d00
		mem32[p + 36] = tmp:32
		tmp = 3
		mem32[p + 40] = tmp:32
		tmp = 2
		mem32[p + 44] = tmp:32
		p += 48
		result := p
		ret
	end

emit_msaa_resolve:
	if_arch x86
		mov r10, rsp
	end
	do
		let p @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, tmp @ abi.t0, h @ abi.t1, result @ abi.ret0
		let source @ abi.s0, dest @ abi.s1, dims @ abi.s2, linear @ abi.s3, n @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(resources: u64), align 16
			if_abi win64_x64
				mov @h, [r10 + 40]
				mov @linear, [r10 + 48]
				mov @n, [r10 + 56]
			elseif_arch x86
				mov @h, r8
				mov @linear, r9
				mov @n, [r10 + 8]
			elseif_arch aarch64
				mov @h, x4
				mov @linear, x5
				mov @n, x6
			end
			source := a1
			dest := a2
			dims := a3
			if n <u 2 then
				goto .bad
			end
			if source == 0 then
				goto .bad
			end
			if dest == 0 then
				goto .bad
			end
			tmp := source
			tmp |= dest
			tmp >>= 48
			if tmp ~= 0 then
				goto .bad
			end
			tmp := source
			tmp <<= 48
			if tmp ~= 0 then
				goto .bad
			end
			tmp := dest
			tmp &= 255
			if tmp ~= 0 then
				goto .bad
			end
			tmp := linear
			tmp &= 63
			if tmp ~= 0 then
				goto .bad
			end
			if dims == 0 then
				goto .bad
			end
			if dims >u linear then
				goto .bad
			end
			h -= 1
			movi @tmp, 16384
			if h >=u tmp then
				goto .bad
			end
			if linear >u tmp then
				goto .bad
			end
			if p == 0 then
				goto .bad
			end
			mem64[stack + frame.resources] = p
			a1 = mem64[p + ResolveStream.scratch]
			a2 = mem64[p + ResolveStream.texture_va]
			a3 = mem64[p + ResolveStream.shader_va]
			if a1 == 0 then
				goto .bad
			end
			if a2 == 0 then
				goto .bad
			end
			if a3 == 0 then
				goto .bad
			end
			tmp := a1
			tmp |= a2
			tmp |= a3
			tmp >>= 48
			if tmp ~= 0 then
				goto .bad
			end
			a1 <<= 48
			a2 <<= 60
			a3 <<= 56
			a1 |= a2
			a1 |= a3
			if a1 ~= 0 then
				goto .bad
			end
			dims -= 1
			dims <<= 14
			dims |= h
			linear -= 1
			linear <<= 14
			linear |= h
			a1 := n
			a2 = _RESOLVE
			invoke _space
			if result == 0 then
				goto .bad
			end
			p := result
			invoke _flush
			p := result
			a1 := n
			invoke _state
			p := result
			a1 := source
			a2 := dims
			a3 := n
			invoke _color
			p := result
			source = mem64[stack + frame.resources]
			a1 = mem64[source + ResolveStream.scratch]
			a2 := dims
			a3 = 0
			invoke _color
			p := result
			a1 = reg.CB_RESOLVE
			invoke _draw
			p := result
			invoke _flush
			p := result
			a1 = mem64[source + ResolveStream.texture_va]
			invoke _barrier
			p := result
			a1 = 1
			invoke _state
			p := result
			a1 := dest
			a2 := linear
			a3 = _LINEAR
			invoke _color
			p := result
			movi @tmp, _SET
			mem32[p] = tmp:32
			tmp = (reg.CB_COLOR1_INFO - 0x28000) >> 2
			mem32[p + 4] = tmp:32
			tmp = 0
			mem32[p + 8] = tmp:32
			movi @tmp, 0xc0027600
			mem32[p + 12] = tmp:32
			mem32[p + 28] = tmp:32
			tmp = (reg.SPI_SHADER_PGM_LO_PS - 0xb000) >> 2
			mem32[p + 16] = tmp:32
			tmp = mem64[source + ResolveStream.shader_va]
			tmp >>= 8
			mem64[p + 20] = tmp
			tmp = (reg.SPI_SHADER_USER_DATA_PS_0 - 0xb000) >> 2
			mem32[p + 32] = tmp:32
			tmp = mem64[source + ResolveStream.texture_va]
			mem64[p + 36] = tmp
			p += 44
			a1 = reg.CB_NORMAL
			invoke _draw
			p := result
			invoke _flush
			result = 1
			goto .done
			.bad:
			result = 0
			.done:
		end
		ret
	end
end
