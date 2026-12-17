// WARNING: BROKEN / LEGACY CRYPTOGRAPHY — FOR COMPATIBILITY, FORENSICS & RESEARCH ONLY
// std/crypto/legacy/haval.asm — Layer 1: Zheng, Pieprzyk & Seberry HAVAL (1992)
// Parameterized passes in {3, 4, 5} and digest_bits in {128, 160, 192, 224, 256}.
// Zero OS, zero syscalls, zero heap allocation, 0 bytes emitted on import, --no-simd, pin-safe.
// Portable across sysv_x64, aapcs64, darwin_a64, win64_x64.

module_version 1, 0, 0

BLOCK_SIZE = 128

struct HavalCtx
	state: u32[8] // +0..31    D0..D7
	total: u64 // +32..39   total bytes hashed
	buf_len: u32 // +40..43   buffered bytes (0..127)
	passes: u32 // +44..47   3, 4, or 5
	digest_bits: u32 // +48..51   128, 160, 192, 224, or 256
	pad0: u32 // +52..55
	buf: u8[128] // +56..183  partial 128-byte block
end
assert HavalCtx.SIZE == 184
assert HavalCtx.total == 32
assert HavalCtx.buf_len == 40
assert HavalCtx.passes == 44
assert HavalCtx.digest_bits == 48
assert HavalCtx.buf == 56

struct HavalParams, layout=c
	data: u64 // +0   *const u8
	len: u64 // +8   usize
	out: u64 // +16  *u8
	passes: u32 // +24  3, 4, or 5
	digest_bits: u32 // +28  128, 160, 192, 224, or 256
end
assert HavalParams.SIZE == 32
assert HavalParams.data == 0
assert HavalParams.len == 8
assert HavalParams.out == 16
assert HavalParams.passes == 24
assert HavalParams.digest_bits == 28

// ============================================================================
// Portable Scalar Contracts
// ============================================================================

contract _f_haval
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _compress
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

contract _hash_direct
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 864
	stack_net 0
end

// hydro: function init(ctx: *HavalCtx, passes: u32, digest_bits: u32): bool
contract init
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function update(ctx: *HavalCtx, data: *const u8, len: usize)
contract update
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

// hydro: function finish(ctx: *HavalCtx, out: *u8)
contract finish
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

// hydro: function hash(params: *const HavalParams): bool
contract hash
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 864
	stack_net 0
end

// hydro: function hash_128_3(data: *const u8, len: usize, out: *u8)
contract hash_128_3
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 864
	stack_net 0
end

// hydro: function hash_160_4(data: *const u8, len: usize, out: *u8)
contract hash_160_4
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 864
	stack_net 0
end

// hydro: function hash_192_4(data: *const u8, len: usize, out: *u8)
contract hash_192_4
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 864
	stack_net 0
end

// hydro: function hash_224_5(data: *const u8, len: usize, out: *u8)
contract hash_224_5
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 864
	stack_net 0
end

// hydro: function hash_256_5(data: *const u8, len: usize, out: *u8)
contract hash_256_5
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 864
	stack_net 0
end

// ============================================================================
// Portable Scalar Implementation (region text)
// ============================================================================
region text, align=16

align 16
_iv:
	dword 0x243f6a88, 0x85a308d3, 0x13198a2e, 0x03707344
	dword 0xa4093822, 0x299f31d0, 0x082efa98, 0xec4e6c89

	align 16
