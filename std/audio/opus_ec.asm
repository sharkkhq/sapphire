// std/audio/opus_ec.asm — Layer 1: Freestanding RFC 6716 Section 4.1 Opus Range Decoder
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: std/audio/types.asm (L0, 0 bytes on import, zero OS imports, zero syscalls, --no-simd, pin-safe).
// Regions: text

module_version 1, 0, 0

import "types.asm" as at

// ============================================================================
// RFC 6716 Section 4.1 Range Coder Constants
// ============================================================================

_EC_SYM_BITS   = 8
_EC_CODE_BITS  = 32
_EC_CODE_TOP   = 0x80000000
_EC_CODE_BOT   = 0x00800000
_EC_CODE_EXTRA = 7
_EC_UINT_BITS  = 8
_EC_BITRES     = 3

_LAPLACE_MINP  = 1
_LAPLACE_NMIN  = 16

// ============================================================================
// Caller-Owned Range Decoder State (RFC 6716 §4.1 / libopus ec_dec)
// ============================================================================

struct EcDec, layout=c
	buf:         ptr
	storage:     u32
	end_offs:    u32
	end_window:  u32
	nend_bits:   i32
	nbits_total: i32
	offs:        u32
	rng:         u32
	val:         u32
	ext:         u32
	rem:         i32
	error:       u32
	_pad:        u32
end

assert EcDec.SIZE == 56
assert EcDec.ALIGN == 8
assert EcDec.buf == 0
assert EcDec.storage == 8
assert EcDec.end_offs == 12
assert EcDec.end_window == 16
assert EcDec.nend_bits == 20
assert EcDec.nbits_total == 24
assert EcDec.offs == 28
assert EcDec.rng == 32
assert EcDec.val == 36
assert EcDec.ext == 40
assert EcDec.rem == 44
assert EcDec.error == 48
assert EcDec._pad == 52

// ============================================================================
// Public Contracts (All <= 4 GP args, 6-ABI pin-safe)
// ============================================================================

// hydro: function init(ec: *EcDec, buf: *const u8, len: u32): i32
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function dec_bit_logp(ec: *EcDec, logp: u32): u32
contract dec_bit_logp
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function dec_icdf(ec: *EcDec, icdf: *const u8, ftb: u32): u32
contract dec_icdf
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function dec_icdf16(ec: *EcDec, icdf: *const u16, ftb: u32): u32
contract dec_icdf16
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function dec_decode(ec: *EcDec, ft: u32): u32
contract dec_decode
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function dec_update(ec: *EcDec, fl: u32, fh: u32, ft: u32)
contract dec_update
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   none
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function dec_bits(ec: *EcDec, bits: u32): u32
contract dec_bits
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function dec_uint(ec: *EcDec, ft: u32): u32
contract dec_uint
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 192
	stack_net 0
end

// hydro: function tell(ec: *const EcDec): i32
contract tell
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 48
	stack_net 0
end

// hydro: function tell_frac(ec: *const EcDec): u32
contract tell_frac
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function laplace_decode(ec: *EcDec, fs: u32, decay: u32): i32
contract laplace_decode
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 160
	stack_net 0
end

// ============================================================================
// Internal Helper Contracts
// ============================================================================

contract _ec_dec_normalize
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _udiv32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _ilog32
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _shr64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _shl64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Code
// ============================================================================

region text, align=16

// _udiv32(num: u32, den: u32) -> u32 (0 if den == 0)
_udiv32:
	do
		let num @ abi.arg0, den @ abi.arg1
		let res @ abi.ret0
		let t0 @ abi.t0

		num:32 := num:32
		den:32 := den:32
		if den:32 == 0 then
			res = 0
			ret
		end
		if_arch aarch64
			udiv @t0, @num, @den
			mov @res, @t0
		elseif_arch x86_64
			mov @t0, @den
			mov @res, @num
			xor edx, edx
			div @t0
		end
		ret
	end

