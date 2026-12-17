// std/compress/corphish/crabhammer.asm — Layer 1: Corphish Tier 5 (CrabHammer) Max-Ratio Planar LZ
// Dependencies: std/compress/corphish/format.asm, std/compress/corphish/entropy.asm
//   (freestanding, zero OS/syscalls, 0 bytes on import, --no-simd, pin-safe)
// Portable 6-ABI (`sysv_x64`, `win64_x64`, `darwin_x64`, `aapcs64`, `win64_a64`, `darwin_a64`).
// Implements docs/corphish-spec.md §4.2 & §4.4:
//   - Initial repeat offsets: rep[0..6] = {1, 4, 8, 12, 16, 24, 32} (LRU move-to-front)
//   - Token u8: lit_code = tok >> 6 (0..2, 3=>3+lit_extra),
//               ml_code  = (tok >> 3) & 7 (0=>final literal-only, 1..6=>3..8, 7=>9+ml_extra),
//               off_code = tok & 7 (0..6=>rep[0..6], 7=>explicit)
//   - 6 LIT_CTX_MODE modes (qflags bits 1..3):
//       0=1 ctx, 1=pos&1 (2), 2=pos&3 (4), 3=pos&7 (8), 4=prev>>6 (4), 5=prev>>5 (8)
//   - Optional SUB_LITERAL (qflags bit 0)
//   - Sub-streams (full entropy modes 0x1F):
//       tokens, literals[0..num_ctx-1], offsets_lo, offsets_hi, offsets_ext (raw ULEB128), lit_extra, ml_extra
//   - Encoder: fast context/sub-literal probe + 2-pass iterative horizon-chunked forward arrival DP (OPT_HORIZON = 4096)
// Regions: text

module_version 1, 0, 0

import "std/compress/corphish/format.asm" as fmt
import "std/compress/corphish/entropy.asm" as ent

// ============================================================================
// Constants
// ============================================================================

MAX_WINDOW          = fmt.MAX_WINDOW
MIN_MATCH           = 3
NUM_REPS            = 7
MAX_CTX             = 8
ENT_MODES_ALL       = 31

QFLAG_SUB_LITERAL   = fmt.QFLAG_SUB_LITERAL
QFLAG_CTX_SHIFT     = 1
QFLAG_CTX_MASK      = 14
QFLAG_OVERRIDE      = 256

OPT_HORIZON         = 4096
DP_NODE_SIZE        = 48
DP_TABLE_BYTES      = 196608
DP_PATH_BYTES       = 65536
DP_INF_COST         = 0x3FFFFFFF

HASH_BITS           = 15
HASH_SIZE           = 32768
HASH_MASK           = 32767
HASH_BYTES          = 131072
HASH_MULT           = 0x9E3779B1

CHAIN_SIZE          = 65536
CHAIN_MASK          = 65535
CHAIN_BYTES         = 262144

// Fixed offsets inside encoder scratch
ENC_OFF_HEAD        = 0
ENC_OFF_PREV        = 131072
ENC_OFF_DP          = 393216
ENC_OFF_PATH        = 589824
ENC_OFF_STATS       = 655360
ENC_FIXED_END       = 679936
ENC_SCRATCH_BASE    = 698368

// Offsets inside ENC_OFF_STATS (24576 bytes)
STATS_TOK_COST      = 0
STATS_LIT_COST      = 512
STATS_OFFLO_COST    = 4608
STATS_OFFHI_COST    = 5120
STATS_LITEX_COST    = 5632
STATS_MLEX_COST     = 6144
STATS_TOK_CNT       = 6656
STATS_LIT_CNT       = 7680
STATS_OFFLO_CNT     = 15872
STATS_OFFHI_CNT     = 16896
STATS_LITEX_CNT     = 17920
STATS_MLEX_CNT      = 18944
STATS_TOTALS        = 19968
STATS_BYTES         = 20480

// Decoder scratch fixed overhead (fits inside format.decompress_scratch_size(qlog) = 2*Q + 32768)
DEC_ENT_SCRATCH     = 16384
DEC_FIXED_OVERHEAD  = 17408

FAST_EXTRA_U16_MAX  = 65790

// ============================================================================
// Public Structs (layout=c)
// ============================================================================

// qflags:
//   decode_quantum: quantum qflags byte (bit 0 = SUB_LITERAL, bits 1..3 = LIT_CTX_MODE in 0..5).
//   encode_quantum: 0 = auto-probe best (ctx_mode, sub_literal); non-zero = override
//     (use QFLAG_OVERRIDE | (ctx_mode << 1) | sub_lit to force ctx_mode=0, sub_lit=0).
// qflags_out: optional *u32 receiving chosen (ctx_mode << 1) | sub_lit on encode_quantum.
struct CrabHammerParams, layout=c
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

assert CrabHammerParams.src == 0
assert CrabHammerParams.src_len == 8
assert CrabHammerParams.dst == 16
assert CrabHammerParams.dst_cap == 24
assert CrabHammerParams.scratch == 32
assert CrabHammerParams.scratch_len == 40
assert CrabHammerParams.hist_base == 48
assert CrabHammerParams.hist_pos == 56
assert CrabHammerParams.rep_ptr == 64
assert CrabHammerParams.effort == 72
assert CrabHammerParams.qflags == 76
assert CrabHammerParams.qflags_out == 80
assert CrabHammerParams.SIZE == 88
assert CrabHammerParams.ALIGN == 8

// ============================================================================
// Internal Structs (layout=c)
// ============================================================================

struct _DpNode, layout=c
	cost: u32
	prev_pos: u32
	match_len: u32
	match_off: u32
	lit_run: u16
	off_code: u8
	_pad: u8
	rep: u32[7]
end

assert _DpNode.cost == 0
assert _DpNode.prev_pos == 4
assert _DpNode.match_len == 8
assert _DpNode.match_off == 12
assert _DpNode.lit_run == 16
assert _DpNode.off_code == 18
assert _DpNode.rep == 20
assert _DpNode.SIZE == 48
assert _DpNode.ALIGN == 4

struct _PathStep, layout=c
	mstart: u32
	mlen: u32
	moff: u32
	off_code: u32
end

assert _PathStep.mstart == 0
assert _PathStep.mlen == 4
assert _PathStep.moff == 8
assert _PathStep.off_code == 12
assert _PathStep.SIZE == 16
assert _PathStep.ALIGN == 4

struct _EncState, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	dst_cap: usize
	scratch: ptr
	hist_base: ptr
	hist_pos: usize
	tok_buf: ptr
	lit_val_buf: ptr
	lit_cid_buf: ptr
	lit_pack_buf: ptr
	off_lo_buf: ptr
	off_hi_buf: ptr
	off_ext_buf: ptr
	lit_ex_buf: ptr
	ml_ex_buf: ptr
	ent_scr: ptr
	tok_len: usize
	lit_total: usize
	off_len: usize
	off_ext_len: usize
	lit_ex_len: usize
	ml_ex_len: usize
	tok_cap: usize
	off_ext_cap: usize
	lit_cap: usize
	ent_scr_len: usize
	anchor: usize
	rep: u32[7]
	ctx_mode: u32
	sub_lit: u32
	num_ctx: u32
	effort: u32
	count_only: u32
	cur_off_code: u32
	cur_moff: u32
	init_rep: u32[7]
	_pad0: u32
end

assert _EncState.src == 0
assert _EncState.src_len == 8
assert _EncState.dst == 16
assert _EncState.dst_cap == 24
assert _EncState.scratch == 32
assert _EncState.hist_base == 40
assert _EncState.hist_pos == 48
assert _EncState.tok_buf == 56
assert _EncState.lit_val_buf == 64
assert _EncState.lit_cid_buf == 72
assert _EncState.lit_pack_buf == 80
assert _EncState.off_lo_buf == 88
assert _EncState.off_hi_buf == 96
assert _EncState.off_ext_buf == 104
assert _EncState.lit_ex_buf == 112
assert _EncState.ml_ex_buf == 120
assert _EncState.ent_scr == 128
assert _EncState.tok_len == 136
assert _EncState.lit_total == 144
assert _EncState.off_len == 152
assert _EncState.off_ext_len == 160
assert _EncState.lit_ex_len == 168
assert _EncState.ml_ex_len == 176
assert _EncState.tok_cap == 184
assert _EncState.off_ext_cap == 192
assert _EncState.lit_cap == 200
assert _EncState.ent_scr_len == 208
assert _EncState.anchor == 216
assert _EncState.rep == 224
assert _EncState.ctx_mode == 252
assert _EncState.sub_lit == 256
assert _EncState.num_ctx == 260
assert _EncState.effort == 264
assert _EncState.count_only == 268
assert _EncState.cur_off_code == 272
assert _EncState.cur_moff == 276
assert _EncState.init_rep == 280
assert _EncState.SIZE == 312
assert _EncState.ALIGN == 8

struct _DecState, layout=c
	tok_ptr: ptr
	tok_len: usize
	off_lo_ptr: ptr
	off_hi_ptr: ptr
	off_len: usize
	off_ext_ptr: ptr
	off_ext_len: usize
	lit_ex_ptr: ptr
	lit_ex_len: usize
	ml_ex_ptr: ptr
	ml_ex_len: usize
	lit_cur: u64[8]
	lit_end: u64[8]
	rep: u32[7]
	ctx_mode: u32
	sub_lit: u32
	num_ctx: u32
end

assert _DecState.tok_ptr == 0
assert _DecState.tok_len == 8
assert _DecState.off_lo_ptr == 16
assert _DecState.off_hi_ptr == 24
assert _DecState.off_len == 32
assert _DecState.off_ext_ptr == 40
assert _DecState.off_ext_len == 48
assert _DecState.lit_ex_ptr == 56
assert _DecState.lit_ex_len == 64
assert _DecState.ml_ex_ptr == 72
assert _DecState.ml_ex_len == 80
assert _DecState.lit_cur == 88
assert _DecState.lit_end == 152
assert _DecState.rep == 216
assert _DecState.ctx_mode == 244
assert _DecState.sub_lit == 248
assert _DecState.num_ctx == 252
assert _DecState.SIZE == 256
assert _DecState.ALIGN == 8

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

// hydro: function encode_quantum(p: *const CrabHammerParams): (usize, bool)
contract encode_quantum
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 1536
	stack_net 0
end

// hydro: function decode_quantum(p: *const CrabHammerParams): (usize, bool)
contract decode_quantum
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 1600
	stack_net 0
end

// ============================================================================
// Internal Contracts
// ============================================================================

contract _ctx_count
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _read_uleb
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _write_uleb
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _read_fast_extra
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _write_fast_extra
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _log2_q6
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _build_prices
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _match_len
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _reset_mf
	inputs    abi.arg0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _emit_token
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _emit_final_lits
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _prepass_and_probe
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 352
	stack_net 0
end

contract _dp_relax_match
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

contract _dp_chunk
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 400
	stack_net 0
end

contract _run_dp_pass
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 480
	stack_net 0
end

contract _flush_streams
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 1104
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// Returns required encoder scratch size in bytes for max_q_len: 698368 + 10 * max_q_len.
enc_scratch_size:
	do
		let qlen @ abi.arg0, t0 @ abi.t0, res @ abi.ret0
		t0 := qlen
		t0 <<= 3
		res := qlen
		res <<= 1
		res += t0
		movi @t0, ENC_SCRATCH_BASE
		res += t0
		ret
	end

// Returns required decoder scratch size in bytes for max_q_len: 2 * max_q_len + 17408.
// Fits strictly within format.decompress_scratch_size(qlog) = 2 * (1 << qlog) + 32768.
dec_scratch_size:
	do
		let qlen @ abi.arg0, t0 @ abi.t0, res @ abi.ret0
		res := qlen
		res <<= 1
		movi @t0, DEC_FIXED_OVERHEAD
		res += t0
		ret
	end

// Maps LIT_CTX_MODE (0..5) to number of literal streams (1, 2, 4, 8, 4, 8), or 0 if invalid.
_ctx_count:
	do
		let mode @ abi.arg0, res @ abi.ret0
		match mode
			when 0 then
				res = 1
			when 1 then
				res = 2
			when 2 then
				res = 4
			when 3 then
				res = 8
			when 4 then
				res = 4
			when 5 then
				res = 8
			else
				res = 0
		end
		ret
	end

// Reads canonical ULEB128 (max 4 bytes) at src + pos < slen. Returns (val, next_pos) or (0, 0).
_read_uleb:
	do
		let src_in @ abi.arg0, pos_in @ abi.arg1, slen_in @ abi.arg2
		let src @ abi.s0, pos @ abi.s1, slen @ abi.s2, acc @ abi.s3, sh @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			src := src_in
			pos := pos_in
			slen := slen_in
			acc = 0
			sh = 0
			r0 = 0
			r1 = 0
			while sh <u 28 do
				if pos >=u slen then
					acc = 0
					pos = 0
					break
				end
				t0 = mem8[src + pos]
				pos += 1
				t1 := t0
				t1 &= 127
				// Reject non-minimal trailing zero byte
				if sh ~= 0 then
					if t0 == 0 then
						acc = 0
						pos = 0
						break
					end
				end
				match sh
					when 0 then
						acc |= t1
					when 7 then
						t1 <<= 7
						acc |= t1
					when 14 then
						t1 <<= 14
						acc |= t1
					else
						t1 <<= 21
						acc |= t1
				end
				t0 &= 128
				if t0 == 0 then
					r0 := acc
					r1 := pos
					break
				end
				sh += 7
			end
		end
		ret
	end

// Writes canonical ULEB128 (max 4 bytes) at dst + pos < cap. Returns next_pos, or 0 on error.
_write_uleb:
	do
		let dst_in @ abi.arg0, pos_in @ abi.arg1, cap_in @ abi.arg2, val_in @ abi.arg3
		let dst @ abi.s0, pos @ abi.s1, cap @ abi.s2, val @ abi.s3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
			dst := dst_in
			pos := pos_in
			cap := cap_in
			val := val_in
			movi @t1, 268435455
			if val >u t1 then
				r0 = 0
			else
				r0 = 1
				while r0 ~= 0 do
					if pos >=u cap then
						pos = 0
						break
					end
					t0 := val
					t0 &= 127
					val >>= 7
					if val ~= 0 then
						t0 |= 128
					end
					mem8[dst + pos] = t0
					pos += 1
					if val == 0 then
						break
					end
				end
				r0 := pos
			end
		end
		ret
	end

// Reads fast extra length from buf[pos..blen):
//   b < 254 => b; 254 => 254 + u16_le; 255 => u32_le (canonical >= 65790).
// Returns (val, next_pos) or (0, 0) on error.
_read_fast_extra:
	do
		let buf @ abi.arg0, pos @ abi.arg1, blen @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1

		if pos >=u blen then
			r0 = 0
			r1 = 0
			ret
		end
		t0 = mem8[buf + pos]
		pos += 1
		if t0 <u 254 then
			r0 := t0
			r1 := pos
			ret
		end
		if t0 == 254 then
			t1 := blen
			t1 -= pos
			if t1 <u 2 then
				r0 = 0
				r1 = 0
				ret
			end
			t0 = mem16[buf + pos]
			t0 += 254
			pos += 2
			r0 := t0
			r1 := pos
			ret
		end
		// t0 == 255
		t1 := blen
		t1 -= pos
		if t1 <u 4 then
			r0 = 0
			r1 = 0
			ret
		end
		t0 = mem32[buf + pos]
		movi @t1, FAST_EXTRA_U16_MAX
		if t0 <u t1 then
			r0 = 0
			r1 = 0
			ret
		end
		pos += 4
		r0 := t0
		r1 := pos
		ret
	end

// Writes fast extra length val to buf[pos..cap). Returns next_pos, or 0 on overflow.
_write_fast_extra:
	do
		let buf @ abi.arg0, pos @ abi.arg1, cap @ abi.arg2, val @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0

		if val <u 254 then
			if pos >=u cap then
				r0 = 0
				ret
			end
			mem8[buf + pos] = val
			pos += 1
			r0 := pos
			ret
		end
		movi @t0, FAST_EXTRA_U16_MAX
		if val <u t0 then
			t1 := cap
			t1 -= pos
			if t1 <u 3 then
				r0 = 0
				ret
			end
			t0 = 254
			mem8[buf + pos] = t0
			pos += 1
			val -= 254
			mem16[buf + pos] = val
			pos += 2
			r0 := pos
			ret
		end
		t1 := cap
		t1 -= pos
		if t1 <u 5 then
			r0 = 0
			ret
		end
		t0 = 255
		mem8[buf + pos] = t0
		pos += 1
		mem32[buf + pos] = val
		pos += 4
		r0 := pos
		ret
	end

// Monotonic Q10.6 log2(x) approximation (1 bit = 64). Returns 0 for x <= 1.
_log2_q6:
	do
		let x @ abi.arg0, t1 @ abi.t1, r0 @ abi.ret0

		if x <=u 1 then
			r0 = 0
			ret
		end
		t1 = 6
		if x <u 64 then
			while x <u 64 do
				x <<= 1
				t1 -= 1
			end
		else
			while x >=u 128 do
				x >>= 1
				t1 += 1
			end
		end
		x &= 63
		t1 <<= 6
		t1 += x
		r0 := t1
		ret
	end

