// Sapphire Advisor — Safe Edit, Unified Diff & File Actuation Engine
// Portable dual-arch (`sysv_x64`, `aapcs64`, `darwin_a64`), single-tab indented.

struct FixEdit, layout=c
	file:      u64   // cstr path matching Module.path
	start_off: u64   // byte offset in Module.src
	end_off:   u64   // byte offset (exclusive)
	rep_ptr:   u64   // cstr replacement text
	rep_len:   u64   // byte length of replacement
	tier:      u64   // 0=fmt, 1=safe-fix, 2=unsafe-fix
end
assert FixEdit.SIZE == 48

FE_FILE      = FixEdit.file
FE_START_OFF = FixEdit.start_off
FE_END_OFF   = FixEdit.end_off
FE_REP_PTR   = FixEdit.rep_ptr
FE_REP_LEN   = FixEdit.rep_len
FE_TIER      = FixEdit.tier
FE_SIZE      = FixEdit.SIZE

struct LineSpan, layout=c
	ptr: u64
	len: u64
end
assert LineSpan.SIZE == 16

LS_PTR  = LineSpan.ptr
LS_LEN  = LineSpan.len
LS_SIZE = LineSpan.SIZE

// ============================================================================
// Portable Contracts
// ============================================================================

contract buf_eq
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract path_is_std
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract should_touch_mod
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract push_edit
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract _fe_sift_down
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg1, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract apply_edits_to_buf
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   abi.ret0, abi.ret1, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract split_lines
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract line_eq
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract emit_unified_diff
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract actuate_file
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 640
	stack_net 0
end

// ============================================================================
// Implementations
// ============================================================================

align 4
// buf_eq(arg0=a, arg1=alen, arg2=b, arg3=blen) -> ret0=1 if identical, 0 otherwise
buf_eq:
	do
		let pa @ abi.arg0, alen @ abi.arg1, pb @ abi.arg2, blen @ abi.arg3
		let c1 @ abi.t0, c2 @ abi.t1, res @ abi.ret0
		if alen ~= blen then
			res = 0
			ret
		end
		while alen ~= 0 do
			c1 = mem8[pa]
			c2 = mem8[pb]
			if c1 ~= c2 then
				res = 0
				ret
			end
			pa += 1
			pb += 1
			alen -= 1
		end
		res = 1
		ret
	end

align 4
// path_is_std(arg0=path_cstr) -> ret0=1 if path starts with "std/" or contains "/std/"
path_is_std:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, chr @ abi.t0
		let p @ abi.s0, found @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			p = a0
			found = 0
			if p ~= 0 then
				a0 = p
				addr.near @a1, s_std_pfx
				invoke advise.str_has_prefix
				if r0 ~= 0 then
					found = 1
				else
					chr = mem8[p]
					while chr ~= 0 do
						if chr == '/' then
							a0 = p
							addr.near @a1, s_std_mid
							invoke advise.str_has_prefix
							if r0 ~= 0 then
								found = 1
								break
							end
						end
						p += 1
						chr = mem8[p]
					end
				end
			end
			r0 = found
		end
		ret
	end

align 4
// should_touch_mod(arg0=mod_idx, arg1=flags) -> ret0=1 if allowed to edit/format
should_touch_mod:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let midx @ abi.s0, flg @ abi.s1, modp @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			midx = a0
			flg = a1
			if midx == 0 then
				r0 = 1
				goto .stm_ret
			end
			t0 = flg
			t0 &= sapphire.ADVF_ALL_FILES
			if t0 == 0 then
				r0 = 0
				goto .stm_ret
			end
			a0 = midx
			invoke core.mod_ptr
			modp = r0
			a0 = mem64[modp + sapphire.MOD_PATH]
			if a0 == 0 then
				r0 = 0
				goto .stm_ret
			end
			invoke path_is_std
			if r0 ~= 0 then
				r0 = 0
				goto .stm_ret
			end
			a0 = mem64[modp + sapphire.MOD_NORM]
			if a0 ~= 0 then
				invoke path_is_std
				if r0 ~= 0 then
					r0 = 0
					goto .stm_ret
				end
			end
			r0 = 1
			.stm_ret:
		end
		ret
	end

