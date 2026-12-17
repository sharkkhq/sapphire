// std/crypto/pbkdf2.asm — Layer 1: RFC 8018 PBKDF2-HMAC-SHA256 & PBKDF2-HMAC-SHA512
// Dependencies: std/crypto/sha256.asm, std/crypto/sha512.asm
// Zero OS, zero syscalls, zero heap, 0 bytes on import, --no-simd, pin-safe.
// Portable across sysv_x64, aapcs64, darwin_a64, win64_x64.
// Uncapped password_len, salt_len, iterations, and out_len (up to RFC 8018 2^32-1 blocks).
// Regions: text

module_version 1, 0, 0

import "std/crypto/sha256.asm" as sha256
import "std/crypto/sha512.asm" as sha512

// ============================================================================
// Parameter Struct (C layout)
// ============================================================================

struct Pbkdf2Params, layout=c
	password:     u64           // +0   *const u8
	password_len: u64           // +8   usize
	salt:         u64           // +16  *const u8
	salt_len:     u64           // +24  usize
	iterations:   u32           // +32  u32
	_pad:         u32           // +36  u32
	out:          u64           // +40  *u8
	out_len:      u64           // +48  usize
end
assert Pbkdf2Params.SIZE == 56
assert Pbkdf2Params.password == 0
assert Pbkdf2Params.password_len == 8
assert Pbkdf2Params.salt == 16
assert Pbkdf2Params.salt_len == 24
assert Pbkdf2Params.iterations == 32
assert Pbkdf2Params.out == 40
assert Pbkdf2Params.out_len == 48

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function derive_sha256(p: *const Pbkdf2Params): bool
contract derive_sha256
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1280
	stack_net 0
end