_k_tbl:
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000
	dword 0x452821e6, 0x38d01377, 0xbe5466cf, 0x34e90c6c
	dword 0xc0ac29b7, 0xc97c50dd, 0x3f84d5b5, 0xb5470917
	dword 0x9216d5d9, 0x8979fb1b, 0xd1310ba6, 0x98dfb5ac
	dword 0x2ffd72db, 0xd01adfb7, 0xb8e1afed, 0x6a267e96
	dword 0xba7c9045, 0xf12c7f99, 0x24a19947, 0xb3916cf7
	dword 0x0801f2e2, 0x858efc16, 0x636920d8, 0x71574e69
	dword 0xa458fea3, 0xf4933d7e, 0x0d95748f, 0x728eb658
	dword 0x718bcd58, 0x82154aee, 0x7b54a41d, 0xc25a59b5
	dword 0x9c30d539, 0x2af26013, 0xc5d1b023, 0x286085f0
	dword 0xca417918, 0xb8db38ef, 0x8e79dcb0, 0x603a180e
	dword 0x6c9e0e8b, 0xb01e8a3e, 0xd71577c1, 0xbd314b27
	dword 0x78af2fda, 0x55605c60, 0xe65525f3, 0xaa55ab94
	dword 0x57489862, 0x63e81440, 0x55ca396a, 0x2aab10b6
	dword 0xb4cc5c34, 0x1141e8ce, 0xa15486af, 0x7c72e993
	dword 0xb3ee1411, 0x636fbc2a, 0x2ba9c55d, 0x741831f6
	dword 0xce5c3e16, 0x9b87931e, 0xafd6ba33, 0x6c24cf5c
	dword 0x7a325381, 0x28958677, 0x3b8f4898, 0x6b4bb9af
	dword 0xc4bfe81b, 0x66282193, 0x61d809cc, 0xfb21a991
	dword 0x487cac60, 0x5dec8032, 0xef845d5d, 0xe98575b1
	dword 0xdc262302, 0xeb651b88, 0x23893e81, 0xd396acc5
	dword 0x0f6d6ff3, 0x83f44239, 0x2e0b4482, 0xa4842004
	dword 0x69c8f04a, 0x9e1f9b5e, 0x21c66842, 0xf6e96c9a
	dword 0x670c9c61, 0xabd388f0, 0x6a51a0d2, 0xd8542f68
	dword 0x960fa728, 0xab5133a3, 0x6eef0b6c, 0x137a3be4
	dword 0xba3bf050, 0x7efb2a98, 0xa1f1651d, 0x39af0176
	dword 0x66ca593e, 0x82430e88, 0x8cee8619, 0x456f9fb4
	dword 0x7d84a5c3, 0x3b8b5ebe, 0xe06f75d8, 0x85c12073
	dword 0x401a449f, 0x56c16aa6, 0x4ed3aa62, 0x363f7706
	dword 0x1bfedf72, 0x429b023d, 0x37d0d724, 0xd00a1248
	dword 0xdb0fead3, 0x49f1c09b, 0x075372c9, 0x80991b7b
	dword 0x25d479d8, 0xf6e8def7, 0xe3fe501a, 0xb6794c3b
	dword 0x976ce0bd, 0x04c006ba, 0xc1a94fb6, 0x409f60c4

	align 16
_ord_tbl:
	byte 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15
	byte 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31
	byte 5, 14, 26, 18, 11, 28, 7, 16, 0, 23, 20, 22, 1, 10, 4, 8
	byte 30, 3, 21, 9, 17, 24, 29, 6, 19, 12, 15, 13, 2, 25, 31, 27
	byte 19, 9, 4, 20, 28, 17, 8, 22, 29, 14, 25, 12, 24, 30, 16, 26
	byte 31, 15, 7, 3, 1, 0, 18, 27, 13, 6, 21, 10, 23, 11, 5, 2
	byte 24, 4, 0, 14, 2, 7, 28, 23, 26, 6, 30, 20, 18, 25, 19, 3
	byte 22, 11, 31, 21, 8, 27, 12, 9, 1, 29, 5, 15, 17, 10, 16, 13
	byte 27, 3, 21, 26, 17, 11, 20, 29, 19, 0, 12, 7, 13, 8, 31, 10
	byte 5, 9, 14, 30, 18, 6, 28, 24, 2, 23, 16, 22, 4, 1, 25, 15

	align 16
_phi_tbl:
	byte 1, 0, 3, 5, 6, 2, 4, 0
	byte 4, 2, 1, 0, 5, 3, 6, 0
	byte 6, 1, 2, 3, 4, 5, 0, 0
	byte 0, 0, 0, 0, 0, 0, 0, 0
	byte 0, 0, 0, 0, 0, 0, 0, 0
	byte 2, 6, 1, 4, 5, 3, 0, 0
	byte 3, 5, 2, 0, 1, 6, 4, 0
	byte 1, 4, 3, 6, 0, 2, 5, 0
	byte 6, 4, 0, 5, 2, 1, 3, 0
	byte 0, 0, 0, 0, 0, 0, 0, 0
	byte 3, 4, 1, 0, 5, 2, 6, 0
	byte 6, 2, 1, 0, 3, 4, 5, 0
	byte 2, 6, 0, 4, 3, 1, 5, 0
	byte 1, 5, 3, 2, 0, 4, 6, 0
	byte 2, 5, 0, 6, 4, 3, 1, 0

	// _f_haval(arg0=pass_idx 0..4, arg1=u32[7]* x_arr [x6,x5,x4,x3,x2,x1,x0]) -> ret0
	align 16
