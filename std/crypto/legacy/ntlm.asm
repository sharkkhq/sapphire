// WARNING: BROKEN / LEGACY CRYPTOGRAPHY — FOR COMPATIBILITY, FORENSICS & RESEARCH ONLY
// std/crypto/legacy/ntlm.asm — Layer 1: NTLM (MD4 over UTF-16LE) & LM (DES over "KGS!@#$%")
// Dependencies: std/crypto/legacy/md4.asm (caller must emit md4.text alongside ntlm.text).
// Zero OS, zero syscalls, zero heap allocation, 0 bytes emitted on import, --no-simd, pin-safe.
// Portable across sysv_x64, aapcs64, darwin_a64, win64_x64.

module_version 1, 0, 0

import "std/crypto/legacy/md4.asm" as md4

DIGEST_SIZE = 16

// ============================================================================
// Portable Scalar Contracts
// ============================================================================

contract _des_encrypt_lm
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function ntlm_hash(utf8_pw: *const u8, len: usize, out16: *u8)
contract ntlm_hash
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 544
	stack_net 0
end

// hydro: function lm_hash(pw: *const u8, len: usize, out16: *u8)
contract lm_hash
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// ============================================================================
// Portable Scalar Implementation (region text)
// ============================================================================
region text, align=16

align 16
_lm_magic:
	byte 0x4b, 0x47, 0x53, 0x21, 0x40, 0x23, 0x24, 0x25 // "KGS!@#$%"

	align 16
_bit8:
	byte 0x80, 0x40, 0x20, 0x10, 0x08, 0x04, 0x02, 0x01

	align 16
_mask28:
	dword 0x0fffffff

	align 16
_des_ip:
	byte 57, 49, 41, 33, 25, 17, 9, 1
	byte 59, 51, 43, 35, 27, 19, 11, 3
	byte 61, 53, 45, 37, 29, 21, 13, 5
	byte 63, 55, 47, 39, 31, 23, 15, 7
	byte 56, 48, 40, 32, 24, 16, 8, 0
	byte 58, 50, 42, 34, 26, 18, 10, 2
	byte 60, 52, 44, 36, 28, 20, 12, 4
	byte 62, 54, 46, 38, 30, 22, 14, 6

	align 16
_des_fp:
	byte 39, 7, 47, 15, 55, 23, 63, 31
	byte 38, 6, 46, 14, 54, 22, 62, 30
	byte 37, 5, 45, 13, 53, 21, 61, 29
	byte 36, 4, 44, 12, 52, 20, 60, 28
	byte 35, 3, 43, 11, 51, 19, 59, 27
	byte 34, 2, 42, 10, 50, 18, 58, 26
	byte 33, 1, 41, 9, 49, 17, 57, 25
	byte 32, 0, 40, 8, 48, 16, 56, 24

	align 16
_des_pc1:
	byte 56, 48, 40, 32, 24, 16, 8
	byte 0, 57, 49, 41, 33, 25, 17
	byte 9, 1, 58, 50, 42, 34, 26
	byte 18, 10, 2, 59, 51, 43, 35
	byte 62, 54, 46, 38, 30, 22, 14
	byte 6, 61, 53, 45, 37, 29, 21
	byte 13, 5, 60, 52, 44, 36, 28
	byte 20, 12, 4, 27, 19, 11, 3

	align 16
_des_pc2:
	byte 13, 16, 10, 23, 0, 4
	byte 2, 27, 14, 5, 20, 9
	byte 22, 18, 11, 3, 25, 7
	byte 15, 6, 26, 19, 12, 1
	byte 40, 51, 30, 36, 46, 54
	byte 29, 39, 50, 44, 32, 47
	byte 43, 48, 38, 55, 33, 52
	byte 45, 41, 49, 35, 28, 31

	align 16
