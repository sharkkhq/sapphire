// std/compress/corphish/watergun.asm — Layer 1: Corphish Tier 3 (WaterGun) Fast Planar LZ
// Dependencies: std/compress/corphish/format.asm, std/compress/corphish/entropy.asm
// Freestanding, zero OS/syscalls, 0 bytes on import, --no-simd, pin-safe.
// Portable 6-ABI (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`, `darwin_x64`, `win64_a64`).
// Wire format per docs/corphish-spec.md §4.2:
//   7 sub-streams in exact order:
//     1. tokens      (ent, RAW|RLE|HUFF4 = 0x07; raw_len <= (q_raw_len / 3) + 1)
//     2. literals    (ent, 0x07; raw_len <= q_raw_len)
//     3. offsets_lo  (ent, 0x07; raw_len <= tokens.raw_len)
//     4. offsets_hi  (ent, 0x07; offsets_hi.raw_len == offsets_lo.raw_len)
//     5. offsets_ext (raw ULEB128(ext_len) + ext_len bytes)
//     6. lit_extra   (ent, 0x07; fast extra-length format)
//     7. ml_extra    (ent, 0x07; fast extra-length format)
// Regions: text

module_version 1, 0, 0

import "std/compress/corphish/format.asm" as fmt
import "std/compress/corphish/entropy.asm" as ent

// ============================================================================
// Constants
// ============================================================================

WG_ALLOWED_MODES = 7
WG_HASH_BITS     = 14
WG_HASH_SIZE     = 16384
WG_HASH_BYTES    = 65536
WG_HASH_MULT     = 0x9E3779B1
WG_MIN_MATCH     = 3
WG_MAX_WINDOW    = fmt.MAX_WINDOW
WG_ENC_FIXED     = 98304
WG_DEC_FIXED     = 32768
WG_ENT_DEC_SCR   = 16384
WG_ULEB_MAX      = 268435455

// ============================================================================
// Structs (layout=c)
// ============================================================================

struct WaterGunParams, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	dst_cap: usize
	scratch: ptr
	scratch_len: usize
	hist_base: ptr
	hist_pos: usize
	rep_ptr: ptr
	effort: u32
	_pad: u32
	qflags_out: ptr
end

assert WaterGunParams.src == 0
assert WaterGunParams.src_len == 8
assert WaterGunParams.dst == 16
assert WaterGunParams.dst_cap == 24
assert WaterGunParams.scratch == 32
assert WaterGunParams.scratch_len == 40
assert WaterGunParams.hist_base == 48
assert WaterGunParams.hist_pos == 56
assert WaterGunParams.rep_ptr == 64
assert WaterGunParams.effort == 72
assert WaterGunParams._pad == 76
assert WaterGunParams.qflags_out == 80
assert WaterGunParams.SIZE == 88
assert WaterGunParams.ALIGN == 8

// Internal encoder staging state
struct _WgEncState, layout=c
	tok_buf: ptr
	tok_len: usize
	lit_buf: ptr
	lit_len: usize
	olo_buf: ptr
	ohi_buf: ptr
	off_len: usize
	ext_buf: ptr
	ext_len: usize
	lex_buf: ptr
	lex_len: usize
	mex_buf: ptr
	mex_len: usize
	ent_scr: ptr
	ent_scr_len: usize
end

assert _WgEncState.SIZE == 120
assert _WgEncState.ALIGN == 8

// Internal match-probe descriptor (passed to _wg_probe_match)
struct _WgProbeCtx, layout=c
	ht: ptr
	hbase: ptr
	src: ptr
	slen: usize
	hpos: usize
	rep0: u64
	rep1: u64
	rep2: u64
	out_mlen: u64
	out_moff: u64
	out_oc: u64
end

assert _WgProbeCtx.SIZE == 88
assert _WgProbeCtx.ALIGN == 8

// Internal decoder sub-stream pointers & lengths
struct _WgDecStreams, layout=c
	tok_ptr: ptr
	tok_len: usize
	lit_ptr: ptr
	lit_len: usize
	olo_ptr: ptr
	ohi_ptr: ptr
	off_len: usize
	ext_ptr: ptr
	ext_len: usize
	lex_ptr: ptr
	lex_len: usize
	mex_ptr: ptr
	mex_len: usize
end

assert _WgDecStreams.SIZE == 104
assert _WgDecStreams.ALIGN == 8

// ============================================================================
// Public Contracts
// ============================================================================

// hydro: function enc_scratch_size(max_q_len: usize): usize
contract enc_scratch_size
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function dec_scratch_size(max_q_len: usize): usize
contract dec_scratch_size
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function encode_quantum(p: *const WaterGunParams): (usize, bool)
contract encode_quantum
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 1376
	stack_net 0
end

// hydro: function decode_quantum(p: *const WaterGunParams): (usize, bool)
contract decode_quantum
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 1568
	stack_net 0
end

// ============================================================================
// Private Helper Contracts
// ============================================================================

contract _wg_write_uleb
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _wg_read_uleb
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _wg_write_extra
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _wg_read_extra
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _wg_probe_match
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _wg_emit_token
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _wg_enc_substream
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 880
	stack_net 0
end

contract _wg_dec_substream
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 1168
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// Returns required encoder scratch size: 9 * max_q_len + 98304.
enc_scratch_size:
	do
		let max_q @ abi.arg0, tmp @ abi.t0, res @ abi.ret0
		tmp := max_q
		tmp <<= 3
		tmp += max_q
		movi @res, WG_ENC_FIXED
		res += tmp
		ret
	end

// Returns required decoder scratch size: 2 * max_q_len + 32768 (matches format.decompress_scratch_size).
dec_scratch_size:
	do
		let max_q @ abi.arg0, tmp @ abi.t0, res @ abi.ret0
		tmp := max_q
		tmp <<= 1
		movi @res, WG_DEC_FIXED
		res += tmp
		ret
	end

// Writes canonical ULEB128 (max 4 bytes) at dst + pos. Returns new pos, or 0 on error.
_wg_write_uleb:
	do
		let dst_in @ abi.arg0, pos_in @ abi.arg1, cap_in @ abi.arg2, val_in @ abi.arg3
		let dst @ abi.s0, pos @ abi.s1, cap @ abi.s2, val @ abi.s3
		let bval @ abi.t0, lim @ abi.t1, res @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			dst := dst_in
			pos := pos_in
			cap := cap_in
			val := val_in
			movi @lim, WG_ULEB_MAX
			if val >u lim then
				res = 0
			else
				res = 1
				while res ~= 0 do
					if pos >=u cap then
						pos = 0
						break
					end
					bval := val
					bval &= 127
					val >>= 7
					if val ~= 0 then
						bval |= 128
					end
					mem8[dst + pos] = bval
					pos += 1
					if val == 0 then
						break
					end
				end
				res := pos
			end
		end
		ret
	end

// Reads canonical ULEB128 (max 4 bytes) at src + pos.
// Returns (val, new_pos); new_pos == 0 indicates failure.
_wg_read_uleb:
	do
		let src_in @ abi.arg0, pos_in @ abi.arg1, lim_in @ abi.arg2
		let src @ abi.s0, pos @ abi.s1, lim @ abi.s2, acc @ abi.s3, sh @ abi.s4
		let bval @ abi.t0, part @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			src := src_in
			pos := pos_in
			lim := lim_in
			acc = 0
			sh = 0
			r0 = 0
			r1 = 0

			while pos <u lim do
				bval = mem8[src + pos]
				pos += 1
				part := bval
				part &= 127
				if sh >u 0 then
					if bval <u 128 then
						if part == 0 then
							r0 = 0
							r1 = 0
							break
						end
					end
				end
				match sh
					when 7 then
						part <<= 7
					when 14 then
						part <<= 14
					when 21 then
						part <<= 21
				end
				acc |= part
				if bval <u 128 then
					r0 := acc
					r1 := pos
					break
				end
				sh += 7
				if sh >=u 28 then
					r0 = 0
					r1 = 0
					break
				end
			end
		end
		ret
	end

