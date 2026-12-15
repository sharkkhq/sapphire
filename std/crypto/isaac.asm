// std/crypto/isaac.asm — Layer 1: Dual-Arch Freestanding Bob Jenkins ISAAC 32-bit CSPRNG
// Exact Bob Jenkins ISAAC (readable.c / randinit(flag=1)) with caller-owned 2064-byte state.
// Dependencies: none (zero OS, zero syscalls, zero heap, zero hidden mutable globals).
// Emits 0 bytes on import. Pin-safe (never touches abi.s5 / r15 / x28).

module_version 1, 0, 0

STATE_WORDS = 256
GOLDEN_RATIO = 0x9E3779B9

struct IsaacState, layout=c
	randrsl: u32[256]
	mm:      u32[256]
	aa:      u32
	bb:      u32
	cc:      u32
	count:   u32
end
assert IsaacState.SIZE == 2064
assert IsaacState.randrsl == 0
assert IsaacState.mm == 1024
assert IsaacState.aa == 2048
assert IsaacState.bb == 2052
assert IsaacState.cc == 2056
assert IsaacState.count == 2060

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function init(st: *IsaacState, seed: *const u32, seed_words: usize)
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function next_u32(st: *IsaacState): u32
contract next_u32
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

// hydro: function fill_bytes(st: *IsaacState, dst: *u8, len: usize)
contract fill_bytes
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _mix
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _refill
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

// _mix(v: *u32) — 8-word golden-ratio mixing step in-place
align 16
_mix:
	do
		let vp @ abi.arg0
		let va @ abi.arg1, vb @ abi.arg2, vc @ abi.arg3, vd @ abi.s3, ve @ abi.s4
		let t0 @ abi.t0, mask32 @ abi.t1
		let vf @ abi.s0, vg @ abi.s1, vh @ abi.s2

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			movi @mask32, 0xFFFFFFFF
			va = mem32[vp]
			vb = mem32[vp + 4]
			vc = mem32[vp + 8]
			vd = mem32[vp + 12]
			ve = mem32[vp + 16]
			vf = mem32[vp + 20]
			vg = mem32[vp + 24]
			vh = mem32[vp + 28]

			// a ^= b << 11; d += a; b += c
			t0 = vb
			t0 <<= 11
			va ~= t0
			va &= mask32
			vd += va
			vd &= mask32
			vb += vc
			vb &= mask32

			// b ^= c >> 2; e += b; c += d
			t0 = vc
			t0 >>= 2
			vb ~= t0
			ve += vb
			ve &= mask32
			vc += vd
			vc &= mask32

			// c ^= d << 8; f += c; d += e
			t0 = vd
			t0 <<= 8
			vc ~= t0
			vc &= mask32
			vf += vc
			vf &= mask32
			vd += ve
			vd &= mask32

			// d ^= e >> 16; g += d; e += f
			t0 = ve
			t0 >>= 16
			vd ~= t0
			vg += vd
			vg &= mask32
			ve += vf
			ve &= mask32

			// e ^= f << 10; h += e; f += g
			t0 = vf
			t0 <<= 10
			ve ~= t0
			ve &= mask32
			vh += ve
			vh &= mask32
			vf += vg
			vf &= mask32

			// f ^= g >> 4; a += f; g += h
			t0 = vg
			t0 >>= 4
			vf ~= t0
			va += vf
			va &= mask32
			vg += vh
			vg &= mask32

			// g ^= h << 8; b += g; h += a
			t0 = vh
			t0 <<= 8
			vg ~= t0
			vg &= mask32
			vb += vg
			vb &= mask32
			vh += va
			vh &= mask32

			// h ^= a >> 9; c += h; a += b
			t0 = va
			t0 >>= 9
			vh ~= t0
			vc += vh
			vc &= mask32
			va += vb
			va &= mask32

			mem32[vp] = va
			mem32[vp + 4] = vb
			mem32[vp + 8] = vc
			mem32[vp + 12] = vd
			mem32[vp + 16] = ve
			mem32[vp + 20] = vf
			mem32[vp + 24] = vg
			mem32[vp + 28] = vh
		end
		ret
	end