align 4
// push_edit(arg0=AdviseCtx*, arg1=FixEdit*) — appends edit to AdviseCtx.edits
push_edit:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, rec @ abi.s1, arr @ abi.s2, len @ abi.s3, cap @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			ctx = a0
			rec = a1
			arr = mem64[ctx + advise.AC_EDITS]
			len = mem64[ctx + advise.AC_EDIT_LEN]
			cap = mem64[ctx + advise.AC_EDIT_CAP]
			if arr == 0 then
				cap = 256
				a0 = cap
				t0 = FE_SIZE
				a0 *= t0
				invoke sys.alloc
				arr = r0
				mem64[ctx + advise.AC_EDITS] = arr
				mem64[ctx + advise.AC_EDIT_CAP] = cap
			elseif len >=s cap then
				cap <<= 1
				a0 = cap
				t0 = FE_SIZE
				a0 *= t0
				invoke sys.alloc
				// Copy old len * FE_SIZE bytes to new buffer
				t0 = 0
				a1 = len
				t1 = FE_SIZE
				a1 *= t1
				while t0 <u a1 do
					t1 = mem64[arr + t0]
					mem64[r0 + t0] = t1
					t0 += 8
				end
				arr = r0
				mem64[ctx + advise.AC_EDITS] = arr
				mem64[ctx + advise.AC_EDIT_CAP] = cap
			end
			t0 = len
			t1 = FE_SIZE
			t0 *= t1
			t0 += arr
			t1 = mem64[rec + FE_FILE]
			mem64[t0 + FE_FILE] = t1
			t1 = mem64[rec + FE_START_OFF]
			mem64[t0 + FE_START_OFF] = t1
			t1 = mem64[rec + FE_END_OFF]
			mem64[t0 + FE_END_OFF] = t1
			t1 = mem64[rec + FE_REP_PTR]
			mem64[t0 + FE_REP_PTR] = t1
			t1 = mem64[rec + FE_REP_LEN]
			mem64[t0 + FE_REP_LEN] = t1
			t1 = mem64[rec + FE_TIER]
			mem64[t0 + FE_TIER] = t1
			len += 1
			mem64[ctx + advise.AC_EDIT_LEN] = len
		end
		ret
	end

align 4
// _fe_sift_down(arg0=idx_arr, arg1=root, arg2=heap_end)
// Max-heap sift-down by (FE_START_OFF, FE_END_OFF, ptr) for O(M log M) heapsort.
_fe_sift_down:
	do
		let arr @ abi.arg0, root @ abi.arg1, hend @ abi.arg2
		let child @ abi.arg3, p @ abi.arg4, q @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		while root <s hend do
			child = root
			child <<= 1
			child += 1
			if child >=s hend then
				break
			end
			t0 = child
			t0 += 1
			if t0 <s hend then
				p = mem64[arr + t0 * 8]
				q = mem64[arr + child * 8]
				t0 = mem64[p + FE_START_OFF]
				t1 = mem64[q + FE_START_OFF]
				if t0 >u t1 then
					child += 1
				elseif t0 == t1 then
					t0 = mem64[p + FE_END_OFF]
					t1 = mem64[q + FE_END_OFF]
					if t0 >u t1 then
						child += 1
					elseif t0 == t1 then
						if p >u q then
							child += 1
						end
					end
				end
			end
			p = mem64[arr + child * 8]
			q = mem64[arr + root * 8]
			t0 = mem64[p + FE_START_OFF]
			t1 = mem64[q + FE_START_OFF]
			if t0 <u t1 then
				break
			end
			if t0 == t1 then
				t0 = mem64[p + FE_END_OFF]
				t1 = mem64[q + FE_END_OFF]
				if t0 <u t1 then
					break
				end
				if t0 == t1 then
					if p <=u q then
						break
					end
				end
			end
			mem64[arr + root * 8] = p
			mem64[arr + child * 8] = q
			root = child
		end
		ret
	end

