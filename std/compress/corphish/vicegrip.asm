// std/compress/corphish/vicegrip.asm — Layer 1: Corphish Tier 4 (ViceGrip) Flagship Balanced Planar LZ
// Dependencies: std/compress/corphish/format.asm, std/compress/corphish/entropy.asm
// Freestanding, zero OS/syscalls, 0 bytes on import, --no-simd, pin-safe.
// Portable 6-ABI (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`, `darwin_x64`, `win64_a64`).
// Wire format per docs/corphish-spec.md §4.2:
//   - Identical 7-substream layout as WaterGun, upgraded to full entropy modes (0x1F: RAW|RLE|HUFF4|RANS4|RANS8)
//   - Optional SUB_LITERAL (qflags & QFLAG_SUB_LITERAL): overlap-safe delta against rep0
//   - Effort 1..3: fast hash-chain + 1-step lazy match finder
//   - Effort 4..6: deep hash-chain (depth 16..64) + lazy matching + automatic SUB_LITERAL trial
//   - Effort 7..9: Horizon-Chunked Forward Arrival DP (OPT_HORIZON = 4096, 128 KiB DpNode array)
//     seeded with Q10.6 empirical bit-prices from a fast lazy pre-pass + automatic SUB_LITERAL trial
// Regions: text

module_version 1, 0, 0

import "std/compress/corphish/format.asm" as fmt
import "std/compress/corphish/entropy.asm" as ent

// ============================================================================
// Constants
// ============================================================================

VG_ALLOWED_MODES = 31
VG_HASH_SIZE     = 16384
VG_HASH_BYTES    = 65536
VG_CHAIN_SIZE    = 65536
VG_CHAIN_MASK    = 65535
VG_CHAIN_BYTES   = 262144
VG_OPT_HORIZON   = 4096
VG_OPT_CHUNK_MAX = 4000
VG_DP_BYTES      = 131072
VG_PRICE_BYTES   = 4096
VG_HASH_MULT     = 0x9E3779B1
VG_MIN_MATCH     = 3
VG_MAX_WINDOW    = fmt.MAX_WINDOW
VG_ENC_FIXED     = 491520
VG_DEC_FIXED     = 32768
VG_ENT_DEC_SCR   = 16384
VG_ULEB_MAX      = 268435455

// Offsets inside 4096-byte price/histogram scratch block
VG_OFF_TOK_COST  = 0
VG_OFF_LIT_COST  = 512
VG_OFF_OLO_COST  = 1024
VG_OFF_OHI_COST  = 1536
VG_OFF_COUNTS    = 2048

// ============================================================================
// Structs (layout=c)
// ============================================================================

struct ViceGripParams, layout=c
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
	qflags: u32
	qflags_out: ptr
end

assert ViceGripParams.src == 0
assert ViceGripParams.src_len == 8
assert ViceGripParams.dst == 16
assert ViceGripParams.dst_cap == 24
assert ViceGripParams.scratch == 32
assert ViceGripParams.scratch_len == 40
assert ViceGripParams.hist_base == 48
assert ViceGripParams.hist_pos == 56
assert ViceGripParams.rep_ptr == 64
assert ViceGripParams.effort == 72
assert ViceGripParams.qflags == 76
assert ViceGripParams.qflags_out == 80
assert ViceGripParams.SIZE == 88
assert ViceGripParams.ALIGN == 8

// 32-byte Horizon Forward-DP arrival node (4096 nodes = 128 KiB)
struct _VgDpNode, layout=c
	cost: u32
	prev_pos: u16
	match_len: u16
	match_off: u32
	lit_run: u32
	rep0: u32
	rep1: u32
	rep2: u32
	off_code: u32
end

assert _VgDpNode.cost == 0
assert _VgDpNode.prev_pos == 4
assert _VgDpNode.match_len == 6
assert _VgDpNode.match_off == 8
assert _VgDpNode.lit_run == 12
assert _VgDpNode.rep0 == 16
assert _VgDpNode.rep1 == 20
assert _VgDpNode.rep2 == 24
assert _VgDpNode.off_code == 28
assert _VgDpNode.SIZE == 32
assert _VgDpNode.ALIGN == 4

// Internal encoder staging state (includes both raw lit_buf and sub_lit_buf)
struct _VgEncState, layout=c
	tok_buf: ptr
	tok_len: usize
	lit_buf: ptr
	sub_lit_buf: ptr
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
	lit_trial_buf: ptr
	ent_scr: ptr
	ent_scr_len: usize
	hbase: ptr
	hpos: usize
	rep0: u64
	rep1: u64
	rep2: u64
end

assert _VgEncState.SIZE == 176
assert _VgEncState.ALIGN == 8

// Hash-chain & parser context
struct _VgChainCtx, layout=c
	head: ptr
	chain: ptr
	dp: ptr
	prices: ptr
	hbase: ptr
	src: ptr
	slen: usize
	hpos: usize
	max_depth: u64
	nice_len: u64
	rep0: u64
	rep1: u64
	rep2: u64
	out_mlen: u64
	out_moff: u64
	out_oc: u64
end

assert _VgChainCtx.SIZE == 128
assert _VgChainCtx.ALIGN == 8

// Decoder sub-stream state
struct _VgDecStreams, layout=c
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

assert _VgDecStreams.SIZE == 104
assert _VgDecStreams.ALIGN == 8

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

// hydro: function encode_quantum(p: *const ViceGripParams): (usize, bool)
contract encode_quantum
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 1632
	stack_net 0
end

// hydro: function decode_quantum(p: *const ViceGripParams): (usize, bool)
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

contract _vg_write_uleb
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _vg_read_uleb
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _vg_write_extra
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _vg_read_extra
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _vg_match_len
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _vg_log2_q6
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _vg_build_prices
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _vg_hc_reset
	inputs    abi.arg0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _vg_hc_insert
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _vg_probe_hc
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _vg_emit_token
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _vg_parse_lazy
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

contract _vg_dp_relax
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _vg_parse_dp
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_max 656
	stack_net 0
end

contract _vg_enc_substream
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 880
	stack_net 0
end

contract _vg_dec_substream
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

// Returns required encoder scratch size: 11 * max_q_len + 491520.
enc_scratch_size:
	do
		let max_q @ abi.arg0, tmp @ abi.t0, tmp2 @ abi.t1, res @ abi.ret0
		tmp := max_q
		tmp <<= 3
		tmp2 := max_q
		tmp2 <<= 1
		tmp += tmp2
		tmp += max_q
		movi @res, VG_ENC_FIXED
		res += tmp
		ret
	end

// Returns required decoder scratch size: 2 * max_q_len + 32768 (matches format.decompress_scratch_size).
dec_scratch_size:
	do
		let max_q @ abi.arg0, tmp @ abi.t0, res @ abi.ret0
		tmp := max_q
		tmp <<= 1
		movi @res, VG_DEC_FIXED
		res += tmp
		ret
	end

// Writes canonical ULEB128 (max 4 bytes) at dst + pos. Returns new pos, or 0 on error.
_vg_write_uleb:
	do
		let dst_in @ abi.arg0, pos_in @ abi.arg1, cap_in @ abi.arg2, val_in @ abi.arg3
		let dst @ abi.s0, pos @ abi.s1, cap @ abi.s2, val @ abi.s3
		let bval @ abi.t0, lim @ abi.t1, res @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			dst := dst_in
			pos := pos_in
			cap := cap_in
			val := val_in
			movi @lim, VG_ULEB_MAX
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
_vg_read_uleb:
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
_vg_write_extra:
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
// Returns (val, new_pos); new_pos == 0 indicates error.
_vg_read_extra:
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

// Returns exact match length between p1[0..max_len) and p2[0..max_len) (0 if first 3 bytes differ).
_vg_match_len:
	do
		let p1 @ abi.arg0, p2 @ abi.arg1, max_len @ abi.arg2, cnt @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0

		if max_len <u 3 then
			res = 0
			ret
		end
		if max_len >=u 4 then
			t0 = mem32[p1]
			t1 = mem32[p2]
			t0 ^= t1
			t0 &= 0xFFFFFF
			if t0 ~= 0 then
				res = 0
				ret
			end
		else
			t0 = mem16[p1]
			t1 = mem16[p2]
			if t0 ~= t1 then
				res = 0
				ret
			end
			t0 = mem8[p1 + 2]
			t1 = mem8[p2 + 2]
			if t0 ~= t1 then
				res = 0
				ret
			end
			res = 3
			ret
		end
		cnt = 3
		while cnt <u max_len do
			t0 := max_len
			t0 -= cnt
			if t0 <u 8 then
				break
			end
			t0 = mem64[p1 + cnt]
			t1 = mem64[p2 + cnt]
			t0 ^= t1
			if t0 ~= 0 then
				if_arch x86_64
					bsf @t1, @t0
				elseif_arch aarch64
					rbit @t1, @t0
					clz @t1, @t1
				end
				t1 >>= 3
				cnt += t1
				res := cnt
				ret
			end
			cnt += 8
		end
		while cnt <u max_len do
			t0 = mem8[p1 + cnt]
			t1 = mem8[p2 + cnt]
			if t0 ~= t1 then
				break
			end
			cnt += 1
		end
		res := cnt
		ret
	end

// Piecewise-linear Q10.6 log2(x) for x >= 1 (returns 0 for x <= 1).
_vg_log2_q6:
	do
		let x_in @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		a1 := x_in
		if a1 <=u 1 then
			res = 0
			ret
		end
		if a1 >=u 64 then
			t0 := a1
			t1 = 0
			while t0 >=u 128 do
				t0 >>= 1
				t1 += 1
			end
			t1 += 6
			t1 <<= 6
			t0 -= 64
			res := t1
			res += t0
		else
			t0 := a1
			t1 = 0
			while t0 >=u 2 do
				t0 >>= 1
				t1 += 1
			end
			t0 = 1
			res := t1
			while res >u 0 do
				t0 <<= 1
				res -= 1
			end
			a1 -= t0
			a1 <<= 6
			res := t1
			while res >u 0 do
				a1 >>= 1
				res -= 1
			end
			t1 <<= 6
			res := t1
			res += a1
		end
		ret
	end

// Builds Q10.6 u16 symbol bit-price table (256 entries = 512 bytes) from a byte stream.
// arg0 = stream_ptr, arg1 = stream_len, arg2 = out_cost_u16_ptr, arg3 = counts_u32_scratch (1024B).
_vg_build_prices:
	do
		let sptr_in @ abi.arg0, slen_in @ abi.arg1, out_in @ abi.arg2, cnt_in @ abi.arg3
		let sptr @ abi.s0, slen @ abi.s1, outp @ abi.s2, cnt @ abi.s3, log_n @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(sym: u64), align 16
			sptr := sptr_in
			slen := slen_in
			outp := out_in
			cnt := cnt_in

			if slen <u 16 then
				t0 = 0
				t1 = 512
				while t0 <u 512 do
					mem16[outp + t0] = t1
					t0 += 2
				end
			else
				t0 = 0
				t1 = 0
				while t0 <u 1024 do
					mem64[cnt + t0] = t1
					t0 += 8
				end

				t0 = 0
				while t0 <u slen do
					t1 = mem8[sptr + t0]
					t1 <<= 2
					a0 = mem32[cnt + t1]
					a0 += 1
					mem32[cnt + t1] = a0
					t0 += 1
				end

				a0 := slen
				invoke _vg_log2_q6
				log_n := r0

				t0 = 0
				mem64[stack + frame.sym] = t0
				while t0 <u 256 do
					t1 := t0
					t1 <<= 2
					a0 = mem32[cnt + t1]
					if a0 == 0 then
						a0 = 1
					end
					invoke _vg_log2_q6
					a1 := log_n
					if a1 >u r0 then
						a1 -= r0
					else
						a1 = 64
					end
					if a1 <u 64 then
						a1 = 64
					elseif a1 >u 768 then
						a1 = 768
					end
					t0 = mem64[stack + frame.sym]
					t1 := t0
					t1 <<= 1
					mem16[outp + t1] = a1
					t0 += 1
					mem64[stack + frame.sym] = t0
				end
			end
		end
		ret
	end

