// WARNING: BROKEN / LEGACY CRYPTOGRAPHY — FOR COMPATIBILITY, FORENSICS & RESEARCH ONLY
// std/crypto/legacy/rc4.asm — Layer 1: RC4 / ARC4 (with drop) + Spritz (Rivest & Schuldt 2014)
// Dependencies: none (freestanding, zero OS, zero heap, zero hidden mutable globals)
// Emits 0 bytes on import. Pin-safe, 6-ABI portable (`<= 4` register args).
// Regions: text

module_version 1, 0, 0

MAX_KEY_SIZE = 256

struct Rc4State, layout=c
	state: u8[256]
	i: u8
	j: u8
end
assert Rc4State.SIZE == 258
assert Rc4State.state == 0
assert Rc4State.i == 256
assert Rc4State.j == 257

struct SpritzState, layout=c
	state: u8[256]
	i: u8
	j: u8
	k: u8
	z: u8
	a: u8
	w: u8
end
assert SpritzState.SIZE == 262
assert SpritzState.state == 0
assert SpritzState.i == 256
assert SpritzState.j == 257
assert SpritzState.k == 258
assert SpritzState.z == 259
assert SpritzState.a == 260
assert SpritzState.w == 261

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function init(st: *Rc4State, key: *const u8, key_len: usize): bool
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

// hydro: function drop(st: *Rc4State, n: usize)
contract drop
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function xor(st: *Rc4State, src: *const u8, dst: *u8, len: usize)
contract xor
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function spritz_init(st: *SpritzState)
contract spritz_init
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function spritz_absorb(st: *SpritzState, data: *const u8, len: usize)
contract spritz_absorb
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 352
	stack_net 0
end

// hydro: function spritz_squeeze(st: *SpritzState, out: *u8, out_len: usize)
contract spritz_squeeze
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 272
	stack_net 0
end

// hydro: function spritz_hash(data: *const u8, len: usize, out: *u8, out_len: usize)
contract spritz_hash
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 736
	stack_net 0
end

contract _spritz_update
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _spritz_whip
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _spritz_crush
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _spritz_shuffle
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _spritz_absorb_nibble
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 272
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

init:
	do
		let in_st @ abi.arg0, in_key @ abi.arg1, in_klen @ abi.arg2
		let stp @ abi.s0, keyp @ abi.s1, klen @ abi.s2, idx @ abi.s3, jv @ abi.s4
		let kidx @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if in_klen == 0 then
				rv = 0
			else
				if in_klen >u 256 then
					rv = 0
				else
					stp = in_st
					keyp = in_key
					klen = in_klen

					idx = 0
					while idx <u 256 do
						mem8[stp + idx] = idx
						idx += 1
					end

					idx = 0
					jv = 0
					kidx = 0
					while idx <u 256 do
						t0 = mem8[stp + idx]
						t1 = mem8[keyp + kidx]
						jv += t0
						jv += t1
						jv &= 0xff

						t1 = mem8[stp + jv]
						mem8[stp + idx] = t1
						mem8[stp + jv] = t0

						kidx += 1
						if kidx == klen then
							kidx = 0
						end
						idx += 1
					end

					t0 = 0
					mem8[stp + Rc4State.i] = t0
					mem8[stp + Rc4State.j] = t0
					rv = 1
				end
			end
		end
		ret
	end

drop:
	do
		let in_st @ abi.arg0, in_n @ abi.arg1
		let stp @ abi.s0, rem @ abi.s1, iv @ abi.s2, jv @ abi.s3
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			stp = in_st
			rem = in_n
			iv = mem8[stp + Rc4State.i]
			jv = mem8[stp + Rc4State.j]

			while rem ~= 0 do
				iv += 1
				iv &= 0xff
				t0 = mem8[stp + iv]
				jv += t0
				jv &= 0xff
				t1 = mem8[stp + jv]
				mem8[stp + iv] = t1
				mem8[stp + jv] = t0
				rem -= 1
			end

			mem8[stp + Rc4State.i] = iv
			mem8[stp + Rc4State.j] = jv
		end
		ret
	end

