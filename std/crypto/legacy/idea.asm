// WARNING: BROKEN / LEGACY CRYPTOGRAPHY — FOR COMPATIBILITY, FORENSICS & RESEARCH ONLY
// std/crypto/legacy/idea.asm — Layer 1: Lai & Massey IDEA Block Cipher (128-bit key, 64-bit block)
// Exact mod 65537 multiplication (0 -> 65536) and extended Euclidean multiplicative inverse.
// Dependencies: none (freestanding, zero OS, zero heap, zero hidden mutable globals)
// Emits 0 bytes on import. Pin-safe, 6-ABI portable (`<= 4` register args).
// Regions: text

module_version 1, 0, 0

KEY_SIZE = 16
BLOCK_SIZE = 8
SUBKEY_COUNT = 52

struct IdeaKey, layout=c
	ek: u16[52]
	dk: u16[52]
end
assert IdeaKey.SIZE == 208
assert IdeaKey.ek == 0
assert IdeaKey.dk == 104

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function init(k: *IdeaKey, key16: *const u8)
contract init
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function encrypt_block(k: *const IdeaKey, in8: *const u8, out8: *u8)
contract encrypt_block
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function decrypt_block(k: *const IdeaKey, in8: *const u8, out8: *u8)
contract decrypt_block
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _mul_mod
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _mul_inv
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

contract _crypt
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// Multiply a and b modulo 65537 where 0 represents 65536.
_mul_mod:
	do
		let a @ abi.arg0, b @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		a &= 0xffff
		b &= 0xffff
		if a == 0 then
			movi @a, 65536
		end
		if b == 0 then
			movi @b, 65536
		end

		a *= b
		t0 = a
		t0 &= 0xffff
		t1 = a
		t1 >>= 16

		if t0 >=u t1 then
			t0 -= t1
			rv := t0
		else
			t0 -= t1
			movi @t1, 65537
			t0 += t1
			t0 &= 0xffff
			rv := t0
		end
		ret
	end

// Multiplicative inverse modulo 65537 via extended Euclidean algorithm (0 -> 0, 1 -> 1).
_mul_inv:
	do
		let in_x @ abi.arg0
		let rem0 @ abi.s0, rem1 @ abi.s1, s0_t @ abi.s2, s1_t @ abi.s3, quot @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, sh @ abi.arg2, dv @ abi.arg3
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
			rem1 = in_x
			rem1 &= 0xffff
			if rem1 <=u 1 then
				rv := rem1
			else
				movi @rem0, 65537
				s0_t = 0
				s1_t = 1
				while rem1 ~= 0 do
					// Unsigned shift-subtract division: quot = rem0 / rem1, t0 = rem0 % rem1
					quot = 0
					t0 = rem0
					dv = rem1
					sh = 0
					while dv <u t0 do
						t1 = dv
						t1 <<= 1
						if t1 >u t0 then
							break
						end
						dv = t1
						sh += 1
					end
					while sh >=s 0 do
						quot <<= 1
						if t0 >=u dv then
							t0 -= dv
							quot |= 1
						end
						dv >>= 1
						sh -= 1
					end

					rem0 = rem1
					rem1 = t0

					t0 = quot
					t0 *= s1_t
					t1 = s0_t
					t1 -= t0
					s0_t = s1_t
					s1_t = t1
				end

				if s0_t <s 0 then
					movi @t0, 65537
					s0_t += t0
				end
				s0_t &= 0xffff
				rv := s0_t
			end
		end
		ret
	end

