// std/crypto/blake2s.asm — Layer 1: Portable RFC 7693 BLAKE2s Cryptographic Hash & Keyed MAC
// Zero OS, zero libc, zero heap allocation. Emits 0 bytes on import.
// Supports variable digest length (1..32 bytes) and optional key (0..32 bytes).
// Portable multi-target (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`), --no-simd, pin-safe.
// Regions: text

module_version 1, 0, 0

// ============================================================================
// Layer 0: Constants & Structs
// ============================================================================

BLOCK_SIZE = 64
MAX_DIGEST_SIZE = 32

struct Blake2sCtx
	h:       u32[8]             // +0..31    chaining state
	t0:      u32                // +32..35   low 32-bit byte counter
	t1:      u32                // +36..39   high 32-bit byte counter
	buf_len: u32                // +40..43   buffered bytes (0..64)
	out_len: u32                // +44..47   output digest length (1..32)
	buf:     u8[64]             // +48..111  64-byte input block buffer
end
assert Blake2sCtx.SIZE == 112
assert Blake2sCtx.h == 0
assert Blake2sCtx.t0 == 32
assert Blake2sCtx.t1 == 36
assert Blake2sCtx.buf_len == 40
assert Blake2sCtx.out_len == 44
assert Blake2sCtx.buf == 48

struct MacParams, layout=c
	key:     u64                // +0   *const u8
	key_len: u64                // +8   usize
	data:    u64                // +16  *const u8
	len:     u64                // +24  usize
	out:     u64                // +32  *u8
	out_len: u64                // +40  usize
end
assert MacParams.SIZE == 48
assert MacParams.key == 0
assert MacParams.key_len == 8
assert MacParams.data == 16
assert MacParams.len == 24
assert MacParams.out == 32
assert MacParams.out_len == 40

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

contract _blake2s_g
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _compress
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function init(ctx: *Blake2sCtx, out_len: usize, key: *const u8, key_len: usize): bool
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function update(ctx: *Blake2sCtx, data: *const u8, len: usize)
contract update
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 352
	stack_net 0
end

// hydro: function finish(ctx: *Blake2sCtx, out: *u8)
contract finish
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 352
	stack_net 0
end

// hydro: function hash(data: *const u8, len: usize, out: *u8, out_len: usize): bool
contract hash
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

// hydro: function mac(p: *const MacParams): bool
contract mac
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

align 16
_b2s_iv:
	dword 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
	dword 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19

	align 16
_b2s_sigma:
	byte  0,  1,  2,  3,  4,  5,  6,  7,  8,  9, 10, 11, 12, 13, 14, 15
	byte 14, 10,  4,  8,  9, 15, 13,  6,  1, 12,  0,  2, 11,  7,  5,  3
	byte 11,  8, 12,  0,  5,  2, 15, 13, 10, 14,  3,  6,  7,  1,  9,  4
	byte  7,  9,  3,  1, 13, 12, 11, 14,  2,  6,  5, 10,  4,  0, 15,  8
	byte  9,  0,  5,  7,  2,  4, 10, 15, 14,  1, 11, 12,  6,  8,  3, 13
	byte  2, 12,  6, 10,  0, 11,  8,  3,  4, 13,  7,  5, 15, 14,  1,  9
	byte 12,  5,  1, 15, 14, 13,  4, 10,  0,  7,  6,  3,  9,  2,  8, 11
	byte 13, 11,  7, 14, 12,  1,  3,  9,  5,  0, 15,  4,  8,  6,  2, 10
	byte  6, 15, 14,  9, 11,  3,  0,  8, 12,  2, 13,  7,  1,  4, 10,  5
	byte 10,  2,  8,  4,  7,  6,  1,  5, 15, 11,  9, 14,  3, 12, 13,  0

	align 16
