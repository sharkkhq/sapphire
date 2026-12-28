// Spec-compliant lexer (//, /* */, ; error, strings, escapes, chars, 0x/0b/dec, identifiers, .local)

contract tok_ptr
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, flags
	stack_max 0
	stack_net 0
end
contract hex_val
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, flags
	stack_max 0
	stack_net 0
end
contract parse_escape
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract _lex_scan_str_swar
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 48
	stack_net 0
end
contract _lex_keyword_slot
	inputs    abi.arg0, abi.arg1
	outputs   abi.arg2
	clobbers  abi.arg3, abi.arg4, flags
	stack_max 0
	stack_net 0
end
contract _intern_ident
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end
contract _record_prove_annot
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end
contract _lex_core
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0, abi.ret1, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 1536
	stack_net 0
end
contract lex_source
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 1536
	stack_net 0
end
contract lex_source_mmap
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0, abi.ret1, abi.arg3
	clobbers  abi.volatile_gp, flags
	stack_max 1536
	stack_net 0
end

align 4
// tok_ptr(arg0=toks, arg1=idx) -> ret0=&toks[idx]
tok_ptr:
	do
		let toks @ abi.arg0, idx @ abi.arg1, off @ abi.arg2, res @ abi.ret0
		off = sapphire.TK_SIZE
		off *= idx
		off += toks
		res = off
		ret
	end

// hex_val(arg0=ch) -> ret0=0..15 or -1
hex_val:
	do
		let chr @ abi.arg0, tbl @ abi.arg1, res @ abi.ret0
		if chr:32 >=u 256 then
			res = -1
			ret
		end
		res:32 = chr:32
		addr.near @tbl, _lex_hexval
		res = mem8[tbl + res]
		res = sext8(res)
		ret
	end

// parse_escape(arg0=src, arg1=len, arg2=pos_ptr, arg3=file, arg4=line) -> ret0=byte, ret1=ok(1/0)
parse_escape:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.arg5, t1 @ abi.t0, t2 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let src @ abi.s0, slen @ abi.s1, pptr @ abi.s2, file @ abi.s3, line @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hi_nib: u64), align 16
			src = a0
			slen = a1
			pptr = a2
			file = a3
			line = a4

			t0 = mem64[pptr]
			if t0 >=s slen then
				a0 = file
				a1 = line
				addr.near @a2, .m_unterm
				invoke sys.diag_err
				r0 = 0
				r1 = 0
				goto .ret
			end
			t1 = mem8[src + t0]
			t0 += 1
			mem64[pptr] = t0

			if t1:32 == '\\' then
				goto .ok_self
			end
			if t1:32 == '"' then
				goto .ok_self
			end
			if t1:32 == '\'' then
				goto .ok_self
			end
			if t1:32 == 'n' then
				r0 = 10
				r1 = 1
				goto .ret
			end
			if t1:32 == 'r' then
				r0 = 13
				r1 = 1
				goto .ret
			end
			if t1:32 == 't' then
				r0 = 9
				r1 = 1
				goto .ret
			end
			if t1:32 == '0' then
				r0 = 0
				r1 = 1
				goto .ret
			end
			if t1:32 == 'x' then
				t2 = t0
				t2 += 2
				if t2 >s slen then
					goto .bad_hex
				end
				a0 = mem8[src + t0]
				invoke hex_val
				if r0 <s 0 then
					goto .bad_hex
				end
				mem64[stack + frame.hi_nib] = r0
				t0 = mem64[pptr]
				t1 = t0
				t1 += 1
				a0 = mem8[src + t1]
				invoke hex_val
				if r0 <s 0 then
					goto .bad_hex
				end
				t1 = mem64[stack + frame.hi_nib]
				t1 <<= 4
				t1 |= r0
				t0 = mem64[pptr]
				t0 += 2
				mem64[pptr] = t0
				r0 = t1
				r1 = 1
				goto .ret
			end

			a0 = file
			a1 = line
			addr.near @a2, .m_badesc
			invoke sys.diag_err
			r0 = 0
			r1 = 0
			goto .ret

			.ok_self:
			r0:32 = t1:32
			r1 = 1
			goto .ret
			.bad_hex:
			a0 = file
			a1 = line
			addr.near @a2, .m_badhex
			invoke sys.diag_err
			r0 = 0
			r1 = 0
			.ret:
		end
		ret
	end
.m_badesc: byte "unknown escape sequence", 0
.m_badhex: byte "invalid hex escape: expected two hex digits after \\x", 0
.m_unterm: byte "unterminated escape sequence", 0

align 4
// _lex_keyword_slot(arg0=src, arg1=len) -> arg2=1-based hot keyword slot, 0 otherwise.
// frame/invoke are frequent 5/6-byte keywords; shorter identifiers already hash cheaply.
// Reads are bounded by len.
_lex_keyword_slot:
	do
		let src @ abi.arg0, len @ abi.arg1, slot @ abi.arg2
		let value @ abi.arg3, cmp @ abi.arg4
		slot = 0
		if len == 5 then
			value = mem8[src]
			if value == 'f' then
				value:32 = mem32[src]
				movi @cmp, 0x6d617266
				if value:32 == cmp:32 then
					value = mem8[src + 4]
					if value == 'e' then
						slot = 1
					end
				end
			end
		elseif len == 6 then
			value = mem8[src]
			if value == 'i' then
				value:32 = mem32[src]
				movi @cmp, 0x6f766e69
				if value:32 == cmp:32 then
					value:32 = mem16[src + 4]
					movi @cmp, 0x656b
					if value:32 == cmp:32 then
						slot = 2
					end
				end
			end
		end
		ret
	end

// _intern_ident(arg0=src, arg1=len) -> ret0=interned NUL-terminated cstr in arena
// ST_INTERN_TBL points to 40B header: [0]=mask, [8]=count, [16]=slots_ptr (starts 4096 slots = 64 KiB, doubles at 50% load, 0 caps), [24..40)=hot keyword cache.
// Uses guard-page-safe word hashing (1-2 muls for len<=16, 8B/step for len>16) + zero-loop exact compare.
_intern_ident:
	do
		let src @ abi.arg0, len @ abi.arg1, h @ abi.arg2, probes @ abi.arg3
		let c @ abi.arg4, tbl @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0
		let s_ent @ abi.s0, s_len @ abi.s1, s_hdr @ abi.s2, s_old @ abi.s3, s_ocap @ abi.s4
		tbl = mem64[state + sapphire.ST_INTERN_TBL]
		if tbl == 0 then
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				s_ent = src
				s_len = len
				src = 40
				invoke sys.alloc
				s_hdr = res
				movi @src, 4096 * 16
				invoke sys.alloc
				movi @t0, 4095
				mem64[s_hdr] = t0
				t0 = 0
				mem64[s_hdr + 8] = t0
				mem64[s_hdr + 16] = res
				// Arena allocation may reuse memory; clear the keyword cache explicitly.
				t1 = 24
				while t1 <u 40 do
					mem64[s_hdr + t1] = t0
					t1 += 8
				end
				mem64[state + sapphire.ST_INTERN_TBL] = s_hdr
				tbl = s_hdr
				src = s_ent
				len = s_len
			end
		end
		h = len
		h -= 5
		if h >u 1 then
			goto .kw_done
		end
		c = mem8[src]
		if len == 5 then
			if c == 'f' then
				c:32 = mem32[src]
				movi @t0, 0x6d617266
				if c:32 == t0:32 then
					c = mem8[src + 4]
					if c == 'e' then
						t1 = mem64[tbl + 24]
						if t1 ~= 0 then
							res = t1
							ret
						end
					end
				end
			end
		else
			if c == 'i' then
				c:32 = mem32[src]
				movi @t0, 0x6f766e69
				if c:32 == t0:32 then
					c:32 = mem16[src + 4]
					movi @t0, 0x656b
					if c:32 == t0:32 then
						t1 = mem64[tbl + 32]
						if t1 ~= 0 then
							res = t1
							ret
						end
					end
				end
			end
		end
		.kw_done:
		// Cache misses still follow the normal intern table; cache entries are arena-owned pointers.
		// Fast guard-page-safe 64-bit word hash (0 byte-loop for len <= 16, 8B/iter for len > 16)
		movi @t0, 0x9e3779b97f4a7c15
		if len <=u 4 then
			// Identifiers are nonempty. First, middle and last cover 1..3 bytes.
			if len == 4 then
				h:32 = mem32[src]
			else
				h = mem8[src]
				c = len
				c >>= 1
				t1 = mem8[src + c]
				t1 <<= 8
				h |= t1
				c = len
				c -= 1
				t1 = mem8[src + c]
				t1 <<= 16
				h |= t1
			end
			// Each step permutes 32 bits: XOR, odd multiplication, XOR-fold.
			// Thus (hash, length) is an exact key even after table growth.
			h:32 ~= len:32
			h:32 *= t0:32
			t1 = h
			t1 >>= 16
			h:32 ~= t1:32
			goto .pack
		elseif len <u 8 then
			h:32 = mem32[src]
			c = len
			c -= 4
			t1:32 = mem32[src + c]
			t1 <<= 32
			h |= t1
		elseif len <=u 16 then
			h = mem64[src]
			h *= t0
			c = len
			c -= 8
			t1 = mem64[src + c]
			h ~= t1
		else
			h = len
			probes = 0
			c = len
			c -= 8
			while probes <u c do
				t1 = mem64[src + probes]
				h ~= t1
				h *= t0
				probes += 8
			end
			t1 = mem64[src + c]
			h ~= t1
		end
		h ~= len
		h *= t0
		h >>= 32
		.pack:
		// Pack (full_hash32 << 32) | len32 into probes for 1-cycle (hash, len) rejection
		probes = h
		probes <<= 32
		probes |= len
		t0 = mem64[tbl]                 // mask
		tbl = mem64[tbl + 16]           // slots_ptr
		h &= t0
		.probe:
		t0 = h
		t0 <<= 4
		t0 += tbl
		t1 = mem64[t0]
		if t1 == 0 then
			goto .insert
		end
		c = mem64[t0 + 8]
		if c == probes then
			// Zero-loop guard-page-safe compare for len <= 16 (98%+ of identifiers), 8B loop for len > 16
			if len <=u 4 then
				res := t1
				ret
			elseif len <u 8 then
				t0:32 = mem32[src]
				c:32 = mem32[t1]
				if t0:32 ~= c:32 then
					goto .next_slot
				end
				c = len
				c -= 4
				t0:32 = mem32[src + c]
				c:32 = mem32[t1 + c]
				if t0:32 ~= c:32 then
					goto .next_slot
				end
				res := t1
				ret
			elseif len <=u 16 then
				t0 = mem64[src]
				c = mem64[t1]
				if t0 ~= c then
					goto .next_slot
				end
				c = len
				c -= 8
				t0 = mem64[src + c]
				c = mem64[t1 + c]
				if t0 ~= c then
					goto .next_slot
				end
				res := t1
				ret
			end
			tbl = 0
			.ic_wlp:
			c = len
			c -= tbl
			if c >=u 8 then
				t0 = mem64[src + tbl]
				c = mem64[t1 + tbl]
				if t0 ~= c then
					tbl = mem64[state + sapphire.ST_INTERN_TBL]
					tbl = mem64[tbl + 16]
					goto .next_slot
				end
				tbl += 8
				goto .ic_wlp
			end
			c = len
			c -= 8
			t0 = mem64[src + c]
			c = mem64[t1 + c]
			if t0 ~= c then
				tbl = mem64[state + sapphire.ST_INTERN_TBL]
				tbl = mem64[tbl + 16]
				goto .next_slot
			end
			res := t1
			ret
		end
		.next_slot:
		h += 1
		t0 = mem64[state + sapphire.ST_INTERN_TBL]
		t0 = mem64[t0]
		h &= t0
		goto .probe
		.insert:
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(kw_slot: u64), align 16
			s_ent = t0
			s_len = probes
			h = 0
			if len == 5 then
				t0 = mem8[src]
				if t0 == 'f' then
					invoke _lex_keyword_slot
				end
			elseif len == 6 then
				t0 = mem8[src]
				if t0 == 'i' then
					invoke _lex_keyword_slot
				end
			end
			mem64[stack + frame.kw_slot] = h
			invoke sys.strndup
			mem64[s_ent] = res
			mem64[s_ent + 8] = s_len
			s_ent = res                 // preserve return cstr across optional grow
			s_hdr = mem64[state + sapphire.ST_INTERN_TBL]
			h = mem64[stack + frame.kw_slot]
			if h ~= 0 then
				h <<= 3
				h += 16
				mem64[s_hdr + h] = s_ent
			end
			t0 = mem64[s_hdr + 8]
			t0 += 1
			mem64[s_hdr + 8] = t0
			t1 = mem64[s_hdr]
			t0 <<= 1
			if t0 >=u t1 then
				// Grow geometrically (x2) using already-cached upper-32 hash in [slot+8]
				s_old = mem64[s_hdr + 16]
				s_ocap = t1
				s_ocap += 1
				s_len = s_ocap
				s_len <<= 1             // new_cap
				src = s_len
				src <<= 4
				invoke sys.alloc
				t1 = s_len
				t1 -= 1                 // new_mask
				mem64[s_hdr] = t1
				mem64[s_hdr + 16] = res
				c = 0
				while c <u s_ocap do
					t0 = c
					t0 <<= 4
					t0 += s_old
					h = mem64[t0]
					if h ~= 0 then
						probes = mem64[t0 + 8]
						tbl = probes
						tbl >>= 32
						tbl &= t1
						.re_p:
						len = tbl
						len <<= 4
						len += res
						t0 = mem64[len]
						if t0 ~= 0 then
							tbl += 1
							tbl &= t1
							goto .re_p
						end
						mem64[len] = h
						mem64[len + 8] = probes
					end
					c += 1
				end
			end
			res = s_ent
		end
		ret

	end