_des_e:
	byte 31, 0, 1, 2, 3, 4
	byte 3, 4, 5, 6, 7, 8
	byte 7, 8, 9, 10, 11, 12
	byte 11, 12, 13, 14, 15, 16
	byte 15, 16, 17, 18, 19, 20
	byte 19, 20, 21, 22, 23, 24
	byte 23, 24, 25, 26, 27, 28
	byte 27, 28, 29, 30, 31, 0

	align 16
_des_p:
	byte 15, 6, 19, 20, 28, 11, 27, 16
	byte 0, 14, 22, 25, 4, 17, 30, 9
	byte 1, 7, 23, 13, 31, 26, 2, 8
	byte 18, 12, 29, 5, 21, 10, 3, 24

	align 16
_des_shifts:
	byte 1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1

	align 16
_des_sbox:
	// S1
	byte 14, 4, 13, 1, 2, 15, 11, 8, 3, 10, 6, 12, 5, 9, 0, 7
	byte 0, 15, 7, 4, 14, 2, 13, 1, 10, 6, 12, 11, 9, 5, 3, 8
	byte 4, 1, 14, 8, 13, 6, 2, 11, 15, 12, 9, 7, 3, 10, 5, 0
	byte 15, 12, 8, 2, 4, 9, 1, 7, 5, 11, 3, 14, 10, 0, 6, 13
	// S2
	byte 15, 1, 8, 14, 6, 11, 3, 4, 9, 7, 2, 13, 12, 0, 5, 10
	byte 3, 13, 4, 7, 15, 2, 8, 14, 12, 0, 1, 10, 6, 9, 11, 5
	byte 0, 14, 7, 11, 10, 4, 13, 1, 5, 8, 12, 6, 9, 3, 2, 15
	byte 13, 8, 10, 1, 3, 15, 4, 2, 11, 6, 7, 12, 0, 5, 14, 9
	// S3
	byte 10, 0, 9, 14, 6, 3, 15, 5, 1, 13, 12, 7, 11, 4, 2, 8
	byte 13, 7, 0, 9, 3, 4, 6, 10, 2, 8, 5, 14, 12, 11, 15, 1
	byte 13, 6, 4, 9, 8, 15, 3, 0, 11, 1, 2, 12, 5, 10, 14, 7
	byte 1, 10, 13, 0, 6, 9, 8, 7, 4, 15, 14, 3, 11, 5, 2, 12
	// S4
	byte 7, 13, 14, 3, 0, 6, 9, 10, 1, 2, 8, 5, 11, 12, 4, 15
	byte 13, 8, 11, 5, 6, 15, 0, 3, 4, 7, 2, 12, 1, 10, 14, 9
	byte 10, 6, 9, 0, 12, 11, 7, 13, 15, 1, 3, 14, 5, 2, 8, 4
	byte 3, 15, 0, 6, 10, 1, 13, 8, 9, 4, 5, 11, 12, 7, 2, 14
	// S5
	byte 2, 12, 4, 1, 7, 10, 11, 6, 8, 5, 3, 15, 13, 0, 14, 9
	byte 14, 11, 2, 12, 4, 7, 13, 1, 5, 0, 15, 10, 3, 9, 8, 6
	byte 4, 2, 1, 11, 10, 13, 7, 8, 15, 9, 12, 5, 6, 3, 0, 14
	byte 11, 8, 12, 7, 1, 14, 2, 13, 6, 15, 0, 9, 10, 4, 5, 3
	// S6
	byte 12, 1, 10, 15, 9, 2, 6, 8, 0, 13, 3, 4, 14, 7, 5, 11
	byte 10, 15, 4, 2, 7, 12, 9, 5, 6, 1, 13, 14, 0, 11, 3, 8
	byte 9, 14, 15, 5, 2, 8, 12, 3, 7, 0, 4, 10, 1, 13, 11, 6
	byte 4, 3, 2, 12, 9, 5, 15, 10, 11, 14, 1, 7, 6, 0, 8, 13
	// S7
	byte 4, 11, 2, 14, 15, 0, 8, 13, 3, 12, 9, 7, 5, 10, 6, 1
	byte 13, 0, 11, 7, 4, 9, 1, 10, 14, 3, 5, 12, 2, 15, 8, 6
	byte 1, 4, 11, 13, 12, 3, 7, 14, 10, 15, 6, 8, 0, 5, 9, 2
	byte 6, 11, 13, 8, 1, 4, 10, 7, 9, 5, 0, 15, 14, 2, 3, 12
	// S8
	byte 13, 2, 8, 4, 6, 15, 11, 1, 10, 9, 3, 14, 5, 0, 12, 7
	byte 1, 15, 13, 8, 10, 3, 7, 4, 12, 5, 6, 11, 0, 14, 9, 2
	byte 7, 11, 4, 1, 9, 12, 14, 2, 0, 6, 10, 13, 15, 3, 5, 8
	byte 2, 1, 14, 7, 4, 10, 8, 13, 15, 12, 9, 0, 3, 5, 6, 11

	// _des_encrypt_lm(arg0=const u8* key7, arg1=u8* out8)
	// Expands 7-byte (56-bit) key to 8-byte DES key and encrypts "KGS!@#$%" -> out8.
	align 16
