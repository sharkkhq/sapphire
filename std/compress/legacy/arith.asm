// std/compress/legacy/arith.asm — Layer 1: Classic Adaptive Order-0 & Order-1 Arithmetic Coding
// Dependencies: std/enc/range_coder.asm ONLY (zero OS/syscall references, 0 bytes on import, --no-simd, pin-safe)
// Portable multi-target (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`).
// Self-framing wire format: [order: u8][orig_len: uleb128][range_coded_stream (when orig_len > 0)].
// Regions: text

module_version 1, 0, 0

import "std/enc/range_coder.asm" as rc

SCRATCH_HDR = 64
CTX_FREQ_OFF = 0
CTX_FENW_OFF = 512
CTX_TOT_OFF = 1024
CTX_SIZE = 1040
MAX_TOTAL = 16384
INC = 4

// ============================================================================
// Parameters Struct
// ============================================================================

struct ArithParams, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	dst_cap: usize
	scratch: ptr
	scratch_len: usize
	order: u32
	_pad: u32
end

assert ArithParams.SIZE == 56
assert ArithParams.ALIGN == 8
assert ArithParams.src == 0
assert ArithParams.src_len == 8
assert ArithParams.dst == 16
assert ArithParams.dst_cap == 24
assert ArithParams.scratch == 32
assert ArithParams.scratch_len == 40
assert ArithParams.order == 48

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

contract _ctx_init
	inputs    abi.arg0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _ctx_cum_low
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _ctx_find
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

contract _ctx_update
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

// hydro: function scratch_size(order: u32): usize
contract scratch_size
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function compress(p: *const ArithParams): (usize, bool)
contract compress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

// hydro: function decompress(p: *const ArithParams): (usize, bool)
contract decompress
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

// ============================================================================
// Text Region
// ============================================================================

region text, align=16

// _ctx_init(ctx: *u8)
// Initializes 256 symbol frequencies to 1, Fenwick tree to lowbit(i), total = 256.
_ctx_init:
	do
		let ctx @ abi.arg0
		let i @ abi.arg1, off @ abi.arg2
		let val @ abi.t0, neg @ abi.t1

		i = 0
		val = 1
		while i <u 256 do
			off := i
			off <<= 1
			mem16[ctx + off] = val
			i += 1
		end

		i = 1
		while i <=u 256 do
			neg = 0
			neg -= i
			val := i
			val &= neg
			off := i
			off -= 1
			off <<= 1
			off += CTX_FENW_OFF
			mem16[ctx + off] = val
			i += 1
		end

		val = 256
		mem32[ctx + CTX_TOT_OFF] = val
		ret
	end

// _ctx_cum_low(ctx: *const u8, sym: u32) -> cum_low: u32
_ctx_cum_low:
	do
		let ctx @ abi.arg0, idx @ abi.arg1
		let off @ abi.arg2, acc @ abi.arg3
		let v @ abi.t0, neg @ abi.t1
		let res @ abi.ret0

		idx <<= 32
		idx >>= 32
		acc = 0
		while idx >u 0 do
			off := idx
			off -= 1
			off <<= 1
			off += CTX_FENW_OFF
			v = mem16[ctx + off]
			acc += v
			neg = 0
			neg -= idx
			v := idx
			v &= neg
			idx -= v
		end
		res := acc
		ret
	end

// _ctx_find(ctx: *const u8, target: u32) -> (sym: u32, cum_low: u32)
_ctx_find:
	do
		let ctx_in @ abi.arg0, tgt_in @ abi.arg1
		let pos @ abi.s0, step @ abi.s1
		let rem @ abi.arg2, nxt @ abi.arg3
		let v @ abi.t0, orig @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.s0, abi.s1, align 16
			orig := tgt_in
			orig <<= 32
			orig >>= 32
			rem := orig
			pos = 0
			step = 128
			while step >u 0 do
				nxt := pos
				nxt += step
				v := nxt
				v -= 1
				v <<= 1
				v += CTX_FENW_OFF
				v = mem16[ctx_in + v]
				if v <=u rem then
					rem -= v
					pos := nxt
				end
				step >>= 1
			end
			orig -= rem
			r0 := pos
			r1 := orig
		end
		ret
	end