// Resets hash head[16384] and seeds up to 64 KiB of prior cross-quantum history into head+chain.
// arg0 = _VgChainCtx*
_vg_hc_reset:
	do
		let ctx_in @ abi.arg0
		let ctx @ abi.s0, head @ abi.s1, chain @ abi.s2, hbase @ abi.s3, idx @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, lim @ abi.arg0, slot @ abi.arg1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx := ctx_in
			head = mem64[ctx + _VgChainCtx.head]
			chain = mem64[ctx + _VgChainCtx.chain]
			hbase = mem64[ctx + _VgChainCtx.hbase]

			t0 = 0
			t0 -= 1
			t1 = 0
			movi @lim, VG_HASH_BYTES
			while t1 <u lim do
				mem64[head + t1] = t0
				t1 += 8
			end

			lim = mem64[ctx + _VgChainCtx.hpos]
			if lim >=u 4 then
				idx = 0
				movi @t0, 65536
				if lim >u t0 then
					idx := lim
					idx -= t0
				end
				lim -= 3
				while idx <u lim do
					t0 = mem32[hbase + idx]
					t0 &= 0xFFFFFF
					movi @t1, VG_HASH_MULT
					t0 *= t1
					t0 <<= 32
					t0 >>= 50
					t0 <<= 2
					t1 = mem32[head + t0]
					mem32[head + t0] = idx
					slot := idx
					slot &= VG_CHAIN_MASK
					slot <<= 2
					mem32[chain + slot] = t1
					idx += 1
				end
			end
		end
		ret
	end

// Inserts quantum-local ip into hash chain and returns previous head candidate (u32, 0xFFFFFFFF if none).
_vg_hc_insert:
	do
		let ctx @ abi.arg0, ip @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1, a2 @ abi.arg2, a3 @ abi.arg3, res @ abi.ret0

		a2 = mem64[ctx + _VgChainCtx.src]
		t0 = mem32[a2 + ip]
		t0 &= 0xFFFFFF
		movi @t1, VG_HASH_MULT
		t0 *= t1
		t0 <<= 32
		t0 >>= 50
		t0 <<= 2

		a2 = mem64[ctx + _VgChainCtx.head]
		a3 = mem32[a2 + t0]
		t1 = mem64[ctx + _VgChainCtx.hpos]
		t1 += ip
		mem32[a2 + t0] = t1

		a2 = mem64[ctx + _VgChainCtx.chain]
		t1 &= VG_CHAIN_MASK
		t1 <<= 2
		mem32[a2 + t1] = a3

		res := a3
		ret
	end

// Probes rep0..2 and hash chain at quantum-local ip; inserts ip into hash chain.
// arg0 = _VgChainCtx*, arg1 = ip. Writes out_mlen, out_moff, out_oc into ctx.
_vg_probe_hc:
	do
		let ctx_in @ abi.arg0, ip_in @ abi.arg1
		let ctx @ abi.s0, cur @ abi.s1, max_ml @ abi.s2, abs_pos @ abi.s3, best_ml @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(cand: u64, hbase: u64, steps: u64, nice: u64, chain: u64, best_is_rep: u64, ridx: u64, cur_off: u64, cur3: u64, cur_end4: u64), align 16
			ctx := ctx_in
			cur = mem64[ctx + _VgChainCtx.src]
			cur += ip_in
			max_ml = mem64[ctx + _VgChainCtx.slen]
			max_ml -= ip_in
			abs_pos = mem64[ctx + _VgChainCtx.hpos]
			abs_pos += ip_in
			t0 = mem64[ctx + _VgChainCtx.hbase]
			mem64[stack + frame.hbase] = t0
			t0 = mem64[ctx + _VgChainCtx.chain]
			mem64[stack + frame.chain] = t0
			t0 = mem64[ctx + _VgChainCtx.nice_len]
			mem64[stack + frame.nice] = t0

			// Cache cur3 (caller ensures max_ml >= 4)
			t0 = mem32[cur]
			t0 &= 0xFFFFFF
			mem64[stack + frame.cur3] = t0

			a0 := ctx
			a1 := ip_in
			invoke _vg_hc_insert
			mem64[stack + frame.cand] = r0

			best_ml = 0
			mem64[ctx + _VgChainCtx.out_mlen] = best_ml
			mem64[ctx + _VgChainCtx.out_moff] = best_ml
			mem64[ctx + _VgChainCtx.out_oc] = best_ml
			mem64[stack + frame.best_is_rep] = best_ml

			// 1. Check rep0, rep1, rep2
			t0 = 0
			mem64[stack + frame.ridx] = t0
			while t0 <u 3 do
				if t0 == 0 then
					t1 = mem64[ctx + _VgChainCtx.rep0]
				elseif t0 == 1 then
					t1 = mem64[ctx + _VgChainCtx.rep1]
				else
					t1 = mem64[ctx + _VgChainCtx.rep2]
				end
				if t1 <=u abs_pos then
					a0 = mem64[stack + frame.hbase]
					t0 := abs_pos
					t0 -= t1
					a0 += t0
					t0 = mem32[a0]
					t0 &= 0xFFFFFF
					a1 = mem64[stack + frame.cur3]
					if t0 == a1 then
						mem64[stack + frame.cur_off] = t1
						a1 := cur
						a2 := max_ml
						invoke _vg_match_len
						if r0 >u best_ml then
							best_ml := r0
							mem64[ctx + _VgChainCtx.out_mlen] = best_ml
							t1 = mem64[stack + frame.cur_off]
							mem64[ctx + _VgChainCtx.out_moff] = t1
							t1 = mem64[stack + frame.ridx]
							mem64[ctx + _VgChainCtx.out_oc] = t1
							t1 = 1
							mem64[stack + frame.best_is_rep] = t1
						end
					end
				end
				t0 = mem64[stack + frame.ridx]
				t0 += 1
				mem64[stack + frame.ridx] = t0
			end

			t0 = mem64[stack + frame.nice]
			if best_ml >=u t0 then
				goto .vg_phc_done
			end
			if best_ml >=u max_ml then
				goto .vg_phc_done
			end
			if best_ml >=u 3 then
				t0 := best_ml
				t0 -= 3
				t1 = mem32[cur + t0]
				mem64[stack + frame.cur_end4] = t1
			end

			// 2. Walk hash chain up to max_depth with 4-byte end + 3-byte start pre-filter
			t0 = mem64[ctx + _VgChainCtx.max_depth]
			mem64[stack + frame.steps] = t0

			while t0 >u 0 do
				t1 = mem64[stack + frame.cand]
				movi @a0, 0xFFFFFFFF
				if t1 == a0 then
					break
				end
				if t1 >=u abs_pos then
					break
				end
				a1 := abs_pos
				a1 -= t1
				movi @a0, VG_MAX_WINDOW
				if a1 >u a0 then
					break
				end
				mem64[stack + frame.cur_off] = a1

				a0 = mem64[stack + frame.hbase]
				a0 += t1
				// Fast pre-filter: check 4 bytes ending at best_ml, then 3 bytes at start
				if best_ml >=u 3 then
					t0 := best_ml
					t0 -= 3
					t1 = mem32[a0 + t0]
					a1 = mem64[stack + frame.cur_end4]
					if t1 ~= a1 then
						goto .vg_phc_next
					end
				end
				t0 = mem32[a0]
				t0 &= 0xFFFFFF
				a1 = mem64[stack + frame.cur3]
				if t0 == a1 then
					a1 := cur
					a2 := max_ml
					invoke _vg_match_len
					t0 := best_ml
					t1 = mem64[stack + frame.best_is_rep]
					if t1 == 1 then
						t0 += 1
					end
					if r0 >u t0 then
						best_ml := r0
						mem64[ctx + _VgChainCtx.out_mlen] = best_ml
						t1 = mem64[stack + frame.cur_off]
						mem64[ctx + _VgChainCtx.out_moff] = t1
						t1 = 3
						mem64[ctx + _VgChainCtx.out_oc] = t1
						t1 = 0
						mem64[stack + frame.best_is_rep] = t1
						t1 = mem64[stack + frame.nice]
						if best_ml >=u t1 then
							break
						end
						if best_ml >=u max_ml then
							break
						end
						t0 := best_ml
						t0 -= 3
						t1 = mem32[cur + t0]
						mem64[stack + frame.cur_end4] = t1
					end
				end

				.vg_phc_next:
				// Advance chain
				t1 = mem64[stack + frame.cand]
				t0 := t1
				t0 &= VG_CHAIN_MASK
				t0 <<= 2
				a0 = mem64[stack + frame.chain]
				a1 = mem32[a0 + t0]
				if a1 >=u t1 then
					break
				end
				mem64[stack + frame.cand] = a1
				t0 = mem64[stack + frame.steps]
				t0 -= 1
				mem64[stack + frame.steps] = t0
			end

			.vg_phc_done:
		end
		ret
	end

