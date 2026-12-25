module_version 1, 0, 0

import "std/bifrost/types.asm" as bt

// hydro: function format_info(fmt: u32): *const bt.FormatInfo
contract format_info
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// Internal: Contiguous linear mip-chain total bytes (fmt, w, h, (mips<<32)|align) -> ret0=bytes
contract linear_mip_total_bytes
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 160
	stack_net 0
end

contract _copy
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// Each static Program stores code_ptr relative to its own code_ptr field.
// Relocate into disjoint caller storage without dropping any stage metadata.
// hydro: function bind_programs(out: *bt.Program, stages: *const bt.Program, count: u32): i32
contract bind_programs
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

region text, align=16

bind_programs:
	do
		let dst @ abi.arg0, src @ abi.arg1, count @ abi.arg2
		let tmp @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, align 16
			if count:32 == 0 then
				r0 = bt.Status.OK
				goto .done
			end
			if dst == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if src == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			count:32 = count:32
			tmp = bt.Program.SIZE
			count *= tmp
			invoke _copy
			src += bt.Program.code_ptr
			while count ~= 0 do
				tmp = mem64[src]
				tmp += src
				mem64[dst + bt.Program.code_ptr] = tmp
				src += bt.Program.SIZE
				dst += bt.Program.SIZE
				count -= bt.Program.SIZE
			end
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

_copy:
	do
		let dst @ abi.arg0, src @ abi.arg1, len @ abi.arg2, i @ abi.arg3
		let val @ abi.t0, lim @ abi.t1
		lim = len
		lim &= -32
		i = 0
		while i <u lim do
			val = mem64[src + i]
			mem64[dst + i] = val
			i += 8
			val = mem64[src + i]
			mem64[dst + i] = val
			i += 8
			val = mem64[src + i]
			mem64[dst + i] = val
			i += 8
			val = mem64[src + i]
			mem64[dst + i] = val
			i += 8
		end
		lim = len
		lim &= -8
		while i <u lim do
			val = mem64[src + i]
			mem64[dst + i] = val
			i += 8
		end
		while i <u len do
			val = mem8[src + i]
			mem8[dst + i] = val:32
			i += 1
		end
		ret
	end

// Indexed by Format. Check each row position so enum edits cannot silently change the mapping.
align 4
_formats:
	assert $ - _formats == bt.Format.NONE * bt.FormatInfo.SIZE
	byte 1, 1, 0, 0
	dword 0
	assert $ - _formats == bt.Format.RGBA8 * bt.FormatInfo.SIZE
	byte 1, 1, 4, 0
	dword 0
	assert $ - _formats == bt.Format.BGRA8 * bt.FormatInfo.SIZE
	byte 1, 1, 4, 0
	dword 0
	assert $ - _formats == bt.Format.RGBA16F * bt.FormatInfo.SIZE
	byte 1, 1, 8, 0
	dword 0
	assert $ - _formats == bt.Format.RGBA32F * bt.FormatInfo.SIZE
	byte 1, 1, 16, 0
	dword 0
	assert $ - _formats == bt.Format.R32U * bt.FormatInfo.SIZE
	byte 1, 1, 4, 0
	dword 0
	assert $ - _formats == bt.Format.D32F * bt.FormatInfo.SIZE
	byte 1, 1, 4, 0
	dword 0
	assert $ - _formats == bt.Format.R8 * bt.FormatInfo.SIZE
	byte 1, 1, 1, 0
	dword 0
	assert $ - _formats == bt.Format.R32F * bt.FormatInfo.SIZE
	byte 1, 1, 4, 0
	dword 0
	assert $ - _formats == bt.Format.RG16F * bt.FormatInfo.SIZE
	byte 1, 1, 4, 0
	dword 0
	assert $ - _formats == bt.Format.RGBA8_SRGB * bt.FormatInfo.SIZE
	byte 1, 1, 4, 1
	dword 0
	assert $ - _formats == bt.Format.RGBA8_SNORM * bt.FormatInfo.SIZE
	byte 1, 1, 4, 0
	dword 0
	assert $ - _formats == bt.Format.BC1 * bt.FormatInfo.SIZE
	byte 4, 4, 8, 0
	dword bt.CapFlags.BCN
	assert $ - _formats == bt.Format.BC1_SRGB * bt.FormatInfo.SIZE
	byte 4, 4, 8, 1
	dword bt.CapFlags.BCN
	assert $ - _formats == bt.Format.BC3 * bt.FormatInfo.SIZE
	byte 4, 4, 16, 0
	dword bt.CapFlags.BCN
	assert $ - _formats == bt.Format.BC3_SRGB * bt.FormatInfo.SIZE
	byte 4, 4, 16, 1
	dword bt.CapFlags.BCN
	assert $ - _formats == bt.Format.BC4 * bt.FormatInfo.SIZE
	byte 4, 4, 8, 0
	dword bt.CapFlags.BCN
	assert $ - _formats == bt.Format.BC5 * bt.FormatInfo.SIZE
	byte 4, 4, 16, 0
	dword bt.CapFlags.BCN
	assert $ - _formats == bt.Format.BC6H_UF16 * bt.FormatInfo.SIZE
	byte 4, 4, 16, 0
	dword bt.CapFlags.BCN
	assert $ - _formats == bt.Format.BC7 * bt.FormatInfo.SIZE
	byte 4, 4, 16, 0
	dword bt.CapFlags.BCN
	assert $ - _formats == bt.Format.BC7_SRGB * bt.FormatInfo.SIZE
	byte 4, 4, 16, 1
	dword bt.CapFlags.BCN
	assert $ - _formats == bt.Format.ASTC_4X4 * bt.FormatInfo.SIZE
	byte 4, 4, 16, 0
	dword bt.CapFlags.ASTC
	assert $ - _formats == bt.Format.ASTC_4X4_SRGB * bt.FormatInfo.SIZE
	byte 4, 4, 16, 1
	dword bt.CapFlags.ASTC
	assert $ - _formats == bt.Format.BC2 * bt.FormatInfo.SIZE
	byte 4, 4, 16, 0
	dword bt.CapFlags.BCN
	assert $ - _formats == bt.Format.BC2_SRGB * bt.FormatInfo.SIZE
	byte 4, 4, 16, 1
	dword bt.CapFlags.BCN
	assert $ - _formats == bt.Format.BC4_SNORM * bt.FormatInfo.SIZE
	byte 4, 4, 8, 0
	dword bt.CapFlags.BCN
	assert $ - _formats == bt.Format.BC5_SNORM * bt.FormatInfo.SIZE
	byte 4, 4, 16, 0
	dword bt.CapFlags.BCN
	assert $ - _formats == bt.Format.BC6H_SF16 * bt.FormatInfo.SIZE
	byte 4, 4, 16, 0
	dword bt.CapFlags.BCN

	assert $ - _formats == bt.Format.RGB10A2 * bt.FormatInfo.SIZE
	byte 1, 1, 4, 0
	dword 0
	assert $ - _formats == bt.Format.R11G11B10F * bt.FormatInfo.SIZE
	byte 1, 1, 4, 0
	dword 0
	assert $ - _formats == bt.FORMAT_COUNT * bt.FormatInfo.SIZE

