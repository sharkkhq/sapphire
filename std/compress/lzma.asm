// std/compress/lzma.asm — Layer 1: Freestanding LZMA1, LZMA2 & .xz Container Codec
// Dependencies: std/enc/range_coder.asm, std/enc/transforms.asm, std/hash/crc.asm,
//               std/hash/crc32.asm, std/crypto/sha256.asm
// Zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe.
// Portable multi-target (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`).
// Regions: text

module_version 1, 0, 0

import "std/enc/range_coder.asm" as rc
import "std/enc/transforms.asm" as xform
import "std/hash/crc.asm" as crc
import "std/hash/crc32.asm" as crc32
import "std/crypto/sha256.asm" as sha256

// ============================================================================
// Constants & Probability Table Offsets (u16 indices from probs base)
// ============================================================================

_PROB_INIT        = 1024
_PROB_IS_MATCH    = 0      // 12 * 16 = 192
_PROB_IS_REP      = 192    // 12
_PROB_IS_REP_G0   = 204    // 12
_PROB_IS_REP_G1   = 216    // 12
_PROB_IS_REP_G2   = 228    // 12
_PROB_IS_REP0_LNG = 240    // 12 * 16 = 192
_PROB_POS_SLOT    = 432    // 4 * 64 = 256
_PROB_SPEC_POS    = 688    // 128 (indices 0..113 used)
_PROB_ALIGN       = 816    // 16
_PROB_LEN_BASE    = 832    // choice(1)+choice2(1)+low(128)+mid(128)+high(256) = 514
_PROB_REP_BASE    = 1346   // 514
_PROB_LIT         = 1860   // 0x300 << (lc + lp)

_LEN_CHOICE       = 0
_LEN_CHOICE2      = 1
_LEN_LOW          = 2
_LEN_MID          = 130
_LEN_HIGH         = 258

_HASH_SIZE        = 8192
_HASH_MASK        = 8191
_WIN_MASK         = 65535
_CHAIN_LIMIT      = 16

// ============================================================================
// Public Structs
// ============================================================================

struct LzmaProps, layout=c
	lc: u8
	lp: u8
	pb: u8
	_pad: u8
	dict_size: u32
end

assert LzmaProps.SIZE == 8
assert LzmaProps.ALIGN == 4
assert LzmaProps.lc == 0
assert LzmaProps.lp == 1
assert LzmaProps.pb == 2
assert LzmaProps.dict_size == 4

struct LzmaParams, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	dst_cap: usize
	scratch: ptr
	scratch_len: usize
	props: u32
	dict_size: u32
end

assert LzmaParams.SIZE == 56
assert LzmaParams.ALIGN == 8
assert LzmaParams.src == 0
assert LzmaParams.src_len == 8
assert LzmaParams.dst == 16
assert LzmaParams.dst_cap == 24
assert LzmaParams.scratch == 32
assert LzmaParams.scratch_len == 40
assert LzmaParams.props == 48
assert LzmaParams.dict_size == 52

// ============================================================================
// Internal State Layout (at scratch + 0, 256 bytes)
// ============================================================================

struct _LzmaState, layout=c
	rc_enc:       u8[56]   // +0   rc.RangeEnc
	rc_dec:       u8[40]   // +56  rc.RangeDec
	dst:          u64      // +96
	dst_pos:      u64      // +104
	dst_cap:      u64      // +112
	dict_start:   u64      // +120
	dict_size:    u64      // +128
	unpack_end:   u64      // +136
	probs:        u64      // +144
	hash_head:    u64      // +152
	hash_prev:    u64      // +160
	rep0:         u64      // +168
	rep1:         u64      // +176
	rep2:         u64      // +184
	rep3:         u64      // +192
	state:        u64      // +200
	lc:           u64      // +208
	lp:           u64      // +216
	pb:           u64      // +224
	pb_mask:      u64      // +232
	lp_mask:      u64      // +240
	src_consumed: u64      // +248
end

assert _LzmaState.SIZE == 256

// ============================================================================
// Internal Contracts
// ============================================================================

contract _parse_props
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

contract _reset_probs
	inputs    abi.arg0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

contract _dec_bit_tree
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

contract _dec_rev_bit_tree
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 240
	stack_net 0
end

contract _dec_len
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

contract _lzma_decode_chunk
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 480
	stack_net 0
end

contract _enc_bit_tree
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract _enc_rev_bit_tree
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract _enc_len
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 352
	stack_net 0
end

contract _get_pos_slot
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _lzma_encode_core
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 576
	stack_net 0
end

contract _lzma2_decode_core
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

contract _lzma2_encode_core
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 704
	stack_net 0
end

contract _xz_read_varint
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _xz_write_varint
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// ============================================================================
// Public Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function lzma_scratch_size(lc: u32, lp: u32, dict_size: u32): usize
contract lzma_scratch_size
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function lzma_decode_raw(p: *const LzmaParams): (usize, bool)
contract lzma_decode_raw
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 608
	stack_net 0
end

// hydro: function lzma_decode(p: *const LzmaParams): (usize, bool)
contract lzma_decode
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 608
	stack_net 0
end

// hydro: function lzma_encode(p: *const LzmaParams): (usize, bool)
contract lzma_encode
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 672
	stack_net 0
end

// hydro: function lzma2_decode(p: *const LzmaParams): (usize, bool)
contract lzma2_decode
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 736
	stack_net 0
end

// hydro: function lzma2_encode(p: *const LzmaParams): (usize, bool)
contract lzma2_encode
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 800
	stack_net 0
end

// hydro: function xz_decompress(p: *const LzmaParams): (usize, bool)
contract xz_decompress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 1280
	stack_net 0
end

// hydro: function xz_compress(p: *const LzmaParams): (usize, bool)
contract xz_compress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 960
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// lzma_scratch_size(lc: u32, lp: u32, dict_size: u32) -> usize
// Returns 300032 + (1536 << (lc + lp)), or 0 if lc > 8 or lp > 4.
lzma_scratch_size: // advise:ignore prefix-stutter
	do
		let lc_in @ abi.arg0, lp_in @ abi.arg1
		let sh @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		t0 := lc_in
		t0 <<= 32
		t0 >>= 32
		t1 := lp_in
		t1 <<= 32
		t1 >>= 32
		if t0 >u 8 then
			res = 0
			ret
		end
		if t1 >u 4 then
			res = 0
			ret
		end
		sh := t0
		sh += t1
		res = 1536
		if_arch x86
			if_abi win64_x64
				mov rcx, @sh
			else
			end
			shl @res, cl
		elseif_arch aarch64
			lsl @res, @res, @sh
		end
		// Add 300032 = 293 * 1024
		t0 = 293
		t0 <<= 10
		res += t0
		ret
	end

// _parse_props(st: *_LzmaState, props_byte: u64) -> ok: bool
_parse_props:
	do
		let st @ abi.arg0, d_in @ abi.arg1
		let sh @ abi.arg3
		let d @ abi.t0, pb @ abi.t1, lp @ abi.arg2
		let res @ abi.ret0

		d := d_in
		if d >u 224 then
			res = 0
			ret
		end
		pb = 0
		while d >=u 45 do
			d -= 45
			pb += 1
		end
		lp = 0
		while d >=u 9 do
			d -= 9
			lp += 1
		end
		mem64[st + _LzmaState.lc] = d
		mem64[st + _LzmaState.lp] = lp
		mem64[st + _LzmaState.pb] = pb

		d = 1
		sh := pb
		if_arch x86
			if_abi win64_x64
				mov rcx, @sh
			else
			end
			shl @d, cl
		elseif_arch aarch64
			lsl @d, @d, @sh
		end
		d -= 1
		mem64[st + _LzmaState.pb_mask] = d

		d = 1
		sh := lp
		if_arch x86
			if_abi win64_x64
				mov rcx, @sh
			else
			end
			shl @d, cl
		elseif_arch aarch64
			lsl @d, @d, @sh
		end
		d -= 1
		mem64[st + _LzmaState.lp_mask] = d

		res = 1
		ret
	end

// _reset_probs(st: *_LzmaState)
_reset_probs:
	do
		let st @ abi.arg0
		let probs @ abi.arg1, cnt @ abi.arg2, sh @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		t0 = 0
		mem64[st + _LzmaState.rep0] = t0
		mem64[st + _LzmaState.rep1] = t0
		mem64[st + _LzmaState.rep2] = t0
		mem64[st + _LzmaState.rep3] = t0
		mem64[st + _LzmaState.state] = t0

		probs = mem64[st + _LzmaState.probs]
		sh = mem64[st + _LzmaState.lc]
		t0 = mem64[st + _LzmaState.lp]
		sh += t0
		cnt = 768
		if_arch x86
			if_abi win64_x64
				mov rcx, @sh
			else
			end
			shl @cnt, cl
		elseif_arch aarch64
			lsl @cnt, @cnt, @sh
		end
		cnt += _PROB_LIT

		t0 = 0
		t1 = _PROB_INIT
		while t0 <u cnt do
			sh := t0
			sh <<= 1
			mem16[probs + sh] = t1
			t0 += 1
		end
		ret
	end

// _dec_bit_tree(dec: *RangeDec, probs: *u16, num_bits: u64) -> (sym: u64, ok: bool)
_dec_bit_tree:
	do
		let dec_in @ abi.arg0, probs_in @ abi.arg1, nb_in @ abi.arg2
		let dec @ abi.s0, probs @ abi.s1, nb @ abi.s2, m @ abi.s3, i @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, sh @ abi.arg3
		let t0 @ abi.t0
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ok: u64), align 16
			dec := dec_in
			probs := probs_in
			nb := nb_in
			m = 1
			i = 0
			t0 = 1
			mem64[stack + frame.ok] = t0

			while i <u nb do
				a0 := dec
				a1 := m
				a1 <<= 1
				a1 += probs
				invoke rc.dec_bit
				if r1 == 0 then
					t0 = 0
					mem64[stack + frame.ok] = t0
					break
				end
				m <<= 1
				m |= r0
				i += 1
			end

			t0 = mem64[stack + frame.ok]
			if t0 == 0 then
				r0 = 0
				r1 = 0
			else
				t0 = 1
				sh := nb
				if_arch x86
					if_abi win64_x64
						mov rcx, @sh
					else
					end
					shl @t0, cl
				elseif_arch aarch64
					lsl @t0, @t0, @sh
				end
				m -= t0
				r0 := m
				r1 = 1
			end
		end
		ret
	end

// _dec_rev_bit_tree(dec: *RangeDec, probs: *u16, num_bits: u64) -> (sym: u64, ok: bool)
_dec_rev_bit_tree:
	do
		let dec_in @ abi.arg0, probs_in @ abi.arg1, nb_in @ abi.arg2
		let dec @ abi.s0, probs @ abi.s1, nb @ abi.s2, m @ abi.s3, i @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, sh @ abi.arg3
		let t0 @ abi.t0
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sym: u64, ok: u64), align 16
			dec := dec_in
			probs := probs_in
			nb := nb_in
			m = 1
			i = 0
			t0 = 0
			mem64[stack + frame.sym] = t0
			t0 = 1
			mem64[stack + frame.ok] = t0

			while i <u nb do
				a0 := dec
				a1 := m
				a1 <<= 1
				a1 += probs
				invoke rc.dec_bit
				if r1 == 0 then
					t0 = 0
					mem64[stack + frame.ok] = t0
					break
				end
				m <<= 1
				m |= r0
				if r0 ~= 0 then
					t0 = 1
					sh := i
					if_arch x86
						if_abi win64_x64
							mov rcx, @sh
						else
						end
						shl @t0, cl
					elseif_arch aarch64
						lsl @t0, @t0, @sh
					end
					r0 = mem64[stack + frame.sym]
					r0 |= t0
					mem64[stack + frame.sym] = r0
				end
				i += 1
			end

			t0 = mem64[stack + frame.ok]
			if t0 == 0 then
				r0 = 0
				r1 = 0
			else
				r0 = mem64[stack + frame.sym]
				r1 = 1
			end
		end
		ret
	end

// _dec_len(dec: *RangeDec, lprobs: *u16, pos_state: u64) -> (len: u64, ok: bool)
// Returns actual length in 2..273.
_dec_len:
	do
		let dec_in @ abi.arg0, lp_in @ abi.arg1, ps_in @ abi.arg2
		let dec @ abi.s0, lprobs @ abi.s1, ps @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			dec := dec_in
			lprobs := lp_in
			ps := ps_in

			a0 := dec
			a1 := lprobs
			invoke rc.dec_bit
			if r1 == 0 then
				r0 = 0
				r1 = 0
			elseif r0 == 0 then
				// Low: lprobs + (_LEN_LOW + ps * 8) * 2
				a0 := dec
				a1 := ps
				a1 <<= 4
				a1 += 4
				a1 += lprobs
				a2 = 3
				invoke _dec_bit_tree
				if r1 ~= 0 then
					r0 += 2
				end
			else
				a0 := dec
				a1 := lprobs
				a1 += 2
				invoke rc.dec_bit
				if r1 == 0 then
					r0 = 0
					r1 = 0
				elseif r0 == 0 then
					// Mid: lprobs + (_LEN_MID + ps * 8) * 2 = lprobs + 260 + ps * 16
					a0 := dec
					a1 := ps
					a1 <<= 4
					a1 += 260
					a1 += lprobs
					a2 = 3
					invoke _dec_bit_tree
					if r1 ~= 0 then
						r0 += 10
					end
				else
					// High: lprobs + _LEN_HIGH * 2 = lprobs + 516
					a0 := dec
					a1 := lprobs
					a1 += 516
					a2 = 8
					invoke _dec_bit_tree
					if r1 ~= 0 then
						r0 += 18
					end
				end
			end
		end
		ret
	end