align 4
// lex_source(arg0=filename, arg1=src, arg2=src_len) -> ret0=toks_ptr, ret1=ntoks
lex_source:
	do
		let a3 @ abi.arg3
		a3 = 0
		tail_invoke _lex_core
	end

align 4
// lex_source_mmap(arg0=filename, arg1=src, arg2=src_len) -> ret0=toks_mmap, ret1=ntoks, arg3=mmap_cap
lex_source_mmap:
	do
		let a3 @ abi.arg3
		a3 = 1
		tail_invoke _lex_core
	end

align 4
// _lex_core(arg0=filename, arg1=src, arg2=src_len, arg3=mode(0=arena, 1=keep_mmap+intern)) -> ret0=toks, ret1=ntoks, arg3=mmap_cap
_lex_core:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let src @ abi.s0, slen @ abi.s1, pos @ abi.s2, cur_tok @ abi.s3, ntoks @ abi.s4
		assert_distinct r0, r1
		assert_distinct r0, a3
		assert_distinct r1, a3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sp_file: u64, sp_line: u64, sp_prev_end: u64, sp_prev_kind: u64, sp_esc_pos: u64, sp_t0: u64, sp_t1: u64, sp_toks: u64, sp_mmap_cap: u64, sp_mode: u64, sp_skip_only: u64, sp_lbl_st: u64, sp_at_bol: u64), align 16
			mem64[stack + frame.sp_file] = a0
			mem64[stack + frame.sp_mode] = a3
			src = a1
			slen = a2
			// Check if raw-byte --only do-block skipping is active (only in mode==1 under check/advise --only)
			t0 = 0
			mem64[stack + frame.sp_lbl_st] = t0
			t1 = 1
			mem64[stack + frame.sp_at_bol] = t1
			if a3 ~= 0 then
				t1 = mem64[state + sapphire.ST_OUT_BUF]
				if t1 ~= 0 then
					t1 = mem64[state + sapphire.ST_COLLECT_ADV]
					if t1 ~= 0 then
						t1 = mem64[state + sapphire.ST_ONLY_LEN]
						if t1 ~= 0 then
							t0 = 1
						end
					end
				end
			end
			mem64[stack + frame.sp_skip_only] = t0

			// mode==1: caller owns temporary mmap_anon buffer (zero arena copy, munmap after parse).
			// mode==0, slen<=64: tight direct arena allocation ((slen + 2) * TK_SIZE).
			// mode==0, slen>64: temporary mmap_anon scratch buffer, shrunk to exact ntoks * TK_SIZE at EOF.
			if a3 == 0 then
				if slen <=s 64 then
					a0 = slen
					a0 += 2
					a1 = sapphire.TK_SIZE
					a0 *= a1
					invoke sys.alloc
					mem64[stack + frame.sp_toks] = r0
					t0 = 0
					mem64[stack + frame.sp_mmap_cap] = t0
					goto .alloc_done
				end
			end
			a0 = slen
			a0 += 16
			a1 = sapphire.TK_SIZE
			a0 *= a1
			// Token storage is independent of the simultaneously live source.
			t0 = mem64[stack + frame.sp_mode]
			if t0 ~= 0 then
				t0 = mem64[state + sapphire.ST_LEX_SCRATCH1_CAP]
				if t0 >=u a0 then
					t1 = mem64[state + sapphire.ST_LEX_SCRATCH1]
					mem64[stack + frame.sp_mmap_cap] = t0
					mem64[stack + frame.sp_toks] = t1
					t0 = 0
					mem64[state + sapphire.ST_LEX_SCRATCH1] = t0
					mem64[state + sapphire.ST_LEX_SCRATCH1_CAP] = t0
					r0 = t1
					goto .alloc_done
				end
			end
			mem64[stack + frame.sp_mmap_cap] = a0
			invoke sys.mmap_anon
			mem64[stack + frame.sp_toks] = r0
			.alloc_done:
			cur_tok = r0
			ntoks = 0
			pos = 0
			t0 = 1
			mem64[stack + frame.sp_line] = t0
			t0 = 0
			mem64[stack + frame.sp_prev_end] = t0
			mem64[stack + frame.sp_prev_kind] = t0

			.loop:
			addr.near @t1, _lex_ctype
			while pos <s slen do
				a0 = mem8[src + pos]
				a1 = mem8[t1 + a0]
				if a1:32 <u 16 then
					goto .dispatch
				end
				pos += 1
			end
			goto .eof

			.dispatch:
			// Identifier (most frequent)
			a2:32 = a1:32
			a2:32 &= 1
			if a2:32 ~= 0 then
				goto .do_ident
			end

			// Newline
			if a0:32 == 10 then
				t0 = sapphire.TOK_NEWLINE
				mem64[cur_tok + sapphire.TK_KIND] = t0
				t1 = mem64[stack + frame.sp_line]
				mem64[cur_tok + sapphire.TK_LINE] = t1
				t0 = 0
				mem64[cur_tok + sapphire.TK_TEXT] = t0
				mem64[cur_tok + sapphire.TK_LO] = t0
				mem64[cur_tok + sapphire.TK_HI] = t0
				cur_tok += sapphire.TK_SIZE
				ntoks += 1
				mem64[stack + frame.sp_prev_kind] = t0
				t0 = 1
				mem64[stack + frame.sp_at_bol] = t0
				pos += 1
				t1 += 1
				mem64[stack + frame.sp_line] = t1
				goto .loop
			end

			// Comma (high-frequency single-char punctuation)
			if a0:32 == ',' then
				a0 = sapphire.TOK_COMMA
				pos += 1
				goto .emit_tok_simple
			end

			// Number
			a2:32 = a1:32
			a2:32 &= 4
			if a2:32 ~= 0 then
				goto .do_number
			end

			// Dot: standalone '.' if tightly after IDENT or next char isn't ident_start, else '.local'
			if a0:32 == '.' then
				goto .do_dot
			end

			// Comments: // or /*
			if a0:32 == '/' then
				a1 = pos
				a1 += 1
				if a1 >=s slen then
					goto .bad_char
				end
				a2 = mem8[src + a1]
				if a2:32 == '/' then
					goto .line_comment
				end
				if a2:32 == '*' then
					goto .block_comment
				end
				goto .bad_char
			end

			// String literal
			if a0:32 == '"' then
				goto .do_string
			end

			// Character literal
			if a0:32 == '\'' then
				goto .do_char
			end

			// Bare semicolon is a syntax error
			if a0:32 == ';' then
				a0 = mem64[stack + frame.sp_file]
				a1 = mem64[stack + frame.sp_line]
				addr.near @a2, .m_semi
				invoke sys.diag_err
				pos += 1
				goto .loop
			end

			// Multi-char operators: <<=, <<, <=, <, >>=, >>, >=, >, >>>=, ==, ~=, +=, -=, *=, &=, |=
			if a0:32 == '<' then
				a1 = pos
				a1 += 1
				if a1 >=s slen then
					a0 = sapphire.TOK_LT
					pos += 1
					goto .emit_tok_simple
				end
				a2 = mem8[src + a1]
				if a2:32 == '<' then
					a1 = pos
					a1 += 2
					if a1 <s slen then
						a2 = mem8[src + a1]
						if a2:32 == '=' then
							a0 = sapphire.TOK_SHLEQ
							pos += 3
							goto .emit_tok_simple
						end
					end
					a0 = sapphire.TOK_SHL
					pos += 2
					goto .emit_tok_simple
				end
				if a2:32 == '=' then
					a0 = sapphire.TOK_LE
					pos += 2
					goto .emit_tok_simple
				end
				a0 = sapphire.TOK_LT
				pos += 1
				goto .emit_tok_simple
			end

			if a0:32 == '>' then
				a1 = pos
				a1 += 1
				if a1 >=s slen then
					a0 = sapphire.TOK_GT
					pos += 1
					goto .emit_tok_simple
				end
				a2 = mem8[src + a1]
				if a2:32 == '>' then
					a1 = pos
					a1 += 2
					if a1 <s slen then
						a2 = mem8[src + a1]
						if a2:32 == 's' then
							goto .arithmetic_shift
						elseif a2:32 == '>' then
							// Both >>= with an explicit sign marker (>>s=) and >>>=.
							.arithmetic_shift:
							a1 = pos
							a1 += 3
							if a1 <s slen then
								a2 = mem8[src + a1]
								if a2:32 == '=' then
									a0 = sapphire.TOK_ASHREQ
									pos += 4
									goto .emit_tok_simple
								end
							end
						elseif a2:32 == '=' then
							a0 = sapphire.TOK_SHREQ
							pos += 3
							goto .emit_tok_simple
						end
					end
					a0 = sapphire.TOK_SHR
					pos += 2
					goto .emit_tok_simple
				end
				if a2:32 == '=' then
					a0 = sapphire.TOK_GE
					pos += 2
					goto .emit_tok_simple
				end
				a0 = sapphire.TOK_GT
				pos += 1
				goto .emit_tok_simple
			end

			if a0:32 == '=' then
				a1 = pos
				a1 += 1
				if a1 <s slen then
					a2 = mem8[src + a1]
					if a2:32 == '=' then
						a0 = sapphire.TOK_EQEQ
						pos += 2
						goto .emit_tok_simple
					end
				end
				goto .chk_punct
			end

			if a0:32 == '~' then
				a1 = pos
				a1 += 1
				if a1 <s slen then
					a2 = mem8[src + a1]
					if a2:32 == '=' then
						a0 = sapphire.TOK_NEQ
						pos += 2
						goto .emit_tok_simple
					end
				end
				goto .chk_punct
			end

			// Compound assignment: +=, -=, *=, &=, |=, ^=, :=
			a1 = pos
			a1 += 1
			if a1 <s slen then
				a2 = mem8[src + a1]
				if a2:32 == '=' then
					match a0
						when '+' then
							a0 = sapphire.TOK_PLUSEQ
							pos += 2
							goto .emit_tok_simple
						when '-' then
							a0 = sapphire.TOK_MINUSEQ
							pos += 2
							goto .emit_tok_simple
						when '*' then
							a0 = sapphire.TOK_STAREQ
							pos += 2
							goto .emit_tok_simple
						when '&' then
							a0 = sapphire.TOK_AMPEQ
							pos += 2
							goto .emit_tok_simple
						when '|' then
							a0 = sapphire.TOK_PIPEEQ
							pos += 2
							goto .emit_tok_simple
						when '^' then
							a0 = sapphire.TOK_CARETEQ
							pos += 2
							goto .emit_tok_simple
						when ':' then
							a0 = sapphire.TOK_COLONEQ
							pos += 2
							goto .emit_tok_simple
					end
				end
			end

			.chk_punct:
			match a0
				when '$' then
					a0 = sapphire.TOK_DOLLAR
				when ':' then
					a0 = sapphire.TOK_COLON
				when ',' then
					a0 = sapphire.TOK_COMMA
				when '[' then
					a0 = sapphire.TOK_LBRACKET
				when ']' then
					a0 = sapphire.TOK_RBRACKET
				when '(' then
					a0 = sapphire.TOK_LPAREN
				when ')' then
					a0 = sapphire.TOK_RPAREN
				when '+' then
					a0 = sapphire.TOK_PLUS
				when '-' then
					a0 = sapphire.TOK_MINUS
				when '*' then
					a0 = sapphire.TOK_STAR
				when '~' then
					a0 = sapphire.TOK_TILDE
				when '&' then
					a0 = sapphire.TOK_AMP
				when '^' then
					a0 = sapphire.TOK_CARET
				when '|' then
					a0 = sapphire.TOK_PIPE
				when '=' then
					a0 = sapphire.TOK_EQ
				when '#' then
					a0 = sapphire.TOK_HASH
				when '!' then
					a0 = sapphire.TOK_BANG
				when '@' then
					a0 = sapphire.TOK_AT
				when '{' then
					a0 = sapphire.TOK_LBRACE
				when '}' then
					a0 = sapphire.TOK_RBRACE
				else
					goto .bad_char
			end
			pos += 1
			goto .emit_tok_simple

			.bad_char:
			a0 = mem64[stack + frame.sp_file]
			a1 = mem64[stack + frame.sp_line]
			addr.near @a2, .m_badch
			invoke sys.diag_err
			pos += 1
			goto .loop

			// ---- Line Comment ----
			.line_comment:
			pos += 2
			t0 = pos                // comment start
			// 64-bit SWAR 8-byte parallel scan for '\n' (0x0a)
			a4 = slen
			a4 -= 8
			movi @a1, 0x0a0a0a0a0a0a0a0a
			movi @a2, 0x0101010101010101
			movi @a3, 0x8080808080808080
			while pos <=s a4 do
				a0 = mem64[src + pos]
				a0 ~= a1
				a5 = a0
				a5 -= a2
				a0 = ~a0
				a5 &= a0
				a5 &= a3
				if a5 ~= 0 then
					a0 = ctz64(a5)
					a0 >>= 3
					pos += a0
					goto .lc_eol
				end
				pos += 8
			end
			while pos <s slen do
				a0 = mem8[src + pos]
				if a0:32 == 10 then
					break
				end
				pos += 1
			end
			.lc_eol:
			a0 = mem64[state + sapphire.ST_COLLECT_ADV]
			if a0 == 0 then
				goto .loop
			end
			// Skip leading spaces/tabs/cr after //
			t1 = t0
			addr.near @a3, _lex_ctype
			while t1 <s pos do
				a1 = mem8[src + t1]
				a2 = mem8[a3 + a1]
				a2:32 &= 16
				if a2:32 == 0 then
					break
				end
				t1 += 1
			end
			if t1 >=s pos then
				goto .loop
			end
			// Capture any comment starting with "advise:<tag>" or "prove:<tag>"
			mem64[stack + frame.sp_t0] = t1
			a4 = pos
			a4 -= t1
			if a4 <s 7 then
				goto .loop
			end
			if a4 <s 8 then
				goto .try_prove_cmt
			end
			addr.near @a3, .s_adv_pfx
			a5 = 0
			while a5 <s 7 do
				a1 = mem8[src + t1]
				a2 = mem8[a3 + a5]
				if a1:32 ~= a2:32 then
					goto .try_prove_cmt
				end
				t1 += 1
				a5 += 1
			end
			a5 = 0
			while t1 <s pos do
				a1 = mem8[src + t1]
				if a1:32 == ' ' then
					break
				end
				if a1:32 == 9 then
					break
				end
				if a1:32 == 13 then
					break
				end
				t1 += 1
				a5 += 1
			end
			if a5 == 0 then
				goto .loop
			end
			a0 = src
			a0 += t0
			a1 = pos
			a1 -= t0
			invoke sys.strndup
			mem64[stack + frame.sp_t0] = r0
			a1 = mem64[state + sapphire.ST_ADV_IGNORES]
			if a1 == 0 then
				movi @a0, 4096 * sapphire.AI_IGN_SIZE
				invoke sys.alloc
				a1 = r0
				mem64[state + sapphire.ST_ADV_IGNORES] = a1
			end
			a2 = mem64[state + sapphire.ST_ADV_IGNORE_LEN]
			a3 = 4096
			if a2 >=s a3 then
				goto .loop
			end
			a4 = sapphire.AI_IGN_SIZE
			a4 *= a2
			a4 += a1
			t0 = mem64[stack + frame.sp_file]
			mem64[a4 + sapphire.AI_IGN_FILE] = t0
			t0 = mem64[stack + frame.sp_line]
			mem64[a4 + sapphire.AI_IGN_LINE] = t0
			t0 = mem64[stack + frame.sp_t0]
			mem64[a4 + sapphire.AI_IGN_TEXT] = t0
			a2 += 1
			mem64[state + sapphire.ST_ADV_IGNORE_LEN] = a2
			goto .loop

			.try_prove_cmt:
			t1 = mem64[stack + frame.sp_t0]
			addr.near @a3, .s_prv_pfx
			a5 = 0
			while a5 <s 6 do
				a1 = mem8[src + t1]
				a2 = mem8[a3 + a5]
				if a1:32 ~= a2:32 then
					goto .loop
				end
				t1 += 1
				a5 += 1
			end
			a0 = src
			a0 += t1
			a1 = pos
			a1 -= t1
			a2 = mem64[stack + frame.sp_file]
			a3 = mem64[stack + frame.sp_line]
			invoke _record_prove_annot
			goto .loop

			// ---- Block Comment ----
			.block_comment:
			t0 = mem64[stack + frame.sp_line]   // open_line
			mem64[stack + frame.sp_t0] = t0
			pos += 2
			// SWAR 8-byte scan for '*' or '\n' with exact line/column tracking
			.bc_loop:
			a5 = slen
			if a5 <u 8 then
				goto .bc_tail
			end
			a5 -= 8
			if pos >s a5 then
				goto .bc_tail
			end
			movi @a1, 0x2a2a2a2a2a2a2a2a
			movi @a2, 0x0101010101010101
			movi @a3, 0x8080808080808080
			movi @a4, 0x0a0a0a0a0a0a0a0a
			while pos <=s a5 do
				a0 = mem64[src + pos]
				a0 ~= a1
				t1 = a0
				t1 -= a2
				a0 = ~a0
				t1 &= a0
				t1 &= a3
				a0 = mem64[src + pos]
				a0 ~= a4
				t0 = a0
				t0 -= a2
				a0 = ~a0
				t0 &= a0
				t0 &= a3
				t1 |= t0
				if t1 ~= 0 then
					a0 = ctz64(t1)
					a0 >>= 3
					pos += a0
					goto .bc_body
				end
				pos += 8
			end
			.bc_tail:
			while pos <s slen do
				a1 = pos
				a1 += 1
				if a1 >=s slen then
					a0 = mem64[stack + frame.sp_file]
					a1 = mem64[stack + frame.sp_t0]
					addr.near @a2, .m_unterm_bc
					invoke sys.diag_err
					goto .eof
				end
				a2 = mem8[src + pos]
				a3 = mem8[src + a1]
				if a2:32 == '*' then
					if a3:32 == '/' then
						pos += 2
						goto .loop
					end
				end
				if a2:32 == 10 then
					t1 = mem64[stack + frame.sp_line]
					t1 += 1
					mem64[stack + frame.sp_line] = t1
				end
				pos += 1
			end
			a0 = mem64[stack + frame.sp_file]
			a1 = mem64[stack + frame.sp_t0]
			addr.near @a2, .m_unterm_bc
			invoke sys.diag_err
			goto .eof
			.bc_body:
			a1 = pos
			a1 += 1
			if a1 >=s slen then
				a0 = mem64[stack + frame.sp_file]
				a1 = mem64[stack + frame.sp_t0]
				addr.near @a2, .m_unterm_bc
				invoke sys.diag_err
				goto .eof
			end
			a2 = mem8[src + pos]
			a3 = mem8[src + a1]
			if a2:32 == '*' then
				if a3:32 == '/' then
					pos += 2
					goto .loop
				end
			end
			if a2:32 == 10 then
				t1 = mem64[stack + frame.sp_line]
				t1 += 1
				mem64[stack + frame.sp_line] = t1
			end
			pos += 1
			goto .bc_loop

			// ---- String Literal ----
			.do_string:
			pos += 1
			// Pre-scan to closing quote to compute exact length (eliminates fixed ST_TMP_BUF cap)
			t0 = pos                // scan_p
			t1 = 0                  // has_esc
			mem64[stack + frame.sp_t1] = t1
			.str_scan:
			a4 = slen
			a4 -= t0
			if a4 <s 32 then
				goto .str_scalar_loop
			end
			mem64[stack + frame.sp_t0] = t0
			a0 = src
			a1 = t0
			a2 = slen
			invoke _lex_scan_str_swar
			t0 = r0
			.str_scalar_loop:
			if t0 >=s slen then
				goto .str_scan_done
			end
			a0 = mem8[src + t0]
			if a0:32 == '"' then
				goto .str_scan_done
			end
			if a0:32 == 10 then
				goto .str_scan_done
			end
			if a0:32 == 13 then
				goto .str_scan_done
			end
			if a0:32 == '\\' then
				t1 = 1
				mem64[stack + frame.sp_t1] = t1
				t0 += 1
				if t0 <s slen then
					a0 = mem8[src + t0]
					if a0:32 ~= 10 then
						if a0:32 ~= 13 then
							t0 += 1
						end
					end
				end
				goto .str_scan
			end
			t0 += 1
			goto .str_scalar_loop
			.str_scan_done:
			t1 = mem64[stack + frame.sp_t1]
			if t1 == 0 then
				if t0 <s slen then
					a0 = mem8[src + t0]
					if a0:32 == '"' then
						// Fast zero-temp-buffer path for unescaped strings
						a1 = t0
						a1 -= pos
						a0 = src
						a0 += pos
						pos = t0
						pos += 1
						mem64[stack + frame.sp_t1] = a1
						invoke sys.strndup
						a1 = r0
						a2 = mem64[stack + frame.sp_t1]
						a3 = 0
						a0 = sapphire.TOK_STRING
						goto .emit_tok
					end
				end
			end
			// Escaped or unterminated string: allocate exact worst-case raw_len + 1 bytes
			a0 = t0
			a0 -= pos
			a0 += 1
			invoke sys.alloc
			t0 = r0                 // dst
			t1 = 0                  // slen
			.str_loop:
			if pos >=s slen then
				goto .str_unterm
			end
			a0 = mem8[src + pos]
			if a0:32 == '"' then
				pos += 1
				a4 = 0
				mem8[t0 + t1] = a4
				a1 = t0
				a2 = t1
				a3 = 0
				a0 = sapphire.TOK_STRING
				goto .emit_tok
			end
			if a0:32 == 10 then
				goto .str_unterm
			end
			if a0:32 == 13 then
				goto .str_unterm
			end
			if a0:32 == '\\' then
				pos += 1
				if pos <s slen then
					a1 = mem8[src + pos]
					if a1:32 == 'x' then
						a2 = pos
						a2 += 3
						if a2 <=s slen then
							addr.near @a3, _lex_hexval
							a2 = src
							a2 += pos
							a1 = mem8[a2 + 1]
							a4 = mem8[a3 + a1]
							a4 = sext8(a4)
							if a4 >=s 0 then
								a1 = mem8[a2 + 2]
								a5 = mem8[a3 + a1]
								a5 = sext8(a5)
								if a5 >=s 0 then
									a4 <<= 4
									a4 |= a5
									mem8[t0 + t1] = a4
									t1 += 1
									pos += 3
									goto .str_loop
								end
							end
						end
					elseif a1:32 == 'n' then
						a4 = 10
						mem8[t0 + t1] = a4
						t1 += 1
						pos += 1
						goto .str_loop
					elseif a1:32 == '0' then
						a4 = 0
						mem8[t0 + t1] = a4
						t1 += 1
						pos += 1
						goto .str_loop
					elseif a1:32 == 't' then
						a4 = 9
						mem8[t0 + t1] = a4
						t1 += 1
						pos += 1
						goto .str_loop
					elseif a1:32 == 'r' then
						a4 = 13
						mem8[t0 + t1] = a4
						t1 += 1
						pos += 1
						goto .str_loop
					elseif a1:32 == '\\' then
						mem8[t0 + t1] = a1
						t1 += 1
						pos += 1
						goto .str_loop
					elseif a1:32 == '"' then
						mem8[t0 + t1] = a1
						t1 += 1
						pos += 1
						goto .str_loop
					elseif a1:32 == '\'' then
						mem8[t0 + t1] = a1
						t1 += 1
						pos += 1
						goto .str_loop
					end
				end
				mem64[stack + frame.sp_t0] = t0
				mem64[stack + frame.sp_t1] = t1
				mem64[stack + frame.sp_esc_pos] = pos
				a0 = src
				a1 = slen
				addr_stack @a2, frame.sp_esc_pos
				a3 = mem64[stack + frame.sp_file]
				a4 = mem64[stack + frame.sp_line]
				invoke parse_escape
				pos = mem64[stack + frame.sp_esc_pos]
				t0 = mem64[stack + frame.sp_t0]
				t1 = mem64[stack + frame.sp_t1]
				if r1 ~= 0 then
					mem8[t0 + t1] = r0
					t1 += 1
				end
				goto .str_loop
			end
			mem8[t0 + t1] = a0
			t1 += 1
			pos += 1
			goto .str_loop
			.str_unterm:
			a0 = mem64[stack + frame.sp_file]
			a1 = mem64[stack + frame.sp_line]
			addr.near @a2, .m_unterm_str
			invoke sys.diag_err
			goto .loop

			// ---- Char Literal ----
			.do_char:
			pos += 1
			if pos >=s slen then
				goto .ch_unterm
			end
			a0 = mem8[src + pos]
			if a0:32 == 10 then
				goto .ch_unterm
			end
			if a0:32 == '\'' then
				pos += 1
				a0 = mem64[stack + frame.sp_file]
				a1 = mem64[stack + frame.sp_line]
				addr.near @a2, .m_empty_ch
				invoke sys.diag_err
				goto .loop
			end
			if a0:32 == '\\' then
				pos += 1
				mem64[stack + frame.sp_esc_pos] = pos
				a0 = src
				a1 = slen
				addr_stack @a2, frame.sp_esc_pos
				a3 = mem64[stack + frame.sp_file]
				a4 = mem64[stack + frame.sp_line]
				invoke parse_escape
				pos = mem64[stack + frame.sp_esc_pos]
				t0 = r0
				if r1 == 0 then
					goto .ch_skip
				end
			else
				t0 = a0
				pos += 1
			end
			if pos >=s slen then
				goto .ch_badlen
			end
			a0 = mem8[src + pos]
			if a0:32 ~= '\'' then
				goto .ch_badlen
			end
			pos += 1
			a0 = sapphire.TOK_INT
			a1 = 0
			a2 = t0
			a3 = 0
			goto .emit_tok
			.ch_badlen:
			a0 = mem64[stack + frame.sp_file]
			a1 = mem64[stack + frame.sp_line]
			addr.near @a2, .m_bad_ch
			invoke sys.diag_err
			.ch_skip:
			while pos <s slen do
				a0 = mem8[src + pos]
				if a0:32 == 10 then
					goto .loop
				end
				pos += 1
				if a0:32 == '\'' then
					goto .loop
				end
			end
			goto .loop
			.ch_unterm:
			a0 = mem64[stack + frame.sp_file]
			a1 = mem64[stack + frame.sp_line]
			addr.near @a2, .m_unterm_ch
			invoke sys.diag_err
			goto .loop

			// ---- Number Literal (128-bit), Float Literal, or Vector Suffix (v0.16b) ----
			.do_number:
			// 1. Check AArch64 vector arrangement suffix tightly after '.' (e.g. v0.16b, v1.4s)
			// Note: a0 = src[pos], t1 = &_lex_ctype
			t0 = mem64[stack + frame.sp_prev_kind]
			if t0 == 2 then
				a2 = mem64[stack + frame.sp_prev_end]
				if a2 == pos then
					t0 = pos
					t0 += 1
					while t0 <s slen do
						a2 = mem8[src + t0]
						a3 = mem8[t1 + a2]
						a3:32 &= 4
						if a3:32 == 0 then
							break
						end
						t0 += 1
					end
					if t0 <s slen then
						a2 = mem8[src + t0]
						a3 = mem8[t1 + a2]
						a3:32 &= 1
						if a3:32 ~= 0 then
							// Lex entire arrangement suffix (e.g. "16b") as TOK_IDENT
							a4 = pos
							pos = t0
							pos += 1
							while pos <s slen do
								a2 = mem8[src + pos]
								a3 = mem8[t1 + a2]
								a3:32 &= 2
								if a3:32 == 0 then
									break
								end
								pos += 1
							end
							a0 = src
							a0 += a4
							a1 = pos
							a1 -= a4
							invoke sys.strndup
							a1 = r0
							a0 = sapphire.TOK_IDENT
							a2 = 0
							a3 = 0
							goto .emit_tok_ident
						end
					end
				end
			end

			// 2. Check 0x (hex int or hex float) and 0b (binary int)
			if a0:32 == '0' then
				a1 = pos
				a1 += 1
				if a1 <s slen then
					a2 = mem8[src + a1]
					a2:32 |= 32
					if a2:32 == 'x' then
						goto .num_hex
					end
					if a2:32 == 'b' then
						goto .num_bin
					end
				end
			end

			.num_dec:
			a4 = 0                  // lo
			a5 = 0                  // hi
			a3 = 10
			t1 = pos                // k
			while t1 <s slen do
				a0 = mem8[src + t1]
				if a0:32 == '_' then
					a2 = t1
					a2 += 1
					if a2 >=s slen then
						break
					end
					a1 = mem8[src + a2]
					a1:32 -= '0'
					if a1:32 >=u 10 then
						break
					end
					t1 = a2
					a0 = mem8[src + t1]
				end
				a1:32 = a0:32
				a1:32 -= '0'
				if a1:32 >=u 10 then
					break
				end
				// (a4, a5) = (a4, a5) * 10 + a1
				if_arch aarch64
					umulh @a2, @a4, @a3
					mul @a4, @a4, @a3
					madd @a5, @a5, @a3, @a2
					adds @a4, @a4, @a1
					adc @a5, @a5, xzr
				elseif_arch x86
					imul @a5, @a3
					mov rax, @a4
					mul @a3
					add rax, @a1
					adc rdx, 0
					mov @a4, rax
					add @a5, rdx
				end
				t1 += 1
			end
			if t1 <s slen then
				if a0:32 == '.' then
					a1 = t1
					a1 += 1
					if a1 <s slen then
						a2 = mem8[src + a1]
						if a2:32 == '_' then
							// Reject `1._0` cleanly as invalid numeric literal
							addr.near @a3, _lex_ctype
							pos = a1
							while pos <s slen do
								a0 = mem8[src + pos]
								a1 = mem8[a3 + a0]
								a1:32 &= 2
								if a1:32 == 0 then
									break
								end
								pos += 1
							end
							goto .num_emit_bad
						end
						a2:32 -= '0'
						if a2:32 <u 10 then
							a4 = t1
							goto .dec_float_dot
						end
					end
					pos = t1
					goto .num_emit_ok
				end
				a1:32 = a0:32
				a1:32 |= 32
				if a1:32 == 'e' then
					t0 = t1
					t0 += 1         // ek
					if t0 <s slen then
						a2 = mem8[src + t0]
						if a2:32 == '+' then
							t0 += 1
						elseif a2:32 == '-' then
							t0 += 1
						end
						if t0 <s slen then
							a2 = mem8[src + t0]
							a2:32 -= '0'
							if a2:32 <u 10 then
								a4 = t0
								goto .dec_float_exp
							end
						end
					end
				end
				addr.near @a3, _lex_ctype
				a1 = mem8[a3 + a0]
				a1:32 &= 2
				if a1:32 ~= 0 then
					pos = t1
					pos += 1
					while pos <s slen do
						a0 = mem8[src + pos]
						a1 = mem8[a3 + a0]
						a1:32 &= 2
						if a1:32 == 0 then
							break
						end
						pos += 1
					end
					goto .num_emit_bad
				end
			end
			pos = t1
			goto .num_emit_ok

			.dec_float_dot:
			a4 += 1
			while a4 <s slen do
				a0 = mem8[src + a4]
				if a0:32 == '_' then
					a2 = a4
					a2 += 1
					if a2 >=s slen then
						break
					end
					a1 = mem8[src + a2]
					a1:32 -= '0'
					if a1:32 >=u 10 then
						break
					end
					a4 = a2
					a0 = mem8[src + a4]
				end
				a0:32 -= '0'
				if a0:32 >=u 10 then
					break
				end
				a4 += 1
			end
			if a4 <s slen then
				a0 = mem8[src + a4]
				a0:32 |= 32
				if a0:32 == 'e' then
					t0 = a4
					t0 += 1
					if t0 <s slen then
						a0 = mem8[src + t0]
						if a0:32 == '+' then
							t0 += 1
						elseif a0:32 == '-' then
							t0 += 1
						end
						if t0 <s slen then
							a0 = mem8[src + t0]
							a0:32 -= '0'
							if a0:32 <u 10 then
								a4 = t0
								goto .dec_float_exp
							end
						end
					end
				end
			end
			goto .dec_float_parse

			.dec_float_exp:
			while a4 <s slen do
				a0 = mem8[src + a4]
				if a0:32 == '_' then
					a2 = a4
					a2 += 1
					if a2 >=s slen then
						break
					end
					a1 = mem8[src + a2]
					a1:32 -= '0'
					if a1:32 >=u 10 then
						break
					end
					a4 = a2
					a0 = mem8[src + a4]
				end
				a0:32 -= '0'
				if a0:32 >=u 10 then
					break
				end
				a4 += 1
			end

			.dec_float_parse:
			// Reject trailing ident chars (e.g. `1.5_`, `1.5__2`, `1e_5`, `1.5abc`)
			if a4 <s slen then
				addr.near @a3, _lex_ctype
				a0 = mem8[src + a4]
				a1 = mem8[a3 + a0]
				a1:32 &= 2
				if a1:32 ~= 0 then
					pos = a4
					while pos <s slen do
						a0 = mem8[src + pos]
						a1 = mem8[a3 + a0]
						a1:32 &= 2
						if a1:32 == 0 then
							break
						end
						pos += 1
					end
					goto .hf_bad
				end
			end
			// Copy src[pos..a4) stripping '_' into allocated NUL-terminated buffer
			mem64[stack + frame.sp_t0] = a4
			a0 = a4
			a0 -= pos
			a0 += 1
			invoke sys.alloc
			a3 = r0
			a2 = mem64[stack + frame.sp_t0]
			a1 = pos
			t0 = 0
			while a1 <s a2 do
				a0 = mem8[src + a1]
				if a0:32 ~= '_' then
					mem8[a3 + t0] = a0
					t0 += 1
				end
				a1 += 1
			end
			a0 = 0
			mem8[a3 + t0] = a0
			pos = a2
			mem64[stack + frame.sp_t0] = a3
			a0 = a3
			a1 = 0                  // f64
			invoke ieee.parse_float_bits
			if r1 == 0 then
				goto .hf_bad
			end
			a2 = r0                 // TK_LO = f64_bits
			a1 = mem64[stack + frame.sp_t0]
			a0 = sapphire.TOK_FLOAT
			a3 = 0
			goto .emit_tok

			.num_hex:
			a4 = 0                  // lo
			a5 = 0                  // hi
			t1 = pos
			t1 += 2                 // k = pos + 2
			addr.near @a3, _lex_hexval
			while t1 <s slen do
				a0 = mem8[src + t1]
				if a0:32 == '_' then
					a2 = pos
					a2 += 2
					if t1 == a2 then
						break       // reject 0x_FF (no preceding hex digit)
					end
					a2 = t1
					a2 += 1
					if a2 >=s slen then
						break
					end
					a1 = mem8[src + a2]
					a1 = mem8[a3 + a1]
					if a1:32 >=u 16 then
						break
					end
					t1 = a2
					a0 = mem8[src + t1]
				end
				a1 = mem8[a3 + a0]
				if a1:32 >=u 16 then
					break
				end
				a2 = a4
				a2 >>= 60
				a5 <<= 4
				a5 |= a2
				a4 <<= 4
				a4 |= a1
				t1 += 1
			end
			if t1 <s slen then
				if a0:32 == '.' then
					a1 = t1
					a1 += 1
					a2 = 1
					if a1 <s slen then
						a3 = mem8[src + a1]
						if a3:32 == '.' then
							a2 = 0
						end
					end
					if a2 ~= 0 then
						a4 = t1
						goto .hex_float_dot
					end
				end
				a1:32 = a0:32
				a1:32 |= 32
				if a1:32 == 'p' then
					a4 = t1
					goto .hex_float_p
				end
				addr.near @a3, _lex_ctype
				a1 = mem8[a3 + a0]
				a1:32 &= 2
				if a1:32 ~= 0 then
					pos = t1
					pos += 1
					while pos <s slen do
						a0 = mem8[src + pos]
						a1 = mem8[a3 + a0]
						a1:32 &= 2
						if a1:32 == 0 then
							break
						end
						pos += 1
					end
					goto .num_emit_bad
				end
			end
			a1 = pos
			a1 += 2
			pos = t1
			if t1 == a1 then
				goto .num_emit_bad
			end
			goto .num_emit_ok

			.hex_float_dot:
			a4 += 1
			t1 = a4                 // start of fractional hex digits
			addr.near @a3, _lex_hexval
			while a4 <s slen do
				a0 = mem8[src + a4]
				if a0:32 == '_' then
					if a4 == t1 then
						break       // reject 0x1._0p0
					end
					a2 = a4
					a2 += 1
					if a2 >=s slen then
						break
					end
					a1 = mem8[src + a2]
					a1 = mem8[a3 + a1]
					if a1:32 >=u 16 then
						break
					end
					a4 = a2
					a0 = mem8[src + a4]
				end
				a1 = mem8[a3 + a0]
				if a1:32 >=u 16 then
					break
				end
				a4 += 1
			end
			t0 = 0                  // has_p
			if a4 <s slen then
				a0 = mem8[src + a4]
				a0:32 |= 32
				if a0:32 == 'p' then
					goto .hex_float_p
				end
			end
			goto .hex_float_finish

			.hex_float_p:
			t0 = 1                  // has_p
			a4 += 1
			if a4 <s slen then
				a0 = mem8[src + a4]
				if a0:32 == '+' then
					a4 += 1
				elseif a0:32 == '-' then
					a4 += 1
				end
				t1 = a4             // start of exponent decimal digits
				while a4 <s slen do
					a0 = mem8[src + a4]
					if a0:32 == '_' then
						if a4 == t1 then
							break   // reject 0x1p_2 / 0x1p+_2
						end
						a2 = a4
						a2 += 1
						if a2 >=s slen then
							break
						end
						a1 = mem8[src + a2]
						a1:32 -= '0'
						if a1:32 >=u 10 then
							break
						end
						a4 = a2
						a0 = mem8[src + a4]
					end
					a0:32 -= '0'
					if a0:32 >=u 10 then
						break
					end
					a4 += 1
				end
			end

			.hex_float_finish:
			if a4 <s slen then
				addr.near @a3, _lex_ctype
				a0 = mem8[src + a4]
				a1 = mem8[a3 + a0]
				a1:32 &= 2
				if a1:32 ~= 0 then
					pos = a4
					while pos <s slen do
						a0 = mem8[src + pos]
						a1 = mem8[a3 + a0]
						a1:32 &= 2
						if a1:32 == 0 then
							break
						end
						pos += 1
					end
					goto .hf_bad
				end
			end
			mem64[stack + frame.sp_t0] = a4
			mem64[stack + frame.sp_t1] = t0
			a0 = a4
			a0 -= pos
			a0 += 1
			invoke sys.alloc
			a3 = r0
			a2 = mem64[stack + frame.sp_t0]
			a1 = pos
			t0 = 0
			while a1 <s a2 do
				a0 = mem8[src + a1]
				if a0:32 ~= '_' then
					mem8[a3 + t0] = a0
					t0 += 1
				end
				a1 += 1
			end
			a0 = 0
			mem8[a3 + t0] = a0
			pos = a2
			t0 = mem64[stack + frame.sp_t1]
			if t0 == 0 then
				goto .hf_bad
			end
			mem64[stack + frame.sp_t0] = a3
			a0 = a3
			a1 = 0                  // f64
			invoke ieee.parse_float_bits
			if r1 == 0 then
				goto .hf_bad
			end
			a2 = r0                 // TK_LO = f64_bits
			a1 = mem64[stack + frame.sp_t0]
			a0 = sapphire.TOK_FLOAT
			a3 = 0
			goto .emit_tok

			.num_bin:
			a4 = 0                  // lo
			a5 = 0                  // hi
			t0 = 0                  // bad flag
			pos += 2
			t1 = 0
			addr.near @a3, _lex_ctype
			while pos <s slen do
				a0 = mem8[src + pos]
				a1 = mem8[a3 + a0]
				a1:32 &= 2
				if a1:32 == 0 then
					break
				end
				if a0:32 == '_' then
					if t1 == 0 then
						t0 = 1      // reject 0b_10
					else
						a2 = pos
						a2 += 1
						if a2 >=s slen then
							t0 = 1  // reject 0b10_ at EOF
						else
							a1 = mem8[src + a2]
							a1:32 -= '0'
							if a1:32 >u 1 then
								t0 = 1  // reject 0b1__0, 0b1_2, 0b10_
							end
						end
					end
					pos += 1
					continue
				end
				a1:32 = a0:32
				a1:32 -= '0'
				if a1:32 <=u 1 then
					a2 = a4
					a2 >>= 63
					a5 <<= 1
					a5 |= a2
					a4 <<= 1
					a4 |= a1
				else
					t0 = 1
				end
				t1 += 1
				pos += 1
			end
			if t1 == 0 then
				goto .num_emit_bad
			end
			if t0 ~= 0 then
				goto .num_emit_bad
			end

			.num_emit_ok:
			a0 = sapphire.TOK_INT
			a1 = 0
			a2 = a4
			a3 = a5
			goto .emit_tok

			.num_emit_bad:
			a0 = mem64[stack + frame.sp_file]
			a1 = mem64[stack + frame.sp_line]
			addr.near @a2, .m_badnum
			invoke sys.diag_err
			goto .loop

			.hf_bad:
			a0 = mem64[stack + frame.sp_file]
			a1 = mem64[stack + frame.sp_line]
			addr.near @a2, .m_badnum
			invoke sys.diag_err
			t0 = 0
			mem64[stack + frame.sp_prev_kind] = t0
			goto .loop

			// ---- Identifier ----
			.do_ident:
			t0 = pos
			pos += 1
			// Fast unrolled 8-byte continuation probe; short identifiers stay branch-light scalar
			a3 = pos
			a3 += 8
			if a3 >s slen then
				goto .ident_scalar
			end
			a0 = mem8[src + pos]
			a1 = mem8[t1 + a0]
			a1:32 &= 2
			if a1:32 == 0 then
				goto .ident_done
			end
			pos += 1
			a0 = mem8[src + pos]
			a1 = mem8[t1 + a0]
			a1:32 &= 2
			if a1:32 == 0 then
				goto .ident_done
			end
			pos += 1
			a0 = mem8[src + pos]
			a1 = mem8[t1 + a0]
			a1:32 &= 2
			if a1:32 == 0 then
				goto .ident_done
			end
			pos += 1
			a0 = mem8[src + pos]
			a1 = mem8[t1 + a0]
			a1:32 &= 2
			if a1:32 == 0 then
				goto .ident_done
			end
			pos += 1
			a0 = mem8[src + pos]
			a1 = mem8[t1 + a0]
			a1:32 &= 2
			if a1:32 == 0 then
				goto .ident_done
			end
			pos += 1
			a0 = mem8[src + pos]
			a1 = mem8[t1 + a0]
			a1:32 &= 2
			if a1:32 == 0 then
				goto .ident_done
			end
			pos += 1
			a0 = mem8[src + pos]
			a1 = mem8[t1 + a0]
			a1:32 &= 2
			if a1:32 == 0 then
				goto .ident_done
			end
			pos += 1
			a0 = mem8[src + pos]
			a1 = mem8[t1 + a0]
			a1:32 &= 2
			if a1:32 == 0 then
				goto .ident_done
			end
			pos += 1
			.ident_scalar:
			while pos <s slen do
				a0 = mem8[src + pos]
				a1 = mem8[t1 + a0]
				a1:32 &= 2
				if a1:32 == 0 then
					break
				end
				pos += 1
			end
			.ident_done:
			// Fast raw-byte --only skip: track top-level labels & skip non-target `do ... end` blocks without lexing/interning!
			a2 = mem64[stack + frame.sp_skip_only]
			if a2 ~= 0 then
				a2 = mem64[stack + frame.sp_at_bol]
				if a2 ~= 0 then
					// 1. Line-start `<ident>:` (NOT `:32` width suffix or `:=`!) -> classify against --only
					if pos <s slen then
						a3:32 = mem8[src + pos]
						if a3:32 == ':' then
							a4 = 1
							a2 = pos
							a2 += 1
							if a2 <s slen then
								a3:32 = mem8[src + a2]
								if a3:32 ~= 10 then
									if a3:32 ~= 13 then
										if a3:32 ~= ' ' then
											if a3:32 ~= 9 then
												if a3:32 ~= '/' then
													a4 = 0
												end
											end
										end
									end
								end
							end
							if a4 ~= 0 then
								mem64[stack + frame.sp_t0] = t0
							a0 = src
							a0 += t0
							a1 = pos
							a1 -= t0            // id_len
							a2 = 0
							a3 = mem64[state + sapphire.ST_ONLY_LEN]
							a4 = 0              // matched
							while a2 <u a3 do
								a5 = mem64[state + sapphire.ST_ONLY_SYMS]
								a5 = mem64[a5 + a2 * 8]
								// Strip optional `mod.` prefix in pattern
								t1 = a5
								.lex_od:
								t0:32 = mem8[t1]
								if t0:32 == 0 then
									goto .lex_oc
								end
								if t0:32 == '.' then
									a5 = t1
									a5 += 1
									goto .lex_oc
								end
								t1 += 1
								goto .lex_od
								.lex_oc:
								t1 = 0
								while t1 <u a1 do
									t0:32 = mem8[a5 + t1]
									if t0:32 == 0 then
										break
									end
									a4:32 = mem8[a0 + t1]
									if t0:32 ~= a4:32 then
										break
									end
									t1 += 1
								end
								a4 = 0
								if t1 == a1 then
									t0:32 = mem8[a5 + t1]
									if t0:32 == 0 then
										a4 = 1
										break
									end
								end
								a2 += 1
							end
							t0 = mem64[stack + frame.sp_t0]
							if a4 ~= 0 then
								a2 = 2          // target label!
								mem64[stack + frame.sp_lbl_st] = a2
							else
								a2 = mem64[stack + frame.sp_lbl_st]
								if a2 ~= 2 then
									a2 = 1      // non-target label
									mem64[stack + frame.sp_lbl_st] = a2
								end
							end
							goto .ident_normal
							end
						end
					end
					// 2. Line-start `do` -> if sp_lbl_st == 1 (non-target), skip raw `do ... end` bytes!
					a1 = pos
					a1 -= t0
					if a1 == 2 then
						a0 = src
						a0 += t0
						a2:32 = mem8[a0]
						if a2:32 == 'd' then
							a2:32 = mem8[a0 + 1]
							if a2:32 == 'o' then
								a2 = mem64[stack + frame.sp_lbl_st]
								if a2 == 2 then
									a2 = 0
									mem64[stack + frame.sp_lbl_st] = a2
									goto .ident_normal
								end
								if a2 == 1 then
									// Verify `do` is standalone (followed by ws, newline, '/', or EOF)
									a3 = 1
									if pos <s slen then
										a0:32 = mem8[src + pos]
										if a0:32 ~= 10 then
											if a0:32 ~= 13 then
												if a0:32 ~= ' ' then
													if a0:32 ~= 9 then
														if a0:32 ~= '/' then
															a3 = 0
														end
													end
												end
											end
										end
									end
									if a3 ~= 0 then
										// Raw-byte balanced `do ... end` skip with exact line counting + SWAR '\n' scan!
										mem64[stack + frame.sp_t0] = pos
										a2 = mem64[stack + frame.sp_line]
										mem64[stack + frame.sp_t1] = a2
										a4 = 1          // depth = 1
										// Advance to end of `do` line
										.sk_eol:
										while pos <s slen do
											a0:32 = mem8[src + pos]
											if a0:32 == 10 then
												pos += 1
												a2 = mem64[stack + frame.sp_line]
												a2 += 1
												mem64[stack + frame.sp_line] = a2
												goto .sk_bol
											end
											pos += 1
										end
										// Unterminated do block -> restore pos/line and fall back to normal lexing
										pos = mem64[stack + frame.sp_t0]
										a2 = mem64[stack + frame.sp_t1]
										mem64[stack + frame.sp_line] = a2
										goto .ident_normal

										.sk_bol:
										if pos >=s slen then
											pos = mem64[stack + frame.sp_t0]
											a2 = mem64[stack + frame.sp_t1]
											mem64[stack + frame.sp_line] = a2
											goto .ident_normal
										end
										// Skip leading spaces/tabs
										while pos <s slen do
											a0:32 = mem8[src + pos]
											if a0:32 == ' ' then
												pos += 1
											elseif a0:32 == 9 then
												pos += 1
											else
												break
											end
										end
										if pos >=s slen then
											pos = mem64[stack + frame.sp_t0]
											a2 = mem64[stack + frame.sp_t1]
											mem64[stack + frame.sp_line] = a2
											goto .ident_normal
										end
										// Measure first word length [pos .. a3)
										a0:32 = mem8[src + pos]
										if a0:32 == 10 then
											pos += 1
											a2 = mem64[stack + frame.sp_line]
											a2 += 1
											mem64[stack + frame.sp_line] = a2
											goto .sk_bol
										end
										// Fast first-char dispatch: e(nd), d(o), i(f/if_*), w(hile), f(rame), m(atch)
										if a0:32 == 'e' then
											a2 = pos
											a2 += 3
											if a2 <=s slen then
												a1 = src
												a1 += pos
												a3:32 = mem8[a1 + 1]
												if a3:32 == 'n' then
													a3:32 = mem8[a1 + 2]
													if a3:32 == 'd' then
														// Verify word boundary after `end`
														a5 = 1
														if a2 <s slen then
															a3:32 = mem8[src + a2]
															addr.near @t1, _lex_ctype
															a3:32 = mem8[t1 + a3]
															a3:32 &= 2
															if a3:32 ~= 0 then
																a5 = 0
															end
														end
														if a5 ~= 0 then
															a4 -= 1
															if a4 == 0 then
																pos = a2
																a2 = 0
																mem64[stack + frame.sp_lbl_st] = a2
																mem64[stack + frame.sp_at_bol] = a2
																goto .loop
															end
														end
													end
												end
											end
										elseif a0:32 == 'd' then
											a2 = pos
											a2 += 2
											if a2 <=s slen then
												a1 = src
												a1 += pos
												a3:32 = mem8[a1 + 1]
												if a3:32 == 'o' then
													a5 = 1
													if a2 <s slen then
														a3:32 = mem8[src + a2]
														addr.near @t1, _lex_ctype
														a3:32 = mem8[t1 + a3]
														a3:32 &= 2
														if a3:32 ~= 0 then
															a5 = 0
														end
													end
													if a5 ~= 0 then
														a4 += 1
													end
												end
											end
										elseif a0:32 == 'i' then
											a2 = pos
											a2 += 2
											if a2 <=s slen then
												a1 = src
												a1 += pos
												a3:32 = mem8[a1 + 1]
												if a3:32 == 'f' then
													a5 = 0
													if a2 == slen then
														a5 = 1
													else
														a3:32 = mem8[src + a2]
														if a3:32 == '_' then
															// Match only if_arch (7), if_abi (6), if_gpu (6), if_const (8)
															a3 = pos
															a3 += 6
															if a3 <=s slen then
																a0:32 = mem8[a1 + 3]
																if a0:32 == 'a' then
																	a0:32 = mem8[a1 + 4]
																	if a0:32 == 'b' then
																		a0:32 = mem8[a1 + 5]
																		if a0:32 == 'i' then
																			a5 = 1
																		end
																	elseif a0:32 == 'r' then
																		a3 += 1
																		if a3 <=s slen then
																			a0:32 = mem8[a1 + 5]
																			if a0:32 == 'c' then
																				a0:32 = mem8[a1 + 6]
																				if a0:32 == 'h' then
																					a5 = 1
																				end
																			end
																		end
																	end
																elseif a0:32 == 'g' then
																	a0:32 = mem8[a1 + 4]
																	if a0:32 == 'p' then
																		a0:32 = mem8[a1 + 5]
																		if a0:32 == 'u' then
																			a5 = 1
																		end
																	end
																elseif a0:32 == 'c' then
																	a3 += 2
																	if a3 <=s slen then
																		a0:32 = mem8[a1 + 4]
																		if a0:32 == 'o' then
																			a0:32 = mem8[a1 + 5]
																			if a0:32 == 'n' then
																				a0:32 = mem8[a1 + 6]
																				if a0:32 == 's' then
																					a0:32 = mem8[a1 + 7]
																					if a0:32 == 't' then
																						a5 = 1
																					end
																				end
																			end
																		end
																	end
																end
															end
															if a5 ~= 0 then
																if a3 <s slen then
																	a0:32 = mem8[src + a3]
																	addr.near @t1, _lex_ctype
																	a0:32 = mem8[t1 + a0]
																	a0:32 &= 2
																	if a0:32 ~= 0 then
																		a5 = 0
																	end
																end
															end
														else
															addr.near @t1, _lex_ctype
															a3:32 = mem8[t1 + a3]
															a3:32 &= 2
															if a3:32 == 0 then
																a5 = 1
															end
														end
													end
													if a5 ~= 0 then
														a4 += 1
													end
												end
											end
										elseif a0:32 == '/' then
											// If block comment `/*` appears, bail out cleanly to full lexer
											a2 = pos
											a2 += 1
											if a2 <s slen then
												a3:32 = mem8[src + a2]
												if a3:32 == '*' then
													pos = mem64[stack + frame.sp_t0]
													a2 = mem64[stack + frame.sp_t1]
													mem64[stack + frame.sp_line] = a2
													goto .ident_normal
												end
											end
										elseif a0:32 == 'w' then
											a2 = pos
											a2 += 5
											if a2 <=s slen then
												a1 = src
												a1 += pos
												a3:32 = mem8[a1 + 1]
												if a3:32 == 'h' then
													a3:32 = mem8[a1 + 2]
													if a3:32 == 'i' then
														a3:32 = mem8[a1 + 3]
														if a3:32 == 'l' then
															a3:32 = mem8[a1 + 4]
															if a3:32 == 'e' then
																a5 = 1
																if a2 <s slen then
																	a3:32 = mem8[src + a2]
																	addr.near @t1, _lex_ctype
																	a3:32 = mem8[t1 + a3]
																	a3:32 &= 2
																	if a3:32 ~= 0 then
																		a5 = 0
																	end
																end
																if a5 ~= 0 then
																	a4 += 1
																end
															end
														end
													end
												end
											end
										elseif a0:32 == 'f' then
											a2 = pos
											a2 += 5
											if a2 <=s slen then
												a1 = src
												a1 += pos
												a3:32 = mem8[a1 + 1]
												if a3:32 == 'r' then
													a3:32 = mem8[a1 + 2]
													if a3:32 == 'a' then
														a3:32 = mem8[a1 + 3]
														if a3:32 == 'm' then
															a3:32 = mem8[a1 + 4]
															if a3:32 == 'e' then
																a5 = 1
																if a2 <s slen then
																	a3:32 = mem8[src + a2]
																	addr.near @t1, _lex_ctype
																	a3:32 = mem8[t1 + a3]
																	a3:32 &= 2
																	if a3:32 ~= 0 then
																		a5 = 0
																	end
																end
																if a5 ~= 0 then
																	a4 += 1
																end
															end
														end
													end
												end
											end
										elseif a0:32 == 'm' then
											a2 = pos
											a2 += 5
											if a2 <=s slen then
												a1 = src
												a1 += pos
												a3:32 = mem8[a1 + 1]
												if a3:32 == 'a' then
													a3:32 = mem8[a1 + 2]
													if a3:32 == 't' then
														a3:32 = mem8[a1 + 3]
														if a3:32 == 'c' then
															a3:32 = mem8[a1 + 4]
															if a3:32 == 'h' then
																a5 = 1
																if a2 <s slen then
																	a3:32 = mem8[src + a2]
																	addr.near @t1, _lex_ctype
																	a3:32 = mem8[t1 + a3]
																	a3:32 &= 2
																	if a3:32 ~= 0 then
																		a5 = 0
																	end
																end
																if a5 ~= 0 then
																	a4 += 1
																end
															end
														end
													end
												end
											end
										end
										// SWAR 8-byte fast scan to next '\n'
										a5 = slen
										a5 -= 8
										movi @a1, 0x0a0a0a0a0a0a0a0a
										movi @a2, 0x0101010101010101
										movi @a3, 0x8080808080808080
										while pos <=s a5 do
											a0 = mem64[src + pos]
											a0 ~= a1
											t1 = a0
											t1 -= a2
											a0 = ~a0
											t1 &= a0
											t1 &= a3
											if t1 ~= 0 then
												a0 = ctz64(t1)
												a0 >>= 3
												pos += a0
												pos += 1
												a2 = mem64[stack + frame.sp_line]
												a2 += 1
												mem64[stack + frame.sp_line] = a2
												goto .sk_bol
											end
											pos += 8
										end
										goto .sk_eol
									end
								end
							end
						end
					end
				end
			end
			.ident_normal:
			a0 = src
			a0 += t0
			a1 = pos
			a1 -= t0
			t0 = mem64[stack + frame.sp_mode]
			if t0 ~= 0 then
				invoke _intern_ident
			else
				invoke sys.strndup
			end
			a1 = r0
			a0 = sapphire.TOK_IDENT
			a2 = 0
			a3 = 0
			goto .emit_tok_ident

			// ---- Dot / Dot-local ----
			.do_dot:
			t0 = mem64[stack + frame.sp_prev_kind]
			if t0 == 1 then
				a2 = mem64[stack + frame.sp_prev_end]
				if a2 == pos then
					goto .standalone_dot
				end
			end
			a1 = pos
			a1 += 1
			if a1 >=s slen then
				goto .standalone_dot
			end
			a0 = mem8[src + a1]
			a2 = mem8[t1 + a0]
			a2:32 &= 1
			if a2:32 == 0 then
				goto .standalone_dot
			end
			t0 = pos
			pos += 2
			while pos <s slen do
				a0 = mem8[src + pos]
				a1 = mem8[t1 + a0]
				a1:32 &= 2
				if a1:32 == 0 then
					break
				end
				pos += 1
			end
			a0 = src
			a0 += t0
			a1 = pos
			a1 -= t0
			t0 = mem64[stack + frame.sp_mode]
			if t0 ~= 0 then
				invoke _intern_ident
			else
				invoke sys.strndup
			end
			a1 = r0
			a0 = sapphire.TOK_DOT_IDENT
			a2 = 0
			a3 = 0
			goto .emit_tok

			.standalone_dot:
			t0 = sapphire.TOK_DOT
			mem64[cur_tok + sapphire.TK_KIND] = t0
			t0 = mem64[stack + frame.sp_line]
			mem64[cur_tok + sapphire.TK_LINE] = t0
			t0 = 0
			mem64[cur_tok + sapphire.TK_TEXT] = t0
			mem64[cur_tok + sapphire.TK_LO] = t0
			mem64[cur_tok + sapphire.TK_HI] = t0
			cur_tok += sapphire.TK_SIZE
			ntoks += 1
			pos += 1
			mem64[stack + frame.sp_prev_end] = pos
			t0 = 2
			mem64[stack + frame.sp_prev_kind] = t0
			t0 = 0
			mem64[stack + frame.sp_at_bol] = t0
			goto .loop

			// ---- Shared Token Emitters (tail-jump targets; zero call overhead) ----
			.emit_tok_simple:
			a1 = 0
			a2 = 0
			a3 = 0
			.emit_tok:
			mem64[cur_tok + sapphire.TK_KIND] = a0
			t0 = mem64[stack + frame.sp_line]
			mem64[cur_tok + sapphire.TK_LINE] = t0
			mem64[cur_tok + sapphire.TK_TEXT] = a1
			mem64[cur_tok + sapphire.TK_LO] = a2
			mem64[cur_tok + sapphire.TK_HI] = a3
			cur_tok += sapphire.TK_SIZE
			ntoks += 1
			t0 = 0
			mem64[stack + frame.sp_prev_kind] = t0
			mem64[stack + frame.sp_at_bol] = t0
			goto .loop

			.emit_tok_ident:
			mem64[cur_tok + sapphire.TK_KIND] = a0
			t0 = mem64[stack + frame.sp_line]
			mem64[cur_tok + sapphire.TK_LINE] = t0
			mem64[cur_tok + sapphire.TK_TEXT] = a1
			mem64[cur_tok + sapphire.TK_LO] = a2
			mem64[cur_tok + sapphire.TK_HI] = a3
			cur_tok += sapphire.TK_SIZE
			ntoks += 1
			mem64[stack + frame.sp_prev_end] = pos
			t0 = 1
			mem64[stack + frame.sp_prev_kind] = t0
			t0 = 0
			mem64[stack + frame.sp_at_bol] = t0
			goto .loop

			.eof:
			t0 = sapphire.TOK_EOF
			mem64[cur_tok + sapphire.TK_KIND] = t0
			t0 = mem64[stack + frame.sp_line]
			mem64[cur_tok + sapphire.TK_LINE] = t0
			t0 = 0
			mem64[cur_tok + sapphire.TK_TEXT] = t0
			mem64[cur_tok + sapphire.TK_LO] = t0
			mem64[cur_tok + sapphire.TK_HI] = t0
			cur_tok += sapphire.TK_SIZE
			ntoks += 1
			t0 = mem64[stack + frame.sp_mode]
			if t0 ~= 0 then
				r0 = mem64[stack + frame.sp_toks]
				r1 = ntoks
				a3 = mem64[stack + frame.sp_mmap_cap]
			else
				t1 = mem64[stack + frame.sp_mmap_cap]
				if t1 ~= 0 then
					a0 = ntoks
					a1 = sapphire.TK_SIZE
					a0 *= a1
					mem64[stack + frame.sp_t0] = a0
					invoke sys.alloc
					mem64[stack + frame.sp_t1] = r0
					a1 = mem64[stack + frame.sp_toks]
					a2 = r0
					a3 = mem64[stack + frame.sp_t0]
					while a3 ~= 0 do
						t0 = mem64[a1]
						mem64[a2] = t0
						a1 += 8
						a2 += 8
						a3 -= 8
					end
					a0 = mem64[stack + frame.sp_toks]
					a1 = mem64[stack + frame.sp_mmap_cap]
					invoke sys.munmap_anon
					r0 = mem64[stack + frame.sp_t1]
					r1 = ntoks
					a3 = 0
				else
					r0 = mem64[stack + frame.sp_toks]
					r1 = ntoks
					a3 = 0
				end
			end
		end
		ret
	end