// Fills u16[256] cost_ptr with Q10.6 -log2(p) prices from u32[256] cnt_ptr and total.
// Zero-count symbols are clamped to count = 1 (norm_freq = 1 floor) so Pass 2 stays flexible.
_build_prices:
	do
		let cnt_in @ abi.arg0, cost_in @ abi.arg1, tot_in @ abi.arg2
		let cnt @ abi.s0, cost @ abi.s1, tot_log @ abi.s2, idx @ abi.s3
		let t0 @ abi.t0, t1 @ abi.t1, a0 @ abi.arg0, r0 @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, align 16
			cnt := cnt_in
			cost := cost_in
			if tot_in == 0 then
				// Default flat 8-bit price (512)
				idx = 0
				t0 = 512
				while idx <u 256 do
					t1 := idx
					t1 <<= 1
					mem16[cost + t1] = t0
					idx += 1
				end
			else
				a0 := tot_in
				a0 += 1
				invoke _log2_q6
				tot_log := r0

				idx = 0
				while idx <u 256 do
					t0 := idx
					t0 <<= 2
					a0 = mem32[cnt + t0]
					if a0 == 0 then
						a0 = 1
					end
					invoke _log2_q6
					if tot_log >u r0 then
						t0 := tot_log
						t0 -= r0
					else
						t0 = 1
					end
					if t0 >u 1024 then
						t0 = 1024
					end
					t1 := idx
					t1 <<= 1
					mem16[cost + t1] = t0
					idx += 1
				end
			end
		end
		ret
	end

// Computes exact match length between p1[0..max_len) and p2[0..max_len).
_match_len:
	do
		let p1 @ abi.arg0, p2 @ abi.arg1, mlen @ abi.arg2, cnt @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0

		cnt = 0
		while cnt <u mlen do
			t0 := mlen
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
				r0 := cnt
				ret
			end
			cnt += 8
		end
		while cnt <u mlen do
			t0 = mem8[p1 + cnt]
			t1 = mem8[p2 + cnt]
			if t0 ~= t1 then
				break
			end
			cnt += 1
		end
		r0 := cnt
		ret
	end

// Resets match-finder head[32768] and pre-populates up to 256 KiB of cross-quantum history.
_reset_mf:
	do
		let st_in @ abi.arg0
		let st @ abi.s0, head @ abi.s1, prev @ abi.s2, pos @ abi.s3, lim @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			st := st_in
			head = mem64[st + _EncState.scratch]
			prev := head
			movi @t0, ENC_OFF_PREV
			prev += t0

			// Zero head[32768] (131072 bytes)
			pos = 0
			t0 = 0
			movi @t1, HASH_BYTES
			while pos <u t1 do
				mem64[head + pos] = t0
				pos += 8
			end

			// Pre-populate cross-quantum history (up to 256 KiB before hist_pos)
			a1 = mem64[st + _EncState.hist_pos]
			a2 = mem64[st + _EncState.src_len]
			if a1 >u 0 then
				if a2 >=u 3 then
					a0 = mem64[st + _EncState.hist_base]
					lim := a1
					movi @t0, 262144
					if a1 >u t0 then
						pos := a1
						pos -= t0
					else
						pos = 0
					end
					while pos <u lim do
						t0 = mem32[a0 + pos]
						t0 &= 0xFFFFFF
						movi @t1, HASH_MULT
						t0 *= t1
						t0 >>= 17
						t0 &= HASH_MASK
						t0 <<= 2
						a3 = mem32[head + t0]
						a2 := pos
						a2 += 1
						mem32[head + t0] = a2
						t1 := pos
						t1 &= CHAIN_MASK
						t1 <<= 2
						mem32[prev + t1] = a3
						pos += 1
					end
				end
			end
		end
		ret
	end

// Emits literals [st.anchor .. mstart) and match (mlen, st.cur_off_code, st.cur_moff).
// Increments frequency counters in ENC_OFF_STATS; writes sub-streams iff st.count_only == 0.
// Returns 1 on success, 0 on error.
_emit_token:
	do
		let st_in @ abi.arg0, mstart_in @ abi.arg1, mlen_in @ abi.arg2
		let st @ abi.s0, pos @ abi.s1, mstart @ abi.s2, mlen @ abi.s3, stats @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(lit_len: u64, off_code: u64, moff: u64, rep0: u64, hbase: u64, hpos: u64, ctx_mode: u64, sub_lit: u64, cnt_only: u64), align 16
			st := st_in
			mstart := mstart_in
			mlen := mlen_in
			pos = mem64[st + _EncState.anchor]
			t0 := mstart
			t0 -= pos
			mem64[stack + frame.lit_len] = t0

			t0 = mem32[st + _EncState.cur_off_code]
			mem64[stack + frame.off_code] = t0
			t0 = mem32[st + _EncState.cur_moff]
			mem64[stack + frame.moff] = t0
			t0 = mem32[st + _EncState.rep]
			mem64[stack + frame.rep0] = t0
			t0 = mem64[st + _EncState.hist_base]
			mem64[stack + frame.hbase] = t0
			t0 = mem64[st + _EncState.hist_pos]
			mem64[stack + frame.hpos] = t0
			t0 = mem32[st + _EncState.ctx_mode]
			mem64[stack + frame.ctx_mode] = t0
			t0 = mem32[st + _EncState.sub_lit]
			mem64[stack + frame.sub_lit] = t0
			t0 = mem32[st + _EncState.count_only]
			mem64[stack + frame.cnt_only] = t0

			stats = mem64[st + _EncState.scratch]
			movi @t0, ENC_OFF_STATS
			stats += t0

			// 1. Emit / count literals [pos .. mstart)
			while pos <u mstart do
				a0 = mem64[stack + frame.hbase]
				a1 = mem64[stack + frame.hpos]
				a1 += pos
				a2 = mem8[a0 + a1]
				// Compute context id into a3
				t0 = mem64[stack + frame.ctx_mode]
				match t0
					when 0 then
						a3 = 0
					when 1 then
						a3 := pos
						a3 &= 1
					when 2 then
						a3 := pos
						a3 &= 3
					when 3 then
						a3 := pos
						a3 &= 7
					when 4 then
						if a1 >u 0 then
							t1 := a1
							t1 -= 1
							a3 = mem8[a0 + t1]
							a3 >>= 6
						else
							a3 = 0
						end
					else
						if a1 >u 0 then
							t1 := a1
							t1 -= 1
							a3 = mem8[a0 + t1]
							a3 >>= 5
						else
							a3 = 0
						end
				end

				// Optional SUB_LITERAL
				t0 = mem64[stack + frame.sub_lit]
				if t0 ~= 0 then
					t1 = mem64[stack + frame.rep0]
					if a1 >=u t1 then
						a1 -= t1
						t0 = mem8[a0 + a1]
						a2 -= t0
						a2 &= 255
					end
				end

				// Increment stats.lit_cnt[ctx][lit_b] & stats.totals[8 + ctx]
				t0 := a3
				t0 <<= 10
				t1 := a2
				t1 <<= 2
				t0 += t1
				movi @t1, STATS_LIT_CNT
				t0 += t1
				t1 = mem32[stats + t0]
				t1 += 1
				mem32[stats + t0] = t1

				t0 := a3
				t0 += 8
				t0 <<= 2
				movi @t1, STATS_TOTALS
				t0 += t1
				t1 = mem32[stats + t0]
				t1 += 1
				mem32[stats + t0] = t1

				// Write to lit_val_buf / lit_cid_buf if emitting
				t0 = mem64[stack + frame.cnt_only]
				if t0 == 0 then
					t1 = mem64[st + _EncState.lit_total]
					a0 = mem64[st + _EncState.lit_cap]
					if t1 >=u a0 then
						r0 = 0
						goto .et_done
					end
					a0 = mem64[st + _EncState.lit_val_buf]
					mem8[a0 + t1] = a2
					a0 = mem64[st + _EncState.lit_cid_buf]
					mem8[a0 + t1] = a3
					t1 += 1
					mem64[st + _EncState.lit_total] = t1
				end

				pos += 1
			end

			// 2. Build token byte: (lit_code << 6) | (ml_code << 3) | off_code
			a0 = mem64[stack + frame.lit_len]
			if a0 >=u 3 then
				a1 = 3
			else
				a1 := a0
			end
			a1 <<= 6

			if mlen >=u 9 then
				a2 = 7
			else
				a2 := mlen
				a2 -= 2
			end
			a2 <<= 3
			a1 |= a2
			a2 = mem64[stack + frame.off_code]
			a1 |= a2

			// Count token
			t0 := a1
			t0 <<= 2
			movi @t1, STATS_TOK_CNT
			t0 += t1
			t1 = mem32[stats + t0]
			t1 += 1
			mem32[stats + t0] = t1
			movi @t0, STATS_TOTALS
			t1 = mem32[stats + t0]
			t1 += 1
			mem32[stats + t0] = t1

			t0 = mem64[stack + frame.cnt_only]
			if t0 == 0 then
				t1 = mem64[st + _EncState.tok_len]
				a2 = mem64[st + _EncState.tok_cap]
				if t1 >=u a2 then
					r0 = 0
					goto .et_done
				end
				a2 = mem64[st + _EncState.tok_buf]
				mem8[a2 + t1] = a1
				t1 += 1
				mem64[st + _EncState.tok_len] = t1
			end

			// 3. lit_extra if lit_len >= 3
			a3 = mem64[stack + frame.lit_len]
			if a3 >=u 3 then
				a3 -= 3
				if a3 <u 254 then
					a1 := a3
				else
					movi @t0, FAST_EXTRA_U16_MAX
					if a3 <u t0 then
						a1 = 254
					else
						a1 = 255
					end
				end
				t0 := a1
				t0 <<= 2
				movi @t1, STATS_LITEX_CNT
				t0 += t1
				t1 = mem32[stats + t0]
				t1 += 1
				mem32[stats + t0] = t1
				movi @t0, STATS_TOTALS + 12
				t1 = mem32[stats + t0]
				t1 += 1
				mem32[stats + t0] = t1

				t0 = mem64[stack + frame.cnt_only]
				if t0 == 0 then
					a0 = mem64[st + _EncState.lit_ex_buf]
					a1 = mem64[st + _EncState.lit_ex_len]
					a2 = mem64[st + _EncState.tok_cap]
					invoke _write_fast_extra
					if r0 == 0 then
						goto .et_done
					end
					mem64[st + _EncState.lit_ex_len] = r0
				end
			end

			// 4. ml_extra if mlen >= 9
			if mlen >=u 9 then
				a3 := mlen
				a3 -= 9
				if a3 <u 254 then
					a1 := a3
				else
					movi @t0, FAST_EXTRA_U16_MAX
					if a3 <u t0 then
						a1 = 254
					else
						a1 = 255
					end
				end
				t0 := a1
				t0 <<= 2
				movi @t1, STATS_MLEX_CNT
				t0 += t1
				t1 = mem32[stats + t0]
				t1 += 1
				mem32[stats + t0] = t1
				movi @t0, STATS_TOTALS + 16
				t1 = mem32[stats + t0]
				t1 += 1
				mem32[stats + t0] = t1

				t0 = mem64[stack + frame.cnt_only]
				if t0 == 0 then
					a0 = mem64[st + _EncState.ml_ex_buf]
					a1 = mem64[st + _EncState.ml_ex_len]
					a2 = mem64[st + _EncState.tok_cap]
					invoke _write_fast_extra
					if r0 == 0 then
						goto .et_done
					end
					mem64[st + _EncState.ml_ex_len] = r0
				end
			end

			// 5. Split offset if off_code == 7
			a0 = mem64[stack + frame.off_code]
			if a0 == 7 then
				a1 = mem64[stack + frame.moff]
				a2 := a1
				a2 &= 255
				a3 := a1
				a3 >>= 8
				if a3 <u 240 then
					t0 := a3
					t1 = 0
				else
					movi @t0, 4080
					if a3 <u t0 then
						a3 -= 240
						t0 := a3
						t0 >>= 8
						t0 += 240
						t1 = 1
					else
						t0 = 255
						t1 = 2
					end
				end
				// Count lo (a2) and hi (t0)
				a0 := a2
				a0 <<= 2
				movi @a1, STATS_OFFLO_CNT
				a0 += a1
				a1 = mem32[stats + a0]
				a1 += 1
				mem32[stats + a0] = a1

				a0 := t0
				a0 <<= 2
				movi @a1, STATS_OFFHI_CNT
				a0 += a1
				a1 = mem32[stats + a0]
				a1 += 1
				mem32[stats + a0] = a1

				movi @a0, STATS_TOTALS + 4
				a1 = mem32[stats + a0]
				a1 += 1
				mem32[stats + a0] = a1
				movi @a0, STATS_TOTALS + 8
				a1 = mem32[stats + a0]
				a1 += 1
				mem32[stats + a0] = a1

				a0 = mem64[stack + frame.cnt_only]
				if a0 == 0 then
					a1 = mem64[st + _EncState.off_len]
					a0 = mem64[st + _EncState.tok_cap]
					if a1 >=u a0 then
						r0 = 0
						goto .et_done
					end
					a0 = mem64[st + _EncState.off_lo_buf]
					mem8[a0 + a1] = a2
					a0 = mem64[st + _EncState.off_hi_buf]
					mem8[a0 + a1] = t0
					a1 += 1
					mem64[st + _EncState.off_len] = a1

					if t1 == 1 then
						a1 = mem64[st + _EncState.off_ext_len]
						a0 = mem64[st + _EncState.off_ext_cap]
						if a1 >=u a0 then
							r0 = 0
							goto .et_done
						end
						a0 = mem64[st + _EncState.off_ext_buf]
						a3 &= 255
						mem8[a0 + a1] = a3
						a1 += 1
						mem64[st + _EncState.off_ext_len] = a1
					elseif t1 == 2 then
						a1 = mem64[st + _EncState.off_ext_len]
						a0 = mem64[st + _EncState.off_ext_cap]
						a0 -= a1
						if a0 <u 2 then
							r0 = 0
							goto .et_done
						end
						a0 = mem64[st + _EncState.off_ext_buf]
						movi @t0, 4080
						a3 -= t0
						mem16[a0 + a1] = a3
						a1 += 2
						mem64[st + _EncState.off_ext_len] = a1
					end
				end
			end

			// 6. LRU move-to-front update of st.rep[0..6]
			a0 = mem64[stack + frame.off_code]
			if a0 ~= 0 then
				if a0 == 7 then
					a0 = 6
				end
				while a0 >u 0 do
					a1 := a0
					a1 -= 1
					a1 <<= 2
					a1 += _EncState.rep
					t0 = mem32[st + a1]
					a2 := a0
					a2 <<= 2
					a2 += _EncState.rep
					mem32[st + a2] = t0
					a0 -= 1
				end
				t0 = mem64[stack + frame.moff]
				mem32[st + _EncState.rep] = t0
			end

			// 7. Advance anchor = mstart + mlen
			t0 := mstart
			t0 += mlen
			mem64[st + _EncState.anchor] = t0
			r0 = 1

			.et_done:
		end
		ret
	end