// _ctx_update(ctx: *u8, sym: u32)
// Adds INC to freq[sym], halves all freqs and rebuilds Fenwick if total >= MAX_TOTAL.
_ctx_update:
	do
		let ctx_in @ abi.arg0, sym_in @ abi.arg1
		let ctx @ abi.s0, i @ abi.s1
		let off @ abi.arg2, tot @ abi.arg3
		let v @ abi.t0, t1 @ abi.t1

		frame save abi.s0, abi.s1, align 16
			ctx := ctx_in
			i := sym_in
			i <<= 32
			i >>= 32

			off := i
			off <<= 1
			v = mem16[ctx + off]
			v += INC
			mem16[ctx + off] = v

			tot = mem32[ctx + CTX_TOT_OFF]
			tot += INC
			mem32[ctx + CTX_TOT_OFF] = tot

			t1 = MAX_TOTAL
			if tot >=u t1 then
				tot = 0
				i = 0
				while i <u 256 do
					off := i
					off <<= 1
					v = mem16[ctx + off]
					v += 1
					v >>= 1
					mem16[ctx + off] = v
					t1 := off
					t1 += CTX_FENW_OFF
					mem16[ctx + t1] = v
					tot += v
					i += 1
				end
				mem32[ctx + CTX_TOT_OFF] = tot

				i = 1
				while i <=u 256 do
					t1 = 0
					t1 -= i
					v := i
					v &= t1
					v += i
					if v <=u 256 then
						off := i
						off -= 1
						off <<= 1
						off += CTX_FENW_OFF
						t1 = mem16[ctx + off]
						off := v
						off -= 1
						off <<= 1
						off += CTX_FENW_OFF
						v = mem16[ctx + off]
						v += t1
						mem16[ctx + off] = v
					end
					i += 1
				end
			else
				i += 1
				while i <=u 256 do
					off := i
					off -= 1
					off <<= 1
					off += CTX_FENW_OFF
					v = mem16[ctx + off]
					v += INC
					mem16[ctx + off] = v
					t1 = 0
					t1 -= i
					v := i
					v &= t1
					i += v
				end
			end
		end
		ret
	end

scratch_size:
	do
		let ord @ abi.arg0
		let res @ abi.ret0
		let tmp @ abi.t0

		tmp := ord
		tmp <<= 32
		tmp >>= 32
		if tmp == 0 then
			res = SCRATCH_HDR + CTX_SIZE
		elseif tmp == 1 then
			res = CTX_SIZE
			res <<= 8
			res += SCRATCH_HDR
		else
			res = 0
		end
		ret
	end