_b2s_g_idx:
	byte 0, 4, 8, 12,  1, 5, 9, 13,  2, 6, 10, 14,  3, 7, 11, 15
	byte 0, 5, 10, 15, 1, 6, 11, 12, 2, 7, 8, 13,   3, 4, 9, 14

	// _blake2s_g(arg0=u32[16]* v, arg1=packed_abcd, arg2=x, arg3=y)
	// RFC 7693 Section 3.1 G mixing function with rotations (16, 12, 8, 7).
	align 16
_blake2s_g:
	do
		let vp @ abi.arg0, abcd @ abi.arg1, xv @ abi.arg2, yv @ abi.arg3
		let dv @ abi.arg1, ac @ abi.t0, bv @ abi.t1
		let pa @ abi.s0, pb @ abi.s1, pc @ abi.s2, pd @ abi.s3

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			pa := abcd
			pa &= 0xFF
			pa <<= 2
			pa += vp
			abcd >>= 8
			pb := abcd
			pb &= 0xFF
			pb <<= 2
			pb += vp
			abcd >>= 8
			pc := abcd
			pc &= 0xFF
			pc <<= 2
			pc += vp
			abcd >>= 8
			pd := abcd
			pd &= 0xFF
			pd <<= 2
			pd += vp

			ac = mem32[pa]
			bv = mem32[pb]
			ac += bv
			ac += xv
			mem32[pa] = ac

			dv = mem32[pd]
			dv ^= ac
			dv = ror32(dv, 16)

			ac = mem32[pc]
			ac += dv
			mem32[pc] = ac

			bv ^= ac
			bv = ror32(bv, 12)

			ac = mem32[pa]
			ac += bv
			ac += yv
			mem32[pa] = ac

			dv ^= ac
			dv = ror32(dv, 8)
			mem32[pd] = dv

			ac = mem32[pc]
			ac += dv
			mem32[pc] = ac

			bv ^= ac
			bv = ror32(bv, 7)
			mem32[pb] = bv
		end
		ret
	end

// _compress(arg0=Blake2sCtx*, arg1=const u8[64]* block, arg2=is_last)
align 16
_compress:
	do
		let ctx_in @ abi.arg0, blk_in @ abi.arg1, is_last @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, mp @ abi.s1, vp @ abi.s2
		let rnd @ abi.s3, sig_p @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(v: u32[16], step_i: u64), align 16
			ctx := ctx_in
			mp := blk_in
			addr_stack @vp, frame.v

			// v[0..7] = h[0..7], v[8..15] = IV[0..7]
			addr.near @t0, _b2s_iv
			a3 = 0
			while a3 <u 8 do
				t1 = mem32[ctx + a3 * 4]
				mem32[vp + a3 * 4] = t1
				t1 = mem32[t0 + a3 * 4]
				a1 := a3
				a1 += 8
				mem32[vp + a1 * 4] = t1
				a3 += 1
			end

			// v[12] ^= t0, v[13] ^= t1, if is_last: v[14] = ~v[14]
			t0 = mem32[vp + 48]
			t1 = mem32[ctx + Blake2sCtx.t0]
			t0 ^= t1
			mem32[vp + 48] = t0

			t0 = mem32[vp + 52]
			t1 = mem32[ctx + Blake2sCtx.t1]
			t0 ^= t1
			mem32[vp + 52] = t0

			if is_last ~= 0 then
				t0 = mem32[vp + 56]
				t1 = -1
				t0 ^= t1
				mem32[vp + 56] = t0
			end

			// 10 rounds
			rnd = 0
			while rnd <u 10 do
				addr.near @sig_p, _b2s_sigma
				t0 := rnd
				t0 <<= 4
				sig_p += t0

				t0 = 0
				mem64[stack + frame.step_i] = t0
				while t0 <u 8 do
					// Load packed (a, b, c, d) from _b2s_g_idx[step_i * 4]
					addr.near @a0, _b2s_g_idx
					a1 = mem32[a0 + t0 * 4]

					t1 := t0
					t1 <<= 1
					a2 = mem8[sig_p + t1]
					a2 = mem32[mp + a2 * 4]

					t1 += 1
					a3 = mem8[sig_p + t1]
					a3 = mem32[mp + a3 * 4]

					a0 := vp
					invoke _blake2s_g

					t0 = mem64[stack + frame.step_i]
					t0 += 1
					mem64[stack + frame.step_i] = t0
				end
				rnd += 1
			end

			// h[i] ^= v[i] ^ v[i + 8]
			a3 = 0
			while a3 <u 8 do
				t0 = mem32[ctx + a3 * 4]
				t1 = mem32[vp + a3 * 4]
				t0 ^= t1
				a1 := a3
				a1 += 8
				t1 = mem32[vp + a1 * 4]
				t0 ^= t1
				mem32[ctx + a3 * 4] = t0
				a3 += 1
			end
		end
		ret
	end

