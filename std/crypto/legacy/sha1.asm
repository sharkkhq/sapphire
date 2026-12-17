// WARNING: BROKEN / LEGACY CRYPTOGRAPHY — FOR COMPATIBILITY, FORENSICS & RESEARCH ONLY
// std/crypto/legacy/sha1.asm — Layer 1: FIPS 180-1 / RFC 3174 SHA-1 & RFC 2104 HMAC-SHA1
// Zero OS, zero syscalls, zero heap allocation, 0 bytes emitted on import, --no-simd, pin-safe.
// Portable across sysv_x64, aapcs64, darwin_a64, win64_x64.

module_version 1, 0, 0

DIGEST_SIZE = 20
BLOCK_SIZE = 64

struct Sha1Ctx
	state: u32[5] // +0..19   h0..h4
	buf_len: u32 // +20..23  buffered bytes (0..63)
	total: u64 // +24..31  total bytes hashed
	buf: u8[64] // +32..95  partial 64-byte block
end
assert Sha1Ctx.SIZE == 96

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

// hydro: function init(ctx: *Sha1Ctx)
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
	stack_max 448
	stack_net 0
end

// hydro: function update(ctx: *Sha1Ctx, data: *const u8, len: usize)
contract update
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 544
	stack_net 0
end

// hydro: function finish(ctx: *Sha1Ctx, out: *u8)
contract finish
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 544
	stack_net 0
end

// hydro: function hash(data: *const u8, len: usize, out: *u8)
contract hash
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 704
	stack_net 0
end

// hydro: function hmac(params: *const HmacParams)
contract hmac
	inputs abi.arg0
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 1088
	stack_net 0
end

// ============================================================================
// Portable Scalar Implementation (region text)
// ============================================================================
region text, align=16

align 16
_iv:
	dword 0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476, 0xc3d2e1f0

	align 16
_rk:
	dword 0x5a827999, 0x6ed9eba1, 0x8f1bbcdc, 0xca62c1d6

	// init(arg0=Sha1Ctx*)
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
		tmp = mem32[ivp + 16]
		mem32[ctx + 16] = tmp
		tmp = 0
		mem32[ctx + Sha1Ctx.buf_len] = tmp
		mem64[ctx + Sha1Ctx.total] = tmp
		ret
	end

// _compress(arg0=u32[5]* state, arg1=const u8[64]* block)
align 16
_compress:
	do
		let st_in @ abi.arg0, blk_in @ abi.arg1
		let idx @ abi.arg2, w_p @ abi.arg3
		let t1 @ abi.arg0, t2 @ abi.arg1
		let tmp0 @ abi.t0, tmp1 @ abi.t1
		let va @ abi.s0, vb @ abi.s1, vc @ abi.s2, vd @ abi.s3, ve @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(w: u32[80], st_p: u64, rk_p: u64), align 16
			mem64[stack + frame.st_p] = st_in
			addr.near @tmp0, _rk
			mem64[stack + frame.rk_p] = tmp0
			addr_stack @w_p, frame.w

			// 1. Load 16 big-endian u32 words
			idx = 0
			while idx <u 16 do
				t1 = mem32[blk_in + idx * 4]
				t1 = bswap32(t1)
				mem32[w_p + idx * 4] = t1
				idx += 1
			end

			// 2. SHA-1 message schedule: W[t] = rol32(W[t-3] ^ W[t-8] ^ W[t-14] ^ W[t-16], 1)
			idx = 16
			while idx <u 80 do
				tmp0 = idx
				tmp0 -= 3
				t1 = mem32[w_p + tmp0 * 4]
				tmp0 = idx
				tmp0 -= 8
				tmp1 = mem32[w_p + tmp0 * 4]
				t1 ~= tmp1
				tmp0 = idx
				tmp0 -= 14
				tmp1 = mem32[w_p + tmp0 * 4]
				t1 ~= tmp1
				tmp0 = idx
				tmp0 -= 16
				tmp1 = mem32[w_p + tmp0 * 4]
				t1 ~= tmp1
				t1 = rol32(t1, 1)
				mem32[w_p + idx * 4] = t1
				idx += 1
			end

			// 3. Load working variables a..e
			tmp0 = mem64[stack + frame.st_p]
			va = mem32[tmp0 + 0]
			vb = mem32[tmp0 + 4]
			vc = mem32[tmp0 + 8]
			vd = mem32[tmp0 + 12]
			ve = mem32[tmp0 + 16]

			// 4. 80 compression rounds
			idx = 0
			while idx <u 80 do
				if idx <u 20 then
					// f = d ^ (b & (c ^ d))
					t1 = vc
					t1 ~= vd
					t1 &= vb
					t1 ~= vd
					tmp0 = mem64[stack + frame.rk_p]
					t2 = mem32[tmp0 + 0]
				else
					if idx <u 40 then
						// f = b ^ c ^ d
						t1 = vb
						t1 ~= vc
						t1 ~= vd
						tmp0 = mem64[stack + frame.rk_p]
						t2 = mem32[tmp0 + 4]
					else
						if idx <u 60 then
							// f = (b & c) | (d & (b | c))
							t1 = vb
							t1 |= vc
							t1 &= vd
							tmp1 = vb
							tmp1 &= vc
							t1 |= tmp1
							tmp0 = mem64[stack + frame.rk_p]
							t2 = mem32[tmp0 + 8]
						else
							// f = b ^ c ^ d
							t1 = vb
							t1 ~= vc
							t1 ~= vd
							tmp0 = mem64[stack + frame.rk_p]
							t2 = mem32[tmp0 + 12]
						end
					end
				end

				// temp = rol32(a, 5) + f + e + k + W[idx]
				tmp0 = rol32(va, 5)
				tmp0 += t1
				tmp0 += ve
				tmp0 += t2
				tmp1 = mem32[w_p + idx * 4]
				tmp0 += tmp1

				ve = vd
				vd = vc
				vc = rol32(vb, 30)
				vb = va
				va = tmp0
				idx += 1
			end

			// 5. Add back into state[0..4]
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

			tmp1 = mem32[tmp0 + 16]
			tmp1 += ve
			mem32[tmp0 + 16] = tmp1
		end
		ret
	end

