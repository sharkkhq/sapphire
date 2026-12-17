// WARNING: BROKEN / LEGACY CRYPTOGRAPHY — FOR COMPATIBILITY, FORENSICS & RESEARCH ONLY
// std/crypto/legacy/ripemd.asm — Layer 1: RIPEMD-128, RIPEMD-160 (ISO/IEC 10118-3), RIPEMD-256 & RIPEMD-320
// Dobbertin, Bosselaers & Preneel (1996).
// Zero OS, zero syscalls, zero heap allocation, 0 bytes emitted on import, --no-simd, pin-safe.
// Portable across sysv_x64, aapcs64, darwin_a64, win64_x64.

module_version 1, 0, 0

DIGEST_SIZE_128 = 16
DIGEST_SIZE_160 = 20
DIGEST_SIZE_256 = 32
DIGEST_SIZE_320 = 40
BLOCK_SIZE = 64

struct Ripemd128Ctx
	state: u32[4] // +0..15
	total: u64 // +16..23
	buf_len: u32 // +24..27
	pad0: u32 // +28..31
	buf: u8[64] // +32..95
end
assert Ripemd128Ctx.SIZE == 96
assert Ripemd128Ctx.total == 16
assert Ripemd128Ctx.buf_len == 24
assert Ripemd128Ctx.buf == 32

struct Ripemd160Ctx
	state: u32[5] // +0..19
	pad0: u32 // +20..23
	total: u64 // +24..31
	buf_len: u32 // +32..35
	pad1: u32 // +36..39
	buf: u8[64] // +40..103
end
assert Ripemd160Ctx.SIZE == 104
assert Ripemd160Ctx.total == 24
assert Ripemd160Ctx.buf_len == 32
assert Ripemd160Ctx.buf == 40

struct Ripemd256Ctx
	state: u32[8] // +0..31
	total: u64 // +32..39
	buf_len: u32 // +40..43
	pad0: u32 // +44..47
	buf: u8[64] // +48..111
end
assert Ripemd256Ctx.SIZE == 112
assert Ripemd256Ctx.total == 32
assert Ripemd256Ctx.buf_len == 40
assert Ripemd256Ctx.buf == 48

struct Ripemd320Ctx
	state: u32[10] // +0..39
	total: u64 // +40..47
	buf_len: u32 // +48..51
	pad0: u32 // +52..55
	buf: u8[64] // +56..119
end
assert Ripemd320Ctx.SIZE == 120
assert Ripemd320Ctx.total == 40
assert Ripemd320Ctx.buf_len == 48
assert Ripemd320Ctx.buf == 56

// ============================================================================
// Portable Scalar Contracts
// ============================================================================

contract _rol32
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _f_rmd
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _compress_128_256
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract _compress_160_320
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract _update_common
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

contract _finish_common
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

contract _hash_common
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 608
	stack_net 0
end

// hydro: function init_128(ctx: *Ripemd128Ctx)
contract init_128
	inputs abi.arg0
	outputs none
	clobbers abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function update_128(ctx: *Ripemd128Ctx, data: *const u8, len: usize)
contract update_128
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

// hydro: function finish_128(ctx: *Ripemd128Ctx, out: *u8)
contract finish_128
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

// hydro: function hash_128(data: *const u8, len: usize, out: *u8)
contract hash_128
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 608
	stack_net 0
end

// hydro: function init_160(ctx: *Ripemd160Ctx)
contract init_160
	inputs abi.arg0
	outputs none
	clobbers abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function update_160(ctx: *Ripemd160Ctx, data: *const u8, len: usize)
contract update_160
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

// hydro: function finish_160(ctx: *Ripemd160Ctx, out: *u8)
contract finish_160
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

// hydro: function hash_160(data: *const u8, len: usize, out: *u8)
contract hash_160
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 608
	stack_net 0
end

// hydro: function init_256(ctx: *Ripemd256Ctx)
contract init_256
	inputs abi.arg0
	outputs none
	clobbers abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function update_256(ctx: *Ripemd256Ctx, data: *const u8, len: usize)
contract update_256
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

// hydro: function finish_256(ctx: *Ripemd256Ctx, out: *u8)
contract finish_256
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

// hydro: function hash_256(data: *const u8, len: usize, out: *u8)
contract hash_256
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 608
	stack_net 0
end

// hydro: function init_320(ctx: *Ripemd320Ctx)
contract init_320
	inputs abi.arg0
	outputs none
	clobbers abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function update_320(ctx: *Ripemd320Ctx, data: *const u8, len: usize)
contract update_320
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

// hydro: function finish_320(ctx: *Ripemd320Ctx, out: *u8)
contract finish_320
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