_f_haval:
	do
		let p_in @ abi.arg0, xp @ abi.arg1, r0 @ abi.ret0
		let vx6 @ abi.s0, vx5 @ abi.s1, vx4 @ abi.s2, vx3 @ abi.s3, vx2 @ abi.s4
		let vx1 @ abi.arg2, vx0 @ abi.arg3
		let acc @ abi.t0, tmp @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			vx6 = mem32[xp + 0]
			vx5 = mem32[xp + 4]
			vx4 = mem32[xp + 8]
			vx3 = mem32[xp + 12]
			vx2 = mem32[xp + 16]
			vx1 = mem32[xp + 20]
			vx0 = mem32[xp + 24]
			acc = 0

			match p_in
				when 0 then
					// f1 = (x1&x4)^(x2&x5)^(x3&x6)^(x0&x1)^x0
					acc = vx1
					acc &= vx4
					tmp = vx2
					tmp &= vx5
					acc ~= tmp
					tmp = vx3
					tmp &= vx6
					acc ~= tmp
					tmp = vx0
					tmp &= vx1
					acc ~= tmp
					acc ~= vx0
				when 1 then
					// f2 = (x1&x2&x3)^(x2&x4&x5)^(x1&x2)^(x1&x4)^(x2&x6)^(x3&x5)^(x4&x5)^(x0&x2)^x0
					acc = vx1
					acc &= vx2
					acc &= vx3
					tmp = vx2
					tmp &= vx4
					tmp &= vx5
					acc ~= tmp
					tmp = vx1
					tmp &= vx2
					acc ~= tmp
					tmp = vx1
					tmp &= vx4
					acc ~= tmp
					tmp = vx2
					tmp &= vx6
					acc ~= tmp
					tmp = vx3
					tmp &= vx5
					acc ~= tmp
					tmp = vx4
					tmp &= vx5
					acc ~= tmp
					tmp = vx0
					tmp &= vx2
					acc ~= tmp
					acc ~= vx0
				when 2 then
					// f3 = (x1&x2&x3)^(x1&x4)^(x2&x5)^(x3&x6)^(x0&x3)^x0
					acc = vx1
					acc &= vx2
					acc &= vx3
					tmp = vx1
					tmp &= vx4
					acc ~= tmp
					tmp = vx2
					tmp &= vx5
					acc ~= tmp
					tmp = vx3
					tmp &= vx6
					acc ~= tmp
					tmp = vx0
					tmp &= vx3
					acc ~= tmp
					acc ~= vx0
				when 3 then
					// f4 = (x1&x2&x3)^(x2&x4&x5)^(x3&x4&x6)^(x1&x4)^(x2&x6)^(x3&x4)^(x3&x5)^(x3&x6)^(x4&x5)^(x4&x6)^(x0&x4)^x0
					acc = vx1
					acc &= vx2
					acc &= vx3
					tmp = vx2
					tmp &= vx4
					tmp &= vx5
					acc ~= tmp
					tmp = vx3
					tmp &= vx4
					tmp &= vx6
					acc ~= tmp
					tmp = vx1
					tmp &= vx4
					acc ~= tmp
					tmp = vx2
					tmp &= vx6
					acc ~= tmp
					tmp = vx3
					tmp &= vx4
					acc ~= tmp
					tmp = vx3
					tmp &= vx5
					acc ~= tmp
					tmp = vx3
					tmp &= vx6
					acc ~= tmp
					tmp = vx4
					tmp &= vx5
					acc ~= tmp
					tmp = vx4
					tmp &= vx6
					acc ~= tmp
					tmp = vx0
					tmp &= vx4
					acc ~= tmp
					acc ~= vx0
				when 4 then
					// f5 = (x1&x4)^(x2&x5)^(x3&x6)^(x0&x1&x2&x3)^(x0&x5)^x0
					acc = vx1
					acc &= vx4
					tmp = vx2
					tmp &= vx5
					acc ~= tmp
					tmp = vx3
					tmp &= vx6
					acc ~= tmp
					tmp = vx0
					tmp &= vx1
					tmp &= vx2
					tmp &= vx3
					acc ~= tmp
					tmp = vx0
					tmp &= vx5
					acc ~= tmp
					acc ~= vx0
			end
			r0 = acc
		end
		ret
	end

