// WARNING: BROKEN / LEGACY CRYPTOGRAPHY — FOR COMPATIBILITY, FORENSICS & RESEARCH ONLY
// std/crypto/legacy/rc6.asm — Layer 1: RC6-32/20 Block Cipher (128-bit block, 16/24/32-byte keys)
// Dependencies: none (freestanding, zero OS, zero heap, zero hidden mutable globals)
// Emits 0 bytes on import. Pin-safe, 6-ABI portable (`<= 4` register args).
// Regions: rodata, text

module_version 1, 0, 0

BLOCK_SIZE = 16
ROUNDS     = 20

struct Rc6Key, layout=c
	sk: u32[44]
end
assert Rc6Key.SIZE == 176
assert Rc6Key.sk == 0

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function init(k: *Rc6Key, key: *const u8, key_len: usize): bool
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function encrypt_block(k: *const Rc6Key, in16: *const u8, out16: *u8)
contract encrypt_block
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function decrypt_block(k: *const Rc6Key, in16: *const u8, out16: *u8)
contract decrypt_block
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _load_le32
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _store_le32
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _rotl32_var
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.t0, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Read-Only Constants
// ============================================================================

region rodata, align=16
_consts:
	dword 0xb7e15163, 0x9e3779b9
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

_load_le32:
	do
		let src @ abi.arg0
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		t0 = mem8[src + 0]
		t1 = mem8[src + 1]
		t1:32 <<= 8
		t0:32 |= t1:32
		t1 = mem8[src + 2]
		t1:32 <<= 16
		t0:32 |= t1:32
		t1 = mem8[src + 3]
		t1:32 <<= 24
		t0:32 |= t1:32
		rv:32 := t0:32
		ret
	end

_store_le32:
	do
		let dst @ abi.arg0, val @ abi.arg1
		let t0 @ abi.t0

		mem8[dst + 0] = val
		t0:32 := val:32
		t0:32 >>= 8
		mem8[dst + 1] = t0
		t0:32 := val:32
		t0:32 >>= 16
		mem8[dst + 2] = t0
		t0:32 := val:32
		t0:32 >>= 24
		mem8[dst + 3] = t0
		ret
	end

_rotl32_var:
	do
		let val @ abi.arg0, n @ abi.arg1
		let t0 @ abi.t0
		let rv @ abi.ret0

		t0:32 := n:32
		t0:32 &= 16
		if t0 ~= 0 then
			val = rol32(val, 16)
		end
		t0:32 := n:32
		t0:32 &= 8
		if t0 ~= 0 then
			val = rol32(val, 8)
		end
		t0:32 := n:32
		t0:32 &= 4
		if t0 ~= 0 then
			val = rol32(val, 4)
		end
		t0:32 := n:32
		t0:32 &= 2
		if t0 ~= 0 then
			val = rol32(val, 2)
		end
		t0:32 := n:32
		t0:32 &= 1
		if t0 ~= 0 then
			val = rol32(val, 1)
		end
		rv:32 := val:32
		ret
	end