// Emits trailing literals [st.anchor .. st.src_len) as final literal-only token (ml_code = 0, off_code = 0).
// Returns 1 on success, 0 on error.
_emit_final_lits:
	do
		let st_in @ abi.arg0
		let st @ abi.s0, pos @ abi.s1, slen @ abi.s2, stats @ abi.s3, lit_len @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(rep0: u64, hbase: u64, hpos: u64, ctx_mode: u64, sub_lit: u64, cnt_only: u64), align 16
			st := st_in
			pos = mem64[st + _EncState.anchor]
			slen = mem64[st + _EncState.src_len]
			if pos >=u slen then
				r0 = 1
				goto .efl_done
			end
			lit_len := slen
			lit_len -= pos

			t0 = mem32[st + _EncState.rep]
			mem64[stack + frame.rep0] = t0
			t0 = mem64[st + _EncState.hist_base]
			mem64[stack + frame.hbase] = t0
			t0 = mem64[st + _EncState.hist_pos]
			mem64[stack + frame.hpos] = t0
			t0 = mem32[st + _EncState.ctx_mode]
			mem64[stack + frame.ctx_mode] = t0
			t0 = mem32[st + _EncState.sub_lit]
			mem64[stack + frame.sub_lit] = t0
			t0 = mem32[st + _EncState.count_only]
			mem64[stack + frame.cnt_only] = t0

			stats = mem64[st + _EncState.scratch]
			movi @t0, ENC_OFF_STATS
			stats += t0

			while pos <u slen do
				a0 = mem64[stack + frame.hbase]
				a1 = mem64[stack + frame.hpos]
				a1 += pos
				a2 = mem8[a0 + a1]
				t0 = mem64[stack + frame.ctx_mode]
				match t0
					when 0 then
						a3 = 0
					when 1 then
						a3 := pos
						a3 &= 1
					when 2 then
						a3 := pos
						a3 &= 3
					when 3 then
						a3 := pos
						a3 &= 7
					when 4 then
						if a1 >u 0 then
							t1 := a1
							t1 -= 1
							a3 = mem8[a0 + t1]
							a3 >>= 6
						else
							a3 = 0
						end
					else
						if a1 >u 0 then
							t1 := a1
							t1 -= 1
							a3 = mem8[a0 + t1]
							a3 >>= 5
						else
							a3 = 0
						end
				end

				t0 = mem64[stack + frame.sub_lit]
				if t0 ~= 0 then
					t1 = mem64[stack + frame.rep0]
					if a1 >=u t1 then
						a1 -= t1
						t0 = mem8[a0 + a1]
						a2 -= t0
						a2 &= 255
					end
				end

				t0 := a3
				t0 <<= 10
				t1 := a2
				t1 <<= 2
				t0 += t1
				movi @t1, STATS_LIT_CNT
				t0 += t1
				t1 = mem32[stats + t0]
				t1 += 1
				mem32[stats + t0] = t1

				t0 := a3
				t0 += 8
				t0 <<= 2
				movi @t1, STATS_TOTALS
				t0 += t1
				t1 = mem32[stats + t0]
				t1 += 1
				mem32[stats + t0] = t1

				t0 = mem64[stack + frame.cnt_only]
				if t0 == 0 then
					t1 = mem64[st + _EncState.lit_total]
					a0 = mem64[st + _EncState.lit_cap]
					if t1 >=u a0 then
						r0 = 0
						goto .efl_done
					end
					a0 = mem64[st + _EncState.lit_val_buf]
					mem8[a0 + t1] = a2
					a0 = mem64[st + _EncState.lit_cid_buf]
					mem8[a0 + t1] = a3
					t1 += 1
					mem64[st + _EncState.lit_total] = t1
				end
				pos += 1
			end

			// Token: (lit_code << 6) | 0 | 0
			if lit_len >=u 3 then
				a1 = 192
			else
				a1 := lit_len
				a1 <<= 6
			end

			t0 := a1
			t0 <<= 2
			movi @t1, STATS_TOK_CNT
			t0 += t1
			t1 = mem32[stats + t0]
			t1 += 1
			mem32[stats + t0] = t1
			movi @t0, STATS_TOTALS
			t1 = mem32[stats + t0]
			t1 += 1
			mem32[stats + t0] = t1

			t0 = mem64[stack + frame.cnt_only]
			if t0 == 0 then
				t1 = mem64[st + _EncState.tok_len]
				a2 = mem64[st + _EncState.tok_cap]
				if t1 >=u a2 then
					r0 = 0
					goto .efl_done
				end
				a2 = mem64[st + _EncState.tok_buf]
				mem8[a2 + t1] = a1
				t1 += 1
				mem64[st + _EncState.tok_len] = t1
			end

			if lit_len >=u 3 then
				a3 := lit_len
				a3 -= 3
				if a3 <u 254 then
					a1 := a3
				else
					movi @t0, FAST_EXTRA_U16_MAX
					if a3 <u t0 then
						a1 = 254
					else
						a1 = 255
					end
				end
				t0 := a1
				t0 <<= 2
				movi @t1, STATS_LITEX_CNT
				t0 += t1
				t1 = mem32[stats + t0]
				t1 += 1
				mem32[stats + t0] = t1
				movi @t0, STATS_TOTALS + 12
				t1 = mem32[stats + t0]
				t1 += 1
				mem32[stats + t0] = t1

				t0 = mem64[stack + frame.cnt_only]
				if t0 == 0 then
					a0 = mem64[st + _EncState.lit_ex_buf]
					a1 = mem64[st + _EncState.lit_ex_len]
					a2 = mem64[st + _EncState.tok_cap]
					invoke _write_fast_extra
					if r0 == 0 then
						goto .efl_done
					end
					mem64[st + _EncState.lit_ex_len] = r0
				end
			end

			mem64[st + _EncState.anchor] = slen
			r0 = 1

			.efl_done:
		end
		ret
	end

// Fast lazy/greedy pre-pass + 12-way (ctx_mode 0..5 x sub_lit 0..1) empirical entropy probe.
// Populates ENC_OFF_STATS price tables for Pass 1 DP. Returns 1 on success.
_prepass_and_probe:
	do
		let st_in @ abi.arg0, auto_in @ abi.arg1
		let st @ abi.s0, pos @ abi.s1, slen @ abi.s2, anchor @ abi.s3, stats @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(auto_flag: u64, head: u64, prev: u64, hbase: u64, hpos: u64, num_lits: u64, best_ml: u64, best_off: u64, best_oc: u64, best_score: u64, best_cm: u64, best_sl: u64, cur_cm: u64, cur_sl: u64, ctx_tot: u64[8]), align 16
			st := st_in
			mem64[stack + frame.auto_flag] = auto_in
			slen = mem64[st + _EncState.src_len]
			t0 = mem64[st + _EncState.hist_base]
			mem64[stack + frame.hbase] = t0
			t0 = mem64[st + _EncState.hist_pos]
			mem64[stack + frame.hpos] = t0

			t0 = mem64[st + _EncState.scratch]
			mem64[stack + frame.head] = t0
			t1 := t0
			movi @a0, ENC_OFF_PREV
			t1 += a0
			mem64[stack + frame.prev] = t1
			stats := t0
			movi @a0, ENC_OFF_STATS
			stats += a0

			// Zero stats counts & totals (STATS_TOK_CNT .. STATS_BYTES)
			movi @pos, STATS_TOK_CNT
			movi @a0, STATS_BYTES
			t0 = 0
			while pos <u a0 do
				mem64[stats + pos] = t0
				pos += 8
			end

			// Copy init_rep -> rep
			pos = 0
			while pos <u 7 do
				t0 := pos
				t0 <<= 2
				a0 := t0
				a0 += _EncState.init_rep
				t1 = mem32[st + a0]
				a0 := t0
				a0 += _EncState.rep
				mem32[st + a0] = t1
				pos += 1
			end

			a0 := st
			invoke _reset_mf

			pos = 0
			anchor = 0
			t0 = 0
			mem64[stack + frame.num_lits] = t0

			// Fast greedy pre-pass collecting literals & symbol counts
			while pos <u slen do
				t0 := slen
				t0 -= pos
				if t0 <u 3 then
					break
				end

				t1 = 0
				mem64[stack + frame.best_ml] = t1
				mem64[stack + frame.best_off] = t1
				mem64[stack + frame.best_oc] = t1

				// Check rep[0..6]
				a3 = 0
				while a3 <u 7 do
					t0 := a3
					t0 <<= 2
					t0 += _EncState.rep
					t1 = mem32[st + t0]
					a0 = mem64[stack + frame.hpos]
					a0 += pos
					if t1 >=u 1 then
						if t1 <=u a0 then
							movi @a1, MAX_WINDOW
							if t1 <=u a1 then
								a1 = mem64[stack + frame.hbase]
								a2 := a1
								a2 += a0
								a0 -= t1
								a1 += a0
								// Quick 3-byte check before calling _match_len
								mem64[stack + frame.cur_cm] = a3
								mem64[stack + frame.cur_sl] = t1
								t0 = mem8[a2]
								t1 = mem8[a1]
								if t0 == t1 then
									t0 = mem8[a2 + 1]
									t1 = mem8[a1 + 1]
									if t0 == t1 then
										t0 = mem8[a2 + 2]
										t1 = mem8[a1 + 2]
										if t0 == t1 then
											a0 := a2
											a2 := slen
											a2 -= pos
											invoke _match_len
											a3 = mem64[stack + frame.cur_cm]
											t1 = mem64[stack + frame.cur_sl]
											t0 = mem64[stack + frame.best_ml]
											if r0 >u t0 then
												mem64[stack + frame.best_ml] = r0
												mem64[stack + frame.best_off] = t1
												mem64[stack + frame.best_oc] = a3
											end
										end
									end
								end
								a3 = mem64[stack + frame.cur_cm]
							end
						end
					end
					a3 += 1
				end

				// Hash lookup & insert at pos
				a0 = mem64[stack + frame.hbase]
				a1 = mem64[stack + frame.hpos]
				a1 += pos
				t0 = mem8[a0 + a1]
				a2 := a1
				a2 += 1
				t1 = mem8[a0 + a2]
				t1 <<= 8
				t0 |= t1
				a2 += 1
				t1 = mem8[a0 + a2]
				t1 <<= 16
				t0 |= t1
				movi @t1, HASH_MULT
				t0 *= t1
				t0 >>= 17
				t0 &= HASH_MASK
				t0 <<= 2
				a2 = mem64[stack + frame.head]
				a3 = mem32[a2 + t0]
				t1 := a1
				t1 += 1
				mem32[a2 + t0] = t1
				t0 := a1
				t0 &= CHAIN_MASK
				t0 <<= 2
				a2 = mem64[stack + frame.prev]
				mem32[a2 + t0] = a3

				// Walk up to 8 chain candidates if best_ml < 32
				t0 = mem64[stack + frame.best_ml]
				if t0 <u 32 then
					t1 = 0
					while t1 <u 8 do
						if a3 == 0 then
							break
						end
						a3 -= 1
						a1 = mem64[stack + frame.hpos]
						a1 += pos
						if a3 >=u a1 then
							break
						end
						a0 := a1
						a0 -= a3
						movi @a2, MAX_WINDOW
						if a0 >u a2 then
							break
						end
						// Compare 3 bytes
						a2 = mem64[stack + frame.hbase]
						// Quick check
						mem64[stack + frame.cur_cm] = a3
						mem64[stack + frame.cur_sl] = t1
						t0 = mem8[a2 + a1]
						t1 = mem8[a2 + a3]
						if t0 == t1 then
							a1 += 1
							a3 += 1
							t0 = mem8[a2 + a1]
							t1 = mem8[a2 + a3]
							if t0 == t1 then
								a1 += 1
								a3 += 1
								t0 = mem8[a2 + a1]
								t1 = mem8[a2 + a3]
								if t0 == t1 then
									a3 = mem64[stack + frame.cur_cm]
									a1 = mem64[stack + frame.hpos]
									a1 += pos
									a0 := a2
									a0 += a1
									a1 := a2
									a1 += a3
									a2 := slen
									a2 -= pos
									invoke _match_len
									a3 = mem64[stack + frame.cur_cm]
									t0 = mem64[stack + frame.best_ml]
									if r0 >u t0 then
										a1 = mem64[stack + frame.hpos]
										a1 += pos
										a1 -= a3
										mem64[stack + frame.best_ml] = r0
										mem64[stack + frame.best_off] = a1
										a0 = 7
										mem64[stack + frame.best_oc] = a0
									end
								end
							end
						end
						a3 = mem64[stack + frame.cur_cm]
						t1 = mem64[stack + frame.cur_sl]
						// Only follow prev if offset < 65536
						a1 = mem64[stack + frame.hpos]
						a1 += pos
						a1 -= a3
						movi @a0, CHAIN_SIZE
						if a1 >=u a0 then
							break
						end
						a0 := a3
						a0 &= CHAIN_MASK
						a0 <<= 2
						a2 = mem64[stack + frame.prev]
						a3 = mem32[a2 + a0]
						t1 += 1
					end
				end

				t0 = mem64[stack + frame.best_ml]
				if t0 <u 3 then
					pos += 1
				else
					// Record literals [anchor .. pos) for probing
					a3 = mem64[stack + frame.num_lits]
					while anchor <u pos do
						a0 = mem64[stack + frame.hbase]
						a1 = mem64[stack + frame.hpos]
						a1 += anchor
						t0 = mem8[a0 + a1]
						a2 = mem64[st + _EncState.lit_val_buf]
						mem8[a2 + a3] = t0

						// sub byte using current rep[0]
						t1 = mem32[st + _EncState.rep]
						if a1 >=u t1 then
							a2 := a1
							a2 -= t1
							t1 = mem8[a0 + a2]
							t0 -= t1
							t0 &= 255
						end
						a2 = mem64[st + _EncState.lit_cid_buf]
						mem8[a2 + a3] = t0

						// pack (anchor & 7) | ((prev_byte >> 5) << 3)
						t0 := anchor
						t0 &= 7
						if a1 >u 0 then
							a2 := a1
							a2 -= 1
							t1 = mem8[a0 + a2]
							t1 >>= 5
							t1 <<= 3
							t0 |= t1
						end
						a2 = mem64[st + _EncState.lit_pack_buf]
						mem8[a2 + a3] = t0

						a3 += 1
						anchor += 1
					end
					mem64[stack + frame.num_lits] = a3

					// Count token, extras, offsets into stats
					a0 = mem64[stack + frame.best_ml]
					a1 = mem64[stack + frame.best_oc]
					// Estimate lit_code from pos - orig_anchor? We already incremented anchor,
					// so track lit_len via cur_cm? Even simpler: count tok with a1 & ml!
					// Count ml_code & off_code
					if a0 >=u 9 then
						t0 = 7
					else
						t0 := a0
						t0 -= 2
					end
					t0 <<= 3
					t0 |= a1
					t0 <<= 2
					movi @t1, STATS_TOK_CNT
					t0 += t1
					t1 = mem32[stats + t0]
					t1 += 1
					mem32[stats + t0] = t1
					movi @t0, STATS_TOTALS
					t1 = mem32[stats + t0]
					t1 += 1
					mem32[stats + t0] = t1

					if a1 == 7 then
						a2 = mem64[stack + frame.best_off]
						t0 := a2
						t0 &= 255
						t0 <<= 2
						movi @t1, STATS_OFFLO_CNT
						t0 += t1
						t1 = mem32[stats + t0]
						t1 += 1
						mem32[stats + t0] = t1
						a2 >>= 8
						if a2 <u 240 then
							t0 := a2
						else
							movi @t1, 4080
							if a2 <u t1 then
								a2 -= 240
								t0 := a2
								t0 >>= 8
								t0 += 240
							else
								t0 = 255
							end
						end
						t0 <<= 2
						movi @t1, STATS_OFFHI_CNT
						t0 += t1
						t1 = mem32[stats + t0]
						t1 += 1
						mem32[stats + t0] = t1
						movi @t0, STATS_TOTALS + 4
						t1 = mem32[stats + t0]
						t1 += 1
						mem32[stats + t0] = t1
						movi @t0, STATS_TOTALS + 8
						t1 = mem32[stats + t0]
						t1 += 1
						mem32[stats + t0] = t1
					end

					// LRU update st.rep
					if a1 ~= 0 then
						if a1 == 7 then
							a1 = 6
						end
						while a1 >u 0 do
							a2 := a1
							a2 -= 1
							a2 <<= 2
							a2 += _EncState.rep
							t0 = mem32[st + a2]
							a3 := a1
							a3 <<= 2
							a3 += _EncState.rep
							mem32[st + a3] = t0
							a1 -= 1
						end
						t0 = mem64[stack + frame.best_off]
						mem32[st + _EncState.rep] = t0
					end

					// Advance pos by best_ml
					t0 = mem64[stack + frame.best_ml]
					pos += t0
					anchor := pos
				end
			end

			// Record trailing literals [anchor .. slen)
			a3 = mem64[stack + frame.num_lits]
			while anchor <u slen do
				a0 = mem64[stack + frame.hbase]
				a1 = mem64[stack + frame.hpos]
				a1 += anchor
				t0 = mem8[a0 + a1]
				a2 = mem64[st + _EncState.lit_val_buf]
				mem8[a2 + a3] = t0
				t1 = mem32[st + _EncState.rep]
				if a1 >=u t1 then
					a2 := a1
					a2 -= t1
					t1 = mem8[a0 + a2]
					t0 -= t1
					t0 &= 255
				end
				a2 = mem64[st + _EncState.lit_cid_buf]
				mem8[a2 + a3] = t0
				t0 := anchor
				t0 &= 7
				if a1 >u 0 then
					a2 := a1
					a2 -= 1
					t1 = mem8[a0 + a2]
					t1 >>= 5
					t1 <<= 3
					t0 |= t1
				end
				a2 = mem64[st + _EncState.lit_pack_buf]
				mem8[a2 + a3] = t0
				a3 += 1
				anchor += 1
			end
			mem64[stack + frame.num_lits] = a3

			// Auto-probe 12 combinations (sub_lit 0..1 x ctx_mode 0..5)
			t0 = mem64[stack + frame.auto_flag]
			if t0 ~= 0 then
				t1 = 0
				mem64[stack + frame.best_cm] = t1
				mem64[stack + frame.best_sl] = t1
				if a3 >u 0 then
					movi @t0, 0x3FFFFFFF
					t0 <<= 16
					mem64[stack + frame.best_score] = t0

					t0 = 0
					mem64[stack + frame.cur_sl] = t0
					while t0 <u 2 do
						t1 = 0
						mem64[stack + frame.cur_cm] = t1
						while t1 <u 6 do
							a0 := t1
							invoke _ctx_count
							// r0 = num_ctx
							// Zero lit_cnt[0..num_ctx-1] and ctx_tot[0..7]
							pos = 0
							a1 := r0
							a1 <<= 10
							movi @a2, STATS_LIT_CNT
							a2 += stats
							t0 = 0
							while pos <u a1 do
								mem64[a2 + pos] = t0
								pos += 8
							end
							addr_stack @a3, frame.ctx_tot
							pos = 0
							while pos <u 64 do
								mem64[a3 + pos] = t0
								pos += 8
							end

							// Select literal source buffer (val vs cid=sub)
							t0 = mem64[stack + frame.cur_sl]
							if t0 == 0 then
								a0 = mem64[st + _EncState.lit_val_buf]
							else
								a0 = mem64[st + _EncState.lit_cid_buf]
							end
							a1 = mem64[st + _EncState.lit_pack_buf]
							anchor = mem64[stack + frame.num_lits]
							pos = 0
							while pos <u anchor do
								t0 = mem8[a1 + pos]
								t1 = mem64[stack + frame.cur_cm]
								match t1
									when 0 then
										t0 = 0
									when 1 then
										t0 &= 1
									when 2 then
										t0 &= 3
									when 3 then
										t0 &= 7
									when 4 then
										t0 >>= 4
										t0 &= 3
									else
										t0 >>= 3
										t0 &= 7
								end
								// Increment ctx_tot[t0]
								t1 := t0
								t1 <<= 3
								a3 = mem64[stack + frame.ctx_tot]
								// Use addr_stack for indexed ctx_tot
								addr_stack @a3, frame.ctx_tot
								t1 += a3
								a3 = mem64[t1]
								a3 += 1
								mem64[t1] = a3

								// Increment lit_cnt[t0][sym]
								t0 <<= 10
								t1 = mem8[a0 + pos]
								t1 <<= 2
								t0 += t1
								t1 = mem32[a2 + t0]
								t1 += 1
								mem32[a2 + t0] = t1
								pos += 1
							end

							// Compute Q6 score across num_ctx contexts
							a0 = mem64[stack + frame.cur_cm]
							invoke _ctx_count
							anchor := r0
							// Total score in slen temporarily? No, save slen! Better: use best_ml as score accumulator!
							t0 = 0
							mem64[stack + frame.best_ml] = t0
							pos = 0
							while pos <u anchor do
								addr_stack @a3, frame.ctx_tot
								t0 := pos
								t0 <<= 3
								a0 = mem64[a3 + t0]
								if a0 == 0 then
									t0 = mem64[stack + frame.best_ml]
									t0 += 128
									mem64[stack + frame.best_ml] = t0
								else
									invoke _log2_q6
									// r0 = log2_q6(tot[pos]); store in best_off
									mem64[stack + frame.best_off] = r0
									t0 = mem64[stack + frame.best_ml]
									t0 += 1280
									mem64[stack + frame.best_ml] = t0
									// Sum over 256 symbols
									a1 = 0
									while a1 <u 256 do
										t0 := pos
										t0 <<= 10
										t1 := a1
										t1 <<= 2
										t0 += t1
										movi @t1, STATS_LIT_CNT
										t0 += t1
										a0 = mem32[stats + t0]
										if a0 ~= 0 then
											mem64[stack + frame.best_oc] = a1
											mem64[stack + frame.head] = a0
											invoke _log2_q6
											t0 := r0
											a1 = mem64[stack + frame.best_oc]
											a0 = mem64[stack + frame.head]
											t1 = mem64[stack + frame.best_off]
											if t1 >u t0 then
												t1 -= t0
											else
												t1 = 1
											end
											a0 *= t1
											t0 = mem64[stack + frame.best_ml]
											t0 += a0
											mem64[stack + frame.best_ml] = t0
										end
										a1 += 1
									end
								end
								pos += 1
							end

							t0 = mem64[stack + frame.best_ml]
							t1 = mem64[stack + frame.best_score]
							if t0 <u t1 then
								mem64[stack + frame.best_score] = t0
								t0 = mem64[stack + frame.cur_cm]
								mem64[stack + frame.best_cm] = t0
								t0 = mem64[stack + frame.cur_sl]
								mem64[stack + frame.best_sl] = t0
							end

							t1 = mem64[stack + frame.cur_cm]
							t1 += 1
							mem64[stack + frame.cur_cm] = t1
						end
						t0 = mem64[stack + frame.cur_sl]
						t0 += 1
						mem64[stack + frame.cur_sl] = t0
					end
				end

				t0 = mem64[stack + frame.best_cm]
				mem32[st + _EncState.ctx_mode] = t0
				a0 := t0
				invoke _ctx_count
				mem32[st + _EncState.num_ctx] = r0
				t0 = mem64[stack + frame.best_sl]
				mem32[st + _EncState.sub_lit] = t0
			end

			// Populate final literal histogram for chosen (ctx_mode, sub_lit)
			anchor = mem32[st + _EncState.num_ctx]
			pos = 0
			a1 := anchor
			a1 <<= 10
			movi @a2, STATS_LIT_CNT
			a2 += stats
			t0 = 0
			while pos <u a1 do
				mem64[a2 + pos] = t0
				pos += 8
			end
			pos = 0
			movi @a3, STATS_TOTALS + 32
			while pos <u 32 do
				mem64[stats + a3] = t0
				a3 += 8
				pos += 8
			end

			t0 = mem32[st + _EncState.sub_lit]
			if t0 == 0 then
				a0 = mem64[st + _EncState.lit_val_buf]
			else
				a0 = mem64[st + _EncState.lit_cid_buf]
			end
			a1 = mem64[st + _EncState.lit_pack_buf]
			slen = mem64[stack + frame.num_lits]
			pos = 0
			while pos <u slen do
				t0 = mem8[a1 + pos]
				t1 = mem32[st + _EncState.ctx_mode]
				match t1
					when 0 then
						t0 = 0
					when 1 then
						t0 &= 1
					when 2 then
						t0 &= 3
					when 3 then
						t0 &= 7
					when 4 then
						t0 >>= 4
						t0 &= 3
					else
						t0 >>= 3
						t0 &= 7
				end
				t1 := t0
				t1 += 8
				t1 <<= 2
				movi @a3, STATS_TOTALS
				t1 += a3
				a3 = mem32[stats + t1]
				a3 += 1
				mem32[stats + t1] = a3

				t0 <<= 10
				t1 = mem8[a0 + pos]
				t1 <<= 2
				t0 += t1
				t1 = mem32[a2 + t0]
				t1 += 1
				mem32[a2 + t0] = t1
				pos += 1
			end

			// Build initial Q10.6 price tables for Pass 1 DP
			a0 := stats
			movi @t0, STATS_TOK_CNT
			a0 += t0
			a1 := stats
			movi @t0, STATS_TOK_COST
			a1 += t0
			movi @t0, STATS_TOTALS
			a2 = mem32[stats + t0]
			invoke _build_prices

			a0 := stats
			movi @t0, STATS_OFFLO_CNT
			a0 += t0
			a1 := stats
			movi @t0, STATS_OFFLO_COST
			a1 += t0
			movi @t0, STATS_TOTALS + 4
			a2 = mem32[stats + t0]
			invoke _build_prices

			a0 := stats
			movi @t0, STATS_OFFHI_CNT
			a0 += t0
			a1 := stats
			movi @t0, STATS_OFFHI_COST
			a1 += t0
			movi @t0, STATS_TOTALS + 8
			a2 = mem32[stats + t0]
			invoke _build_prices

			a0 := stats
			movi @t0, STATS_LITEX_CNT
			a0 += t0
			a1 := stats
			movi @t0, STATS_LITEX_COST
			a1 += t0
			movi @t0, STATS_TOTALS + 12
			a2 = mem32[stats + t0]
			invoke _build_prices

			a0 := stats
			movi @t0, STATS_MLEX_CNT
			a0 += t0
			a1 := stats
			movi @t0, STATS_MLEX_COST
			a1 += t0
			movi @t0, STATS_TOTALS + 16
			a2 = mem32[stats + t0]
			invoke _build_prices

			pos = 0
			while pos <u anchor do
				a0 := pos
				a0 <<= 10
				movi @t0, STATS_LIT_CNT
				a0 += t0
				a0 += stats

				a1 := pos
				a1 <<= 9
				movi @t0, STATS_LIT_COST
				a1 += t0
				a1 += stats

				t0 := pos
				t0 += 8
				t0 <<= 2
				movi @t1, STATS_TOTALS
				t0 += t1
				a2 = mem32[stats + t0]
				invoke _build_prices
				pos += 1
			end

			r0 = 1
		end
		ret
	end