// hydro: function hash_320(data: *const u8, len: usize, out: *u8)
contract hash_320
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 608
	stack_net 0
end

// ============================================================================
// Portable Scalar Implementation (region text)
// ============================================================================
region text, align=16

align 16
_iv_lo:
	dword 0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476, 0xc3d2e1f0
_iv_hi:
	dword 0x76543210, 0xfedcba98, 0x89abcdef, 0x01234567, 0x3c2d1e0f

_kl:
	dword 0x00000000, 0x5a827999, 0x6ed9eba1, 0x8f1bbcdc, 0xa953fd4e
_kr128:
	dword 0x50a28be6, 0x5c4dd124, 0x6d703ef3, 0x00000000
_kr160:
	dword 0x50a28be6, 0x5c4dd124, 0x6d703ef3, 0x7a6d76e9, 0x00000000

_rl:
	byte 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15
	byte 7, 4, 13, 1, 10, 6, 15, 3, 12, 0, 9, 5, 2, 14, 11, 8
	byte 3, 10, 14, 4, 9, 15, 8, 1, 2, 7, 0, 6, 13, 11, 5, 12
	byte 1, 9, 11, 10, 0, 8, 12, 4, 13, 3, 7, 15, 14, 5, 6, 2
	byte 4, 0, 5, 9, 7, 12, 2, 10, 14, 1, 3, 8, 11, 6, 15, 13

_rr:
	byte 5, 14, 7, 0, 9, 2, 11, 4, 13, 6, 15, 8, 1, 10, 3, 12
	byte 6, 11, 3, 7, 0, 13, 5, 10, 14, 15, 8, 12, 4, 9, 1, 2
	byte 15, 5, 1, 3, 7, 14, 6, 9, 11, 8, 12, 2, 10, 0, 4, 13
	byte 8, 6, 4, 1, 3, 11, 15, 0, 5, 12, 2, 13, 9, 7, 10, 14
	byte 12, 15, 10, 4, 1, 5, 8, 7, 6, 2, 13, 14, 0, 3, 9, 11

_sl:
	byte 11, 14, 15, 12, 5, 8, 7, 9, 11, 13, 14, 15, 6, 7, 9, 8
	byte 7, 6, 8, 13, 11, 9, 7, 15, 7, 12, 15, 9, 11, 7, 13, 12
	byte 11, 13, 6, 7, 14, 9, 13, 15, 14, 8, 13, 6, 5, 12, 7, 5
	byte 11, 12, 14, 15, 14, 15, 9, 8, 9, 14, 5, 6, 8, 6, 5, 12
	byte 9, 15, 5, 11, 6, 8, 13, 12, 5, 12, 13, 14, 11, 8, 5, 6

_sr:
	byte 8, 9, 9, 11, 13, 15, 15, 5, 7, 7, 8, 11, 14, 14, 12, 6
	byte 9, 13, 15, 7, 12, 8, 9, 11, 7, 7, 12, 7, 6, 15, 13, 11
	byte 9, 7, 15, 11, 8, 6, 6, 14, 12, 13, 5, 14, 13, 13, 7, 5
	byte 15, 5, 8, 11, 14, 14, 6, 14, 6, 9, 12, 9, 12, 5, 15, 8
	byte 8, 5, 12, 9, 12, 5, 14, 6, 8, 13, 6, 5, 15, 13, 11, 11

	// _rol32(arg0=val, arg1=shift in 5..15) -> ret0
	align 16
_rol32:
	do
		let val @ abi.arg0, sh @ abi.arg1, tmp @ abi.t0, r0 @ abi.ret0
		tmp = val
		match sh
			when 5 then
				tmp = rol32(tmp, 5)
			when 6 then
				tmp = rol32(tmp, 6)
			when 7 then
				tmp = rol32(tmp, 7)
			when 8 then
				tmp = rol32(tmp, 8)
			when 9 then
				tmp = rol32(tmp, 9)
			when 10 then
				tmp = rol32(tmp, 10)
			when 11 then
				tmp = rol32(tmp, 11)
			when 12 then
				tmp = rol32(tmp, 12)
			when 13 then
				tmp = rol32(tmp, 13)
			when 14 then
				tmp = rol32(tmp, 14)
			when 15 then
				tmp = rol32(tmp, 15)
		end
		r0 = tmp
		ret
	end

