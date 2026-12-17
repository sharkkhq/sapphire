// WARNING: BROKEN / LEGACY CRYPTOGRAPHY — FOR COMPATIBILITY, FORENSICS & RESEARCH ONLY
// std/crypto/legacy/md5.asm — Layer 1: RFC 1321 MD5 & RFC 2104 HMAC-MD5
// Zero OS, zero syscalls, zero heap allocation, 0 bytes emitted on import, --no-simd, pin-safe.
// Portable across sysv_x64, aapcs64, darwin_a64, win64_x64.

module_version 1, 0, 0

DIGEST_SIZE = 16
BLOCK_SIZE = 64

struct Md5Ctx
	state: u32[4] // +0..15   A, B, C, D
	total: u64 // +16..23  total bytes hashed
	buf_len: u32 // +24..27  buffered bytes (0..63)
	pad0: u32 // +28..31
	buf: u8[64] // +32..95  partial 64-byte block
end
assert Md5Ctx.SIZE == 96

struct HmacParams, layout=c
	key: u64 // +0   *const u8
	key_len: u64 // +8   usize
	msg: u64 // +16  *const u8
	msg_len: u64 // +24  usize
	out: u64 // +32  *u8
end
assert HmacParams.SIZE == 40
assert HmacParams.key == 0
assert HmacParams.key_len == 8
assert HmacParams.msg == 16
assert HmacParams.msg_len == 24
assert HmacParams.out == 32

// ============================================================================
// Portable Scalar Contracts
// ============================================================================

// hydro: function init(ctx: *Md5Ctx)
contract init
	inputs abi.arg0
	outputs none
	clobbers abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _compress
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function update(ctx: *Md5Ctx, data: *const u8, len: usize)
contract update
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 288
	stack_net 0
end

// hydro: function finish(ctx: *Md5Ctx, out: *u8)
contract finish
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 288
	stack_net 0
end

// hydro: function hash(data: *const u8, len: usize, out: *u8)
contract hash
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 448
	stack_net 0
end

// hydro: function hmac(params: *const HmacParams)
contract hmac
	inputs abi.arg0
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 832
	stack_net 0
end

// ============================================================================
// Portable Scalar Implementation (region text)
// ============================================================================
region text, align=16

align 16
_iv:
	dword 0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476

	align 16
_k:
	dword 0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee, 0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501
	dword 0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be, 0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821
	dword 0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa, 0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8
	dword 0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed, 0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a
	dword 0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c, 0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70
	dword 0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05, 0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665
	dword 0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039, 0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1
	dword 0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1, 0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391

	// init(arg0=Md5Ctx*)
	align 16
init:
	do
		let ctx @ abi.arg0, ivp @ abi.arg1, tmp @ abi.t0
		addr.near @ivp, _iv
		tmp = mem32[ivp + 0]
		mem32[ctx + 0] = tmp
		tmp = mem32[ivp + 4]
		mem32[ctx + 4] = tmp
		tmp = mem32[ivp + 8]
		mem32[ctx + 8] = tmp
		tmp = mem32[ivp + 12]
		mem32[ctx + 12] = tmp
		tmp = 0
		mem64[ctx + Md5Ctx.total] = tmp
		mem32[ctx + Md5Ctx.buf_len] = tmp
		ret
	end