// hydro: function derive_sha512(p: *const Pbkdf2Params): bool
contract derive_sha512
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 2240
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// derive_sha256(p: *const Pbkdf2Params): bool
align 16
derive_sha256:
	do
		let p_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let params @ abi.s0, out_p @ abi.s1, rem @ abi.s2, blk_idx @ abi.s3, iter_i @ abi.s4
		let p0 @ abi.arg2, p1 @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1

		if p_in == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(kblk: u8[64], ctx_ipad: sha256.Sha256Ctx, ctx_opad: sha256.Sha256Ctx, ctx: sha256.Sha256Ctx, inner: u8[32], u_buf: u8[32], t_buf: u8[32], be_i: u8[4]), align 16
			params = p_in

			// Validate parameters
			t0 = mem32[params + Pbkdf2Params.iterations]
			if t0 == 0 then
				res = 0
				goto _fail_256
			end
			out_p = mem64[params + Pbkdf2Params.out]
			rem = mem64[params + Pbkdf2Params.out_len]
			if out_p == 0 then
				res = 0
				goto _fail_256
			end
			if rem == 0 then
				res = 0
				goto _fail_256
			end
			// RFC 8018: dkLen <= (2^32 - 1) * 32 = 0x1FFFFFFFE0
			t0 = 1
			t0 <<= 32
			t0 -= 1
			t0 <<= 5
			if rem >u t0 then
				res = 0
				goto _fail_256
			end
			t0 = mem64[params + Pbkdf2Params.password]
			t1 = mem64[params + Pbkdf2Params.password_len]
			if t0 == 0 then
				if t1 ~= 0 then
					res = 0
					goto _fail_256
				end
			end
			t0 = mem64[params + Pbkdf2Params.salt]
			t1 = mem64[params + Pbkdf2Params.salt_len]
			if t0 == 0 then
				if t1 ~= 0 then
					res = 0
					goto _fail_256
				end
			end

			// Zero kblk[64]
			addr_stack @p0, frame.kblk
			t0 = 0
			t1 = 0
			while t0 <u 64 do
				mem64[p0 + t0] = t1
				t0 += 8
			end

			// Prepare HMAC key block
			t1 = mem64[params + Pbkdf2Params.password_len]
			if t1 >u 64 then
				a0 = mem64[params + Pbkdf2Params.password]
				a1 = t1
				addr_stack @a2, frame.kblk
				invoke sha256.hash
			else
				p1 = mem64[params + Pbkdf2Params.password]
				addr_stack @p0, frame.kblk
				t0 = 0
				while t0 <u t1 do
					a0 = mem8[p1 + t0]
					mem8[p0 + t0] = a0
					t0 += 1
				end
			end

			// Precompute ctx_ipad = SHA256(kblk ^ 0x36)
			addr_stack @p0, frame.kblk
			t0 = 0
			while t0 <u 64 do
				t1 = mem8[p0 + t0]
				a0 = 0x36
				t1 ^= a0
				mem8[p0 + t0] = t1
				t0 += 1
			end
			addr_stack @a0, frame.ctx_ipad
			invoke sha256.init
			addr_stack @a0, frame.ctx_ipad
			addr_stack @a1, frame.kblk
			a2 = 64
			invoke sha256.update

			// Precompute ctx_opad = SHA256(kblk ^ 0x5c)  (0x36 ^ 0x5c = 0x6a)
			addr_stack @p0, frame.kblk
			t0 = 0
			while t0 <u 64 do
				t1 = mem8[p0 + t0]
				a0 = 0x6a
				t1 ^= a0
				mem8[p0 + t0] = t1
				t0 += 1
			end
			addr_stack @a0, frame.ctx_opad
			invoke sha256.init
			addr_stack @a0, frame.ctx_opad
			addr_stack @a1, frame.kblk
			a2 = 64
			invoke sha256.update

			// Block loop: blk_idx = 1, 2, ...
			blk_idx = 1
			while rem >u 0 do
				// Encode blk_idx as big-endian u32 into frame.be_i
				addr_stack @p0, frame.be_i
				t0 = blk_idx
				t0 >>= 24
				mem8[p0] = t0
				t0 = blk_idx
				t0 >>= 16
				mem8[p0 + 1] = t0
				t0 = blk_idx
				t0 >>= 8
				mem8[p0 + 2] = t0
				mem8[p0 + 3] = blk_idx

				// U_1 = HMAC(P, S || INT_32_BE(blk_idx))
				// Copy ctx_ipad -> ctx (112 bytes)
				addr_stack @p0, frame.ctx
				addr_stack @p1, frame.ctx_ipad
				t0 = 0
				while t0 <u 112 do
					t1 = mem64[p1 + t0]
					mem64[p0 + t0] = t1
					t0 += 8
				end
				t1 = mem64[params + Pbkdf2Params.salt_len]
				if t1 >u 0 then
					addr_stack @a0, frame.ctx
					a1 = mem64[params + Pbkdf2Params.salt]
					a2 = t1
					invoke sha256.update
				end
				addr_stack @a0, frame.ctx
				addr_stack @a1, frame.be_i
				a2 = 4
				invoke sha256.update
				addr_stack @a0, frame.ctx
				addr_stack @a1, frame.inner
				invoke sha256.finish

				// Outer hash for U_1
				addr_stack @p0, frame.ctx
				addr_stack @p1, frame.ctx_opad
				t0 = 0
				while t0 <u 112 do
					t1 = mem64[p1 + t0]
					mem64[p0 + t0] = t1
					t0 += 8
				end
				addr_stack @a0, frame.ctx
				addr_stack @a1, frame.inner
				a2 = 32
				invoke sha256.update
				addr_stack @a0, frame.ctx
				addr_stack @a1, frame.u_buf
				invoke sha256.finish

				// T = U_1
				addr_stack @p0, frame.t_buf
				addr_stack @p1, frame.u_buf
				t0 = 0
				while t0 <u 32 do
					t1 = mem64[p1 + t0]
					mem64[p0 + t0] = t1
					t0 += 8
				end

				// Iterations 2..c
				iter_i = 1
				t0 = mem32[params + Pbkdf2Params.iterations]
				while iter_i <u t0 do
					// Inner hash: ctx_ipad || u_buf
					addr_stack @p0, frame.ctx
					addr_stack @p1, frame.ctx_ipad
					t0 = 0
					while t0 <u 112 do
						t1 = mem64[p1 + t0]
						mem64[p0 + t0] = t1
						t0 += 8
					end
					addr_stack @a0, frame.ctx
					addr_stack @a1, frame.u_buf
					a2 = 32
					invoke sha256.update
					addr_stack @a0, frame.ctx
					addr_stack @a1, frame.inner
					invoke sha256.finish

					// Outer hash: ctx_opad || inner -> u_buf
					addr_stack @p0, frame.ctx
					addr_stack @p1, frame.ctx_opad
					t0 = 0
					while t0 <u 112 do
						t1 = mem64[p1 + t0]
						mem64[p0 + t0] = t1
						t0 += 8
					end
					addr_stack @a0, frame.ctx
					addr_stack @a1, frame.inner
					a2 = 32
					invoke sha256.update
					addr_stack @a0, frame.ctx
					addr_stack @a1, frame.u_buf
					invoke sha256.finish

					// T ^= U_j
					addr_stack @p0, frame.t_buf
					addr_stack @p1, frame.u_buf
					t0 = 0
					while t0 <u 32 do
						t1 = mem64[p0 + t0]
						a0 = mem64[p1 + t0]
						t1 ^= a0
						mem64[p0 + t0] = t1
						t0 += 8
					end

					iter_i += 1
					t0 = mem32[params + Pbkdf2Params.iterations]
				end

				// Copy min(32, rem) bytes from t_buf to out_p
				t1 = 32
				if rem <u t1 then
					t1 = rem
				end
				addr_stack @p0, frame.t_buf
				t0 = 0
				while t0 <u t1 do
					a0 = mem8[p0 + t0]
					mem8[out_p + t0] = a0
					t0 += 1
				end
				out_p += t1
				rem -= t1
				blk_idx += 1
			end

			// Zero sensitive stack state
			addr_stack @p0, frame.kblk
			t0 = 0
			t1 = 0
			while t0 <u 64 do
				mem64[p0 + t0] = t1
				t0 += 8
			end
			addr_stack @p0, frame.ctx_ipad
			t0 = 0
			while t0 <u 112 do
				mem64[p0 + t0] = t1
				t0 += 8
			end
			addr_stack @p0, frame.ctx_opad
			t0 = 0
			while t0 <u 112 do
				mem64[p0 + t0] = t1
				t0 += 8
			end
			addr_stack @p0, frame.ctx
			t0 = 0
			while t0 <u 112 do
				mem64[p0 + t0] = t1
				t0 += 8
			end
			addr_stack @p0, frame.inner
			t0 = 0
			while t0 <u 32 do
				mem64[p0 + t0] = t1
				t0 += 8
			end
			addr_stack @p0, frame.u_buf
			t0 = 0
			while t0 <u 32 do
				mem64[p0 + t0] = t1
				t0 += 8
			end
			addr_stack @p0, frame.t_buf
			t0 = 0
			while t0 <u 32 do
				mem64[p0 + t0] = t1
				t0 += 8
			end

			res = 1
		_fail_256:
		end
		ret
	end