// _refill(st: *IsaacState) — Bob Jenkins isaac() block generator
align 16
_refill:
	do
		let st_in @ abi.arg0
		let aa_v @ abi.arg1, bb_v @ abi.arg2, idx @ abi.arg3, xv @ abi.arg0, yv @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		let mm_p @ abi.s0, rsl_p @ abi.s1, mask32 @ abi.s2, st_p @ abi.s3

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			st_p = st_in
			movi @mask32, 0xFFFFFFFF

			rsl_p = st_p
			mm_p = st_p
			mm_p += IsaacState.mm

			aa_v = mem32[st_p + IsaacState.aa]
			bb_v = mem32[st_p + IsaacState.bb]
			t0 = mem32[st_p + IsaacState.cc]
			t0 += 1
			t0 &= mask32
			mem32[st_p + IsaacState.cc] = t0
			bb_v += t0
			bb_v &= mask32

			idx = 0
			while idx <u STATE_WORDS do
				xv = mem32[mm_p + idx * 4]
				t0 = idx
				t0 &= 3
				match t0
					when 0 then
						t1 = aa_v
						t1 <<= 13
						aa_v ~= t1
						aa_v &= mask32
					when 1 then
						t1 = aa_v
						t1 >>= 6
						aa_v ~= t1
					when 2 then
						t1 = aa_v
						t1 <<= 2
						aa_v ~= t1
						aa_v &= mask32
					else
						t1 = aa_v
						t1 >>= 16
						aa_v ~= t1
				end

				t0 = idx
				t0 += 128
				t0 &= 255
				t1 = mem32[mm_p + t0 * 4]
				aa_v += t1
				aa_v &= mask32

				t0 = xv
				t0 >>= 2
				t0 &= 255
				yv = mem32[mm_p + t0 * 4]
				yv += aa_v
				yv += bb_v
				yv &= mask32
				mem32[mm_p + idx * 4] = yv

				t0 = yv
				t0 >>= 10
				t0 &= 255
				bb_v = mem32[mm_p + t0 * 4]
				bb_v += xv
				bb_v &= mask32
				mem32[rsl_p + idx * 4] = bb_v

				idx += 1
			end

			mem32[st_p + IsaacState.aa] = aa_v
			mem32[st_p + IsaacState.bb] = bb_v
			t0 = STATE_WORDS
			mem32[st_p + IsaacState.count] = t0
		end
		ret
	end

