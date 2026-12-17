// std/enc/range_coder.asm — Layer 1: Freestanding LZMA-Compatible 32-Bit Range Coder
// Dependencies: none (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Portable multi-target (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`).
// Supports binary adaptive (11-bit prob, shift=5), direct equiprobable, and multi-symbol coding.
// Regions: text

module_version 1, 0, 0

TOP_VALUE = 0x01000000
BIT_MODEL_TOTAL = 2048
MOVE_BITS = 5

// ============================================================================
// Caller-Owned State Structs
// ============================================================================

struct RangeEnc, layout=c
	dst: ptr
	dst_cap: usize
	dst_pos: usize
	low: u64
	range: u32
	cache_size: u64
	cache: u8
	err: u8
	_pad: u8[6]
end

assert RangeEnc.SIZE == 56
assert RangeEnc.ALIGN == 8
assert RangeEnc.dst == 0
assert RangeEnc.dst_cap == 8
assert RangeEnc.dst_pos == 16
assert RangeEnc.low == 24
assert RangeEnc.range == 32
assert RangeEnc.cache_size == 40
assert RangeEnc.cache == 48
assert RangeEnc.err == 49

struct RangeDec, layout=c
	src: ptr
	src_len: usize
	src_pos: usize
	range: u32
	code: u32
	err: u32
	_pad: u32
end

assert RangeDec.SIZE == 40
assert RangeDec.ALIGN == 8
assert RangeDec.src == 0
assert RangeDec.src_len == 8
assert RangeDec.src_pos == 16
assert RangeDec.range == 24
assert RangeDec.code == 28
assert RangeDec.err == 32

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

contract _udiv64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _enc_shift_low
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _dec_normalize
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

// hydro: function enc_init(enc: *RangeEnc, dst: *u8, dst_cap: usize)
contract enc_init
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function enc_bit(enc: *RangeEnc, prob: *u16, bit: u32): bool
contract enc_bit
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 144
	stack_net 0
end

// hydro: function enc_direct(enc: *RangeEnc, val: u32, nbits: u32): bool
contract enc_direct
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 144
	stack_net 0
end

// hydro: function enc_cum(enc: *RangeEnc, cum_low: u32, freq: u32, total: u32): bool
contract enc_cum
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function enc_finish(enc: *RangeEnc): (usize, bool)
contract enc_finish
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 144
	stack_net 0
end

// hydro: function dec_init(dec: *RangeDec, src: *const u8, src_len: usize): bool
contract dec_init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

// hydro: function dec_init_raw(dec: *RangeDec, src: *const u8, src_len: usize): bool
contract dec_init_raw
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

// hydro: function dec_bit(dec: *RangeDec, prob: *u16): (u32, bool)
contract dec_bit
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 112
	stack_net 0
end

// hydro: function dec_direct(dec: *RangeDec, nbits: u32): (u32, bool)
contract dec_direct
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function dec_get_freq(dec: *RangeDec, total: u32): (u32, bool)
contract dec_get_freq
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// hydro: function dec_update(dec: *RangeDec, cum_low: u32, freq: u32, total: u32): bool
contract dec_update
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 144
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// Unsigned 64-bit quotient: q = a / b (b > 0).
_udiv64:
	do
		let a @ abi.arg0, b @ abi.arg1
		let q @ abi.ret0
		let tmp @ abi.t0, t1 @ abi.t1

		if_arch aarch64
			mov @t1, @a
			mov @tmp, @b
			udiv @q, @t1, @tmp
		elseif_arch x86_64
			mov @tmp, @b
			mov rax, @a
			xor edx, edx
			div @tmp
		end
		ret
	end