// _ilog32(v: u32) -> u32: RFC 6716 EC_ILOG (0 for v==0, floor(log2(v))+1 for v>0)
_ilog32:
	do
		let v @ abi.arg0
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		t0:32 = v:32
		if t0:32 == 0 then
			res = 0
			ret
		end
		res = 1
		movi @t1, 0x10000
		if t0:32 >=u t1:32 then
			t0:32 >>= 16
			res += 16
		end
		if t0:32 >=u 0x100 then
			t0:32 >>= 8
			res += 8
		end
		if t0:32 >=u 0x10 then
			t0:32 >>= 4
			res += 4
		end
		if t0:32 >=u 0x4 then
			t0:32 >>= 2
			res += 2
		end
		if t0:32 >=u 0x2 then
			res += 1
		end
		ret
	end

// _shr64(val: u64, shift: u32) -> u64 (0 if shift >= 64)
_shr64:
	do
		let val @ abi.arg0, shift @ abi.arg1
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		t0 = val
		t1:32 = shift:32
		if t1:32 >=u 64 then
			res = 0
			ret
		end
		if_arch aarch64
			lsr @res, @t0, @t1
		elseif_arch x86_64
			mov rcx, @t1
			shr @t0, cl
			mov @res, @t0
		end
		ret
	end

// _shl64(val: u64, shift: u32) -> u64 (0 if shift >= 64)
_shl64:
	do
		let val @ abi.arg0, shift @ abi.arg1
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		t0 = val
		t1:32 = shift:32
		if t1:32 >=u 64 then
			res = 0
			ret
		end
		if_arch aarch64
			lsl @res, @t0, @t1
		elseif_arch x86_64
			mov rcx, @t1
			shl @t0, cl
			mov @res, @t0
		end
		ret
	end

// _ec_dec_normalize(ec: *EcDec)
// RFC 6716 §4.1.1 / §4.1.2.1 range decoder renormalization.
_ec_dec_normalize:
	do
		let ec @ abi.arg0
		let rng @ abi.arg1, val @ abi.arg2, rem @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		rng = mem32[ec + EcDec.rng]
		if rng:32 == 0 then
			ret
		end
		movi @t0, _EC_CODE_BOT
		if rng:32 >u t0:32 then
			ret
		end

		val = mem32[ec + EcDec.val]
		rem = mem32[ec + EcDec.rem]
		repeat
			// nbits_total += 8
			t0 = mem32[ec + EcDec.nbits_total]
			t0:32 += _EC_SYM_BITS
			mem32[ec + EcDec.nbits_total] = t0:32

			// rng <<= 8
			rng:32 <<= _EC_SYM_BITS

			// sym = (old_rem << 7) & 0xFF
			t1:32 = rem:32
			t1:32 <<= _EC_CODE_EXTRA
			t1:32 &= 0xFF

			// rem = read_byte(ec)
			t0 = mem32[ec + EcDec.offs]
			rem = mem32[ec + EcDec.storage]
			if t0:32 <u rem:32 then
				rem = mem64[ec + EcDec.buf]
				rem = mem8[rem + t0]
				t0:32 += 1
				mem32[ec + EcDec.offs] = t0:32
			else
				rem = 0
			end

			// sym |= (rem >> 1)
			t0:32 = rem:32
			t0:32 >>= 1
			t1:32 |= t0:32

			// val = ((val << 8) + (255 - sym)) & 0x7FFFFFFF
			t0 = 255
			t0:32 -= t1:32
			val:32 <<= _EC_SYM_BITS
			val:32 += t0:32
			movi @t1, 0x7FFFFFFF
			val:32 &= t1:32

			movi @t0, _EC_CODE_BOT
		until rng:32 >u t0:32

		mem32[ec + EcDec.rng] = rng:32
		mem32[ec + EcDec.val] = val:32
		mem32[ec + EcDec.rem] = rem:32
		ret
	end