// Relaxes DP transition from node[i] to node[i + mlen] with packed = (moff << 8) | off_code.
_dp_relax_match:
	do
		let st_in @ abi.arg0, i_in @ abi.arg1, ml_in @ abi.arg2, pack_in @ abi.arg3
		let ni @ abi.s0, nd @ abi.s1, stats @ abi.s2, cost @ abi.s3, moff @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(i_pos: u64, mlen: u64, off_code: u64), align 16
			mem64[stack + frame.i_pos] = i_in
			mem64[stack + frame.mlen] = ml_in
			t0 := pack_in
			t0 &= 7
			mem64[stack + frame.off_code] = t0
			moff := pack_in
			moff >>= 8

			a0 = mem64[st_in + _EncState.scratch]
			stats := a0
			movi @t0, ENC_OFF_STATS
			stats += t0
			movi @t0, ENC_OFF_DP
			a0 += t0

			// ni = dp + i * 48
			t0 := i_in
			t0 <<= 5
			t1 := i_in
			t1 <<= 4
			t0 += t1
			ni := a0
			ni += t0

			// nd = dp + (i + mlen) * 48
			a1 := i_in
			a1 += ml_in
			t0 := a1
			t0 <<= 5
			t1 := a1
			t1 <<= 4
			t0 += t1
			nd := a0
			nd += t0

			cost = mem32[ni + _DpNode.cost]
			a0 = mem16[ni + _DpNode.lit_run]

			// Token cost
			if a0 >=u 3 then
				t0 = 3
			else
				t0 := a0
			end
			t0 <<= 6
			if ml_in >=u 9 then
				t1 = 7
			else
				t1 := ml_in
				t1 -= 2
			end
			t1 <<= 3
			t0 |= t1
			t1 = mem64[stack + frame.off_code]
			t0 |= t1
			t0 <<= 1
			t1 = mem16[stats + t0]
			cost += t1

			// lit_extra cost
			if a0 >=u 3 then
				a0 -= 3
				if a0 <u 254 then
					t0 := a0
					t1 = 0
				else
					movi @t1, FAST_EXTRA_U16_MAX
					if a0 <u t1 then
						t0 = 254
						t1 = 1024
					else
						t0 = 255
						t1 = 2048
					end
				end
				t0 <<= 1
				movi @a1, STATS_LITEX_COST
				t0 += a1
				a1 = mem16[stats + t0]
				cost += a1
				cost += t1
			end

			// ml_extra cost
			if ml_in >=u 9 then
				a0 := ml_in
				a0 -= 9
				if a0 <u 254 then
					t0 := a0
					t1 = 0
				else
					movi @t1, FAST_EXTRA_U16_MAX
					if a0 <u t1 then
						t0 = 254
						t1 = 1024
					else
						t0 = 255
						t1 = 2048
					end
				end
				t0 <<= 1
				movi @a1, STATS_MLEX_COST
				t0 += a1
				a1 = mem16[stats + t0]
				cost += a1
				cost += t1
			end

			// Explicit offset cost
			a0 = mem64[stack + frame.off_code]
			if a0 == 7 then
				t0 := moff
				t0 &= 255
				t0 <<= 1
				movi @a1, STATS_OFFLO_COST
				t0 += a1
				a1 = mem16[stats + t0]
				cost += a1

				a0 := moff
				a0 >>= 8
				if a0 <u 240 then
					t0 := a0
					t1 = 0
				else
					movi @t1, 4080
					if a0 <u t1 then
						a0 -= 240
						t0 := a0
						t0 >>= 8
						t0 += 240
						t1 = 512
					else
						t0 = 255
						t1 = 1024
					end
				end
				t0 <<= 1
				movi @a1, STATS_OFFHI_COST
				t0 += a1
				a1 = mem16[stats + t0]
				cost += a1
				cost += t1
			end

			// Relax nd if strictly cheaper
			t0 = mem32[nd + _DpNode.cost]
			if cost <u t0 then
				mem32[nd + _DpNode.cost] = cost
				t0 = mem64[stack + frame.i_pos]
				mem32[nd + _DpNode.prev_pos] = t0
				t0 = mem64[stack + frame.mlen]
				mem32[nd + _DpNode.match_len] = t0
				mem32[nd + _DpNode.match_off] = moff
				t0 = 0
				mem16[nd + _DpNode.lit_run] = t0
				t0 = mem64[stack + frame.off_code]
				mem8[nd + _DpNode.off_code] = t0

				// Copy ni.rep[0..6] -> nd.rep[0..6] with LRU promotion
				if t0 == 0 then
					a1 = mem64[ni + _DpNode.rep]
					mem64[nd + _DpNode.rep] = a1
					a1 = mem64[ni + _DpNode.rep + 8]
					mem64[nd + _DpNode.rep + 8] = a1
					a1 = mem64[ni + _DpNode.rep + 16]
					mem64[nd + _DpNode.rep + 16] = a1
					a1 = mem32[ni + _DpNode.rep + 24]
					mem32[nd + _DpNode.rep + 24] = a1
				else
					if t0 == 7 then
						t0 = 6
					end
					// nd.rep[0] = moff
					mem32[nd + _DpNode.rep] = moff
					// nd.rep[1..t0] = ni.rep[0..t0-1]
					a0 = 1
					while a0 <=u t0 do
						a1 := a0
						a1 -= 1
						a1 <<= 2
						a1 += _DpNode.rep
						a2 = mem32[ni + a1]
						a1 := a0
						a1 <<= 2
						a1 += _DpNode.rep
						mem32[nd + a1] = a2
						a0 += 1
					end
					// nd.rep[t0+1..6] = ni.rep[t0+1..6]
					a0 := t0
					a0 += 1
					while a0 <u 7 do
						a1 := a0
						a1 <<= 2
						a1 += _DpNode.rep
						a2 = mem32[ni + a1]
						mem32[nd + a1] = a2
						a0 += 1
					end
				end
			end
		end
		ret
	end