// derive_sha512(p: *const Pbkdf2Params): bool
align 16
derive_sha512:
	do
		let p_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let params @ abi.s0, out_p @ abi.s1, rem @ abi.s2, blk_idx @ abi.s3, iter_i @ abi.s4
		let p0 @ abi.arg2, p1 @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1

		if p_in == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(kblk: u8[128], ctx_ipad: u8[216], ctx_opad: u8[216], ctx: u8[216], inner: u8[64], u_buf: u8[64], t_buf: u8[64], be_i: u8[4]), align 16
			params = p_in

			// Validate parameters
			t0 = mem32[params + Pbkdf2Params.iterations]
			if t0 == 0 then
				res = 0
				goto _fail_512
			end
			out_p = mem64[params + Pbkdf2Params.out]
			rem = mem64[params + Pbkdf2Params.out_len]
			if out_p == 0 then
				res = 0
				goto _fail_512
			end
			if rem == 0 then
				res = 0
				goto _fail_512
			end
			// RFC 8018: dkLen <= (2^32 - 1) * 64 = 0x3FFFFFFFC0
			t0 = 1
			t0 <<= 32
			t0 -= 1
			t0 <<= 6
			if rem >u t0 then
				res = 0
				goto _fail_512
			end
			t0 = mem64[params + Pbkdf2Params.password]
			t1 = mem64[params + Pbkdf2Params.password_len]
			if t0 == 0 then
				if t1 ~= 0 then
					res = 0
					goto _fail_512
				end
			end
			t0 = mem64[params + Pbkdf2Params.salt]
			t1 = mem64[params + Pbkdf2Params.salt_len]
			if t0 == 0 then
				if t1 ~= 0 then
					res = 0
					goto _fail_512
				end
			end

			// Zero kblk[128]
			addr_stack @p0, frame.kblk
			t0 = 0
			t1 = 0
			while t0 <u 128 do
				mem64[p0 + t0] = t1
				t0 += 8
			end

			// Prepare HMAC key block
			t1 = mem64[params + Pbkdf2Params.password_len]
			if t1 >u 128 then
				a0 = mem64[params + Pbkdf2Params.password]
				a1 = t1
				addr_stack @a2, frame.kblk
				invoke sha512.hash
			else
				p1 = mem64[params + Pbkdf2Params.password]
				addr_stack @p0, frame.kblk
				t0 = 0
				while t0 <u t1 do
					a0 = mem8[p1 + t0]
					mem8[p0 + t0] = a0
					t0 += 1
				end
			end

			// Precompute ctx_ipad = SHA512(kblk ^ 0x36)
			addr_stack @p0, frame.kblk
			t0 = 0
			while t0 <u 128 do
				t1 = mem8[p0 + t0]
				a0 = 0x36
				t1 ^= a0
				mem8[p0 + t0] = t1
				t0 += 1
			end
			addr_stack @a0, frame.ctx_ipad
			invoke sha512.init
			addr_stack @a0, frame.ctx_ipad
			addr_stack @a1, frame.kblk
			a2 = 128
			invoke sha512.update

			// Precompute ctx_opad = SHA512(kblk ^ 0x5c)  (0x36 ^ 0x5c = 0x6a)
			addr_stack @p0, frame.kblk
			t0 = 0
			while t0 <u 128 do
				t1 = mem8[p0 + t0]
				a0 = 0x6a
				t1 ^= a0
				mem8[p0 + t0] = t1
				t0 += 1
			end
			addr_stack @a0, frame.ctx_opad
			invoke sha512.init
			addr_stack @a0, frame.ctx_opad
			addr_stack @a1, frame.kblk
			a2 = 128
			invoke sha512.update

			// Block loop: blk_idx = 1, 2, ...
			blk_idx = 1
			while rem >u 0 do
				// Encode blk_idx as big-endian u32 into frame.be_i
				addr_stack @p0, frame.be_i
				t0 = blk_idx
				t0 >>= 24
				mem8[p0] = t0
				t0 = blk_idx
				t0 >>= 16
				mem8[p0 + 1] = t0
				t0 = blk_idx
				t0 >>= 8
				mem8[p0 + 2] = t0
				mem8[p0 + 3] = blk_idx

				// U_1 = HMAC(P, S || INT_32_BE(blk_idx))
				addr_stack @p0, frame.ctx
				addr_stack @p1, frame.ctx_ipad
				t0 = 0
				while t0 <u 216 do
					t1 = mem64[p1 + t0]
					mem64[p0 + t0] = t1
					t0 += 8
				end
				t1 = mem64[params + Pbkdf2Params.salt_len]
				if t1 >u 0 then
					addr_stack @a0, frame.ctx
					a1 = mem64[params + Pbkdf2Params.salt]
					a2 = t1
					invoke sha512.update
				end
				addr_stack @a0, frame.ctx
				addr_stack @a1, frame.be_i
				a2 = 4
				invoke sha512.update
				addr_stack @a0, frame.ctx
				addr_stack @a1, frame.inner
				invoke sha512.finish

				// Outer hash for U_1
				addr_stack @p0, frame.ctx
				addr_stack @p1, frame.ctx_opad
				t0 = 0
				while t0 <u 216 do
					t1 = mem64[p1 + t0]
					mem64[p0 + t0] = t1
					t0 += 8
				end
				addr_stack @a0, frame.ctx
				addr_stack @a1, frame.inner
				a2 = 64
				invoke sha512.update
				addr_stack @a0, frame.ctx
				addr_stack @a1, frame.u_buf
				invoke sha512.finish

				// T = U_1
				addr_stack @p0, frame.t_buf
				addr_stack @p1, frame.u_buf
				t0 = 0
				while t0 <u 64 do
					t1 = mem64[p1 + t0]
					mem64[p0 + t0] = t1
					t0 += 8
				end

				// Iterations 2..c
				iter_i = 1
				t0 = mem32[params + Pbkdf2Params.iterations]
				while iter_i <u t0 do
					addr_stack @p0, frame.ctx
					addr_stack @p1, frame.ctx_ipad
					t0 = 0
					while t0 <u 216 do
						t1 = mem64[p1 + t0]
						mem64[p0 + t0] = t1
						t0 += 8
					end
					addr_stack @a0, frame.ctx
					addr_stack @a1, frame.u_buf
					a2 = 64
					invoke sha512.update
					addr_stack @a0, frame.ctx
					addr_stack @a1, frame.inner
					invoke sha512.finish

					addr_stack @p0, frame.ctx
					addr_stack @p1, frame.ctx_opad
					t0 = 0
					while t0 <u 216 do
						t1 = mem64[p1 + t0]
						mem64[p0 + t0] = t1
						t0 += 8
					end
					addr_stack @a0, frame.ctx
					addr_stack @a1, frame.inner
					a2 = 64
					invoke sha512.update
					addr_stack @a0, frame.ctx
					addr_stack @a1, frame.u_buf
					invoke sha512.finish

					// T ^= U_j
					addr_stack @p0, frame.t_buf
					addr_stack @p1, frame.u_buf
					t0 = 0
					while t0 <u 64 do
						t1 = mem64[p0 + t0]
						a0 = mem64[p1 + t0]
						t1 ^= a0
						mem64[p0 + t0] = t1
						t0 += 8
					end

					iter_i += 1
					t0 = mem32[params + Pbkdf2Params.iterations]
				end

				// Copy min(64, rem) bytes from t_buf to out_p
				t1 = 64
				if rem <u t1 then
					t1 = rem
				end
				addr_stack @p0, frame.t_buf
				t0 = 0
				while t0 <u t1 do
					a0 = mem8[p0 + t0]
					mem8[out_p + t0] = a0
					t0 += 1
				end
				out_p += t1
				rem -= t1
				blk_idx += 1
			end

			// Zero sensitive stack state
			addr_stack @p0, frame.kblk
			t0 = 0
			t1 = 0
			while t0 <u 128 do
				mem64[p0 + t0] = t1
				t0 += 8
			end
			addr_stack @p0, frame.ctx_ipad
			t0 = 0
			while t0 <u 216 do
				mem64[p0 + t0] = t1
				t0 += 8
			end
			addr_stack @p0, frame.ctx_opad
			t0 = 0
			while t0 <u 216 do
				mem64[p0 + t0] = t1
				t0 += 8
			end
			addr_stack @p0, frame.ctx
			t0 = 0
			while t0 <u 216 do
				mem64[p0 + t0] = t1
				t0 += 8
			end
			addr_stack @p0, frame.inner
			t0 = 0
			while t0 <u 64 do
				mem64[p0 + t0] = t1
				t0 += 8
			end
			addr_stack @p0, frame.u_buf
			t0 = 0
			while t0 <u 64 do
				mem64[p0 + t0] = t1
				t0 += 8
			end
			addr_stack @p0, frame.t_buf
			t0 = 0
			while t0 <u 64 do
				mem64[p0 + t0] = t1
				t0 += 8
			end

			res = 1
		_fail_512:
		end
		ret
	end

end
