// VEX logical lines and exact decimal tokens, independent of rasterization.
module_version 1, 0, 0

ERR_SYNTAX = 1
ERR_RANGE = 3

struct Cursor, layout=c
	src_ptr: u64
	src_len: u64
	pos: u64
	line: u32
	col: u32
end

struct LineScanner, layout=c
	line_ptr: u64           // +0  pointer to start of logical line
	cur_pos:  u64           // +8  current offset within line
	line_len: u64           // +16 byte length of logical line (excluding \r/\n)
	line_no:  u32           // +24 1-based line number
	_pad:     u32           // +28
end
assert LineScanner.SIZE == 32

struct TokenSpan, layout=c
	ptr: u64                // +0
	len: u32                // +8
	col: u32                // +12 1-based column
end
assert TokenSpan.SIZE == 16

// hydro: function lex_next_tok(line: *LineScanner, token: *TokenSpan): bool
contract lex_next_tok
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function lex_next_line(cursor: *Cursor, line: *LineScanner): bool
contract lex_next_line
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// Exact signed millionths and status. No Q16 rounding before integral checks.
// hydro: function decimal(data: *const u8, length: usize): (i64, u64)
contract decimal
	inputs abi.arg0, abi.arg1
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

region text, align=16
// lex_next_tok(ls: *LineScanner, out_tok: *TokenSpan) -> has_tok: u64
// Reads next space/tab-separated token from logical line; stops at `//` ONLY at token boundary!
lex_next_tok:
	do
		let ls @ abi.arg0, out @ abi.arg1
		let ptr @ abi.arg2, cur @ abi.arg3
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		ptr = mem64[ls + LineScanner.line_ptr]
		cur = mem64[ls + LineScanner.cur_pos]
		t1 = mem64[ls + LineScanner.line_len]

		// Skip spaces (0x20) and tabs (0x09)
		while cur <u t1 do
			t0 = mem8[ptr + cur]
			if t0 == 32 then
				cur += 1
			elseif t0 == 9 then
				cur += 1
			else
				goto .tok_start
			end
		end
		mem64[ls + LineScanner.cur_pos] = cur
		r0 = 0
		ret

		.tok_start:
		// Check `//` comment at token boundary
		t0 = mem8[ptr + cur]
		if t0 == 47 then                        // '/'
			t0 := cur
			t0 += 1
			if t0 <u t1 then
				t0 = mem8[ptr + t0]
				if t0 == 47 then
					mem64[ls + LineScanner.cur_pos] = t1
					r0 = 0
					ret
				end
			end
		end

		// Record token start & 1-based column
		t0 := ptr
		t0 += cur
		mem64[out + TokenSpan.ptr] = t0
		t0 := cur
		t0 += 1
		mem32[out + TokenSpan.col] = t0:32

		while cur <u t1 do
			t0 = mem8[ptr + cur]
			if t0 == 32 then
				goto .tok_end
			elseif t0 == 9 then
				goto .tok_end
			end
			cur += 1
		end
		.tok_end:
		mem64[ls + LineScanner.cur_pos] = cur
		t0 = mem32[out + TokenSpan.col]
		t0 -= 1
		cur -= t0
		mem32[out + TokenSpan.len] = cur:32
		r0 = 1
		ret
	end

// lex_next_line(ctx: *Cursor, ls: *LineScanner) -> has_line: u64
// Advances ctx.pos/ctx.line to next non-blank, non-comment-only logical line and initializes ls.
lex_next_line:
	do
		let ctx_in @ abi.arg0, ls_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(peek_tok: u8[16]), align 16
			let ctx @ abi.s0, ls @ abi.s1, src @ abi.s2, slen @ abi.s3
			ctx := ctx_in
			ls := ls_in
			src = mem64[ctx + Cursor.src_ptr]
			slen = mem64[ctx + Cursor.src_len]

			.next_ln:
			t0 = mem64[ctx + Cursor.pos]
			if t0 >=u slen then
				r0 = 0
				goto .done
			end

			// Find end of logical line (LF or CRLF or EOF)
			t1 := t0
			while t1 <u slen do
				a0 = mem8[src + t1]
				if a0 == 10 then
					goto .found_eol
				elseif a0 == 13 then
					goto .found_eol
				end
				t1 += 1
			end

			.found_eol:
			// Line slice is src[t0 .. t1); advance ctx.pos past \r\n or \n
			a0 := src
			a0 += t0
			mem64[ls + LineScanner.line_ptr] = a0
			a1 := t1
			a1 -= t0
			mem64[ls + LineScanner.line_len] = a1
			a0 = 0
			mem64[ls + LineScanner.cur_pos] = a0

			// Current 1-based line number (1 at start of source; increment for every subsequent line)
			if t0 == 0 then
				a0 = 1
			else
				a0:32 = mem32[ctx + Cursor.line]
				a0 += 1
			end
			mem32[ls + LineScanner.line_no] = a0:32
			mem32[ctx + Cursor.line] = a0:32

			// Advance ctx.pos past EOL
			if t1 <u slen then
				a1 = mem8[src + t1]
				if a1 == 13 then
					t1 += 1
					if t1 <u slen then
						a1 = mem8[src + t1]
						if a1 == 10 then
							t1 += 1
						end
					end
				else
					t1 += 1
				end
			end
			mem64[ctx + Cursor.pos] = t1

			// Peek first token; if line is blank or comment-only, loop!
			a0 := ls
			addr_stack @a1, frame.peek_tok
			invoke lex_next_tok
			if r0 == 0 then
				goto .next_ln
			end

			// Reset cur_pos to 0 and set ctx.col to this line's first token for error reporting
			t0 = 0
			mem64[ls + LineScanner.cur_pos] = t0
			t0:32 = mem32[stack + frame.peek_tok + TokenSpan.col]
			mem32[ctx + Cursor.col] = t0:32
			r0 = 1
			.done:
		end
		ret
	end