// Horizon-chunked Forward Arrival DP over [cstart .. cstart + clen), clen <= 4095.
// Backtracks optimal path into dp_path and emits/counts matches via _emit_token.
// Returns 1 on success, 0 on error.
_dp_chunk:
	do
		let st_in @ abi.arg0, cstart_in @ abi.arg1, clen_in @ abi.arg2, depth_in @ abi.arg3
		let st @ abi.s0, dp @ abi.s1, pos @ abi.s2, clen @ abi.s3, cstart @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(max_depth: u64, head: u64, prev: u64, stats: u64, hbase: u64, hpos: u64, cand: u64, step: u64, best_ml: u64, k_rep: u64, cur_off: u64, cur_ml: u64, cur_ptr: u64, cur3: u64, cur_end4: u64, max_ml: u64), align 16
			st := st_in
			cstart := cstart_in
			clen := clen_in
			mem64[stack + frame.max_depth] = depth_in

			a0 = mem64[st + _EncState.scratch]
			mem64[stack + frame.head] = a0
			t0 := a0
			movi @t1, ENC_OFF_PREV
			t0 += t1
			mem64[stack + frame.prev] = t0
			dp := a0
			movi @t1, ENC_OFF_DP
			dp += t1
			t0 := a0
			movi @t1, ENC_OFF_STATS
			t0 += t1
			mem64[stack + frame.stats] = t0

			t0 = mem64[st + _EncState.hist_base]
			mem64[stack + frame.hbase] = t0
			t0 = mem64[st + _EncState.hist_pos]
			mem64[stack + frame.hpos] = t0

			// Initialize node[0..clen].cost = DP_INF_COST
			pos = 0
			movi @t0, DP_INF_COST
			while pos <=u clen do
				t1 := pos
				t1 <<= 5
				a0 := pos
				a0 <<= 4
				t1 += a0
				mem32[dp + t1] = t0
				pos += 1
			end

			// Initialize node[0] from st.rep & current pending literal run
			t0 = 0
			mem32[dp + _DpNode.cost] = t0
			mem32[dp + _DpNode.prev_pos] = t0
			mem32[dp + _DpNode.match_len] = t0
			mem32[dp + _DpNode.match_off] = t0
			t0 := cstart
			t1 = mem64[st + _EncState.anchor]
			t0 -= t1
			movi @t1, 65535
			if t0 >u t1 then
				t0 := t1
			end
			mem16[dp + _DpNode.lit_run] = t0
			t0 = 0
			mem8[dp + _DpNode.off_code] = t0
			t1 = mem64[st + _EncState.rep]
			mem64[dp + _DpNode.rep] = t1
			t1 = mem64[st + _EncState.rep + 8]
			mem64[dp + _DpNode.rep + 8] = t1
			t1 = mem64[st + _EncState.rep + 16]
			mem64[dp + _DpNode.rep + 16] = t1
			t1 = mem32[st + _EncState.rep + 24]
			mem32[dp + _DpNode.rep + 24] = t1

			// Forward DP pass: pos = 0 .. clen - 1
			pos = 0
			while pos <u clen do
				// ni = dp + pos * 48
				t0 := pos
				t0 <<= 5
				t1 := pos
				t1 <<= 4
				t0 += t1
				a0 := dp
				a0 += t0

				t1 = mem32[a0 + _DpNode.cost]
				movi @a1, DP_INF_COST
				if t1 <u a1 then
					// 1. Literal transition: pos -> pos + 1
					a1 = mem64[stack + frame.hbase]
					a2 = mem64[stack + frame.hpos]
					a2 += cstart
					a2 += pos
					a3 = mem8[a1 + a2]

					// Compute ctx into t0
					t0 = mem32[st + _EncState.ctx_mode]
					match t0
						when 0 then
							t0 = 0
						when 1 then
							t0 := cstart
							t0 += pos
							t0 &= 1
						when 2 then
							t0 := cstart
							t0 += pos
							t0 &= 3
						when 3 then
							t0 := cstart
							t0 += pos
							t0 &= 7
						when 4 then
							if a2 >u 0 then
								t1 := a2
								t1 -= 1
								t0 = mem8[a1 + t1]
								t0 >>= 6
							else
								t0 = 0
							end
						else
							if a2 >u 0 then
								t1 := a2
								t1 -= 1
								t0 = mem8[a1 + t1]
								t0 >>= 5
							else
								t0 = 0
							end
					end

					// Optional SUB_LITERAL using node[pos].rep[0]
					t1 = mem32[st + _EncState.sub_lit]
					if t1 ~= 0 then
						t1 = mem32[a0 + _DpNode.rep]
						if a2 >=u t1 then
							a2 -= t1
							t1 = mem8[a1 + a2]
							a3 -= t1
							a3 &= 255
						end
					end

					// lit_cost = stats.lit_cost[ctx][a3]
					t0 <<= 9
					t1 := a3
					t1 <<= 1
					t0 += t1
					movi @t1, STATS_LIT_COST
					t0 += t1
					a1 = mem64[stack + frame.stats]
					t0 = mem16[a1 + t0]
					t1 = mem32[a0 + _DpNode.cost]
					t1 += t0

					// Relax node[pos + 1]
					a2 := a0
					a2 += DP_NODE_SIZE
					t0 = mem32[a2 + _DpNode.cost]
					if t1 <u t0 then
						mem32[a2 + _DpNode.cost] = t1
						mem32[a2 + _DpNode.prev_pos] = pos
						t0 = 0
						mem32[a2 + _DpNode.match_len] = t0
						mem32[a2 + _DpNode.match_off] = t0
						mem8[a2 + _DpNode.off_code] = t0
						t0 = mem16[a0 + _DpNode.lit_run]
						movi @t1, 65535
						if t0 <u t1 then
							t0 += 1
						end
						mem16[a2 + _DpNode.lit_run] = t0
						t1 = mem64[a0 + _DpNode.rep]
						mem64[a2 + _DpNode.rep] = t1
						t1 = mem64[a0 + _DpNode.rep + 8]
						mem64[a2 + _DpNode.rep + 8] = t1
						t1 = mem64[a0 + _DpNode.rep + 16]
						mem64[a2 + _DpNode.rep + 16] = t1
						t1 = mem32[a0 + _DpNode.rep + 24]
						mem32[a2 + _DpNode.rep + 24] = t1
					end
				end

				// Hash insert for abs_pos = hpos + cstart + pos (if >= 3 bytes remain in quantum)
				a2 = mem64[st + _EncState.src_len]
				a3 := cstart
				a3 += pos
				a2 -= a3
				if a2 >=u 3 then
					a0 = mem64[stack + frame.hbase]
					a1 = mem64[stack + frame.hpos]
					a1 += a3
					t1 := a0
					t1 += a1
					mem64[stack + frame.cur_ptr] = t1
					if a2 >=u 4 then
						t0 = mem32[t1]
						t0 &= 0xFFFFFF
					else
						t0 = mem16[t1]
						a2 = mem8[t1 + 2]
						a2 <<= 16
						t0 |= a2
					end
					mem64[stack + frame.cur3] = t0
					movi @t1, HASH_MULT
					t0 *= t1
					t0 >>= 17
					t0 &= HASH_MASK
					t0 <<= 2
					a2 = mem64[stack + frame.head]
					a3 = mem32[a2 + t0]
					mem64[stack + frame.cand] = a3
					t1 := a1
					t1 += 1
					mem32[a2 + t0] = t1
					t0 := a1
					t0 &= CHAIN_MASK
					t0 <<= 2
					a2 = mem64[stack + frame.prev]
					mem32[a2 + t0] = a3
				else
					t0 = 0
					mem64[stack + frame.cand] = t0
				end

				// Only search matches if node[pos] is reachable and >= 3 bytes remain in chunk
				t0 := pos
				t0 <<= 5
				t1 := pos
				t1 <<= 4
				t0 += t1
				a0 := dp
				a0 += t0
				t1 = mem32[a0 + _DpNode.cost]
				movi @a1, DP_INF_COST
				a2 := clen
				a2 -= pos
				mem64[stack + frame.max_ml] = a2
				if t1 <u a1 then
					if a2 >=u 3 then
						// 2. Repeat-offset matches (k = 0..6), pre-filtered with 1-load cur3
						t0 = 0
						mem64[stack + frame.k_rep] = t0
						while t0 <u 7 do
							a0 := pos
							a0 <<= 5
							a1 := pos
							a1 <<= 4
							a0 += a1
							a0 += dp
							a1 := t0
							a1 <<= 2
							a1 += _DpNode.rep
							a3 = mem32[a0 + a1]
							a1 = mem64[stack + frame.hpos]
							a1 += cstart
							a1 += pos
							if a3 >=u 1 then
								if a3 <=u a1 then
									movi @a2, MAX_WINDOW
									if a3 <=u a2 then
										a0 = mem64[stack + frame.hbase]
										a1 -= a3
										a0 += a1
										a2 = mem64[stack + frame.max_ml]
										if a2 >=u 4 then
											t0 = mem32[a0]
											t0 &= 0xFFFFFF
										else
											t0 = mem16[a0]
											t1 = mem8[a0 + 2]
											t1 <<= 16
											t0 |= t1
										end
										t1 = mem64[stack + frame.cur3]
										if t0 == t1 then
											mem64[stack + frame.cur_off] = a3
											a1 := a0
											a0 = mem64[stack + frame.cur_ptr]
											invoke _match_len
											mem64[stack + frame.cur_ml] = r0
											// Relax full length ml
											a2 := r0
											a0 := st
											a1 := pos
											a3 = mem64[stack + frame.cur_off]
											a3 <<= 8
											t0 = mem64[stack + frame.k_rep]
											a3 |= t0
											invoke _dp_relax_match
											// Also relax ml = 3 if cur_ml > 3 for parse flexibility
											t1 = mem64[stack + frame.cur_ml]
											if t1 >u 3 then
												a0 := st
												a1 := pos
												a2 = 3
												a3 = mem64[stack + frame.cur_off]
												a3 <<= 8
												t0 = mem64[stack + frame.k_rep]
												a3 |= t0
												invoke _dp_relax_match
											end
										end
									end
								end
							end
							t0 = mem64[stack + frame.k_rep]
							t0 += 1
							mem64[stack + frame.k_rep] = t0
						end

						// 3. Hash-chain explicit matches with 4-byte end + 3-byte start pre-filter
						t0 = 2
						mem64[stack + frame.best_ml] = t0
						t0 = 0
						mem64[stack + frame.step] = t0
						t1 = mem64[stack + frame.max_depth]
						while t0 <u t1 do
							a3 = mem64[stack + frame.cand]
							if a3 == 0 then
								break
							end
							a3 -= 1
							a1 = mem64[stack + frame.hpos]
							a1 += cstart
							a1 += pos
							if a3 >=u a1 then
								break
							end
							a0 := a1
							a0 -= a3
							movi @a2, MAX_WINDOW
							if a0 >u a2 then
								break
							end
							mem64[stack + frame.cur_off] = a0
							mem64[stack + frame.k_rep] = a3

							a2 = mem64[stack + frame.hbase]
							a2 += a3

							// CRITICAL 3-5x PRE-FILTER: reject >99.9% of non-improving candidates in 1 load!
							t0 = mem64[stack + frame.best_ml]
							if t0 >=u 3 then
								t0 -= 3
								t1 = mem32[a2 + t0]
								a0 = mem64[stack + frame.cur_end4]
								if t1 ~= a0 then
									goto .ch_dp_next_cand
								end
							end

							a0 = mem64[stack + frame.max_ml]
							if a0 >=u 4 then
								t0 = mem32[a2]
								t0 &= 0xFFFFFF
							else
								t0 = mem16[a2]
								t1 = mem8[a2 + 2]
								t1 <<= 16
								t0 |= t1
							end
							t1 = mem64[stack + frame.cur3]
							if t0 ~= t1 then
								goto .ch_dp_next_cand
							end

							a1 := a2
							a0 = mem64[stack + frame.cur_ptr]
							a2 = mem64[stack + frame.max_ml]
							invoke _match_len
							t0 = mem64[stack + frame.best_ml]
							if r0 >u t0 then
								mem64[stack + frame.cur_ml] = r0
								mem64[stack + frame.best_ml] = r0
								a2 := r0
								a0 := st
								a1 := pos
								a3 = mem64[stack + frame.cur_off]
								a3 <<= 8
								a3 |= 7
								invoke _dp_relax_match
								t0 = mem64[stack + frame.cur_ml]
								if t0 >=u 256 then
									break
								end
								a0 = mem64[stack + frame.max_ml]
								if t0 >=u a0 then
									break
								end
								a1 = mem64[stack + frame.cur_ptr]
								t0 -= 3
								t1 = mem32[a1 + t0]
								mem64[stack + frame.cur_end4] = t1
							end

							.ch_dp_next_cand:
							// Advance chain if offset < 65536
							a3 = mem64[stack + frame.k_rep]
							a0 = mem64[stack + frame.cur_off]
							movi @a1, CHAIN_SIZE
							if a0 >=u a1 then
								break
							end
							a0 := a3
							a0 &= CHAIN_MASK
							a0 <<= 2
							a2 = mem64[stack + frame.prev]
							a3 = mem32[a2 + a0]
							mem64[stack + frame.cand] = a3

							t0 = mem64[stack + frame.step]
							t0 += 1
							mem64[stack + frame.step] = t0
							t1 = mem64[stack + frame.max_depth]
						end
					end
				end

				pos += 1
			end

			// Backward trace from node[clen] -> node[0] into ENC_OFF_PATH
			a0 = mem64[st + _EncState.scratch]
			movi @t0, ENC_OFF_PATH
			a0 += t0
			pos := clen
			a1 = 0
			while pos >u 0 do
				t0 := pos
				t0 <<= 5
				t1 := pos
				t1 <<= 4
				t0 += t1
				a2 := dp
				a2 += t0
				a3 = mem32[a2 + _DpNode.match_len]
				t0 = mem32[a2 + _DpNode.prev_pos]
				if a3 >=u 3 then
					t1 := a1
					t1 <<= 4
					t1 += a0
					// mstart = cstart + prev_pos
					mem32[t1 + _PathStep.mlen] = a3
					a3 = mem32[a2 + _DpNode.match_off]
					mem32[t1 + _PathStep.moff] = a3
					a3 = mem8[a2 + _DpNode.off_code]
					mem32[t1 + _PathStep.off_code] = a3
					a3 := cstart
					a3 += t0
					mem32[t1 + _PathStep.mstart] = a3
					a1 += 1
				end
				pos := t0
			end

			// Replay path forward (from a1 - 1 down to 0)
			pos := a1
			while pos >u 0 do
				pos -= 1
				a0 = mem64[st + _EncState.scratch]
				movi @t0, ENC_OFF_PATH
				a0 += t0
				t1 := pos
				t1 <<= 4
				a0 += t1
				t0 = mem32[a0 + _PathStep.off_code]
				mem32[st + _EncState.cur_off_code] = t0
				t0 = mem32[a0 + _PathStep.moff]
				mem32[st + _EncState.cur_moff] = t0
				a1 = mem32[a0 + _PathStep.mstart]
				a2 = mem32[a0 + _PathStep.mlen]
				a0 := st
				invoke _emit_token
				if r0 == 0 then
					goto .dpc_done
				end
			end

			r0 = 1
			.dpc_done:
		end
		ret
	end

// Runs one full Horizon-DP pass across the quantum (chunk_size = 4095).
// count_only = 1 (Pass 1 stats collection) or 0 (final emission).
_run_dp_pass:
	do
		let st_in @ abi.arg0, depth_in @ abi.arg1, cnt_only_in @ abi.arg2
		let st @ abi.s0, cstart @ abi.s1, slen @ abi.s2, depth @ abi.s3, stats @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
			st := st_in
			depth := depth_in
			mem32[st + _EncState.count_only] = cnt_only_in
			slen = mem64[st + _EncState.src_len]

			// Reset sub-stream lengths & anchor & rep
			t0 = 0
			mem64[st + _EncState.tok_len] = t0
			mem64[st + _EncState.lit_total] = t0
			mem64[st + _EncState.off_len] = t0
			mem64[st + _EncState.off_ext_len] = t0
			mem64[st + _EncState.lit_ex_len] = t0
			mem64[st + _EncState.ml_ex_len] = t0
			mem64[st + _EncState.anchor] = t0

			cstart = 0
			while cstart <u 7 do
				t0 := cstart
				t0 <<= 2
				a0 := t0
				a0 += _EncState.init_rep
				t1 = mem32[st + a0]
				a0 := t0
				a0 += _EncState.rep
				mem32[st + a0] = t1
				cstart += 1
			end

			// Zero stats counts & totals
			stats = mem64[st + _EncState.scratch]
			movi @t0, ENC_OFF_STATS
			stats += t0
			movi @cstart, STATS_TOK_CNT
			movi @a0, STATS_BYTES
			t0 = 0
			while cstart <u a0 do
				mem64[stats + cstart] = t0
				cstart += 8
			end

			a0 := st
			invoke _reset_mf

			cstart = 0
			while cstart <u slen do
				a2 := slen
				a2 -= cstart
				movi @t0, 4095
				if a2 >u t0 then
					a2 := t0
				end
				a0 := st
				a1 := cstart
				a3 := depth
				invoke _dp_chunk
				if r0 == 0 then
					goto .rdp_done
				end
				movi @t0, 4095
				cstart += t0
			end

			a0 := st
			invoke _emit_final_lits

			.rdp_done:
		end
		ret
	end

