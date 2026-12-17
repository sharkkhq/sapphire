// std/crypto/otp.asm — Layer 1: RFC 4226 HOTP & RFC 6238 TOTP (SHA-1, SHA-256, SHA-512)
// Dependencies: std/crypto/sha256.asm, std/crypto/sha512.asm (plus built-in minimal SHA-1)
// Zero OS, zero syscalls, zero heap, 0 bytes on import, --no-simd, pin-safe.
// Portable across sysv_x64, aapcs64, darwin_a64, win64_x64.
// Regions: rodata, text

module_version 1, 0, 0

import "std/crypto/sha256.asm" as sha256
import "std/crypto/sha512.asm" as sha512

// ============================================================================
// Parameter Struct (C layout)
// ============================================================================

struct OtpParams, layout=c
	key:             u64        // +0   *const u8
	key_len:         u64        // +8   usize
	counter_or_time: u64        // +16  u64 (HOTP counter or TOTP unix timestamp)
	period:          u32        // +24  u32 (TOTP step in seconds, e.g. 30; unused by HOTP)
	digits:          u32        // +28  u32 (6..8)
end
assert OtpParams.SIZE == 32
assert OtpParams.key == 0
assert OtpParams.key_len == 8
assert OtpParams.counter_or_time == 16
assert OtpParams.period == 24
assert OtpParams.digits == 28

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function hotp_sha1(p: *const OtpParams): i64
contract hotp_sha1
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1152
	stack_net 0
end

// hydro: function hotp_sha256(p: *const OtpParams): i64
contract hotp_sha256
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1280
	stack_net 0
end

// hydro: function hotp_sha512(p: *const OtpParams): i64
contract hotp_sha512
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1920
	stack_net 0
end

// hydro: function totp_sha1(p: *const OtpParams): i64
contract totp_sha1
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1280
	stack_net 0
end

// hydro: function totp_sha256(p: *const OtpParams): i64
contract totp_sha256
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1408
	stack_net 0
end

// hydro: function totp_sha512(p: *const OtpParams): i64
contract totp_sha512
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 2048
	stack_net 0
end

contract _udivmod64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

contract _truncate_otp
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _sha1_compress
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 480
	stack_net 0
end

contract _sha1_hash
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 704
	stack_net 0
end

// ============================================================================
// Read-Only Constants Region (SHA-1 IV & Round Constants, Powers of 10)
// ============================================================================

region rodata, align=16

_sha1_iv:
	dword 0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0
	assert $ - _sha1_iv == 20

_sha1_k:
	dword 0x5A827999, 0x6ED9EBA1, 0x8F1BBCDC, 0xCA62C1D6
	assert $ - _sha1_k == 16

_pow10:
	qword 1000000, 10000000, 100000000
	assert $ - _pow10 == 24

end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// _udivmod64(num: u64, den: u64) -> (ret0=quotient, ret1=remainder)
// Portable restoring binary long division (den > 0).
align 16
_udivmod64:
	do
		let num_in @ abi.arg0, den_in @ abi.arg1
		let q @ abi.s0, r @ abi.s1, num @ abi.arg2, den @ abi.arg3
		let cnt @ abi.t0, bit @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.s0, abi.s1, align 16
			num = num_in
			den = den_in
			q = 0
			r = 0
			cnt = 64
			repeat
				cnt -= 1
				r <<= 1
				bit = num
				bit >>= 63
				r |= bit
				num <<= 1
				q <<= 1
				if r >=u den then
					r -= den
					q |= 1
				end
			until cnt == 0
			r0 = q
			r1 = r
		end
		ret
	end

// _truncate_otp(digest: *const u8, hlen: usize, digits: u32) -> i64
// RFC 4226 Section 5.3 dynamic truncation.
align 16
_truncate_otp:
	do
		let dig_in @ abi.arg0, hlen_in @ abi.arg1, digits_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let off @ abi.s0, code @ abi.s1
		let tbl @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, align 16
			t0 = hlen_in
			t0 -= 1
			off = mem8[dig_in + t0]
			off &= 0x0f

			t0 = dig_in
			t0 += off
			code = mem8[t0]
			code &= 0x7f
			code <<= 24
			t1 = mem8[t0 + 1]
			t1 <<= 16
			code |= t1
			t1 = mem8[t0 + 2]
			t1 <<= 8
			code |= t1
			t1 = mem8[t0 + 3]
			code |= t1

			addr.near @tbl, _pow10
			t0 = digits_in
			t0 <<= 32
			t0 >>= 32
			t0 -= 6
			a1 = mem64[tbl + t0 * 8]
			a0 = code
			invoke _udivmod64
			r0 = r1
		end
		ret
	end

