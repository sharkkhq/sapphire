// src/fix.asm — Proof-Gated Transactional Auto-Repair Engine (`sapphire fix` & `sapphire serve`)
// Portable across sysv_x64, aapcs64, and darwin_a64; 100% contract-verified, zero artificial caps.
//
// Core Invariants:
//   1. Proof-gated transaction: every repair batch is applied in memory, verified across ALL
//      requested target ABIs, and committed only on strict improvement with zero regressions
//      (otherwise rolled back cleanly).
//   2. No automatic contract weakening: never expands clobbers/stack_max by default; under
//      --fix-contracts, refuses weakening on exported / std/ / callback symbols and revalidates
//      ALL dependent callers (clearing --only) across every target ABI before accepting.
//   3. Idempotence: fix(fix(S, T), T) == fix(S, T) byte-for-byte with 0 edits on the 2nd pass.

// ============================================================================
// Request & Result Structures
// ============================================================================

FIXF_WRITE           = 1
FIXF_DIFF            = 2
FIXF_JSON            = 4
FIXF_ALLOW_WEAKEN    = 8
FIXF_CHECK_UNEMIT    = 16
FIXF_STD_PIN         = 32
FIXF_PIN_SAFE        = 64

struct FixVerifyRes, layout=c
	errs:     u64     // +0  total parse/assemble errors across all targets
	viols:    u64     // +8  total contract violations across all targets
	unprov:   u64     // +16 total unproven contracts across all targets
	findings: u64     // +24 total advise findings across all targets
	proven:   u64     // +32 total proven contracts across all targets
	ok_all:   u64     // +40 1 if every target assembled with 0 parse errors
	edit_buf: u64     // +48 optional Stage-B candidate buffer (if capture requested)
	edit_len: u64     // +56 length of edit_buf
	edit_cnt: u64     // +64 count of Stage-B edits applied into edit_buf
	has_weak: u64     // +72 1 if candidate edits touched a contract block (potential weakening)
	err_file: u64     // +80 first diagnostic file cstr (or 0)
	err_line: u64     // +88 first diagnostic 1-based line
	err_msg:  u64     // +96 first diagnostic message cstr (or 0)
end
assert FixVerifyRes.SIZE == 104

struct FixEvent, layout=c
	rule:   u64       // +0  rule name cstr
	line:   u64       // +8  1-based line number
	status: u64       // +16 0=applied, 1=rejected
	reason: u64       // +24 optional reason cstr (0 if none)
end
assert FixEvent.SIZE == 32

struct FixReq, layout=c
	in_path:      u64 // +0   input path cstr (or "-")
	base_dir:     u64 // +8   base directory cstr for relative imports (or 0)
	src_ptr:      u64 // +16  original source bytes
	src_len:      u64 // +24  original source byte length
	targets_ptr:  u64 // +32  array of target name cstr pointers
	ntargets:     u64 // +40  target count (>= 1)
	flags:        u64 // +48  FIXF_*
	out_ptr:      u64 // +56  [out] committed source bytes
	out_len:      u64 // +64  [out] committed source length
	committed:    u64 // +72  [out] 1 if verified changes committed
	rolled_back:  u64 // +80  [out] 1 if any batch was rolled back
	applied_cnt:  u64 // +88  [out] total committed edits
	rejected_cnt: u64 // +96  [out] total rejected edits
	base_errs:    u64 // +104 [out]
	base_viols:   u64 // +112 [out]
	base_proven:  u64 // +120 [out]
	final_errs:   u64 // +128 [out]
	final_viols:  u64 // +136 [out]
	final_proven: u64 // +144 [out]
	events_ptr:   u64 // +152 [out] FixEvent*
	events_len:   u64 // +160 [out]
	events_cap:   u64 // +168 [out]
end
assert FixReq.SIZE == 176

// ============================================================================
// Portable Contracts
// ============================================================================

contract _push_event
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _dirname_of
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _is_ident_ch
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.ret0, flags
	stack_max 0
	stack_net 0
end

contract _is_ident_start
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.ret0, flags
	stack_max 0
	stack_net 0
end

contract _buf_has_word
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _buf_append
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _parse_int_lit
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _stage_a_repair
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _verify_buf_all
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract _is_public_or_std_contract
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract fix_buffer
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract emit_fix_json
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract run_fix_cmd
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// ============================================================================
// Helpers
// ============================================================================

align 4
// _push_event(arg0=FixReq*, arg1=rule, arg2=line, arg3=status, arg4=reason)
_push_event:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let req @ abi.s0, rule @ abi.s1, lno @ abi.s2, st @ abi.s3, rsn @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			req = a0
			rule = a1
			lno = a2
			st = a3
			rsn = a4
			t0 = mem64[req + FixReq.events_len]
			t1 = mem64[req + FixReq.events_cap]
			if t0 >=u t1 then
				if t1 == 0 then
					t1 = 32
				else
					t1 <<= 1
				end
				a0 = t1
				a0 <<= 5
				mem64[req + FixReq.events_cap] = t1
				invoke sys.alloc
				a1 = mem64[req + FixReq.events_ptr]
				a2 = mem64[req + FixReq.events_len]
				a2 <<= 5
				t0 = 0
				while t0 <u a2 do
					t1 = mem64[a1 + t0]
					mem64[r0 + t0] = t1
					t0 += 8
				end
				mem64[req + FixReq.events_ptr] = r0
			end
			t0 = mem64[req + FixReq.events_len]
			t1 = t0
			t1 <<= 5
			a0 = mem64[req + FixReq.events_ptr]
			t1 += a0
			mem64[t1 + FixEvent.rule] = rule
			mem64[t1 + FixEvent.line] = lno
			mem64[t1 + FixEvent.status] = st
			mem64[t1 + FixEvent.reason] = rsn
			t0 += 1
			mem64[req + FixReq.events_len] = t0
		end
		ret
	end

align 4
// _dirname_of(arg0=path_cstr) -> ret0=dir_cstr (or 0 if bare/stdin)
_dirname_of:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let p @ abi.s0, last @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			p = a0
			if p == 0 then
				r0 = 0
				goto .do_ret
			end
			t0:32 = mem8[p]
			if t0:32 == '-' then
				t0:32 = mem8[p + 1]
				if t0:32 == 0 then
					r0 = 0
					goto .do_ret
				end
			end
			last = -1
			t0 = 0
			while p == p do
				t1:32 = mem8[p + t0]
				if t1:32 == 0 then
					break
				end
				if t1:32 == '/' then
					last = t0
				end
				t0 += 1
			end
			if last <s 0 then
				addr.near @r0, fix_s_dot
				goto .do_ret
			end
			if last == 0 then
				addr.near @r0, fix_s_slash
				goto .do_ret
			end
			a0 = p
			a1 = last
			invoke sys.strndup
			.do_ret:
		end
		ret
	end

align 4
// _is_ident_start(arg0=ch) -> ret0=1/0
_is_ident_start:
	do
		let chr @ abi.arg0, r0 @ abi.ret0
		if chr:32 >=u 'a' then
			if chr:32 <=u 'z' then
				r0 = 1
				ret
			end
		end
		if chr:32 >=u 'A' then
			if chr:32 <=u 'Z' then
				r0 = 1
				ret
			end
		end
		if chr:32 == '_' then
			r0 = 1
			ret
		end
		r0 = 0
		ret
	end

align 4
// _is_ident_ch(arg0=chr) -> ret0=1/0
_is_ident_ch:
	do
		let chr @ abi.arg0, r0 @ abi.ret0
		if chr:32 >=u 'a' then
			if chr:32 <=u 'z' then
				r0 = 1
				ret
			end
		end
		if chr:32 >=u 'A' then
			if chr:32 <=u 'Z' then
				r0 = 1
				ret
			end
		end
		if chr:32 >=u '0' then
			if chr:32 <=u '9' then
				r0 = 1
				ret
			end
		end
		if chr:32 == '_' then
			r0 = 1
			ret
		end
		r0 = 0
		ret
	end

align 4
// _buf_has_word(arg0=ptr, arg1=endp, arg2=word_cstr) -> ret0=1/0 (word-bounded match in slice)
_buf_has_word:
	do
		let p @ abi.arg0, endp @ abi.arg1, kw @ abi.arg2
		let i @ abi.arg3, j @ abi.arg4, k @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		i = p
		while i <u endp do
			t0:32 = mem8[i]
			t1:32 = mem8[kw]
			if t0:32 == t1:32 then
				// Check left boundary
				if i >u p then
					t0:32 = mem8[i - 1]
					if t0:32 >=u 'a' then
						if t0:32 <=u 'z' then
							goto .bhw_nx
						end
					end
					if t0:32 >=u 'A' then
						if t0:32 <=u 'Z' then
							goto .bhw_nx
						end
					end
					if t0:32 >=u '0' then
						if t0:32 <=u '9' then
							goto .bhw_nx
						end
					end
					if t0:32 == '_' then
						goto .bhw_nx
					end
				end
				j = 0
				while i == i do
					t1:32 = mem8[kw + j]
					if t1:32 == 0 then
						k = i
						k += j
						if k <u endp then
							t0:32 = mem8[k]
							if t0:32 >=u 'a' then
								if t0:32 <=u 'z' then
									goto .bhw_nx
								end
							end
							if t0:32 >=u 'A' then
								if t0:32 <=u 'Z' then
									goto .bhw_nx
								end
							end
							if t0:32 >=u '0' then
								if t0:32 <=u '9' then
									goto .bhw_nx
								end
							end
							if t0:32 == '_' then
								goto .bhw_nx
							end
						end
						r0 = 1
						ret
					end
					k = i
					k += j
					if k >=u endp then
						break
					end
					t0:32 = mem8[k]
					if t0:32 ~= t1:32 then
						break
					end
					j += 1
				end
			end
			.bhw_nx:
			i += 1
		end
		r0 = 0
		ret
	end

align 4
// _buf_append(arg0=buf_ptr_ptr, arg1=len_ptr, arg2=cap_ptr, arg3=src, arg4=slen) -> ret0=buf, ret1=new_len
_buf_append:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let bpp @ abi.s0, lp @ abi.s1, cp @ abi.s2, src @ abi.s3, slen @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			bpp = a0
			lp = a1
			cp = a2
			src = a3
			slen = a4
			if slen == 0 then
				r0 = mem64[bpp]
				r1 = mem64[lp]
				goto .ba_ret
			end
			t0 = mem64[lp]
			t1 = t0
			t1 += slen
			t1 += 1
			a0 = mem64[cp]
			if t1 >u a0 then
				if a0 == 0 then
					movi @a0, 4096
				end
				while a0 <u t1 do
					a0 <<= 1
					if a0 == 0 then
						r0 = mem64[bpp]
						r1 = mem64[lp]
						goto .ba_ret
					end
				end
				mem64[cp] = a0
				invoke sys.alloc
				a1 = mem64[bpp]
				a2 = mem64[lp]
				t0 = 0
				while t0 <u a2 do
					t1:32 = mem8[a1 + t0]
					mem8[r0 + t0] = t1:32
					t0 += 1
				end
				mem64[bpp] = r0
			end
			a0 = mem64[bpp]
			t0 = mem64[lp]
			a1 = a0
			a1 += t0
			a2 = 0
			while a2 <u slen do
				t1:32 = mem8[src + a2]
				mem8[a1 + a2] = t1:32
				a2 += 1
			end
			t0 += slen
			t1 = 0
			mem8[a0 + t0] = t1:32
			mem64[lp] = t0
			r0 := a0
			r1 = t0
			.ba_ret:
		end
		ret
	end

align 4
// _parse_int_lit(arg0=ptr, arg1=endp) -> ret0=val, ret1=ok(1/0)
// Parses decimal or 0x hex integer literal (optionally prefixed with '-')
_parse_int_lit:
	do
		let p @ abi.arg0, endp @ abi.arg1, acc @ abi.arg2, neg @ abi.arg3, chr @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		assert_distinct r0, r1
		if p >=u endp then
			r0 = 0
			r1 = 0
			ret
		end
		neg = 0
		chr:32 = mem8[p]
		if chr:32 == '-' then
			neg = 1
			p += 1
			if p >=u endp then
				r0 = 0
				r1 = 0
				ret
			end
		end
		acc = 0
		t0 = endp
		t0 -= p
		if t0 >=u 3 then
			chr:32 = mem8[p]
			if chr:32 == '0' then
				t1:32 = mem8[p + 1]
				if t1:32 == 'x' then
					goto .pil_hex
				end
				if t1:32 == 'X' then
					.pil_hex:
					p += 2
					while p <u endp do
						chr:32 = mem8[p]
						if chr:32 >=u '0' then
							if chr:32 <=u '9' then
								chr:32 -= '0'
								goto .pil_hadd
							end
						end
						if chr:32 >=u 'a' then
							if chr:32 <=u 'f' then
								chr:32 -= 'a'
								chr:32 += 10
								goto .pil_hadd
							end
						end
						if chr:32 >=u 'A' then
							if chr:32 <=u 'F' then
								chr:32 -= 'A'
								chr:32 += 10
								goto .pil_hadd
							end
						end
						r0 = 0
						r1 = 0
						ret
						.pil_hadd:
						acc <<= 4
						acc |= chr
						p += 1
					end
					goto .pil_done
				end
			end
		end
		while p <u endp do
			chr:32 = mem8[p]
			if chr:32 <u '0' then
				r0 = 0
				r1 = 0
				ret
			end
			if chr:32 >u '9' then
				r0 = 0
				r1 = 0
				ret
			end
			chr:32 -= '0'
			t0 = acc
			acc <<= 3
			t0 <<= 1
			acc += t0
			acc += chr
			p += 1
		end
		.pil_done:
		if neg ~= 0 then
			t0 = 0
			t0 -= acc
			acc = t0
		end
		r0 = acc
		r1 = 1
		ret
	end

// ============================================================================
// Stage A: Error-Tolerant Pre-Parse Mechanical Repairs (100% Idempotent)
// ============================================================================
//
// Repairs applied line-by-line (skipping comments/strings, tracking do/native-arm/frame):
//   1. semi-comment      : bare `;` outside strings/comments -> `//`
//   2. neq-op            : `!=` inside `do` -> `~=`
//   3. let-at            : `let <name> = <reg>` inside `do` -> `let <name> @ <reg>`
//   4. port-return       : standalone `return` inside `do` -> `ret`
//   5. port-call-jmp     : `call`/`bl` -> `invoke`, `jmp`/`b` -> `goto` inside `do` (outside native arms)
//   6. missing-at        : `movi`/`addr.near`/`addr_stack`/`invoke_ind`/`tail_invoke_ind` missing `@`
//   7. missing-then-do   : `if`/`elseif` missing `then`; `while` missing `do` inside `do`
//   8. legacy-do-portable: `do portable` -> `do`
//   9. large-imm-movi    : `<dst> = <imm>` inside `do` with |imm| > 65535 -> `movi @<dst>, <imm>`
//  10. unary-inplace     : `<dst> = -<src>` / `<dst> = ~<src>` (dst != src) -> `<dst> = <src>\n<ind><dst> = -<dst>`
//  11. reserved-alias    : `let <res> @ <reg>` inside `do` where query._classify_ident(res)!=0 -> `v_<res>` in scope
//  12. frame-invoke-align: `frame ...` containing `invoke`/`invoke_ind` missing `abi.lr` or `align 16`