// Encodes fast extra-length value val at buf + pos. Returns new pos.
_wg_write_extra:
	do
		let buf @ abi.arg0, pos @ abi.arg1, val @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0

		if val <u 254 then
			mem8[buf + pos] = val
			res := pos
			res += 1
		else
			movi @t0, 65789
			if val <=u t0 then
				t1 = 254
				mem8[buf + pos] = t1
				t1 := val
				t1 -= 254
				t0 := buf
				t0 += pos
				mem16[t0 + 1] = t1
				res := pos
				res += 3
			else
				t1 = 255
				mem8[buf + pos] = t1
				t0 := buf
				t0 += pos
				mem32[t0 + 1] = val
				res := pos
				res += 5
			end
		end
		ret
	end

// Decodes fast extra-length value from buf[pos..lim).
// Returns (val, new_pos); new_pos == 0 indicates error (truncated or non-canonical).
_wg_read_extra:
	do
		let buf_in @ abi.arg0, pos_in @ abi.arg1, lim_in @ abi.arg2
		let buf @ abi.s0, pos @ abi.s1, lim @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, align 16
			buf := buf_in
			pos := pos_in
			lim := lim_in
			if pos >=u lim then
				r0 = 0
				r1 = 0
			else
				t0 = mem8[buf + pos]
				pos += 1
				if t0 <u 254 then
					r0 := t0
					r1 := pos
				elseif t0 == 254 then
					t1 := lim
					t1 -= pos
					if t1 <u 2 then
						r0 = 0
						r1 = 0
					else
						t0 = mem16[buf + pos]
						t0 += 254
						pos += 2
						r0 := t0
						r1 := pos
					end
				else
					t1 := lim
					t1 -= pos
					if t1 <u 4 then
						r0 = 0
						r1 = 0
					else
						t0 = mem32[buf + pos]
						movi @t1, 65789
						if t0 <=u t1 then
							r0 = 0
							r1 = 0
						else
							pos += 4
							r0 := t0
							r1 := pos
						end
					end
				end
			end
		end
		ret
	end

// Probes repeat offsets and hash table at position ip; updates hash table.
// arg0 = _WgProbeCtx*, arg1 = ip. Writes out_mlen, out_moff, out_oc into ctx.
_wg_probe_match:
	do
		let ctx_in @ abi.arg0, ip_in @ abi.arg1
		let ctx @ abi.s0, cur @ abi.s1, max_ml @ abi.s2, abs_pos @ abi.s3, best_ml @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cand: u64, hbase: u64, cur3: u64), align 16
			ctx := ctx_in
			cur = mem64[ctx + _WgProbeCtx.src]
			cur += ip_in
			max_ml = mem64[ctx + _WgProbeCtx.slen]
			max_ml -= ip_in
			abs_pos = mem64[ctx + _WgProbeCtx.hpos]
			abs_pos += ip_in
			t0 = mem64[ctx + _WgProbeCtx.hbase]
			mem64[stack + frame.hbase] = t0

			// Hash 3 bytes at cur (caller ensures max_ml >= 4), read old candidate, store abs_pos
			t0 = mem32[cur]
			t0 &= 0xFFFFFF
			mem64[stack + frame.cur3] = t0
			movi @t1, WG_HASH_MULT
			t0 *= t1
			t0 <<= 32
			t0 >>= 50
			t0 <<= 2
			a0 = mem64[ctx + _WgProbeCtx.ht]
			a1 = mem32[a0 + t0]
			mem64[stack + frame.cand] = a1
			mem32[a0 + t0] = abs_pos

			best_ml = 0
			mem64[ctx + _WgProbeCtx.out_mlen] = best_ml
			mem64[ctx + _WgProbeCtx.out_moff] = best_ml
			mem64[ctx + _WgProbeCtx.out_oc] = best_ml

			// 1. Check rep0, rep1, rep2
			a2 = 0
			while a2 <u 3 do
				if a2 == 0 then
					a1 = mem64[ctx + _WgProbeCtx.rep0]
				elseif a2 == 1 then
					a1 = mem64[ctx + _WgProbeCtx.rep1]
				else
					a1 = mem64[ctx + _WgProbeCtx.rep2]
				end
				if a1 <=u abs_pos then
					a0 = mem64[stack + frame.hbase]
					t0 := abs_pos
					t0 -= a1
					a0 += t0
					t0 = mem32[a0]
					t0 &= 0xFFFFFF
					t1 = mem64[stack + frame.cur3]
					if t0 == t1 then
						a3 = 3
						while a3 <u max_ml do
							t0 := max_ml
							t0 -= a3
							if t0 <u 8 then
								break
							end
							t0 = mem64[a0 + a3]
							t1 = mem64[cur + a3]
							t0 ^= t1
							if t0 ~= 0 then
								if_arch x86_64
									bsf @t1, @t0
								elseif_arch aarch64
									rbit @t1, @t0
									clz @t1, @t1
								end
								t1 >>= 3
								a3 += t1
								goto .wg_rep_ext_done
							end
							a3 += 8
						end
						while a3 <u max_ml do
							t0 = mem8[a0 + a3]
							t1 = mem8[cur + a3]
							if t0 ~= t1 then
								break
							end
							a3 += 1
						end
						.wg_rep_ext_done:
						if a3 >u best_ml then
							best_ml := a3
							mem64[ctx + _WgProbeCtx.out_mlen] = best_ml
							mem64[ctx + _WgProbeCtx.out_moff] = a1
							mem64[ctx + _WgProbeCtx.out_oc] = a2
						end
					end
				end
				a2 += 1
			end

			// 2. Check hash candidate (prefer explicit match if strictly longer than rep + 1, or if no rep found)
			a1 = mem64[stack + frame.cand]
			movi @t0, 0xFFFFFFFF
			if a1 ~= t0 then
				if a1 <u abs_pos then
					a2 := abs_pos
					a2 -= a1
					movi @t0, WG_MAX_WINDOW
					if a2 <=u t0 then
						a0 = mem64[stack + frame.hbase]
						a0 += a1
						// Quick rejection at best_ml + 1 when rep already matched
						if best_ml >u 0 then
							t0 := best_ml
							t0 += 1
							if t0 >=u max_ml then
								goto .wg_pm_done
							end
							t1 = mem8[a0 + t0]
							a3 = mem8[cur + t0]
							if t1 ~= a3 then
								goto .wg_pm_done
							end
						end
						t0 = mem32[a0]
						t0 &= 0xFFFFFF
						t1 = mem64[stack + frame.cur3]
						if t0 == t1 then
							a3 = 3
							while a3 <u max_ml do
								t0 := max_ml
								t0 -= a3
								if t0 <u 8 then
									break
								end
								t0 = mem64[a0 + a3]
								t1 = mem64[cur + a3]
								t0 ^= t1
								if t0 ~= 0 then
									if_arch x86_64
										bsf @t1, @t0
									elseif_arch aarch64
										rbit @t1, @t0
										clz @t1, @t1
									end
									t1 >>= 3
									a3 += t1
									goto .wg_hash_ext_done
								end
								a3 += 8
							end
							while a3 <u max_ml do
								t0 = mem8[a0 + a3]
								t1 = mem8[cur + a3]
								if t0 ~= t1 then
									break
								end
								a3 += 1
							end
							.wg_hash_ext_done:
							// Beat rep only if no rep (best_ml == 0) or strictly longer by >= 2
							t0 := best_ml
							if t0 >u 0 then
								t0 += 1
							end
							if a3 >u t0 then
								best_ml := a3
								mem64[ctx + _WgProbeCtx.out_mlen] = best_ml
								mem64[ctx + _WgProbeCtx.out_moff] = a2
								a1 = 3
								mem64[ctx + _WgProbeCtx.out_oc] = a1
							end
						end
					end
				end
			end
			.wg_pm_done:
		end
		ret
	end