// Appends one LZ token + raw literals + sub_literals (using st.rep0) + extra lengths + split offset,
// and updates st.rep0..2 if mlen > 0.
// arg0 = _VgEncState*, arg1 = anchor (quantum-local), arg2 = lit_len, arg3 = match_desc (u64[3]: oc, moff, mlen).
_vg_emit_token:
	do
		let st_in @ abi.arg0, anch_in @ abi.arg1, llen_in @ abi.arg2, mdesc_in @ abi.arg3
		let st @ abi.s0, anch @ abi.s1, llen @ abi.s2, oc @ abi.s3, mlen @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(moff: u64, hbase: u64, abs_anch: u64, rep0_val: u64, saved_mlen: u64), align 16
			st := st_in
			anch := anch_in
			llen := llen_in
			oc = mem64[mdesc_in]
			t0 = mem64[mdesc_in + 8]
			mem64[stack + frame.moff] = t0
			mlen = mem64[mdesc_in + 16]
			mem64[stack + frame.saved_mlen] = mlen

			t0 = mem64[st + _VgEncState.hbase]
			mem64[stack + frame.hbase] = t0
			t0 = mem64[st + _VgEncState.hpos]
			t0 += anch
			mem64[stack + frame.abs_anch] = t0
			t0 = mem64[st + _VgEncState.rep0]
			mem64[stack + frame.rep0_val] = t0

			// Token byte
			t0 := llen
			if t0 >u 7 then
				t0 = 7
			end
			t0 <<= 5
			if mlen >u 0 then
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

			a0 = mem64[st + _VgEncState.tok_buf]
			a1 = mem64[st + _VgEncState.tok_len]
			mem8[a0 + a1] = t0
			a1 += 1
			mem64[st + _VgEncState.tok_len] = a1

			// Emit lit_extra if llen >= 7
			if llen >=u 7 then
				a0 = mem64[st + _VgEncState.lex_buf]
				a1 = mem64[st + _VgEncState.lex_len]
				a2 := llen
				a2 -= 7
				invoke _vg_write_extra
				mem64[st + _VgEncState.lex_len] = r0
			end

			// Emit raw literals AND sub_literals (delta against rep0_val; ref=0 when abs_pos < rep0_val)
			if llen >u 0 then
				a0 = mem64[st + _VgEncState.lit_buf]
				a1 = mem64[st + _VgEncState.sub_lit_buf]
				a2 = mem64[st + _VgEncState.lit_len]
				a0 += a2
				a1 += a2
				a2 += llen
				mem64[st + _VgEncState.lit_len] = a2

				a2 = mem64[stack + frame.hbase]
				a3 = mem64[stack + frame.abs_anch]
				t0 = 0
				while t0 <u llen do
					anch := a3
					anch += t0
					t1 = mem8[a2 + anch]
					mem8[a0 + t0] = t1
					// sub_lit = (raw - ref) & 0xFF where ref = (anch >= rep0_val) ? hbase[anch - rep0_val] : 0
					mlen = mem64[stack + frame.rep0_val]
					if anch >=u mlen then
						anch -= mlen
						mlen = mem8[a2 + anch]
						t1 -= mlen
					end
					mem8[a1 + t0] = t1
					t0 += 1
				end
				mlen = mem64[stack + frame.saved_mlen]
			end

			if mlen >u 0 then
				if oc == 3 then
					t0 = mem64[stack + frame.moff]
					t1 := t0
					t1 &= 255
					a0 = mem64[st + _VgEncState.olo_buf]
					a1 = mem64[st + _VgEncState.off_len]
					mem8[a0 + a1] = t1

					t0 >>= 8
					a0 = mem64[st + _VgEncState.ohi_buf]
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
							a0 = mem64[st + _VgEncState.ext_buf]
							a2 = mem64[st + _VgEncState.ext_len]
							mem8[a0 + a2] = t0
							a2 += 1
							mem64[st + _VgEncState.ext_len] = a2
						else
							t1 = 0xFF
							mem8[a0 + a1] = t1
							movi @a2, 0xFF0
							t0 -= a2
							a0 = mem64[st + _VgEncState.ext_buf]
							a2 = mem64[st + _VgEncState.ext_len]
							mem16[a0 + a2] = t0
							a2 += 2
							mem64[st + _VgEncState.ext_len] = a2
						end
					end

					a1 += 1
					mem64[st + _VgEncState.off_len] = a1
				end

				if mlen >=u 9 then
					a0 = mem64[st + _VgEncState.mex_buf]
					a1 = mem64[st + _VgEncState.mex_len]
					a2 := mlen
					a2 -= 9
					invoke _vg_write_extra
					mem64[st + _VgEncState.mex_len] = r0
				end

				// Rotate st.rep0..2
				if oc == 1 then
					a0 = mem64[st + _VgEncState.rep0]
					a1 = mem64[st + _VgEncState.rep1]
					mem64[st + _VgEncState.rep0] = a1
					mem64[st + _VgEncState.rep1] = a0
				elseif oc == 2 then
					a0 = mem64[st + _VgEncState.rep0]
					a1 = mem64[st + _VgEncState.rep1]
					a2 = mem64[st + _VgEncState.rep2]
					mem64[st + _VgEncState.rep0] = a2
					mem64[st + _VgEncState.rep1] = a0
					mem64[st + _VgEncState.rep2] = a1
				elseif oc == 3 then
					a0 = mem64[st + _VgEncState.rep0]
					a1 = mem64[st + _VgEncState.rep1]
					a2 = mem64[stack + frame.moff]
					mem64[st + _VgEncState.rep0] = a2
					mem64[st + _VgEncState.rep1] = a0
					mem64[st + _VgEncState.rep2] = a1
				end
			end
		end
		ret
	end

// Lazy hash-chain LZ parser (used for effort 1..6 and as DP pre-pass).
// arg0 = _VgChainCtx*, arg1 = _VgEncState*
_vg_parse_lazy:
	do
		let ctx_in @ abi.arg0, st_in @ abi.arg1
		let ctx @ abi.s0, st @ abi.s1, slen @ abi.s2, ip @ abi.s3, anchor @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(mdesc: u64[3], ml0: u64, off0: u64, oc0: u64, ins_pos: u64, ins_cnt: u64), align 16
			ctx := ctx_in
			st := st_in
			slen = mem64[ctx + _VgChainCtx.slen]

			a0 := ctx
			invoke _vg_hc_reset

			ip = 0
			anchor = 0

			while ip <u slen do
				a0 := slen
				a0 -= ip
				if a0 <u 4 then
					break
				end

				t0 = mem64[st + _VgEncState.rep0]
				mem64[ctx + _VgChainCtx.rep0] = t0
				t0 = mem64[st + _VgEncState.rep1]
				mem64[ctx + _VgChainCtx.rep1] = t0
				t0 = mem64[st + _VgEncState.rep2]
				mem64[ctx + _VgChainCtx.rep2] = t0

				a0 := ctx
				a1 := ip
				invoke _vg_probe_hc

				t0 = mem64[ctx + _VgChainCtx.out_mlen]
				if t0 <u VG_MIN_MATCH then
					ip += 1
				else
					mem64[stack + frame.ml0] = t0
					t1 = mem64[ctx + _VgChainCtx.out_moff]
					mem64[stack + frame.off0] = t1
					t1 = mem64[ctx + _VgChainCtx.out_oc]
					mem64[stack + frame.oc0] = t1

					t1 = mem64[ctx + _VgChainCtx.nice_len]
					if t0 <u t1 then
						a0 := slen
						a0 -= ip
						if a0 >=u 5 then
							a0 := ctx
							a1 := ip
							a1 += 1
							invoke _vg_probe_hc
							t0 = mem64[ctx + _VgChainCtx.out_mlen]
							t1 = mem64[stack + frame.ml0]
							a2 = mem64[ctx + _VgChainCtx.out_oc]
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
								t1 = mem64[ctx + _VgChainCtx.out_moff]
								mem64[stack + frame.off0] = t1
								mem64[stack + frame.oc0] = a2
							end
						end
					end

					t0 = mem64[stack + frame.oc0]
					mem64[stack + frame.mdesc] = t0
					t0 = mem64[stack + frame.off0]
					mem64[stack + frame.mdesc + 8] = t0
					t0 = mem64[stack + frame.ml0]
					mem64[stack + frame.mdesc + 16] = t0

					a0 := st
					a1 := anchor
					a2 := ip
					a2 -= anchor
					addr_stack @a3, frame.mdesc
					invoke _vg_emit_token

					t0 = mem64[stack + frame.ml0]
					a2 := ip
					ip += t0
					anchor := ip

					a2 += 1
					mem64[stack + frame.ins_pos] = a2
					a3 = 0
					mem64[stack + frame.ins_cnt] = a3
					while a2 <u ip do
						if a3 >=u 4 then
							break
						end
						t0 := slen
						t0 -= a2
						if t0 <u 4 then
							break
						end
						a0 := ctx
						a1 := a2
						invoke _vg_hc_insert
						a2 = mem64[stack + frame.ins_pos]
						a2 += 1
						mem64[stack + frame.ins_pos] = a2
						a3 = mem64[stack + frame.ins_cnt]
						a3 += 1
						mem64[stack + frame.ins_cnt] = a3
					end
				end
			end

			if anchor <u slen then
				t0 = 0
				mem64[stack + frame.mdesc] = t0
				mem64[stack + frame.mdesc + 8] = t0
				mem64[stack + frame.mdesc + 16] = t0

				a0 := st
				a1 := anchor
				a2 := slen
				a2 -= anchor
				addr_stack @a3, frame.mdesc
				invoke _vg_emit_token
			end
		end
		ret
	end

// Relaxes one DP match transition from node p -> p + ml.
// arg0 = _VgChainCtx*, arg1 = p, arg2 = ml, arg3 = edge_desc (u64[2]: oc, moff)
_vg_dp_relax:
	do
		let ctx_in @ abi.arg0, p_in @ abi.arg1, ml_in @ abi.arg2, ed_in @ abi.arg3
		let ctx @ abi.s0, dp @ abi.s1, p @ abi.s2, ml @ abi.s3, cost @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(oc: u64, moff: u64, src_node: u64), align 16
			ctx := ctx_in
			dp = mem64[ctx + _VgChainCtx.dp]
			p := p_in
			ml := ml_in
			t0 = mem64[ed_in]
			mem64[stack + frame.oc] = t0
			t0 = mem64[ed_in + 8]
			mem64[stack + frame.moff] = t0

			a0 := p
			a0 <<= 5
			a0 += dp
			mem64[stack + frame.src_node] = a0

			cost = mem32[a0 + _VgDpNode.cost]
			a1 = mem64[ctx + _VgChainCtx.prices]

			// Token byte cost
			t0 = mem32[a0 + _VgDpNode.lit_run]
			if t0 >u 7 then
				t0 = 7
			end
			t0 <<= 5
			t1 = mem64[stack + frame.oc]
			t1 <<= 3
			t0 |= t1
			if ml >=u 9 then
				t0 |= 7
			else
				t1 := ml
				t1 -= 2
				t0 |= t1
			end
			t0 <<= 1
			t1 = mem16[a1 + t0]
			cost += t1

			if ml >=u 9 then
				t0 := ml
				t0 -= 9
				if t0 <u 254 then
					cost += 384
				else
					cost += 1152
				end
			end

			t0 = mem64[stack + frame.oc]
			if t0 == 3 then
				a2 = mem64[stack + frame.moff]
				t0 := a2
				t0 &= 255
				t0 <<= 1
				t0 += VG_OFF_OLO_COST
				t1 = mem16[a1 + t0]
				cost += t1

				a2 >>= 8
				if a2 <u 0xF0 then
					t0 := a2
					t0 <<= 1
					t0 += VG_OFF_OHI_COST
					t1 = mem16[a1 + t0]
					cost += t1
				else
					movi @t1, 0xFEF
					if a2 <=u t1 then
						a2 -= 0xF0
						a2 >>= 8
						a2 += 0xF0
						a2 <<= 1
						a2 += VG_OFF_OHI_COST
						t1 = mem16[a1 + a2]
						cost += t1
						cost += 512
					else
						movi @t0, VG_OFF_OHI_COST + 510
						t1 = mem16[a1 + t0]
						cost += t1
						cost += 1024
					end
				end
			end

			a2 := p
			a2 += ml
			a2 <<= 5
			a2 += dp
			t0 = mem32[a2 + _VgDpNode.cost]
			if cost <u t0 then
				mem32[a2 + _VgDpNode.cost] = cost
				mem16[a2 + _VgDpNode.prev_pos] = p
				mem16[a2 + _VgDpNode.match_len] = ml
				t0 = mem64[stack + frame.moff]
				mem32[a2 + _VgDpNode.match_off] = t0
				t0 = 0
				mem32[a2 + _VgDpNode.lit_run] = t0
				t1 = mem64[stack + frame.oc]
				mem32[a2 + _VgDpNode.off_code] = t1

				a0 = mem64[stack + frame.src_node]
				a1 = mem32[a0 + _VgDpNode.rep0]
				a3 = mem32[a0 + _VgDpNode.rep1]
				t0 = mem32[a0 + _VgDpNode.rep2]
				if t1 == 0 then
					mem32[a2 + _VgDpNode.rep0] = a1
					mem32[a2 + _VgDpNode.rep1] = a3
					mem32[a2 + _VgDpNode.rep2] = t0
				elseif t1 == 1 then
					mem32[a2 + _VgDpNode.rep0] = a3
					mem32[a2 + _VgDpNode.rep1] = a1
					mem32[a2 + _VgDpNode.rep2] = t0
				elseif t1 == 2 then
					mem32[a2 + _VgDpNode.rep0] = t0
					mem32[a2 + _VgDpNode.rep1] = a1
					mem32[a2 + _VgDpNode.rep2] = a3
				else
					t0 = mem64[stack + frame.moff]
					mem32[a2 + _VgDpNode.rep0] = t0
					mem32[a2 + _VgDpNode.rep1] = a1
					mem32[a2 + _VgDpNode.rep2] = a3
				end
			end
		end
		ret
	end