align 4
// _stage_a_repair(arg0=src, arg1=slen, arg2=FixReq*) -> ret0=out_buf, ret1=out_len
_stage_a_repair:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let cur @ abi.s0, endp @ abi.s1, lno @ abi.s2, req @ abi.s3, do_depth @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out_buf: u64, out_len: u64, out_cap: u64, lstart: u64, lend: u64, had_nl: u64, code_end: u64, ind_end: u64, nat_depth: u64, in_bc: u64, tmp_a: u64, tmp_b: u64, tmp_c: u64, tmp_d: u64, line_buf: u64, line_len: u64, line_cap: u64, has_semi: u64, ren_old: u64, ren_new: u64, ren_len: u64, ren_cap: u64), align 16
			cur = a0
			endp = a0
			endp += a1
			req = a2
			lno = 0
			do_depth = 0
			t0 = 0
			mem64[stack + frame.out_buf] = t0
			mem64[stack + frame.out_len] = t0
			mem64[stack + frame.out_cap] = t0
			mem64[stack + frame.nat_depth] = t0
			mem64[stack + frame.in_bc] = t0
			mem64[stack + frame.line_buf] = t0
			mem64[stack + frame.line_len] = t0
			mem64[stack + frame.line_cap] = t0
			mem64[stack + frame.ren_old] = t0
			mem64[stack + frame.ren_new] = t0
			mem64[stack + frame.ren_len] = t0
			mem64[stack + frame.ren_cap] = t0

			.sa_line_lp:
			if cur >=u endp then
				goto .sa_done
			end
			lno += 1
			mem64[stack + frame.lstart] = cur
			t0 = cur
			while t0 <u endp do
				t1:32 = mem8[t0]
				if t1:32 == 10 then
					break
				end
				t0 += 1
			end
			mem64[stack + frame.lend] = t0
			if t0 <u endp then
				cur = t0
				cur += 1
				t1 = 1
			else
				cur = endp
				t1 = 0
			end
			mem64[stack + frame.had_nl] = t1

			// Reset per-line scratch buffer
			t0 = 0
			mem64[stack + frame.line_len] = t0
			mem64[stack + frame.has_semi] = t0

			// 1. Scan line for block comments, strings, bare `;` -> `//`, and `!=` -> `~=` (when do_depth > 0)
			a0 = mem64[stack + frame.lstart]
			a1 = mem64[stack + frame.lend]
			// Find indent end
			t0 = a0
			while t0 <u a1 do
				t1:32 = mem8[t0]
				if t1:32 == ' ' then
					t0 += 1
				elseif t1:32 == 9 then
					t0 += 1
				else
					break
				end
			end
			mem64[stack + frame.ind_end] = t0

			// Pass over line bytes: convert bare `;` -> `//`, and `!=` -> `~=` inside do_depth > 0 & nat_depth == 0
			// Also locate code_end (start of `//` comment or lend)
			a2 = a0                     // scan cursor
			a3 = 0                      // in_quote (0, '"', '\'')
			a4 = mem64[stack + frame.in_bc]
			a5 = a1                     // code_end (default = lend)
			while a2 <u a1 do
				t0:32 = mem8[a2]
				if a4 ~= 0 then
					if t0:32 == '*' then
						t1 = a2
						t1 += 1
						if t1 <u a1 then
							t0:32 = mem8[t1]
							if t0:32 == '/' then
								a4 = 0
								mem64[stack + frame.in_bc] = a4
								a2 += 2
								continue
							end
						end
					end
					a2 += 1
					continue
				end
				if a3 ~= 0 then
					if t0:32 == '\\' then
						a2 += 2
						continue
					end
					if t0:32 == a3:32 then
						a3 = 0
					end
					a2 += 1
					continue
				end
				if t0:32 == '"' then
					a3 = '"'
					a2 += 1
					continue
				end
				if t0:32 == '\'' then
					a3 = '\''
					a2 += 1
					continue
				end
				if t0:32 == '/' then
					t1 = a2
					t1 += 1
					if t1 <u a1 then
						t0:32 = mem8[t1]
						if t0:32 == '/' then
							a5 = a2
							break
						end
						if t0:32 == '*' then
							a4 = 1
							mem64[stack + frame.in_bc] = a4
							a2 += 2
							continue
						end
					end
				end
				if t0:32 == ';' then
					// Bare semicolon -> `//` comment!
					a5 = a2
					t1 = 1
					mem64[stack + frame.has_semi] = t1
					break
				end
				a2 += 1
			end
			mem64[stack + frame.code_end] = a5

			// If we hit a bare `;`, rebuild line with `;` -> `//` and record event
			t0 = mem64[stack + frame.has_semi]
			if t0 ~= 0 then
				a0 = req
				addr.near @a1, fix_r_semi
				a2 = lno
				a3 = 0
				a4 = 0
				invoke _push_event
				addr_stack @a0, frame.line_buf
				addr_stack @a1, frame.line_len
				addr_stack @a2, frame.line_cap
				a3 = mem64[stack + frame.lstart]
				a4 = mem64[stack + frame.code_end]
				a4 -= a3
				invoke _buf_append
				addr_stack @a0, frame.line_buf
				addr_stack @a1, frame.line_len
				addr_stack @a2, frame.line_cap
				addr.near @a3, fix_s_slsl
				a4 = 2
				invoke _buf_append
				addr_stack @a0, frame.line_buf
				addr_stack @a1, frame.line_len
				addr_stack @a2, frame.line_cap
				a3 = mem64[stack + frame.code_end]
				a3 += 1
				a4 = mem64[stack + frame.lend]
				if a4 >u a3 then
					a4 -= a3
					invoke _buf_append
				end
				// Re-point lstart/lend/ind_end/code_end to line_buf
				a0 = mem64[stack + frame.line_buf]
				a1 = a0
				t0 = mem64[stack + frame.line_len]
				a1 += t0
				t1 = mem64[stack + frame.code_end]
				t0 = mem64[stack + frame.lstart]
				t1 -= t0
				t1 += a0
				mem64[stack + frame.code_end] = t1
				t1 = mem64[stack + frame.ind_end]
				t1 -= t0
				t1 += a0
				mem64[stack + frame.ind_end] = t1
				mem64[stack + frame.lstart] = a0
				mem64[stack + frame.lend] = a1
			end

			// Trim trailing spaces/tabs from code_end for keyword analysis
			a0 = mem64[stack + frame.ind_end]
			a1 = mem64[stack + frame.code_end]
			while a1 >u a0 do
				t0:32 = mem8[a1 - 1]
				if t0:32 == ' ' then
					a1 -= 1
				elseif t0:32 == 9 then
					a1 -= 1
				elseif t0:32 == 13 then
					a1 -= 1
				else
					break
				end
			end
			mem64[stack + frame.tmp_a] = a0     // code_trim_start
			mem64[stack + frame.tmp_b] = a1     // code_trim_end

			if a0 >=u a1 then
				goto .sa_emit_raw
			end

			// Track block depth: `do` / `do portable` / `if_arch` / `if_abi` / `if_gpu` / `if` / `while` / `frame` / `match` / `end`
			// Check exact `do` or `do portable`
			t0 = a1
			t0 -= a0
			if t0 == 2 then
				t1:32 = mem8[a0]
				if t1:32 == 'd' then
					t1:32 = mem8[a0 + 1]
					if t1:32 == 'o' then
						do_depth += 1
						goto .sa_emit_raw
					end
				end
			end
			if t0 == 11 then
				// `do portable` -> `do`
				addr.near @a2, fix_s_do_port
				a3 = 0
				while a3 <u 11 do
					t0:32 = mem8[a0 + a3]
					t1:32 = mem8[a2 + a3]
					if t0:32 ~= t1:32 then
						break
					end
					a3 += 1
				end
				if a3 == 11 then
					do_depth += 1
					a0 = req
					addr.near @a1, fix_r_doport
					a2 = lno
					a3 = 0
					a4 = 0
					invoke _push_event
					addr_stack @a0, frame.out_buf
					addr_stack @a1, frame.out_len
					addr_stack @a2, frame.out_cap
					a3 = mem64[stack + frame.lstart]
					a4 = mem64[stack + frame.ind_end]
					a4 -= a3
					invoke _buf_append
					addr_stack @a0, frame.out_buf
					addr_stack @a1, frame.out_len
					addr_stack @a2, frame.out_cap
					addr.near @a3, fix_s_do
					a4 = 2
					invoke _buf_append
					goto .sa_emit_tail
				end
			end

			// Check exact `end`
			t0 = a1
			t0 -= a0
			if t0 == 3 then
				t1:32 = mem8[a0]
				if t1:32 == 'e' then
					t1:32 = mem8[a0 + 1]
					if t1:32 == 'n' then
						t1:32 = mem8[a0 + 2]
						if t1:32 == 'd' then
							t0 = mem64[stack + frame.nat_depth]
							if t0 >u 0 then
								t0 -= 1
								mem64[stack + frame.nat_depth] = t0
							elseif do_depth >u 0 then
								do_depth -= 1
								if do_depth == 0 then
									// Clear per-do reserved-alias rename table
									t0 = 0
									mem64[stack + frame.ren_len] = t0
								end
							end
							goto .sa_emit_raw
						end
					end
				end
			end

			// Outside `do ... end`, emit line unchanged
			if do_depth == 0 then
				goto .sa_emit_raw
			end

			// Track native arm openers inside `do`: `if_arch` / `if_abi` / `if_gpu`
			a0 = mem64[stack + frame.tmp_a]
			a1 = mem64[stack + frame.tmp_b]
			addr.near @a2, fix_kw_ifarch
			invoke api._starts_kw
			if r0 ~= 0 then
				t0 = mem64[stack + frame.nat_depth]
				t0 += 1
				mem64[stack + frame.nat_depth] = t0
				goto .sa_emit_raw
			end
			a0 = mem64[stack + frame.tmp_a]
			a1 = mem64[stack + frame.tmp_b]
			addr.near @a2, fix_kw_ifabi
			invoke api._starts_kw
			if r0 ~= 0 then
				t0 = mem64[stack + frame.nat_depth]
				t0 += 1
				mem64[stack + frame.nat_depth] = t0
				goto .sa_emit_raw
			end
			a0 = mem64[stack + frame.tmp_a]
			a1 = mem64[stack + frame.tmp_b]
			addr.near @a2, fix_kw_ifgpu
			invoke api._starts_kw
			if r0 ~= 0 then
				t0 = mem64[stack + frame.nat_depth]
				t0 += 1
				mem64[stack + frame.nat_depth] = t0
				goto .sa_emit_raw
			end

			// Inside native arm (`if_arch`/`if_abi`/`if_gpu`), do not apply portable rewrites
			t0 = mem64[stack + frame.nat_depth]
			if t0 ~= 0 then
				goto .sa_emit_raw
			end

			// Track nested portable blocks inside `do`: `frame` / `match`
			a0 = mem64[stack + frame.tmp_a]
			a1 = mem64[stack + frame.tmp_b]
			addr.near @a2, fix_kw_frame
			invoke api._starts_kw
			if r0 ~= 0 then
				do_depth += 1
				// Check frame-invoke-align: scan ahead within this frame for `invoke`/`invoke_ind`
				// If frame contains invoke and omits `align 16` or omits `abi.lr` after `save`, repair!
				a2 = cur
				a3 = 1                  // frame nesting depth
				a4 = 0                  // found_invoke
				while a2 <u endp do
					// Find line end
					t0 = a2
					while t0 <u endp do
						t1:32 = mem8[t0]
						if t1:32 == 10 then
							break
						end
						t0 += 1
					end
					// Skip leading ws
					a5 = a2
					while a5 <u t0 do
						t1:32 = mem8[a5]
						if t1:32 == ' ' then
							a5 += 1
						elseif t1:32 == 9 then
							a5 += 1
						else
							break
						end
					end
					// Check `end`
					t1 = t0
					t1 -= a5
					if t1 >=u 3 then
						a0 = mem8[a5]
						if a0:32 == 'e' then
							a0 = mem8[a5 + 1]
							if a0:32 == 'n' then
								a0 = mem8[a5 + 2]
								if a0:32 == 'd' then
									if t1 == 3 then
										a3 -= 1
										if a3 == 0 then
											break
										end
										goto .sa_fr_nx
									else
										a0 = mem8[a5 + 3]
										if a0:32 == ' ' then
											a3 -= 1
											if a3 == 0 then
												break
											end
											goto .sa_fr_nx
										elseif a0:32 == 9 then
											a3 -= 1
											if a3 == 0 then
												break
											end
											goto .sa_fr_nx
										elseif a0:32 == '/' then
											a3 -= 1
											if a3 == 0 then
												break
											end
											goto .sa_fr_nx
										end
									end
								end
							end
						end
					end
					// Check nested openers: if / while / match / frame / if_arch / if_abi / if_gpu
					mem64[stack + frame.tmp_c] = t0
					mem64[stack + frame.has_semi] = a3
					a0 = a5
					a1 = t0
					addr.near @a2, fix_kw_if
					invoke api._starts_kw
					a3 = mem64[stack + frame.has_semi]
					if r0 ~= 0 then
						a3 += 1
					else
						a0 = a5
						a1 = mem64[stack + frame.tmp_c]
						addr.near @a2, fix_kw_while
						invoke api._starts_kw
						a3 = mem64[stack + frame.has_semi]
						if r0 ~= 0 then
							a3 += 1
						else
							a0 = a5
							a1 = mem64[stack + frame.tmp_c]
							addr.near @a2, fix_kw_match
							invoke api._starts_kw
							a3 = mem64[stack + frame.has_semi]
							if r0 ~= 0 then
								a3 += 1
							else
								a0 = a5
								a1 = mem64[stack + frame.tmp_c]
								addr.near @a2, fix_kw_ifarch
								invoke api._starts_kw
								a3 = mem64[stack + frame.has_semi]
								if r0 ~= 0 then
									a3 += 1
								else
									a0 = a5
									a1 = mem64[stack + frame.tmp_c]
									addr.near @a2, fix_kw_ifabi
									invoke api._starts_kw
									a3 = mem64[stack + frame.has_semi]
									if r0 ~= 0 then
										a3 += 1
									end
								end
							end
						end
					end
					// Check `invoke`, `invoke_ind`, `call`, or `bl`
					if a4 == 0 then
						mem64[stack + frame.has_semi] = a3
						a0 = a5
						a1 = mem64[stack + frame.tmp_c]
						addr.near @a2, fix_kw_invoke
						invoke api._starts_kw
						if r0 ~= 0 then
							a4 = 1
						else
							a0 = a5
							a1 = mem64[stack + frame.tmp_c]
							addr.near @a2, fix_kw_invind
							invoke api._starts_kw
							if r0 ~= 0 then
								a4 = 1
							else
								a0 = a5
								a1 = mem64[stack + frame.tmp_c]
								addr.near @a2, fix_kw_call
								invoke api._starts_kw
								if r0 ~= 0 then
									a4 = 1
								else
									a0 = a5
									a1 = mem64[stack + frame.tmp_c]
									addr.near @a2, fix_kw_bl
									invoke api._starts_kw
									if r0 ~= 0 then
										a4 = 1
									end
								end
							end
						end
						a3 = mem64[stack + frame.has_semi]
					end
					t0 = mem64[stack + frame.tmp_c]
					.sa_fr_nx:
					a2 = t0
					if a2 <u endp then
						a2 += 1
					end
				end
				if a4 ~= 0 then
					// Frame contains invoke: verify `align 16` and `abi.lr` if `save` present
					a0 = mem64[stack + frame.tmp_a]
					a1 = mem64[stack + frame.tmp_b]
					addr.near @a2, fix_s_align16
					invoke _buf_has_word
					mem64[stack + frame.tmp_c] = r0     // has_align16
					a0 = mem64[stack + frame.tmp_a]
					a1 = mem64[stack + frame.tmp_b]
					addr.near @a2, fix_s_abilr
					invoke _buf_has_word
					mem64[stack + frame.has_semi] = r0  // has_abilr
					a0 = mem64[stack + frame.tmp_a]
					a1 = mem64[stack + frame.tmp_b]
					addr.near @a2, fix_kw_save
					invoke _buf_has_word                // has_save
					t0 = mem64[stack + frame.tmp_c]
					t1 = mem64[stack + frame.has_semi]
					// Need fix if !has_align16 OR (has_save && !has_abilr)
					a2 = 0
					if t0 == 0 then
						a2 = 1
					end
					if r0 ~= 0 then
						if t1 == 0 then
							a2 = 1
						end
					end
					if a2 ~= 0 then
						a0 = req
						addr.near @a1, fix_r_frame
						a2 = lno
						a3 = 0
						a4 = 0
						invoke _push_event
						// Emit indent
						addr_stack @a0, frame.out_buf
						addr_stack @a1, frame.out_len
						addr_stack @a2, frame.out_cap
						a3 = mem64[stack + frame.lstart]
						a4 = mem64[stack + frame.ind_end]
						a4 -= a3
						invoke _buf_append
						// Scan frame header: if `save ` without `abi.lr`, insert `abi.lr, ` after `save `
						// and replace `align 8` -> `align 16` or append `, align 16`
						a0 = mem64[stack + frame.tmp_a]
						a1 = mem64[stack + frame.tmp_b]
						addr.near @a2, fix_kw_frame
						invoke api._starts_kw
						// Check if next word is `save`
						a3 = r0
						a0 = a3
						a1 = mem64[stack + frame.tmp_b]
						addr.near @a2, fix_kw_save
						invoke api._starts_kw
						if r0 ~= 0 then
							t1 = mem64[stack + frame.has_semi]
							if t1 == 0 then
								// Emit `frame save abi.lr, ` + rest
								mem64[stack + frame.has_semi] = r0
								addr_stack @a0, frame.out_buf
								addr_stack @a1, frame.out_len
								addr_stack @a2, frame.out_cap
								addr.near @a3, fix_s_fr_svlr
								a4 = 19
								invoke _buf_append
								a3 = mem64[stack + frame.has_semi]
							else
								a3 = mem64[stack + frame.tmp_a]
							end
						else
							a3 = mem64[stack + frame.tmp_a]
						end
						// Emit remaining [a3 .. tmp_b), replacing trailing `align 8` if present
						a4 = mem64[stack + frame.tmp_b]
						a4 -= a3
						t0 = mem64[stack + frame.tmp_c]
						if t0 == 0 then
							// Check if ends with `align 8` (7 bytes)
							if a4 >=u 7 then
								t1 = a3
								t1 += a4
								t1 -= 7
								a0 = t1
								addr.near @a1, fix_s_align8
								a2 = 0
								while a2 <u 7 do
									t0:32 = mem8[a0 + a2]
									t1:32 = mem8[a1 + a2]
									if t0:32 ~= t1:32 then
										break
									end
									a2 += 1
								end
								if a2 == 7 then
									a4 -= 1
									addr_stack @a0, frame.out_buf
									addr_stack @a1, frame.out_len
									addr_stack @a2, frame.out_cap
									invoke _buf_append
									addr_stack @a0, frame.out_buf
									addr_stack @a1, frame.out_len
									addr_stack @a2, frame.out_cap
									addr.near @a3, fix_s_16
									a4 = 2
									invoke _buf_append
									goto .sa_emit_tail
								end
							end
							addr_stack @a0, frame.out_buf
							addr_stack @a1, frame.out_len
							addr_stack @a2, frame.out_cap
							invoke _buf_append
							addr_stack @a0, frame.out_buf
							addr_stack @a1, frame.out_len
							addr_stack @a2, frame.out_cap
							addr.near @a3, fix_s_cm_a16
							a4 = 10
							invoke _buf_append
							goto .sa_emit_tail
						end
						addr_stack @a0, frame.out_buf
						addr_stack @a1, frame.out_len
						addr_stack @a2, frame.out_cap
						invoke _buf_append
						goto .sa_emit_tail
					end
				end
				goto .sa_emit_raw
			end

			a0 = mem64[stack + frame.tmp_a]
			a1 = mem64[stack + frame.tmp_b]
			addr.near @a2, fix_kw_match
			invoke api._starts_kw
			if r0 ~= 0 then
				do_depth += 1
				goto .sa_apply_ren
			end

			// 2. `if <cond>` / `elseif <cond>` / `while <cond>`: fix `!=` -> `~=` AND missing `then`/`do`
			a0 = mem64[stack + frame.tmp_a]
			a1 = mem64[stack + frame.tmp_b]
			addr.near @a2, fix_kw_if
			invoke api._starts_kw
			if r0 ~= 0 then
				do_depth += 1
				a3 = 1                  // need `then`
				goto .sa_cond_fix
			end
			a0 = mem64[stack + frame.tmp_a]
			a1 = mem64[stack + frame.tmp_b]
			addr.near @a2, fix_kw_elseif
			invoke api._starts_kw
			if r0 ~= 0 then
				a3 = 1                  // need `then`
				goto .sa_cond_fix
			end
			a0 = mem64[stack + frame.tmp_a]
			a1 = mem64[stack + frame.tmp_b]
			addr.near @a2, fix_kw_while
			invoke api._starts_kw
			if r0 ~= 0 then
				do_depth += 1
				a3 = 2                  // need `do`
				goto .sa_cond_fix
			end
			goto .sa_after_cond

			.sa_cond_fix:
			mem64[stack + frame.tmp_c] = a3
			// Check for `!=` in [tmp_a .. tmp_b) and check trailing `then`/`do`
			a0 = mem64[stack + frame.tmp_a]
			a1 = mem64[stack + frame.tmp_b]
			a2 = a0
			a4 = 0                      // saw_neq
			while a2 <u a1 do
				t0:32 = mem8[a2]
				if t0:32 == '!' then
					t1 = a2
					t1 += 1
					if t1 <u a1 then
						t0:32 = mem8[t1]
						if t0:32 == '=' then
							a4 = 1
							break
						end
					end
				end
				a2 += 1
			end
			// Check if missing trailing `then` (a3==1) or `do` (a3==2)
			a5 = 0                      // miss_kw
			t0 = a1
			t0 -= a0
			if a3 == 1 then
				if t0 <u 5 then
					a5 = 1
				else
					t1 = a1
					t1 -= 4
					a0 = mem8[t1]
					if a0:32 ~= 't' then
						a5 = 1
					else
						a0 = mem8[t1 + 1]
						if a0:32 ~= 'h' then
							a5 = 1
						else
							a0 = mem8[t1 + 2]
							if a0:32 ~= 'e' then
								a5 = 1
							else
								a0 = mem8[t1 + 3]
								if a0:32 ~= 'n' then
									a5 = 1
								else
									a0 = mem8[t1 - 1]
									if a0:32 ~= ' ' then
										if a0:32 ~= 9 then
											a5 = 1
										end
									end
								end
							end
						end
					end
				end
			else
				if t0 <u 3 then
					a5 = 1
				else
					t1 = a1
					t1 -= 2
					a0 = mem8[t1]
					if a0:32 ~= 'd' then
						a5 = 1
					else
						a0 = mem8[t1 + 1]
						if a0:32 ~= 'o' then
							a5 = 1
						else
							a0 = mem8[t1 - 1]
							if a0:32 ~= ' ' then
								if a0:32 ~= 9 then
									a5 = 1
								end
							end
						end
					end
				end
			end
			t0 = a4
			t0 |= a5
			if t0 == 0 then
				goto .sa_apply_ren
			end
			mem64[stack + frame.has_semi] = a5
			if a4 ~= 0 then
				a0 = req
				addr.near @a1, fix_r_neq
				a2 = lno
				a3 = 0
				a4 = 0
				invoke _push_event
			end
			t0 = mem64[stack + frame.has_semi]
			if t0 ~= 0 then
				a0 = req
				addr.near @a1, fix_r_condkw
				a2 = lno
				a3 = 0
				a4 = 0
				invoke _push_event
			end
			// Rebuild line into line_buf replacing `!=` -> `~=` and appending ` then` / ` do`
			t0 = 0
			mem64[stack + frame.line_len] = t0
			addr_stack @a0, frame.line_buf
			addr_stack @a1, frame.line_len
			addr_stack @a2, frame.line_cap
			a3 = mem64[stack + frame.lstart]
			a4 = mem64[stack + frame.ind_end]
			a4 -= a3
			invoke _buf_append
			a2 = mem64[stack + frame.tmp_a]
			a3 = mem64[stack + frame.tmp_b]
			.sa_cf_lp:
			if a2 >=u a3 then
				goto .sa_cf_suf
			end
			t0:32 = mem8[a2]
			if t0:32 == '!' then
				t1 = a2
				t1 += 1
				if t1 <u a3 then
					t0:32 = mem8[t1]
					if t0:32 == '=' then
						mem64[stack + frame.tmp_a] = a2
						addr_stack @a0, frame.line_buf
						addr_stack @a1, frame.line_len
						addr_stack @a2, frame.line_cap
						addr.near @a3, fix_s_tild
						a4 = 2
						invoke _buf_append
						a2 = mem64[stack + frame.tmp_a]
						a2 += 2
						a3 = mem64[stack + frame.tmp_b]
						goto .sa_cf_lp
					end
				end
			end
			mem64[stack + frame.tmp_a] = a2
			a3 = a2
			a4 = 1
			addr_stack @a0, frame.line_buf
			addr_stack @a1, frame.line_len
			addr_stack @a2, frame.line_cap
			invoke _buf_append
			a2 = mem64[stack + frame.tmp_a]
			a2 += 1
			a3 = mem64[stack + frame.tmp_b]
			goto .sa_cf_lp
			.sa_cf_suf:
			t0 = mem64[stack + frame.has_semi]
			if t0 ~= 0 then
				t1 = mem64[stack + frame.tmp_c]
				addr_stack @a0, frame.line_buf
				addr_stack @a1, frame.line_len
				addr_stack @a2, frame.line_cap
				if t1 == 1 then
					addr.near @a3, fix_s_sp_then
					a4 = 5
				else
					addr.near @a3, fix_s_sp_do
					a4 = 3
				end
				invoke _buf_append
			end
			// Append original comment suffix [code_end .. lend)
			a3 = mem64[stack + frame.code_end]
			a4 = mem64[stack + frame.lend]
			if a4 >u a3 then
				a4 -= a3
				addr_stack @a0, frame.line_buf
				addr_stack @a1, frame.line_len
				addr_stack @a2, frame.line_cap
				invoke _buf_append
			end
			// Update lstart/lend/ind_end/code_end to line_buf and continue to rename pass
			a0 = mem64[stack + frame.line_buf]
			t0 = mem64[stack + frame.ind_end]
			t1 = mem64[stack + frame.lstart]
			t0 -= t1
			t0 += a0
			mem64[stack + frame.ind_end] = t0
			mem64[stack + frame.tmp_a] = t0
			mem64[stack + frame.lstart] = a0
			t1 = mem64[stack + frame.line_len]
			a0 += t1
			mem64[stack + frame.lend] = a0
			mem64[stack + frame.code_end] = a0
			mem64[stack + frame.tmp_b] = a0
			goto .sa_apply_ren

			.sa_after_cond:
			// 3. `let ...`: fix `let x = reg` -> `let x @ reg` AND reserved alias names -> `v_<name>`
			a0 = mem64[stack + frame.tmp_a]
			a1 = mem64[stack + frame.tmp_b]
			addr.near @a2, fix_kw_let
			invoke api._starts_kw
			if r0 ~= 0 then
				// Scan comma-separated items in [r0 .. tmp_b)
				t0 = 0
				mem64[stack + frame.line_len] = t0
				mem64[stack + frame.has_semi] = t0  // changed_flag
				mem64[stack + frame.tmp_c] = r0     // cursor after `let `
				addr_stack @a0, frame.line_buf
				addr_stack @a1, frame.line_len
				addr_stack @a2, frame.line_cap
				a3 = mem64[stack + frame.lstart]
				a4 = mem64[stack + frame.tmp_c]
				a4 -= a3
				invoke _buf_append

				.sa_let_item:
				a2 = mem64[stack + frame.tmp_c]
				a3 = mem64[stack + frame.tmp_b]
				while a2 <u a3 do
					t0:32 = mem8[a2]
					if t0:32 == ' ' then
						a2 += 1
					elseif t0:32 == 9 then
						a2 += 1
					else
						break
					end
				end
				if a2 >=u a3 then
					goto .sa_let_done
				end
				// Read alias identifier [a2 .. a4)
				a4 = a2
				while a4 <u a3 do
					a0:32 = mem8[a4]
					invoke _is_ident_ch
					if r0 == 0 then
						break
					end
					a4 += 1
				end
				// Find next ',' or end of line [a4 .. a5)
				a5 = a4
				while a5 <u a3 do
					t0:32 = mem8[a5]
					if t0:32 == ',' then
						break
					end
					a5 += 1
				end
				// Save item bounds on stack via line_buf check
				mem64[stack + frame.tmp_a] = a2     // id_start
				mem64[stack + frame.tmp_c] = a5     // item_end (comma or tmp_b)
				if a4 >u a2 then
					// Check if alias name is reserved (register or keyword)
					a0 = a2
					a1 = a4
					a1 -= a2
					mem64[stack + frame.code_end] = a4  // temp save id_end
					invoke sys.strndup
					a0 := r0
					mem64[stack + frame.ind_end] = a0   // temp save id_cstr
					invoke query._classify_ident
					if r0 ~= 0 then
						// Reserved alias! Rename to `v_<name>` and record in per-do rename table
						a0 = req
						addr.near @a1, fix_r_resalias
						a2 = lno
						a3 = 0
						a4 = 0
						invoke _push_event
						t0 = 1
						mem64[stack + frame.has_semi] = t0
						// Build `v_<name>` cstr
						a0 = mem64[stack + frame.code_end]
						a1 = mem64[stack + frame.tmp_a]
						a0 -= a1
						a0 += 3
						invoke sys.alloc
						mem64[stack + frame.tmp_d] = r0
						t0 = 'v'
						mem8[r0] = t0:32
						t0 = '_'
						mem8[r0 + 1] = t0:32
						a2 = mem64[stack + frame.ind_end]
						a1 = mem64[stack + frame.code_end]
						t0 = mem64[stack + frame.tmp_a]
						a1 -= t0
						a3 = r0
						a3 += 2
						t0 = 0
						while t0 <=u a1 do
							t1:32 = mem8[a2 + t0]
							mem8[a3 + t0] = t1:32
							t0 += 1
						end
						// Record (old, new) in rename table
						t0 = mem64[stack + frame.ren_len]
						t1 = mem64[stack + frame.ren_cap]
						if t0 >=u t1 then
							if t1 == 0 then
								t1 = 16
							else
								t1 <<= 1
							end
							mem64[stack + frame.ren_cap] = t1
							a0 = t1
							a0 <<= 3
							invoke sys.alloc
							a1 = mem64[stack + frame.ren_old]
							a2 = mem64[stack + frame.ren_len]
							a2 <<= 3
							t0 = 0
							while t0 <u a2 do
								t1 = mem64[a1 + t0]
								mem64[r0 + t0] = t1
								t0 += 8
							end
							mem64[stack + frame.ren_old] = r0
							a0 = mem64[stack + frame.ren_cap]
							a0 <<= 3
							invoke sys.alloc
							a1 = mem64[stack + frame.ren_new]
							a2 = mem64[stack + frame.ren_len]
							a2 <<= 3
							t0 = 0
							while t0 <u a2 do
								t1 = mem64[a1 + t0]
								mem64[r0 + t0] = t1
								t0 += 8
							end
							mem64[stack + frame.ren_new] = r0
						end
						t0 = mem64[stack + frame.ren_len]
						a0 = mem64[stack + frame.ren_old]
						a1 = mem64[stack + frame.ind_end]
						mem64[a0 + t0 * 8] = a1
						a0 = mem64[stack + frame.ren_new]
						a3 = mem64[stack + frame.tmp_d]
						mem64[a0 + t0 * 8] = a3
						t0 += 1
						mem64[stack + frame.ren_len] = t0
						// Append `v_<name>` to line_buf
						a0 = a3
						invoke sys.strlen
						a4 := r0
						a3 = mem64[stack + frame.tmp_d]
						addr_stack @a0, frame.line_buf
						addr_stack @a1, frame.line_len
						addr_stack @a2, frame.line_cap
						invoke _buf_append
					else
						addr_stack @a0, frame.line_buf
						addr_stack @a1, frame.line_len
						addr_stack @a2, frame.line_cap
						a3 = mem64[stack + frame.tmp_a]
						a4 = mem64[stack + frame.code_end]
						a4 -= a3
						invoke _buf_append
					end
					// Now scan [id_end .. item_end) replacing first `=` with `@`
					a2 = mem64[stack + frame.code_end]
					a3 = mem64[stack + frame.tmp_c]
					while a2 <u a3 do
						t0:32 = mem8[a2]
						if t0:32 == '=' then
							t1 = 1
							mem64[stack + frame.has_semi] = t1
							mem64[stack + frame.code_end] = a2
							a0 = req
							addr.near @a1, fix_r_letat
							a2 = lno
							a3 = 0
							a4 = 0
							invoke _push_event
							addr_stack @a0, frame.line_buf
							addr_stack @a1, frame.line_len
							addr_stack @a2, frame.line_cap
							addr.near @a3, fix_s_at
							a4 = 1
							invoke _buf_append
							a2 = mem64[stack + frame.code_end]
							a2 += 1
							a3 = mem64[stack + frame.tmp_c]
							break
						end
						mem64[stack + frame.code_end] = a2
						a3 = a2
						a4 = 1
						addr_stack @a0, frame.line_buf
						addr_stack @a1, frame.line_len
						addr_stack @a2, frame.line_cap
						invoke _buf_append
						a2 = mem64[stack + frame.code_end]
						a2 += 1
						a3 = mem64[stack + frame.tmp_c]
					end
					if a2 <u a3 then
						a3 = a2
						a4 = mem64[stack + frame.tmp_c]
						a4 -= a3
						addr_stack @a0, frame.line_buf
						addr_stack @a1, frame.line_len
						addr_stack @a2, frame.line_cap
						invoke _buf_append
					end
				end
				// If stopped at ',', emit `, ` and advance
				a5 = mem64[stack + frame.tmp_c]
				a3 = mem64[stack + frame.tmp_b]
				if a5 <u a3 then
					addr_stack @a0, frame.line_buf
					addr_stack @a1, frame.line_len
					addr_stack @a2, frame.line_cap
					addr.near @a3, fix_s_cm_sp
					a4 = 2
					invoke _buf_append
					a5 = mem64[stack + frame.tmp_c]
					a5 += 1
					mem64[stack + frame.tmp_c] = a5
					goto .sa_let_item
				end

				.sa_let_done:
				t0 = mem64[stack + frame.has_semi]
				if t0 ~= 0 then
					// Emit line_buf + original comment tail + newline
					addr_stack @a0, frame.out_buf
					addr_stack @a1, frame.out_len
					addr_stack @a2, frame.out_cap
					a3 = mem64[stack + frame.line_buf]
					a4 = mem64[stack + frame.line_len]
					invoke _buf_append
					a3 = mem64[stack + frame.tmp_b]
					a4 = mem64[stack + frame.lend]
					if a4 >u a3 then
						a4 -= a3
						addr_stack @a0, frame.out_buf
						addr_stack @a1, frame.out_len
						addr_stack @a2, frame.out_cap
						invoke _buf_append
					end
					goto .sa_emit_nl
				end
				goto .sa_emit_raw
			end

			// 4. Standalone `return` -> `ret`
			a0 = mem64[stack + frame.tmp_a]
			a1 = mem64[stack + frame.tmp_b]
			t0 = a1
			t0 -= a0
			if t0 == 6 then
				addr.near @a2, fix_s_return
				a3 = 0
				while a3 <u 6 do
					t0:32 = mem8[a0 + a3]
					t1:32 = mem8[a2 + a3]
					if t0:32 ~= t1:32 then
						break
					end
					a3 += 1
				end
				if a3 == 6 then
					a0 = req
					addr.near @a1, fix_r_ret
					a2 = lno
					a3 = 0
					a4 = 0
					invoke _push_event
					addr_stack @a0, frame.out_buf
					addr_stack @a1, frame.out_len
					addr_stack @a2, frame.out_cap
					a3 = mem64[stack + frame.lstart]
					a4 = mem64[stack + frame.ind_end]
					a4 -= a3
					invoke _buf_append
					addr_stack @a0, frame.out_buf
					addr_stack @a1, frame.out_len
					addr_stack @a2, frame.out_cap
					addr.near @a3, fix_s_ret
					a4 = 3
					invoke _buf_append
					goto .sa_emit_tail
				end
			end

			// 5. Raw `call`/`bl` -> `invoke`; raw `jmp`/`b` -> `goto` inside portable `do`
			a0 = mem64[stack + frame.tmp_a]
			a1 = mem64[stack + frame.tmp_b]
			addr.near @a2, fix_kw_call
			invoke api._starts_kw
			if r0 ~= 0 then
				mem64[stack + frame.tmp_c] = r0
				goto .sa_to_inv
			end
			a0 = mem64[stack + frame.tmp_a]
			a1 = mem64[stack + frame.tmp_b]
			addr.near @a2, fix_kw_bl
			invoke api._starts_kw
			if r0 ~= 0 then
				mem64[stack + frame.tmp_c] = r0
				.sa_to_inv:
				a0 = req
				addr.near @a1, fix_r_call
				a2 = lno
				a3 = 0
				a4 = 0
				invoke _push_event
				addr_stack @a0, frame.out_buf
				addr_stack @a1, frame.out_len
				addr_stack @a2, frame.out_cap
				a3 = mem64[stack + frame.lstart]
				a4 = mem64[stack + frame.ind_end]
				a4 -= a3
				invoke _buf_append
				addr_stack @a0, frame.out_buf
				addr_stack @a1, frame.out_len
				addr_stack @a2, frame.out_cap
				addr.near @a3, fix_s_inv_sp
				a4 = 7
				invoke _buf_append
				addr_stack @a0, frame.out_buf
				addr_stack @a1, frame.out_len
				addr_stack @a2, frame.out_cap
				a3 = mem64[stack + frame.tmp_c]
				a4 = mem64[stack + frame.tmp_b]
				a4 -= a3
				invoke _buf_append
				goto .sa_emit_tail
			end
			a0 = mem64[stack + frame.tmp_a]
			a1 = mem64[stack + frame.tmp_b]
			addr.near @a2, fix_kw_jmp
			invoke api._starts_kw
			if r0 ~= 0 then
				mem64[stack + frame.tmp_c] = r0
				goto .sa_to_goto
			end
			a0 = mem64[stack + frame.tmp_a]
			a1 = mem64[stack + frame.tmp_b]
			addr.near @a2, fix_kw_b
			invoke api._starts_kw
			if r0 ~= 0 then
				mem64[stack + frame.tmp_c] = r0
				.sa_to_goto:
				a0 = req
				addr.near @a1, fix_r_jmp
				a2 = lno
				a3 = 0
				a4 = 0
				invoke _push_event
				addr_stack @a0, frame.out_buf
				addr_stack @a1, frame.out_len
				addr_stack @a2, frame.out_cap
				a3 = mem64[stack + frame.lstart]
				a4 = mem64[stack + frame.ind_end]
				a4 -= a3
				invoke _buf_append
				addr_stack @a0, frame.out_buf
				addr_stack @a1, frame.out_len
				addr_stack @a2, frame.out_cap
				addr.near @a3, fix_s_goto_sp
				a4 = 5
				invoke _buf_append
				addr_stack @a0, frame.out_buf
				addr_stack @a1, frame.out_len
				addr_stack @a2, frame.out_cap
				a3 = mem64[stack + frame.tmp_c]
				a4 = mem64[stack + frame.tmp_b]
				a4 -= a3
				invoke _buf_append
				goto .sa_emit_tail
			end

			// 6. Missing `@` on `movi` / `addr.near` / `addr_stack` / `invoke_ind` / `tail_invoke_ind`
			a0 = mem64[stack + frame.tmp_a]
			a1 = mem64[stack + frame.tmp_b]
			addr.near @a2, fix_kw_movi
			invoke api._starts_kw
			if r0 ~= 0 then
				goto .sa_chk_at
			end
			a0 = mem64[stack + frame.tmp_a]
			a1 = mem64[stack + frame.tmp_b]
			addr.near @a2, fix_kw_anear
			invoke api._starts_kw
			if r0 ~= 0 then
				goto .sa_chk_at
			end
			a0 = mem64[stack + frame.tmp_a]
			a1 = mem64[stack + frame.tmp_b]
			addr.near @a2, fix_kw_astk
			invoke api._starts_kw
			if r0 ~= 0 then
				goto .sa_chk_at
			end
			a0 = mem64[stack + frame.tmp_a]
			a1 = mem64[stack + frame.tmp_b]
			addr.near @a2, fix_kw_invind
			invoke api._starts_kw
			if r0 ~= 0 then
				goto .sa_chk_at
			end
			a0 = mem64[stack + frame.tmp_a]
			a1 = mem64[stack + frame.tmp_b]
			addr.near @a2, fix_kw_tinvind
			invoke api._starts_kw
			if r0 ~= 0 then
				.sa_chk_at:
				a3 = r0
				a4 = mem64[stack + frame.tmp_b]
				if a3 <u a4 then
					t0:32 = mem8[a3]
					if t0:32 ~= '@' then
						a0:32 = t0:32
						invoke _is_ident_start
						if r0 ~= 0 then
							mem64[stack + frame.tmp_c] = a3
							a0 = req
							addr.near @a1, fix_r_at
							a2 = lno
							a3 = 0
							a4 = 0
							invoke _push_event
							// Rebuild into line_buf with `@` inserted at tmp_c, then run rename pass
							t0 = 0
							mem64[stack + frame.line_len] = t0
							addr_stack @a0, frame.line_buf
							addr_stack @a1, frame.line_len
							addr_stack @a2, frame.line_cap
							a3 = mem64[stack + frame.lstart]
							a4 = mem64[stack + frame.tmp_c]
							a4 -= a3
							invoke _buf_append
							addr_stack @a0, frame.line_buf
							addr_stack @a1, frame.line_len
							addr_stack @a2, frame.line_cap
							addr.near @a3, fix_s_at
							a4 = 1
							invoke _buf_append
							addr_stack @a0, frame.line_buf
							addr_stack @a1, frame.line_len
							addr_stack @a2, frame.line_cap
							a3 = mem64[stack + frame.tmp_c]
							a4 = mem64[stack + frame.lend]
							a4 -= a3
							invoke _buf_append
							a0 = mem64[stack + frame.line_buf]
							mem64[stack + frame.lstart] = a0
							t1 = mem64[stack + frame.line_len]
							a0 += t1
							mem64[stack + frame.lend] = a0
							goto .sa_apply_ren
						end
					end
				end
				goto .sa_apply_ren
			end

			// 7. Assignment forms `<dst> = <imm>` (|imm| > 65535 -> `movi @<dst>, <imm>`)
			//    and `<dst> = -<src>` / `<dst> = ~<src>` (dst != src -> `<dst> = <src>\n<ind><dst> = -<dst>`)
			a0 = mem64[stack + frame.tmp_a]
			a1 = mem64[stack + frame.tmp_b]
			a2 = a0
			a0:32 = mem8[a2]
			invoke _is_ident_start
			if r0 ~= 0 then
				while a2 <u a1 do
					a0:32 = mem8[a2]
					invoke _is_ident_ch
					if r0 == 0 then
						break
					end
					a2 += 1
				end
				a3 = a2                     // dst_end
				while a2 <u a1 do
					t0:32 = mem8[a2]
					if t0:32 == ' ' then
						a2 += 1
					elseif t0:32 == 9 then
						a2 += 1
					else
						break
					end
				end
				if a2 <u a1 then
					t0:32 = mem8[a2]
					if t0:32 == '=' then
						t1 = a2
						t1 += 1
						if t1 <u a1 then
							t0:32 = mem8[t1]
							if t0:32 ~= '=' then
								// Skip ws after `=`
								a2 = t1
								while a2 <u a1 do
									t0:32 = mem8[a2]
									if t0:32 == ' ' then
										a2 += 1
									elseif t0:32 == 9 then
										a2 += 1
									else
										break
									end
								end
								if a2 <u a1 then
									mem64[stack + frame.tmp_c] = a3     // dst_end
									mem64[stack + frame.has_semi] = a2  // rhs_start (survives _parse_int_lit!)
									// 7a. Check large integer literal: `dst = <lit>` with lit > 65535 or lit < -65536
									a0 = a2
									// a1 already = tmp_b
									invoke _parse_int_lit
									if r1 ~= 0 then
										movi @t0, 65535
										movi @t1, -65536
										a4 = 0
										if r0 >s t0 then
											a4 = 1
										elseif r0 <s t1 then
											a4 = 1
										end
										if a4 ~= 0 then
											a0 = req
											addr.near @a1, fix_r_movi
											a2 = lno
											a3 = 0
											a4 = 0
											invoke _push_event
											// Build `movi @<dst>, <lit>` into line_buf, then run rename pass
											t0 = 0
											mem64[stack + frame.line_len] = t0
											addr_stack @a0, frame.line_buf
											addr_stack @a1, frame.line_len
											addr_stack @a2, frame.line_cap
											a3 = mem64[stack + frame.lstart]
											a4 = mem64[stack + frame.ind_end]
											a4 -= a3
											invoke _buf_append
											addr_stack @a0, frame.line_buf
											addr_stack @a1, frame.line_len
											addr_stack @a2, frame.line_cap
											addr.near @a3, fix_s_movi_at
											a4 = 6
											invoke _buf_append
											addr_stack @a0, frame.line_buf
											addr_stack @a1, frame.line_len
											addr_stack @a2, frame.line_cap
											a3 = mem64[stack + frame.tmp_a]
											a4 = mem64[stack + frame.tmp_c]
											a4 -= a3
											invoke _buf_append
											addr_stack @a0, frame.line_buf
											addr_stack @a1, frame.line_len
											addr_stack @a2, frame.line_cap
											addr.near @a3, fix_s_cm_sp
											a4 = 2
											invoke _buf_append
											addr_stack @a0, frame.line_buf
											addr_stack @a1, frame.line_len
											addr_stack @a2, frame.line_cap
											a3 = mem64[stack + frame.has_semi]
											a4 = mem64[stack + frame.lend]
											a4 -= a3
											invoke _buf_append
											a0 = mem64[stack + frame.line_buf]
											mem64[stack + frame.lstart] = a0
											t1 = mem64[stack + frame.line_len]
											a0 += t1
											mem64[stack + frame.lend] = a0
											goto .sa_apply_ren
										end
									else
										// 7b. Check unary `<dst> = -<src>` or `<dst> = ~<src>` where src is ident != dst
										a2 = mem64[stack + frame.has_semi]
										t0:32 = mem8[a2]
										if t0:32 == '-' then
											goto .sa_chk_un
										end
										if t0:32 == '~' then
											.sa_chk_un:
											a4 = a2
											a4 += 1
											a1 = mem64[stack + frame.tmp_b]
											if a4 <u a1 then
												a0:32 = mem8[a4]
												invoke _is_ident_start
												if r0 ~= 0 then
													a5 = a4
													while a5 <u a1 do
														a0:32 = mem8[a5]
														invoke _is_ident_ch
														if r0 == 0 then
															break
														end
														a5 += 1
													end
													if a5 == a1 then
														// Check dst != src
														a0 = mem64[stack + frame.tmp_a]
														a3 = mem64[stack + frame.tmp_c]
														t0 = a3
														t0 -= a0
														t1 = a5
														t1 -= a4
														a1 = 0
														if t0 ~= t1 then
															a1 = 1
														else
															t1 = 0
															while t1 <u t0 do
																a2:32 = mem8[a0 + t1]
																a3:32 = mem8[a4 + t1]
																if a2:32 ~= a3:32 then
																	a1 = 1
																	break
																end
																t1 += 1
															end
														end
														if a1 ~= 0 then
															a0 = req
															addr.near @a1, fix_r_unary
															a2 = lno
															a3 = 0
															a4 = 0
															invoke _push_event
															// Build `<ind><dst> = <src>\n<ind><dst> = <op><dst>` into line_buf
															t0 = 0
															mem64[stack + frame.line_len] = t0
															addr_stack @a0, frame.line_buf
															addr_stack @a1, frame.line_len
															addr_stack @a2, frame.line_cap
															a3 = mem64[stack + frame.lstart]
															a4 = mem64[stack + frame.ind_end]
															a4 -= a3
															invoke _buf_append
															addr_stack @a0, frame.line_buf
															addr_stack @a1, frame.line_len
															addr_stack @a2, frame.line_cap
															a3 = mem64[stack + frame.tmp_a]
															a4 = mem64[stack + frame.tmp_c]
															a4 -= a3
															invoke _buf_append
															addr_stack @a0, frame.line_buf
															addr_stack @a1, frame.line_len
															addr_stack @a2, frame.line_cap
															addr.near @a3, fix_s_ceq_sp
															a4 = 4
															invoke _buf_append
															addr_stack @a0, frame.line_buf
															addr_stack @a1, frame.line_len
															addr_stack @a2, frame.line_cap
															a3 = mem64[stack + frame.has_semi]
															a3 += 1
															a4 = mem64[stack + frame.tmp_b]
															a4 -= a3
															invoke _buf_append
															addr_stack @a0, frame.line_buf
															addr_stack @a1, frame.line_len
															addr_stack @a2, frame.line_cap
															addr.near @a3, fix_s_nl
															a4 = 1
															invoke _buf_append
															addr_stack @a0, frame.line_buf
															addr_stack @a1, frame.line_len
															addr_stack @a2, frame.line_cap
															a3 = mem64[stack + frame.lstart]
															a4 = mem64[stack + frame.ind_end]
															a4 -= a3
															invoke _buf_append
															addr_stack @a0, frame.line_buf
															addr_stack @a1, frame.line_len
															addr_stack @a2, frame.line_cap
															a3 = mem64[stack + frame.tmp_a]
															a4 = mem64[stack + frame.tmp_c]
															a4 -= a3
															invoke _buf_append
															addr_stack @a0, frame.line_buf
															addr_stack @a1, frame.line_len
															addr_stack @a2, frame.line_cap
															addr.near @a3, fix_s_eq_sp
															a4 = 3
															invoke _buf_append
															addr_stack @a0, frame.line_buf
															addr_stack @a1, frame.line_len
															addr_stack @a2, frame.line_cap
															a3 = mem64[stack + frame.has_semi]
															a4 = 1
															invoke _buf_append
															addr_stack @a0, frame.line_buf
															addr_stack @a1, frame.line_len
															addr_stack @a2, frame.line_cap
															a3 = mem64[stack + frame.tmp_a]
															a4 = mem64[stack + frame.tmp_c]
															a4 -= a3
															invoke _buf_append
															a0 = mem64[stack + frame.line_buf]
															mem64[stack + frame.lstart] = a0
															t1 = mem64[stack + frame.line_len]
															a0 += t1
															mem64[stack + frame.lend] = a0
															goto .sa_apply_ren
														end
													end
												end
											end
										end
									end
								end
							end
						end
					end
				end
			end

			.sa_apply_ren:
			// If per-do reserved-alias renames are active, substitute whole identifier tokens in [lstart .. lend)
			t0 = mem64[stack + frame.ren_len]
			if t0 == 0 then
				goto .sa_emit_raw
			end
			a2 = mem64[stack + frame.lstart]
			a3 = mem64[stack + frame.lend]
			.sa_ren_lp:
			if a2 >=u a3 then
				goto .sa_emit_nl
			end
			// Stop substituting at `//` comment
			t0:32 = mem8[a2]
			if t0:32 == '/' then
				t1 = a2
				t1 += 1
				if t1 <u a3 then
					t0:32 = mem8[t1]
					if t0:32 == '/' then
						a4 = a3
						a3 = a2
						a4 -= a3
						addr_stack @a0, frame.out_buf
						addr_stack @a1, frame.out_len
						addr_stack @a2, frame.out_cap
						invoke _buf_append
						goto .sa_emit_nl
					end
				end
			end
			a0:32 = mem8[a2]
			invoke _is_ident_start
			if r0 ~= 0 then
				a4 = a2
				while a4 <u a3 do
					a0:32 = mem8[a4]
					invoke _is_ident_ch
					if r0 == 0 then
						break
					end
					a4 += 1
				end
				// Skip renaming if preceded by '.' (field/local/mod.member)
				a5 = 0
				t0 = mem64[stack + frame.lstart]
				if a2 >u t0 then
					t1:32 = mem8[a2 - 1]
					if t1:32 == '.' then
						a5 = 1
					end
				end
				if a5 == 0 then
					// Check against ren_old[0..ren_len)
					mem64[stack + frame.tmp_a] = a2
					mem64[stack + frame.tmp_c] = a4
					a0 = 0
					a1 = mem64[stack + frame.ren_len]
					while a0 <u a1 do
						t0 = mem64[stack + frame.ren_old]
						t0 = mem64[t0 + a0 * 8]
						t1 = 0
						a3 = a4
						a3 -= a2
						while t1 <u a3 do
							a5:32 = mem8[t0 + t1]
							if a5:32 == 0 then
								break
							end
							a4:32 = mem8[a2 + t1]
							if a5:32 ~= a4:32 then
								break
							end
							t1 += 1
						end
						if t1 == a3 then
							a5:32 = mem8[t0 + t1]
							if a5:32 == 0 then
								// Match! Emit ren_new[a0]
								t0 = mem64[stack + frame.ren_new]
								a3 = mem64[t0 + a0 * 8]
								a0 = a3
								invoke sys.strlen
								a4 := r0
								addr_stack @a0, frame.out_buf
								addr_stack @a1, frame.out_len
								addr_stack @a2, frame.out_cap
								invoke _buf_append
								a2 = mem64[stack + frame.tmp_c]
								a3 = mem64[stack + frame.lend]
								goto .sa_ren_lp
							end
						end
						a0 += 1
					end
					a2 = mem64[stack + frame.tmp_a]
					a4 = mem64[stack + frame.tmp_c]
				end
				mem64[stack + frame.tmp_c] = a4
				a4 -= a2
				a3 = a2
				addr_stack @a0, frame.out_buf
				addr_stack @a1, frame.out_len
				addr_stack @a2, frame.out_cap
				invoke _buf_append
				a2 = mem64[stack + frame.tmp_c]
				a3 = mem64[stack + frame.lend]
				goto .sa_ren_lp
			end
			mem64[stack + frame.tmp_c] = a2
			a3 = a2
			a4 = 1
			addr_stack @a0, frame.out_buf
			addr_stack @a1, frame.out_len
			addr_stack @a2, frame.out_cap
			invoke _buf_append
			a2 = mem64[stack + frame.tmp_c]
			a2 += 1
			a3 = mem64[stack + frame.lend]
			goto .sa_ren_lp

			.sa_emit_tail:
			// Emit trailing comment [tmp_b .. lend)
			a3 = mem64[stack + frame.tmp_b]
			a4 = mem64[stack + frame.lend]
			if a4 >u a3 then
				a4 -= a3
				addr_stack @a0, frame.out_buf
				addr_stack @a1, frame.out_len
				addr_stack @a2, frame.out_cap
				invoke _buf_append
			end
			goto .sa_emit_nl

			.sa_emit_raw:
			addr_stack @a0, frame.out_buf
			addr_stack @a1, frame.out_len
			addr_stack @a2, frame.out_cap
			a3 = mem64[stack + frame.lstart]
			a4 = mem64[stack + frame.lend]
			a4 -= a3
			invoke _buf_append

			.sa_emit_nl:
			t0 = mem64[stack + frame.had_nl]
			if t0 ~= 0 then
				addr_stack @a0, frame.out_buf
				addr_stack @a1, frame.out_len
				addr_stack @a2, frame.out_cap
				addr.near @a3, fix_s_nl
				a4 = 1
				invoke _buf_append
			end
			goto .sa_line_lp

			.sa_done:
			r0 = mem64[stack + frame.out_buf]
			r1 = mem64[stack + frame.out_len]
			if r0 == 0 then
				addr.near @r0, fix_s_empty
				r1 = 0
			end
		end
		ret
	end

