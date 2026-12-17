// WARNING: BROKEN / LEGACY CRYPTOGRAPHY — FOR COMPATIBILITY, FORENSICS & RESEARCH ONLY
// std/crypto/legacy/tea.asm — Layer 1: Wheeler & Needham TEA and XXTEA (Corrected Block TEA)
// TEA: 64-bit block (2 x u32), 128-bit key (4 x u32), 32 cycles, delta 0x9E3779B9.
// XXTEA: arbitrary n >= 2 u32 words (zero cap), 128-bit key (4 x u32).
// Dependencies: none (freestanding, zero OS, zero heap, zero hidden mutable globals)
// Emits 0 bytes on import. Pin-safe, 6-ABI portable (`<= 4` register args).
// Regions: text

module_version 1, 0, 0

KEY_SIZE = 16
BLOCK_SIZE = 8
ROUNDS = 32
DELTA = 0x9e3779b9
DECRYPT_SUM = 0xc6ef3720

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function encrypt_block(key4: *const u32, v2: *u32)
contract encrypt_block
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function decrypt_block(key4: *const u32, v2: *u32)
contract decrypt_block
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function xxtea_encrypt(v: *u32, n: usize, key4: *const u32): bool
contract xxtea_encrypt
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

// hydro: function xxtea_decrypt(v: *u32, n: usize, key4: *const u32): bool
contract xxtea_decrypt
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

contract _xxtea_mx
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

encrypt_block:
	do
		let in_k @ abi.arg0, in_v @ abi.arg1
		let ka @ abi.s0, kb @ abi.s1, kc @ abi.s2, kd @ abi.s3, sum @ abi.s4
		let va @ abi.arg2, vb @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, cnt @ abi.arg0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ka = mem32[in_k + 0]
			kb = mem32[in_k + 4]
			kc = mem32[in_k + 8]
			kd = mem32[in_k + 12]
			va = mem32[in_v + 0]
			vb = mem32[in_v + 4]

			sum = 0
			cnt = ROUNDS
			repeat
				movi @t0, DELTA
				sum:32 += t0:32

				t0:32 := vb:32
				t0:32 <<= 4
				t0:32 += ka:32
				t1:32 := vb:32
				t1:32 += sum:32
				t0:32 ~= t1:32
				t1:32 := vb:32
				t1:32 >>= 5
				t1:32 += kb:32
				t0:32 ~= t1:32
				va:32 += t0:32

				t0:32 := va:32
				t0:32 <<= 4
				t0:32 += kc:32
				t1:32 := va:32
				t1:32 += sum:32
				t0:32 ~= t1:32
				t1:32 := va:32
				t1:32 >>= 5
				t1:32 += kd:32
				t0:32 ~= t1:32
				vb:32 += t0:32

				cnt -= 1
			until cnt == 0

			mem32[in_v + 0] = va:32
			mem32[in_v + 4] = vb:32
		end
		ret
	end

decrypt_block:
	do
		let in_k @ abi.arg0, in_v @ abi.arg1
		let ka @ abi.s0, kb @ abi.s1, kc @ abi.s2, kd @ abi.s3, sum @ abi.s4
		let va @ abi.arg2, vb @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, cnt @ abi.arg0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ka = mem32[in_k + 0]
			kb = mem32[in_k + 4]
			kc = mem32[in_k + 8]
			kd = mem32[in_k + 12]
			va = mem32[in_v + 0]
			vb = mem32[in_v + 4]

			movi @sum, DECRYPT_SUM
			cnt = ROUNDS
			repeat
				t0:32 := va:32
				t0:32 <<= 4
				t0:32 += kc:32
				t1:32 := va:32
				t1:32 += sum:32
				t0:32 ~= t1:32
				t1:32 := va:32
				t1:32 >>= 5
				t1:32 += kd:32
				t0:32 ~= t1:32
				vb:32 -= t0:32

				t0:32 := vb:32
				t0:32 <<= 4
				t0:32 += ka:32
				t1:32 := vb:32
				t1:32 += sum:32
				t0:32 ~= t1:32
				t1:32 := vb:32
				t1:32 >>= 5
				t1:32 += kb:32
				t0:32 ~= t1:32
				va:32 -= t0:32

				movi @t0, DELTA
				sum:32 -= t0:32
				cnt -= 1
			until cnt == 0

			mem32[in_v + 0] = va:32
			mem32[in_v + 4] = vb:32
		end
		ret
	end

// Compute MX(z, y, sum, kw) = (((z>>5 ^ y<<2) + (y>>3 ^ z<<4)) ^ ((sum ^ y) + (kw ^ z)))
_xxtea_mx:
	do
		let z @ abi.arg0, y @ abi.arg1, sum @ abi.arg2, kw @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		t0:32 := z:32
		t0:32 >>= 5
		t1:32 := y:32
		t1:32 <<= 2
		t0:32 ~= t1:32

		t1:32 := y:32
		t1:32 >>= 3
		sum:32 ~= y:32
		kw:32 ~= z:32
		sum:32 += kw:32

		z:32 <<= 4
		t1:32 ~= z:32
		t0:32 += t1:32
		t0:32 ~= sum:32
		rv:32 := t0:32
		ret
	end