_des_encrypt_lm:
	do
		let k7_in @ abi.arg0, out_in @ abi.arg1
		let tbl_p @ abi.arg0, buf_p @ abi.arg1, idx @ abi.arg2, bit_p @ abi.arg3
		let tmp0 @ abi.t0, tmp1 @ abi.t1
		let lv @ abi.s0, rv @ abi.s1, cv @ abi.s2, dv @ abi.s3, rnd @ abi.s4

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(key8: u8[8], scratch: u8[8], out_p: u64, er_s: u64, sk_s: u64), align 16
			mem64[stack + frame.out_p] = out_in

			// Expand 7-byte key into 8-byte DES key (bit 0 parity ignored by PC1)
			addr_stack @buf_p, frame.key8
			tmp0 = mem8[k7_in + 0]
			tmp0 &= 0xfe
			mem8[buf_p + 0] = tmp0

			tmp0 = mem8[k7_in + 0]
			tmp0 <<= 7
			tmp1 = mem8[k7_in + 1]
			tmp1 >>= 1
			tmp0 |= tmp1
			tmp0 &= 0xfe
			mem8[buf_p + 1] = tmp0

			tmp0 = mem8[k7_in + 1]
			tmp0 <<= 6
			tmp1 = mem8[k7_in + 2]
			tmp1 >>= 2
			tmp0 |= tmp1
			tmp0 &= 0xfe
			mem8[buf_p + 2] = tmp0

			tmp0 = mem8[k7_in + 2]
			tmp0 <<= 5
			tmp1 = mem8[k7_in + 3]
			tmp1 >>= 3
			tmp0 |= tmp1
			tmp0 &= 0xfe
			mem8[buf_p + 3] = tmp0

			tmp0 = mem8[k7_in + 3]
			tmp0 <<= 4
			tmp1 = mem8[k7_in + 4]
			tmp1 >>= 4
			tmp0 |= tmp1
			tmp0 &= 0xfe
			mem8[buf_p + 4] = tmp0

			tmp0 = mem8[k7_in + 4]
			tmp0 <<= 3
			tmp1 = mem8[k7_in + 5]
			tmp1 >>= 5
			tmp0 |= tmp1
			tmp0 &= 0xfe
			mem8[buf_p + 5] = tmp0

			tmp0 = mem8[k7_in + 5]
			tmp0 <<= 2
			tmp1 = mem8[k7_in + 6]
			tmp1 >>= 6
			tmp0 |= tmp1
			tmp0 &= 0xfe
			mem8[buf_p + 6] = tmp0

			tmp0 = mem8[k7_in + 6]
			tmp0 <<= 1
			tmp0 &= 0xfe
			mem8[buf_p + 7] = tmp0

			addr.near @bit_p, _bit8

			// PC1: key8 -> 28-bit C (cv) and 28-bit D (dv)
			addr.near @tbl_p, _des_pc1
			addr_stack @buf_p, frame.key8
			cv = 0
			idx = 0
			while idx <u 28 do
				tmp0 = mem8[tbl_p + idx]
				tmp1 = tmp0
				tmp1 >>= 3
				tmp1 = mem8[buf_p + tmp1]
				tmp0 &= 7
				tmp0 = mem8[bit_p + tmp0]
				tmp1 &= tmp0
				cv <<= 1
				if tmp1 ~= 0 then
					cv |= 1
				end
				idx += 1
			end

			dv = 0
			while idx <u 56 do
				tmp0 = mem8[tbl_p + idx]
				tmp1 = tmp0
				tmp1 >>= 3
				tmp1 = mem8[buf_p + tmp1]
				tmp0 &= 7
				tmp0 = mem8[bit_p + tmp0]
				tmp1 &= tmp0
				dv <<= 1
				if tmp1 ~= 0 then
					dv |= 1
				end
				idx += 1
			end

			// IP: _lm_magic ("KGS!@#$%") -> 32-bit L (lv) and 32-bit R (rv)
			addr.near @tbl_p, _des_ip
			addr.near @buf_p, _lm_magic
			lv = 0
			idx = 0
			while idx <u 32 do
				tmp0 = mem8[tbl_p + idx]
				tmp1 = tmp0
				tmp1 >>= 3
				tmp1 = mem8[buf_p + tmp1]
				tmp0 &= 7
				tmp0 = mem8[bit_p + tmp0]
				tmp1 &= tmp0
				lv <<= 1
				if tmp1 ~= 0 then
					lv |= 1
				end
				idx += 1
			end

			rv = 0
			while idx <u 64 do
				tmp0 = mem8[tbl_p + idx]
				tmp1 = tmp0
				tmp1 >>= 3
				tmp1 = mem8[buf_p + tmp1]
				tmp0 &= 7
				tmp0 = mem8[bit_p + tmp0]
				tmp1 &= tmp0
				rv <<= 1
				if tmp1 ~= 0 then
					rv |= 1
				end
				idx += 1
			end

			// 16 Feistel rounds
			rnd = 0
			while rnd <u 16 do
				// Left-rotate 28-bit C and D by _des_shifts[rnd] (1 or 2)
				addr.near @tbl_p, _des_shifts
				tmp0 = mem8[tbl_p + rnd]
				addr.near @tbl_p, _mask28
				tmp1 = mem32[tbl_p + 0]
				if tmp0 == 1 then
					idx = cv
					idx >>= 27
					cv <<= 1
					cv |= idx
					cv &= tmp1

					idx = dv
					idx >>= 27
					dv <<= 1
					dv |= idx
					dv &= tmp1
				else
					idx = cv
					idx >>= 26
					cv <<= 2
					cv |= idx
					cv &= tmp1

					idx = dv
					idx >>= 26
					dv <<= 2
					dv |= idx
					dv &= tmp1
				end

				// Pack (C << 36) | (D << 8) big-endian into scratch[0..7] for PC2
				tmp0 = cv
				tmp0 <<= 36
				tmp1 = dv
				tmp1 <<= 8
				tmp0 |= tmp1
				tmp0 = bswap64(tmp0)
				addr_stack @buf_p, frame.scratch
				mem64[buf_p + 0] = tmp0

				// PC2: 56-bit CD -> 48-bit subkey sk
				addr.near @tbl_p, _des_pc2
				tmp0 = 0
				mem64[stack + frame.sk_s] = tmp0
				idx = 0
				while idx <u 48 do
					tmp0 = mem8[tbl_p + idx]
					tmp1 = tmp0
					tmp1 >>= 3
					tmp1 = mem8[buf_p + tmp1]
					tmp0 &= 7
					tmp0 = mem8[bit_p + tmp0]
					tmp1 &= tmp0
					tmp0 = mem64[stack + frame.sk_s]
					tmp0 <<= 1
					if tmp1 ~= 0 then
						tmp0 |= 1
					end
					mem64[stack + frame.sk_s] = tmp0
					idx += 1
				end

				// E expansion: 32-bit R -> 48-bit er
				tmp0 = bswap32(rv)
				mem32[buf_p + 0] = tmp0
				addr.near @tbl_p, _des_e
				tmp0 = 0
				mem64[stack + frame.er_s] = tmp0
				idx = 0
				while idx <u 48 do
					tmp0 = mem8[tbl_p + idx]
					tmp1 = tmp0
					tmp1 >>= 3
					tmp1 = mem8[buf_p + tmp1]
					tmp0 &= 7
					tmp0 = mem8[bit_p + tmp0]
					tmp1 &= tmp0
					tmp0 = mem64[stack + frame.er_s]
					tmp0 <<= 1
					if tmp1 ~= 0 then
						tmp0 |= 1
					end
					mem64[stack + frame.er_s] = tmp0
					idx += 1
				end

				// er = (E(R) ^ sk) << 16 so bit 47 sits at bit 63
				tmp0 = mem64[stack + frame.er_s]
				tmp1 = mem64[stack + frame.sk_s]
				tmp0 ~= tmp1
				tmp0 <<= 16
				mem64[stack + frame.er_s] = tmp0

				// S-boxes S1..S8 -> 32-bit sout in sk_s
				addr.near @tbl_p, _des_sbox
				tmp0 = 0
				mem64[stack + frame.sk_s] = tmp0
				idx = 0
				while idx <u 8 do
					tmp0 = mem64[stack + frame.er_s]
					tmp1 = tmp0
					tmp1 >>= 58
					tmp0 <<= 6
					mem64[stack + frame.er_s] = tmp0

					// row = ((chunk >> 4) & 2) | (chunk & 1), col = (chunk >> 1) & 15
					tmp0 = tmp1
					tmp0 >>= 4
					tmp0 &= 2
					buf_p = tmp1
					buf_p &= 1
					tmp0 |= buf_p
					tmp0 <<= 4

					buf_p = tmp1
					buf_p >>= 1
					buf_p &= 15
					tmp0 |= buf_p

					buf_p = idx
					buf_p <<= 6
					tmp0 |= buf_p

					tmp1 = mem8[tbl_p + tmp0]
					tmp0 = mem64[stack + frame.sk_s]
					tmp0 <<= 4
					tmp0 |= tmp1
					mem64[stack + frame.sk_s] = tmp0
					idx += 1
				end

				// P permutation: 32-bit sout -> 32-bit pout in er_s
				addr_stack @buf_p, frame.scratch
				tmp0 = mem64[stack + frame.sk_s]
				tmp0 = bswap32(tmp0)
				mem32[buf_p + 0] = tmp0
				addr.near @tbl_p, _des_p
				tmp0 = 0
				mem64[stack + frame.er_s] = tmp0
				idx = 0
				while idx <u 32 do
					tmp0 = mem8[tbl_p + idx]
					tmp1 = tmp0
					tmp1 >>= 3
					tmp1 = mem8[buf_p + tmp1]
					tmp0 &= 7
					tmp0 = mem8[bit_p + tmp0]
					tmp1 &= tmp0
					tmp0 = mem64[stack + frame.er_s]
					tmp0 <<= 1
					if tmp1 ~= 0 then
						tmp0 |= 1
					end
					mem64[stack + frame.er_s] = tmp0
					idx += 1
				end

				// Feistel swap: new_R = L ^ P(S(E(R) ^ sk)), new_L = R
				tmp0 = mem64[stack + frame.er_s]
				tmp0 ~= lv
				lv = rv
				rv = tmp0
				rnd += 1
			end

			// Final swap R16 || L16 -> scratch[0..7], then FP -> out8
			addr_stack @buf_p, frame.scratch
			tmp0 = bswap32(rv)
			mem32[buf_p + 0] = tmp0
			tmp0 = bswap32(lv)
			mem32[buf_p + 4] = tmp0

			addr.near @tbl_p, _des_fp
			cv = 0
			idx = 0
			while idx <u 64 do
				tmp0 = mem8[tbl_p + idx]
				tmp1 = tmp0
				tmp1 >>= 3
				tmp1 = mem8[buf_p + tmp1]
				tmp0 &= 7
				tmp0 = mem8[bit_p + tmp0]
				tmp1 &= tmp0
				cv <<= 1
				if tmp1 ~= 0 then
					cv |= 1
				end
				idx += 1
			end

			cv = bswap64(cv)
			tmp0 = mem64[stack + frame.out_p]
			mem64[tmp0 + 0] = cv
		end
		ret
	end