// Carry-propagating LZMA ShiftLow. Returns 1 on ok, 0 on dst overflow.
_enc_shift_low:
	do
		let enc_in @ abi.arg0
		let enc @ abi.s0, low_lo @ abi.s1, low_hi @ abi.s2, csz @ abi.s3, temp @ abi.s4
		let dst @ abi.arg1, dpos @ abi.arg2, dcap @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			enc := enc_in
			t0 = mem64[enc + RangeEnc.low]
			low_hi := t0
			low_hi >>= 32
			low_lo := t0
			low_lo <<= 32
			low_lo >>= 32

			t1 := low_lo
			t1 >>= 24
			res = 1
			if low_hi ~= 0 then
				t0 = 1
			elseif t1 <u 0xFF then
				t0 = 1
			else
				t0 = 0
			end

			if t0 ~= 0 then
				temp = mem8[enc + RangeEnc.cache]
				csz = mem64[enc + RangeEnc.cache_size]
				dst = mem64[enc + RangeEnc.dst]
				dpos = mem64[enc + RangeEnc.dst_pos]
				dcap = mem64[enc + RangeEnc.dst_cap]
				while csz >u 0 do
					if dst == 0 then
						t0 = 1
						mem8[enc + RangeEnc.err] = t0
						res = 0
						break
					end
					if dpos >=u dcap then
						t0 = 1
						mem8[enc + RangeEnc.err] = t0
						res = 0
						break
					end
					t0 := temp
					t0 += low_hi
					mem8[dst + dpos] = t0
					dpos += 1
					temp = 0xFF
					csz -= 1
				end
				mem64[enc + RangeEnc.dst_pos] = dpos
				mem64[enc + RangeEnc.cache_size] = csz
				if res ~= 0 then
					t0 := low_lo
					t0 >>= 24
					mem8[enc + RangeEnc.cache] = t0
				end
			end

			if res ~= 0 then
				csz = mem64[enc + RangeEnc.cache_size]
				csz += 1
				mem64[enc + RangeEnc.cache_size] = csz
				t0 := low_lo
				t0 <<= 40
				t0 >>= 32
				mem64[enc + RangeEnc.low] = t0
			end
		end
		ret
	end

// Normalize RangeDec until range >= TOP_VALUE. Returns 1 on ok, 0 on EOF.
_dec_normalize:
	do
		let dec_in @ abi.arg0
		let dec @ abi.s0, top @ abi.s1
		let rng @ abi.t0, code @ abi.t1, pos @ abi.arg1, slen @ abi.arg2, src @ abi.arg3
		let res @ abi.ret0

		frame save abi.s0, abi.s1, align 16
			dec := dec_in
			top = 1
			top <<= 24
			rng = mem32[dec + RangeDec.range]
			code = mem32[dec + RangeDec.code]
			pos = mem64[dec + RangeDec.src_pos]
			slen = mem64[dec + RangeDec.src_len]
			src = mem64[dec + RangeDec.src]
			res = 1

			while rng <u top do
				if pos >=u slen then
					rng = 1
					mem32[dec + RangeDec.err] = rng
					res = 0
					break
				end
				code <<= 8
				code <<= 32
				code >>= 32
				rng <<= 8
				rng <<= 32
				rng >>= 32
				res = mem8[src + pos]
				pos += 1
				code |= res
				res = 1
			end

			if res ~= 0 then
				mem32[dec + RangeDec.range] = rng
				mem32[dec + RangeDec.code] = code
				mem64[dec + RangeDec.src_pos] = pos
			end
		end
		ret
	end

enc_init:
	do
		let enc @ abi.arg0, dst @ abi.arg1, dcap @ abi.arg2
		let tmp @ abi.t0

		if enc == 0 then
			ret
		end
		if dst == 0 then
			dcap = 0
		end
		mem64[enc + RangeEnc.dst] = dst
		mem64[enc + RangeEnc.dst_cap] = dcap
		tmp = 0
		mem64[enc + RangeEnc.dst_pos] = tmp
		mem64[enc + RangeEnc.low] = tmp
		mem8[enc + RangeEnc.cache] = tmp
		mem8[enc + RangeEnc.err] = tmp
		tmp = 1
		mem64[enc + RangeEnc.cache_size] = tmp
		tmp = -1
		tmp >>= 32
		mem32[enc + RangeEnc.range] = tmp
		ret
	end