// update(arg0=Sha1Ctx*, arg1=const u8* data, arg2=usize len)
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

			tmp0 = mem64[ctx + Sha1Ctx.total]
			tmp0 += rem
			mem64[ctx + Sha1Ctx.total] = tmp0

			blen = mem32[ctx + Sha1Ctx.buf_len]

			if blen ~= 0 then
				take = 64
				take -= blen
				if rem <u take then
					take = rem
				end
				dst_p = ctx
				dst_p += Sha1Ctx.buf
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
					a1 += Sha1Ctx.buf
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
				dst_p += Sha1Ctx.buf
				idx = 0
				while idx <u rem do
					tmp0 = mem8[src + idx]
					mem8[dst_p + idx] = tmp0
					idx += 1
				end
				blen = rem
			end

			mem32[ctx + Sha1Ctx.buf_len] = blen
		end
		ret
	end

// finish(arg0=Sha1Ctx*, arg1=u8[20]* out)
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

			blen = mem32[ctx + Sha1Ctx.buf_len]
			buf_p = ctx
			buf_p += Sha1Ctx.buf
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
				a1 += Sha1Ctx.buf
				invoke _compress
				blen = 0
				buf_p = ctx
				buf_p += Sha1Ctx.buf
				tmp0 = 0
			end

			while blen <u 56 do
				mem8[buf_p + blen] = tmp0
				blen += 1
			end

			// 64-bit big-endian bit length at buf[56..63]
			wval = mem64[ctx + Sha1Ctx.total]
			wval <<= 3
			wval = bswap64(wval)
			mem64[buf_p + 56] = wval

			a0 = ctx
			a1 = ctx
			a1 += Sha1Ctx.buf
			invoke _compress

			// Output 5 big-endian u32 words
			idx = 0
			while idx <u 5 do
				wval = mem32[ctx + idx * 4]
				wval = bswap32(wval)
				mem32[outp + idx * 4] = wval
				idx += 1
			end
		end
		ret
	end

// hash(arg0=const u8* data, arg1=usize len, arg2=u8[20]* out)
align 16
hash:
	do
		let data_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dp @ abi.s0, dlen @ abi.s1, outp @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ctx: Sha1Ctx), align 16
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
// RFC 2104 HMAC-SHA1 (handles arbitrary key lengths including > 64 bytes).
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

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: Sha1Ctx, kblk: u8[64], ipad: u8[64], inner: u8[20]), align 16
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

			// Inner hash: SHA1((kblk ^ 0x36) || msg)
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

			// Outer hash: SHA1((kblk ^ 0x5c) || inner)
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
			a2 = 20
			invoke update
			addr_stack @a0, frame.ctx
			a1 = outp
			invoke finish
		end
		ret
	end
end