// Appends one LZ token + literals + extra lengths + split offset into _WgEncState.
// arg0 = _WgEncState*, arg1 = lit_src_ptr, arg2 = lit_len, arg3 = match_desc (u64[3]: off_code, moff, mlen).
// When mlen == 0, emits final literal-only token (ml_code = 0, off_code = 0).
_wg_emit_token:
	do
		let st_in @ abi.arg0, lsrc_in @ abi.arg1, llen_in @ abi.arg2, mdesc_in @ abi.arg3
		let st @ abi.s0, lsrc @ abi.s1, llen @ abi.s2, oc @ abi.s3, mlen @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(moff: u64), align 16
			st := st_in
			lsrc := lsrc_in
			llen := llen_in
			oc = mem64[mdesc_in]
			t0 = mem64[mdesc_in + 8]
			mem64[stack + frame.moff] = t0
			mlen = mem64[mdesc_in + 16]

			// Compute token byte: (lit_code << 5) | (off_code << 3) | ml_code
			t0 := llen
			if t0 >u 7 then
				t0 = 7
			end
			t0 <<= 5

			if mlen == 0 then
				// Final literal-only token: off_code = 0, ml_code = 0
			else
				t1 := oc
				t1 <<= 3
				t0 |= t1
				if mlen >=u 9 then
					t0 |= 7
				else
					t1 := mlen
					t1 -= 2
					t0 |= t1
				end
			end

			a0 = mem64[st + _WgEncState.tok_buf]
			a1 = mem64[st + _WgEncState.tok_len]
			mem8[a0 + a1] = t0
			a1 += 1
			mem64[st + _WgEncState.tok_len] = a1

			// Emit lit_extra if llen >= 7
			if llen >=u 7 then
				a0 = mem64[st + _WgEncState.lex_buf]
				a1 = mem64[st + _WgEncState.lex_len]
				a2 := llen
				a2 -= 7
				invoke _wg_write_extra
				mem64[st + _WgEncState.lex_len] = r0
			end

			// Copy literals into lit_buf
			if llen >u 0 then
				a0 = mem64[st + _WgEncState.lit_buf]
				a1 = mem64[st + _WgEncState.lit_len]
				a0 += a1
				a1 += llen
				mem64[st + _WgEncState.lit_len] = a1

				t0 = 0
				while t0 <u llen do
					t1 := llen
					t1 -= t0
					if t1 <u 8 then
						break
					end
					a2 = mem64[lsrc + t0]
					mem64[a0 + t0] = a2
					t0 += 8
				end
				while t0 <u llen do
					a2 = mem8[lsrc + t0]
					mem8[a0 + t0] = a2
					t0 += 1
				end
			end

			// Emit split offset if mlen > 0 && oc == 3
			if mlen >u 0 then
				if oc == 3 then
					t0 = mem64[stack + frame.moff]
					t1 := t0
					t1 &= 255
					a0 = mem64[st + _WgEncState.olo_buf]
					a1 = mem64[st + _WgEncState.off_len]
					mem8[a0 + a1] = t1

					t0 >>= 8
					a0 = mem64[st + _WgEncState.ohi_buf]
					if t0 <u 0xF0 then
						mem8[a0 + a1] = t0
					else
						movi @a2, 0xFEF
						if t0 <=u a2 then
							t0 -= 0xF0
							t1 := t0
							t1 >>= 8
							t1 += 0xF0
							mem8[a0 + a1] = t1
							a0 = mem64[st + _WgEncState.ext_buf]
							a2 = mem64[st + _WgEncState.ext_len]
							mem8[a0 + a2] = t0
							a2 += 1
							mem64[st + _WgEncState.ext_len] = a2
						else
							t1 = 0xFF
							mem8[a0 + a1] = t1
							movi @a2, 0xFF0
							t0 -= a2
							a0 = mem64[st + _WgEncState.ext_buf]
							a2 = mem64[st + _WgEncState.ext_len]
							mem16[a0 + a2] = t0
							a2 += 2
							mem64[st + _WgEncState.ext_len] = a2
						end
					end

					a1 += 1
					mem64[st + _WgEncState.off_len] = a1
				end

				// Emit ml_extra if mlen >= 9
				if mlen >=u 9 then
					a0 = mem64[st + _WgEncState.mex_buf]
					a1 = mem64[st + _WgEncState.mex_len]
					a2 := mlen
					a2 -= 9
					invoke _wg_write_extra
					mem64[st + _WgEncState.mex_len] = r0
				end
			end
		end
		ret
	end

// Helper: encodes one sub-stream with ent.encode_best.
// arg0 = src, arg1 = src_len, arg2 = desc (u64[4]: dst, dst_cap, ent_scr, ent_scr_len), arg3 = allowed_modes
// Returns (bytes_written, ok).
_wg_enc_substream:
	do
		let src_in @ abi.arg0, slen_in @ abi.arg1, desc_in @ abi.arg2, modes_in @ abi.arg3
		let t0 @ abi.t0, a0 @ abi.arg0

		frame save abi.lr, locals(ep: u64[7]), align 16
			mem64[stack + frame.ep + ent.EntropyEncParams.src] = src_in
			mem64[stack + frame.ep + ent.EntropyEncParams.src_len] = slen_in
			t0 = mem64[desc_in]
			mem64[stack + frame.ep + ent.EntropyEncParams.dst] = t0
			t0 = mem64[desc_in + 8]
			mem64[stack + frame.ep + ent.EntropyEncParams.dst_cap] = t0
			t0 = mem64[desc_in + 16]
			mem64[stack + frame.ep + ent.EntropyEncParams.scratch] = t0
			t0 = mem64[desc_in + 24]
			mem64[stack + frame.ep + ent.EntropyEncParams.scratch_len] = t0
			mem32[stack + frame.ep + ent.EntropyEncParams.allowed_modes] = modes_in
			t0 = 0
			mem32[stack + frame.ep + ent.EntropyEncParams._pad] = t0
			addr_stack @a0, frame.ep
			invoke ent.encode_best
		end
		ret
	end

// Helper: decodes one WaterGun entropy sub-stream (strictly mode <= ENT_HUFF4) with bump-arena allocation.
// arg0 = dec_ctx (u64[6]: src_base, src_pos, src_len, ent_scr, arena_base, arena_state_ptr)
// arg1 = max_raw_len, arg2 = out_ptr_slot, arg3 = out_len_slot
// Returns (new_src_pos, ok).
_wg_dec_substream:
	do
		let ctx_in @ abi.arg0, max_raw_in @ abi.arg1, outp_in @ abi.arg2, outl_in @ abi.arg3
		let ctx @ abi.s0, spos @ abi.s1, arena_dst @ abi.s2, outp @ abi.s3, outl @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a0 @ abi.arg0
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(dp: u64[8]), align 16
			ctx := ctx_in
			outp := outp_in
			outl := outl_in

			spos = mem64[ctx + 8]
			t0 = mem64[ctx + 16]
			if spos >=u t0 then
				r0 = 0
				r1 = 0
				goto .wg_ds_done
			end

			// Enforce WaterGun mode restriction: only ENT_RAW(0), ENT_RLE(1), ENT_HUFF4(2)
			t1 = mem64[ctx]
			t1 += spos
			t0 = mem8[t1]
			if t0 >u ent.ENT_HUFF4 then
				r0 = 0
				r1 = 0
				goto .wg_ds_done
			end

			t0 = mem64[ctx + 40]
			t1 = mem64[t0]
			a0 = mem64[t0 + 8]
			if t1 >u a0 then
				r0 = 0
				r1 = 0
				goto .wg_ds_done
			end
			a0 -= t1
			t0 := max_raw_in
			if t0 >u a0 then
				t0 := a0
			end

			arena_dst = mem64[ctx + 32]
			arena_dst += t1

			t1 = mem64[ctx]
			t1 += spos
			mem64[stack + frame.dp + ent.EntropyDecParams.src] = t1
			t1 = mem64[ctx + 16]
			t1 -= spos
			mem64[stack + frame.dp + ent.EntropyDecParams.src_len] = t1
			mem64[stack + frame.dp + ent.EntropyDecParams.dst] = arena_dst
			mem64[stack + frame.dp + ent.EntropyDecParams.max_raw_len] = t0
			t1 = mem64[ctx + 24]
			mem64[stack + frame.dp + ent.EntropyDecParams.scratch] = t1
			movi @t1, WG_ENT_DEC_SCR
			mem64[stack + frame.dp + ent.EntropyDecParams.scratch_len] = t1
			mem64[stack + frame.dp + ent.EntropyDecParams.out_ptr] = outp
			mem64[stack + frame.dp + ent.EntropyDecParams.out_raw_len] = outl

			addr_stack @a0, frame.dp
			invoke ent.decode
			if r1 == 0 then
				r0 = 0
				r1 = 0
				goto .wg_ds_done
			end

			spos += r0
			mem64[ctx + 8] = spos

			// Advance arena_pos iff ent.decode wrote into arena_dst (non-RAW mode)
			t0 = mem64[outp]
			if t0 == arena_dst then
				t1 = mem64[outl]
				t1 += 7
				t1 &= -8
				a0 = mem64[ctx + 40]
				t0 = mem64[a0]
				t0 += t1
				mem64[a0] = t0
			end

			r0 := spos
			r1 = 1

			.wg_ds_done:
		end
		ret
	end