// _compress(arg0=u32[4]* state, arg1=const u8[64]* block)
align 16
_compress:
	do
		let st_in @ abi.arg0, blk_in @ abi.arg1
		let idx @ abi.arg2, m_p @ abi.arg3
		let t1 @ abi.arg0, t2 @ abi.arg1
		let tmp0 @ abi.t0, tmp1 @ abi.t1
		let va @ abi.s0, vb @ abi.s1, vc @ abi.s2, vd @ abi.s3, kp @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(m: u32[16], st_p: u64), align 16
			mem64[stack + frame.st_p] = st_in
			addr.near @kp, _k
			addr_stack @m_p, frame.m

			// Load 16 little-endian u32 words
			idx = 0
			while idx <u 16 do
				tmp0 = mem32[blk_in + idx * 4]
				mem32[m_p + idx * 4] = tmp0
				idx += 1
			end

			tmp0 = mem64[stack + frame.st_p]
			va = mem32[tmp0 + 0]
			vb = mem32[tmp0 + 4]
			vc = mem32[tmp0 + 8]
			vd = mem32[tmp0 + 12]

			// Round 1 (0..15): F(b,c,d) = d ^ (b & (c ^ d)), g = idx, shifts [7, 12, 17, 22]
			idx = 0
			while idx <u 16 do
				tmp0 = vc
				tmp0 ~= vd
				tmp0 &= vb
				tmp0 ~= vd
				va += tmp0
				tmp1 = mem32[kp + idx * 4]
				va += tmp1
				tmp1 = mem32[m_p + idx * 4]
				va += tmp1

				t2 = idx
				t2 &= 3
				match t2
					when 0 then
						va = rol32(va, 7)
					when 1 then
						va = rol32(va, 12)
					when 2 then
						va = rol32(va, 17)
					when 3 then
						va = rol32(va, 22)
				end

				va += vb
				tmp0 = vd
				vd = vc
				vc = vb
				vb = va
				va = tmp0
				idx += 1
			end

			// Round 2 (16..31): G(b,c,d) = c ^ (d & (b ^ c)), g = (5*j + 1) & 15, shifts [5, 9, 14, 20]
			idx = 0
			while idx <u 16 do
				tmp0 = vb
				tmp0 ~= vc
				tmp0 &= vd
				tmp0 ~= vc
				va += tmp0

				t1 = idx
				t1 += 16
				tmp1 = mem32[kp + t1 * 4]
				va += tmp1

				t1 = idx
				t1 <<= 2
				t1 += idx
				t1 += 1
				t1 &= 15
				tmp1 = mem32[m_p + t1 * 4]
				va += tmp1

				t2 = idx
				t2 &= 3
				match t2
					when 0 then
						va = rol32(va, 5)
					when 1 then
						va = rol32(va, 9)
					when 2 then
						va = rol32(va, 14)
					when 3 then
						va = rol32(va, 20)
				end

				va += vb
				tmp0 = vd
				vd = vc
				vc = vb
				vb = va
				va = tmp0
				idx += 1
			end

			// Round 3 (32..47): H(b,c,d) = b ^ c ^ d, g = (3*j + 5) & 15, shifts [4, 11, 16, 23]
			idx = 0
			while idx <u 16 do
				tmp0 = vb
				tmp0 ~= vc
				tmp0 ~= vd
				va += tmp0

				t1 = idx
				t1 += 32
				tmp1 = mem32[kp + t1 * 4]
				va += tmp1

				t1 = idx
				t1 <<= 1
				t1 += idx
				t1 += 5
				t1 &= 15
				tmp1 = mem32[m_p + t1 * 4]
				va += tmp1

				t2 = idx
				t2 &= 3
				match t2
					when 0 then
						va = rol32(va, 4)
					when 1 then
						va = rol32(va, 11)
					when 2 then
						va = rol32(va, 16)
					when 3 then
						va = rol32(va, 23)
				end

				va += vb
				tmp0 = vd
				vd = vc
				vc = vb
				vb = va
				va = tmp0
				idx += 1
			end

			// Round 4 (48..63): I(b,c,d) = c ^ (b | ~d), g = (7*j) & 15, shifts [6, 10, 15, 21]
			idx = 0
			while idx <u 16 do
				tmp0 = 0
				tmp0 -= 1
				tmp0 ~= vd
				tmp0 |= vb
				tmp0 ~= vc
				va += tmp0

				t1 = idx
				t1 += 48
				tmp1 = mem32[kp + t1 * 4]
				va += tmp1

				t1 = idx
				t1 <<= 3
				t1 -= idx
				t1 &= 15
				tmp1 = mem32[m_p + t1 * 4]
				va += tmp1

				t2 = idx
				t2 &= 3
				match t2
					when 0 then
						va = rol32(va, 6)
					when 1 then
						va = rol32(va, 10)
					when 2 then
						va = rol32(va, 15)
					when 3 then
						va = rol32(va, 21)
				end

				va += vb
				tmp0 = vd
				vd = vc
				vc = vb
				vb = va
				va = tmp0
				idx += 1
			end

			// Add back into state[0..3]
			tmp0 = mem64[stack + frame.st_p]
			tmp1 = mem32[tmp0 + 0]
			tmp1 += va
			mem32[tmp0 + 0] = tmp1

			tmp1 = mem32[tmp0 + 4]
			tmp1 += vb
			mem32[tmp0 + 4] = tmp1

			tmp1 = mem32[tmp0 + 8]
			tmp1 += vc
			mem32[tmp0 + 8] = tmp1

			tmp1 = mem32[tmp0 + 12]
			tmp1 += vd
			mem32[tmp0 + 12] = tmp1
		end
		ret
	end

// update(arg0=Md5Ctx*, arg1=const u8* data, arg2=usize len)
align 16
update:
	do
		let ctx_in @ abi.arg0, data_in @ abi.arg1, len_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1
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

			tmp0 = mem64[ctx + Md5Ctx.total]
			tmp0 += rem
			mem64[ctx + Md5Ctx.total] = tmp0

			blen = mem32[ctx + Md5Ctx.buf_len]

			if blen ~= 0 then
				take = 64
				take -= blen
				if rem <u take then
					take = rem
				end
				dst_p = ctx
				dst_p += Md5Ctx.buf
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
				if blen == 64 then
					a0 = ctx
					a1 = ctx
					a1 += Md5Ctx.buf
					invoke _compress
					blen = 0
				end
			end

			while rem >=u 64 do
				a0 = ctx
				a1 = src
				invoke _compress
				src += 64
				rem -= 64
			end

			if rem ~= 0 then
				dst_p = ctx
				dst_p += Md5Ctx.buf
				idx = 0
				while idx <u rem do
					tmp0 = mem8[src + idx]
					mem8[dst_p + idx] = tmp0
					idx += 1
				end
				blen = rem
			end

			mem32[ctx + Md5Ctx.buf_len] = blen
		end
		ret
	end