// ntlm_hash(arg0=const u8* utf8_pw, arg1=usize len, arg2=u8[16]* out16)
// Converts UTF-8 password to UTF-16LE and hashes with MD4.
align 16
ntlm_hash: // advise:ignore prefix-stutter
	do
		let pw_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, ubp @ abi.arg3
		let tmp0 @ abi.t0, tmp1 @ abi.t1
		let src @ abi.s0, slen @ abi.s1, idx @ abi.s2, ulen @ abi.s3, outp @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: md4.Md4Ctx, u16buf: u8[64]), align 16
			src = pw_in
			slen = len_in
			outp = out_in

			addr_stack @a0, frame.ctx
			invoke md4.init

			idx = 0
			ulen = 0
			while idx <u slen do
				// Flush buffer before writing up to 4 bytes
				if ulen >=u 60 then
					addr_stack @a0, frame.ctx
					addr_stack @a1, frame.u16buf
					a2 = ulen
					invoke md4.update
					ulen = 0
				end

				addr_stack @ubp, frame.u16buf
				tmp0 = mem8[src + idx]
				if tmp0 <u 0x80 then
					// 1-byte ASCII -> UTF-16LE
					mem8[ubp + ulen] = tmp0
					ulen += 1
					tmp1 = 0
					mem8[ubp + ulen] = tmp1
					ulen += 1
					idx += 1
				else
					tmp1 = tmp0
					tmp1 &= 0xe0
					a0 = idx
					a0 += 1
					if tmp1 == 0xc0 then
						if a0 <u slen then
							// 2-byte UTF-8 -> BMP UTF-16LE
							tmp0 &= 0x1f
							tmp0 <<= 6
							tmp1 = mem8[src + a0]
							tmp1 &= 0x3f
							tmp0 |= tmp1
							tmp1 = tmp0
							tmp1 &= 0xff
							mem8[ubp + ulen] = tmp1
							ulen += 1
							tmp0 >>= 8
							mem8[ubp + ulen] = tmp0
							ulen += 1
							idx += 2
						else
							mem8[ubp + ulen] = tmp0
							ulen += 1
							tmp1 = 0
							mem8[ubp + ulen] = tmp1
							ulen += 1
							idx += 1
						end
					else
						tmp1 = tmp0
						tmp1 &= 0xf0
						a1 = idx
						a1 += 2
						if tmp1 == 0xe0 then
							if a1 <u slen then
								// 3-byte UTF-8 -> BMP UTF-16LE
								tmp0 &= 0x0f
								tmp0 <<= 12
								tmp1 = mem8[src + a0]
								tmp1 &= 0x3f
								tmp1 <<= 6
								tmp0 |= tmp1
								tmp1 = mem8[src + a1]
								tmp1 &= 0x3f
								tmp0 |= tmp1
								tmp1 = tmp0
								tmp1 &= 0xff
								mem8[ubp + ulen] = tmp1
								ulen += 1
								tmp0 >>= 8
								mem8[ubp + ulen] = tmp0
								ulen += 1
								idx += 3
							else
								mem8[ubp + ulen] = tmp0
								ulen += 1
								tmp1 = 0
								mem8[ubp + ulen] = tmp1
								ulen += 1
								idx += 1
							end
						else
							tmp1 = tmp0
							tmp1 &= 0xf8
							a2 = idx
							a2 += 3
							if tmp1 == 0xf0 then
								if a2 <u slen then
									// 4-byte UTF-8 -> UTF-16LE surrogate pair
									tmp0 &= 0x07
									tmp0 <<= 18
									tmp1 = mem8[src + a0]
									tmp1 &= 0x3f
									tmp1 <<= 12
									tmp0 |= tmp1
									tmp1 = mem8[src + a1]
									tmp1 &= 0x3f
									tmp1 <<= 6
									tmp0 |= tmp1
									tmp1 = mem8[src + a2]
									tmp1 &= 0x3f
									tmp0 |= tmp1
									tmp1 = 1
									tmp1 <<= 16
									tmp0 -= tmp1

									// High surrogate: 0xd800 | (cp >> 10)
									tmp1 = tmp0
									tmp1 >>= 10
									a0 = 0xd8
									a0 <<= 8
									tmp1 |= a0
									a0 = tmp1
									a0 &= 0xff
									mem8[ubp + ulen] = a0
									ulen += 1
									tmp1 >>= 8
									mem8[ubp + ulen] = tmp1
									ulen += 1

									// Low surrogate: 0xdc00 | (cp & 0x3ff)
									tmp1 = tmp0
									tmp1 &= 0x3ff
									a0 = 0xdc
									a0 <<= 8
									tmp1 |= a0
									a0 = tmp1
									a0 &= 0xff
									mem8[ubp + ulen] = a0
									ulen += 1
									tmp1 >>= 8
									mem8[ubp + ulen] = tmp1
									ulen += 1
									idx += 4
								else
									mem8[ubp + ulen] = tmp0
									ulen += 1
									tmp1 = 0
									mem8[ubp + ulen] = tmp1
									ulen += 1
									idx += 1
								end
							else
								mem8[ubp + ulen] = tmp0
								ulen += 1
								tmp1 = 0
								mem8[ubp + ulen] = tmp1
								ulen += 1
								idx += 1
							end
						end
					end
				end
			end

			if ulen ~= 0 then
				addr_stack @a0, frame.ctx
				addr_stack @a1, frame.u16buf
				a2 = ulen
				invoke md4.update
			end

			addr_stack @a0, frame.ctx
			a1 = outp
			invoke md4.finish
		end
		ret
	end

