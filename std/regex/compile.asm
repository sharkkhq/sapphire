// std/regex/compile.asm — Layer 1: Freestanding Non-Recursive Thompson NFA + Reverse NFA + ByteClasses + Prefilter Compiler
// Dependencies: std/mem.asm, std/simd/scan.asm, std/regex/types.asm (0 bytes emitted on import)
// Regions: text (GP-only, pin-safe, 6-ABI)

module_version 1, 0, 0

import "std/mem.asm" as mem
import "std/simd/scan.asm" as scan
import "std/regex/types.asm" as rt

// ============================================================================
// Layer 0: Internal Parser Structs & Constants (0 bytes emitted)
// ============================================================================

_NFA_DANGLE = 0xFFFFFFFE

// Parse frame on heap-allocated growable stack (64 bytes per frame)
struct _ParseFrame, layout=c
	alt_start:   u32   // +0   start of alternation chain (NFA_NONE if empty)
	alt_outs:    u32   // +4   combined dangling outs of completed branches
	has_alt:     u32   // +8   1 if at least one '|' seen in this frame
	seq_start:   u32   // +12  concatenation sequence start
	seq_outs:    u32   // +16  concatenation sequence dangling outs
	atom_start:  u32   // +20  last atom start
	atom_outs:   u32   // +24  last atom dangling outs
	atom_has:    u32   // +28  1 if quantifiable atom present
	atom_lo:     u32   // +32  nfa_len before last atom (for cloning)
	atom_hi:     u32   // +36  nfa_len after last atom (for cloning)
	atom_cap_lo: u32   // +40  first capture group inside last atom
	atom_cap_hi: u32   // +44  one-past-last capture group inside last atom
	grp_cap_idx: u32   // +48  0 = non-capturing, >=1 = capturing group index
	saved_flags: u32   // +52  flags to restore on ')'
	grp_lo:      u32   // +56  nfa_len when '(' opened
	grp_cap_lo:  u32   // +60  re.num_caps when '(' opened
end
assert _ParseFrame.SIZE == 64

// Parser state kept on compile()'s stack (56 bytes)
struct _ParseState, layout=c
	re:      u64       // +0   *RegexObj
	pat:     u64       // +8   *const u8
	pat_len: u64       // +16  usize
	pos:     u64       // +24  current byte offset
	flags:   u32       // +32  active RE_FLAG_*
	err:     u32       // +36  ReStatus (0 = OK)
	stk_ptr: u64       // +40  *_ParseFrame
	stk_len: u32       // +48  active frame count
	stk_cap: u32       // +52  allocated frame capacity
end
assert _ParseState.SIZE == 56