// Compress one quantum using WaterGun (Tier 3).
// Returns (comp_len, true) iff comp_len < src_len && comp_len <= dst_cap; else (0, false).
encode_quantum:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let src @ abi.s0, slen @ abi.s1, ip @ abi.s2, anchor @ abi.s3, op @ abi.s4

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(st: u64[15], pctx: u64[11], mdesc: u64[3], enc_desc: u64[4], dst: u64, dlim: u64, rptr: u64, ml0: u64, off0: u64, oc0: u64), align 16
			slen = mem64[a0 + WaterGunParams.src_len]
			t0 = mem64[a0 + WaterGunParams.qflags_out]
			if t0 ~= 0 then
				t1 = 0
				mem32[t0] = t1
			end

			if slen == 0 then
				r0 = 0
				r1 = 1
				goto .wg_enc_done
			end

			src = mem64[a0 + WaterGunParams.src]
			t0 = mem64[a0 + WaterGunParams.dst]
			t1 = mem64[a0 + WaterGunParams.dst_cap]
			if src == 0 then
				goto .wg_enc_fail
			end
			if t0 == 0 then
				goto .wg_enc_fail
			end
			mem64[stack + frame.dst] = t0

			// Output must be strictly < src_len and <= dst_cap
			if slen <=u 1 then
				goto .wg_enc_fail
			end
			a1 := slen
			a1 -= 1
			if t1 <u a1 then
				a1 := t1
			end
			mem64[stack + frame.dlim] = a1

			// Verify scratch >= 9 * slen + 98304
			t0 = mem64[a0 + WaterGunParams.scratch]
			t1 = mem64[a0 + WaterGunParams.scratch_len]
			if t0 == 0 then
				goto .wg_enc_fail
			end
			a1 := slen
			a1 <<= 3
			a1 += slen
			movi @a2, WG_ENC_FIXED
			a1 += a2
			if t1 <u a1 then
				goto .wg_enc_fail
			end
			mem64[stack + frame.pctx + _WgProbeCtx.ht] = t0
			mem64[stack + frame.pctx + _WgProbeCtx.src] = src
			mem64[stack + frame.pctx + _WgProbeCtx.slen] = slen

			// Resolve history base & offset
			t0 = mem64[a0 + WaterGunParams.hist_base]
			t1 = mem64[a0 + WaterGunParams.hist_pos]
			if t0 == 0 then
				t0 := src
				t1 = 0
			else
				a1 := t0
				a1 += t1
				if a1 ~= src then
					goto .wg_enc_fail
				end
			end
			mem64[stack + frame.pctx + _WgProbeCtx.hbase] = t0
			mem64[stack + frame.pctx + _WgProbeCtx.hpos] = t1

			a1 := t1
			a1 += slen
			movi @a2, 0xFFFFFFFF
			if a1 >=u a2 then
				goto .wg_enc_fail
			end

			// Load or initialize repeat offsets
			t0 = mem64[a0 + WaterGunParams.rep_ptr]
			mem64[stack + frame.rptr] = t0
			if t0 ~= 0 then
				movi @a2, WG_MAX_WINDOW
				t1 = mem32[t0]
				if t1 == 0 then
					goto .wg_enc_fail
				end
				if t1 >u a2 then
					goto .wg_enc_fail
				end
				mem64[stack + frame.pctx + _WgProbeCtx.rep0] = t1

				t1 = mem32[t0 + 4]
				if t1 == 0 then
					goto .wg_enc_fail
				end
				if t1 >u a2 then
					goto .wg_enc_fail
				end
				mem64[stack + frame.pctx + _WgProbeCtx.rep1] = t1

				t1 = mem32[t0 + 8]
				if t1 == 0 then
					goto .wg_enc_fail
				end
				if t1 >u a2 then
					goto .wg_enc_fail
				end
				mem64[stack + frame.pctx + _WgProbeCtx.rep2] = t1
			else
				t1 = 1
				mem64[stack + frame.pctx + _WgProbeCtx.rep0] = t1
				t1 = 4
				mem64[stack + frame.pctx + _WgProbeCtx.rep1] = t1
				t1 = 8
				mem64[stack + frame.pctx + _WgProbeCtx.rep2] = t1
			end

			// Partition scratch buffers
			a1 := slen
			a1 >>= 1
			a1 += 71
			a1 &= -8
			a2 := slen
			a2 += 71
			a2 &= -8

			t0 = mem64[stack + frame.pctx + _WgProbeCtx.ht]
			movi @t1, WG_HASH_BYTES
			t0 += t1
			mem64[stack + frame.st + _WgEncState.tok_buf] = t0
			t0 += a1
			mem64[stack + frame.st + _WgEncState.lit_buf] = t0
			t0 += a2
			mem64[stack + frame.st + _WgEncState.olo_buf] = t0
			t0 += a1
			mem64[stack + frame.st + _WgEncState.ohi_buf] = t0
			t0 += a1
			mem64[stack + frame.st + _WgEncState.ext_buf] = t0
			t0 += a1
			t0 += a1
			mem64[stack + frame.st + _WgEncState.lex_buf] = t0
			t0 += a2
			mem64[stack + frame.st + _WgEncState.mex_buf] = t0
			t0 += a2
			mem64[stack + frame.st + _WgEncState.ent_scr] = t0

			a1 := slen
			a1 <<= 1
			a1 += slen
			movi @a2, 16640
			a1 += a2
			mem64[stack + frame.st + _WgEncState.ent_scr_len] = a1

			t0 = 0
			mem64[stack + frame.st + _WgEncState.tok_len] = t0
			mem64[stack + frame.st + _WgEncState.lit_len] = t0
			mem64[stack + frame.st + _WgEncState.off_len] = t0
			mem64[stack + frame.st + _WgEncState.ext_len] = t0
			mem64[stack + frame.st + _WgEncState.lex_len] = t0
			mem64[stack + frame.st + _WgEncState.mex_len] = t0

			// Initialize hash table with 0xFFFFFFFF
			a0 = mem64[stack + frame.pctx + _WgProbeCtx.ht]
			t0 = 0
			t0 -= 1
			t1 = 0
			movi @a1, WG_HASH_BYTES
			while t1 <u a1 do
				mem64[a0 + t1] = t0
				t1 += 8
			end

			// Seed hash table with up to 64 KiB of prior cross-quantum history
			a1 = mem64[stack + frame.pctx + _WgProbeCtx.hpos]
			if a1 >=u 4 then
				a2 = 0
				movi @a3, 65536
				if a1 >u a3 then
					a2 := a1
					a2 -= a3
				end
				a3 := a1
				a3 -= 3
				op = mem64[stack + frame.pctx + _WgProbeCtx.hbase]
				while a2 <u a3 do
					t0 = mem32[op + a2]
					t0 &= 0xFFFFFF
					movi @t1, WG_HASH_MULT
					t0 *= t1
					t0 <<= 32
					t0 >>= 50
					t0 <<= 2
					mem32[a0 + t0] = a2
					a2 += 1
				end
			end

			// ================================================================
			// LZ Parse: Hash Table + 3-Rep LRU + 1-Step Lazy Match
			// ================================================================
			ip = 0
			anchor = 0

			while ip <u slen do
				a0 := slen
				a0 -= ip
				if a0 <u 4 then
					break
				end

				addr_stack @a0, frame.pctx
				a1 := ip
				invoke _wg_probe_match

				t0 = mem64[stack + frame.pctx + _WgProbeCtx.out_mlen]
				if t0 <u WG_MIN_MATCH then
					ip += 1
				else
					mem64[stack + frame.ml0] = t0
					t1 = mem64[stack + frame.pctx + _WgProbeCtx.out_moff]
					mem64[stack + frame.off0] = t1
					t1 = mem64[stack + frame.pctx + _WgProbeCtx.out_oc]
					mem64[stack + frame.oc0] = t1

					// 1-step lazy match check at ip + 1 when ml0 < 32
					if t0 <u 32 then
						a0 := slen
						a0 -= ip
						if a0 >=u 5 then
							addr_stack @a0, frame.pctx
							a1 := ip
							a1 += 1
							invoke _wg_probe_match
							t0 = mem64[stack + frame.pctx + _WgProbeCtx.out_mlen]
							t1 = mem64[stack + frame.ml0]
							a2 = mem64[stack + frame.pctx + _WgProbeCtx.out_oc]
							a3 = mem64[stack + frame.oc0]
							a0 = 0
							a1 := t1
							a1 += 1
							if t0 >u a1 then
								a0 = 1
							elseif t0 == a1 then
								if a2 <u 3 then
									if a3 == 3 then
										a0 = 1
									end
								end
							end
							if a0 == 1 then
								ip += 1
								mem64[stack + frame.ml0] = t0
								t1 = mem64[stack + frame.pctx + _WgProbeCtx.out_moff]
								mem64[stack + frame.off0] = t1
								mem64[stack + frame.oc0] = a2
							end
						end
					end

					// Emit token for (anchor..ip, oc0, off0, ml0)
					t0 = mem64[stack + frame.oc0]
					mem64[stack + frame.mdesc] = t0
					t0 = mem64[stack + frame.off0]
					mem64[stack + frame.mdesc + 8] = t0
					t0 = mem64[stack + frame.ml0]
					mem64[stack + frame.mdesc + 16] = t0

					addr_stack @a0, frame.st
					a1 := src
					a1 += anchor
					a2 := ip
					a2 -= anchor
					addr_stack @a3, frame.mdesc
					invoke _wg_emit_token

					// Rotate repeat offsets
					t0 = mem64[stack + frame.oc0]
					if t0 == 1 then
						a0 = mem64[stack + frame.pctx + _WgProbeCtx.rep0]
						a1 = mem64[stack + frame.pctx + _WgProbeCtx.rep1]
						mem64[stack + frame.pctx + _WgProbeCtx.rep0] = a1
						mem64[stack + frame.pctx + _WgProbeCtx.rep1] = a0
					elseif t0 == 2 then
						a0 = mem64[stack + frame.pctx + _WgProbeCtx.rep0]
						a1 = mem64[stack + frame.pctx + _WgProbeCtx.rep1]
						a2 = mem64[stack + frame.pctx + _WgProbeCtx.rep2]
						mem64[stack + frame.pctx + _WgProbeCtx.rep0] = a2
						mem64[stack + frame.pctx + _WgProbeCtx.rep1] = a0
						mem64[stack + frame.pctx + _WgProbeCtx.rep2] = a1
					elseif t0 == 3 then
						a0 = mem64[stack + frame.pctx + _WgProbeCtx.rep0]
						a1 = mem64[stack + frame.pctx + _WgProbeCtx.rep1]
						a2 = mem64[stack + frame.off0]
						mem64[stack + frame.pctx + _WgProbeCtx.rep0] = a2
						mem64[stack + frame.pctx + _WgProbeCtx.rep1] = a0
						mem64[stack + frame.pctx + _WgProbeCtx.rep2] = a1
					end

					// Advance ip by ml0 and insert skipped interior positions (ip+1, ip+2)
					t0 = mem64[stack + frame.ml0]
					a3 := ip
					ip += t0
					anchor := ip

					a2 = mem64[stack + frame.pctx + _WgProbeCtx.ht]
					a1 = mem64[stack + frame.pctx + _WgProbeCtx.hpos]
					a3 += 1
					if a3 <u ip then
						a0 := slen
						a0 -= a3
						if a0 >=u 4 then
							t0 = mem32[src + a3]
							t0 &= 0xFFFFFF
							movi @t1, WG_HASH_MULT
							t0 *= t1
							t0 <<= 32
							t0 >>= 50
							t0 <<= 2
							t1 := a1
							t1 += a3
							mem32[a2 + t0] = t1
						end
					end
					a3 += 1
					if a3 <u ip then
						a0 := slen
						a0 -= a3
						if a0 >=u 4 then
							t0 = mem32[src + a3]
							t0 &= 0xFFFFFF
							movi @t1, WG_HASH_MULT
							t0 *= t1
							t0 <<= 32
							t0 >>= 50
							t0 <<= 2
							t1 := a1
							t1 += a3
							mem32[a2 + t0] = t1
						end
					end
				end
			end

			// Emit final literal-only token if trailing literals remain
			if anchor <u slen then
				t0 = 0
				mem64[stack + frame.mdesc] = t0
				mem64[stack + frame.mdesc + 8] = t0
				mem64[stack + frame.mdesc + 16] = t0

				addr_stack @a0, frame.st
				a1 := src
				a1 += anchor
				a2 := slen
				a2 -= anchor
				addr_stack @a3, frame.mdesc
				invoke _wg_emit_token
			end

			// ================================================================
			// Entropy-Encode 7 Sub-Streams in Exact §4.2 Order
			// ================================================================
			op = 0
			t0 = mem64[stack + frame.st + _WgEncState.ent_scr]
			mem64[stack + frame.enc_desc + 16] = t0
			t0 = mem64[stack + frame.st + _WgEncState.ent_scr_len]
			mem64[stack + frame.enc_desc + 24] = t0

			// 1. tokens
			t0 = mem64[stack + frame.dst]
			t0 += op
			mem64[stack + frame.enc_desc] = t0
			t1 = mem64[stack + frame.dlim]
			if op >=u t1 then
				goto .wg_enc_fail
			end
			t1 -= op
			mem64[stack + frame.enc_desc + 8] = t1
			a0 = mem64[stack + frame.st + _WgEncState.tok_buf]
			a1 = mem64[stack + frame.st + _WgEncState.tok_len]
			addr_stack @a2, frame.enc_desc
			a3 = WG_ALLOWED_MODES
			invoke _wg_enc_substream
			if r1 == 0 then
				goto .wg_enc_fail
			end
			op += r0

			// 2. literals
			t0 = mem64[stack + frame.dst]
			t0 += op
			mem64[stack + frame.enc_desc] = t0
			t1 = mem64[stack + frame.dlim]
			if op >=u t1 then
				goto .wg_enc_fail
			end
			t1 -= op
			mem64[stack + frame.enc_desc + 8] = t1
			a0 = mem64[stack + frame.st + _WgEncState.lit_buf]
			a1 = mem64[stack + frame.st + _WgEncState.lit_len]
			addr_stack @a2, frame.enc_desc
			a3 = WG_ALLOWED_MODES
			invoke _wg_enc_substream
			if r1 == 0 then
				goto .wg_enc_fail
			end
			op += r0

			// 3. offsets_lo
			t0 = mem64[stack + frame.dst]
			t0 += op
			mem64[stack + frame.enc_desc] = t0
			t1 = mem64[stack + frame.dlim]
			if op >=u t1 then
				goto .wg_enc_fail
			end
			t1 -= op
			mem64[stack + frame.enc_desc + 8] = t1
			a0 = mem64[stack + frame.st + _WgEncState.olo_buf]
			a1 = mem64[stack + frame.st + _WgEncState.off_len]
			addr_stack @a2, frame.enc_desc
			a3 = WG_ALLOWED_MODES
			invoke _wg_enc_substream
			if r1 == 0 then
				goto .wg_enc_fail
			end
			op += r0

			// 4. offsets_hi
			t0 = mem64[stack + frame.dst]
			t0 += op
			mem64[stack + frame.enc_desc] = t0
			t1 = mem64[stack + frame.dlim]
			if op >=u t1 then
				goto .wg_enc_fail
			end
			t1 -= op
			mem64[stack + frame.enc_desc + 8] = t1
			a0 = mem64[stack + frame.st + _WgEncState.ohi_buf]
			a1 = mem64[stack + frame.st + _WgEncState.off_len]
			addr_stack @a2, frame.enc_desc
			a3 = WG_ALLOWED_MODES
			invoke _wg_enc_substream
			if r1 == 0 then
				goto .wg_enc_fail
			end
			op += r0

			// 5. offsets_ext (raw ULEB128(ext_len) + ext_len bytes)
			a0 = mem64[stack + frame.dst]
			a1 := op
			a2 = mem64[stack + frame.dlim]
			a3 = mem64[stack + frame.st + _WgEncState.ext_len]
			invoke _wg_write_uleb
			if r0 == 0 then
				goto .wg_enc_fail
			end
			op := r0
			a3 = mem64[stack + frame.st + _WgEncState.ext_len]
			t1 = mem64[stack + frame.dlim]
			t1 -= op
			if a3 >u t1 then
				goto .wg_enc_fail
			end
			if a3 >u 0 then
				a0 = mem64[stack + frame.dst]
				a0 += op
				a1 = mem64[stack + frame.st + _WgEncState.ext_buf]
				t0 = 0
				while t0 <u a3 do
					t1 = mem8[a1 + t0]
					mem8[a0 + t0] = t1
					t0 += 1
				end
				op += a3
			end

			// 6. lit_extra
			t0 = mem64[stack + frame.dst]
			t0 += op
			mem64[stack + frame.enc_desc] = t0
			t1 = mem64[stack + frame.dlim]
			if op >=u t1 then
				goto .wg_enc_fail
			end
			t1 -= op
			mem64[stack + frame.enc_desc + 8] = t1
			a0 = mem64[stack + frame.st + _WgEncState.lex_buf]
			a1 = mem64[stack + frame.st + _WgEncState.lex_len]
			addr_stack @a2, frame.enc_desc
			a3 = WG_ALLOWED_MODES
			invoke _wg_enc_substream
			if r1 == 0 then
				goto .wg_enc_fail
			end
			op += r0

			// 7. ml_extra
			t0 = mem64[stack + frame.dst]
			t0 += op
			mem64[stack + frame.enc_desc] = t0
			t1 = mem64[stack + frame.dlim]
			if op >=u t1 then
				goto .wg_enc_fail
			end
			t1 -= op
			mem64[stack + frame.enc_desc + 8] = t1
			a0 = mem64[stack + frame.st + _WgEncState.mex_buf]
			a1 = mem64[stack + frame.st + _WgEncState.mex_len]
			addr_stack @a2, frame.enc_desc
			a3 = WG_ALLOWED_MODES
			invoke _wg_enc_substream
			if r1 == 0 then
				goto .wg_enc_fail
			end
			op += r0

			// Persist repeat offsets only on success
			t0 = mem64[stack + frame.rptr]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.pctx + _WgProbeCtx.rep0]
				mem32[t0] = t1
				t1 = mem64[stack + frame.pctx + _WgProbeCtx.rep1]
				mem32[t0 + 4] = t1
				t1 = mem64[stack + frame.pctx + _WgProbeCtx.rep2]
				mem32[t0 + 8] = t1
			end

			r0 := op
			r1 = 1
			goto .wg_enc_done

			.wg_enc_fail:
			r0 = 0
			r1 = 0
			.wg_enc_done:
		end
		ret
	end

