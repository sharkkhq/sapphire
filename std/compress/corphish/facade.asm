// std/compress/corphish/facade.asm — Layer 1: Corphish Reversible Pre-Transforms (Facade 0..10)
// Dependencies: std/compress/corphish/format.asm, std/enc/transforms.asm
// (zero OS/syscall references, 0 bytes on import, --no-simd on text, pin-safe)
// Portable 6-ABI (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`, `darwin_x64`, `win64_a64`).
// Aliasing rule: dst may alias src for NONE/DELTA*/BCJ*; src != dst is required for SHUFFLE*/BCN*.
// Regions:
//   text          — GP scalar (--no-simd)
//   text_avx2     — opt-in x86-64 AVX2 (requires=avx2; encode_avx2, decode_avx2)
//   text_asimd    — opt-in AArch64 ASIMD/NEON (requires=asimd; encode_asimd, decode_asimd)
//   text_dispatch — opt-in runtime SIMD auto-dispatch (encode_auto, decode_auto via std/simd/dispatch.asm)

module_version 1, 0, 0

import "std/compress/corphish/format.asm" as fmt
import "std/enc/transforms.asm" as xform
import "std/simd/dispatch.asm" as disp

// ============================================================================
// Structs (layout=c)
// ============================================================================

struct FacadeParams, layout=c
	src: ptr
	len: usize
	dst: ptr
	facade_id: u32
	start_ip: u32
end

assert FacadeParams.src == 0
assert FacadeParams.len == 8
assert FacadeParams.dst == 16
assert FacadeParams.facade_id == 24
assert FacadeParams.start_ip == 28
assert FacadeParams.SIZE == 32
assert FacadeParams.ALIGN == 8

// ============================================================================
// Contracts
// ============================================================================

contract _copy_bytes
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function encode(p: *const FacadeParams): bool
contract encode
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function decode(p: *const FacadeParams): bool
contract decode
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

if_arch x86_64
	// hydro: function encode_avx2(p: *const FacadeParams): bool
	contract encode_avx2
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, ymm0..ymm4, flags
		stack_max 352
		stack_net 0
	end

	// hydro: function decode_avx2(p: *const FacadeParams): bool
	contract decode_avx2
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, ymm0..ymm4, flags
		stack_max 352
		stack_net 0
	end
elseif_arch aarch64
	// hydro: function encode_asimd(p: *const FacadeParams): bool
	contract encode_asimd
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, v0..v3, flags
		stack_max 320
		stack_net 0
	end

	// hydro: function decode_asimd(p: *const FacadeParams): bool
	contract decode_asimd
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, v0..v3, flags
		stack_max 320
		stack_net 0
	end
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// Fast non-overlapping copy (dst, src, len); no-op if dst == src.
_copy_bytes:
	do
		let dst @ abi.arg0, src @ abi.arg1, len @ abi.arg2
		let i @ abi.t0, val @ abi.t1, rem @ abi.arg3

		if dst == src then
			ret
		end
		i = 0
		rem := len
		while rem >=u 8 do
			val = mem64[src + i]
			mem64[dst + i] = val
			i += 8
			rem -= 8
		end
		while i <u len do
			val = mem8[src + i]
			mem8[dst + i] = val
			i += 1
		end
		ret
	end

// Apply reversible Facade pre-transform (facade_id 0..10).
// dst may alias src for NONE/DELTA*/BCJ*; src != dst is required for SHUFFLE*/BCN*.
encode:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, fid @ abi.s3, sip @ abi.s4

		if a0 == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			fid = mem32[a0 + FacadeParams.facade_id]
			if fid >u fmt.FACADE_BCN_16B then
				res = 0
				goto .fe_done
			end

			len = mem64[a0 + FacadeParams.len]
			if len == 0 then
				res = 1
				goto .fe_done
			end

			src = mem64[a0 + FacadeParams.src]
			dst = mem64[a0 + FacadeParams.dst]
			sip = mem32[a0 + FacadeParams.start_ip]
			if src == 0 then
				res = 0
				goto .fe_done
			end
			if dst == 0 then
				res = 0
				goto .fe_done
			end

			match fid
				when fmt.FACADE_NONE then
					a0 := dst
					a1 := src
					a2 := len
					invoke _copy_bytes
					res = 1
				when fmt.FACADE_DELTA1 then
					a0 := src
					a1 := len
					a2 := dst
					a3 = 1
					invoke xform.delta_encode
					res = 1
				when fmt.FACADE_DELTA2 then
					a0 := src
					a1 := len
					a2 := dst
					a3 = 2
					invoke xform.delta_encode
					res = 1
				when fmt.FACADE_DELTA4 then
					a0 := src
					a1 := len
					a2 := dst
					a3 = 4
					invoke xform.delta_encode
					res = 1
				when fmt.FACADE_SHUFFLE2 then
					if src == dst then
						res = 0
						goto .fe_done
					end
					a0 := src
					a1 := len
					a2 := dst
					a3 = 2
					invoke xform.shuffle_encode
					res = 1
				when fmt.FACADE_SHUFFLE4 then
					if src == dst then
						res = 0
						goto .fe_done
					end
					a0 := src
					a1 := len
					a2 := dst
					a3 = 4
					invoke xform.shuffle_encode
					res = 1
				when fmt.FACADE_SHUFFLE8 then
					if src == dst then
						res = 0
						goto .fe_done
					end
					a0 := src
					a1 := len
					a2 := dst
					a3 = 8
					invoke xform.shuffle_encode
					res = 1
				when fmt.FACADE_BCJ_X86 then
					a0 := dst
					a1 := src
					a2 := len
					invoke _copy_bytes
					a0 := dst
					a1 := len
					a2 := sip
					invoke xform.bcj_x86_encode
					res = 1
				when fmt.FACADE_BCJ_A64 then
					a0 := dst
					a1 := src
					a2 := len
					invoke _copy_bytes
					a0 := dst
					a1 := len
					a2 := sip
					invoke xform.bcj_a64_encode
					res = 1
				when fmt.FACADE_BCN_8B then
					if src == dst then
						res = 0
						goto .fe_done
					end
					// n = len >> 3; half = n << 2 (4*n); full = n << 3 (8*n)
					a0 := len
					a0 >>= 3
					a1 := a0
					a1 <<= 2
					a2 = 0
					a3 = 0
					// a2 = dst lo offset (i*4), a3 = src offset (i*8)
					while a2 <u a1 do
						t0 = mem32[src + a3]
						mem32[dst + a2] = t0
						t1 := a3
						t1 += 4
						t0 = mem32[src + t1]
						t1 := a2
						t1 += a1
						mem32[dst + t1] = t0
						a2 += 4
						a3 += 8
					end
					// Copy trailing len % 8 bytes verbatim
					while a3 <u len do
						t0 = mem8[src + a3]
						mem8[dst + a3] = t0
						a3 += 1
					end
					res = 1
				when fmt.FACADE_BCN_16B then
					if src == dst then
						res = 0
						goto .fe_done
					end
					// n = len >> 4; half = n << 3 (8*n); full = n << 4 (16*n)
					a0 := len
					a0 >>= 4
					a1 := a0
					a1 <<= 3
					a2 = 0
					a3 = 0
					// a2 = dst lo offset (i*8), a3 = src offset (i*16)
					while a2 <u a1 do
						t0 = mem64[src + a3]
						mem64[dst + a2] = t0
						t1 := a3
						t1 += 8
						t0 = mem64[src + t1]
						t1 := a2
						t1 += a1
						mem64[dst + t1] = t0
						a2 += 8
						a3 += 16
					end
					// Copy trailing len % 16 bytes verbatim
					while a3 <u len do
						t0 = mem8[src + a3]
						mem8[dst + a3] = t0
						a3 += 1
					end
					res = 1
				else
					res = 0
			end
			.fe_done:
		end
		ret
	end