// init(st: *IsaacState, seed: *const u32, seed_words: usize)
align 16
init:
	do
		let st_in @ abi.arg0, seed_in @ abi.arg1, nwords_in @ abi.arg2
		let a0 @ abi.arg0
		let idx @ abi.arg3, j @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
		let st_p @ abi.s0, mm_p @ abi.s1, mix_p @ abi.s2, mask32 @ abi.s3, limit @ abi.s4

		if st_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mixv: u32[8]), align 16
			st_p = st_in
			mm_p = st_p
			mm_p += IsaacState.mm
			addr_stack @mix_p, frame.mixv
			movi @mask32, 0xFFFFFFFF

			// Zero aa, bb, cc, count
			t0 = 0
			mem32[st_p + IsaacState.aa] = t0
			mem32[st_p + IsaacState.bb] = t0
			mem32[st_p + IsaacState.cc] = t0
			mem32[st_p + IsaacState.count] = t0

			// Copy up to 256 seed words into randrsl, zero rest and mm
			limit = nwords_in
			if seed_in == 0 then
				limit = 0
			end
			if limit >u STATE_WORDS then
				limit = STATE_WORDS
			end

			idx = 0
			while idx <u limit do
				t0 = mem32[seed_in + idx * 4]
				mem32[st_p + idx * 4] = t0
				t1 = 0
				mem32[mm_p + idx * 4] = t1
				idx += 1
			end
			t0 = 0
			while idx <u STATE_WORDS do
				mem32[st_p + idx * 4] = t0
				mem32[mm_p + idx * 4] = t0
				idx += 1
			end

			// Initialize 8 mix words with golden ratio 0x9e3779b9
			movi @t0, GOLDEN_RATIO
			j = 0
			while j <u 8 do
				mem32[mix_p + j * 4] = t0
				j += 1
			end

			// 4 initial mix rounds
			limit = 0
			while limit <u 4 do
				a0 = mix_p
				invoke _mix
				limit += 1
			end

			// Pass 1: mix randrsl into mm
			limit = 0
			while limit <u STATE_WORDS do
				j = 0
				while j <u 8 do
					idx = limit
					idx += j
					t0 = mem32[mix_p + j * 4]
					t1 = mem32[st_p + idx * 4]
					t0 += t1
					t0 &= mask32
					mem32[mix_p + j * 4] = t0
					j += 1
				end
				a0 = mix_p
				invoke _mix
				j = 0
				while j <u 8 do
					idx = limit
					idx += j
					t0 = mem32[mix_p + j * 4]
					mem32[mm_p + idx * 4] = t0
					j += 1
				end
				limit += 8
			end

			// Pass 2: mix mm into mm
			limit = 0
			while limit <u STATE_WORDS do
				j = 0
				while j <u 8 do
					idx = limit
					idx += j
					t0 = mem32[mix_p + j * 4]
					t1 = mem32[mm_p + idx * 4]
					t0 += t1
					t0 &= mask32
					mem32[mix_p + j * 4] = t0
					j += 1
				end
				a0 = mix_p
				invoke _mix
				j = 0
				while j <u 8 do
					idx = limit
					idx += j
					t0 = mem32[mix_p + j * 4]
					mem32[mm_p + idx * 4] = t0
					j += 1
				end
				limit += 8
			end

			// Fill first result block
			a0 = st_p
			invoke _refill
		end
		ret
	end

// next_u32(st: *IsaacState) -> u32
align 16
next_u32:
	do
		let st_in @ abi.arg0
		let a0 @ abi.arg0
		let rv @ abi.ret0
		let cnt @ abi.t0, idx @ abi.t1
		let st_p @ abi.s0

		if st_in == 0 then
			rv = 0
			ret
		end

		frame save abi.lr, abi.s0, align 16
			st_p = st_in
			cnt = mem32[st_p + IsaacState.count]
			if cnt == 0 then
				a0 = st_p
				invoke _refill
				cnt = STATE_WORDS
			elseif cnt >u STATE_WORDS then
				a0 = st_p
				invoke _refill
				cnt = STATE_WORDS
			end

			idx = STATE_WORDS
			idx -= cnt
			cnt -= 1
			mem32[st_p + IsaacState.count] = cnt
			rv = mem32[st_p + idx * 4]
		end
		ret
	end

// fill_bytes(st: *IsaacState, dst: *u8, len: usize)
align 16
fill_bytes:
	do
		let st_in @ abi.arg0, dst_in @ abi.arg1, len_in @ abi.arg2
		let a0 @ abi.arg0
		let rv @ abi.ret0
		let wv @ abi.t0, bcnt @ abi.t1
		let st_p @ abi.s0, cur @ abi.s1, rem @ abi.s2

		if st_in == 0 then
			ret
		end
		if dst_in == 0 then
			ret
		end
		if len_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			st_p = st_in
			cur = dst_in
			rem = len_in

			while rem >u 0 do
				a0 = st_p
				invoke next_u32
				wv = rv
				bcnt = 4
				if rem <u bcnt then
					bcnt = rem
				end
				while bcnt >u 0 do
					mem8[cur] = wv
					wv >>= 8
					cur += 1
					rem -= 1
					bcnt -= 1
				end
			end
		end
		ret
	end

end