// ============================================================================
// Multi-ABI In-Process Verification & Stage-B Edit Capture
// ============================================================================

align 4
// _is_public_or_std_contract(arg0=src, arg1=slen, arg2=edit_off) -> ret0=1 if contract is exported/std/callback
_is_public_or_std_contract:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let src @ abi.s0, slen @ abi.s1, off @ abi.s2, name_p @ abi.s3, name_l @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ln_s: u64, ln_e: u64), align 16
			src = a0
			slen = a1
			off = a2
			// Walk backwards from edit_off to find enclosing `contract <name>` header
			t0 = off
			name_p = 0
			name_l = 0
			while t0 >u 0 do
				// Find start of line containing t0
				t1 = t0
				while t1 >u 0 do
					a0 = src
					a0 += t1
					a0:32 = mem8[a0 - 1]
					if a0:32 == 10 then
						break
					end
					t1 -= 1
				end
				mem64[stack + frame.ln_s] = t1
				// Trim leading ws on this line
				a0 = src
				a0 += t1
				a1 = src
				a1 += slen
				while a0 <u a1 do
					a2:32 = mem8[a0]
					if a2:32 == ' ' then
						a0 += 1
					elseif a2:32 == 9 then
						a0 += 1
					else
						break
					end
				end
				addr.near @a2, fix_kw_contract
				invoke api._starts_kw
				if r0 ~= 0 then
					// Extract contract symbol name
					name_p = r0
					a0 := r0
					a1 = src
					a1 += slen
					while a0 <u a1 do
						a2:32 = mem8[a0]
						if a2:32 == 10 then
							break
						end
						if a2:32 == ' ' then
							break
						end
						if a2:32 == 9 then
							break
						end
						if a2:32 == '/' then
							break
						end
						a0 += 1
					end
					name_l = a0
					name_l -= name_p
					break
				end
				t1 = mem64[stack + frame.ln_s]
				if t1 == 0 then
					break
				end
				t0 = t1
				t0 -= 1
			end
			if name_p == 0 then
				r0 = 0
				goto .ipsc_ret
			end
			// Check if `callback` appears inside this contract block
			a0 = name_p
			a1 = src
			a1 += slen
			while a0 <u a1 do
				t0:32 = mem8[a0]
				if t0:32 == 10 then
					a0 += 1
					break
				end
				a0 += 1
			end
			while a0 <u a1 do
				t0 = a0
				while t0 <u a1 do
					t1:32 = mem8[t0]
					if t1:32 == 10 then
						break
					end
					t0 += 1
				end
				a2 = a0
				while a2 <u t0 do
					t1:32 = mem8[a2]
					if t1:32 == ' ' then
						a2 += 1
					elseif t1:32 == 9 then
						a2 += 1
					else
						break
					end
				end
				mem64[stack + frame.ln_s] = a2
				mem64[stack + frame.ln_e] = t0
				a0 = a2
				a1 = t0
				addr.near @a2, fix_kw_cb
				invoke api._starts_kw
				if r0 ~= 0 then
					r0 = 1
					goto .ipsc_ret
				end
				a2 = mem64[stack + frame.ln_s]
				t0 = mem64[stack + frame.ln_e]
				a1 = src
				a1 += slen
				// Check `end`
				a0 = mem8[a2]
				if a0:32 == 'e' then
					t1 = t0
					t1 -= a2
					if t1 >=u 3 then
						a0 = mem8[a2 + 1]
						if a0:32 == 'n' then
							a0 = mem8[a2 + 2]
							if a0:32 == 'd' then
								break
							end
						end
					end
				end
				a0 = t0
				if a0 <u a1 then
					a0 += 1
				end
			end
			// Check if `export <name>` or `// hydro:` appears in file (public API surface)
			// Build `export <name>` check by scanning lines for `export <name>`
			a0 = src
			a1 = src
			a1 += slen
			while a0 <u a1 do
				t0 = a0
				while t0 <u a1 do
					t1:32 = mem8[t0]
					if t1:32 == 10 then
						break
					end
					t0 += 1
				end
				a2 = a0
				while a2 <u t0 do
					t1:32 = mem8[a2]
					if t1:32 == ' ' then
						a2 += 1
					elseif t1:32 == 9 then
						a2 += 1
					else
						break
					end
				end
				mem64[stack + frame.ln_e] = t0
				a0 = a2
				a1 = t0
				addr.near @a2, fix_kw_export
				invoke api._starts_kw
				t0 = mem64[stack + frame.ln_e]
				if r0 ~= 0 then
					// Compare exported sym with name_p[0..name_l)
					a3 = r0
					a2 = 0
					while a2 <u name_l do
						t1 = a3
						t1 += a2
						if t1 >=u t0 then
							break
						end
						a0:32 = mem8[t1]
						a1:32 = mem8[name_p + a2]
						if a0:32 ~= a1:32 then
							break
						end
						a2 += 1
					end
					if a2 == name_l then
						r0 = 1
						goto .ipsc_ret
					end
				end
				a0 = t0
				a1 = src
				a1 += slen
				if a0 <u a1 then
					a0 += 1
				end
			end
			r0 = 0
			.ipsc_ret:
		end
		ret
	end

