// Sapphire Advisor — Canonical Single-Tab Formatter (`--fmt`, `--fmt --diff`, `--fmt --fix`)
// Portable dual-arch (`sysv_x64`, `aapcs64`, `darwin_a64`), single-tab indented.

BLK_GENERIC   = 1
BLK_REGION    = 2
BLK_DO        = 3
BLK_MATCH     = 4
BLK_MATCH_ARM = 5
BLK_DECL      = 6

struct FmtResult, layout=c
	out_buf:           u64
	out_len:           u64
	indent_fixes:      u64
	first_indent_line: u64
	ws_fixes:          u64
	first_ws_line:     u64
end
assert FmtResult.SIZE == 48

FR_OUT_BUF     = FmtResult.out_buf
FR_OUT_LEN     = FmtResult.out_len
FR_INDENT_FIX  = FmtResult.indent_fixes
FR_FIRST_IND   = FmtResult.first_indent_line
FR_WS_FIX      = FmtResult.ws_fixes
FR_FIRST_WS    = FmtResult.first_ws_line
FR_SIZE        = FmtResult.SIZE

struct LineInfo, layout=c
	first_ptr:    u64
	first_len:    u64
	last_ptr:     u64
	last_len:     u64
	is_comment:   u64
	is_label:     u64   // 0=none, 1=label-only, 2=label+do, 3=label+other
	has_goto:     u64
	is_local_lbl: u64
end
assert LineInfo.SIZE == 64

LI_FIRST_PTR  = LineInfo.first_ptr
LI_FIRST_LEN  = LineInfo.first_len
LI_LAST_PTR   = LineInfo.last_ptr
LI_LAST_LEN   = LineInfo.last_len
LI_IS_COMMENT = LineInfo.is_comment
LI_IS_LABEL   = LineInfo.is_label
LI_HAS_GOTO   = LineInfo.has_goto
LI_IS_LOCAL   = LineInfo.is_local_lbl
LI_SIZE       = LineInfo.SIZE

// ============================================================================
// Portable Contracts
// ============================================================================

contract is_ident_start
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

contract is_ident_cont
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

contract tok_eq
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract tok_in_tbl
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract scan_line_info
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract fmt_grow_buf
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract format_source
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

contract _format_declarations
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

contract check_and_format
	inputs    abi.arg0, abi.arg1, state
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end

// ============================================================================
// Lexical & Keyword Helpers
// ============================================================================

align 4
// is_ident_start(arg0=chr) -> ret0=1/0
is_ident_start:
	do
		let chr @ abi.arg0, res @ abi.ret0
		if chr >=u 'a' then
			if chr <=u 'z' then
				res = 1
				ret
			end
		end
		if chr >=u 'A' then
			if chr <=u 'Z' then
				res = 1
				ret
			end
		end
		if chr == '_' then
			res = 1
			ret
		end
		if chr == '.' then
			res = 1
			ret
		end
		res = 0
		ret
	end

align 4
// is_ident_cont(arg0=chr) -> ret0=1/0
is_ident_cont:
	do
		let chr @ abi.arg0, res @ abi.ret0
		if chr >=u '0' then
			if chr <=u '9' then
				res = 1
				ret
			end
		end
		if chr >=u 'a' then
			if chr <=u 'z' then
				res = 1
				ret
			end
		end
		if chr >=u 'A' then
			if chr <=u 'Z' then
				res = 1
				ret
			end
		end
		if chr == '_' then
			res = 1
			ret
		end
		if chr == '.' then
			res = 1
			ret
		end
		res = 0
		ret
	end

align 4
// tok_eq(arg0=ptr, arg1=len, arg2=kw_cstr) -> ret0=1 if exact match, 0 otherwise
tok_eq:
	do
		let p @ abi.arg0, n @ abi.arg1, kw @ abi.arg2
		let c1 @ abi.t0, c2 @ abi.t1, res @ abi.ret0
		if p == 0 then
			res = 0
			ret
		end
		while n ~= 0 do
			c1 = mem8[p]
			c2 = mem8[kw]
			if c2 == 0 then
				res = 0
				ret
			end
			if c1 ~= c2 then
				res = 0
				ret
			end
			p += 1
			kw += 1
			n -= 1
		end
		c2 = mem8[kw]
		if c2 == 0 then
			res = 1
		else
			res = 0
		end
		ret
	end

align 4
// tok_in_tbl(arg0=ptr, arg1=len, arg2=null_term_cstr_tbl) -> ret0=1/0
tok_in_tbl:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let p @ abi.s0, n @ abi.s1, tbl @ abi.s2, idx @ abi.s3, found @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			p = a0
			n = a1
			tbl = a2
			found = 0
			if p ~= 0 then
				if n ~= 0 then
					idx = 0
					a2 = mem64[tbl + idx]
					while a2 ~= 0 do
						a2 += tbl
						a0 = p
						a1 = n
						invoke tok_eq
						if r0 ~= 0 then
							found = 1
							break
						end
						idx += 8
						a2 = mem64[tbl + idx]
					end
				end
			end
			r0 = found
		end
		ret
	end

