// WARNING: BROKEN / LEGACY CRYPTOGRAPHY — FOR COMPATIBILITY, FORENSICS & RESEARCH ONLY
// std/crypto/legacy/rc5.asm — Layer 1: RFC 2040 / Rivest RC5-32/r/b Block Cipher (1..255 rounds, 0..255-byte key)
// Dependencies: none (freestanding, zero OS, zero heap, zero hidden mutable globals)
// Emits 0 bytes on import. Pin-safe, 6-ABI portable (`<= 4` register args).
// Regions: rodata, text

module_version 1, 0, 0

BLOCK_SIZE   = 8
MAX_ROUNDS   = 255
MAX_KEY_SIZE = 255

struct Rc5Key, layout=c
	sk: u32[512]
	rounds: u32
	pad: u32
end
assert Rc5Key.SIZE == 2056
assert Rc5Key.sk == 0
assert Rc5Key.rounds == 2048

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function init(k: *Rc5Key, key: *const u8, key_len: usize, rounds: u32): bool
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 416
	stack_net 0
end

// hydro: function encrypt_block(k: *const Rc5Key, in8: *const u8, out8: *u8)
contract encrypt_block
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 144
	stack_net 0
end

// hydro: function decrypt_block(k: *const Rc5Key, in8: *const u8, out8: *u8)
contract decrypt_block
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 144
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
		let in_k @ abi.arg0, in_key @ abi.arg1, in_klen @ abi.arg2, in_rnd @ abi.arg3
		let kp @ abi.s0, lbuf @ abi.s1, va @ abi.s2, vb @ abi.s3, idx @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(lw: u32[64], t_cnt: u64, c_cnt: u64, j_idx: u64, steps: u64), align 16
			t0:32 := in_rnd:32
			if t0 == 0 then
				rv = 0
			else
				if t0 >u 255 then
					rv = 0
				else
					if in_klen >u 255 then
						rv = 0
					else
						kp = in_k
						mem32[kp + Rc5Key.rounds] = t0:32
						addr_stack @lbuf, frame.lw

						// c = max(1, ceil(key_len / 4))
						if in_klen == 0 then
							t1 = 1
						else
							t1 = in_klen
							t1 += 3
							t1 >>= 2
						end
						mem64[stack + frame.c_cnt] = t1

						// Zero L[0..c-1]
						idx = 0
						va = 0
						while idx <u t1 do
							mem32[lbuf + idx * 4] = va:32
							idx += 1
						end

						// Copy key bytes into L (little-endian)
						idx = 0
						while idx <u in_klen do
							vb = mem8[in_key + idx]
							mem8[lbuf + idx] = vb
							idx += 1
						end

						// t = 2 * (rounds + 1)
						t1 = t0
						t1 += 1
						t1 <<= 1
						mem64[stack + frame.t_cnt] = t1

						// Initialize S[0..t-1]
						addr.near @va, _consts
						vb = mem32[va + 0]
						t0 = mem32[va + 4]
						mem32[kp + 0] = vb:32
						idx = 1
						while idx <u t1 do
							vb:32 += t0:32
							mem32[kp + idx * 4] = vb:32
							idx += 1
						end

						// steps = 3 * max(t, c)
						t0 = mem64[stack + frame.c_cnt]
						if t0 >u t1 then
							t1 = t0
						end
						t0 = t1
						t1 <<= 1
						t1 += t0
						mem64[stack + frame.steps] = t1

						// Mix key schedule
						va = 0
						vb = 0
						idx = 0
						mem64[stack + frame.j_idx] = va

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
							t1 = mem64[stack + frame.t_cnt]
							if idx == t1 then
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
			end
		end
		ret
	end

encrypt_block:
	do
		let in_k @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2
		let kp @ abi.s0, va @ abi.s1, vb @ abi.s2, idx @ abi.s3, rnd @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(dst_p: u64), align 16
			kp = in_k
			mem64[stack + frame.dst_p] = in_dst
			idx = in_src

			a0 = idx
			invoke _load_le32
			va:32 := rv:32

			a0 = idx
			a0 += 4
			invoke _load_le32
			vb:32 := rv:32

			t0 = mem32[kp + 0]
			va:32 += t0:32
			t0 = mem32[kp + 4]
			vb:32 += t0:32

			rnd = mem32[kp + Rc5Key.rounds]
			idx = 1
			while idx <=u rnd do
				a0:32 := va:32
				a0:32 ~= vb:32
				a1:32 := vb:32
				invoke _rotl32_var
				va:32 := rv:32
				t0 = idx
				t0 <<= 1
				t0 = mem32[kp + t0 * 4]
				va:32 += t0:32

				a0:32 := vb:32
				a0:32 ~= va:32
				a1:32 := va:32
				invoke _rotl32_var
				vb:32 := rv:32
				t0 = idx
				t0 <<= 1
				t0 += 1
				t0 = mem32[kp + t0 * 4]
				vb:32 += t0:32

				idx += 1
			end

			idx = mem64[stack + frame.dst_p]
			a0 = idx
			a1:32 := va:32
			invoke _store_le32

			a0 = idx
			a0 += 4
			a1:32 := vb:32
			invoke _store_le32
		end
		ret
	end

decrypt_block:
	do
		let in_k @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2
		let kp @ abi.s0, va @ abi.s1, vb @ abi.s2, idx @ abi.s3, dst @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
			kp = in_k
			dst = in_dst
			idx = in_src

			a0 = idx
			invoke _load_le32
			va:32 := rv:32

			a0 = idx
			a0 += 4
			invoke _load_le32
			vb:32 := rv:32

			idx = mem32[kp + Rc5Key.rounds]
			while idx ~= 0 do
				t0 = idx
				t0 <<= 1
				t0 += 1
				t0 = mem32[kp + t0 * 4]
				a0:32 := vb:32
				a0:32 -= t0:32
				t0:32 := va:32
				t0:32 &= 31
				a1 = 32
				a1 -= t0
				invoke _rotl32_var
				vb:32 := rv:32
				vb:32 ~= va:32

				t0 = idx
				t0 <<= 1
				t0 = mem32[kp + t0 * 4]
				a0:32 := va:32
				a0:32 -= t0:32
				t0:32 := vb:32
				t0:32 &= 31
				a1 = 32
				a1 -= t0
				invoke _rotl32_var
				va:32 := rv:32
				va:32 ~= vb:32

				idx -= 1
			end

			t0 = mem32[kp + 4]
			vb:32 -= t0:32
			t0 = mem32[kp + 0]
			va:32 -= t0:32

			a0 = dst
			a1:32 := va:32
			invoke _store_le32

			a0 = dst
			a0 += 4
			a1:32 := vb:32
			invoke _store_le32
		end
		ret
	end
end