decimal:
	do
		let ptr_in @ abi.arg0, len_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s1, abi.s2, abi.s3, abi.s4, locals(neg: u64, int_v: u64, frac_v: u64), align 16
			let ptr @ abi.s1, len @ abi.s2, idx @ abi.s3, int_d @ abi.s4
			ptr := ptr_in
			len := len_in

			if len == 0 then
				goto .syntax_err
			end

			idx = 0
			t0 = 0
			mem64[stack + frame.neg] = t0
			mem64[stack + frame.int_v] = t0
			mem64[stack + frame.frac_v] = t0

			// Optional leading '-' (leading '+' is strictly rejected!)
			a1 = mem8[ptr]
			if a1 == 45 then                    // '-'
				t0 = 1
				mem64[stack + frame.neg] = t0
				idx = 1
				if idx >=u len then
					goto .syntax_err
				end
			end

			// Integer digits: 1..10 digits required
			int_d = 0
			t1 = 0                              // int_v accumulator
			while idx <u len do
				a1 = mem8[ptr + idx]
				if a1 == 46 then                // '.'
					goto .parse_frac
				end
				if a1 <u 48 then
					goto .syntax_err
				end
				if a1 >u 57 then
					goto .syntax_err
				end
				int_d += 1
				if int_d >u 10 then
					goto .syntax_err
				end
				a1 -= 48
				a0 = 10
				t1 *= a0
				t1 += a1
				idx += 1
			end
			if int_d == 0 then
				goto .syntax_err
			end
			mem64[stack + frame.int_v] = t1
			goto .convert

			.parse_frac:
			if int_d == 0 then
				goto .syntax_err                // reject ".5"
			end
			mem64[stack + frame.int_v] = t1
			idx += 1                            // skip '.'
			if idx >=u len then
				goto .syntax_err                // reject "5."
			end

			t0 = 0                              // frac_d
			t1 = 0                              // frac_v
			while idx <u len do
				a1 = mem8[ptr + idx]
				if a1 <u 48 then
					goto .syntax_err
				end
				if a1 >u 57 then
					goto .syntax_err
				end
				t0 += 1
				if t0 >u 6 then
					goto .syntax_err
				end
				a1 -= 48
				a0 = 10
				t1 *= a0
				t1 += a1
				idx += 1
			end
			// Scale frac_v up to 10^6 (6 decimal places)
			a0 = 10
			while t0 <u 6 do
				t1 *= a0
				t0 += 1
			end
			mem64[stack + frame.frac_v] = t1

			.convert:
			// Domain check: |val| <= 1,048,576 (Spec 13 §11)
			t0 = mem64[stack + frame.int_v]
			t1 = mem64[stack + frame.frac_v]
			movi @a0, 1048576
			if t0 >u a0 then
				goto .range_err
			end
			if t0 == a0 then
				if t1 ~= 0 then
					goto .range_err
				end
			end

			movi @a0, 1000000
			t0 *= a0
			t0 += t1
			t1 = mem64[stack + frame.neg]
			if t1 ~= 0 then
				t0 = -t0
			end
			r0 := t0
			r1 = 0
			goto .done
			.range_err:
			r0 = 0
			r1 = ERR_RANGE
			goto .done
			.syntax_err:
			r0 = 0
			r1 = ERR_SYNTAX
			.done:
		end
		ret
	end
end