// _sha1_compress(state5: *u32, block64: *const u8)
align 16
_sha1_compress:
	do
		let st_in @ abi.arg0, blk_in @ abi.arg1
		let a @ abi.s0, b @ abi.s1, c @ abi.s2, d @ abi.s3, e @ abi.s4
		let w_p @ abi.arg0, idx @ abi.arg1, f @ abi.arg2, k_v @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(w: u32[80], st_s: u64, k_p: u64), align 16
			mem64[stack + frame.st_s] = st_in
			k_v = blk_in
			addr.near @t0, _sha1_k
			mem64[stack + frame.k_p] = t0
			addr_stack @w_p, frame.w

			// Load w[0..15] big-endian u32
			idx = 0
			while idx <u 16 do
				f = idx
				f <<= 2
				f += k_v
				t0 = mem8[f]
				t0 <<= 24
				t1 = mem8[f + 1]
				t1 <<= 16
				t0 |= t1
				t1 = mem8[f + 2]
				t1 <<= 8
				t0 |= t1
				t1 = mem8[f + 3]
				t0 |= t1
				mem32[w_p + idx * 4] = t0
				idx += 1
			end

			// Expand w[16..79]
			idx = 16
			while idx <u 80 do
				f = idx
				f -= 3
				t0 = mem32[w_p + f * 4]
				f = idx
				f -= 8
				t1 = mem32[w_p + f * 4]
				t0 ^= t1
				f = idx
				f -= 14
				t1 = mem32[w_p + f * 4]
				t0 ^= t1
				f = idx
				f -= 16
				t1 = mem32[w_p + f * 4]
				t0 ^= t1
				// rotl32(t0, 1)
				t0 <<= 32
				t0 >>= 32
				t1 = t0
				t0 <<= 1
				t1 >>= 31
				t0 |= t1
				mem32[w_p + idx * 4] = t0
				idx += 1
			end

			// Load state a..e
			t0 = mem64[stack + frame.st_s]
			a = mem32[t0]
			b = mem32[t0 + 4]
			c = mem32[t0 + 8]
			d = mem32[t0 + 12]
			e = mem32[t0 + 16]

			// 80 rounds
			idx = 0
			while idx <u 80 do
				k_v = mem64[stack + frame.k_p]
				if idx <u 20 then
					// f = (b & c) | ((~b) & d)
					f = b
					f &= c
					t0 = b
					t0 = ~t0
					t0 &= d
					f |= t0
					k_v = mem32[k_v]
				else
					if idx <u 40 then
						f = b
						f ^= c
						f ^= d
						k_v = mem32[k_v + 4]
					else
						if idx <u 60 then
							// f = (b & c) | (b & d) | (c & d)
							f = b
							f &= c
							t0 = b
							t0 &= d
							f |= t0
							t0 = c
							t0 &= d
							f |= t0
							k_v = mem32[k_v + 8]
						else
							f = b
							f ^= c
							f ^= d
							k_v = mem32[k_v + 12]
						end
					end
				end

				// temp = rotl32(a, 5) + f + e + k + w[idx]
				t0 = a
				t0 <<= 32
				t0 >>= 32
				t1 = t0
				t0 <<= 5
				t1 >>= 27
				t0 |= t1
				t0 += f
				t0 += e
				t0 += k_v
				t1 = mem32[w_p + idx * 4]
				t0 += t1
				t0 <<= 32
				t0 >>= 32

				// e = d; d = c; c = rotl32(b, 30); b = a; a = temp
				e = d
				d = c
				c = b
				c <<= 32
				c >>= 32
				t1 = c
				c <<= 30
				t1 >>= 2
				c |= t1
				c <<= 32
				c >>= 32
				b = a
				a = t0

				idx += 1
			end

			// Add back into state
			t0 = mem64[stack + frame.st_s]
			t1 = mem32[t0]
			t1 += a
			mem32[t0] = t1
			t1 = mem32[t0 + 4]
			t1 += b
			mem32[t0 + 4] = t1
			t1 = mem32[t0 + 8]
			t1 += c
			mem32[t0 + 8] = t1
			t1 = mem32[t0 + 12]
			t1 += d
			mem32[t0 + 12] = t1
			t1 = mem32[t0 + 16]
			t1 += e
			mem32[t0 + 16] = t1
		end
		ret
	end