enc_bit:
	do
		let enc_in @ abi.arg0, prob_in @ abi.arg1, bit_in @ abi.arg2
		let enc @ abi.s0, prob @ abi.s1, rng @ abi.s2
		let a0 @ abi.arg0
		let p @ abi.t0, bound @ abi.t1, tmp @ abi.arg3
		let res @ abi.ret0

		if enc_in == 0 then
			res = 0
			ret
		end
		if prob_in == 0 then
			res = 0
			ret
		end
		p = mem8[enc_in + RangeEnc.err]
		if p ~= 0 then
			res = 0
			ret
		end
		p = mem16[prob_in]
		if p == 0 then
			p = 1
			mem8[enc_in + RangeEnc.err] = p
			res = 0
			ret
		end
		if p >=u BIT_MODEL_TOTAL then
			p = 1
			mem8[enc_in + RangeEnc.err] = p
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			enc := enc_in
			prob := prob_in
			tmp := bit_in
			tmp &= 1

			p = mem16[prob]
			rng = mem32[enc + RangeEnc.range]
			bound := rng
			bound >>= 11
			bound *= p

			if tmp == 0 then
				rng := bound
				tmp = BIT_MODEL_TOTAL
				tmp -= p
				tmp >>= MOVE_BITS
				p += tmp
				mem16[prob] = p
			else
				tmp = mem64[enc + RangeEnc.low]
				tmp += bound
				mem64[enc + RangeEnc.low] = tmp
				rng -= bound
				tmp := p
				tmp >>= MOVE_BITS
				p -= tmp
				mem16[prob] = p
			end

			res = 1
			tmp := rng
			tmp >>= 24
			while tmp == 0 do
				rng <<= 8
				rng <<= 32
				rng >>= 32
				mem32[enc + RangeEnc.range] = rng
				a0 := enc
				invoke _enc_shift_low
				if res == 0 then
					break
				end
				tmp := rng
				tmp >>= 24
			end
			if res ~= 0 then
				mem32[enc + RangeEnc.range] = rng
			end
		end
		ret
	end

enc_direct:
	do
		let enc_in @ abi.arg0, val_in @ abi.arg1, nb_in @ abi.arg2
		let enc @ abi.s0, val @ abi.s1, i @ abi.s2, rng @ abi.s3
		let a0 @ abi.arg0, sh @ abi.arg3
		let tmp @ abi.t0, bit @ abi.t1
		let res @ abi.ret0

		tmp := nb_in
		tmp <<= 32
		tmp >>= 32
		if enc_in == 0 then
			res = 0
			ret
		end
		bit = mem8[enc_in + RangeEnc.err]
		if bit ~= 0 then
			res = 0
			ret
		end
		if tmp == 0 then
			res = 1
			ret
		end
		if tmp >u 32 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			enc := enc_in
			val := val_in
			val <<= 32
			val >>= 32
			i := tmp
			rng = mem32[enc + RangeEnc.range]
			res = 1

			while i >u 0 do
				i -= 1
				rng >>= 1
				bit := val
				sh := i
				if_arch x86
					if_abi win64_x64
						mov rcx, @sh
					else
					end
					shr @bit, cl
				elseif_arch aarch64
					lsr @bit, @bit, @sh
				end
				bit &= 1
				if bit ~= 0 then
					tmp = mem64[enc + RangeEnc.low]
					tmp += rng
					mem64[enc + RangeEnc.low] = tmp
				end
				tmp := rng
				tmp >>= 24
				if tmp == 0 then
					rng <<= 8
					rng <<= 32
					rng >>= 32
					mem32[enc + RangeEnc.range] = rng
					a0 := enc
					invoke _enc_shift_low
					if res == 0 then
						break
					end
				end
			end

			if res ~= 0 then
				mem32[enc + RangeEnc.range] = rng
			end
		end
		ret
	end