align 4
// scan_line_info(arg0=trimmed_ptr, arg1=trimmed_len, arg2=LineInfo*) -> ret0=opens_block_comment (1/0)
scan_line_info:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let ptr @ abi.s0, slen @ abi.s1, info @ abi.s2, pos @ abi.s3, in_bc @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tok_s: u64, tok_n: u64, qch: u64, saw_code: u64), align 16
			ptr = a0
			slen = a1
			info = a2
			in_bc = 0

			// Zero LineInfo (64 bytes)
			t0 = 0
			while t0 <u LI_SIZE do
				t1 = 0
				mem64[info + t0] = t1
				t0 += 8
			end
			t0 = 0
			mem64[stack + frame.saw_code] = t0

			pos = 0
			while pos <u slen do
				t0 = mem8[ptr + pos]
				// Skip spaces / tabs
				if t0 == ' ' then
					pos += 1
					continue
				end
				if t0 == 9 then
					pos += 1
					continue
				end
				// Line comment //
				if t0 == '/' then
					t1 = pos
					t1 += 1
					if t1 <u slen then
						t1 = mem8[ptr + t1]
						if t1 == '/' then
							break
						end
						// Block comment /* ... */
						if t1 == '*' then
							pos += 2
							in_bc = 1
							while pos <u slen do
								t0 = mem8[ptr + pos]
								if t0 == '*' then
									t1 = pos
									t1 += 1
									if t1 <u slen then
										t1 = mem8[ptr + t1]
										if t1 == '/' then
											pos += 2
											in_bc = 0
											break
										end
									end
								end
								pos += 1
							end
							continue
						end
					end
				end

				t1 = 1
				mem64[stack + frame.saw_code] = t1

				// String or char literal
				if t0 == '"' then
					mem64[stack + frame.qch] = t0
					t1 = 0
					mem64[info + LI_LAST_LEN] = t1
					pos += 1
					while pos <u slen do
						t0 = mem8[ptr + pos]
						if t0 == 92 then
							pos += 2
							continue
						end
						pos += 1
						t1 = mem64[stack + frame.qch]
						if t0 == t1 then
							break
						end
					end
					continue
				end
				if t0 == 39 then
					mem64[stack + frame.qch] = t0
					t1 = 0
					mem64[info + LI_LAST_LEN] = t1
					pos += 1
					while pos <u slen do
						t0 = mem8[ptr + pos]
						if t0 == 92 then
							pos += 2
							continue
						end
						pos += 1
						t1 = mem64[stack + frame.qch]
						if t0 == t1 then
							break
						end
					end
					continue
				end

				// Identifier token
				a0 = t0
				invoke is_ident_start
				if r0 ~= 0 then
					mem64[stack + frame.tok_s] = pos
					pos += 1
					while pos <u slen do
						a0 = mem8[ptr + pos]
						invoke is_ident_cont
						if r0 == 0 then
							break
						end
						pos += 1
					end
					t0 = mem64[stack + frame.tok_s]
					t1 = pos
					t1 -= t0
					mem64[stack + frame.tok_n] = t1

					// Check if this is the first token on the line
					a0 = mem64[info + LI_FIRST_LEN]
					if a0 == 0 then
						a1 = ptr
						a1 += t0
						mem64[info + LI_FIRST_PTR] = a1
						mem64[info + LI_FIRST_LEN] = t1
						// Check if immediately followed by ':' (label, not ':=' or ':32')
						if pos <u slen then
							a0 = mem8[ptr + pos]
							if a0 == ':' then
								a1 = pos
								a1 += 1
								t0 = 0
								if a1 >=u slen then
									t0 = 1
								else
									a2 = mem8[ptr + a1]
									if a2 == ' ' then
										t0 = 1
									elseif a2 == 9 then
										t0 = 1
									elseif a2 == '/' then
										t0 = 1
									end
								end
								if t0 ~= 0 then
									pos += 1
									a0 = mem64[info + LI_FIRST_PTR]
									a0 = mem8[a0]
									if a0 == '.' then
										t0 = 1
										mem64[info + LI_IS_LOCAL] = t0
									end
									// Skip whitespace after ':' to classify label-only vs label+do vs label+other
									while pos <u slen do
										a0 = mem8[ptr + pos]
										if a0 == ' ' then
											pos += 1
										elseif a0 == 9 then
											pos += 1
										else
											break
										end
									end
									if pos >=u slen then
										t0 = 1
										mem64[info + LI_IS_LABEL] = t0
									else
										a0 = mem8[ptr + pos]
										t0 = 0
										if a0 == '/' then
											a1 = pos
											a1 += 1
											if a1 <u slen then
												a2 = mem8[ptr + a1]
												if a2 == '/' then
													t0 = 1
												elseif a2 == '*' then
													t0 = 1
												end
											end
										end
										if t0 ~= 0 then
											t0 = 1
											mem64[info + LI_IS_LABEL] = t0
										else
											// Check if followed by standalone keyword "do"
											t0 = 0
											if a0 == 'd' then
												a1 = pos
												a1 += 1
												if a1 <u slen then
													a2 = mem8[ptr + a1]
													if a2 == 'o' then
														a1 += 1
														if a1 >=u slen then
															t0 = 1
														else
															a2 = mem8[ptr + a1]
															if a2 == ' ' then
																t0 = 1
															elseif a2 == 9 then
																t0 = 1
															elseif a2 == '/' then
																t0 = 1
															end
														end
													end
												end
											end
											if t0 ~= 0 then
												t0 = 2
												mem64[info + LI_IS_LABEL] = t0
											else
												t0 = 3
												mem64[info + LI_IS_LABEL] = t0
											end
										end
									end
									continue
								end
							end
						end
					end

					// Update last_ptr / last_len
					t0 = mem64[stack + frame.tok_s]
					t1 = mem64[stack + frame.tok_n]
					a0 = ptr
					a0 += t0
					mem64[info + LI_LAST_PTR] = a0
					mem64[info + LI_LAST_LEN] = t1

					// Check if token is "goto"
					a1 = t1
					addr.near @a2, kw_goto
					invoke tok_eq
					if r0 ~= 0 then
						t0 = 1
						mem64[info + LI_HAS_GOTO] = t0
					end
					continue
				end

				// Non-identifier character: clear last_len and advance
				t1 = 0
				mem64[info + LI_LAST_LEN] = t1
				pos += 1
			end

			t0 = mem64[stack + frame.saw_code]
			if t0 == 0 then
				t1 = 1
				mem64[info + LI_IS_COMMENT] = t1
			end
			r0 = in_bc
		end
		ret
	end

// ============================================================================
// Core Canonical Formatter
// ============================================================================

align 4
// fmt_grow_buf(arg0=buf, arg1=used, arg2=cap, arg3=need) -> ret0=buf, ret1=cap
// Ensures buf has space for used + need bytes, doubling capacity dynamically via sys.alloc.
fmt_grow_buf:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let buf @ abi.s0, used @ abi.s1, cap @ abi.s2, req @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			buf = a0
			used = a1
			cap = a2
			req = used
			req += a3
			if req <=u cap then
				r0 = buf
				r1 = cap
				goto .fg_ret
			end
			if cap <u 64 then
				cap = 64
			end
			while cap <u req do
				cap <<= 1
			end
			a0 = cap
			invoke sys.alloc
			t0 = 0
			while t0 <u used do
				t1 = mem8[buf + t0]
				mem8[r0 + t0] = t1
				t0 += 1
			end
			r1 = cap
			.fg_ret:
		end
		ret
	end

align 4
// format_source(arg0=src, arg1=src_len, arg2=FmtResult*)
format_source:
	do
		let declarations @ abi.arg3
		addr.near @declarations, tbl_decl_kw
		tail_invoke _format_declarations
	end