// _sha1_hash(data: *const u8, len: usize, out20: *u8)
align 16
_sha1_hash:
	do
		let data_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1
		let data_p @ abi.s0, rem @ abi.s1, out_p @ abi.s2, total @ abi.s3, idx @ abi.s4
		let p0 @ abi.arg2, p1 @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st: u32[5], blk: u8[64]), align 16
			data_p = data_in
			rem = len_in
			out_p = out_in
			total = len_in

			// Init state from _sha1_iv
			addr.near @p0, _sha1_iv
			addr_stack @p1, frame.st
			idx = 0
			while idx <u 5 do
				t0 = mem32[p0 + idx * 4]
				mem32[p1 + idx * 4] = t0
				idx += 1
			end

			// Full 64-byte blocks
			while rem >=u 64 do
				addr_stack @a0, frame.st
				a1 = data_p
				invoke _sha1_compress
				data_p += 64
				rem -= 64
			end

			// Pad final block(s)
			addr_stack @p0, frame.blk
			idx = 0
			while idx <u rem do
				t0 = mem8[data_p + idx]
				mem8[p0 + idx] = t0
				idx += 1
			end
			t0 = 0x80
			mem8[p0 + idx] = t0
			idx += 1

			if idx >u 56 then
				t0 = 0
				while idx <u 64 do
					mem8[p0 + idx] = t0
					idx += 1
				end
				addr_stack @a0, frame.st
				addr_stack @a1, frame.blk
				invoke _sha1_compress
				addr_stack @p0, frame.blk
				idx = 0
			end

			t0 = 0
			while idx <u 56 do
				mem8[p0 + idx] = t0
				idx += 1
			end

			// Write 64-bit big-endian bit length at blk[56..63]
			t0 = total
			t0 <<= 3
			idx = 8
			repeat
				idx -= 1
				t1 = 56
				t1 += idx
				mem8[p0 + t1] = t0
				t0 >>= 8
			until idx == 0

			addr_stack @a0, frame.st
			addr_stack @a1, frame.blk
			invoke _sha1_compress

			// Serialize state[0..4] big-endian to out_p
			addr_stack @p0, frame.st
			idx = 0
			while idx <u 5 do
				t0 = mem32[p0 + idx * 4]
				p1 = idx
				p1 <<= 2
				p1 += out_p
				t1 = t0
				t1 >>= 24
				mem8[p1] = t1
				t1 = t0
				t1 >>= 16
				mem8[p1 + 1] = t1
				t1 = t0
				t1 >>= 8
				mem8[p1 + 2] = t1
				mem8[p1 + 3] = t0
				idx += 1
			end
		end
		ret
	end

// hotp_sha1(p: *const OtpParams): i64
align 16
hotp_sha1:
	do
		let p_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let params @ abi.s0, digits_v @ abi.s1
		let p0 @ abi.arg2, p1 @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1

		if p_in == 0 then
			res = -1
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, locals(kblk: u8[64], inner_msg: u8[72], outer_msg: u8[84], digest: u8[20]), align 16
			params = p_in

			// Validate key & digits
			t0 = mem64[params + OtpParams.key]
			t1 = mem64[params + OtpParams.key_len]
			if t0 == 0 then
				if t1 ~= 0 then
					res = -1
					goto .fail
				end
			end
			digits_v = mem32[params + OtpParams.digits]
			if digits_v <u 6 then
				res = -1
				goto .fail
			end
			if digits_v >u 8 then
				res = -1
				goto .fail
			end

			// Zero kblk[64]
			addr_stack @p0, frame.kblk
			t0 = 0
			t1 = 0
			while t0 <u 64 do
				mem64[p0 + t0] = t1
				t0 += 8
			end

			// Prepare HMAC-SHA1 key block
			t1 = mem64[params + OtpParams.key_len]
			if t1 >u 64 then
				a0 = mem64[params + OtpParams.key]
				a1 = t1
				addr_stack @a2, frame.kblk
				invoke _sha1_hash
			else
				p1 = mem64[params + OtpParams.key]
				addr_stack @p0, frame.kblk
				t0 = 0
				while t0 <u t1 do
					a0 = mem8[p1 + t0]
					mem8[p0 + t0] = a0
					t0 += 1
				end
			end

			// inner_msg[0..63] = kblk ^ 0x36
			addr_stack @p0, frame.kblk
			addr_stack @p1, frame.inner_msg
			t0 = 0
			while t0 <u 64 do
				t1 = mem8[p0 + t0]
				a0 = 0x36
				t1 ^= a0
				mem8[p1 + t0] = t1
				t0 += 1
			end

			// inner_msg[64..71] = BE64(counter_or_time)
			t0 = mem64[params + OtpParams.counter_or_time]
			t1 = 8
			repeat
				t1 -= 1
				a0 = 64
				a0 += t1
				mem8[p1 + a0] = t0
				t0 >>= 8
			until t1 == 0

			// outer_msg[0..63] = kblk ^ 0x5c
			addr_stack @p0, frame.kblk
			addr_stack @p1, frame.outer_msg
			t0 = 0
			while t0 <u 64 do
				t1 = mem8[p0 + t0]
				a0 = 0x5c
				t1 ^= a0
				mem8[p1 + t0] = t1
				t0 += 1
			end

			// inner hash -> outer_msg[64..83]
			addr_stack @a0, frame.inner_msg
			a1 = 72
			addr_stack @a2, frame.outer_msg
			a2 += 64
			invoke _sha1_hash

			// outer hash -> digest[0..19]
			addr_stack @a0, frame.outer_msg
			a1 = 84
			addr_stack @a2, frame.digest
			invoke _sha1_hash

			// Dynamic truncation
			addr_stack @a0, frame.digest
			a1 = 20
			a2 = digits_v
			invoke _truncate_otp

			// Zero sensitive key block
			addr_stack @p0, frame.kblk
			t0 = 0
			t1 = 0
			while t0 <u 64 do
				mem64[p0 + t0] = t1
				t0 += 8
			end
		.fail:
		end
		ret
	end