// Invert reversible Facade pre-transform (facade_id 0..10).
// dst may alias src for NONE/DELTA*/BCJ*; src != dst is required for SHUFFLE*/BCN*.
decode:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, fid @ abi.s3, sip @ abi.s4

		if a0 == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			fid = mem32[a0 + FacadeParams.facade_id]
			if fid >u fmt.FACADE_BCN_16B then
				res = 0
				goto .fd_done
			end

			len = mem64[a0 + FacadeParams.len]
			if len == 0 then
				res = 1
				goto .fd_done
			end

			src = mem64[a0 + FacadeParams.src]
			dst = mem64[a0 + FacadeParams.dst]
			sip = mem32[a0 + FacadeParams.start_ip]
			if src == 0 then
				res = 0
				goto .fd_done
			end
			if dst == 0 then
				res = 0
				goto .fd_done
			end

			match fid
				when fmt.FACADE_NONE then
					a0 := dst
					a1 := src
					a2 := len
					invoke _copy_bytes
					res = 1
				when fmt.FACADE_DELTA1 then
					a0 := src
					a1 := len
					a2 := dst
					a3 = 1
					invoke xform.delta_decode
					res = 1
				when fmt.FACADE_DELTA2 then
					a0 := src
					a1 := len
					a2 := dst
					a3 = 2
					invoke xform.delta_decode
					res = 1
				when fmt.FACADE_DELTA4 then
					a0 := src
					a1 := len
					a2 := dst
					a3 = 4
					invoke xform.delta_decode
					res = 1
				when fmt.FACADE_SHUFFLE2 then
					if src == dst then
						res = 0
						goto .fd_done
					end
					a0 := src
					a1 := len
					a2 := dst
					a3 = 2
					invoke xform.shuffle_decode
					res = 1
				when fmt.FACADE_SHUFFLE4 then
					if src == dst then
						res = 0
						goto .fd_done
					end
					a0 := src
					a1 := len
					a2 := dst
					a3 = 4
					invoke xform.shuffle_decode
					res = 1
				when fmt.FACADE_SHUFFLE8 then
					if src == dst then
						res = 0
						goto .fd_done
					end
					a0 := src
					a1 := len
					a2 := dst
					a3 = 8
					invoke xform.shuffle_decode
					res = 1
				when fmt.FACADE_BCJ_X86 then
					a0 := dst
					a1 := src
					a2 := len
					invoke _copy_bytes
					a0 := dst
					a1 := len
					a2 := sip
					invoke xform.bcj_x86_decode
					res = 1
				when fmt.FACADE_BCJ_A64 then
					a0 := dst
					a1 := src
					a2 := len
					invoke _copy_bytes
					a0 := dst
					a1 := len
					a2 := sip
					invoke xform.bcj_a64_decode
					res = 1
				when fmt.FACADE_BCN_8B then
					if src == dst then
						res = 0
						goto .fd_done
					end
					// n = len >> 3; half = n << 2 (4*n)
					a0 := len
					a0 >>= 3
					a1 := a0
					a1 <<= 2
					a2 = 0
					a3 = 0
					// a2 = src lo offset (i*4), a3 = dst offset (i*8)
					while a2 <u a1 do
						t0 = mem32[src + a2]
						mem32[dst + a3] = t0
						t1 := a2
						t1 += a1
						t0 = mem32[src + t1]
						t1 := a3
						t1 += 4
						mem32[dst + t1] = t0
						a2 += 4
						a3 += 8
					end
					while a3 <u len do
						t0 = mem8[src + a3]
						mem8[dst + a3] = t0
						a3 += 1
					end
					res = 1
				when fmt.FACADE_BCN_16B then
					if src == dst then
						res = 0
						goto .fd_done
					end
					// n = len >> 4; half = n << 3 (8*n)
					a0 := len
					a0 >>= 4
					a1 := a0
					a1 <<= 3
					a2 = 0
					a3 = 0
					// a2 = src lo offset (i*8), a3 = dst offset (i*16)
					while a2 <u a1 do
						t0 = mem64[src + a2]
						mem64[dst + a3] = t0
						t1 := a2
						t1 += a1
						t0 = mem64[src + t1]
						t1 := a3
						t1 += 8
						mem64[dst + t1] = t0
						a2 += 8
						a3 += 16
					end
					while a3 <u len do
						t0 = mem8[src + a3]
						mem8[dst + a3] = t0
						a3 += 1
					end
					res = 1
				else
					res = 0
			end
			.fd_done:
		end
		ret
	end