.s_adv_pfx:    byte "advise:", 0
.s_prv_pfx:    byte "prove:", 0
.m_unterm_bc:  byte "unterminated block comment", 0
.m_semi:       byte "unexpected ';' (use '//' or '/* ... */' for comments)", 0
.m_badch:      byte "unexpected character", 0
.m_unterm_str: byte "unterminated string literal", 0
.m_unterm_ch:  byte "unterminated character literal", 0
.m_empty_ch:   byte "empty character literal", 0
.m_bad_ch:     byte "character literal must denote exactly one byte", 0
.m_badnum:     byte "invalid numeric literal", 0

align 4
// _record_prove_annot(arg0=ptr, arg1=len, arg2=file, arg3=line)
// Parses `<ws><invariant|assert|assume|decreases><ws><expr>` and appends to ST_PROVE_ANNOTS.
_record_prove_annot:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ptr @ abi.s0, len @ abi.s1, file @ abi.s2, line @ abi.s3, kind @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(txt: u64), align 16
			ptr = a0
			len = a1
			file = a2
			line = a3

			// Tail-State guard for compact difftest stubs
			t0 = mem64[state + sapphire.ST_OUT_BUF]
			if t0 == 0 then
				goto .rpa_ret
			end

			// Skip leading horizontal whitespace
			while len >s 0 do
				t0:32 = mem8[ptr]
				if t0:32 ~= ' ' then
					if t0:32 ~= 9 then
						break
					end
				end
				ptr += 1
				len -= 1
			end
			// Trim trailing whitespace/CR
			while len >s 0 do
				t1 = len
				t1 -= 1
				t0:32 = mem8[ptr + t1]
				if t0:32 ~= ' ' then
					if t0:32 ~= 9 then
						if t0:32 ~= 13 then
							break
						end
					end
				end
				len -= 1
			end
			if len == 0 then
				goto .rpa_ret
			end

			// Match keyword prefix followed by whitespace
			kind = 0
			a2 = 0
			if len >=s 10 then
				a0 = ptr
				addr.near @a1, .rpa_inv
				a2 = 9
				t1 = 0
				while t1 <u a2 do
					t0:32 = mem8[a0 + t1]
					a3:32 = mem8[a1 + t1]
					if t0:32 ~= a3:32 then
						break
					end
					t1 += 1
				end
				if t1 == a2 then
					t0:32 = mem8[ptr + 9]
					if t0:32 == ' ' then
						kind = sapphire.PA_INVARIANT
					elseif t0:32 == 9 then
						kind = sapphire.PA_INVARIANT
					end
				end
			end
			if kind == 0 then
				if len >=s 10 then
					a0 = ptr
					addr.near @a1, .rpa_dec
					a2 = 9
					t1 = 0
					while t1 <u a2 do
						t0:32 = mem8[a0 + t1]
						a3:32 = mem8[a1 + t1]
						if t0:32 ~= a3:32 then
							break
						end
						t1 += 1
					end
					if t1 == a2 then
						t0:32 = mem8[ptr + 9]
						if t0:32 == ' ' then
							kind = sapphire.PA_DECREASES
						elseif t0:32 == 9 then
							kind = sapphire.PA_DECREASES
						end
					end
				end
			end
			if kind == 0 then
				if len >=s 7 then
					a0 = ptr
					addr.near @a1, .rpa_ast
					a2 = 6
					t1 = 0
					while t1 <u a2 do
						t0:32 = mem8[a0 + t1]
						a3:32 = mem8[a1 + t1]
						if t0:32 ~= a3:32 then
							break
						end
						t1 += 1
					end
					if t1 == a2 then
						t0:32 = mem8[ptr + 6]
						if t0:32 == ' ' then
							kind = sapphire.PA_ASSERT
						elseif t0:32 == 9 then
							kind = sapphire.PA_ASSERT
						end
					end
				end
			end
			if kind == 0 then
				if len >=s 7 then
					a0 = ptr
					addr.near @a1, .rpa_asm
					a2 = 6
					t1 = 0
					while t1 <u a2 do
						t0:32 = mem8[a0 + t1]
						a3:32 = mem8[a1 + t1]
						if t0:32 ~= a3:32 then
							break
						end
						t1 += 1
					end
					if t1 == a2 then
						t0:32 = mem8[ptr + 6]
						if t0:32 == ' ' then
							kind = sapphire.PA_ASSUME
						elseif t0:32 == 9 then
							kind = sapphire.PA_ASSUME
						end
					end
				end
			end
			if kind == 0 then
				if len >=s 11 then
					a0 = ptr
					addr.near @a1, .rpa_smem
					a2 = 10
					t1 = 0
					while t1 <u a2 do
						t0:32 = mem8[a0 + t1]
						a3:32 = mem8[a1 + t1]
						if t0:32 ~= a3:32 then
							break
						end
						t1 += 1
					end
					if t1 == a2 then
						t0:32 = mem8[ptr + 10]
						if t0:32 == ' ' then
							kind = sapphire.PA_SECRET_MEM
						elseif t0:32 == 9 then
							kind = sapphire.PA_SECRET_MEM
						end
					end
				end
			end
			if kind == 0 then
				if len >=s 7 then
					a0 = ptr
					addr.near @a1, .rpa_sec
					a2 = 6
					t1 = 0
					while t1 <u a2 do
						t0:32 = mem8[a0 + t1]
						a3:32 = mem8[a1 + t1]
						if t0:32 ~= a3:32 then
							break
						end
						t1 += 1
					end
					if t1 == a2 then
						t0:32 = mem8[ptr + 6]
						if t0:32 == ' ' then
							kind = sapphire.PA_SECRET
						elseif t0:32 == 9 then
							kind = sapphire.PA_SECRET
						end
					end
				end
			end
			if kind == 0 then
				goto .rpa_ret
			end

			ptr += a2
			len -= a2
			while len >s 0 do
				t0:32 = mem8[ptr]
				if t0:32 ~= ' ' then
					if t0:32 ~= 9 then
						break
					end
				end
				ptr += 1
				len -= 1
			end
			if len == 0 then
				goto .rpa_ret
			end

			a0 = ptr
			a1 = len
			invoke sys.strndup
			mem64[stack + frame.txt] = r0

			// Grow ST_PROVE_ANNOTS dynamically (no cap)
			a1 = mem64[state + sapphire.ST_PROVE_ANNOTS]
			t0 = mem64[state + sapphire.ST_PROVE_ANNOT_LEN]
			a2 = mem64[state + sapphire.ST_PROVE_ANNOT_CAP]
			if a1 == 0 then
				a2 = 64
				mem64[state + sapphire.ST_PROVE_ANNOT_CAP] = a2
				a0 = sapphire.PAN_SIZE
				a0 *= a2
				invoke sys.alloc
				a1 = r0
				mem64[state + sapphire.ST_PROVE_ANNOTS] = a1
				t0 = mem64[state + sapphire.ST_PROVE_ANNOT_LEN]
			elseif t0 >=u a2 then
				a2 <<= 1
				mem64[state + sapphire.ST_PROVE_ANNOT_CAP] = a2
				a0 = sapphire.PAN_SIZE
				a0 *= a2
				invoke sys.alloc
				a1 = mem64[state + sapphire.ST_PROVE_ANNOTS]
				a2 = mem64[state + sapphire.ST_PROVE_ANNOT_LEN]
				a3 = sapphire.PAN_SIZE
				a2 *= a3
				a3 = r0
				while a2 ~= 0 do
					t0 = mem64[a1]
					mem64[a3] = t0
					a1 += 8
					a3 += 8
					a2 -= 8
				end
				a1 = r0
				mem64[state + sapphire.ST_PROVE_ANNOTS] = a1
				t0 = mem64[state + sapphire.ST_PROVE_ANNOT_LEN]
			end
			a0 = sapphire.PAN_SIZE
			a0 *= t0
			a0 += a1
			mem64[a0 + sapphire.PAN_FILE] = file
			mem64[a0 + sapphire.PAN_LINE] = line
			mem64[a0 + sapphire.PAN_KIND] = kind
			t1 = mem64[stack + frame.txt]
			mem64[a0 + sapphire.PAN_TEXT] = t1
			t0 += 1
			mem64[state + sapphire.ST_PROVE_ANNOT_LEN] = t0

			.rpa_ret:
		end
		ret
	end