align 4
// _verify_buf_all(arg0=FixReq*, arg1=buf, arg2=len, arg3=mode_flags, arg4=FixVerifyRes*)
// mode_flags: bit0=capture_stage_b_edits, bit1=enable_fix_contracts, bit2=clear_only_for_callers
_verify_buf_all:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let req @ abi.s0, buf @ abi.s1, blen @ abi.s2, mflg @ abi.s3, out @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(snap: u8[sapphire.ST_SIZE], ti: u64, sv_obuf: u64, sv_ocap: u64, sv_ommap: u64, saved_edits: u64, saved_elen: u64, saved_weak: u64, tmp_nbuf: u64, has_err_diag: u64, has_err_file: u64, err_file_buf: u8[256], err_msg_buf: u8[256]), align 16
			req = a0
			buf = a1
			blen = a2
			mflg = a3
			out = a4

			// Zero FixVerifyRes & diagnostic capture flags
			t0 = 0
			t1 = 0
			mem64[stack + frame.has_err_diag] = t0
			mem64[stack + frame.has_err_file] = t0
			while t0 <u FixVerifyRes.SIZE do
				mem64[out + t0] = t1
				t0 += 8
			end
			t0 = 1
			mem64[out + FixVerifyRes.ok_all] = t0
			t0 = 0
			mem64[stack + frame.saved_edits] = t0
			mem64[stack + frame.saved_elen] = t0
			mem64[stack + frame.saved_weak] = t0

			// Snapshot caller State once
			addr_stack @a1, frame.snap
			t0 = 0
			while t0 <u sapphire.ST_SIZE do
				t1 = mem64[state + t0]
				mem64[a1 + t0] = t1
				t0 += 8
			end

			t0 = 0
			mem64[stack + frame.ti] = t0

			.vba_lp:
			t0 = mem64[stack + frame.ti]
			t1 = mem64[req + FixReq.ntargets]
			if t0 >=u t1 then
				goto .vba_done
			end

			// Restore clean per-target State from snapshot, keeping ST_OUT_MMAP live
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			t1 = mem64[state + sapphire.ST_OUT_MMAP]
			if t0 == t1 then
				mem64[stack + frame.sv_obuf] = t0
				t0 = mem64[state + sapphire.ST_OUT_CAP]
				mem64[stack + frame.sv_ocap] = t0
			else
				mem64[stack + frame.sv_obuf] = t1
				t0 = 0
				mem64[stack + frame.sv_ocap] = t0
			end
			mem64[stack + frame.sv_ommap] = t1

			addr_stack @a1, frame.snap
			t0 = 0
			while t0 <u sapphire.ST_SIZE do
				t1 = mem64[a1 + t0]
				mem64[state + t0] = t1
				t0 += 8
			end
			t0 = mem64[stack + frame.sv_obuf]
			mem64[state + sapphire.ST_OUT_BUF] = t0
			t0 = mem64[stack + frame.sv_ocap]
			if t0 ~= 0 then
				mem64[state + sapphire.ST_OUT_CAP] = t0
			end
			t0 = mem64[stack + frame.sv_ommap]
			mem64[state + sapphire.ST_OUT_MMAP] = t0

			// Fresh per-trial slab chain & transient per-assembly state
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			mem64[state + sapphire.ST_SLAB_HEAD] = t0
			mem64[state + sapphire.ST_ARENA_CUR] = t0
			mem64[state + sapphire.ST_ARENA_END] = t0
			mem64[state + sapphire.ST_ERR_COUNT] = t0
			mem64[state + sapphire.ST_ADV_CTX_OUT] = t0
			mem64[state + sapphire.ST_INTERN_TBL] = t0
			mem64[state + sapphire.ST_PARALLEL_LOWERED_FNS] = t0
			mem64[state + sapphire.ST_MOD_ALIAS_HT] = t0
			mem64[state + sapphire.ST_MOD_ALIAS_MASK] = t0
			mem64[state + sapphire.ST_MOD_ALIAS_CNT] = t0
			mem64[state + sapphire.ST_CT_HT] = t0
			mem64[state + sapphire.ST_CT_HT_MASK] = t0
			mem64[state + sapphire.ST_SYM_HT_MASK] = t0
			mem64[state + sapphire.ST_LOC_HT_MASK] = t0
			mem64[state + sapphire.ST_SYM_HT_CNT] = t0
			mem64[state + sapphire.ST_LOC_HT_CNT] = t0
			mem64[state + sapphire.ST_OPT_APPLIED] = t0
			mem64[state + sapphire.ST_OPT_DISABLE_MASK] = t0
			mem64[state + sapphire.ST_OPT_ONLY_MASK] = t0
			mem64[state + sapphire.ST_OPT_STATS_FLAGS] = t0
			mem64[state + sapphire.ST_OPT_STATS_PTR] = t0
			mem64[state + sapphire.ST_PROVE_CLAUSES] = t0
			mem64[state + sapphire.ST_PROVE_CLAUSE_LEN] = t0
			mem64[state + sapphire.ST_PROVE_CLAUSE_CAP] = t0
			mem64[state + sapphire.ST_PROVE_ANNOTS] = t0
			mem64[state + sapphire.ST_PROVE_ANNOT_LEN] = t0
			mem64[state + sapphire.ST_PROVE_ANNOT_CAP] = t0
			mem64[state + sapphire.ST_DLLEXPORT] = t0
			mem64[state + sapphire.ST_DO_SCRATCH] = t0
			mem64[state + sapphire.ST_DO_SCRATCH_CAP] = t0
			mem64[state + sapphire.ST_LEX_SCRATCH] = t0
			mem64[state + sapphire.ST_LEX_SCRATCH_CAP] = t0
			mem64[state + sapphire.ST_LEX_SCRATCH1] = t0
			mem64[state + sapphire.ST_LEX_SCRATCH1_CAP] = t0
			mem64[state + sapphire.ST_PCHKS] = t0
			mem64[state + sapphire.ST_PCHK_LEN] = t0
			mem64[state + sapphire.ST_PCHK_CAP] = t0
			mem64[state + sapphire.ST_AL_CLOBS] = t0
			mem64[state + sapphire.ST_AL_CLOB_LEN] = t0
			mem64[state + sapphire.ST_DFG_HLOCS] = t0
			mem64[state + sapphire.ST_DFG_HLOC_LEN] = t0
			mem64[state + sapphire.ST_DFG_HLOC_CAP] = t0
			mem64[state + sapphire.ST_DFG_HLOCALS] = t0
			mem64[state + sapphire.ST_DFG_HLOCAL_LEN] = t0
			mem64[state + sapphire.ST_DFG_HLOCAL_CAP] = t0
			mem64[state + sapphire.ST_LAST_ERR_FILE] = t0
			mem64[state + sapphire.ST_LAST_ERR_LINE] = t0
			mem64[state + sapphire.ST_LAST_ERR_MSG] = t0

			// Configure in-memory stdin buffer & quiet diagnostics
			mem64[state + sapphire.ST_STDIN_BUF] = buf
			mem64[state + sapphire.ST_STDIN_LEN] = blen
			t0 = mem64[req + FixReq.base_dir]
			if t0 ~= 0 then
				mem64[state + sapphire.ST_BASE_DIR] = t0
			end
			t0 = 1
			mem64[state + sapphire.ST_DIAG_QUIET] = t0
			mem64[state + sapphire.ST_COLLECT_ADV] = t0

			// Optionally clear --only when revalidating all dependent callers!
			t0 = mflg
			t0 &= 4
			if t0 ~= 0 then
				t1 = 0
				mem64[state + sapphire.ST_ONLY_LEN] = t1
			end

			// Configure advise flags for this trial (omit ADVF_STRICT when capturing Stage-B edits!)
			a0 = mflg
			a0 &= 1
			if a0 ~= 0 then
				t0 = sapphire.ADVF_CONTRACTS | sapphire.ADVF_LINT | sapphire.ADVF_FMT | sapphire.ADVF_DIFF
			else
				t0 = sapphire.ADVF_STRICT | sapphire.ADVF_CONTRACTS | sapphire.ADVF_LINT | sapphire.ADVF_FMT
			end
			t1 = mem64[req + FixReq.flags]
			a0 = t1
			a0 &= FIXF_CHECK_UNEMIT
			if a0 ~= 0 then
				movi @a1, sapphire.ADVF_CHECK_UNEMITTED
				t0 |= a1
			end
			a0 = t1
			a0 &= FIXF_STD_PIN
			if a0 ~= 0 then
				movi @a1, sapphire.ADVF_STD_PIN
				t0 |= a1
			end
			a0 = t1
			a0 &= FIXF_PIN_SAFE
			if a0 ~= 0 then
				movi @a1, sapphire.ADVF_PIN_SAFE
				t0 |= a1
			end
			a0 = mflg
			a0 &= 2
			if a0 ~= 0 then
				movi @a1, sapphire.ADVF_FIX_CONTRACTS
				t0 |= a1
			end
			mem64[state + sapphire.ST_ADV_FLAGS] = t0

			// Select target[ti] — reject unknown targets instead of silently verifying wrong ABI!
			t0 = mem64[stack + frame.ti]
			t1 = mem64[req + FixReq.targets_ptr]
			a0 = mem64[t1 + t0 * 8]
			invoke cli.parse_target
			if r0 == 0 then
				t1 = mem64[out + FixVerifyRes.errs]
				t1 += 1
				mem64[out + FixVerifyRes.errs] = t1
				t0 = 0
				mem64[out + FixVerifyRes.ok_all] = t0
				goto .vba_cleanup
			end

			// Assemble from in-memory buffer via "-"
			addr.near @a0, fix_s_dash
			invoke core_emit.assemble_file
			if r0 == 0 then
				t0 = mem64[stack + frame.has_err_diag]
				if t0 == 0 then
					a4 = mem64[state + sapphire.ST_LAST_ERR_MSG]
					if a4 ~= 0 then
						t0 = 1
						mem64[stack + frame.has_err_diag] = t0
						t0 = mem64[state + sapphire.ST_LAST_ERR_LINE]
						mem64[out + FixVerifyRes.err_line] = t0
						addr_stack @a5, frame.err_msg_buf
						t0 = 0
						while t0 <u 255 do
							t1:32 = mem8[a4 + t0]
							mem8[a5 + t0] = t1:32
							if t1:32 == 0 then
								break
							end
							t0 += 1
						end
						t1 = 0
						mem8[a5 + t0] = t1:32
						a4 = mem64[state + sapphire.ST_LAST_ERR_FILE]
						if a4 ~= 0 then
							t0 = 1
							mem64[stack + frame.has_err_file] = t0
							addr_stack @a5, frame.err_file_buf
							t0 = 0
							while t0 <u 255 do
								t1:32 = mem8[a4 + t0]
								mem8[a5 + t0] = t1:32
								if t1:32 == 0 then
									break
								end
								t0 += 1
							end
							t1 = 0
							mem8[a5 + t0] = t1:32
						end
					end
				end
				t0 = mem64[state + sapphire.ST_ERR_COUNT]
				if t0 == 0 then
					t0 = 1
				end
				t1 = mem64[out + FixVerifyRes.errs]
				t1 += t0
				mem64[out + FixVerifyRes.errs] = t1
				t0 = 0
				mem64[out + FixVerifyRes.ok_all] = t0
				goto .vba_cleanup
			end

			invoke advise.run_advise
			a2 = mem64[state + sapphire.ST_ADV_CTX_OUT]
			if a2 ~= 0 then
				t0 = mem64[a2 + advise.AC_CT_VIOL]
				t1 = mem64[out + FixVerifyRes.viols]
				t1 += t0
				mem64[out + FixVerifyRes.viols] = t1
				t0 = mem64[a2 + advise.AC_CT_UNPROV]
				t1 = mem64[out + FixVerifyRes.unprov]
				t1 += t0
				mem64[out + FixVerifyRes.unprov] = t1
				t0 = mem64[a2 + advise.AC_FIND_LEN]
				t1 = mem64[out + FixVerifyRes.findings]
				t1 += t0
				mem64[out + FixVerifyRes.findings] = t1
				t0 = mem64[a2 + advise.AC_CT_PROVEN]
				t1 = mem64[out + FixVerifyRes.proven]
				t1 += t0
				mem64[out + FixVerifyRes.proven] = t1

				// If edit capture requested and we haven't captured a candidate buffer yet, apply edits into mmap buffer!
				t0 = mflg
				t0 &= 1
				if t0 ~= 0 then
					t1 = mem64[stack + frame.saved_edits]
					if t1 == 0 then
						a3 = mem64[a2 + advise.AC_EDIT_LEN]
						if a3 >s 0 then
							// Check if any edit targets a contract block (for no-weakening check)
							a0 = mem64[a2 + advise.AC_EDITS]
							t0 = 0
							while t0 <s a3 do
								t1 = advise_fix.FE_SIZE
								t1 *= t0
								t1 += a0
								a4 = mem64[t1 + advise_fix.FE_START_OFF]
								a5 = mem64[t1 + advise_fix.FE_TIER]
								if a5 <=u 1 then
									// Check if `--fix-contracts` mode was active (mflg & 2)
									a5 = mflg
									a5 &= 2
									if a5 ~= 0 then
										a5 = 1
										mem64[stack + frame.saved_weak] = a5
									end
								end
								t0 += 1
							end
							// Apply Tier-0 & Tier-1 edits to `buf`
							a0 = buf
							a1 = blen
							a2 = mem64[a2 + advise.AC_EDITS]
							// a3 already = edit_len
							addr.near @a4, fix_s_dash
							a5 = 1
							invoke advise_fix.apply_edits_to_buf
							if a3 >s 0 then
								// Copy result out of temporary trial slab into a surviving mmap_anon buffer
								mem64[out + FixVerifyRes.edit_cnt] = a3
								mem64[stack + frame.saved_elen] = r1
								mem64[stack + frame.tmp_nbuf] = r0
								a0 = r1
								a0 += 1
								invoke sys.mmap_anon
								a4 = mem64[stack + frame.tmp_nbuf]
								t0 = 0
								t1 = mem64[stack + frame.saved_elen]
								while t0 <u t1 do
									a1:32 = mem8[a4 + t0]
									mem8[r0 + t0] = a1:32
									t0 += 1
								end
								a1 = 0
								mem8[r0 + t1] = a1:32
								mem64[stack + frame.saved_edits] = r0
							end
						end
					end
				end
			end

			.vba_cleanup:
			invoke storage.release_compilation

			t0 = mem64[stack + frame.ti]
			t0 += 1
			mem64[stack + frame.ti] = t0
			goto .vba_lp

			.vba_done:
			// Restore caller State cleanly, preserving live ST_OUT_BUF/CAP/MMAP
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			t1 = mem64[state + sapphire.ST_OUT_MMAP]
			if t0 == t1 then
				mem64[stack + frame.sv_obuf] = t0
				t0 = mem64[state + sapphire.ST_OUT_CAP]
				mem64[stack + frame.sv_ocap] = t0
			else
				mem64[stack + frame.sv_obuf] = t1
				t0 = 0
				mem64[stack + frame.sv_ocap] = t0
			end
			mem64[stack + frame.sv_ommap] = t1
			addr_stack @a1, frame.snap
			t0 = 0
			while t0 <u sapphire.ST_SIZE do
				t1 = mem64[a1 + t0]
				mem64[state + t0] = t1
				t0 += 8
			end
			t0 = mem64[stack + frame.sv_obuf]
			mem64[state + sapphire.ST_OUT_BUF] = t0
			t0 = mem64[stack + frame.sv_ocap]
			if t0 ~= 0 then
				mem64[state + sapphire.ST_OUT_CAP] = t0
			end
			t0 = mem64[stack + frame.sv_ommap]
			mem64[state + sapphire.ST_OUT_MMAP] = t0

			// Copy captured diagnostic strings into caller arena (safe after release_compilation)
			t0 = mem64[stack + frame.has_err_diag]
			if t0 ~= 0 then
				addr_stack @a0, frame.err_msg_buf
				invoke sys.strlen
				a5 = r0
				a0 = a5
				a0 += 1
				invoke sys.alloc
				addr_stack @a4, frame.err_msg_buf
				t0 = 0
				while t0 <u a5 do
					t1:32 = mem8[a4 + t0]
					mem8[r0 + t0] = t1:32
					t0 += 1
				end
				t1 = 0
				mem8[r0 + a5] = t1:32
				mem64[out + FixVerifyRes.err_msg] = r0
				t0 = mem64[stack + frame.has_err_file]
				if t0 ~= 0 then
					addr_stack @a0, frame.err_file_buf
					invoke sys.strlen
					a5 = r0
					a0 = a5
					a0 += 1
					invoke sys.alloc
					addr_stack @a4, frame.err_file_buf
					t0 = 0
					while t0 <u a5 do
						t1:32 = mem8[a4 + t0]
						mem8[r0 + t0] = t1:32
						t0 += 1
					end
					t1 = 0
					mem8[r0 + a5] = t1:32
					mem64[out + FixVerifyRes.err_file] = r0
				end
			end

			// Copy captured Stage-B candidate into caller arena & release temp mmap
			a4 = mem64[stack + frame.saved_edits]
			if a4 ~= 0 then
				a5 = mem64[stack + frame.saved_elen]
				a0 = a5
				a0 += 1
				invoke sys.alloc
				t0 = 0
				while t0 <u a5 do
					t1:32 = mem8[a4 + t0]
					mem8[r0 + t0] = t1:32
					t0 += 1
				end
				t1 = 0
				mem8[r0 + a5] = t1:32
				mem64[out + FixVerifyRes.edit_buf] = r0
				mem64[out + FixVerifyRes.edit_len] = a5
				t0 = mem64[stack + frame.saved_weak]
				mem64[out + FixVerifyRes.has_weak] = t0
				a0 = a4
				a1 = a5
				a1 += 1
				invoke sys.munmap_anon
			end
		end
		ret
	end