// Horizon-Chunked Forward Arrival DP Parser (OPT_HORIZON = 4096) for effort 7..9.
// arg0 = _VgChainCtx*, arg1 = _VgEncState*
_vg_parse_dp:
	do
		let ctx_in @ abi.arg0, st_in @ abi.arg1
		let ctx @ abi.s0, st @ abi.s1, cstart @ abi.s2, p @ abi.s3, furthest @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(ed: u64[2], mdesc: u64[3], cmax: u64, slen: u64, cand: u64, best_ml: u64, steps: u64, ncand: u64, cur_node: u64, cur_ip: u64, abs_pos: u64, max_ml: u64, ridx: u64, cur_off: u64, anch: u64, saved_rep0: u64, saved_rep1: u64, saved_rep2: u64, cur_ptr: u64, cur3: u64, cur_end4: u64), align 16
			ctx := ctx_in
			st := st_in
			t0 = mem64[ctx + _VgChainCtx.slen]
			mem64[stack + frame.slen] = t0

			t0 = mem64[st + _VgEncState.rep0]
			mem64[stack + frame.saved_rep0] = t0
			t0 = mem64[st + _VgEncState.rep1]
			mem64[stack + frame.saved_rep1] = t0
			t0 = mem64[st + _VgEncState.rep2]
			mem64[stack + frame.saved_rep2] = t0

			// Step A: Fast lazy pre-pass (depth 8) to seed empirical Q10.6 symbol bit-prices
			a0 = mem64[ctx + _VgChainCtx.max_depth]
			a1 = mem64[ctx + _VgChainCtx.nice_len]
			mem64[stack + frame.ed] = a0
			mem64[stack + frame.ed + 8] = a1
			t0 = 8
			mem64[ctx + _VgChainCtx.max_depth] = t0
			t0 = 32
			mem64[ctx + _VgChainCtx.nice_len] = t0

			a0 := ctx
			a1 := st
			invoke _vg_parse_lazy

			a0 = mem64[stack + frame.ed]
			a1 = mem64[stack + frame.ed + 8]
			mem64[ctx + _VgChainCtx.max_depth] = a0
			mem64[ctx + _VgChainCtx.nice_len] = a1

			// Build Q10.6 bit-price tables from pre-pass streams
			a0 = mem64[st + _VgEncState.tok_buf]
			a1 = mem64[st + _VgEncState.tok_len]
			a2 = mem64[ctx + _VgChainCtx.prices]
			a3 := a2
			movi @t0, VG_OFF_COUNTS
			a3 += t0
			invoke _vg_build_prices

			a0 = mem64[st + _VgEncState.lit_buf]
			a1 = mem64[st + _VgEncState.lit_len]
			a2 = mem64[ctx + _VgChainCtx.prices]
			a3 := a2
			a2 += VG_OFF_LIT_COST
			movi @t0, VG_OFF_COUNTS
			a3 += t0
			invoke _vg_build_prices

			a0 = mem64[st + _VgEncState.olo_buf]
			a1 = mem64[st + _VgEncState.off_len]
			a2 = mem64[ctx + _VgChainCtx.prices]
			a3 := a2
			a2 += VG_OFF_OLO_COST
			movi @t0, VG_OFF_COUNTS
			a3 += t0
			invoke _vg_build_prices

			a0 = mem64[st + _VgEncState.ohi_buf]
			a1 = mem64[st + _VgEncState.off_len]
			a2 = mem64[ctx + _VgChainCtx.prices]
			a3 := a2
			a2 += VG_OFF_OHI_COST
			movi @t0, VG_OFF_COUNTS
			a3 += t0
			invoke _vg_build_prices

			// Reset staging lengths, rep0..2, and hash chain
			t0 = 0
			mem64[st + _VgEncState.tok_len] = t0
			mem64[st + _VgEncState.lit_len] = t0
			mem64[st + _VgEncState.off_len] = t0
			mem64[st + _VgEncState.ext_len] = t0
			mem64[st + _VgEncState.lex_len] = t0
			mem64[st + _VgEncState.mex_len] = t0
			t0 = mem64[stack + frame.saved_rep0]
			mem64[st + _VgEncState.rep0] = t0
			t0 = mem64[stack + frame.saved_rep1]
			mem64[st + _VgEncState.rep1] = t0
			t0 = mem64[stack + frame.saved_rep2]
			mem64[st + _VgEncState.rep2] = t0

			a0 := ctx
			invoke _vg_hc_reset

			// ================================================================
			// Step B: Horizon-Chunked Forward Arrival DP Loop
			// ================================================================
			// Pre-initialize dp[0..VG_OPT_CHUNK_MAX].cost = 0xFFFFFFFF ONCE;
			// each chunk only resets dp[1..furthest] at the end (O(furthest) instead of O(4000)!).
			a1 = mem64[ctx + _VgChainCtx.dp]
			movi @t0, 0xFFFFFFFF
			movi @a0, VG_OPT_CHUNK_MAX
			a2 = 0
			while a2 <=u a0 do
				a3 := a2
				a3 <<= 5
				a3 += a1
				mem32[a3 + _VgDpNode.cost] = t0
				a2 += 1
			end

			cstart = 0
			t0 = 0
			mem64[stack + frame.anch] = t0

			t0 = mem64[stack + frame.slen]
			while cstart <u t0 do
				a0 := t0
				a0 -= cstart
				movi @a1, VG_OPT_CHUNK_MAX
				if a0 >u a1 then
					a0 := a1
				end
				mem64[stack + frame.cmax] = a0

				// Init dp[0]
				a1 = mem64[ctx + _VgChainCtx.dp]
				t0 = 0
				mem32[a1 + _VgDpNode.cost] = t0
				mem16[a1 + _VgDpNode.prev_pos] = t0
				mem16[a1 + _VgDpNode.match_len] = t0
				mem32[a1 + _VgDpNode.match_off] = t0
				mem32[a1 + _VgDpNode.off_code] = t0
				t0 := cstart
				t1 = mem64[stack + frame.anch]
				t0 -= t1
				mem32[a1 + _VgDpNode.lit_run] = t0
				t0 = mem64[st + _VgEncState.rep0]
				mem32[a1 + _VgDpNode.rep0] = t0
				t0 = mem64[st + _VgEncState.rep1]
				mem32[a1 + _VgDpNode.rep1] = t0
				t0 = mem64[st + _VgEncState.rep2]
				mem32[a1 + _VgDpNode.rep2] = t0

				furthest = 0
				p = 0

				a0 = mem64[stack + frame.cmax]
				while p <u a0 do
					t0 := cstart
					t0 += p
					mem64[stack + frame.cur_ip] = t0

					// Insert cur_ip into hash chain if >= 4 bytes remain
					a1 = mem64[stack + frame.slen]
					a1 -= t0
					movi @a2, 0xFFFFFFFF
					if a1 >=u 4 then
						a0 := ctx
						a1 := t0
						invoke _vg_hc_insert
						a2 := r0
					end
					mem64[stack + frame.cand] = a2

					a1 = mem64[ctx + _VgChainCtx.dp]
					a2 := p
					a2 <<= 5
					a2 += a1
					mem64[stack + frame.cur_node] = a2

					t0 = mem32[a2 + _VgDpNode.cost]
					movi @t1, 0xFFFFFFFF
					if t0 ~= t1 then
						// 1. Literal transition p -> p + 1
						a3 = mem64[ctx + _VgChainCtx.src]
						t1 = mem64[stack + frame.cur_ip]
						a3 = mem8[a3 + t1]
						a3 <<= 1
						a3 += VG_OFF_LIT_COST
						a0 = mem64[ctx + _VgChainCtx.prices]
						a3 = mem16[a0 + a3]
						t0 += a3
						a3 = mem32[a2 + _VgDpNode.lit_run]
						if a3 == 7 then
							t0 += 384
						end

						a0 := a2
						a0 += 32
						t1 = mem32[a0 + _VgDpNode.cost]
						if t0 <u t1 then
							mem32[a0 + _VgDpNode.cost] = t0
							mem16[a0 + _VgDpNode.prev_pos] = p
							t1 = 0
							mem16[a0 + _VgDpNode.match_len] = t1
							mem32[a0 + _VgDpNode.match_off] = t1
							mem32[a0 + _VgDpNode.off_code] = t1
							a3 += 1
							mem32[a0 + _VgDpNode.lit_run] = a3
							t1 = mem32[a2 + _VgDpNode.rep0]
							mem32[a0 + _VgDpNode.rep0] = t1
							t1 = mem32[a2 + _VgDpNode.rep1]
							mem32[a0 + _VgDpNode.rep1] = t1
							t1 = mem32[a2 + _VgDpNode.rep2]
							mem32[a0 + _VgDpNode.rep2] = t1
						end
						t1 := p
						t1 += 1
						if t1 >u furthest then
							furthest := t1
						end

						// 2. Match transitions if cmax - p >= 3
						a0 = mem64[stack + frame.cmax]
						a0 -= p
						mem64[stack + frame.max_ml] = a0
						if a0 >=u VG_MIN_MATCH then
							t0 = mem64[ctx + _VgChainCtx.hpos]
							t1 = mem64[stack + frame.cur_ip]
							t0 += t1
							mem64[stack + frame.abs_pos] = t0

							// Cache cur_ptr and cur3 (1 mem32 load when >= 4 bytes remain, else 16b+8b)
							a1 = mem64[ctx + _VgChainCtx.src]
							a1 += t1
							mem64[stack + frame.cur_ptr] = a1
							if a0 >=u 4 then
								t0 = mem32[a1]
								t0 &= 0xFFFFFF
							else
								t0 = mem16[a1]
								t1 = mem8[a1 + 2]
								t1 <<= 16
								t0 |= t1
							end
							mem64[stack + frame.cur3] = t0

							t0 = 0
							mem64[stack + frame.best_ml] = t0

							// 2a. Test rep0, rep1, rep2 first (pre-filtered by cur3)
							t0 = 0
							mem64[stack + frame.ridx] = t0
							while t0 <u 3 do
								a2 = mem64[stack + frame.cur_node]
								if t0 == 0 then
									t1 = mem32[a2 + _VgDpNode.rep0]
								elseif t0 == 1 then
									t1 = mem32[a2 + _VgDpNode.rep1]
								else
									t1 = mem32[a2 + _VgDpNode.rep2]
								end
								a3 = mem64[stack + frame.abs_pos]
								if t1 <=u a3 then
									a0 = mem64[ctx + _VgChainCtx.hbase]
									a3 -= t1
									a0 += a3
									a2 = mem64[stack + frame.max_ml]
									if a2 >=u 4 then
										t0 = mem32[a0]
										t0 &= 0xFFFFFF
									else
										t0 = mem16[a0]
										a1 = mem8[a0 + 2]
										a1 <<= 16
										t0 |= a1
									end
									a1 = mem64[stack + frame.cur3]
									if t0 == a1 then
										mem64[stack + frame.cur_off] = t1
										a1 = mem64[stack + frame.cur_ptr]
										invoke _vg_match_len
										if r0 >=u VG_MIN_MATCH then
											a2 := r0
											t0 = mem64[stack + frame.ridx]
											mem64[stack + frame.ed] = t0
											t0 = mem64[stack + frame.cur_off]
											mem64[stack + frame.ed + 8] = t0

											t1 := p
											t1 += a2
											if t1 >u furthest then
												furthest := t1
											end
											t1 = mem64[stack + frame.best_ml]
											if a2 >u t1 then
												mem64[stack + frame.best_ml] = a2
											end
											a0 := ctx
											a1 := p
											addr_stack @a3, frame.ed
											invoke _vg_dp_relax
										end
									end
								end
								t0 = mem64[stack + frame.ridx]
								t0 += 1
								mem64[stack + frame.ridx] = t0
							end

							// Nice-len shortcut: skip hash-chain walk if rep already hit nice_len or max_ml
							t0 = mem64[stack + frame.best_ml]
							t1 = mem64[ctx + _VgChainCtx.nice_len]
							a2 = mem64[stack + frame.max_ml]
							if t0 <u t1 then
								if t0 <u a2 then
									// Preload cur_end4 = mem32[cur_ptr + best_ml - 3] when best_ml >= 3
									if t0 >=u 3 then
										a1 = mem64[stack + frame.cur_ptr]
										t1 := t0
										t1 -= 3
										t1 = mem32[a1 + t1]
										mem64[stack + frame.cur_end4] = t1
									end
									// 2b. Walk hash chain (<= max_depth steps, <= 32 strictly-increasing matches)
									t0 = mem64[ctx + _VgChainCtx.max_depth]
									mem64[stack + frame.steps] = t0
									t1 = 0
									mem64[stack + frame.ncand] = t1

									while t0 >u 0 do
										t1 = mem64[stack + frame.cand]
										movi @a0, 0xFFFFFFFF
										if t1 == a0 then
											break
										end
										a3 = mem64[stack + frame.abs_pos]
										if t1 >=u a3 then
											break
										end
										a3 -= t1
										movi @a0, VG_MAX_WINDOW
										if a3 >u a0 then
											break
										end
										mem64[stack + frame.cur_off] = a3

										a0 = mem64[ctx + _VgChainCtx.hbase]
										a0 += t1

										// CRITICAL 3-5x PRE-FILTER: reject >99.9% of non-improving candidates in 1 load!
										t0 = mem64[stack + frame.best_ml]
										if t0 >=u 3 then
											t0 -= 3
											a1 = mem32[a0 + t0]
											a2 = mem64[stack + frame.cur_end4]
											if a1 ~= a2 then
												goto .vg_dp_next_cand
											end
										end
										a2 = mem64[stack + frame.max_ml]
										if a2 >=u 4 then
											t0 = mem32[a0]
											t0 &= 0xFFFFFF
										else
											t0 = mem16[a0]
											a1 = mem8[a0 + 2]
											a1 <<= 16
											t0 |= a1
										end
										a1 = mem64[stack + frame.cur3]
										if t0 ~= a1 then
											goto .vg_dp_next_cand
										end

										a1 = mem64[stack + frame.cur_ptr]
										invoke _vg_match_len

										t0 = mem64[stack + frame.best_ml]
										if r0 >u t0 then
											if r0 >=u VG_MIN_MATCH then
												a2 := r0
												mem64[stack + frame.best_ml] = a2
												t1 := p
												t1 += a2
												if t1 >u furthest then
													furthest := t1
												end

												t0 = 3
												mem64[stack + frame.ed] = t0
												t0 = mem64[stack + frame.cur_off]
												mem64[stack + frame.ed + 8] = t0

												a0 := ctx
												a1 := p
												addr_stack @a3, frame.ed
												invoke _vg_dp_relax

												t0 = mem64[stack + frame.ncand]
												t0 += 1
												mem64[stack + frame.ncand] = t0
												if t0 >=u 32 then
													break
												end
												t0 = mem64[stack + frame.best_ml]
												t1 = mem64[ctx + _VgChainCtx.nice_len]
												if t0 >=u t1 then
													break
												end
												a2 = mem64[stack + frame.max_ml]
												if t0 >=u a2 then
													break
												end
												a1 = mem64[stack + frame.cur_ptr]
												t0 -= 3
												t1 = mem32[a1 + t0]
												mem64[stack + frame.cur_end4] = t1
											end
										end

										.vg_dp_next_cand:
										t1 = mem64[stack + frame.cand]
										t0 := t1
										t0 &= VG_CHAIN_MASK
										t0 <<= 2
										a0 = mem64[ctx + _VgChainCtx.chain]
										a1 = mem32[a0 + t0]
										if a1 >=u t1 then
											break
										end
										mem64[stack + frame.cand] = a1
										t0 = mem64[stack + frame.steps]
										t0 -= 1
										mem64[stack + frame.steps] = t0
									end
								end
							end
						end
					end

					p += 1
					if p == furthest then
						break
					end
					a0 = mem64[stack + frame.cmax]
				end

				// Backtrack from p (chunk_end) to 0 by reversing pointers into lit_run field
				// (use dp[prev].lit_run = cur to build forward chain 0 -> ... -> p)
				a1 = mem64[ctx + _VgChainCtx.dp]
				a2 := p
				while a2 >u 0 do
					a3 := a2
					a3 <<= 5
					a3 += a1
					t0 = mem16[a3 + _VgDpNode.prev_pos]
					t1 := t0
					t1 <<= 5
					t1 += a1
					mem32[t1 + _VgDpNode.lit_run] = a2
					a2 := t0
				end

				// Walk forward 0 -> ... -> p emitting matches via _vg_emit_token
				a2 = 0
				while a2 <u p do
					a1 = mem64[ctx + _VgChainCtx.dp]
					a3 := a2
					a3 <<= 5
					a3 += a1
					t0 = mem32[a3 + _VgDpNode.lit_run]
					t1 := t0
					t1 <<= 5
					t1 += a1
					a0 = mem16[t1 + _VgDpNode.match_len]
					if a0 >=u VG_MIN_MATCH then
						mem64[stack + frame.cur_ip] = t0
						t0 = mem32[t1 + _VgDpNode.off_code]
						mem64[stack + frame.mdesc] = t0
						t0 = mem32[t1 + _VgDpNode.match_off]
						mem64[stack + frame.mdesc + 8] = t0
						mem64[stack + frame.mdesc + 16] = a0

						// Emit token with literals [anch .. cstart + a2)
						t0 := cstart
						t0 += a2
						a1 = mem64[stack + frame.anch]
						a2 := t0
						a2 -= a1
						a0 := st
						addr_stack @a3, frame.mdesc
						invoke _vg_emit_token

						a2 = mem64[stack + frame.cur_ip]
						t0 := cstart
						t0 += a2
						mem64[stack + frame.anch] = t0
					else
						a2 := t0
					end
				end

				// Reset only touched dp[1..furthest].cost = 0xFFFFFFFF for next chunk
				a1 = mem64[ctx + _VgChainCtx.dp]
				movi @t0, 0xFFFFFFFF
				a2 = 1
				while a2 <=u furthest do
					a3 := a2
					a3 <<= 5
					a3 += a1
					mem32[a3 + _VgDpNode.cost] = t0
					a2 += 1
				end

				// Insert any remaining positions inside chunk that were skipped?
				// Every position 0..p-1 was already inserted in the forward loop!
				cstart += p
				t0 = mem64[stack + frame.slen]
			end

			// Final literal-only token if trailing literals remain
			a1 = mem64[stack + frame.anch]
			t0 = mem64[stack + frame.slen]
			if a1 <u t0 then
				a2 := t0
				a2 -= a1
				t0 = 0
				mem64[stack + frame.mdesc] = t0
				mem64[stack + frame.mdesc + 8] = t0
				mem64[stack + frame.mdesc + 16] = t0
				a0 := st
				addr_stack @a3, frame.mdesc
				invoke _vg_emit_token
			end
		end
		ret
	end