end

// ============================================================================
// Opt-In AVX2 SIMD Region (x86-64 only, requires=avx2)
// Uses ONLY volatile ymm0..ymm4 (100% win64_x64 callee-saved xmm6..15 clean)
// and emits vzeroupper before every return.
// ============================================================================

if_arch x86_64

	region text_avx2, align=16, requires=avx2, allow_simd

	encode_avx2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let src @ abi.s0, len @ abi.s1, dst @ abi.s2, fid @ abi.s3, p0 @ abi.s4

			if a0 == 0 then
				res = 0
				ret
			end

			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(shuf_mask: u64[2]), align 16
				fid = mem32[a0 + FacadeParams.facade_id]
				if fid >u fmt.FACADE_BCN_16B then
					res = 0
					goto .fe_avx2_done
				end

				len = mem64[a0 + FacadeParams.len]
				if len == 0 then
					res = 1
					goto .fe_avx2_done
				end

				src = mem64[a0 + FacadeParams.src]
				dst = mem64[a0 + FacadeParams.dst]
				if src == 0 then
					res = 0
					goto .fe_avx2_done
				end
				if dst == 0 then
					res = 0
					goto .fe_avx2_done
				end

				match fid
					when fmt.FACADE_DELTA1 then
						// Backward 32B/iter AVX2 vpsubb (100% safe in-place when src == dst)
						a1 := len
						while a1 >=u 33 do
							a1 -= 32
							if_arch x86_64
								vmovdqu ymm0, yword [@src + @a1]
								vmovdqu ymm1, yword [@src + @a1 - 1]
								vpsubb ymm0, ymm0, ymm1
								vmovdqu yword [@dst + @a1], ymm0
							else
							end
						end
						if_arch x86_64
							vzeroupper
						else
						end
						while a1 >u 1 do
							a1 -= 1
							t0 = mem8[src + a1]
							t1 := a1
							t1 -= 1
							a2 = mem8[src + t1]
							t0 -= a2
							mem8[dst + a1] = t0
						end
						t0 = mem8[src]
						mem8[dst] = t0
						res = 1

					when fmt.FACADE_DELTA4 then
						// Backward 32B/iter AVX2 vpsubb (100% safe in-place when src == dst)
						a1 := len
						while a1 >=u 36 do
							a1 -= 32
							if_arch x86_64
								vmovdqu ymm0, yword [@src + @a1]
								vmovdqu ymm1, yword [@src + @a1 - 4]
								vpsubb ymm0, ymm0, ymm1
								vmovdqu yword [@dst + @a1], ymm0
							else
							end
						end
						if_arch x86_64
							vzeroupper
						else
						end
						while a1 >u 4 do
							a1 -= 1
							t0 = mem8[src + a1]
							t1 := a1
							t1 -= 4
							a2 = mem8[src + t1]
							t0 -= a2
							mem8[dst + a1] = t0
						end
						a2 = 4
						if len <u a2 then
							a2 := len
						end
						a1 = 0
						while a1 <u a2 do
							t0 = mem8[src + a1]
							mem8[dst + a1] = t0
							a1 += 1
						end
						res = 1

					when fmt.FACADE_SHUFFLE4 then
						if src == dst then
							res = 0
							goto .fe_avx2_done
						end
						// nel = len >> 2; 8 elements (32B) per AVX2 iteration
						p0 := len
						p0 >>= 2
						movi @t0, 0x0D0905010C080400
						mem64[stack + frame.shuf_mask] = t0
						movi @t0, 0x0F0B07030E0A0602
						mem64[stack + frame.shuf_mask + 8] = t0
						if_arch x86_64
							vbroadcasti128 ymm4, oword [rsp + frame.shuf_mask]
						else
						end

						// a1 = j (element index), a2 = src byte offset (4*j)
						a1 = 0
						a2 = 0
						while a1 <u p0 do
							t0 := p0
							t0 -= a1
							if t0 <u 8 then
								break
							end
							if_arch x86_64
								vmovdqu ymm0, yword [@src + @a2]
								vpshufb ymm0, ymm0, ymm4
								vextracti128 xmm1, ymm0, 1
								vpunpckldq xmm2, xmm0, xmm1
								vpunpckhdq xmm3, xmm0, xmm1
							else
							end
							t0 := dst
							t0 += a1
							if_arch x86_64
								vmovq qword [@t0], xmm2
							else
							end
							t0 += p0
							if_arch x86_64
								vpsrldq xmm2, xmm2, 8
								vmovq qword [@t0], xmm2
							else
							end
							t0 += p0
							if_arch x86_64
								vmovq qword [@t0], xmm3
							else
							end
							t0 += p0
							if_arch x86_64
								vpsrldq xmm3, xmm3, 8
								vmovq qword [@t0], xmm3
							else
							end
							a1 += 8
							a2 += 32
						end
						if_arch x86_64
							vzeroupper
						else
						end
						// Scalar tail for < 8 remaining elements
						while a1 <u p0 do
							t0 := dst
							t0 += a1
							t1 = mem8[src + a2]
							mem8[t0] = t1
							t0 += p0
							a3 := a2
							a3 += 1
							t1 = mem8[src + a3]
							mem8[t0] = t1
							t0 += p0
							a3 += 1
							t1 = mem8[src + a3]
							mem8[t0] = t1
							t0 += p0
							a3 += 1
							t1 = mem8[src + a3]
							mem8[t0] = t1
							a1 += 1
							a2 += 4
						end
						// Copy trailing len % 4 bytes verbatim
						while a2 <u len do
							t0 = mem8[src + a2]
							mem8[dst + a2] = t0
							a2 += 1
						end
						res = 1

					when fmt.FACADE_BCN_8B then
						if src == dst then
							res = 0
							goto .fe_avx2_done
						end
						// n = len >> 3; half = n << 2 (4*n); 8 blocks (64B) per AVX2 iteration
						p0 := len
						p0 >>= 3
						p0 <<= 2
						a2 = 0
						a3 = 0
						a1 := dst
						a1 += p0
						while a2 <u p0 do
							t0 := p0
							t0 -= a2
							if t0 <u 32 then
								break
							end
							if_arch x86_64
								vmovdqu ymm0, yword [@src + @a3]
								vmovdqu ymm1, yword [@src + @a3 + 32]
								vpshufd ymm0, ymm0, 0xD8
								vpshufd ymm1, ymm1, 0xD8
								vpermq ymm0, ymm0, 0xD8
								vpermq ymm1, ymm1, 0xD8
								vperm2i128 ymm2, ymm0, ymm1, 0x20
								vperm2i128 ymm3, ymm0, ymm1, 0x31
								vmovdqu yword [@dst + @a2], ymm2
								vmovdqu yword [@a1 + @a2], ymm3
							else
							end
							a2 += 32
							a3 += 64
						end
						if_arch x86_64
							vzeroupper
						else
						end
						while a2 <u p0 do
							t0 = mem32[src + a3]
							mem32[dst + a2] = t0
							t1 := a3
							t1 += 4
							t0 = mem32[src + t1]
							mem32[a1 + a2] = t0
							a2 += 4
							a3 += 8
						end
						while a3 <u len do
							t0 = mem8[src + a3]
							mem8[dst + a3] = t0
							a3 += 1
						end
						res = 1

					when fmt.FACADE_BCN_16B then
						if src == dst then
							res = 0
							goto .fe_avx2_done
						end
						// n = len >> 4; half = n << 3 (8*n); 4 blocks (64B) per AVX2 iteration
						p0 := len
						p0 >>= 4
						p0 <<= 3
						a2 = 0
						a3 = 0
						a1 := dst
						a1 += p0
						while a2 <u p0 do
							t0 := p0
							t0 -= a2
							if t0 <u 32 then
								break
							end
							if_arch x86_64
								vmovdqu ymm0, yword [@src + @a3]
								vmovdqu ymm1, yword [@src + @a3 + 32]
								vpunpcklqdq ymm2, ymm0, ymm1
								vpunpckhqdq ymm3, ymm0, ymm1
								vpermq ymm2, ymm2, 0xD8
								vpermq ymm3, ymm3, 0xD8
								vmovdqu yword [@dst + @a2], ymm2
								vmovdqu yword [@a1 + @a2], ymm3
							else
							end
							a2 += 32
							a3 += 64
						end
						if_arch x86_64
							vzeroupper
						else
						end
						while a2 <u p0 do
							t0 = mem64[src + a3]
							mem64[dst + a2] = t0
							t1 := a3
							t1 += 8
							t0 = mem64[src + t1]
							mem64[a1 + a2] = t0
							a2 += 8
							a3 += 16
						end
						while a3 <u len do
							t0 = mem8[src + a3]
							mem8[dst + a3] = t0
							a3 += 1
						end
						res = 1

					else
						// Fallback to scalar encode for NONE/DELTA2/SHUFFLE2/SHUFFLE8/BCJ_*
						invoke encode
				end
				.fe_avx2_done:
			end
			ret
		end

	decode_avx2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let src @ abi.s0, len @ abi.s1, dst @ abi.s2, fid @ abi.s3, p0 @ abi.s4

			if a0 == 0 then
				res = 0
				ret
			end

			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(shuf_mask: u64[2]), align 16
				fid = mem32[a0 + FacadeParams.facade_id]
				if fid >u fmt.FACADE_BCN_16B then
					res = 0
					goto .fd_avx2_done
				end

				len = mem64[a0 + FacadeParams.len]
				if len == 0 then
					res = 1
					goto .fd_avx2_done
				end

				src = mem64[a0 + FacadeParams.src]
				dst = mem64[a0 + FacadeParams.dst]
				if src == 0 then
					res = 0
					goto .fd_avx2_done
				end
				if dst == 0 then
					res = 0
					goto .fd_avx2_done
				end

				match fid
					when fmt.FACADE_DELTA1 then
						// 16B/iter parallel AVX2 prefix-sum (safe in-place when src == dst)
						movi @t0, 0x0F0F0F0F0F0F0F0F
						mem64[stack + frame.shuf_mask] = t0
						mem64[stack + frame.shuf_mask + 8] = t0
						if_arch x86_64
							vmovdqu xmm2, oword [rsp + frame.shuf_mask]
							vpxor xmm3, xmm3, xmm3
						else
						end

						a1 = 0
						while a1 <u len do
							t0 := len
							t0 -= a1
							if t0 <u 16 then
								break
							end
							if_arch x86_64
								vmovdqu xmm0, oword [@src + @a1]
								vpslldq xmm1, xmm0, 1
								vpaddb xmm0, xmm0, xmm1
								vpslldq xmm1, xmm0, 2
								vpaddb xmm0, xmm0, xmm1
								vpslldq xmm1, xmm0, 4
								vpaddb xmm0, xmm0, xmm1
								vpslldq xmm1, xmm0, 8
								vpaddb xmm0, xmm0, xmm1
								vpaddb xmm0, xmm0, xmm3
								vmovdqu oword [@dst + @a1], xmm0
								vpshufb xmm3, xmm0, xmm2
							else
							end
							a1 += 16
						end
						if_arch x86_64
							vzeroupper
						else
						end
						if a1 == 0 then
							t0 = mem8[src]
							mem8[dst] = t0
							a1 = 1
						end
						while a1 <u len do
							t0 = mem8[src + a1]
							t1 := a1
							t1 -= 1
							a2 = mem8[dst + t1]
							t0 += a2
							mem8[dst + a1] = t0
							a1 += 1
						end
						res = 1

					when fmt.FACADE_DELTA4 then
						// 16B/iter parallel AVX2 4-lane prefix-sum (safe in-place when src == dst)
						if_arch x86_64
							vpxor xmm3, xmm3, xmm3
						else
						end
						a1 = 0
						while a1 <u len do
							t0 := len
							t0 -= a1
							if t0 <u 16 then
								break
							end
							if_arch x86_64
								vmovdqu xmm0, oword [@src + @a1]
								vpslldq xmm1, xmm0, 4
								vpaddb xmm0, xmm0, xmm1
								vpslldq xmm1, xmm0, 8
								vpaddb xmm0, xmm0, xmm1
								vpaddb xmm0, xmm0, xmm3
								vmovdqu oword [@dst + @a1], xmm0
								vpshufd xmm3, xmm0, 0xFF
							else
							end
							a1 += 16
						end
						if_arch x86_64
							vzeroupper
						else
						end
						if a1 == 0 then
							a2 = 4
							if len <u a2 then
								a2 := len
							end
							while a1 <u a2 do
								t0 = mem8[src + a1]
								mem8[dst + a1] = t0
								a1 += 1
							end
						end
						while a1 <u len do
							t0 = mem8[src + a1]
							t1 := a1
							t1 -= 4
							a2 = mem8[dst + t1]
							t0 += a2
							mem8[dst + a1] = t0
							a1 += 1
						end
						res = 1

					when fmt.FACADE_SHUFFLE4 then
						if src == dst then
							res = 0
							goto .fd_avx2_done
						end
						// nel = len >> 2; 8 elements (32B) per AVX2 iteration
						p0 := len
						p0 >>= 2
						a1 = 0
						a2 = 0
						while a1 <u p0 do
							t0 := p0
							t0 -= a1
							if t0 <u 8 then
								break
							end
							t0 := src
							t0 += a1
							if_arch x86_64
								vmovq xmm0, qword [@t0]
							else
							end
							t0 += p0
							if_arch x86_64
								vmovq xmm1, qword [@t0]
							else
							end
							t0 += p0
							if_arch x86_64
								vmovq xmm2, qword [@t0]
							else
							end
							t0 += p0
							if_arch x86_64
								vmovq xmm3, qword [@t0]
								vpunpcklbw xmm0, xmm0, xmm1
								vpunpcklbw xmm2, xmm2, xmm3
								vpunpcklwd xmm1, xmm0, xmm2
								vpunpckhwd xmm3, xmm0, xmm2
								vmovdqu oword [@dst + @a2], xmm1
								vmovdqu oword [@dst + @a2 + 16], xmm3
							else
							end
							a1 += 8
							a2 += 32
						end
						if_arch x86_64
							vzeroupper
						else
						end
						while a1 <u p0 do
							t0 := src
							t0 += a1
							t1 = mem8[t0]
							mem8[dst + a2] = t1
							t0 += p0
							a3 := a2
							a3 += 1
							t1 = mem8[t0]
							mem8[dst + a3] = t1
							t0 += p0
							a3 += 1
							t1 = mem8[t0]
							mem8[dst + a3] = t1
							t0 += p0
							a3 += 1
							t1 = mem8[t0]
							mem8[dst + a3] = t1
							a1 += 1
							a2 += 4
						end
						while a2 <u len do
							t0 = mem8[src + a2]
							mem8[dst + a2] = t0
							a2 += 1
						end
						res = 1

					when fmt.FACADE_BCN_8B then
						if src == dst then
							res = 0
							goto .fd_avx2_done
						end
						p0 := len
						p0 >>= 3
						p0 <<= 2
						a2 = 0
						a3 = 0
						a1 := src
						a1 += p0
						while a2 <u p0 do
							t0 := p0
							t0 -= a2
							if t0 <u 32 then
								break
							end
							if_arch x86_64
								vmovdqu ymm0, yword [@src + @a2]
								vmovdqu ymm1, yword [@a1 + @a2]
								vpunpckldq ymm2, ymm0, ymm1
								vpunpckhdq ymm3, ymm0, ymm1
								vperm2i128 ymm0, ymm2, ymm3, 0x20
								vperm2i128 ymm1, ymm2, ymm3, 0x31
								vmovdqu yword [@dst + @a3], ymm0
								vmovdqu yword [@dst + @a3 + 32], ymm1
							else
							end
							a2 += 32
							a3 += 64
						end
						if_arch x86_64
							vzeroupper
						else
						end
						while a2 <u p0 do
							t0 = mem32[src + a2]
							mem32[dst + a3] = t0
							t0 = mem32[a1 + a2]
							t1 := a3
							t1 += 4
							mem32[dst + t1] = t0
							a2 += 4
							a3 += 8
						end
						while a3 <u len do
							t0 = mem8[src + a3]
							mem8[dst + a3] = t0
							a3 += 1
						end
						res = 1

					when fmt.FACADE_BCN_16B then
						if src == dst then
							res = 0
							goto .fd_avx2_done
						end
						p0 := len
						p0 >>= 4
						p0 <<= 3
						a2 = 0
						a3 = 0
						a1 := src
						a1 += p0
						while a2 <u p0 do
							t0 := p0
							t0 -= a2
							if t0 <u 32 then
								break
							end
							if_arch x86_64
								vmovdqu ymm0, yword [@src + @a2]
								vmovdqu ymm1, yword [@a1 + @a2]
								vpunpcklqdq ymm2, ymm0, ymm1
								vpunpckhqdq ymm3, ymm0, ymm1
								vperm2i128 ymm0, ymm2, ymm3, 0x20
								vperm2i128 ymm1, ymm2, ymm3, 0x31
								vmovdqu yword [@dst + @a3], ymm0
								vmovdqu yword [@dst + @a3 + 32], ymm1
							else
							end
							a2 += 32
							a3 += 64
						end
						if_arch x86_64
							vzeroupper
						else
						end
						while a2 <u p0 do
							t0 = mem64[src + a2]
							mem64[dst + a3] = t0
							t0 = mem64[a1 + a2]
							t1 := a3
							t1 += 8
							mem64[dst + t1] = t0
							a2 += 8
							a3 += 16
						end
						while a3 <u len do
							t0 = mem8[src + a3]
							mem8[dst + a3] = t0
							a3 += 1
						end
						res = 1

					else
						// Fallback to scalar decode for NONE/DELTA2/SHUFFLE2/SHUFFLE8/BCJ_*
						invoke decode
				end
				.fd_avx2_done:
			end
			ret
		end

	end