enc_cum:
	do
		let enc_in @ abi.arg0, clow_in @ abi.arg1, freq_in @ abi.arg2, tot_in @ abi.arg3
		let enc @ abi.s0, clow @ abi.s1, freq @ abi.s2, tot @ abi.s3, rng @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1
		let tmp @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		if enc_in == 0 then
			res = 0
			ret
		end
		tmp = mem8[enc_in + RangeEnc.err]
		if tmp ~= 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			enc := enc_in
			clow := clow_in
			clow <<= 32
			clow >>= 32
			freq := freq_in
			freq <<= 32
			freq >>= 32
			tot := tot_in
			tot <<= 32
			tot >>= 32

			t1 = 1
			t1 <<= 24
			res = 1
			if tot == 0 then
				res = 0
			elseif tot >u t1 then
				res = 0
			elseif freq == 0 then
				res = 0
			elseif clow >=u tot then
				res = 0
			else
				tmp := tot
				tmp -= clow
				if freq >u tmp then
					res = 0
				end
			end

			if res ~= 0 then
				rng = mem32[enc + RangeEnc.range]
				a0 := rng
				a1 := tot
				invoke _udiv64
				if res == 0 then
					tmp = 1
					mem8[enc + RangeEnc.err] = tmp
					res = 0
				else
					tmp := res
					tmp *= clow
					t1 = mem64[enc + RangeEnc.low]
					t1 += tmp
					mem64[enc + RangeEnc.low] = t1

					rng := res
					rng *= freq
					rng <<= 32
					rng >>= 32

					res = 1
					tmp := rng
					tmp >>= 24
					while tmp == 0 do
						rng <<= 8
						rng <<= 32
						rng >>= 32
						mem32[enc + RangeEnc.range] = rng
						a0 := enc
						invoke _enc_shift_low
						if res == 0 then
							break
						end
						tmp := rng
						tmp >>= 24
					end
					if res ~= 0 then
						mem32[enc + RangeEnc.range] = rng
					end
				end
			end
		end
		ret
	end

enc_finish:
	do
		let enc_in @ abi.arg0
		let enc @ abi.s0, i @ abi.s1
		let a0 @ abi.arg0
		let tmp @ abi.t0
		let r0 @ abi.ret0, r1 @ abi.ret1

		if enc_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		tmp = mem8[enc_in + RangeEnc.err]
		if tmp ~= 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, align 16
			enc := enc_in
			i = 0
			r0 = 1
			while i <u 5 do
				a0 := enc
				invoke _enc_shift_low
				if r0 == 0 then
					break
				end
				i += 1
			end
			if r0 == 0 then
				r0 = 0
				r1 = 0
			else
				r0 = mem64[enc + RangeEnc.dst_pos]
				r1 = 1
			end
		end
		ret
	end

dec_init:
	do
		let dec_in @ abi.arg0, src_in @ abi.arg1, slen_in @ abi.arg2
		let dec @ abi.s0
		let code @ abi.t0, b @ abi.t1, i @ abi.arg3
		let res @ abi.ret0

		if dec_in == 0 then
			res = 0
			ret
		end

		frame save abi.s0, align 16
			dec := dec_in
			mem64[dec + RangeDec.src] = src_in
			mem64[dec + RangeDec.src_len] = slen_in
			code = 0
			mem64[dec + RangeDec.src_pos] = code
			mem32[dec + RangeDec.code] = code
			mem32[dec + RangeDec.err] = code
			code = -1
			code >>= 32
			mem32[dec + RangeDec.range] = code

			if src_in == 0 then
				code = 1
				mem32[dec + RangeDec.err] = code
				res = 0
			elseif slen_in <u 5 then
				code = 1
				mem32[dec + RangeDec.err] = code
				res = 0
			else
				b = mem8[src_in]
				if b ~= 0 then
					code = 1
					mem32[dec + RangeDec.err] = code
					res = 0
				else
					code = 0
					i = 1
					while i <u 5 do
						code <<= 8
						b = mem8[src_in + i]
						code |= b
						i += 1
					end
					mem32[dec + RangeDec.code] = code
					mem64[dec + RangeDec.src_pos] = i
					res = 1
				end
			end
		end
		ret
	end