// Helper: encodes one sub-stream with ent.encode_best (full modes = 0x1F).
_vg_enc_substream:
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

// Helper: decodes one ViceGrip entropy sub-stream (all modes 0..4) with bump-arena allocation.
_vg_dec_substream:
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
				goto .vg_ds_done
			end

			t0 = mem64[ctx + 40]
			t1 = mem64[t0]
			a0 = mem64[t0 + 8]
			if t1 >u a0 then
				r0 = 0
				r1 = 0
				goto .vg_ds_done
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
			movi @t1, VG_ENT_DEC_SCR
			mem64[stack + frame.dp + ent.EntropyDecParams.scratch_len] = t1
			mem64[stack + frame.dp + ent.EntropyDecParams.out_ptr] = outp
			mem64[stack + frame.dp + ent.EntropyDecParams.out_raw_len] = outl

			addr_stack @a0, frame.dp
			invoke ent.decode
			if r1 == 0 then
				r0 = 0
				r1 = 0
				goto .vg_ds_done
			end

			spos += r0
			mem64[ctx + 8] = spos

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

			.vg_ds_done:
		end
		ret
	end

// Compress one quantum using ViceGrip (Tier 4, effort 1..9).
// Returns (comp_len, true) iff comp_len < src_len && comp_len <= dst_cap; else (0, false).
encode_quantum:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let src @ abi.s0, slen @ abi.s1, op @ abi.s2, effort @ abi.s3, qf_in @ abi.s4

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(st: u64[22], cctx: u64[16], enc_desc: u64[4], dst: u64, dlim: u64, rptr: u64, qfout: u64, chosen_qf: u64, raw_lit_sz: u64, raw_lit_ok: u64), align 16
			slen = mem64[a0 + ViceGripParams.src_len]
			t0 = mem64[a0 + ViceGripParams.qflags_out]
			mem64[stack + frame.qfout] = t0
			t1 = 0
			mem64[stack + frame.chosen_qf] = t1
			if t0 ~= 0 then
				mem32[t0] = t1
			end

			if slen == 0 then
				r0 = 0
				r1 = 1
				goto .vg_enc_done
			end

			src = mem64[a0 + ViceGripParams.src]
			t0 = mem64[a0 + ViceGripParams.dst]
			t1 = mem64[a0 + ViceGripParams.dst_cap]
			if src == 0 then
				goto .vg_enc_fail
			end
			if t0 == 0 then
				goto .vg_enc_fail
			end
			mem64[stack + frame.dst] = t0

			if slen <=u 1 then
				goto .vg_enc_fail
			end
			a1 := slen
			a1 -= 1
			if t1 <u a1 then
				a1 := t1
			end
			mem64[stack + frame.dlim] = a1

			effort = mem32[a0 + ViceGripParams.effort]
			if effort == 0 then
				effort = 5
			elseif effort >u 9 then
				effort = 9
			end
			qf_in = mem32[a0 + ViceGripParams.qflags]

			// Verify scratch >= 11 * slen + 491520
			t0 = mem64[a0 + ViceGripParams.scratch]
			t1 = mem64[a0 + ViceGripParams.scratch_len]
			if t0 == 0 then
				goto .vg_enc_fail
			end
			a1 := slen
			a1 <<= 3
			a2 := slen
			a2 <<= 1
			a1 += a2
			a1 += slen
			movi @a2, VG_ENC_FIXED
			a1 += a2
			if t1 <u a1 then
				goto .vg_enc_fail
			end

			// Partition fixed scratch: head(64K), chain(256K), dp(128K), prices(4K)
			mem64[stack + frame.cctx + _VgChainCtx.head] = t0
			movi @a1, VG_HASH_BYTES
			t0 += a1
			mem64[stack + frame.cctx + _VgChainCtx.chain] = t0
			movi @a1, VG_CHAIN_BYTES
			t0 += a1
			mem64[stack + frame.cctx + _VgChainCtx.dp] = t0
			movi @a1, VG_DP_BYTES
			t0 += a1
			mem64[stack + frame.cctx + _VgChainCtx.prices] = t0
			movi @a1, VG_PRICE_BYTES
			t0 += a1

			// Partition dynamic staging buffers
			a1 := slen
			a1 >>= 1
			a1 += 71
			a1 &= -8
			a2 := slen
			a2 += 71
			a2 &= -8

			mem64[stack + frame.st + _VgEncState.tok_buf] = t0
			t0 += a1
			mem64[stack + frame.st + _VgEncState.lit_buf] = t0
			t0 += a2
			mem64[stack + frame.st + _VgEncState.sub_lit_buf] = t0
			t0 += a2
			mem64[stack + frame.st + _VgEncState.olo_buf] = t0
			t0 += a1
			mem64[stack + frame.st + _VgEncState.ohi_buf] = t0
			t0 += a1
			mem64[stack + frame.st + _VgEncState.ext_buf] = t0
			t0 += a1
			t0 += a1
			mem64[stack + frame.st + _VgEncState.lex_buf] = t0
			t0 += a2
			mem64[stack + frame.st + _VgEncState.mex_buf] = t0
			t0 += a2
			mem64[stack + frame.st + _VgEncState.lit_trial_buf] = t0
			t0 += a2
			mem64[stack + frame.st + _VgEncState.ent_scr] = t0

			a1 := slen
			a1 <<= 1
			a1 += slen
			movi @a2, 16640
			a1 += a2
			mem64[stack + frame.st + _VgEncState.ent_scr_len] = a1

			t0 = 0
			mem64[stack + frame.st + _VgEncState.tok_len] = t0
			mem64[stack + frame.st + _VgEncState.lit_len] = t0
			mem64[stack + frame.st + _VgEncState.off_len] = t0
			mem64[stack + frame.st + _VgEncState.ext_len] = t0
			mem64[stack + frame.st + _VgEncState.lex_len] = t0
			mem64[stack + frame.st + _VgEncState.mex_len] = t0

			mem64[stack + frame.cctx + _VgChainCtx.src] = src
			mem64[stack + frame.cctx + _VgChainCtx.slen] = slen

			// Resolve history base & offset
			t0 = mem64[a0 + ViceGripParams.hist_base]
			t1 = mem64[a0 + ViceGripParams.hist_pos]
			if t0 == 0 then
				t0 := src
				t1 = 0
			else
				a1 := t0
				a1 += t1
				if a1 ~= src then
					goto .vg_enc_fail
				end
			end
			mem64[stack + frame.cctx + _VgChainCtx.hbase] = t0
			mem64[stack + frame.cctx + _VgChainCtx.hpos] = t1
			mem64[stack + frame.st + _VgEncState.hbase] = t0
			mem64[stack + frame.st + _VgEncState.hpos] = t1

			a1 := t1
			a1 += slen
			movi @a2, 0xFFFFFFFF
			if a1 >=u a2 then
				goto .vg_enc_fail
			end

			// Load or initialize repeat offsets
			t0 = mem64[a0 + ViceGripParams.rep_ptr]
			mem64[stack + frame.rptr] = t0
			if t0 ~= 0 then
				movi @a2, VG_MAX_WINDOW
				t1 = mem32[t0]
				if t1 == 0 then
					goto .vg_enc_fail
				end
				if t1 >u a2 then
					goto .vg_enc_fail
				end
				mem64[stack + frame.st + _VgEncState.rep0] = t1

				t1 = mem32[t0 + 4]
				if t1 == 0 then
					goto .vg_enc_fail
				end
				if t1 >u a2 then
					goto .vg_enc_fail
				end
				mem64[stack + frame.st + _VgEncState.rep1] = t1

				t1 = mem32[t0 + 8]
				if t1 == 0 then
					goto .vg_enc_fail
				end
				if t1 >u a2 then
					goto .vg_enc_fail
				end
				mem64[stack + frame.st + _VgEncState.rep2] = t1
			else
				t1 = 1
				mem64[stack + frame.st + _VgEncState.rep0] = t1
				t1 = 4
				mem64[stack + frame.st + _VgEncState.rep1] = t1
				t1 = 8
				mem64[stack + frame.st + _VgEncState.rep2] = t1
			end

			// Configure chain depth & nice_len by effort 1..9
			match effort
				when 1 then
					t0 = 1
					t1 = 16
				when 2 then
					t0 = 2
					t1 = 24
				when 3 then
					t0 = 4
					t1 = 32
				when 4 then
					t0 = 16
					t1 = 48
				when 5 then
					t0 = 32
					t1 = 64
				when 6 then
					t0 = 64
					t1 = 128
				when 7 then
					t0 = 16
					t1 = 48
				when 8 then
					t0 = 32
					t1 = 96
				else
					t0 = 64
					t1 = 192
			end
			mem64[stack + frame.cctx + _VgChainCtx.max_depth] = t0
			mem64[stack + frame.cctx + _VgChainCtx.nice_len] = t1

			// Dispatch parser: effort 1..6 -> lazy hash-chain; effort 7..9 -> Horizon Forward DP
			addr_stack @a0, frame.cctx
			addr_stack @a1, frame.st
			if effort >=u 7 then
				invoke _vg_parse_dp
			else
				invoke _vg_parse_lazy
			end

			// ================================================================
			// Entropy-Encode 7 Sub-Streams (Full Modes 0x1F) + SUB_LITERAL Trial
			// ================================================================
			op = 0
			t0 = mem64[stack + frame.st + _VgEncState.ent_scr]
			mem64[stack + frame.enc_desc + 16] = t0
			t0 = mem64[stack + frame.st + _VgEncState.ent_scr_len]
			mem64[stack + frame.enc_desc + 24] = t0

			// 1. tokens
			t0 = mem64[stack + frame.dst]
			t0 += op
			mem64[stack + frame.enc_desc] = t0
			t1 = mem64[stack + frame.dlim]
			if op >=u t1 then
				goto .vg_enc_fail
			end
			t1 -= op
			mem64[stack + frame.enc_desc + 8] = t1
			a0 = mem64[stack + frame.st + _VgEncState.tok_buf]
			a1 = mem64[stack + frame.st + _VgEncState.tok_len]
			addr_stack @a2, frame.enc_desc
			a3 = VG_ALLOWED_MODES
			invoke _vg_enc_substream
			if r1 == 0 then
				goto .vg_enc_fail
			end
			op += r0

			// 2. literals (raw vs SUB_LITERAL selection)
			// qf_in bit 0 = force SUB_LITERAL; bit 1 = force raw; 0 = auto (try both when effort >= 4)
			t1 = mem64[stack + frame.dlim]
			if op >=u t1 then
				goto .vg_enc_fail
			end
			t1 -= op

			a3 := qf_in
			a3 &= 1
			if a3 ~= 0 then
				// Force SUB_LITERAL
				t0 = mem64[stack + frame.dst]
				t0 += op
				mem64[stack + frame.enc_desc] = t0
				mem64[stack + frame.enc_desc + 8] = t1
				a0 = mem64[stack + frame.st + _VgEncState.sub_lit_buf]
				a1 = mem64[stack + frame.st + _VgEncState.lit_len]
				addr_stack @a2, frame.enc_desc
				a3 = VG_ALLOWED_MODES
				invoke _vg_enc_substream
				if r1 == 0 then
					goto .vg_enc_fail
				end
				op += r0
				t0 = fmt.QFLAG_SUB_LITERAL
				mem64[stack + frame.chosen_qf] = t0
			else
				a3 := qf_in
				a3 &= 2
				if a3 == 0 then
					if effort >=u 4 then
						// Auto trial: encode raw literals into lit_trial_buf, then sub_literals into dst+op, pick smaller!
						a2 = mem64[stack + frame.st + _VgEncState.lit_len]
						if a2 >=u 16 then
							t0 = mem64[stack + frame.st + _VgEncState.lit_trial_buf]
							mem64[stack + frame.enc_desc] = t0
							a0 := slen
							a0 += 64
							mem64[stack + frame.enc_desc + 8] = a0
							a0 = mem64[stack + frame.st + _VgEncState.lit_buf]
							a1 := a2
							addr_stack @a2, frame.enc_desc
							a3 = VG_ALLOWED_MODES
							invoke _vg_enc_substream
							mem64[stack + frame.raw_lit_sz] = r0
							mem64[stack + frame.raw_lit_ok] = r1

							// Encode sub_literals directly into dst + op
							t0 = mem64[stack + frame.dst]
							t0 += op
							mem64[stack + frame.enc_desc] = t0
							t1 = mem64[stack + frame.dlim]
							t1 -= op
							mem64[stack + frame.enc_desc + 8] = t1
							a0 = mem64[stack + frame.st + _VgEncState.sub_lit_buf]
							a1 = mem64[stack + frame.st + _VgEncState.lit_len]
							addr_stack @a2, frame.enc_desc
							a3 = VG_ALLOWED_MODES
							invoke _vg_enc_substream

							t0 = mem64[stack + frame.raw_lit_ok]
							t1 = mem64[stack + frame.raw_lit_sz]
							if r1 == 1 then
								// Keep SUB_LITERAL iff strictly smaller than raw (or raw failed)
								a2 = 0
								if t0 == 0 then
									a2 = 1
								elseif r0 <u t1 then
									a2 = 1
								end
								if a2 == 1 then
									op += r0
									t0 = fmt.QFLAG_SUB_LITERAL
									mem64[stack + frame.chosen_qf] = t0
									goto .vg_lit_done
								end
							end
							// Otherwise copy raw trial from lit_trial_buf into dst + op
							if t0 == 0 then
								goto .vg_enc_fail
							end
							a0 = mem64[stack + frame.dlim]
							a0 -= op
							if t1 >u a0 then
								goto .vg_enc_fail
							end
							a0 = mem64[stack + frame.dst]
							a0 += op
							a1 = mem64[stack + frame.st + _VgEncState.lit_trial_buf]
							a2 = 0
							while a2 <u t1 do
								a3 = mem8[a1 + a2]
								mem8[a0 + a2] = a3
								a2 += 1
							end
							op += t1
							goto .vg_lit_done
						end
					end
				end

				// Raw literals only
				t0 = mem64[stack + frame.dst]
				t0 += op
				mem64[stack + frame.enc_desc] = t0
				t1 = mem64[stack + frame.dlim]
				t1 -= op
				mem64[stack + frame.enc_desc + 8] = t1
				a0 = mem64[stack + frame.st + _VgEncState.lit_buf]
				a1 = mem64[stack + frame.st + _VgEncState.lit_len]
				addr_stack @a2, frame.enc_desc
				a3 = VG_ALLOWED_MODES
				invoke _vg_enc_substream
				if r1 == 0 then
					goto .vg_enc_fail
				end
				op += r0
			end
			.vg_lit_done:

			// 3. offsets_lo
			t0 = mem64[stack + frame.dst]
			t0 += op
			mem64[stack + frame.enc_desc] = t0
			t1 = mem64[stack + frame.dlim]
			if op >=u t1 then
				goto .vg_enc_fail
			end
			t1 -= op
			mem64[stack + frame.enc_desc + 8] = t1
			a0 = mem64[stack + frame.st + _VgEncState.olo_buf]
			a1 = mem64[stack + frame.st + _VgEncState.off_len]
			addr_stack @a2, frame.enc_desc
			a3 = VG_ALLOWED_MODES
			invoke _vg_enc_substream
			if r1 == 0 then
				goto .vg_enc_fail
			end
			op += r0

			// 4. offsets_hi
			t0 = mem64[stack + frame.dst]
			t0 += op
			mem64[stack + frame.enc_desc] = t0
			t1 = mem64[stack + frame.dlim]
			if op >=u t1 then
				goto .vg_enc_fail
			end
			t1 -= op
			mem64[stack + frame.enc_desc + 8] = t1
			a0 = mem64[stack + frame.st + _VgEncState.ohi_buf]
			a1 = mem64[stack + frame.st + _VgEncState.off_len]
			addr_stack @a2, frame.enc_desc
			a3 = VG_ALLOWED_MODES
			invoke _vg_enc_substream
			if r1 == 0 then
				goto .vg_enc_fail
			end
			op += r0

			// 5. offsets_ext (raw ULEB128(ext_len) + ext_len bytes)
			a0 = mem64[stack + frame.dst]
			a1 := op
			a2 = mem64[stack + frame.dlim]
			a3 = mem64[stack + frame.st + _VgEncState.ext_len]
			invoke _vg_write_uleb
			if r0 == 0 then
				goto .vg_enc_fail
			end
			op := r0
			a3 = mem64[stack + frame.st + _VgEncState.ext_len]
			t1 = mem64[stack + frame.dlim]
			t1 -= op
			if a3 >u t1 then
				goto .vg_enc_fail
			end
			if a3 >u 0 then
				a0 = mem64[stack + frame.dst]
				a0 += op
				a1 = mem64[stack + frame.st + _VgEncState.ext_buf]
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
				goto .vg_enc_fail
			end
			t1 -= op
			mem64[stack + frame.enc_desc + 8] = t1
			a0 = mem64[stack + frame.st + _VgEncState.lex_buf]
			a1 = mem64[stack + frame.st + _VgEncState.lex_len]
			addr_stack @a2, frame.enc_desc
			a3 = VG_ALLOWED_MODES
			invoke _vg_enc_substream
			if r1 == 0 then
				goto .vg_enc_fail
			end
			op += r0

			// 7. ml_extra
			t0 = mem64[stack + frame.dst]
			t0 += op
			mem64[stack + frame.enc_desc] = t0
			t1 = mem64[stack + frame.dlim]
			if op >=u t1 then
				goto .vg_enc_fail
			end
			t1 -= op
			mem64[stack + frame.enc_desc + 8] = t1
			a0 = mem64[stack + frame.st + _VgEncState.mex_buf]
			a1 = mem64[stack + frame.st + _VgEncState.mex_len]
			addr_stack @a2, frame.enc_desc
			a3 = VG_ALLOWED_MODES
			invoke _vg_enc_substream
			if r1 == 0 then
				goto .vg_enc_fail
			end
			op += r0

			// Write chosen qflags_out and persist repeat offsets on success
			t0 = mem64[stack + frame.qfout]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.chosen_qf]
				mem32[t0] = t1
			end
			t0 = mem64[stack + frame.rptr]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.st + _VgEncState.rep0]
				mem32[t0] = t1
				t1 = mem64[stack + frame.st + _VgEncState.rep1]
				mem32[t0 + 4] = t1
				t1 = mem64[stack + frame.st + _VgEncState.rep2]
				mem32[t0 + 8] = t1
			end

			r0 := op
			r1 = 1
			goto .vg_enc_done

			.vg_enc_fail:
			r0 = 0
			r1 = 0
			.vg_enc_done:
		end
		ret
	end