format_info:
	do
		let fmt @ abi.arg0, offset @ abi.t0, result @ abi.ret0
		offset:32 = fmt:32
		result = 0
		if offset:32 == 0 then
			ret
		end
		if offset:32 >=u bt.FORMAT_COUNT then
			ret
		end
		offset <<= 3
		addr.near @result, _formats
		result += offset
		ret
	end

// Contiguous linear mip-chain total bytes (a0=fmt, a1=w, a2=h, a3=(mips<<32)|align_bytes)
linear_mip_total_bytes:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cw: u32, ch: u32, bpp: u32, is_b4: u32, mips: u32, aln: u32), align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
			mem32[stack + frame.cw] = a1:32
			mem32[stack + frame.ch] = a2:32
			t0 := a3
			t0 >>= 32
			if t0:32 == 0 then
				t0:32 = 1
			end
			mem32[stack + frame.mips] = t0:32
			t1:32 = a3:32
			if t1:32 == 0 then
				t1:32 = 16
			end
			mem32[stack + frame.aln] = t1:32
			invoke format_info
			if r0 == 0 then
				r0 = 0
				goto .done
			end
			t0:32 = mem8[r0 + bt.FormatInfo.bytes_per_block]
			mem32[stack + frame.bpp] = t0:32
			r0:32 = mem8[r0 + bt.FormatInfo.block_width]
			r0:32 -= 1
			mem32[stack + frame.is_b4] = r0:32

			// Hoist loop state into registers (zero stack traffic in loop)
			sv2:32 = mem32[stack + frame.cw]
			sv3:32 = mem32[stack + frame.ch]
			sv0:32 = mem32[stack + frame.mips]
			a0:32 = mem32[stack + frame.bpp]
			a1:32 = mem32[stack + frame.is_b4]
			a2:32 = mem32[stack + frame.aln]
			sv4 = 0
			sv1:32 = 0
			while sv1:32 <u sv0:32 do
				// Full 64-bit row-pitch & size math (immune to 32-bit width wraparound)
				t0:32 = sv2:32
				t1:32 = sv3:32
				if a1:32 ~= 0 then
					t0 += 3
					t0 >>= 2
					t1 += 3
					t1 >>= 2
				end
				t0 *= a0
				a3 := a2
				a3 -= 1
				t0 += a3
				a3 = 0
				a3 -= a2
				t0 &= a3
				t0 *= t1
				sv4 += t0

				if sv2:32 >u 1 then
					sv2:32 >>= 1
				end
				if sv3:32 >u 1 then
					sv3:32 >>= 1
				end
				sv1:32 += 1
			end
			r0 := sv4
			.done:
		end
		ret
	end

end