// _f_rmd(arg0=rnd 0..4, arg1=x, arg2=y, arg3=z) -> ret0
align 16
_f_rmd:
	do
		let rnd @ abi.arg0, vx @ abi.arg1, vy @ abi.arg2, vz @ abi.arg3
		let tmp0 @ abi.t0, tmp1 @ abi.t1, r0 @ abi.ret0
		match rnd
			when 0 then
				tmp0 = vx
				tmp0 ~= vy
				tmp0 ~= vz
			when 1 then
				tmp0 = vx
				tmp0 &= vy
				tmp1 = vx
				tmp1 = ~tmp1
				tmp1 &= vz
				tmp0 |= tmp1
			when 2 then
				tmp0 = vy
				tmp0 = ~tmp0
				tmp0 |= vx
				tmp0 ~= vz
			when 3 then
				tmp0 = vx
				tmp0 &= vz
				tmp1 = vz
				tmp1 = ~tmp1
				tmp1 &= vy
				tmp0 |= tmp1
			when 4 then
				tmp0 = vz
				tmp0 = ~tmp0
				tmp0 |= vy
				tmp0 ~= vx
		end
		r0 = tmp0
		ret
	end

// _compress_128_256(arg0=state*, arg1=block*, arg2=is256)
align 16
_compress_128_256:
	do
		let st_in @ abi.arg0, blk_in @ abi.arg1, is256_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let idx @ abi.s0, rnd @ abi.s1, m_p @ abi.s2, acc @ abi.s3, ptr_p @ abi.s4
		let tmp0 @ abi.t0, tmp1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(m: u32[16], lv: u32[4], rv: u32[4], st_p: u64, is256: u64), align 16
			mem64[stack + frame.st_p] = st_in
			mem64[stack + frame.is256] = is256_in
			addr_stack @m_p, frame.m

			idx = 0
			while idx <u 16 do
				tmp0 = mem32[blk_in + idx * 4]
				mem32[m_p + idx * 4] = tmp0
				idx += 1
			end

			ptr_p = mem64[stack + frame.st_p]
			idx = 0
			while idx <u 4 do
				tmp1 = mem32[ptr_p + idx * 4]
				addr_stack @tmp0, frame.lv
				mem32[tmp0 + idx * 4] = tmp1
				addr_stack @tmp0, frame.rv
				mem32[tmp0 + idx * 4] = tmp1
				idx += 1
			end
			tmp1 = mem64[stack + frame.is256]
			if tmp1 ~= 0 then
				ptr_p += 16
				idx = 0
				while idx <u 4 do
					tmp1 = mem32[ptr_p + idx * 4]
					addr_stack @tmp0, frame.rv
					mem32[tmp0 + idx * 4] = tmp1
					idx += 1
				end
			end

			idx = 0
			while idx <u 64 do
				rnd = idx
				rnd >>= 4

				// Left line
				a0 = rnd
				a1 = mem32[stack + frame.lv + 4]
				a2 = mem32[stack + frame.lv + 8]
				a3 = mem32[stack + frame.lv + 12]
				invoke _f_rmd
				acc = r0
				tmp0 = mem32[stack + frame.lv + 0]
				acc += tmp0
				addr.near @tmp0, _rl
				tmp1 = mem8[tmp0 + idx]
				tmp0 = mem32[m_p + tmp1 * 4]
				acc += tmp0
				addr.near @tmp0, _kl
				tmp1 = mem32[tmp0 + rnd * 4]
				acc += tmp1
				addr.near @tmp0, _sl
				a1 = mem8[tmp0 + idx]
				a0 = acc
				invoke _rol32
				acc = r0
				tmp0 = mem32[stack + frame.lv + 12]
				mem32[stack + frame.lv + 0] = tmp0
				tmp0 = mem32[stack + frame.lv + 8]
				mem32[stack + frame.lv + 12] = tmp0
				tmp0 = mem32[stack + frame.lv + 4]
				mem32[stack + frame.lv + 8] = tmp0
				mem32[stack + frame.lv + 4] = acc

				// Right line
				tmp0 = 3
				tmp0 -= rnd
				a0 = tmp0
				a1 = mem32[stack + frame.rv + 4]
				a2 = mem32[stack + frame.rv + 8]
				a3 = mem32[stack + frame.rv + 12]
				invoke _f_rmd
				acc = r0
				tmp0 = mem32[stack + frame.rv + 0]
				acc += tmp0
				addr.near @tmp0, _rr
				tmp1 = mem8[tmp0 + idx]
				tmp0 = mem32[m_p + tmp1 * 4]
				acc += tmp0
				addr.near @tmp0, _kr128
				tmp1 = mem32[tmp0 + rnd * 4]
				acc += tmp1
				addr.near @tmp0, _sr
				a1 = mem8[tmp0 + idx]
				a0 = acc
				invoke _rol32
				acc = r0
				tmp0 = mem32[stack + frame.rv + 12]
				mem32[stack + frame.rv + 0] = tmp0
				tmp0 = mem32[stack + frame.rv + 8]
				mem32[stack + frame.rv + 12] = tmp0
				tmp0 = mem32[stack + frame.rv + 4]
				mem32[stack + frame.rv + 8] = tmp0
				mem32[stack + frame.rv + 4] = acc

				// RIPEMD-256 inter-line swaps at end of each round
				tmp0 = mem64[stack + frame.is256]
				if tmp0 ~= 0 then
					match idx
						when 15 then
							tmp0 = mem32[stack + frame.lv + 0]
							tmp1 = mem32[stack + frame.rv + 0]
							mem32[stack + frame.lv + 0] = tmp1
							mem32[stack + frame.rv + 0] = tmp0
						when 31 then
							tmp0 = mem32[stack + frame.lv + 4]
							tmp1 = mem32[stack + frame.rv + 4]
							mem32[stack + frame.lv + 4] = tmp1
							mem32[stack + frame.rv + 4] = tmp0
						when 47 then
							tmp0 = mem32[stack + frame.lv + 8]
							tmp1 = mem32[stack + frame.rv + 8]
							mem32[stack + frame.lv + 8] = tmp1
							mem32[stack + frame.rv + 8] = tmp0
						when 63 then
							tmp0 = mem32[stack + frame.lv + 12]
							tmp1 = mem32[stack + frame.rv + 12]
							mem32[stack + frame.lv + 12] = tmp1
							mem32[stack + frame.rv + 12] = tmp0
					end
				end

				idx += 1
			end

			ptr_p = mem64[stack + frame.st_p]
			tmp0 = mem64[stack + frame.is256]
			if tmp0 ~= 0 then
				idx = 0
				while idx <u 4 do
					tmp0 = mem32[ptr_p + idx * 4]
					addr_stack @tmp1, frame.lv
					tmp1 = mem32[tmp1 + idx * 4]
					tmp0 += tmp1
					mem32[ptr_p + idx * 4] = tmp0
					idx += 1
				end
				ptr_p += 16
				idx = 0
				while idx <u 4 do
					tmp0 = mem32[ptr_p + idx * 4]
					addr_stack @tmp1, frame.rv
					tmp1 = mem32[tmp1 + idx * 4]
					tmp0 += tmp1
					mem32[ptr_p + idx * 4] = tmp0
					idx += 1
				end
			else
				// t = h1 + cl + dr
				acc = mem32[ptr_p + 4]
				tmp0 = mem32[stack + frame.lv + 8]
				acc += tmp0
				tmp0 = mem32[stack + frame.rv + 12]
				acc += tmp0
				// h1 = h2 + dl + ar
				tmp0 = mem32[ptr_p + 8]
				tmp1 = mem32[stack + frame.lv + 12]
				tmp0 += tmp1
				tmp1 = mem32[stack + frame.rv + 0]
				tmp0 += tmp1
				mem32[ptr_p + 4] = tmp0
				// h2 = h3 + al + br
				tmp0 = mem32[ptr_p + 12]
				tmp1 = mem32[stack + frame.lv + 0]
				tmp0 += tmp1
				tmp1 = mem32[stack + frame.rv + 4]
				tmp0 += tmp1
				mem32[ptr_p + 8] = tmp0
				// h3 = h0 + bl + cr
				tmp0 = mem32[ptr_p + 0]
				tmp1 = mem32[stack + frame.lv + 4]
				tmp0 += tmp1
				tmp1 = mem32[stack + frame.rv + 8]
				tmp0 += tmp1
				mem32[ptr_p + 12] = tmp0
				// h0 = t
				mem32[ptr_p + 0] = acc
			end
		end
		ret
	end