// _compress(arg0=u32[8]* state, arg1=const u8[128]* block, arg2=passes 3..5)
align 16
_compress:
	do
		let st_in @ abi.arg0, blk_in @ abi.arg1, pass_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let wp @ abi.s0, tp @ abi.s1, p_idx @ abi.s2, r_idx @ abi.s3, tbl_p @ abi.s4
		let tmp0 @ abi.t0, tmp1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(w: u32[32], tv: u32[8], xv: u32[8], st_p: u64, n_pass: u64), align 16
			mem64[stack + frame.st_p] = st_in
			mem64[stack + frame.n_pass] = pass_in
			addr_stack @wp, frame.w
			addr_stack @tp, frame.tv

			r_idx = 0
			while r_idx <u 32 do
				tmp0 = mem32[blk_in + r_idx * 4]
				mem32[wp + r_idx * 4] = tmp0
				r_idx += 1
			end

			r_idx = 0
			while r_idx <u 8 do
				tmp0 = mem32[st_in + r_idx * 4]
				mem32[tp + r_idx * 4] = tmp0
				r_idx += 1
			end

			p_idx = 0
			while p_idx <u 5 do
				tmp0 = mem64[stack + frame.n_pass]
				if p_idx >=u tmp0 then
					break
				end
				// Precompute phi pointer for (n_pass, p_idx): ((n_pass - 3) * 5 + p_idx) * 8
				tmp0 = mem64[stack + frame.n_pass]
				tmp0 -= 3
				tmp1 = tmp0
				tmp1 <<= 2
				tmp0 += tmp1
				tmp0 += p_idx
				tmp0 <<= 3
				addr.near @tbl_p, _phi_tbl
				tbl_p += tmp0

				r_idx = 0
				while r_idx <u 32 do
					// Gather permuted 7 inputs into frame.xv
					addr_stack @a1, frame.xv
					tmp0 = mem8[tbl_p + 0]
					tmp1 = mem32[tp + tmp0 * 4]
					mem32[a1 + 0] = tmp1
					tmp0 = mem8[tbl_p + 1]
					tmp1 = mem32[tp + tmp0 * 4]
					mem32[a1 + 4] = tmp1
					tmp0 = mem8[tbl_p + 2]
					tmp1 = mem32[tp + tmp0 * 4]
					mem32[a1 + 8] = tmp1
					tmp0 = mem8[tbl_p + 3]
					tmp1 = mem32[tp + tmp0 * 4]
					mem32[a1 + 12] = tmp1
					tmp0 = mem8[tbl_p + 4]
					tmp1 = mem32[tp + tmp0 * 4]
					mem32[a1 + 16] = tmp1
					tmp0 = mem8[tbl_p + 5]
					tmp1 = mem32[tp + tmp0 * 4]
					mem32[a1 + 20] = tmp1
					tmp0 = mem8[tbl_p + 6]
					tmp1 = mem32[tp + tmp0 * 4]
					mem32[a1 + 24] = tmp1

					a0 = p_idx
					invoke _f_haval

					// nv = ror32(fv, 7) + ror32(T[7], 11) + W[ord[p][i]] + K[p][i]
					tmp0 = r0
					tmp0 = rol32(tmp0, 25)
					tmp1 = mem32[tp + 28]
					tmp1 = rol32(tmp1, 21)
					tmp0 += tmp1

					addr.near @a0, _ord_tbl
					tmp1 = p_idx
					tmp1 <<= 5
					a0 += tmp1
					tmp1 = mem8[a0 + r_idx]
					tmp1 = mem32[wp + tmp1 * 4]
					tmp0 += tmp1

					addr.near @a0, _k_tbl
					tmp1 = p_idx
					tmp1 <<= 7
					a0 += tmp1
					tmp1 = mem32[a0 + r_idx * 4]
					tmp0 += tmp1

					// Shift T: T = [nv, T0, T1, T2, T3, T4, T5, T6]
					tmp1 = mem32[tp + 24]
					mem32[tp + 28] = tmp1
					tmp1 = mem32[tp + 20]
					mem32[tp + 24] = tmp1
					tmp1 = mem32[tp + 16]
					mem32[tp + 20] = tmp1
					tmp1 = mem32[tp + 12]
					mem32[tp + 16] = tmp1
					tmp1 = mem32[tp + 8]
					mem32[tp + 12] = tmp1
					tmp1 = mem32[tp + 4]
					mem32[tp + 8] = tmp1
					tmp1 = mem32[tp + 0]
					mem32[tp + 4] = tmp1
					mem32[tp + 0] = tmp0

					r_idx += 1
				end

				p_idx += 1
			end

			tbl_p = mem64[stack + frame.st_p]
			r_idx = 0
			while r_idx <u 8 do
				tmp0 = mem32[tbl_p + r_idx * 4]
				tmp1 = mem32[tp + r_idx * 4]
				tmp0 += tmp1
				mem32[tbl_p + r_idx * 4] = tmp0
				r_idx += 1
			end
		end
		ret
	end