// init(ec: *EcDec, buf: *const u8, len: u32) -> i32
// RFC 6716 §4.1.1 initialization. Returns Status.OK (0) or Status.INVALID (-1).
init:
	do
		let ec @ abi.arg0, buf @ abi.arg1, len @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		if ec == 0 then
			res = at.Status.INVALID
			ret
		end
		len:32 := len:32
		if len:32 ~= 0 then
			if buf == 0 then
				res = at.Status.INVALID
				ret
			end
		end

		mem64[ec + EcDec.buf] = buf
		mem32[ec + EcDec.storage] = len:32
		t0 = 0
		mem32[ec + EcDec.end_offs] = t0:32
		mem32[ec + EcDec.end_window] = t0:32
		mem32[ec + EcDec.nend_bits] = t0:32
		mem32[ec + EcDec.ext] = t0:32
		mem32[ec + EcDec.error] = t0:32
		mem32[ec + EcDec._pad] = t0:32

		// Compensate for the 3 bytes (24 bits) shifted in during initial normalize:
		// 33 - ((32 - 7) / 8) * 8 = 9, so after normalize nbits_total == 33 (tell() == 1).
		t0 = 9
		mem32[ec + EcDec.nbits_total] = t0:32

		// Read initial byte (or 0 if len == 0)
		if len:32 ~= 0 then
			t0 = mem8[buf]
			t1 = 1
			mem32[ec + EcDec.offs] = t1:32
		else
			t0 = 0
			mem32[ec + EcDec.offs] = t0:32
		end
		mem32[ec + EcDec.rem] = t0:32

		// rng = 128; val = 127 - (rem >> 1)
		t1 = 128
		mem32[ec + EcDec.rng] = t1:32
		t0:32 >>= 1
		t1 = 127
		t1:32 -= t0:32
		mem32[ec + EcDec.val] = t1:32

		frame save abi.lr, align 16
			invoke _ec_dec_normalize
		end

		res = at.Status.OK
		ret
	end

// dec_bit_logp(ec: *EcDec, logp: u32) -> u32
// RFC 6716 §4.1.3.1 decode a single binary symbol with P(1) = 2^(-logp).
dec_bit_logp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let s_ec @ abi.s0, s_ret @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, align 16
			s_ec = a0

			// s = ec.rng >> logp
			a0 = mem32[s_ec + EcDec.rng]
			// a1 already holds logp
			invoke _shr64

			t0 = mem32[s_ec + EcDec.val]
			t1 = mem32[s_ec + EcDec.rng]
			if t0:32 <u res:32 then
				s_ret = 1
				mem32[s_ec + EcDec.rng] = res:32
			else
				s_ret = 0
				t0:32 -= res:32
				t1:32 -= res:32
				mem32[s_ec + EcDec.val] = t0:32
				mem32[s_ec + EcDec.rng] = t1:32
			end

			a0 = s_ec
			invoke _ec_dec_normalize
			res = s_ret
		end
		ret
	end

// dec_icdf(ec: *EcDec, icdf: *const u8, ftb: u32) -> u32
// RFC 6716 §4.1.3.2 decode a symbol from an 8-bit descending ICDF table ending in 0.
dec_icdf:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let s_ec @ abi.s0, s_icdf @ abi.s1, s_ret @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_ec = a0
			s_icdf = a1

			// r = ec.rng >> ftb
			a0 = mem32[s_ec + EcDec.rng]
			a1 = a2
			invoke _shr64
			// res holds r

			// a1 = s (starts at ec.rng), a2 = d (ec.val), s_ret = idx
			a1 = mem32[s_ec + EcDec.rng]
			a2 = mem32[s_ec + EcDec.val]
			s_ret = 0
			repeat
				// t0 = prev s (t)
				t0:32 = a1:32
				t1 = mem8[s_icdf + s_ret]
				a1 = res
				a1 *= t1
				s_ret += 1
			until a2:32 >=u a1:32

			s_ret -= 1
			a2:32 -= a1:32
			t0:32 -= a1:32
			mem32[s_ec + EcDec.val] = a2:32
			mem32[s_ec + EcDec.rng] = t0:32

			a0 = s_ec
			invoke _ec_dec_normalize
			res = s_ret
		end
		ret
	end