// init(arg0=Blake2sCtx*, arg1=out_len, arg2=key, arg3=key_len): bool
align 16
init:
	do
		let ctx @ abi.arg0, out_len @ abi.arg1, key @ abi.arg2, key_len @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		let idx @ abi.s0, iv_p @ abi.s1

		if ctx == 0 then
			res = 0
			ret
		end
		if out_len == 0 then
			res = 0
			ret
		end
		if out_len >u MAX_DIGEST_SIZE then
			res = 0
			ret
		end
		if key_len >u MAX_DIGEST_SIZE then
			res = 0
			ret
		end
		if key_len ~= 0 then
			if key == 0 then
				res = 0
				ret
			end
		end

		frame save abi.s0, abi.s1, align 16
			addr.near @iv_p, _b2s_iv
			idx = 0
			while idx <u 8 do
				t0 = mem32[iv_p + idx * 4]
				mem32[ctx + idx * 4] = t0
				idx += 1
			end

			// h[0] ^= 0x01010000 ^ (key_len << 8) ^ out_len
			t0 = mem32[ctx]
			t1 = 0x0101
			t1 <<= 16
			t0 ^= t1
			t1 := key_len
			t1 <<= 8
			t0 ^= t1
			t0 ^= out_len
			mem32[ctx] = t0

			t0 = 0
			mem32[ctx + Blake2sCtx.t0] = t0
			mem32[ctx + Blake2sCtx.t1] = t0
			mem32[ctx + Blake2sCtx.buf_len] = t0
			mem32[ctx + Blake2sCtx.out_len] = out_len

			if key_len ~= 0 then
				iv_p := ctx
				iv_p += Blake2sCtx.buf
				idx = 0
				while idx <u BLOCK_SIZE do
					mem8[iv_p + idx] = t0
					idx += 1
				end
				idx = 0
				while idx <u key_len do
					t1 = mem8[key + idx]
					mem8[iv_p + idx] = t1
					idx += 1
				end
				t0 = BLOCK_SIZE
				mem32[ctx + Blake2sCtx.buf_len] = t0
			end
		end
		res = 1
		ret
	end

// update(arg0=Blake2sCtx*, arg1=const u8* data, arg2=usize len)
align 16
update:
	do
		let ctx_in @ abi.arg0, data_in @ abi.arg1, len_in @ abi.arg2
		let ctx @ abi.s0, dp @ abi.s1, rem @ abi.s2, blen @ abi.s3, take @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1

		if ctx_in == 0 then
			ret
		end
		if len_in == 0 then
			ret
		end
		if data_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx := ctx_in
			dp := data_in
			rem := len_in
			blen = mem32[ctx + Blake2sCtx.buf_len]

			while rem ~= 0 do
				if blen == BLOCK_SIZE then
					// Flush full buffer before accepting more bytes
					t0 = mem32[ctx + Blake2sCtx.t0]
					t0 += BLOCK_SIZE
					t1 := t0
					t1 >>= 32
					mem32[ctx + Blake2sCtx.t0] = t0
					if t1 ~= 0 then
						t0 = mem32[ctx + Blake2sCtx.t1]
						t0 += t1
						mem32[ctx + Blake2sCtx.t1] = t0
					end

					a0 := ctx
					a1 := ctx
					a1 += Blake2sCtx.buf
					a2 = 0
					invoke _compress
					blen = 0
				end

				take = BLOCK_SIZE
				take -= blen
				if take >u rem then
					take := rem
				end

				a1 := ctx
				a1 += Blake2sCtx.buf
				t0 = 0
				while t0 <u take do
					t1 = mem8[dp + t0]
					a0 := blen
					a0 += t0
					mem8[a1 + a0] = t1
					t0 += 1
				end

				blen += take
				dp += take
				rem -= take
			end

			mem32[ctx + Blake2sCtx.buf_len] = blen
		end
		ret
	end