.rpa_inv: byte "invariant", 0
.rpa_dec: byte "decreases", 0
.rpa_ast: byte "assert", 0
.rpa_asm: byte "assume", 0
.rpa_sec: byte "secret", 0
.rpa_smem: byte "secret_mem", 0


align 4
// _lex_scan_str_swar(src, start, slen) -> first byte offset >= start in {"\\", '"', control<0x20}
// Scans 8 bytes at a time with SWAR; stops at first special or when <8 bytes remain.
_lex_scan_str_swar:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let src @ abi.s0, cur @ abi.s1, endoff @ abi.s2, limit @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			src = a0
			cur = a1
			endoff = a2
			r0 = cur
			if endoff <u 8 then
				goto .done
			end
			limit = endoff
			limit -= 8
			movi @a1, 0x0101010101010101
			movi @a2, 0x8080808080808080
			movi @a3, 0x2020202020202020
			movi @a4, 0x2222222222222222
			movi @a5, 0x5c5c5c5c5c5c5c5c
			while cur <=u limit do
				// '"' match mask
				a0 = mem64[src + cur]
				a0 ~= a4
				t0 = a0
				t0 -= a1
				a0 = ~a0
				t0 &= a0
				t0 &= a2
				t1 = t0
				// '\\' match mask
				a0 = mem64[src + cur]
				a0 ~= a5
				t0 = a0
				t0 -= a1
				a0 = ~a0
				t0 &= a0
				t0 &= a2
				t1 |= t0
				// any control byte < 0x20 (covers LF/CR)
				a0 = mem64[src + cur]
				t0 = a0
				t0 -= a3
				a0 = ~a0
				t0 &= a0
				t0 &= a2
				t1 |= t0
				if t1 ~= 0 then
					a0 = ctz64(t1)
					a0 >>= 3
					cur += a0
					r0 = cur
					goto .done
				end
				cur += 8
			end
			r0 = cur
			.done:
		end
		ret
	end

