module_version 1, 0, 0

import "std/bifrost/types.asm" as bt

// hydro: function format_bpp(fmt: u32): u32
contract format_bpp
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function format_is_block4x4(fmt: u32): u32
contract format_is_block4x4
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

region text, align=16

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

format_bpp:
	do
		let fmt @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
		t0:32 = fmt:32
		r0 = 0
		match t0
			when bt.Format.R8 then
				r0 = 1
			when bt.Format.RGBA8 then
				r0 = 4
			when bt.Format.BGRA8 then
				r0 = 4
			when bt.Format.RGBA8_SRGB then
				r0 = 4
			when bt.Format.RGBA8_SNORM then
				r0 = 4
			when bt.Format.BC1 then
				r0 = 8
			when bt.Format.BC1_SRGB then
				r0 = 8
			when bt.Format.BC3 then
				r0 = 16
			when bt.Format.BC3_SRGB then
				r0 = 16
			when bt.Format.BC4 then
				r0 = 8
			when bt.Format.BC5 then
				r0 = 16
			when bt.Format.BC6H_UF16 then
				r0 = 16
			when bt.Format.BC7 then
				r0 = 16
			when bt.Format.BC7_SRGB then
				r0 = 16
			when bt.Format.ASTC_4X4 then
				r0 = 16
			when bt.Format.ASTC_4X4_SRGB then
				r0 = 16
			when bt.Format.R32U then
				r0 = 4
			when bt.Format.D32F then
				r0 = 4
			when bt.Format.R32F then
				r0 = 4
			when bt.Format.RG16F then
				r0 = 4
			when bt.Format.RGBA16F then
				r0 = 8
			when bt.Format.RGBA32F then
				r0 = 16
		end
		ret
	end

format_is_block4x4:
	do
		let fmt @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
		t0:32 = fmt:32
		r0 = 0
		if t0:32 >=u bt.Format.BC1 then
			if t0:32 <=u bt.Format.ASTC_4X4_SRGB then
				r0 = 1
			end
		end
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
			sv0:32 = a0:32 // fmt
			invoke format_bpp
			if r0:32 == 0 then
				r0 = 0
				goto .done
			end
			mem32[stack + frame.bpp] = r0:32
			a0:32 = sv0:32
			invoke format_is_block4x4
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