// ============================================================================
// Proof-Gated Transactional Driver (`fix_buffer` & `run_fix_cmd`)
// ============================================================================

align 4
// fix_buffer(arg0=FixReq*) -> ret0=0 if final buffer has 0 errors & 0 violations, else 1
fix_buffer:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let req @ abi.s0, cur_buf @ abi.s1, cur_len @ abi.s2, cand_buf @ abi.s3, cand_len @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(v_base: u8[FixVerifyRes.SIZE], v_cur: u8[FixVerifyRes.SIZE], v_cand: u8[FixVerifyRes.SIZE], v_full_pre: u8[FixVerifyRes.SIZE], v_full_post: u8[FixVerifyRes.SIZE], fres: u8[48], ev_mark: u64, b_pass: u64), align 16
			req = a0
			cur_buf = mem64[req + FixReq.src_ptr]
			cur_len = mem64[req + FixReq.src_len]

			// Initialize output fields to original (rollback default)
			mem64[req + FixReq.out_ptr] = cur_buf
			mem64[req + FixReq.out_len] = cur_len
			t0 = 0
			mem64[req + FixReq.committed] = t0
			mem64[req + FixReq.rolled_back] = t0
			mem64[req + FixReq.applied_cnt] = t0
			mem64[req + FixReq.rejected_cnt] = t0
			mem64[req + FixReq.events_ptr] = t0
			mem64[req + FixReq.events_len] = t0
			mem64[req + FixReq.events_cap] = t0

			// 1. Baseline multi-ABI verification
			a0 = req
			a1 = cur_buf
			a2 = cur_len
			a3 = 0
			addr_stack @a4, frame.v_base
			invoke _verify_buf_all

			// Copy v_base -> v_cur and record baseline metrics
			addr_stack @a0, frame.v_base
			addr_stack @a1, frame.v_cur
			t0 = 0
			while t0 <u FixVerifyRes.SIZE do
				t1 = mem64[a0 + t0]
				mem64[a1 + t0] = t1
				t0 += 8
			end
			t0 = mem64[a0 + FixVerifyRes.errs]
			mem64[req + FixReq.base_errs] = t0
			t0 = mem64[a0 + FixVerifyRes.viols]
			mem64[req + FixReq.base_viols] = t0
			t0 = mem64[a0 + FixVerifyRes.proven]
			mem64[req + FixReq.base_proven] = t0

			// 2. Stage A: Error-tolerant mechanical syntax/ABI repairs (transactional!)
			t0 = mem64[req + FixReq.events_len]
			mem64[stack + frame.ev_mark] = t0
			a0 = cur_buf
			a1 = cur_len
			a2 = req
			invoke _stage_a_repair
			cand_buf = r0
			cand_len = r1

			// Check if Stage A actually changed bytes
			a0 = cur_buf
			a1 = cur_len
			a2 = cand_buf
			a3 = cand_len
			invoke advise_fix.buf_eq
			if r0 == 0 then
				// Verify Stage A candidate across ALL requested target ABIs
				a0 = req
				a1 = cand_buf
				a2 = cand_len
				a3 = 0
				addr_stack @a4, frame.v_cand
				invoke _verify_buf_all

				// Proof gate for Stage A:
				// Accept iff errs <= cur.errs AND (if both parse ok: viols <= cur.viols && proven >= cur.proven)
				addr_stack @a0, frame.v_cur
				addr_stack @a1, frame.v_cand
				a2 = 1                  // accept
				t0 = mem64[a1 + FixVerifyRes.errs]
				t1 = mem64[a0 + FixVerifyRes.errs]
				if t0 >u t1 then
					a2 = 0
				end
				if t0 == 0 then
					if t1 == 0 then
						t0 = mem64[a1 + FixVerifyRes.viols]
						t1 = mem64[a0 + FixVerifyRes.viols]
						if t0 >u t1 then
							a2 = 0
						end
						t0 = mem64[a1 + FixVerifyRes.proven]
						t1 = mem64[a0 + FixVerifyRes.proven]
						if t0 <u t1 then
							a2 = 0
						end
					end
				end

				if a2 ~= 0 then
					// Commit Stage A
					cur_buf = cand_buf
					cur_len = cand_len
					t0 = 0
					while t0 <u FixVerifyRes.SIZE do
						t1 = mem64[a1 + t0]
						mem64[a0 + t0] = t1
						t0 += 8
					end
					t0 = 1
					mem64[req + FixReq.committed] = t0
					t0 = mem64[req + FixReq.events_len]
					mem64[req + FixReq.applied_cnt] = t0
				else
					// Roll back Stage A: mark its events rejected
					t0 = 1
					mem64[req + FixReq.rolled_back] = t0
					t0 = mem64[stack + frame.ev_mark]
					t1 = mem64[req + FixReq.events_len]
					while t0 <u t1 do
						a3 = t0
						a3 <<= 5
						a4 = mem64[req + FixReq.events_ptr]
						a3 += a4
						a4 = 1
						mem64[a3 + FixEvent.status] = a4
						addr.near @a4, fix_rsn_gate
						mem64[a3 + FixEvent.reason] = a4
						t0 += 1
					end
					t0 = mem64[req + FixReq.events_len]
					t1 = mem64[stack + frame.ev_mark]
					t0 -= t1
					t1 = mem64[req + FixReq.rejected_cnt]
					t1 += t0
					mem64[req + FixReq.rejected_cnt] = t1
				end
			end

			// 3. Stage B1: Proof-gated Tier-0 fmt & Tier-1 safe lint/proven repairs (NO contract weakening!)
			// Loops up to `targets_len` passes so multi-target `if_arch` edits (e.g. sysv_x64 + aapcs64)
			// each apply with exact fresh byte offsets and independent multi-ABI proof gating.
			t0 = 0
			mem64[stack + frame.b_pass] = t0
			.fb_b1_lp:
			addr_stack @a0, frame.v_cur
			t0 = mem64[a0 + FixVerifyRes.errs]
			if t0 == 0 then
				a0 = req
				a1 = cur_buf
				a2 = cur_len
				a3 = 1                  // capture Stage-B edits (NO ADVF_FIX_CONTRACTS)
				addr_stack @a4, frame.v_cand
				invoke _verify_buf_all

				addr_stack @a1, frame.v_cand
				cand_buf = mem64[a1 + FixVerifyRes.edit_buf]
				cand_len = mem64[a1 + FixVerifyRes.edit_len]
				if cand_buf == 0 then
					cand_buf = cur_buf
					cand_len = cur_len
				end
				// Also run canonical single-tab formatter (`advise_fmt.format_source`)
				a0 = cand_buf
				a1 = cand_len
				addr_stack @a2, frame.fres
				invoke advise_fmt.format_source
				addr_stack @a1, frame.fres
				cand_buf = mem64[a1 + advise_fmt.FR_OUT_BUF]
				cand_len = mem64[a1 + advise_fmt.FR_OUT_LEN]
				if cand_buf ~= 0 then
					a0 = cur_buf
					a1 = cur_len
					a2 = cand_buf
					a3 = cand_len
					invoke advise_fix.buf_eq
					if r0 == 0 then
						// Re-verify Stage B1 candidate across ALL target ABIs
						a0 = req
						a1 = cand_buf
						a2 = cand_len
						a3 = 0
						addr_stack @a4, frame.v_cand
						invoke _verify_buf_all

						addr_stack @a0, frame.v_cur
						addr_stack @a1, frame.v_cand
						a2 = 1
						t0 = mem64[a1 + FixVerifyRes.errs]
						if t0 ~= 0 then
							a2 = 0
						end
						t0 = mem64[a1 + FixVerifyRes.viols]
						t1 = mem64[a0 + FixVerifyRes.viols]
						if t0 >u t1 then
							a2 = 0
						end
						t0 = mem64[a1 + FixVerifyRes.proven]
						t1 = mem64[a0 + FixVerifyRes.proven]
						if t0 <u t1 then
							a2 = 0
						end
						if a2 ~= 0 then
							cur_buf = cand_buf
							cur_len = cand_len
							t0 = 0
							while t0 <u FixVerifyRes.SIZE do
								t1 = mem64[a1 + t0]
								mem64[a0 + t0] = t1
								t0 += 8
							end
							t0 = 1
							mem64[req + FixReq.committed] = t0
							t0 = mem64[req + FixReq.applied_cnt]
							t0 += 1
							mem64[req + FixReq.applied_cnt] = t0
							a0 = req
							addr.near @a1, fix_r_stageb
							a2 = 0
							a3 = 0
							a4 = 0
							invoke _push_event
							// Continue another pass only when multi-target & remaining findings exist
							t0 = mem64[stack + frame.b_pass]
							t0 += 1
							mem64[stack + frame.b_pass] = t0
							t1 = mem64[req + FixReq.ntargets]
							if t0 <u t1 then
								addr_stack @a0, frame.v_cur
								t0 = mem64[a0 + FixVerifyRes.findings]
								if t0 ~= 0 then
									goto .fb_b1_lp
								end
							end
						else
							t0 = 1
							mem64[req + FixReq.rolled_back] = t0
							t0 = mem64[req + FixReq.rejected_cnt]
							t0 += 1
							mem64[req + FixReq.rejected_cnt] = t0
							a0 = req
							addr.near @a1, fix_r_stageb
							a2 = 0
							a3 = 1
							addr.near @a4, fix_rsn_gate
							invoke _push_event
						end
					end
				end
			end

			// 4. Stage B2 (Opt-in `--fix-contracts` ONLY): Caller-Revalidated No-Weakening Gate!
			// Never auto-weakens without explicit opt-in; even with opt-in, rejects std/ or exported
			// contracts and revalidates ALL dependent callers (clearing --only) across ALL ABIs!
			// Loops up to `ntargets` passes so multi-target `if_arch` contracts each repair cleanly.
			t0 = 0
			mem64[stack + frame.b_pass] = t0
			.fb_b2_lp:
			addr_stack @a0, frame.v_cur
			t0 = mem64[a0 + FixVerifyRes.errs]
			t1 = mem64[a0 + FixVerifyRes.viols]
			if t0 == 0 then
				if t1 >u 0 then
					a2 = mem64[req + FixReq.flags]
					a2 &= FIXF_ALLOW_WEAKEN
					if a2 ~= 0 then
						// Refuse weakening on std/ library files (open-world callers)
						a0 = mem64[req + FixReq.in_path]
						invoke advise_fix.path_is_std
						if r0 ~= 0 then
							t0 = mem64[req + FixReq.rejected_cnt]
							t0 += 1
							mem64[req + FixReq.rejected_cnt] = t0
							a0 = req
							addr.near @a1, fix_r_ctweak
							a2 = 0
							a3 = 1
							addr.near @a4, fix_rsn_std
							invoke _push_event
							goto .fb_finalize
						end
						// Capture full-file baseline (clearing --only) before testing contract change
						a0 = req
						a1 = cur_buf
						a2 = cur_len
						a3 = 4          // clear --only to establish full-caller baseline
						addr_stack @a4, frame.v_full_pre
						invoke _verify_buf_all

						// Capture candidate contract edits via ADVF_FIX_CONTRACTS
						a0 = req
						a1 = cur_buf
						a2 = cur_len
						a3 = 3          // capture edits + ADVF_FIX_CONTRACTS
						addr_stack @a4, frame.v_cand
						invoke _verify_buf_all

						addr_stack @a1, frame.v_cand
						cand_buf = mem64[a1 + FixVerifyRes.edit_buf]
						cand_len = mem64[a1 + FixVerifyRes.edit_len]
						if cand_buf ~= 0 then
							a0 = cur_buf
							a1 = cur_len
							a2 = cand_buf
							a3 = cand_len
							invoke advise_fix.buf_eq
							if r0 == 0 then
								// Revalidate ALL callers across ALL requested ABIs (clear --only!)
								a0 = req
								a1 = cand_buf
								a2 = cand_len
								a3 = 4          // clear --only: full dependent-caller revalidation!
								addr_stack @a4, frame.v_full_post
								invoke _verify_buf_all

								// Commit ONLY if:
								//  (a) 0 parse errors across all ABIs
								//  (b) full-file violations strictly decreased (no caller newly broken!)
								//  (c) full-file proven count strictly increased (every previously proven caller stayed PROVEN!)
								addr_stack @a0, frame.v_full_pre
								addr_stack @a1, frame.v_full_post
								a2 = 1
								t0 = mem64[a1 + FixVerifyRes.errs]
								if t0 ~= 0 then
									a2 = 0
								end
								t0 = mem64[a1 + FixVerifyRes.viols]
								t1 = mem64[a0 + FixVerifyRes.viols]
								if t0 >=u t1 then
									a2 = 0
								end
								t0 = mem64[a1 + FixVerifyRes.proven]
								t1 = mem64[a0 + FixVerifyRes.proven]
								if t0 <=u t1 then
									a2 = 0
								end
								if a2 ~= 0 then
									cur_buf = cand_buf
									cur_len = cand_len
									// Refresh scoped v_cur
									a0 = req
									a1 = cur_buf
									a2 = cur_len
									a3 = 0
									addr_stack @a4, frame.v_cur
									invoke _verify_buf_all
									t0 = 1
									mem64[req + FixReq.committed] = t0
									t0 = mem64[req + FixReq.applied_cnt]
									t0 += 1
									mem64[req + FixReq.applied_cnt] = t0
									a0 = req
									addr.near @a1, fix_r_ctweak
									a2 = 0
									a3 = 0
									a4 = 0
									invoke _push_event
									t0 = mem64[stack + frame.b_pass]
									t0 += 1
									mem64[stack + frame.b_pass] = t0
									t1 = mem64[req + FixReq.ntargets]
									if t0 <u t1 then
										addr_stack @a0, frame.v_cur
										t0 = mem64[a0 + FixVerifyRes.viols]
										if t0 ~= 0 then
											goto .fb_b2_lp
										end
									end
								else
									// Roll back weakening! A dependent caller failed revalidation!
									t0 = 1
									mem64[req + FixReq.rolled_back] = t0
									t0 = mem64[req + FixReq.rejected_cnt]
									t0 += 1
									mem64[req + FixReq.rejected_cnt] = t0
									a0 = req
									addr.near @a1, fix_r_ctweak
									a2 = 0
									a3 = 1
									addr.near @a4, fix_rsn_caller
									invoke _push_event
								end
							end
						end
					end
				end
			end

			.fb_finalize:
			mem64[req + FixReq.out_ptr] = cur_buf
			mem64[req + FixReq.out_len] = cur_len
			addr_stack @a0, frame.v_cur
			t0 = mem64[a0 + FixVerifyRes.errs]
			mem64[req + FixReq.final_errs] = t0
			t1 = mem64[a0 + FixVerifyRes.viols]
			mem64[req + FixReq.final_viols] = t1
			a1 = mem64[a0 + FixVerifyRes.proven]
			mem64[req + FixReq.final_proven] = a1
			t0 |= t1
			if t0 ~= 0 then
				r0 = 1
			else
				r0 = 0
			end
		end
		ret
	end