align 4
// apply_edits_to_buf(arg0=src, arg1=src_len, arg2=edits, arg3=n_edits, arg4=file, arg5=max_tier)
//   -> ret0=new_buf, ret1=new_len, arg3=applied_count
apply_edits_to_buf:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let src @ abi.s0, slen @ abi.s1, edits @ abi.s2, idx_arr @ abi.s3, mcnt @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(nedits: u64, file: u64, mtier: u64, cursor: u64, out_buf: u64, out_pos: u64, applied: u64, i: u64, j: u64, key_e: u64), align 16
			src = a0
			slen = a1
			edits = a2
			mem64[stack + frame.nedits] = a3
			mem64[stack + frame.file] = a4
			mem64[stack + frame.mtier] = a5

			if a3 <=s 0 then
				r0 = src
				r1 = slen
				a3 = 0
				goto .aeb_ret
			end

			a0 = a3
			a0 <<= 3
			invoke sys.alloc
			idx_arr = r0
			mcnt = 0

			// 1. Collect matching edits for `file` with tier <= max_tier
			t0 = 0
			mem64[stack + frame.i] = t0
			t1 = mem64[stack + frame.nedits]
			while t0 <s t1 do
				a2 = t0
				t1 = FE_SIZE
				a2 *= t1
				a2 += edits
				t1 = mem64[a2 + FE_TIER]
				a4 = mem64[stack + frame.mtier]
				if t1 <=u a4 then
					t1 = mem64[a2 + FE_START_OFF]
					a4 = mem64[a2 + FE_END_OFF]
					if t1 <=u a4 then
						if a4 <=u slen then
							a0 = mem64[a2 + FE_FILE]
							a1 = mem64[stack + frame.file]
							if a0 ~= 0 then
								if a1 ~= 0 then
									invoke sys.streq
									if r0 ~= 0 then
										t0 = mem64[stack + frame.i]
										a2 = t0
										t1 = FE_SIZE
										a2 *= t1
										a2 += edits
										mem64[idx_arr + mcnt * 8] = a2
										mcnt += 1
									end
								end
							end
						end
					end
				end
				t0 = mem64[stack + frame.i]
				t0 += 1
				mem64[stack + frame.i] = t0
				t1 = mem64[stack + frame.nedits]
			end

			if mcnt == 0 then
				r0 = src
				r1 = slen
				a3 = 0
				goto .aeb_ret
			end

			// 2. Heapsort matching FixEdit* by (start_off, end_off, ptr) in O(M log M)
			if mcnt >s 1 then
				t0 = mcnt
				t0 >>= 1
				mem64[stack + frame.i] = t0
				while t0 >s 0 do
					t0 -= 1
					mem64[stack + frame.i] = t0
					a0 = idx_arr
					a1 = t0
					a2 = mcnt
					invoke _fe_sift_down
					t0 = mem64[stack + frame.i]
				end
				t0 = mcnt
				mem64[stack + frame.i] = t0
				while t0 >s 1 do
					t0 -= 1
					mem64[stack + frame.i] = t0
					a0 = mem64[idx_arr]
					a1 = mem64[idx_arr + t0 * 8]
					mem64[idx_arr] = a1
					mem64[idx_arr + t0 * 8] = a0
					a0 = idx_arr
					a1 = 0
					a2 = t0
					invoke _fe_sift_down
					t0 = mem64[stack + frame.i]
				end
			end

			// 3. Dry pass: compute output length while skipping overlapping edits
			t0 = 0
			mem64[stack + frame.cursor] = t0
			a0 = slen
			mem64[stack + frame.out_pos] = a0
			t0 = 0
			while t0 <s mcnt do
				a1 = mem64[idx_arr + t0 * 8]
				a2 = mem64[a1 + FE_START_OFF]
				a3 = mem64[stack + frame.cursor]
				if a2 >=u a3 then
					a4 = mem64[a1 + FE_END_OFF]
					a5 = mem64[a1 + FE_REP_LEN]
					t1 = mem64[stack + frame.out_pos]
					t1 -= a4
					t1 += a2
					t1 += a5
					mem64[stack + frame.out_pos] = t1
					mem64[stack + frame.cursor] = a4
				end
				t0 += 1
			end

			a0 = mem64[stack + frame.out_pos]
			a0 += 1
			invoke sys.alloc
			mem64[stack + frame.out_buf] = r0

			// 4. Linear build pass
			t0 = 0
			mem64[stack + frame.cursor] = t0
			mem64[stack + frame.out_pos] = t0
			mem64[stack + frame.applied] = t0
			mem64[stack + frame.i] = t0
			while t0 <s mcnt do
				a1 = mem64[idx_arr + t0 * 8]
				a2 = mem64[a1 + FE_START_OFF]
				a3 = mem64[stack + frame.cursor]
				if a2 >=u a3 then
					// Copy src[cursor .. start_off)
					a4 = mem64[stack + frame.out_buf]
					a5 = mem64[stack + frame.out_pos]
					while a3 <u a2 do
						t1 = mem8[src + a3]
						mem8[a4 + a5] = t1
						a3 += 1
						a5 += 1
					end
					// Copy rep_ptr[0 .. rep_len)
					a2 = mem64[a1 + FE_REP_PTR]
					a3 = mem64[a1 + FE_REP_LEN]
					t1 = 0
					while t1 <u a3 do
						a0 = mem8[a2 + t1]
						mem8[a4 + a5] = a0
						t1 += 1
						a5 += 1
					end
					mem64[stack + frame.out_pos] = a5
					a2 = mem64[a1 + FE_END_OFF]
					mem64[stack + frame.cursor] = a2
					t1 = mem64[stack + frame.applied]
					t1 += 1
					mem64[stack + frame.applied] = t1
				end
				t0 = mem64[stack + frame.i]
				t0 += 1
				mem64[stack + frame.i] = t0
			end

			// Copy trailing src[cursor .. slen)
			a3 = mem64[stack + frame.cursor]
			a4 = mem64[stack + frame.out_buf]
			a5 = mem64[stack + frame.out_pos]
			while a3 <u slen do
				t1 = mem8[src + a3]
				mem8[a4 + a5] = t1
				a3 += 1
				a5 += 1
			end
			t1 = 0
			mem8[a4 + a5] = t1
			r0 = a4
			r1 = a5
			a3 = mem64[stack + frame.applied]
			.aeb_ret:
		end
		ret
	end

