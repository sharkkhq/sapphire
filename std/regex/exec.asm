// std/regex/exec.asm — Layer 1: Multi-Engine Meta-Regex Execution Engine
// Engines: SIMD Prefilters + Forward/Reverse Hybrid Lazy DFA + Windowed Sparse-Set PikeVM
// Dependencies: std/regex/types.asm, std/simd/scan.asm (Layer 0 structs only; 0 bytes emitted on import)
// Regions:
//   rodata — 8-byte bit-mask lookup table
//   text   — GP-only portable 6-ABI, pin-safe execution engine

module_version 1, 0, 0

import "types.asm" as ty
import "../simd/scan.asm" as scan

// ============================================================================
// Internal Constants & Stack Argument Structs (0 bytes emitted)
// ============================================================================

_EX_DEFAULT_BUDGET = 262144
_EX_MIN_STATES     = 64
_EX_MAX_FLUSHES    = 4
_EX_DFA_THRASH     = 5      // returned negated (-5) when DFA flushes > 4
_EX_FNV_BASIS      = 2166136261
_EX_FNV_PRIME      = 16777619

// Internal parameter block for _pike_run (32 bytes, caller-stack allocated)
struct _PikeReq, layout=c
	inp:       u64   // +0  *RegexInput
	out_slots: u64   // +8  *i64 (nullable when is_match/find fallback)
	start_pos: u64   // +16 search start byte offset
	end_limit: u64   // +24 search end byte offset (<= hay_len)
	anchored:  u64   // +32 0 = unanchored, 1 = anchored
end
assert _PikeReq.SIZE == 40

// Internal parameter block for _pike_eps (40 bytes, caller-stack allocated)
struct _PikeEpsReq, layout=c
	dst_ids:   u64   // +0  *u32
	dst_slots: u64   // +8  *i64
	out_slots: u64   // +16 *i64 (nullable)
	pos:       u64   // +24 current byte position
	flags_pk:  u64   // +32 prev_flags | (next_flags << 8)
end
assert _PikeEpsReq.SIZE == 40

// ============================================================================
// Callback Contracts (for invoke_ind)
// ============================================================================