// Decompress one WaterGun (Tier 3) quantum. dst_cap must equal exact q_raw_len.
// Returns (q_raw_len, true) iff exact consumption of all sub-streams and exact q_raw_len output; else (0, false).
decode_quantum:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let dst @ abi.s0, dcap @ abi.s1, dpos @ abi.s2, tok_idx @ abi.s3, lit_pos @ abi.s4

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(ss: u64[13], dctx: u64[6], arena_st: u64[2], hpos: u64, rptr: u64, rep0: u64, rep1: u64, rep2: u64, off_pos: u64, ext_pos: u64, lex_pos: u64, mex_pos: u64, ohi_len: u64, cur_oc: u64, cur_mc: u64), align 16
			a1 = mem64[a0 + WaterGunParams.src_len]
			dcap = mem64[a0 + WaterGunParams.dst_cap]
			if dcap == 0 then
				if a1 == 0 then
					r0 = 0
					r1 = 1
					goto .wg_dec_done
				end
				goto .wg_dec_fail
			end
			if a1 == 0 then
				goto .wg_dec_fail
			end

			a2 = mem64[a0 + WaterGunParams.src]
			dst = mem64[a0 + WaterGunParams.dst]
			if a2 == 0 then
				goto .wg_dec_fail
			end
			if dst == 0 then
				goto .wg_dec_fail
			end

			// Verify scratch >= dec_scratch_size(dcap) = 2 * dcap + 32768
			t0 = mem64[a0 + WaterGunParams.scratch]
			t1 = mem64[a0 + WaterGunParams.scratch_len]
			if t0 == 0 then
				goto .wg_dec_fail
			end
			a3 := dcap
			a3 <<= 1
			movi @a1, WG_DEC_FIXED
			a3 += a1
			if t1 <u a3 then
				goto .wg_dec_fail
			end
			a1 = mem64[a0 + WaterGunParams.src_len]

			// Setup dctx & bump arena: [0..16384) ent_scr, [16384..scratch_len) arena
			mem64[stack + frame.dctx] = a2
			a3 = 0
			mem64[stack + frame.dctx + 8] = a3
			mem64[stack + frame.dctx + 16] = a1
			mem64[stack + frame.dctx + 24] = t0
			movi @a3, WG_ENT_DEC_SCR
			t0 += a3
			t1 -= a3
			mem64[stack + frame.dctx + 32] = t0
			a3 = 0
			mem64[stack + frame.arena_st] = a3
			mem64[stack + frame.arena_st + 8] = t1
			addr_stack @a3, frame.arena_st
			mem64[stack + frame.dctx + 40] = a3

			// Resolve history base & offset
			t0 = mem64[a0 + WaterGunParams.hist_base]
			t1 = mem64[a0 + WaterGunParams.hist_pos]
			if t0 == 0 then
				t1 = 0
			else
				a3 := t0
				a3 += t1
				if a3 ~= dst then
					goto .wg_dec_fail
				end
			end
			mem64[stack + frame.hpos] = t1

			// Load or initialize repeat offsets
			t0 = mem64[a0 + WaterGunParams.rep_ptr]
			mem64[stack + frame.rptr] = t0
			if t0 ~= 0 then
				movi @a3, WG_MAX_WINDOW
				t1 = mem32[t0]
				if t1 == 0 then
					goto .wg_dec_fail
				end
				if t1 >u a3 then
					goto .wg_dec_fail
				end
				mem64[stack + frame.rep0] = t1

				t1 = mem32[t0 + 4]
				if t1 == 0 then
					goto .wg_dec_fail
				end
				if t1 >u a3 then
					goto .wg_dec_fail
				end
				mem64[stack + frame.rep1] = t1

				t1 = mem32[t0 + 8]
				if t1 == 0 then
					goto .wg_dec_fail
				end
				if t1 >u a3 then
					goto .wg_dec_fail
				end
				mem64[stack + frame.rep2] = t1
			else
				t1 = 1
				mem64[stack + frame.rep0] = t1
				t1 = 4
				mem64[stack + frame.rep1] = t1
				t1 = 8
				mem64[stack + frame.rep2] = t1
			end

			// ================================================================
			// Bulk-Decode 7 Sub-Streams in Exact §4.2 Order
			// ================================================================

			// 1. tokens: max_raw_len = floor(dcap / 3) + 1 (exact multiply-shift for dcap < 2 GiB)
			a1 := dcap
			movi @a2, 0x55555556
			a1 *= a2
			a1 >>= 32
			a1 += 1
			addr_stack @a0, frame.dctx
			addr_stack @a2, frame.ss + _WgDecStreams.tok_ptr
			addr_stack @a3, frame.ss + _WgDecStreams.tok_len
			invoke _wg_dec_substream
			if r1 == 0 then
				goto .wg_dec_fail
			end

			// 2. literals: max_raw_len = dcap
			addr_stack @a0, frame.dctx
			a1 := dcap
			addr_stack @a2, frame.ss + _WgDecStreams.lit_ptr
			addr_stack @a3, frame.ss + _WgDecStreams.lit_len
			invoke _wg_dec_substream
			if r1 == 0 then
				goto .wg_dec_fail
			end

			// 3. offsets_lo: max_raw_len = tokens.raw_len
			addr_stack @a0, frame.dctx
			a1 = mem64[stack + frame.ss + _WgDecStreams.tok_len]
			addr_stack @a2, frame.ss + _WgDecStreams.olo_ptr
			addr_stack @a3, frame.ss + _WgDecStreams.off_len
			invoke _wg_dec_substream
			if r1 == 0 then
				goto .wg_dec_fail
			end

			// 4. offsets_hi: MUST satisfy offsets_hi.raw_len == offsets_lo.raw_len
			addr_stack @a0, frame.dctx
			a1 = mem64[stack + frame.ss + _WgDecStreams.off_len]
			addr_stack @a2, frame.ss + _WgDecStreams.ohi_ptr
			addr_stack @a3, frame.ohi_len
			invoke _wg_dec_substream
			if r1 == 0 then
				goto .wg_dec_fail
			end
			t0 = mem64[stack + frame.ohi_len]
			t1 = mem64[stack + frame.ss + _WgDecStreams.off_len]
			if t0 ~= t1 then
				goto .wg_dec_fail
			end

			// 5. offsets_ext: raw ULEB128(ext_len) + ext_len raw bytes (zero-copy)
			a0 = mem64[stack + frame.dctx]
			a1 = mem64[stack + frame.dctx + 8]
			a2 = mem64[stack + frame.dctx + 16]
			invoke _wg_read_uleb
			if r1 == 0 then
				goto .wg_dec_fail
			end
			// Validate ext_len <= 2 * off_len and fits in remaining src
			t0 = mem64[stack + frame.ss + _WgDecStreams.off_len]
			t0 <<= 1
			if r0 >u t0 then
				goto .wg_dec_fail
			end
			t1 = mem64[stack + frame.dctx + 16]
			t1 -= r1
			if r0 >u t1 then
				goto .wg_dec_fail
			end
			t0 = mem64[stack + frame.dctx]
			t0 += r1
			mem64[stack + frame.ss + _WgDecStreams.ext_ptr] = t0
			mem64[stack + frame.ss + _WgDecStreams.ext_len] = r0
			r1 += r0
			mem64[stack + frame.dctx + 8] = r1

			// 6. lit_extra: capped by remaining arena
			addr_stack @a0, frame.dctx
			a1 := dcap
			addr_stack @a2, frame.ss + _WgDecStreams.lex_ptr
			addr_stack @a3, frame.ss + _WgDecStreams.lex_len
			invoke _wg_dec_substream
			if r1 == 0 then
				goto .wg_dec_fail
			end

			// 7. ml_extra: capped by remaining arena
			addr_stack @a0, frame.dctx
			a1 := dcap
			addr_stack @a2, frame.ss + _WgDecStreams.mex_ptr
			addr_stack @a3, frame.ss + _WgDecStreams.mex_len
			invoke _wg_dec_substream
			if r1 == 0 then
				goto .wg_dec_fail
			end

			// Exact consumption of input buffer
			t0 = mem64[stack + frame.dctx + 8]
			t1 = mem64[stack + frame.dctx + 16]
			if t0 ~= t1 then
				goto .wg_dec_fail
			end

			// ================================================================
			// Tight Byte-Aligned Planar LZ Pass
			// ================================================================
			dpos = 0
			tok_idx = 0
			lit_pos = 0
			t0 = 0
			mem64[stack + frame.off_pos] = t0
			mem64[stack + frame.ext_pos] = t0
			mem64[stack + frame.lex_pos] = t0
			mem64[stack + frame.mex_pos] = t0

			t1 = mem64[stack + frame.ss + _WgDecStreams.tok_len]
			while tok_idx <u t1 do
				a0 = mem64[stack + frame.ss + _WgDecStreams.tok_ptr]
				t0 = mem8[a0 + tok_idx]
				tok_idx += 1

				a1 := t0
				a1 >>= 5
				a2 := t0
				a2 >>= 3
				a2 &= 3
				mem64[stack + frame.cur_oc] = a2
				t0 &= 7
				mem64[stack + frame.cur_mc] = t0

				// Literal length
				if a1 == 7 then
					a0 = mem64[stack + frame.ss + _WgDecStreams.lex_ptr]
					a1 = mem64[stack + frame.lex_pos]
					a2 = mem64[stack + frame.ss + _WgDecStreams.lex_len]
					invoke _wg_read_extra
					if r1 == 0 then
						goto .wg_dec_fail
					end
					mem64[stack + frame.lex_pos] = r1
					a1 := r0
					a1 += 7
				end

				// Bounds check and copy literals
				if a1 >u 0 then
					t0 = mem64[stack + frame.ss + _WgDecStreams.lit_len]
					t0 -= lit_pos
					if a1 >u t0 then
						goto .wg_dec_fail
					end
					t1 := dcap
					t1 -= dpos
					if a1 >u t1 then
						goto .wg_dec_fail
					end

					a2 = mem64[stack + frame.ss + _WgDecStreams.lit_ptr]
					a2 += lit_pos
					a3 := dst
					a3 += dpos
					lit_pos += a1
					dpos += a1

					// Fast 8B wildcopy when both lit_rem >= 8 && dst_rem >= 8
					if a1 <=u 8 then
						if t0 >=u 8 then
							if t1 >=u 8 then
								r0 = mem64[a2]
								mem64[a3] = r0
								goto .wg_dec_lit_done
							end
						end
					else
						t0 -= a1
						t1 -= a1
						if t0 >=u 8 then
							if t1 >=u 8 then
								t0 = 0
								while t0 <u a1 do
									r0 = mem64[a2 + t0]
									mem64[a3 + t0] = r0
									t0 += 8
								end
								goto .wg_dec_lit_done
							end
						end
					end

					// Exact 8B + 1B literal copy near end of buffer
					t0 = 0
					while t0 <u a1 do
						t1 := a1
						t1 -= t0
						if t1 <u 8 then
							break
						end
						r0 = mem64[a2 + t0]
						mem64[a3 + t0] = r0
						t0 += 8
					end
					while t0 <u a1 do
						r0 = mem8[a2 + t0]
						mem8[a3 + t0] = r0
						t0 += 1
					end
					.wg_dec_lit_done:
				end

				// Check ml_code == 0 (final literal-only token)
				t0 = mem64[stack + frame.cur_mc]
				if t0 == 0 then
					t1 = mem64[stack + frame.cur_oc]
					if t1 ~= 0 then
						goto .wg_dec_fail
					end
					t1 = mem64[stack + frame.ss + _WgDecStreams.tok_len]
					if tok_idx ~= t1 then
						goto .wg_dec_fail
					end
					break
				end

				// Compute match length
				if t0 == 7 then
					a0 = mem64[stack + frame.ss + _WgDecStreams.mex_ptr]
					a1 = mem64[stack + frame.mex_pos]
					a2 = mem64[stack + frame.ss + _WgDecStreams.mex_len]
					invoke _wg_read_extra
					if r1 == 0 then
						goto .wg_dec_fail
					end
					mem64[stack + frame.mex_pos] = r1
					a1 := r0
					a1 += 9
				else
					a1 := t0
					a1 += 2
				end

				// Resolve match offset into a2
				t0 = mem64[stack + frame.cur_oc]
				if t0 == 0 then
					a2 = mem64[stack + frame.rep0]
				elseif t0 == 1 then
					a2 = mem64[stack + frame.rep1]
					t1 = mem64[stack + frame.rep0]
					mem64[stack + frame.rep0] = a2
					mem64[stack + frame.rep1] = t1
				elseif t0 == 2 then
					a2 = mem64[stack + frame.rep2]
					t1 = mem64[stack + frame.rep0]
					a0 = mem64[stack + frame.rep1]
					mem64[stack + frame.rep0] = a2
					mem64[stack + frame.rep1] = t1
					mem64[stack + frame.rep2] = a0
				else
					// Explicit split offset
					t0 = mem64[stack + frame.off_pos]
					t1 = mem64[stack + frame.ss + _WgDecStreams.off_len]
					if t0 >=u t1 then
						goto .wg_dec_fail
					end
					a0 = mem64[stack + frame.ss + _WgDecStreams.olo_ptr]
					a2 = mem8[a0 + t0]
					a0 = mem64[stack + frame.ss + _WgDecStreams.ohi_ptr]
					a3 = mem8[a0 + t0]
					t0 += 1
					mem64[stack + frame.off_pos] = t0

					if a3 <u 0xF0 then
						a3 <<= 8
						a2 |= a3
						if a2 == 0 then
							goto .wg_dec_fail
						end
					elseif a3 <=u 0xFE then
						t0 = mem64[stack + frame.ext_pos]
						t1 = mem64[stack + frame.ss + _WgDecStreams.ext_len]
						if t0 >=u t1 then
							goto .wg_dec_fail
						end
						a0 = mem64[stack + frame.ss + _WgDecStreams.ext_ptr]
						r0 = mem8[a0 + t0]
						t0 += 1
						mem64[stack + frame.ext_pos] = t0
						a3 -= 0xF0
						a3 <<= 8
						a3 += r0
						a3 += 0xF0
						a3 <<= 8
						a2 |= a3
					else
						t0 = mem64[stack + frame.ext_pos]
						t1 = mem64[stack + frame.ss + _WgDecStreams.ext_len]
						t1 -= t0
						if t1 <u 2 then
							goto .wg_dec_fail
						end
						a0 = mem64[stack + frame.ss + _WgDecStreams.ext_ptr]
						r0 = mem16[a0 + t0]
						t0 += 2
						mem64[stack + frame.ext_pos] = t0
						movi @a3, 0xFF0
						r0 += a3
						r0 <<= 8
						a2 |= r0
						movi @a3, WG_MAX_WINDOW
						if a2 >u a3 then
							goto .wg_dec_fail
						end
					end

					// Rotate rep0..2
					t1 = mem64[stack + frame.rep0]
					a0 = mem64[stack + frame.rep1]
					mem64[stack + frame.rep0] = a2
					mem64[stack + frame.rep1] = t1
					mem64[stack + frame.rep2] = a0
				end

				// Validate offset <= hpos + dpos and match_len <= dcap - dpos
				t0 = mem64[stack + frame.hpos]
				t0 += dpos
				if a2 >u t0 then
					goto .wg_dec_fail
				end
				t0 := dcap
				t0 -= dpos
				if a1 >u t0 then
					goto .wg_dec_fail
				end

				// Copy match (a1 bytes from dst + dpos - a2 to dst + dpos); t0 holds dst_rem = dcap - dpos
				a3 := dst
				a3 += dpos
				a0 := a3
				a0 -= a2
				dpos += a1

				if a2 >=u 8 then
					if a1 <=u 8 then
						if t0 >=u 8 then
							t1 = mem64[a0]
							mem64[a3] = t1
							goto .wg_dec_match_done
						end
					else
						t1 := t0
						t1 -= a1
						if t1 >=u 8 then
							// 8-byte wildcopy loop (safe since dst_rem - ml >= 8)
							t0 = 0
							while t0 <u a1 do
								t1 = mem64[a0 + t0]
								mem64[a3 + t0] = t1
								t0 += 8
							end
							goto .wg_dec_match_done
						end
					end
					// Safe 8B + 1B match copy near end of buffer
					t0 = 0
					while t0 <u a1 do
						t1 := a1
						t1 -= t0
						if t1 <u 8 then
							break
						end
						t1 = mem64[a0 + t0]
						mem64[a3 + t0] = t1
						t0 += 8
					end
					while t0 <u a1 do
						t1 = mem8[a0 + t0]
						mem8[a3 + t0] = t1
						t0 += 1
					end
				elseif a2 == 1 then
					a2 = mem8[a0]
					movi @t1, 0x0101010101010101
					a2 *= t1
					t0 = 0
					while t0 <u a1 do
						t1 := a1
						t1 -= t0
						if t1 <u 8 then
							break
						end
						mem64[a3 + t0] = a2
						t0 += 8
					end
					while t0 <u a1 do
						mem8[a3 + t0] = a2
						t0 += 1
					end
				elseif a2 == 2 then
					a2 = mem16[a0]
					t1 := a2
					t1 <<= 16
					a2 |= t1
					t1 := a2
					t1 <<= 32
					a2 |= t1
					t0 = 0
					while t0 <u a1 do
						t1 := a1
						t1 -= t0
						if t1 <u 8 then
							break
						end
						mem64[a3 + t0] = a2
						t0 += 8
					end
					while t0 <u a1 do
						t1 = mem8[a0 + t0]
						mem8[a3 + t0] = t1
						t0 += 1
					end
				elseif a2 == 4 then
					a2 = mem32[a0]
					t1 := a2
					t1 <<= 32
					a2 |= t1
					t0 = 0
					while t0 <u a1 do
						t1 := a1
						t1 -= t0
						if t1 <u 8 then
							break
						end
						mem64[a3 + t0] = a2
						t0 += 8
					end
					while t0 <u a1 do
						t1 = mem8[a0 + t0]
						mem8[a3 + t0] = t1
						t0 += 1
					end
				else
					t0 = 0
					while t0 <u a1 do
						t1 = mem8[a0 + t0]
						mem8[a3 + t0] = t1
						t0 += 1
					end
				end

				.wg_dec_match_done:
				t1 = mem64[stack + frame.ss + _WgDecStreams.tok_len]
			end

			// Verify exact output length & exact consumption of EVERY sub-stream
			if dpos ~= dcap then
				goto .wg_dec_fail
			end
			t0 = mem64[stack + frame.ss + _WgDecStreams.lit_len]
			if lit_pos ~= t0 then
				goto .wg_dec_fail
			end
			t0 = mem64[stack + frame.off_pos]
			t1 = mem64[stack + frame.ss + _WgDecStreams.off_len]
			if t0 ~= t1 then
				goto .wg_dec_fail
			end
			t0 = mem64[stack + frame.ext_pos]
			t1 = mem64[stack + frame.ss + _WgDecStreams.ext_len]
			if t0 ~= t1 then
				goto .wg_dec_fail
			end
			t0 = mem64[stack + frame.lex_pos]
			t1 = mem64[stack + frame.ss + _WgDecStreams.lex_len]
			if t0 ~= t1 then
				goto .wg_dec_fail
			end
			t0 = mem64[stack + frame.mex_pos]
			t1 = mem64[stack + frame.ss + _WgDecStreams.mex_len]
			if t0 ~= t1 then
				goto .wg_dec_fail
			end

			// Persist repeat offsets if caller supplied rep_ptr
			t0 = mem64[stack + frame.rptr]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.rep0]
				mem32[t0] = t1
				t1 = mem64[stack + frame.rep1]
				mem32[t0 + 4] = t1
				t1 = mem64[stack + frame.rep2]
				mem32[t0 + 8] = t1
			end

			r0 := dcap
			r1 = 1
			goto .wg_dec_done

			.wg_dec_fail:
			r0 = 0
			r1 = 0
			.wg_dec_done:
		end
		ret
	end

end
