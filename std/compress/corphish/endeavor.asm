// std/compress/corphish/endeavor.asm — Layer 1: Corphish Adaptive Per-Quantum Meta-Encoder (Endeavor)
// Dependencies: format, facade, aquajet, watergun, vicegrip, crabhammer
// Freestanding, zero OS/syscalls, 0 bytes on import, --no-simd, pin-safe.
// Portable 6-ABI (`sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`, `darwin_x64`, `win64_a64`).
//
// Selects the Pareto-optimal (tier, facade, qflags) per quantum via Lagrangian R-D scoring:
//   score = comp_bytes + (lambda * weight * src_len) / 1024
//   weights: RAW=0, RLE=0, AquaJet=2, WaterGun=5, ViceGrip=8, CrabHammer=14 (+1 if facade != 0)
// Regions: text

module_version 1, 0, 0

import "std/compress/corphish/format.asm" as fmt
import "std/compress/corphish/facade.asm" as fac
import "std/compress/corphish/aquajet.asm" as aj
import "std/compress/corphish/watergun.asm" as wg
import "std/compress/corphish/vicegrip.asm" as vg
import "std/compress/corphish/crabhammer.asm" as chm

// ============================================================================
// Constants
// ============================================================================

FACADE_AUTO       = 255
ENC_SCRATCH_FIXED = 700416

WEIGHT_RAW        = 0
WEIGHT_RLE        = 0
WEIGHT_AQUA_JET   = 2
WEIGHT_WATER_GUN  = 5
WEIGHT_VICE_GRIP  = 8
WEIGHT_CRAB_HAMMER = 14

// ============================================================================
// Structs (layout=c)
// ============================================================================

struct EndeavorParams, layout=c
	src: ptr
	src_len: usize
	dst: ptr
	dst_cap: usize
	scratch: ptr
	scratch_len: usize
	hist_base: ptr
	hist_pos: usize
	rep3_ptr: ptr
	rep7_ptr: ptr
	start_ip: u32
	effort: u32
	lambda: u32
	facade_hint: u32
	out_qh: ptr
end

assert EndeavorParams.src == 0
assert EndeavorParams.src_len == 8
assert EndeavorParams.dst == 16
assert EndeavorParams.dst_cap == 24
assert EndeavorParams.scratch == 32
assert EndeavorParams.scratch_len == 40
assert EndeavorParams.hist_base == 48
assert EndeavorParams.hist_pos == 56
assert EndeavorParams.rep3_ptr == 64
assert EndeavorParams.rep7_ptr == 72
assert EndeavorParams.start_ip == 80
assert EndeavorParams.effort == 84
assert EndeavorParams.lambda == 88
assert EndeavorParams.facade_hint == 92
assert EndeavorParams.out_qh == 96
assert EndeavorParams.SIZE == 104
assert EndeavorParams.ALIGN == 8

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

// hydro: function encode_quantum(p: *const EndeavorParams): (usize, bool)
contract encode_quantum
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 2112
	stack_net 0
end

// ============================================================================
// Private Helper Contracts
// ============================================================================

contract _copy_bytes
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _is_constant
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract _probe_facade
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _rd_score
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================

region text, align=16

// Returns required encoder scratch size in bytes for max_q_len:
//   fac_buf (max_q_len + 16) + cand_buf (max_q_len + 128) + tier_scr (11 * max_q_len + 698368)
//   <= 13 * max_q_len + 700416.
enc_scratch_size:
	do
		let max_q @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		t0 := max_q
		t0 <<= 3
		t1 := max_q
		t1 <<= 2
		t0 += t1
		t0 += max_q
		movi @res, ENC_SCRATCH_FIXED
		res += t0
		ret
	end

// Fast non-overlapping copy (dst, src, len); no-op if dst == src.
_copy_bytes:
	do
		let dst @ abi.arg0, src @ abi.arg1, len @ abi.arg2
		let i @ abi.t0, val @ abi.t1, rem @ abi.arg3

		if dst == src then
			ret
		end
		i = 0
		rem := len
		while rem >=u 8 do
			val = mem64[src + i]
			mem64[dst + i] = val
			i += 8
			rem -= 8
		end
		while i <u len do
			val = mem8[src + i]
			mem8[dst + i] = val
			i += 1
		end
		ret
	end

// Returns 1 iff len >= 1 and all bytes in src[0..len) equal src[0], else 0.
_is_constant:
	do
		let src @ abi.arg0, len @ abi.arg1
		let res @ abi.ret0
		let i @ abi.t0, first @ abi.t1, cur @ abi.arg2

		if len == 0 then
			res = 0
			ret
		end
		first = mem8[src]
		i = 1
		while i <u len do
			cur = mem8[src + i]
			if cur ~= first then
				res = 0
				ret
			end
			i += 1
		end
		res = 1
		ret
	end