// _compress_160_320(arg0=state*, arg1=block*, arg2=is320)
align 16
_compress_160_320:
	do
		let st_in @ abi.arg0, blk_in @ abi.arg1, is320_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let idx @ abi.s0, rnd @ abi.s1, m_p @ abi.s2, acc @ abi.s3, ptr_p @ abi.s4
		let tmp0 @ abi.t0, tmp1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(m: u32[16], lv: u32[5], rv: u32[5], st_p: u64, is320: u64), align 16
			mem64[stack + frame.st_p] = st_in
			mem64[stack + frame.is320] = is320_in
			addr_stack @m_p, frame.m

			idx = 0
			while idx <u 16 do
				tmp0 = mem32[blk_in + idx * 4]
				mem32[m_p + idx * 4] = tmp0
				idx += 1
			end

			ptr_p = mem64[stack + frame.st_p]
			idx = 0
			while idx <u 5 do
				tmp1 = mem32[ptr_p + idx * 4]
				addr_stack @tmp0, frame.lv
				mem32[tmp0 + idx * 4] = tmp1
				addr_stack @tmp0, frame.rv
				mem32[tmp0 + idx * 4] = tmp1
				idx += 1
			end
			tmp1 = mem64[stack + frame.is320]
			if tmp1 ~= 0 then
				ptr_p += 20
				idx = 0
				while idx <u 5 do
					tmp1 = mem32[ptr_p + idx * 4]
					addr_stack @tmp0, frame.rv
					mem32[tmp0 + idx * 4] = tmp1
					idx += 1
				end
			end

			idx = 0
			while idx <u 80 do
				rnd = idx
				rnd >>= 4

				// Left line
				a0 = rnd
				a1 = mem32[stack + frame.lv + 4]
				a2 = mem32[stack + frame.lv + 8]
				a3 = mem32[stack + frame.lv + 12]
				invoke _f_rmd
				acc = r0
				tmp0 = mem32[stack + frame.lv + 0]
				acc += tmp0
				addr.near @tmp0, _rl
				tmp1 = mem8[tmp0 + idx]
				tmp0 = mem32[m_p + tmp1 * 4]
				acc += tmp0
				addr.near @tmp0, _kl
				tmp1 = mem32[tmp0 + rnd * 4]
				acc += tmp1
				addr.near @tmp0, _sl
				a1 = mem8[tmp0 + idx]
				a0 = acc
				invoke _rol32
				acc = r0
				tmp0 = mem32[stack + frame.lv + 16]
				acc += tmp0
				// Rotate state: (a, b, c, d, e) = (e, t, b, rol32(c, 10), d)
				mem32[stack + frame.lv + 0] = tmp0
				tmp0 = mem32[stack + frame.lv + 12]
				mem32[stack + frame.lv + 16] = tmp0
				tmp0 = mem32[stack + frame.lv + 8]
				tmp0 = rol32(tmp0, 10)
				mem32[stack + frame.lv + 12] = tmp0
				tmp0 = mem32[stack + frame.lv + 4]
				mem32[stack + frame.lv + 8] = tmp0
				mem32[stack + frame.lv + 4] = acc

				// Right line
				tmp0 = 4
				tmp0 -= rnd
				a0 = tmp0
				a1 = mem32[stack + frame.rv + 4]
				a2 = mem32[stack + frame.rv + 8]
				a3 = mem32[stack + frame.rv + 12]
				invoke _f_rmd
				acc = r0
				tmp0 = mem32[stack + frame.rv + 0]
				acc += tmp0
				addr.near @tmp0, _rr
				tmp1 = mem8[tmp0 + idx]
				tmp0 = mem32[m_p + tmp1 * 4]
				acc += tmp0
				addr.near @tmp0, _kr160
				tmp1 = mem32[tmp0 + rnd * 4]
				acc += tmp1
				addr.near @tmp0, _sr
				a1 = mem8[tmp0 + idx]
				a0 = acc
				invoke _rol32
				acc = r0
				tmp0 = mem32[stack + frame.rv + 16]
				acc += tmp0
				mem32[stack + frame.rv + 0] = tmp0
				tmp0 = mem32[stack + frame.rv + 12]
				mem32[stack + frame.rv + 16] = tmp0
				tmp0 = mem32[stack + frame.rv + 8]
				tmp0 = rol32(tmp0, 10)
				mem32[stack + frame.rv + 12] = tmp0
				tmp0 = mem32[stack + frame.rv + 4]
				mem32[stack + frame.rv + 8] = tmp0
				mem32[stack + frame.rv + 4] = acc

				// RIPEMD-320 inter-line swaps
				tmp0 = mem64[stack + frame.is320]
				if tmp0 ~= 0 then
					match idx
						when 15 then
							tmp0 = mem32[stack + frame.lv + 4]
							tmp1 = mem32[stack + frame.rv + 4]
							mem32[stack + frame.lv + 4] = tmp1
							mem32[stack + frame.rv + 4] = tmp0
						when 31 then
							tmp0 = mem32[stack + frame.lv + 12]
							tmp1 = mem32[stack + frame.rv + 12]
							mem32[stack + frame.lv + 12] = tmp1
							mem32[stack + frame.rv + 12] = tmp0
						when 47 then
							tmp0 = mem32[stack + frame.lv + 0]
							tmp1 = mem32[stack + frame.rv + 0]
							mem32[stack + frame.lv + 0] = tmp1
							mem32[stack + frame.rv + 0] = tmp0
						when 63 then
							tmp0 = mem32[stack + frame.lv + 8]
							tmp1 = mem32[stack + frame.rv + 8]
							mem32[stack + frame.lv + 8] = tmp1
							mem32[stack + frame.rv + 8] = tmp0
						when 79 then
							tmp0 = mem32[stack + frame.lv + 16]
							tmp1 = mem32[stack + frame.rv + 16]
							mem32[stack + frame.lv + 16] = tmp1
							mem32[stack + frame.rv + 16] = tmp0
					end
				end

				idx += 1
			end

			ptr_p = mem64[stack + frame.st_p]
			tmp0 = mem64[stack + frame.is320]
			if tmp0 ~= 0 then
				idx = 0
				while idx <u 5 do
					tmp0 = mem32[ptr_p + idx * 4]
					addr_stack @tmp1, frame.lv
					tmp1 = mem32[tmp1 + idx * 4]
					tmp0 += tmp1
					mem32[ptr_p + idx * 4] = tmp0
					idx += 1
				end
				ptr_p += 20
				idx = 0
				while idx <u 5 do
					tmp0 = mem32[ptr_p + idx * 4]
					addr_stack @tmp1, frame.rv
					tmp1 = mem32[tmp1 + idx * 4]
					tmp0 += tmp1
					mem32[ptr_p + idx * 4] = tmp0
					idx += 1
				end
			else
				// t = h1 + cl + dr
				acc = mem32[ptr_p + 4]
				tmp0 = mem32[stack + frame.lv + 8]
				acc += tmp0
				tmp0 = mem32[stack + frame.rv + 12]
				acc += tmp0
				// h1 = h2 + dl + er
				tmp0 = mem32[ptr_p + 8]
				tmp1 = mem32[stack + frame.lv + 12]
				tmp0 += tmp1
				tmp1 = mem32[stack + frame.rv + 16]
				tmp0 += tmp1
				mem32[ptr_p + 4] = tmp0
				// h2 = h3 + el + ar
				tmp0 = mem32[ptr_p + 12]
				tmp1 = mem32[stack + frame.lv + 16]
				tmp0 += tmp1
				tmp1 = mem32[stack + frame.rv + 0]
				tmp0 += tmp1
				mem32[ptr_p + 8] = tmp0
				// h3 = h4 + al + br
				tmp0 = mem32[ptr_p + 16]
				tmp1 = mem32[stack + frame.lv + 0]
				tmp0 += tmp1
				tmp1 = mem32[stack + frame.rv + 4]
				tmp0 += tmp1
				mem32[ptr_p + 12] = tmp0
				// h4 = h0 + bl + cr
				tmp0 = mem32[ptr_p + 0]
				tmp1 = mem32[stack + frame.lv + 4]
				tmp0 += tmp1
				tmp1 = mem32[stack + frame.rv + 8]
				tmp0 += tmp1
				mem32[ptr_p + 16] = tmp0
				// h0 = t
				mem32[ptr_p + 0] = acc
			end
		end
		ret
	end