init:
	do
		let in_k @ abi.arg0, in_key @ abi.arg1, in_klen @ abi.arg2
		let kp @ abi.s0, lbuf @ abi.s1, va @ abi.s2, vb @ abi.s3, idx @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(lw: u32[8], c_cnt: u64, j_idx: u64, steps: u64), align 16
			t0 = 0
			if in_klen == 16 then
				t0 = 4
			end
			if in_klen == 24 then
				t0 = 6
			end
			if in_klen == 32 then
				t0 = 8
			end
			if t0 == 0 then
				rv = 0
			else
				kp = in_k
				mem64[stack + frame.c_cnt] = t0
				addr_stack @lbuf, frame.lw

				// Load c little-endian u32 words into L[0..c-1]
				idx = 0
				va = in_key
				while idx <u t0 do
					a0 = va
					invoke _load_le32
					mem32[lbuf + idx * 4] = rv:32
					va += 4
					idx += 1
					t0 = mem64[stack + frame.c_cnt]
				end

				// Initialize S[0..43]
				addr.near @va, _consts
				vb = mem32[va + 0]
				t0 = mem32[va + 4]
				mem32[kp + 0] = vb:32
				idx = 1
				while idx <u 44 do
					vb:32 += t0:32
					mem32[kp + idx * 4] = vb:32
					idx += 1
				end

				// Mix 3 * 44 = 132 iterations
				va = 0
				vb = 0
				idx = 0
				mem64[stack + frame.j_idx] = va
				t1 = 132
				mem64[stack + frame.steps] = t1

				while t1 ~= 0 do
					t0 = mem32[kp + idx * 4]
					t0:32 += va:32
					t0:32 += vb:32
					va = rol32(t0, 3)
					mem32[kp + idx * 4] = va:32

					t0 = mem64[stack + frame.j_idx]
					a0 = mem32[lbuf + t0 * 4]
					a1:32 := va:32
					a1:32 += vb:32
					a0:32 += a1:32
					invoke _rotl32_var
					vb:32 := rv:32
					t0 = mem64[stack + frame.j_idx]
					mem32[lbuf + t0 * 4] = vb:32

					idx += 1
					if idx == 44 then
						idx = 0
					end

					t0 += 1
					t1 = mem64[stack + frame.c_cnt]
					if t0 == t1 then
						t0 = 0
					end
					mem64[stack + frame.j_idx] = t0

					t1 = mem64[stack + frame.steps]
					t1 -= 1
					mem64[stack + frame.steps] = t1
				end
				rv = 1
			end
		end
		ret
	end

encrypt_block:
	do
		let in_k @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2
		let kp @ abi.s0, va @ abi.s1, vb @ abi.s2, vc @ abi.s3, vd @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(dst_p: u64, tv: u32, uv: u32, rnd: u64), align 16
			kp = in_k
			mem64[stack + frame.dst_p] = in_dst
			va = in_src

			a0 = va
			invoke _load_le32
			vb:32 := rv:32

			a0 = va
			a0 += 4
			invoke _load_le32
			vc:32 := rv:32

			a0 = va
			a0 += 8
			invoke _load_le32
			vd:32 := rv:32

			a0 = va
			a0 += 12
			invoke _load_le32
			va:32 := vb:32
			vb:32 := vc:32
			vc:32 := vd:32
			vd:32 := rv:32

			t0 = mem32[kp + 0]
			vb:32 += t0:32
			t0 = mem32[kp + 4]
			vd:32 += t0:32

			t0 = 1
			mem64[stack + frame.rnd] = t0
			while t0 <=u 20 do
				// t = rol32(B * (2*B + 1), 5)
				t1:32 := vb:32
				t1:32 <<= 1
				t1:32 += 1
				t1:32 *= vb:32
				t1 = rol32(t1, 5)
				mem32[stack + frame.tv] = t1:32

				// u = rol32(D * (2*D + 1), 5)
				t1:32 := vd:32
				t1:32 <<= 1
				t1:32 += 1
				t1:32 *= vd:32
				t1 = rol32(t1, 5)
				mem32[stack + frame.uv] = t1:32

				// A = rotl32(A ^ t, u) + S[2*i]
				t0 = mem32[stack + frame.tv]
				a0:32 := va:32
				a0:32 ~= t0:32
				a1 = mem32[stack + frame.uv]
				invoke _rotl32_var
				t0 = mem64[stack + frame.rnd]
				t0 <<= 1
				t0 = mem32[kp + t0 * 4]
				va:32 := rv:32
				va:32 += t0:32

				// C = rotl32(C ^ u, t) + S[2*i + 1]
				t0 = mem32[stack + frame.uv]
				a0:32 := vc:32
				a0:32 ~= t0:32
				a1 = mem32[stack + frame.tv]
				invoke _rotl32_var
				t0 = mem64[stack + frame.rnd]
				t0 <<= 1
				t0 += 1
				t0 = mem32[kp + t0 * 4]
				vc:32 := rv:32
				vc:32 += t0:32

				// (A, B, C, D) = (B, C, D, A)
				t0:32 := va:32
				va:32 := vb:32
				vb:32 := vc:32
				vc:32 := vd:32
				vd:32 := t0:32

				t0 = mem64[stack + frame.rnd]
				t0 += 1
				mem64[stack + frame.rnd] = t0
			end

			t0 = mem32[kp + 168]
			va:32 += t0:32
			t0 = mem32[kp + 172]
			vc:32 += t0:32

			kp = mem64[stack + frame.dst_p]
			a0 = kp
			a1:32 := va:32
			invoke _store_le32

			a0 = kp
			a0 += 4
			a1:32 := vb:32
			invoke _store_le32

			a0 = kp
			a0 += 8
			a1:32 := vc:32
			invoke _store_le32

			a0 = kp
			a0 += 12
			a1:32 := vd:32
			invoke _store_le32
		end
		ret
	end