// init(arg0=HavalCtx*, arg1=passes 3..5, arg2=digest_bits 128|160|192|224|256) -> ret0 bool
align 16
init:
	do
		let ctx @ abi.arg0, pass_in @ abi.arg1, bits_in @ abi.arg2
		let ivp @ abi.arg3, r0 @ abi.ret0
		let tmp0 @ abi.t0, tmp1 @ abi.t1

		if pass_in <u 3 then
			r0 = 0
			ret
		end
		if pass_in >u 5 then
			r0 = 0
			ret
		end

		tmp0 = 0
		match bits_in
			when 128 then
				tmp0 = 1
			when 160 then
				tmp0 = 1
			when 192 then
				tmp0 = 1
			when 224 then
				tmp0 = 1
			when 256 then
				tmp0 = 1
		end
		if tmp0 == 0 then
			r0 = 0
			ret
		end

		addr.near @ivp, _iv
		tmp1 = 0
		while tmp1 <u 8 do
			tmp0 = mem32[ivp + tmp1 * 4]
			mem32[ctx + tmp1 * 4] = tmp0
			tmp1 += 1
		end
		tmp0 = 0
		mem64[ctx + HavalCtx.total] = tmp0
		mem32[ctx + HavalCtx.buf_len] = tmp0
		mem32[ctx + HavalCtx.passes] = pass_in
		mem32[ctx + HavalCtx.digest_bits] = bits_in
		r0 = 1
		ret
	end

// update(arg0=HavalCtx*, arg1=const u8* data, arg2=usize len)
align 16
update:
	do
		let ctx_in @ abi.arg0, data_in @ abi.arg1, len_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dst_p @ abi.arg3, take @ abi.arg2, idx @ abi.arg0
		let tmp0 @ abi.t0
		let ctx @ abi.s0, src @ abi.s1, rem @ abi.s2, blen @ abi.s3

		if len_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx = ctx_in
			src = data_in
			rem = len_in

			tmp0 = mem64[ctx + HavalCtx.total]
			tmp0 += rem
			mem64[ctx + HavalCtx.total] = tmp0

			blen = mem32[ctx + HavalCtx.buf_len]
			if blen ~= 0 then
				take = 128
				take -= blen
				if rem <u take then
					take = rem
				end
				dst_p = ctx
				dst_p += HavalCtx.buf
				dst_p += blen
				idx = 0
				while idx <u take do
					tmp0 = mem8[src + idx]
					mem8[dst_p + idx] = tmp0
					idx += 1
				end
				src += take
				rem -= take
				blen += take
				if blen == 128 then
					a0 = ctx
					a1 = ctx
					a1 += HavalCtx.buf
					a2 = mem32[ctx + HavalCtx.passes]
					invoke _compress
					blen = 0
				end
			end

			while rem >=u 128 do
				a0 = ctx
				a1 = src
				a2 = mem32[ctx + HavalCtx.passes]
				invoke _compress
				src += 128
				rem -= 128
			end

			if rem ~= 0 then
				dst_p = ctx
				dst_p += HavalCtx.buf
				idx = 0
				while idx <u rem do
					tmp0 = mem8[src + idx]
					mem8[dst_p + idx] = tmp0
					idx += 1
				end
				blen = rem
			end

			mem32[ctx + HavalCtx.buf_len] = blen
		end
		ret
	end