xor:
	do
		let in_st @ abi.arg0, in_src @ abi.arg1, in_dst @ abi.arg2, in_len @ abi.arg3
		let stp @ abi.s0, src @ abi.s1, dst @ abi.s2, rem @ abi.s3, iv @ abi.s4
		let jv @ abi.arg0
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			stp = in_st
			src = in_src
			dst = in_dst
			rem = in_len
			iv = mem8[stp + Rc4State.i]
			jv = mem8[stp + Rc4State.j]

			while rem ~= 0 do
				iv += 1
				iv &= 0xff
				t0 = mem8[stp + iv]
				jv += t0
				jv &= 0xff
				t1 = mem8[stp + jv]
				mem8[stp + iv] = t1
				mem8[stp + jv] = t0

				t0 += t1
				t0 &= 0xff
				t0 = mem8[stp + t0]
				t1 = mem8[src]
				t1 ~= t0
				mem8[dst] = t1

				src += 1
				dst += 1
				rem -= 1
			end

			mem8[stp + Rc4State.i] = iv
			mem8[stp + Rc4State.j] = jv
		end
		ret
	end

spritz_init:
	do
		let stp @ abi.arg0
		let idx @ abi.t0, zero @ abi.t1

		idx = 0
		while idx <u 256 do
			mem8[stp + idx] = idx
			idx += 1
		end
		zero = 0
		mem8[stp + SpritzState.i] = zero
		mem8[stp + SpritzState.j] = zero
		mem8[stp + SpritzState.k] = zero
		mem8[stp + SpritzState.z] = zero
		mem8[stp + SpritzState.a] = zero
		idx = 1
		mem8[stp + SpritzState.w] = idx
		ret
	end

_spritz_update:
	do
		let in_st @ abi.arg0
		let stp @ abi.s0, iv @ abi.s1, jv @ abi.s2, kv @ abi.s3
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			stp = in_st
			iv = mem8[stp + SpritzState.i]
			jv = mem8[stp + SpritzState.j]
			kv = mem8[stp + SpritzState.k]
			t0 = mem8[stp + SpritzState.w]

			iv += t0
			iv &= 0xff

			t0 = mem8[stp + iv]
			t0 += jv
			t0 &= 0xff
			t0 = mem8[stp + t0]
			jv = kv
			jv += t0
			jv &= 0xff

			t0 = mem8[stp + jv]
			kv += iv
			kv += t0
			kv &= 0xff

			t1 = mem8[stp + iv]
			mem8[stp + iv] = t0
			mem8[stp + jv] = t1

			mem8[stp + SpritzState.i] = iv
			mem8[stp + SpritzState.j] = jv
			mem8[stp + SpritzState.k] = kv
		end
		ret
	end

_spritz_whip:
	do
		let in_st @ abi.arg0
		let stp @ abi.s0, cnt @ abi.s1
		let a0 @ abi.arg0
		let t0 @ abi.t0

		frame save abi.s0, abi.s1, abi.lr, align 16
			stp = in_st
			cnt = 512
			while cnt ~= 0 do
				a0 = stp
				invoke _spritz_update
				cnt -= 1
			end
			t0 = mem8[stp + SpritzState.w]
			t0 += 2
			t0 &= 0xff
			mem8[stp + SpritzState.w] = t0
		end
		ret
	end

_spritz_crush:
	do
		let in_st @ abi.arg0
		let stp @ abi.s0, idx @ abi.s1, opp @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, align 16
			stp = in_st
			idx = 0
			while idx <u 128 do
				opp = 255
				opp -= idx
				t0 = mem8[stp + idx]
				t1 = mem8[stp + opp]
				if t0 >u t1 then
					mem8[stp + idx] = t1
					mem8[stp + opp] = t0
				end
				idx += 1
			end
		end
		ret
	end

_spritz_shuffle:
	do
		let in_st @ abi.arg0
		let stp @ abi.s0
		let a0 @ abi.arg0
		let t0 @ abi.t0

		frame save abi.s0, abi.lr, align 16
			stp = in_st
			a0 = stp
			invoke _spritz_whip
			a0 = stp
			invoke _spritz_crush
			a0 = stp
			invoke _spritz_whip
			a0 = stp
			invoke _spritz_crush
			a0 = stp
			invoke _spritz_whip
			t0 = 0
			mem8[stp + SpritzState.a] = t0
		end
		ret
	end