align 16
// Character-class LUT (256 bytes):
//   bit 0 (0x01): ident_start  (A-Z, a-z, _)
//   bit 1 (0x02): ident_char   (A-Z, a-z, 0-9, _)
//   bit 2 (0x04): dec_digit    (0-9)
//   bit 3 (0x08): hex_digit    (0-9, A-F, a-f)
//   bit 4 (0x10): ws_horiz     (' ', '\t', '\r')
//   bit 5 (0x20): ws_other     ('\v', '\f')
_lex_ctype:
	byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x10,0x00,0x20,0x20,0x10,0x00,0x00 // 0x00..0x0f
	byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 // 0x10..0x1f
	byte 0x10,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 // 0x20..0x2f
	byte 0x0e,0x0e,0x0e,0x0e,0x0e,0x0e,0x0e,0x0e,0x0e,0x0e,0x00,0x00,0x00,0x00,0x00,0x00 // 0x30..0x3f ('0'..'9')
	byte 0x00,0x0b,0x0b,0x0b,0x0b,0x0b,0x0b,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03 // 0x40..0x4f ('A'..'O')
	byte 0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x00,0x00,0x00,0x00,0x03 // 0x50..0x5f ('P'..'Z', '_')
	byte 0x00,0x0b,0x0b,0x0b,0x0b,0x0b,0x0b,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03 // 0x60..0x6f ('a'..'o')
	byte 0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x00,0x00,0x00,0x00,0x00 // 0x70..0x7f ('p'..'z')
	byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 // 0x80..0x8f
	byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 // 0x90..0x9f
	byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 // 0xa0..0xaf
	byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 // 0xb0..0xbf
	byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 // 0xc0..0xcf
	byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 // 0xd0..0xdf
	byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 // 0xe0..0xef
	byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 // 0xf0..0xff

// Hex digit value LUT (256 bytes): 0..15 for hex digits, 0xff otherwise
_lex_hexval:
	byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0x00..0x0f
	byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0x10..0x1f
	byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0x20..0x2f
	byte 0x00,0x01,0x02,0x03,0x04,0x05,0x06,0x07,0x08,0x09,0xff,0xff,0xff,0xff,0xff,0xff // 0x30..0x3f ('0'..'9')
	byte 0xff,0x0a,0x0b,0x0c,0x0d,0x0e,0x0f,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0x40..0x4f ('A'..'F')
	byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0x50..0x5f
	byte 0xff,0x0a,0x0b,0x0c,0x0d,0x0e,0x0f,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0x60..0x6f ('a'..'f')
	byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0x70..0x7f
	byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0x80..0x8f
	byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0x90..0x9f
	byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0xa0..0xaf
	byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0xb0..0xbf
	byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0xc0..0xcf
	byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0xd0..0xdf
	byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0xe0..0xef
	byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0xf0..0xff