// _lzma_decode_chunk(st: *_LzmaState, allow_eos: u64) -> ok: bool
_lzma_decode_chunk:
	do
		let st_in @ abi.arg0, eos_in @ abi.arg1
		let st @ abi.s0, probs @ abi.s1, dpos @ abi.s2, state @ abi.s3, ps @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, sh @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(allow_eos: u64, ok: u64, mlen: u64, sym: u64, offs: u64, mbyte: u64, lprobs: u64, pslot: u64, nb: u64, rep_tmp: u64), align 16
			st := st_in
			mem64[stack + frame.allow_eos] = eos_in
			probs = mem64[st + _LzmaState.probs]
			dpos = mem64[st + _LzmaState.dst_pos]
			state = mem64[st + _LzmaState.state]
			t0 = 1
			mem64[stack + frame.ok] = t0

			t0 = mem64[st + _LzmaState.unpack_end]
			while dpos <u t0 do
				// pos_state = (dpos - dict_start) & pb_mask? Note: LZMA uses total pos & pb_mask!
				// In LZMA2, dict_pos starts at 0 after dict reset, so (dpos - dict_start) & pb_mask!
				ps := dpos
				t1 = mem64[st + _LzmaState.dict_start]
				ps -= t1
				t1 = mem64[st + _LzmaState.pb_mask]
				ps &= t1

				// Decode is_match[state * 16 + ps]
				a0 := st
				a0 += _LzmaState.rc_dec
				a1 := state
				a1 <<= 4
				a1 += ps
				a1 <<= 1
				a1 += probs
				invoke rc.dec_bit
				if r1 == 0 then
					t0 = 0
					mem64[stack + frame.ok] = t0
					break
				end

				if r0 == 0 then
					// Literal
					t1 = mem64[st + _LzmaState.dst_cap]
					if dpos >=u t1 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					// prev_byte = (dpos == dict_start) ? 0 : dst[dpos - 1]
					t1 = mem64[st + _LzmaState.dict_start]
					if dpos == t1 then
						t0 = 0
					else
						a0 = mem64[st + _LzmaState.dst]
						t1 := dpos
						t1 -= 1
						t0 = mem8[a0 + t1]
					end
					// lit_state = (((dpos - dict_start) & lp_mask) << lc) + (prev_byte >> (8 - lc))
					a1 := dpos
					t1 = mem64[st + _LzmaState.dict_start]
					a1 -= t1
					t1 = mem64[st + _LzmaState.lp_mask]
					a1 &= t1
					sh = mem64[st + _LzmaState.lc]
					if_arch x86
						if_abi win64_x64
							mov rcx, @sh
						else
						end
						shl @a1, cl
					elseif_arch aarch64
						lsl @a1, @a1, @sh
					end
					sh = 8
					t1 = mem64[st + _LzmaState.lc]
					sh -= t1
					if_arch x86
						if_abi win64_x64
							mov rcx, @sh
						else
						end
						shr @t0, cl
					elseif_arch aarch64
						lsr @t0, @t0, @sh
					end
					a1 += t0
					// lprobs = probs + (_PROB_LIT + lit_state * 0x300) * 2
					t0 := a1
					t0 <<= 1
					t0 += a1
					t0 <<= 9
					a0 = _PROB_LIT
					a0 <<= 1
					t0 += a0
					t0 += probs
					mem64[stack + frame.lprobs] = t0

					t0 = 1
					mem64[stack + frame.sym] = t0

					if state <u 7 then
						// Normal literal
						while t0 <u 256 do
							a0 := st
							a0 += _LzmaState.rc_dec
							a1 := t0
							a1 <<= 1
							t1 = mem64[stack + frame.lprobs]
							a1 += t1
							invoke rc.dec_bit
							if r1 == 0 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
							t0 = mem64[stack + frame.sym]
							t0 <<= 1
							t0 |= r0
							mem64[stack + frame.sym] = t0
						end
					else
						// Matched literal: match_byte = dst[dpos - (rep0 + 1)]
						t0 = mem64[st + _LzmaState.rep0]
						t0 += 1
						t1 := dpos
						a0 = mem64[st + _LzmaState.dict_start]
						t1 -= a0
						if t0 >u t1 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						a0 = mem64[st + _LzmaState.dst]
						t1 := dpos
						t1 -= t0
						t0 = mem8[a0 + t1]
						mem64[stack + frame.mbyte] = t0
						t0 = 256
						mem64[stack + frame.offs] = t0

						t0 = mem64[stack + frame.sym]
						while t0 <u 256 do
							t1 = mem64[stack + frame.mbyte]
							t1 <<= 1
							mem64[stack + frame.mbyte] = t1
							a2 = mem64[stack + frame.offs]
							t1 &= a2
							// prob_idx = offs + bit + sym
							a1 := a2
							a1 += t1
							a1 += t0
							a1 <<= 1
							a0 = mem64[stack + frame.lprobs]
							a1 += a0
							mem64[stack + frame.rep_tmp] = t1
							a0 := st
							a0 += _LzmaState.rc_dec
							invoke rc.dec_bit
							if r1 == 0 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
							t0 = mem64[stack + frame.sym]
							t0 <<= 1
							t0 |= r0
							mem64[stack + frame.sym] = t0
							// If decoded bit != match_bit, clear offs to 0
							t1 = mem64[stack + frame.rep_tmp]
							t1 >>= 8
							if r0 ~= t1 then
								a2 = 0
								mem64[stack + frame.offs] = a2
							end
						end
					end

					t0 = mem64[stack + frame.ok]
					if t0 == 0 then
						break
					end
					t0 = mem64[stack + frame.sym]
					t0 &= 0xFF
					a0 = mem64[st + _LzmaState.dst]
					mem8[a0 + dpos] = t0
					dpos += 1
					if state <u 4 then
						state = 0
					elseif state <u 10 then
						state -= 3
					else
						state -= 6
					end
				else
					// Match or Rep: decode is_rep[state]
					a0 := st
					a0 += _LzmaState.rc_dec
					a1 := state
					a1 += _PROB_IS_REP
					a1 <<= 1
					a1 += probs
					invoke rc.dec_bit
					if r1 == 0 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end

					if r0 == 0 then
						// Simple match
						t0 = mem64[st + _LzmaState.rep2]
						mem64[st + _LzmaState.rep3] = t0
						t0 = mem64[st + _LzmaState.rep1]
						mem64[st + _LzmaState.rep2] = t0
						t0 = mem64[st + _LzmaState.rep0]
						mem64[st + _LzmaState.rep1] = t0

						a0 := st
						a0 += _LzmaState.rc_dec
						a1 = _PROB_LEN_BASE
						a1 <<= 1
						a1 += probs
						a2 := ps
						invoke _dec_len
						if r1 == 0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						mem64[stack + frame.mlen] = r0

						if state <u 7 then
							state = 7
						else
							state = 10
						end

						// len_to_pos_state = min(mlen - 2, 3)
						t0 := r0
						t0 -= 2
						if t0 >u 3 then
							t0 = 3
						end
						// pos_slot = _dec_bit_tree(dec, probs + (_PROB_POS_SLOT + t0*64)*2, 6)
						a0 := st
						a0 += _LzmaState.rc_dec
						a1 := t0
						a1 <<= 6
						a1 += _PROB_POS_SLOT
						a1 <<= 1
						a1 += probs
						a2 = 6
						invoke _dec_bit_tree
						if r1 == 0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						mem64[stack + frame.pslot] = r0

						if r0 <u 4 then
							mem64[st + _LzmaState.rep0] = r0
						else
							// num_direct_bits = (pos_slot >> 1) - 1
							t0 := r0
							t0 >>= 1
							t0 -= 1
							mem64[stack + frame.nb] = t0
							// base = (2 | (pos_slot & 1)) << num_direct_bits
							t1 := r0
							t1 &= 1
							t1 |= 2
							sh := t0
							if_arch x86
								if_abi win64_x64
									mov rcx, @sh
								else
								end
								shl @t1, cl
							elseif_arch aarch64
								lsl @t1, @t1, @sh
							end
							mem64[st + _LzmaState.rep0] = t1

							if r0 <u 14 then
								// ReverseBitTree(probs + (_PROB_SPEC_POS + base - pos_slot - 1)*2, nb)
								a1 := t1
								t1 = mem64[stack + frame.pslot]
								a1 -= t1
								a1 -= 1
								a1 += _PROB_SPEC_POS
								a1 <<= 1
								a1 += probs
								a2 := t0
								a0 := st
								a0 += _LzmaState.rc_dec
								invoke _dec_rev_bit_tree
								if r1 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
								t0 = mem64[st + _LzmaState.rep0]
								t0 += r0
								mem64[st + _LzmaState.rep0] = t0
							else
								// Direct bits (nb - 4) << 4 + ReverseBitTree(align, 4)
								a0 := st
								a0 += _LzmaState.rc_dec
								a1 := t0
								a1 -= 4
								invoke rc.dec_direct
								if r1 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
								r0 <<= 4
								t0 = mem64[st + _LzmaState.rep0]
								t0 += r0
								mem64[st + _LzmaState.rep0] = t0

								a0 := st
								a0 += _LzmaState.rc_dec
								a1 = _PROB_ALIGN
								a1 <<= 1
								a1 += probs
								a2 = 4
								invoke _dec_rev_bit_tree
								if r1 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
								t0 = mem64[st + _LzmaState.rep0]
								t0 += r0
								mem64[st + _LzmaState.rep0] = t0
							end
						end

						// Check EOS marker: rep0 == 0xFFFFFFFF
						t0 = mem64[st + _LzmaState.rep0]
						t1 = -1
						t1 >>= 32
						if t0 == t1 then
							t0 = mem64[stack + frame.allow_eos]
							if t0 == 0 then
								t0 = 0
								mem64[stack + frame.ok] = t0
							end
							break
						end
					else
						// Rep match: must have at least 1 byte in dict
						t1 = mem64[st + _LzmaState.dict_start]
						if dpos <=u t1 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						// Decode is_rep_g0[state]
						a0 := st
						a0 += _LzmaState.rc_dec
						a1 := state
						a1 += _PROB_IS_REP_G0
						a1 <<= 1
						a1 += probs
						invoke rc.dec_bit
						if r1 == 0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end

						if r0 == 0 then
							// Decode is_rep0_long[state * 16 + ps]
							a0 := st
							a0 += _LzmaState.rc_dec
							a1 := state
							a1 <<= 4
							a1 += ps
							a1 += _PROB_IS_REP0_LNG
							a1 <<= 1
							a1 += probs
							invoke rc.dec_bit
							if r1 == 0 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
							if r0 == 0 then
								// Short rep (1 byte)
								t0 = 1
								mem64[stack + frame.mlen] = t0
								if state <u 7 then
									state = 9
								else
									state = 11
								end
							else
								t0 = 0
								mem64[stack + frame.mlen] = t0
							end
						else
							// Decode is_rep_g1[state]
							a0 := st
							a0 += _LzmaState.rc_dec
							a1 := state
							a1 += _PROB_IS_REP_G1
							a1 <<= 1
							a1 += probs
							invoke rc.dec_bit
							if r1 == 0 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
							if r0 == 0 then
								t0 = mem64[st + _LzmaState.rep1]
								t1 = mem64[st + _LzmaState.rep0]
								mem64[st + _LzmaState.rep1] = t1
								mem64[st + _LzmaState.rep0] = t0
							else
								// Decode is_rep_g2[state]
								a0 := st
								a0 += _LzmaState.rc_dec
								a1 := state
								a1 += _PROB_IS_REP_G2
								a1 <<= 1
								a1 += probs
								invoke rc.dec_bit
								if r1 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
								if r0 == 0 then
									t0 = mem64[st + _LzmaState.rep2]
									t1 = mem64[st + _LzmaState.rep1]
									mem64[st + _LzmaState.rep2] = t1
									t1 = mem64[st + _LzmaState.rep0]
									mem64[st + _LzmaState.rep1] = t1
									mem64[st + _LzmaState.rep0] = t0
								else
									t0 = mem64[st + _LzmaState.rep3]
									t1 = mem64[st + _LzmaState.rep2]
									mem64[st + _LzmaState.rep3] = t1
									t1 = mem64[st + _LzmaState.rep1]
									mem64[st + _LzmaState.rep2] = t1
									t1 = mem64[st + _LzmaState.rep0]
									mem64[st + _LzmaState.rep1] = t1
									mem64[st + _LzmaState.rep0] = t0
								end
							end
							t0 = 0
							mem64[stack + frame.mlen] = t0
						end

						// If mlen == 0, decode rep length
						t0 = mem64[stack + frame.mlen]
						if t0 == 0 then
							a0 := st
							a0 += _LzmaState.rc_dec
							a1 = _PROB_REP_BASE
							a1 <<= 1
							a1 += probs
							a2 := ps
							invoke _dec_len
							if r1 == 0 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
							mem64[stack + frame.mlen] = r0
							if state <u 7 then
								state = 8
							else
								state = 11
							end
						end
					end

					// Copy match: dist = rep0 + 1, len = mlen
					t0 = mem64[st + _LzmaState.rep0]
					t0 += 1
					t1 := dpos
					a0 = mem64[st + _LzmaState.dict_start]
					t1 -= a0
					if t0 >u t1 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					t1 = mem64[st + _LzmaState.dict_size]
					if t0 >u t1 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end

					a1 = mem64[stack + frame.mlen]
					// Check dst_cap and unpack_end
					a2 = mem64[st + _LzmaState.dst_cap]
					t1 := a2
					t1 -= dpos
					if a1 >u t1 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					a2 = mem64[st + _LzmaState.unpack_end]
					t1 := a2
					t1 -= dpos
					if a1 >u t1 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end

					a0 = mem64[st + _LzmaState.dst]
					a2 := a0
					a2 += dpos
					sh := a2
					sh -= t0
					t1 = 0
					while t1 <u a1 do
						t0 = mem8[sh + t1]
						mem8[a2 + t1] = t0
						t1 += 1
					end
					dpos += a1
				end

				t0 = mem64[st + _LzmaState.unpack_end]
			end

			mem64[st + _LzmaState.dst_pos] = dpos
			mem64[st + _LzmaState.state] = state
			r0 = mem64[stack + frame.ok]
		end
		ret
	end

// _enc_bit_tree(enc: *RangeEnc, probs: *u16, num_bits: u64, sym: u64) -> ok: bool
_enc_bit_tree:
	do
		let enc_in @ abi.arg0, probs_in @ abi.arg1, nb_in @ abi.arg2, sym_in @ abi.arg3
		let enc @ abi.s0, probs @ abi.s1, i @ abi.s2, sym @ abi.s3, m @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, sh @ abi.arg3
		let t0 @ abi.t0
		let res @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ok: u64), align 16
			enc := enc_in
			probs := probs_in
			i := nb_in
			sym := sym_in
			m = 1
			t0 = 1
			mem64[stack + frame.ok] = t0

			while i >u 0 do
				i -= 1
				a2 := sym
				sh := i
				if_arch x86
					if_abi win64_x64
						mov rcx, @sh
					else
					end
					shr @a2, cl
				elseif_arch aarch64
					lsr @a2, @a2, @sh
				end
				a2 &= 1
				a0 := enc
				a1 := m
				a1 <<= 1
				a1 += probs
				m <<= 1
				m |= a2
				invoke rc.enc_bit
				if res == 0 then
					t0 = 0
					mem64[stack + frame.ok] = t0
					break
				end
			end
			res = mem64[stack + frame.ok]
		end
		ret
	end