align 4
// split_lines(arg0=buf, arg1=len) -> ret0=LineSpan*, ret1=n_lines
split_lines:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let buf @ abi.s0, blen @ abi.s1, nlines @ abi.s2, arr @ abi.s3, pos @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			buf = a0
			blen = a1
			if blen == 0 then
				r0 = 0
				r1 = 0
				goto .sl_ret
			end
			// Count lines (number of '\n' + 1 if last byte != '\n')
			nlines = 0
			pos = 0
			while pos <u blen do
				t0 = mem8[buf + pos]
				if t0 == 10 then
					nlines += 1
				end
				pos += 1
			end
			t0 = blen
			t0 -= 1
			t0 = mem8[buf + t0]
			if t0 ~= 10 then
				nlines += 1
			end
			a0 = nlines
			a0 <<= 4
			invoke sys.alloc
			arr = r0
			pos = 0
			t1 = 0
			while pos <u blen do
				a0 = buf
				a0 += pos
				a1 = pos
				while pos <u blen do
					t0 = mem8[buf + pos]
					if t0 == 10 then
						break
					end
					pos += 1
				end
				t0 = pos
				t0 -= a1
				a1 = t1
				a1 <<= 4
				a1 += arr
				mem64[a1 + LS_PTR] = a0
				mem64[a1 + LS_LEN] = t0
				t1 += 1
				if pos <u blen then
					pos += 1
				end
			end
			r0 = arr
			r1 = t1
			.sl_ret:
		end
		ret
	end