dec_init_raw:
	do
		let dec_in @ abi.arg0, src_in @ abi.arg1, slen_in @ abi.arg2
		let dec @ abi.s0
		let code @ abi.t0, b @ abi.t1, i @ abi.arg3
		let res @ abi.ret0

		if dec_in == 0 then
			res = 0
			ret
		end

		frame save abi.s0, align 16
			dec := dec_in
			mem64[dec + RangeDec.src] = src_in
			mem64[dec + RangeDec.src_len] = slen_in
			code = 0
			mem64[dec + RangeDec.src_pos] = code
			mem32[dec + RangeDec.code] = code
			mem32[dec + RangeDec.err] = code
			code = -1
			code >>= 32
			mem32[dec + RangeDec.range] = code

			if src_in == 0 then
				code = 1
				mem32[dec + RangeDec.err] = code
				res = 0
			elseif slen_in <u 4 then
				code = 1
				mem32[dec + RangeDec.err] = code
				res = 0
			else
				code = 0
				i = 0
				while i <u 4 do
					code <<= 8
					b = mem8[src_in + i]
					code |= b
					i += 1
				end
				mem32[dec + RangeDec.code] = code
				mem64[dec + RangeDec.src_pos] = i
				res = 1
			end
		end
		ret
	end

dec_bit:
	do
		let dec_in @ abi.arg0, prob_in @ abi.arg1
		let dec @ abi.s0, prob @ abi.s1, bit @ abi.s2
		let a0 @ abi.arg0, rng @ abi.arg2, code @ abi.arg3
		let p @ abi.t0, bound @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if dec_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if prob_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		p = mem32[dec_in + RangeDec.err]
		if p ~= 0 then
			r0 = 0
			r1 = 0
			ret
		end
		p = mem16[prob_in]
		if p == 0 then
			p = 1
			mem32[dec_in + RangeDec.err] = p
			r0 = 0
			r1 = 0
			ret
		end
		if p >=u BIT_MODEL_TOTAL then
			p = 1
			mem32[dec_in + RangeDec.err] = p
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			dec := dec_in
			prob := prob_in

			p = mem16[prob]
			rng = mem32[dec + RangeDec.range]
			code = mem32[dec + RangeDec.code]
			bound := rng
			bound >>= 11
			bound *= p

			if code <u bound then
				mem32[dec + RangeDec.range] = bound
				code = BIT_MODEL_TOTAL
				code -= p
				code >>= MOVE_BITS
				p += code
				mem16[prob] = p
				bit = 0
			else
				rng -= bound
				code -= bound
				mem32[dec + RangeDec.range] = rng
				mem32[dec + RangeDec.code] = code
				code := p
				code >>= MOVE_BITS
				p -= code
				mem16[prob] = p
				bit = 1
			end

			a0 := dec
			invoke _dec_normalize
			if r0 == 0 then
				r0 = 0
				r1 = 0
			else
				r0 := bit
				r1 = 1
			end
		end
		ret
	end