contract _cb_alloc
	callback
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract _cb_realloc
		callback
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile_gp, flags
			stack_net 0
		end

		contract _cb_free
			callback
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   none
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			contract _cb_scan3
				callback
					inputs    abi.arg0, abi.arg1, abi.arg2
					outputs   abi.ret0, abi.ret1
					clobbers  abi.volatile_gp, flags
					stack_net 0
				end

				contract _cb_scan4
					callback
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs   abi.ret0, abi.ret1
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					// ============================================================================
					// Public Contracts
					// ============================================================================

					// hydro: function cache_new(re: *const u8, dfa_budget_bytes: usize): *u8
					contract cache_new
						inputs    abi.arg0, abi.arg1
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					// hydro: function cache_free(cache: *u8)
					contract cache_free
						inputs    abi.arg0
						outputs   none
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					// hydro: function is_match(re: *const u8, cache: *u8, inp: *RegexInput): i64
					contract is_match
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					// hydro: function find(re: *const u8, cache: *u8, inp: *RegexInput, out: *RegexMatch): i64
					contract find
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					// hydro: function captures(re: *const u8, cache: *u8, inp: *RegexInput, out_slots: *i64): i64
					contract captures
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					// ============================================================================
					// Internal Contracts
					// ============================================================================

					contract _ex_alloc
						inputs    abi.arg0, abi.arg1
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					contract _ex_free
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   none
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					contract _ex_realloc
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					contract _ex_zero
						inputs    abi.arg0, abi.arg1
						outputs   none
						clobbers  abi.volatile_gp, flags
						stack_max 0
						stack_net 0
					end

					contract _ex_copy
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   none
						clobbers  abi.volatile_gp, flags
						stack_max 0
						stack_net 0
					end

					contract _ex_udiv
						inputs    abi.arg0, abi.arg1
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_max 0
						stack_net 0
					end

					contract _ex_is_word
						inputs    abi.arg0
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_max 0
						stack_net 0
					end

					contract _ex_eval_look
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_max 0
						stack_net 0
					end

					contract _ex_byte_accepts
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_max 0
						stack_net 0
					end

					contract _ex_next_gen
						inputs    abi.arg0
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					contract _ex_ensure_eps
						inputs    abi.arg0, abi.arg1
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					contract _ex_ensure_tmp
						inputs    abi.arg0, abi.arg1
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					contract _dfa_init
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					contract _dfa_free
						inputs    abi.arg0, abi.arg1
						outputs   none
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					contract _dfa_reset
						inputs    abi.arg0, abi.arg1
						outputs   none
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					contract _dfa_intern
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					contract _dfa_get_start
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					contract _dfa_step
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					contract _dfa_try_accel
						inputs    abi.arg0, abi.arg1, abi.arg2
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					contract _dfa_run_fwd
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					contract _dfa_run_rev
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					contract _pike_ensure
						inputs    abi.arg0
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					contract _pike_ensure_eps
						inputs    abi.arg0, abi.arg1
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					contract _pike_eps
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					contract _pike_run
						inputs    abi.arg0, abi.arg1
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					contract _pref_teddy_verify
						inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_net 0
					end

					contract _ex_charge_fuel
						inputs    abi.arg0, abi.arg1
						outputs   abi.ret0
						clobbers  abi.volatile_gp, flags
						stack_max 0
						stack_net 0
					end

					// ============================================================================
					// Region rodata: Bit-Mask Lookup Table (8 bytes)
					// ============================================================================

					region rodata, align=16
					_bit_mask8:
						byte 1, 2, 4, 8, 16, 32, 64, 128
					end

					// ============================================================================
					// Region text: Layer 1 GP-Only Portable 6-ABI Execution Engine
					// ============================================================================

					region text, align=16

					// ---- Local Allocator & Memory Utilities ----

					align 4
					_ex_alloc:
						do
							let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, fn @ abi.t0
							fn = mem64[a0 + ty.RegexConfig.alloc_fn]
							if fn == 0 then
								r0 = 0
								ret
							end
							frame save abi.lr, align 16
								a0 = mem64[a0 + ty.RegexConfig.alloc_ctx]
								invoke_ind @fn // advise:contract _cb_alloc
							end
							ret
						end

					align 4
					_ex_free:
						do
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, fn @ abi.t0
							if a1 == 0 then
								ret
							end
							fn = mem64[a0 + ty.RegexConfig.free_fn]
							if fn == 0 then
								ret
							end
							frame save abi.lr, align 16
								a0 = mem64[a0 + ty.RegexConfig.alloc_ctx]
								invoke_ind @fn // advise:contract _cb_free
							end
							ret
						end

					align 4
					_ex_realloc:
						do
							let re @ abi.s0, oldp @ abi.s1, oldsz @ abi.s2, newsz @ abi.s3, newp @ abi.s4
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let r0 @ abi.ret0, fn @ abi.t0
							fn = mem64[a0 + ty.RegexConfig.realloc_fn]
							if fn ~= 0 then
								frame save abi.lr, align 16
									a0 = mem64[a0 + ty.RegexConfig.alloc_ctx]
									invoke_ind @fn // advise:contract _cb_realloc
								end
								ret
							end
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
								re    := a0
								oldp  := a1
								oldsz := a2
								newsz := a3
								a0 := re
								a1 := newsz
								invoke _ex_alloc
								newp := r0
								if newp == 0 then
									r0 = 0
									goto .done
								end
								if oldp ~= 0 then
									a2 := oldsz
									if newsz <u oldsz then
										a2 := newsz
									end
									a0 := newp
									a1 := oldp
									invoke _ex_copy
									a0 := re
									a1 := oldp
									a2 := oldsz
									invoke _ex_free
								end
								r0 := newp
								.done:
							end
							ret
						end

					align 4
					_ex_zero:
						do
							let p @ abi.arg0, n @ abi.arg1, i @ abi.t0, z @ abi.t1
							z = 0
							i = 0
							while n >=u 8 do
								mem64[p + i] = z
								i += 8
								n -= 8
							end
							while n >u 0 do
								mem8[p + i] = z
								i += 1
								n -= 1
							end
							ret
						end

					align 4
					_ex_copy:
						do
							let dst @ abi.arg0, src @ abi.arg1, n @ abi.arg2
							let i @ abi.t0, v @ abi.t1
							i = 0
							while n >=u 8 do
								v = mem64[src + i]
								mem64[dst + i] = v
								i += 8
								n -= 8
							end
							while n >u 0 do
								v = mem8[src + i]
								mem8[dst + i] = v
								i += 1
								n -= 1
							end
							ret
						end

					// Portable unsigned 64-bit integer division: num / den (den != 0)
					align 4
					_ex_udiv:
						do
							let num @ abi.arg0, den @ abi.arg1, r0 @ abi.ret0
							let q @ abi.t0, rem @ abi.t1, bit @ abi.arg2, tmp @ abi.arg3
							if den == 0 then
								r0 = 0
								ret
							end
							if num <u den then
								r0 = 0
								ret
							end
							// Shift den left until highest possible without exceeding num
							bit = 1
							tmp := num
							tmp >>= 1
							while den <=u tmp do
								den <<= 1
								bit <<= 1
							end
							q = 0
							rem := num
							while bit ~= 0 do
								if rem >=u den then
									rem -= den
									q |= bit
								end
								den >>= 1
								bit >>= 1
							end
							r0 := q
							ret
						end

					// ---- Character & Look-Assertion Helpers ----

					// Returns 1 if byte is ASCII word [0-9A-Za-z_], else 0
					align 4
					_ex_is_word:
						do
							let cbyte @ abi.arg0, r0 @ abi.ret0
							if cbyte >=u 48 then
								if cbyte <=u 57 then
									r0 = 1
									ret
								end
							end
							if cbyte >=u 65 then
								if cbyte <=u 90 then
									r0 = 1
									ret
								end
							end
							if cbyte == 95 then
								r0 = 1
								ret
							end
							if cbyte >=u 97 then
								if cbyte <=u 122 then
									r0 = 1
									ret
								end
							end
							r0 = 0
							ret
						end

					// Evaluates LookKind(a0) given left_flags(a1) and right_flags(a2)
					// flags: bit0=is_word, bit1=is_lf, bit2=is_boundary (SOI for left, EOI for right)
					align 4
					_ex_eval_look:
						do
							let kind @ abi.arg0, lf @ abi.arg1, rf @ abi.arg2
							let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
							if kind == ty.LookKind.SOI then
								t0 := lf
								t0 &= 4
								if t0 ~= 0 then
									r0 = 1
								else
									r0 = 0
								end
								ret
							end
							if kind == ty.LookKind.EOI then
								t0 := rf
								t0 &= 4
								if t0 ~= 0 then
									r0 = 1
								else
									r0 = 0
								end
								ret
							end
							if kind == ty.LookKind.BOL_M then
								t0 := lf
								t0 &= 6
								if t0 ~= 0 then
									r0 = 1
								else
									r0 = 0
								end
								ret
							end
							if kind == ty.LookKind.EOL_M then
								t0 := rf
								t0 &= 6
								if t0 ~= 0 then
									r0 = 1
								else
									r0 = 0
								end
								ret
							end
							if kind == ty.LookKind.WB then
								t0 := lf
								t0 &= 1
								t1 := rf
								t1 &= 1
								if t0 ~= t1 then
									r0 = 1
								else
									r0 = 0
								end
								ret
							end
							if kind == ty.LookKind.NWB then
								t0 := lf
								t0 &= 1
								t1 := rf
								t1 &= 1
								if t0 == t1 then
									r0 = 1
								else
									r0 = 0
								end
								ret
							end
							r0 = 0
							ret
						end

					// Checks if NfaState(a1: *NfaState) with op BYTE or BITSET accepts byte cbyte(a2), given re(a0)
					align 4
					_ex_byte_accepts:
						do
							let re @ abi.arg0, st @ abi.arg1, cbyte @ abi.arg2
							let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1, aux @ abi.arg3
							t0 = mem8[st + ty.NfaState.op]
							aux:32 = mem32[st + ty.NfaState.aux]
							if t0 == ty.NfaOp.BYTE then
								t0 := aux
								t0 &= 0xff
								t1 := aux
								t1 >>= 8
								t1 &= 0xff
								if cbyte >=u t0 then
									if cbyte <=u t1 then
										r0 = 1
										ret
									end
								end
								r0 = 0
								ret
							end
							if t0 == ty.NfaOp.BITSET then
								t0 = mem64[re + ty.RegexObj.bitsets_ptr]
								aux <<= 5
								t0 += aux
								t1 := cbyte
								t1 >>= 3
								t0 = mem8[t0 + t1]
								addr @t1, _bit_mask8
								aux := cbyte
								aux &= 7
								t1 = mem8[t1 + aux]
								t0 &= t1
								if t0 ~= 0 then
									r0 = 1
								else
									r0 = 0
								end
								ret
							end
							r0 = 0
							ret
						end

					// Decrements inp.fuel (if != 0) by cost(a1). Returns 1 if OK, 0 if exhausted (sets fuel=0).
					align 4
					_ex_charge_fuel:
						do
							let inp @ abi.arg0, cost @ abi.arg1, r0 @ abi.ret0, fl @ abi.t0
							fl = mem64[inp + ty.RegexInput.fuel]
							if fl == 0 then
								r0 = 1
								ret
							end
							if fl <=u cost then
								fl = 0
								mem64[inp + ty.RegexInput.fuel] = fl
								r0 = 0
								ret
							end
							fl -= cost
							mem64[inp + ty.RegexInput.fuel] = fl
							r0 = 1
							ret
						end

					// ---- Scratch Buffer Helpers ----

					// Advances cache.cur_gen; zeroes vis_gen on 32-bit wraparound. Returns new cur_gen.
					align 4
					_ex_next_gen:
						do
							let cache @ abi.s0, a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, g @ abi.t0
							g:32 = mem32[a0 + ty.RegexCacheObj.cur_gen]
							g += 1
							g:32 = g:32
							if g ~= 0 then
								mem32[a0 + ty.RegexCacheObj.cur_gen] = g:32
								r0 := g
								ret
							end
							frame save abi.lr, abi.s0, align 16
								cache := a0
								a0 = mem64[cache + ty.RegexCacheObj.vis_gen]
								a1:32 = mem32[cache + ty.RegexCacheObj.vis_cap]
								a1 <<= 2
								invoke _ex_zero
								g = 1
								mem32[cache + ty.RegexCacheObj.cur_gen] = g:32
								r0 = 1
							end
							ret
						end

					// Ensures cache.eps_stk holds at least need(a1) u32 entries. Returns 1 ok, 0 OOM.
					align 4
					_ex_ensure_eps:
						do
							let cache @ abi.s0, need @ abi.s1, ncap @ abi.s2
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let r0 @ abi.ret0, t0 @ abi.t0
							t0:32 = mem32[a0 + ty.RegexCacheObj.eps_cap]
							if t0 >=u a1 then
								r0 = 1
								ret
							end
							frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
								cache := a0
								need  := a1
								ncap:32 = mem32[cache + ty.RegexCacheObj.eps_cap]
								if ncap <u 64 then
									ncap = 64
								end
								while ncap <u need do
									ncap <<= 1
								end
								a0 = mem64[cache + ty.RegexCacheObj.re]
								a1 = mem64[cache + ty.RegexCacheObj.eps_stk]
								a2:32 = mem32[cache + ty.RegexCacheObj.eps_cap]
								a2 <<= 2
								a3 := ncap
								a3 <<= 2
								invoke _ex_realloc
								if r0 == 0 then
									goto .done
								end
								mem64[cache + ty.RegexCacheObj.eps_stk] = r0
								mem32[cache + ty.RegexCacheObj.eps_cap] = ncap:32
								r0 = 1
								.done:
							end
							ret
						end

					// Ensures cache.tmp_ids holds at least need(a1) u32 entries. Returns 1 ok, 0 OOM.
					align 4
					_ex_ensure_tmp:
						do
							let cache @ abi.s0, need @ abi.s1, ncap @ abi.s2
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let r0 @ abi.ret0, t0 @ abi.t0
							t0:32 = mem32[a0 + ty.RegexCacheObj.tmp_ids_cap]
							if t0 >=u a1 then
								r0 = 1
								ret
							end
							frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
								cache := a0
								need  := a1
								ncap:32 = mem32[cache + ty.RegexCacheObj.tmp_ids_cap]
								if ncap <u 64 then
									ncap = 64
								end
								while ncap <u need do
									ncap <<= 1
								end
								a0 = mem64[cache + ty.RegexCacheObj.re]
								a1 = mem64[cache + ty.RegexCacheObj.tmp_ids]
								a2:32 = mem32[cache + ty.RegexCacheObj.tmp_ids_cap]
								a2 <<= 2
								a3 := ncap
								a3 <<= 2
								invoke _ex_realloc
								if r0 == 0 then
									goto .done
								end
								mem64[cache + ty.RegexCacheObj.tmp_ids] = r0
								mem32[cache + ty.RegexCacheObj.tmp_ids_cap] = ncap:32
								r0 = 1
								.done:
							end
							ret
						end

					// ============================================================================
					// LazyDfa Lifecycle: _dfa_init, _dfa_free, _dfa_reset
					// ============================================================================

					// _dfa_init(re: *RegexObj, dfa: *LazyDfa, budget: u64) -> 1 ok, 0 OOM
					align 4
					_dfa_init:
						do
							let re @ abi.s0, dfa @ abi.s1, max_st @ abi.s2, hcap @ abi.s3, stride @ abi.s4
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
							let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(budget: u64, icap: u64), align 16
								re  := a0
								dfa := a1
								mem64[stack + frame.budget] = a2
								// Zero LazyDfa struct (128 bytes)
								a0 := dfa
								a1 = ty.LazyDfa.SIZE
								invoke _ex_zero
								stride:32 = mem32[re + ty.RegexObj.stride]
								// per_state = stride * 4 + 48
								t0 := stride
								t0 <<= 2
								t0 += 48
								a0 = mem64[stack + frame.budget]
								a1 := t0
								invoke _ex_udiv
								max_st := r0
								if max_st <u _EX_MIN_STATES then
									max_st = _EX_MIN_STATES
								end
								// Cap max_st so max_st * stride <= DFA_ID_MASK
								movi @t0, ty.DFA_ID_MASK
								a0 := t0
								a1 := stride
								invoke _ex_udiv
								if max_st >u r0 then
									max_st := r0
								end
								// hash_cap = next_pow2(max_st * 2), min 128
								t0 := max_st
								t0 <<= 1
								hcap = 128
								while hcap <u t0 do
									hcap <<= 1
								end
								// ids_cap = max(max_st * 4, 256)
								t0 := max_st
								t0 <<= 2
								if t0 <u 256 then
									t0 = 256
								end
								mem64[stack + frame.icap] = t0
								mem32[dfa + ty.LazyDfa.max_states] = max_st:32
								mem32[dfa + ty.LazyDfa.hash_cap] = hcap:32
								mem32[dfa + ty.LazyDfa.ids_cap] = t0:32
								// Allocate trans: max_st * stride * 4 = (max_st << stride_shift) << 2
								t0 := max_st
								t1:32 = mem32[re + ty.RegexObj.stride_shift]
								while t1 >u 0 do
									t0 <<= 1
									t1 -= 1
								end
								t0 <<= 2
								a0 := re
								a1 := t0
								invoke _ex_alloc
								if r0 == 0 then
									goto .oom
								end
								mem64[dfa + ty.LazyDfa.trans] = r0
								// Allocate meta: max_st * 16
								t0 := max_st
								t0 <<= 4
								a0 := re
								a1 := t0
								invoke _ex_alloc
								if r0 == 0 then
									goto .oom
								end
								mem64[dfa + ty.LazyDfa.meta] = r0
								// Allocate accel: max_st * 8
								t0 := max_st
								t0 <<= 3
								a0 := re
								a1 := t0
								invoke _ex_alloc
								if r0 == 0 then
									goto .oom
								end
								mem64[dfa + ty.LazyDfa.accel] = r0
								// Allocate hash_tbl: hcap * 4
								t0 := hcap
								t0 <<= 2
								a0 := re
								a1 := t0
								invoke _ex_alloc
								if r0 == 0 then
									goto .oom
								end
								mem64[dfa + ty.LazyDfa.hash_tbl] = r0
								// Allocate ids_pool: icap * 4
								t0 = mem64[stack + frame.icap]
								t0 <<= 2
								a0 := re
								a1 := t0
								invoke _ex_alloc
								if r0 == 0 then
									goto .oom
								end
								mem64[dfa + ty.LazyDfa.ids_pool] = r0
								// Reset DFA tables
								a0 := re
								a1 := dfa
								invoke _dfa_reset
								r0 = 1
								goto .done
								.oom:
								a0 := re
								a1 := dfa
								invoke _dfa_free
								r0 = 0
								.done:
							end
							ret
						end

					// _dfa_free(re: *RegexObj, dfa: *LazyDfa)
					align 4
					_dfa_free:
						do
							let re @ abi.s0, dfa @ abi.s1, max_st @ abi.s2
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
							let t0 @ abi.t0, t1 @ abi.t1
							frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
								re  := a0
								dfa := a1
								max_st:32 = mem32[dfa + ty.LazyDfa.max_states]
								// Free trans
								a1 = mem64[dfa + ty.LazyDfa.trans]
								if a1 ~= 0 then
									t0 := max_st
									t1:32 = mem32[re + ty.RegexObj.stride_shift]
									while t1 >u 0 do
										t0 <<= 1
										t1 -= 1
									end
									t0 <<= 2
									a0 := re
									a2 := t0
									invoke _ex_free
								end
								// Free meta
								a1 = mem64[dfa + ty.LazyDfa.meta]
								if a1 ~= 0 then
									a0 := re
									a2 := max_st
									a2 <<= 4
									invoke _ex_free
								end
								// Free accel
								a1 = mem64[dfa + ty.LazyDfa.accel]
								if a1 ~= 0 then
									a0 := re
									a2 := max_st
									a2 <<= 3
									invoke _ex_free
								end
								// Free hash_tbl
								a1 = mem64[dfa + ty.LazyDfa.hash_tbl]
								if a1 ~= 0 then
									a0 := re
									a2:32 = mem32[dfa + ty.LazyDfa.hash_cap]
									a2 <<= 2
									invoke _ex_free
								end
								// Free ids_pool
								a1 = mem64[dfa + ty.LazyDfa.ids_pool]
								if a1 ~= 0 then
									a0 := re
									a2:32 = mem32[dfa + ty.LazyDfa.ids_cap]
									a2 <<= 2
									invoke _ex_free
								end
								a0 := dfa
								a1 = ty.LazyDfa.SIZE
								invoke _ex_zero
							end
							ret
						end

					// _dfa_reset(re: *RegexObj, dfa: *LazyDfa)
					align 4
					_dfa_reset:
						do
							let re @ abi.s0, dfa @ abi.s1, stride @ abi.s2
							let a0 @ abi.arg0, a1 @ abi.arg1
							let t0 @ abi.t0, t1 @ abi.t1
							frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
								re  := a0
								dfa := a1
								stride:32 = mem32[re + ty.RegexObj.stride]
								t0 = 2
								mem32[dfa + ty.LazyDfa.state_count] = t0:32
								t0 = 0
								mem32[dfa + ty.LazyDfa.ids_len] = t0:32
								// Zero hash_tbl
								a0 = mem64[dfa + ty.LazyDfa.hash_tbl]
								a1:32 = mem32[dfa + ty.LazyDfa.hash_cap]
								a1 <<= 2
								invoke _ex_zero
								// Zero start_anch[8] + start_unanch[8] (64 bytes at +64)
								a0 := dfa
								a0 += ty.LazyDfa.start_anch
								a1 = 64
								invoke _ex_zero
								// Zero meta[0..1] (32 bytes) and accel[0..1] (16 bytes)
								a0 = mem64[dfa + ty.LazyDfa.meta]
								a1 = 32
								invoke _ex_zero
								a0 = mem64[dfa + ty.LazyDfa.accel]
								a1 = 16
								invoke _ex_zero
								// trans[0 .. stride-1] = 0 (DEAD)
								a0 = mem64[dfa + ty.LazyDfa.trans]
								a1 := stride
								a1 <<= 2
								invoke _ex_zero
								// trans[stride .. 2*stride-1] = stride (UNKNOWN)
								t0 = mem64[dfa + ty.LazyDfa.trans]
								t1 := stride
								t1 <<= 2
								t0 += t1
								a0 = 0
								while a0 <u stride do
									a1 := a0
									a1 <<= 2
									mem32[t0 + a1] = stride:32
									a0 += 1
								end
							end
							ret
						end

					// ============================================================================
					// LazyDfa Interning, Start States, Step, and Acceleration
					// ============================================================================

					// _dfa_intern(cache: *RegexCacheObj, dfa: *LazyDfa, prev_flags: u64, ids_len: u64) -> i64
					// Uses cache.tmp_ids[0..ids_len).
					// Returns: >= 0: (sid_off | (flushed ? (1 << 62) : 0)), -RE_ERR_OOM (-2), or -_EX_DFA_THRASH (-5).
					align 4
					_dfa_intern:
						do
							let cache @ abi.s0, dfa @ abi.s1, pflags @ abi.s2, ilen @ abi.s3, hash @ abi.s4
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(re: u64, flushed: u64, slot: u64, sidx: u64), align 16
								cache  := a0
								dfa    := a1
								pflags := a2
								pflags &= 7
								ilen   := a3
								t0 = mem64[cache + ty.RegexCacheObj.re]
								mem64[stack + frame.re] = t0
								t0 = 0
								mem64[stack + frame.flushed] = t0
								// Compute 32-bit hash of (pflags, tmp_ids[0..ilen))
								hash = 5381
								t0 := hash
								t0 <<= 5
								hash += t0
								hash ^= pflags
								a0 = mem64[cache + ty.RegexCacheObj.tmp_ids]
								a1 = 0
								while a1 <u ilen do
									a2 := a1
									a2 <<= 2
									a2:32 = mem32[a0 + a2]
									t0 := hash
									t0 <<= 5
									hash += t0
									hash ^= a2
									a1 += 1
								end
								hash:32 = hash:32
								t0 := hash
								t0 >>= 16
								hash ^= t0
								hash:32 = hash:32
								// Probe open-addressed hash table
								.probe_start:
								a0 = mem64[dfa + ty.LazyDfa.hash_tbl]
								a1:32 = mem32[dfa + ty.LazyDfa.hash_cap]
								a1 -= 1
								a2 := hash
								a2 &= a1
								.probe_loop:
								t0 := a2
								t0 <<= 2
								t1:32 = mem32[a0 + t0]
								if t1 == 0 then
									mem64[stack + frame.slot] = a2
									goto .insert_new
								end
								// Compare meta[t1]
								a3 = mem64[dfa + ty.LazyDfa.meta]
								t0 := t1
								t0 <<= 4
								a3 += t0
								t0:32 = mem32[a3 + ty.DfaStateMeta.hash]
								if t0 == hash then
									t0:32 = mem32[a3 + ty.DfaStateMeta.prev_flags]
									t0 &= 7
									if t0 == pflags then
										t0:32 = mem32[a3 + ty.DfaStateMeta.ids_len]
										if t0 == ilen then
											// Compare ordered NFA IDs
											mem64[stack + frame.sidx] = t1
											t0:32 = mem32[a3 + ty.DfaStateMeta.ids_off]
											t0 <<= 2
											t1 = mem64[dfa + ty.LazyDfa.ids_pool]
											t1 += t0
											a3 = mem64[cache + ty.RegexCacheObj.tmp_ids]
											t0 = 0
											while t0 <u ilen do
												a0:32 = mem32[t1]
												a1:32 = mem32[a3]
												if a0 ~= a1 then
													// Reload hash_tbl and mask and continue probing
													a0 = mem64[dfa + ty.LazyDfa.hash_tbl]
													a1:32 = mem32[dfa + ty.LazyDfa.hash_cap]
													a1 -= 1
													goto .probe_next
												end
												t1 += 4
												a3 += 4
												t0 += 1
											end
											// Exact match found! Return sidx << stride_shift
											r0 = mem64[stack + frame.sidx]
											t0 = mem64[stack + frame.re]
											t1:32 = mem32[t0 + ty.RegexObj.stride_shift]
											while t1 >u 0 do
												r0 <<= 1
												t1 -= 1
											end
											goto .done
										end
									end
								end
								.probe_next:
								a2 += 1
								a2 &= a1
								goto .probe_loop

								.insert_new:
								t0:32 = mem32[dfa + ty.LazyDfa.state_count]
								t1:32 = mem32[dfa + ty.LazyDfa.max_states]
								if t0 >=u t1 then
									// Flush DFA cache
									t0:32 = mem32[dfa + ty.LazyDfa.flush_count]
									t0 += 1
									mem32[dfa + ty.LazyDfa.flush_count] = t0:32
									if t0 >u _EX_MAX_FLUSHES then
										r0 = 0
										r0 -= _EX_DFA_THRASH
										goto .done
									end
									a0 = mem64[stack + frame.re]
									a1 := dfa
									invoke _dfa_reset
									t0 = 1
									mem64[stack + frame.flushed] = t0
									goto .probe_start
								end
								mem64[stack + frame.sidx] = t0
								// Ensure ids_pool has space for ilen entries
								t0:32 = mem32[dfa + ty.LazyDfa.ids_len]
								t0 += ilen
								t1:32 = mem32[dfa + ty.LazyDfa.ids_cap]
								if t0 >u t1 then
									while t1 <u t0 do
										t1 <<= 1
									end
									mem64[stack + frame.slot] = t1
									a0 = mem64[stack + frame.re]
									a1 = mem64[dfa + ty.LazyDfa.ids_pool]
									a2:32 = mem32[dfa + ty.LazyDfa.ids_cap]
									a2 <<= 2
									a3 := t1
									a3 <<= 2
									invoke _ex_realloc
									if r0 == 0 then
										r0 = 0
										r0 -= ty.RE_ERR_OOM
										goto .done
									end
									mem64[dfa + ty.LazyDfa.ids_pool] = r0
									t1 = mem64[stack + frame.slot]
									mem32[dfa + ty.LazyDfa.ids_cap] = t1:32
									// Recompute empty hash slot (hash_tbl wasn't modified)
									a0 = mem64[dfa + ty.LazyDfa.hash_tbl]
									a1:32 = mem32[dfa + ty.LazyDfa.hash_cap]
									a1 -= 1
									a2 := hash
									a2 &= a1
									.reprobe:
									t0 := a2
									t0 <<= 2
									t1:32 = mem32[a0 + t0]
									if t1 ~= 0 then
										a2 += 1
										a2 &= a1
										goto .reprobe
									end
									mem64[stack + frame.slot] = a2
								end
								// Copy tmp_ids[0..ilen) into ids_pool[ids_len..]
								t0:32 = mem32[dfa + ty.LazyDfa.ids_len]
								a0 = mem64[dfa + ty.LazyDfa.ids_pool]
								t1 := t0
								t1 <<= 2
								a0 += t1
								a1 = mem64[cache + ty.RegexCacheObj.tmp_ids]
								a2 := ilen
								a2 <<= 2
								invoke _ex_copy
								// Populate meta[sidx]
								t1 = mem64[stack + frame.sidx]
								a0 = mem64[dfa + ty.LazyDfa.meta]
								a1 := t1
								a1 <<= 4
								a0 += a1
								t0:32 = mem32[dfa + ty.LazyDfa.ids_len]
								mem32[a0 + ty.DfaStateMeta.ids_off] = t0:32
								mem32[a0 + ty.DfaStateMeta.ids_len] = ilen:32
								mem32[a0 + ty.DfaStateMeta.prev_flags] = pflags:32
								mem32[a0 + ty.DfaStateMeta.hash] = hash:32
								t0 += ilen
								mem32[dfa + ty.LazyDfa.ids_len] = t0:32
								// Zero accel[sidx]
								a0 = mem64[dfa + ty.LazyDfa.accel]
								a1 := t1
								a1 <<= 3
								t0 = 0
								mem64[a0 + a1] = t0
								// Fill trans[sidx * stride .. +stride) with stride (UNKNOWN)
								a2 = mem64[stack + frame.re]
								a3:32 = mem32[a2 + ty.RegexObj.stride]
								a1 := t1
								t0:32 = mem32[a2 + ty.RegexObj.stride_shift]
								while t0 >u 0 do
									a1 <<= 1
									t0 -= 1
								end
								// Save sid_off in a1, fill trans
								a0 = mem64[dfa + ty.LazyDfa.trans]
								t0 := a1
								t0 <<= 2
								a0 += t0
								t0 = 0
								while t0 <u a3 do
									mem32[a0] = a3:32
									a0 += 4
									t0 += 1
								end
								// Insert into hash_tbl[slot] = sidx, state_count++
								a0 = mem64[dfa + ty.LazyDfa.hash_tbl]
								t0 = mem64[stack + frame.slot]
								t0 <<= 2
								mem32[a0 + t0] = t1:32
								t1 += 1
								mem32[dfa + ty.LazyDfa.state_count] = t1:32
								// Return sid_off | (flushed ? (1 << 62) : 0)
								r0 := a1
								t0 = mem64[stack + frame.flushed]
								if t0 ~= 0 then
									t1 = 1
									t1 <<= 62
									r0 |= t1
								end
								.done:
							end
							ret
						end

					// _dfa_get_start(cache: *RegexCacheObj, dfa: *LazyDfa, ctx: u64, mode_flags: u64) -> i64
					// mode_flags: bit0 = anchored, bit1 = is_rev
					align 4
					_dfa_get_start:
						do
							let cache @ abi.s0, dfa @ abi.s1, ctx @ abi.s2, mode @ abi.s3
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
								cache := a0
								dfa   := a1
								ctx   := a2
								ctx &= 7
								mode  := a3
								// Check cached start table
								t0 := mode
								t0 &= 1
								if t0 ~= 0 then
									t0 := dfa
									t0 += ty.LazyDfa.start_anch
								else
									t0 := dfa
									t0 += ty.LazyDfa.start_unanch
								end
								t1 := ctx
								t1 <<= 2
								r0:32 = mem32[t0 + t1]
								if r0 ~= 0 then
									goto .done
								end
								// Select start NFA state ID
								t0 = mem64[cache + ty.RegexCacheObj.re]
								t1 := mode
								t1 &= 2
								if t1 ~= 0 then
									t1:32 = mem32[t0 + ty.RegexObj.rev_start]
								else
									t1 := mode
									t1 &= 1
									if t1 ~= 0 then
										t1:32 = mem32[t0 + ty.RegexObj.fwd_start]
									else
										t1:32 = mem32[t0 + ty.RegexObj.fwd_unanch]
									end
								end
								// Store single start ID in tmp_ids[0]
								a0 := cache
								a1 = 1
								invoke _ex_ensure_tmp
								if r0 == 0 then
									r0 = 0
									r0 -= ty.RE_ERR_OOM
									goto .done
								end
								t0 = mem64[cache + ty.RegexCacheObj.re]
								t1 := mode
								t1 &= 2
								if t1 ~= 0 then
									t1:32 = mem32[t0 + ty.RegexObj.rev_start]
								else
									t1 := mode
									t1 &= 1
									if t1 ~= 0 then
										t1:32 = mem32[t0 + ty.RegexObj.fwd_start]
									else
										t1:32 = mem32[t0 + ty.RegexObj.fwd_unanch]
									end
								end
								t0 = mem64[cache + ty.RegexCacheObj.tmp_ids]
								mem32[t0] = t1:32
								a0 := cache
								a1 := dfa
								a2 := ctx
								a3 = 1
								invoke _dfa_intern
								if r0 <s 0 then
									goto .done
								end
								// Mask off flush bit (bit 62)
								movi @t0, ty.DFA_ID_MASK
								r0 &= t0
								// Save into start_anch[ctx] or start_unanch[ctx]
								t0 := mode
								t0 &= 1
								if t0 ~= 0 then
									t0 := dfa
									t0 += ty.LazyDfa.start_anch
								else
									t0 := dfa
									t0 += ty.LazyDfa.start_unanch
								end
								t1 := ctx
								t1 <<= 2
								mem32[t0 + t1] = r0:32
								.done:
							end
							ret
						end

					// _dfa_step(cache: *RegexCacheObj, dfa: *LazyDfa, cur_off: u64, cls_and_rev: u64) -> i64
					// cls_and_rev = cls | (is_rev << 16).
					// Returns >= 0: u32 next_sid (with DFA_MATCH_BIT if hit_match), or < 0 on OOM / DFA_THRASH.
					align 4
					_dfa_step:
						do
							let cache @ abi.s0, dfa @ abi.s1, stk_p @ abi.s2, tmp_len @ abi.s3, nfa_ptr @ abi.s4
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(re: u64, cur_off: u64, cls: u64, is_rev: u64, nfa_len: u64, pflags: u64, nflags: u64, rep_b: u64, is_eoi: u64, hit_m: u64, cgen: u64, st_ptr: u64), align 16
								cache := a0
								dfa   := a1
								mem64[stack + frame.cur_off] = a2
								t0 := a3
								t0 &= 0xffff
								mem64[stack + frame.cls] = t0
								t1 := a3
								t1 >>= 16
								t1 &= 1
								mem64[stack + frame.is_rev] = t1
								t0 = mem64[cache + ty.RegexCacheObj.re]
								mem64[stack + frame.re] = t0
								// Load forward or reverse NFA pointer & len
								if t1 == 0 then
									nfa_ptr = mem64[t0 + ty.RegexObj.nfa_ptr]
									t1:32 = mem32[t0 + ty.RegexObj.nfa_len]
								else
									nfa_ptr = mem64[t0 + ty.RegexObj.rev_ptr]
									t1:32 = mem32[t0 + ty.RegexObj.rev_len]
								end
								mem64[stack + frame.nfa_len] = t1
								// Compute s_idx = cur_off >> stride_shift and load meta[s_idx]
								a0 := a2
								t1:32 = mem32[t0 + ty.RegexObj.stride_shift]
								while t1 >u 0 do
									a0 >>= 1
									t1 -= 1
								end
								a1 = mem64[dfa + ty.LazyDfa.meta]
								a0 <<= 4
								a1 += a0
								t0:32 = mem32[a1 + ty.DfaStateMeta.prev_flags]
								t0 &= 7
								mem64[stack + frame.pflags] = t0
								// Compute next_flags & rep_b for cls
								a2 = mem64[stack + frame.re]
								a3:32 = mem32[a2 + ty.RegexObj.num_classes]
								t0 = mem64[stack + frame.cls]
								if t0 == a3 then
									t0 = 1
									mem64[stack + frame.is_eoi] = t0
									t0 = 4
									mem64[stack + frame.nflags] = t0
									t0 = 0
									mem64[stack + frame.rep_b] = t0
								else
									t1 = 0
									mem64[stack + frame.is_eoi] = t1
									// Find representative byte b in 0..255 with re.byte_class[b] == cls
									a2 += ty.RegexObj.byte_class
									a3 = 0
									while a3 <u 256 do
										t1 = mem8[a2 + a3]
										if t1 == t0 then
											goto .found_rep
										end
										a3 += 1
									end
									a3 = 0
									.found_rep:
									mem64[stack + frame.rep_b] = a3
									a1 = mem64[stack + frame.re]
									t1:32 = mem32[a1 + ty.RegexObj.has_look]
									t0 = 0
									a0 := t1
									a0 &= 1
									if a0 ~= 0 then
										a0 := a3
										invoke _ex_is_word
										t0 := r0
										a1 = mem64[stack + frame.re]
										t1:32 = mem32[a1 + ty.RegexObj.has_look]
										a3 = mem64[stack + frame.rep_b]
									end
									t1 &= 2
									if t1 ~= 0 then
										if a3 == 10 then
											t0 |= 2
										elseif a3 == 13 then
											t0 |= 2
										end
									end
									mem64[stack + frame.nflags] = t0
								end
								// Prepare epsilon closure: bump cur_gen, ensure eps_stk and tmp_ids
								a0 := cache
								invoke _ex_next_gen
								mem64[stack + frame.cgen] = r0
								a0 := cache
								a1 = mem64[stack + frame.nfa_len]
								a1 += 16
								invoke _ex_ensure_tmp
								if r0 == 0 then
									r0 = 0
									r0 -= ty.RE_ERR_OOM
									goto .done
								end
								// Reload meta[s_idx] for ids_off, ids_len
								a2 = mem64[stack + frame.cur_off]
								t0 = mem64[stack + frame.re]
								t1:32 = mem32[t0 + ty.RegexObj.stride_shift]
								while t1 >u 0 do
									a2 >>= 1
									t1 -= 1
								end
								a1 = mem64[dfa + ty.LazyDfa.meta]
								a2 <<= 4
								a1 += a2
								a3:32 = mem32[a1 + ty.DfaStateMeta.ids_len]
								a0 := cache
								a1 := a3
								a1 += 32
								invoke _ex_ensure_eps
								if r0 == 0 then
									r0 = 0
									r0 -= ty.RE_ERR_OOM
									goto .done
								end
								// Push cur_state's ordered NFA IDs in reverse order onto eps_stk
								a2 = mem64[stack + frame.cur_off]
								t0 = mem64[stack + frame.re]
								t1:32 = mem32[t0 + ty.RegexObj.stride_shift]
								while t1 >u 0 do
									a2 >>= 1
									t1 -= 1
								end
								a1 = mem64[dfa + ty.LazyDfa.meta]
								a2 <<= 4
								a1 += a2
								t0:32 = mem32[a1 + ty.DfaStateMeta.ids_off]
								a3:32 = mem32[a1 + ty.DfaStateMeta.ids_len]
								a0 = mem64[dfa + ty.LazyDfa.ids_pool]
								t0 <<= 2
								a0 += t0
								a1 = mem64[cache + ty.RegexCacheObj.eps_stk]
								stk_p = 0
								while a3 >u 0 do
									a3 -= 1
									t0 := a3
									t0 <<= 2
									t1:32 = mem32[a0 + t0]
									t0 := stk_p
									t0 <<= 2
									mem32[a1 + t0] = t1:32
									stk_p += 1
								end
								tmp_len = 0
								t0 = 0
								mem64[stack + frame.hit_m] = t0

								// ---- Explicit-Stack DFS Epsilon Closure ----
								.dfs_loop:
								if stk_p == 0 then
									goto .dfs_done
								end
								stk_p -= 1
								a0 = mem64[cache + ty.RegexCacheObj.eps_stk]
								t0 := stk_p
								t0 <<= 2
								a1:32 = mem32[a0 + t0]
								t0 = mem64[stack + frame.nfa_len]
								if a1 >=u t0 then
									goto .dfs_loop
								end
								// Check vis_gen[nid]
								a0 = mem64[cache + ty.RegexCacheObj.vis_gen]
								t0 := a1
								t0 <<= 2
								t1:32 = mem32[a0 + t0]
								a2 = mem64[stack + frame.cgen]
								if t1 == a2 then
									goto .dfs_loop
								end
								mem32[a0 + t0] = a2:32
								// Load NfaState at nfa_ptr + nid * 16
								a0 := a1
								a0 <<= 4
								a0 += nfa_ptr
								mem64[stack + frame.st_ptr] = a0
								t0 = mem8[a0 + ty.NfaState.op]
								// MATCH
								if t0 == ty.NfaOp.MATCH then
									t1 = 1
									mem64[stack + frame.hit_m] = t1
									t1 = mem64[stack + frame.is_rev]
									if t1 == 0 then
										// Forward leftmost-first truncation!
										goto .dfs_done
									end
									goto .dfs_loop
								end
								// SPLIT
								if t0 == ty.NfaOp.SPLIT then
									a1 := stk_p
									a1 += 2
									a0 := cache
									invoke _ex_ensure_eps
									if r0 == 0 then
										r0 = 0
										r0 -= ty.RE_ERR_OOM
										goto .done
									end
									a0 = mem64[stack + frame.st_ptr]
									a1 = mem64[cache + ty.RegexCacheObj.eps_stk]
									movi @a3, ty.NFA_NONE
									t1:32 = mem32[a0 + ty.NfaState.out2]
									if t1 ~= a3 then
										t0 := stk_p
										t0 <<= 2
										mem32[a1 + t0] = t1:32
										stk_p += 1
									end
									t1:32 = mem32[a0 + ty.NfaState.out1]
									if t1 ~= a3 then
										t0 := stk_p
										t0 <<= 2
										mem32[a1 + t0] = t1:32
										stk_p += 1
									end
									goto .dfs_loop
								end
								// LOOK (reverse NFA already swaps SOI<->EOI and BOL_M<->EOL_M!)
								if t0 == ty.NfaOp.LOOK then
									a0:32 = mem32[a0 + ty.NfaState.aux]
									a1 = mem64[stack + frame.pflags]
									a2 = mem64[stack + frame.nflags]
									invoke _ex_eval_look
									if r0 == 0 then
										goto .dfs_loop
									end
									goto .push_out1
								end
								// CAP_START, CAP_END, CLEAR_CAPS -> epsilon to out1
								if t0 >=u ty.NfaOp.CAP_START then
									goto .push_out1
								end
								// BYTE or BITSET (op == 0 or 1)
								t1 = mem64[stack + frame.is_eoi]
								if t1 ~= 0 then
									goto .dfs_loop
								end
								a1 := a0
								a0 = mem64[stack + frame.re]
								a2 = mem64[stack + frame.rep_b]
								invoke _ex_byte_accepts
								if r0 == 0 then
									goto .dfs_loop
								end
								a0 = mem64[stack + frame.st_ptr]
								t1:32 = mem32[a0 + ty.NfaState.out1]
								movi @a3, ty.NFA_NONE
								if t1 == a3 then
									goto .dfs_loop
								end
								// Append out1 to tmp_ids
								a1 := tmp_len
								a1 += 1
								a0 := cache
								invoke _ex_ensure_tmp
								if r0 == 0 then
									r0 = 0
									r0 -= ty.RE_ERR_OOM
									goto .done
								end
								a0 = mem64[stack + frame.st_ptr]
								t1:32 = mem32[a0 + ty.NfaState.out1]
								a1 = mem64[cache + ty.RegexCacheObj.tmp_ids]
								t0 := tmp_len
								t0 <<= 2
								mem32[a1 + t0] = t1:32
								tmp_len += 1
								goto .dfs_loop

								.push_out1:
								a0 = mem64[stack + frame.st_ptr]
								t1:32 = mem32[a0 + ty.NfaState.out1]
								movi @a3, ty.NFA_NONE
								if t1 == a3 then
									goto .dfs_loop
								end
								a1 := stk_p
								a1 += 1
								a0 := cache
								invoke _ex_ensure_eps
								if r0 == 0 then
									r0 = 0
									r0 -= ty.RE_ERR_OOM
									goto .done
								end
								a0 = mem64[stack + frame.st_ptr]
								t1:32 = mem32[a0 + ty.NfaState.out1]
								a1 = mem64[cache + ty.RegexCacheObj.eps_stk]
								t0 := stk_p
								t0 <<= 2
								mem32[a1 + t0] = t1:32
								stk_p += 1
								goto .dfs_loop

								.dfs_done:
								// EOI or empty next state -> DEAD | (hit_match ? DFA_MATCH_BIT : 0)
								t0 = mem64[stack + frame.is_eoi]
								if t0 ~= 0 then
									goto .ret_dead
								end
								if tmp_len == 0 then
									.ret_dead:
									a3 = 0
									t0 = mem64[stack + frame.hit_m]
									if t0 ~= 0 then
										movi @a3, ty.DFA_MATCH_BIT
									end
									// Cache transition in dfa.trans[cur_off + cls]
									a1 = mem64[dfa + ty.LazyDfa.trans]
									t0 = mem64[stack + frame.cur_off]
									t1 = mem64[stack + frame.cls]
									t0 += t1
									t0 <<= 2
									mem32[a1 + t0] = a3:32
									r0 := a3
									goto .done
								end
								// Deduplicate tmp_ids[0..tmp_len) preserving order (nfa_ptr is dead, reuse for tmp_ids)
								a0 := cache
								invoke _ex_next_gen
								a2 := r0
								nfa_ptr = mem64[cache + ty.RegexCacheObj.tmp_ids]
								a1 = mem64[cache + ty.RegexCacheObj.vis_gen]
								a3 = 0
								stk_p = 0
								while a3 <u tmp_len do
									t0 := a3
									t0 <<= 2
									t1:32 = mem32[nfa_ptr + t0]
									t0 := t1
									t0 <<= 2
									r0:32 = mem32[a1 + t0]
									if r0 ~= a2 then
										mem32[a1 + t0] = a2:32
										t0 := stk_p
										t0 <<= 2
										mem32[nfa_ptr + t0] = t1:32
										stk_p += 1
									end
									a3 += 1
								end
								// Intern (nflags, tmp_ids[0..stk_p))
								a0 := cache
								a1 := dfa
								a2 = mem64[stack + frame.nflags]
								a3 := stk_p
								invoke _dfa_intern
								if r0 <s 0 then
									goto .done
								end
								// Check flush bit (bit 62)
								t1 = 1
								t1 <<= 62
								t0 := r0
								t0 &= t1
								movi @a2, ty.DFA_ID_MASK
								a3 := r0
								a3 &= a2
								t1 = mem64[stack + frame.hit_m]
								if t1 ~= 0 then
									movi @a2, ty.DFA_MATCH_BIT
									a3 |= a2
								end
								// Only store into dfa.trans[cur_off + cls] if NOT flushed!
								if t0 == 0 then
									a1 = mem64[dfa + ty.LazyDfa.trans]
									t0 = mem64[stack + frame.cur_off]
									t1 = mem64[stack + frame.cls]
									t0 += t1
									t0 <<= 2
									mem32[a1 + t0] = a3:32
								end
								r0 := a3
								.done:
							end
							ret
						end

					// _dfa_try_accel(cache: *RegexCacheObj, dfa: *LazyDfa, cur_off: u64) -> 1 ok, 0 aborted
					align 4
					_dfa_try_accel:
						do
							let cache @ abi.s0, dfa @ abi.s1, cur_off @ abi.s2, k @ abi.s3, ecnt @ abi.s4
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(re: u64, stride: u64, ncls: u64, fcnt: u64, eb0: u64, eb1: u64, eb2: u64), align 16
								cache   := a0
								dfa     := a1
								cur_off := a2
								t0 = mem64[cache + ty.RegexCacheObj.re]
								mem64[stack + frame.re] = t0
								t1:32 = mem32[t0 + ty.RegexObj.stride]
								mem64[stack + frame.stride] = t1
								t1:32 = mem32[t0 + ty.RegexObj.num_classes]
								mem64[stack + frame.ncls] = t1
								// Ensure probing classes 0..ncls-1 cannot trigger a DFA cache flush
								t0:32 = mem32[dfa + ty.LazyDfa.state_count]
								t0 += t1
								a0:32 = mem32[dfa + ty.LazyDfa.max_states]
								if t0 >=u a0 then
									r0 = 0
									goto .done
								end
								t1:32 = mem32[dfa + ty.LazyDfa.flush_count]
								mem64[stack + frame.fcnt] = t1
								// Ensure all classes 0..ncls-1 are computed for cur_off
								k = 0
								.comp_loop:
								t0 = mem64[stack + frame.ncls]
								if k >=u t0 then
									goto .scan_bytes
								end
								a0 = mem64[dfa + ty.LazyDfa.trans]
								t0 := cur_off
								t0 += k
								t0 <<= 2
								t1:32 = mem32[a0 + t0]
								a1 = mem64[stack + frame.stride]
								if t1 == a1 then
									a0 := cache
									a1 := dfa
									a2 := cur_off
									a3 := k
									invoke _dfa_step
									if r0 <s 0 then
										r0 = 0
										goto .done
									end
									// Abort if DFA flushed during step
									t0:32 = mem32[dfa + ty.LazyDfa.flush_count]
									t1 = mem64[stack + frame.fcnt]
									if t0 ~= t1 then
										r0 = 0
										goto .done
									end
								end
								k += 1
								goto .comp_loop

								.scan_bytes:
								ecnt = 0
								t0 = 0
								mem64[stack + frame.eb0] = t0
								mem64[stack + frame.eb1] = t0
								mem64[stack + frame.eb2] = t0
								a2 = mem64[stack + frame.re]
								a2 += ty.RegexObj.byte_class
								a0 = mem64[dfa + ty.LazyDfa.trans]
								k = 0
								while k <u 256 do
									t0 = mem8[a2 + k]
									t0 += cur_off
									t0 <<= 2
									t1:32 = mem32[a0 + t0]
									if t1 ~= cur_off then
										if ecnt == 0 then
											mem64[stack + frame.eb0] = k
										elseif ecnt == 1 then
											mem64[stack + frame.eb1] = k
										elseif ecnt == 2 then
											mem64[stack + frame.eb2] = k
										else
											// > 3 exit bytes -> unaccelerable
											goto .mark_unaccel
										end
										ecnt += 1
									end
									k += 1
								end
								if ecnt == 0 then
									.mark_unaccel:
									// accel[s_idx].count = 255
									a0 := cur_off
									t0 = mem64[stack + frame.re]
									t1:32 = mem32[t0 + ty.RegexObj.stride_shift]
									while t1 >u 0 do
										a0 >>= 1
										t1 -= 1
									end
									a1 = mem64[dfa + ty.LazyDfa.accel]
									a0 <<= 3
									a1 += a0
									t0 = 255
									mem8[a1 + ty.DfaAccel.count] = t0
									r0 = 1
									goto .done
								end
								// Check that the required find_byte{,2,3}_fn is non-null
								a0 = mem64[stack + frame.re]
								if ecnt == 1 then
									t0 = mem64[a0 + ty.RegexConfig.find_byte_fn]
								elseif ecnt == 2 then
									t0 = mem64[a0 + ty.RegexConfig.find_byte2_fn]
								else
									t0 = mem64[a0 + ty.RegexConfig.find_byte3_fn]
								end
								if t0 == 0 then
									goto .mark_unaccel
								end
								// Record accel[s_idx]
								a0 := cur_off
								t0 = mem64[stack + frame.re]
								t1:32 = mem32[t0 + ty.RegexObj.stride_shift]
								while t1 >u 0 do
									a0 >>= 1
									t1 -= 1
								end
								a1 = mem64[dfa + ty.LazyDfa.accel]
								a0 <<= 3
								a1 += a0
								mem8[a1 + ty.DfaAccel.count] = ecnt
								t0 = mem64[stack + frame.eb0]
								mem8[a1 + ty.DfaAccel.b0] = t0
								t0 = mem64[stack + frame.eb1]
								mem8[a1 + ty.DfaAccel.b1] = t0
								t0 = mem64[stack + frame.eb2]
								mem8[a1 + ty.DfaAccel.b2] = t0
								// Tag all self-loop transitions with DFA_ACCEL_BIT
								a0 = mem64[dfa + ty.LazyDfa.trans]
								a2 = mem64[stack + frame.ncls]
								movi @a3, ty.DFA_ACCEL_BIT
								k = 0
								while k <u a2 do
									t0 := cur_off
									t0 += k
									t0 <<= 2
									t1:32 = mem32[a0 + t0]
									if t1 == cur_off then
										t1 |= a3
										mem32[a0 + t0] = t1:32
									end
									k += 1
								end
								r0 = 1
								.done:
							end
							ret
						end

					// ============================================================================
					// Forward & Reverse Hybrid Lazy DFA Runners
					// ============================================================================

					// _dfa_run_fwd(cache: *RegexCacheObj, inp: *RegexInput, out_pos: *u64, mode: u64) -> i64
					// mode: bit0 = anchored, bit1 = is_match_only
					// Returns 1 (match), 0 (no match), -RE_ERR_FUEL, -RE_ERR_OOM, or -_EX_DFA_THRASH.
					align 4
					_dfa_run_fwd:
						do
							let cache @ abi.s0, inp @ abi.s1, hay @ abi.s2, idx @ abi.s3, cur_off @ abi.s4
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(re: u64, dfa: u64, hlen: u64, out_pos: u64, mode: u64, matched: u64, last_m: u64, stride: u64, next_sid: u64, sk_off: u64, sk_ok: u64), align 16
								cache := a0
								inp   := a1
								mem64[stack + frame.out_pos] = a2
								mem64[stack + frame.mode] = a3
								t0 = mem64[cache + ty.RegexCacheObj.re]
								mem64[stack + frame.re] = t0
								t1:32 = mem32[t0 + ty.RegexObj.stride]
								mem64[stack + frame.stride] = t1
								t0 := cache
								t0 += ty.RegexCacheObj.fwd
								mem64[stack + frame.dfa] = t0
								// Reset flush_count for this search
								t1 = 0
								mem32[t0 + ty.LazyDfa.flush_count] = t1:32
								mem64[stack + frame.matched] = t1
								mem64[stack + frame.last_m] = t1
								hay = mem64[inp + ty.RegexInput.hay]
								t0 = mem64[inp + ty.RegexInput.hay_len]
								mem64[stack + frame.hlen] = t0
								idx = mem64[inp + ty.RegexInput.start_idx]
								// Compute start ctx from hay[idx - 1]
								if idx == 0 then
									a2 = 4
								else
									t0 := idx
									t0 -= 1
									a0 = mem8[hay + t0]
									invoke _ex_is_word
									a2 := r0
									t0 := idx
									t0 -= 1
									t1 = mem8[hay + t0]
									if t1 == 10 then
										a2 |= 2
									elseif t1 == 13 then
										a2 |= 2
									end
								end
								a0 := cache
								a1 = mem64[stack + frame.dfa]
								a3 = mem64[stack + frame.mode]
								a3 &= 1
								invoke _dfa_get_start
								if r0 <s 0 then
									goto .done
								end
								cur_off := r0

								// ---- Forward DFA Hot Loop ----
								// Tight register-resident fast path when fuel == 0!
								t0 = mem64[inp + ty.RegexInput.fuel]
								if t0 == 0 then
									.fwd_fast_reload:
									a0 = mem64[stack + frame.dfa]
									a0 = mem64[a0 + ty.LazyDfa.trans]
									a1 = mem64[stack + frame.re]
									a1 += ty.RegexObj.byte_class
									a2 = mem64[stack + frame.hlen]
									a3 = mem64[stack + frame.stride]
									.fwd_fast_loop:
									if idx >=u a2 then
										goto .fwd_eoi
									end
									t0 = mem8[hay + idx]
									t0 = mem8[a1 + t0]
									t0 += cur_off
									t0 <<= 2
									t1:32 = mem32[a0 + t0]
									if t1 <=u a3 then
										goto .fwd_slow_step
									end
									movi @t0, ty.DFA_SPEC_MASK
									t0 &= t1
									if t0 ~= 0 then
										goto .fwd_slow_spec
									end
									cur_off := t1
									idx += 1
									goto .fwd_fast_loop

									.fwd_slow_step:
									// t1 is DEAD (0) or UNKNOWN (stride)
									if t1 == 0 then
										cur_off = 0
										goto .fwd_after
									end
									// Compute unknown transition via _dfa_step
									t0 = mem8[hay + idx]
									a3 = mem8[a1 + t0]
									a0 := cache
									a1 = mem64[stack + frame.dfa]
									a2 := cur_off
									invoke _dfa_step
									if r0 <s 0 then
										goto .done
									end
									t1 := r0
									// If newly computed self-loop without match bit, try acceleration ONCE!
									if t1 == cur_off then
										a0 := cache
										a1 = mem64[stack + frame.dfa]
										a2 := cur_off
										invoke _dfa_try_accel
										if r0 ~= 0 then
											// Re-read possibly accelerated transition
											a1 = mem64[stack + frame.re]
											a1 += ty.RegexObj.byte_class
											t0 = mem8[hay + idx]
											t0 = mem8[a1 + t0]
											t0 += cur_off
											t0 <<= 2
											a0 = mem64[stack + frame.dfa]
											a0 = mem64[a0 + ty.LazyDfa.trans]
											t1:32 = mem32[a0 + t0]
										else
											t1 := cur_off
										end
									end
									.fwd_slow_spec:
									mem64[stack + frame.next_sid] = t1
									// 1. Check DFA_MATCH_BIT FIRST!
									movi @t0, ty.DFA_MATCH_BIT
									a0 := t1
									a0 &= t0
									if a0 ~= 0 then
										t0 = 1
										mem64[stack + frame.matched] = t0
										mem64[stack + frame.last_m] = idx
										t0 = mem64[stack + frame.mode]
										t0 &= 2
										if t0 ~= 0 then
											a1 = mem64[stack + frame.out_pos]
											if a1 ~= 0 then
												mem64[a1] = idx
											end
											r0 = 1
											goto .done
										end
									end
									// 2. Check DEAD
									movi @t0, ty.DFA_ID_MASK
									a1 := t1
									a1 &= t0
									if a1 == 0 then
										cur_off = 0
										goto .fwd_after
									end
									// 3. Check DFA_ACCEL_BIT (only if no match bit!)
									if a0 == 0 then
										movi @t0, ty.DFA_ACCEL_BIT
										a2 := t1
										a2 &= t0
										if a2 ~= 0 then
											idx += 1
											t0 = mem64[stack + frame.hlen]
											if idx >=u t0 then
												goto .fwd_eoi
											end
											a0 := cur_off
											a1 = mem64[stack + frame.re]
											t1:32 = mem32[a1 + ty.RegexObj.stride_shift]
											while t1 >u 0 do
												a0 >>= 1
												t1 -= 1
											end
											a2 = mem64[stack + frame.dfa]
											a2 = mem64[a2 + ty.LazyDfa.accel]
											a0 <<= 3
											a2 += a0
											t0 = mem8[a2 + ty.DfaAccel.count]
											a0 := hay
											a0 += idx
											a1 = mem64[stack + frame.hlen]
											a1 -= idx
											if t0 == 1 then
												t1 = mem64[stack + frame.re]
												t1 = mem64[t1 + ty.RegexConfig.find_byte_fn]
												a2 = mem8[a2 + ty.DfaAccel.b0]
												invoke_ind @t1 // advise:contract _cb_scan3
											elseif t0 == 2 then
												t1 = mem64[stack + frame.re]
												t1 = mem64[t1 + ty.RegexConfig.find_byte2_fn]
												a3 = mem8[a2 + ty.DfaAccel.b1]
												a2 = mem8[a2 + ty.DfaAccel.b0]
												invoke_ind @t1 // advise:contract _cb_scan4
											else
												t0 = mem8[a2 + ty.DfaAccel.b2]
												t0 <<= 8
												t1 = mem8[a2 + ty.DfaAccel.b1]
												t0 |= t1
												t0 <<= 8
												t1 = mem8[a2 + ty.DfaAccel.b0]
												t0 |= t1
												a2 := t0
												t1 = mem64[stack + frame.re]
												t1 = mem64[t1 + ty.RegexConfig.find_byte3_fn]
												invoke_ind @t1 // advise:contract _cb_scan3
											end
											if r1 == 0 then
												idx = mem64[stack + frame.hlen]
												goto .fwd_eoi
											end
											idx += r0
											goto .fwd_fast_reload
										end
									end
									cur_off := a1
									idx += 1
									goto .fwd_fast_reload
								end

								// Fuel-metered Forward DFA Loop
								.fwd_loop:
								t0 = mem64[stack + frame.hlen]
								if idx >=u t0 then
									goto .fwd_eoi
								end
								// Fuel check (fast inline)
								t0 = mem64[inp + ty.RegexInput.fuel]
								if t0 ~= 0 then
									t0 -= 1
									mem64[inp + ty.RegexInput.fuel] = t0
									if t0 == 0 then
										r0 = 0
										r0 -= ty.RE_ERR_FUEL
										goto .done
									end
								end
								// Load byte class and transition
								a0 = mem8[hay + idx]
								a1 = mem64[stack + frame.re]
								a1 += ty.RegexObj.byte_class
								a3 = mem8[a1 + a0]
								a1 = mem64[stack + frame.dfa]
								a0 = mem64[a1 + ty.LazyDfa.trans]
								t0 := cur_off
								t0 += a3
								t0 <<= 2
								t1:32 = mem32[a0 + t0]
								a2 = mem64[stack + frame.stride]
								if t1 == a2 then
									a0 := cache
									a2 := cur_off
									invoke _dfa_step
									if r0 <s 0 then
										goto .done
									end
									t1 := r0
								end
								mem64[stack + frame.next_sid] = t1
								// 1. Check DFA_MATCH_BIT FIRST!
								movi @t0, ty.DFA_MATCH_BIT
								a0 := t1
								a0 &= t0
								if a0 ~= 0 then
									t0 = 1
									mem64[stack + frame.matched] = t0
									mem64[stack + frame.last_m] = idx
									t0 = mem64[stack + frame.mode]
									t0 &= 2
									if t0 ~= 0 then
										a1 = mem64[stack + frame.out_pos]
										if a1 ~= 0 then
											mem64[a1] = idx
										end
										r0 = 1
										goto .done
									end
								end
								// 2. Check DEAD state
								movi @t0, ty.DFA_ID_MASK
								a1 := t1
								a1 &= t0
								if a1 == 0 then
									cur_off = 0
									goto .fwd_after
								end
								// 3. Check self-loop & DFA_ACCEL_BIT (only when no match bit!)
								if a0 == 0 then
									if a1 == cur_off then
										movi @t0, ty.DFA_ACCEL_BIT
										a2 := t1
										a2 &= t0
										if a2 ~= 0 then
											// Accelerated skip!
											idx += 1
											t0 = mem64[stack + frame.hlen]
											if idx >=u t0 then
												goto .fwd_eoi
											end
											// Compute s_idx = cur_off >> stride_shift
											a0 := cur_off
											a1 = mem64[stack + frame.re]
											t1:32 = mem32[a1 + ty.RegexObj.stride_shift]
											while t1 >u 0 do
												a0 >>= 1
												t1 -= 1
											end
											a2 = mem64[stack + frame.dfa]
											a2 = mem64[a2 + ty.LazyDfa.accel]
											a0 <<= 3
											a2 += a0
											t0 = mem8[a2 + ty.DfaAccel.count]
											a0 := hay
											a0 += idx
											a1 = mem64[stack + frame.hlen]
											a1 -= idx
											if t0 == 1 then
												t1 = mem64[stack + frame.re]
												t1 = mem64[t1 + ty.RegexConfig.find_byte_fn]
												a2 = mem8[a2 + ty.DfaAccel.b0]
												invoke_ind @t1 // advise:contract _cb_scan3
											elseif t0 == 2 then
												t1 = mem64[stack + frame.re]
												t1 = mem64[t1 + ty.RegexConfig.find_byte2_fn]
												a3 = mem8[a2 + ty.DfaAccel.b1]
												a2 = mem8[a2 + ty.DfaAccel.b0]
												invoke_ind @t1 // advise:contract _cb_scan4
											else
												// Pack b0 | (b1 << 8) | (b2 << 16)
												t0 = mem8[a2 + ty.DfaAccel.b2]
												t0 <<= 8
												t1 = mem8[a2 + ty.DfaAccel.b1]
												t0 |= t1
												t0 <<= 8
												t1 = mem8[a2 + ty.DfaAccel.b0]
												t0 |= t1
												a2 := t0
												t1 = mem64[stack + frame.re]
												t1 = mem64[t1 + ty.RegexConfig.find_byte3_fn]
												invoke_ind @t1 // advise:contract _cb_scan3
											end
											// Charge fuel for skipped bytes
											mem64[stack + frame.sk_off] = r0
											mem64[stack + frame.sk_ok] = r1
											if r1 == 0 then
												t0 = mem64[stack + frame.hlen]
												t0 -= idx
											else
												t0 := r0
											end
											t0 >>= 6
											t0 += 1
											a0 := inp
											a1 := t0
											invoke _ex_charge_fuel
											if r0 == 0 then
												r0 = 0
												r0 -= ty.RE_ERR_FUEL
												goto .done
											end
											t0 = mem64[stack + frame.sk_ok]
											if t0 == 0 then
												idx = mem64[stack + frame.hlen]
												goto .fwd_eoi
											end
											t0 = mem64[stack + frame.sk_off]
											idx += t0
											goto .fwd_loop
										else
											// Track self-loop count for accel detection
											a0 := cur_off
											a2 = mem64[stack + frame.re]
											t1:32 = mem32[a2 + ty.RegexObj.stride_shift]
											while t1 >u 0 do
												a0 >>= 1
												t1 -= 1
											end
											a2 = mem64[stack + frame.dfa]
											a2 = mem64[a2 + ty.LazyDfa.accel]
											a0 <<= 3
											a2 += a0
											t0 = mem8[a2 + ty.DfaAccel.count]
											if t0 == 0 then
												t1:32 = mem32[a2 + ty.DfaAccel.loops]
												t1 += 1
												mem32[a2 + ty.DfaAccel.loops] = t1:32
												if t1 == 4 then
													a0 := cache
													a1 = mem64[stack + frame.dfa]
													a2 := cur_off
													invoke _dfa_try_accel
												end
											end
										end
									end
								end
								t1 = mem64[stack + frame.next_sid]
								movi @t0, ty.DFA_ID_MASK
								cur_off := t1
								cur_off &= t0
								idx += 1
								goto .fwd_loop

								// ---- Post-Loop EOI Transition ----
								.fwd_eoi:
								if cur_off ~= 0 then
									a1 = mem64[stack + frame.re]
									a3:32 = mem32[a1 + ty.RegexObj.num_classes]
									a1 = mem64[stack + frame.dfa]
									a0 = mem64[a1 + ty.LazyDfa.trans]
									t0 := cur_off
									t0 += a3
									t0 <<= 2
									t1:32 = mem32[a0 + t0]
									a2 = mem64[stack + frame.stride]
									if t1 == a2 then
										a0 := cache
										a2 := cur_off
										invoke _dfa_step
										if r0 <s 0 then
											goto .done
										end
										t1 := r0
									end
									movi @t0, ty.DFA_MATCH_BIT
									t1 &= t0
									if t1 ~= 0 then
										t0 = 1
										mem64[stack + frame.matched] = t0
										t0 = mem64[stack + frame.hlen]
										mem64[stack + frame.last_m] = t0
									end
								end

								.fwd_after:
								r0 = mem64[stack + frame.matched]
								if r0 ~= 0 then
									a1 = mem64[stack + frame.out_pos]
									if a1 ~= 0 then
										t0 = mem64[stack + frame.last_m]
										mem64[a1] = t0
									end
									r0 = 1
								end
								.done:
							end
							ret
						end

					// _dfa_run_rev(cache: *RegexCacheObj, inp: *RegexInput, match_end: u64, out_start: *u64) -> i64
					// Anchored Reverse Lazy DFA scanning backwards from match_end down to inp.start_idx.
					align 4
					_dfa_run_rev:
						do
							let cache @ abi.s0, inp @ abi.s1, hay @ abi.s2, idx @ abi.s3, cur_off @ abi.s4
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(re: u64, dfa: u64, hlen: u64, s_lim: u64, out_st: u64, matched: u64, last_m: u64, stride: u64), align 16
								cache := a0
								inp   := a1
								idx   := a2
								mem64[stack + frame.out_st] = a3
								t0 = mem64[cache + ty.RegexCacheObj.re]
								mem64[stack + frame.re] = t0
								// If no reverse NFA compiled, fall back to PikeVM
								t1 = mem64[t0 + ty.RegexObj.rev_ptr]
								if t1 == 0 then
									r0 = 0
									r0 -= _EX_DFA_THRASH
									goto .done
								end
								t1:32 = mem32[t0 + ty.RegexObj.stride]
								mem64[stack + frame.stride] = t1
								t0 := cache
								t0 += ty.RegexCacheObj.rev
								mem64[stack + frame.dfa] = t0
								// Lazily initialize Reverse LazyDfa on first use
								t1 = mem64[t0 + ty.LazyDfa.trans]
								if t1 == 0 then
									a0 = mem64[stack + frame.re]
									a1 := t0
									a2 = mem64[cache + ty.RegexCacheObj.dfa_budget]
									invoke _dfa_init
									if r0 == 0 then
										r0 = 0
										r0 -= ty.RE_ERR_OOM
										goto .done
									end
									t0 = mem64[stack + frame.dfa]
								end
								t1 = 0
								mem32[t0 + ty.LazyDfa.flush_count] = t1:32
								mem64[stack + frame.matched] = t1
								mem64[stack + frame.last_m] = t1
								hay = mem64[inp + ty.RegexInput.hay]
								t0 = mem64[inp + ty.RegexInput.hay_len]
								mem64[stack + frame.hlen] = t0
								t1 = mem64[inp + ty.RegexInput.start_idx]
								mem64[stack + frame.s_lim] = t1
								// Compute reverse start ctx from hay[match_end]
								if idx == t0 then
									a2 = 4
								else
									a0 = mem8[hay + idx]
									invoke _ex_is_word
									a2 := r0
									t1 = mem8[hay + idx]
									if t1 == 10 then
										a2 |= 2
									elseif t1 == 13 then
										a2 |= 2
									end
								end
								a0 := cache
								a1 = mem64[stack + frame.dfa]
								a3 = 3 // anchored=1 | is_rev=2
								invoke _dfa_get_start
								if r0 <s 0 then
									goto .done
								end
								cur_off := r0

								// ---- Reverse DFA Loop: idx from match_end down to s_lim ----
								.rev_loop:
								t0 = mem64[stack + frame.s_lim]
								if idx <=u t0 then
									goto .rev_end
								end
								// Fuel check
								t0 = mem64[inp + ty.RegexInput.fuel]
								if t0 ~= 0 then
									t0 -= 1
									mem64[inp + ty.RegexInput.fuel] = t0
									if t0 == 0 then
										r0 = 0
										r0 -= ty.RE_ERR_FUEL
										goto .done
									end
								end
								t0 := idx
								t0 -= 1
								a0 = mem8[hay + t0]
								a1 = mem64[stack + frame.re]
								a1 += ty.RegexObj.byte_class
								a3 = mem8[a1 + a0]
								a1 = mem64[stack + frame.dfa]
								a0 = mem64[a1 + ty.LazyDfa.trans]
								t0 := cur_off
								t0 += a3
								t0 <<= 2
								t1:32 = mem32[a0 + t0]
								a2 = mem64[stack + frame.stride]
								if t1 == a2 then
									a0 := cache
									a2 := cur_off
									movi @t0, 0x10000
									a3 |= t0
									invoke _dfa_step
									if r0 <s 0 then
										goto .done
									end
									t1 := r0
								end
								movi @t0, ty.DFA_MATCH_BIT
								a0 := t1
								a0 &= t0
								if a0 ~= 0 then
									t0 = 1
									mem64[stack + frame.matched] = t0
									mem64[stack + frame.last_m] = idx
								end
								movi @t0, ty.DFA_ID_MASK
								cur_off := t1
								cur_off &= t0
								if cur_off == 0 then
									goto .rev_after
								end
								idx -= 1
								goto .rev_loop

								// ---- Final Boundary Check at idx == s_lim ----
								.rev_end:
								if cur_off ~= 0 then
									t0 = mem64[stack + frame.s_lim]
									if t0 == 0 then
										a1 = mem64[stack + frame.re]
										a3:32 = mem32[a1 + ty.RegexObj.num_classes]
									else
										t0 -= 1
										a0 = mem8[hay + t0]
										a1 = mem64[stack + frame.re]
										a1 += ty.RegexObj.byte_class
										a3 = mem8[a1 + a0]
									end
									a1 = mem64[stack + frame.dfa]
									a0 = mem64[a1 + ty.LazyDfa.trans]
									t0 := cur_off
									t0 += a3
									t0 <<= 2
									t1:32 = mem32[a0 + t0]
									a2 = mem64[stack + frame.stride]
									if t1 == a2 then
										a0 := cache
										a2 := cur_off
										movi @t0, 0x10000
										a3 |= t0
										invoke _dfa_step
										if r0 <s 0 then
											goto .done
										end
										t1 := r0
									end
									movi @t0, ty.DFA_MATCH_BIT
									t1 &= t0
									if t1 ~= 0 then
										t0 = 1
										mem64[stack + frame.matched] = t0
										t0 = mem64[stack + frame.s_lim]
										mem64[stack + frame.last_m] = t0
									end
								end

								.rev_after:
								r0 = mem64[stack + frame.matched]
								if r0 ~= 0 then
									a1 = mem64[stack + frame.out_st]
									if a1 ~= 0 then
										t0 = mem64[stack + frame.last_m]
										mem64[a1] = t0
									end
									r0 = 1
								end
								.done:
							end
							ret
						end

					// ============================================================================
					// Non-Recursive Sparse-Set PikeVM (Fallback & Windowed Captures)
					// ============================================================================

					// _pike_ensure(cache: *RegexCacheObj) -> 1 ok, 0 OOM
					// Lazily allocates pike_cur_ids, pike_nxt_ids, pike_cur_slots, pike_nxt_slots, pike_eps_stk.
					// Note: pike_cur_slots allocates (nfa_len + 1) * num_slots i64s; row nfa_len is work_slots!
					align 4
					_pike_ensure:
						do
							let cache @ abi.s0, re @ abi.s1, nlen @ abi.s2, slot_bytes @ abi.s3
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
							let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
							t0:32 = mem32[a0 + ty.RegexCacheObj.pike_alloc_n]
							if t0 ~= 0 then
								r0 = 1
								ret
							end
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
								cache := a0
								re = mem64[cache + ty.RegexCacheObj.re]
								nlen:32 = mem32[re + ty.RegexObj.nfa_len]
								if nlen <u 1 then
									nlen = 1
								end
								// num_slots = max(2 * re.num_caps, 2)
								t0:32 = mem32[re + ty.RegexObj.num_caps]
								t0 <<= 1
								if t0 <u 2 then
									t0 = 2
								end
								// slot_bytes = (nlen + 1) * num_slots * 8
								slot_bytes = 0
								t1 := nlen
								t1 += 1
								// Multiply t1 * t0 via small shift-add loop (portable)
								a0 := t1
								a1 := t0
								while a1 ~= 0 do
									t0 := a1
									t0 &= 1
									if t0 ~= 0 then
										slot_bytes += a0
									end
									a0 <<= 1
									a1 >>= 1
								end
								slot_bytes <<= 3
								// Allocate pike_cur_ids (nlen * 4)
								a0 := re
								a1 := nlen
								a1 <<= 2
								invoke _ex_alloc
								if r0 == 0 then
									goto .oom
								end
								mem64[cache + ty.RegexCacheObj.pike_cur_ids] = r0
								// Allocate pike_nxt_ids (nlen * 4)
								a0 := re
								a1 := nlen
								a1 <<= 2
								invoke _ex_alloc
								if r0 == 0 then
									goto .oom
								end
								mem64[cache + ty.RegexCacheObj.pike_nxt_ids] = r0
								// Allocate pike_cur_slots (slot_bytes)
								a0 := re
								a1 := slot_bytes
								invoke _ex_alloc
								if r0 == 0 then
									goto .oom
								end
								mem64[cache + ty.RegexCacheObj.pike_cur_slots] = r0
								// Allocate pike_nxt_slots (slot_bytes)
								a0 := re
								a1 := slot_bytes
								invoke _ex_alloc
								if r0 == 0 then
									goto .oom
								end
								mem64[cache + ty.RegexCacheObj.pike_nxt_slots] = r0
								// Allocate initial pike_eps_stk (64 entries * 16 bytes = 1024 bytes)
								a0 := re
								a1 = 1024
								invoke _ex_alloc
								if r0 == 0 then
									goto .oom
								end
								mem64[cache + ty.RegexCacheObj.pike_eps_stk] = r0
								t0 = 64
								mem32[cache + ty.RegexCacheObj.pike_eps_cap] = t0:32
								mem32[cache + ty.RegexCacheObj.pike_alloc_n] = nlen:32
								r0 = 1
								goto .done
								.oom:
								a1 = mem64[cache + ty.RegexCacheObj.pike_cur_ids]
								if a1 ~= 0 then
									a0 := re
									a2 := nlen
									a2 <<= 2
									invoke _ex_free
									t0 = 0
									mem64[cache + ty.RegexCacheObj.pike_cur_ids] = t0
								end
								a1 = mem64[cache + ty.RegexCacheObj.pike_nxt_ids]
								if a1 ~= 0 then
									a0 := re
									a2 := nlen
									a2 <<= 2
									invoke _ex_free
									t0 = 0
									mem64[cache + ty.RegexCacheObj.pike_nxt_ids] = t0
								end
								a1 = mem64[cache + ty.RegexCacheObj.pike_cur_slots]
								if a1 ~= 0 then
									a0 := re
									a2 := slot_bytes
									invoke _ex_free
									t0 = 0
									mem64[cache + ty.RegexCacheObj.pike_cur_slots] = t0
								end
								a1 = mem64[cache + ty.RegexCacheObj.pike_nxt_slots]
								if a1 ~= 0 then
									a0 := re
									a2 := slot_bytes
									invoke _ex_free
									t0 = 0
									mem64[cache + ty.RegexCacheObj.pike_nxt_slots] = t0
								end
								a1 = mem64[cache + ty.RegexCacheObj.pike_eps_stk]
								if a1 ~= 0 then
									a0 := re
									a2 = 1024
									invoke _ex_free
									t0 = 0
									mem64[cache + ty.RegexCacheObj.pike_eps_stk] = t0
								end
								t0 = 0
								mem32[cache + ty.RegexCacheObj.pike_eps_cap] = t0:32
								mem32[cache + ty.RegexCacheObj.pike_alloc_n] = t0:32
								r0 = 0
								.done:
							end
							ret
						end

					// _pike_ensure_eps(cache: *RegexCacheObj, need_entries: u64) -> 1 ok, 0 OOM
					// Each entry is 16 bytes: (tag_and_id: u64, val: i64).
					align 4
					_pike_ensure_eps:
						do
							let cache @ abi.s0, need @ abi.s1, ncap @ abi.s2
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let r0 @ abi.ret0, t0 @ abi.t0
							t0:32 = mem32[a0 + ty.RegexCacheObj.pike_eps_cap]
							if t0 >=u a1 then
								r0 = 1
								ret
							end
							frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
								cache := a0
								need  := a1
								ncap:32 = mem32[cache + ty.RegexCacheObj.pike_eps_cap]
								if ncap <u 64 then
									ncap = 64
								end
								while ncap <u need do
									ncap <<= 1
								end
								a0 = mem64[cache + ty.RegexCacheObj.re]
								a1 = mem64[cache + ty.RegexCacheObj.pike_eps_stk]
								a2:32 = mem32[cache + ty.RegexCacheObj.pike_eps_cap]
								a2 <<= 4
								a3 := ncap
								a3 <<= 4
								invoke _ex_realloc
								if r0 == 0 then
									goto .done
								end
								mem64[cache + ty.RegexCacheObj.pike_eps_stk] = r0
								mem32[cache + ty.RegexCacheObj.pike_eps_cap] = ncap:32
								r0 = 1
								.done:
							end
							ret
						end

					// _pike_eps(cache: *RegexCacheObj, req: *_PikeEpsReq, start_nid: u64, dst_len_ptr: *u64) -> i64
					// Uses work_slots (row pike_alloc_n of pike_cur_slots) with undo-trail on pike_eps_stk.
					// Returns 1 (hit MATCH), 0 (no match), or -RE_ERR_OOM (-2).
					align 4
					_pike_eps:
						do
							let cache @ abi.s0, req @ abi.s1, stk_p @ abi.s2, work @ abi.s3, nslots @ abi.s4
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(re: u64, nfa_ptr: u64, nfa_len: u64, dlen_p: u64, cgen: u64, st_ptr: u64, undo_bit: u64, slo: u64, shi: u64), align 16
								cache := a0
								req   := a1
								mem64[stack + frame.dlen_p] = a3
								t0 = mem64[cache + ty.RegexCacheObj.re]
								mem64[stack + frame.re] = t0
								t1 = mem64[t0 + ty.RegexObj.nfa_ptr]
								mem64[stack + frame.nfa_ptr] = t1
								t1:32 = mem32[t0 + ty.RegexObj.nfa_len]
								mem64[stack + frame.nfa_len] = t1
								t1:32 = mem32[cache + ty.RegexCacheObj.cur_gen]
								mem64[stack + frame.cgen] = t1
								nslots:32 = mem32[t0 + ty.RegexObj.num_caps]
								nslots <<= 1
								if nslots <u 2 then
									nslots = 2
								end
								// work_slots = pike_cur_slots + (pike_alloc_n * nslots * 8)
								t0:32 = mem32[cache + ty.RegexCacheObj.pike_alloc_n]
								work = 0
								a0 := t0
								a1 := nslots
								while a1 ~= 0 do
									t1 := a1
									t1 &= 1
									if t1 ~= 0 then
										work += a0
									end
									a0 <<= 1
									a1 >>= 1
								end
								work <<= 3
								t0 = mem64[cache + ty.RegexCacheObj.pike_cur_slots]
								work += t0
								t0 = 1
								t0 <<= 63
								mem64[stack + frame.undo_bit] = t0
								// Push initial (start_nid, 0) onto pike_eps_stk
								a0 = mem64[cache + ty.RegexCacheObj.pike_eps_stk]
								mem64[a0] = a2
								t0 = 0
								mem64[a0 + 8] = t0
								stk_p = 1

								.pe_loop:
								if stk_p == 0 then
									r0 = 0
									goto .done
								end
								stk_p -= 1
								a0 = mem64[cache + ty.RegexCacheObj.pike_eps_stk]
								t0 := stk_p
								t0 <<= 4
								a0 += t0
								a1 = mem64[a0]
								a2 = mem64[a0 + 8]
								// Check undo bit (bit 63)
								t0 = mem64[stack + frame.undo_bit]
								t1 := a1
								t1 &= t0
								if t1 ~= 0 then
									movi @t0, 0x7fffffff
									a1 &= t0
									a1 <<= 3
									mem64[work + a1] = a2
									goto .pe_loop
								end
								// Regular NFA state visit
								t0 = mem64[stack + frame.nfa_len]
								if a1 >=u t0 then
									goto .pe_loop
								end
								a0 = mem64[cache + ty.RegexCacheObj.vis_gen]
								t0 := a1
								t0 <<= 2
								t1:32 = mem32[a0 + t0]
								a2 = mem64[stack + frame.cgen]
								if t1 == a2 then
									goto .pe_loop
								end
								mem32[a0 + t0] = a2:32
								// Load NfaState
								a0 := a1
								a0 <<= 4
								t0 = mem64[stack + frame.nfa_ptr]
								a0 += t0
								mem64[stack + frame.st_ptr] = a0
								t0 = mem8[a0 + ty.NfaState.op]
								// MATCH
								if t0 == ty.NfaOp.MATCH then
									a0 = mem64[req + _PikeEpsReq.out_slots]
									if a0 ~= 0 then
										a1 := work
										a2 := nslots
										a2 <<= 3
										invoke _ex_copy
									end
									r0 = 1
									goto .done
								end
								// SPLIT
								if t0 == ty.NfaOp.SPLIT then
									a0 := cache
									a1 := stk_p
									a1 += 2
									invoke _pike_ensure_eps
									if r0 == 0 then
										r0 = 0
										r0 -= ty.RE_ERR_OOM
										goto .done
									end
									a0 = mem64[stack + frame.st_ptr]
									a1 = mem64[cache + ty.RegexCacheObj.pike_eps_stk]
									movi @a3, ty.NFA_NONE
									t1:32 = mem32[a0 + ty.NfaState.out2]
									if t1 ~= a3 then
										t0 := stk_p
										t0 <<= 4
										a2 := a1
										a2 += t0
										mem64[a2] = t1
										t0 = 0
										mem64[a2 + 8] = t0
										stk_p += 1
									end
									t1:32 = mem32[a0 + ty.NfaState.out1]
									if t1 ~= a3 then
										t0 := stk_p
										t0 <<= 4
										a2 := a1
										a2 += t0
										mem64[a2] = t1
										t0 = 0
										mem64[a2 + 8] = t0
										stk_p += 1
									end
									goto .pe_loop
								end
								// LOOK
								if t0 == ty.NfaOp.LOOK then
									a0:32 = mem32[a0 + ty.NfaState.aux]
									t1 = mem64[req + _PikeEpsReq.flags_pk]
									a1 := t1
									a1 &= 0xff
									a2 := t1
									a2 >>= 8
									a2 &= 0xff
									invoke _ex_eval_look
									if r0 == 0 then
										goto .pe_loop
									end
									goto .pe_push_out1
								end
								// CAP_START or CAP_END
								if t0 == ty.NfaOp.CAP_START then
									goto .pe_cap
								end
								if t0 == ty.NfaOp.CAP_END then
									.pe_cap:
									a0 := cache
									a1 := stk_p
									a1 += 2
									invoke _pike_ensure_eps
									if r0 == 0 then
										r0 = 0
										r0 -= ty.RE_ERR_OOM
										goto .done
									end
									a0 = mem64[stack + frame.st_ptr]
									a2:32 = mem32[a0 + ty.NfaState.aux]
									if a2 <u nslots then
										// Push undo entry for work[slot]
										t0 := a2
										t0 <<= 3
										a3 = mem64[work + t0]
										t1 = mem64[stack + frame.undo_bit]
										t1 |= a2
										a1 = mem64[cache + ty.RegexCacheObj.pike_eps_stk]
										t0 := stk_p
										t0 <<= 4
										a1 += t0
										mem64[a1] = t1
										mem64[a1 + 8] = a3
										stk_p += 1
										// Set work[slot] = pos
										t0 := a2
										t0 <<= 3
										t1 = mem64[req + _PikeEpsReq.pos]
										mem64[work + t0] = t1
									end
									goto .pe_push_out1
								end
								// CLEAR_CAPS
								if t0 == ty.NfaOp.CLEAR_CAPS then
									a2:32 = mem32[a0 + ty.NfaState.aux]
									t0 := a2
									t0 &= 0xffff
									t1 := a2
									t1 >>= 16
									t1 &= 0xffff
									if t1 >u nslots then
										t1 := nslots
									end
									mem64[stack + frame.slo] = t0
									mem64[stack + frame.shi] = t1
									if t0 <u t1 then
										a1 := t1
										a1 -= t0
										a1 += stk_p
										a1 += 2
										a0 := cache
										invoke _pike_ensure_eps
										if r0 == 0 then
											r0 = 0
											r0 -= ty.RE_ERR_OOM
											goto .done
										end
										a2 = mem64[stack + frame.slo]
										a3 = mem64[stack + frame.shi]
										while a2 <u a3 do
											t0 := a2
											t0 <<= 3
											r0 = mem64[work + t0]
											t1 = mem64[stack + frame.undo_bit]
											t1 |= a2
											a1 = mem64[cache + ty.RegexCacheObj.pike_eps_stk]
											t0 := stk_p
											t0 <<= 4
											a1 += t0
											mem64[a1] = t1
											mem64[a1 + 8] = r0
											stk_p += 1
											t0 := a2
											t0 <<= 3
											t1 = 0
											t1 -= 1
											mem64[work + t0] = t1
											a2 += 1
										end
									end
									goto .pe_push_out1
								end
								// BYTE or BITSET -> record thread in dst_ids / dst_slots!
								a3 = mem64[stack + frame.dlen_p]
								a2 = mem64[a3]
								// dst_ids[dlen] = nid (recompute nid from (st_ptr - nfa_ptr) >> 4)
								a0 = mem64[stack + frame.st_ptr]
								t0 = mem64[stack + frame.nfa_ptr]
								a0 -= t0
								a0 >>= 4
								a1 = mem64[req + _PikeEpsReq.dst_ids]
								t0 := a2
								t0 <<= 2
								mem32[a1 + t0] = a0:32
								// Copy work_slots -> dst_slots + dlen * nslots * 8
								t0 := a2
								t0 *= nslots
								t0 <<= 3
								a0 = mem64[req + _PikeEpsReq.dst_slots]
								a0 += t0
								a1 := work
								a2 := nslots
								a2 <<= 3
								invoke _ex_copy
								a3 = mem64[stack + frame.dlen_p]
								a2 = mem64[a3]
								a2 += 1
								mem64[a3] = a2
								goto .pe_loop

								.pe_push_out1:
								a0 = mem64[stack + frame.st_ptr]
								t1:32 = mem32[a0 + ty.NfaState.out1]
								movi @a3, ty.NFA_NONE
								if t1 == a3 then
									goto .pe_loop
								end
								a0 := cache
								a1 := stk_p
								a1 += 1
								invoke _pike_ensure_eps
								if r0 == 0 then
									r0 = 0
									r0 -= ty.RE_ERR_OOM
									goto .done
								end
								a0 = mem64[stack + frame.st_ptr]
								t1:32 = mem32[a0 + ty.NfaState.out1]
								a1 = mem64[cache + ty.RegexCacheObj.pike_eps_stk]
								t0 := stk_p
								t0 <<= 4
								a1 += t0
								mem64[a1] = t1
								t0 = 0
								mem64[a1 + 8] = t0
								stk_p += 1
								goto .pe_loop

								.done:
							end
							ret
						end

					// _pike_run(cache: *RegexCacheObj, req: *_PikeReq) -> i64
					// Returns 1 (match), 0 (no match), -RE_ERR_FUEL, or -RE_ERR_OOM.
					align 4
					_pike_run:
						do
							let cache @ abi.s0, req @ abi.s1, pos @ abi.s2, cur_len @ abi.s3, k @ abi.s4
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(re: u64, inp: u64, hay: u64, hlen: u64, nslots: u64, work: u64, cur_ids: u64, nxt_ids: u64, cur_sl: u64, nxt_sl: u64, nxt_len: u64, matched: u64, ch: u64, cur_out1: u64, ereq: u8[40]), align 16
								cache := a0
								req   := a1
								// Ensure PikeVM buffers allocated
								a0 := cache
								invoke _pike_ensure
								if r0 == 0 then
									r0 = 0
									r0 -= ty.RE_ERR_OOM
									goto .done
								end
								t0 = mem64[cache + ty.RegexCacheObj.re]
								mem64[stack + frame.re] = t0
								t1 = mem64[req + _PikeReq.inp]
								mem64[stack + frame.inp] = t1
								a0 = mem64[t1 + ty.RegexInput.hay]
								mem64[stack + frame.hay] = a0
								a0 = mem64[t1 + ty.RegexInput.hay_len]
								mem64[stack + frame.hlen] = a0
								a0:32 = mem32[t0 + ty.RegexObj.num_caps]
								a0 <<= 1
								if a0 <u 2 then
									a0 = 2
								end
								mem64[stack + frame.nslots] = a0
								// Compute work_slots = pike_cur_slots + pike_alloc_n * nslots * 8
								t1:32 = mem32[cache + ty.RegexCacheObj.pike_alloc_n]
								a2 = 0
								a1 := a0
								while a1 ~= 0 do
									t0 := a1
									t0 &= 1
									if t0 ~= 0 then
										a2 += t1
									end
									t1 <<= 1
									a1 >>= 1
								end
								a2 <<= 3
								t0 = mem64[cache + ty.RegexCacheObj.pike_cur_slots]
								a2 += t0
								mem64[stack + frame.work] = a2
								// Initialize cur/nxt pointers
								t0 = mem64[cache + ty.RegexCacheObj.pike_cur_ids]
								mem64[stack + frame.cur_ids] = t0
								t0 = mem64[cache + ty.RegexCacheObj.pike_nxt_ids]
								mem64[stack + frame.nxt_ids] = t0
								t0 = mem64[cache + ty.RegexCacheObj.pike_cur_slots]
								mem64[stack + frame.cur_sl] = t0
								t0 = mem64[cache + ty.RegexCacheObj.pike_nxt_slots]
								mem64[stack + frame.nxt_sl] = t0
								t0 = 0
								mem64[stack + frame.matched] = t0
								mem64[stack + frame.nxt_len] = t0
								pos = mem64[req + _PikeReq.start_pos]
								cur_len = 0

								// Seed initial thread at start_pos
								a0 := cache
								invoke _ex_next_gen
								// Compute prev_flags (in callee-saved k) and next_flags at pos
								if pos == 0 then
									k = 4
								else
									t0 := pos
									t0 -= 1
									a1 = mem64[stack + frame.hay]
									a0 = mem8[a1 + t0]
									invoke _ex_is_word
									k := r0
									t0 := pos
									t0 -= 1
									a1 = mem64[stack + frame.hay]
									t1 = mem8[a1 + t0]
									if t1 == 10 then
										k |= 2
									elseif t1 == 13 then
										k |= 2
									end
								end
								t0 = mem64[stack + frame.hlen]
								if pos >=u t0 then
									a3 = 4
								else
									a1 = mem64[stack + frame.hay]
									a0 = mem8[a1 + pos]
									invoke _ex_is_word
									a3 := r0
									a1 = mem64[stack + frame.hay]
									t1 = mem8[a1 + pos]
									if t1 == 10 then
										a3 |= 2
									elseif t1 == 13 then
										a3 |= 2
									end
								end
								a3 <<= 8
								k |= a3
								// Fill work_slots with -1
								a0 = mem64[stack + frame.work]
								a1 = mem64[stack + frame.nslots]
								t0 = 0
								t0 -= 1
								t1 = 0
								while t1 <u a1 do
									a3 := t1
									a3 <<= 3
									mem64[a0 + a3] = t0
									t1 += 1
								end
								// Populate ereq for initial seed into cur_ids/cur_sl
								addr_stack @a1, frame.ereq
								t0 = mem64[stack + frame.cur_ids]
								mem64[a1 + _PikeEpsReq.dst_ids] = t0
								t0 = mem64[stack + frame.cur_sl]
								mem64[a1 + _PikeEpsReq.dst_slots] = t0
								t0 = mem64[req + _PikeReq.out_slots]
								mem64[a1 + _PikeEpsReq.out_slots] = t0
								mem64[a1 + _PikeEpsReq.pos] = pos
								mem64[a1 + _PikeEpsReq.flags_pk] = k
								t0 = 0
								mem64[stack + frame.nxt_len] = t0
								a0 := cache
								t0 = mem64[stack + frame.re]
								a2:32 = mem32[t0 + ty.RegexObj.fwd_start]
								addr_stack @a3, frame.nxt_len
								invoke _pike_eps
								if r0 <s 0 then
									goto .done
								end
								if r0 ~= 0 then
									t0 = 1
									mem64[stack + frame.matched] = t0
								end
								cur_len = mem64[stack + frame.nxt_len]

								// ---- PikeVM Main Byte Loop ----
								.pk_loop:
								t0 = mem64[req + _PikeReq.end_limit]
								if pos >=u t0 then
									goto .pk_finish
								end
								if cur_len == 0 then
									t0 = mem64[req + _PikeReq.anchored]
									t1 = mem64[stack + frame.matched]
									t0 |= t1
									if t0 ~= 0 then
										goto .pk_finish
									end
								end
								// ---- Fast Path: 1-thread anchored deterministic step (zero slot copies!) ----
								if cur_len == 1 then
									t0 = mem64[req + _PikeReq.anchored]
									if t0 ~= 0 then
										t1 = mem64[stack + frame.matched]
										if t1 == 0 then
											a0 = mem64[stack + frame.inp]
											t0 = mem64[a0 + ty.RegexInput.fuel]
											if t0 == 0 then
												a0 = mem64[stack + frame.hay]
												t0 = mem8[a0 + pos]
												mem64[stack + frame.ch] = t0
												a1 = mem64[stack + frame.cur_ids]
												a2:32 = mem32[a1]
												a2 <<= 4
												a0 = mem64[stack + frame.re]
												a3 = mem64[a0 + ty.RegexObj.nfa_ptr]
												a2 += a3
												t1 = mem8[a2]
												if t1 == ty.NfaOp.BYTE then
													a1:32 = mem32[a2 + ty.NfaState.aux]
													a3 := a1
													a3 &= 0xff
													if t0 <u a3 then
														goto .pk_finish
													end
													a1 >>= 8
													a1 &= 0xff
													if t0 >u a1 then
														goto .pk_finish
													end
												elseif t1 == ty.NfaOp.BITSET then
													a1:32 = mem32[a2 + ty.NfaState.aux]
													a1 <<= 5
													a3 = mem64[a0 + ty.RegexObj.bitsets_ptr]
													a1 += a3
													a3 := t0
													a3 >>= 3
													a1 = mem8[a1 + a3]
													addr @a3, _bit_mask8
													t1 := t0
													t1 &= 7
													a3 = mem8[a3 + t1]
													a1 &= a3
													if a1 == 0 then
														goto .pk_finish
													end
												else
													goto .pk_slow_byte
												end
												// Accepted byte in-place! Follow deterministic CAP_START/CAP_END chain
												pos += 1
												a2:32 = mem32[a2 + ty.NfaState.out1]
												movi @a3, ty.NFA_NONE
												if a2 == a3 then
													goto .pk_finish
												end
												a0 = mem64[stack + frame.re]
												a1 = mem64[a0 + ty.RegexObj.nfa_ptr]
												.pk_fast_eps:
												t0 := a2
												t0 <<= 4
												t0 += a1
												t1 = mem8[t0]
												if t1 <=u ty.NfaOp.BITSET then
													a3 = mem64[stack + frame.cur_ids]
													mem32[a3] = a2:32
													goto .pk_loop
												end
												if t1 == ty.NfaOp.CAP_START then
													goto .pk_fast_cap
												end
												if t1 == ty.NfaOp.CAP_END then
													.pk_fast_cap:
													a3:32 = mem32[t0 + ty.NfaState.aux]
													a0 = mem64[stack + frame.nslots]
													if a3 <u a0 then
														a3 <<= 3
														a0 = mem64[stack + frame.cur_sl]
														mem64[a0 + a3] = pos
													end
													a2:32 = mem32[t0 + ty.NfaState.out1]
													movi @a3, ty.NFA_NONE
													if a2 == a3 then
														goto .pk_finish
													end
													goto .pk_fast_eps
												end
												// Hit SPLIT / LOOK / CLEAR_CAPS / MATCH -> hand off nid in a2 to _pike_eps
												mem64[stack + frame.cur_out1] = a2
												t0 = mem64[stack + frame.ch]
												a1 = mem64[stack + frame.re]
												t1:32 = mem32[a1 + ty.RegexObj.has_look]
												if t1 == 0 then
													k = 0
													t0 = mem64[stack + frame.hlen]
													if pos >=u t0 then
														k = 0x400
													end
												else
													t1 &= 1
													if t1 ~= 0 then
														a0 := t0
														invoke _ex_is_word
														k := r0
														t0 = mem64[stack + frame.ch]
													else
														k = 0
													end
													if t0 == 10 then
														k |= 2
													elseif t0 == 13 then
														k |= 2
													end
													t0 = mem64[stack + frame.hlen]
													if pos >=u t0 then
														a3 = 4
													else
														a1 = mem64[stack + frame.re]
														t1:32 = mem32[a1 + ty.RegexObj.has_look]
														t1 &= 1
														if t1 ~= 0 then
															a1 = mem64[stack + frame.hay]
															a0 = mem8[a1 + pos]
															invoke _ex_is_word
															a3 := r0
														else
															a3 = 0
														end
														a1 = mem64[stack + frame.hay]
														t1 = mem8[a1 + pos]
														if t1 == 10 then
															a3 |= 2
														elseif t1 == 13 then
															a3 |= 2
														end
													end
													a3 <<= 8
													k |= a3
												end
												addr_stack @a1, frame.ereq
												t0 = mem64[stack + frame.nxt_ids]
												mem64[a1 + _PikeEpsReq.dst_ids] = t0
												t0 = mem64[stack + frame.nxt_sl]
												mem64[a1 + _PikeEpsReq.dst_slots] = t0
												t0 = mem64[req + _PikeReq.out_slots]
												mem64[a1 + _PikeEpsReq.out_slots] = t0
												mem64[a1 + _PikeEpsReq.pos] = pos
												mem64[a1 + _PikeEpsReq.flags_pk] = k
												a0 := cache
												invoke _ex_next_gen
												t0 = 0
												mem64[stack + frame.nxt_len] = t0
												a0 = mem64[stack + frame.work]
												a1 = mem64[stack + frame.cur_sl]
												a2 = mem64[stack + frame.nslots]
												a2 <<= 3
												invoke _ex_copy
												a0 := cache
												addr_stack @a1, frame.ereq
												a2 = mem64[stack + frame.cur_out1]
												addr_stack @a3, frame.nxt_len
												invoke _pike_eps
												if r0 <s 0 then
													goto .done
												end
												if r0 ~= 0 then
													t0 = 1
													mem64[stack + frame.matched] = t0
												end
												goto .pk_swap
											end
										end
									end
								end
								.pk_slow_byte:
								// Fuel check
								a0 = mem64[stack + frame.inp]
								a1 = 1
								invoke _ex_charge_fuel
								if r0 == 0 then
									r0 = 0
									r0 -= ty.RE_ERR_FUEL
									goto .done
								end
								// Read hay[pos], advance pos += 1
								a0 = mem64[stack + frame.hay]
								t0 = mem8[a0 + pos]
								mem64[stack + frame.ch] = t0
								pos += 1
								// Compute prev_flags (in callee-saved k) and next_flags at NEW pos
								// Fast-path when pattern has no word-boundary or multiline look assertions
								// Note: EOI (0x400 when pos >= hlen) is always needed for '$' (LookKind.EOI)!
								a1 = mem64[stack + frame.re]
								t1:32 = mem32[a1 + ty.RegexObj.has_look]
								if t1 == 0 then
									k = 0
									t0 = mem64[stack + frame.hlen]
									if pos >=u t0 then
										k = 0x400
									end
								else
									t1 &= 1
									if t1 ~= 0 then
										a0 := t0
										invoke _ex_is_word
										k := r0
										t0 = mem64[stack + frame.ch]
									else
										k = 0
									end
									if t0 == 10 then
										k |= 2
									elseif t0 == 13 then
										k |= 2
									end
									t0 = mem64[stack + frame.hlen]
									if pos >=u t0 then
										a3 = 4
									else
										a1 = mem64[stack + frame.re]
										t1:32 = mem32[a1 + ty.RegexObj.has_look]
										t1 &= 1
										if t1 ~= 0 then
											a1 = mem64[stack + frame.hay]
											a0 = mem8[a1 + pos]
											invoke _ex_is_word
											a3 := r0
										else
											a3 = 0
										end
										a1 = mem64[stack + frame.hay]
										t1 = mem8[a1 + pos]
										if t1 == 10 then
											a3 |= 2
										elseif t1 == 13 then
											a3 |= 2
										end
									end
									a3 <<= 8
									k |= a3
								end
								// Setup ereq for nxt_ids / nxt_sl
								addr_stack @a1, frame.ereq
								t0 = mem64[stack + frame.nxt_ids]
								mem64[a1 + _PikeEpsReq.dst_ids] = t0
								t0 = mem64[stack + frame.nxt_sl]
								mem64[a1 + _PikeEpsReq.dst_slots] = t0
								t0 = mem64[req + _PikeReq.out_slots]
								mem64[a1 + _PikeEpsReq.out_slots] = t0
								mem64[a1 + _PikeEpsReq.pos] = pos
								mem64[a1 + _PikeEpsReq.flags_pk] = k
								// Bump cur_gen, reset nxt_len = 0
								a0 := cache
								invoke _ex_next_gen
								t0 = 0
								mem64[stack + frame.nxt_len] = t0

								// Step all active threads k = 0 .. cur_len - 1
								k = 0
								.pk_thr:
								if k >=u cur_len then
									goto .pk_unanch_seed
								end
								a0 = mem64[stack + frame.cur_ids]
								t0 := k
								t0 <<= 2
								a1:32 = mem32[a0 + t0]
								a1 <<= 4
								a0 = mem64[stack + frame.re]
								t0 = mem64[a0 + ty.RegexObj.nfa_ptr]
								a1 += t0
								// Preload out1 before _ex_byte_accepts so we don't recompute st_ptr twice
								a3:32 = mem32[a1 + ty.NfaState.out1]
								mem64[stack + frame.cur_out1] = a3
								a2 = mem64[stack + frame.ch]
								invoke _ex_byte_accepts
								if r0 == 0 then
									k += 1
									goto .pk_thr
								end
								a2 = mem64[stack + frame.cur_out1]
								movi @a3, ty.NFA_NONE
								if a2 == a3 then
									k += 1
									goto .pk_thr
								end
								// Copy cur_sl[k * nslots] -> work
								t0 := k
								a1 = mem64[stack + frame.nslots]
								t0 *= a1
								t0 <<= 3
								a1 = mem64[stack + frame.cur_sl]
								a1 += t0
								a0 = mem64[stack + frame.work]
								a2 = mem64[stack + frame.nslots]
								a2 <<= 3
								invoke _ex_copy
								// Run _pike_eps on saved out1
								a2 = mem64[stack + frame.cur_out1]
								a0 := cache
								addr_stack @a1, frame.ereq
								addr_stack @a3, frame.nxt_len
								invoke _pike_eps
								if r0 <s 0 then
									goto .done
								end
								if r0 ~= 0 then
									t0 = 1
									mem64[stack + frame.matched] = t0
									// Leftmost-first truncation: drop all lower-priority threads!
									goto .pk_swap
								end
								k += 1
								goto .pk_thr

								.pk_unanch_seed:
								// If unanchored and not yet matched, seed a fresh start at pos
								t0 = mem64[req + _PikeReq.anchored]
								t1 = mem64[stack + frame.matched]
								t0 |= t1
								if t0 == 0 then
									a0 = mem64[stack + frame.work]
									a1 = mem64[stack + frame.nslots]
									t0 = 0
									t0 -= 1
									t1 = 0
									while t1 <u a1 do
										a3 := t1
										a3 <<= 3
										mem64[a0 + a3] = t0
										t1 += 1
									end
									a0 := cache
									addr_stack @a1, frame.ereq
									t0 = mem64[stack + frame.re]
									a2:32 = mem32[t0 + ty.RegexObj.fwd_start]
									addr_stack @a3, frame.nxt_len
									invoke _pike_eps
									if r0 <s 0 then
										goto .done
									end
									if r0 ~= 0 then
										t0 = 1
										mem64[stack + frame.matched] = t0
									end
								end

								.pk_swap:
								// Swap cur_ids <-> nxt_ids and cur_sl <-> nxt_sl
								t0 = mem64[stack + frame.cur_ids]
								t1 = mem64[stack + frame.nxt_ids]
								mem64[stack + frame.cur_ids] = t1
								mem64[stack + frame.nxt_ids] = t0
								t0 = mem64[stack + frame.cur_sl]
								t1 = mem64[stack + frame.nxt_sl]
								mem64[stack + frame.cur_sl] = t1
								mem64[stack + frame.nxt_sl] = t0
								cur_len = mem64[stack + frame.nxt_len]
								goto .pk_loop

								.pk_finish:
								r0 = mem64[stack + frame.matched]
								.done:
							end
							ret
						end

					// ============================================================================
					// Teddy Exact Literal Verifier (Pattern Order for Leftmost-First Semantics)
					// ============================================================================

					// _pref_teddy_verify(re: *RegexObj, cand_ptr: *const u8, rem_len: u64, bmask: u64) -> i64
					// Checks all LitEntry items in pattern order 0..lit_count-1 whose bucket bit is in bmask.
					// Returns matched literal length (>= 0) on hit, or -1 on miss.
					align 4
					_pref_teddy_verify:
						do
							let re @ abi.s0, cptr @ abi.s1, rlen @ abi.s2, bmask @ abi.s3, k @ abi.s4
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lcnt: u64, lents: u64, larena: u64), align 16
								re    := a0
								cptr  := a1
								rlen  := a2
								bmask := a3
								t0:32 = mem32[re + ty.RegexObj.lit_count]
								mem64[stack + frame.lcnt] = t0
								t0 = mem64[re + ty.RegexObj.lit_entries]
								mem64[stack + frame.lents] = t0
								t0 = mem64[re + ty.RegexObj.lit_arena]
								mem64[stack + frame.larena] = t0
								k = 0
								.tv_loop:
								t0 = mem64[stack + frame.lcnt]
								if k >=u t0 then
									r0 = 0
									r0 -= 1
									goto .done
								end
								a0 = mem64[stack + frame.lents]
								t0 := k
								t0 <<= 4
								a0 += t0
								t1:32 = mem32[a0 + ty.LitEntry.bucket]
								t1 &= 7
								addr @a1, _bit_mask8
								t1 = mem8[a1 + t1]
								t1 &= bmask
								if t1 ~= 0 then
									a2:32 = mem32[a0 + ty.LitEntry.len]
									if a2 <=u rlen then
										a1:32 = mem32[a0 + ty.LitEntry.off]
										t0 = mem64[stack + frame.larena]
										a1 += t0
										a3 = 0
										while a3 <u a2 do
											t0 = mem8[cptr + a3]
											t1 = mem8[a1 + a3]
											if t0 ~= t1 then
												goto .tv_next
											end
											a3 += 1
										end
										r0 := a2
										goto .done
									end
								end
								.tv_next:
								k += 1
								goto .tv_loop
								.done:
							end
							ret
						end

					// ============================================================================
					// Public API Exports
					// ============================================================================

					// cache_new(re: *const u8, dfa_budget_bytes: usize): *u8
					align 4
					cache_new:
						do
							let re @ abi.s0, budget @ abi.s1, cache @ abi.s2, vcap @ abi.s3
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
							let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
							if a0 == 0 then
								r0 = 0
								ret
							end
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
								re     := a0
								budget := a1
								if budget == 0 then
									movi @budget, _EX_DEFAULT_BUDGET
								end
								// Allocate RegexCacheObj (368 bytes)
								a0 := re
								a1 = ty.RegexCacheObj.SIZE
								invoke _ex_alloc
								if r0 == 0 then
									goto .done
								end
								cache := r0
								a0 := cache
								a1 = ty.RegexCacheObj.SIZE
								invoke _ex_zero
								mem64[cache + ty.RegexCacheObj.re] = re
								mem64[cache + ty.RegexCacheObj.dfa_budget] = budget
								// vis_cap = max(nfa_len, rev_len, 16)
								vcap:32 = mem32[re + ty.RegexObj.nfa_len]
								t0:32 = mem32[re + ty.RegexObj.rev_len]
								if t0 >u vcap then
									vcap := t0
								end
								if vcap <u 16 then
									vcap = 16
								end
								// Allocate & zero vis_gen
								a0 := re
								a1 := vcap
								a1 <<= 2
								invoke _ex_alloc
								if r0 == 0 then
									goto .fail
								end
								mem64[cache + ty.RegexCacheObj.vis_gen] = r0
								mem32[cache + ty.RegexCacheObj.vis_cap] = vcap:32
								a0 := r0
								a1 := vcap
								a1 <<= 2
								invoke _ex_zero
								// Allocate eps_stk (max(vcap * 2, 64))
								t0 := vcap
								t0 <<= 1
								if t0 <u 64 then
									t0 = 64
								end
								mem32[cache + ty.RegexCacheObj.eps_cap] = t0:32
								a0 := re
								a1 := t0
								a1 <<= 2
								invoke _ex_alloc
								if r0 == 0 then
									goto .fail
								end
								mem64[cache + ty.RegexCacheObj.eps_stk] = r0
								// Allocate tmp_ids (max(vcap, 64))
								t0 := vcap
								if t0 <u 64 then
									t0 = 64
								end
								mem32[cache + ty.RegexCacheObj.tmp_ids_cap] = t0:32
								a0 := re
								a1 := t0
								a1 <<= 2
								invoke _ex_alloc
								if r0 == 0 then
									goto .fail
								end
								mem64[cache + ty.RegexCacheObj.tmp_ids] = r0
								// Initialize Forward LazyDfa
								a0 := re
								a1 := cache
								a1 += ty.RegexCacheObj.fwd
								a2 := budget
								invoke _dfa_init
								if r0 == 0 then
									goto .fail
								end
								r0 := cache
								goto .done
								.fail:
								a0 := cache
								invoke cache_free
								r0 = 0
								.done:
							end
							ret
						end

					// cache_free(cache: *u8)
					align 4
					cache_free:
						do
							let cache @ abi.s0, re @ abi.s1, palloc @ abi.s2, sbytes @ abi.s3
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
							let t0 @ abi.t0, t1 @ abi.t1
							if a0 == 0 then
								ret
							end
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
								cache := a0
								re = mem64[cache + ty.RegexCacheObj.re]
								// Free Forward & Reverse LazyDfas
								a0 := re
								a1 := cache
								a1 += ty.RegexCacheObj.fwd
								invoke _dfa_free
								a0 := re
								a1 := cache
								a1 += ty.RegexCacheObj.rev
								invoke _dfa_free
								// Free shared scratch
								a1 = mem64[cache + ty.RegexCacheObj.vis_gen]
								if a1 ~= 0 then
									a0 := re
									a2:32 = mem32[cache + ty.RegexCacheObj.vis_cap]
									a2 <<= 2
									invoke _ex_free
								end
								a1 = mem64[cache + ty.RegexCacheObj.eps_stk]
								if a1 ~= 0 then
									a0 := re
									a2:32 = mem32[cache + ty.RegexCacheObj.eps_cap]
									a2 <<= 2
									invoke _ex_free
								end
								a1 = mem64[cache + ty.RegexCacheObj.tmp_ids]
								if a1 ~= 0 then
									a0 := re
									a2:32 = mem32[cache + ty.RegexCacheObj.tmp_ids_cap]
									a2 <<= 2
									invoke _ex_free
								end
								// Free PikeVM buffers if allocated
								palloc:32 = mem32[cache + ty.RegexCacheObj.pike_alloc_n]
								if palloc ~= 0 then
									t0:32 = mem32[re + ty.RegexObj.num_caps]
									t0 <<= 1
									if t0 <u 2 then
										t0 = 2
									end
									sbytes = 0
									t1 := palloc
									t1 += 1
									a0 := t1
									a1 := t0
									while a1 ~= 0 do
										t0 := a1
										t0 &= 1
										if t0 ~= 0 then
											sbytes += a0
										end
										a0 <<= 1
										a1 >>= 1
									end
									sbytes <<= 3
									a1 = mem64[cache + ty.RegexCacheObj.pike_cur_ids]
									if a1 ~= 0 then
										a0 := re
										a2 := palloc
										a2 <<= 2
										invoke _ex_free
									end
									a1 = mem64[cache + ty.RegexCacheObj.pike_nxt_ids]
									if a1 ~= 0 then
										a0 := re
										a2 := palloc
										a2 <<= 2
										invoke _ex_free
									end
									a1 = mem64[cache + ty.RegexCacheObj.pike_cur_slots]
									if a1 ~= 0 then
										a0 := re
										a2 := sbytes
										invoke _ex_free
									end
									a1 = mem64[cache + ty.RegexCacheObj.pike_nxt_slots]
									if a1 ~= 0 then
										a0 := re
										a2 := sbytes
										invoke _ex_free
									end
									a1 = mem64[cache + ty.RegexCacheObj.pike_eps_stk]
									if a1 ~= 0 then
										a0 := re
										a2:32 = mem32[cache + ty.RegexCacheObj.pike_eps_cap]
										a2 <<= 4
										invoke _ex_free
									end
								end
								// Free RegexCacheObj itself
								a0 := re
								a1 := cache
								a2 = ty.RegexCacheObj.SIZE
								invoke _ex_free
							end
							ret
						end

					// is_match(re: *const u8, cache: *u8, inp: *RegexInput): i64
					align 4
					is_match:
						do
							let re @ abi.s0, cache @ abi.s1, inp @ abi.s2, pos @ abi.s3, hay @ abi.s4
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
							if a0 == 0 then
								r0 = 0
								r0 -= ty.RE_ERR_BAD_ARG
								ret
							end
							if a1 == 0 then
								r0 = 0
								r0 -= ty.RE_ERR_BAD_ARG
								ret
							end
							if a2 == 0 then
								r0 = 0
								r0 -= ty.RE_ERR_BAD_ARG
								ret
							end
							t0 = mem64[a2 + ty.RegexInput.start_idx]
							t1 = mem64[a2 + ty.RegexInput.hay_len]
							if t0 >u t1 then
								r0 = 0
								r0 -= ty.RE_ERR_BAD_ARG
								ret
							end
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hlen: u64, anch: u64, pkind: u64, cand: u64, bmask: u64, min_len: u64, max_len: u64, suf_len: u64, win_s: u64, win_e: u64, sub_inp: u8[40], preq: u8[40]), align 16
								re    := a0
								cache := a1
								inp   := a2
								hay = mem64[inp + ty.RegexInput.hay]
								t0 = mem64[inp + ty.RegexInput.hay_len]
								mem64[stack + frame.hlen] = t0
								pos = mem64[inp + ty.RegexInput.start_idx]
								// Check anchored flag
								t0:32 = mem32[re + ty.RegexObj.flags]
								t1:32 = mem32[inp + ty.RegexInput.flags]
								t0 |= t1
								t0 &= ty.RE_FLAG_ANCHORED
								if t0 ~= 0 then
									t0 = 1
								else
									// SOI-anchored pattern (^ without /m): fwd_start(CAP_START) -> LOOK(SOI)
									a0 = mem64[re + ty.RegexObj.nfa_ptr]
									a1:32 = mem32[re + ty.RegexObj.fwd_start]
									a1 <<= 4
									a1 += a0
									a2 = mem8[a1]
									if a2 == ty.NfaOp.CAP_START then
										a1:32 = mem32[a1 + ty.NfaState.out1]
										movi @a3, ty.NFA_NONE
										if a1 ~= a3 then
											a1 <<= 4
											a1 += a0
											a2 = mem8[a1]
										else
											a2 = 255
										end
									end
									if a2 == ty.NfaOp.LOOK then
										a3:32 = mem32[a1 + ty.NfaState.aux]
										if a3 == ty.LookKind.SOI then
											if pos ~= 0 then
												r0 = 0
												goto .done
											end
											t0 = 1
										end
									end
								end
								mem64[stack + frame.anch] = t0
								// ---- Unanchored Prefilter Fast Paths ----
								if t0 == 0 then
									t1:32 = mem32[re + ty.RegexObj.pref_kind]
									mem64[stack + frame.pkind] = t1
									// EXACT_BYTE1
									if t1 == ty.PrefKind.EXACT_BYTE1 then
										t0 = mem64[re + ty.RegexConfig.find_byte_fn]
										if t0 ~= 0 then
											a0 := hay
											a0 += pos
											a1 = mem64[stack + frame.hlen]
											a1 -= pos
											a2:32 = mem32[re + ty.RegexObj.pref_byte]
											invoke_ind @t0 // advise:contract _cb_scan3
											mem64[stack + frame.cand] = r0
											mem64[stack + frame.bmask] = r1
											if r1 == 0 then
												t0 = mem64[stack + frame.hlen]
												t0 -= pos
											else
												t0 := r0
											end
											t0 >>= 6
											t0 += 1
											a0 := inp
											a1 := t0
											invoke _ex_charge_fuel
											if r0 == 0 then
												r0 = 0
												r0 -= ty.RE_ERR_FUEL
												goto .done
											end
											r0 = mem64[stack + frame.bmask]
											goto .done
										end
									end
									// EXACT_MEM
									if t1 == ty.PrefKind.EXACT_MEM then
										t0 = mem64[re + ty.RegexConfig.find_mem_fn]
										if t0 ~= 0 then
											a0 := hay
											a0 += pos
											a1 = mem64[stack + frame.hlen]
											a1 -= pos
											a2 := re
											a2 += ty.RegexObj.needle
											invoke_ind @t0 // advise:contract _cb_scan3
											mem64[stack + frame.cand] = r0
											mem64[stack + frame.bmask] = r1
											if r1 == 0 then
												t0 = mem64[stack + frame.hlen]
												t0 -= pos
											else
												t0 := r0
											end
											t0 >>= 6
											t0 += 1
											a0 := inp
											a1 := t0
											invoke _ex_charge_fuel
											if r0 == 0 then
												r0 = 0
												r0 -= ty.RE_ERR_FUEL
												goto .done
											end
											r0 = mem64[stack + frame.bmask]
											goto .done
										end
									end
									// EXACT_TEDDY
									if t1 == ty.PrefKind.EXACT_TEDDY then
										t0:32 = mem32[re + ty.RegexObj.pref_use_2mask]
										if t0 ~= 0 then
											t1 = mem64[re + ty.RegexConfig.teddy2_fn]
										else
											t1 = mem64[re + ty.RegexConfig.teddy1_fn]
										end
										if t1 ~= 0 then
											t0:32 = mem32[re + ty.RegexObj.pref_byte]
											t1 := t0
											t1 &= 0xFFFF
											mem64[stack + frame.min_len] = t1
											t0 >>= 16
											mem64[stack + frame.max_len] = t0 // w_off
											.im_eteddy:
											t0 = mem64[stack + frame.hlen]
											if pos >=u t0 then
												r0 = 0
												goto .done
											end
											t0 -= pos
											t1 = mem64[stack + frame.min_len]
											if t0 <u t1 then
												r0 = 0
												goto .done
											end
											a0 := hay
											a0 += pos
											t1 = mem64[stack + frame.max_len]
											a0 += t1
											a1 := t0
											a1 -= t1
											a2 := re
											a2 += ty.RegexObj.teddy
											t0:32 = mem32[re + ty.RegexObj.pref_use_2mask]
											if t0 ~= 0 then
												t1 = mem64[re + ty.RegexConfig.teddy2_fn]
											else
												t1 = mem64[re + ty.RegexConfig.teddy1_fn]
											end
											invoke_ind @t1 // advise:contract _cb_scan3
											mem64[stack + frame.cand] = r0
											mem64[stack + frame.bmask] = r1
											if r1 == 0 then
												t0 = mem64[stack + frame.hlen]
												t0 -= pos
												t1 = mem64[stack + frame.max_len]
												t0 -= t1
											else
												t0 := r0
											end
											t0 >>= 6
											t0 += 1
											a0 := inp
											a1 := t0
											invoke _ex_charge_fuel
											if r0 == 0 then
												r0 = 0
												r0 -= ty.RE_ERR_FUEL
												goto .done
											end
											a3 = mem64[stack + frame.bmask]
											if a3 == 0 then
												r0 = 0
												goto .done
											end
											t0 = mem64[stack + frame.cand]
											pos += t0
											a0 := re
											a1 := hay
											a1 += pos
											a2 = mem64[stack + frame.hlen]
											a2 -= pos
											invoke _pref_teddy_verify
											if r0 >=s 0 then
												r0 = 1
												goto .done
											end
											pos += 1
											goto .im_eteddy
										end
									end
									// EXACT_SUFFIX_MEM
									t1 = mem64[stack + frame.pkind]
									if t1 == ty.PrefKind.EXACT_SUFFIX_MEM then
										t0 = mem64[re + ty.RegexConfig.find_mem_fn]
										if t0 ~= 0 then
											t0:32 = mem32[re + ty.RegexObj.pref_byte]
											t1 := t0
											t1 &= 0xFFFF
											mem64[stack + frame.min_len] = t1
											t0 >>= 16
											mem64[stack + frame.max_len] = t0
											a0 := re
											a0 += ty.RegexObj.needle
											t0 = mem64[a0 + scan.MemNeedle.len]
											mem64[stack + frame.suf_len] = t0
											.im_esuf:
											t0 = mem64[stack + frame.hlen]
											if pos >=u t0 then
												r0 = 0
												goto .done
											end
											t0 -= pos
											t1 = mem64[stack + frame.min_len]
											if t0 <u t1 then
												r0 = 0
												goto .done
											end
											a3 := pos
											a3 += t1
											t0 = mem64[stack + frame.suf_len]
											a3 -= t0
											mem64[stack + frame.win_s] = a3 // scan_off
											a0 := hay
											a0 += a3
											a1 = mem64[stack + frame.hlen]
											a1 -= a3
											a2 := re
											a2 += ty.RegexObj.needle
											t1 = mem64[re + ty.RegexConfig.find_mem_fn]
											invoke_ind @t1 // advise:contract _cb_scan3
											mem64[stack + frame.cand] = r0
											mem64[stack + frame.bmask] = r1
											if r1 == 0 then
												t0 = mem64[stack + frame.hlen]
												t1 = mem64[stack + frame.win_s]
												t0 -= t1
											else
												t0 := r0
											end
											t0 >>= 6
											t0 += 1
											a0 := inp
											a1 := t0
											invoke _ex_charge_fuel
											if r0 == 0 then
												r0 = 0
												r0 -= ty.RE_ERR_FUEL
												goto .done
											end
											t0 = mem64[stack + frame.bmask]
											if t0 == 0 then
												r0 = 0
												goto .done
											end
											// end_cand = scan_off + off + suf_len
											t0 = mem64[stack + frame.win_s]
											t1 = mem64[stack + frame.cand]
											t0 += t1
											t1 = mem64[stack + frame.suf_len]
											t0 += t1
											// win_end = end_cand - min_len
											t1 := t0
											a0 = mem64[stack + frame.min_len]
											t1 -= a0
											mem64[stack + frame.win_e] = t1
											// overflow-safe win_start
											a0 := t0
											a0 -= pos
											a1 = mem64[stack + frame.max_len]
											if a0 >u a1 then
												t0 -= a1
											else
												t0 := pos
											end
											mem64[stack + frame.win_s] = t0
											.im_esuf_ver:
											t0 = mem64[stack + frame.win_s]
											t1 = mem64[stack + frame.win_e]
											if t0 >u t1 then
												pos := t1
												pos += 1
												goto .im_esuf
											end
											a0 := re
											a1 := hay
											a1 += t0
											a2 = mem64[stack + frame.hlen]
											a2 -= t0
											a3 = 0xFF
											invoke _pref_teddy_verify
											if r0 >=s 0 then
												r0 = 1
												goto .done
											end
											t0 = mem64[stack + frame.win_s]
											t0 += 1
											mem64[stack + frame.win_s] = t0
											goto .im_esuf_ver
										end
									end
									// PREFIX_BYTE / PREFIX_MEM / PREFIX_TEDDY -> Anchored Forward Lazy DFA verify
									t1 = mem64[stack + frame.pkind]
									if t1 >=u ty.PrefKind.PREFIX_BYTE then
										if t1 <=u ty.PrefKind.PREFIX_TEDDY then
											// Check that required scanner fn is present
											if t1 == ty.PrefKind.PREFIX_BYTE then
												t0 = mem64[re + ty.RegexConfig.find_byte_fn]
											elseif t1 == ty.PrefKind.PREFIX_MEM then
												t0 = mem64[re + ty.RegexConfig.find_mem_fn]
											else
												t0:32 = mem32[re + ty.RegexObj.pref_use_2mask]
												if t0 ~= 0 then
													t0 = mem64[re + ty.RegexConfig.teddy2_fn]
												else
													t0 = mem64[re + ty.RegexConfig.teddy1_fn]
												end
											end
											if t0 ~= 0 then
												.im_pref_loop:
												t0 = mem64[stack + frame.hlen]
												if pos >=u t0 then
													r0 = 0
													goto .done
												end
												a0 := hay
												a0 += pos
												a1 := t0
												a1 -= pos
												t1 = mem64[stack + frame.pkind]
												if t1 == ty.PrefKind.PREFIX_BYTE then
													a2:32 = mem32[re + ty.RegexObj.pref_byte]
													t0 = mem64[re + ty.RegexConfig.find_byte_fn]
													invoke_ind @t0 // advise:contract _cb_scan3
												elseif t1 == ty.PrefKind.PREFIX_MEM then
													a2 := re
													a2 += ty.RegexObj.needle
													t0 = mem64[re + ty.RegexConfig.find_mem_fn]
													invoke_ind @t0 // advise:contract _cb_scan3
												else
													a2 := re
													a2 += ty.RegexObj.teddy
													t0:32 = mem32[re + ty.RegexObj.pref_use_2mask]
													if t0 ~= 0 then
														t0 = mem64[re + ty.RegexConfig.teddy2_fn]
													else
														t0 = mem64[re + ty.RegexConfig.teddy1_fn]
													end
													invoke_ind @t0 // advise:contract _cb_scan3
												end
												mem64[stack + frame.cand] = r0
												mem64[stack + frame.bmask] = r1
												if r1 == 0 then
													t0 = mem64[stack + frame.hlen]
													t0 -= pos
												else
													t0 := r0
												end
												t0 >>= 6
												t0 += 1
												a0 := inp
												a1 := t0
												invoke _ex_charge_fuel
												if r0 == 0 then
													r0 = 0
													r0 -= ty.RE_ERR_FUEL
													goto .done
												end
												t0 = mem64[stack + frame.bmask]
												if t0 == 0 then
													r0 = 0
													goto .done
												end
												t0 = mem64[stack + frame.cand]
												pos += t0
												// Verify at pos with Anchored Forward Lazy DFA (is_match_only = 1)
												addr_stack @a1, frame.sub_inp
												mem64[a1 + ty.RegexInput.hay] = hay
												t0 = mem64[stack + frame.hlen]
												mem64[a1 + ty.RegexInput.hay_len] = t0
												mem64[a1 + ty.RegexInput.start_idx] = pos
												t0 = ty.RE_FLAG_ANCHORED
												mem32[a1 + ty.RegexInput.flags] = t0:32
												t0 = mem64[inp + ty.RegexInput.fuel]
												mem64[a1 + ty.RegexInput.fuel] = t0
												a0 := cache
												a2 = 0
												a3 = 3 // anchored=1 | is_match_only=2
												invoke _dfa_run_fwd
												addr_stack @a1, frame.sub_inp
												t0 = mem64[a1 + ty.RegexInput.fuel]
												mem64[inp + ty.RegexInput.fuel] = t0
												if r0 == 1 then
													goto .done
												end
												t0 = 0
												t0 -= _EX_DFA_THRASH
												if r0 == t0 then
													goto .im_pike_fallback
												end
												if r0 <s 0 then
													goto .done
												end
												pos += 1
												goto .im_pref_loop
											end
										end
									end
								end

								// ---- General Path: Forward Lazy DFA (is_match_only = 1) ----
								a0 := cache
								a1 := inp
								a2 = 0
								a3 = mem64[stack + frame.anch]
								a3 |= 2 // is_match_only
								invoke _dfa_run_fwd
								t0 = 0
								t0 -= _EX_DFA_THRASH
								if r0 ~= t0 then
									goto .done
								end

								// ---- PikeVM Fallback on DFA Thrashing ----
								.im_pike_fallback:
								addr_stack @a1, frame.preq
								mem64[a1 + _PikeReq.inp] = inp
								t0 = 0
								mem64[a1 + _PikeReq.out_slots] = t0
								mem64[a1 + _PikeReq.start_pos] = pos
								t0 = mem64[stack + frame.hlen]
								mem64[a1 + _PikeReq.end_limit] = t0
								t0 = mem64[stack + frame.anch]
								mem64[a1 + _PikeReq.anchored] = t0
								a0 := cache
								invoke _pike_run
								.done:
							end
							ret
						end

					// find(re: *const u8, cache: *u8, inp: *RegexInput, out: *RegexMatch): i64
					align 4
					find:
						do
							let re @ abi.s0, cache @ abi.s1, inp @ abi.s2, out @ abi.s3, pos @ abi.s4
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
							if a0 == 0 then
								goto .bad_arg
							end
							if a1 == 0 then
								goto .bad_arg
							end
							if a2 == 0 then
								goto .bad_arg
							end
							if a3 == 0 then
								goto .bad_arg
							end
							t0 = mem64[a2 + ty.RegexInput.start_idx]
							t1 = mem64[a2 + ty.RegexInput.hay_len]
							if t0 >u t1 then
								.bad_arg:
								r0 = 0
								r0 -= ty.RE_ERR_BAD_ARG
								if a3 ~= 0 then
									t0 = 0
									mem64[a3 + ty.RegexMatch.start] = t0
									mem64[a3 + ty.RegexMatch.end_off] = t0
									mem64[a3 + ty.RegexMatch.status] = r0
								end
								ret
							end
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hay: u64, hlen: u64, anch: u64, pkind: u64, cand: u64, bmask: u64, mend: u64, mstart: u64, min_len: u64, max_len: u64, suf_len: u64, win_s: u64, win_e: u64, sub_inp: u8[40], preq: u8[40]), align 16
								re    := a0
								cache := a1
								inp   := a2
								out   := a3
								t0 = 0
								mem64[out + ty.RegexMatch.start] = t0
								mem64[out + ty.RegexMatch.end_off] = t0
								mem64[out + ty.RegexMatch.status] = t0
								t0 = mem64[inp + ty.RegexInput.hay]
								mem64[stack + frame.hay] = t0
								t0 = mem64[inp + ty.RegexInput.hay_len]
								mem64[stack + frame.hlen] = t0
								pos = mem64[inp + ty.RegexInput.start_idx]
								// Check anchored flag
								t0:32 = mem32[re + ty.RegexObj.flags]
								t1:32 = mem32[inp + ty.RegexInput.flags]
								t0 |= t1
								t0 &= ty.RE_FLAG_ANCHORED
								if t0 ~= 0 then
									t0 = 1
								else
									// SOI-anchored pattern (^ without /m): fwd_start(CAP_START) -> LOOK(SOI)
									a0 = mem64[re + ty.RegexObj.nfa_ptr]
									a1:32 = mem32[re + ty.RegexObj.fwd_start]
									a1 <<= 4
									a1 += a0
									a2 = mem8[a1]
									if a2 == ty.NfaOp.CAP_START then
										a1:32 = mem32[a1 + ty.NfaState.out1]
										movi @a3, ty.NFA_NONE
										if a1 ~= a3 then
											a1 <<= 4
											a1 += a0
											a2 = mem8[a1]
										else
											a2 = 255
										end
									end
									if a2 == ty.NfaOp.LOOK then
										a3:32 = mem32[a1 + ty.NfaState.aux]
										if a3 == ty.LookKind.SOI then
											if pos ~= 0 then
												r0 = 0
												goto .ret_status
											end
											t0 = 1
										end
									end
								end
								mem64[stack + frame.anch] = t0

								// ---- Unanchored Prefilter Fast Paths ----
								if t0 == 0 then
									t1:32 = mem32[re + ty.RegexObj.pref_kind]
									mem64[stack + frame.pkind] = t1
									// EXACT_BYTE1
									if t1 == ty.PrefKind.EXACT_BYTE1 then
										t0 = mem64[re + ty.RegexConfig.find_byte_fn]
										if t0 ~= 0 then
											a0 = mem64[stack + frame.hay]
											a0 += pos
											a1 = mem64[stack + frame.hlen]
											a1 -= pos
											a2:32 = mem32[re + ty.RegexObj.pref_byte]
											invoke_ind @t0 // advise:contract _cb_scan3
											mem64[stack + frame.cand] = r0
											mem64[stack + frame.bmask] = r1
											if r1 == 0 then
												t0 = mem64[stack + frame.hlen]
												t0 -= pos
											else
												t0 := r0
											end
											t0 >>= 6
											t0 += 1
											a0 := inp
											a1 := t0
											invoke _ex_charge_fuel
											if r0 == 0 then
												r0 = 0
												r0 -= ty.RE_ERR_FUEL
												goto .ret_status
											end
											t0 = mem64[stack + frame.bmask]
											if t0 == 0 then
												r0 = 0
												goto .ret_status
											end
											t0 = mem64[stack + frame.cand]
											t0 += pos
											mem64[out + ty.RegexMatch.start] = t0
											t0 += 1
											mem64[out + ty.RegexMatch.end_off] = t0
											r0 = 1
											goto .ret_status
										end
									end
									// EXACT_MEM
									if t1 == ty.PrefKind.EXACT_MEM then
										t0 = mem64[re + ty.RegexConfig.find_mem_fn]
										if t0 ~= 0 then
											a0 = mem64[stack + frame.hay]
											a0 += pos
											a1 = mem64[stack + frame.hlen]
											a1 -= pos
											a2 := re
											a2 += ty.RegexObj.needle
											invoke_ind @t0 // advise:contract _cb_scan3
											mem64[stack + frame.cand] = r0
											mem64[stack + frame.bmask] = r1
											if r1 == 0 then
												t0 = mem64[stack + frame.hlen]
												t0 -= pos
											else
												t0 := r0
											end
											t0 >>= 6
											t0 += 1
											a0 := inp
											a1 := t0
											invoke _ex_charge_fuel
											if r0 == 0 then
												r0 = 0
												r0 -= ty.RE_ERR_FUEL
												goto .ret_status
											end
											t0 = mem64[stack + frame.bmask]
											if t0 == 0 then
												r0 = 0
												goto .ret_status
											end
											t0 = mem64[stack + frame.cand]
											t0 += pos
											mem64[out + ty.RegexMatch.start] = t0
											a0 := re
											a0 += ty.RegexObj.needle
											t1 = mem64[a0 + scan.MemNeedle.len]
											t0 += t1
											mem64[out + ty.RegexMatch.end_off] = t0
											r0 = 1
											goto .ret_status
										end
									end
									// EXACT_TEDDY
									if t1 == ty.PrefKind.EXACT_TEDDY then
										t0:32 = mem32[re + ty.RegexObj.pref_use_2mask]
										if t0 ~= 0 then
											t1 = mem64[re + ty.RegexConfig.teddy2_fn]
										else
											t1 = mem64[re + ty.RegexConfig.teddy1_fn]
										end
										if t1 ~= 0 then
											t0:32 = mem32[re + ty.RegexObj.pref_byte]
											t1 := t0
											t1 &= 0xFFFF
											mem64[stack + frame.min_len] = t1
											t0 >>= 16
											mem64[stack + frame.max_len] = t0 // w_off
											.fn_eteddy:
											t0 = mem64[stack + frame.hlen]
											if pos >=u t0 then
												r0 = 0
												goto .ret_status
											end
											t0 -= pos
											t1 = mem64[stack + frame.min_len]
											if t0 <u t1 then
												r0 = 0
												goto .ret_status
											end
											a0 = mem64[stack + frame.hay]
											a0 += pos
											t1 = mem64[stack + frame.max_len]
											a0 += t1
											a1 := t0
											a1 -= t1
											a2 := re
											a2 += ty.RegexObj.teddy
											t0:32 = mem32[re + ty.RegexObj.pref_use_2mask]
											if t0 ~= 0 then
												t1 = mem64[re + ty.RegexConfig.teddy2_fn]
											else
												t1 = mem64[re + ty.RegexConfig.teddy1_fn]
											end
											invoke_ind @t1 // advise:contract _cb_scan3
											mem64[stack + frame.cand] = r0
											mem64[stack + frame.bmask] = r1
											if r1 == 0 then
												t0 = mem64[stack + frame.hlen]
												t0 -= pos
												t1 = mem64[stack + frame.max_len]
												t0 -= t1
											else
												t0 := r0
											end
											t0 >>= 6
											t0 += 1
											a0 := inp
											a1 := t0
											invoke _ex_charge_fuel
											if r0 == 0 then
												r0 = 0
												r0 -= ty.RE_ERR_FUEL
												goto .ret_status
											end
											a3 = mem64[stack + frame.bmask]
											if a3 == 0 then
												r0 = 0
												goto .ret_status
											end
											t0 = mem64[stack + frame.cand]
											pos += t0
											a0 := re
											a1 = mem64[stack + frame.hay]
											a1 += pos
											a2 = mem64[stack + frame.hlen]
											a2 -= pos
											invoke _pref_teddy_verify
											if r0 >=s 0 then
												mem64[out + ty.RegexMatch.start] = pos
												r0 += pos
												mem64[out + ty.RegexMatch.end_off] = r0
												r0 = 1
												goto .ret_status
											end
											pos += 1
											goto .fn_eteddy
										end
									end
									// EXACT_SUFFIX_MEM
									t1 = mem64[stack + frame.pkind]
									if t1 == ty.PrefKind.EXACT_SUFFIX_MEM then
										t0 = mem64[re + ty.RegexConfig.find_mem_fn]
										if t0 ~= 0 then
											t0:32 = mem32[re + ty.RegexObj.pref_byte]
											t1 := t0
											t1 &= 0xFFFF
											mem64[stack + frame.min_len] = t1
											t0 >>= 16
											mem64[stack + frame.max_len] = t0
											a0 := re
											a0 += ty.RegexObj.needle
											t0 = mem64[a0 + scan.MemNeedle.len]
											mem64[stack + frame.suf_len] = t0
											.fn_esuf:
											t0 = mem64[stack + frame.hlen]
											if pos >=u t0 then
												r0 = 0
												goto .ret_status
											end
											t0 -= pos
											t1 = mem64[stack + frame.min_len]
											if t0 <u t1 then
												r0 = 0
												goto .ret_status
											end
											a3 := pos
											a3 += t1
											t0 = mem64[stack + frame.suf_len]
											a3 -= t0
											mem64[stack + frame.win_s] = a3 // scan_off
											a0 = mem64[stack + frame.hay]
											a0 += a3
											a1 = mem64[stack + frame.hlen]
											a1 -= a3
											a2 := re
											a2 += ty.RegexObj.needle
											t1 = mem64[re + ty.RegexConfig.find_mem_fn]
											invoke_ind @t1 // advise:contract _cb_scan3
											mem64[stack + frame.cand] = r0
											mem64[stack + frame.bmask] = r1
											if r1 == 0 then
												t0 = mem64[stack + frame.hlen]
												t1 = mem64[stack + frame.win_s]
												t0 -= t1
											else
												t0 := r0
											end
											t0 >>= 6
											t0 += 1
											a0 := inp
											a1 := t0
											invoke _ex_charge_fuel
											if r0 == 0 then
												r0 = 0
												r0 -= ty.RE_ERR_FUEL
												goto .ret_status
											end
											t0 = mem64[stack + frame.bmask]
											if t0 == 0 then
												r0 = 0
												goto .ret_status
											end
											// end_cand = scan_off + off + suf_len
											t0 = mem64[stack + frame.win_s]
											t1 = mem64[stack + frame.cand]
											t0 += t1
											t1 = mem64[stack + frame.suf_len]
											t0 += t1
											// win_end = end_cand - min_len
											t1 := t0
											a0 = mem64[stack + frame.min_len]
											t1 -= a0
											mem64[stack + frame.win_e] = t1
											// overflow-safe win_start
											a0 := t0
											a0 -= pos
											a1 = mem64[stack + frame.max_len]
											if a0 >u a1 then
												t0 -= a1
											else
												t0 := pos
											end
											mem64[stack + frame.win_s] = t0
											.fn_esuf_ver:
											t0 = mem64[stack + frame.win_s]
											t1 = mem64[stack + frame.win_e]
											if t0 >u t1 then
												pos := t1
												pos += 1
												goto .fn_esuf
											end
											a0 := re
											a1 = mem64[stack + frame.hay]
											a1 += t0
											a2 = mem64[stack + frame.hlen]
											a2 -= t0
											a3 = 0xFF
											invoke _pref_teddy_verify
											if r0 >=s 0 then
												t0 = mem64[stack + frame.win_s]
												mem64[out + ty.RegexMatch.start] = t0
												r0 += t0
												mem64[out + ty.RegexMatch.end_off] = r0
												r0 = 1
												goto .ret_status
											end
											t0 = mem64[stack + frame.win_s]
											t0 += 1
											mem64[stack + frame.win_s] = t0
											goto .fn_esuf_ver
										end
									end
									// PREFIX_BYTE / PREFIX_MEM / PREFIX_TEDDY -> Anchored Forward Lazy DFA (no Reverse DFA!)
									t1 = mem64[stack + frame.pkind]
									if t1 >=u ty.PrefKind.PREFIX_BYTE then
										if t1 <=u ty.PrefKind.PREFIX_TEDDY then
											if t1 == ty.PrefKind.PREFIX_BYTE then
												t0 = mem64[re + ty.RegexConfig.find_byte_fn]
											elseif t1 == ty.PrefKind.PREFIX_MEM then
												t0 = mem64[re + ty.RegexConfig.find_mem_fn]
											else
												t0:32 = mem32[re + ty.RegexObj.pref_use_2mask]
												if t0 ~= 0 then
													t0 = mem64[re + ty.RegexConfig.teddy2_fn]
												else
													t0 = mem64[re + ty.RegexConfig.teddy1_fn]
												end
											end
											if t0 ~= 0 then
												.fn_pref_loop:
												t0 = mem64[stack + frame.hlen]
												if pos >=u t0 then
													r0 = 0
													goto .ret_status
												end
												a0 = mem64[stack + frame.hay]
												a0 += pos
												a1 := t0
												a1 -= pos
												t1 = mem64[stack + frame.pkind]
												if t1 == ty.PrefKind.PREFIX_BYTE then
													a2:32 = mem32[re + ty.RegexObj.pref_byte]
													t0 = mem64[re + ty.RegexConfig.find_byte_fn]
													invoke_ind @t0 // advise:contract _cb_scan3
												elseif t1 == ty.PrefKind.PREFIX_MEM then
													a2 := re
													a2 += ty.RegexObj.needle
													t0 = mem64[re + ty.RegexConfig.find_mem_fn]
													invoke_ind @t0 // advise:contract _cb_scan3
												else
													a2 := re
													a2 += ty.RegexObj.teddy
													t0:32 = mem32[re + ty.RegexObj.pref_use_2mask]
													if t0 ~= 0 then
														t0 = mem64[re + ty.RegexConfig.teddy2_fn]
													else
														t0 = mem64[re + ty.RegexConfig.teddy1_fn]
													end
													invoke_ind @t0 // advise:contract _cb_scan3
												end
												mem64[stack + frame.cand] = r0
												mem64[stack + frame.bmask] = r1
												if r1 == 0 then
													t0 = mem64[stack + frame.hlen]
													t0 -= pos
												else
													t0 := r0
												end
												t0 >>= 6
												t0 += 1
												a0 := inp
												a1 := t0
												invoke _ex_charge_fuel
												if r0 == 0 then
													r0 = 0
													r0 -= ty.RE_ERR_FUEL
													goto .ret_status
												end
												t0 = mem64[stack + frame.bmask]
												if t0 == 0 then
													r0 = 0
													goto .ret_status
												end
												t0 = mem64[stack + frame.cand]
												pos += t0
												// Anchored Forward Lazy DFA from pos
												addr_stack @a1, frame.sub_inp
												t0 = mem64[stack + frame.hay]
												mem64[a1 + ty.RegexInput.hay] = t0
												t0 = mem64[stack + frame.hlen]
												mem64[a1 + ty.RegexInput.hay_len] = t0
												mem64[a1 + ty.RegexInput.start_idx] = pos
												t0 = ty.RE_FLAG_ANCHORED
												mem32[a1 + ty.RegexInput.flags] = t0:32
												t0 = mem64[inp + ty.RegexInput.fuel]
												mem64[a1 + ty.RegexInput.fuel] = t0
												a0 := cache
												addr_stack @a2, frame.mend
												a3 = 1 // anchored=1, is_match_only=0
												invoke _dfa_run_fwd
												addr_stack @a1, frame.sub_inp
												t0 = mem64[a1 + ty.RegexInput.fuel]
												mem64[inp + ty.RegexInput.fuel] = t0
												if r0 == 1 then
													mem64[out + ty.RegexMatch.start] = pos
													t0 = mem64[stack + frame.mend]
													mem64[out + ty.RegexMatch.end_off] = t0
													goto .ret_status
												end
												t0 = 0
												t0 -= _EX_DFA_THRASH
												if r0 == t0 then
													goto .fn_pike_fallback
												end
												if r0 <s 0 then
													goto .ret_status
												end
												pos += 1
												goto .fn_pref_loop
											end
										end
									end
								end

								// ---- General Path: Forward Lazy DFA (+ Reverse Lazy DFA if unanchored) ----
								a0 := cache
								a1 := inp
								addr_stack @a2, frame.mend
								a3 = mem64[stack + frame.anch]
								invoke _dfa_run_fwd
								t0 = 0
								t0 -= _EX_DFA_THRASH
								if r0 == t0 then
									goto .fn_pike_fallback
								end
								if r0 <=s 0 then
									goto .ret_status
								end
								// Forward DFA matched at mend!
								t0 = mem64[stack + frame.anch]
								if t0 ~= 0 then
									mem64[out + ty.RegexMatch.start] = pos
									t0 = mem64[stack + frame.mend]
									mem64[out + ty.RegexMatch.end_off] = t0
									r0 = 1
									goto .ret_status
								end
								t0 = mem64[stack + frame.mend]
								if t0 == pos then
									mem64[out + ty.RegexMatch.start] = pos
									mem64[out + ty.RegexMatch.end_off] = pos
									r0 = 1
									goto .ret_status
								end
								// Run Anchored Reverse Lazy DFA over [start_idx .. mend]
								a0 := cache
								a1 := inp
								a2 := t0
								addr_stack @a3, frame.mstart
								invoke _dfa_run_rev
								t0 = 0
								t0 -= _EX_DFA_THRASH
								if r0 == t0 then
									goto .fn_pike_fallback
								end
								if r0 <=s 0 then
									goto .ret_status
								end
								t0 = mem64[stack + frame.mstart]
								mem64[out + ty.RegexMatch.start] = t0
								t0 = mem64[stack + frame.mend]
								mem64[out + ty.RegexMatch.end_off] = t0
								r0 = 1
								goto .ret_status

								// ---- PikeVM Fallback ----
								.fn_pike_fallback:
								// Use sub_inp[0..15] as temporary 2-slot out_slots? Better: allocate pike buffers and pass work?
								// Note: num_caps can be > 1, so we use pike_nxt_slots row pike_alloc_n (unused!) as out_slots!
								a0 := cache
								invoke _pike_ensure
								if r0 == 0 then
									r0 = 0
									r0 -= ty.RE_ERR_OOM
									goto .ret_status
								end
								// Compute out_buf = pike_nxt_slots + pike_alloc_n * nslots * 8
								t0:32 = mem32[re + ty.RegexObj.num_caps]
								t0 <<= 1
								if t0 <u 2 then
									t0 = 2
								end
								t1:32 = mem32[cache + ty.RegexCacheObj.pike_alloc_n]
								a2 := t1
								a2 *= t0
								a2 <<= 3
								t0 = mem64[cache + ty.RegexCacheObj.pike_nxt_slots]
								a2 += t0
								mem64[stack + frame.cand] = a2
								addr_stack @a1, frame.preq
								mem64[a1 + _PikeReq.inp] = inp
								mem64[a1 + _PikeReq.out_slots] = a2
								mem64[a1 + _PikeReq.start_pos] = pos
								t0 = mem64[stack + frame.hlen]
								mem64[a1 + _PikeReq.end_limit] = t0
								t0 = mem64[stack + frame.anch]
								mem64[a1 + _PikeReq.anchored] = t0
								a0 := cache
								invoke _pike_run
								if r0 == 1 then
									a2 = mem64[stack + frame.cand]
									t0 = mem64[a2]
									t1 = mem64[a2 + 8]
									mem64[out + ty.RegexMatch.start] = t0
									mem64[out + ty.RegexMatch.end_off] = t1
								end

								.ret_status:
								mem64[out + ty.RegexMatch.status] = r0
							end
							ret
						end

					// captures(re: *const u8, cache: *u8, inp: *RegexInput, out_slots: *i64): i64
					align 4
					captures:
						do
							let re @ abi.s0, cache @ abi.s1, inp @ abi.s2, oslots @ abi.s3
							let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
							let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
							if a0 == 0 then
								r0 = 0
								r0 -= ty.RE_ERR_BAD_ARG
								ret
							end
							if a1 == 0 then
								r0 = 0
								r0 -= ty.RE_ERR_BAD_ARG
								ret
							end
							if a2 == 0 then
								r0 = 0
								r0 -= ty.RE_ERR_BAD_ARG
								ret
							end
							if a3 == 0 then
								r0 = 0
								r0 -= ty.RE_ERR_BAD_ARG
								ret
							end
							t0 = mem64[a2 + ty.RegexInput.start_idx]
							t1 = mem64[a2 + ty.RegexInput.hay_len]
							if t0 >u t1 then
								r0 = 0
								r0 -= ty.RE_ERR_BAD_ARG
								ret
							end
							frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(m: u8[24], preq: u8[40]), align 16
								re     := a0
								cache  := a1
								inp    := a2
								oslots := a3
								// Fast-path: use find() at GB/s speed to narrow to [m.start .. m.end_off]
								addr_stack @a3, frame.m
								invoke find
								if r0 <=s 0 then
									goto .done
								end
								// If only group 0 (num_caps <= 1), we're already done!
								t0:32 = mem32[re + ty.RegexObj.num_caps]
								if t0 <=u 1 then
									addr_stack @a3, frame.m
									t0 = mem64[a3 + ty.RegexMatch.start]
									t1 = mem64[a3 + ty.RegexMatch.end_off]
									mem64[oslots] = t0
									mem64[oslots + 8] = t1
									r0 = 1
									goto .done
								end
								// Run Anchored Sparse-Set PikeVM strictly over [m.start .. m.end_off]
								addr_stack @a1, frame.preq
								mem64[a1 + _PikeReq.inp] = inp
								mem64[a1 + _PikeReq.out_slots] = oslots
								addr_stack @a3, frame.m
								t0 = mem64[a3 + ty.RegexMatch.start]
								t1 = mem64[a3 + ty.RegexMatch.end_off]
								mem64[a1 + _PikeReq.start_pos] = t0
								mem64[a1 + _PikeReq.end_limit] = t1
								t0 = 1
								mem64[a1 + _PikeReq.anchored] = t0
								a0 := cache
								invoke _pike_run
								.done:
							end
							ret
						end

					end