// Scatters literals into num_ctx contiguous buffers and entropy-encodes all sub-streams
// in exact §4.4 wire order into st.dst[0..st.dst_cap). Returns (comp_len, ok).
_flush_streams:
	do
		let st_in @ abi.arg0
		let st @ abi.s0, op @ abi.s1, dcap @ abi.s2, dst @ abi.s3, idx @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(ep: u64[7], ctx_cnt: u64[8], ctx_off: u64[8], ctx_cur: u64[8], num_ctx: u64), align 16
			st := st_in
			dst = mem64[st + _EncState.dst]
			dcap = mem64[st + _EncState.dst_cap]
			op = 0
			t0 = mem32[st + _EncState.num_ctx]
			mem64[stack + frame.num_ctx] = t0

			// 1. tokens
			addr_stack @a0, frame.ep
			t0 = mem64[st + _EncState.tok_buf]
			mem64[a0 + ent.EntropyEncParams.src] = t0
			t0 = mem64[st + _EncState.tok_len]
			mem64[a0 + ent.EntropyEncParams.src_len] = t0
			t0 := dst
			t0 += op
			mem64[a0 + ent.EntropyEncParams.dst] = t0
			t0 := dcap
			t0 -= op
			mem64[a0 + ent.EntropyEncParams.dst_cap] = t0
			t0 = mem64[st + _EncState.ent_scr]
			mem64[a0 + ent.EntropyEncParams.scratch] = t0
			t0 = mem64[st + _EncState.ent_scr_len]
			mem64[a0 + ent.EntropyEncParams.scratch_len] = t0
			t0 = ENT_MODES_ALL
			mem32[a0 + ent.EntropyEncParams.allowed_modes] = t0
			invoke ent.encode_best
			if r1 == 0 then
				goto .fs_fail
			end
			op += r0

			// 2. Scatter literals into lit_pack_buf by context id 0..num_ctx-1
			addr_stack @a0, frame.ctx_cnt
			idx = 0
			t0 = 0
			while idx <u 64 do
				mem64[a0 + idx] = t0
				idx += 8
			end

			a1 = mem64[st + _EncState.lit_cid_buf]
			a2 = mem64[st + _EncState.lit_total]
			idx = 0
			while idx <u a2 do
				t0 = mem8[a1 + idx]
				t0 <<= 3
				t1 = mem64[a0 + t0]
				t1 += 1
				mem64[a0 + t0] = t1
				idx += 1
			end

			// Prefix sums -> ctx_off & ctx_cur
			addr_stack @a1, frame.ctx_off
			addr_stack @a2, frame.ctx_cur
			a3 = mem64[stack + frame.num_ctx]
			idx = 0
			t0 = 0
			while idx <u a3 do
				t1 := idx
				t1 <<= 3
				mem64[a1 + t1] = t0
				mem64[a2 + t1] = t0
				t1 = mem64[a0 + t1]
				t0 += t1
				idx += 1
			end

			// Scatter lit_val_buf -> lit_pack_buf
			a0 = mem64[st + _EncState.lit_val_buf]
			a1 = mem64[st + _EncState.lit_cid_buf]
			a3 = mem64[st + _EncState.lit_pack_buf]
			idx = 0
			t0 = mem64[st + _EncState.lit_total]
			while idx <u t0 do
				t0 = mem8[a1 + idx]
				t0 <<= 3
				t1 = mem64[a2 + t0]
				t1 += 1
				mem64[a2 + t0] = t1
				t1 -= 1
				t0 = mem8[a0 + idx]
				mem8[a3 + t1] = t0
				idx += 1
				t0 = mem64[st + _EncState.lit_total]
			end

			// Encode literals[0 .. num_ctx - 1]
			idx = 0
			t0 = mem64[stack + frame.num_ctx]
			while idx <u t0 do
				addr_stack @a0, frame.ep
				addr_stack @a1, frame.ctx_off
				addr_stack @a2, frame.ctx_cnt
				t0 := idx
				t0 <<= 3
				t1 = mem64[a1 + t0]
				a3 = mem64[st + _EncState.lit_pack_buf]
				a3 += t1
				mem64[a0 + ent.EntropyEncParams.src] = a3
				t1 = mem64[a2 + t0]
				mem64[a0 + ent.EntropyEncParams.src_len] = t1
				t0 := dst
				t0 += op
				mem64[a0 + ent.EntropyEncParams.dst] = t0
				t0 := dcap
				t0 -= op
				mem64[a0 + ent.EntropyEncParams.dst_cap] = t0
				t0 = mem64[st + _EncState.ent_scr]
				mem64[a0 + ent.EntropyEncParams.scratch] = t0
				t0 = mem64[st + _EncState.ent_scr_len]
				mem64[a0 + ent.EntropyEncParams.scratch_len] = t0
				t0 = ENT_MODES_ALL
				mem32[a0 + ent.EntropyEncParams.allowed_modes] = t0
				invoke ent.encode_best
				if r1 == 0 then
					goto .fs_fail
				end
				op += r0
				idx += 1
				t0 = mem64[stack + frame.num_ctx]
			end

			// 3. offsets_lo
			addr_stack @a0, frame.ep
			t0 = mem64[st + _EncState.off_lo_buf]
			mem64[a0 + ent.EntropyEncParams.src] = t0
			t0 = mem64[st + _EncState.off_len]
			mem64[a0 + ent.EntropyEncParams.src_len] = t0
			t0 := dst
			t0 += op
			mem64[a0 + ent.EntropyEncParams.dst] = t0
			t0 := dcap
			t0 -= op
			mem64[a0 + ent.EntropyEncParams.dst_cap] = t0
			t0 = mem64[st + _EncState.ent_scr]
			mem64[a0 + ent.EntropyEncParams.scratch] = t0
			t0 = mem64[st + _EncState.ent_scr_len]
			mem64[a0 + ent.EntropyEncParams.scratch_len] = t0
			t0 = ENT_MODES_ALL
			mem32[a0 + ent.EntropyEncParams.allowed_modes] = t0
			invoke ent.encode_best
			if r1 == 0 then
				goto .fs_fail
			end
			op += r0

			// 4. offsets_hi
			addr_stack @a0, frame.ep
			t0 = mem64[st + _EncState.off_hi_buf]
			mem64[a0 + ent.EntropyEncParams.src] = t0
			t0 = mem64[st + _EncState.off_len]
			mem64[a0 + ent.EntropyEncParams.src_len] = t0
			t0 := dst
			t0 += op
			mem64[a0 + ent.EntropyEncParams.dst] = t0
			t0 := dcap
			t0 -= op
			mem64[a0 + ent.EntropyEncParams.dst_cap] = t0
			t0 = mem64[st + _EncState.ent_scr]
			mem64[a0 + ent.EntropyEncParams.scratch] = t0
			t0 = mem64[st + _EncState.ent_scr_len]
			mem64[a0 + ent.EntropyEncParams.scratch_len] = t0
			t0 = ENT_MODES_ALL
			mem32[a0 + ent.EntropyEncParams.allowed_modes] = t0
			invoke ent.encode_best
			if r1 == 0 then
				goto .fs_fail
			end
			op += r0

			// 5. offsets_ext: raw ULEB128(ext_len) + ext_len bytes
			a0 := dst
			a1 := op
			a2 := dcap
			a3 = mem64[st + _EncState.off_ext_len]
			invoke _write_uleb
			if r0 == 0 then
				goto .fs_fail
			end
			op := r0
			a3 = mem64[st + _EncState.off_ext_len]
			t0 := dcap
			t0 -= op
			if t0 <u a3 then
				goto .fs_fail
			end
			a0 = mem64[st + _EncState.off_ext_buf]
			a1 := dst
			a1 += op
			idx = 0
			while idx <u a3 do
				t0 = mem8[a0 + idx]
				mem8[a1 + idx] = t0
				idx += 1
			end
			op += a3

			// 6. lit_extra
			addr_stack @a0, frame.ep
			t0 = mem64[st + _EncState.lit_ex_buf]
			mem64[a0 + ent.EntropyEncParams.src] = t0
			t0 = mem64[st + _EncState.lit_ex_len]
			mem64[a0 + ent.EntropyEncParams.src_len] = t0
			t0 := dst
			t0 += op
			mem64[a0 + ent.EntropyEncParams.dst] = t0
			t0 := dcap
			t0 -= op
			mem64[a0 + ent.EntropyEncParams.dst_cap] = t0
			t0 = mem64[st + _EncState.ent_scr]
			mem64[a0 + ent.EntropyEncParams.scratch] = t0
			t0 = mem64[st + _EncState.ent_scr_len]
			mem64[a0 + ent.EntropyEncParams.scratch_len] = t0
			t0 = ENT_MODES_ALL
			mem32[a0 + ent.EntropyEncParams.allowed_modes] = t0
			invoke ent.encode_best
			if r1 == 0 then
				goto .fs_fail
			end
			op += r0

			// 7. ml_extra
			addr_stack @a0, frame.ep
			t0 = mem64[st + _EncState.ml_ex_buf]
			mem64[a0 + ent.EntropyEncParams.src] = t0
			t0 = mem64[st + _EncState.ml_ex_len]
			mem64[a0 + ent.EntropyEncParams.src_len] = t0
			t0 := dst
			t0 += op
			mem64[a0 + ent.EntropyEncParams.dst] = t0
			t0 := dcap
			t0 -= op
			mem64[a0 + ent.EntropyEncParams.dst_cap] = t0
			t0 = mem64[st + _EncState.ent_scr]
			mem64[a0 + ent.EntropyEncParams.scratch] = t0
			t0 = mem64[st + _EncState.ent_scr_len]
			mem64[a0 + ent.EntropyEncParams.scratch_len] = t0
			t0 = ENT_MODES_ALL
			mem32[a0 + ent.EntropyEncParams.allowed_modes] = t0
			invoke ent.encode_best
			if r1 == 0 then
				goto .fs_fail
			end
			op += r0

			r0 := op
			r1 = 1
			goto .fs_done

			.fs_fail:
			r0 = 0
			r1 = 0
			.fs_done:
		end
		ret
	end

// Compress one quantum using CrabHammer (Tier 5). Returns (comp_len, true) or (0, false).
encode_quantum:
	do
		let p_in @ abi.arg0
		let p @ abi.s0, st @ abi.s1, slen @ abi.s2, eff @ abi.s3, stats @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(enc_st: u64[39], auto_probe: u64, depth: u64), align 16
			p := p_in
			slen = mem64[p + CrabHammerParams.src_len]
			if slen == 0 then
				t0 = mem64[p + CrabHammerParams.qflags_out]
				if t0 ~= 0 then
					t1 = 0
					mem32[t0] = t1
				end
				r0 = 0
				r1 = 1
				goto .ch_enc_done
			end

			addr_stack @st, frame.enc_st
			t0 = mem64[p + CrabHammerParams.src]
			t1 = mem64[p + CrabHammerParams.dst]
			if t0 == 0 then
				goto .ch_enc_fail
			end
			if t1 == 0 then
				goto .ch_enc_fail
			end
			mem64[st + _EncState.src] = t0
			mem64[st + _EncState.src_len] = slen
			mem64[st + _EncState.dst] = t1
			t1 = mem64[p + CrabHammerParams.dst_cap]
			mem64[st + _EncState.dst_cap] = t1

			// Validate scratch
			a0 := slen
			invoke enc_scratch_size
			t0 = mem64[p + CrabHammerParams.scratch]
			t1 = mem64[p + CrabHammerParams.scratch_len]
			if t0 == 0 then
				goto .ch_enc_fail
			end
			if t1 <u r0 then
				goto .ch_enc_fail
			end
			mem64[st + _EncState.scratch] = t0

			// Resolve history base and offset
			t0 = mem64[p + CrabHammerParams.hist_base]
			t1 = mem64[p + CrabHammerParams.hist_pos]
			if t0 == 0 then
				t0 = mem64[p + CrabHammerParams.src]
				t1 = 0
			else
				a0 := t0
				a0 += t1
				a1 = mem64[p + CrabHammerParams.src]
				if a0 ~= a1 then
					goto .ch_enc_fail
				end
			end
			mem64[st + _EncState.hist_base] = t0
			mem64[st + _EncState.hist_pos] = t1

			// Resolve repeat offsets (init_rep & rep)
			t0 = mem64[p + CrabHammerParams.rep_ptr]
			if t0 == 0 then
				t1 = 1
				mem32[st + _EncState.init_rep] = t1
				t1 = 4
				mem32[st + _EncState.init_rep + 4] = t1
				t1 = 8
				mem32[st + _EncState.init_rep + 8] = t1
				t1 = 12
				mem32[st + _EncState.init_rep + 12] = t1
				t1 = 16
				mem32[st + _EncState.init_rep + 16] = t1
				t1 = 24
				mem32[st + _EncState.init_rep + 20] = t1
				t1 = 32
				mem32[st + _EncState.init_rep + 24] = t1
			else
				a0 = 0
				while a0 <u 7 do
					t1 := a0
					t1 <<= 2
					a1 = mem32[t0 + t1]
					t1 += _EncState.init_rep
					mem32[st + t1] = a1
					a0 += 1
				end
			end

			// Partition variable scratch buffers starting at ENC_FIXED_END
			a0 = mem64[st + _EncState.scratch]
			movi @t0, ENC_FIXED_END
			a0 += t0

			// tok_cap = (slen >> 1) + 64
			a1 := slen
			a1 >>= 1
			a1 += 64
			mem64[st + _EncState.tok_cap] = a1
			mem64[st + _EncState.tok_buf] = a0
			a0 += a1
			mem64[st + _EncState.off_lo_buf] = a0
			a0 += a1
			mem64[st + _EncState.off_hi_buf] = a0
			a0 += a1
			mem64[st + _EncState.lit_ex_buf] = a0
			a0 += a1
			mem64[st + _EncState.ml_ex_buf] = a0
			a0 += a1

			// off_ext_cap = slen + 64, lit_cap = slen + 64
			a2 := slen
			a2 += 64
			mem64[st + _EncState.off_ext_cap] = a2
			mem64[st + _EncState.off_ext_buf] = a0
			a0 += a2
			mem64[st + _EncState.lit_cap] = a2
			mem64[st + _EncState.lit_val_buf] = a0
			a0 += a2
			mem64[st + _EncState.lit_cid_buf] = a0
			a0 += a2
			mem64[st + _EncState.lit_pack_buf] = a0
			a0 += a2

			// ent_scr = remaining scratch (at least 3 * slen + 16640)
			mem64[st + _EncState.ent_scr] = a0
			a1 := slen
			a1 <<= 1
			a1 += slen
			movi @t0, 16640
			a1 += t0
			mem64[st + _EncState.ent_scr_len] = a1

			// Effort level 1..9 (0 defaults to 5)
			eff = mem32[p + CrabHammerParams.effort]
			if eff == 0 then
				eff = 5
			elseif eff >u 9 then
				eff = 9
			end
			mem32[st + _EncState.effort] = eff

			// Map effort to chain depth
			match eff
				when 1 then
					t0 = 4
				when 2 then
					t0 = 8
				when 3 then
					t0 = 16
				when 4 then
					t0 = 16
				when 5 then
					t0 = 32
				when 6 then
					t0 = 64
				when 7 then
					t0 = 64
				when 8 then
					t0 = 96
				else
					t0 = 128
			end
			mem64[stack + frame.depth] = t0

			// Parse qflags hint (0 => auto-probe; non-zero => caller override)
			t0 = mem32[p + CrabHammerParams.qflags]
			if t0 == 0 then
				t1 = 1
				mem64[stack + frame.auto_probe] = t1
				t1 = 0
				mem32[st + _EncState.ctx_mode] = t1
				mem32[st + _EncState.sub_lit] = t1
				t1 = 1
				mem32[st + _EncState.num_ctx] = t1
			else
				a0 := t0
				a0 >>= 1
				a0 &= 7
				if a0 >u 5 then
					goto .ch_enc_fail
				end
				mem32[st + _EncState.ctx_mode] = a0
				t1 := t0
				t1 &= 1
				mem32[st + _EncState.sub_lit] = t1
				invoke _ctx_count
				mem32[st + _EncState.num_ctx] = r0
				t1 = 0
				mem64[stack + frame.auto_probe] = t1
			end

			// Pre-pass + context/sub-literal probe + Pass 1 price seeding
			a0 := st
			a1 = mem64[stack + frame.auto_probe]
			invoke _prepass_and_probe

			// Run Horizon Forward-DP:
			//   effort < 7: 1 DP pass directly emitting sub-streams
			//   effort >= 7: Pass 1 (count_only=1) -> recompute exact Q10.6 prices -> Pass 2 (count_only=0)
			if eff <u 7 then
				a0 := st
				a1 = mem64[stack + frame.depth]
				a2 = 0
				invoke _run_dp_pass
				if r0 == 0 then
					goto .ch_enc_fail
				end
			else
				// Pass 1: collect exact empirical symbol counts
				a0 := st
				a1 = mem64[stack + frame.depth]
				a2 = 1
				invoke _run_dp_pass
				if r0 == 0 then
					goto .ch_enc_fail
				end

				// Recompute exact Q10.6 prices from Pass 1 counts (with norm_freq = 1 floor)
				stats = mem64[st + _EncState.scratch]
				movi @t0, ENC_OFF_STATS
				stats += t0

				a0 := stats
				movi @t0, STATS_TOK_CNT
				a0 += t0
				a1 := stats
				movi @t0, STATS_TOK_COST
				a1 += t0
				movi @t0, STATS_TOTALS
				a2 = mem32[stats + t0]
				invoke _build_prices

				a0 := stats
				movi @t0, STATS_OFFLO_CNT
				a0 += t0
				a1 := stats
				movi @t0, STATS_OFFLO_COST
				a1 += t0
				movi @t0, STATS_TOTALS + 4
				a2 = mem32[stats + t0]
				invoke _build_prices

				a0 := stats
				movi @t0, STATS_OFFHI_CNT
				a0 += t0
				a1 := stats
				movi @t0, STATS_OFFHI_COST
				a1 += t0
				movi @t0, STATS_TOTALS + 8
				a2 = mem32[stats + t0]
				invoke _build_prices

				a0 := stats
				movi @t0, STATS_LITEX_CNT
				a0 += t0
				a1 := stats
				movi @t0, STATS_LITEX_COST
				a1 += t0
				movi @t0, STATS_TOTALS + 12
				a2 = mem32[stats + t0]
				invoke _build_prices

				a0 := stats
				movi @t0, STATS_MLEX_CNT
				a0 += t0
				a1 := stats
				movi @t0, STATS_MLEX_COST
				a1 += t0
				movi @t0, STATS_TOTALS + 16
				a2 = mem32[stats + t0]
				invoke _build_prices

				eff = 0
				t0 = mem32[st + _EncState.num_ctx]
				while eff <u t0 do
					a0 := eff
					a0 <<= 10
					movi @t0, STATS_LIT_CNT
					a0 += t0
					a0 += stats
					a1 := eff
					a1 <<= 9
					movi @t0, STATS_LIT_COST
					a1 += t0
					a1 += stats
					t0 := eff
					t0 += 8
					t0 <<= 2
					movi @t1, STATS_TOTALS
					t0 += t1
					a2 = mem32[stats + t0]
					invoke _build_prices
					eff += 1
					t0 = mem32[st + _EncState.num_ctx]
				end

				// Pass 2: final re-parse & sub-stream emission
				a0 := st
				a1 = mem64[stack + frame.depth]
				a2 = 0
				invoke _run_dp_pass
				if r0 == 0 then
					goto .ch_enc_fail
				end
			end

			// Entropy-code all sub-streams in §4.4 wire order
			a0 := st
			invoke _flush_streams
			if r1 == 0 then
				goto .ch_enc_fail
			end
			eff := r0

			// Persist updated rep[0..6] if rep_ptr != 0
			t0 = mem64[p + CrabHammerParams.rep_ptr]
			if t0 ~= 0 then
				a0 = 0
				while a0 <u 7 do
					t1 := a0
					t1 <<= 2
					a1 := t1
					a1 += _EncState.rep
					a2 = mem32[st + a1]
					mem32[t0 + t1] = a2
					a0 += 1
				end
			end

			// Write chosen qflags to qflags_out if provided
			t0 = mem64[p + CrabHammerParams.qflags_out]
			if t0 ~= 0 then
				t1 = mem32[st + _EncState.ctx_mode]
				t1 <<= 1
				a0 = mem32[st + _EncState.sub_lit]
				t1 |= a0
				mem32[t0] = t1
			end

			r0 := eff
			r1 = 1
			goto .ch_enc_done

			.ch_enc_fail:
			r0 = 0
			r1 = 0
			.ch_enc_done:
		end
		ret
	end