// _enc_rev_bit_tree(enc: *RangeEnc, probs: *u16, num_bits: u64, sym: u64) -> ok: bool
_enc_rev_bit_tree:
	do
		let enc_in @ abi.arg0, probs_in @ abi.arg1, nb_in @ abi.arg2, sym_in @ abi.arg3
		let enc @ abi.s0, probs @ abi.s1, i @ abi.s2, sym @ abi.s3, m @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0
		let res @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ok: u64), align 16
			enc := enc_in
			probs := probs_in
			i := nb_in
			sym := sym_in
			m = 1
			t0 = 1
			mem64[stack + frame.ok] = t0

			while i >u 0 do
				i -= 1
				a2 := sym
				a2 &= 1
				sym >>= 1
				a0 := enc
				a1 := m
				a1 <<= 1
				a1 += probs
				m <<= 1
				m |= a2
				invoke rc.enc_bit
				if res == 0 then
					t0 = 0
					mem64[stack + frame.ok] = t0
					break
				end
			end
			res = mem64[stack + frame.ok]
		end
		ret
	end

// _enc_len(enc: *RangeEnc, lprobs: *u16, pos_state: u64, len: u64) -> ok: bool
// len is actual length in 2..273.
_enc_len:
	do
		let enc_in @ abi.arg0, lp_in @ abi.arg1, ps_in @ abi.arg2, len_in @ abi.arg3
		let enc @ abi.s0, lprobs @ abi.s1, ps @ abi.s2, len @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			enc := enc_in
			lprobs := lp_in
			ps := ps_in
			len := len_in
			len -= 2

			if len <u 8 then
				a0 := enc
				a1 := lprobs
				a2 = 0
				invoke rc.enc_bit
				if res ~= 0 then
					a0 := enc
					a1 := ps
					a1 <<= 4
					a1 += 4
					a1 += lprobs
					a2 = 3
					a3 := len
					invoke _enc_bit_tree
				end
			elseif len <u 16 then
				a0 := enc
				a1 := lprobs
				a2 = 1
				invoke rc.enc_bit
				if res ~= 0 then
					a0 := enc
					a1 := lprobs
					a1 += 2
					a2 = 0
					invoke rc.enc_bit
				end
				if res ~= 0 then
					a0 := enc
					a1 := ps
					a1 <<= 4
					a1 += 260
					a1 += lprobs
					a2 = 3
					a3 := len
					a3 -= 8
					invoke _enc_bit_tree
				end
			else
				a0 := enc
				a1 := lprobs
				a2 = 1
				invoke rc.enc_bit
				if res ~= 0 then
					a0 := enc
					a1 := lprobs
					a1 += 2
					a2 = 1
					invoke rc.enc_bit
				end
				if res ~= 0 then
					a0 := enc
					a1 := lprobs
					a1 += 516
					a2 = 8
					a3 := len
					a3 -= 16
					invoke _enc_bit_tree
				end
			end
		end
		ret
	end

// _get_pos_slot(dist_minus_1: u64) -> slot: u64 (0..63)
_get_pos_slot:
	do
		let d_in @ abi.arg0
		let d @ abi.t0, msb @ abi.t1, tmp @ abi.arg1, sh @ abi.arg3
		let res @ abi.ret0

		d := d_in
		if d <u 4 then
			res := d
			ret
		end
		msb = 0
		tmp := d
		while tmp >u 1 do
			tmp >>= 1
			msb += 1
		end
		sh := msb
		sh -= 1
		tmp := d
		if_arch x86
			if_abi win64_x64
				mov rcx, @sh
			else
			end
			shr @tmp, cl
		elseif_arch aarch64
			lsr @tmp, @tmp, @sh
		end
		tmp &= 1
		res := msb
		res <<= 1
		res |= tmp
		ret
	end