elseif_arch aarch64

	// ============================================================================
	// Opt-In ASIMD/NEON SIMD Region (AArch64 only, requires=asimd)
	// Uses ONLY caller-saved v0..v3 (never touches callee-saved v8..v15).
	// ============================================================================

	region text_asimd, align=16, requires=asimd, allow_simd

	encode_asimd:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let src @ abi.s0, len @ abi.s1, dst @ abi.s2, fid @ abi.s3, p0 @ abi.s4

			if a0 == 0 then
				res = 0
				ret
			end

			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				fid = mem32[a0 + FacadeParams.facade_id]
				if fid >u fmt.FACADE_BCN_16B then
					res = 0
					goto .fe_asimd_done
				end

				len = mem64[a0 + FacadeParams.len]
				if len == 0 then
					res = 1
					goto .fe_asimd_done
				end

				src = mem64[a0 + FacadeParams.src]
				dst = mem64[a0 + FacadeParams.dst]
				if src == 0 then
					res = 0
					goto .fe_asimd_done
				end
				if dst == 0 then
					res = 0
					goto .fe_asimd_done
				end

				match fid
					when fmt.FACADE_DELTA1 then
						// Backward 16B/iter NEON sub (100% safe in-place when src == dst)
						a1 := len
						while a1 >=u 17 do
							a1 -= 16
							t0 := src
							t0 += a1
							t1 := t0
							t1 -= 1
							if_arch aarch64
								ldr q0, [@t0]
								ldr q1, [@t1]
								sub v0.16b, v0.16b, v1.16b
							else
							end
							t0 := dst
							t0 += a1
							if_arch aarch64
								str q0, [@t0]
							else
							end
						end
						while a1 >u 1 do
							a1 -= 1
							t0 = mem8[src + a1]
							t1 := a1
							t1 -= 1
							a2 = mem8[src + t1]
							t0 -= a2
							mem8[dst + a1] = t0
						end
						t0 = mem8[src]
						mem8[dst] = t0
						res = 1

					when fmt.FACADE_DELTA4 then
						// Backward 16B/iter NEON sub (100% safe in-place when src == dst)
						a1 := len
						while a1 >=u 20 do
							a1 -= 16
							t0 := src
							t0 += a1
							t1 := t0
							t1 -= 4
							if_arch aarch64
								ldr q0, [@t0]
								ldr q1, [@t1]
								sub v0.16b, v0.16b, v1.16b
							else
							end
							t0 := dst
							t0 += a1
							if_arch aarch64
								str q0, [@t0]
							else
							end
						end
						while a1 >u 4 do
							a1 -= 1
							t0 = mem8[src + a1]
							t1 := a1
							t1 -= 4
							a2 = mem8[src + t1]
							t0 -= a2
							mem8[dst + a1] = t0
						end
						a2 = 4
						if len <u a2 then
							a2 := len
						end
						a1 = 0
						while a1 <u a2 do
							t0 = mem8[src + a1]
							mem8[dst + a1] = t0
							a1 += 1
						end
						res = 1

					when fmt.FACADE_SHUFFLE4 then
						if src == dst then
							res = 0
							goto .fe_asimd_done
						end
						// nel = len >> 2; 16 elements (64B) per NEON ld4 iteration!
						p0 := len
						p0 >>= 2
						a1 = 0
						a2 = 0
						while a1 <u p0 do
							t0 := p0
							t0 -= a1
							if t0 <u 16 then
								break
							end
							t1 := src
							t1 += a2
							if_arch aarch64
								ld4 {v0.16b, v1.16b, v2.16b, v3.16b}, [@t1]
							else
							end
							t0 := dst
							t0 += a1
							if_arch aarch64
								str q0, [@t0]
							else
							end
							t0 += p0
							if_arch aarch64
								str q1, [@t0]
							else
							end
							t0 += p0
							if_arch aarch64
								str q2, [@t0]
							else
							end
							t0 += p0
							if_arch aarch64
								str q3, [@t0]
							else
							end
							a1 += 16
							a2 += 64
						end
						while a1 <u p0 do
							t0 := dst
							t0 += a1
							t1 = mem8[src + a2]
							mem8[t0] = t1
							t0 += p0
							a3 := a2
							a3 += 1
							t1 = mem8[src + a3]
							mem8[t0] = t1
							t0 += p0
							a3 += 1
							t1 = mem8[src + a3]
							mem8[t0] = t1
							t0 += p0
							a3 += 1
							t1 = mem8[src + a3]
							mem8[t0] = t1
							a1 += 1
							a2 += 4
						end
						while a2 <u len do
							t0 = mem8[src + a2]
							mem8[dst + a2] = t0
							a2 += 1
						end
						res = 1

					when fmt.FACADE_BCN_8B then
						if src == dst then
							res = 0
							goto .fe_asimd_done
						end
						// n = len >> 3; half = n << 2 (4*n); 4 blocks (32B) per NEON iteration
						p0 := len
						p0 >>= 3
						p0 <<= 2
						a2 = 0
						a3 = 0
						a1 := dst
						a1 += p0
						while a2 <u p0 do
							t0 := p0
							t0 -= a2
							if t0 <u 16 then
								break
							end
							t0 := src
							t0 += a3
							if_arch aarch64
								ldr q0, [@t0]
								ldr q1, [@t0, 16]
								uzp1 v2.4s, v0.4s, v1.4s
								uzp2 v3.4s, v0.4s, v1.4s
							else
							end
							t0 := dst
							t0 += a2
							if_arch aarch64
								str q2, [@t0]
							else
							end
							t1 := a1
							t1 += a2
							if_arch aarch64
								str q3, [@t1]
							else
							end
							a2 += 16
							a3 += 32
						end
						while a2 <u p0 do
							t0 = mem32[src + a3]
							mem32[dst + a2] = t0
							t1 := a3
							t1 += 4
							t0 = mem32[src + t1]
							mem32[a1 + a2] = t0
							a2 += 4
							a3 += 8
						end
						while a3 <u len do
							t0 = mem8[src + a3]
							mem8[dst + a3] = t0
							a3 += 1
						end
						res = 1

					when fmt.FACADE_BCN_16B then
						if src == dst then
							res = 0
							goto .fe_asimd_done
						end
						// n = len >> 4; half = n << 3 (8*n); 2 blocks (32B) per NEON iteration
						p0 := len
						p0 >>= 4
						p0 <<= 3
						a2 = 0
						a3 = 0
						a1 := dst
						a1 += p0
						while a2 <u p0 do
							t0 := p0
							t0 -= a2
							if t0 <u 16 then
								break
							end
							t0 := src
							t0 += a3
							if_arch aarch64
								ldr q0, [@t0]
								ldr q1, [@t0, 16]
								uzp1 v2.2d, v0.2d, v1.2d
								uzp2 v3.2d, v0.2d, v1.2d
							else
							end
							t0 := dst
							t0 += a2
							if_arch aarch64
								str q2, [@t0]
							else
							end
							t1 := a1
							t1 += a2
							if_arch aarch64
								str q3, [@t1]
							else
							end
							a2 += 16
							a3 += 32
						end
						while a2 <u p0 do
							t0 = mem64[src + a3]
							mem64[dst + a2] = t0
							t1 := a3
							t1 += 8
							t0 = mem64[src + t1]
							mem64[a1 + a2] = t0
							a2 += 8
							a3 += 16
						end
						while a3 <u len do
							t0 = mem8[src + a3]
							mem8[dst + a3] = t0
							a3 += 1
						end
						res = 1

					else
						invoke encode
				end
				.fe_asimd_done:
			end
			ret
		end

	decode_asimd:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let res @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let src @ abi.s0, len @ abi.s1, dst @ abi.s2, fid @ abi.s3, p0 @ abi.s4

			if a0 == 0 then
				res = 0
				ret
			end

			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				fid = mem32[a0 + FacadeParams.facade_id]
				if fid >u fmt.FACADE_BCN_16B then
					res = 0
					goto .fd_asimd_done
				end

				len = mem64[a0 + FacadeParams.len]
				if len == 0 then
					res = 1
					goto .fd_asimd_done
				end

				src = mem64[a0 + FacadeParams.src]
				dst = mem64[a0 + FacadeParams.dst]
				if src == 0 then
					res = 0
					goto .fd_asimd_done
				end
				if dst == 0 then
					res = 0
					goto .fd_asimd_done
				end

				match fid
					when fmt.FACADE_DELTA1 then
						// 16B/iter parallel NEON prefix-sum (safe in-place when src == dst)
						if_arch aarch64
							movi v2.16b, 0
							movi v3.16b, 0
						else
						end
						a1 = 0
						while a1 <u len do
							t0 := len
							t0 -= a1
							if t0 <u 16 then
								break
							end
							t0 := src
							t0 += a1
							if_arch aarch64
								ldr q0, [@t0]
								ext v1.16b, v2.16b, v0.16b, 15
								add v0.16b, v0.16b, v1.16b
								ext v1.16b, v2.16b, v0.16b, 14
								add v0.16b, v0.16b, v1.16b
								ext v1.16b, v2.16b, v0.16b, 12
								add v0.16b, v0.16b, v1.16b
								ext v1.16b, v2.16b, v0.16b, 8
								add v0.16b, v0.16b, v1.16b
								add v0.16b, v0.16b, v3.16b
							else
							end
							t0 := dst
							t0 += a1
							if_arch aarch64
								str q0, [@t0]
								dup v3.16b, v0.b[15]
							else
							end
							a1 += 16
						end
						if a1 == 0 then
							t0 = mem8[src]
							mem8[dst] = t0
							a1 = 1
						end
						while a1 <u len do
							t0 = mem8[src + a1]
							t1 := a1
							t1 -= 1
							a2 = mem8[dst + t1]
							t0 += a2
							mem8[dst + a1] = t0
							a1 += 1
						end
						res = 1

					when fmt.FACADE_DELTA4 then
						// 16B/iter parallel NEON 4-lane prefix-sum (safe in-place when src == dst)
						if_arch aarch64
							movi v2.16b, 0
							movi v3.16b, 0
						else
						end
						a1 = 0
						while a1 <u len do
							t0 := len
							t0 -= a1
							if t0 <u 16 then
								break
							end
							t0 := src
							t0 += a1
							if_arch aarch64
								ldr q0, [@t0]
								ext v1.16b, v2.16b, v0.16b, 12
								add v0.16b, v0.16b, v1.16b
								ext v1.16b, v2.16b, v0.16b, 8
								add v0.16b, v0.16b, v1.16b
								add v0.16b, v0.16b, v3.16b
							else
							end
							t0 := dst
							t0 += a1
							if_arch aarch64
								str q0, [@t0]
								dup v3.4s, v0.s[3]
							else
							end
							a1 += 16
						end
						if a1 == 0 then
							a2 = 4
							if len <u a2 then
								a2 := len
							end
							while a1 <u a2 do
								t0 = mem8[src + a1]
								mem8[dst + a1] = t0
								a1 += 1
							end
						end
						while a1 <u len do
							t0 = mem8[src + a1]
							t1 := a1
							t1 -= 4
							a2 = mem8[dst + t1]
							t0 += a2
							mem8[dst + a1] = t0
							a1 += 1
						end
						res = 1

					when fmt.FACADE_SHUFFLE4 then
						if src == dst then
							res = 0
							goto .fd_asimd_done
						end
						// nel = len >> 2; 16 elements (64B) per NEON st4 iteration!
						p0 := len
						p0 >>= 2
						a1 = 0
						a2 = 0
						while a1 <u p0 do
							t0 := p0
							t0 -= a1
							if t0 <u 16 then
								break
							end
							t0 := src
							t0 += a1
							if_arch aarch64
								ldr q0, [@t0]
							else
							end
							t0 += p0
							if_arch aarch64
								ldr q1, [@t0]
							else
							end
							t0 += p0
							if_arch aarch64
								ldr q2, [@t0]
							else
							end
							t0 += p0
							if_arch aarch64
								ldr q3, [@t0]
							else
							end
							t1 := dst
							t1 += a2
							if_arch aarch64
								st4 {v0.16b, v1.16b, v2.16b, v3.16b}, [@t1]
							else
							end
							a1 += 16
							a2 += 64
						end
						while a1 <u p0 do
							t0 := src
							t0 += a1
							t1 = mem8[t0]
							mem8[dst + a2] = t1
							t0 += p0
							a3 := a2
							a3 += 1
							t1 = mem8[t0]
							mem8[dst + a3] = t1
							t0 += p0
							a3 += 1
							t1 = mem8[t0]
							mem8[dst + a3] = t1
							t0 += p0
							a3 += 1
							t1 = mem8[t0]
							mem8[dst + a3] = t1
							a1 += 1
							a2 += 4
						end
						while a2 <u len do
							t0 = mem8[src + a2]
							mem8[dst + a2] = t0
							a2 += 1
						end
						res = 1

					when fmt.FACADE_BCN_8B then
						if src == dst then
							res = 0
							goto .fd_asimd_done
						end
						p0 := len
						p0 >>= 3
						p0 <<= 2
						a2 = 0
						a3 = 0
						a1 := src
						a1 += p0
						while a2 <u p0 do
							t0 := p0
							t0 -= a2
							if t0 <u 16 then
								break
							end
							t0 := src
							t0 += a2
							if_arch aarch64
								ldr q0, [@t0]
							else
							end
							t1 := a1
							t1 += a2
							if_arch aarch64
								ldr q1, [@t1]
								zip1 v2.4s, v0.4s, v1.4s
								zip2 v3.4s, v0.4s, v1.4s
							else
							end
							t0 := dst
							t0 += a3
							if_arch aarch64
								str q2, [@t0]
								str q3, [@t0, 16]
							else
							end
							a2 += 16
							a3 += 32
						end
						while a2 <u p0 do
							t0 = mem32[src + a2]
							mem32[dst + a3] = t0
							t0 = mem32[a1 + a2]
							t1 := a3
							t1 += 4
							mem32[dst + t1] = t0
							a2 += 4
							a3 += 8
						end
						while a3 <u len do
							t0 = mem8[src + a3]
							mem8[dst + a3] = t0
							a3 += 1
						end
						res = 1

					when fmt.FACADE_BCN_16B then
						if src == dst then
							res = 0
							goto .fd_asimd_done
						end
						p0 := len
						p0 >>= 4
						p0 <<= 3
						a2 = 0
						a3 = 0
						a1 := src
						a1 += p0
						while a2 <u p0 do
							t0 := p0
							t0 -= a2
							if t0 <u 16 then
								break
							end
							t0 := src
							t0 += a2
							if_arch aarch64
								ldr q0, [@t0]
							else
							end
							t1 := a1
							t1 += a2
							if_arch aarch64
								ldr q1, [@t1]
								zip1 v2.2d, v0.2d, v1.2d
								zip2 v3.2d, v0.2d, v1.2d
							else
							end
							t0 := dst
							t0 += a3
							if_arch aarch64
								str q2, [@t0]
								str q3, [@t0, 16]
							else
							end
							a2 += 16
							a3 += 32
						end
						while a2 <u p0 do
							t0 = mem64[src + a2]
							mem64[dst + a3] = t0
							t0 = mem64[a1 + a2]
							t1 := a3
							t1 += 8
							mem64[dst + t1] = t0
							a2 += 8
							a3 += 16
						end
						while a3 <u len do
							t0 = mem8[src + a3]
							mem8[dst + a3] = t0
							a3 += 1
						end
						res = 1

					else
						invoke decode
				end
				.fd_asimd_done:
			end
			ret
		end

	end