// _update_common(arg0=ctx, arg1=data, arg2=len, arg3=variant 0..3)
align 16
_update_common:
	do
		let ctx_in @ abi.arg0, dp_in @ abi.arg1, rem_in @ abi.arg2, var_in @ abi.arg3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dst_p @ abi.arg3
		let ctx @ abi.s0, dp @ abi.s1, rem @ abi.s2, var_id @ abi.s3, meta @ abi.s4
		let tmp0 @ abi.t0, tmp1 @ abi.t1

		if rem_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = ctx_in
			dp = dp_in
			rem = rem_in
			var_id = var_in

			// meta = ctx + 16 + var_id * 8
			tmp0 = var_id
			tmp0 <<= 3
			meta = ctx
			meta += 16
			meta += tmp0

			tmp0 = mem64[meta + 0]
			tmp0 += rem
			mem64[meta + 0] = tmp0

			tmp0 = mem32[meta + 8]
			if tmp0 ~= 0 then
				dst_p = meta
				dst_p += 16
				while rem ~= 0 do
					if tmp0 >=u 64 then
						break
					end
					tmp1 = mem8[dp]
					mem8[dst_p + tmp0] = tmp1
					dp += 1
					rem -= 1
					tmp0 += 1
				end
				if tmp0 == 64 then
					a0 = ctx
					a1 = meta
					a1 += 16
					match var_id
						when 0 then
							a2 = 0
							invoke _compress_128_256
						when 1 then
							a2 = 0
							invoke _compress_160_320
						when 2 then
							a2 = 1
							invoke _compress_128_256
						when 3 then
							a2 = 1
							invoke _compress_160_320
					end
					tmp0 = 0
				end
				mem32[meta + 8] = tmp0
			end

			while rem >=u 64 do
				a0 = ctx
				a1 = dp
				match var_id
					when 0 then
						a2 = 0
						invoke _compress_128_256
					when 1 then
						a2 = 0
						invoke _compress_160_320
					when 2 then
						a2 = 1
						invoke _compress_128_256
					when 3 then
						a2 = 1
						invoke _compress_160_320
				end
				dp += 64
				rem -= 64
			end

			tmp0 = mem32[meta + 8]
			dst_p = meta
			dst_p += 16
			while rem ~= 0 do
				tmp1 = mem8[dp]
				mem8[dst_p + tmp0] = tmp1
				dp += 1
				rem -= 1
				tmp0 += 1
			end
			mem32[meta + 8] = tmp0
		end
		ret
	end