align 4
// line_eq(arg0=lines_a, arg1=idx_a, arg2=lines_b, arg3=idx_b) -> ret0=1/0
line_eq:
	do
		let la @ abi.arg0, ia @ abi.arg1, lb @ abi.arg2, ib @ abi.arg3
		let pa @ abi.arg4, pb @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
		ia <<= 4
		la += ia
		ib <<= 4
		lb += ib
		t0 = mem64[la + LS_LEN]
		t1 = mem64[lb + LS_LEN]
		if t0 ~= t1 then
			res = 0
			ret
		end
		pa = mem64[la + LS_PTR]
		pb = mem64[lb + LS_PTR]
		while t0 ~= 0 do
			ia = mem8[pa]
			ib = mem8[pb]
			if ia ~= ib then
				res = 0
				ret
			end
			pa += 1
			pb += 1
			t0 -= 1
		end
		res = 1
		ret
	end

align 4
// emit_unified_diff(arg0=file, arg1=old_buf, arg2=old_len, arg3=new_buf, arg4=new_len)
emit_unified_diff:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let old_l @ abi.s0, n_old @ abi.s1, new_l @ abi.s2, n_new @ abi.s3, idx_o @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(file: u64, obuf: u64, olen: u64, nbuf: u64, nlen: u64, idx_n: u64, ctx_o: u64, ctx_n: u64, end_o: u64, end_n: u64, tail_o: u64, tail_n: u64, dist: u64, di: u64, dj: u64, k: u64), align 16
			mem64[stack + frame.file] = a0
			mem64[stack + frame.obuf] = a1
			mem64[stack + frame.olen] = a2
			mem64[stack + frame.nbuf] = a3
			mem64[stack + frame.nlen] = a4

			a0 = a1
			a1 = a2
			a2 = a3
			a3 = a4
			invoke buf_eq
			if r0 ~= 0 then
				goto .eud_ret
			end

			a0 = mem64[stack + frame.obuf]
			a1 = mem64[stack + frame.olen]
			invoke split_lines
			old_l = r0
			n_old = r1

			a0 = mem64[stack + frame.nbuf]
			a1 = mem64[stack + frame.nlen]
			invoke split_lines
			new_l = r0
			n_new = r1

			// Header: --- <file>\n+++ <file>\n
			addr.near @a0, s_diff_old
			invoke sys.out_cstr
			a0 = mem64[stack + frame.file]
			invoke sys.out_cstr
			a0 = 10
			invoke sys.out_push_byte
			addr.near @a0, s_diff_new
			invoke sys.out_cstr
			a0 = mem64[stack + frame.file]
			invoke sys.out_cstr
			a0 = 10
			invoke sys.out_push_byte

			idx_o = 0
			t0 = 0
			mem64[stack + frame.idx_n] = t0

			.eud_main:
			// Advance past matching lines
			while idx_o <s n_old do
				t0 = mem64[stack + frame.idx_n]
				if t0 >=s n_new then
					break
				end
				a0 = old_l
				a1 = idx_o
				a2 = new_l
				a3 = t0
				invoke line_eq
				if r0 == 0 then
					break
				end
				idx_o += 1
				t0 = mem64[stack + frame.idx_n]
				t0 += 1
				mem64[stack + frame.idx_n] = t0
			end

			t0 = mem64[stack + frame.idx_n]
			if idx_o >=s n_old then
				if t0 >=s n_new then
					goto .eud_ret
				end
			end

			// Leading context: up to 3 lines
			t1 = idx_o
			if t1 >s 3 then
				t1 -= 3
			else
				t1 = 0
			end
			mem64[stack + frame.ctx_o] = t1
			t1 = t0
			if t1 >s 3 then
				t1 -= 3
			else
				t1 = 0
			end
			mem64[stack + frame.ctx_n] = t1

			// Find resync point (end_o, end_n) within lookahead window of 64
			mem64[stack + frame.end_o] = n_old
			mem64[stack + frame.end_n] = n_new
			t0 = 1
			mem64[stack + frame.dist] = t0
			.eud_resync:
			t0 = mem64[stack + frame.dist]
			if t0 >s 64 then
				goto .eud_resync_done
			end
			// First try equal offset (di == dj == dist) for fast 1-to-1 line edits
			a1 = idx_o
			a1 += t0
			a3 = mem64[stack + frame.idx_n]
			a3 += t0
			if a1 <s n_old then
				if a3 <s n_new then
					a0 = old_l
					a2 = new_l
					invoke line_eq
					if r0 ~= 0 then
						t0 = mem64[stack + frame.dist]
						t1 = idx_o
						t1 += t0
						mem64[stack + frame.end_o] = t1
						t1 = mem64[stack + frame.idx_n]
						t1 += t0
						mem64[stack + frame.end_n] = t1
						goto .eud_resync_done
					end
				end
			end
			// Try all (di, dj) with di + dj == dist
			t0 = mem64[stack + frame.dist]
			t1 = 0
			mem64[stack + frame.di] = t1
			while t1 <=s t0 do
				a4 = t0
				a4 -= t1
				mem64[stack + frame.dj] = a4
				a1 = idx_o
				a1 += t1
				a3 = mem64[stack + frame.idx_n]
				a3 += a4
				if a1 <s n_old then
					if a3 <s n_new then
						a0 = old_l
						a2 = new_l
						invoke line_eq
						if r0 ~= 0 then
							t1 = mem64[stack + frame.di]
							a4 = mem64[stack + frame.dj]
							a1 = idx_o
							a1 += t1
							mem64[stack + frame.end_o] = a1
							a3 = mem64[stack + frame.idx_n]
							a3 += a4
							mem64[stack + frame.end_n] = a3
							goto .eud_resync_done
						end
					end
				end
				t1 = mem64[stack + frame.di]
				t1 += 1
				mem64[stack + frame.di] = t1
				t0 = mem64[stack + frame.dist]
			end
			t0 = mem64[stack + frame.dist]
			t0 += 1
			mem64[stack + frame.dist] = t0
			goto .eud_resync

			.eud_resync_done:
			// Trailing context: up to 3 lines
			t0 = mem64[stack + frame.end_o]
			t0 += 3
			if t0 >s n_old then
				t0 = n_old
			end
			mem64[stack + frame.tail_o] = t0
			t0 = mem64[stack + frame.end_n]
			t0 += 3
			if t0 >s n_new then
				t0 = n_new
			end
			mem64[stack + frame.tail_n] = t0

			// Hunk header: @@ -<ctx_o+1>,<tail_o-ctx_o> +<ctx_n+1>,<tail_n-ctx_n> @@\n
			addr.near @a0, s_hunk_pre
			invoke sys.out_cstr
			a0 = mem64[stack + frame.ctx_o]
			a0 += 1
			invoke sys.out_dec
			a0 = ','
			invoke sys.out_push_byte
			a0 = mem64[stack + frame.tail_o]
			t0 = mem64[stack + frame.ctx_o]
			a0 -= t0
			invoke sys.out_dec
			addr.near @a0, s_hunk_mid
			invoke sys.out_cstr
			a0 = mem64[stack + frame.ctx_n]
			a0 += 1
			invoke sys.out_dec
			a0 = ','
			invoke sys.out_push_byte
			a0 = mem64[stack + frame.tail_n]
			t0 = mem64[stack + frame.ctx_n]
			a0 -= t0
			invoke sys.out_dec
			addr.near @a0, s_hunk_end
			invoke sys.out_cstr

			// Emit leading context
			t0 = mem64[stack + frame.ctx_o]
			mem64[stack + frame.k] = t0
			while t0 <s idx_o do
				a0 = ' '
				invoke sys.out_push_byte
				t0 = mem64[stack + frame.k]
				t0 <<= 4
				t0 += old_l
				a0 = mem64[t0 + LS_PTR]
				a1 = mem64[t0 + LS_LEN]
				invoke sys.out_bytes
				a0 = 10
				invoke sys.out_push_byte
				t0 = mem64[stack + frame.k]
				t0 += 1
				mem64[stack + frame.k] = t0
			end

			// Emit removed lines
			t0 = idx_o
			mem64[stack + frame.k] = t0
			t1 = mem64[stack + frame.end_o]
			while t0 <s t1 do
				a0 = '-'
				invoke sys.out_push_byte
				t0 = mem64[stack + frame.k]
				t0 <<= 4
				t0 += old_l
				a0 = mem64[t0 + LS_PTR]
				a1 = mem64[t0 + LS_LEN]
				invoke sys.out_bytes
				a0 = 10
				invoke sys.out_push_byte
				t0 = mem64[stack + frame.k]
				t0 += 1
				mem64[stack + frame.k] = t0
				t1 = mem64[stack + frame.end_o]
			end

			// Emit added lines
			t0 = mem64[stack + frame.idx_n]
			mem64[stack + frame.k] = t0
			t1 = mem64[stack + frame.end_n]
			while t0 <s t1 do
				a0 = '+'
				invoke sys.out_push_byte
				t0 = mem64[stack + frame.k]
				t0 <<= 4
				t0 += new_l
				a0 = mem64[t0 + LS_PTR]
				a1 = mem64[t0 + LS_LEN]
				invoke sys.out_bytes
				a0 = 10
				invoke sys.out_push_byte
				t0 = mem64[stack + frame.k]
				t0 += 1
				mem64[stack + frame.k] = t0
				t1 = mem64[stack + frame.end_n]
			end

			// Emit trailing context
			t0 = mem64[stack + frame.end_o]
			mem64[stack + frame.k] = t0
			t1 = mem64[stack + frame.tail_o]
			while t0 <s t1 do
				a0 = ' '
				invoke sys.out_push_byte
				t0 = mem64[stack + frame.k]
				t0 <<= 4
				t0 += old_l
				a0 = mem64[t0 + LS_PTR]
				a1 = mem64[t0 + LS_LEN]
				invoke sys.out_bytes
				a0 = 10
				invoke sys.out_push_byte
				t0 = mem64[stack + frame.k]
				t0 += 1
				mem64[stack + frame.k] = t0
				t1 = mem64[stack + frame.tail_o]
			end

			idx_o = mem64[stack + frame.end_o]
			t0 = mem64[stack + frame.end_n]
			mem64[stack + frame.idx_n] = t0
			goto .eud_main

			.eud_ret:
		end
		ret
	end