// dec_icdf16(ec: *EcDec, icdf: *const u16, ftb: u32) -> u32
// RFC 6716 §4.1.3.2 decode a symbol from a 16-bit descending ICDF table ending in 0.
dec_icdf16:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let s_ec @ abi.s0, s_icdf @ abi.s1, s_ret @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_ec = a0
			s_icdf = a1

			// r = ec.rng >> ftb
			a0 = mem32[s_ec + EcDec.rng]
			a1 = a2
			invoke _shr64
			// res holds r

			a1 = mem32[s_ec + EcDec.rng]
			a2 = mem32[s_ec + EcDec.val]
			s_ret = 0
			repeat
				t0:32 = a1:32
				t1 = mem16[s_icdf + s_ret * 2]
				a1 = res
				a1 *= t1
				s_ret += 1
			until a2:32 >=u a1:32

			s_ret -= 1
			a2:32 -= a1:32
			t0:32 -= a1:32
			mem32[s_ec + EcDec.val] = a2:32
			mem32[s_ec + EcDec.rng] = t0:32

			a0 = s_ec
			invoke _ec_dec_normalize
			res = s_ret
		end
		ret
	end

// dec_decode(ec: *EcDec, ft: u32) -> u32
// RFC 6716 §4.1.3 compute cumulative frequency within [0, ft) and save ec.ext = ec.rng / ft.
dec_decode:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0
		let res @ abi.ret0
		let s_ec @ abi.s0, s_ft @ abi.s1

		a1:32 := a1:32
		if a1:32 == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, align 16
			s_ec = a0
			s_ft = a1

			// ext = ec.rng / ft
			a0 = mem32[s_ec + EcDec.rng]
			a1 = s_ft
			invoke _udiv32
			mem32[s_ec + EcDec.ext] = res:32

			// s = ec.val / ext
			a1 := res
			a0 = mem32[s_ec + EcDec.val]
			invoke _udiv32

			// return ft - min(s + 1, ft)
			res:32 += 1
			if res:32 >u s_ft:32 then
				res:32 = s_ft:32
			end
			t0:32 = s_ft:32
			t0:32 -= res:32
			res:32 = t0:32
		end
		ret
	end

// dec_update(ec: *EcDec, fl: u32, fh: u32, ft: u32)
// RFC 6716 §4.1.3 update range coder interval [fl, fh) out of ft and normalize.
dec_update:
	do
		let ec @ abi.arg0, fl @ abi.arg1, fh @ abi.arg2, ft @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1

		// s = ec.ext * (ft - fh)
		t0 = mem32[ec + EcDec.ext]
		ft:32 -= fh:32
		t1 = t0
		t1 *= ft

		// ec.val -= s
		ft = mem32[ec + EcDec.val]
		ft:32 -= t1:32
		mem32[ec + EcDec.val] = ft:32

		// if fl > 0: ec.rng = ext * (fh - fl) else: ec.rng -= s
		if fl:32 >u 0 then
			fh:32 -= fl:32
			t0 *= fh
			mem32[ec + EcDec.rng] = t0:32
		else
			t0 = mem32[ec + EcDec.rng]
			t0:32 -= t1:32
			mem32[ec + EcDec.rng] = t0:32
		end

		frame save abi.lr, align 16
			invoke _ec_dec_normalize
		end
		ret
	end