// _finish_common(arg0=ctx, arg1=out, arg2=variant 0..3)
align 16
_finish_common:
	do
		let ctx_in @ abi.arg0, out_in @ abi.arg1, var_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let buf_p @ abi.arg3
		let ctx @ abi.s0, outp @ abi.s1, var_id @ abi.s2, meta @ abi.s3, idx @ abi.s4
		let tmp0 @ abi.t0, tmp1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = ctx_in
			outp = out_in
			var_id = var_in

			tmp0 = var_id
			tmp0 <<= 3
			meta = ctx
			meta += 16
			meta += tmp0

			buf_p = meta
			buf_p += 16
			idx = mem32[meta + 8]
			tmp0 = 0x80
			mem8[buf_p + idx] = tmp0
			idx += 1

			if idx >u 56 then
				while idx <u 64 do
					tmp0 = 0
					mem8[buf_p + idx] = tmp0
					idx += 1
				end
				a0 = ctx
				a1 = meta
				a1 += 16
				match var_id
					when 0 then
						a2 = 0
						invoke _compress_128_256
					when 1 then
						a2 = 0
						invoke _compress_160_320
					when 2 then
						a2 = 1
						invoke _compress_128_256
					when 3 then
						a2 = 1
						invoke _compress_160_320
				end
				idx = 0
			end

			buf_p = meta
			buf_p += 16
			while idx <u 56 do
				tmp0 = 0
				mem8[buf_p + idx] = tmp0
				idx += 1
			end

			tmp0 = mem64[meta + 0]
			tmp0 <<= 3
			mem64[buf_p + 56] = tmp0

			a0 = ctx
			a1 = buf_p
			match var_id
				when 0 then
					a2 = 0
					invoke _compress_128_256
				when 1 then
					a2 = 0
					invoke _compress_160_320
				when 2 then
					a2 = 1
					invoke _compress_128_256
				when 3 then
					a2 = 1
					invoke _compress_160_320
			end

			tmp1 = 4
			match var_id
				when 1 then
					tmp1 = 5
				when 2 then
					tmp1 = 8
				when 3 then
					tmp1 = 10
			end
			idx = 0
			while idx <u tmp1 do
				tmp0 = mem32[ctx + idx * 4]
				mem32[outp + idx * 4] = tmp0
				idx += 1
			end
		end
		ret
	end