// Fast structural probe over min(len, 4096) bytes.
// Returns (cand_fac1, cand_fac2) non-NONE candidate facade IDs (0 if none).
_probe_facade:
	do
		let src_in @ abi.arg0, len_in @ abi.arg1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let src @ abi.s0, slen @ abi.s1, n @ abi.s2, idx @ abi.s3, cur @ abi.s4

		if len_in <u 64 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sum_d1: u64, sum_d4: u64, sum_d8: u64, sum_d16: u64, e8_hits: u64, a64_hits: u64), align 16
			src := src_in
			slen := len_in
			n := slen
			movi @t0, 4096
			if n >u t0 then
				n := t0
			end

			t0 = 0
			mem64[stack + frame.sum_d1] = t0
			mem64[stack + frame.sum_d4] = t0
			mem64[stack + frame.sum_d8] = t0
			mem64[stack + frame.sum_d16] = t0
			mem64[stack + frame.e8_hits] = t0
			mem64[stack + frame.a64_hits] = t0

			idx = 0
			while idx <u n do
				cur = mem8[src + idx]

				// x86 near CALL/JMP opcode probe: 0xE8/0xE9 followed by 0x00 or 0xFF at idx+4
				t0 := idx
				t0 += 4
				if t0 <u n then
					if cur == 0xE8 then
						t1 = mem8[src + t0]
						if t1 == 0 then
							t0 = mem64[stack + frame.e8_hits]
							t0 += 1
							mem64[stack + frame.e8_hits] = t0
						elseif t1 == 255 then
							t0 = mem64[stack + frame.e8_hits]
							t0 += 1
							mem64[stack + frame.e8_hits] = t0
						end
					elseif cur == 0xE9 then
						t1 = mem8[src + t0]
						if t1 == 0 then
							t0 = mem64[stack + frame.e8_hits]
							t0 += 1
							mem64[stack + frame.e8_hits] = t0
						elseif t1 == 255 then
							t0 = mem64[stack + frame.e8_hits]
							t0 += 1
							mem64[stack + frame.e8_hits] = t0
						end
					end
				end

				// AArch64 BL opcode probe at 4-byte alignment: (src[idx+3] & 0xFC) == 0x94
				t0 := idx
				t0 &= 3
				if t0 == 0 then
					t0 := idx
					t0 += 3
					if t0 <u n then
						t1 = mem8[src + t0]
						t1 &= 0xFC
						if t1 == 0x94 then
							t0 = mem64[stack + frame.a64_hits]
							t0 += 1
							mem64[stack + frame.a64_hits] = t0
						end
					end
				end

				// Stride-1 absolute circular delta
				if idx >=u 1 then
					t0 := idx
					t0 -= 1
					t1 = mem8[src + t0]
					t0 := cur
					t0 -= t1
					t0 &= 255
					if t0 >u 128 then
						t1 = 256
						t1 -= t0
						t0 := t1
					end
					t1 = mem64[stack + frame.sum_d1]
					t1 += t0
					mem64[stack + frame.sum_d1] = t1
				end

				// Stride-4 absolute circular delta
				if idx >=u 4 then
					t0 := idx
					t0 -= 4
					t1 = mem8[src + t0]
					t0 := cur
					t0 -= t1
					t0 &= 255
					if t0 >u 128 then
						t1 = 256
						t1 -= t0
						t0 := t1
					end
					t1 = mem64[stack + frame.sum_d4]
					t1 += t0
					mem64[stack + frame.sum_d4] = t1
				end

				// Stride-8 absolute circular delta
				if idx >=u 8 then
					t0 := idx
					t0 -= 8
					t1 = mem8[src + t0]
					t0 := cur
					t0 -= t1
					t0 &= 255
					if t0 >u 128 then
						t1 = 256
						t1 -= t0
						t0 := t1
					end
					t1 = mem64[stack + frame.sum_d8]
					t1 += t0
					mem64[stack + frame.sum_d8] = t1
				end

				// Stride-16 absolute circular delta
				if idx >=u 16 then
					t0 := idx
					t0 -= 16
					t1 = mem8[src + t0]
					t0 := cur
					t0 -= t1
					t0 &= 255
					if t0 >u 128 then
						t1 = 256
						t1 -= t0
						t0 := t1
					end
					t1 = mem64[stack + frame.sum_d16]
					t1 += t0
					mem64[stack + frame.sum_d16] = t1
				end

				idx += 1
			end

			r0 = 0
			r1 = 0

			// 1. x86 executable code?
			t0 = mem64[stack + frame.e8_hits]
			if t0 >=u 4 then
				t1 := t0
				t1 <<= 6
				if t1 >=u n then
					r0 = fmt.FACADE_BCJ_X86
					goto .pf_done
				end
			end

			// 2. AArch64 executable code?
			t0 := slen
			t0 &= 3
			if t0 == 0 then
				t0 = mem64[stack + frame.a64_hits]
				if t0 >=u 4 then
					t1 := t0
					t1 <<= 6
					if t1 >=u n then
						r0 = fmt.FACADE_BCJ_A64
						goto .pf_done
					end
				end
			end

			// 3. BC1/BC4 8-byte block texture?
			t0 := slen
			t0 &= 7
			if t0 == 0 then
				idx = mem64[stack + frame.sum_d8]
				cur = mem64[stack + frame.sum_d1]
				t0 := idx
				t0 <<= 3
				t1 := idx
				t1 <<= 1
				t0 += t1
				t1 := cur
				t1 <<= 3
				t1 -= cur
				if t0 <u t1 then
					cur = mem64[stack + frame.sum_d4]
					t1 := cur
					t1 <<= 3
					if t0 <u t1 then
						cur = mem64[stack + frame.sum_d16]
						if idx <=u cur then
							r0 = fmt.FACADE_BCN_8B
							goto .pf_done
						end
					end
				end
			end

			// 4. BC2/BC3/BC5/BC7 16-byte block texture?
			t0 := slen
			t0 &= 15
			if t0 == 0 then
				idx = mem64[stack + frame.sum_d16]
				cur = mem64[stack + frame.sum_d1]
				t0 := idx
				t0 <<= 3
				t1 := idx
				t1 <<= 1
				t0 += t1
				t1 := cur
				t1 <<= 3
				t1 -= cur
				if t0 <u t1 then
					cur = mem64[stack + frame.sum_d4]
					t1 := cur
					t1 <<= 3
					if t0 <u t1 then
						cur = mem64[stack + frame.sum_d8]
						if idx <u cur then
							r0 = fmt.FACADE_BCN_16B
							goto .pf_done
						end
					end
				end
			end

			// 5. Stride-4 structured data (RGBA8 / f32 / u32 tables)?
			idx = mem64[stack + frame.sum_d4]
			cur = mem64[stack + frame.sum_d1]
			t0 := idx
			t0 <<= 3
			t1 := idx
			t1 <<= 1
			t0 += t1
			t1 := cur
			t1 <<= 3
			t1 -= cur
			if t0 <u t1 then
				r0 = fmt.FACADE_DELTA4
				r1 = fmt.FACADE_SHUFFLE4
				goto .pf_done
			end

			// 6. Smooth 1-byte gradient / 8-bit PCM?
			t0 := n
			t0 <<= 4
			if cur <u t0 then
				r0 = fmt.FACADE_DELTA1
				goto .pf_done
			end

			.pf_done:
		end
		ret
	end