// _lzma_encode_core(st: *_LzmaState, src: ptr, slen: u64, write_eos: u64) -> (out_len: u64, ok: bool)
// Expects st->rc_enc initialized, st->probs reset, st->hash_head & st->hash_prev set.
_lzma_encode_core:
	do
		let st_in @ abi.arg0, src_in @ abi.arg1, slen_in @ abi.arg2, eos_in @ abi.arg3
		let st @ abi.s0, src @ abi.s1, slen @ abi.s2, pos @ abi.s3, state @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(write_eos: u64, ok: u64, ps: u64, best_len: u64, best_dist: u64, rep_len: u64, rep_idx: u64, steps: u64, cand: u64, lprobs: u64, mbyte: u64, offs: u64, sym: u64, pslot: u64, nb: u64, cur_byte: u64), align 16
			st := st_in
			src := src_in
			slen := slen_in
			mem64[stack + frame.write_eos] = eos_in
			t0 = 1
			mem64[stack + frame.ok] = t0

			// Zero hash_head[0..8191]
			a0 = mem64[st + _LzmaState.hash_head]
			pos = 0
			t0 = 0
			a1 = 1
			a1 <<= 13
			while pos <u a1 do
				t1 := pos
				t1 <<= 2
				mem32[a0 + t1] = t0
				pos += 1
			end

			pos = 0
			state = mem64[st + _LzmaState.state]

			while pos <u slen do
				t0 = mem64[stack + frame.ok]
				if t0 == 0 then
					break
				end

				t0 := pos
				t1 = mem64[st + _LzmaState.pb_mask]
				t0 &= t1
				mem64[stack + frame.ps] = t0

				t0 = 0
				mem64[stack + frame.best_len] = t0
				mem64[stack + frame.best_dist] = t0
				mem64[stack + frame.rep_len] = t0
				mem64[stack + frame.rep_idx] = t0

				// 1. Check rep0..rep3 matches if pos > 0
				if pos >u 0 then
					a0 = 0
					while a0 <u 4 do
						a1 := a0
						a1 <<= 3
						a1 += _LzmaState.rep0
						a2 = mem64[st + a1]
						a2 += 1
						if a2 <=u pos then
							// Compare up to min(273, slen - pos)
							a3 := slen
							a3 -= pos
							if a3 >u 273 then
								a3 = 273
							end
							t0 = 0
							while t0 <u a3 do
								t1 := pos
								t1 -= a2
								t1 += t0
								t1 = mem8[src + t1]
								a1 := pos
								a1 += t0
								a1 = mem8[src + a1]
								if t1 ~= a1 then
									break
								end
								t0 += 1
							end
							t1 = mem64[stack + frame.rep_len]
							if t0 >u t1 then
								mem64[stack + frame.rep_len] = t0
								mem64[stack + frame.rep_idx] = a0
							end
						end
						a0 += 1
					end
				end

				// 2. Hash-chain match finder (if slen - pos >= 3)
				t0 := slen
				t0 -= pos
				if t0 >=u 3 then
					t0 = mem8[src + pos]
					t1 := pos
					t1 += 1
					a0 = mem8[src + t1]
					t1 += 1
					a1 = mem8[src + t1]
					t0 <<= 5
					t0 ^= a0
					t0 <<= 5
					t0 ^= a1
					t0 &= _HASH_MASK
					t0 <<= 2

					a2 = mem64[st + _LzmaState.hash_head]
					a3 = mem64[st + _LzmaState.hash_prev]
					a0 = mem32[a2 + t0]
					t1 := pos
					t1 &= _WIN_MASK
					t1 <<= 2
					mem32[a3 + t1] = a0
					t1 := pos
					t1 += 1
					mem32[a2 + t0] = t1

					// Search chain if rep_len < 32
					t0 = mem64[stack + frame.rep_len]
					if t0 <u 32 then
						mem64[stack + frame.cand] = a0
						t0 = _CHAIN_LIMIT
						mem64[stack + frame.steps] = t0

						while a0 ~= 0 do
							t0 = mem64[stack + frame.steps]
							if t0 == 0 then
								break
							end
							t0 -= 1
							mem64[stack + frame.steps] = t0

							a0 -= 1
							if a0 >=u pos then
								break
							end
							a1 := pos
							a1 -= a0
							t0 = mem64[st + _LzmaState.dict_size]
							if a1 >u t0 then
								break
							end
							t0 = 1
							t0 <<= 16
							if a1 >u t0 then
								break
							end

							a2 := slen
							a2 -= pos
							if a2 >u 273 then
								a2 = 273
							end
							a3 = 0
							while a3 <u a2 do
								t0 := a0
								t0 += a3
								t0 = mem8[src + t0]
								t1 := pos
								t1 += a3
								t1 = mem8[src + t1]
								if t0 ~= t1 then
									break
								end
								a3 += 1
							end
							if a3 >=u 3 then
								t0 = mem64[stack + frame.best_len]
								if a3 >u t0 then
									mem64[stack + frame.best_len] = a3
									mem64[stack + frame.best_dist] = a1
									if a3 >=u 64 then
										break
									end
								end
							end

							t0 := a0
							t0 &= _WIN_MASK
							t0 <<= 2
							a2 = mem64[st + _LzmaState.hash_prev]
							a0 = mem32[a2 + t0]
							mem64[stack + frame.cand] = a0
						end
					end
				end

				// 3. Choose coding mode:
				//    - Long rep if rep_len >= 2 and (rep_len >= best_len or best_len < 3)
				//    - Else simple match if best_len >= 3
				//    - Else short rep if pos > 0 and rep0+1 <= pos and src[pos] == src[pos-(rep0+1)]
				//    - Else literal
				t0 = mem64[stack + frame.rep_len]
				t1 = mem64[stack + frame.best_len]
				a0 = 0
				if t0 >=u 2 then
					if t0 >=u t1 then
						a0 = 1
					elseif t1 <u 3 then
						a0 = 1
					end
				end

				if a0 ~= 0 then
					// Encode Long Rep (rep_idx, rep_len)
					a0 := st
					a1 := state
					a1 <<= 4
					t0 = mem64[stack + frame.ps]
					a1 += t0
					a1 <<= 1
					t0 = mem64[st + _LzmaState.probs]
					a1 += t0
					a2 = 1
					invoke rc.enc_bit
					if r0 == 0 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end

					a0 := st
					a1 := state
					a1 += _PROB_IS_REP
					a1 <<= 1
					t0 = mem64[st + _LzmaState.probs]
					a1 += t0
					a2 = 1
					invoke rc.enc_bit
					if r0 == 0 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end

					t1 = mem64[stack + frame.rep_idx]
					if t1 == 0 then
						a0 := st
						a1 := state
						a1 += _PROB_IS_REP_G0
						a1 <<= 1
						t0 = mem64[st + _LzmaState.probs]
						a1 += t0
						a2 = 0
						invoke rc.enc_bit
						if r0 == 0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						a0 := st
						a1 := state
						a1 <<= 4
						t0 = mem64[stack + frame.ps]
						a1 += t0
						a1 += _PROB_IS_REP0_LNG
						a1 <<= 1
						t0 = mem64[st + _LzmaState.probs]
						a1 += t0
						a2 = 1
						invoke rc.enc_bit
						if r0 == 0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
					else
						a0 := st
						a1 := state
						a1 += _PROB_IS_REP_G0
						a1 <<= 1
						t0 = mem64[st + _LzmaState.probs]
						a1 += t0
						a2 = 1
						invoke rc.enc_bit
						if r0 == 0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						t1 = mem64[stack + frame.rep_idx]
						if t1 == 1 then
							a0 := st
							a1 := state
							a1 += _PROB_IS_REP_G1
							a1 <<= 1
							t0 = mem64[st + _LzmaState.probs]
							a1 += t0
							a2 = 0
							invoke rc.enc_bit
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
							t0 = mem64[st + _LzmaState.rep1]
							t1 = mem64[st + _LzmaState.rep0]
							mem64[st + _LzmaState.rep1] = t1
							mem64[st + _LzmaState.rep0] = t0
						else
							a0 := st
							a1 := state
							a1 += _PROB_IS_REP_G1
							a1 <<= 1
							t0 = mem64[st + _LzmaState.probs]
							a1 += t0
							a2 = 1
							invoke rc.enc_bit
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
							t1 = mem64[stack + frame.rep_idx]
							if t1 == 2 then
								a0 := st
								a1 := state
								a1 += _PROB_IS_REP_G2
								a1 <<= 1
								t0 = mem64[st + _LzmaState.probs]
								a1 += t0
								a2 = 0
								invoke rc.enc_bit
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
								t0 = mem64[st + _LzmaState.rep2]
								t1 = mem64[st + _LzmaState.rep1]
								mem64[st + _LzmaState.rep2] = t1
								t1 = mem64[st + _LzmaState.rep0]
								mem64[st + _LzmaState.rep1] = t1
								mem64[st + _LzmaState.rep0] = t0
							else
								a0 := st
								a1 := state
								a1 += _PROB_IS_REP_G2
								a1 <<= 1
								t0 = mem64[st + _LzmaState.probs]
								a1 += t0
								a2 = 1
								invoke rc.enc_bit
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
								t0 = mem64[st + _LzmaState.rep3]
								t1 = mem64[st + _LzmaState.rep2]
								mem64[st + _LzmaState.rep3] = t1
								t1 = mem64[st + _LzmaState.rep1]
								mem64[st + _LzmaState.rep2] = t1
								t1 = mem64[st + _LzmaState.rep0]
								mem64[st + _LzmaState.rep1] = t1
								mem64[st + _LzmaState.rep0] = t0
							end
						end
					end

					// Encode rep length
					a0 := st
					a1 = _PROB_REP_BASE
					a1 <<= 1
					t0 = mem64[st + _LzmaState.probs]
					a1 += t0
					a2 = mem64[stack + frame.ps]
					a3 = mem64[stack + frame.rep_len]
					invoke _enc_len
					if r0 == 0 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					if state <u 7 then
						state = 8
					else
						state = 11
					end
					t0 = mem64[stack + frame.rep_len]
					pos += t0
				elseif t1 >=u 3 then
					// Encode Simple Match (best_dist - 1, best_len)
					a0 := st
					a1 := state
					a1 <<= 4
					t0 = mem64[stack + frame.ps]
					a1 += t0
					a1 <<= 1
					t0 = mem64[st + _LzmaState.probs]
					a1 += t0
					a2 = 1
					invoke rc.enc_bit
					if r0 == 0 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end

					a0 := st
					a1 := state
					a1 += _PROB_IS_REP
					a1 <<= 1
					t0 = mem64[st + _LzmaState.probs]
					a1 += t0
					a2 = 0
					invoke rc.enc_bit
					if r0 == 0 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end

					if state <u 7 then
						state = 7
					else
						state = 10
					end

					a0 := st
					a1 = _PROB_LEN_BASE
					a1 <<= 1
					t0 = mem64[st + _LzmaState.probs]
					a1 += t0
					a2 = mem64[stack + frame.ps]
					a3 = mem64[stack + frame.best_len]
					invoke _enc_len
					if r0 == 0 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end

					// Update rep history: d = best_dist - 1
					t0 = mem64[st + _LzmaState.rep2]
					mem64[st + _LzmaState.rep3] = t0
					t0 = mem64[st + _LzmaState.rep1]
					mem64[st + _LzmaState.rep2] = t0
					t0 = mem64[st + _LzmaState.rep0]
					mem64[st + _LzmaState.rep1] = t0
					t0 = mem64[stack + frame.best_dist]
					t0 -= 1
					mem64[st + _LzmaState.rep0] = t0

					// pos_slot = _get_pos_slot(d)
					a0 := t0
					invoke _get_pos_slot
					mem64[stack + frame.pslot] = r0

					// len_to_pos_state = min(best_len - 2, 3)
					t0 = mem64[stack + frame.best_len]
					t0 -= 2
					if t0 >u 3 then
						t0 = 3
					end
					a0 := st
					a1 := t0
					a1 <<= 6
					a1 += _PROB_POS_SLOT
					a1 <<= 1
					t1 = mem64[st + _LzmaState.probs]
					a1 += t1
					a2 = 6
					a3 = mem64[stack + frame.pslot]
					invoke _enc_bit_tree
					if r0 == 0 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end

					t0 = mem64[stack + frame.pslot]
					if t0 >=u 4 then
						t1 := t0
						t1 >>= 1
						t1 -= 1
						mem64[stack + frame.nb] = t1
						// base = (2 | (pslot & 1)) << nb
						a1 := t0
						a1 &= 1
						a1 |= 2
						a3 := t1
						if_arch x86
							if_abi win64_x64
								mov rcx, @a3
							else
							end
							shl @a1, cl
						elseif_arch aarch64
							lsl @a1, @a1, @a3
						end
						// dist_reduced = rep0 - base
						a2 = mem64[st + _LzmaState.rep0]
						a2 -= a1

						if t0 <u 14 then
							// _enc_rev_bit_tree(enc, probs + (_PROB_SPEC_POS + base - pslot - 1)*2, nb, dist_reduced)
							a0 := st
							a1 -= t0
							a1 -= 1
							a1 += _PROB_SPEC_POS
							a1 <<= 1
							t0 = mem64[st + _LzmaState.probs]
							a1 += t0
							a3 := a2
							a2 := t1
							invoke _enc_rev_bit_tree
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
						else
							// Direct bits (dist_reduced >> 4, nb - 4) + align (dist_reduced & 15, 4)
							mem64[stack + frame.cand] = a2
							a0 := st
							a1 := a2
							a1 >>= 4
							a2 := t1
							a2 -= 4
							invoke rc.enc_direct
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
							a0 := st
							a1 = _PROB_ALIGN
							a1 <<= 1
							t0 = mem64[st + _LzmaState.probs]
							a1 += t0
							a2 = 4
							a3 = mem64[stack + frame.cand]
							a3 &= 15
							invoke _enc_rev_bit_tree
							if r0 == 0 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
						end
					end

					// Insert intermediate hash positions (up to 16)
					t0 = 1
					mem64[stack + frame.steps] = t0
					t1 = mem64[stack + frame.best_len]
					if t1 >u 16 then
						t1 = 16
					end
					mem64[stack + frame.cand] = t1
					while t0 <u t1 do
						a0 := pos
						a0 += t0
						a1 := slen
						a1 -= a0
						if a1 <u 3 then
							break
						end
						a2 = mem8[src + a0]
						a1 := a0
						a1 += 1
						a3 = mem8[src + a1]
						a1 += 1
						t1 = mem8[src + a1]
						a2 <<= 5
						a2 ^= a3
						a2 <<= 5
						a2 ^= t1
						a2 &= _HASH_MASK
						a2 <<= 2
						a3 = mem64[st + _LzmaState.hash_head]
						t1 = mem32[a3 + a2]
						a1 := a0
						a1 &= _WIN_MASK
						a1 <<= 2
						a3 = mem64[st + _LzmaState.hash_prev]
						mem32[a3 + a1] = t1
						a3 = mem64[st + _LzmaState.hash_head]
						a0 += 1
						mem32[a3 + a2] = a0
						t0 = mem64[stack + frame.steps]
						t0 += 1
						mem64[stack + frame.steps] = t0
						t1 = mem64[stack + frame.cand]
					end
					t0 = mem64[stack + frame.best_len]
					pos += t0
				else
					// Check Short Rep0 (1 byte)
					a0 = 0
					if pos >u 0 then
						t0 = mem64[st + _LzmaState.rep0]
						t0 += 1
						if t0 <=u pos then
							t1 := pos
							t1 -= t0
							t1 = mem8[src + t1]
							a1 = mem8[src + pos]
							if t1 == a1 then
								a0 = 1
							end
						end
					end

					if a0 ~= 0 then
						// Encode Short Rep0: is_match=1, is_rep=1, is_rep_g0=0, is_rep0_long=0
						a0 := st
						a1 := state
						a1 <<= 4
						t0 = mem64[stack + frame.ps]
						a1 += t0
						a1 <<= 1
						t0 = mem64[st + _LzmaState.probs]
						a1 += t0
						a2 = 1
						invoke rc.enc_bit
						if r0 == 0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						a0 := st
						a1 := state
						a1 += _PROB_IS_REP
						a1 <<= 1
						t0 = mem64[st + _LzmaState.probs]
						a1 += t0
						a2 = 1
						invoke rc.enc_bit
						if r0 == 0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						a0 := st
						a1 := state
						a1 += _PROB_IS_REP_G0
						a1 <<= 1
						t0 = mem64[st + _LzmaState.probs]
						a1 += t0
						a2 = 0
						invoke rc.enc_bit
						if r0 == 0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						a0 := st
						a1 := state
						a1 <<= 4
						t0 = mem64[stack + frame.ps]
						a1 += t0
						a1 += _PROB_IS_REP0_LNG
						a1 <<= 1
						t0 = mem64[st + _LzmaState.probs]
						a1 += t0
						a2 = 0
						invoke rc.enc_bit
						if r0 == 0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						if state <u 7 then
							state = 9
						else
							state = 11
						end
						pos += 1
					else
						// Encode Literal
						a0 := st
						a1 := state
						a1 <<= 4
						t0 = mem64[stack + frame.ps]
						a1 += t0
						a1 <<= 1
						t0 = mem64[st + _LzmaState.probs]
						a1 += t0
						a2 = 0
						invoke rc.enc_bit
						if r0 == 0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end

						t0 = mem8[src + pos]
						mem64[stack + frame.cur_byte] = t0

						if pos == 0 then
							t0 = 0
						else
							t1 := pos
							t1 -= 1
							t0 = mem8[src + t1]
						end
						a1 := pos
						t1 = mem64[st + _LzmaState.lp_mask]
						a1 &= t1
						a3 = mem64[st + _LzmaState.lc]
						if_arch x86
							if_abi win64_x64
								mov rcx, @a3
							else
							end
							shl @a1, cl
						elseif_arch aarch64
							lsl @a1, @a1, @a3
						end
						a3 = 8
						t1 = mem64[st + _LzmaState.lc]
						a3 -= t1
						if_arch x86
							if_abi win64_x64
								mov rcx, @a3
							else
							end
							shr @t0, cl
						elseif_arch aarch64
							lsr @t0, @t0, @a3
						end
						a1 += t0
						t0 := a1
						t0 <<= 1
						t0 += a1
						t0 <<= 9
						a0 = _PROB_LIT
						a0 <<= 1
						t0 += a0
						a0 = mem64[st + _LzmaState.probs]
						t0 += a0
						mem64[stack + frame.lprobs] = t0

						t0 = 1
						mem64[stack + frame.sym] = t0
						t0 = 8
						mem64[stack + frame.steps] = t0

						if state <u 7 then
							while t0 >u 0 do
								t0 -= 1
								mem64[stack + frame.steps] = t0
								a2 = mem64[stack + frame.cur_byte]
								a3 := t0
								if_arch x86
									if_abi win64_x64
										mov rcx, @a3
									else
									end
									shr @a2, cl
								elseif_arch aarch64
									lsr @a2, @a2, @a3
								end
								a2 &= 1
								t1 = mem64[stack + frame.sym]
								a1 := t1
								a1 <<= 1
								a0 = mem64[stack + frame.lprobs]
								a1 += a0
								t1 <<= 1
								t1 |= a2
								mem64[stack + frame.sym] = t1
								a0 := st
								invoke rc.enc_bit
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
								t0 = mem64[stack + frame.steps]
							end
						else
							t1 = mem64[st + _LzmaState.rep0]
							t1 += 1
							a0 := pos
							a0 -= t1
							t1 = mem8[src + a0]
							mem64[stack + frame.mbyte] = t1
							t1 = 256
							mem64[stack + frame.offs] = t1

							while t0 >u 0 do
								t0 -= 1
								mem64[stack + frame.steps] = t0
								a2 = mem64[stack + frame.cur_byte]
								a3 := t0
								if_arch x86
									if_abi win64_x64
										mov rcx, @a3
									else
									end
									shr @a2, cl
								elseif_arch aarch64
									lsr @a2, @a2, @a3
								end
								a2 &= 1

								t1 = mem64[stack + frame.mbyte]
								t1 <<= 1
								mem64[stack + frame.mbyte] = t1
								a0 = mem64[stack + frame.offs]
								t1 &= a0
								mem64[stack + frame.cand] = t1

								a1 := a0
								a1 += t1
								t1 = mem64[stack + frame.sym]
								a1 += t1
								a1 <<= 1
								a0 = mem64[stack + frame.lprobs]
								a1 += a0
								t1 <<= 1
								t1 |= a2
								mem64[stack + frame.sym] = t1
								mem64[stack + frame.pslot] = a2

								a0 := st
								invoke rc.enc_bit
								if r0 == 0 then
									t0 = 0
									mem64[stack + frame.ok] = t0
									break
								end
								t1 = mem64[stack + frame.cand]
								t1 >>= 8
								a2 = mem64[stack + frame.pslot]
								if a2 ~= t1 then
									a0 = 0
									mem64[stack + frame.offs] = a0
								end
								t0 = mem64[stack + frame.steps]
							end
						end

						t0 = mem64[stack + frame.ok]
						if t0 == 0 then
							break
						end
						if state <u 4 then
							state = 0
						elseif state <u 10 then
							state -= 3
						else
							state -= 6
						end
						pos += 1
					end
				end
			end

			mem64[st + _LzmaState.state] = state
			t0 = mem64[stack + frame.ok]
			if t0 == 0 then
				r0 = 0
				r1 = 0
			else
				// Optional EOS marker (is_match=1, is_rep=0, len=2, pos_slot=63, direct=26 ones, align=15)
				t0 = mem64[stack + frame.write_eos]
				if t0 ~= 0 then
					t0 := pos
					t1 = mem64[st + _LzmaState.pb_mask]
					t0 &= t1
					mem64[stack + frame.ps] = t0

					a0 := st
					a1 := state
					a1 <<= 4
					a1 += t0
					a1 <<= 1
					t1 = mem64[st + _LzmaState.probs]
					a1 += t1
					a2 = 1
					invoke rc.enc_bit
					if r0 ~= 0 then
						a0 := st
						a1 := state
						a1 += _PROB_IS_REP
						a1 <<= 1
						t1 = mem64[st + _LzmaState.probs]
						a1 += t1
						a2 = 0
						invoke rc.enc_bit
					end
					if r0 ~= 0 then
						a0 := st
						a1 = _PROB_LEN_BASE
						a1 <<= 1
						t1 = mem64[st + _LzmaState.probs]
						a1 += t1
						a2 = mem64[stack + frame.ps]
						a3 = 2
						invoke _enc_len
					end
					if r0 ~= 0 then
						a0 := st
						a1 = _PROB_POS_SLOT
						a1 <<= 1
						t1 = mem64[st + _LzmaState.probs]
						a1 += t1
						a2 = 6
						a3 = 63
						invoke _enc_bit_tree
					end
					if r0 ~= 0 then
						a0 := st
						a1 = 1
						a1 <<= 26
						a1 -= 1
						a2 = 26
						invoke rc.enc_direct
					end
					if r0 ~= 0 then
						a0 := st
						a1 = _PROB_ALIGN
						a1 <<= 1
						t1 = mem64[st + _LzmaState.probs]
						a1 += t1
						a2 = 4
						a3 = 15
						invoke _enc_rev_bit_tree
					end
					if r0 == 0 then
						t0 = 0
						mem64[stack + frame.ok] = t0
					end
				end

				t0 = mem64[stack + frame.ok]
				if t0 == 0 then
					r0 = 0
					r1 = 0
				else
					a0 := st
					invoke rc.enc_finish
				end
			end
		end
		ret
	end

// ============================================================================
// Public LZMA1 Functions
// ============================================================================

// lzma_decode_raw(p: *const LzmaParams) -> (out_len: usize, ok: bool)
// Decodes raw LZMA1 stream using p.props and p.dict_size until EOS marker or dst_cap.
lzma_decode_raw: // advise:ignore prefix-stutter
	do
		let p_in @ abi.arg0
		let p @ abi.s0, st @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, sh @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		t1 = mem64[p_in + LzmaParams.dst_cap]
		if t1 >u 0 then
			t0 = mem64[p_in + LzmaParams.dst]
			if t0 == 0 then
				r0 = 0
				r1 = 0
				ret
			end
		end

		frame save abi.lr, abi.s0, abi.s1, align 16
			p := p_in
			st = mem64[p + LzmaParams.scratch]
			t1 = mem64[p + LzmaParams.scratch_len]
			if st == 0 then
				r0 = 0
				r1 = 0
			elseif t1 <u 256 then
				r0 = 0
				r1 = 0
			else
				a0 := st
				a1 = mem32[p + LzmaParams.props]
				invoke _parse_props
				if r0 == 0 then
					r0 = 0
					r1 = 0
				else
					// Check scratch_len >= 3976 + (1536 << (lc + lp))
					sh = mem64[st + _LzmaState.lc]
					t0 = mem64[st + _LzmaState.lp]
					sh += t0
					t0 = 1536
					if_arch x86
						if_abi win64_x64
							mov rcx, @sh
						else
						end
						shl @t0, cl
					elseif_arch aarch64
						lsl @t0, @t0, @sh
					end
					t0 += 3976
					t1 = mem64[p + LzmaParams.scratch_len]
					if t1 <u t0 then
						r0 = 0
						r1 = 0
					else
						t0 := st
						t0 += 256
						mem64[st + _LzmaState.probs] = t0
						a0 := st
						invoke _reset_probs

						t0 = mem64[p + LzmaParams.dst]
						t1 = mem64[p + LzmaParams.dst_cap]
						mem64[st + _LzmaState.dst] = t0
						mem64[st + _LzmaState.dst_cap] = t1
						t0 = 0
						mem64[st + _LzmaState.dst_pos] = t0
						mem64[st + _LzmaState.dict_start] = t0
						t0 = mem32[p + LzmaParams.dict_size]
						t1 = 1
						t1 <<= 12
						if t0 <u t1 then
							t0 := t1
						end
						mem64[st + _LzmaState.dict_size] = t0
						t0 = -1
						mem64[st + _LzmaState.unpack_end] = t0

						a0 := st
						a0 += _LzmaState.rc_dec
						a1 = mem64[p + LzmaParams.src]
						a2 = mem64[p + LzmaParams.src_len]
						invoke rc.dec_init
						if r0 == 0 then
							r0 = 0
							r1 = 0
						else
							a0 := st
							a1 = 1
							invoke _lzma_decode_chunk
							if r0 == 0 then
								r0 = 0
								r1 = 0
							else
								t0 = mem32[st + _LzmaState.rc_dec + rc.RangeDec.code]
								if t0 ~= 0 then
									r0 = 0
									r1 = 0
								else
									r0 = mem64[st + _LzmaState.dst_pos]
									r1 = 1
								end
							end
						end
					end
				end
			end
		end
		ret
	end