_format_declarations:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let src @ abi.s0, slen @ abi.s1, res @ abi.s2, pos @ abi.s3, out_buf @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out_pos: u64, out_cap: u64, blk_buf: u64, blk_cap: u64, line_no: u64, depth: u64, after_lbl: u64, in_do: u64, in_bc: u64, blank_run: u64, blk_top: u64, raw_s: u64, raw_e: u64, trim_s: u64, trim_e: u64, target_tabs: u64, next_bc: u64, had_nl: u64, p_kind: u64, p_al: u64, linfo: u8[64], declarations: ptr), align 16
			mem64[stack + frame.declarations] = a3
			src = a0
			slen = a1
			res = a2

			// Zero FmtResult
			t0 = 0
			while t0 <u FR_SIZE do
				t1 = 0
				mem64[res + t0] = t1
				t0 += 8
			end

			// Allocate dynamic output buffer and dynamic block stack (2 bytes per entry: kind, al)
			a0 = slen
			a0 <<= 1
			movi @t0, 4096
			a0 += t0
			mem64[stack + frame.out_cap] = a0
			invoke sys.alloc
			out_buf = r0
			mem64[res + FR_OUT_BUF] = out_buf

			a0 = 128
			mem64[stack + frame.blk_cap] = a0
			invoke sys.alloc
			mem64[stack + frame.blk_buf] = r0

			t0 = 0
			mem64[stack + frame.out_pos] = t0
			mem64[stack + frame.line_no] = t0
			mem64[stack + frame.depth] = t0
			mem64[stack + frame.after_lbl] = t0
			mem64[stack + frame.in_do] = t0
			mem64[stack + frame.in_bc] = t0
			mem64[stack + frame.blank_run] = t0
			mem64[stack + frame.blk_top] = t0
			mem64[stack + frame.had_nl] = t0

			pos = 0
			.fs_line_loop:
			if pos >=u slen then
				goto .fs_done
			end

			t0 = mem64[stack + frame.line_no]
			t0 += 1
			mem64[stack + frame.line_no] = t0
			mem64[stack + frame.raw_s] = pos

			// Scan to CR / LF / EOF
			while pos <u slen do
				t0 = mem8[src + pos]
				if t0 == 10 then
					break
				end
				if t0 == 13 then
					break
				end
				pos += 1
			end
			mem64[stack + frame.raw_e] = pos

			// Consume line ending (\r\n, \r, or \n)
			t1 = 0
			mem64[stack + frame.had_nl] = t1
			if pos <u slen then
				t0 = mem8[src + pos]
				if t0 == 13 then
					// CRLF or CR -> ws_fix
					t1 = mem64[res + FR_WS_FIX]
					t1 += 1
					mem64[res + FR_WS_FIX] = t1
					t1 = mem64[res + FR_FIRST_WS]
					if t1 == 0 then
						t1 = mem64[stack + frame.line_no]
						mem64[res + FR_FIRST_WS] = t1
					end
					pos += 1
					if pos <u slen then
						t0 = mem8[src + pos]
						if t0 == 10 then
							pos += 1
						end
					end
					t1 = 1
					mem64[stack + frame.had_nl] = t1
				elseif t0 == 10 then
					pos += 1
					t1 = 1
					mem64[stack + frame.had_nl] = t1
				end
			else
				// EOF without trailing newline -> ws_fix
				t1 = mem64[res + FR_WS_FIX]
				t1 += 1
				mem64[res + FR_WS_FIX] = t1
				t1 = mem64[res + FR_FIRST_WS]
				if t1 == 0 then
					t1 = mem64[stack + frame.line_no]
					mem64[res + FR_FIRST_WS] = t1
				end
			end

			// Strip trailing spaces & tabs
			a0 = mem64[stack + frame.raw_s]
			a1 = mem64[stack + frame.raw_e]
			while a1 >u a0 do
				t0 = a1
				t0 -= 1
				t0 = mem8[src + t0]
				if t0 == ' ' then
					a1 -= 1
				elseif t0 == 9 then
					a1 -= 1
				else
					break
				end
			end
			mem64[stack + frame.trim_e] = a1
			t0 = mem64[stack + frame.raw_e]
			if a1 <u t0 then
				t1 = mem64[res + FR_WS_FIX]
				t1 += 1
				mem64[res + FR_WS_FIX] = t1
				t1 = mem64[res + FR_FIRST_WS]
				if t1 == 0 then
					t1 = mem64[stack + frame.line_no]
					mem64[res + FR_FIRST_WS] = t1
				end
			end

			// Blank line handling
			if a1 == a0 then
				t0 = mem64[stack + frame.in_bc]
				if t0 ~= 0 then
					a0 = out_buf
					a1 = mem64[stack + frame.out_pos]
					a2 = mem64[stack + frame.out_cap]
					a3 = 2
					invoke fmt_grow_buf
					out_buf = r0
					mem64[stack + frame.out_cap] = r1
					mem64[res + FR_OUT_BUF] = out_buf
					a2 = mem64[stack + frame.out_pos]
					t1 = 10
					mem8[out_buf + a2] = t1
					a2 += 1
					mem64[stack + frame.out_pos] = a2
				else
					t0 = mem64[stack + frame.blank_run]
					t0 += 1
					mem64[stack + frame.blank_run] = t0
					if t0 <=u 2 then
						a0 = out_buf
						a1 = mem64[stack + frame.out_pos]
						a2 = mem64[stack + frame.out_cap]
						a3 = 2
						invoke fmt_grow_buf
						out_buf = r0
						mem64[stack + frame.out_cap] = r1
						mem64[res + FR_OUT_BUF] = out_buf
						a2 = mem64[stack + frame.out_pos]
						t1 = 10
						mem8[out_buf + a2] = t1
						a2 += 1
						mem64[stack + frame.out_pos] = a2
						t1 = mem64[stack + frame.blk_top]
						if t1 == 0 then
							t1 = 0
							mem64[stack + frame.after_lbl] = t1
						end
					else
						// Collapse 3+ blank lines -> ws_fix
						t1 = mem64[res + FR_WS_FIX]
						t1 += 1
						mem64[res + FR_WS_FIX] = t1
						t1 = mem64[res + FR_FIRST_WS]
						if t1 == 0 then
							t1 = mem64[stack + frame.line_no]
							mem64[res + FR_FIRST_WS] = t1
						end
					end
				end
				goto .fs_line_loop
			end

			// Non-blank line
			t0 = 0
			mem64[stack + frame.blank_run] = t0

			// If currently inside multi-line /* ... */ block comment, preserve verbatim
			t0 = mem64[stack + frame.in_bc]
			if t0 ~= 0 then
				a3 = mem64[stack + frame.trim_e]
				t0 = mem64[stack + frame.raw_s]
				a3 -= t0
				a3 += 2
				a0 = out_buf
				a1 = mem64[stack + frame.out_pos]
				a2 = mem64[stack + frame.out_cap]
				invoke fmt_grow_buf
				out_buf = r0
				mem64[stack + frame.out_cap] = r1
				mem64[res + FR_OUT_BUF] = out_buf
				a0 = mem64[stack + frame.raw_s]
				a1 = mem64[stack + frame.trim_e]
				a2 = mem64[stack + frame.out_pos]
				while a0 <u a1 do
					t0 = mem8[src + a0]
					mem8[out_buf + a2] = t0
					// Check for */
					if t0 == '*' then
						t1 = a0
						t1 += 1
						if t1 <u a1 then
							t1 = mem8[src + t1]
							if t1 == '/' then
								t1 = 0
								mem64[stack + frame.in_bc] = t1
							end
						end
					end
					a0 += 1
					a2 += 1
				end
				t0 = 10
				mem8[out_buf + a2] = t0
				a2 += 1
				mem64[stack + frame.out_pos] = a2
				goto .fs_line_loop
			end

			// Skip leading whitespace to find trim_s
			a0 = mem64[stack + frame.raw_s]
			a1 = mem64[stack + frame.trim_e]
			while a0 <u a1 do
				t0 = mem8[src + a0]
				if t0 == ' ' then
					a0 += 1
				elseif t0 == 9 then
					a0 += 1
				else
					break
				end
			end
			mem64[stack + frame.trim_s] = a0

			// Scan tokens on trimmed line
			a1 -= a0
			a0 += src
			addr_stack @a2, frame.linfo
			invoke scan_line_info
			mem64[stack + frame.next_bc] = r0

			// Classify line & compute target_tabs
			addr_stack @a2, frame.linfo

			// Check if top of block stack is BLK_DECL (struct/enum/contract/dll_import)
			t0 = 0
			t1 = mem64[stack + frame.blk_top]
			if t1 >s 0 then
				t1 -= 1
				t1 <<= 1
				a0 = mem64[stack + frame.blk_buf]
				t0 = mem8[a0 + t1]
			end
			// t0 = top_blk (0 if stack empty)

			// 1. Comment-only line
			a0 = mem64[a2 + LI_IS_COMMENT]
			if a0 ~= 0 then
				t1 = mem64[stack + frame.depth]
				a1 = mem64[stack + frame.after_lbl]
				t1 += a1
				mem64[stack + frame.target_tabs] = t1
				goto .fs_emit_line
			end

			// 2. Label lines (ignored inside BLK_DECL where `field: type` is a field, not a label)
			a0 = mem64[a2 + LI_IS_LABEL]
			if a0 ~= 0 then
				if t0 ~= BLK_DECL then
					if a0 == 1 then
						// Label on its own line
						a1 = mem64[a2 + LI_IS_LOCAL]
						t1 = mem64[stack + frame.in_do]
						if a1 ~= 0 then
							if t1 >s 0 then
								// .local: inside `do` -> current `do` block depth
								t1 = mem64[stack + frame.depth]
								a1 = mem64[stack + frame.after_lbl]
								t1 += a1
								mem64[stack + frame.target_tabs] = t1
								goto .fs_emit_line
							end
						end
						t1 = mem64[stack + frame.depth]
						mem64[stack + frame.target_tabs] = t1
						t1 = 1
						mem64[stack + frame.after_lbl] = t1
						goto .fs_emit_line
					elseif a0 == 2 then
						// `label: do`
						t1 = mem64[stack + frame.depth]
						mem64[stack + frame.target_tabs] = t1
						t1 += 1
						mem64[stack + frame.depth] = t1
						t1 = mem64[stack + frame.in_do]
						t1 += 1
						mem64[stack + frame.in_do] = t1
						t1 = 0
						mem64[stack + frame.after_lbl] = t1
						t0 = BLK_DO
						mem64[stack + frame.p_kind] = t0
						mem64[stack + frame.p_al] = t1
						goto .fs_push_blk_emit
					else
						// `label: <inline data/code>`
						t1 = mem64[stack + frame.in_do]
						if t1 >s 0 then
							t1 = mem64[stack + frame.depth]
							a1 = mem64[stack + frame.after_lbl]
							t1 += a1
							mem64[stack + frame.target_tabs] = t1
						else
							t1 = mem64[stack + frame.depth]
							mem64[stack + frame.target_tabs] = t1
							t1 = 0
							mem64[stack + frame.after_lbl] = t1
						end
						goto .fs_emit_line
					end
				end
			end

			// 3. Block closer: `end`
			a0 = mem64[a2 + LI_FIRST_PTR]
			a1 = mem64[a2 + LI_FIRST_LEN]
			addr.near @a2, kw_end
			invoke tok_eq
			if r0 ~= 0 then
				// If top is BLK_MATCH_ARM, pop it first
				t1 = mem64[stack + frame.blk_top]
				if t1 >s 0 then
					t1 -= 1
					a0 = mem64[stack + frame.blk_buf]
					a1 = t1
					a1 <<= 1
					t0 = mem8[a0 + a1]
					if t0 == BLK_MATCH_ARM then
						mem64[stack + frame.blk_top] = t1
						t0 = mem64[stack + frame.depth]
						if t0 >s 0 then
							t0 -= 1
						end
						mem64[stack + frame.depth] = t0
					end
				end
				// Pop enclosing block
				t1 = mem64[stack + frame.blk_top]
				if t1 >s 0 then
					t1 -= 1
					mem64[stack + frame.blk_top] = t1
					t1 <<= 1
					a0 = mem64[stack + frame.blk_buf]
					t0 = mem8[a0 + t1]
					t1 += 1
					a1 = mem8[a0 + t1]
					if t0 == BLK_REGION then
						t1 = mem64[stack + frame.depth]
						mem64[stack + frame.target_tabs] = t1
						t1 = 0
						mem64[stack + frame.after_lbl] = t1
					elseif t0 == BLK_DO then
						t1 = mem64[stack + frame.depth]
						if t1 >s 0 then
							t1 -= 1
						end
						mem64[stack + frame.depth] = t1
						t1 += a1
						mem64[stack + frame.target_tabs] = t1
						t1 = mem64[stack + frame.in_do]
						if t1 >s 0 then
							t1 -= 1
						end
						mem64[stack + frame.in_do] = t1
						t1 = 0
						mem64[stack + frame.after_lbl] = t1
					else
						t1 = mem64[stack + frame.depth]
						if t1 >s 0 then
							t1 -= 1
						end
						mem64[stack + frame.depth] = t1
						t1 += a1
						mem64[stack + frame.target_tabs] = t1
						mem64[stack + frame.after_lbl] = a1
					end
				else
					t1 = 0
					mem64[stack + frame.depth] = t1
					mem64[stack + frame.target_tabs] = t1
				end
				goto .fs_emit_line
			end

			// 4. Block closer: `until` (closes `repeat`)
			addr_stack @a2, frame.linfo
			a0 = mem64[a2 + LI_FIRST_PTR]
			a1 = mem64[a2 + LI_FIRST_LEN]
			addr.near @a2, kw_until
			invoke tok_eq
			if r0 ~= 0 then
				t1 = mem64[stack + frame.blk_top]
				if t1 >s 0 then
					t1 -= 1
					mem64[stack + frame.blk_top] = t1
					t1 <<= 1
					t1 += 1
					a0 = mem64[stack + frame.blk_buf]
					a1 = mem8[a0 + t1]
					t0 = mem64[stack + frame.depth]
					if t0 >s 0 then
						t0 -= 1
					end
					mem64[stack + frame.depth] = t0
					t0 += a1
					mem64[stack + frame.target_tabs] = t0
					mem64[stack + frame.after_lbl] = a1
				else
					t0 = 0
					mem64[stack + frame.target_tabs] = t0
				end
				goto .fs_emit_line
			end

			// 5. Mid-block: `when` (inside `match`)
			addr_stack @a2, frame.linfo
			a0 = mem64[a2 + LI_FIRST_PTR]
			a1 = mem64[a2 + LI_FIRST_LEN]
			addr.near @a2, kw_when
			invoke tok_eq
			if r0 ~= 0 then
				// Pop previous BLK_MATCH_ARM if active
				t1 = mem64[stack + frame.blk_top]
				if t1 >s 0 then
					t1 -= 1
					a0 = mem64[stack + frame.blk_buf]
					a1 = t1
					a1 <<= 1
					t0 = mem8[a0 + a1]
					if t0 == BLK_MATCH_ARM then
						mem64[stack + frame.blk_top] = t1
						t0 = mem64[stack + frame.depth]
						if t0 >s 0 then
							t0 -= 1
						end
						mem64[stack + frame.depth] = t0
					end
				end
				// Emit `when` at match_depth
				t0 = mem64[stack + frame.depth]
				t1 = mem64[stack + frame.after_lbl]
				t0 += t1
				mem64[stack + frame.target_tabs] = t0
				// If ends with `then`, push BLK_MATCH_ARM
				addr_stack @a2, frame.linfo
				a0 = mem64[a2 + LI_LAST_PTR]
				a1 = mem64[a2 + LI_LAST_LEN]
				addr.near @a2, kw_then
				invoke tok_eq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.depth]
					t0 += 1
					mem64[stack + frame.depth] = t0
					t0 = BLK_MATCH_ARM
					mem64[stack + frame.p_kind] = t0
					t1 = mem64[stack + frame.after_lbl]
					mem64[stack + frame.p_al] = t1
					goto .fs_push_blk_emit
				end
				goto .fs_emit_line
			end

			// 6. Mid-block: `else` (handle match `else` / `else goto` vs ordinary `else`)
			addr_stack @a2, frame.linfo
			a0 = mem64[a2 + LI_FIRST_PTR]
			a1 = mem64[a2 + LI_FIRST_LEN]
			addr.near @a2, kw_else
			invoke tok_eq
			if r0 ~= 0 then
				t0 = 0
				t1 = mem64[stack + frame.blk_top]
				if t1 >s 0 then
					t1 -= 1
					a0 = mem64[stack + frame.blk_buf]
					a1 = t1
					a1 <<= 1
					t0 = mem8[a0 + a1]
				end
				if t0 == BLK_MATCH_ARM then
					// Pop previous arm
					mem64[stack + frame.blk_top] = t1
					t0 = mem64[stack + frame.depth]
					if t0 >s 0 then
						t0 -= 1
					end
					mem64[stack + frame.depth] = t0
					t0 = BLK_MATCH
				end
				if t0 == BLK_MATCH then
					// Inside match: emit at match_depth
					t0 = mem64[stack + frame.depth]
					t1 = mem64[stack + frame.after_lbl]
					t0 += t1
					mem64[stack + frame.target_tabs] = t0
					// Push BLK_MATCH_ARM only if not `else goto ...`
					addr_stack @a2, frame.linfo
					a0 = mem64[a2 + LI_HAS_GOTO]
					if a0 == 0 then
						t0 = mem64[stack + frame.depth]
						t0 += 1
						mem64[stack + frame.depth] = t0
						t0 = BLK_MATCH_ARM
						mem64[stack + frame.p_kind] = t0
						t1 = mem64[stack + frame.after_lbl]
						mem64[stack + frame.p_al] = t1
						goto .fs_push_blk_emit
					end
				else
					// Ordinary `else` (if / if_arch / if_abi / if_gpu / if_const)
					t0 = mem64[stack + frame.depth]
					if t0 >s 0 then
						t0 -= 1
					end
					t1 = mem64[stack + frame.after_lbl]
					t0 += t1
					mem64[stack + frame.target_tabs] = t0
				end
				goto .fs_emit_line
			end

			// 7. Mid-block: `elseif`, `elseif_arch`, `elseif_abi`, `elseif_gpu`, `elseif_const`
			addr_stack @a2, frame.linfo
			a0 = mem64[a2 + LI_FIRST_PTR]
			a1 = mem64[a2 + LI_FIRST_LEN]
			addr.near @a2, tbl_mid_kw
			invoke tok_in_tbl
			if r0 ~= 0 then
				t0 = mem64[stack + frame.depth]
				if t0 >s 0 then
					t0 -= 1
				end
				t1 = mem64[stack + frame.after_lbl]
				t0 += t1
				mem64[stack + frame.target_tabs] = t0
				goto .fs_emit_line
			end

			// 8. Opener: `region` (flat-region: does NOT increment depth)
			addr_stack @a2, frame.linfo
			a0 = mem64[a2 + LI_FIRST_PTR]
			a1 = mem64[a2 + LI_FIRST_LEN]
			addr.near @a2, kw_region
			invoke tok_eq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.depth]
				mem64[stack + frame.target_tabs] = t0
				t0 = 0
				mem64[stack + frame.after_lbl] = t0
				mem64[stack + frame.p_al] = t0
				t0 = BLK_REGION
				mem64[stack + frame.p_kind] = t0
				goto .fs_push_blk_emit
			end

			// 9. Opener: `do`
			addr_stack @a2, frame.linfo
			a0 = mem64[a2 + LI_FIRST_PTR]
			a1 = mem64[a2 + LI_FIRST_LEN]
			addr.near @a2, kw_do
			invoke tok_eq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.depth]
				a1 = mem64[stack + frame.after_lbl]
				t0 += a1
				mem64[stack + frame.target_tabs] = t0
				t0 = mem64[stack + frame.depth]
				t0 += 1
				mem64[stack + frame.depth] = t0
				t0 = mem64[stack + frame.in_do]
				t0 += 1
				mem64[stack + frame.in_do] = t0
				t0 = BLK_DO
				mem64[stack + frame.p_kind] = t0
				mem64[stack + frame.p_al] = a1
				goto .fs_push_blk_emit
			end

			// 10. Opener: `match`
			addr_stack @a2, frame.linfo
			a0 = mem64[a2 + LI_FIRST_PTR]
			a1 = mem64[a2 + LI_FIRST_LEN]
			addr.near @a2, kw_match
			invoke tok_eq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.depth]
				a1 = mem64[stack + frame.after_lbl]
				t0 += a1
				mem64[stack + frame.target_tabs] = t0
				t0 = mem64[stack + frame.depth]
				t0 += 1
				mem64[stack + frame.depth] = t0
				t0 = BLK_MATCH
				mem64[stack + frame.p_kind] = t0
				mem64[stack + frame.p_al] = a1
				goto .fs_push_blk_emit
			end

			// 11. `callback` is a contract clause and has no matching `end`.
			addr_stack @a2, frame.linfo
			a0 = mem64[a2 + LI_FIRST_PTR]
			a1 = mem64[a2 + LI_FIRST_LEN]
			a2 = mem64[stack + frame.declarations]
			invoke tok_in_tbl
			if r0 ~= 0 then
				t0 = mem64[stack + frame.depth]
				mem64[stack + frame.target_tabs] = t0
				t1 = 0
				mem64[stack + frame.after_lbl] = t1
				mem64[stack + frame.p_al] = t1
				t0 = mem64[stack + frame.depth]
				t0 += 1
				mem64[stack + frame.depth] = t0
				t0 = BLK_DECL
				mem64[stack + frame.p_kind] = t0
				goto .fs_push_blk_emit
			end

			// 12. Opener: `shader` (top-level block)
			addr_stack @a2, frame.linfo
			a0 = mem64[a2 + LI_FIRST_PTR]
			a1 = mem64[a2 + LI_FIRST_LEN]
			addr.near @a2, kw_shader
			invoke tok_eq
			if r0 ~= 0 then
				t0 = mem64[stack + frame.depth]
				mem64[stack + frame.target_tabs] = t0
				t1 = 0
				mem64[stack + frame.after_lbl] = t1
				mem64[stack + frame.p_al] = t1
				t0 = mem64[stack + frame.depth]
				t0 += 1
				mem64[stack + frame.depth] = t0
				t0 = BLK_GENERIC
				mem64[stack + frame.p_kind] = t0
				goto .fs_push_blk_emit
			end

			// 13. Opener: `frame`, `repeat`, `if_arch`, `if_abi`, `if_gpu`, `if_const`
			addr_stack @a2, frame.linfo
			a0 = mem64[a2 + LI_FIRST_PTR]
			a1 = mem64[a2 + LI_FIRST_LEN]
			addr.near @a2, tbl_open_kw
			invoke tok_in_tbl
			if r0 ~= 0 then
				t0 = mem64[stack + frame.depth]
				a1 = mem64[stack + frame.after_lbl]
				t0 += a1
				mem64[stack + frame.target_tabs] = t0
				t0 = mem64[stack + frame.depth]
				t0 += 1
				mem64[stack + frame.depth] = t0
				t0 = BLK_GENERIC
				mem64[stack + frame.p_kind] = t0
				mem64[stack + frame.p_al] = a1
				goto .fs_push_blk_emit
			end

			// 14. Opener: `if ... then`
			addr_stack @a2, frame.linfo
			a0 = mem64[a2 + LI_FIRST_PTR]
			a1 = mem64[a2 + LI_FIRST_LEN]
			addr.near @a2, kw_if
			invoke tok_eq
			if r0 ~= 0 then
				addr_stack @a2, frame.linfo
				a0 = mem64[a2 + LI_LAST_PTR]
				a1 = mem64[a2 + LI_LAST_LEN]
				addr.near @a2, kw_then
				invoke tok_eq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.depth]
					a1 = mem64[stack + frame.after_lbl]
					t0 += a1
					mem64[stack + frame.target_tabs] = t0
					t0 = mem64[stack + frame.depth]
					t0 += 1
					mem64[stack + frame.depth] = t0
					t0 = BLK_GENERIC
					mem64[stack + frame.p_kind] = t0
					mem64[stack + frame.p_al] = a1
					goto .fs_push_blk_emit
				end
			end

			// 15. Opener: `while ... do`
			addr_stack @a2, frame.linfo
			a0 = mem64[a2 + LI_FIRST_PTR]
			a1 = mem64[a2 + LI_FIRST_LEN]
			addr.near @a2, kw_while
			invoke tok_eq
			if r0 ~= 0 then
				addr_stack @a2, frame.linfo
				a0 = mem64[a2 + LI_LAST_PTR]
				a1 = mem64[a2 + LI_LAST_LEN]
				addr.near @a2, kw_do
				invoke tok_eq
				if r0 ~= 0 then
					t0 = mem64[stack + frame.depth]
					a1 = mem64[stack + frame.after_lbl]
					t0 += a1
					mem64[stack + frame.target_tabs] = t0
					t0 = mem64[stack + frame.depth]
					t0 += 1
					mem64[stack + frame.depth] = t0
					t0 = BLK_GENERIC
					mem64[stack + frame.p_kind] = t0
					mem64[stack + frame.p_al] = a1
					goto .fs_push_blk_emit
				end
			end

			// 16. Ordinary statement / directive
			// Inside BLK_REGION before any label: non-`align` data/code indents +1 tab
			t0 = 0
			t1 = mem64[stack + frame.blk_top]
			if t1 >s 0 then
				t1 -= 1
				a0 = mem64[stack + frame.blk_buf]
				a1 = t1
				a1 <<= 1
				t0 = mem8[a0 + a1]
			end
			if t0 == BLK_REGION then
				t1 = mem64[stack + frame.after_lbl]
				if t1 == 0 then
					addr_stack @a2, frame.linfo
					a0 = mem64[a2 + LI_FIRST_PTR]
					a1 = mem64[a2 + LI_FIRST_LEN]
					addr.near @a2, kw_align
					invoke tok_eq
					if r0 ~= 0 then
						t0 = mem64[stack + frame.depth]
					else
						t0 = mem64[stack + frame.depth]
						t0 += 1
					end
					mem64[stack + frame.target_tabs] = t0
					goto .fs_emit_line
				end
			end

			t0 = mem64[stack + frame.depth]
			t1 = mem64[stack + frame.after_lbl]
			t0 += t1
			mem64[stack + frame.target_tabs] = t0
			goto .fs_emit_line

			.fs_push_blk_emit:
			a0 = mem64[stack + frame.blk_buf]
			a1 = mem64[stack + frame.blk_top]
			a1 <<= 1
			a2 = mem64[stack + frame.blk_cap]
			a3 = 2
			invoke fmt_grow_buf
			mem64[stack + frame.blk_buf] = r0
			mem64[stack + frame.blk_cap] = r1
			t1 = mem64[stack + frame.blk_top]
			a1 = t1
			a1 <<= 1
			t0 = mem64[stack + frame.p_kind]
			mem8[r0 + a1] = t0
			a1 += 1
			t0 = mem64[stack + frame.p_al]
			mem8[r0 + a1] = t0
			t1 += 1
			mem64[stack + frame.blk_top] = t1

			.fs_emit_line:
			// Check if original leading whitespace exactly matches target_tabs '\t' bytes
			a0 = mem64[stack + frame.raw_s]
			a1 = mem64[stack + frame.trim_s]
			t0 = a1
			t0 -= a0
			t1 = mem64[stack + frame.target_tabs]
			a2 = 1
			if t0 ~= t1 then
				a2 = 0
			else
				while a0 <u a1 do
					t0 = mem8[src + a0]
					if t0 ~= 9 then
						a2 = 0
						break
					end
					a0 += 1
				end
			end
			if a2 == 0 then
				t0 = mem64[res + FR_INDENT_FIX]
				t0 += 1
				mem64[res + FR_INDENT_FIX] = t0
				t0 = mem64[res + FR_FIRST_IND]
				if t0 == 0 then
					t0 = mem64[stack + frame.line_no]
					mem64[res + FR_FIRST_IND] = t0
				end
			end

			// Emit target_tabs '\t' + trimmed line + '\n'
			a3 = mem64[stack + frame.trim_e]
			t0 = mem64[stack + frame.trim_s]
			a3 -= t0
			t0 = mem64[stack + frame.target_tabs]
			a3 += t0
			a3 += 2
			a0 = out_buf
			a1 = mem64[stack + frame.out_pos]
			a2 = mem64[stack + frame.out_cap]
			invoke fmt_grow_buf
			out_buf = r0
			mem64[stack + frame.out_cap] = r1
			mem64[res + FR_OUT_BUF] = out_buf
			a2 = mem64[stack + frame.out_pos]
			t1 = mem64[stack + frame.target_tabs]
			t0 = 9
			while t1 ~= 0 do
				mem8[out_buf + a2] = t0
				a2 += 1
				t1 -= 1
			end
			a0 = mem64[stack + frame.trim_s]
			a1 = mem64[stack + frame.trim_e]
			while a0 <u a1 do
				t0 = mem8[src + a0]
				mem8[out_buf + a2] = t0
				a0 += 1
				a2 += 1
			end
			t0 = 10
			mem8[out_buf + a2] = t0
			a2 += 1
			mem64[stack + frame.out_pos] = a2

			t0 = mem64[stack + frame.next_bc]
			mem64[stack + frame.in_bc] = t0
			goto .fs_line_loop

			.fs_done:
			a0 = out_buf
			a1 = mem64[stack + frame.out_pos]
			a2 = mem64[stack + frame.out_cap]
			a3 = 1
			invoke fmt_grow_buf
			out_buf = r0
			mem64[stack + frame.out_cap] = r1
			mem64[res + FR_OUT_BUF] = out_buf
			a2 = mem64[stack + frame.out_pos]
			t0 = 0
			mem8[out_buf + a2] = t0
			mem64[res + FR_OUT_LEN] = a2
		end
		ret
	end