// Decompress one ViceGrip (Tier 4) quantum. dst_cap must equal exact q_raw_len.
// Supports SUB_LITERAL (p.qflags & QFLAG_SUB_LITERAL) with overlap-safe prefix split + SWAR 8B / byte decode.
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

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(ss: u64[13], dctx: u64[6], arena_st: u64[2], hpos: u64, rptr: u64, rep0: u64, rep1: u64, rep2: u64, off_pos: u64, ext_pos: u64, lex_pos: u64, mex_pos: u64, ohi_len: u64, cur_oc: u64, cur_mc: u64, sub_lit: u64), align 16
			a1 = mem64[a0 + ViceGripParams.src_len]
			dcap = mem64[a0 + ViceGripParams.dst_cap]
			if dcap == 0 then
				if a1 == 0 then
					r0 = 0
					r1 = 1
					goto .vg_dec_done
				end
				goto .vg_dec_fail
			end
			if a1 == 0 then
				goto .vg_dec_fail
			end

			// Validate qflags (only QFLAG_SUB_LITERAL (1) and QFLAG_RESET_HISTORY (16) allowed)
			t0 = mem32[a0 + ViceGripParams.qflags]
			t1 := t0
			movi @a3, 17
			t1 &= a3
			if t1 ~= t0 then
				goto .vg_dec_fail
			end
			t0 &= fmt.QFLAG_SUB_LITERAL
			mem64[stack + frame.sub_lit] = t0

			a2 = mem64[a0 + ViceGripParams.src]
			dst = mem64[a0 + ViceGripParams.dst]
			if a2 == 0 then
				goto .vg_dec_fail
			end
			if dst == 0 then
				goto .vg_dec_fail
			end

			// Verify scratch >= 2 * dcap + 32768
			t0 = mem64[a0 + ViceGripParams.scratch]
			t1 = mem64[a0 + ViceGripParams.scratch_len]
			if t0 == 0 then
				goto .vg_dec_fail
			end
			a3 := dcap
			a3 <<= 1
			movi @a1, VG_DEC_FIXED
			a3 += a1
			if t1 <u a3 then
				goto .vg_dec_fail
			end
			a1 = mem64[a0 + ViceGripParams.src_len]

			// Setup dctx & bump arena
			mem64[stack + frame.dctx] = a2
			a3 = 0
			mem64[stack + frame.dctx + 8] = a3
			mem64[stack + frame.dctx + 16] = a1
			mem64[stack + frame.dctx + 24] = t0
			movi @a3, VG_ENT_DEC_SCR
			t0 += a3
			t1 -= a3
			mem64[stack + frame.dctx + 32] = t0
			a3 = 0
			mem64[stack + frame.arena_st] = a3
			mem64[stack + frame.arena_st + 8] = t1
			addr_stack @a3, frame.arena_st
			mem64[stack + frame.dctx + 40] = a3

			// Resolve history base & offset
			t0 = mem64[a0 + ViceGripParams.hist_base]
			t1 = mem64[a0 + ViceGripParams.hist_pos]
			if t0 == 0 then
				t1 = 0
			else
				a3 := t0
				a3 += t1
				if a3 ~= dst then
					goto .vg_dec_fail
				end
			end
			mem64[stack + frame.hpos] = t1

			// Load or initialize repeat offsets
			t0 = mem64[a0 + ViceGripParams.rep_ptr]
			mem64[stack + frame.rptr] = t0
			if t0 ~= 0 then
				movi @a3, VG_MAX_WINDOW
				t1 = mem32[t0]
				if t1 == 0 then
					goto .vg_dec_fail
				end
				if t1 >u a3 then
					goto .vg_dec_fail
				end
				mem64[stack + frame.rep0] = t1

				t1 = mem32[t0 + 4]
				if t1 == 0 then
					goto .vg_dec_fail
				end
				if t1 >u a3 then
					goto .vg_dec_fail
				end
				mem64[stack + frame.rep1] = t1

				t1 = mem32[t0 + 8]
				if t1 == 0 then
					goto .vg_dec_fail
				end
				if t1 >u a3 then
					goto .vg_dec_fail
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

			// 1. tokens: max_raw_len = floor(dcap / 3) + 1
			a1 := dcap
			movi @a2, 0x55555556
			a1 *= a2
			a1 >>= 32
			a1 += 1
			addr_stack @a0, frame.dctx
			addr_stack @a2, frame.ss + _VgDecStreams.tok_ptr
			addr_stack @a3, frame.ss + _VgDecStreams.tok_len
			invoke _vg_dec_substream
			if r1 == 0 then
				goto .vg_dec_fail
			end

			// 2. literals
			addr_stack @a0, frame.dctx
			a1 := dcap
			addr_stack @a2, frame.ss + _VgDecStreams.lit_ptr
			addr_stack @a3, frame.ss + _VgDecStreams.lit_len
			invoke _vg_dec_substream
			if r1 == 0 then
				goto .vg_dec_fail
			end

			// 3. offsets_lo
			addr_stack @a0, frame.dctx
			a1 = mem64[stack + frame.ss + _VgDecStreams.tok_len]
			addr_stack @a2, frame.ss + _VgDecStreams.olo_ptr
			addr_stack @a3, frame.ss + _VgDecStreams.off_len
			invoke _vg_dec_substream
			if r1 == 0 then
				goto .vg_dec_fail
			end

			// 4. offsets_hi: MUST satisfy offsets_hi.raw_len == offsets_lo.raw_len
			addr_stack @a0, frame.dctx
			a1 = mem64[stack + frame.ss + _VgDecStreams.off_len]
			addr_stack @a2, frame.ss + _VgDecStreams.ohi_ptr
			addr_stack @a3, frame.ohi_len
			invoke _vg_dec_substream
			if r1 == 0 then
				goto .vg_dec_fail
			end
			t0 = mem64[stack + frame.ohi_len]
			t1 = mem64[stack + frame.ss + _VgDecStreams.off_len]
			if t0 ~= t1 then
				goto .vg_dec_fail
			end

			// 5. offsets_ext: raw ULEB128(ext_len) + ext_len raw bytes
			a0 = mem64[stack + frame.dctx]
			a1 = mem64[stack + frame.dctx + 8]
			a2 = mem64[stack + frame.dctx + 16]
			invoke _vg_read_uleb
			if r1 == 0 then
				goto .vg_dec_fail
			end
			t0 = mem64[stack + frame.ss + _VgDecStreams.off_len]
			t0 <<= 1
			if r0 >u t0 then
				goto .vg_dec_fail
			end
			t1 = mem64[stack + frame.dctx + 16]
			t1 -= r1
			if r0 >u t1 then
				goto .vg_dec_fail
			end
			t0 = mem64[stack + frame.dctx]
			t0 += r1
			mem64[stack + frame.ss + _VgDecStreams.ext_ptr] = t0
			mem64[stack + frame.ss + _VgDecStreams.ext_len] = r0
			r1 += r0
			mem64[stack + frame.dctx + 8] = r1

			// 6. lit_extra
			addr_stack @a0, frame.dctx
			a1 := dcap
			addr_stack @a2, frame.ss + _VgDecStreams.lex_ptr
			addr_stack @a3, frame.ss + _VgDecStreams.lex_len
			invoke _vg_dec_substream
			if r1 == 0 then
				goto .vg_dec_fail
			end

			// 7. ml_extra
			addr_stack @a0, frame.dctx
			a1 := dcap
			addr_stack @a2, frame.ss + _VgDecStreams.mex_ptr
			addr_stack @a3, frame.ss + _VgDecStreams.mex_len
			invoke _vg_dec_substream
			if r1 == 0 then
				goto .vg_dec_fail
			end

			// Exact consumption of input buffer
			t0 = mem64[stack + frame.dctx + 8]
			t1 = mem64[stack + frame.dctx + 16]
			if t0 ~= t1 then
				goto .vg_dec_fail
			end

			// ================================================================
			// Tight Planar LZ Pass (with Overlap-Safe SUB_LITERAL Support)
			// ================================================================
			dpos = 0
			tok_idx = 0
			lit_pos = 0
			t0 = 0
			mem64[stack + frame.off_pos] = t0
			mem64[stack + frame.ext_pos] = t0
			mem64[stack + frame.lex_pos] = t0
			mem64[stack + frame.mex_pos] = t0

			t1 = mem64[stack + frame.ss + _VgDecStreams.tok_len]
			while tok_idx <u t1 do
				a0 = mem64[stack + frame.ss + _VgDecStreams.tok_ptr]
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

				if a1 == 7 then
					a0 = mem64[stack + frame.ss + _VgDecStreams.lex_ptr]
					a1 = mem64[stack + frame.lex_pos]
					a2 = mem64[stack + frame.ss + _VgDecStreams.lex_len]
					invoke _vg_read_extra
					if r1 == 0 then
						goto .vg_dec_fail
					end
					mem64[stack + frame.lex_pos] = r1
					a1 := r0
					a1 += 7
				end

				// Bounds check and copy/reconstruct literals
				if a1 >u 0 then
					t0 = mem64[stack + frame.ss + _VgDecStreams.lit_len]
					t0 -= lit_pos
					if a1 >u t0 then
						goto .vg_dec_fail
					end
					t0 := dcap
					t0 -= dpos
					if a1 >u t0 then
						goto .vg_dec_fail
					end

					t0 = mem64[stack + frame.sub_lit]
					if t0 == 0 then
						// Plain raw literal copy (fast 8B wildcopy when slack >= 8B)
						t0 = mem64[stack + frame.ss + _VgDecStreams.lit_len]
						t0 -= lit_pos
						t1 := dcap
						t1 -= dpos
						a2 = mem64[stack + frame.ss + _VgDecStreams.lit_ptr]
						a2 += lit_pos
						a3 := dst
						a3 += dpos
						lit_pos += a1
						dpos += a1

						if a1 <=u 8 then
							if t0 >=u 8 then
								if t1 >=u 8 then
									r0 = mem64[a2]
									mem64[a3] = r0
									goto .vg_dec_lit_done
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
									goto .vg_dec_lit_done
								end
							end
						end

						t0 = 0
						while t0 <u a1 do
							t1 := a1
							t1 -= t0
							if t1 <u 8 then
								break
							end
							t1 = mem64[a2 + t0]
							mem64[a3 + t0] = t1
							t0 += 8
						end
						while t0 <u a1 do
							t1 = mem8[a2 + t0]
							mem8[a3 + t0] = t1
							t0 += 1
						end
						.vg_dec_lit_done:
					else
						// SUB_LITERAL overlap-safe reconstruction:
						// 1. Split prefix = min(a1, rep0 - (hpos + dpos)) verbatim when hpos + dpos < rep0
						t0 = mem64[stack + frame.hpos]
						t0 += dpos
						a0 = mem64[stack + frame.rep0]
						if t0 <u a0 then
							t1 := a0
							t1 -= t0
							if t1 >u a1 then
								t1 := a1
							end
							a2 = mem64[stack + frame.ss + _VgDecStreams.lit_ptr]
							a2 += lit_pos
							a3 := dst
							a3 += dpos
							t0 = 0
							while t0 <u t1 do
								a0 = mem8[a2 + t0]
								mem8[a3 + t0] = a0
								t0 += 1
							end
							lit_pos += t1
							dpos += t1
							a1 -= t1
						end

						// 2. Remaining literals: dst[pos] = (sub_lit + dst[pos - rep0]) & 0xFF
						if a1 >u 0 then
							// Save lit_rem in cur_mc? No, cur_mc is needed! Use ohi_len as scratch slot (already done with ohi_len!)
							mem64[stack + frame.ohi_len] = a1
							a0 = mem64[stack + frame.rep0]
							a2 = mem64[stack + frame.ss + _VgDecStreams.lit_ptr]
							a2 += lit_pos
							a3 := dst
							a3 += dpos
							if a0 >=u 16 then
								// 8-byte unrolled loop (overlap-safe since rep0 >= 16)
								a0 := a3
								t0 = mem64[stack + frame.rep0]
								a0 -= t0
								t0 = 0
								a1 = mem64[stack + frame.ohi_len]
								while t0 <u a1 do
									t1 := a1
									t1 -= t0
									if t1 <u 8 then
										break
									end
									// 8 unrolled byte adds using a1 reloaded after? Better: use a1 for byte temp, reload from ohi_len!
									t1 = mem8[a2 + t0]
									a1 = mem8[a0 + t0]
									t1 += a1
									mem8[a3 + t0] = t1
									t0 += 1
									t1 = mem8[a2 + t0]
									a1 = mem8[a0 + t0]
									t1 += a1
									mem8[a3 + t0] = t1
									t0 += 1
									t1 = mem8[a2 + t0]
									a1 = mem8[a0 + t0]
									t1 += a1
									mem8[a3 + t0] = t1
									t0 += 1
									t1 = mem8[a2 + t0]
									a1 = mem8[a0 + t0]
									t1 += a1
									mem8[a3 + t0] = t1
									t0 += 1
									t1 = mem8[a2 + t0]
									a1 = mem8[a0 + t0]
									t1 += a1
									mem8[a3 + t0] = t1
									t0 += 1
									t1 = mem8[a2 + t0]
									a1 = mem8[a0 + t0]
									t1 += a1
									mem8[a3 + t0] = t1
									t0 += 1
									t1 = mem8[a2 + t0]
									a1 = mem8[a0 + t0]
									t1 += a1
									mem8[a3 + t0] = t1
									t0 += 1
									t1 = mem8[a2 + t0]
									a1 = mem8[a0 + t0]
									t1 += a1
									mem8[a3 + t0] = t1
									t0 += 1
									a1 = mem64[stack + frame.ohi_len]
								end
								while t0 <u a1 do
									t1 = mem8[a2 + t0]
									a1 = mem8[a0 + t0]
									t1 += a1
									mem8[a3 + t0] = t1
									t0 += 1
									a1 = mem64[stack + frame.ohi_len]
								end
							else
								// Sequential byte-by-byte (exact for rep0 < 16 overlap)
								a0 := a3
								t0 = mem64[stack + frame.rep0]
								a0 -= t0
								t0 = 0
								a1 = mem64[stack + frame.ohi_len]
								while t0 <u a1 do
									t1 = mem8[a2 + t0]
									a1 = mem8[a0 + t0]
									t1 += a1
									mem8[a3 + t0] = t1
									t0 += 1
									a1 = mem64[stack + frame.ohi_len]
								end
							end
							a1 = mem64[stack + frame.ohi_len]
							lit_pos += a1
							dpos += a1
						end
					end
				end

				// Check ml_code == 0 (final literal-only token)
				t0 = mem64[stack + frame.cur_mc]
				if t0 == 0 then
					t1 = mem64[stack + frame.cur_oc]
					if t1 ~= 0 then
						goto .vg_dec_fail
					end
					t1 = mem64[stack + frame.ss + _VgDecStreams.tok_len]
					if tok_idx ~= t1 then
						goto .vg_dec_fail
					end
					break
				end

				if t0 == 7 then
					a0 = mem64[stack + frame.ss + _VgDecStreams.mex_ptr]
					a1 = mem64[stack + frame.mex_pos]
					a2 = mem64[stack + frame.ss + _VgDecStreams.mex_len]
					invoke _vg_read_extra
					if r1 == 0 then
						goto .vg_dec_fail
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
					t0 = mem64[stack + frame.off_pos]
					t1 = mem64[stack + frame.ss + _VgDecStreams.off_len]
					if t0 >=u t1 then
						goto .vg_dec_fail
					end
					a0 = mem64[stack + frame.ss + _VgDecStreams.olo_ptr]
					a2 = mem8[a0 + t0]
					a0 = mem64[stack + frame.ss + _VgDecStreams.ohi_ptr]
					a3 = mem8[a0 + t0]
					t0 += 1
					mem64[stack + frame.off_pos] = t0

					if a3 <u 0xF0 then
						a3 <<= 8
						a2 |= a3
						if a2 == 0 then
							goto .vg_dec_fail
						end
					elseif a3 <=u 0xFE then
						t0 = mem64[stack + frame.ext_pos]
						t1 = mem64[stack + frame.ss + _VgDecStreams.ext_len]
						if t0 >=u t1 then
							goto .vg_dec_fail
						end
						a0 = mem64[stack + frame.ss + _VgDecStreams.ext_ptr]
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
						t1 = mem64[stack + frame.ss + _VgDecStreams.ext_len]
						t1 -= t0
						if t1 <u 2 then
							goto .vg_dec_fail
						end
						a0 = mem64[stack + frame.ss + _VgDecStreams.ext_ptr]
						r0 = mem16[a0 + t0]
						t0 += 2
						mem64[stack + frame.ext_pos] = t0
						movi @a3, 0xFF0
						r0 += a3
						r0 <<= 8
						a2 |= r0
						movi @a3, VG_MAX_WINDOW
						if a2 >u a3 then
							goto .vg_dec_fail
						end
					end

					t1 = mem64[stack + frame.rep0]
					a0 = mem64[stack + frame.rep1]
					mem64[stack + frame.rep0] = a2
					mem64[stack + frame.rep1] = t1
					mem64[stack + frame.rep2] = a0
				end

				t0 = mem64[stack + frame.hpos]
				t0 += dpos
				if a2 >u t0 then
					goto .vg_dec_fail
				end
				t0 := dcap
				t0 -= dpos
				if a1 >u t0 then
					goto .vg_dec_fail
				end

				// Copy match; t0 holds dst_rem = dcap - dpos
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
							goto .vg_dec_match_done
						end
					else
						t1 := t0
						t1 -= a1
						if t1 >=u 8 then
							t0 = 0
							while t0 <u a1 do
								t1 = mem64[a0 + t0]
								mem64[a3 + t0] = t1
								t0 += 8
							end
							goto .vg_dec_match_done
						end
					end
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

				.vg_dec_match_done:
				t1 = mem64[stack + frame.ss + _VgDecStreams.tok_len]
			end

			// Verify exact output length & exact consumption of EVERY sub-stream
			if dpos ~= dcap then
				goto .vg_dec_fail
			end
			t0 = mem64[stack + frame.ss + _VgDecStreams.lit_len]
			if lit_pos ~= t0 then
				goto .vg_dec_fail
			end
			t0 = mem64[stack + frame.off_pos]
			t1 = mem64[stack + frame.ss + _VgDecStreams.off_len]
			if t0 ~= t1 then
				goto .vg_dec_fail
			end
			t0 = mem64[stack + frame.ext_pos]
			t1 = mem64[stack + frame.ss + _VgDecStreams.ext_len]
			if t0 ~= t1 then
				goto .vg_dec_fail
			end
			t0 = mem64[stack + frame.lex_pos]
			t1 = mem64[stack + frame.ss + _VgDecStreams.lex_len]
			if t0 ~= t1 then
				goto .vg_dec_fail
			end
			t0 = mem64[stack + frame.mex_pos]
			t1 = mem64[stack + frame.ss + _VgDecStreams.mex_len]
			if t0 ~= t1 then
				goto .vg_dec_fail
			end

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
			goto .vg_dec_done

			.vg_dec_fail:
			r0 = 0
			r1 = 0
			.vg_dec_done:
		end
		ret
	end

end