// lzma_decode(p: *const LzmaParams) -> (out_len: usize, ok: bool)
// Decodes standard 13-byte .lzma header + LZMA1 stream (known size or 0xFFFFFFFFFFFFFFFF EOS).
lzma_decode: // advise:ignore prefix-stutter
	do
		let p_in @ abi.arg0
		let p @ abi.s0, st @ abi.s1, src @ abi.s2, slen @ abi.s3, usize_hdr @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, sh @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		t1 = mem64[p_in + LzmaParams.dst_cap]
		if t1 >u 0 then
			t0 = mem64[p_in + LzmaParams.dst]
			if t0 == 0 then
				r0 = 0
				r1 = 0
				ret
			end
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			p := p_in
			src = mem64[p + LzmaParams.src]
			slen = mem64[p + LzmaParams.src_len]
			st = mem64[p + LzmaParams.scratch]
			t1 = mem64[p + LzmaParams.scratch_len]

			if src == 0 then
				r0 = 0
				r1 = 0
			elseif slen <u 18 then
				// 13-byte header + minimum 5-byte range coder init
				r0 = 0
				r1 = 0
			elseif st == 0 then
				r0 = 0
				r1 = 0
			elseif t1 <u 256 then
				r0 = 0
				r1 = 0
			else
				// Byte 0: props
				a0 := st
				a1 = mem8[src]
				invoke _parse_props
				if r0 == 0 then
					r0 = 0
					r1 = 0
				else
					// Check scratch size
					sh = mem64[st + _LzmaState.lc]
					t0 = mem64[st + _LzmaState.lp]
					sh += t0
					t0 = 1536
					if_arch x86
						if_abi win64_x64
							mov rcx, @sh
						else
						end
						shl @t0, cl
					elseif_arch aarch64
						lsl @t0, @t0, @sh
					end
					t0 += 3976
					t1 = mem64[p + LzmaParams.scratch_len]
					if t1 <u t0 then
						r0 = 0
						r1 = 0
					else
						// Bytes 1..4: dict_size (LE u32)
						t0 = mem32[src + 1]
						t1 = 1
						t1 <<= 12
						if t0 <u t1 then
							t0 := t1
						end
						mem64[st + _LzmaState.dict_size] = t0

						// Bytes 5..12: unpack_size (LE u64, -1 = unknown/EOS)
						usize_hdr = mem64[src + 5]
						t1 = mem64[p + LzmaParams.dst_cap]
						t0 = -1
						if usize_hdr ~= t0 then
							if usize_hdr >u t1 then
								r0 = 0
								r1 = 0
							else
								t0 = 1
							end
						else
							t0 = 1
						end

						if t0 ~= 1 then
							r0 = 0
							r1 = 0
						else
							t0 := st
							t0 += 256
							mem64[st + _LzmaState.probs] = t0
							a0 := st
							invoke _reset_probs

							t0 = mem64[p + LzmaParams.dst]
							t1 = mem64[p + LzmaParams.dst_cap]
							mem64[st + _LzmaState.dst] = t0
							mem64[st + _LzmaState.dst_cap] = t1
							t0 = 0
							mem64[st + _LzmaState.dst_pos] = t0
							mem64[st + _LzmaState.dict_start] = t0
							mem64[st + _LzmaState.unpack_end] = usize_hdr

							a0 := st
							a0 += _LzmaState.rc_dec
							a1 := src
							a1 += 13
							a2 := slen
							a2 -= 13
							invoke rc.dec_init
							if r0 == 0 then
								r0 = 0
								r1 = 0
							elseif usize_hdr == 0 then
								r0 = 0
								r1 = 1
							else
								a0 := st
								a1 = 1
								invoke _lzma_decode_chunk
								if r0 == 0 then
									r0 = 0
									r1 = 0
								else
									r0 = mem64[st + _LzmaState.dst_pos]
									t0 = -1
									if usize_hdr ~= t0 then
										if r0 ~= usize_hdr then
											r0 = 0
											r1 = 0
										else
											r1 = 1
										end
									else
										// Unknown size: verify range coder finished cleanly (code == 0)
										t1 = mem32[st + _LzmaState.rc_dec + rc.RangeDec.code]
										if t1 ~= 0 then
											r0 = 0
											r1 = 0
										else
											r1 = 1
										end
									end
								end
							end
						end
					end
				end
			end
		end
		ret
	end

// lzma_encode(p: *const LzmaParams) -> (out_len: usize, ok: bool)
// Emits 13-byte .lzma header + standard LZMA1 stream.
lzma_encode: // advise:ignore prefix-stutter
	do
		let p_in @ abi.arg0
		let p @ abi.s0, st @ abi.s1, dst @ abi.s2, dcap @ abi.s3, props_b @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			p := p_in
			dst = mem64[p + LzmaParams.dst]
			dcap = mem64[p + LzmaParams.dst_cap]
			st = mem64[p + LzmaParams.scratch]
			t1 = mem64[p + LzmaParams.scratch_len]

			if dst == 0 then
				r0 = 0
				r1 = 0
			elseif dcap <u 18 then
				r0 = 0
				r1 = 0
			elseif st == 0 then
				r0 = 0
				r1 = 0
			elseif t1 <u 256 then
				r0 = 0
				r1 = 0
			else
				props_b = mem32[p + LzmaParams.props]
				a0 := st
				a1 := props_b
				invoke _parse_props
				if r0 == 0 then
					r0 = 0
					r1 = 0
				else
					// Compute probs_bytes = 3720 + (1536 << (lc + lp))
					a3 = mem64[st + _LzmaState.lc]
					t0 = mem64[st + _LzmaState.lp]
					a3 += t0
					t0 = 1536
					if_arch x86
						if_abi win64_x64
							mov rcx, @a3
						else
						end
						shl @t0, cl
					elseif_arch aarch64
						lsl @t0, @t0, @a3
					end
					t0 += 3720
					// Total encode scratch = 256 + probs_bytes + 32768 + 262144
					t1 := t0
					t1 += 256
					a0 = 9
					a0 <<= 15
					t1 += a0
					a1 = mem64[p + LzmaParams.scratch_len]
					if a1 <u t1 then
						r0 = 0
						r1 = 0
					else
						a0 := st
						a0 += 256
						mem64[st + _LzmaState.probs] = a0
						a0 += t0
						mem64[st + _LzmaState.hash_head] = a0
						t1 = 1
						t1 <<= 15
						a0 += t1
						mem64[st + _LzmaState.hash_prev] = a0

						a0 := st
						invoke _reset_probs

						t0 = mem32[p + LzmaParams.dict_size]
						t1 = 1
						t1 <<= 12
						if t0 == 0 then
							t0 = 1
							t0 <<= 16
						elseif t0 <u t1 then
							t0 := t1
						end
						mem64[st + _LzmaState.dict_size] = t0

						// Write 13-byte .lzma header
						mem8[dst] = props_b
						mem32[dst + 1] = t0
						t1 = mem64[p + LzmaParams.src_len]
						mem64[dst + 5] = t1

						// Init range encoder at dst + 13
						a0 := st
						a1 := dst
						a1 += 13
						a2 := dcap
						a2 -= 13
						invoke rc.enc_init

						a0 := st
						a1 = mem64[p + LzmaParams.src]
						a2 = mem64[p + LzmaParams.src_len]
						a3 = 0
						invoke _lzma_encode_core
						if r1 ~= 0 then
							r0 += 13
						end
					end
				end
			end
		end
		ret
	end

// ============================================================================
// LZMA2 Core & Public Functions
// ============================================================================

// _lzma2_decode_core(src: ptr, slen: u64, dst_cap_ptr_st: *_LzmaState, scratch_len: u64) -> (out_len: u64, ok: bool)
// Expects st->dst, st->dst_cap, st->dict_size, st->probs already set.
// Sets st->src_consumed to exact number of LZMA2 bytes consumed (including trailing 0x00).
_lzma2_decode_core:
	do
		let src_in @ abi.arg0, slen_in @ abi.arg1, st_in @ abi.arg2, sclen_in @ abi.arg3
		let src @ abi.s0, slen @ abi.s1, st @ abi.s2, spos @ abi.s3, ctrl @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, sh @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sclen: u64, ok: u64, has_props: u64, usz: u64, psz: u64, need_dict: u64), align 16
			src := src_in
			slen := slen_in
			st := st_in
			mem64[stack + frame.sclen] = sclen_in
			spos = 0
			t0 = 0
			mem64[st + _LzmaState.dst_pos] = t0
			mem64[st + _LzmaState.dict_start] = t0
			mem64[stack + frame.has_props] = t0
			t0 = 1
			mem64[stack + frame.need_dict] = t0
			mem64[stack + frame.ok] = t0

			// Main chunk loop
			t0 = 1
			while t0 ~= 0 do
				if spos >=u slen then
					t0 = 0
					mem64[stack + frame.ok] = t0
					break
				end
				ctrl = mem8[src + spos]
				spos += 1

				if ctrl == 0 then
					// End of LZMA2 stream
					break
				elseif ctrl == 1 then
					// Uncompressed chunk with dictionary reset
					t0 := slen
					t0 -= spos
					if t0 <u 2 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					a0 := src
					a0 += spos
					t0 = mem8[a0]
					t0 <<= 8
					t1 = mem8[a0 + 1]
					t0 |= t1
					t0 += 1
					spos += 2
					t1 := slen
					t1 -= spos
					if t0 >u t1 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					a0 = mem64[st + _LzmaState.dst_pos]
					a1 = mem64[st + _LzmaState.dst_cap]
					a1 -= a0
					if t0 >u a1 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					// Reset dict_start to current dst_pos
					mem64[st + _LzmaState.dict_start] = a0
					a1 = 0
					mem64[stack + frame.need_dict] = a1
					mem64[st + _LzmaState.rep0] = a1
					mem64[st + _LzmaState.rep1] = a1
					mem64[st + _LzmaState.rep2] = a1
					mem64[st + _LzmaState.rep3] = a1
					mem64[st + _LzmaState.state] = a1

					a2 = mem64[st + _LzmaState.dst]
					a2 += a0
					a1 = 0
					while a1 <u t0 do
						t1 = mem8[src + spos]
						mem8[a2 + a1] = t1
						spos += 1
						a1 += 1
					end
					a0 += t0
					mem64[st + _LzmaState.dst_pos] = a0
				elseif ctrl == 2 then
					// Uncompressed chunk without dictionary reset
					t0 = mem64[stack + frame.need_dict]
					if t0 ~= 0 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					t0 := slen
					t0 -= spos
					if t0 <u 2 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					a0 := src
					a0 += spos
					t0 = mem8[a0]
					t0 <<= 8
					t1 = mem8[a0 + 1]
					t0 |= t1
					t0 += 1
					spos += 2
					t1 := slen
					t1 -= spos
					if t0 >u t1 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					a0 = mem64[st + _LzmaState.dst_pos]
					a1 = mem64[st + _LzmaState.dst_cap]
					a1 -= a0
					if t0 >u a1 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					a2 = mem64[st + _LzmaState.dst]
					a2 += a0
					a1 = 0
					while a1 <u t0 do
						t1 = mem8[src + spos]
						mem8[a2 + a1] = t1
						spos += 1
						a1 += 1
					end
					a0 += t0
					mem64[st + _LzmaState.dst_pos] = a0
				elseif ctrl >=u 0x80 then
					// LZMA compressed chunk
					t0 := slen
					t0 -= spos
					if t0 <u 4 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					// unpack_size = (((ctrl & 0x1F) << 16) | be16(src[spos..spos+1])) + 1
					a0 := src
					a0 += spos
					t0 := ctrl
					t0 &= 0x1F
					t0 <<= 16
					t1 = mem8[a0]
					t1 <<= 8
					t0 |= t1
					t1 = mem8[a0 + 1]
					t0 |= t1
					t0 += 1
					mem64[stack + frame.usz] = t0

					// pack_size = be16(src[spos+2..spos+3]) + 1
					t0 = mem8[a0 + 2]
					t0 <<= 8
					t1 = mem8[a0 + 3]
					t0 |= t1
					t0 += 1
					mem64[stack + frame.psz] = t0
					spos += 4

					// reset_mode = (ctrl >> 5) & 3
					t0 := ctrl
					t0 >>= 5
					t0 &= 3
					if t0 == 3 then
						// Reset dict + state + props
						a0 = mem64[st + _LzmaState.dst_pos]
						mem64[st + _LzmaState.dict_start] = a0
						a0 = 0
						mem64[stack + frame.need_dict] = a0
					else
						a0 = mem64[stack + frame.need_dict]
						if a0 ~= 0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
					end

					if t0 >=u 2 then
						// Read new props byte
						if spos >=u slen then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						a1 = mem8[src + spos]
						spos += 1
						a0 := st
						invoke _parse_props
						if r0 == 0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						// LZMA2 requires lc + lp <= 4
						t0 = mem64[st + _LzmaState.lc]
						t1 = mem64[st + _LzmaState.lp]
						t0 += t1
						if t0 >u 4 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						// Check scratch_len >= 3976 + (1536 << (lc + lp))
						sh := t0
						t0 = 1536
						if_arch x86
							if_abi win64_x64
								mov rcx, @sh
							else
							end
							shl @t0, cl
						elseif_arch aarch64
							lsl @t0, @t0, @sh
						end
						t0 += 3976
						t1 = mem64[stack + frame.sclen]
						if t1 <u t0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						t0 = 1
						mem64[stack + frame.has_props] = t0
						a0 := st
						invoke _reset_probs
					else
						a0 = mem64[stack + frame.has_props]
						if a0 == 0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						if t0 == 1 then
							a0 := st
							invoke _reset_probs
						end
					end

					// Check pack_size fits in src and unpack_size fits in dst_cap
					t0 = mem64[stack + frame.psz]
					t1 := slen
					t1 -= spos
					if t0 >u t1 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					a0 = mem64[st + _LzmaState.dst_pos]
					a1 = mem64[st + _LzmaState.dst_cap]
					a1 -= a0
					t1 = mem64[stack + frame.usz]
					if t1 >u a1 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					a0 += t1
					mem64[st + _LzmaState.unpack_end] = a0

					// Init range decoder on chunk's pack_size bytes
					a0 := st
					a0 += _LzmaState.rc_dec
					a1 := src
					a1 += spos
					a2 = mem64[stack + frame.psz]
					invoke rc.dec_init
					if r0 == 0 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end

					a0 := st
					a1 = 0
					invoke _lzma_decode_chunk
					if r0 == 0 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					// Verify exact pack_size consumed and range coder code == 0
					t0 = mem64[st + _LzmaState.rc_dec + rc.RangeDec.src_pos]
					t1 = mem64[stack + frame.psz]
					if t0 ~= t1 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					t0 = mem32[st + _LzmaState.rc_dec + rc.RangeDec.code]
					if t0 ~= 0 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					spos += t1
				else
					// Invalid control byte 0x03..0x7F
					t0 = 0
					mem64[stack + frame.ok] = t0
					break
				end

				t0 = 1
			end

			mem64[st + _LzmaState.src_consumed] = spos
			t0 = mem64[stack + frame.ok]
			if t0 == 0 then
				r0 = 0
				r1 = 0
			else
				r0 = mem64[st + _LzmaState.dst_pos]
				r1 = 1
			end
		end
		ret
	end