// finish(arg0=Md5Ctx*, arg1=u8[16]* out)
align 16
finish:
	do
		let ctx_in @ abi.arg0, out_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1
		let blen @ abi.arg2, buf_p @ abi.arg3, idx @ abi.arg0, wval @ abi.arg1
		let tmp0 @ abi.t0
		let ctx @ abi.s0, outp @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, align 16
			ctx = ctx_in
			outp = out_in

			blen = mem32[ctx + Md5Ctx.buf_len]
			buf_p = ctx
			buf_p += Md5Ctx.buf
			tmp0 = 0x80
			mem8[buf_p + blen] = tmp0
			blen += 1

			tmp0 = 0
			if blen >u 56 then
				while blen <u 64 do
					mem8[buf_p + blen] = tmp0
					blen += 1
				end
				a0 = ctx
				a1 = ctx
				a1 += Md5Ctx.buf
				invoke _compress
				blen = 0
				buf_p = ctx
				buf_p += Md5Ctx.buf
				tmp0 = 0
			end

			while blen <u 56 do
				mem8[buf_p + blen] = tmp0
				blen += 1
			end

			// 64-bit little-endian bit length at buf[56..63]
			wval = mem64[ctx + Md5Ctx.total]
			wval <<= 3
			mem64[buf_p + 56] = wval

			a0 = ctx
			a1 = ctx
			a1 += Md5Ctx.buf
			invoke _compress

			// Output 4 little-endian u32 words
			idx = 0
			while idx <u 4 do
				wval = mem32[ctx + idx * 4]
				mem32[outp + idx * 4] = wval
				idx += 1
			end
		end
		ret
	end

// hash(arg0=const u8* data, arg1=usize len, arg2=u8[16]* out)
align 16
hash:
	do
		let data_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dp @ abi.s0, dlen @ abi.s1, outp @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ctx: Md5Ctx), align 16
			dp = data_in
			dlen = len_in
			outp = out_in
			addr_stack @a0, frame.ctx
			invoke init
			addr_stack @a0, frame.ctx
			a1 = dp
			a2 = dlen
			invoke update
			addr_stack @a0, frame.ctx
			a1 = outp
			invoke finish
		end
		ret
	end

// hmac(arg0=const HmacParams*)
// RFC 2104 HMAC-MD5 (handles arbitrary key lengths including > 64 bytes).
align 16
hmac:
	do
		let par_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let idx @ abi.arg3, kp @ abi.arg0, pp @ abi.arg1
		let tmp0 @ abi.t0, tmp1 @ abi.t1
		let key @ abi.s0, klen @ abi.s1, msg @ abi.s2, mlen @ abi.s3, outp @ abi.s4

		if par_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: Md5Ctx, kblk: u8[64], ipad: u8[64], inner: u8[16]), align 16
			key = mem64[par_in + HmacParams.key]
			klen = mem64[par_in + HmacParams.key_len]
			msg = mem64[par_in + HmacParams.msg]
			mlen = mem64[par_in + HmacParams.msg_len]
			outp = mem64[par_in + HmacParams.out]

			addr_stack @kp, frame.kblk
			tmp0 = 0
			idx = 0
			while idx <u 8 do
				mem64[kp + idx * 8] = tmp0
				idx += 1
			end

			if klen >u 64 then
				a0 = key
				a1 = klen
				addr_stack @a2, frame.kblk
				invoke hash
			else
				idx = 0
				while idx <u klen do
					tmp0 = mem8[key + idx]
					mem8[kp + idx] = tmp0
					idx += 1
				end
			end

			// Inner hash: MD5((kblk ^ 0x36) || msg)
			addr_stack @kp, frame.kblk
			addr_stack @pp, frame.ipad
			tmp1 = 0x36
			idx = 0
			while idx <u 64 do
				tmp0 = mem8[kp + idx]
				tmp0 ~= tmp1
				mem8[pp + idx] = tmp0
				idx += 1
			end

			addr_stack @a0, frame.ctx
			invoke init
			addr_stack @a0, frame.ctx
			addr_stack @a1, frame.ipad
			a2 = 64
			invoke update
			addr_stack @a0, frame.ctx
			a1 = msg
			a2 = mlen
			invoke update
			addr_stack @a0, frame.ctx
			addr_stack @a1, frame.inner
			invoke finish

			// Outer hash: MD5((kblk ^ 0x5c) || inner)
			addr_stack @kp, frame.kblk
			addr_stack @pp, frame.ipad
			tmp1 = 0x5c
			idx = 0
			while idx <u 64 do
				tmp0 = mem8[kp + idx]
				tmp0 ~= tmp1
				mem8[pp + idx] = tmp0
				idx += 1
			end

			addr_stack @a0, frame.ctx
			invoke init
			addr_stack @a0, frame.ctx
			addr_stack @a1, frame.ipad
			a2 = 64
			invoke update
			addr_stack @a0, frame.ctx
			addr_stack @a1, frame.inner
			a2 = 16
			invoke update
			addr_stack @a0, frame.ctx
			a1 = outp
			invoke finish
		end
		ret
	end
end