// ============================================================================
// Top-Level Entry: check_and_format(arg0=AdviseCtx*, arg1=run_fmt)
// Composes FixEdit application -> optional format_source -> actuate_file ONCE.
// ============================================================================

align 4
check_and_format:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ctx @ abi.s0, flg @ abi.s1, midx @ abi.s2, mlen @ abi.s3, file @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(run_fmt: u64, do_act: u64, src: u64, slen: u64, cur_buf: u64, cur_len: u64, sbp: u64, fres: u8[48], fd: u8[64]), align 16
			ctx = a0
			mem64[stack + frame.run_fmt] = a1
			flg = mem64[state + sapphire.ST_ADV_FLAGS]

			// Determine if we are actuating (--fix or --diff)
			movi @t1, sapphire.ADVF_FIX | sapphire.ADVF_DIFF
			t0 = flg
			t0 &= t1
			mem64[stack + frame.do_act] = t0

			// Nothing to do if neither actuating nor formatting
			if t0 == 0 then
				t1 = mem64[stack + frame.run_fmt]
				if t1 == 0 then
					goto .caf_ret
				end
			end

			mlen = mem64[state + sapphire.ST_MOD_LEN]
			midx = 0
			while midx <s mlen do
				a0 = midx
				a1 = flg
				invoke advise_fix.should_touch_mod
				if r0 ~= 0 then
					a0 = midx
					invoke core.mod_ptr
					file = mem64[r0 + sapphire.MOD_PATH]
					t0 = mem64[r0 + sapphire.MOD_SRC]
					mem64[stack + frame.src] = t0
					if file ~= 0 then
						if t0 ~= 0 then
							a0 = t0
							invoke sys.strlen
							mem64[stack + frame.slen] = r0

							t0 = mem64[stack + frame.do_act]
							if t0 ~= 0 then
								// Actuate mode (--fix or --diff):
								// 1. Apply collected FixEdits (if any)
								t0 = mem64[stack + frame.src]
								mem64[stack + frame.cur_buf] = t0
								t0 = mem64[stack + frame.slen]
								mem64[stack + frame.cur_len] = t0

								a3 = mem64[ctx + advise.AC_EDIT_LEN]
								if a3 >s 0 then
									t0 = flg
									t0 &= sapphire.ADVF_UNSAFE
									if t0 ~= 0 then
										a5 = 2
									else
										a5 = 1
									end
									a0 = mem64[stack + frame.src]
									a1 = mem64[stack + frame.slen]
									a2 = mem64[ctx + advise.AC_EDITS]
									a4 = file
									invoke advise_fix.apply_edits_to_buf
									mem64[stack + frame.cur_buf] = r0
									mem64[stack + frame.cur_len] = r1
								end

								// 2. Format resulting buffer if formatting is enabled
								t0 = mem64[stack + frame.run_fmt]
								if t0 ~= 0 then
									a0 = mem64[stack + frame.cur_buf]
									a1 = mem64[stack + frame.cur_len]
									addr_stack @a2, frame.fres
									invoke format_source
									addr_stack @t1, frame.fres
									t0 = mem64[t1 + FR_OUT_BUF]
									mem64[stack + frame.cur_buf] = t0
									t0 = mem64[t1 + FR_OUT_LEN]
									mem64[stack + frame.cur_len] = t0
								end

								// 3. Actuate ONCE per file
								a0 = file
								a1 = mem64[stack + frame.src]
								a2 = mem64[stack + frame.slen]
								a3 = mem64[stack + frame.cur_buf]
								a4 = mem64[stack + frame.cur_len]
								a5 = flg
								invoke advise_fix.actuate_file
							else
								// Suggest / check mode: run format_source and report findings
								a0 = mem64[stack + frame.src]
								a1 = mem64[stack + frame.slen]
								addr_stack @a2, frame.fres
								invoke format_source

								addr_stack @t1, frame.fres
								t0 = mem64[t1 + FR_INDENT_FIX]
								// Accept existing sources only if the entire file matches the
								// previous formatter. Writes always use canonical indentation.
								if t0 ~= 0 then
									a0 = mem64[stack + frame.src]
									a1 = mem64[stack + frame.slen]
									addr_stack @a2, frame.fd
									addr.near @a3, tbl_legacy_decl_kw
									invoke _format_declarations
									addr_stack @t1, frame.fd
									t0 = mem64[t1 + FR_INDENT_FIX]
								end
								if t0 ~= 0 then
									addr.near @a0, r_indent_style
									invoke advise.is_rule_hidden
									if r0 == 0 then
										a0 = file
										addr_stack @t1, frame.fres
										a1 = mem64[t1 + FR_FIRST_IND]
										addr.near @a2, r_indent_style
										invoke advise.is_suppressed_at
										if r0 == 0 then
											invoke advise.sb_begin
											mem64[stack + frame.sbp] = r0
											addr.near @a0, msg_ind_pre
											invoke advise.sb_cstr
											addr_stack @t1, frame.fres
											a0 = mem64[t1 + FR_INDENT_FIX]
											invoke advise.sb_u64
											addr.near @a0, msg_ind_mid
											invoke advise.sb_cstr
											a0 = file
											invoke advise.sb_cstr
											addr.near @a0, msg_ind_suf
											invoke advise.sb_cstr
											a0 = mem64[stack + frame.sbp]
											invoke advise.sb_end

											addr_stack @a1, frame.fd
											addr.near @t0, r_indent_style
											mem64[a1 + advise.FD_RULE] = t0
											mem64[a1 + advise.FD_FILE] = file
											addr_stack @t1, frame.fres
											t0 = mem64[t1 + FR_FIRST_IND]
											mem64[a1 + advise.FD_LINE] = t0
											mem64[a1 + advise.FD_MSG] = r0
											addr.near @t0, ex_ind_act
											mem64[a1 + advise.FD_ACT] = t0
											addr.near @t0, ex_ind_can
											mem64[a1 + advise.FD_CAN] = t0
											addr.near @t0, ex_fmt_evs
											mem64[a1 + advise.FD_EVS] = t0
											addr.near @t0, ex_fmt_cs
											mem64[a1 + advise.FD_CS] = t0
											a0 = ctx
											invoke advise.push_finding_rec
										end
									end
								end

								addr_stack @t1, frame.fres
								t0 = mem64[t1 + FR_WS_FIX]
								if t0 ~= 0 then
									addr.near @a0, r_trailing_ws
									invoke advise.is_rule_hidden
									if r0 == 0 then
										a0 = file
										addr_stack @t1, frame.fres
										a1 = mem64[t1 + FR_FIRST_WS]
										addr.near @a2, r_trailing_ws
										invoke advise.is_suppressed_at
										if r0 == 0 then
											invoke advise.sb_begin
											mem64[stack + frame.sbp] = r0
											addr.near @a0, msg_ws_pre
											invoke advise.sb_cstr
											addr_stack @t1, frame.fres
											a0 = mem64[t1 + FR_WS_FIX]
											invoke advise.sb_u64
											addr.near @a0, msg_ws_mid
											invoke advise.sb_cstr
											a0 = file
											invoke advise.sb_cstr
											addr.near @a0, msg_ws_suf
											invoke advise.sb_cstr
											a0 = mem64[stack + frame.sbp]
											invoke advise.sb_end

											addr_stack @a1, frame.fd
											addr.near @t0, r_trailing_ws
											mem64[a1 + advise.FD_RULE] = t0
											mem64[a1 + advise.FD_FILE] = file
											addr_stack @t1, frame.fres
											t0 = mem64[t1 + FR_FIRST_WS]
											mem64[a1 + advise.FD_LINE] = t0
											mem64[a1 + advise.FD_MSG] = r0
											addr.near @t0, ex_ws_act
											mem64[a1 + advise.FD_ACT] = t0
											addr.near @t0, ex_ws_can
											mem64[a1 + advise.FD_CAN] = t0
											addr.near @t0, ex_fmt_evs
											mem64[a1 + advise.FD_EVS] = t0
											addr.near @t0, ex_fmt_cs
											mem64[a1 + advise.FD_CS] = t0
											a0 = ctx
											invoke advise.push_finding_rec
										end
									end
								end
							end
						end
					end
				end
				midx += 1
			end
			.caf_ret:
		end
		ret
	end