// hotp_sha256(p: *const OtpParams): i64
align 16
hotp_sha256:
	do
		let p_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let params @ abi.s0, digits_v @ abi.s1
		let p0 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1

		if p_in == 0 then
			res = -1
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, locals(hp: sha256.HmacParams, ctr8: u8[8], digest: u8[32]), align 16
			params = p_in

			t0 = mem64[params + OtpParams.key]
			t1 = mem64[params + OtpParams.key_len]
			if t0 == 0 then
				if t1 ~= 0 then
					res = -1
					goto .fail
				end
			end
			digits_v = mem32[params + OtpParams.digits]
			if digits_v <u 6 then
				res = -1
				goto .fail
			end
			if digits_v >u 8 then
				res = -1
				goto .fail
			end

			// Encode counter big-endian into frame.ctr8
			addr_stack @p0, frame.ctr8
			t0 = mem64[params + OtpParams.counter_or_time]
			t1 = 8
			repeat
				t1 -= 1
				mem8[p0 + t1] = t0
				t0 >>= 8
			until t1 == 0

			// Call sha256.hmac
			addr_stack @a0, frame.hp
			t0 = mem64[params + OtpParams.key]
			mem64[a0 + sha256.HmacParams.key] = t0
			t0 = mem64[params + OtpParams.key_len]
			mem64[a0 + sha256.HmacParams.key_len] = t0
			addr_stack @t0, frame.ctr8
			mem64[a0 + sha256.HmacParams.msg] = t0
			t0 = 8
			mem64[a0 + sha256.HmacParams.msg_len] = t0
			addr_stack @t0, frame.digest
			mem64[a0 + sha256.HmacParams.out] = t0
			invoke sha256.hmac

			// Dynamic truncation
			addr_stack @a0, frame.digest
			a1 = 32
			a2 = digits_v
			invoke _truncate_otp
		.fail:
		end
		ret
	end

// hotp_sha512(p: *const OtpParams): i64
align 16
hotp_sha512:
	do
		let p_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let params @ abi.s0, digits_v @ abi.s1
		let p0 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1

		if p_in == 0 then
			res = -1
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, locals(hp: sha512.HmacParams, ctr8: u8[8], digest: u8[64]), align 16
			params = p_in

			t0 = mem64[params + OtpParams.key]
			t1 = mem64[params + OtpParams.key_len]
			if t0 == 0 then
				if t1 ~= 0 then
					res = -1
					goto .fail
				end
			end
			digits_v = mem32[params + OtpParams.digits]
			if digits_v <u 6 then
				res = -1
				goto .fail
			end
			if digits_v >u 8 then
				res = -1
				goto .fail
			end

			// Encode counter big-endian into frame.ctr8
			addr_stack @p0, frame.ctr8
			t0 = mem64[params + OtpParams.counter_or_time]
			t1 = 8
			repeat
				t1 -= 1
				mem8[p0 + t1] = t0
				t0 >>= 8
			until t1 == 0

			// Call sha512.hmac
			addr_stack @a0, frame.hp
			t0 = mem64[params + OtpParams.key]
			mem64[a0 + sha512.HmacParams.key] = t0
			t0 = mem64[params + OtpParams.key_len]
			mem64[a0 + sha512.HmacParams.key_len] = t0
			addr_stack @t0, frame.ctr8
			mem64[a0 + sha512.HmacParams.msg] = t0
			t0 = 8
			mem64[a0 + sha512.HmacParams.msg_len] = t0
			addr_stack @t0, frame.digest
			mem64[a0 + sha512.HmacParams.out] = t0
			invoke sha512.hmac

			// Dynamic truncation
			addr_stack @a0, frame.digest
			a1 = 64
			a2 = digits_v
			invoke _truncate_otp
		.fail:
		end
		ret
	end