compress:
	do
		let p_in @ abi.arg0
		let p @ abi.s0, scratch @ abi.s1, i @ abi.s2, prev @ abi.s3, hdr_len @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(l_order: u64, l_slen: u64, l_ctx: u64, l_sym: u64, l_dst: u64, l_ok: u64), align 16
			p := p_in
			t0 = mem32[p + ArithParams.order]
			if t0 >u 1 then
				r0 = 0
				r1 = 0
			else
				mem64[stack + frame.l_order] = t0
				a0 := t0
				invoke scratch_size
				t1 = mem64[p + ArithParams.scratch_len]
				scratch = mem64[p + ArithParams.scratch]
				i = mem64[p + ArithParams.dst]
				mem64[stack + frame.l_dst] = i
				prev = mem64[p + ArithParams.src_len]
				mem64[stack + frame.l_slen] = prev
				hdr_len = mem64[p + ArithParams.src]

				if scratch == 0 then
					r0 = 0
					r1 = 0
				elseif t1 <u r0 then
					r0 = 0
					r1 = 0
				elseif i == 0 then
					r0 = 0
					r1 = 0
				elseif prev >u 0 then
					if hdr_len == 0 then
						r0 = 0
						r1 = 0
					else
						r1 = 1
					end
				else
					r1 = 1
				end

				if r1 ~= 0 then
					// Write header: [order: u8][orig_len: uleb128]
					t1 = mem64[p + ArithParams.dst_cap]
					if t1 <u 2 then
						r0 = 0
						r1 = 0
					else
						t0 = mem64[stack + frame.l_order]
						mem8[i] = t0
						hdr_len = 1
						r1 = 1
						a0 = 1
						while a0 ~= 0 do
							if hdr_len >=u t1 then
								r1 = 0
								break
							end
							t0 := prev
							t0 &= 0x7F
							prev >>= 7
							if prev ~= 0 then
								t0 |= 0x80
							end
							mem8[i + hdr_len] = t0
							hdr_len += 1
							if prev == 0 then
								a0 = 0
							end
						end

						if r1 == 0 then
							r0 = 0
							r1 = 0
						else
							prev = mem64[stack + frame.l_slen]
							if prev == 0 then
								r0 := hdr_len
								r1 = 1
							else
								t0 = mem64[stack + frame.l_order]
								if t0 == 0 then
									prev = 1
								else
									prev = 256
								end
								i = 0
								while i <u prev do
									a0 := i
									t0 = CTX_SIZE
									a0 *= t0
									a0 += scratch
									a0 += SCRATCH_HDR
									invoke _ctx_init
									i += 1
								end

								a0 := scratch
								a1 = mem64[stack + frame.l_dst]
								a1 += hdr_len
								a2 = mem64[p + ArithParams.dst_cap]
								a2 -= hdr_len
								invoke rc.enc_init

								i = 0
								prev = 0
								t0 = 1
								mem64[stack + frame.l_ok] = t0
								t0 = mem64[stack + frame.l_slen]
								while i <u t0 do
									t1 = mem64[p + ArithParams.src]
									t0 = mem8[t1 + i]
									mem64[stack + frame.l_sym] = t0

									t1 = mem64[stack + frame.l_order]
									if t1 == 0 then
										a0 := scratch
										a0 += SCRATCH_HDR
									else
										a0 := prev
										t1 = CTX_SIZE
										a0 *= t1
										a0 += scratch
										a0 += SCRATCH_HDR
									end
									mem64[stack + frame.l_ctx] = a0

									a1 = mem64[stack + frame.l_sym]
									invoke _ctx_cum_low
									a1 := r0
									a0 := scratch
									t1 = mem64[stack + frame.l_ctx]
									t0 = mem64[stack + frame.l_sym]
									t0 <<= 1
									a2 = mem16[t1 + t0]
									a3 = mem32[t1 + CTX_TOT_OFF]
									invoke rc.enc_cum
									if r0 == 0 then
										t0 = 0
										mem64[stack + frame.l_ok] = t0
										break
									end

									a0 = mem64[stack + frame.l_ctx]
									a1 = mem64[stack + frame.l_sym]
									invoke _ctx_update

									prev = mem64[stack + frame.l_sym]
									i += 1
									t0 = mem64[stack + frame.l_slen]
								end

								t0 = mem64[stack + frame.l_ok]
								if t0 == 0 then
									r0 = 0
									r1 = 0
								else
									a0 := scratch
									invoke rc.enc_finish
									if r1 == 0 then
										r0 = 0
										r1 = 0
									else
										r0 += hdr_len
										r1 = 1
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