// lzma2_decode(p: *const LzmaParams) -> (out_len: usize, ok: bool)
lzma2_decode:
	do
		let p_in @ abi.arg0
		let p @ abi.s0, st @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		t1 = mem64[p_in + LzmaParams.dst_cap]
		if t1 >u 0 then
			t0 = mem64[p_in + LzmaParams.dst]
			if t0 == 0 then
				r0 = 0
				r1 = 0
				ret
			end
		end

		frame save abi.lr, abi.s0, abi.s1, align 16
			p := p_in
			st = mem64[p + LzmaParams.scratch]
			t1 = mem64[p + LzmaParams.scratch_len]
			a0 = mem64[p + LzmaParams.src]
			a1 = mem64[p + LzmaParams.src_len]
			if st == 0 then
				r0 = 0
				r1 = 0
			elseif t1 <u 256 then
				r0 = 0
				r1 = 0
			elseif a0 == 0 then
				r0 = 0
				r1 = 0
			elseif a1 == 0 then
				r0 = 0
				r1 = 0
			else
				t0 := st
				t0 += 256
				mem64[st + _LzmaState.probs] = t0
				t0 = mem64[p + LzmaParams.dst]
				mem64[st + _LzmaState.dst] = t0
				t0 = mem64[p + LzmaParams.dst_cap]
				mem64[st + _LzmaState.dst_cap] = t0
				t0 = mem32[p + LzmaParams.dict_size]
				if t0 == 0 then
					// Default: allow up to dst_cap (minimum 4096)
					t0 = mem64[p + LzmaParams.dst_cap]
				end
				t1 = 1
				t1 <<= 12
				if t0 <u t1 then
					t0 := t1
				end
				mem64[st + _LzmaState.dict_size] = t0

				a0 = mem64[p + LzmaParams.src]
				a1 = mem64[p + LzmaParams.src_len]
				a2 := st
				a3 = mem64[p + LzmaParams.scratch_len]
				invoke _lzma2_decode_core
			end
		end
		ret
	end

// _lzma2_encode_core(src: ptr, slen: u64, dst: ptr, st: *_LzmaState) -> (out_len: u64, ok: bool)
// Expects st->dst_cap, st->probs, st->hash_head, st->hash_prev, st->dict_size, st->lc/lp/pb set.
// Encodes input in 65536-byte chunks (LZMA compressed, with automatic uncompressed fallback).
_lzma2_encode_core:
	do
		let src_in @ abi.arg0, slen_in @ abi.arg1, dst_in @ abi.arg2, st_in @ abi.arg3
		let src @ abi.s0, slen @ abi.s1, dst @ abi.s2, st @ abi.s3, dpos @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(spos: u64, clen: u64, dcap: u64, props_b: u64, pack_cap: u64, ok: u64), align 16
			src := src_in
			slen := slen_in
			dst := dst_in
			st := st_in
			dpos = 0
			t0 = mem64[st + _LzmaState.dst_cap]
			mem64[stack + frame.dcap] = t0
			t0 = 0
			mem64[stack + frame.spos] = t0
			t0 = 1
			mem64[stack + frame.ok] = t0

			// Compute props byte = (pb * 5 + lp) * 9 + lc
			t0 = mem64[st + _LzmaState.pb]
			t1 := t0
			t1 <<= 2
			t0 += t1
			t1 = mem64[st + _LzmaState.lp]
			t0 += t1
			t1 := t0
			t1 <<= 3
			t0 += t1
			t1 = mem64[st + _LzmaState.lc]
			t0 += t1
			mem64[stack + frame.props_b] = t0

			t0 = mem64[stack + frame.spos]
			while t0 <u slen do
				// Chunk length = min(slen - spos, 65536)
				t1 := slen
				t1 -= t0
				a0 = 1
				a0 <<= 16
				if t1 >u a0 then
					t1 := a0
				end
				mem64[stack + frame.clen] = t1

				// Try LZMA compressed chunk into dst[dpos + 6 ..] if enough space for header + 1 + pack_cap
				// Max compressed payload we allow is min(clen - 1, dcap - dpos - 7) (leaving 1 byte for trailing 0x00)
				a0 = mem64[stack + frame.dcap]
				a1 := dpos
				a1 += 7
				a2 = 0
				if a0 >u a1 then
					a2 := a0
					a2 -= a1
					// Also cap pack_size at min(clen, 65536) - 1 so uncompressed fallback is strictly better when incompressible
					if a2 >=u t1 then
						a2 := t1
						a2 -= 1
					end
				end

				if a2 >=u 5 then
					mem64[stack + frame.pack_cap] = a2
					a0 := st
					invoke _reset_probs

					a0 := st
					a1 := dst
					a1 += dpos
					a1 += 6
					a2 = mem64[stack + frame.pack_cap]
					invoke rc.enc_init

					a0 := st
					a1 := src
					t0 = mem64[stack + frame.spos]
					a1 += t0
					a2 = mem64[stack + frame.clen]
					a3 = 0
					invoke _lzma_encode_core
				else
					r0 = 0
					r1 = 0
				end

				if r1 ~= 0 then
					// Compressed chunk succeeded! Write 6-byte header at dst[dpos..dpos+5]
					// ctrl = 0xE0 | (((clen - 1) >> 16) & 0x1F)
					mem64[stack + frame.pack_cap] = r0
					a0 := dst
					a0 += dpos
					t0 = mem64[stack + frame.clen]
					t0 -= 1
					t1 := t0
					t1 >>= 16
					t1 |= 0xE0
					mem8[a0] = t1
					t1 := t0
					t1 >>= 8
					mem8[a0 + 1] = t1
					mem8[a0 + 2] = t0
					t0 = mem64[stack + frame.pack_cap]
					t0 -= 1
					t1 := t0
					t1 >>= 8
					mem8[a0 + 3] = t1
					mem8[a0 + 4] = t0
					t0 = mem64[stack + frame.props_b]
					mem8[a0 + 5] = t0
					dpos += 6
					t0 = mem64[stack + frame.pack_cap]
					dpos += t0
				else
					// Fallback: uncompressed chunk with dict reset (0x01, be16(clen-1), raw bytes)
					t0 = mem64[stack + frame.clen]
					t1 := dpos
					t1 += 3
					t1 += t0
					t1 += 1
					a0 = mem64[stack + frame.dcap]
					if t1 >u a0 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					a2 := dst
					a2 += dpos
					t1 = 1
					mem8[a2] = t1
					t1 := t0
					t1 -= 1
					a0 := t1
					a0 >>= 8
					mem8[a2 + 1] = a0
					mem8[a2 + 2] = t1
					dpos += 3
					a0 = mem64[stack + frame.spos]
					a1 = 0
					while a1 <u t0 do
						t1 := a0
						t1 += a1
						t1 = mem8[src + t1]
						mem8[dst + dpos] = t1
						dpos += 1
						a1 += 1
					end
				end

				t0 = mem64[stack + frame.spos]
				t1 = mem64[stack + frame.clen]
				t0 += t1
				mem64[stack + frame.spos] = t0
			end

			t0 = mem64[stack + frame.ok]
			if t0 == 0 then
				r0 = 0
				r1 = 0
			else
				// Emit 0x00 end-of-stream marker
				t1 = mem64[stack + frame.dcap]
				if dpos >=u t1 then
					r0 = 0
					r1 = 0
				else
					t0 = 0
					mem8[dst + dpos] = t0
					dpos += 1
					r0 := dpos
					r1 = 1
				end
			end
		end
		ret
	end

// lzma2_encode(p: *const LzmaParams) -> (out_len: usize, ok: bool)
lzma2_encode:
	do
		let p_in @ abi.arg0
		let p @ abi.s0, st @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, align 16
			p := p_in
			st = mem64[p + LzmaParams.scratch]
			t1 = mem64[p + LzmaParams.scratch_len]
			a2 = mem64[p + LzmaParams.dst]
			if st == 0 then
				r0 = 0
				r1 = 0
			elseif t1 <u 256 then
				r0 = 0
				r1 = 0
			elseif a2 == 0 then
				r0 = 0
				r1 = 0
			else
				a1 = mem32[p + LzmaParams.props]
				a0 := st
				invoke _parse_props
				if r0 == 0 then
					r0 = 0
					r1 = 0
				else
					// LZMA2 requires lc + lp <= 4
					t0 = mem64[st + _LzmaState.lc]
					t1 = mem64[st + _LzmaState.lp]
					t0 += t1
					if t0 >u 4 then
						r0 = 0
						r1 = 0
					else
						a3 := t0
						t0 = 1536
						if_arch x86
							if_abi win64_x64
								mov rcx, @a3
							else
							end
							shl @t0, cl
						elseif_arch aarch64
							lsl @t0, @t0, @a3
						end
						t0 += 3720
						t1 := t0
						t1 += 256
						a0 = 9
						a0 <<= 15
						t1 += a0
						a1 = mem64[p + LzmaParams.scratch_len]
						if a1 <u t1 then
							r0 = 0
							r1 = 0
						else
							a0 := st
							a0 += 256
							mem64[st + _LzmaState.probs] = a0
							a0 += t0
							mem64[st + _LzmaState.hash_head] = a0
							t1 = 1
							t1 <<= 15
							a0 += t1
							mem64[st + _LzmaState.hash_prev] = a0

							t0 = mem32[p + LzmaParams.dict_size]
							t1 = 1
							t1 <<= 12
							if t0 == 0 then
								t0 = 1
								t0 <<= 16
							elseif t0 <u t1 then
								t0 := t1
							end
							mem64[st + _LzmaState.dict_size] = t0
							t0 = mem64[p + LzmaParams.dst_cap]
							mem64[st + _LzmaState.dst_cap] = t0

							a0 = mem64[p + LzmaParams.src]
							a1 = mem64[p + LzmaParams.src_len]
							a2 = mem64[p + LzmaParams.dst]
							a3 := st
							invoke _lzma2_encode_core
						end
					end
				end
			end
		end
		ret
	end

// ============================================================================
// XZ Varint Helpers
// ============================================================================

// _xz_read_varint(src: ptr, pos_ptr: *u64, end: u64) -> (val: u64, ok: bool)
_xz_read_varint:
	do
		let src_in @ abi.arg0, pptr_in @ abi.arg1, end_in @ abi.arg2
		let src @ abi.s0, pptr @ abi.s1, end_pos @ abi.s2, pos @ abi.s3, val @ abi.s4
		let sh @ abi.arg3
		let b @ abi.t0, tmp @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ok: u64), align 16
			src := src_in
			pptr := pptr_in
			end_pos := end_in
			pos = mem64[pptr]
			val = 0
			sh = 0
			b = 0
			mem64[stack + frame.ok] = b
			while sh <=u 56 do
				if pos >=u end_pos then
					break
				end
				b = mem8[src + pos]
				pos += 1
				tmp := b
				tmp &= 0x7F
				if_arch x86
					if_abi win64_x64
						mov rcx, @sh
					else
					end
					shl @tmp, cl
				elseif_arch aarch64
					lsl @tmp, @tmp, @sh
				end
				val |= tmp
				b &= 0x80
				if b == 0 then
					b = 1
					mem64[stack + frame.ok] = b
					break
				end
				sh += 7
			end
			b = mem64[stack + frame.ok]
			if b ~= 0 then
				mem64[pptr] = pos
				r0 := val
				r1 = 1
			else
				r0 = 0
				r1 = 0
			end
		end
		ret
	end

// _xz_write_varint(dst: ptr, pos_ptr: *u64, cap: u64, val: u64) -> ok: bool
_xz_write_varint:
	do
		let dst_in @ abi.arg0, pptr_in @ abi.arg1, cap_in @ abi.arg2, val_in @ abi.arg3
		let dst @ abi.s0, pptr @ abi.s1, cap @ abi.s2
		let pos @ abi.t0, val @ abi.t1, b @ abi.arg3
		let res @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, align 16
			dst := dst_in
			pptr := pptr_in
			cap := cap_in
			pos = mem64[pptr]
			val := val_in
			b = 1
			while val >=u 0x80 do
				if pos >=u cap then
					b = 0
					break
				end
				b := val
				b &= 0x7F
				b |= 0x80
				mem8[dst + pos] = b
				pos += 1
				val >>= 7
				b = 1
			end
			if b == 0 then
				res = 0
			elseif pos >=u cap then
				res = 0
			else
				mem8[dst + pos] = val
				pos += 1
				mem64[pptr] = pos
				res = 1
			end
		end
		ret
	end

// ============================================================================
// Public .xz Container Functions
// ============================================================================