// lm_hash(arg0=const u8* pw, arg1=usize len, arg2=u8[16]* out16)
// Uppercases up to 14 ASCII bytes, zero-pads to 14, DES-encrypts "KGS!@#$%" with each 7-byte half.
align 16
lm_hash:
	do
		let pw_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, p_ptr @ abi.arg3
		let tmp0 @ abi.t0, tmp1 @ abi.t1
		let src @ abi.s0, slen @ abi.s1, outp @ abi.s2, idx @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(p14: u8[16]), align 16
			src = pw_in
			slen = len_in
			outp = out_in
			if slen >u 14 then
				slen = 14
			end

			addr_stack @p_ptr, frame.p14
			tmp0 = 0
			mem64[p_ptr + 0] = tmp0
			mem64[p_ptr + 8] = tmp0

			idx = 0
			while idx <u slen do
				tmp0 = mem8[src + idx]
				if tmp0 >=u 0x61 then
					if tmp0 <=u 0x7a then
						tmp0 -= 32
					end
				end
				mem8[p_ptr + idx] = tmp0
				idx += 1
			end

			addr_stack @a0, frame.p14
			a1 = outp
			invoke _des_encrypt_lm

			addr_stack @a0, frame.p14
			a0 += 7
			a1 = outp
			a1 += 8
			invoke _des_encrypt_lm
		end
		ret
	end
end