decompress:
	do
		let p_in @ abi.arg0
		let p @ abi.s0, scratch @ abi.s1, i @ abi.s2, prev @ abi.s3, hdr_len @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(l_order: u64, l_olen: u64, l_ctx: u64, l_sym: u64, l_clow: u64, l_dst: u64, l_ok: u64), align 16
			p := p_in
			t0 = mem64[p + ArithParams.src]
			t1 = mem64[p + ArithParams.src_len]
			scratch = mem64[p + ArithParams.scratch]
			if t0 == 0 then
				r0 = 0
				r1 = 0
			elseif t1 <u 2 then
				r0 = 0
				r1 = 0
			elseif scratch == 0 then
				r0 = 0
				r1 = 0
			else
				i = mem8[t0]
				if i >u 1 then
					r0 = 0
					r1 = 0
				else
					mem64[stack + frame.l_order] = i
					hdr_len = 1
					prev = 0
					i = 0
					r1 = 0
					while hdr_len <u t1 do
						a0 = mem8[t0 + hdr_len]
						hdr_len += 1
						a1 := a0
						a1 &= 0x7F
						if i == 63 then
							if a1 >u 1 then
								r1 = 0
								break
							end
						elseif i >u 63 then
							r1 = 0
							break
						end
						a2 := a1
						if_arch x86
							push rcx
							mov rcx, @i
							shl @a2, cl
							pop rcx
						elseif_arch aarch64
							lsl @a2, @a2, @i
						end
						prev |= a2
						a0 &= 0x80
						if a0 == 0 then
							r1 = 1
							break
						end
						i += 7
					end

					if r1 == 0 then
						r0 = 0
						r1 = 0
					else
						mem64[stack + frame.l_olen] = prev
						t0 = mem64[p + ArithParams.dst_cap]
						t1 = mem64[p + ArithParams.dst]
						mem64[stack + frame.l_dst] = t1
						if prev >u t0 then
							r0 = 0
							r1 = 0
						elseif prev == 0 then
							r0 = 0
							r1 = 1
						elseif t1 == 0 then
							r0 = 0
							r1 = 0
						else
							a0 = mem64[stack + frame.l_order]
							invoke scratch_size
							t1 = mem64[p + ArithParams.scratch_len]
							if t1 <u r0 then
								r0 = 0
								r1 = 0
							else
								a0 := scratch
								a1 = mem64[p + ArithParams.src]
								a1 += hdr_len
								a2 = mem64[p + ArithParams.src_len]
								a2 -= hdr_len
								invoke rc.dec_init
								if r0 == 0 then
									r0 = 0
									r1 = 0
								else
									t0 = mem64[stack + frame.l_order]
									if t0 == 0 then
										prev = 1
									else
										prev = 256
									end
									i = 0
									while i <u prev do
										a0 := i
										t0 = CTX_SIZE
										a0 *= t0
										a0 += scratch
										a0 += SCRATCH_HDR
										invoke _ctx_init
										i += 1
									end

									i = 0
									prev = 0
									t0 = 1
									mem64[stack + frame.l_ok] = t0
									t0 = mem64[stack + frame.l_olen]
									while i <u t0 do
										t1 = mem64[stack + frame.l_order]
										if t1 == 0 then
											a0 := scratch
											a0 += SCRATCH_HDR
										else
											a0 := prev
											t1 = CTX_SIZE
											a0 *= t1
											a0 += scratch
											a0 += SCRATCH_HDR
										end
										mem64[stack + frame.l_ctx] = a0

										a1 = mem32[a0 + CTX_TOT_OFF]
										a0 := scratch
										invoke rc.dec_get_freq
										if r1 == 0 then
											t0 = 0
											mem64[stack + frame.l_ok] = t0
											break
										end
										t1 = mem64[stack + frame.l_ctx]
										t0 = mem32[t1 + CTX_TOT_OFF]
										if r0 >=u t0 then
											t0 = 0
											mem64[stack + frame.l_ok] = t0
											break
										end

										a1 := r0
										a0 := t1
										invoke _ctx_find
										mem64[stack + frame.l_sym] = r0
										mem64[stack + frame.l_clow] = r1

										a1 := r1
										a0 := scratch
										t1 = mem64[stack + frame.l_ctx]
										t0 = mem64[stack + frame.l_sym]
										t0 <<= 1
										a2 = mem16[t1 + t0]
										a3 = mem32[t1 + CTX_TOT_OFF]
										invoke rc.dec_update
										if r0 == 0 then
											t0 = 0
											mem64[stack + frame.l_ok] = t0
											break
										end

										t1 = mem64[stack + frame.l_dst]
										t0 = mem64[stack + frame.l_sym]
										mem8[t1 + i] = t0

										a0 = mem64[stack + frame.l_ctx]
										a1 := t0
										invoke _ctx_update

										prev = mem64[stack + frame.l_sym]
										i += 1
										t0 = mem64[stack + frame.l_olen]
									end

									t0 = mem64[stack + frame.l_ok]
									if t0 == 0 then
										r0 = 0
										r1 = 0
									else
										r0 = mem64[stack + frame.l_olen]
										r1 = 1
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

end