// _hash_common(arg0=data, arg1=len, arg2=out, arg3=variant 0..3)
align 16
_hash_common:
	do
		let dp_in @ abi.arg0, dlen_in @ abi.arg1, out_in @ abi.arg2, var_in @ abi.arg3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let dp @ abi.s0, dlen @ abi.s1, outp @ abi.s2, var_id @ abi.s3, ctxp @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: u8[120]), align 16
			dp = dp_in
			dlen = dlen_in
			outp = out_in
			var_id = var_in
			addr_stack @ctxp, frame.ctx

			a0 = ctxp
			match var_id
				when 0 then
					invoke init_128
				when 1 then
					invoke init_160
				when 2 then
					invoke init_256
				when 3 then
					invoke init_320
			end

			a0 = ctxp
			a1 = dp
			a2 = dlen
			a3 = var_id
			invoke _update_common

			a0 = ctxp
			a1 = outp
			a2 = var_id
			invoke _finish_common
		end
		ret
	end

// ============================================================================
// Public Entry Points
// ============================================================================

align 16
init_128:
	do
		let ctx @ abi.arg0, ivp @ abi.arg1, tmp @ abi.t0
		addr.near @ivp, _iv_lo
		tmp = mem32[ivp + 0]
		mem32[ctx + 0] = tmp
		tmp = mem32[ivp + 4]
		mem32[ctx + 4] = tmp
		tmp = mem32[ivp + 8]
		mem32[ctx + 8] = tmp
		tmp = mem32[ivp + 12]
		mem32[ctx + 12] = tmp
		tmp = 0
		mem64[ctx + Ripemd128Ctx.total] = tmp
		mem32[ctx + Ripemd128Ctx.buf_len] = tmp
		ret
	end