_spritz_absorb_nibble:
	do
		let in_st @ abi.arg0, in_nib @ abi.arg1
		let stp @ abi.s0, nib @ abi.s1
		let a0 @ abi.arg0
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.lr, align 16
			stp = in_st
			nib = in_nib
			t0 = mem8[stp + SpritzState.a]
			if t0 == 128 then
				a0 = stp
				invoke _spritz_shuffle
			end
			t0 = mem8[stp + SpritzState.a]
			nib += 128
			t1 = mem8[stp + t0]
			a0 = mem8[stp + nib]
			mem8[stp + t0] = a0
			mem8[stp + nib] = t1
			t0 += 1
			t0 &= 0xff
			mem8[stp + SpritzState.a] = t0
		end
		ret
	end

spritz_absorb:
	do
		let in_st @ abi.arg0, in_data @ abi.arg1, in_len @ abi.arg2
		let stp @ abi.s0, dp @ abi.s1, rem @ abi.s2, bv @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, align 16
			stp = in_st
			dp = in_data
			rem = in_len
			while rem ~= 0 do
				bv = mem8[dp]
				a0 = stp
				a1 = bv
				a1 &= 0x0f
				invoke _spritz_absorb_nibble

				a0 = stp
				a1 = bv
				a1 >>= 4
				invoke _spritz_absorb_nibble

				dp += 1
				rem -= 1
			end
		end
		ret
	end

spritz_squeeze:
	do
		let in_st @ abi.arg0, in_out @ abi.arg1, in_len @ abi.arg2
		let stp @ abi.s0, outp @ abi.s1, rem @ abi.s2
		let a0 @ abi.arg0
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, abi.s2, abi.lr, align 16
			stp = in_st
			outp = in_out
			rem = in_len
			t0 = mem8[stp + SpritzState.a]
			if t0 ~= 0 then
				a0 = stp
				invoke _spritz_shuffle
			end

			while rem ~= 0 do
				a0 = stp
				invoke _spritz_update

				// z = S[(j + S[(i + S[(z + k) & 255]) & 255]) & 255]
				t0 = mem8[stp + SpritzState.z]
				t1 = mem8[stp + SpritzState.k]
				t0 += t1
				t0 &= 0xff
				t0 = mem8[stp + t0]

				t1 = mem8[stp + SpritzState.i]
				t0 += t1
				t0 &= 0xff
				t0 = mem8[stp + t0]

				t1 = mem8[stp + SpritzState.j]
				t0 += t1
				t0 &= 0xff
				t0 = mem8[stp + t0]

				mem8[stp + SpritzState.z] = t0
				mem8[outp] = t0
				outp += 1
				rem -= 1
			end
		end
		ret
	end

spritz_hash:
	do
		let in_data @ abi.arg0, in_len @ abi.arg1, in_out @ abi.arg2, in_olen @ abi.arg3
		let dp @ abi.s0, dlen @ abi.s1, outp @ abi.s2, olen @ abi.s3, stp @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(st: u8[264], rbyte: u8[8]), align 16
			dp = in_data
			dlen = in_len
			outp = in_out
			olen = in_olen
			addr_stack @stp, frame.st

			a0 = stp
			invoke spritz_init

			a0 = stp
			a1 = dp
			a2 = dlen
			invoke spritz_absorb

			// AbsorbStop()
			t0 = mem8[stp + SpritzState.a]
			if t0 == 128 then
				a0 = stp
				invoke _spritz_shuffle
			end
			t0 = mem8[stp + SpritzState.a]
			t0 += 1
			t0 &= 0xff
			mem8[stp + SpritzState.a] = t0

			// Absorb(r) as single byte (standard Spritz Hash)
			mem8[stack + frame.rbyte] = olen
			a0 = stp
			addr_stack @a1, frame.rbyte
			a2 = 1
			invoke spritz_absorb

			a0 = stp
			a1 = outp
			a2 = olen
			invoke spritz_squeeze
		end
		ret
	end
end