init:
	do
		let in_k @ abi.arg0, in_key @ abi.arg1
		let ekp @ abi.s0, dkp @ abi.s1, idx @ abi.s2, eidx @ abi.s3, didx @ abi.s4
		let a0 @ abi.arg0
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
			ekp = in_k
			dkp = in_k
			dkp += IdeaKey.dk

			// Load initial 8 big-endian u16 subkeys
			idx = 0
			while idx <u 8 do
				t0 = idx
				t0 <<= 1
				t1 = mem8[in_key + t0]
				t1 <<= 8
				t0 += 1
				a0 = mem8[in_key + t0]
				t1 |= a0
				mem16[ekp + idx * 2] = t1
				idx += 1
			end

			// Expand remaining 44 encryption subkeys (indices 8..51)
			idx = 8
			while idx <u 52 do
				t0 = idx
				t0 &= 7
				if t0 == 6 then
					t0 = idx
					t0 -= 7
					t0 = mem16[ekp + t0 * 2]
					t0 <<= 9
					t1 = idx
					t1 -= 14
					t1 = mem16[ekp + t1 * 2]
					t1 >>= 7
					t0 |= t1
				else
					if t0 == 7 then
						t0 = idx
						t0 -= 15
						t0 = mem16[ekp + t0 * 2]
						t0 <<= 9
						t1 = idx
						t1 -= 14
						t1 = mem16[ekp + t1 * 2]
						t1 >>= 7
						t0 |= t1
					else
						t0 = idx
						t0 -= 7
						t0 = mem16[ekp + t0 * 2]
						t0 <<= 9
						t1 = idx
						t1 -= 6
						t1 = mem16[ekp + t1 * 2]
						t1 >>= 7
						t0 |= t1
					end
				end
				t0 &= 0xffff
				mem16[ekp + idx * 2] = t0
				idx += 1
			end

			// Derive 52 decryption subkeys
			// dk[0..3] from ek[48..51]
			a0 = mem16[ekp + 96]
			invoke _mul_inv
			mem16[dkp + 0] = rv

			t0 = mem16[ekp + 98]
			t1 = 0
			t1 -= t0
			t1 &= 0xffff
			mem16[dkp + 2] = t1

			t0 = mem16[ekp + 100]
			t1 = 0
			t1 -= t0
			t1 &= 0xffff
			mem16[dkp + 4] = t1

			a0 = mem16[ekp + 102]
			invoke _mul_inv
			mem16[dkp + 6] = rv

			// Rounds 0..6: dk[4 + r*6 .. 9 + r*6] from ek[42 - r*6 .. 47 - r*6]
			idx = 0
			didx = 4
			eidx = 42
			while idx <u 7 do
				t0 = eidx
				t0 += 4
				t1 = mem16[ekp + t0 * 2]
				mem16[dkp + didx * 2] = t1

				t0 = eidx
				t0 += 5
				t1 = mem16[ekp + t0 * 2]
				t0 = didx
				t0 += 1
				mem16[dkp + t0 * 2] = t1

				a0 = mem16[ekp + eidx * 2]
				invoke _mul_inv
				t0 = didx
				t0 += 2
				mem16[dkp + t0 * 2] = rv

				// Swap of additive inverses: ek[eidx+2] -> dk[didx+3], ek[eidx+1] -> dk[didx+4]
				t0 = eidx
				t0 += 2
				t0 = mem16[ekp + t0 * 2]
				t1 = 0
				t1 -= t0
				t1 &= 0xffff
				t0 = didx
				t0 += 3
				mem16[dkp + t0 * 2] = t1

				t0 = eidx
				t0 += 1
				t0 = mem16[ekp + t0 * 2]
				t1 = 0
				t1 -= t0
				t1 &= 0xffff
				t0 = didx
				t0 += 4
				mem16[dkp + t0 * 2] = t1

				t0 = eidx
				t0 += 3
				a0 = mem16[ekp + t0 * 2]
				invoke _mul_inv
				t0 = didx
				t0 += 5
				mem16[dkp + t0 * 2] = rv

				didx += 6
				eidx -= 6
				idx += 1
			end

			// Final 6 decryption subkeys: dk[46..51] from ek[4, 5, 0, 1, 2, 3]
			t0 = mem16[ekp + 8]
			mem16[dkp + 92] = t0
			t0 = mem16[ekp + 10]
			mem16[dkp + 94] = t0

			a0 = mem16[ekp + 0]
			invoke _mul_inv
			mem16[dkp + 96] = rv

			t0 = mem16[ekp + 2]
			t1 = 0
			t1 -= t0
			t1 &= 0xffff
			mem16[dkp + 98] = t1

			t0 = mem16[ekp + 4]
			t1 = 0
			t1 -= t0
			t1 &= 0xffff
			mem16[dkp + 100] = t1

			a0 = mem16[ekp + 6]
			invoke _mul_inv
			mem16[dkp + 102] = rv
		end
		ret
	end