end

// ============================================================================
// Runtime SIMD Auto-Dispatch (opt-in region text_dispatch via std/simd/dispatch)
// ============================================================================

if_arch x86_64
	contract _cb_facade
		callback
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile_gp, ymm0..ymm4, flags
			stack_max 352
			stack_net 0
		end

		// hydro: function encode_auto(p: *const FacadeParams): bool
		contract encode_auto
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile_gp, ymm0..ymm4, flags
			stack_max 416
			stack_net 0
		end

		// hydro: function decode_auto(p: *const FacadeParams): bool
		contract decode_auto
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile_gp, ymm0..ymm4, flags
			stack_max 416
			stack_net 0
		end
	elseif_arch aarch64
		contract _cb_facade
			callback
				inputs    abi.arg0
				outputs   abi.ret0
				clobbers  abi.volatile_gp, v0..v3, flags
				stack_max 352
				stack_net 0
			end

			// hydro: function encode_auto(p: *const FacadeParams): bool
			contract encode_auto
				inputs    abi.arg0
				outputs   abi.ret0
				clobbers  abi.volatile_gp, v0..v3, flags
				stack_max 416
				stack_net 0
			end

			// hydro: function decode_auto(p: *const FacadeParams): bool
			contract decode_auto
				inputs    abi.arg0
				outputs   abi.ret0
				clobbers  abi.volatile_gp, v0..v3, flags
				stack_max 416
				stack_net 0
			end
		end

		region text_dispatch, align=16

		align 8
		_encode_dispatch_tbl:
			if_arch aarch64
				qword encode_asimd
			else
				qword encode
			end
			if_arch x86_64
				qword encode_avx2
			else
				qword 0
			end
			qword 0
			qword 0

			align 8
		_decode_dispatch_tbl:
			if_arch aarch64
				qword decode_asimd
			else
				qword decode
			end
			if_arch x86_64
				qword decode_avx2
			else
				qword 0
			end
			qword 0
			qword 0

			align 4
		encode_auto:
			do
				let a0 @ abi.arg0, r0 @ abi.ret0
				let params @ abi.s0, fn_ptr @ abi.t0
				frame save abi.lr, abi.s0, align 16
					params := a0
					addr @a0, _encode_dispatch_tbl
					invoke disp.select_host
					fn_ptr := r0
					a0 := params
					invoke_ind @fn_ptr // advise:contract _cb_facade
				end
				ret
			end

		align 4
		decode_auto:
			do
				let a0 @ abi.arg0, r0 @ abi.ret0
				let params @ abi.s0, fn_ptr @ abi.t0
				frame save abi.lr, abi.s0, align 16
					params := a0
					addr @a0, _decode_dispatch_tbl
					invoke disp.select_host
					fn_ptr := r0
					a0 := params
					invoke_ind @fn_ptr // advise:contract _cb_facade
				end
				ret
			end

		end