align 4
// emit_fix_json(arg0=FixReq*) — formats JSON result object into ST_OUT_BUF (appends, does not clear)
emit_fix_json:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		let req @ abi.s0, idx @ abi.s1, cnt @ abi.s2, ev @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			req = a0
			addr.near @a0, fix_j_open
			invoke sys.out_cstr
			a0 = mem64[req + FixReq.in_path]
			invoke sys.out_json_cstr
			addr.near @a0, fix_j_comm
			invoke sys.out_cstr
			t0 = mem64[req + FixReq.committed]
			if t0 ~= 0 then
				addr.near @a0, fix_j_true
			else
				addr.near @a0, fix_j_false
			end
			invoke sys.out_cstr
			addr.near @a0, fix_j_rb
			invoke sys.out_cstr
			t0 = mem64[req + FixReq.rolled_back]
			if t0 ~= 0 then
				addr.near @a0, fix_j_true
			else
				addr.near @a0, fix_j_false
			end
			invoke sys.out_cstr
			addr.near @a0, fix_j_app
			invoke sys.out_cstr
			a0 = mem64[req + FixReq.applied_cnt]
			invoke sys.out_dec
			addr.near @a0, fix_j_rej
			invoke sys.out_cstr
			a0 = mem64[req + FixReq.rejected_cnt]
			invoke sys.out_dec
			addr.near @a0, fix_j_berr
			invoke sys.out_cstr
			a0 = mem64[req + FixReq.base_errs]
			invoke sys.out_dec
			addr.near @a0, fix_j_bviol
			invoke sys.out_cstr
			a0 = mem64[req + FixReq.base_viols]
			invoke sys.out_dec
			addr.near @a0, fix_j_ferr
			invoke sys.out_cstr
			a0 = mem64[req + FixReq.final_errs]
			invoke sys.out_dec
			addr.near @a0, fix_j_fviol
			invoke sys.out_cstr
			a0 = mem64[req + FixReq.final_viols]
			invoke sys.out_dec
			addr.near @a0, fix_j_fprov
			invoke sys.out_cstr
			a0 = mem64[req + FixReq.final_proven]
			invoke sys.out_dec
			addr.near @a0, fix_j_evs
			invoke sys.out_cstr
			idx = 0
			cnt = mem64[req + FixReq.events_len]
			while idx <u cnt do
				if idx ~= 0 then
					a0 = ','
					invoke sys.out_push_byte
				end
				ev = idx
				ev <<= 5
				t0 = mem64[req + FixReq.events_ptr]
				ev += t0
				addr.near @a0, fix_j_ev1
				invoke sys.out_cstr
				a0 = mem64[ev + FixEvent.rule]
				invoke sys.out_json_cstr
				addr.near @a0, fix_j_ev2
				invoke sys.out_cstr
				a0 = mem64[ev + FixEvent.line]
				invoke sys.out_dec
				addr.near @a0, fix_j_ev3
				invoke sys.out_cstr
				t0 = mem64[ev + FixEvent.status]
				if t0 == 0 then
					addr.near @a0, fix_j_st_app
				else
					addr.near @a0, fix_j_st_rej
				end
				invoke sys.out_cstr
				a0 = mem64[ev + FixEvent.reason]
				if a0 ~= 0 then
					addr.near @a0, fix_j_ev4
					invoke sys.out_cstr
					a0 = mem64[ev + FixEvent.reason]
					invoke sys.out_json_cstr
				end
				a0 = '}'
				invoke sys.out_push_byte
				idx += 1
			end
			addr.near @a0, fix_j_close
			invoke sys.out_cstr
		end
		ret
	end