// finish(arg0=Blake2sCtx*, arg1=u8* out)
align 16
finish:
	do
		let ctx_in @ abi.arg0, out_in @ abi.arg1
		let ctx @ abi.s0, op @ abi.s1, blen @ abi.s2, olen @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1

		if ctx_in == 0 then
			ret
		end
		if out_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			ctx := ctx_in
			op := out_in
			blen = mem32[ctx + Blake2sCtx.buf_len]
			olen = mem32[ctx + Blake2sCtx.out_len]

			// Add remaining buffered bytes to counter
			t0 = mem32[ctx + Blake2sCtx.t0]
			t0 += blen
			t1 := t0
			t1 >>= 32
			mem32[ctx + Blake2sCtx.t0] = t0
			if t1 ~= 0 then
				t0 = mem32[ctx + Blake2sCtx.t1]
				t0 += t1
				mem32[ctx + Blake2sCtx.t1] = t0
			end

			// Zero-pad remaining buffer bytes
			a1 := ctx
			a1 += Blake2sCtx.buf
			t0 = 0
			while blen <u BLOCK_SIZE do
				mem8[a1 + blen] = t0
				blen += 1
			end

			// Final compression with is_last = 1
			a0 := ctx
			a1 := ctx
			a1 += Blake2sCtx.buf
			a2 = 1
			invoke _compress

			// Copy out_len little-endian digest bytes directly from ctx.h
			t0 = 0
			while t0 <u olen do
				t1 = mem8[ctx + t0]
				mem8[op + t0] = t1
				t0 += 1
			end
		end
		ret
	end

// hash(arg0=const u8* data, arg1=usize len, arg2=u8* out, arg3=usize out_len): bool
align 16
hash:
	do
		let data_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2, olen_in @ abi.arg3
		let dp @ abi.s0, dlen @ abi.s1, op @ abi.s2, ctx_p @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0

		if out_in == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(ctx: u8[Blake2sCtx.SIZE]), align 16
			dp := data_in
			dlen := len_in
			op := out_in
			addr_stack @ctx_p, frame.ctx

			a0 := ctx_p
			a1 := olen_in
			a2 = 0
			a3 = 0
			invoke init
			if res ~= 0 then
				a0 := ctx_p
				a1 := dp
				a2 := dlen
				invoke update

				a0 := ctx_p
				a1 := op
				invoke finish
				res = 1
			end
		end
		ret
	end

// mac(arg0=const MacParams* p): bool
align 16
mac:
	do
		let p_in @ abi.arg0
		let mp @ abi.s0, ctx_p @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0

		if p_in == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, locals(ctx: u8[Blake2sCtx.SIZE]), align 16
			mp := p_in
			addr_stack @ctx_p, frame.ctx

			a0 = mem64[mp + MacParams.out]
			if a0 == 0 then
				res = 0
			else
				a0 := ctx_p
				a1 = mem64[mp + MacParams.out_len]
				a2 = mem64[mp + MacParams.key]
				a3 = mem64[mp + MacParams.key_len]
				invoke init
				if res ~= 0 then
					a0 := ctx_p
					a1 = mem64[mp + MacParams.data]
					a2 = mem64[mp + MacParams.len]
					invoke update

					a0 := ctx_p
					a1 = mem64[mp + MacParams.out]
					invoke finish
					res = 1
				end
			end
		end
		ret
	end

end