// ============================================================================
// Keywords & Read-Only Strings
// ============================================================================

kw_end:          byte "end", 0
kw_callback:     byte "callback", 0
kw_until:        byte "until", 0
kw_when:         byte "when", 0
kw_then:         byte "then", 0
kw_else:         byte "else", 0
kw_goto:         byte "goto", 0
kw_region:       byte "region", 0
kw_do:           byte "do", 0
kw_match:        byte "match", 0
kw_shader:       byte "shader", 0
kw_if:           byte "if", 0
kw_while:        byte "while", 0
kw_align:        byte "align", 0
kw_elseif:       byte "elseif", 0
kw_elseif_arch:  byte "elseif_arch", 0
kw_elseif_abi:   byte "elseif_abi", 0
kw_elseif_gpu:   byte "elseif_gpu", 0
kw_elseif_const: byte "elseif_const", 0
kw_struct:       byte "struct", 0
kw_enum:         byte "enum", 0
kw_contract:     byte "contract", 0
kw_dll_import:   byte "dll_import", 0
kw_frame:        byte "frame", 0
kw_repeat:       byte "repeat", 0
kw_if_arch:      byte "if_arch", 0
kw_if_abi:       byte "if_abi", 0
kw_if_gpu:       byte "if_gpu", 0
kw_if_const:     byte "if_const", 0