// Computes Lagrangian R-D score: comp_bytes + ((lambda * weight * src_len) >> 10).
_rd_score:
	do
		let comp_len @ abi.arg0, src_len @ abi.arg1, lam @ abi.arg2, wt @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0

		t0 := lam
		t0 *= wt
		t0 *= src_len
		t0 >>= 10
		res := comp_len
		res += t0
		ret
	end

// Adaptive per-quantum encoder. Returns (comp_len, true) or (0, false).
encode_quantum:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let p @ abi.s0, slen @ abi.s1, fac_idx @ abi.s2, cur_fac @ abi.s3, best_score @ abi.s4

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src: u64, dst: u64, dcap: u64, fac_buf: u64, cand_buf: u64, tier_scr: u64, tier_scr_len: u64, best_tier: u64, best_fac: u64, best_qf: u64, best_len: u64, num_facs: u64, cand_facs: u32[4], effort: u64, lam: u64, cand_src: u64, cand_hb: u64, cand_hp: u64, cand_base_qf: u64, fac_wt: u64, init_rep3: u32[3], init_rep7: u32[7], trial_rep3: u32[3], trial_rep7: u32[7], win_rep3: u32[3], win_rep7: u32[7], qf_tmp: u32, _pad0: u32, sub_params: u8[104]), align 16
			p := a0
			slen = mem64[p + EndeavorParams.src_len]
			t0 = mem64[p + EndeavorParams.out_qh]
			if t0 == 0 then
				goto .eq_fail
			end

			t0 = mem64[p + EndeavorParams.dst]
			mem64[stack + frame.dst] = t0
			t1 = mem64[p + EndeavorParams.dst_cap]
			mem64[stack + frame.dcap] = t1

			// Empty quantum -> RAW 0 bytes
			if slen == 0 then
				t1 = mem64[p + EndeavorParams.out_qh]
				t0 = fmt.TIER_RAW
				mem8[t1 + fmt.QuantumHeader.tier_id] = t0
				t0 = fmt.FACADE_NONE
				mem8[t1 + fmt.QuantumHeader.facade_id] = t0
				mem8[t1 + fmt.QuantumHeader.qflags] = t0
				mem8[t1 + fmt.QuantumHeader._pad] = t0
				mem32[t1 + fmt.QuantumHeader.comp_len] = t0
				r0 = 0
				r1 = 1
				goto .eq_done
			end

			t0 = mem64[p + EndeavorParams.src]
			if t0 == 0 then
				goto .eq_fail
			end
			mem64[stack + frame.src] = t0
			t1 = mem64[stack + frame.dst]
			if t1 == 0 then
				goto .eq_fail
			end

			// Validate facade_hint (0..10 or 0xFF)
			t0 = mem32[p + EndeavorParams.facade_hint]
			if t0 >u fmt.FACADE_BCN_16B then
				if t0 ~= FACADE_AUTO then
					goto .eq_fail
				end
			end

			// Validate scratch
			t0 = mem64[p + EndeavorParams.scratch]
			if t0 == 0 then
				goto .eq_fail
			end
			a0 := slen
			invoke enc_scratch_size
			t1 = mem64[p + EndeavorParams.scratch_len]
			if t1 <u r0 then
				goto .eq_fail
			end

			// Step 1: O(n) constant-byte check -> TIER_RLE (1 byte)
			a0 = mem64[stack + frame.src]
			a1 := slen
			invoke _is_constant
			if r0 ~= 0 then
				t0 = mem64[stack + frame.dcap]
				if t0 <u 1 then
					goto .eq_fail
				end
				t0 = mem64[stack + frame.src]
				t1 = mem8[t0]
				t0 = mem64[stack + frame.dst]
				mem8[t0] = t1
				t1 = mem64[p + EndeavorParams.out_qh]
				t0 = fmt.TIER_RLE
				mem8[t1 + fmt.QuantumHeader.tier_id] = t0
				t0 = fmt.FACADE_NONE
				mem8[t1 + fmt.QuantumHeader.facade_id] = t0
				mem8[t1 + fmt.QuantumHeader.qflags] = t0
				mem8[t1 + fmt.QuantumHeader._pad] = t0
				t0 = 1
				mem32[t1 + fmt.QuantumHeader.comp_len] = t0
				r0 = 1
				r1 = 1
				goto .eq_done
			end

			// Partition scratch: fac_buf | cand_buf | tier_scr
			t0 = mem64[p + EndeavorParams.scratch]
			mem64[stack + frame.fac_buf] = t0
			t1 := slen
			t1 += 15
			t1 &= -16
			t0 += t1
			mem64[stack + frame.cand_buf] = t0
			t1 := slen
			t1 += 128
			t1 &= -16
			t0 += t1
			mem64[stack + frame.tier_scr] = t0
			t1 = mem64[p + EndeavorParams.scratch]
			a0 = mem64[p + EndeavorParams.scratch_len]
			t1 += a0
			t1 -= t0
			mem64[stack + frame.tier_scr_len] = t1

			// Effort (default 5 if 0, clamp 1..9) & lambda
			t0 = mem32[p + EndeavorParams.effort]
			if t0 == 0 then
				t0 = 5
			elseif t0 >u 9 then
				t0 = 9
			end
			mem64[stack + frame.effort] = t0
			t0 = mem32[p + EndeavorParams.lambda]
			mem64[stack + frame.lam] = t0

			// Load initial rep3 and rep7
			t0 = mem64[p + EndeavorParams.rep3_ptr]
			if t0 ~= 0 then
				t1 = mem32[t0]
				mem32[stack + frame.init_rep3] = t1
				t1 = mem32[t0 + 4]
				mem32[stack + frame.init_rep3 + 4] = t1
				t1 = mem32[t0 + 8]
				mem32[stack + frame.init_rep3 + 8] = t1
			else
				t1 = 1
				mem32[stack + frame.init_rep3] = t1
				t1 = 4
				mem32[stack + frame.init_rep3 + 4] = t1
				t1 = 8
				mem32[stack + frame.init_rep3 + 8] = t1
			end

			t0 = mem64[p + EndeavorParams.rep7_ptr]
			if t0 ~= 0 then
				a0 = 0
				while a0 <u 7 do
					a1 := a0
					a1 <<= 2
					t1 = mem32[t0 + a1]
					addr_stack @a2, frame.init_rep7
					mem32[a2 + a1] = t1
					a0 += 1
				end
			else
				t1 = 1
				mem32[stack + frame.init_rep7] = t1
				t1 = 4
				mem32[stack + frame.init_rep7 + 4] = t1
				t1 = 8
				mem32[stack + frame.init_rep7 + 8] = t1
				t1 = 12
				mem32[stack + frame.init_rep7 + 12] = t1
				t1 = 16
				mem32[stack + frame.init_rep7 + 16] = t1
				t1 = 24
				mem32[stack + frame.init_rep7 + 20] = t1
				t1 = 32
				mem32[stack + frame.init_rep7 + 24] = t1
			end

			// Step 2: Build candidate facade list
			t0 = mem32[p + EndeavorParams.facade_hint]
			if t0 ~= FACADE_AUTO then
				mem32[stack + frame.cand_facs] = t0
				t1 = 1
				mem64[stack + frame.num_facs] = t1
			else
				t0 = fmt.FACADE_NONE
				mem32[stack + frame.cand_facs] = t0
				t1 = 1
				mem64[stack + frame.num_facs] = t1
				a0 = mem64[stack + frame.src]
				a1 := slen
				invoke _probe_facade
				if r0 ~= 0 then
					mem32[stack + frame.cand_facs + 4] = r0
					t1 = 2
					if r1 ~= 0 then
						mem32[stack + frame.cand_facs + 8] = r1
						t1 = 3
					end
					mem64[stack + frame.num_facs] = t1
				end
			end

			// Step 3: Initialize baseline best = RAW (weight = 0, score = slen)
			best_score := slen
			t0 = fmt.TIER_RAW
			mem64[stack + frame.best_tier] = t0
			t0 = fmt.FACADE_NONE
			mem64[stack + frame.best_fac] = t0
			mem64[stack + frame.best_qf] = t0
			mem64[stack + frame.best_len] = slen

			// Loop over candidate facades
			fac_idx = 0
			while fac_idx <u 3 do
				t0 = mem64[stack + frame.num_facs]
				if fac_idx >=u t0 then
					break
				end
				t0 := fac_idx
				t0 <<= 2
				addr_stack @t1, frame.cand_facs
				cur_fac = mem32[t1 + t0]

				if cur_fac == fmt.FACADE_NONE then
					t0 = mem64[stack + frame.src]
					mem64[stack + frame.cand_src] = t0
					t0 = mem64[p + EndeavorParams.hist_base]
					mem64[stack + frame.cand_hb] = t0
					t0 = mem64[p + EndeavorParams.hist_pos]
					mem64[stack + frame.cand_hp] = t0
					t0 = 0
					mem64[stack + frame.cand_base_qf] = t0
					mem64[stack + frame.fac_wt] = t0
				else
					// Transform src -> fac_buf; force RESET_HISTORY per spec §1
					addr_stack @a0, frame.sub_params
					t0 = mem64[stack + frame.src]
					mem64[a0 + fac.FacadeParams.src] = t0
					mem64[a0 + fac.FacadeParams.len] = slen
					t0 = mem64[stack + frame.fac_buf]
					mem64[a0 + fac.FacadeParams.dst] = t0
					mem32[a0 + fac.FacadeParams.facade_id] = cur_fac
					t0 = mem32[p + EndeavorParams.start_ip]
					mem32[a0 + fac.FacadeParams.start_ip] = t0
					invoke fac.encode
					if r0 == 0 then
						fac_idx += 1
						continue
					end
					t0 = mem64[stack + frame.fac_buf]
					mem64[stack + frame.cand_src] = t0
					mem64[stack + frame.cand_hb] = t0
					t0 = 0
					mem64[stack + frame.cand_hp] = t0
					t0 = fmt.QFLAG_RESET_HISTORY
					mem64[stack + frame.cand_base_qf] = t0
					t0 = 1
					mem64[stack + frame.fac_wt] = t0
				end

				// --- Candidate A: AquaJet (Tier 2) ---
				t0 = mem32[stack + frame.init_rep3]
				mem32[stack + frame.trial_rep3] = t0
				t0 = mem32[stack + frame.init_rep3 + 4]
				mem32[stack + frame.trial_rep3 + 4] = t0
				t0 = mem32[stack + frame.init_rep3 + 8]
				mem32[stack + frame.trial_rep3 + 8] = t0

				addr_stack @a0, frame.sub_params
				t0 = mem64[stack + frame.cand_src]
				mem64[a0 + aj.AquaJetParams.src] = t0
				mem64[a0 + aj.AquaJetParams.src_len] = slen
				t0 = mem64[stack + frame.cand_buf]
				mem64[a0 + aj.AquaJetParams.dst] = t0
				t0 := slen
				t0 += 64
				mem64[a0 + aj.AquaJetParams.dst_cap] = t0
				t0 = mem64[stack + frame.tier_scr]
				mem64[a0 + aj.AquaJetParams.scratch] = t0
				t0 = mem64[stack + frame.tier_scr_len]
				mem64[a0 + aj.AquaJetParams.scratch_len] = t0
				t0 = mem64[stack + frame.cand_hb]
				mem64[a0 + aj.AquaJetParams.hist_base] = t0
				t0 = mem64[stack + frame.cand_hp]
				mem64[a0 + aj.AquaJetParams.hist_pos] = t0
				if cur_fac == fmt.FACADE_NONE then
					addr_stack @t0, frame.trial_rep3
				else
					t0 = 0
				end
				mem64[a0 + aj.AquaJetParams.rep_ptr] = t0
				invoke aj.encode_quantum
				if r1 ~= 0 then
					if r0 <u slen then
						t0 = mem64[stack + frame.dcap]
						if r0 <=u t0 then
							mem64[stack + frame.sub_params] = r0
							a0 := r0
							a1 := slen
							a2 = mem64[stack + frame.lam]
							a3 = mem64[stack + frame.fac_wt]
							a3 += WEIGHT_AQUA_JET
							invoke _rd_score
							if r0 <u best_score then
								best_score := r0
								t0 = mem64[stack + frame.sub_params]
								mem64[stack + frame.best_len] = t0
								t1 = fmt.TIER_AQUA_JET
								mem64[stack + frame.best_tier] = t1
								mem64[stack + frame.best_fac] = cur_fac
								t1 = mem64[stack + frame.cand_base_qf]
								mem64[stack + frame.best_qf] = t1
								a0 = mem64[stack + frame.dst]
								a1 = mem64[stack + frame.cand_buf]
								a2 := t0
								invoke _copy_bytes
								t0 = mem32[stack + frame.trial_rep3]
								mem32[stack + frame.win_rep3] = t0
								t0 = mem32[stack + frame.trial_rep3 + 4]
								mem32[stack + frame.win_rep3 + 4] = t0
								t0 = mem32[stack + frame.trial_rep3 + 8]
								mem32[stack + frame.win_rep3 + 8] = t0
							end
						end
					end
				end

				// --- Candidate B: WaterGun (Tier 3) ---
				t0 = mem32[stack + frame.init_rep3]
				mem32[stack + frame.trial_rep3] = t0
				t0 = mem32[stack + frame.init_rep3 + 4]
				mem32[stack + frame.trial_rep3 + 4] = t0
				t0 = mem32[stack + frame.init_rep3 + 8]
				mem32[stack + frame.trial_rep3 + 8] = t0
				t0 = 0
				mem32[stack + frame.qf_tmp] = t0

				addr_stack @a0, frame.sub_params
				t0 = mem64[stack + frame.cand_src]
				mem64[a0 + wg.WaterGunParams.src] = t0
				mem64[a0 + wg.WaterGunParams.src_len] = slen
				t0 = mem64[stack + frame.cand_buf]
				mem64[a0 + wg.WaterGunParams.dst] = t0
				t0 := slen
				t0 += 64
				mem64[a0 + wg.WaterGunParams.dst_cap] = t0
				t0 = mem64[stack + frame.tier_scr]
				mem64[a0 + wg.WaterGunParams.scratch] = t0
				t0 = mem64[stack + frame.tier_scr_len]
				mem64[a0 + wg.WaterGunParams.scratch_len] = t0
				t0 = mem64[stack + frame.cand_hb]
				mem64[a0 + wg.WaterGunParams.hist_base] = t0
				t0 = mem64[stack + frame.cand_hp]
				mem64[a0 + wg.WaterGunParams.hist_pos] = t0
				if cur_fac == fmt.FACADE_NONE then
					addr_stack @t0, frame.trial_rep3
				else
					t0 = 0
				end
				mem64[a0 + wg.WaterGunParams.rep_ptr] = t0
				t0 = mem64[stack + frame.effort]
				mem32[a0 + wg.WaterGunParams.effort] = t0
				t0 = 0
				mem32[a0 + wg.WaterGunParams._pad] = t0
				addr_stack @t0, frame.qf_tmp
				mem64[a0 + wg.WaterGunParams.qflags_out] = t0
				invoke wg.encode_quantum
				if r1 ~= 0 then
					if r0 <u slen then
						t0 = mem64[stack + frame.dcap]
						if r0 <=u t0 then
							mem64[stack + frame.sub_params] = r0
							a0 := r0
							a1 := slen
							a2 = mem64[stack + frame.lam]
							a3 = mem64[stack + frame.fac_wt]
							a3 += WEIGHT_WATER_GUN
							invoke _rd_score
							if r0 <u best_score then
								best_score := r0
								t0 = mem64[stack + frame.sub_params]
								mem64[stack + frame.best_len] = t0
								t1 = fmt.TIER_WATER_GUN
								mem64[stack + frame.best_tier] = t1
								mem64[stack + frame.best_fac] = cur_fac
								t1 = mem64[stack + frame.cand_base_qf]
								mem64[stack + frame.best_qf] = t1
								a0 = mem64[stack + frame.dst]
								a1 = mem64[stack + frame.cand_buf]
								a2 := t0
								invoke _copy_bytes
								t0 = mem32[stack + frame.trial_rep3]
								mem32[stack + frame.win_rep3] = t0
								t0 = mem32[stack + frame.trial_rep3 + 4]
								mem32[stack + frame.win_rep3 + 4] = t0
								t0 = mem32[stack + frame.trial_rep3 + 8]
								mem32[stack + frame.win_rep3 + 8] = t0
							end
						end
					end
				end

				// --- Candidate C: ViceGrip (Tier 4) ---
				t0 = mem32[stack + frame.init_rep3]
				mem32[stack + frame.trial_rep3] = t0
				t0 = mem32[stack + frame.init_rep3 + 4]
				mem32[stack + frame.trial_rep3 + 4] = t0
				t0 = mem32[stack + frame.init_rep3 + 8]
				mem32[stack + frame.trial_rep3 + 8] = t0
				t0 = 0
				mem32[stack + frame.qf_tmp] = t0

				addr_stack @a0, frame.sub_params
				t0 = mem64[stack + frame.cand_src]
				mem64[a0 + vg.ViceGripParams.src] = t0
				mem64[a0 + vg.ViceGripParams.src_len] = slen
				t0 = mem64[stack + frame.cand_buf]
				mem64[a0 + vg.ViceGripParams.dst] = t0
				t0 := slen
				t0 += 64
				mem64[a0 + vg.ViceGripParams.dst_cap] = t0
				t0 = mem64[stack + frame.tier_scr]
				mem64[a0 + vg.ViceGripParams.scratch] = t0
				t0 = mem64[stack + frame.tier_scr_len]
				mem64[a0 + vg.ViceGripParams.scratch_len] = t0
				t0 = mem64[stack + frame.cand_hb]
				mem64[a0 + vg.ViceGripParams.hist_base] = t0
				t0 = mem64[stack + frame.cand_hp]
				mem64[a0 + vg.ViceGripParams.hist_pos] = t0
				if cur_fac == fmt.FACADE_NONE then
					addr_stack @t0, frame.trial_rep3
				else
					t0 = 0
				end
				mem64[a0 + vg.ViceGripParams.rep_ptr] = t0
				t0 = mem64[stack + frame.effort]
				mem32[a0 + vg.ViceGripParams.effort] = t0
				t0 = 0
				mem32[a0 + vg.ViceGripParams.qflags] = t0
				addr_stack @t0, frame.qf_tmp
				mem64[a0 + vg.ViceGripParams.qflags_out] = t0
				invoke vg.encode_quantum
				if r1 ~= 0 then
					if r0 <u slen then
						t0 = mem64[stack + frame.dcap]
						if r0 <=u t0 then
							mem64[stack + frame.sub_params] = r0
							a0 := r0
							a1 := slen
							a2 = mem64[stack + frame.lam]
							a3 = mem64[stack + frame.fac_wt]
							a3 += WEIGHT_VICE_GRIP
							invoke _rd_score
							if r0 <u best_score then
								best_score := r0
								t0 = mem64[stack + frame.sub_params]
								mem64[stack + frame.best_len] = t0
								t1 = fmt.TIER_VICE_GRIP
								mem64[stack + frame.best_tier] = t1
								mem64[stack + frame.best_fac] = cur_fac
								t1 = mem32[stack + frame.qf_tmp]
								t1 &= 1
								a0 = mem64[stack + frame.cand_base_qf]
								t1 |= a0
								mem64[stack + frame.best_qf] = t1
								a0 = mem64[stack + frame.dst]
								a1 = mem64[stack + frame.cand_buf]
								a2 := t0
								invoke _copy_bytes
								t0 = mem32[stack + frame.trial_rep3]
								mem32[stack + frame.win_rep3] = t0
								t0 = mem32[stack + frame.trial_rep3 + 4]
								mem32[stack + frame.win_rep3 + 4] = t0
								t0 = mem32[stack + frame.trial_rep3 + 8]
								mem32[stack + frame.win_rep3 + 8] = t0
							end
						end
					end
				end

				// --- Candidate D: CrabHammer (Tier 5, when effort >= 5) ---
				t0 = mem64[stack + frame.effort]
				if t0 >=u 5 then
					a0 = 0
					while a0 <u 7 do
						a1 := a0
						a1 <<= 2
						addr_stack @a2, frame.init_rep7
						t1 = mem32[a2 + a1]
						addr_stack @a3, frame.trial_rep7
						mem32[a3 + a1] = t1
						a0 += 1
					end
					t0 = 0
					mem32[stack + frame.qf_tmp] = t0

					addr_stack @a0, frame.sub_params
					t0 = mem64[stack + frame.cand_src]
					mem64[a0 + chm.CrabHammerParams.src] = t0
					mem64[a0 + chm.CrabHammerParams.src_len] = slen
					t0 = mem64[stack + frame.cand_buf]
					mem64[a0 + chm.CrabHammerParams.dst] = t0
					t0 := slen
					t0 += 64
					mem64[a0 + chm.CrabHammerParams.dst_cap] = t0
					t0 = mem64[stack + frame.tier_scr]
					mem64[a0 + chm.CrabHammerParams.scratch] = t0
					t0 = mem64[stack + frame.tier_scr_len]
					mem64[a0 + chm.CrabHammerParams.scratch_len] = t0
					t0 = mem64[stack + frame.cand_hb]
					mem64[a0 + chm.CrabHammerParams.hist_base] = t0
					t0 = mem64[stack + frame.cand_hp]
					mem64[a0 + chm.CrabHammerParams.hist_pos] = t0
					if cur_fac == fmt.FACADE_NONE then
						addr_stack @t0, frame.trial_rep7
					else
						t0 = 0
					end
					mem64[a0 + chm.CrabHammerParams.rep_ptr] = t0
					t0 = mem64[stack + frame.effort]
					mem32[a0 + chm.CrabHammerParams.effort] = t0
					t0 = 0
					mem32[a0 + chm.CrabHammerParams.qflags] = t0
					addr_stack @t0, frame.qf_tmp
					mem64[a0 + chm.CrabHammerParams.qflags_out] = t0
					invoke chm.encode_quantum
					if r1 ~= 0 then
						if r0 <u slen then
							t0 = mem64[stack + frame.dcap]
							if r0 <=u t0 then
								mem64[stack + frame.sub_params] = r0
								a0 := r0
								a1 := slen
								a2 = mem64[stack + frame.lam]
								a3 = mem64[stack + frame.fac_wt]
								a3 += WEIGHT_CRAB_HAMMER
								invoke _rd_score
								if r0 <u best_score then
									best_score := r0
									t0 = mem64[stack + frame.sub_params]
									mem64[stack + frame.best_len] = t0
									t1 = fmt.TIER_CRAB_HAMMER
									mem64[stack + frame.best_tier] = t1
									mem64[stack + frame.best_fac] = cur_fac
									t1 = mem32[stack + frame.qf_tmp]
									t1 &= 15
									a0 = mem64[stack + frame.cand_base_qf]
									t1 |= a0
									mem64[stack + frame.best_qf] = t1
									a0 = mem64[stack + frame.dst]
									a1 = mem64[stack + frame.cand_buf]
									a2 := t0
									invoke _copy_bytes
									a0 = 0
									while a0 <u 7 do
										a1 := a0
										a1 <<= 2
										addr_stack @a2, frame.trial_rep7
										t1 = mem32[a2 + a1]
										addr_stack @a3, frame.win_rep7
										mem32[a3 + a1] = t1
										a0 += 1
									end
								end
							end
						end
					end
				end

				fac_idx += 1
			end

			// Finalize winning tier
			t0 = mem64[stack + frame.best_tier]
			if t0 == fmt.TIER_RAW then
				t1 = mem64[stack + frame.dcap]
				if slen >u t1 then
					goto .eq_fail
				end
				a0 = mem64[stack + frame.dst]
				a1 = mem64[stack + frame.src]
				a2 := slen
				invoke _copy_bytes
			else
				// Persist winning repeat offsets if facade == NONE
				t1 = mem64[stack + frame.best_fac]
				if t1 == fmt.FACADE_NONE then
					if t0 == fmt.TIER_CRAB_HAMMER then
						t1 = mem64[p + EndeavorParams.rep7_ptr]
						if t1 ~= 0 then
							a0 = 0
							while a0 <u 7 do
								a1 := a0
								a1 <<= 2
								addr_stack @a2, frame.win_rep7
								a3 = mem32[a2 + a1]
								mem32[t1 + a1] = a3
								a0 += 1
							end
						end
					else
						t1 = mem64[p + EndeavorParams.rep3_ptr]
						if t1 ~= 0 then
							a0 = mem32[stack + frame.win_rep3]
							mem32[t1] = a0
							a0 = mem32[stack + frame.win_rep3 + 4]
							mem32[t1 + 4] = a0
							a0 = mem32[stack + frame.win_rep3 + 8]
							mem32[t1 + 8] = a0
						end
					end
				end
			end

			// Fill *out_qh
			t1 = mem64[p + EndeavorParams.out_qh]
			t0 = mem64[stack + frame.best_tier]
			mem8[t1 + fmt.QuantumHeader.tier_id] = t0
			t0 = mem64[stack + frame.best_fac]
			mem8[t1 + fmt.QuantumHeader.facade_id] = t0
			t0 = mem64[stack + frame.best_qf]
			mem8[t1 + fmt.QuantumHeader.qflags] = t0
			t0 = 0
			mem8[t1 + fmt.QuantumHeader._pad] = t0
			t0 = mem64[stack + frame.best_len]
			mem32[t1 + fmt.QuantumHeader.comp_len] = t0

			r0 := t0
			r1 = 1
			goto .eq_done

			.eq_fail:
			r0 = 0
			r1 = 0
			.eq_done:
		end
		ret
	end

end