// dec_bits(ec: *EcDec, bits: u32) -> u32
// RFC 6716 §4.1.2 read raw bits (LSB first) from the end of the packet.
dec_bits:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let s_ec @ abi.s0, s_bits @ abi.s1, s_win @ abi.s2, s_avail @ abi.s3

		a1:32 := a1:32
		if a1:32 == 0 then
			res = 0
			ret
		end
		if a1:32 >u 25 then
			t0 = 1
			mem32[a0 + EcDec.error] = t0:32
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_ec = a0
			s_bits = a1
			s_win = mem32[s_ec + EcDec.end_window]
			s_avail = mem32[s_ec + EcDec.nend_bits]
			s_avail = sext32(s_avail)

			while s_avail <s s_bits do
				// Read byte from end of packet
				t0 = mem32[s_ec + EcDec.end_offs]
				t1 = mem32[s_ec + EcDec.storage]
				if t0:32 <u t1:32 then
					t0:32 += 1
					mem32[s_ec + EcDec.end_offs] = t0:32
					t1:32 -= t0:32
					a0 = mem64[s_ec + EcDec.buf]
					a0 = mem8[a0 + t1]
				else
					t0 = 1
					mem32[s_ec + EcDec.error] = t0:32
					a0 = 0
				end

				// window |= byte << avail
				a1 = s_avail
				invoke _shl64
				s_win |= res
				s_avail += _EC_SYM_BITS
			end

			// mask = (1 << bits) - 1
			a0 = 1
			a1 = s_bits
			invoke _shl64
			res -= 1
			t0 = s_win
			t0 &= res
			// Save extracted result in s_ec? No, compute shifted window first!
			// Keep extracted value in s_bits? No, we need s_bits for nend_bits & nbits_total.
			// Shift s_win >>= s_bits, save extracted value in s_win after storing!
			// Wait: store s_win after shifting, keep extracted value in local? Use s_avail!
			// Actually compute shifted s_win first, then extract before shifting:
			// Better: update nend_bits and nbits_total now, then shift s_win!
			s_avail -= s_bits
			mem32[s_ec + EcDec.nend_bits] = s_avail:32
			t1 = mem32[s_ec + EcDec.nbits_total]
			t1:32 += s_bits:32
			mem32[s_ec + EcDec.nbits_total] = t1:32

			// Save extracted value in s_avail (no longer needed)
			s_avail = t0

			// s_win >>= s_bits
			a0 = s_win
			a1 = s_bits
			invoke _shr64
			mem32[s_ec + EcDec.end_window] = res:32

			res = s_avail
		end
		ret
	end

// dec_uint(ec: *EcDec, ft: u32) -> u32
// RFC 6716 §4.1.3.3 decode a uniformly distributed integer in [0, ft).
dec_uint:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let s_ec @ abi.s0, s_ftm1 @ abi.s1, s_ftb @ abi.s2, s_top @ abi.s3, s_sym @ abi.s4

		a1:32 := a1:32
		if a1:32 <=u 1 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_ec = a0
			s_ftm1 = a1
			s_ftm1:32 -= 1

			a0 = s_ftm1
			invoke _ilog32
			s_ftb = res

			if s_ftb >u _EC_UINT_BITS then
				s_ftb -= _EC_UINT_BITS

				// ft_top = (ftm1 >> ftb) + 1
				a0 = s_ftm1
				a1 = s_ftb
				invoke _shr64
				s_top = res
				s_top:32 += 1

				// s = dec_decode(ec, ft_top)
				a0 = s_ec
				a1 = s_top
				invoke dec_decode
				s_sym = res

				// dec_update(ec, s, s + 1, ft_top)
				a0 = s_ec
				a1 = s_sym
				a2 = s_sym
				a2:32 += 1
				a3 = s_top
				invoke dec_update

				// raw = dec_bits(ec, ftb)
				a0 = s_ec
				a1 = s_ftb
				invoke dec_bits
				s_top = res

				// t = (s << ftb) | raw
				a0 = s_sym
				a1 = s_ftb
				invoke _shl64
				res |= s_top

				if res:32 >u s_ftm1:32 then
					a0 = 1
					mem32[s_ec + EcDec.error] = a0:32
					res:32 = s_ftm1:32
				end
			else
				s_top = s_ftm1
				s_top:32 += 1

				a0 = s_ec
				a1 = s_top
				invoke dec_decode
				s_sym = res

				a0 = s_ec
				a1 = s_sym
				a2 = s_sym
				a2:32 += 1
				a3 = s_top
				invoke dec_update

				res = s_sym
			end
		end
		ret
	end

// tell(ec: *const EcDec) -> i32
// RFC 6716 §4.1.5 whole bits consumed so far: ec.nbits_total - ilog(ec.rng).
tell:
	do
		let a0 @ abi.arg0
		let t0 @ abi.t0
		let res @ abi.ret0
		let s_ec @ abi.s0

		frame save abi.lr, abi.s0, align 16
			s_ec = a0
			a0 = mem32[s_ec + EcDec.rng]
			invoke _ilog32
			t0 = mem32[s_ec + EcDec.nbits_total]
			t0 = sext32(t0)
			t0 -= res
			res = t0
		end
		ret
	end

