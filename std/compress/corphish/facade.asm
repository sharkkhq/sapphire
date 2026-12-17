// std/compress/corphish/facade.asm — Layer 1: Corphish Reversible Pre-Transforms (Facade 0..10)
// Dependencies: std/compress/corphish/format.asm, std/enc/transforms.asm
// (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Portable 6-ABI (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`, `darwin_x64`, `win64_a64`).
// Aliasing rule: dst may alias src for NONE/DELTA*/BCJ*; src != dst is required for SHUFFLE*/BCN*.
// Regions: text

module_version 1, 0, 0

import "std/compress/corphish/format.asm" as fmt
import "std/enc/transforms.asm" as xform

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