xxtea_encrypt:
	do
		let in_v @ abi.arg0, in_n @ abi.arg1, in_k @ abi.arg2
		let vp @ abi.s0, n @ abi.s1, kp @ abi.s2, sum @ abi.s3, z @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(rounds: u64, idx: u64, last_i: u64, ev: u64), align 16
			if in_n <u 2 then
				rv = 0
			else
				vp = in_v
				n = in_n
				kp = in_k

				// rounds = 6 + 52 / n (subtraction loop: at most 26 iterations)
				t0 = 52
				t1 = 6
				while t0 >=u n do
					t0 -= n
					t1 += 1
				end
				mem64[stack + frame.rounds] = t1

				t0 = n
				t0 -= 1
				mem64[stack + frame.last_i] = t0
				z = mem32[vp + t0 * 4]
				sum = 0

				repeat
					movi @t0, DELTA
					sum:32 += t0:32
					t0:32 := sum:32
					t0:32 >>= 2
					t0 &= 3
					mem64[stack + frame.ev] = t0

					t1 = 0
					mem64[stack + frame.idx] = t1
					t0 = mem64[stack + frame.last_i]
					while t1 <u t0 do
						a0:32 := z:32
						t0 = t1
						t0 += 1
						a1 = mem32[vp + t0 * 4]
						a2:32 := sum:32
						t0 = t1
						t0 &= 3
						a3 = mem64[stack + frame.ev]
						t0 ~= a3
						a3 = mem32[kp + t0 * 4]
						invoke _xxtea_mx

						t1 = mem64[stack + frame.idx]
						z = mem32[vp + t1 * 4]
						z:32 += rv:32
						mem32[vp + t1 * 4] = z:32

						t1 += 1
						mem64[stack + frame.idx] = t1
						t0 = mem64[stack + frame.last_i]
					end

					// Final element p = n - 1, y = v[0]
					a0:32 := z:32
					a1 = mem32[vp + 0]
					a2:32 := sum:32
					t0 = mem64[stack + frame.last_i]
					t0 &= 3
					a3 = mem64[stack + frame.ev]
					t0 ~= a3
					a3 = mem32[kp + t0 * 4]
					invoke _xxtea_mx

					t0 = mem64[stack + frame.last_i]
					z = mem32[vp + t0 * 4]
					z:32 += rv:32
					mem32[vp + t0 * 4] = z:32

					t0 = mem64[stack + frame.rounds]
					t0 -= 1
					mem64[stack + frame.rounds] = t0
				until t0 == 0
				rv = 1
			end
		end
		ret
	end

xxtea_decrypt:
	do
		let in_v @ abi.arg0, in_n @ abi.arg1, in_k @ abi.arg2
		let vp @ abi.s0, n @ abi.s1, kp @ abi.s2, sum @ abi.s3, y @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(rounds: u64, idx: u64, last_i: u64, ev: u64), align 16
			if in_n <u 2 then
				rv = 0
			else
				vp = in_v
				n = in_n
				kp = in_k

				// rounds = 6 + 52 / n
				t0 = 52
				t1 = 6
				while t0 >=u n do
					t0 -= n
					t1 += 1
				end
				mem64[stack + frame.rounds] = t1

				// sum = rounds * DELTA (mod 2^32)
				movi @sum, DELTA
				sum *= t1
				sum:32 := sum:32

				t0 = n
				t0 -= 1
				mem64[stack + frame.last_i] = t0
				y = mem32[vp + 0]

				repeat
					t0:32 := sum:32
					t0:32 >>= 2
					t0 &= 3
					mem64[stack + frame.ev] = t0

					t1 = mem64[stack + frame.last_i]
					mem64[stack + frame.idx] = t1
					while t1 >u 0 do
						t0 = t1
						t0 -= 1
						a0 = mem32[vp + t0 * 4]
						a1:32 := y:32
						a2:32 := sum:32
						t0 = t1
						t0 &= 3
						a3 = mem64[stack + frame.ev]
						t0 ~= a3
						a3 = mem32[kp + t0 * 4]
						invoke _xxtea_mx

						t1 = mem64[stack + frame.idx]
						y = mem32[vp + t1 * 4]
						y:32 -= rv:32
						mem32[vp + t1 * 4] = y:32

						t1 -= 1
						mem64[stack + frame.idx] = t1
					end

					// Element p = 0, z = v[n - 1]
					t0 = mem64[stack + frame.last_i]
					a0 = mem32[vp + t0 * 4]
					a1:32 := y:32
					a2:32 := sum:32
					a3 = mem64[stack + frame.ev]
					a3 = mem32[kp + a3 * 4]
					invoke _xxtea_mx

					y = mem32[vp + 0]
					y:32 -= rv:32
					mem32[vp + 0] = y:32

					movi @t0, DELTA
					sum:32 -= t0:32
					t0 = mem64[stack + frame.rounds]
					t0 -= 1
					mem64[stack + frame.rounds] = t0
				until t0 == 0
				rv = 1
			end
		end
		ret
	end
end