align 16
update_128:
	do
		let a3 @ abi.arg3
		a3 = 0
		tail_invoke _update_common
	end

align 16
finish_128:
	do
		let a2 @ abi.arg2
		a2 = 0
		tail_invoke _finish_common
	end

align 16
hash_128:
	do
		let a3 @ abi.arg3
		a3 = 0
		tail_invoke _hash_common
	end

align 16
init_160:
	do
		let ctx @ abi.arg0, ivp @ abi.arg1, tmp @ abi.t0
		addr.near @ivp, _iv_lo
		tmp = mem32[ivp + 0]
		mem32[ctx + 0] = tmp
		tmp = mem32[ivp + 4]
		mem32[ctx + 4] = tmp
		tmp = mem32[ivp + 8]
		mem32[ctx + 8] = tmp
		tmp = mem32[ivp + 12]
		mem32[ctx + 12] = tmp
		tmp = mem32[ivp + 16]
		mem32[ctx + 16] = tmp
		tmp = 0
		mem64[ctx + Ripemd160Ctx.total] = tmp
		mem32[ctx + Ripemd160Ctx.buf_len] = tmp
		ret
	end

align 16
update_160:
	do
		let a3 @ abi.arg3
		a3 = 1
		tail_invoke _update_common
	end

align 16
finish_160:
	do
		let a2 @ abi.arg2
		a2 = 1
		tail_invoke _finish_common
	end

align 16
hash_160:
	do
		let a3 @ abi.arg3
		a3 = 1
		tail_invoke _hash_common
	end

align 16
init_256:
	do
		let ctx @ abi.arg0, ivp @ abi.arg1, tmp @ abi.t0
		addr.near @ivp, _iv_lo
		tmp = mem32[ivp + 0]
		mem32[ctx + 0] = tmp
		tmp = mem32[ivp + 4]
		mem32[ctx + 4] = tmp
		tmp = mem32[ivp + 8]
		mem32[ctx + 8] = tmp
		tmp = mem32[ivp + 12]
		mem32[ctx + 12] = tmp
		addr.near @ivp, _iv_hi
		tmp = mem32[ivp + 0]
		mem32[ctx + 16] = tmp
		tmp = mem32[ivp + 4]
		mem32[ctx + 20] = tmp
		tmp = mem32[ivp + 8]
		mem32[ctx + 24] = tmp
		tmp = mem32[ivp + 12]
		mem32[ctx + 28] = tmp
		tmp = 0
		mem64[ctx + Ripemd256Ctx.total] = tmp
		mem32[ctx + Ripemd256Ctx.buf_len] = tmp
		ret
	end

align 16
update_256:
	do
		let a3 @ abi.arg3
		a3 = 2
		tail_invoke _update_common
	end

align 16
finish_256:
	do
		let a2 @ abi.arg2
		a2 = 2
		tail_invoke _finish_common
	end

align 16
hash_256:
	do
		let a3 @ abi.arg3
		a3 = 2
		tail_invoke _hash_common
	end

align 16
init_320:
	do
		let ctx @ abi.arg0, ivp @ abi.arg1, tmp @ abi.t0
		addr.near @ivp, _iv_lo
		tmp = mem32[ivp + 0]
		mem32[ctx + 0] = tmp
		tmp = mem32[ivp + 4]
		mem32[ctx + 4] = tmp
		tmp = mem32[ivp + 8]
		mem32[ctx + 8] = tmp
		tmp = mem32[ivp + 12]
		mem32[ctx + 12] = tmp
		tmp = mem32[ivp + 16]
		mem32[ctx + 16] = tmp
		addr.near @ivp, _iv_hi
		tmp = mem32[ivp + 0]
		mem32[ctx + 20] = tmp
		tmp = mem32[ivp + 4]
		mem32[ctx + 24] = tmp
		tmp = mem32[ivp + 8]
		mem32[ctx + 28] = tmp
		tmp = mem32[ivp + 12]
		mem32[ctx + 32] = tmp
		tmp = mem32[ivp + 16]
		mem32[ctx + 36] = tmp
		tmp = 0
		mem64[ctx + Ripemd320Ctx.total] = tmp
		mem32[ctx + Ripemd320Ctx.buf_len] = tmp
		ret
	end

align 16
update_320:
	do
		let a3 @ abi.arg3
		a3 = 3
		tail_invoke _update_common
	end

align 16
finish_320:
	do
		let a2 @ abi.arg2
		a2 = 3
		tail_invoke _finish_common
	end

align 16
hash_320:
	do
		let a3 @ abi.arg3
		a3 = 3
		tail_invoke _hash_common
	end

end