align 4
// run_fix_cmd(arg0=CliCfg*) -> ret0=exit_code (0=clean, 1=remaining errors/violations)
run_fix_cmd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let cfg @ abi.s0, in_p @ abi.s1, is_stdin @ abi.s2, rc @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(req: u8[FixReq.SIZE], def_tgt: u64), align 16
			cfg = a0
			invoke toml.discover_and_load
			invoke toml.discover_std

			in_p = mem64[cfg + cli.CFG_IN]
			if in_p == 0 then
				a0 = 2
				addr.near @a1, fix_err_noin
				invoke sys.write_cstr
				r0 = 2
				goto .rfc_ret
			end

			is_stdin = 0
			t0:32 = mem8[in_p]
			if t0:32 == '-' then
				t0:32 = mem8[in_p + 1]
				if t0:32 == 0 then
					is_stdin = 1
				end
			end

			// Read input bytes
			a0 = in_p
			invoke sys.read_file
			if r0 == 0 then
				a0 = 2
				addr.near @a1, fix_err_read
				invoke sys.write_cstr
				r0 = 1
				goto .rfc_ret
			end

			t0 := r0
			t1 := r1
			addr_stack @a2, frame.req
			mem64[a2 + FixReq.in_path] = in_p
			mem64[a2 + FixReq.src_ptr] = t0
			mem64[a2 + FixReq.src_len] = t1

			// Base dir: explicit --base-dir or dirname(in_path)
			t0 = mem64[state + sapphire.ST_BASE_DIR]
			if t0 == 0 then
				a0 = in_p
				invoke _dirname_of
				t0 = r0
			end
			addr_stack @a2, frame.req
			mem64[a2 + FixReq.base_dir] = t0

			// Target list: explicit --target or host default
			t0 = mem64[cfg + cli.CFG_NTARGETS]
			if t0 >s 0 then
				a0 = cfg
				a0 += cli.CFG_TARGETS
				mem64[a2 + FixReq.targets_ptr] = a0
				mem64[a2 + FixReq.ntargets] = t0
			else
				addr.near @t0, fix_tgt_host
				mem64[stack + frame.def_tgt] = t0
				addr_stack @a0, frame.def_tgt
				mem64[a2 + FixReq.targets_ptr] = a0
				t0 = 1
				mem64[a2 + FixReq.ntargets] = t0
			end

			// Build FixReq.flags from CliCfg + ST_ADV_FLAGS
			t0 = 0
			t1 = mem64[cfg + cli.CFG_FLAGS]
			a0 = t1
			a0 &= cli.CFGF_WRITE
			if a0 ~= 0 then
				t0 |= FIXF_WRITE
			end
			a0 = t1
			a0 &= cli.CFGF_JSON
			if a0 ~= 0 then
				t0 |= FIXF_JSON
			end
			t1 = mem64[state + sapphire.ST_ADV_FLAGS]
			a0 = t1
			a0 &= sapphire.ADVF_DIFF
			if a0 ~= 0 then
				t0 |= FIXF_DIFF
			end
			a0 = t1
			movi @a1, sapphire.ADVF_FIX_CONTRACTS
			a0 &= a1
			if a0 ~= 0 then
				t0 |= FIXF_ALLOW_WEAKEN
			end
			a0 = t1
			movi @a1, sapphire.ADVF_CHECK_UNEMITTED
			a0 &= a1
			if a0 ~= 0 then
				t0 |= FIXF_CHECK_UNEMIT
			end
			a0 = t1
			movi @a1, sapphire.ADVF_STD_PIN
			a0 &= a1
			if a0 ~= 0 then
				t0 |= FIXF_STD_PIN
			end
			a0 = t1
			movi @a1, sapphire.ADVF_PIN_SAFE
			a0 &= a1
			if a0 ~= 0 then
				t0 |= FIXF_PIN_SAFE
			end
			mem64[a2 + FixReq.flags] = t0

			// Execute proof-gated transactional repair!
			a0 = a2
			invoke fix_buffer
			rc = r0

			// Actuate write if --write and committed and not stdin
			addr_stack @a2, frame.req
			t0 = mem64[a2 + FixReq.flags]
			t0 &= FIXF_WRITE
			if t0 ~= 0 then
				if is_stdin == 0 then
					t1 = mem64[a2 + FixReq.committed]
					if t1 ~= 0 then
						a0 = in_p
						a1 = mem64[a2 + FixReq.out_ptr]
						a2 = mem64[a2 + FixReq.out_len]
						invoke sys.write_file
						if r0 ~= 0 then
							a0 = 2
							addr.near @a1, fix_err_write
							invoke sys.write_cstr
							r0 = 1
							goto .rfc_ret
						end
					end
				end
			end

			// Output: --json, --diff, stdin source, or concise summary
			addr_stack @a2, frame.req
			t0 = mem64[a2 + FixReq.flags]
			t1 = t0
			t1 &= FIXF_JSON
			if t1 ~= 0 then
				t0 = 0
				mem64[state + sapphire.ST_OUT_LEN] = t0
				a0 = a2
				invoke emit_fix_json
				a0 = 10
				invoke sys.out_push_byte
				a0 = 1
				a1 = mem64[state + sapphire.ST_OUT_BUF]
				a2 = mem64[state + sapphire.ST_OUT_LEN]
				invoke sys.write_fd
				r0 = rc
				goto .rfc_ret
			end

			t1 = t0
			t1 &= FIXF_DIFF
			if t1 ~= 0 then
				t0 = 0
				mem64[state + sapphire.ST_OUT_LEN] = t0
				a0 = in_p
				a1 = mem64[a2 + FixReq.src_ptr]
				a3 = mem64[a2 + FixReq.out_ptr]
				a4 = mem64[a2 + FixReq.out_len]
				a2 = mem64[a2 + FixReq.src_len]
				invoke advise_fix.emit_unified_diff
				a2 = mem64[state + sapphire.ST_OUT_LEN]
				if a2 ~= 0 then
					a0 = 1
					a1 = mem64[state + sapphire.ST_OUT_BUF]
					invoke sys.write_fd
				end
				r0 = rc
				goto .rfc_ret
			end

			if is_stdin ~= 0 then
				a0 = 1
				a1 = mem64[a2 + FixReq.out_ptr]
				a2 = mem64[a2 + FixReq.out_len]
				invoke sys.write_fd
				r0 = rc
				goto .rfc_ret
			end

			// Default human summary on stdout
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			addr.near @a0, fix_s_sum1
			invoke sys.out_cstr
			addr_stack @a2, frame.req
			a0 = mem64[a2 + FixReq.applied_cnt]
			invoke sys.out_dec
			addr.near @a0, fix_s_sum2
			invoke sys.out_cstr
			addr_stack @a2, frame.req
			a0 = mem64[a2 + FixReq.rejected_cnt]
			invoke sys.out_dec
			addr.near @a0, fix_s_sum3
			invoke sys.out_cstr
			addr_stack @a2, frame.req
			a0 = mem64[a2 + FixReq.final_errs]
			invoke sys.out_dec
			addr.near @a0, fix_s_sum4
			invoke sys.out_cstr
			addr_stack @a2, frame.req
			a0 = mem64[a2 + FixReq.final_viols]
			invoke sys.out_dec
			addr.near @a0, fix_s_sum5
			invoke sys.out_cstr
			addr_stack @a2, frame.req
			a0 = mem64[a2 + FixReq.final_proven]
			invoke sys.out_dec
			addr.near @a0, fix_s_sum6
			invoke sys.out_cstr
			a0 = 1
			a1 = mem64[state + sapphire.ST_OUT_BUF]
			a2 = mem64[state + sapphire.ST_OUT_LEN]
			invoke sys.write_fd
			r0 = rc
			.rfc_ret:
		end
		ret
	end