align 4
// actuate_file(arg0=file, arg1=old_buf, arg2=old_len, arg3=new_buf, arg4=new_len, arg5=flags) -> ret0=1 if changed
actuate_file:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0
		let file @ abi.s0, obuf @ abi.s1, olen @ abi.s2, nbuf @ abi.s3, nlen @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(flg: u64), align 16
			file = a0
			obuf = a1
			olen = a2
			nbuf = a3
			nlen = a4
			mem64[stack + frame.flg] = a5

			a0 = obuf
			a1 = olen
			a2 = nbuf
			a3 = nlen
			invoke buf_eq
			if r0 ~= 0 then
				r0 = 0
				goto .af_ret
			end

			t0 = mem64[stack + frame.flg]
			t0 &= sapphire.ADVF_DIFF
			if t0 ~= 0 then
				a0 = file
				a1 = obuf
				a2 = olen
				a3 = nbuf
				a4 = nlen
				invoke emit_unified_diff
				r0 = 1
				goto .af_ret
			end

			t0 = mem64[stack + frame.flg]
			t0 &= sapphire.ADVF_FIX
			if t0 ~= 0 then
				a0 = file
				a1 = nbuf
				a2 = nlen
				invoke sys.write_file
				if r0 == 0 then
					t0 = mem64[stack + frame.flg]
					t0 &= sapphire.ADVF_LINT
					if t0 == 0 then
						addr.near @a0, s_formatted
					else
						addr.near @a0, s_updated
					end
					invoke sys.out_cstr
					a0 = file
					invoke sys.out_cstr
					a0 = 10
					invoke sys.out_push_byte
					r0 = 1
					goto .af_ret
				end
			end
			r0 = 0
			.af_ret:
		end
		ret
	end

// ============================================================================
// Read-Only Strings
// ============================================================================

s_std_pfx:   byte "std/", 0
s_std_mid:   byte "/std/", 0
s_diff_old:  byte "--- ", 0
s_diff_new:  byte "+++ ", 0
s_hunk_pre:  byte "@@ -", 0
s_hunk_mid:  byte " +", 0
s_hunk_end:  byte " @@\n", 0
s_formatted: byte "formatted ", 0
s_updated:   byte "updated ", 0

align 4