// xz_decompress(p: *const LzmaParams) -> (out_len: usize, ok: bool)
// Parses .xz stream header, blocks (LZMA2 + optional x86/ARM64 BCJ/Delta filters),
// verifies None/CRC32/CRC64-XZ/SHA-256 checks, Index, and Stream Footer.
xz_decompress:
	do
		let p_in @ abi.arg0
		let p @ abi.s0, src @ abi.s1, slen @ abi.s2, spos @ abi.s3, st @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ok: u64, check_type: u64, total_out: u64, num_blocks: u64, hdr_end: u64, bflags: u64, has_csz: u64, has_usz: u64, exp_csz: u64, exp_usz: u64, nfilt: u64, fi: u64, fprop_sz: u64, pos_var: u64, dict_sz: u64, blk_out: u64, idx_start: u64, idx_sz: u64, fids: u64[4], fprops: u64[4], sha_buf: u8[32]), align 16
			p := p_in
			src = mem64[p + LzmaParams.src]
			slen = mem64[p + LzmaParams.src_len]
			st = mem64[p + LzmaParams.scratch]
			t1 = mem64[p + LzmaParams.scratch_len]

			t0 = 1
			if src == 0 then
				t0 = 0
			elseif slen <u 32 then
				// Minimum .xz stream = 12 header + 8 index + 12 footer = 32 bytes
				t0 = 0
			elseif st == 0 then
				t0 = 0
			elseif t1 <u 256 then
				t0 = 0
			end
			t1 = mem64[p + LzmaParams.dst_cap]
			if t1 >u 0 then
				t1 = mem64[p + LzmaParams.dst]
				if t1 == 0 then
					t0 = 0
				end
			end
			mem64[stack + frame.ok] = t0

			if t0 ~= 0 then
				// 1. Validate 6-byte magic: FD 37 7A 58 5A 00
				t0 = mem8[src]
				if t0 ~= 0xFD then
					t0 = 0
					mem64[stack + frame.ok] = t0
				end
				t0 = mem8[src + 1]
				if t0 ~= 0x37 then
					t0 = 0
					mem64[stack + frame.ok] = t0
				end
				t0 = mem8[src + 2]
				if t0 ~= 0x7A then
					t0 = 0
					mem64[stack + frame.ok] = t0
				end
				t0 = mem8[src + 3]
				if t0 ~= 0x58 then
					t0 = 0
					mem64[stack + frame.ok] = t0
				end
				t0 = mem8[src + 4]
				if t0 ~= 0x5A then
					t0 = 0
					mem64[stack + frame.ok] = t0
				end
				t0 = mem8[src + 5]
				if t0 ~= 0x00 then
					t0 = 0
					mem64[stack + frame.ok] = t0
				end
				// Stream flags byte 6 must be 0, byte 7 check_type in {0, 1, 4, 10}
				t0 = mem8[src + 6]
				if t0 ~= 0 then
					t0 = 0
					mem64[stack + frame.ok] = t0
				end
				t0 = mem8[src + 7]
				mem64[stack + frame.check_type] = t0
				if t0 ~= 0 then
					if t0 ~= 1 then
						if t0 ~= 4 then
							if t0 ~= 10 then
								t0 = 0
								mem64[stack + frame.ok] = t0
							end
						end
					end
				end
			end

			t0 = mem64[stack + frame.ok]
			if t0 ~= 0 then
				// Verify Stream Header CRC32 (bytes 6..7)
				a0 := src
				a0 += 6
				a1 = 2
				invoke crc32.hash
				t1 = mem32[src + 8]
				if r0 ~= t1 then
					t0 = 0
					mem64[stack + frame.ok] = t0
				end
			end

			t0 = 0
			mem64[stack + frame.total_out] = t0
			mem64[stack + frame.num_blocks] = t0
			spos = 12

			// 2. Parse Blocks until 0x00 Index Indicator
			t0 = mem64[stack + frame.ok]
			while t0 ~= 0 do
				if spos >=u slen then
					t0 = 0
					mem64[stack + frame.ok] = t0
					break
				end
				t1 = mem8[src + spos]
				if t1 == 0 then
					// Start of Index!
					break
				end

				// Block Header size = (t1 + 1) * 4
				t1 += 1
				t1 <<= 2
				a0 := slen
				a0 -= spos
				if t1 >u a0 then
					t0 = 0
					mem64[stack + frame.ok] = t0
					break
				end
				a1 := spos
				a1 += t1
				mem64[stack + frame.hdr_end] = a1

				// Verify Block Header CRC32
				a0 := src
				a0 += spos
				a1 := t1
				a1 -= 4
				invoke crc32.hash
				a1 = mem64[stack + frame.hdr_end]
				a1 -= 4
				t1 = mem32[src + a1]
				if r0 ~= t1 then
					t0 = 0
					mem64[stack + frame.ok] = t0
					break
				end

				// Parse Block Flags at src[spos + 1]
				a0 := src
				a0 += spos
				t0 = mem8[a0 + 1]
				mem64[stack + frame.bflags] = t0
				t1 := t0
				t1 &= 0x3C
				if t1 ~= 0 then
					t0 = 0
					mem64[stack + frame.ok] = t0
					break
				end
				t1 := t0
				t1 &= 3
				t1 += 1
				mem64[stack + frame.nfilt] = t1
				t1 := t0
				t1 &= 0x40
				mem64[stack + frame.has_csz] = t1
				t1 := t0
				t1 &= 0x80
				mem64[stack + frame.has_usz] = t1

				t0 := spos
				t0 += 2
				mem64[stack + frame.pos_var] = t0

				// Optional Compressed Size
				t0 = mem64[stack + frame.has_csz]
				if t0 ~= 0 then
					a0 := src
					addr_stack @a1, frame.pos_var
					a2 = mem64[stack + frame.hdr_end]
					a2 -= 4
					invoke _xz_read_varint
					if r1 == 0 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					mem64[stack + frame.exp_csz] = r0
				end

				// Optional Uncompressed Size
				t0 = mem64[stack + frame.has_usz]
				if t0 ~= 0 then
					a0 := src
					addr_stack @a1, frame.pos_var
					a2 = mem64[stack + frame.hdr_end]
					a2 -= 4
					invoke _xz_read_varint
					if r1 == 0 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					mem64[stack + frame.exp_usz] = r0
				end

				// Parse Filter Chain
				t0 = 0
				mem64[stack + frame.fi] = t0
				t0 = 4096
				mem64[stack + frame.dict_sz] = t0

				t0 = mem64[stack + frame.fi]
				t1 = mem64[stack + frame.nfilt]
				while t0 <u t1 do
					// Read filter_id
					a0 := src
					addr_stack @a1, frame.pos_var
					a2 = mem64[stack + frame.hdr_end]
					a2 -= 4
					invoke _xz_read_varint
					if r1 == 0 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					// Store fid
					t0 = mem64[stack + frame.fi]
					t0 <<= 3
					addr_stack @a1, frame.fids
					mem64[a1 + t0] = r0

					// Read props_size
					a0 := src
					addr_stack @a1, frame.pos_var
					a2 = mem64[stack + frame.hdr_end]
					a2 -= 4
					invoke _xz_read_varint
					if r1 == 0 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					mem64[stack + frame.fprop_sz] = r0
					// Check props bytes fit before hdr_end - 4
					a0 = mem64[stack + frame.pos_var]
					a1 = mem64[stack + frame.hdr_end]
					a1 -= 4
					a1 -= a0
					t0 = mem64[stack + frame.fprop_sz]
					if t0 >u a1 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end

					t0 = mem64[stack + frame.fi]
					t0 <<= 3
					addr_stack @a1, frame.fids
					a2 = mem64[a1 + t0]
					addr_stack @a1, frame.fprops
					t1 = 0
					mem64[a1 + t0] = t1

					match a2
						when 0x21 then
							// LZMA2 filter: must be last filter, props_size == 1
							t0 = mem64[stack + frame.fi]
							t0 += 1
							t1 = mem64[stack + frame.nfilt]
							if t0 ~= t1 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
							t0 = mem64[stack + frame.fprop_sz]
							if t0 ~= 1 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
							t0 = mem8[src + a0]
							if t0 >u 40 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
							if t0 == 40 then
								t1 = -1
								t1 >>= 32
							else
								t1 := t0
								t1 &= 1
								t1 |= 2
								a3 := t0
								a3 >>= 1
								a3 += 11
								if_arch x86
									if_abi win64_x64
										mov rcx, @a3
									else
									end
									shl @t1, cl
								elseif_arch aarch64
									lsl @t1, @t1, @a3
								end
							end
							mem64[stack + frame.dict_sz] = t1
						when 0x04 then
							// x86 BCJ filter: props_size 0 or 4
							t0 = mem64[stack + frame.fprop_sz]
							if t0 == 4 then
								t1 = mem32[src + a0]
								t0 = mem64[stack + frame.fi]
								t0 <<= 3
								addr_stack @a1, frame.fprops
								mem64[a1 + t0] = t1
							elseif t0 ~= 0 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
						when 0x0A then
							// ARM64 BCJ filter: props_size 0 or 4
							t0 = mem64[stack + frame.fprop_sz]
							if t0 == 4 then
								t1 = mem32[src + a0]
								t0 = mem64[stack + frame.fi]
								t0 <<= 3
								addr_stack @a1, frame.fprops
								mem64[a1 + t0] = t1
							elseif t0 ~= 0 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
						when 0x03 then
							// Delta filter: props_size == 1, stride = byte + 1
							t0 = mem64[stack + frame.fprop_sz]
							if t0 ~= 1 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
							t1 = mem8[src + a0]
							t1 += 1
							t0 = mem64[stack + frame.fi]
							t0 <<= 3
							addr_stack @a1, frame.fprops
							mem64[a1 + t0] = t1
						else
							// Unsupported filter ID
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
					end

					t0 = mem64[stack + frame.fprop_sz]
					a0 += t0
					mem64[stack + frame.pos_var] = a0
					t0 = mem64[stack + frame.fi]
					t0 += 1
					mem64[stack + frame.fi] = t0
					t1 = mem64[stack + frame.nfilt]
				end

				t0 = mem64[stack + frame.ok]
				if t0 == 0 then
					break
				end

				// Verify last filter was LZMA2 (0x21)
				t0 = mem64[stack + frame.nfilt]
				t0 -= 1
				t0 <<= 3
				addr_stack @a1, frame.fids
				t1 = mem64[a1 + t0]
				if t1 ~= 0x21 then
					t0 = 0
					mem64[stack + frame.ok] = t0
					break
				end

				// Verify remaining header padding bytes are 0x00
				a0 = mem64[stack + frame.pos_var]
				a1 = mem64[stack + frame.hdr_end]
				a1 -= 4
				while a0 <u a1 do
					t0 = mem8[src + a0]
					if t0 ~= 0 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					a0 += 1
				end
				t0 = mem64[stack + frame.ok]
				if t0 == 0 then
					break
				end

				// Advance spos past Block Header
				spos = mem64[stack + frame.hdr_end]

				// Decode LZMA2 payload into dst[total_out..]
				t0 := st
				t0 += 256
				mem64[st + _LzmaState.probs] = t0
				t0 = mem64[p + LzmaParams.dst]
				t1 = mem64[stack + frame.total_out]
				t0 += t1
				mem64[st + _LzmaState.dst] = t0
				t0 = mem64[p + LzmaParams.dst_cap]
				t0 -= t1
				mem64[st + _LzmaState.dst_cap] = t0
				t0 = mem64[stack + frame.dict_sz]
				mem64[st + _LzmaState.dict_size] = t0

				a0 := src
				a0 += spos
				a1 := slen
				a1 -= spos
				a2 := st
				a3 = mem64[p + LzmaParams.scratch_len]
				invoke _lzma2_decode_core
				if r1 == 0 then
					t0 = 0
					mem64[stack + frame.ok] = t0
					break
				end
				mem64[stack + frame.blk_out] = r0

				// Verify optional compressed_size / uncompressed_size
				t0 = mem64[st + _LzmaState.src_consumed]
				t1 = mem64[stack + frame.has_csz]
				if t1 ~= 0 then
					a0 = mem64[stack + frame.exp_csz]
					if t0 ~= a0 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
				end
				t1 = mem64[stack + frame.has_usz]
				if t1 ~= 0 then
					a0 = mem64[stack + frame.exp_usz]
					t1 = mem64[stack + frame.blk_out]
					if t1 ~= a0 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
				end

				spos += t0

				// Verify & skip Block Padding (0..3 zero bytes)
				t1 := t0
				t1 &= 3
				if t1 ~= 0 then
					a0 = 4
					a0 -= t1
					while a0 >u 0 do
						if spos >=u slen then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						t0 = mem8[src + spos]
						if t0 ~= 0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						spos += 1
						a0 -= 1
					end
				end
				t0 = mem64[stack + frame.ok]
				if t0 == 0 then
					break
				end

				// Apply pre-filters in reverse order (from nfilt - 2 down to 0)
				t0 = mem64[stack + frame.nfilt]
				if t0 >u 1 then
					t0 -= 1
					mem64[stack + frame.fi] = t0
					while t0 >u 0 do
						t0 -= 1
						mem64[stack + frame.fi] = t0
						t1 := t0
						t1 <<= 3
						addr_stack @a0, frame.fids
						a1 = mem64[a0 + t1]
						addr_stack @a0, frame.fprops
						a2 = mem64[a0 + t1]

						a0 = mem64[p + LzmaParams.dst]
						t0 = mem64[stack + frame.total_out]
						a0 += t0
						t0 = mem64[stack + frame.blk_out]

						if a1 == 0x04 then
							a1 := t0
							invoke xform.bcj_x86_decode
						elseif a1 == 0x0A then
							a1 := t0
							invoke xform.bcj_a64_decode
						elseif a1 == 0x03 then
							a3 := a2
							a2 := a0
							a1 := t0
							invoke xform.delta_decode
						end

						t0 = mem64[stack + frame.fi]
					end
				end

				// Verify Block Check (None=0, CRC32=1, CRC64-XZ=4, SHA-256=10)
				t0 = mem64[stack + frame.check_type]
				if t0 == 1 then
					a0 := slen
					a0 -= spos
					if a0 <u 4 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					a0 = mem64[p + LzmaParams.dst]
					t1 = mem64[stack + frame.total_out]
					a0 += t1
					a1 = mem64[stack + frame.blk_out]
					invoke crc32.hash
					t1 = mem32[src + spos]
					spos += 4
					if r0 ~= t1 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
				elseif t0 == 4 then
					a0 := slen
					a0 -= spos
					if a0 <u 8 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					a0 = mem64[p + LzmaParams.dst]
					t1 = mem64[stack + frame.total_out]
					a0 += t1
					a1 = mem64[stack + frame.blk_out]
					invoke crc.crc64_xz
					t1 = mem64[src + spos]
					spos += 8
					if r0 ~= t1 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
				elseif t0 == 10 then
					a0 := slen
					a0 -= spos
					if a0 <u 32 then
						t0 = 0
						mem64[stack + frame.ok] = t0
						break
					end
					a0 = mem64[p + LzmaParams.dst]
					t1 = mem64[stack + frame.total_out]
					a0 += t1
					a1 = mem64[stack + frame.blk_out]
					addr_stack @a2, frame.sha_buf
					invoke sha256.hash
					addr_stack @a0, frame.sha_buf
					a1 = 0
					while a1 <u 32 do
						t0 = mem8[a0 + a1]
						t1 := spos
						t1 += a1
						t1 = mem8[src + t1]
						if t0 ~= t1 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						a1 += 1
					end
					spos += 32
					t0 = mem64[stack + frame.ok]
					if t0 == 0 then
						break
					end
				end

				t0 = mem64[stack + frame.total_out]
				t1 = mem64[stack + frame.blk_out]
				t0 += t1
				mem64[stack + frame.total_out] = t0
				t0 = mem64[stack + frame.num_blocks]
				t0 += 1
				mem64[stack + frame.num_blocks] = t0

				t0 = mem64[stack + frame.ok]
			end

			// 3. Parse & Verify Index
			t0 = mem64[stack + frame.ok]
			if t0 ~= 0 then
				mem64[stack + frame.idx_start] = spos
				// Skip 0x00 indicator
				spos += 1
				mem64[stack + frame.pos_var] = spos
				a0 := src
				addr_stack @a1, frame.pos_var
				a2 := slen
				invoke _xz_read_varint
				if r1 == 0 then
					t0 = 0
					mem64[stack + frame.ok] = t0
				else
					t1 = mem64[stack + frame.num_blocks]
					if r0 ~= t1 then
						t0 = 0
						mem64[stack + frame.ok] = t0
					else
						// Read num_blocks pairs of (unpadded_size, uncompressed_size)
						mem64[stack + frame.fi] = r0
						while r0 >u 0 do
							r0 -= 1
							mem64[stack + frame.fi] = r0
							a0 := src
							addr_stack @a1, frame.pos_var
							a2 := slen
							invoke _xz_read_varint
							if r1 == 0 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
							a0 := src
							addr_stack @a1, frame.pos_var
							a2 := slen
							invoke _xz_read_varint
							if r1 == 0 then
								t0 = 0
								mem64[stack + frame.ok] = t0
								break
							end
							r0 = mem64[stack + frame.fi]
						end
					end
				end
			end

			t0 = mem64[stack + frame.ok]
			if t0 ~= 0 then
				// Index padding to 4-byte boundary relative to idx_start
				spos = mem64[stack + frame.pos_var]
				t0 := spos
				t1 = mem64[stack + frame.idx_start]
				t0 -= t1
				t1 := t0
				t1 &= 3
				if t1 ~= 0 then
					a0 = 4
					a0 -= t1
					while a0 >u 0 do
						if spos >=u slen then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						t0 = mem8[src + spos]
						if t0 ~= 0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						spos += 1
						a0 -= 1
					end
				end
			end

			t0 = mem64[stack + frame.ok]
			if t0 ~= 0 then
				// Verify Index CRC32 (4 bytes) + Stream Footer (12 bytes) = 16 bytes remaining
				a0 := slen
				a0 -= spos
				if a0 <u 16 then
					t0 = 0
					mem64[stack + frame.ok] = t0
				else
					t1 = mem64[stack + frame.idx_start]
					a0 := src
					a0 += t1
					a1 := spos
					a1 -= t1
					invoke crc32.hash
					t1 = mem32[src + spos]
					spos += 4
					if r0 ~= t1 then
						t0 = 0
						mem64[stack + frame.ok] = t0
					else
						t1 := spos
						a0 = mem64[stack + frame.idx_start]
						t1 -= a0
						mem64[stack + frame.idx_sz] = t1
					end
				end
			end

			// 4. Verify Stream Footer (12 bytes at src[spos..spos+11])
			t0 = mem64[stack + frame.ok]
			if t0 ~= 0 then
				// Footer CRC32 over bytes 4..9 (6 bytes)
				a0 := src
				a0 += spos
				a0 += 4
				a1 = 6
				invoke crc32.hash
				t1 = mem32[src + spos]
				if r0 ~= t1 then
					t0 = 0
					mem64[stack + frame.ok] = t0
				end
				// Backward size: (u32 + 1) * 4 == idx_sz
				a2 := src
				a2 += spos
				t1 = mem32[a2 + 4]
				t1 += 1
				t1 <<= 2
				a0 = mem64[stack + frame.idx_sz]
				if t1 ~= a0 then
					t0 = 0
					mem64[stack + frame.ok] = t0
				end
				// Stream flags match header
				t1 = mem8[a2 + 8]
				if t1 ~= 0 then
					t0 = 0
					mem64[stack + frame.ok] = t0
				end
				t1 = mem8[a2 + 9]
				a0 = mem64[stack + frame.check_type]
				if t1 ~= a0 then
					t0 = 0
					mem64[stack + frame.ok] = t0
				end
				// Footer magic "YZ" (0x59, 0x5A)
				t1 = mem8[a2 + 10]
				if t1 ~= 0x59 then
					t0 = 0
					mem64[stack + frame.ok] = t0
				end
				t1 = mem8[a2 + 11]
				if t1 ~= 0x5A then
					t0 = 0
					mem64[stack + frame.ok] = t0
				end
			end

			t0 = mem64[stack + frame.ok]
			if t0 == 0 then
				r0 = 0
				r1 = 0
			else
				r0 = mem64[stack + frame.total_out]
				r1 = 1
			end
		end
		ret
	end