// tell_frac(ec: *const EcDec) -> u32
// RFC 6716 §4.1.5 1/8th-bit precision consumed bits (3 squaring iterations).
tell_frac:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let s_ec @ abi.s0, s_l @ abi.s1, s_nbits @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_ec = a0
			s_nbits = mem32[s_ec + EcDec.nbits_total]
			s_nbits <<= _EC_BITRES

			a0 = mem32[s_ec + EcDec.rng]
			invoke _ilog32
			s_l = res

			// Normalize rng to 16 bits: r = rng >> (l - 16)
			a0 = mem32[s_ec + EcDec.rng]
			if s_l >=u 16 then
				a1 = s_l
				a1 -= 16
				invoke _shr64
			else
				a1 = 16
				a1 -= s_l
				invoke _shl64
			end
			// res holds r (in [32768, 65535])

			// 3 squaring iterations (BITRES = 3)
			a1 = _EC_BITRES
			repeat
				res *= res
				res >>= 15
				t0 = res
				t0 >>= 16
				s_l <<= 1
				s_l |= t0
				if t0 ~= 0 then
					res >>= 1
				end
				a1 -= 1
			until a1 == 0

			s_nbits:32 -= s_l:32
			res:32 = s_nbits:32
		end
		ret
	end

// laplace_decode(ec: *EcDec, fs: u32, decay: u32) -> i32
// RFC 6716 §4.1.3.4 / libopus ec_laplace_decode (CELT coarse energy & PVQ).
laplace_decode:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let s_ec @ abi.s0, s_fs @ abi.s1, s_decay @ abi.s2, s_fl @ abi.s3, s_val @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_ec = a0
			s_fs:32 = a1:32
			s_decay:32 = a2:32
			s_val = 0
			s_fl = 0

			// fm = ec_decode_bin(ec, 15) == dec_decode(ec, 32768)
			a0 = s_ec
			a1 = 32768
			invoke dec_decode
			// res holds fm

			if res:32 >=u s_fs:32 then
				s_val = 1
				s_fl = s_fs

				// fs = ((32768 - 2*LAPLACE_NMIN - fs) * (16384 - decay)) >> 15 + LAPLACE_MINP
				movi @t0, 32736
				if s_fs:32 >=u t0:32 then
					t0 = 0
				else
					t0:32 -= s_fs:32
				end
				movi @t1, 16384
				if s_decay:32 >=u t1:32 then
					t1 = 0
				else
					t1:32 -= s_decay:32
				end
				t0 *= t1
				t0 >>= 15
				t0 += _LAPLACE_MINP
				s_fs = t0

				// Search the decaying part of the PDF: while fs > 1 && fm >= fl + 2*fs
				.ld_loop:
				if s_fs <=u _LAPLACE_MINP then
					goto .ld_after_loop
				end
				t0 = s_fs
				t0 <<= 1
				t0 += s_fl
				if res:32 <u t0:32 then
					goto .ld_after_loop
				end
				s_fs <<= 1
				s_fl += s_fs
				t0 = s_fs
				t0 -= 2
				t0 *= s_decay
				t0 >>= 15
				t0 += _LAPLACE_MINP
				s_fs = t0
				s_val += 1
				goto .ld_loop

				.ld_after_loop:
				// Everything beyond that has probability LAPLACE_MINP (1)
				if s_fs <=u _LAPLACE_MINP then
					t0 = res
					t0 -= s_fl
					t0 >>= 1
					s_val += t0
					t0 <<= 1
					s_fl += t0
				end

				t0 = s_fl
				t0 += s_fs
				if res:32 <u t0:32 then
					t1 = 0
					t1 -= s_val
					s_val = t1
				else
					s_fl += s_fs
				end
			end

			// ec_dec_update(ec, fl, min(fl + fs, 32768), 32768)
			a0 = s_ec
			a1 = s_fl
			a2 = s_fl
			a2 += s_fs
			movi @t0, 32768
			if a2:32 >u t0:32 then
				a2 = t0
			end
			a3 = t0
			invoke dec_update

			res = s_val
		end
		ret
	end
end