// Decompress one CrabHammer (Tier 5) quantum. p.dst_cap must equal exact q_raw_len.
// Enforces all §4.2 & §4.4 wire checks and Carbon §1.3 per-literal context bounds.
// Returns (q_raw_len, true) on exact decode, or (0, false) on any violation.
decode_quantum:
	do
		let p_in @ abi.arg0
		let p @ abi.s0, st @ abi.s1, src @ abi.s2, spos @ abi.s3, dpos @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1

		if p_in == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(dec_st: u64[32], dp: u64[8], slen: u64, dst: u64, dcap: u64, hbase: u64, hpos: u64, ent_scr: u64, arena: u64, arena_used: u64, arena_cap: u64, out_p: u64, out_l: u64, lit_rem: u64, tok_idx: u64, off_idx: u64, ext_pos: u64, lit_ex_pos: u64, ml_ex_pos: u64, lit_len: u64, ml_code: u64, off_code: u64, mlen: u64, moff: u64), align 16
			p := p_in
			t0 = mem64[p + CrabHammerParams.src_len]
			mem64[stack + frame.slen] = t0
			t1 = mem64[p + CrabHammerParams.dst_cap]
			mem64[stack + frame.dcap] = t1

			// Validate qflags even on empty quantum
			a0 = mem32[p + CrabHammerParams.qflags]
			a1 := a0
			a1 &= 224
			if a1 ~= 0 then
				goto .ch_dec_fail
			end
			a1 := a0
			a1 >>= 1
			a1 &= 7
			if a1 >u 5 then
				goto .ch_dec_fail
			end

			if t1 == 0 then
				if t0 == 0 then
					r0 = 0
					r1 = 1
					goto .ch_dec_done
				end
				goto .ch_dec_fail
			end
			if t0 == 0 then
				goto .ch_dec_fail
			end

			src = mem64[p + CrabHammerParams.src]
			t0 = mem64[p + CrabHammerParams.dst]
			if src == 0 then
				goto .ch_dec_fail
			end
			if t0 == 0 then
				goto .ch_dec_fail
			end
			mem64[stack + frame.dst] = t0

			// Validate scratch >= dec_scratch_size(dcap)
			a0 = mem64[stack + frame.dcap]
			invoke dec_scratch_size
			t0 = mem64[p + CrabHammerParams.scratch]
			t1 = mem64[p + CrabHammerParams.scratch_len]
			if t0 == 0 then
				goto .ch_dec_fail
			end
			if t1 <u r0 then
				goto .ch_dec_fail
			end
			mem64[stack + frame.ent_scr] = t0
			movi @a0, DEC_ENT_SCRATCH
			t0 += a0
			mem64[stack + frame.arena] = t0
			t1 -= a0
			mem64[stack + frame.arena_cap] = t1
			t0 = 0
			mem64[stack + frame.arena_used] = t0

			// Resolve history base and pos
			t0 = mem64[p + CrabHammerParams.hist_base]
			t1 = mem64[p + CrabHammerParams.hist_pos]
			if t0 == 0 then
				t0 = mem64[stack + frame.dst]
				t1 = 0
			else
				a0 := t0
				a0 += t1
				a1 = mem64[stack + frame.dst]
				if a0 ~= a1 then
					goto .ch_dec_fail
				end
			end
			mem64[stack + frame.hbase] = t0
			mem64[stack + frame.hpos] = t1

			// Setup _DecState
			addr_stack @st, frame.dec_st
			a0 = mem32[p + CrabHammerParams.qflags]
			t0 := a0
			t0 &= 1
			mem32[st + _DecState.sub_lit] = t0
			a0 >>= 1
			a0 &= 7
			mem32[st + _DecState.ctx_mode] = a0
			invoke _ctx_count
			mem32[st + _DecState.num_ctx] = r0

			// Init rep[0..6]
			t0 = mem64[p + CrabHammerParams.rep_ptr]
			if t0 == 0 then
				t1 = 1
				mem32[st + _DecState.rep] = t1
				t1 = 4
				mem32[st + _DecState.rep + 4] = t1
				t1 = 8
				mem32[st + _DecState.rep + 8] = t1
				t1 = 12
				mem32[st + _DecState.rep + 12] = t1
				t1 = 16
				mem32[st + _DecState.rep + 16] = t1
				t1 = 24
				mem32[st + _DecState.rep + 20] = t1
				t1 = 32
				mem32[st + _DecState.rep + 24] = t1
			else
				a0 = 0
				while a0 <u 7 do
					t1 := a0
					t1 <<= 2
					a1 = mem32[t0 + t1]
					if a1 == 0 then
						goto .ch_dec_fail
					end
					movi @a2, fmt.MAX_WINDOW
					if a1 >u a2 then
						goto .ch_dec_fail
					end
					t1 += _DecState.rep
					mem32[st + t1] = a1
					a0 += 1
				end
			end

			spos = 0

			// ---- Sub-stream 1: tokens (max_raw = dcap / 3 + 1) ----
			a0 = mem64[stack + frame.dcap]
			movi @a1, 0xAAAAAAAB
			a0 *= a1
			a0 >>= 33
			a0 += 1
			a1 = mem64[stack + frame.arena_cap]
			a2 = mem64[stack + frame.arena_used]
			a1 -= a2
			if a0 >u a1 then
				a0 := a1
			end

			addr_stack @a3, frame.dp
			t0 := src
			t0 += spos
			mem64[a3 + ent.EntropyDecParams.src] = t0
			t0 = mem64[stack + frame.slen]
			t0 -= spos
			mem64[a3 + ent.EntropyDecParams.src_len] = t0
			t0 = mem64[stack + frame.arena]
			t0 += a2
			mem64[a3 + ent.EntropyDecParams.dst] = t0
			mem64[a3 + ent.EntropyDecParams.max_raw_len] = a0
			t0 = mem64[stack + frame.ent_scr]
			mem64[a3 + ent.EntropyDecParams.scratch] = t0
			movi @t0, DEC_ENT_SCRATCH
			mem64[a3 + ent.EntropyDecParams.scratch_len] = t0
			addr_stack @t0, frame.out_p
			mem64[a3 + ent.EntropyDecParams.out_ptr] = t0
			addr_stack @t0, frame.out_l
			mem64[a3 + ent.EntropyDecParams.out_raw_len] = t0
			a0 := a3
			invoke ent.decode
			if r1 == 0 then
				goto .ch_dec_fail
			end
			spos += r0
			t0 = mem64[stack + frame.out_p]
			t1 = mem64[stack + frame.out_l]
			if t1 == 0 then
				goto .ch_dec_fail
			end
			mem64[st + _DecState.tok_ptr] = t0
			mem64[st + _DecState.tok_len] = t1
			t1 += 7
			t1 &= -8
			t0 = mem64[stack + frame.arena_used]
			t0 += t1
			mem64[stack + frame.arena_used] = t0

			// ---- Sub-stream 2: literals[0 .. num_ctx - 1] (sum <= dcap) ----
			t0 = mem64[stack + frame.dcap]
			mem64[stack + frame.lit_rem] = t0
			dpos = 0
			t0 = mem32[st + _DecState.num_ctx]
			while dpos <u t0 do
				a0 = mem64[stack + frame.lit_rem]
				a1 = mem64[stack + frame.arena_cap]
				a2 = mem64[stack + frame.arena_used]
				a1 -= a2
				if a0 >u a1 then
					a0 := a1
				end

				addr_stack @a3, frame.dp
				t0 := src
				t0 += spos
				mem64[a3 + ent.EntropyDecParams.src] = t0
				t0 = mem64[stack + frame.slen]
				t0 -= spos
				mem64[a3 + ent.EntropyDecParams.src_len] = t0
				t0 = mem64[stack + frame.arena]
				t0 += a2
				mem64[a3 + ent.EntropyDecParams.dst] = t0
				mem64[a3 + ent.EntropyDecParams.max_raw_len] = a0
				t0 = mem64[stack + frame.ent_scr]
				mem64[a3 + ent.EntropyDecParams.scratch] = t0
				movi @t0, DEC_ENT_SCRATCH
				mem64[a3 + ent.EntropyDecParams.scratch_len] = t0
				addr_stack @t0, frame.out_p
				mem64[a3 + ent.EntropyDecParams.out_ptr] = t0
				addr_stack @t0, frame.out_l
				mem64[a3 + ent.EntropyDecParams.out_raw_len] = t0
				a0 := a3
				invoke ent.decode
				if r1 == 0 then
					goto .ch_dec_fail
				end
				spos += r0

				t0 = mem64[stack + frame.out_p]
				t1 = mem64[stack + frame.out_l]
				a0 := dpos
				a0 <<= 3
				a1 := a0
				a1 += _DecState.lit_cur
				mem64[st + a1] = t0
				t0 += t1
				a1 := a0
				a1 += _DecState.lit_end
				mem64[st + a1] = t0

				a0 = mem64[stack + frame.lit_rem]
				a0 -= t1
				mem64[stack + frame.lit_rem] = a0

				t1 += 7
				t1 &= -8
				a0 = mem64[stack + frame.arena_used]
				a0 += t1
				mem64[stack + frame.arena_used] = a0

				dpos += 1
				t0 = mem32[st + _DecState.num_ctx]
			end

			// Semantic consistency check: lit_total + 3 * (tok_len - 1) <= dcap
			t0 = mem64[stack + frame.dcap]
			t1 = mem64[stack + frame.lit_rem]
			// lit_total = dcap - lit_rem; remaining match bytes = lit_rem
			a0 = mem64[st + _DecState.tok_len]
			a0 -= 1
			a1 := a0
			a1 <<= 1
			a1 += a0
			if a1 >u t1 then
				goto .ch_dec_fail
			end

			// ---- Sub-stream 3: offsets_lo (max_raw = tok_len) ----
			a0 = mem64[st + _DecState.tok_len]
			a1 = mem64[stack + frame.arena_cap]
			a2 = mem64[stack + frame.arena_used]
			a1 -= a2
			if a0 >u a1 then
				a0 := a1
			end
			addr_stack @a3, frame.dp
			t0 := src
			t0 += spos
			mem64[a3 + ent.EntropyDecParams.src] = t0
			t0 = mem64[stack + frame.slen]
			t0 -= spos
			mem64[a3 + ent.EntropyDecParams.src_len] = t0
			t0 = mem64[stack + frame.arena]
			t0 += a2
			mem64[a3 + ent.EntropyDecParams.dst] = t0
			mem64[a3 + ent.EntropyDecParams.max_raw_len] = a0
			t0 = mem64[stack + frame.ent_scr]
			mem64[a3 + ent.EntropyDecParams.scratch] = t0
			movi @t0, DEC_ENT_SCRATCH
			mem64[a3 + ent.EntropyDecParams.scratch_len] = t0
			addr_stack @t0, frame.out_p
			mem64[a3 + ent.EntropyDecParams.out_ptr] = t0
			addr_stack @t0, frame.out_l
			mem64[a3 + ent.EntropyDecParams.out_raw_len] = t0
			a0 := a3
			invoke ent.decode
			if r1 == 0 then
				goto .ch_dec_fail
			end
			spos += r0
			t0 = mem64[stack + frame.out_p]
			t1 = mem64[stack + frame.out_l]
			mem64[st + _DecState.off_lo_ptr] = t0
			mem64[st + _DecState.off_len] = t1
			t1 += 7
			t1 &= -8
			t0 = mem64[stack + frame.arena_used]
			t0 += t1
			mem64[stack + frame.arena_used] = t0

			// ---- Sub-stream 4: offsets_hi (exact raw_len == off_len) ----
			a0 = mem64[st + _DecState.off_len]
			a1 = mem64[stack + frame.arena_cap]
			a2 = mem64[stack + frame.arena_used]
			a1 -= a2
			if a0 >u a1 then
				goto .ch_dec_fail
			end
			addr_stack @a3, frame.dp
			t0 := src
			t0 += spos
			mem64[a3 + ent.EntropyDecParams.src] = t0
			t0 = mem64[stack + frame.slen]
			t0 -= spos
			mem64[a3 + ent.EntropyDecParams.src_len] = t0
			t0 = mem64[stack + frame.arena]
			t0 += a2
			mem64[a3 + ent.EntropyDecParams.dst] = t0
			mem64[a3 + ent.EntropyDecParams.max_raw_len] = a0
			t0 = mem64[stack + frame.ent_scr]
			mem64[a3 + ent.EntropyDecParams.scratch] = t0
			movi @t0, DEC_ENT_SCRATCH
			mem64[a3 + ent.EntropyDecParams.scratch_len] = t0
			addr_stack @t0, frame.out_p
			mem64[a3 + ent.EntropyDecParams.out_ptr] = t0
			addr_stack @t0, frame.out_l
			mem64[a3 + ent.EntropyDecParams.out_raw_len] = t0
			a0 := a3
			invoke ent.decode
			if r1 == 0 then
				goto .ch_dec_fail
			end
			spos += r0
			t0 = mem64[stack + frame.out_p]
			t1 = mem64[stack + frame.out_l]
			a0 = mem64[st + _DecState.off_len]
			if t1 ~= a0 then
				goto .ch_dec_fail
			end
			mem64[st + _DecState.off_hi_ptr] = t0
			t1 += 7
			t1 &= -8
			t0 = mem64[stack + frame.arena_used]
			t0 += t1
			mem64[stack + frame.arena_used] = t0

			// ---- Sub-stream 5: offsets_ext (raw ULEB128 + zero-copy slice) ----
			a0 := src
			a1 := spos
			a2 = mem64[stack + frame.slen]
			invoke _read_uleb
			if r1 == 0 then
				goto .ch_dec_fail
			end
			spos := r1
			t0 = mem64[stack + frame.slen]
			t0 -= spos
			if t0 <u r0 then
				goto .ch_dec_fail
			end
			t1 = mem64[st + _DecState.off_len]
			t1 <<= 1
			if r0 >u t1 then
				goto .ch_dec_fail
			end
			t0 := src
			t0 += spos
			mem64[st + _DecState.off_ext_ptr] = t0
			mem64[st + _DecState.off_ext_len] = r0
			spos += r0

			// ---- Sub-stream 6: lit_extra ----
			a1 = mem64[stack + frame.arena_cap]
			a2 = mem64[stack + frame.arena_used]
			a1 -= a2
			a0 = mem64[stack + frame.dcap]
			a0 += 16
			if a0 >u a1 then
				a0 := a1
			end
			addr_stack @a3, frame.dp
			t0 := src
			t0 += spos
			mem64[a3 + ent.EntropyDecParams.src] = t0
			t0 = mem64[stack + frame.slen]
			t0 -= spos
			mem64[a3 + ent.EntropyDecParams.src_len] = t0
			t0 = mem64[stack + frame.arena]
			t0 += a2
			mem64[a3 + ent.EntropyDecParams.dst] = t0
			mem64[a3 + ent.EntropyDecParams.max_raw_len] = a0
			t0 = mem64[stack + frame.ent_scr]
			mem64[a3 + ent.EntropyDecParams.scratch] = t0
			movi @t0, DEC_ENT_SCRATCH
			mem64[a3 + ent.EntropyDecParams.scratch_len] = t0
			addr_stack @t0, frame.out_p
			mem64[a3 + ent.EntropyDecParams.out_ptr] = t0
			addr_stack @t0, frame.out_l
			mem64[a3 + ent.EntropyDecParams.out_raw_len] = t0
			a0 := a3
			invoke ent.decode
			if r1 == 0 then
				goto .ch_dec_fail
			end
			spos += r0
			t0 = mem64[stack + frame.out_p]
			t1 = mem64[stack + frame.out_l]
			mem64[st + _DecState.lit_ex_ptr] = t0
			mem64[st + _DecState.lit_ex_len] = t1
			t1 += 7
			t1 &= -8
			t0 = mem64[stack + frame.arena_used]
			t0 += t1
			mem64[stack + frame.arena_used] = t0

			// ---- Sub-stream 7: ml_extra ----
			a1 = mem64[stack + frame.arena_cap]
			a2 = mem64[stack + frame.arena_used]
			a1 -= a2
			a0 = mem64[stack + frame.dcap]
			a0 += 16
			if a0 >u a1 then
				a0 := a1
			end
			addr_stack @a3, frame.dp
			t0 := src
			t0 += spos
			mem64[a3 + ent.EntropyDecParams.src] = t0
			t0 = mem64[stack + frame.slen]
			t0 -= spos
			mem64[a3 + ent.EntropyDecParams.src_len] = t0
			t0 = mem64[stack + frame.arena]
			t0 += a2
			mem64[a3 + ent.EntropyDecParams.dst] = t0
			mem64[a3 + ent.EntropyDecParams.max_raw_len] = a0
			t0 = mem64[stack + frame.ent_scr]
			mem64[a3 + ent.EntropyDecParams.scratch] = t0
			movi @t0, DEC_ENT_SCRATCH
			mem64[a3 + ent.EntropyDecParams.scratch_len] = t0
			addr_stack @t0, frame.out_p
			mem64[a3 + ent.EntropyDecParams.out_ptr] = t0
			addr_stack @t0, frame.out_l
			mem64[a3 + ent.EntropyDecParams.out_raw_len] = t0
			a0 := a3
			invoke ent.decode
			if r1 == 0 then
				goto .ch_dec_fail
			end
			spos += r0
			t0 = mem64[stack + frame.out_p]
			t1 = mem64[stack + frame.out_l]
			mem64[st + _DecState.ml_ex_ptr] = t0
			mem64[st + _DecState.ml_ex_len] = t1

			// Require exact consumption of compressed quantum payload
			t0 = mem64[stack + frame.slen]
			if spos ~= t0 then
				goto .ch_dec_fail
			end

			// ---- Main LZ Reconstruction Loop ----
			dpos = 0
			t0 = 0
			mem64[stack + frame.tok_idx] = t0
			mem64[stack + frame.off_idx] = t0
			mem64[stack + frame.ext_pos] = t0
			mem64[stack + frame.lit_ex_pos] = t0
			mem64[stack + frame.ml_ex_pos] = t0

			t0 = mem64[stack + frame.tok_idx]
			t1 = mem64[st + _DecState.tok_len]
			while t0 <u t1 do
				a0 = mem64[st + _DecState.tok_ptr]
				a1 = mem64[stack + frame.tok_idx]
				t0 = mem8[a0 + a1]
				a1 += 1
				mem64[stack + frame.tok_idx] = a1

				// Unpack token: lit_code = tok >> 6, ml_code = (tok >> 3) & 7, off_code = tok & 7
				a2 := t0
				a2 >>= 6
				a3 := t0
				a3 >>= 3
				a3 &= 7
				mem64[stack + frame.ml_code] = a3
				t0 &= 7
				mem64[stack + frame.off_code] = t0

				if a2 == 3 then
					a0 = mem64[st + _DecState.lit_ex_ptr]
					a1 = mem64[stack + frame.lit_ex_pos]
					a2 = mem64[st + _DecState.lit_ex_len]
					invoke _read_fast_extra
					if r1 == 0 then
						goto .ch_dec_fail
					end
					mem64[stack + frame.lit_ex_pos] = r1
					a2 := r0
					a2 += 3
				end
				mem64[stack + frame.lit_len] = a2

				// Bounds check dpos + lit_len <= dcap
				t0 = mem64[stack + frame.dcap]
				t0 -= dpos
				if a2 >u t0 then
					goto .ch_dec_fail
				end

				// Fast path for ctx_mode == 0 && sub_lit == 0 literals (8B wildcopy / 8B loop)
				if a2 >u 0 then
					a0 = mem32[st + _DecState.ctx_mode]
					a1 = mem32[st + _DecState.sub_lit]
					a0 |= a1
					if a0 == 0 then
						a0 = mem64[st + _DecState.lit_cur]
						a1 = mem64[st + _DecState.lit_end]
						a1 -= a0
						if a2 >u a1 then
							goto .ch_dec_fail
						end
						a3 = mem64[stack + frame.dst]
						a3 += dpos
						t1 := a0
						t1 += a2
						mem64[st + _DecState.lit_cur] = t1
						dpos += a2
						// t0 = dst_rem, a1 = lit_rem, a2 = lit_len
						if a2 <=u 8 then
							if a1 >=u 8 then
								if t0 >=u 8 then
									t1 = mem64[a0]
									mem64[a3] = t1
									goto .ch_dec_lit_done
								end
							end
						else
							a1 -= a2
							t0 -= a2
							if a1 >=u 8 then
								if t0 >=u 8 then
									t0 = 0
									while t0 <u a2 do
										t1 = mem64[a0 + t0]
										mem64[a3 + t0] = t1
										t0 += 8
									end
									goto .ch_dec_lit_done
								end
							end
						end
						t0 = 0
						while t0 <u a2 do
							t1 := a2
							t1 -= t0
							if t1 <u 8 then
								break
							end
							t1 = mem64[a0 + t0]
							mem64[a3 + t0] = t1
							t0 += 8
						end
						while t0 <u a2 do
							t1 = mem8[a0 + t0]
							mem8[a3 + t0] = t1
							t0 += 1
						end
						goto .ch_dec_lit_done
					end
				end

				// Reconstruct lit_len literals with strict per-context bounds check
				t0 = mem64[stack + frame.lit_len]
				while t0 >u 0 do
					a0 = mem64[stack + frame.hbase]
					a1 = mem64[stack + frame.hpos]
					a1 += dpos

					// Compute context id in a2
					t0 = mem32[st + _DecState.ctx_mode]
					match t0
						when 0 then
							a2 = 0
						when 1 then
							a2 := dpos
							a2 &= 1
						when 2 then
							a2 := dpos
							a2 &= 3
						when 3 then
							a2 := dpos
							a2 &= 7
						when 4 then
							if a1 >u 0 then
								t1 := a1
								t1 -= 1
								a2 = mem8[a0 + t1]
								a2 >>= 6
							else
								a2 = 0
							end
						else
							if a1 >u 0 then
								t1 := a1
								t1 -= 1
								a2 = mem8[a0 + t1]
								a2 >>= 5
							else
								a2 = 0
							end
					end

					// Strict Carbon §1.3 check: lit_cur[ctx] < lit_end[ctx]
					t0 := a2
					t0 <<= 3
					t1 := t0
					t1 += _DecState.lit_cur
					a3 = mem64[st + t1]
					t0 += _DecState.lit_end
					a2 = mem64[st + t0]
					if a3 >=u a2 then
						goto .ch_dec_fail
					end
					t0 = mem8[a3]
					a3 += 1
					mem64[st + t1] = a3

					// Optional SUB_LITERAL: dst[pos] = (sub_lit + ref) & 0xFF
					t1 = mem32[st + _DecState.sub_lit]
					if t1 ~= 0 then
						t1 = mem32[st + _DecState.rep]
						if a1 >=u t1 then
							a1 -= t1
							t1 = mem8[a0 + a1]
							t0 += t1
							t0 &= 255
						end
					end

					a3 = mem64[stack + frame.dst]
					mem8[a3 + dpos] = t0
					dpos += 1

					t0 = mem64[stack + frame.lit_len]
					t0 -= 1
					mem64[stack + frame.lit_len] = t0
				end
				.ch_dec_lit_done:

				// Check ml_code == 0 (final literal-only token)
				a3 = mem64[stack + frame.ml_code]
				if a3 == 0 then
					t0 = mem64[stack + frame.off_code]
					if t0 ~= 0 then
						goto .ch_dec_fail
					end
					t0 = mem64[stack + frame.tok_idx]
					t1 = mem64[st + _DecState.tok_len]
					if t0 ~= t1 then
						goto .ch_dec_fail
					end
					break
				end

				// Compute match length
				if a3 == 7 then
					a0 = mem64[st + _DecState.ml_ex_ptr]
					a1 = mem64[stack + frame.ml_ex_pos]
					a2 = mem64[st + _DecState.ml_ex_len]
					invoke _read_fast_extra
					if r1 == 0 then
						goto .ch_dec_fail
					end
					mem64[stack + frame.ml_ex_pos] = r1
					a3 := r0
					a3 += 9
				else
					a3 += 2
				end
				mem64[stack + frame.mlen] = a3

				// Bounds check dpos + mlen <= dcap
				t0 = mem64[stack + frame.dcap]
				t0 -= dpos
				if a3 >u t0 then
					goto .ch_dec_fail
				end

				// Resolve match offset (rep[0..6] or explicit split offset)
				a0 = mem64[stack + frame.off_code]
				if a0 <u 7 then
					t0 := a0
					t0 <<= 2
					t0 += _DecState.rep
					a1 = mem32[st + t0]
				else
					a2 = mem64[stack + frame.off_idx]
					a3 = mem64[st + _DecState.off_len]
					if a2 >=u a3 then
						goto .ch_dec_fail
					end
					t0 = mem64[st + _DecState.off_lo_ptr]
					a1 = mem8[t0 + a2]
					t0 = mem64[st + _DecState.off_hi_ptr]
					t1 = mem8[t0 + a2]
					a2 += 1
					mem64[stack + frame.off_idx] = a2

					if t1 <u 240 then
						t1 <<= 8
						a1 |= t1
					elseif t1 <=u 254 then
						a2 = mem64[stack + frame.ext_pos]
						a3 = mem64[st + _DecState.off_ext_len]
						if a2 >=u a3 then
							goto .ch_dec_fail
						end
						t0 = mem64[st + _DecState.off_ext_ptr]
						a3 = mem8[t0 + a2]
						a2 += 1
						mem64[stack + frame.ext_pos] = a2
						t1 -= 240
						t1 <<= 8
						t1 += a3
						t1 += 240
						t1 <<= 8
						a1 |= t1
					else
						a2 = mem64[stack + frame.ext_pos]
						a3 = mem64[st + _DecState.off_ext_len]
						a3 -= a2
						if a3 <u 2 then
							goto .ch_dec_fail
						end
						t0 = mem64[st + _DecState.off_ext_ptr]
						t1 = mem16[t0 + a2]
						a2 += 2
						mem64[stack + frame.ext_pos] = a2
						movi @a3, 4080
						t1 += a3
						t1 <<= 8
						a1 |= t1
					end
				end

				// Validate 1 <= off <= MAX_WINDOW and off <= hist_pos + dpos
				if a1 == 0 then
					goto .ch_dec_fail
				end
				movi @t0, MAX_WINDOW
				if a1 >u t0 then
					goto .ch_dec_fail
				end
				t0 = mem64[stack + frame.hpos]
				t0 += dpos
				if a1 >u t0 then
					goto .ch_dec_fail
				end
				mem64[stack + frame.moff] = a1

				// LRU move-to-front update of st.rep[0..6]
				a0 = mem64[stack + frame.off_code]
				if a0 ~= 0 then
					if a0 == 7 then
						a0 = 6
					end
					while a0 >u 0 do
						a2 := a0
						a2 -= 1
						a2 <<= 2
						a2 += _DecState.rep
						t0 = mem32[st + a2]
						a3 := a0
						a3 <<= 2
						a3 += _DecState.rep
						mem32[st + a3] = t0
						a0 -= 1
					end
					mem32[st + _DecState.rep] = a1
				end

				// Copy match bytes (fast 8B wildcopy + u64 broadcast for offset in {1, 2, 4})
				a0 = mem64[stack + frame.hbase]
				a1 = mem64[stack + frame.hpos]
				a1 += dpos
				a2 = mem64[stack + frame.moff]
				a1 -= a2
				a0 += a1
				a3 = mem64[stack + frame.dst]
				a3 += dpos
				t0 = mem64[stack + frame.mlen]
				a1 = mem64[stack + frame.dcap]
				a1 -= dpos
				dpos += t0

				if a2 >=u 8 then
					if t0 <=u 8 then
						if a1 >=u 8 then
							t1 = mem64[a0]
							mem64[a3] = t1
							goto .ch_dec_match_done
						end
					else
						a1 -= t0
						if a1 >=u 8 then
							a1 = 0
							while a1 <u t0 do
								t1 = mem64[a0 + a1]
								mem64[a3 + a1] = t1
								a1 += 8
							end
							goto .ch_dec_match_done
						end
					end
					a1 = 0
					while a1 <u t0 do
						t1 := t0
						t1 -= a1
						if t1 <u 8 then
							break
						end
						t1 = mem64[a0 + a1]
						mem64[a3 + a1] = t1
						a1 += 8
					end
					while a1 <u t0 do
						t1 = mem8[a0 + a1]
						mem8[a3 + a1] = t1
						a1 += 1
					end
				elseif a2 == 1 then
					a2 = mem8[a0]
					movi @t1, 0x0101010101010101
					a2 *= t1
					a1 = 0
					while a1 <u t0 do
						t1 := t0
						t1 -= a1
						if t1 <u 8 then
							break
						end
						mem64[a3 + a1] = a2
						a1 += 8
					end
					while a1 <u t0 do
						mem8[a3 + a1] = a2
						a1 += 1
					end
				elseif a2 == 2 then
					a2 = mem16[a0]
					t1 := a2
					t1 <<= 16
					a2 |= t1
					t1 := a2
					t1 <<= 32
					a2 |= t1
					a1 = 0
					while a1 <u t0 do
						t1 := t0
						t1 -= a1
						if t1 <u 8 then
							break
						end
						mem64[a3 + a1] = a2
						a1 += 8
					end
					while a1 <u t0 do
						t1 = mem8[a0 + a1]
						mem8[a3 + a1] = t1
						a1 += 1
					end
				elseif a2 == 4 then
					a2 = mem32[a0]
					t1 := a2
					t1 <<= 32
					a2 |= t1
					a1 = 0
					while a1 <u t0 do
						t1 := t0
						t1 -= a1
						if t1 <u 8 then
							break
						end
						mem64[a3 + a1] = a2
						a1 += 8
					end
					while a1 <u t0 do
						t1 = mem8[a0 + a1]
						mem8[a3 + a1] = t1
						a1 += 1
					end
				else
					a1 = 0
					while a1 <u t0 do
						t1 = mem8[a0 + a1]
						mem8[a3 + a1] = t1
						a1 += 1
					end
				end
				.ch_dec_match_done:
				t0 = mem64[stack + frame.tok_idx]
				t1 = mem64[st + _DecState.tok_len]
			end

			// ---- Strict End-of-Quantum Exhaustion Checks ----
			t0 = mem64[stack + frame.dcap]
			if dpos ~= t0 then
				goto .ch_dec_fail
			end
			t0 = mem64[stack + frame.tok_idx]
			t1 = mem64[st + _DecState.tok_len]
			if t0 ~= t1 then
				goto .ch_dec_fail
			end
			t0 = mem64[stack + frame.off_idx]
			t1 = mem64[st + _DecState.off_len]
			if t0 ~= t1 then
				goto .ch_dec_fail
			end
			t0 = mem64[stack + frame.ext_pos]
			t1 = mem64[st + _DecState.off_ext_len]
			if t0 ~= t1 then
				goto .ch_dec_fail
			end
			t0 = mem64[stack + frame.lit_ex_pos]
			t1 = mem64[st + _DecState.lit_ex_len]
			if t0 ~= t1 then
				goto .ch_dec_fail
			end
			t0 = mem64[stack + frame.ml_ex_pos]
			t1 = mem64[st + _DecState.ml_ex_len]
			if t0 ~= t1 then
				goto .ch_dec_fail
			end

			// Verify ALL literal context streams are 100% exhausted (lit_cur[c] == lit_end[c])
			a0 = 0
			a3 = mem32[st + _DecState.num_ctx]
			while a0 <u a3 do
				t0 := a0
				t0 <<= 3
				a1 := t0
				a1 += _DecState.lit_cur
				a2 := t0
				a2 += _DecState.lit_end
				t0 = mem64[st + a1]
				t1 = mem64[st + a2]
				if t0 ~= t1 then
					goto .ch_dec_fail
				end
				a0 += 1
			end

			// Persist updated rep[0..6] if rep_ptr != 0
			t0 = mem64[p + CrabHammerParams.rep_ptr]
			if t0 ~= 0 then
				a0 = 0
				while a0 <u 7 do
					t1 := a0
					t1 <<= 2
					a1 := t1
					a1 += _DecState.rep
					a2 = mem32[st + a1]
					mem32[t0 + t1] = a2
					a0 += 1
				end
			end

			r0 := dpos
			r1 = 1
			goto .ch_dec_done

			.ch_dec_fail:
			r0 = 0
			r1 = 0
			.ch_dec_done:
		end
		ret
	end

end