// totp_sha1(p: *const OtpParams): i64
align 16
totp_sha1:
	do
		let p_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1
		let res @ abi.ret0
		let params @ abi.s0
		let t0 @ abi.t0, t1 @ abi.t1

		if p_in == 0 then
			res = -1
			ret
		end

		frame save abi.lr, abi.s0, locals(hp: OtpParams), align 16
			params = p_in
			t0 = mem32[params + OtpParams.period]
			if t0 == 0 then
				res = -1
				goto .fail
			end

			a0 = mem64[params + OtpParams.counter_or_time]
			a1 = t0
			invoke _udivmod64
			t1 = res

			addr_stack @a0, frame.hp
			t0 = mem64[params + OtpParams.key]
			mem64[a0 + OtpParams.key] = t0
			t0 = mem64[params + OtpParams.key_len]
			mem64[a0 + OtpParams.key_len] = t0
			mem64[a0 + OtpParams.counter_or_time] = t1
			t0 = mem32[params + OtpParams.period]
			mem32[a0 + OtpParams.period] = t0
			t0 = mem32[params + OtpParams.digits]
			mem32[a0 + OtpParams.digits] = t0
			invoke hotp_sha1
		.fail:
		end
		ret
	end

// totp_sha256(p: *const OtpParams): i64
align 16
totp_sha256:
	do
		let p_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1
		let res @ abi.ret0
		let params @ abi.s0
		let t0 @ abi.t0, t1 @ abi.t1

		if p_in == 0 then
			res = -1
			ret
		end

		frame save abi.lr, abi.s0, locals(hp: OtpParams), align 16
			params = p_in
			t0 = mem32[params + OtpParams.period]
			if t0 == 0 then
				res = -1
				goto .fail
			end

			a0 = mem64[params + OtpParams.counter_or_time]
			a1 = t0
			invoke _udivmod64
			t1 = res

			addr_stack @a0, frame.hp
			t0 = mem64[params + OtpParams.key]
			mem64[a0 + OtpParams.key] = t0
			t0 = mem64[params + OtpParams.key_len]
			mem64[a0 + OtpParams.key_len] = t0
			mem64[a0 + OtpParams.counter_or_time] = t1
			t0 = mem32[params + OtpParams.period]
			mem32[a0 + OtpParams.period] = t0
			t0 = mem32[params + OtpParams.digits]
			mem32[a0 + OtpParams.digits] = t0
			invoke hotp_sha256
		.fail:
		end
		ret
	end

// totp_sha512(p: *const OtpParams): i64
align 16
totp_sha512:
	do
		let p_in @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1
		let res @ abi.ret0
		let params @ abi.s0
		let t0 @ abi.t0, t1 @ abi.t1

		if p_in == 0 then
			res = -1
			ret
		end

		frame save abi.lr, abi.s0, locals(hp: OtpParams), align 16
			params = p_in
			t0 = mem32[params + OtpParams.period]
			if t0 == 0 then
				res = -1
				goto .fail
			end

			a0 = mem64[params + OtpParams.counter_or_time]
			a1 = t0
			invoke _udivmod64
			t1 = res

			addr_stack @a0, frame.hp
			t0 = mem64[params + OtpParams.key]
			mem64[a0 + OtpParams.key] = t0
			t0 = mem64[params + OtpParams.key_len]
			mem64[a0 + OtpParams.key_len] = t0
			mem64[a0 + OtpParams.counter_or_time] = t1
			t0 = mem32[params + OtpParams.period]
			mem32[a0 + OtpParams.period] = t0
			t0 = mem32[params + OtpParams.digits]
			mem32[a0 + OtpParams.digits] = t0
			invoke hotp_sha512
		.fail:
		end
		ret
	end

end