align 8
tbl_mid_kw:
	qword kw_elseif - tbl_mid_kw, kw_elseif_arch - tbl_mid_kw, kw_elseif_abi - tbl_mid_kw, kw_elseif_gpu - tbl_mid_kw, kw_elseif_const - tbl_mid_kw, 0
tbl_decl_kw:
	qword kw_struct - tbl_decl_kw, kw_enum - tbl_decl_kw, kw_contract - tbl_decl_kw, kw_dll_import - tbl_decl_kw, 0
tbl_legacy_decl_kw:
	qword kw_struct - tbl_legacy_decl_kw, kw_enum - tbl_legacy_decl_kw, kw_contract - tbl_legacy_decl_kw, kw_callback - tbl_legacy_decl_kw, kw_dll_import - tbl_legacy_decl_kw, 0
tbl_open_kw:
	qword kw_frame - tbl_open_kw, kw_repeat - tbl_open_kw, kw_if_arch - tbl_open_kw, kw_if_abi - tbl_open_kw, kw_if_gpu - tbl_open_kw, kw_if_const - tbl_open_kw, 0

r_indent_style: byte "indent-style", 0
r_trailing_ws:  byte "trailing-whitespace", 0

msg_ind_pre: byte "Use single-tab indentation (", 0
msg_ind_mid: byte " lines need formatting; run `sapphire advise --fmt --fix ", 0
msg_ind_suf: byte "` to format).", 0

msg_ws_pre:  byte "Remove trailing whitespace or CRLF line endings (", 0
msg_ws_mid:  byte " lines; run `sapphire advise --fmt --fix ", 0
msg_ws_suf:  byte "` to clean).", 0

ex_ind_act:  byte "spaces or misaligned indentation", 0
ex_ind_can:  byte "canonical single-tab indentation", 0
ex_ws_act:   byte "trailing whitespace, CRLF, or excess blank lines", 0
ex_ws_can:   byte "clean LF lines with no trailing whitespace", 0
ex_fmt_evs:  byte "formatter style check", 0
ex_fmt_cs:   byte "readability (0 bytes)", 0

align 4