// finish(arg0=HavalCtx*, arg1=u8* out)
align 16
finish:
	do
		let ctx_in @ abi.arg0, out_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, buf_p @ abi.arg3
		let ctx @ abi.s0, outp @ abi.s1, idx @ abi.s2, dbits @ abi.s3, wv @ abi.s4
		let tmp0 @ abi.t0, tmp1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = ctx_in
			outp = out_in

			buf_p = ctx
			buf_p += HavalCtx.buf
			idx = mem32[ctx + HavalCtx.buf_len]
			tmp0 = 0x01
			mem8[buf_p + idx] = tmp0
			idx += 1

			if idx >u 118 then
				while idx <u 128 do
					tmp0 = 0
					mem8[buf_p + idx] = tmp0
					idx += 1
				end
				a0 = ctx
				a1 = ctx
				a1 += HavalCtx.buf
				a2 = mem32[ctx + HavalCtx.passes]
				invoke _compress
				idx = 0
			end

			buf_p = ctx
			buf_p += HavalCtx.buf
			while idx <u 118 do
				tmp0 = 0
				mem8[buf_p + idx] = tmp0
				idx += 1
			end

			// 2-byte HAVAL trailer: version=1 | (passes << 3) | (digest_bits << 6)
			dbits = mem32[ctx + HavalCtx.digest_bits]
			tmp0 = mem32[ctx + HavalCtx.passes]
			tmp0 <<= 3
			tmp0 |= 1
			tmp1 = dbits
			tmp1 <<= 6
			tmp0 |= tmp1
			mem16[buf_p + 118] = tmp0

			// 64-bit LE bit length at +120
			tmp0 = mem64[ctx + HavalCtx.total]
			tmp0 <<= 3
			mem64[buf_p + 120] = tmp0

			a0 = ctx
			a1 = buf_p
			a2 = mem32[ctx + HavalCtx.passes]
			invoke _compress

			// Tailor 256-bit state D0..D7 to digest_bits
			match dbits
				when 128 then
					// D0 += ror32((D7&0xff)|(D6&0xff000000)|(D5&0xff0000)|(D4&0xff00), 8)
					wv = mem32[ctx + 28]
					wv &= 0x000000ff
					tmp0 = mem32[ctx + 24]
					tmp1 = 0xff
					tmp1 <<= 24
					tmp0 &= tmp1
					wv |= tmp0
					tmp0 = mem32[ctx + 20]
					tmp0 &= 0x00ff0000
					wv |= tmp0
					tmp0 = mem32[ctx + 16]
					tmp0 &= 0x0000ff00
					wv |= tmp0
					wv = rol32(wv, 24)
					tmp0 = mem32[ctx + 0]
					tmp0 += wv
					mem32[outp + 0] = tmp0

					// D1 += ror32((D7&0xff00)|(D6&0xff)|(D5&0xff000000)|(D4&0xff0000), 16)
					wv = mem32[ctx + 28]
					wv &= 0x0000ff00
					tmp0 = mem32[ctx + 24]
					tmp0 &= 0x000000ff
					wv |= tmp0
					tmp0 = mem32[ctx + 20]
					tmp1 = 0xff
					tmp1 <<= 24
					tmp0 &= tmp1
					wv |= tmp0
					tmp0 = mem32[ctx + 16]
					tmp0 &= 0x00ff0000
					wv |= tmp0
					wv = rol32(wv, 16)
					tmp0 = mem32[ctx + 4]
					tmp0 += wv
					mem32[outp + 4] = tmp0

					// D2 += ror32((D7&0xff0000)|(D6&0xff00)|(D5&0xff)|(D4&0xff000000), 24)
					wv = mem32[ctx + 28]
					wv &= 0x00ff0000
					tmp0 = mem32[ctx + 24]
					tmp0 &= 0x0000ff00
					wv |= tmp0
					tmp0 = mem32[ctx + 20]
					tmp0 &= 0x000000ff
					wv |= tmp0
					tmp0 = mem32[ctx + 16]
					tmp1 = 0xff
					tmp1 <<= 24
					tmp0 &= tmp1
					wv |= tmp0
					wv = rol32(wv, 8)
					tmp0 = mem32[ctx + 8]
					tmp0 += wv
					mem32[outp + 8] = tmp0

					// D3 += (D7&0xff000000)|(D6&0xff0000)|(D5&0xff00)|(D4&0xff)
					wv = mem32[ctx + 28]
					tmp1 = 0xff
					tmp1 <<= 24
					wv &= tmp1
					tmp0 = mem32[ctx + 24]
					tmp0 &= 0x00ff0000
					wv |= tmp0
					tmp0 = mem32[ctx + 20]
					tmp0 &= 0x0000ff00
					wv |= tmp0
					tmp0 = mem32[ctx + 16]
					tmp0 &= 0x000000ff
					wv |= tmp0
					tmp0 = mem32[ctx + 12]
					tmp0 += wv
					mem32[outp + 12] = tmp0
				when 160 then
					wv = mem32[ctx + 28]
					wv &= 0x0000003f
					tmp0 = mem32[ctx + 24]
					tmp1 = 0xfe
					tmp1 <<= 24
					tmp0 &= tmp1
					wv |= tmp0
					tmp0 = mem32[ctx + 20]
					tmp0 &= 0x01f80000
					wv |= tmp0
					wv = rol32(wv, 13)
					tmp0 = mem32[ctx + 0]
					tmp0 += wv
					mem32[outp + 0] = tmp0

					wv = mem32[ctx + 28]
					wv &= 0x00000fc0
					tmp0 = mem32[ctx + 24]
					tmp0 &= 0x0000003f
					wv |= tmp0
					tmp0 = mem32[ctx + 20]
					tmp1 = 0xfe
					tmp1 <<= 24
					tmp0 &= tmp1
					wv |= tmp0
					wv = rol32(wv, 7)
					tmp0 = mem32[ctx + 4]
					tmp0 += wv
					mem32[outp + 4] = tmp0

					wv = mem32[ctx + 28]
					wv &= 0x0007f000
					tmp0 = mem32[ctx + 24]
					tmp0 &= 0x00000fc0
					wv |= tmp0
					tmp0 = mem32[ctx + 20]
					tmp0 &= 0x0000003f
					wv |= tmp0
					tmp0 = mem32[ctx + 8]
					tmp0 += wv
					mem32[outp + 8] = tmp0

					wv = mem32[ctx + 28]
					wv &= 0x01f80000
					tmp0 = mem32[ctx + 24]
					tmp0 &= 0x0007f000
					wv |= tmp0
					tmp0 = mem32[ctx + 20]
					tmp0 &= 0x00000fc0
					wv |= tmp0
					wv >>= 6
					tmp0 = mem32[ctx + 12]
					tmp0 += wv
					mem32[outp + 12] = tmp0

					wv = mem32[ctx + 28]
					tmp1 = 0xfe
					tmp1 <<= 24
					wv &= tmp1
					tmp0 = mem32[ctx + 24]
					tmp0 &= 0x01f80000
					wv |= tmp0
					tmp0 = mem32[ctx + 20]
					tmp0 &= 0x0007f000
					wv |= tmp0
					wv >>= 12
					tmp0 = mem32[ctx + 16]
					tmp0 += wv
					mem32[outp + 16] = tmp0
				when 192 then
					wv = mem32[ctx + 28]
					wv &= 0x0000001f
					tmp0 = mem32[ctx + 24]
					tmp1 = 0xfc
					tmp1 <<= 24
					tmp0 &= tmp1
					wv |= tmp0
					wv = rol32(wv, 6)
					tmp0 = mem32[ctx + 0]
					tmp0 += wv
					mem32[outp + 0] = tmp0

					wv = mem32[ctx + 28]
					wv &= 0x000003e0
					tmp0 = mem32[ctx + 24]
					tmp0 &= 0x0000001f
					wv |= tmp0
					tmp0 = mem32[ctx + 4]
					tmp0 += wv
					mem32[outp + 4] = tmp0

					wv = mem32[ctx + 28]
					wv &= 0x0000fc00
					tmp0 = mem32[ctx + 24]
					tmp0 &= 0x000003e0
					wv |= tmp0
					wv >>= 5
					tmp0 = mem32[ctx + 8]
					tmp0 += wv
					mem32[outp + 8] = tmp0

					wv = mem32[ctx + 28]
					wv &= 0x001f0000
					tmp0 = mem32[ctx + 24]
					tmp0 &= 0x0000fc00
					wv |= tmp0
					wv >>= 10
					tmp0 = mem32[ctx + 12]
					tmp0 += wv
					mem32[outp + 12] = tmp0

					wv = mem32[ctx + 28]
					wv &= 0x03e00000
					tmp0 = mem32[ctx + 24]
					tmp0 &= 0x001f0000
					wv |= tmp0
					wv >>= 16
					tmp0 = mem32[ctx + 16]
					tmp0 += wv
					mem32[outp + 16] = tmp0

					wv = mem32[ctx + 28]
					tmp1 = 0xfc
					tmp1 <<= 24
					wv &= tmp1
					tmp0 = mem32[ctx + 24]
					tmp0 &= 0x03e00000
					wv |= tmp0
					wv >>= 21
					tmp0 = mem32[ctx + 20]
					tmp0 += wv
					mem32[outp + 20] = tmp0
				when 224 then
					wv = mem32[ctx + 28]
					tmp0 = wv
					tmp0 &= 0x0f
					tmp1 = mem32[ctx + 0]
					tmp1 += tmp0
					mem32[outp + 0] = tmp1

					tmp0 = wv
					tmp0 >>= 4
					tmp0 &= 0x1f
					tmp1 = mem32[ctx + 4]
					tmp1 += tmp0
					mem32[outp + 4] = tmp1

					tmp0 = wv
					tmp0 >>= 9
					tmp0 &= 0x0f
					tmp1 = mem32[ctx + 8]
					tmp1 += tmp0
					mem32[outp + 8] = tmp1

					tmp0 = wv
					tmp0 >>= 13
					tmp0 &= 0x1f
					tmp1 = mem32[ctx + 12]
					tmp1 += tmp0
					mem32[outp + 12] = tmp1

					tmp0 = wv
					tmp0 >>= 18
					tmp0 &= 0x0f
					tmp1 = mem32[ctx + 16]
					tmp1 += tmp0
					mem32[outp + 16] = tmp1

					tmp0 = wv
					tmp0 >>= 22
					tmp0 &= 0x1f
					tmp1 = mem32[ctx + 20]
					tmp1 += tmp0
					mem32[outp + 20] = tmp1

					tmp0 = wv
					tmp0 >>= 27
					tmp0 &= 0x1f
					tmp1 = mem32[ctx + 24]
					tmp1 += tmp0
					mem32[outp + 24] = tmp1
				when 256 then
					idx = 0
					while idx <u 8 do
						tmp0 = mem32[ctx + idx * 4]
						mem32[outp + idx * 4] = tmp0
						idx += 1
					end
			end
		end
		ret
	end