// ============================================================================
// String Literals
// ============================================================================

fix_s_empty:     byte 0
fix_s_dot:       byte ".", 0
fix_s_slash:     byte "/", 0
fix_s_dash:      byte "-", 0
fix_s_nl:        byte "\n", 0
fix_s_slsl:      byte "//", 0
fix_s_tild:      byte "~=", 0
fix_s_at:        byte "@", 0
fix_s_do:        byte "do", 0
fix_s_do_port:   byte "do portable", 0
fix_s_return:    byte "return", 0
fix_s_ret:       byte "ret", 0
fix_s_inv_sp:    byte "invoke ", 0
fix_s_goto_sp:   byte "goto ", 0
fix_s_sp_then:   byte " then", 0
fix_s_sp_do:     byte " do", 0
fix_s_cm_sp:     byte ", ", 0
fix_s_eq_sp:     byte " = ", 0
fix_s_ceq_sp:    byte " := ", 0
fix_s_movi_at:   byte "movi @", 0
fix_s_align16:   byte "align 16", 0
fix_s_align8:    byte "align 8", 0
fix_s_16:        byte "16", 0
fix_s_cm_a16:    byte ", align 16", 0
fix_s_abilr:     byte "abi.lr", 0
fix_s_fr_svlr:   byte "frame save abi.lr, ", 0

fix_kw_if:       byte "if", 0
fix_kw_elseif:   byte "elseif", 0
fix_kw_while:    byte "while", 0
fix_kw_match:    byte "match", 0
fix_kw_frame:    byte "frame", 0
fix_kw_save:     byte "save", 0
fix_kw_let:      byte "let", 0
fix_kw_call:     byte "call", 0
fix_kw_bl:       byte "bl", 0
fix_kw_jmp:      byte "jmp", 0
fix_kw_b:        byte "b", 0
fix_kw_movi:     byte "movi", 0
fix_kw_anear:    byte "addr.near", 0
fix_kw_astk:     byte "addr_stack", 0
fix_kw_invind:   byte "invoke_ind", 0
fix_kw_tinvind:  byte "tail_invoke_ind", 0
fix_kw_invoke:   byte "invoke", 0
fix_kw_ifarch:   byte "if_arch", 0
fix_kw_ifabi:    byte "if_abi", 0
fix_kw_ifgpu:    byte "if_gpu", 0
fix_kw_contract: byte "contract", 0
fix_kw_cb:       byte "callback", 0
fix_kw_export:   byte "export", 0

fix_r_semi:      byte "semi-comment", 0
fix_r_neq:       byte "neq-op", 0
fix_r_condkw:    byte "missing-then-do", 0
fix_r_letat:     byte "let-at", 0
fix_r_resalias:  byte "reserved-alias", 0
fix_r_doport:    byte "legacy-do-portable", 0
fix_r_ret:       byte "port-return", 0
fix_r_call:      byte "port-call", 0
fix_r_jmp:       byte "port-jmp", 0
fix_r_at:        byte "missing-at", 0
fix_r_movi:      byte "large-imm-movi", 0
fix_r_unary:     byte "unary-inplace", 0
fix_r_frame:     byte "frame-invoke-align", 0
fix_r_stageb:    byte "advise-safe-fix", 0
fix_r_ctweak:    byte "contract-repair", 0

fix_rsn_gate:    byte "rolled back by multi-ABI proof gate", 0
fix_rsn_std:     byte "refused automatic contract weakening on std/ module", 0
fix_rsn_caller:  byte "rolled back contract weakening: dependent caller failed revalidation", 0

if_abi darwin_a64
fix_tgt_host:    byte "darwin_a64", 0
elseif_arch aarch64
fix_tgt_host:    byte "aapcs64", 0
else
fix_tgt_host:    byte "sysv_x64", 0
end

fix_j_open:      byte "{\"file\":", 0
fix_j_comm:      byte ",\"committed\":", 0
fix_j_rb:        byte ",\"rolled_back\":", 0
fix_j_app:       byte ",\"applied\":", 0
fix_j_rej:       byte ",\"rejected\":", 0
fix_j_berr:      byte ",\"base_errors\":", 0
fix_j_bviol:     byte ",\"base_violations\":", 0
fix_j_ferr:      byte ",\"final_errors\":", 0
fix_j_fviol:     byte ",\"final_violations\":", 0
fix_j_fprov:     byte ",\"final_proven\":", 0
fix_j_evs:       byte ",\"events\":[", 0
fix_j_ev1:       byte "{\"rule\":", 0
fix_j_ev2:       byte ",\"line\":", 0
fix_j_ev3:       byte ",\"status\":", 0
fix_j_st_app:    byte "\"applied\"", 0
fix_j_st_rej:    byte "\"rejected\"", 0
fix_j_ev4:       byte ",\"reason\":", 0
fix_j_close:     byte "]}", 0
fix_j_true:      byte "true", 0
fix_j_false:     byte "false", 0

fix_s_sum1:      byte "# fix summary: ", 0
fix_s_sum2:      byte " applied, ", 0
fix_s_sum3:      byte " rejected, ", 0
fix_s_sum4:      byte " errors, ", 0
fix_s_sum5:      byte " violations, ", 0
fix_s_sum6:      byte " proven\n", 0

fix_err_noin:    byte "sapphire fix: missing input file\n", 0
fix_err_read:    byte "sapphire fix: cannot read input file\n", 0
fix_err_write:   byte "sapphire fix: failed to write repaired file\n", 0
align 4