decrypt_block:
	do
		let in_k @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2
		let kp @ abi.s0, va @ abi.s1, vb @ abi.s2, vc @ abi.s3, vd @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(dst_p: u64, tv: u32, uv: u32, rnd: u64), align 16
			kp = in_k
			mem64[stack + frame.dst_p] = in_dst
			va = in_src

			a0 = va
			invoke _load_le32
			vb:32 := rv:32

			a0 = va
			a0 += 4
			invoke _load_le32
			vc:32 := rv:32

			a0 = va
			a0 += 8
			invoke _load_le32
			vd:32 := rv:32

			a0 = va
			a0 += 12
			invoke _load_le32
			va:32 := vb:32
			vb:32 := vc:32
			vc:32 := vd:32
			vd:32 := rv:32

			t0 = mem32[kp + 172]
			vc:32 -= t0:32
			t0 = mem32[kp + 168]
			va:32 -= t0:32

			t0 = 20
			mem64[stack + frame.rnd] = t0
			while t0 ~= 0 do
				// (A, B, C, D) = (D, A, B, C)
				t1:32 := vd:32
				vd:32 := vc:32
				vc:32 := vb:32
				vb:32 := va:32
				va:32 := t1:32

				// u = rol32(D * (2*D + 1), 5)
				t1:32 := vd:32
				t1:32 <<= 1
				t1:32 += 1
				t1:32 *= vd:32
				t1 = rol32(t1, 5)
				mem32[stack + frame.uv] = t1:32

				// t = rol32(B * (2*B + 1), 5)
				t1:32 := vb:32
				t1:32 <<= 1
				t1:32 += 1
				t1:32 *= vb:32
				t1 = rol32(t1, 5)
				mem32[stack + frame.tv] = t1:32

				// C = rotr32(C - S[2*i + 1], t) ^ u
				t0 = mem64[stack + frame.rnd]
				t0 <<= 1
				t0 += 1
				t0 = mem32[kp + t0 * 4]
				a0:32 := vc:32
				a0:32 -= t0:32
				t0 = mem32[stack + frame.tv]
				t0:32 &= 31
				a1 = 32
				a1 -= t0
				invoke _rotl32_var
				t0 = mem32[stack + frame.uv]
				vc:32 := rv:32
				vc:32 ~= t0:32

				// A = rotr32(A - S[2*i], u) ^ t
				t0 = mem64[stack + frame.rnd]
				t0 <<= 1
				t0 = mem32[kp + t0 * 4]
				a0:32 := va:32
				a0:32 -= t0:32
				t0 = mem32[stack + frame.uv]
				t0:32 &= 31
				a1 = 32
				a1 -= t0
				invoke _rotl32_var
				t0 = mem32[stack + frame.tv]
				va:32 := rv:32
				va:32 ~= t0:32

				t0 = mem64[stack + frame.rnd]
				t0 -= 1
				mem64[stack + frame.rnd] = t0
			end

			t0 = mem32[kp + 4]
			vd:32 -= t0:32
			t0 = mem32[kp + 0]
			vb:32 -= t0:32

			kp = mem64[stack + frame.dst_p]
			a0 = kp
			a1:32 := va:32
			invoke _store_le32

			a0 = kp
			a0 += 4
			a1:32 := vb:32
			invoke _store_le32

			a0 = kp
			a0 += 8
			a1:32 := vc:32
			invoke _store_le32

			a0 = kp
			a0 += 12
			a1:32 := vd:32
			invoke _store_le32
		end
		ret
	end
end