// hash(arg0=const HavalParams*) -> ret0 bool
align 16
hash:
	do
		let p_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let pp @ abi.s0, ctxp @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, locals(ctx: u8[184]), align 16
			pp = p_in
			addr_stack @ctxp, frame.ctx

			a0 = ctxp
			a1 = mem32[pp + HavalParams.passes]
			a2 = mem32[pp + HavalParams.digest_bits]
			invoke init
			if r0 == 0 then
				// invalid passes or digest_bits
			else
				a0 = ctxp
				a1 = mem64[pp + HavalParams.data]
				a2 = mem64[pp + HavalParams.len]
				invoke update

				a0 = ctxp
				a1 = mem64[pp + HavalParams.out]
				invoke finish
				r0 = 1
			end
		end
		ret
	end

// _hash_direct(arg0=data, arg1=len, arg2=out, arg3=packed (passes | (bits << 8)))
align 16
_hash_direct:
	do
		let dp_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2, pack_in @ abi.arg3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dp @ abi.s0, dlen @ abi.s1, outp @ abi.s2, pack @ abi.s3, ctxp @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: u8[184]), align 16
			dp = dp_in
			dlen = len_in
			outp = out_in
			pack = pack_in
			addr_stack @ctxp, frame.ctx

			a0 = ctxp
			a1 = pack
			a1 &= 0xff
			a2 = pack
			a2 >>= 8
			a2 <<= 5
			invoke init

			a0 = ctxp
			a1 = dp
			a2 = dlen
			invoke update

			a0 = ctxp
			a1 = outp
			invoke finish
		end
		ret
	end

align 16
hash_128_3:
	do
		let a3 @ abi.arg3
		a3 = 0x0403
		tail_invoke _hash_direct
	end

align 16
hash_160_4:
	do
		let a3 @ abi.arg3
		a3 = 0x0504
		tail_invoke _hash_direct
	end

align 16
hash_192_4:
	do
		let a3 @ abi.arg3
		a3 = 0x0604
		tail_invoke _hash_direct
	end

align 16
hash_224_5:
	do
		let a3 @ abi.arg3
		a3 = 0x0705
		tail_invoke _hash_direct
	end

align 16
hash_256_5:
	do
		let a3 @ abi.arg3
		a3 = 0x0805
		tail_invoke _hash_direct
	end

end