// ============================================================================
// Callback Contracts for Indirect Allocator Invocations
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

			// ============================================================================
			// Public & Exported Contracts
			// ============================================================================

			contract _re_alloc
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			contract _re_realloc
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			contract _re_free
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   none
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			// hydro: function config_init(cfg: *RegexConfig, ctx: u64, alloc_fn: u64, free_fn: u64)
			contract config_init
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   none
				clobbers  abi.volatile_gp, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function config_set_realloc(cfg: *RegexConfig, realloc_fn: u64)
			contract config_set_realloc
				inputs    abi.arg0, abi.arg1
				outputs   none
				clobbers  abi.volatile_gp, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function config_set_find_bytes(cfg: *RegexConfig, f1: u64, f2: u64, f3: u64)
			contract config_set_find_bytes
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   none
				clobbers  abi.volatile_gp, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function config_set_find_multi(cfg: *RegexConfig, fmem: u64, t1: u64, t2: u64)
			contract config_set_find_multi
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   none
				clobbers  abi.volatile_gp, flags
				stack_max 0
				stack_net 0
			end

			// hydro: function compile(cfg: *const RegexConfig, pat: *const u8, pat_len: usize, flags: u32): (*u8, i64)
			contract compile
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0, abi.ret1
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			// hydro: function destroy(re: *u8)
			contract destroy
				inputs    abi.arg0
				outputs   none
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			// hydro: function num_captures(re: *const u8): u32
			contract num_captures
				inputs    abi.arg0
				outputs   abi.ret0
				clobbers  abi.volatile_gp, flags
				stack_max 0
				stack_net 0
			end

			// ============================================================================
			// Internal Helper Contracts
			// ============================================================================

			contract _nfa_reserve
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			contract _nfa_emit
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			contract _nfa_emit_split
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   abi.ret0
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			contract _nfa_patch
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   none
				clobbers  abi.volatile_gp, flags
				stack_max 0
				stack_net 0
			end

			contract _nfa_append
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   abi.ret0
				clobbers  abi.volatile_gp, flags
				stack_max 0
				stack_net 0
			end

			contract _nfa_clone
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0, abi.ret1
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			contract _bitset_add
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			contract _bs_set_bit
				inputs    abi.arg0, abi.arg1
				outputs   none
				clobbers  abi.volatile_gp, flags
				stack_max 0
				stack_net 0
			end

			contract _bs_set_range
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   none
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			contract _bs_add_shorthand
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   none
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			contract _bs_fold_case
				inputs    abi.arg0, abi.arg1
				outputs   none
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			contract _emit_utf8_cp
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0, abi.ret1
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			contract _emit_utf8_any_mb
				inputs    abi.arg0
				outputs   abi.ret0, abi.ret1
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			contract _emit_utf8_range
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   abi.ret0, abi.ret1
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			contract _parse_utf8_at
				inputs    abi.arg0
				outputs   abi.ret0
				clobbers  abi.volatile_gp, flags
				stack_max 0
				stack_net 0
			end

			contract _parse_hex
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0, abi.ret1
				clobbers  abi.volatile_gp, flags
				stack_max 0
				stack_net 0
			end

			contract _stk_push
				inputs    abi.arg0, abi.arg1, abi.arg2
				outputs   abi.ret0
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			contract _frame_flush_atom
				inputs    abi.arg0
				outputs   none
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			contract _frame_flush_branch
				inputs    abi.arg0
				outputs   abi.ret0
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			contract _parse_class
				inputs    abi.arg0
				outputs   abi.ret0, abi.ret1
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			contract _apply_quant
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			contract _parse_pattern
				inputs    abi.arg0
				outputs   abi.ret0, abi.ret1
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			contract _build_rev_nfa
				inputs    abi.arg0
				outputs   abi.ret0
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			contract _compute_byte_classes
				inputs    abi.arg0
				outputs   none
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			contract _extract_prefilter
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile_gp, flags
				stack_net 0
			end

			// ============================================================================
			// Region text: Layer 1 GP-Only Compiler Implementation (Portable 6-ABI)
			// ============================================================================

			region text, align=16

			// ---- Allocator Helpers ----

			align 4
			_re_alloc:
				do
					let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
					let fn @ abi.t0
					frame save abi.lr, align 16
						fn = mem64[a0 + rt.RegexConfig.alloc_fn]
						if fn == 0 then
							r0 = 0
							goto .done
						end
						a0 = mem64[a0 + rt.RegexConfig.alloc_ctx]
						invoke_ind @fn // advise:contract _cb_alloc
						.done:
					end
					ret
				end

			align 4
			_re_free:
				do
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
					let fn @ abi.t0
					frame save abi.lr, align 16
						if a1 == 0 then
							goto .done
						end
						fn = mem64[a0 + rt.RegexConfig.free_fn]
						if fn == 0 then
							goto .done
						end
						a0 = mem64[a0 + rt.RegexConfig.alloc_ctx]
						invoke_ind @fn // advise:contract _cb_free
						.done:
					end
					ret
				end

			align 4
			_re_realloc:
				do
					let cfg @ abi.s0, oldp @ abi.s1, oldsz @ abi.s2, newsz @ abi.s3, newp @ abi.s4
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let r0 @ abi.ret0, fn @ abi.t0
					frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
						cfg   := a0
						oldp  := a1
						oldsz := a2
						newsz := a3
						fn = mem64[cfg + rt.RegexConfig.realloc_fn]
						if fn ~= 0 then
							a0 = mem64[cfg + rt.RegexConfig.alloc_ctx]
							a1 := oldp
							a2 := oldsz
							a3 := newsz
							invoke_ind @fn // advise:contract _cb_realloc
							goto .done
						end
						a0 := cfg
						a1 := newsz
						invoke _re_alloc
						newp := r0
						if newp == 0 then
							r0 = 0
							goto .done
						end
						if oldp ~= 0 then
							a2 := oldsz
							if newsz <u a2 then
								a2 := newsz
							end
							if a2 >u 0 then
								a0 := newp
								a1 := oldp
								invoke mem.copy
							end
							a0 := cfg
							a1 := oldp
							a2 := oldsz
							invoke _re_free
						end
						r0 := newp
						.done:
					end
					ret
				end

			// ---- Public Config Helpers ----

			align 4
			config_init:
				do
					let cfg @ abi.arg0, ctx @ abi.arg1, afn @ abi.arg2, ffn @ abi.arg3
					let i @ abi.t0, z @ abi.t1
					z = 0
					i = 0
					while i <u rt.RegexConfig.SIZE do
						mem64[cfg + i] = z
						i += 8
					end
					mem64[cfg + rt.RegexConfig.alloc_ctx] = ctx
					mem64[cfg + rt.RegexConfig.alloc_fn] = afn
					mem64[cfg + rt.RegexConfig.free_fn] = ffn
					addr @z, scan.find_byte_scalar
					mem64[cfg + rt.RegexConfig.find_byte_fn] = z
					addr @z, scan.find_byte2_scalar
					mem64[cfg + rt.RegexConfig.find_byte2_fn] = z
					addr @z, scan.find_byte3_scalar
					mem64[cfg + rt.RegexConfig.find_byte3_fn] = z
					addr @z, scan.find_mem_scalar
					mem64[cfg + rt.RegexConfig.find_mem_fn] = z
					addr @z, scan.teddy_1mask_scalar
					mem64[cfg + rt.RegexConfig.teddy1_fn] = z
					addr @z, scan.teddy_2mask_scalar
					mem64[cfg + rt.RegexConfig.teddy2_fn] = z
					ret
				end

			align 4
			config_set_realloc:
				do
					let cfg @ abi.arg0, rfn @ abi.arg1
					mem64[cfg + rt.RegexConfig.realloc_fn] = rfn
					ret
				end

			align 4
			config_set_find_bytes:
				do
					let cfg @ abi.arg0, f1 @ abi.arg1, f2 @ abi.arg2, f3 @ abi.arg3
					if f1 ~= 0 then
						mem64[cfg + rt.RegexConfig.find_byte_fn] = f1
					end
					if f2 ~= 0 then
						mem64[cfg + rt.RegexConfig.find_byte2_fn] = f2
					end
					if f3 ~= 0 then
						mem64[cfg + rt.RegexConfig.find_byte3_fn] = f3
					end
					ret
				end

			align 4
			config_set_find_multi:
				do
					let cfg @ abi.arg0, fm @ abi.arg1, t1 @ abi.arg2, t2 @ abi.arg3
					if fm ~= 0 then
						mem64[cfg + rt.RegexConfig.find_mem_fn] = fm
					end
					if t1 ~= 0 then
						mem64[cfg + rt.RegexConfig.teddy1_fn] = t1
					end
					if t2 ~= 0 then
						mem64[cfg + rt.RegexConfig.teddy2_fn] = t2
					end
					ret
				end

			align 4
			num_captures:
				do
					let re @ abi.arg0, r0 @ abi.ret0
					if re == 0 then
						r0 = 0
						ret
					end
					r0:32 = mem32[re + rt.RegexObj.num_caps]
					ret
				end

			// ---- NFA State Array & Patch-List Helpers ----

			// _nfa_reserve(re, need_extra) -> 1 ok, 0 OOM
			align 4
			_nfa_reserve:
				do
					let re @ abi.s0, nlen @ abi.s1, ncap @ abi.s2, newcap @ abi.s3
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let r0 @ abi.ret0, t0 @ abi.t0
					frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
						re := a0
						nlen:32 = mem32[re + rt.RegexObj.nfa_len]
						ncap:32 = mem32[re + rt.RegexObj.nfa_cap]
						t0 := nlen
						t0 += a1
						if t0 <=u ncap then
							r0 = 1
							goto .done
						end
						newcap := ncap
						if newcap <u 32 then
							newcap = 32
						end
						while newcap <u t0 do
							newcap <<= 1
						end
						a0 := re
						a1 = mem64[re + rt.RegexObj.nfa_ptr]
						a2 := ncap
						a2 <<= 4
						a3 := newcap
						a3 <<= 4
						invoke _re_realloc
						if r0 == 0 then
							r0 = 0
							goto .done
						end
						mem64[re + rt.RegexObj.nfa_ptr] = r0
						mem32[re + rt.RegexObj.nfa_cap] = newcap:32
						r0 = 1
						.done:
					end
					ret
				end

			// _nfa_emit(re, op, aux, out1) -> sid or NFA_NONE on OOM
			align 4
			_nfa_emit:
				do
					let re @ abi.s0, op @ abi.s1, aux @ abi.s2, o1 @ abi.s3
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
					frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
						re  := a0
						op  := a1
						aux := a2
						o1  := a3
						a0 := re
						a1 = 1
						invoke _nfa_reserve
						if r0 == 0 then
							movi @r0, rt.NFA_NONE
							goto .done
						end
						r0:32 = mem32[re + rt.RegexObj.nfa_len]
						t0 := r0
						t0 += 1
						mem32[re + rt.RegexObj.nfa_len] = t0:32
						t0 = mem64[re + rt.RegexObj.nfa_ptr]
						t1 := r0
						t1 <<= 4
						t0 += t1
						mem8[t0 + rt.NfaState.op] = op
						t1 = 0
						mem8[t0 + rt.NfaState.pad0] = t1
						mem16[t0 + rt.NfaState.pad1] = t1
						mem32[t0 + rt.NfaState.aux] = aux:32
						mem32[t0 + rt.NfaState.out1] = o1:32
						movi @t1, rt.NFA_NONE
						mem32[t0 + rt.NfaState.out2] = t1:32
						.done:
					end
					ret
				end

			// _nfa_emit_split(re, out1, out2) -> sid or NFA_NONE on OOM
			align 4
			_nfa_emit_split:
				do
					let re @ abi.s0, o1 @ abi.s1, o2 @ abi.s2
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
					frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
						re := a0
						o1 := a1
						o2 := a2
						a0 := re
						a1 = rt.NfaOp.SPLIT
						a2 = 0
						a3 := o1
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							goto .done
						end
						t0 = mem64[re + rt.RegexObj.nfa_ptr]
						t1 := r0
						t1 <<= 4
						t0 += t1
						mem32[t0 + rt.NfaState.out2] = o2:32
						.done:
					end
					ret
				end

			// _nfa_patch(re, list_head, target)
			align 4
			_nfa_patch:
				do
					let re @ abi.arg0, p @ abi.arg1, tgt @ abi.arg2
					let base @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1
					base = mem64[re + rt.RegexObj.nfa_ptr]
					.loop:
					movi @t0, rt.NFA_NONE
					if p == t0 then
						ret
					end
					t0 := p
					t0 >>= 1
					t0 <<= 4
					t0 += base
					t1 := p
					t1 &= 1
					if t1 == 0 then
						p:32 = mem32[t0 + rt.NfaState.out1]
						mem32[t0 + rt.NfaState.out1] = tgt:32
					else
						p:32 = mem32[t0 + rt.NfaState.out2]
						mem32[t0 + rt.NfaState.out2] = tgt:32
					end
					goto .loop
				end

			// _nfa_append(re, list_a, list_b) -> combined list_head
			align 4
			_nfa_append:
				do
					let re @ abi.arg0, la @ abi.arg1, lb @ abi.arg2
					let base @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1
					let r0 @ abi.ret0
					movi @t0, rt.NFA_NONE
					if la == t0 then
						r0 := lb
						ret
					end
					if lb == t0 then
						r0 := la
						ret
					end
					base = mem64[re + rt.RegexObj.nfa_ptr]
					r0 := la
					.walk:
					t0 := la
					t0 >>= 1
					t0 <<= 4
					t0 += base
					t1 := la
					t1 &= 1
					if t1 == 0 then
						t1:32 = mem32[t0 + rt.NfaState.out1]
						movi @la, rt.NFA_NONE
						if t1 == la then
							mem32[t0 + rt.NfaState.out1] = lb:32
							ret
						end
						la := t1
					else
						t1:32 = mem32[t0 + rt.NfaState.out2]
						movi @la, rt.NFA_NONE
						if t1 == la then
							mem32[t0 + rt.NfaState.out2] = lb:32
							ret
						end
						la := t1
					end
					goto .walk
				end

			// _nfa_clone(re, frag_start, frag_outs, packed_lo_hi) -> (clone_start, clone_outs)
			// packed_lo_hi = lo | (hi << 32); returns (NFA_NONE, 0) on OOM, (NFA_NONE, NFA_NONE) if empty
			align 4
			_nfa_clone:
				do
					let re @ abi.s0, fstart @ abi.s1, fouts @ abi.s2, lo @ abi.s3, base_id @ abi.s4
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
					frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cnt: u64, c_outs: u64, prev_cp: u64), align 16
						re     := a0
						fstart := a1
						fouts  := a2
						movi @t0, rt.NFA_NONE
						if fstart == t0 then
							movi @r0, rt.NFA_NONE
							movi @r1, rt.NFA_NONE
							goto .done
						end
						lo := a3
						movi @t0, 0xFFFFFFFF
						lo &= t0
						t1 := a3
						t1 >>= 32
						t1 -= lo
						mem64[stack + frame.cnt] = t1
						a0 := re
						a1 := t1
						invoke _nfa_reserve
						if r0 == 0 then
							movi @r0, rt.NFA_NONE
							r1 = 0
							goto .done
						end
						base_id:32 = mem32[re + rt.RegexObj.nfa_len]
						t0 = mem64[stack + frame.cnt]
						t1 := base_id
						t1 += t0
						mem32[re + rt.RegexObj.nfa_len] = t1:32
						// Copy states [lo, lo+cnt) -> [base_id, base_id+cnt)
						a0 = mem64[re + rt.RegexObj.nfa_ptr]
						t1 := base_id
						t1 <<= 4
						a0 += t1
						a1 = mem64[re + rt.RegexObj.nfa_ptr]
						t1 := lo
						t1 <<= 4
						a1 += t1
						a2 = mem64[stack + frame.cnt]
						a2 <<= 4
						invoke mem.copy
						// Step 1: mark dangling slots in clone with _NFA_DANGLE
						a0 := fouts
						a3 = mem64[re + rt.RegexObj.nfa_ptr]
						.mark:
						movi @t0, rt.NFA_NONE
						if a0 == t0 then
							goto .remap
						end
						a1 := a0
						a1 >>= 1
						a2 := a1
						a2 -= lo
						a2 += base_id
						a2 <<= 4
						a2 += a3
						a1 <<= 4
						a1 += a3
						t1 := a0
						t1 &= 1
						movi @t0, _NFA_DANGLE
						if t1 == 0 then
							a0:32 = mem32[a1 + rt.NfaState.out1]
							mem32[a2 + rt.NfaState.out1] = t0:32
						else
							a0:32 = mem32[a1 + rt.NfaState.out2]
							mem32[a2 + rt.NfaState.out2] = t0:32
						end
						goto .mark
						// Step 2: remap internal edges in clone
						.remap:
						a0 = 0
						a1 = mem64[stack + frame.cnt]
						.rloop:
						if a0 >=u a1 then
							goto .rebuild
						end
						a2 := base_id
						a2 += a0
						a2 <<= 4
						a2 += a3
						t0:32 = mem32[a2 + rt.NfaState.out1]
						movi @t1, _NFA_DANGLE
						if t0 <u t1 then
							t0 -= lo
							t0 += base_id
							mem32[a2 + rt.NfaState.out1] = t0:32
						end
						t0 = mem8[a2 + rt.NfaState.op]
						if t0 == rt.NfaOp.SPLIT then
							t0:32 = mem32[a2 + rt.NfaState.out2]
							movi @t1, _NFA_DANGLE
							if t0 <u t1 then
								t0 -= lo
								t0 += base_id
								mem32[a2 + rt.NfaState.out2] = t0:32
							end
						end
						a0 += 1
						goto .rloop
						// Step 3: rebuild clone dangling patch list
						.rebuild:
						movi @t0, rt.NFA_NONE
						mem64[stack + frame.c_outs] = t0
						mem64[stack + frame.prev_cp] = t0
						a0 := fouts
						.bloop:
						movi @t0, rt.NFA_NONE
						if a0 == t0 then
							goto .bdone
						end
						a1 := a0
						a1 >>= 1
						a2 := a1
						a2 -= lo
						a2 += base_id
						a2 <<= 1
						t1 := a0
						t1 &= 1
						a2 |= t1
						// Link prev_cp -> a2
						t0 = mem64[stack + frame.prev_cp]
						movi @t1, rt.NFA_NONE
						if t0 == t1 then
							mem64[stack + frame.c_outs] = a2
						else
							t1 := t0
							t1 >>= 1
							t1 <<= 4
							t1 += a3
							t0 &= 1
							if t0 == 0 then
								mem32[t1 + rt.NfaState.out1] = a2:32
							else
								mem32[t1 + rt.NfaState.out2] = a2:32
							end
						end
						mem64[stack + frame.prev_cp] = a2
						// Advance a0 in original
						a1 <<= 4
						a1 += a3
						t1 := a0
						t1 &= 1
						if t1 == 0 then
							a0:32 = mem32[a1 + rt.NfaState.out1]
						else
							a0:32 = mem32[a1 + rt.NfaState.out2]
						end
						goto .bloop
						.bdone:
						t0 = mem64[stack + frame.prev_cp]
						movi @t1, rt.NFA_NONE
						if t0 ~= t1 then
							a2 := t0
							a2 >>= 1
							a2 <<= 4
							a2 += a3
							t0 &= 1
							if t0 == 0 then
								mem32[a2 + rt.NfaState.out1] = t1:32
							else
								mem32[a2 + rt.NfaState.out2] = t1:32
							end
						end
						r0 := fstart
						r0 -= lo
						r0 += base_id
						r1 = mem64[stack + frame.c_outs]
						.done:
					end
					ret
				end

			// _bitset_add(re, bs_ptr) -> bitset_idx or NFA_NONE on OOM
			align 4
			_bitset_add:
				do
					let re @ abi.s0, bsp @ abi.s1, blen @ abi.s2, bcap @ abi.s3, newcap @ abi.s4
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let r0 @ abi.ret0, t0 @ abi.t0
					frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
						re  := a0
						bsp := a1
						blen:32 = mem32[re + rt.RegexObj.bitsets_len]
						bcap:32 = mem32[re + rt.RegexObj.bitsets_cap]
						if blen >=u bcap then
							newcap := bcap
							if newcap <u 8 then
								newcap = 8
							else
								newcap <<= 1
							end
							a0 := re
							a1 = mem64[re + rt.RegexObj.bitsets_ptr]
							a2 := bcap
							a2 <<= 5
							a3 := newcap
							a3 <<= 5
							invoke _re_realloc
							if r0 == 0 then
								movi @r0, rt.NFA_NONE
								goto .done
							end
							mem64[re + rt.RegexObj.bitsets_ptr] = r0
							mem32[re + rt.RegexObj.bitsets_cap] = newcap:32
						end
						a0 = mem64[re + rt.RegexObj.bitsets_ptr]
						t0 := blen
						t0 <<= 5
						a0 += t0
						a1 := bsp
						a2 = 32
						invoke mem.copy
						r0 := blen
						blen += 1
						mem32[re + rt.RegexObj.bitsets_len] = blen:32
						.done:
					end
					ret
				end

			// _bs_set_bit(bs_ptr, byte_val)
			align 4
			_bs_set_bit:
				do
					let bs @ abi.arg0, b @ abi.arg1
					let wi @ abi.arg2, bit @ abi.t0, sh @ abi.t1
					b &= 0xFF
					wi := b
					wi >>= 6
					wi <<= 3
					sh := b
					sh &= 63
					bit = 1
					while sh >u 0 do
						bit <<= 1
						sh -= 1
					end
					sh = mem64[bs + wi]
					sh |= bit
					mem64[bs + wi] = sh
					ret
				end

			// _bs_set_range(bs_ptr, lo, hi)
			align 4
			_bs_set_range:
				do
					let bs @ abi.s0, cur @ abi.s1, hi @ abi.s2
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
					frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
						bs  := a0
						cur := a1
						hi  := a2
						while cur <=u hi do
							a0 := bs
							a1 := cur
							invoke _bs_set_bit
							cur += 1
						end
					end
					ret
				end

			// _bs_add_shorthand(bs_ptr, cc, flags) — adds ASCII bits for d/D/w/W/s/S
			align 4
			_bs_add_shorthand:
				do
					let bs @ abi.s0, cc @ abi.s1, fl @ abi.s2
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
					let t0 @ abi.t0, t1 @ abi.t1
					frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(tmp: u8[32]), align 16
						bs := a0
						cc := a1
						fl := a2
						// Zero tmp[32]
						addr_stack @a0, frame.tmp
						t0 = 0
						mem64[a0] = t0
						mem64[a0 + 8] = t0
						mem64[a0 + 16] = t0
						mem64[a0 + 24] = t0
						if cc == 'd' then
							addr_stack @a0, frame.tmp
							a1 = '0'
							a2 = '9'
							invoke _bs_set_range
							goto .merge_pos
						end
						if cc == 'D' then
							addr_stack @a0, frame.tmp
							a1 = '0'
							a2 = '9'
							invoke _bs_set_range
							goto .merge_neg
						end
						if cc == 'w' then
							addr_stack @a0, frame.tmp
							a1 = '0'
							a2 = '9'
							invoke _bs_set_range
							addr_stack @a0, frame.tmp
							a1 = 'A'
							a2 = 'Z'
							invoke _bs_set_range
							addr_stack @a0, frame.tmp
							a1 = 'a'
							a2 = 'z'
							invoke _bs_set_range
							addr_stack @a0, frame.tmp
							a1 = '_'
							invoke _bs_set_bit
							goto .merge_pos
						end
						if cc == 'W' then
							addr_stack @a0, frame.tmp
							a1 = '0'
							a2 = '9'
							invoke _bs_set_range
							addr_stack @a0, frame.tmp
							a1 = 'A'
							a2 = 'Z'
							invoke _bs_set_range
							addr_stack @a0, frame.tmp
							a1 = 'a'
							a2 = 'z'
							invoke _bs_set_range
							addr_stack @a0, frame.tmp
							a1 = '_'
							invoke _bs_set_bit
							goto .merge_neg
						end
						if cc == 's' then
							addr_stack @a0, frame.tmp
							a1 = 9
							a2 = 13
							invoke _bs_set_range
							addr_stack @a0, frame.tmp
							a1 = 32
							invoke _bs_set_bit
							t1 := fl
							t1 &= rt.RE_FLAG_LATIN1
							if t1 ~= 0 then
								addr_stack @a0, frame.tmp
								a1 = 0xA0
								invoke _bs_set_bit
							end
							goto .merge_pos
						end
						if cc == 'S' then
							addr_stack @a0, frame.tmp
							a1 = 9
							a2 = 13
							invoke _bs_set_range
							addr_stack @a0, frame.tmp
							a1 = 32
							invoke _bs_set_bit
							t1 := fl
							t1 &= rt.RE_FLAG_LATIN1
							if t1 ~= 0 then
								addr_stack @a0, frame.tmp
								a1 = 0xA0
								invoke _bs_set_bit
							end
							goto .merge_neg
						end
						goto .done
						.merge_neg:
						addr_stack @a0, frame.tmp
						movi @a1, -1
						t0 = mem64[a0]
						t0 ^= a1
						mem64[a0] = t0
						t0 = mem64[a0 + 8]
						t0 ^= a1
						mem64[a0 + 8] = t0
						t1 := fl
						t1 &= rt.RE_FLAG_LATIN1
						if t1 ~= 0 then
							t0 = mem64[a0 + 16]
							t0 ^= a1
							mem64[a0 + 16] = t0
							t0 = mem64[a0 + 24]
							t0 ^= a1
							mem64[a0 + 24] = t0
						end
						.merge_pos:
						addr_stack @a0, frame.tmp
						t0 = mem64[bs]
						t1 = mem64[a0]
						t0 |= t1
						mem64[bs] = t0
						t0 = mem64[bs + 8]
						t1 = mem64[a0 + 8]
						t0 |= t1
						mem64[bs + 8] = t0
						t0 = mem64[bs + 16]
						t1 = mem64[a0 + 16]
						t0 |= t1
						mem64[bs + 16] = t0
						t0 = mem64[bs + 24]
						t1 = mem64[a0 + 24]
						t0 |= t1
						mem64[bs + 24] = t0
						.done:
					end
					ret
				end

			// _bs_fold_case(bs_ptr, flags) — ASCII A-Z <-> a-z (+ Latin-1 0xC0..0xDE <-> 0xE0..0xFE except D7/F7)
			align 4
			_bs_fold_case:
				do
					let bs @ abi.s0, fl @ abi.s1, c @ abi.s2
					let a0 @ abi.arg0, a1 @ abi.arg1
					let t0 @ abi.t0, t1 @ abi.t1
					frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
						bs := a0
						fl := a1
						// ASCII 'A'(65)..'Z'(90) <-> 'a'(97)..'z'(122) all live in word 1 (bytes 64..127)
						c = 'A'
						while c <=u 'Z' do
							t0 := c
							t0 &= 63
							t1 = 1
							while t0 >u 0 do
								t1 <<= 1
								t0 -= 1
							end
							a0 = mem64[bs + 8]
							a1 := t1
							a1 <<= 32
							t0 := a0
							t0 &= t1
							if t0 ~= 0 then
								a0 |= a1
							end
							t0 := a0
							t0 &= a1
							if t0 ~= 0 then
								a0 |= t1
							end
							mem64[bs + 8] = a0
							c += 1
						end
						t0 := fl
						t0 &= rt.RE_FLAG_LATIN1
						if t0 ~= 0 then
							// Latin-1 0xC0..0xDE (192..222) <-> 0xE0..0xFE (224..254) live in word 3 (bytes 192..255)
							c = 0xC0
							while c <=u 0xDE do
								if c ~= 0xD7 then
									t0 := c
									t0 &= 63
									t1 = 1
									while t0 >u 0 do
										t1 <<= 1
										t0 -= 1
									end
									a0 = mem64[bs + 24]
									a1 := t1
									a1 <<= 32
									t0 := a0
									t0 &= t1
									if t0 ~= 0 then
										a0 |= a1
									end
									t0 := a0
									t0 &= a1
									if t0 ~= 0 then
										a0 |= t1
									end
									mem64[bs + 24] = a0
								end
								c += 1
							end
						end
					end
					ret
				end

			// ---- UTF-8 Sequence Emitters ----

			// _emit_utf8_cp(re, cp) -> (start, outs); returns (NFA_NONE, 0) on OOM
			align 4
			_emit_utf8_cp:
				do
					let re @ abi.s0, cp @ abi.s1, u0 @ abi.s2, u1 @ abi.s3, u2 @ abi.s4
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
					frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
						re := a0
						cp := a1
						if cp <u 0x80 then
							a2 := cp
							t0 := cp
							t0 <<= 8
							a2 |= t0
							a0 := re
							a1 = rt.NfaOp.BYTE
							movi @a3, rt.NFA_NONE
							invoke _nfa_emit
							movi @t0, rt.NFA_NONE
							if r0 == t0 then
								r1 = 0
								goto .done
							end
							r1 := r0
							r1 <<= 1
							goto .done
						end
						movi @t0, 0x800
						if cp <u t0 then
							// 2-byte UTF-8: [C0|(cp>>6)] [80|(cp&3F)]
							t0 := cp
							t0 &= 0x3F
							t0 |= 0x80
							a2 := t0
							t0 <<= 8
							a2 |= t0
							a0 := re
							a1 = rt.NfaOp.BYTE
							movi @a3, rt.NFA_NONE
							invoke _nfa_emit
							movi @t0, rt.NFA_NONE
							if r0 == t0 then
								r1 = 0
								goto .done
							end
							u1 := r0
							t0 := cp
							t0 >>= 6
							t0 |= 0xC0
							a2 := t0
							t0 <<= 8
							a2 |= t0
							a0 := re
							a1 = rt.NfaOp.BYTE
							a3 := u1
							invoke _nfa_emit
							movi @t0, rt.NFA_NONE
							if r0 == t0 then
								r1 = 0
								goto .done
							end
							r1 := u1
							r1 <<= 1
							goto .done
						end
						movi @t0, 0x10000
						if cp <u t0 then
							// 3-byte UTF-8
							t0 := cp
							t0 &= 0x3F
							t0 |= 0x80
							a2 := t0
							t0 <<= 8
							a2 |= t0
							a0 := re
							a1 = rt.NfaOp.BYTE
							movi @a3, rt.NFA_NONE
							invoke _nfa_emit
							movi @t0, rt.NFA_NONE
							if r0 == t0 then
								r1 = 0
								goto .done
							end
							u2 := r0
							t0 := cp
							t0 >>= 6
							t0 &= 0x3F
							t0 |= 0x80
							a2 := t0
							t0 <<= 8
							a2 |= t0
							a0 := re
							a1 = rt.NfaOp.BYTE
							a3 := u2
							invoke _nfa_emit
							movi @t0, rt.NFA_NONE
							if r0 == t0 then
								r1 = 0
								goto .done
							end
							u1 := r0
							t0 := cp
							t0 >>= 12
							t0 |= 0xE0
							a2 := t0
							t0 <<= 8
							a2 |= t0
							a0 := re
							a1 = rt.NfaOp.BYTE
							a3 := u1
							invoke _nfa_emit
							movi @t0, rt.NFA_NONE
							if r0 == t0 then
								r1 = 0
								goto .done
							end
							r1 := u2
							r1 <<= 1
							goto .done
						end
						// 4-byte UTF-8 (0x10000..0x10FFFF)
						t0 := cp
						t0 &= 0x3F
						t0 |= 0x80
						a2 := t0
						t0 <<= 8
						a2 |= t0
						a0 := re
						a1 = rt.NfaOp.BYTE
						movi @a3, rt.NFA_NONE
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						u2 := r0
						t0 := cp
						t0 >>= 6
						t0 &= 0x3F
						t0 |= 0x80
						a2 := t0
						t0 <<= 8
						a2 |= t0
						a0 := re
						a1 = rt.NfaOp.BYTE
						a3 := u2
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						u1 := r0
						t0 := cp
						t0 >>= 12
						t0 &= 0x3F
						t0 |= 0x80
						a2 := t0
						t0 <<= 8
						a2 |= t0
						a0 := re
						a1 = rt.NfaOp.BYTE
						a3 := u1
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						u0 := r0
						t0 := cp
						t0 >>= 18
						t0 &= 0x07
						t0 |= 0xF0
						a2 := t0
						t0 <<= 8
						a2 |= t0
						a0 := re
						a1 = rt.NfaOp.BYTE
						a3 := u0
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						r1 := u2
						r1 <<= 1
						.done:
					end
					ret
				end

			// _emit_utf8_any_mb(re) -> (start, outs); valid 2/3/4-byte UTF-8 sequences sharing 3 continuation states
			align 4
			_emit_utf8_any_mb:
				do
					let re @ abi.s0, c1 @ abi.s1, c2 @ abi.s2, c3 @ abi.s3, head @ abi.s4
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
					frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
						re := a0
						// c1 = BYTE(0x80, 0xBF) -> dangling
						a0 := re
						a1 = rt.NfaOp.BYTE
						movi @a2, 0xBF80
						movi @a3, rt.NFA_NONE
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						c1 := r0
						// c2 = BYTE(0x80, 0xBF) -> c1
						a0 := re
						a1 = rt.NfaOp.BYTE
						movi @a2, 0xBF80
						a3 := c1
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						c2 := r0
						// c3 = BYTE(0x80, 0xBF) -> c2
						a0 := re
						a1 = rt.NfaOp.BYTE
						movi @a2, 0xBF80
						a3 := c2
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						c3 := r0
						// 2-byte: [C2..DF] -> c1
						a0 := re
						a1 = rt.NfaOp.BYTE
						movi @a2, 0xDFC2
						a3 := c1
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						head := r0
						// 3-byte E0: [E0] -> [A0..BF] -> c1
						a0 := re
						a1 = rt.NfaOp.BYTE
						movi @a2, 0xBFA0
						a3 := c1
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						a3 := r0
						a0 := re
						a1 = rt.NfaOp.BYTE
						movi @a2, 0xE0E0
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						a2 := r0
						a0 := re
						a1 := head
						invoke _nfa_emit_split
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						head := r0
						// 3-byte E1..EC: [E1..EC] -> c2
						a0 := re
						a1 = rt.NfaOp.BYTE
						movi @a2, 0xECE1
						a3 := c2
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						a2 := r0
						a0 := re
						a1 := head
						invoke _nfa_emit_split
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						head := r0
						// 3-byte ED: [ED] -> [80..9F] -> c1
						a0 := re
						a1 = rt.NfaOp.BYTE
						movi @a2, 0x9F80
						a3 := c1
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						a3 := r0
						a0 := re
						a1 = rt.NfaOp.BYTE
						movi @a2, 0xEDED
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						a2 := r0
						a0 := re
						a1 := head
						invoke _nfa_emit_split
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						head := r0
						// 3-byte EE..EF: [EE..EF] -> c2
						a0 := re
						a1 = rt.NfaOp.BYTE
						movi @a2, 0xEFEE
						a3 := c2
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						a2 := r0
						a0 := re
						a1 := head
						invoke _nfa_emit_split
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						head := r0
						// 4-byte F0: [F0] -> [90..BF] -> c2
						a0 := re
						a1 = rt.NfaOp.BYTE
						movi @a2, 0xBF90
						a3 := c2
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						a3 := r0
						a0 := re
						a1 = rt.NfaOp.BYTE
						movi @a2, 0xF0F0
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						a2 := r0
						a0 := re
						a1 := head
						invoke _nfa_emit_split
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						head := r0
						// 4-byte F1..F3: [F1..F3] -> c3
						a0 := re
						a1 = rt.NfaOp.BYTE
						movi @a2, 0xF3F1
						a3 := c3
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						a2 := r0
						a0 := re
						a1 := head
						invoke _nfa_emit_split
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						head := r0
						// 4-byte F4: [F4] -> [80..8F] -> c2
						a0 := re
						a1 = rt.NfaOp.BYTE
						movi @a2, 0x8F80
						a3 := c2
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						a3 := r0
						a0 := re
						a1 = rt.NfaOp.BYTE
						movi @a2, 0xF4F4
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						a2 := r0
						a0 := re
						a1 := head
						invoke _nfa_emit_split
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							r1 = 0
							goto .done
						end
						r1 := c1
						r1 <<= 1
						.done:
					end
					ret
				end

			// _emit_utf8_range(re, lo_cp, hi_cp) -> (start, outs); lo_cp >= 0x80, hi_cp <= 0x10FFFF
			align 4
			_emit_utf8_range:
				do
					let re @ abi.s0, lo @ abi.s1, hi @ abi.s2, rstart @ abi.s3, routs @ abi.s4
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
					frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(seg_hi: u64, lead_lo: u64, lead_hi: u64, t_lo: u64, t_hi: u64, c1: u64), align 16
						re := a0
						lo := a1
						hi := a2
						if lo == hi then
							a0 := re
							a1 := lo
							invoke _emit_utf8_cp
							goto .done
						end
						movi @rstart, rt.NFA_NONE
						movi @routs, rt.NFA_NONE
						// Emit 2-byte portion [lo .. min(hi, 0x7FF)]
						movi @t0, 0x800
						if lo <u t0 then
							t1 := hi
							movi @t0, 0x7FF
							if t1 >u t0 then
								t1 := t0
							end
							mem64[stack + frame.seg_hi] = t1
							// lead_lo = C0|(lo>>6), lead_hi = C0|(seg_hi>>6)
							t0 := lo
							t0 >>= 6
							t0 |= 0xC0
							mem64[stack + frame.lead_lo] = t0
							t0 := t1
							t0 >>= 6
							t0 |= 0xC0
							mem64[stack + frame.lead_hi] = t0
							t0 := lo
							t0 &= 0x3F
							t0 |= 0x80
							mem64[stack + frame.t_lo] = t0
							t0 := t1
							t0 &= 0x3F
							t0 |= 0x80
							mem64[stack + frame.t_hi] = t0
							a0 = mem64[stack + frame.lead_lo]
							a1 = mem64[stack + frame.lead_hi]
							if a0 == a1 then
								// Single lead byte, trail range [t_lo..t_hi]
								a2 = mem64[stack + frame.t_lo]
								t0 = mem64[stack + frame.t_hi]
								t0 <<= 8
								a2 |= t0
								a0 := re
								a1 = rt.NfaOp.BYTE
								movi @a3, rt.NFA_NONE
								invoke _nfa_emit
								movi @t0, rt.NFA_NONE
								if r0 == t0 then
									r1 = 0
									goto .done
								end
								routs := r0
								routs <<= 1
								a3 := r0
								a2 = mem64[stack + frame.lead_lo]
								t0 := a2
								t0 <<= 8
								a2 |= t0
								a0 := re
								a1 = rt.NfaOp.BYTE
								invoke _nfa_emit
								movi @t0, rt.NFA_NONE
								if r0 == t0 then
									r1 = 0
									goto .done
								end
								rstart := r0
							else
								// Prefix: lead_lo -> [t_lo..BF]
								a2 = mem64[stack + frame.t_lo]
								movi @t0, 0xBF00
								a2 |= t0
								a0 := re
								a1 = rt.NfaOp.BYTE
								movi @a3, rt.NFA_NONE
								invoke _nfa_emit
								movi @t0, rt.NFA_NONE
								if r0 == t0 then
									r1 = 0
									goto .done
								end
								routs := r0
								routs <<= 1
								a3 := r0
								a2 = mem64[stack + frame.lead_lo]
								t0 := a2
								t0 <<= 8
								a2 |= t0
								a0 := re
								a1 = rt.NfaOp.BYTE
								invoke _nfa_emit
								movi @t0, rt.NFA_NONE
								if r0 == t0 then
									r1 = 0
									goto .done
								end
								rstart := r0
								// Middle: [lead_lo+1 .. lead_hi-1] -> [80..BF]
								t0 = mem64[stack + frame.lead_lo]
								t0 += 1
								t1 = mem64[stack + frame.lead_hi]
								if t0 <u t1 then
									a0 := re
									a1 = rt.NfaOp.BYTE
									movi @a2, 0xBF80
									movi @a3, rt.NFA_NONE
									invoke _nfa_emit
									movi @t0, rt.NFA_NONE
									if r0 == t0 then
										r1 = 0
										goto .done
									end
									mem64[stack + frame.c1] = r0
									a3 := r0
									a2 = mem64[stack + frame.lead_lo]
									a2 += 1
									t1 = mem64[stack + frame.lead_hi]
									t1 -= 1
									t1 <<= 8
									a2 |= t1
									a0 := re
									a1 = rt.NfaOp.BYTE
									invoke _nfa_emit
									movi @t0, rt.NFA_NONE
									if r0 == t0 then
										r1 = 0
										goto .done
									end
									a2 := r0
									a0 := re
									a1 := rstart
									invoke _nfa_emit_split
									movi @t0, rt.NFA_NONE
									if r0 == t0 then
										r1 = 0
										goto .done
									end
									rstart := r0
									a0 := re
									a1 := routs
									a2 = mem64[stack + frame.c1]
									a2 <<= 1
									invoke _nfa_append
									routs := r0
								end
								// Suffix: lead_hi -> [80..t_hi]
								a2 = 0x80
								t0 = mem64[stack + frame.t_hi]
								t0 <<= 8
								a2 |= t0
								a0 := re
								a1 = rt.NfaOp.BYTE
								movi @a3, rt.NFA_NONE
								invoke _nfa_emit
								movi @t0, rt.NFA_NONE
								if r0 == t0 then
									r1 = 0
									goto .done
								end
								mem64[stack + frame.c1] = r0
								a3 := r0
								a2 = mem64[stack + frame.lead_hi]
								t0 := a2
								t0 <<= 8
								a2 |= t0
								a0 := re
								a1 = rt.NfaOp.BYTE
								invoke _nfa_emit
								movi @t0, rt.NFA_NONE
								if r0 == t0 then
									r1 = 0
									goto .done
								end
								a2 := r0
								a0 := re
								a1 := rstart
								invoke _nfa_emit_split
								movi @t0, rt.NFA_NONE
								if r0 == t0 then
									r1 = 0
									goto .done
								end
								rstart := r0
								a0 := re
								a1 := routs
								a2 = mem64[stack + frame.c1]
								a2 <<= 1
								invoke _nfa_append
								routs := r0
							end
							lo = mem64[stack + frame.seg_hi]
							lo += 1
						end
						// For 3-byte / 4-byte remaining range [lo..hi]: emit coarse-but-exact per-block or per-codepoint
						// (blocks of 64 share lead+mid bytes, so even large 3/4-byte ranges stay compact!)
						while lo <=u hi do
							t0 := lo
							t0 |= 0x3F
							if t0 <=u hi then
								// Check if lo is aligned to 64 (lo & 0x3F == 0)
								t1 := lo
								t1 &= 0x3F
								if t1 == 0 then
									// Full 64-codepoint block: emit [lo_bytes_prefix] -> BYTE(0x80, 0xBF)
									a0 := re
									a1 := lo
									invoke _emit_utf8_cp
									movi @t0, rt.NFA_NONE
									if r0 == t0 then
										r1 = 0
										goto .done
									end
									// Widen last byte (at r1 >> 1) to [0x80..0xBF]
									t0 := r1
									t0 >>= 1
									t0 <<= 4
									t1 = mem64[re + rt.RegexObj.nfa_ptr]
									t0 += t1
									movi @t1, 0xBF80
									mem32[t0 + rt.NfaState.aux] = t1:32
									lo += 64
									goto .merge_frag
								end
							end
							// Partial tail or unaligned start: emit range within same 64-cp block
							t0 := lo
							t0 |= 0x3F
							if t0 >u hi then
								t0 := hi
							end
							mem64[stack + frame.seg_hi] = t0
							a0 := re
							a1 := lo
							invoke _emit_utf8_cp
							movi @t0, rt.NFA_NONE
							if r0 == t0 then
								r1 = 0
								goto .done
							end
							t0 := lo
							t0 &= 0x3F
							t0 |= 0x80
							t1 = mem64[stack + frame.seg_hi]
							t1 &= 0x3F
							t1 |= 0x80
							t1 <<= 8
							t0 |= t1
							t1 := r1
							t1 >>= 1
							t1 <<= 4
							a3 = mem64[re + rt.RegexObj.nfa_ptr]
							t1 += a3
							mem32[t1 + rt.NfaState.aux] = t0:32
							lo = mem64[stack + frame.seg_hi]
							lo += 1
							.merge_frag:
							movi @t0, rt.NFA_NONE
							if rstart == t0 then
								rstart := r0
								routs  := r1
							else
								mem64[stack + frame.c1] = r1
								a2 := r0
								a0 := re
								a1 := rstart
								invoke _nfa_emit_split
								movi @t0, rt.NFA_NONE
								if r0 == t0 then
									r1 = 0
									goto .done
								end
								rstart := r0
								a0 := re
								a1 := routs
								a2 = mem64[stack + frame.c1]
								invoke _nfa_append
								routs := r0
							end
						end
						r0 := rstart
						r1 := routs
						.done:
					end
					ret
				end

			// ---- Pattern Byte / UTF-8 / Hex Decoders ----

			// _parse_utf8_at(ps) -> cp (advances ps.pos)
			align 4
			_parse_utf8_at:
				do
					let ps @ abi.arg0, r0 @ abi.ret0
					let pat @ abi.arg1, pos @ abi.arg2, plen @ abi.arg3
					let cp @ abi.t0, t1 @ abi.t1
					pat  = mem64[ps + _ParseState.pat]
					pos  = mem64[ps + _ParseState.pos]
					plen = mem64[ps + _ParseState.pat_len]
					cp = mem8[pat + pos]
					pos += 1
					t1:32 = mem32[ps + _ParseState.flags]
					t1 &= rt.RE_FLAG_LATIN1
					if t1 ~= 0 then
						mem64[ps + _ParseState.pos] = pos
						r0 := cp
						ret
					end
					if cp <u 0x80 then
						mem64[ps + _ParseState.pos] = pos
						r0 := cp
						ret
					end
					if cp <u 0xE0 then
						if pos <u plen then
							t1 = mem8[pat + pos]
							plen := t1
							plen &= 0xC0
							if plen == 0x80 then
								cp &= 0x1F
								cp <<= 6
								t1 &= 0x3F
								cp |= t1
								pos += 1
							end
						end
						mem64[ps + _ParseState.pos] = pos
						r0 := cp
						ret
					end
					if cp <u 0xF0 then
						t1 := pos
						t1 += 1
						if t1 <u plen then
							cp &= 0x0F
							cp <<= 6
							t1 = mem8[pat + pos]
							t1 &= 0x3F
							cp |= t1
							cp <<= 6
							pos += 1
							t1 = mem8[pat + pos]
							t1 &= 0x3F
							cp |= t1
							pos += 1
						end
						mem64[ps + _ParseState.pos] = pos
						r0 := cp
						ret
					end
					t1 := pos
					t1 += 2
					if t1 <u plen then
						cp &= 0x07
						cp <<= 6
						t1 = mem8[pat + pos]
						t1 &= 0x3F
						cp |= t1
						cp <<= 6
						pos += 1
						t1 = mem8[pat + pos]
						t1 &= 0x3F
						cp |= t1
						cp <<= 6
						pos += 1
						t1 = mem8[pat + pos]
						t1 &= 0x3F
						cp |= t1
						pos += 1
					end
					mem64[ps + _ParseState.pos] = pos
					r0 := cp
					ret
				end

			// _parse_hex(ps, count) -> (val, ok); count == 0 parses {H+} (consumes '{' and '}')
			align 4
			_parse_hex:
				do
					let ps @ abi.arg0, cnt @ abi.arg1
					let pat @ abi.arg2, pos @ abi.arg3
					let r0 @ abi.ret0, r1 @ abi.ret1, val @ abi.t0, t1 @ abi.t1
					pat = mem64[ps + _ParseState.pat]
					pos = mem64[ps + _ParseState.pos]
					val = 0
					if cnt == 0 then
						// Braced \u{H+}
						t1 = mem64[ps + _ParseState.pat_len]
						if pos >=u t1 then
							r0 = 0
							r1 = 0
							ret
						end
						t1 = mem8[pat + pos]
						if t1 ~= '{' then
							r0 = 0
							r1 = 0
							ret
						end
						pos += 1
						cnt = 0
						.bloop:
						t1 = mem64[ps + _ParseState.pat_len]
						if pos >=u t1 then
							r0 = 0
							r1 = 0
							ret
						end
						t1 = mem8[pat + pos]
						if t1 == '}' then
							if cnt == 0 then
								r0 = 0
								r1 = 0
								ret
							end
							pos += 1
							movi @t1, 0x10FFFF
							if val >u t1 then
								r0 = 0
								r1 = 0
								ret
							end
							mem64[ps + _ParseState.pos] = pos
							r0 := val
							r1 = 1
							ret
						end
						if t1 >=u '0' then
							if t1 <=u '9' then
								t1 -= '0'
								goto .bacc
							end
						end
						if t1 >=u 'a' then
							if t1 <=u 'f' then
								t1 -= 'a'
								t1 += 10
								goto .bacc
							end
						end
						if t1 >=u 'A' then
							if t1 <=u 'F' then
								t1 -= 'A'
								t1 += 10
								goto .bacc
							end
						end
						r0 = 0
						r1 = 0
						ret
						.bacc:
						val <<= 4
						val |= t1
						pos += 1
						cnt += 1
						if cnt >u 6 then
							r0 = 0
							r1 = 0
							ret
						end
						goto .bloop
					end
					// Fixed-count hex digits
					t1 := pos
					t1 += cnt
					val = mem64[ps + _ParseState.pat_len]
					if t1 >u val then
						r0 = 0
						r1 = 0
						ret
					end
					val = 0
					while cnt >u 0 do
						t1 = mem8[pat + pos]
						if t1 >=u '0' then
							if t1 <=u '9' then
								t1 -= '0'
								goto .facc
							end
						end
						if t1 >=u 'a' then
							if t1 <=u 'f' then
								t1 -= 'a'
								t1 += 10
								goto .facc
							end
						end
						if t1 >=u 'A' then
							if t1 <=u 'F' then
								t1 -= 'A'
								t1 += 10
								goto .facc
							end
						end
						r0 = 0
						r1 = 0
						ret
						.facc:
						val <<= 4
						val |= t1
						pos += 1
						cnt -= 1
					end
					mem64[ps + _ParseState.pos] = pos
					r0 := val
					r1 = 1
					ret
				end

			// ---- Parse Stack & Frame Helpers ----

			// _stk_push(ps, grp_cap_idx, saved_flags) -> 1 ok, 0 OOM
			align 4
			_stk_push:
				do
					let ps @ abi.s0, gcap @ abi.s1, sfl @ abi.s2, slen @ abi.s3, scap @ abi.s4
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
					frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
						ps   := a0
						gcap := a1
						sfl  := a2
						slen:32 = mem32[ps + _ParseState.stk_len]
						scap:32 = mem32[ps + _ParseState.stk_cap]
						if slen >=u scap then
							t0 := scap
							if t0 <u 16 then
								t0 = 16
							else
								t0 <<= 1
							end
							a0 = mem64[ps + _ParseState.re]
							a1 = mem64[ps + _ParseState.stk_ptr]
							a2 := scap
							a2 <<= 6
							a3 := t0
							a3 <<= 6
							scap := t0
							invoke _re_realloc
							if r0 == 0 then
								t0 = rt.RE_ERR_OOM
								mem32[ps + _ParseState.err] = t0:32
								r0 = 0
								goto .done
							end
							mem64[ps + _ParseState.stk_ptr] = r0
							mem32[ps + _ParseState.stk_cap] = scap:32
						end
						t0 = mem64[ps + _ParseState.stk_ptr]
						t1 := slen
						t1 <<= 6
						t0 += t1
						movi @t1, rt.NFA_NONE
						mem32[t0 + _ParseFrame.alt_start] = t1:32
						mem32[t0 + _ParseFrame.alt_outs] = t1:32
						mem32[t0 + _ParseFrame.seq_start] = t1:32
						mem32[t0 + _ParseFrame.seq_outs] = t1:32
						mem32[t0 + _ParseFrame.atom_start] = t1:32
						mem32[t0 + _ParseFrame.atom_outs] = t1:32
						t1 = 0
						mem32[t0 + _ParseFrame.has_alt] = t1:32
						mem32[t0 + _ParseFrame.atom_has] = t1:32
						mem32[t0 + _ParseFrame.atom_lo] = t1:32
						mem32[t0 + _ParseFrame.atom_hi] = t1:32
						mem32[t0 + _ParseFrame.atom_cap_lo] = t1:32
						mem32[t0 + _ParseFrame.atom_cap_hi] = t1:32
						mem32[t0 + _ParseFrame.grp_cap_idx] = gcap:32
						mem32[t0 + _ParseFrame.saved_flags] = sfl:32
						a0 = mem64[ps + _ParseState.re]
						t1:32 = mem32[a0 + rt.RegexObj.nfa_len]
						mem32[t0 + _ParseFrame.grp_lo] = t1:32
						t1:32 = mem32[a0 + rt.RegexObj.num_caps]
						mem32[t0 + _ParseFrame.grp_cap_lo] = t1:32
						slen += 1
						mem32[ps + _ParseState.stk_len] = slen:32
						r0 = 1
						.done:
					end
					ret
				end

			// _frame_flush_atom(ps) — appends top frame's atom into its seq
			align 4
			_frame_flush_atom:
				do
					let ps @ abi.s0, f @ abi.s1
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
					let t0 @ abi.t0, t1 @ abi.t1
					frame save abi.lr, abi.s0, abi.s1, align 16
						ps := a0
						t0:32 = mem32[ps + _ParseState.stk_len]
						t0 -= 1
						t0 <<= 6
						f = mem64[ps + _ParseState.stk_ptr]
						f += t0
						t0:32 = mem32[f + _ParseFrame.atom_has]
						if t0 == 0 then
							goto .done
						end
						t0:32 = mem32[f + _ParseFrame.seq_start]
						t1:32 = mem32[f + _ParseFrame.atom_start]
						movi @a2, rt.NFA_NONE
						if t0 == a2 then
							mem32[f + _ParseFrame.seq_start] = t1:32
							t0:32 = mem32[f + _ParseFrame.atom_outs]
							mem32[f + _ParseFrame.seq_outs] = t0:32
						else
							if t1 ~= a2 then
								a0 = mem64[ps + _ParseState.re]
								a1:32 = mem32[f + _ParseFrame.seq_outs]
								a2 := t1
								invoke _nfa_patch
								t0:32 = mem32[f + _ParseFrame.atom_outs]
								mem32[f + _ParseFrame.seq_outs] = t0:32
							end
						end
						t0 = 0
						mem32[f + _ParseFrame.atom_has] = t0:32
						movi @t0, rt.NFA_NONE
						mem32[f + _ParseFrame.atom_start] = t0:32
						mem32[f + _ParseFrame.atom_outs] = t0:32
						.done:
					end
					ret
				end

			// _frame_flush_branch(ps) -> 1 ok, 0 OOM
			align 4
			_frame_flush_branch:
				do
					let ps @ abi.s0, f @ abi.s1, re @ abi.s2, sid @ abi.s3, aouts @ abi.s4
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
					let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
					frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
						ps := a0
						re = mem64[ps + _ParseState.re]
						invoke _frame_flush_atom
						t0:32 = mem32[ps + _ParseState.stk_len]
						t0 -= 1
						t0 <<= 6
						f = mem64[ps + _ParseState.stk_ptr]
						f += t0
						t0:32 = mem32[f + _ParseFrame.has_alt]
						if t0 == 0 then
							t0:32 = mem32[f + _ParseFrame.seq_start]
							mem32[f + _ParseFrame.alt_start] = t0:32
							t0:32 = mem32[f + _ParseFrame.seq_outs]
							mem32[f + _ParseFrame.alt_outs] = t0:32
							t0 = 1
							mem32[f + _ParseFrame.has_alt] = t0:32
						else
							a0 := re
							a1:32 = mem32[f + _ParseFrame.alt_start]
							a2:32 = mem32[f + _ParseFrame.seq_start]
							invoke _nfa_emit_split
							movi @t0, rt.NFA_NONE
							if r0 == t0 then
								t0 = rt.RE_ERR_OOM
								mem32[ps + _ParseState.err] = t0:32
								r0 = 0
								goto .done
							end
							sid := r0
							t0:32 = mem32[f + _ParseFrame.alt_start]
							movi @t1, rt.NFA_NONE
							if t0 == t1 then
								aouts := sid
								aouts <<= 1
							else
								aouts:32 = mem32[f + _ParseFrame.alt_outs]
							end
							t0:32 = mem32[f + _ParseFrame.seq_start]
							if t0 == t1 then
								a2 := sid
								a2 <<= 1
								a2 |= 1
							else
								a2:32 = mem32[f + _ParseFrame.seq_outs]
							end
							a0 := re
							a1 := aouts
							invoke _nfa_append
							mem32[f + _ParseFrame.alt_start] = sid:32
							mem32[f + _ParseFrame.alt_outs] = r0:32
						end
						movi @t0, rt.NFA_NONE
						mem32[f + _ParseFrame.seq_start] = t0:32
						mem32[f + _ParseFrame.seq_outs] = t0:32
						r0 = 1
						.done:
					end
					ret
				end

			// ---- Character Class Parser `[...]` / `[^...]` ----

			// _parse_class(ps) -> (start, outs); sets ps.err on error
			align 4
			_parse_class:
				do
					let ps @ abi.s0, re @ abi.s1, neg @ abi.s2, rstart @ abi.s3, routs @ abi.s4
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
					frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(bs: u8[32], has_prev: u64, prev_cp: u64, want_mb: u64, first: u64, cur_cp: u64), align 16
						ps := a0
						re = mem64[ps + _ParseState.re]
						neg = 0
						movi @rstart, rt.NFA_NONE
						movi @routs, rt.NFA_NONE
						t0 = 0
						mem64[stack + frame.bs] = t0
						mem64[stack + frame.bs + 8] = t0
						mem64[stack + frame.bs + 16] = t0
						mem64[stack + frame.bs + 24] = t0
						mem64[stack + frame.has_prev] = t0
						mem64[stack + frame.want_mb] = t0
						t0 = 1
						mem64[stack + frame.first] = t0
						// Check leading '^'
						a0 = mem64[ps + _ParseState.pos]
						a1 = mem64[ps + _ParseState.pat_len]
						if a0 >=u a1 then
							goto .syn_err
						end
						a2 = mem64[ps + _ParseState.pat]
						t0 = mem8[a2 + a0]
						if t0 == '^' then
							neg = 1
							a0 += 1
							mem64[ps + _ParseState.pos] = a0
						end
						.cloop:
						a0 = mem64[ps + _ParseState.pos]
						a1 = mem64[ps + _ParseState.pat_len]
						if a0 >=u a1 then
							goto .syn_err
						end
						a2 = mem64[ps + _ParseState.pat]
						t0 = mem8[a2 + a0]
						t1 = mem64[stack + frame.first]
						if t0 == ']' then
							if t1 == 0 then
								a0 += 1
								mem64[ps + _ParseState.pos] = a0
								goto .cend
							end
						end
						t1 = 0
						mem64[stack + frame.first] = t1
						// Check for range '-' when has_prev == 1 and next char is not ']'
						if t0 == '-' then
							t1 = mem64[stack + frame.has_prev]
							if t1 ~= 0 then
								t1 := a0
								t1 += 1
								if t1 <u a1 then
									t1 = mem8[a2 + t1]
									if t1 ~= ']' then
										// Consume '-' and parse range end
										a0 += 1
										mem64[ps + _ParseState.pos] = a0
										// Parse single item (literal or escape) into cur_cp
										t1 = mem8[a2 + a0]
										if t1 == '\\' then
											a0 += 1
											if a0 >=u a1 then
												goto .syn_err
											end
											t0 = mem8[a2 + a0]
											a0 += 1
											mem64[ps + _ParseState.pos] = a0
											if t0 == 'd' then
												goto .dash_shorthand
											elseif t0 == 'D' then
												goto .dash_shorthand_neg
											elseif t0 == 'w' then
												goto .dash_shorthand
											elseif t0 == 'W' then
												goto .dash_shorthand_neg
											elseif t0 == 's' then
												goto .dash_shorthand
											elseif t0 == 'S' then
												goto .dash_shorthand_neg
											elseif t0 == 'b' then
												t0 = 8
											elseif t0 == 't' then
												t0 = 9
											elseif t0 == 'n' then
												t0 = 10
											elseif t0 == 'r' then
												t0 = 13
											elseif t0 == 'f' then
												t0 = 12
											elseif t0 == 'v' then
												t0 = 11
											elseif t0 == '0' then
												t0 = 0
											elseif t0 == 'x' then
												a0 := ps
												a1 = 2
												invoke _parse_hex
												if r1 == 0 then
													goto .syn_err
												end
												t0 := r0
											elseif t0 == 'u' then
												a0 = mem64[ps + _ParseState.pos]
												a1 = mem64[ps + _ParseState.pat_len]
												if a0 <u a1 then
													a2 = mem64[ps + _ParseState.pat]
													t1 = mem8[a2 + a0]
													if t1 == '{' then
														a0 := ps
														a1 = 0
														invoke _parse_hex
														if r1 == 0 then
															goto .syn_err
														end
														t0 := r0
														goto .have_end
													end
												end
												a0 := ps
												a1 = 4
												invoke _parse_hex
												if r1 == 0 then
													goto .syn_err
												end
												t0 := r0
											end
											.have_end:
											mem64[stack + frame.cur_cp] = t0
											goto .range_add
											.dash_shorthand_neg:
											mem64[stack + frame.cur_cp] = t0
											addr_stack @a0, frame.bs
											a1 = '-'
											invoke _bs_set_bit
											t0 = mem64[stack + frame.cur_cp]
											goto .shorthand_neg
											.dash_shorthand:
											mem64[stack + frame.cur_cp] = t0
											addr_stack @a0, frame.bs
											a1 = '-'
											invoke _bs_set_bit
											t0 = mem64[stack + frame.cur_cp]
											goto .shorthand
										else
											a0 := ps
											invoke _parse_utf8_at
											mem64[stack + frame.cur_cp] = r0
										end
										.range_add:
										t0 = mem64[stack + frame.prev_cp]
										t1 = mem64[stack + frame.cur_cp]
										if t0 >u t1 then
											goto .syn_err
										end
										// Add range [prev_cp..cur_cp]
										a0:32 = mem32[ps + _ParseState.flags]
										a0 &= rt.RE_FLAG_LATIN1
										if a0 ~= 0 then
											if t0 <=u 255 then
												if t1 >u 255 then
													t1 = 255
												end
												addr_stack @a0, frame.bs
												a1 := t0
												a2 := t1
												invoke _bs_set_range
											end
										else
											if t0 <u 0x80 then
												a2 := t1
												if a2 >u 0x7F then
													a2 = 0x7F
												end
												addr_stack @a0, frame.bs
												a1 := t0
												invoke _bs_set_range
											end
											t0 = mem64[stack + frame.prev_cp]
											t1 = mem64[stack + frame.cur_cp]
											if t1 >=u 0x80 then
												if t0 <u 0x80 then
													t0 = 0x80
												end
												if neg == 0 then
													a0 := re
													a1 := t0
													a2 := t1
													invoke _emit_utf8_range
													movi @t0, rt.NFA_NONE
													if r0 == t0 then
														goto .oom_err
													end
													if rstart == t0 then
														rstart := r0
														routs  := r1
													else
														mem64[stack + frame.cur_cp] = r1
														a2 := r0
														a0 := re
														a1 := rstart
														invoke _nfa_emit_split
														movi @t0, rt.NFA_NONE
														if r0 == t0 then
															goto .oom_err
														end
														rstart := r0
														a0 := re
														a1 := routs
														a2 = mem64[stack + frame.cur_cp]
														invoke _nfa_append
														routs := r0
													end
												end
											end
										end
										t0 = 0
										mem64[stack + frame.has_prev] = t0
										goto .cloop
									end
								end
							end
						end
						// Normal item: escape or literal codepoint
						if t0 == '\\' then
							a0 += 1
							if a0 >=u a1 then
								goto .syn_err
							end
							t0 = mem8[a2 + a0]
							a0 += 1
							mem64[ps + _ParseState.pos] = a0
							if t0 == 'd' then
								goto .shorthand
							elseif t0 == 'D' then
								goto .shorthand_neg
							elseif t0 == 'w' then
								goto .shorthand
							elseif t0 == 'W' then
								goto .shorthand_neg
							elseif t0 == 's' then
								goto .shorthand
							elseif t0 == 'S' then
								goto .shorthand_neg
							elseif t0 == 'b' then
								t0 = 8
							elseif t0 == 't' then
								t0 = 9
							elseif t0 == 'n' then
								t0 = 10
							elseif t0 == 'r' then
								t0 = 13
							elseif t0 == 'f' then
								t0 = 12
							elseif t0 == 'v' then
								t0 = 11
							elseif t0 == '0' then
								t0 = 0
							elseif t0 == 'x' then
								a0 := ps
								a1 = 2
								invoke _parse_hex
								if r1 == 0 then
									goto .syn_err
								end
								t0 := r0
							elseif t0 == 'u' then
								a0 = mem64[ps + _ParseState.pos]
								a1 = mem64[ps + _ParseState.pat_len]
								if a0 <u a1 then
									a2 = mem64[ps + _ParseState.pat]
									t1 = mem8[a2 + a0]
									if t1 == '{' then
										a0 := ps
										a1 = 0
										invoke _parse_hex
										if r1 == 0 then
											goto .syn_err
										end
										t0 := r0
										goto .add_cp
									end
								end
								a0 := ps
								a1 = 4
								invoke _parse_hex
								if r1 == 0 then
									goto .syn_err
								end
								t0 := r0
							end
							goto .add_cp
							.shorthand_neg:
							a0:32 = mem32[ps + _ParseState.flags]
							t1 := a0
							t1 &= 48 // RE_FLAG_LATIN1 | RE_FLAG_NO_UNICODE
							if t1 == 0 then
								t1 = 1
								mem64[stack + frame.want_mb] = t1
							end
							.shorthand:
							addr_stack @a0, frame.bs
							a1 := t0
							a2:32 = mem32[ps + _ParseState.flags]
							invoke _bs_add_shorthand
							t0 = 0
							mem64[stack + frame.has_prev] = t0
							goto .cloop
						end
						// Plain codepoint
						a0 := ps
						invoke _parse_utf8_at
						t0 := r0
						.add_cp:
						mem64[stack + frame.prev_cp] = t0
						t1 = 1
						mem64[stack + frame.has_prev] = t1
						a0:32 = mem32[ps + _ParseState.flags]
						a0 &= rt.RE_FLAG_LATIN1
						if a0 ~= 0 then
							if t0 <=u 255 then
								addr_stack @a0, frame.bs
								a1 := t0
								invoke _bs_set_bit
							end
						else
							if t0 <u 0x80 then
								addr_stack @a0, frame.bs
								a1 := t0
								invoke _bs_set_bit
							else
								if neg == 0 then
									a0 := re
									a1 := t0
									invoke _emit_utf8_cp
									movi @t0, rt.NFA_NONE
									if r0 == t0 then
										goto .oom_err
									end
									if rstart == t0 then
										rstart := r0
										routs  := r1
									else
										mem64[stack + frame.cur_cp] = r1
										a2 := r0
										a0 := re
										a1 := rstart
										invoke _nfa_emit_split
										movi @t0, rt.NFA_NONE
										if r0 == t0 then
											goto .oom_err
										end
										rstart := r0
										a0 := re
										a1 := routs
										a2 = mem64[stack + frame.cur_cp]
										invoke _nfa_append
										routs := r0
									end
								end
							end
						end
						goto .cloop

						.cend:
						// Case folding if RE_FLAG_I
						t0:32 = mem32[ps + _ParseState.flags]
						t1 := t0
						t1 &= rt.RE_FLAG_I
						if t1 ~= 0 then
							addr_stack @a0, frame.bs
							a1 := t0
							invoke _bs_fold_case
						end
						// Negation if [^...]
						if neg ~= 0 then
							movi @a1, -1
							t0 = mem64[stack + frame.bs]
							t0 ^= a1
							mem64[stack + frame.bs] = t0
							t0 = mem64[stack + frame.bs + 8]
							t0 ^= a1
							mem64[stack + frame.bs + 8] = t0
							t1:32 = mem32[ps + _ParseState.flags]
							a0 := t1
							a0 &= rt.RE_FLAG_LATIN1
							if a0 ~= 0 then
								t0 = mem64[stack + frame.bs + 16]
								t0 ^= a1
								mem64[stack + frame.bs + 16] = t0
								t0 = mem64[stack + frame.bs + 24]
								t0 ^= a1
								mem64[stack + frame.bs + 24] = t0
							else
								a0 := t1
								a0 &= rt.RE_FLAG_NO_UNICODE
								if a0 == 0 then
									t0 = 1
									mem64[stack + frame.want_mb] = t0
								end
							end
						end
						// Emit BITSET if any bit in bs[0..3] is non-zero (or if no multibyte branches exist)
						t0 = mem64[stack + frame.bs]
						t1 = mem64[stack + frame.bs + 8]
						t0 |= t1
						t1 = mem64[stack + frame.bs + 16]
						t0 |= t1
						t1 = mem64[stack + frame.bs + 24]
						t0 |= t1
						a0 = mem64[stack + frame.want_mb]
						if t0 ~= 0 then
							goto .emit_bs
						end
						movi @t1, rt.NFA_NONE
						if rstart == t1 then
							if a0 == 0 then
								goto .emit_bs
							end
						end
						goto .maybe_mb
						.emit_bs:
						a0 := re
						addr_stack @a1, frame.bs
						invoke _bitset_add
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							goto .oom_err
						end
						a2 := r0
						a0 := re
						a1 = rt.NfaOp.BITSET
						movi @a3, rt.NFA_NONE
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							goto .oom_err
						end
						if rstart == t0 then
							rstart := r0
							routs  := r0
							routs <<= 1
						else
							mem64[stack + frame.cur_cp] = r0
							a1 := r0
							a0 := re
							a2 := rstart
							invoke _nfa_emit_split
							movi @t0, rt.NFA_NONE
							if r0 == t0 then
								goto .oom_err
							end
							rstart := r0
							a0 := re
							a1 = mem64[stack + frame.cur_cp]
							a1 <<= 1
							a2 := routs
							invoke _nfa_append
							routs := r0
						end
						.maybe_mb:
						t0 = mem64[stack + frame.want_mb]
						if t0 ~= 0 then
							a0 := re
							invoke _emit_utf8_any_mb
							movi @t0, rt.NFA_NONE
							if r0 == t0 then
								goto .oom_err
							end
							if rstart == t0 then
								rstart := r0
								routs  := r1
							else
								mem64[stack + frame.cur_cp] = r1
								a2 := r0
								a0 := re
								a1 := rstart
								invoke _nfa_emit_split
								movi @t0, rt.NFA_NONE
								if r0 == t0 then
									goto .oom_err
								end
								rstart := r0
								a0 := re
								a1 := routs
								a2 = mem64[stack + frame.cur_cp]
								invoke _nfa_append
								routs := r0
							end
						end
						r0 := rstart
						r1 := routs
						goto .done
						.syn_err:
						t0 = rt.RE_ERR_SYNTAX
						mem32[ps + _ParseState.err] = t0:32
						movi @r0, rt.NFA_NONE
						r1 = 0
						goto .done
						.oom_err:
						t0 = rt.RE_ERR_OOM
						mem32[ps + _ParseState.err] = t0:32
						movi @r0, rt.NFA_NONE
						r1 = 0
						.done:
					end
					ret
				end

			// ---- Quantifier Application ----

			// _apply_quant(ps, min_rep, max_rep, lazy) -> 1 ok, 0 err
			// max_rep == NFA_NONE means unbounded ({m,}, *, +)
			align 4
			_apply_quant:
				do
					let ps @ abi.s0, f @ abi.s1, re @ abi.s2, rstart @ abi.s3, routs @ abi.s4
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
					frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(min_r: u64, max_r: u64, lazy: u64, orig_s: u64, orig_o: u64, orig_lh: u64, cap_aux: u64, idx: u64, cs: u64, co: u64), align 16
						ps := a0
						mem64[stack + frame.min_r] = a1
						mem64[stack + frame.max_r] = a2
						mem64[stack + frame.lazy] = a3
						re = mem64[ps + _ParseState.re]
						t0:32 = mem32[ps + _ParseState.stk_len]
						t0 -= 1
						t0 <<= 6
						f = mem64[ps + _ParseState.stk_ptr]
						f += t0
						t0:32 = mem32[f + _ParseFrame.atom_has]
						if t0 ~= 1 then
							t0 = rt.RE_ERR_SYNTAX
							mem32[ps + _ParseState.err] = t0:32
							r0 = 0
							goto .done
						end
						t0:32 = mem32[f + _ParseFrame.atom_start]
						movi @t1, rt.NFA_NONE
						if t0 == t1 then
							// Quantifier on empty atom is a no-op
							t0 = 0
							mem32[f + _ParseFrame.atom_has] = t0:32
							r0 = 1
							goto .done
						end
						mem64[stack + frame.orig_s] = t0
						t0:32 = mem32[f + _ParseFrame.atom_outs]
						mem64[stack + frame.orig_o] = t0
						t0:32 = mem32[f + _ParseFrame.atom_lo]
						t1:32 = mem32[f + _ParseFrame.atom_hi]
						t1 <<= 32
						t0 |= t1
						mem64[stack + frame.orig_lh] = t0
						// Compute CLEAR_CAPS aux if atom contains captures (0 if none)
						t0:32 = mem32[f + _ParseFrame.atom_cap_lo]
						t1:32 = mem32[f + _ParseFrame.atom_cap_hi]
						if t0 <u t1 then
							t0 <<= 1
							t1 <<= 1
							t1 <<= 16
							t0 |= t1
							mem64[stack + frame.cap_aux] = t0
						else
							t0 = 0
							mem64[stack + frame.cap_aux] = t0
						end

						movi @rstart, rt.NFA_NONE
						movi @routs, rt.NFA_NONE

						// Special case: {0,0} -> empty atom
						t0 = mem64[stack + frame.min_r]
						t1 = mem64[stack + frame.max_r]
						if t0 == 0 then
							if t1 == 0 then
								movi @t0, rt.NFA_NONE
								mem32[f + _ParseFrame.atom_start] = t0:32
								mem32[f + _ParseFrame.atom_outs] = t0:32
								t0 = 0
								mem32[f + _ParseFrame.atom_has] = t0:32
								r0 = 1
								goto .done
							end
						end

						// Special fast-path: * (0, NFA_NONE)
						movi @a0, rt.NFA_NONE
						if t0 == 0 then
							if t1 == a0 then
								a1 = mem64[stack + frame.orig_s]
								t0 = mem64[stack + frame.cap_aux]
								if t0 ~= 0 then
									a0 := re
									a1 = rt.NfaOp.CLEAR_CAPS
									a2 := t0
									a3 = mem64[stack + frame.orig_s]
									invoke _nfa_emit
									movi @t0, rt.NFA_NONE
									if r0 == t0 then
										goto .oom
									end
									a1 := r0
								end
								t0 = mem64[stack + frame.lazy]
								if t0 == 0 then
									a0 := re
									movi @a2, rt.NFA_NONE
									invoke _nfa_emit_split
									movi @t0, rt.NFA_NONE
									if r0 == t0 then
										goto .oom
									end
									rstart := r0
									routs  := r0
									routs <<= 1
									routs |= 1
								else
									a2 := a1
									a0 := re
									movi @a1, rt.NFA_NONE
									invoke _nfa_emit_split
									movi @t0, rt.NFA_NONE
									if r0 == t0 then
										goto .oom
									end
									rstart := r0
									routs  := r0
									routs <<= 1
								end
								a0 := re
								a1 = mem64[stack + frame.orig_o]
								a2 := rstart
								invoke _nfa_patch
								goto .finish
							end
						end

						// Special fast-path: + (1, NFA_NONE)
						movi @a0, rt.NFA_NONE
						if t0 == 1 then
							if t1 == a0 then
								a1 = mem64[stack + frame.orig_s]
								t0 = mem64[stack + frame.cap_aux]
								if t0 ~= 0 then
									a0 := re
									a1 = rt.NfaOp.CLEAR_CAPS
									a2 := t0
									a3 = mem64[stack + frame.orig_s]
									invoke _nfa_emit
									movi @t0, rt.NFA_NONE
									if r0 == t0 then
										goto .oom
									end
									a1 := r0
								end
								t0 = mem64[stack + frame.lazy]
								if t0 == 0 then
									a0 := re
									movi @a2, rt.NFA_NONE
									invoke _nfa_emit_split
									movi @t0, rt.NFA_NONE
									if r0 == t0 then
										goto .oom
									end
									mem64[stack + frame.cs] = r0
									routs := r0
									routs <<= 1
									routs |= 1
								else
									a2 := a1
									a0 := re
									movi @a1, rt.NFA_NONE
									invoke _nfa_emit_split
									movi @t0, rt.NFA_NONE
									if r0 == t0 then
										goto .oom
									end
									mem64[stack + frame.cs] = r0
									routs := r0
									routs <<= 1
								end
								a0 := re
								a1 = mem64[stack + frame.orig_o]
								a2 = mem64[stack + frame.cs]
								invoke _nfa_patch
								rstart = mem64[stack + frame.orig_s]
								goto .finish
							end
						end

						// Special fast-path: ? (0, 1)
						if t0 == 0 then
							if t1 == 1 then
								a1 = mem64[stack + frame.orig_s]
								t0 = mem64[stack + frame.lazy]
								if t0 == 0 then
									a0 := re
									movi @a2, rt.NFA_NONE
									invoke _nfa_emit_split
									movi @t0, rt.NFA_NONE
									if r0 == t0 then
										goto .oom
									end
									rstart := r0
									a2 := r0
									a2 <<= 1
									a2 |= 1
								else
									a2 := a1
									a0 := re
									movi @a1, rt.NFA_NONE
									invoke _nfa_emit_split
									movi @t0, rt.NFA_NONE
									if r0 == t0 then
										goto .oom
									end
									rstart := r0
									a2 := r0
									a2 <<= 1
								end
								a0 := re
								a1 = mem64[stack + frame.orig_o]
								invoke _nfa_append
								routs := r0
								goto .finish
							end
						end

						// General case: {m}, {m,}, {m,n}
						// Emit m mandatory copies (cloning first m-1 times so original stays pristine,
						// then using clones for everything else; original used as the very last copy!)
						t0 = 0
						mem64[stack + frame.idx] = t0
						.mand_loop:
						t0 = mem64[stack + frame.idx]
						t1 = mem64[stack + frame.min_r]
						if t0 >=u t1 then
							goto .after_mand
						end
						// Clone from pristine original
						a0 := re
						a1 = mem64[stack + frame.orig_s]
						a2 = mem64[stack + frame.orig_o]
						a3 = mem64[stack + frame.orig_lh]
						invoke _nfa_clone
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							goto .oom
						end
						mem64[stack + frame.cs] = r0
						mem64[stack + frame.co] = r1
						// Prepend CLEAR_CAPS on iterations > 0 if cap_aux ~= 0
						t0 = mem64[stack + frame.idx]
						if t0 >u 0 then
							t1 = mem64[stack + frame.cap_aux]
							if t1 ~= 0 then
								a0 := re
								a1 = rt.NfaOp.CLEAR_CAPS
								a2 := t1
								a3 = mem64[stack + frame.cs]
								invoke _nfa_emit
								movi @t0, rt.NFA_NONE
								if r0 == t0 then
									goto .oom
								end
								mem64[stack + frame.cs] = r0
							end
						end
						movi @t0, rt.NFA_NONE
						if rstart == t0 then
							rstart = mem64[stack + frame.cs]
							routs  = mem64[stack + frame.co]
						else
							a0 := re
							a1 := routs
							a2 = mem64[stack + frame.cs]
							invoke _nfa_patch
							routs = mem64[stack + frame.co]
						end
						t0 = mem64[stack + frame.idx]
						t0 += 1
						mem64[stack + frame.idx] = t0
						goto .mand_loop

						.after_mand:
						t1 = mem64[stack + frame.max_r]
						movi @t0, rt.NFA_NONE
						if t1 == t0 then
							// Unbounded {m,} (with m >= 2): append '*' using the pristine original!
							a1 = mem64[stack + frame.orig_s]
							t0 = mem64[stack + frame.cap_aux]
							if t0 ~= 0 then
								a0 := re
								a1 = rt.NfaOp.CLEAR_CAPS
								a2 := t0
								a3 = mem64[stack + frame.orig_s]
								invoke _nfa_emit
								movi @t0, rt.NFA_NONE
								if r0 == t0 then
									goto .oom
								end
								a1 := r0
							end
							t0 = mem64[stack + frame.lazy]
							if t0 == 0 then
								a0 := re
								movi @a2, rt.NFA_NONE
								invoke _nfa_emit_split
								movi @t0, rt.NFA_NONE
								if r0 == t0 then
									goto .oom
								end
								mem64[stack + frame.cs] = r0
								t1 := r0
								t1 <<= 1
								t1 |= 1
								mem64[stack + frame.co] = t1
							else
								a2 := a1
								a0 := re
								movi @a1, rt.NFA_NONE
								invoke _nfa_emit_split
								movi @t0, rt.NFA_NONE
								if r0 == t0 then
									goto .oom
								end
								mem64[stack + frame.cs] = r0
								t1 := r0
								t1 <<= 1
								mem64[stack + frame.co] = t1
							end
							a0 := re
							a1 = mem64[stack + frame.orig_o]
							a2 = mem64[stack + frame.cs]
							invoke _nfa_patch
							a0 := re
							a1 := routs
							a2 = mem64[stack + frame.cs]
							invoke _nfa_patch
							routs = mem64[stack + frame.co]
							goto .finish
						end

						// Bounded {m,n}: emit (n - m) optional copies
						t0 = mem64[stack + frame.min_r]
						mem64[stack + frame.idx] = t0
						.opt_loop:
						t0 = mem64[stack + frame.idx]
						t1 = mem64[stack + frame.max_r]
						if t0 >=u t1 then
							goto .finish
						end
						a0 := re
						a1 = mem64[stack + frame.orig_s]
						a2 = mem64[stack + frame.orig_o]
						a3 = mem64[stack + frame.orig_lh]
						invoke _nfa_clone
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							goto .oom
						end
						mem64[stack + frame.cs] = r0
						mem64[stack + frame.co] = r1
						t1 = mem64[stack + frame.cap_aux]
						if t1 ~= 0 then
							a0 := re
							a1 = rt.NfaOp.CLEAR_CAPS
							a2 := t1
							a3 = mem64[stack + frame.cs]
							invoke _nfa_emit
							movi @t0, rt.NFA_NONE
							if r0 == t0 then
								goto .oom
							end
							mem64[stack + frame.cs] = r0
						end
						t0 = mem64[stack + frame.lazy]
						if t0 == 0 then
							a0 := re
							a1 = mem64[stack + frame.cs]
							movi @a2, rt.NFA_NONE
							invoke _nfa_emit_split
							movi @t0, rt.NFA_NONE
							if r0 == t0 then
								goto .oom
							end
							mem64[stack + frame.cs] = r0
							a2 := r0
							a2 <<= 1
							a2 |= 1
						else
							a0 := re
							movi @a1, rt.NFA_NONE
							a2 = mem64[stack + frame.cs]
							invoke _nfa_emit_split
							movi @t0, rt.NFA_NONE
							if r0 == t0 then
								goto .oom
							end
							mem64[stack + frame.cs] = r0
							a2 := r0
							a2 <<= 1
						end
						a0 := re
						a1 = mem64[stack + frame.co]
						invoke _nfa_append
						mem64[stack + frame.co] = r0
						movi @t0, rt.NFA_NONE
						if rstart == t0 then
							rstart = mem64[stack + frame.cs]
							routs  = mem64[stack + frame.co]
						else
							a0 := re
							a1 := routs
							a2 = mem64[stack + frame.cs]
							invoke _nfa_patch
							routs = mem64[stack + frame.co]
						end
						t0 = mem64[stack + frame.idx]
						t0 += 1
						mem64[stack + frame.idx] = t0
						goto .opt_loop

						.finish:
						mem32[f + _ParseFrame.atom_start] = rstart:32
						mem32[f + _ParseFrame.atom_outs] = routs:32
						t0 = 2
						mem32[f + _ParseFrame.atom_has] = t0:32
						r0 = 1
						goto .done
						.oom:
						t0 = rt.RE_ERR_OOM
						mem32[ps + _ParseState.err] = t0:32
						r0 = 0
						.done:
					end
					ret
				end

			// ---- Main Non-Recursive Single-Pass Parser ----

			// _parse_pattern(ps) -> (start, outs); ps.err set on error
			align 4
			_parse_pattern:
				do
					let ps @ abi.s0, re @ abi.s1, cc @ abi.s2, rstart @ abi.s3, routs @ abi.s4
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
					frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(bs: u8[32], alo: u64, cap_lo: u64, qmin: u64, qmax: u64, qlazy: u64, tmp_pos: u64, flg_add: u64, flg_sub: u64, flg_neg: u64), align 16
						ps := a0
						re = mem64[ps + _ParseState.re]
						// Push root frame (non-capturing)
						a0 := ps
						a1 = 0
						a2:32 = mem32[ps + _ParseState.flags]
						invoke _stk_push
						if r0 == 0 then
							goto .fail
						end

						.ploop:
						a0 = mem64[ps + _ParseState.pos]
						a1 = mem64[ps + _ParseState.pat_len]
						if a0 >=u a1 then
							goto .eof
						end
						a2 = mem64[ps + _ParseState.pat]
						cc = mem8[a2 + a0]

						// Alternation '|'
						if cc == '|' then
							a0 += 1
							mem64[ps + _ParseState.pos] = a0
							a0 := ps
							invoke _frame_flush_branch
							if r0 == 0 then
								goto .fail
							end
							goto .ploop
						end

						// Close group ')'
						if cc == ')' then
							a0 += 1
							mem64[ps + _ParseState.pos] = a0
							t0:32 = mem32[ps + _ParseState.stk_len]
							if t0 <=u 1 then
								t0 = rt.RE_ERR_SYNTAX
								mem32[ps + _ParseState.err] = t0:32
								goto .fail
							end
							t0 -= 1
							t0 <<= 6
							a2 = mem64[ps + _ParseState.stk_ptr]
							a2 += t0
							t1:32 = mem32[a2 + _ParseFrame.has_alt]
							if t1 ~= 0 then
								a0 := ps
								invoke _frame_flush_branch
								if r0 == 0 then
									goto .fail
								end
								t0:32 = mem32[ps + _ParseState.stk_len]
								t0 -= 1
								t0 <<= 6
								a2 = mem64[ps + _ParseState.stk_ptr]
								a2 += t0
								rstart:32 = mem32[a2 + _ParseFrame.alt_start]
								routs:32 = mem32[a2 + _ParseFrame.alt_outs]
							else
								a0 := ps
								invoke _frame_flush_atom
								t0:32 = mem32[ps + _ParseState.stk_len]
								t0 -= 1
								t0 <<= 6
								a2 = mem64[ps + _ParseState.stk_ptr]
								a2 += t0
								rstart:32 = mem32[a2 + _ParseFrame.seq_start]
								routs:32 = mem32[a2 + _ParseFrame.seq_outs]
							end
							// Save group metadata before popping
							t0:32 = mem32[a2 + _ParseFrame.grp_lo]
							mem64[stack + frame.alo] = t0
							t0:32 = mem32[a2 + _ParseFrame.grp_cap_lo]
							mem64[stack + frame.cap_lo] = t0
							t0:32 = mem32[a2 + _ParseFrame.saved_flags]
							mem32[ps + _ParseState.flags] = t0:32
							cc:32 = mem32[a2 + _ParseFrame.grp_cap_idx]
							// Pop frame
							t0:32 = mem32[ps + _ParseState.stk_len]
							t0 -= 1
							mem32[ps + _ParseState.stk_len] = t0:32
							// Wrap in CAP_START / CAP_END if capturing group
							if cc ~= 0 then
								a0 := re
								a1 = rt.NfaOp.CAP_END
								a2 := cc
								a2 <<= 1
								a2 += 1
								movi @a3, rt.NFA_NONE
								invoke _nfa_emit
								movi @t0, rt.NFA_NONE
								if r0 == t0 then
									goto .oom
								end
								mem64[stack + frame.qmin] = r0
								movi @t0, rt.NFA_NONE
								if rstart == t0 then
									a3 := r0
								else
									a2 := r0
									a0 := re
									a1 := routs
									invoke _nfa_patch
									a3 := rstart
								end
								a0 := re
								a1 = rt.NfaOp.CAP_START
								a2 := cc
								a2 <<= 1
								invoke _nfa_emit
								movi @t0, rt.NFA_NONE
								if r0 == t0 then
									goto .oom
								end
								rstart := r0
								routs = mem64[stack + frame.qmin]
								routs <<= 1
							end
							goto .set_atom
						end

						// Open group '('
						if cc == '(' then
							a0 += 1
							mem64[ps + _ParseState.pos] = a0
							a0 := ps
							invoke _frame_flush_atom
							a0 = mem64[ps + _ParseState.pos]
							a1 = mem64[ps + _ParseState.pat_len]
							if a0 <u a1 then
								a2 = mem64[ps + _ParseState.pat]
								t0 = mem8[a2 + a0]
								if t0 == '?' then
									a0 += 1
									mem64[ps + _ParseState.pos] = a0
									if a0 >=u a1 then
										goto .syn
									end
									t0 = mem8[a2 + a0]
									if t0 == ':' then
										a0 += 1
										mem64[ps + _ParseState.pos] = a0
										a0 := ps
										a1 = 0
										a2:32 = mem32[ps + _ParseState.flags]
										invoke _stk_push
										if r0 == 0 then
											goto .fail
										end
										goto .ploop
									end
									if t0 == '<' then
										a0 += 1
										goto .named_grp
									end
									if t0 == 'P' then
										a0 += 1
										if a0 >=u a1 then
											goto .syn
										end
										t1 = mem8[a2 + a0]
										if t1 ~= '<' then
											goto .syn
										end
										a0 += 1
										.named_grp:
										// Skip name until '>'
										t1 = 0
										while a0 <u a1 do
											cc = mem8[a2 + a0]
											if cc == '>' then
												if t1 == 0 then
													goto .syn
												end
												a0 += 1
												mem64[ps + _ParseState.pos] = a0
												goto .open_cap
											end
											a0 += 1
											t1 += 1
										end
										goto .syn
									end
									// Inline flags (?ims-ims) or (?ims-ims:...)
									t1 = 0
									mem64[stack + frame.flg_add] = t1
									mem64[stack + frame.flg_sub] = t1
									mem64[stack + frame.flg_neg] = t1
									.floop:
									if a0 >=u a1 then
										goto .syn
									end
									t0 = mem8[a2 + a0]
									if t0 == ')' then
										a0 += 1
										mem64[ps + _ParseState.pos] = a0
										t0:32 = mem32[ps + _ParseState.flags]
										t1 = mem64[stack + frame.flg_add]
										t0 |= t1
										t1 = mem64[stack + frame.flg_sub]
										movi @a3, -1
										t1 ^= a3
										t0 &= t1
										mem32[ps + _ParseState.flags] = t0:32
										goto .ploop
									end
									if t0 == ':' then
										a0 += 1
										mem64[ps + _ParseState.pos] = a0
										a2:32 = mem32[ps + _ParseState.flags]
										t0 := a2
										t1 = mem64[stack + frame.flg_add]
										t0 |= t1
										t1 = mem64[stack + frame.flg_sub]
										movi @a3, -1
										t1 ^= a3
										t0 &= t1
										mem32[ps + _ParseState.flags] = t0:32
										a0 := ps
										a1 = 0
										invoke _stk_push
										if r0 == 0 then
											goto .fail
										end
										goto .ploop
									end
									if t0 == '-' then
										t1 = 1
										mem64[stack + frame.flg_neg] = t1
										a0 += 1
										goto .floop
									end
									if t0 == 'i' then
										t0 = rt.RE_FLAG_I
									elseif t0 == 'm' then
										t0 = rt.RE_FLAG_M
									elseif t0 == 's' then
										t0 = rt.RE_FLAG_S
									else
										goto .syn
									end
									t1 = mem64[stack + frame.flg_neg]
									if t1 == 0 then
										t1 = mem64[stack + frame.flg_add]
										t1 |= t0
										mem64[stack + frame.flg_add] = t1
									else
										t1 = mem64[stack + frame.flg_sub]
										t1 |= t0
										mem64[stack + frame.flg_sub] = t1
									end
									a0 += 1
									goto .floop
								end
							end
							.open_cap:
							a1:32 = mem32[re + rt.RegexObj.num_caps]
							a0 := ps
							a2:32 = mem32[ps + _ParseState.flags]
							invoke _stk_push
							if r0 == 0 then
								goto .fail
							end
							t0:32 = mem32[re + rt.RegexObj.num_caps]
							t0 += 1
							mem32[re + rt.RegexObj.num_caps] = t0:32
							goto .ploop
						end

						// Quantifiers '*', '+', '?'
						if cc == '*' then
							a0 += 1
							mem64[ps + _ParseState.pos] = a0
							t0 = 0
							movi @t1, rt.NFA_NONE
							goto .do_quant
						end
						if cc == '+' then
							a0 += 1
							mem64[ps + _ParseState.pos] = a0
							t0 = 1
							movi @t1, rt.NFA_NONE
							goto .do_quant
						end
						if cc == '?' then
							a0 += 1
							mem64[ps + _ParseState.pos] = a0
							t0 = 0
							t1 = 1
							goto .do_quant
						end

						// Quantifier '{m}', '{m,}', '{m,n}' (only if followed by digit)
						if cc == '{' then
							t0 := a0
							t0 += 1
							if t0 <u a1 then
								t1 = mem8[a2 + t0]
								if t1 >=u '0' then
									if t1 <=u '9' then
										mem64[stack + frame.tmp_pos] = a0
										a0 += 1
										// Parse min
										t0 = 0
										while a0 <u a1 do
											t1 = mem8[a2 + a0]
											if t1 <u '0' then
												goto .q_after_min
											end
											if t1 >u '9' then
												goto .q_after_min
											end
											a3 := t0
											t0 <<= 3
											a3 <<= 1
											t0 += a3
											t1 -= '0'
											t0 += t1
											a0 += 1
										end
										.q_after_min:
										mem64[stack + frame.qmin] = t0
										if a0 >=u a1 then
											goto .syn
										end
										t1 = mem8[a2 + a0]
										if t1 == '}' then
											a0 += 1
											mem64[ps + _ParseState.pos] = a0
											t1 := t0
											goto .do_quant
										end
										if t1 ~= ',' then
											goto .syn
										end
										a0 += 1
										if a0 >=u a1 then
											goto .syn
										end
										t1 = mem8[a2 + a0]
										if t1 == '}' then
											a0 += 1
											mem64[ps + _ParseState.pos] = a0
											t0 = mem64[stack + frame.qmin]
											movi @t1, rt.NFA_NONE
											goto .do_quant
										end
										// Parse max
										t0 = 0
										t1 = 0
										while a0 <u a1 do
											cc = mem8[a2 + a0]
											if cc <u '0' then
												goto .q_after_max
											end
											if cc >u '9' then
												goto .q_after_max
											end
											a3 := t0
											t0 <<= 3
											a3 <<= 1
											t0 += a3
											cc -= '0'
											t0 += cc
											t1 += 1
											a0 += 1
										end
										.q_after_max:
										if t1 == 0 then
											goto .syn
										end
										if a0 >=u a1 then
											goto .syn
										end
										cc = mem8[a2 + a0]
										if cc ~= '}' then
											goto .syn
										end
										a0 += 1
										mem64[ps + _ParseState.pos] = a0
										t1 := t0
										t0 = mem64[stack + frame.qmin]
										if t0 >u t1 then
											goto .syn
										end
										goto .do_quant
									end
								end
							end
						end

						// All remaining tokens produce a new atom: flush previous atom first!
						a0 := ps
						invoke _frame_flush_atom
						t0:32 = mem32[re + rt.RegexObj.nfa_len]
						mem64[stack + frame.alo] = t0
						t0:32 = mem32[re + rt.RegexObj.num_caps]
						mem64[stack + frame.cap_lo] = t0

						a0 = mem64[ps + _ParseState.pos]
						a1 = mem64[ps + _ParseState.pat_len]
						a2 = mem64[ps + _ParseState.pat]
						cc = mem8[a2 + a0]

						// Anchors '^', '$'
						if cc == '^' then
							a0 += 1
							mem64[ps + _ParseState.pos] = a0
							t0:32 = mem32[ps + _ParseState.flags]
							t0 &= rt.RE_FLAG_M
							if t0 ~= 0 then
								t1:32 = mem32[re + rt.RegexObj.has_look]
								t1 |= 2
								mem32[re + rt.RegexObj.has_look] = t1:32
								a2 = rt.LookKind.BOL_M
							else
								a2 = rt.LookKind.SOI
							end
							a0 := re
							a1 = rt.NfaOp.LOOK
							movi @a3, rt.NFA_NONE
							invoke _nfa_emit
							movi @t0, rt.NFA_NONE
							if r0 == t0 then
								goto .oom
							end
							rstart := r0
							routs  := r0
							routs <<= 1
							goto .set_atom
						end

						if cc == '$' then
							a0 += 1
							mem64[ps + _ParseState.pos] = a0
							t0:32 = mem32[ps + _ParseState.flags]
							t0 &= rt.RE_FLAG_M
							if t0 ~= 0 then
								t1:32 = mem32[re + rt.RegexObj.has_look]
								t1 |= 2
								mem32[re + rt.RegexObj.has_look] = t1:32
								a2 = rt.LookKind.EOL_M
							else
								a2 = rt.LookKind.EOI
							end
							a0 := re
							a1 = rt.NfaOp.LOOK
							movi @a3, rt.NFA_NONE
							invoke _nfa_emit
							movi @t0, rt.NFA_NONE
							if r0 == t0 then
								goto .oom
							end
							rstart := r0
							routs  := r0
							routs <<= 1
							goto .set_atom
						end

						// Character class '['
						if cc == '[' then
							a0 += 1
							mem64[ps + _ParseState.pos] = a0
							a0 := ps
							invoke _parse_class
							t0:32 = mem32[ps + _ParseState.err]
							if t0 ~= 0 then
								goto .fail
							end
							rstart := r0
							routs  := r1
							goto .set_atom
						end

						// Dot '.'
						if cc == '.' then
							a0 += 1
							mem64[ps + _ParseState.pos] = a0
							t0 = -1
							mem64[stack + frame.bs] = t0
							mem64[stack + frame.bs + 8] = t0
							t1:32 = mem32[ps + _ParseState.flags]
							a0 := t1
							a0 &= rt.RE_FLAG_S
							if a0 == 0 then
								// Exclude '\n' (bit 10) and '\r' (bit 13): ~(1<<10 | 1<<13) = ~0x2400
								movi @a0, 0x2400
								t0 ^= a0
								mem64[stack + frame.bs] = t0
							end
							a0 := t1
							a0 &= rt.RE_FLAG_LATIN1
							if a0 ~= 0 then
								t0 = -1
								mem64[stack + frame.bs + 16] = t0
								mem64[stack + frame.bs + 24] = t0
							else
								t0 = 0
								mem64[stack + frame.bs + 16] = t0
								mem64[stack + frame.bs + 24] = t0
							end
							a0 := re
							addr_stack @a1, frame.bs
							invoke _bitset_add
							movi @t0, rt.NFA_NONE
							if r0 == t0 then
								goto .oom
							end
							a2 := r0
							a0 := re
							a1 = rt.NfaOp.BITSET
							movi @a3, rt.NFA_NONE
							invoke _nfa_emit
							movi @t0, rt.NFA_NONE
							if r0 == t0 then
								goto .oom
							end
							rstart := r0
							routs  := r0
							routs <<= 1
							t1:32 = mem32[ps + _ParseState.flags]
							t1 &= rt.RE_FLAG_LATIN1
							if t1 == 0 then
								a0 := re
								invoke _emit_utf8_any_mb
								movi @t0, rt.NFA_NONE
								if r0 == t0 then
									goto .oom
								end
								mem64[stack + frame.qmin] = r1
								a2 := r0
								a0 := re
								a1 := rstart
								invoke _nfa_emit_split
								movi @t0, rt.NFA_NONE
								if r0 == t0 then
									goto .oom
								end
								rstart := r0
								a0 := re
								a1 := routs
								a2 = mem64[stack + frame.qmin]
								invoke _nfa_append
								routs := r0
							end
							goto .set_atom
						end

						// Escape '\'
						if cc == '\\' then
							a0 += 1
							if a0 >=u a1 then
								goto .syn
							end
							cc = mem8[a2 + a0]
							a0 += 1
							mem64[ps + _ParseState.pos] = a0
							if cc == 'b' then
								t1:32 = mem32[re + rt.RegexObj.has_look]
								t1 |= 1
								mem32[re + rt.RegexObj.has_look] = t1:32
								a0 := re
								a1 = rt.NfaOp.LOOK
								a2 = rt.LookKind.WB
								movi @a3, rt.NFA_NONE
								invoke _nfa_emit
								movi @t0, rt.NFA_NONE
								if r0 == t0 then
									goto .oom
								end
								rstart := r0
								routs  := r0
								routs <<= 1
								goto .set_atom
							end
							if cc == 'B' then
								t1:32 = mem32[re + rt.RegexObj.has_look]
								t1 |= 1
								mem32[re + rt.RegexObj.has_look] = t1:32
								a0 := re
								a1 = rt.NfaOp.LOOK
								a2 = rt.LookKind.NWB
								movi @a3, rt.NFA_NONE
								invoke _nfa_emit
								movi @t0, rt.NFA_NONE
								if r0 == t0 then
									goto .oom
								end
								rstart := r0
								routs  := r0
								routs <<= 1
								goto .set_atom
							end
							if cc == 'd' then
								goto .esc_sh_pos
							elseif cc == 'w' then
								goto .esc_sh_pos
							elseif cc == 's' then
								goto .esc_sh_pos
							elseif cc == 'D' then
								goto .esc_sh_neg
							elseif cc == 'W' then
								goto .esc_sh_neg
							elseif cc == 'S' then
								goto .esc_sh_neg
							elseif cc == 't' then
								cc = 9
								goto .emit_lit
							elseif cc == 'n' then
								cc = 10
								goto .emit_lit
							elseif cc == 'r' then
								cc = 13
								goto .emit_lit
							elseif cc == 'f' then
								cc = 12
								goto .emit_lit
							elseif cc == 'v' then
								cc = 11
								goto .emit_lit
							elseif cc == '0' then
								cc = 0
								goto .emit_lit
							elseif cc == 'x' then
								a0 := ps
								a1 = 2
								invoke _parse_hex
								if r1 == 0 then
									goto .syn
								end
								cc := r0
								goto .emit_lit
							elseif cc == 'u' then
								a0 = mem64[ps + _ParseState.pos]
								a1 = mem64[ps + _ParseState.pat_len]
								if a0 <u a1 then
									a2 = mem64[ps + _ParseState.pat]
									t1 = mem8[a2 + a0]
									if t1 == '{' then
										a0 := ps
										a1 = 0
										invoke _parse_hex
										if r1 == 0 then
											goto .syn
										end
										cc := r0
										goto .emit_lit
									end
								end
								a0 := ps
								a1 = 4
								invoke _parse_hex
								if r1 == 0 then
									goto .syn
								end
								cc := r0
								goto .emit_lit
							end
							goto .emit_lit

							.esc_sh_neg:
							t0 = 1
							mem64[stack + frame.qmax] = t0
							goto .esc_sh_do
							.esc_sh_pos:
							t0 = 0
							mem64[stack + frame.qmax] = t0
							.esc_sh_do:
							t0 = 0
							mem64[stack + frame.bs] = t0
							mem64[stack + frame.bs + 8] = t0
							mem64[stack + frame.bs + 16] = t0
							mem64[stack + frame.bs + 24] = t0
							addr_stack @a0, frame.bs
							a1 := cc
							a2:32 = mem32[ps + _ParseState.flags]
							invoke _bs_add_shorthand
							a0 := re
							addr_stack @a1, frame.bs
							invoke _bitset_add
							movi @t0, rt.NFA_NONE
							if r0 == t0 then
								goto .oom
							end
							a2 := r0
							a0 := re
							a1 = rt.NfaOp.BITSET
							movi @a3, rt.NFA_NONE
							invoke _nfa_emit
							movi @t0, rt.NFA_NONE
							if r0 == t0 then
								goto .oom
							end
							rstart := r0
							routs  := r0
							routs <<= 1
							t0 = mem64[stack + frame.qmax]
							if t0 ~= 0 then
								t1:32 = mem32[ps + _ParseState.flags]
								t1 &= 48 // RE_FLAG_LATIN1 | RE_FLAG_NO_UNICODE
								if t1 == 0 then
									a0 := re
									invoke _emit_utf8_any_mb
									movi @t0, rt.NFA_NONE
									if r0 == t0 then
										goto .oom
									end
									mem64[stack + frame.qmin] = r1
									a2 := r0
									a0 := re
									a1 := rstart
									invoke _nfa_emit_split
									movi @t0, rt.NFA_NONE
									if r0 == t0 then
										goto .oom
									end
									rstart := r0
									a0 := re
									a1 := routs
									a2 = mem64[stack + frame.qmin]
									invoke _nfa_append
									routs := r0
								end
							end
							goto .set_atom
						end

						// Plain literal codepoint
						a0 := ps
						invoke _parse_utf8_at
						cc := r0

						.emit_lit:
						// Check case-insensitive folding
						t0:32 = mem32[ps + _ParseState.flags]
						t1 := t0
						t1 &= rt.RE_FLAG_I
						if t1 ~= 0 then
							// ASCII 'A'..'Z' or 'a'..'z'
							if cc >=u 'A' then
								if cc <=u 'Z' then
									t1 := cc
									t1 += 32
									goto .emit_ci_pair
								end
							end
							if cc >=u 'a' then
								if cc <=u 'z' then
									t1 := cc
									t1 -= 32
									goto .emit_ci_pair
								end
							end
							// Latin-1 case fold
							t0 &= rt.RE_FLAG_LATIN1
							if t0 ~= 0 then
								if cc >=u 0xC0 then
									if cc <=u 0xDE then
										if cc ~= 0xD7 then
											t1 := cc
											t1 += 32
											goto .emit_ci_pair
										end
									end
								end
								if cc >=u 0xE0 then
									if cc <=u 0xFE then
										if cc ~= 0xF7 then
											t1 := cc
											t1 -= 32
											goto .emit_ci_pair
										end
									end
								end
							end
						end
						t0:32 = mem32[ps + _ParseState.flags]
						t0 &= rt.RE_FLAG_LATIN1
						if t0 ~= 0 then
							if cc >u 0xFF then
								// Codepoint > 0xFF cannot match any Latin-1 byte: emit impossible BYTE(lo=1, hi=0)
								a2 = 1
							else
								a2 := cc
								t0 := cc
								t0 <<= 8
								a2 |= t0
							end
							a0 := re
							a1 = rt.NfaOp.BYTE
							movi @a3, rt.NFA_NONE
							invoke _nfa_emit
							movi @t0, rt.NFA_NONE
							if r0 == t0 then
								goto .oom
							end
							rstart := r0
							routs  := r0
							routs <<= 1
						else
							a0 := re
							a1 := cc
							invoke _emit_utf8_cp
							movi @t0, rt.NFA_NONE
							if r0 == t0 then
								goto .oom
							end
							rstart := r0
							routs  := r1
						end
						goto .set_atom

						.emit_ci_pair:
						// Emit SPLIT(BYTE(ch), BYTE(t1))
						mem64[stack + frame.qmin] = t1
						a2 := cc
						t0 := cc
						t0 <<= 8
						a2 |= t0
						a0 := re
						a1 = rt.NfaOp.BYTE
						movi @a3, rt.NFA_NONE
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							goto .oom
						end
						rstart := r0
						a2 = mem64[stack + frame.qmin]
						t0 := a2
						t0 <<= 8
						a2 |= t0
						a0 := re
						a1 = rt.NfaOp.BYTE
						movi @a3, rt.NFA_NONE
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							goto .oom
						end
						mem64[stack + frame.qmax] = r0
						a2 := r0
						a0 := re
						a1 := rstart
						invoke _nfa_emit_split
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							goto .oom
						end
						a1 := rstart
						a1 <<= 1
						rstart := r0
						a0 := re
						a2 = mem64[stack + frame.qmax]
						a2 <<= 1
						invoke _nfa_append
						routs := r0

						.set_atom:
						t0:32 = mem32[ps + _ParseState.stk_len]
						t0 -= 1
						t0 <<= 6
						a2 = mem64[ps + _ParseState.stk_ptr]
						a2 += t0
						mem32[a2 + _ParseFrame.atom_start] = rstart:32
						mem32[a2 + _ParseFrame.atom_outs] = routs:32
						t0 = 1
						mem32[a2 + _ParseFrame.atom_has] = t0:32
						t0 = mem64[stack + frame.alo]
						mem32[a2 + _ParseFrame.atom_lo] = t0:32
						t0:32 = mem32[re + rt.RegexObj.nfa_len]
						mem32[a2 + _ParseFrame.atom_hi] = t0:32
						t0 = mem64[stack + frame.cap_lo]
						mem32[a2 + _ParseFrame.atom_cap_lo] = t0:32
						t0:32 = mem32[re + rt.RegexObj.num_caps]
						mem32[a2 + _ParseFrame.atom_cap_hi] = t0:32
						goto .ploop

						.do_quant:
						// t0 = min_rep, t1 = max_rep; check optional lazy '?'
						mem64[stack + frame.qmin] = t0
						mem64[stack + frame.qmax] = t1
						a0 = mem64[ps + _ParseState.pos]
						a1 = mem64[ps + _ParseState.pat_len]
						a3 = 0
						if a0 <u a1 then
							a2 = mem64[ps + _ParseState.pat]
							cc = mem8[a2 + a0]
							if cc == '?' then
								a0 += 1
								mem64[ps + _ParseState.pos] = a0
								a3 = 1
							end
						end
						a0 := ps
						a1 = mem64[stack + frame.qmin]
						a2 = mem64[stack + frame.qmax]
						invoke _apply_quant
						if r0 == 0 then
							goto .fail
						end
						goto .ploop

						.eof:
						t0:32 = mem32[ps + _ParseState.stk_len]
						if t0 ~= 1 then
							goto .syn
						end
						a2 = mem64[ps + _ParseState.stk_ptr]
						t1:32 = mem32[a2 + _ParseFrame.has_alt]
						if t1 ~= 0 then
							a0 := ps
							invoke _frame_flush_branch
							if r0 == 0 then
								goto .fail
							end
							a2 = mem64[ps + _ParseState.stk_ptr]
							r0:32 = mem32[a2 + _ParseFrame.alt_start]
							r1:32 = mem32[a2 + _ParseFrame.alt_outs]
						else
							a0 := ps
							invoke _frame_flush_atom
							a2 = mem64[ps + _ParseState.stk_ptr]
							r0:32 = mem32[a2 + _ParseFrame.seq_start]
							r1:32 = mem32[a2 + _ParseFrame.seq_outs]
						end
						goto .done

						.syn:
						t0 = rt.RE_ERR_SYNTAX
						mem32[ps + _ParseState.err] = t0:32
						goto .fail
						.oom:
						t0 = rt.RE_ERR_OOM
						mem32[ps + _ParseState.err] = t0:32
						.fail:
						movi @r0, rt.NFA_NONE
						r1 = 0
						.done:
					end
					ret
				end

			// ---- Reverse NFA Builder ----

			// _build_rev_nfa(re) -> 1 ok, 0 OOM
			// Reverses anchored forward NFA states [0 .. re.nfa_len - 1]
			align 4
			_build_rev_nfa:
				do
					let re @ abi.s0, n @ abi.s1, tmp @ abi.s2, rev @ abi.s3, nxt_sp @ abi.s4
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
					frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(in_deg: u64, in_off: u64, in_edges: u64, tmp_sz: u64, rev_n: u64, fwd_s: u64, u: u64, deg: u64, eptr: u64), align 16
						re := a0
						n:32 = mem32[re + rt.RegexObj.nfa_len]
						t0:32 = mem32[re + rt.RegexObj.fwd_start]
						mem64[stack + frame.fwd_s] = t0
						// Single temp buffer: in_deg[n] + in_off[n] + in_edges[2*n] = 4*n u32s = 16*n bytes
						t0 := n
						t0 <<= 4
						mem64[stack + frame.tmp_sz] = t0
						a0 := re
						a1 := t0
						invoke _re_alloc
						tmp := r0
						if tmp == 0 then
							r0 = 0
							goto .done
						end
						mem64[stack + frame.in_deg] = tmp
						t0 := n
						t0 <<= 2
						t1 := tmp
						t1 += t0
						mem64[stack + frame.in_off] = t1
						t1 += t0
						mem64[stack + frame.in_edges] = t1
						// Zero in_deg[0..n)
						a0 := tmp
						a1 := n
						a1 <<= 2
						invoke mem.zero

						// Pass 1: count incoming edges for each forward state
						a3 = mem64[re + rt.RegexObj.nfa_ptr]
						a0 = 0
						while a0 <u n do
							a1 := a0
							a1 <<= 4
							a1 += a3
							t0 = mem8[a1 + rt.NfaState.op]
							if t0 ~= rt.NfaOp.MATCH then
								t1:32 = mem32[a1 + rt.NfaState.out1]
								if t1 <u n then
									t1 <<= 2
									a2:32 = mem32[tmp + t1]
									a2 += 1
									mem32[tmp + t1] = a2:32
								end
								if t0 == rt.NfaOp.SPLIT then
									t1:32 = mem32[a1 + rt.NfaState.out2]
									if t1 <u n then
										t1 <<= 2
										a2:32 = mem32[tmp + t1]
										a2 += 1
										mem32[tmp + t1] = a2:32
									end
								end
							end
							a0 += 1
						end

						// Pass 2: prefix sum in_deg -> in_off, count extra SPLITs needed
						a0 = 0
						a1 = 0 // running edge offset
						nxt_sp = 0 // extra split count
						while a0 <u n do
							t0 := a0
							t0 <<= 2
							a2 = mem64[stack + frame.in_off]
							mem32[a2 + t0] = a1:32
							t1:32 = mem32[tmp + t0]
							a1 += t1
							t0 = mem64[stack + frame.fwd_s]
							if a0 ~= t0 then
								a2 := a0
								a2 <<= 4
								a2 += a3
								t0 = mem8[a2 + rt.NfaState.op]
								if t0 == rt.NfaOp.BYTE then
									if t1 >=u 2 then
										t1 -= 1
										nxt_sp += t1
									end
								elseif t0 == rt.NfaOp.BITSET then
									if t1 >=u 2 then
										t1 -= 1
										nxt_sp += t1
									end
								elseif t0 == rt.NfaOp.LOOK then
									if t1 >=u 2 then
										t1 -= 1
										nxt_sp += t1
									end
								else
									if t1 >=u 3 then
										t1 -= 2
										nxt_sp += t1
									end
								end
							end
							a0 += 1
						end

						t0 := n
						t0 += nxt_sp
						mem64[stack + frame.rev_n] = t0
						a0 := re
						a1 := t0
						a1 <<= 4
						invoke _re_alloc
						rev := r0
						if rev == 0 then
							a0 := re
							a1 := tmp
							a2 = mem64[stack + frame.tmp_sz]
							invoke _re_free
							r0 = 0
							goto .done
						end
						mem64[re + rt.RegexObj.rev_ptr] = rev
						t0 = mem64[stack + frame.rev_n]
						mem32[re + rt.RegexObj.rev_len] = t0:32

						// Zero in_deg again to use as write cursors for in_edges
						a0 := tmp
						a1 := n
						a1 <<= 2
						invoke mem.zero

						// Pass 3: populate in_edges
						a3 = mem64[re + rt.RegexObj.nfa_ptr]
						t0 = 0
						mem64[stack + frame.u] = t0
						.p3loop:
						a0 = mem64[stack + frame.u]
						if a0 >=u n then
							goto .p3done
						end
						a1 := a0
						a1 <<= 4
						a1 += a3
						t0 = mem8[a1 + rt.NfaState.op]
						if t0 == rt.NfaOp.MATCH then
							mem32[re + rt.RegexObj.rev_start] = a0:32
						else
							t1:32 = mem32[a1 + rt.NfaState.out1]
							if t1 <u n then
								t1 <<= 2
								a2 = mem64[stack + frame.in_off]
								a2:32 = mem32[a2 + t1]
								a0:32 = mem32[tmp + t1]
								a2 += a0
								a0 += 1
								mem32[tmp + t1] = a0:32
								a2 <<= 2
								a0 = mem64[stack + frame.in_edges]
								t1 = mem64[stack + frame.u]
								mem32[a0 + a2] = t1:32
							end
							if t0 == rt.NfaOp.SPLIT then
								t1:32 = mem32[a1 + rt.NfaState.out2]
								if t1 <u n then
									t1 <<= 2
									a2 = mem64[stack + frame.in_off]
									a2:32 = mem32[a2 + t1]
									a0:32 = mem32[tmp + t1]
									a2 += a0
									a0 += 1
									mem32[tmp + t1] = a0:32
									a2 <<= 2
									a0 = mem64[stack + frame.in_edges]
									t1 = mem64[stack + frame.u]
									mem32[a0 + a2] = t1:32
								end
							end
						end
						t0 = mem64[stack + frame.u]
						t0 += 1
						mem64[stack + frame.u] = t0
						goto .p3loop
						.p3done:

						// Pass 4: build reverse NFA states
						nxt_sp := n
						a0 = 0
						mem64[stack + frame.u] = a0
						.uloop:
						a0 = mem64[stack + frame.u]
						if a0 >=u n then
							goto .rev_done
						end
						a1 := a0
						a1 <<= 4
						a2 := rev
						a2 += a1 // dst = &rev[u]
						a3 = mem64[re + rt.RegexObj.nfa_ptr]
						a3 += a1 // src = &nfa[u]
						t0 = 0
						mem8[a2 + rt.NfaState.pad0] = t0
						mem16[a2 + rt.NfaState.pad1] = t0
						// Check if u == fwd_start -> becomes rev MATCH
						t0 = mem64[stack + frame.fwd_s]
						if a0 == t0 then
							t0 = rt.NfaOp.MATCH
							mem8[a2 + rt.NfaState.op] = t0
							t0 = 0
							mem32[a2 + rt.NfaState.aux] = t0:32
							movi @t0, rt.NFA_NONE
							mem32[a2 + rt.NfaState.out1] = t0:32
							mem32[a2 + rt.NfaState.out2] = t0:32
							goto .unext
						end
						t1 := a0
						t1 <<= 2
						t0:32 = mem32[tmp + t1]
						mem64[stack + frame.deg] = t0
						a1 = mem64[stack + frame.in_off]
						t1:32 = mem32[a1 + t1]
						t1 <<= 2
						a1 = mem64[stack + frame.in_edges]
						a1 += t1
						mem64[stack + frame.eptr] = a1

						t0 = mem8[a3 + rt.NfaState.op]
						if t0 == rt.NfaOp.BYTE then
							goto .rev_labeled
						elseif t0 == rt.NfaOp.BITSET then
							goto .rev_labeled
						elseif t0 == rt.NfaOp.LOOK then
							goto .rev_labeled
						end
						// Epsilon state (CAP_START, CAP_END, CLEAR_CAPS, SPLIT, forward MATCH)
						t0 = rt.NfaOp.SPLIT
						mem8[a2 + rt.NfaState.op] = t0
						t0 = 0
						mem32[a2 + rt.NfaState.aux] = t0:32
						t1 = mem64[stack + frame.deg]
						if t1 == 0 then
							movi @t0, rt.NFA_NONE
							mem32[a2 + rt.NfaState.out1] = t0:32
							mem32[a2 + rt.NfaState.out2] = t0:32
						elseif t1 == 1 then
							t0:32 = mem32[a1]
							mem32[a2 + rt.NfaState.out1] = t0:32
							mem32[a2 + rt.NfaState.out2] = t0:32
						elseif t1 == 2 then
							t0:32 = mem32[a1]
							mem32[a2 + rt.NfaState.out1] = t0:32
							t0:32 = mem32[a1 + 4]
							mem32[a2 + rt.NfaState.out2] = t0:32
						else
							// deg >= 3: out1 = e[0], out2 = nxt_sp chain for e[1..deg-1]
							t0:32 = mem32[a1]
							mem32[a2 + rt.NfaState.out1] = t0:32
							mem32[a2 + rt.NfaState.out2] = nxt_sp:32
							a0 = 1
							.eps_chain:
							t0 := nxt_sp
							t0 <<= 4
							t0 += rev
							t1 = rt.NfaOp.SPLIT
							mem8[t0 + rt.NfaState.op] = t1
							t1 = 0
							mem8[t0 + rt.NfaState.pad0] = t1
							mem16[t0 + rt.NfaState.pad1] = t1
							mem32[t0 + rt.NfaState.aux] = t1:32
							a2 := a0
							a2 <<= 2
							t1:32 = mem32[a1 + a2]
							mem32[t0 + rt.NfaState.out1] = t1:32
							nxt_sp += 1
							a0 += 1
							a2 = mem64[stack + frame.deg]
							a2 -= 1
							if a0 == a2 then
								a2 <<= 2
								t1:32 = mem32[a1 + a2]
								mem32[t0 + rt.NfaState.out2] = t1:32
								goto .unext
							end
							mem32[t0 + rt.NfaState.out2] = nxt_sp:32
							goto .eps_chain
						end
						goto .unext

						.rev_labeled:
						mem8[a2 + rt.NfaState.op] = t0
						t1:32 = mem32[a3 + rt.NfaState.aux]
						if t0 == rt.NfaOp.LOOK then
							if t1 == rt.LookKind.SOI then
								t1 = rt.LookKind.EOI
							elseif t1 == rt.LookKind.EOI then
								t1 = rt.LookKind.SOI
							elseif t1 == rt.LookKind.BOL_M then
								t1 = rt.LookKind.EOL_M
							elseif t1 == rt.LookKind.EOL_M then
								t1 = rt.LookKind.BOL_M
							end
						end
						mem32[a2 + rt.NfaState.aux] = t1:32
						movi @t0, rt.NFA_NONE
						mem32[a2 + rt.NfaState.out2] = t0:32
						t1 = mem64[stack + frame.deg]
						if t1 == 0 then
							mem32[a2 + rt.NfaState.out1] = t0:32
						elseif t1 == 1 then
							t0:32 = mem32[a1]
							mem32[a2 + rt.NfaState.out1] = t0:32
						else
							mem32[a2 + rt.NfaState.out1] = nxt_sp:32
							a0 = 0
							.lbl_chain:
							t0 := nxt_sp
							t0 <<= 4
							t0 += rev
							t1 = rt.NfaOp.SPLIT
							mem8[t0 + rt.NfaState.op] = t1
							t1 = 0
							mem8[t0 + rt.NfaState.pad0] = t1
							mem16[t0 + rt.NfaState.pad1] = t1
							mem32[t0 + rt.NfaState.aux] = t1:32
							a2 := a0
							a2 <<= 2
							t1:32 = mem32[a1 + a2]
							mem32[t0 + rt.NfaState.out1] = t1:32
							nxt_sp += 1
							a0 += 1
							a2 = mem64[stack + frame.deg]
							a2 -= 1
							if a0 == a2 then
								a2 <<= 2
								t1:32 = mem32[a1 + a2]
								mem32[t0 + rt.NfaState.out2] = t1:32
								goto .unext
							end
							mem32[t0 + rt.NfaState.out2] = nxt_sp:32
							goto .lbl_chain
						end

						.unext:
						a0 = mem64[stack + frame.u]
						a0 += 1
						mem64[stack + frame.u] = a0
						goto .uloop

						.rev_done:
						a0 := re
						a1 := tmp
						a2 = mem64[stack + frame.tmp_sz]
						invoke _re_free
						r0 = 1
						.done:
					end
					ret
				end

			// ---- ByteClasses Computation ----

			align 4
			_compute_byte_classes:
				do
					let re @ abi.s0, n @ abi.s1, idx @ abi.s2, base @ abi.s3, bbase @ abi.s4
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
					let t0 @ abi.t0, t1 @ abi.t1
					frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(bounds: u8[32]), align 16
						re := a0
						t0 = 0
						mem64[stack + frame.bounds] = t0
						mem64[stack + frame.bounds + 8] = t0
						mem64[stack + frame.bounds + 16] = t0
						mem64[stack + frame.bounds + 24] = t0
						n:32 = mem32[re + rt.RegexObj.nfa_len]
						base = mem64[re + rt.RegexObj.nfa_ptr]
						bbase = mem64[re + rt.RegexObj.bitsets_ptr]
						idx = 0
						while idx <u n do
							a0 := idx
							a0 <<= 4
							a0 += base
							t0 = mem8[a0 + rt.NfaState.op]
							if t0 == rt.NfaOp.BYTE then
								a2:32 = mem32[a0 + rt.NfaState.aux]
								a1 := a2
								a1 &= 0xFF
								if a1 >u 0 then
									a1 -= 1
									addr_stack @a0, frame.bounds
									invoke _bs_set_bit
								end
								a0 := idx
								a0 <<= 4
								a0 += base
								a1:32 = mem32[a0 + rt.NfaState.aux]
								a1 >>= 8
								a1 &= 0xFF
								addr_stack @a0, frame.bounds
								invoke _bs_set_bit
							elseif t0 == rt.NfaOp.BITSET then
								a1:32 = mem32[a0 + rt.NfaState.aux]
								a1 <<= 5
								a1 += bbase
								// Boundary bit b is set iff bit(b) ^ bit(b+1) == 1
								// Word 0: w0 ^ ((w0 >> 1) | (w1 << 63))
								a0 = mem64[a1]
								a2 = mem64[a1 + 8]
								t0 := a0
								t0 >>= 1
								t1 := a2
								t1 <<= 63
								t0 |= t1
								t0 ^= a0
								t1 = mem64[stack + frame.bounds]
								t1 |= t0
								mem64[stack + frame.bounds] = t1
								// Word 1
								a0 := a2
								a2 = mem64[a1 + 16]
								t0 := a0
								t0 >>= 1
								t1 := a2
								t1 <<= 63
								t0 |= t1
								t0 ^= a0
								t1 = mem64[stack + frame.bounds + 8]
								t1 |= t0
								mem64[stack + frame.bounds + 8] = t1
								// Word 2
								a0 := a2
								a2 = mem64[a1 + 24]
								t0 := a0
								t0 >>= 1
								t1 := a2
								t1 <<= 63
								t0 |= t1
								t0 ^= a0
								t1 = mem64[stack + frame.bounds + 16]
								t1 |= t0
								mem64[stack + frame.bounds + 16] = t1
								// Word 3
								a0 := a2
								t0 := a0
								t0 >>= 1
								t0 ^= a0
								t1 = mem64[stack + frame.bounds + 24]
								t1 |= t0
								mem64[stack + frame.bounds + 24] = t1
							end
							idx += 1
						end
						// Pre-split for look-assertions
						idx:32 = mem32[re + rt.RegexObj.has_look]
						t0 := idx
						t0 &= 1
						if t0 ~= 0 then
							// Word chars: '0'-'9', 'A'-'Z', '_', 'a'-'z'
							addr_stack @a0, frame.bounds
							a1 = '0'
							a1 -= 1
							invoke _bs_set_bit
							addr_stack @a0, frame.bounds
							a1 = '9'
							invoke _bs_set_bit
							addr_stack @a0, frame.bounds
							a1 = 'A'
							a1 -= 1
							invoke _bs_set_bit
							addr_stack @a0, frame.bounds
							a1 = 'Z'
							invoke _bs_set_bit
							addr_stack @a0, frame.bounds
							a1 = '_'
							a1 -= 1
							invoke _bs_set_bit
							addr_stack @a0, frame.bounds
							a1 = '_'
							invoke _bs_set_bit
							addr_stack @a0, frame.bounds
							a1 = 'a'
							a1 -= 1
							invoke _bs_set_bit
							addr_stack @a0, frame.bounds
							a1 = 'z'
							invoke _bs_set_bit
						end
						t0 := idx
						t0 &= 2
						if t0 ~= 0 then
							// '\n' (10) and '\r' (13)
							addr_stack @a0, frame.bounds
							a1 = 9
							invoke _bs_set_bit
							addr_stack @a0, frame.bounds
							a1 = 10
							invoke _bs_set_bit
							addr_stack @a0, frame.bounds
							a1 = 12
							invoke _bs_set_bit
							addr_stack @a0, frame.bounds
							a1 = 13
							invoke _bs_set_bit
						end
						// Assign class IDs 0..K-1
						idx = 0 // byte b
						a1 = 0  // current class id
						a2 := re
						a2 += rt.RegexObj.byte_class
						while idx <u 256 do
							mem8[a2 + idx] = a1
							if idx <u 255 then
								t0 := idx
								t0 >>= 6
								t0 <<= 3
								addr_stack @a0, frame.bounds
								t0 = mem64[a0 + t0]
								t1 := idx
								t1 &= 63
								a0 = 1
								while t1 >u 0 do
									a0 <<= 1
									t1 -= 1
								end
								t0 &= a0
								if t0 ~= 0 then
									a1 += 1
								end
							end
							idx += 1
						end
						a1 += 1
						mem32[re + rt.RegexObj.num_classes] = a1:32
						// stride = next_pow2(K + 1) (min 2), stride_shift = log2(stride)
						a1 += 1
						t0 = 2
						t1 = 1
						while t0 <u a1 do
							t0 <<= 1
							t1 += 1
						end
						mem32[re + rt.RegexObj.stride] = t0:32
						mem32[re + rt.RegexObj.stride_shift] = t1:32
					end
					ret
				end

			// ---- Literal & Prefilter Extractor ----

			// _extract_prefilter(re, pat, pat_len, flags) -> 1 ok, 0 OOM
			align 4
			_extract_prefilter:
				do
					let re @ abi.s0, pat @ abi.s1, plen @ abi.s2, i @ abi.s3, lit_tot @ abi.s4
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
					frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pipes: u64, cur_len: u64, min_len: u64, max_len: u64, has_meta: u64, cnt: u64, off: u64, max_w: u64, best_w: u64, best_sc: u64), align 16
						re   := a0
						pat  := a1
						plen := a2
						t0 := a3
						t0 &= rt.RE_FLAG_I
						if t0 ~= 0 then
							r0 = 1
							goto .done
						end
						if plen == 0 then
							r0 = 1
							goto .done
						end

						// Pass 1: check for exact literal or exact literal alternation (a|b|c)
						t0 = 0
						mem64[stack + frame.pipes] = t0
						mem64[stack + frame.cur_len] = t0
						mem64[stack + frame.max_len] = t0
						mem64[stack + frame.has_meta] = t0
						movi @t0, 0xFFFFFFFF
						mem64[stack + frame.min_len] = t0
						lit_tot = 0
						i = 0
						while i <u plen do
							t0 = mem8[pat + i]
							if t0 == '|' then
								t1 = mem64[stack + frame.cur_len]
								if t1 == 0 then
									t0 = 1
									mem64[stack + frame.has_meta] = t0
									goto .p1_end
								end
								a0 = mem64[stack + frame.min_len]
								if t1 <u a0 then
									mem64[stack + frame.min_len] = t1
								end
								a0 = mem64[stack + frame.max_len]
								if t1 >u a0 then
									mem64[stack + frame.max_len] = t1
								end
								t1 = mem64[stack + frame.pipes]
								t1 += 1
								mem64[stack + frame.pipes] = t1
								t1 = 0
								mem64[stack + frame.cur_len] = t1
							elseif t0 == '\\' then
								t0 = 1
								mem64[stack + frame.has_meta] = t0
								goto .p1_end
							elseif t0 == '.' then
								t0 = 1
								mem64[stack + frame.has_meta] = t0
								goto .p1_end
							elseif t0 == '*' then
								t0 = 1
								mem64[stack + frame.has_meta] = t0
								goto .p1_end
							elseif t0 == '+' then
								t0 = 1
								mem64[stack + frame.has_meta] = t0
								goto .p1_end
							elseif t0 == '?' then
								t0 = 1
								mem64[stack + frame.has_meta] = t0
								goto .p1_end
							elseif t0 == '(' then
								t0 = 1
								mem64[stack + frame.has_meta] = t0
								goto .p1_end
							elseif t0 == ')' then
								t0 = 1
								mem64[stack + frame.has_meta] = t0
								goto .p1_end
							elseif t0 == '[' then
								t0 = 1
								mem64[stack + frame.has_meta] = t0
								goto .p1_end
							elseif t0 == ']' then
								t0 = 1
								mem64[stack + frame.has_meta] = t0
								goto .p1_end
							elseif t0 == '{' then
								t0 = 1
								mem64[stack + frame.has_meta] = t0
								goto .p1_end
							elseif t0 == '}' then
								t0 = 1
								mem64[stack + frame.has_meta] = t0
								goto .p1_end
							elseif t0 == '^' then
								t0 = 1
								mem64[stack + frame.has_meta] = t0
								goto .p1_end
							elseif t0 == '$' then
								t0 = 1
								mem64[stack + frame.has_meta] = t0
								goto .p1_end
							else
								t1 = mem64[stack + frame.cur_len]
								t1 += 1
								mem64[stack + frame.cur_len] = t1
								lit_tot += 1
							end
							i += 1
						end
						.p1_end:
						t0 = mem64[stack + frame.has_meta]
						if t0 == 0 then
							t1 = mem64[stack + frame.pipes]
							if t1 == 0 then
								// Case 1: Exact single literal
								if plen == 1 then
									t0 = rt.PrefKind.EXACT_BYTE1
									mem32[re + rt.RegexObj.pref_kind] = t0:32
									t0 = mem8[pat]
									mem32[re + rt.RegexObj.pref_byte] = t0:32
									r0 = 1
									goto .done
								end
								a0 := re
								a1 := plen
								invoke _re_alloc
								if r0 == 0 then
									goto .done
								end
								mem64[re + rt.RegexObj.lit_arena] = r0
								mem32[re + rt.RegexObj.lit_arena_len] = plen:32
								mem32[re + rt.RegexObj.lit_arena_cap] = plen:32
								a0 := r0
								a1 := pat
								a2 := plen
								invoke mem.copy
								a0 := re
								a0 += rt.RegexObj.needle
								a1 = mem64[re + rt.RegexObj.lit_arena]
								a2 := plen
								invoke scan.mem_needle_init
								t0 = rt.PrefKind.EXACT_MEM
								mem32[re + rt.RegexObj.pref_kind] = t0:32
								r0 = 1
								goto .done
							end
							// Case 2: Exact literal alternation (2..32 literals, all len >= 1)
							a0 = mem64[stack + frame.cur_len]
							if a0 >u 0 then
								if t1 <=u 31 then
									a1 = mem64[stack + frame.min_len]
									if a0 <u a1 then
										mem64[stack + frame.min_len] = a0
									end
									a1 = mem64[stack + frame.max_len]
									if a0 >u a1 then
										mem64[stack + frame.max_len] = a0
									end
									t1 += 1
									mem64[stack + frame.cnt] = t1
									// Allocate lit_arena and lit_entries
									a0 := re
									a1 := lit_tot
									invoke _re_alloc
									if r0 == 0 then
										goto .done
									end
									mem64[re + rt.RegexObj.lit_arena] = r0
									mem32[re + rt.RegexObj.lit_arena_len] = lit_tot:32
									mem32[re + rt.RegexObj.lit_arena_cap] = lit_tot:32
									a0 := re
									a1 = mem64[stack + frame.cnt]
									a1 <<= 4
									invoke _re_alloc
									if r0 == 0 then
										goto .done
									end
									mem64[re + rt.RegexObj.lit_entries] = r0
									t0 = mem64[stack + frame.cnt]
									mem32[re + rt.RegexObj.lit_count] = t0:32
									// Populate lit_arena and lit_entries
									i = 0
									t0 = 0
									mem64[stack + frame.off] = t0
									mem64[stack + frame.pipes] = t0 // entry index
									.tloop:
									if i >=u plen then
										goto .tdone
									end
									a0 := i
									while i <u plen do
										t0 = mem8[pat + i]
										if t0 == '|' then
											goto .tcopy
										end
										i += 1
									end
									.tcopy:
									a2 := i
									a2 -= a0 // literal len
									mem64[stack + frame.cur_len] = a2
									a1 := pat
									a1 += a0
									a0 = mem64[re + rt.RegexObj.lit_arena]
									t0 = mem64[stack + frame.off]
									a0 += t0
									invoke mem.copy
									// Fill LitEntry[idx]
									t0 = mem64[stack + frame.pipes]
									a0 := t0
									a0 <<= 4
									a1 = mem64[re + rt.RegexObj.lit_entries]
									a0 += a1
									t1 = mem64[stack + frame.off]
									mem32[a0 + rt.LitEntry.off] = t1:32
									a2 = mem64[stack + frame.cur_len]
									mem32[a0 + rt.LitEntry.len] = a2:32
									a1 := t0
									a1 &= 7
									mem32[a0 + rt.LitEntry.bucket] = a1:32
									a3 = 0
									mem32[a0 + rt.LitEntry.pad0] = a3:32
									t0 = mem64[stack + frame.off]
									t1 = mem64[stack + frame.cur_len]
									t0 += t1
									mem64[stack + frame.off] = t0
									t0 = mem64[stack + frame.pipes]
									t0 += 1
									mem64[stack + frame.pipes] = t0
									if i <u plen then
										i += 1 // skip '|'
									end
									goto .tloop
									.tdone:
									// For 2 <= cnt <= 8, min_len >= 2, max_len <= 65535:
									// 1) Check Common Suffix (EXACT_SUFFIX_MEM) FIRST
									// 2) Otherwise Rarity-Windowed 2-Byte Teddy (EXACT_TEDDY with w_off)
									t0 = mem64[stack + frame.cnt]
									t1 = mem64[stack + frame.min_len]
									a0 = mem64[stack + frame.max_len]
									movi @a1, 65535
									if t0 <=u 8 then
										if t1 >=u 2 then
											if a0 <=u a1 then
												// 1) Compute longest common suffix length across all cnt literals (cap 32)
												lit_tot := t1
												if lit_tot >u 32 then
													lit_tot = 32
												end
												a0 = mem64[re + rt.RegexObj.lit_entries]
												a1:32 = mem32[a0 + rt.LitEntry.off]
												a2:32 = mem32[a0 + rt.LitEntry.len]
												a3 = mem64[re + rt.RegexObj.lit_arena]
												a1 += a3
												a1 += a2
												mem64[stack + frame.off] = a1 // lit0_end
												i = 0
												.suf_loop:
												if i >=u lit_tot then
													goto .suf_done
												end
												a0 = mem64[stack + frame.off]
												a0 -= i
												a0 -= 1
												t0 = mem8[a0]
												a1 = 1
												a2 = mem64[stack + frame.cnt]
												while a1 <u a2 do
													a3 := a1
													a3 <<= 4
													t1 = mem64[re + rt.RegexObj.lit_entries]
													a3 += t1
													t1:32 = mem32[a3 + rt.LitEntry.off]
													a0:32 = mem32[a3 + rt.LitEntry.len]
													t1 += a0
													a0 = mem64[re + rt.RegexObj.lit_arena]
													t1 += a0
													t1 -= i
													t1 -= 1
													t1 = mem8[t1]
													if t1 ~= t0 then
														goto .suf_done
													end
													a1 += 1
												end
												i += 1
												goto .suf_loop
												.suf_done:
												// Qualifies if (max_len - min_len) <= 16 AND (suf_len >= 3 || (suf_len == 2 && low-freq byte))
												t0 = mem64[stack + frame.max_len]
												t1 = mem64[stack + frame.min_len]
												t0 -= t1
												if t0 <=u 16 then
													a2 = 0
													if i >=u 3 then
														a2 = 1
													elseif i == 2 then
														a0 = mem64[stack + frame.off]
														addr @a1, scan._byte_freq
														a0 -= 1
														t0 = mem8[a0]
														t0 = mem8[a1 + t0]
														if t0 <u 160 then
															a2 = 1
														end
														a0 -= 1
														t0 = mem8[a0]
														t0 = mem8[a1 + t0]
														if t0 <u 160 then
															a2 = 1
														end
													end
													if a2 ~= 0 then
														a0 := re
														a0 += rt.RegexObj.needle
														a1 = mem64[stack + frame.off]
														a1 -= i
														a2 := i
														invoke scan.mem_needle_init
														t0 = mem64[stack + frame.max_len]
														t0 <<= 16
														t1 = mem64[stack + frame.min_len]
														t0 |= t1
														mem32[re + rt.RegexObj.pref_byte] = t0:32
														t0 = 0
														mem32[re + rt.RegexObj.pref_use_2mask] = t0:32
														t0 = rt.PrefKind.EXACT_SUFFIX_MEM
														mem32[re + rt.RegexObj.pref_kind] = t0:32
														r0 = 1
														goto .done
													end
												end

												// 2) Rarity-Windowed 2-Byte Teddy: pick w_off in 0..min(min_len-2, 30) minimizing freq sum
												t0 = mem64[stack + frame.min_len]
												t0 -= 2
												if t0 >u 30 then
													t0 = 30
												end
												mem64[stack + frame.max_w] = t0
												t0 = 0
												mem64[stack + frame.best_w] = t0
												movi @t0, 0xFFFFFFFF
												mem64[stack + frame.best_sc] = t0
												i = 0
												.wloop:
												t0 = mem64[stack + frame.max_w]
												if i >u t0 then
													goto .wdone
												end
												lit_tot = 0
												a1 = 0
												a2 = mem64[stack + frame.cnt]
												addr @a0, scan._byte_freq
												while a1 <u a2 do
													a3 := a1
													a3 <<= 4
													t0 = mem64[re + rt.RegexObj.lit_entries]
													a3 += t0
													t0:32 = mem32[a3 + rt.LitEntry.off]
													t1 = mem64[re + rt.RegexObj.lit_arena]
													t0 += t1
													t0 += i
													t1 = mem8[t0]
													t1 = mem8[a0 + t1]
													lit_tot += t1
													t1 = mem8[t0 + 1]
													t1 = mem8[a0 + t1]
													lit_tot += t1
													a1 += 1
												end
												t0 = mem64[stack + frame.best_sc]
												if lit_tot <u t0 then
													mem64[stack + frame.best_sc] = lit_tot
													mem64[stack + frame.best_w] = i
												end
												i += 1
												goto .wloop
												.wdone:
												a0 := re
												a0 += rt.RegexObj.teddy
												invoke scan.teddy_init
												i = 0
												t0 = mem64[stack + frame.cnt]
												while i <u t0 do
													a0 := i
													a0 <<= 4
													a1 = mem64[re + rt.RegexObj.lit_entries]
													a0 += a1
													a1:32 = mem32[a0 + rt.LitEntry.bucket]
													t1:32 = mem32[a0 + rt.LitEntry.off]
													a0 = mem64[re + rt.RegexObj.lit_arena]
													a0 += t1
													t1 = mem64[stack + frame.best_w]
													a0 += t1
													a2 = mem8[a0]
													a3 = mem8[a0 + 1]
													a0 := re
													a0 += rt.RegexObj.teddy
													invoke scan.teddy_add
													i += 1
													t0 = mem64[stack + frame.cnt]
												end
												t0 = mem64[stack + frame.best_w]
												t0 <<= 16
												t1 = mem64[stack + frame.min_len]
												t0 |= t1
												mem32[re + rt.RegexObj.pref_byte] = t0:32
												t0 = 1
												mem32[re + rt.RegexObj.pref_use_2mask] = t0:32
												t0 = rt.PrefKind.EXACT_TEDDY
												mem32[re + rt.RegexObj.pref_kind] = t0:32
												r0 = 1
												goto .done
											end
										end
									end

									// Fallback: 1-byte Teddy (min_len == 1) or >8 literals / >65535 max_len (w_off = 0)
									a0 := re
									a0 += rt.RegexObj.teddy
									invoke scan.teddy_init
									i = 0
									t0 = mem64[stack + frame.cnt]
									while i <u t0 do
										a0 := i
										a0 <<= 4
										a1 = mem64[re + rt.RegexObj.lit_entries]
										a0 += a1
										a1:32 = mem32[a0 + rt.LitEntry.bucket]
										t1:32 = mem32[a0 + rt.LitEntry.off]
										a3:32 = mem32[a0 + rt.LitEntry.len]
										a0 = mem64[re + rt.RegexObj.lit_arena]
										a0 += t1
										a2 = mem8[a0]
										if a3 >=u 2 then
											a3 = mem8[a0 + 1]
										else
											a3 = 0
										end
										a0 := re
										a0 += rt.RegexObj.teddy
										invoke scan.teddy_add
										i += 1
										t0 = mem64[stack + frame.cnt]
									end
									t0 = mem64[stack + frame.min_len]
									if t0 >=u 2 then
										t1 = 1
										movi @a0, 65535
										if t0 >u a0 then
											t0 := a0
										end
									else
										t1 = 0
										t0 = 1
									end
									mem32[re + rt.RegexObj.pref_use_2mask] = t1:32
									mem32[re + rt.RegexObj.pref_byte] = t0:32
									t0 = rt.PrefKind.EXACT_TEDDY
									mem32[re + rt.RegexObj.pref_kind] = t0:32
									r0 = 1
									goto .done
								end
							end
						end

						// Pass 2: Case 3 — Exact literal prefix (only if no top-level '|')
						a0 = 0 // paren depth
						a1 = 0 // in_class
						i = 0
						while i <u plen do
							t0 = mem8[pat + i]
							if t0 == '\\' then
								i += 2
								goto .p2_cont
							end
							if a1 ~= 0 then
								if t0 == ']' then
									a1 = 0
								end
							else
								if t0 == '[' then
									a1 = 1
								elseif t0 == '(' then
									a0 += 1
								elseif t0 == ')' then
									if a0 >u 0 then
										a0 -= 1
									end
								elseif t0 == '|' then
									if a0 == 0 then
										r0 = 1
										goto .done
									end
								end
							end
							i += 1
							.p2_cont:
						end
						// Measure leading plain literal bytes
						i = 0
						while i <u plen do
							t0 = mem8[pat + i]
							if t0 == '\\' then
								goto .p2_got
							elseif t0 == '.' then
								goto .p2_got
							elseif t0 == '*' then
								goto .p2_got
							elseif t0 == '+' then
								goto .p2_got
							elseif t0 == '?' then
								goto .p2_got
							elseif t0 == '(' then
								goto .p2_got
							elseif t0 == ')' then
								goto .p2_got
							elseif t0 == '[' then
								goto .p2_got
							elseif t0 == ']' then
								goto .p2_got
							elseif t0 == '{' then
								goto .p2_got
							elseif t0 == '}' then
								goto .p2_got
							elseif t0 == '^' then
								goto .p2_got
							elseif t0 == '$' then
								goto .p2_got
							elseif t0 == '|' then
								goto .p2_got
							end
							i += 1
						end
						.p2_got:
						if i >u 0 then
							if i <u plen then
								t0 = mem8[pat + i]
								if t0 == '?' then
									i -= 1
								elseif t0 == '*' then
									i -= 1
								elseif t0 == '{' then
									t1 := i
									t1 += 1
									if t1 <u plen then
										t1 = mem8[pat + t1]
										if t1 == '0' then
											i -= 1
										end
									end
								end
							end
						end
						if i == 1 then
							t0 = rt.PrefKind.PREFIX_BYTE
							mem32[re + rt.RegexObj.pref_kind] = t0:32
							t0 = mem8[pat]
							mem32[re + rt.RegexObj.pref_byte] = t0:32
						elseif i >=u 2 then
							a0 := re
							a1 := i
							invoke _re_alloc
							if r0 == 0 then
								goto .done
							end
							mem64[re + rt.RegexObj.lit_arena] = r0
							mem32[re + rt.RegexObj.lit_arena_len] = i:32
							mem32[re + rt.RegexObj.lit_arena_cap] = i:32
							a0 := r0
							a1 := pat
							a2 := i
							invoke mem.copy
							a0 := re
							a0 += rt.RegexObj.needle
							a1 = mem64[re + rt.RegexObj.lit_arena]
							a2 := i
							invoke scan.mem_needle_init
							t0 = rt.PrefKind.PREFIX_MEM
							mem32[re + rt.RegexObj.pref_kind] = t0:32
						end
						r0 = 1
						.done:
					end
					ret
				end

			// ---- Public compile() & destroy() ----

			align 4
			destroy:
				do
					let re @ abi.s0, actx @ abi.s1, ffn @ abi.s2
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
					let t0 @ abi.t0
					frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
						re := a0
						if re == 0 then
							goto .done
						end
						a0 := re
						a1 = mem64[re + rt.RegexObj.nfa_ptr]
						a2:32 = mem32[re + rt.RegexObj.nfa_cap]
						a2 <<= 4
						invoke _re_free

						a0 := re
						a1 = mem64[re + rt.RegexObj.rev_ptr]
						a2:32 = mem32[re + rt.RegexObj.rev_len]
						a2 <<= 4
						invoke _re_free

						a0 := re
						a1 = mem64[re + rt.RegexObj.bitsets_ptr]
						a2:32 = mem32[re + rt.RegexObj.bitsets_cap]
						a2 <<= 5
						invoke _re_free

						a0 := re
						a1 = mem64[re + rt.RegexObj.lit_entries]
						a2:32 = mem32[re + rt.RegexObj.lit_count]
						a2 <<= 4
						invoke _re_free

						a0 := re
						a1 = mem64[re + rt.RegexObj.lit_arena]
						a2:32 = mem32[re + rt.RegexObj.lit_arena_cap]
						invoke _re_free

						actx = mem64[re + rt.RegexConfig.alloc_ctx]
						ffn  = mem64[re + rt.RegexConfig.free_fn]
						if ffn ~= 0 then
							a0 := actx
							a1 := re
							a2 = rt.RegexObj.SIZE
							t0 := ffn
							invoke_ind @t0 // advise:contract _cb_free
						end
						.done:
					end
					ret
				end

			align 4
			compile:
				do
					let cfg @ abi.s0, pat @ abi.s1, plen @ abi.s2, flg @ abi.s3, re @ abi.s4
					let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
					let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
					frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ps: u8[56], bstart: u64, bouts: u64, msid: u64, ce: u64, lp: u64), align 16
						cfg  := a0
						pat  := a1
						plen := a2
						flg  := a3
						if cfg == 0 then
							r0 = 0
							r1 = rt.RE_ERR_BAD_ARG
							goto .done
						end
						t0 = mem64[cfg + rt.RegexConfig.alloc_fn]
						if t0 == 0 then
							r0 = 0
							r1 = rt.RE_ERR_BAD_ARG
							goto .done
						end
						if plen >u 0 then
							if pat == 0 then
								r0 = 0
								r1 = rt.RE_ERR_BAD_ARG
								goto .done
							end
						end

						// Allocate and zero RegexObj (544 bytes)
						a0 := cfg
						a1 = rt.RegexObj.SIZE
						invoke _re_alloc
						re := r0
						if re == 0 then
							r0 = 0
							r1 = rt.RE_ERR_OOM
							goto .done
						end
						a0 := re
						a1 = rt.RegexObj.SIZE
						invoke mem.zero
						// Copy RegexConfig into re.cfg (+0)
						a0 := re
						a1 := cfg
						a2 = rt.RegexConfig.SIZE
						invoke mem.copy
						mem32[re + rt.RegexObj.flags] = flg:32
						t0 = 1 // group 0 always exists
						mem32[re + rt.RegexObj.num_caps] = t0:32

						// Initialize ParseState on stack
						mem64[stack + frame.ps + _ParseState.re] = re
						mem64[stack + frame.ps + _ParseState.pat] = pat
						mem64[stack + frame.ps + _ParseState.pat_len] = plen
						t0 = 0
						mem64[stack + frame.ps + _ParseState.pos] = t0
						mem32[stack + frame.ps + _ParseState.flags] = flg:32
						mem32[stack + frame.ps + _ParseState.err] = t0:32
						mem64[stack + frame.ps + _ParseState.stk_ptr] = t0
						mem32[stack + frame.ps + _ParseState.stk_len] = t0:32
						mem32[stack + frame.ps + _ParseState.stk_cap] = t0:32

						// Parse pattern into Thompson NFA
						addr_stack @a0, frame.ps
						invoke _parse_pattern
						mem64[stack + frame.bstart] = r0
						mem64[stack + frame.bouts] = r1

						// Always free parse stack immediately
						a0 := re
						a1 = mem64[stack + frame.ps + _ParseState.stk_ptr]
						a2:32 = mem32[stack + frame.ps + _ParseState.stk_cap]
						a2 <<= 6
						invoke _re_free

						t0:32 = mem32[stack + frame.ps + _ParseState.err]
						if t0 ~= 0 then
							mem64[stack + frame.msid] = t0
							a0 := re
							invoke destroy
							r0 = 0
							r1 = mem64[stack + frame.msid]
							goto .done
						end

						// Wrap in group 0: CAP_START(0) -> body -> CAP_END(1) -> MATCH
						a0 := re
						a1 = rt.NfaOp.MATCH
						a2 = 0
						movi @a3, rt.NFA_NONE
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							goto .fail_oom
						end
						mem64[stack + frame.msid] = r0

						a3 := r0
						a0 := re
						a1 = rt.NfaOp.CAP_END
						a2 = 1
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							goto .fail_oom
						end
						mem64[stack + frame.ce] = r0

						t1 = mem64[stack + frame.bstart]
						movi @t0, rt.NFA_NONE
						if t1 == t0 then
							a3 := r0
						else
							a2 := r0
							a0 := re
							a1 = mem64[stack + frame.bouts]
							invoke _nfa_patch
							a3 = mem64[stack + frame.bstart]
						end

						a0 := re
						a1 = rt.NfaOp.CAP_START
						a2 = 0
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							goto .fail_oom
						end
						mem32[re + rt.RegexObj.fwd_start] = r0:32

						// Build Reverse NFA over anchored forward states BEFORE adding unanchored prefix!
						a0 := re
						invoke _build_rev_nfa
						if r0 == 0 then
							goto .fail_oom
						end

						// Create fwd_unanch: SPLIT(out1=fwd_start, out2=loop_byte) where loop_byte = BYTE(0x00, 0xFF) -> fwd_unanch
						a0 := re
						a1 = rt.NfaOp.BYTE
						movi @a2, 0xFF00
						movi @a3, rt.NFA_NONE
						invoke _nfa_emit
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							goto .fail_oom
						end
						mem64[stack + frame.lp] = r0

						a2 := r0
						a0 := re
						a1:32 = mem32[re + rt.RegexObj.fwd_start]
						invoke _nfa_emit_split
						movi @t0, rt.NFA_NONE
						if r0 == t0 then
							goto .fail_oom
						end
						mem32[re + rt.RegexObj.fwd_unanch] = r0:32
						// Patch loop_byte.out1 = fwd_unanch
						a2 := r0
						a0 := re
						a1 = mem64[stack + frame.lp]
						a1 <<= 1
						invoke _nfa_patch

						// Compute ByteClasses over all forward NFA states
						a0 := re
						invoke _compute_byte_classes

						// Extract Literal / Teddy Prefilter
						a0 := re
						a1 := pat
						a2 := plen
						a3 := flg
						invoke _extract_prefilter
						if r0 == 0 then
							goto .fail_oom
						end

						r0 := re
						r1 = rt.RE_OK
						goto .done

						.fail_oom:
						a0 := re
						invoke destroy
						r0 = 0
						r1 = rt.RE_ERR_OOM
						.done:
					end
					ret
				end
			end