// xz_compress(p: *const LzmaParams) -> (out_len: usize, ok: bool)
// Emits standard .xz stream with CRC64-XZ check and LZMA2 filter.
xz_compress:
	do
		let p_in @ abi.arg0
		let p @ abi.s0, st @ abi.s1, dst @ abi.s2, dcap @ abi.s3, dpos @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ok: u64, lz2_len: u64, idx_start: u64, pos_var: u64, idx_sz: u64), align 16
			p := p_in
			st = mem64[p + LzmaParams.scratch]
			dst = mem64[p + LzmaParams.dst]
			dcap = mem64[p + LzmaParams.dst_cap]
			t1 = mem64[p + LzmaParams.scratch_len]

			t0 = 1
			if st == 0 then
				t0 = 0
			elseif dst == 0 then
				t0 = 0
			elseif dcap <u 32 then
				t0 = 0
			elseif t1 <u 256 then
				t0 = 0
			end
			mem64[stack + frame.ok] = t0

			if t0 ~= 0 then
				// Parse props (default 0x5D if props == 0 and dict_size == 0? No, props=0 is valid lc=0,lp=0,pb=0; validate <= 224 and lc+lp <= 4)
				a0 := st
				a1 = mem32[p + LzmaParams.props]
				invoke _parse_props
				if r0 == 0 then
					t0 = 0
					mem64[stack + frame.ok] = t0
				else
					t0 = mem64[st + _LzmaState.lc]
					t1 = mem64[st + _LzmaState.lp]
					t0 += t1
					if t0 >u 4 then
						t0 = 0
						mem64[stack + frame.ok] = t0
					else
						a3 := t0
						t0 = 1536
						if_arch x86
							if_abi win64_x64
								mov rcx, @a3
							else
							end
							shl @t0, cl
						elseif_arch aarch64
							lsl @t0, @t0, @a3
						end
						t0 += 3720
						t1 := t0
						t1 += 256
						a0 = 9
						a0 <<= 15
						t1 += a0
						a1 = mem64[p + LzmaParams.scratch_len]
						if a1 <u t1 then
							t0 = 0
							mem64[stack + frame.ok] = t0
						else
							a0 := st
							a0 += 256
							mem64[st + _LzmaState.probs] = a0
							a0 += t0
							mem64[st + _LzmaState.hash_head] = a0
							t1 = 1
							t1 <<= 15
							a0 += t1
							mem64[st + _LzmaState.hash_prev] = a0
						end
					end
				end
			end

			dpos = 0
			t0 = mem64[stack + frame.ok]
			if t0 ~= 0 then
				// 1. Write 12-byte Stream Header: FD 37 7A 58 5A 00 | 00 04 | CRC32
				t0 = 0xFD
				mem8[dst] = t0
				t0 = 0x37
				mem8[dst + 1] = t0
				t0 = 0x7A
				mem8[dst + 2] = t0
				t0 = 0x58
				mem8[dst + 3] = t0
				t0 = 0x5A
				mem8[dst + 4] = t0
				t0 = 0x00
				mem8[dst + 5] = t0
				mem8[dst + 6] = t0
				t0 = 0x04
				mem8[dst + 7] = t0
				a0 := dst
				a0 += 6
				a1 = 2
				invoke crc32.hash
				mem32[dst + 8] = r0
				dpos = 12

				// 2. If src_len > 0, emit 1 Block (12-byte header + LZMA2 + pad + 8-byte CRC64-XZ)
				t0 = mem64[p + LzmaParams.src_len]
				if t0 >u 0 then
					// Need room for 12-byte block hdr + payload + pad + 8-byte check + >= 24 bytes index/footer
					t1 := dpos
					t1 += 48
					if t1 >u dcap then
						t0 = 0
						mem64[stack + frame.ok] = t0
					else
						// 12-byte Block Header: size_enc=2, flags=0, filter_id=0x21, props_sz=1, dict_prop=8 (64 KiB), 3x0, CRC32
						a0 := dst
						a0 += dpos
						t0 = 2
						mem8[a0] = t0
						t0 = 0
						mem8[a0 + 1] = t0
						t0 = 0x21
						mem8[a0 + 2] = t0
						t0 = 1
						mem8[a0 + 3] = t0
						t0 = 8
						mem8[a0 + 4] = t0
						t0 = 0
						mem8[a0 + 5] = t0
						mem8[a0 + 6] = t0
						mem8[a0 + 7] = t0
						a1 = 8
						invoke crc32.hash
						t0 := dst
						t0 += dpos
						mem32[t0 + 8] = r0
						dpos += 12

						// Encode LZMA2 payload into dst[dpos .. dcap - 36]
						t0 = 1
						t0 <<= 16
						mem64[st + _LzmaState.dict_size] = t0
						t0 := dcap
						t0 -= dpos
						t0 -= 36
						mem64[st + _LzmaState.dst_cap] = t0

						a0 = mem64[p + LzmaParams.src]
						a1 = mem64[p + LzmaParams.src_len]
						a2 := dst
						a2 += dpos
						a3 := st
						invoke _lzma2_encode_core
						if r1 == 0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
						else
							mem64[stack + frame.lz2_len] = r0
							dpos += r0
							// Block padding to 4-byte boundary
							t1 := r0
							t1 &= 3
							if t1 ~= 0 then
								a0 = 4
								a0 -= t1
								t0 = 0
								while a0 >u 0 do
									mem8[dst + dpos] = t0
									dpos += 1
									a0 -= 1
								end
							end
							// 8-byte LE CRC64-XZ check
							a0 = mem64[p + LzmaParams.src]
							a1 = mem64[p + LzmaParams.src_len]
							invoke crc.crc64_xz
							mem64[dst + dpos] = r0
							dpos += 8
						end
					end
				end
			end

			// 3. Emit Index
			t0 = mem64[stack + frame.ok]
			if t0 ~= 0 then
				mem64[stack + frame.idx_start] = dpos
				if dpos >=u dcap then
					t0 = 0
					mem64[stack + frame.ok] = t0
				else
					t0 = 0
					mem8[dst + dpos] = t0
					dpos += 1
					mem64[stack + frame.pos_var] = dpos

					t0 = mem64[p + LzmaParams.src_len]
					if t0 == 0 then
						// 0 records
						a0 := dst
						addr_stack @a1, frame.pos_var
						a2 := dcap
						a3 = 0
						invoke _xz_write_varint
						if r0 == 0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
						end
					else
						// 1 record: num_records=1, unpadded_size = 12 + lz2_len + 8, uncompressed_size = src_len
						a0 := dst
						addr_stack @a1, frame.pos_var
						a2 := dcap
						a3 = 1
						invoke _xz_write_varint
						if r0 ~= 0 then
							a0 := dst
							addr_stack @a1, frame.pos_var
							a2 := dcap
							a3 = mem64[stack + frame.lz2_len]
							a3 += 20
							invoke _xz_write_varint
						end
						if r0 ~= 0 then
							a0 := dst
							addr_stack @a1, frame.pos_var
							a2 := dcap
							a3 = mem64[p + LzmaParams.src_len]
							invoke _xz_write_varint
						end
						if r0 == 0 then
							t0 = 0
							mem64[stack + frame.ok] = t0
						end
					end
				end
			end

			t0 = mem64[stack + frame.ok]
			if t0 ~= 0 then
				dpos = mem64[stack + frame.pos_var]
				// Pad index to 4-byte boundary relative to idx_start
				t0 := dpos
				t1 = mem64[stack + frame.idx_start]
				t0 -= t1
				t1 := t0
				t1 &= 3
				if t1 ~= 0 then
					a0 = 4
					a0 -= t1
					t0 = 0
					while a0 >u 0 do
						if dpos >=u dcap then
							t0 = 0
							mem64[stack + frame.ok] = t0
							break
						end
						mem8[dst + dpos] = t0
						dpos += 1
						a0 -= 1
					end
				end
			end

			t0 = mem64[stack + frame.ok]
			if t0 ~= 0 then
				// Need 4-byte Index CRC32 + 12-byte Stream Footer = 16 bytes
				t1 := dcap
				t1 -= dpos
				if t1 <u 16 then
					t0 = 0
					mem64[stack + frame.ok] = t0
				else
					t1 = mem64[stack + frame.idx_start]
					a0 := dst
					a0 += t1
					a1 := dpos
					a1 -= t1
					invoke crc32.hash
					mem32[dst + dpos] = r0
					dpos += 4

					// idx_sz = dpos - idx_start
					t1 := dpos
					a0 = mem64[stack + frame.idx_start]
					t1 -= a0
					mem64[stack + frame.idx_sz] = t1

					// 4. Write 12-byte Stream Footer
					// backward_size = (idx_sz / 4) - 1
					a2 := dst
					a2 += dpos
					t1 >>= 2
					t1 -= 1
					mem32[a2 + 4] = t1
					t0 = 0
					mem8[a2 + 8] = t0
					t0 = 4
					mem8[a2 + 9] = t0
					t0 = 0x59
					mem8[a2 + 10] = t0
					t0 = 0x5A
					mem8[a2 + 11] = t0

					a0 := a2
					a0 += 4
					a1 = 6
					invoke crc32.hash
					mem32[dst + dpos] = r0
					dpos += 12
				end
			end

			t0 = mem64[stack + frame.ok]
			if t0 == 0 then
				r0 = 0
				r1 = 0
			else
				r0 := dpos
				r1 = 1
			end
		end
		ret
	end
end