dec_direct:
	do
		let dec_in @ abi.arg0, nb_in @ abi.arg1
		let dec @ abi.s0, i @ abi.s1, acc @ abi.s2, rng @ abi.s3, code @ abi.s4
		let pos @ abi.arg1, slen @ abi.arg2, src @ abi.arg3
		let tmp @ abi.t0, b @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		tmp := nb_in
		tmp <<= 32
		tmp >>= 32
		if dec_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		b = mem32[dec_in + RangeDec.err]
		if b ~= 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if tmp == 0 then
			r0 = 0
			r1 = 1
			ret
		end
		if tmp >u 32 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			dec := dec_in
			i := tmp
			acc = 0
			rng = mem32[dec + RangeDec.range]
			code = mem32[dec + RangeDec.code]
			pos = mem64[dec + RangeDec.src_pos]
			slen = mem64[dec + RangeDec.src_len]
			src = mem64[dec + RangeDec.src]
			tmp = 1

			while i >u 0 do
				i -= 1
				rng >>= 1
				acc <<= 1
				if code >=u rng then
					code -= rng
					acc |= 1
				end
				b := rng
				b >>= 24
				if b == 0 then
					if pos >=u slen then
						b = 1
						mem32[dec + RangeDec.err] = b
						tmp = 0
						break
					end
					code <<= 8
					code <<= 32
					code >>= 32
					rng <<= 8
					rng <<= 32
					rng >>= 32
					b = mem8[src + pos]
					pos += 1
					code |= b
				end
			end

			if tmp == 0 then
				r0 = 0
				r1 = 0
			else
				mem32[dec + RangeDec.range] = rng
				mem32[dec + RangeDec.code] = code
				mem64[dec + RangeDec.src_pos] = pos
				r0 := acc
				r1 = 1
			end
		end
		ret
	end

dec_get_freq:
	do
		let dec_in @ abi.arg0, tot_in @ abi.arg1
		let dec @ abi.s0, tot @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1
		let tmp @ abi.t0
		let r0 @ abi.ret0, r1 @ abi.ret1

		if dec_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		tmp = mem32[dec_in + RangeDec.err]
		if tmp ~= 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, align 16
			dec := dec_in
			tot := tot_in
			tot <<= 32
			tot >>= 32

			tmp = 1
			tmp <<= 24
			if tot == 0 then
				r0 = 0
				r1 = 0
			elseif tot >u tmp then
				r0 = 0
				r1 = 0
			else
				a0 = mem32[dec + RangeDec.range]
				a1 := tot
				invoke _udiv64
				if r0 == 0 then
					tmp = 1
					mem32[dec + RangeDec.err] = tmp
					r0 = 0
					r1 = 0
				else
					a1 := r0
					a0 = mem32[dec + RangeDec.code]
					invoke _udiv64
					if r0 >=u tot then
						tmp = 1
						mem32[dec + RangeDec.err] = tmp
						r0 = 0
						r1 = 0
					else
						r1 = 1
					end
				end
			end
		end
		ret
	end

dec_update:
	do
		let dec_in @ abi.arg0, clow_in @ abi.arg1, freq_in @ abi.arg2, tot_in @ abi.arg3
		let dec @ abi.s0, clow @ abi.s1, freq @ abi.s2, tot @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1
		let tmp @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		if dec_in == 0 then
			res = 0
			ret
		end
		tmp = mem32[dec_in + RangeDec.err]
		if tmp ~= 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			dec := dec_in
			clow := clow_in
			clow <<= 32
			clow >>= 32
			freq := freq_in
			freq <<= 32
			freq >>= 32
			tot := tot_in
			tot <<= 32
			tot >>= 32

			t1 = 1
			t1 <<= 24
			res = 1
			if tot == 0 then
				res = 0
			elseif tot >u t1 then
				res = 0
			elseif freq == 0 then
				res = 0
			elseif clow >=u tot then
				res = 0
			else
				tmp := tot
				tmp -= clow
				if freq >u tmp then
					res = 0
				end
			end

			if res ~= 0 then
				a0 = mem32[dec + RangeDec.range]
				a1 := tot
				invoke _udiv64
				if res == 0 then
					tmp = 1
					mem32[dec + RangeDec.err] = tmp
					res = 0
				else
					tmp := res
					tmp *= clow
					t1 = mem32[dec + RangeDec.code]
					t1 -= tmp
					mem32[dec + RangeDec.code] = t1

					tmp := res
					tmp *= freq
					mem32[dec + RangeDec.range] = tmp

					a0 := dec
					invoke _dec_normalize
				end
			end
		end
		ret
	end

end