_crypt:
	do
		let in_rk @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2
		let rkp @ abi.s0, xa @ abi.s1, xb @ abi.s2, xc @ abi.s3, xd @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(out_p: u64, rnd: u64, ma1: u64, ma2: u64), align 16
			rkp = in_rk
			mem64[stack + frame.out_p] = in_dst

			// Load 4 big-endian u16 words
			xa = mem8[in_src + 0]
			xa <<= 8
			t0 = mem8[in_src + 1]
			xa |= t0

			xb = mem8[in_src + 2]
			xb <<= 8
			t0 = mem8[in_src + 3]
			xb |= t0

			xc = mem8[in_src + 4]
			xc <<= 8
			t0 = mem8[in_src + 5]
			xc |= t0

			xd = mem8[in_src + 6]
			xd <<= 8
			t0 = mem8[in_src + 7]
			xd |= t0

			t0 = 0
			mem64[stack + frame.rnd] = t0
			while t0 <u 8 do
				a0 := xa
				a1 = mem16[rkp + 0]
				invoke _mul_mod
				xa := rv

				t0 = mem16[rkp + 2]
				xb += t0
				xb &= 0xffff

				t0 = mem16[rkp + 4]
				xc += t0
				xc &= 0xffff

				a0 := xd
				a1 = mem16[rkp + 6]
				invoke _mul_mod
				xd := rv

				// MA structure
				a0 := xa
				a0 ~= xc
				a1 = mem16[rkp + 8]
				invoke _mul_mod
				mem64[stack + frame.ma2] = rv

				a0 := xb
				a0 ~= xd
				t0 = mem64[stack + frame.ma2]
				a0 += t0
				a0 &= 0xffff
				a1 = mem16[rkp + 10]
				invoke _mul_mod
				mem64[stack + frame.ma1] = rv

				t0 = mem64[stack + frame.ma2]
				t0 += rv
				t0 &= 0xffff
				mem64[stack + frame.ma2] = t0

				// Combine & swap inner words xb, xc
				xa ~= rv
				xd ~= t0

				t1 := xc
				t1 ~= rv
				xc := xb
				xc ~= t0
				xb := t1

				rkp += 12
				t0 = mem64[stack + frame.rnd]
				t0 += 1
				mem64[stack + frame.rnd] = t0
			end

			// Output transformation (undo last inner swap: use xc then xb)
			a0 := xa
			a1 = mem16[rkp + 0]
			invoke _mul_mod
			xa := rv

			t0 = mem16[rkp + 2]
			t1 := xc
			t1 += t0
			t1 &= 0xffff

			t0 = mem16[rkp + 4]
			xc := xb
			xc += t0
			xc &= 0xffff
			xb := t1

			a0 := xd
			a1 = mem16[rkp + 6]
			invoke _mul_mod
			xd := rv

			// Store 4 big-endian u16 words
			rkp = mem64[stack + frame.out_p]
			t0 := xa
			t0 >>= 8
			mem8[rkp + 0] = t0
			mem8[rkp + 1] = xa

			t0 := xb
			t0 >>= 8
			mem8[rkp + 2] = t0
			mem8[rkp + 3] = xb

			t0 := xc
			t0 >>= 8
			mem8[rkp + 4] = t0
			mem8[rkp + 5] = xc

			t0 := xd
			t0 >>= 8
			mem8[rkp + 6] = t0
			mem8[rkp + 7] = xd
		end
		ret
	end

encrypt_block:
	do
		tail_invoke _crypt
	end

decrypt_block:
	do
		let a0 @ abi.arg0
		a0 += IdeaKey.dk
		tail_invoke _crypt
	end
end
