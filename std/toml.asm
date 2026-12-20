// std/toml.asm — Layer 1: Pure-assembly dual-arch streaming TOML v1.0 pull-parser
// Dependencies: none (genuinely freestanding; 0 bytes emitted on import, pin-safe)
// Regions: text

module_version 1, 0, 0

// ---- Event Kinds ----
TOML_EOF                = 0
TOML_TABLE              = 1
TOML_KV_STR             = 2
TOML_KV_INT             = 3
TOML_KV_BOOL            = 4
TOML_ARRAY_TABLE        = 5
TOML_ARRAY_BEGIN        = 6
TOML_ARRAY_END          = 7
TOML_INLINE_TABLE_BEGIN = 8
TOML_INLINE_TABLE_END   = 9
TOML_KV_FLOAT           = 10
TOML_ERR                = -1

// ---- Struct Definitions ----
// TomlParser.line stores the 1-based line number in bits 0..31 and
// zero-heap container nesting state in bits 32..63:
//   bits 32..36 : depth (0..24)
//   bit  37     : expect_sep (0 = first item/close, 1 = expect ',' or close)
//   bits 38..61 : stack_mask (bit d: 0 = ARRAY, 1 = INLINE_TABLE)
struct TomlParser, layout=c
	src:  u64
	len:  u64
	pos:  u64
	line: u64
end
assert TomlParser.SIZE == 32
assert TomlParser.src  == 0
assert TomlParser.len  == 8
assert TomlParser.pos  == 16
assert TomlParser.line == 24

struct TomlEvent, layout=c
	kind:    i64
	line:    u64
	key_ptr: u64
	key_len: u64
	val_ptr: u64
	val_len: u64
	int_val: i64
end
assert TomlEvent.SIZE    == 56
assert TomlEvent.kind    == 0
assert TomlEvent.line    == 8
assert TomlEvent.key_ptr == 16
assert TomlEvent.key_len == 24
assert TomlEvent.val_ptr == 32
assert TomlEvent.val_len == 40
assert TomlEvent.int_val == 48

// ---- Public Contracts ----

// hydro: function init(p: *TomlParser, src: *const u8, len: usize)
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function next(p: *TomlParser, ev: *TomlEvent): i64
contract next
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.farg0, abi.farg1, flags
	stack_max 416
	stack_net 0
end

// hydro: function unescape(src: *const u8, len: usize, dst: *u8, cap: usize): (usize, bool)
contract unescape
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// ---- Internal Contracts ----

contract _toml_is_key_char
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _toml_hex_val
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _toml_is_val_delim
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _toml_consume_eol
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg4, abi.arg5, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _toml_skip_arr_ws
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg4, abi.arg5, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _toml_scan_basic_esc
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract _toml_parse_key
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract _toml_scale_f64_bits
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.farg0, abi.farg1, flags
	stack_max 32
	stack_net 0
end

contract _toml_parse_table
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 288
	stack_net 0
end

contract _toml_parse_kv
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.farg0, abi.farg1, flags
	stack_max 320
	stack_net 0
end

contract _toml_parse_value
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.farg0, abi.farg1, flags
	stack_max 256
	stack_net 0
end

region text
align 8
_toml_pow10_tbl:
	f64 1e1
	f64 1e2
	f64 1e4
	f64 1e8
	f64 1e16
	f64 1e32
	f64 1e64
	f64 1e128
	f64 1e256

	align 4

	// _toml_is_key_char(c: arg0) -> 1 if [A-Za-z0-9_-], else 0
_toml_is_key_char:
	do
		let c @ abi.arg0
		let t0 @ abi.t0
		let res @ abi.ret0

		t0 = c
		if t0 >=u 97 then
			if t0 <=u 122 then
				res = 1
				ret
			end
		end
		if t0 >=u 65 then
			if t0 <=u 90 then
				res = 1
				ret
			end
		end
		if t0 >=u 48 then
			if t0 <=u 57 then
				res = 1
				ret
			end
		end
		if t0 == 95 then
			res = 1
			ret
		end
		if t0 == 45 then
			res = 1
			ret
		end
		res = 0
		ret
	end

// _toml_hex_val(c: arg0) -> 0..15 or -1
_toml_hex_val:
	do
		let c @ abi.arg0
		let t0 @ abi.t0
		let res @ abi.ret0

		t0 = c
		if t0 >=u 48 then
			if t0 <=u 57 then
				t0 -= 48
				res = t0
				ret
			end
		end
		if t0 >=u 65 then
			if t0 <=u 70 then
				t0 -= 55
				res = t0
				ret
			end
		end
		if t0 >=u 97 then
			if t0 <=u 102 then
				t0 -= 87
				res = t0
				ret
			end
		end
		res = -1
		ret
	end

// _toml_is_val_delim(c: arg0) -> 1 if valid delimiter after scalar inside array/inline table
_toml_is_val_delim:
	do
		let c @ abi.arg0
		let t0 @ abi.t0
		let res @ abi.ret0

		t0 = c
		match t0
			when 32, 9, 10, 13, 35, 44, 93, 125 then
				res = 1
				ret
		end
		res = 0
		ret
	end

// _toml_consume_eol(src: arg0, len: arg1, pos: arg2, line_raw: arg3) -> (new_pos_or_neg1: ret0, new_line_raw: ret1)
_toml_consume_eol:
	do
		let src @ abi.arg0, len @ abi.arg1, pos_in @ abi.arg2, line_in @ abi.arg3
		let cur @ abi.arg4, ln @ abi.arg5
		let cb @ abi.t0
		let res0 @ abi.ret0, res1 @ abi.ret1

		cur = pos_in
		ln = line_in

		// Skip horizontal whitespace (' ' or '\t')
		while cur <u len do
			cb = mem8[src + cur]
			if cb == 32 then
				cur += 1
			elseif cb == 9 then
				cur += 1
			else
				break
			end
		end

		// EOF is valid end-of-line
		if cur >=u len then
			res0 = cur
			res1 = ln
			ret
		end

		cb = mem8[src + cur]
		// Comment '#' runs until '\n' or EOF
		if cb == 35 then
			while cur <u len do
				cb = mem8[src + cur]
				if cb == 10 then
					cur += 1
					ln += 1
					break
				end
				cur += 1
			end
			res0 = cur
			res1 = ln
			ret
		end

		// LF '\n'
		if cb == 10 then
			cur += 1
			ln += 1
			res0 = cur
			res1 = ln
			ret
		end

		// CRLF '\r\n'
		if cb == 13 then
			cur += 1
			if cur <u len then
				cb = mem8[src + cur]
				if cb == 10 then
					cur += 1
					ln += 1
					res0 = cur
					res1 = ln
					ret
				end
			end
			res0 = -1
			res1 = ln
			ret
		end

		// Trailing garbage
		res0 = -1
		res1 = ln
		ret
	end

// _toml_skip_arr_ws(src: arg0, len: arg1, pos: arg2, line_raw: arg3) -> (new_pos_or_neg1: ret0, new_line_raw: ret1)
// Skips ' ', '\t', '\n', '\r\n', and '# ...' comments inside arrays or at top level.
_toml_skip_arr_ws:
	do
		let src @ abi.arg0, len @ abi.arg1, pos_in @ abi.arg2, line_in @ abi.arg3
		let cur @ abi.arg4, ln @ abi.arg5
		let cb @ abi.t0
		let res0 @ abi.ret0, res1 @ abi.ret1

		cur = pos_in
		ln = line_in

		while cur <u len do
			cb = mem8[src + cur]
			match cb
				when 32, 9 then
					cur += 1
				when 10 then
					cur += 1
					ln += 1
				when 13 then
					cur += 1
					if cur <u len then
						cb = mem8[src + cur]
						if cb == 10 then
							cur += 1
							ln += 1
						else
							res0 = -1
							res1 = ln
							ret
						end
					else
						res0 = -1
						res1 = ln
						ret
					end
				when 35 then
					while cur <u len do
						cb = mem8[src + cur]
						if cb == 10 then
							cur += 1
							ln += 1
							break
						end
						cur += 1
					end
				else
					break
			end
		end

		res0 = cur
		res1 = ln
		ret
	end

// _toml_scan_basic_esc(src: arg0, len: arg1, pos_after_bs: arg2, allow_ml: arg3) -> (new_pos_or_neg1: ret0, line_inc: ret1)
// Validates a TOML v1.0 escape sequence starting immediately after '\'.
_toml_scan_basic_esc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let src @ abi.s0, len @ abi.s1, pos @ abi.s2, allow_ml @ abi.s3, acc @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			src = a0
			len = a1
			pos = a2
			allow_ml = a3
			if pos >=u len then
				r0 = -1
				r1 = 0
				goto .done
			end
			cb = mem8[src + pos]
			match cb
				when 34, 92, 98, 102, 110, 114, 116 then
					pos += 1
					r0 = pos
					r1 = 0
					goto .done
				when 117 then
					// \uXXXX (4 hex digits, non-surrogate)
					pos += 1
					tmp = pos
					tmp += 4
					if tmp >u len then
						r0 = -1
						r1 = 0
						goto .done
					end
					acc = 0
					a3 = 0
					while a3 <u 4 do
						a0 = mem8[src + pos]
						invoke _toml_hex_val
						if r0 <s 0 then
							r0 = -1
							r1 = 0
							goto .done
						end
						acc <<= 4
						acc |= r0
						pos += 1
						a3 += 1
					end
					tmp = 0xd800
					if acc >=u tmp then
						tmp = 0xdfff
						if acc <=u tmp then
							r0 = -1
							r1 = 0
							goto .done
						end
					end
					r0 = pos
					r1 = 0
					goto .done
				when 85 then
					// \UXXXXXXXX (8 hex digits, <= 0x10FFFF, non-surrogate)
					pos += 1
					tmp = pos
					tmp += 8
					if tmp >u len then
						r0 = -1
						r1 = 0
						goto .done
					end
					acc = 0
					a3 = 0
					while a3 <u 8 do
						a0 = mem8[src + pos]
						invoke _toml_hex_val
						if r0 <s 0 then
							r0 = -1
							r1 = 0
							goto .done
						end
						acc <<= 4
						acc |= r0
						pos += 1
						a3 += 1
					end
					tmp = 0x10ff
					tmp <<= 8
					tmp |= 0xff
					if acc >u tmp then
						r0 = -1
						r1 = 0
						goto .done
					end
					tmp = 0xd800
					if acc >=u tmp then
						tmp = 0xdfff
						if acc <=u tmp then
							r0 = -1
							r1 = 0
							goto .done
						end
					end
					r0 = pos
					r1 = 0
					goto .done
			end

			// Multiline line-ending backslash: [ \t]* (\n | \r\n)
			if allow_ml ~= 0 then
				while pos <u len do
					cb = mem8[src + pos]
					if cb == 32 then
						pos += 1
					elseif cb == 9 then
						pos += 1
					else
						break
					end
				end
				if pos <u len then
					cb = mem8[src + pos]
					if cb == 10 then
						pos += 1
						r0 = pos
						r1 = 1
						goto .done
					elseif cb == 13 then
						pos += 1
						if pos <u len then
							cb = mem8[src + pos]
							if cb == 10 then
								pos += 1
								r0 = pos
								r1 = 1
								goto .done
							end
						end
					end
				end
			end

			r0 = -1
			r1 = 0
			.done:
		end
		ret
	end

// _toml_parse_key(src: arg0, len: arg1, pos: arg2, ev: arg3) -> new_pos_or_neg1: ret0
// Parses bare, quoted ("..." or '...'), or dotted TOML v1.0 keys and sets ev.key_ptr & ev.key_len.
_toml_parse_key:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let src @ abi.s0, len @ abi.s1, pos @ abi.s2, ev @ abi.s3, seg_cnt @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(k_start: u64, k_end: u64, q_start: u64, q_len: u64, is_q: u64), align 16
			src = a0
			len = a1
			pos = a2
			ev = a3
			seg_cnt = 0
			mem64[stack + frame.k_start] = pos
			mem64[stack + frame.k_end] = pos
			tmp = 0
			mem64[stack + frame.q_start] = tmp
			mem64[stack + frame.q_len] = tmp
			mem64[stack + frame.is_q] = tmp

			while pos <u len do
				cb = mem8[src + pos]
				if cb == 34 then
					// Basic quoted key segment "..."
					pos += 1
					if seg_cnt == 0 then
						mem64[stack + frame.q_start] = pos
						tmp = 1
						mem64[stack + frame.is_q] = tmp
					end
					tmp = 0
					while pos <u len do
						cb = mem8[src + pos]
						if cb == 34 then
							if seg_cnt == 0 then
								tmp = pos
								cb = mem64[stack + frame.q_start]
								tmp -= cb
								mem64[stack + frame.q_len] = tmp
							end
							pos += 1
							tmp = 1
							break
						elseif cb == 10 then
							tmp = 0
							break
						elseif cb == 13 then
							tmp = 0
							break
						elseif cb == 92 then
							pos += 1
							a0 = src
							a1 = len
							a2 = pos
							a3 = 0
							invoke _toml_scan_basic_esc
							if r0 <s 0 then
								tmp = 0
								break
							end
							pos = r0
							tmp = 0
						else
							if cb <u 32 then
								if cb ~= 9 then
									tmp = 0
									break
								end
							end
							pos += 1
						end
					end
					if tmp == 0 then
						r0 = -1
						goto .done
					end
					seg_cnt += 1
					mem64[stack + frame.k_end] = pos
				elseif cb == 39 then
					// Literal quoted key segment '...'
					pos += 1
					if seg_cnt == 0 then
						mem64[stack + frame.q_start] = pos
						tmp = 1
						mem64[stack + frame.is_q] = tmp
					end
					tmp = 0
					while pos <u len do
						cb = mem8[src + pos]
						if cb == 39 then
							if seg_cnt == 0 then
								tmp = pos
								cb = mem64[stack + frame.q_start]
								tmp -= cb
								mem64[stack + frame.q_len] = tmp
							end
							pos += 1
							tmp = 1
							break
						elseif cb == 10 then
							tmp = 0
							break
						elseif cb == 13 then
							tmp = 0
							break
						else
							pos += 1
						end
					end
					if tmp == 0 then
						r0 = -1
						goto .done
					end
					seg_cnt += 1
					mem64[stack + frame.k_end] = pos
				else
					// Bare key segment [A-Za-z0-9_-]+
					tmp = 0
					while pos <u len do
						a0 = mem8[src + pos]
						invoke _toml_is_key_char
						if r0 == 0 then
							break
						end
						pos += 1
						tmp += 1
					end
					if tmp == 0 then
						r0 = -1
						goto .done
					end
					seg_cnt += 1
					mem64[stack + frame.k_end] = pos
				end

				// Check for optional horizontal whitespace + '.' for dotted key
				tmp = pos
				while tmp <u len do
					cb = mem8[src + tmp]
					if cb == 32 then
						tmp += 1
					elseif cb == 9 then
						tmp += 1
					else
						break
					end
				end
				if tmp <u len then
					cb = mem8[src + tmp]
					if cb == 46 then
						tmp += 1
						while tmp <u len do
							cb = mem8[src + tmp]
							if cb == 32 then
								tmp += 1
							elseif cb == 9 then
								tmp += 1
							else
								break
							end
						end
						if tmp >=u len then
							r0 = -1
							goto .done
						end
						pos = tmp
						continue
					end
				end
				break
			end

			if seg_cnt == 0 then
				r0 = -1
				goto .done
			end

			tmp = mem64[stack + frame.is_q]
			if seg_cnt == 1 then
				if tmp ~= 0 then
					tmp = mem64[stack + frame.q_start]
					tmp += src
					mem64[ev + TomlEvent.key_ptr] = tmp
					tmp = mem64[stack + frame.q_len]
					mem64[ev + TomlEvent.key_len] = tmp
					r0 = pos
					goto .done
				end
			end

			tmp = mem64[stack + frame.k_start]
			cb = mem64[stack + frame.k_end]
			cb -= tmp
			tmp += src
			mem64[ev + TomlEvent.key_ptr] = tmp
			mem64[ev + TomlEvent.key_len] = cb
			r0 = pos
			.done:
		end
		ret
	end

// _toml_scale_f64_bits(mant: arg0, eff_exp: arg1, neg: arg2) -> IEEE-754 f64 bits in ret0
_toml_scale_f64_bits:
	if_arch aarch64
		// x0 = mant (u64), x1 = eff_exp (i64), x2 = neg (0|1) -> x0 = f64_bits
		cbnz x0, .nz
		lsl x0, x2, 63
		ret
	.nz:
		cmp x1, 309
		b.gt .inf
		cmp x1, -345
		b.lt .zero
		ucvtf d0, x0
		adr x3, _toml_pow10_tbl
		cmp x1, 0
		b.eq .fin
		b.lt .sneg
		mov x4, 0
	.sp:
		cbz x1, .fin
		tst x1, 1
		b.eq .spn
		ldr d1, [x3, x4, lsl 3]
		fmul d0, d0, d1
	.spn:
		lsr x1, x1, 1
		add x4, x4, 1
		b .sp
	.sneg:
		neg x1, x1
		cmp x1, 256
		b.ls .snm
		ldr d1, [x3, 64]
		fdiv d0, d0, d1
		sub x1, x1, 256
	.snm:
		mov x4, 0
	.sn:
		cbz x1, .fin
		tst x1, 1
		b.eq .snn
		ldr d1, [x3, x4, lsl 3]
		fdiv d0, d0, d1
	.snn:
		lsr x1, x1, 1
		add x4, x4, 1
		b .sn
	.fin:
		fmov x0, d0
		cbz x2, .ret_ok
		movi x3, 0x8000000000000000
		eor x0, x0, x3
	.ret_ok:
		ret
	.inf:
		movi x0, 0x7ff0000000000000
		cbz x2, .ret_ok
		movi x3, 0x8000000000000000
		orr x0, x0, x3
		ret
	.zero:
		lsl x0, x2, 63
		ret
	elseif_arch x86_64
		// rdi = mant (u64), rsi = eff_exp (i64), rdx = neg (0|1) -> rax = f64_bits
		test rdi, rdi
		jnz .nz
		mov rax, rdx
		shl rax, 63
		ret
	.nz:
		cmp rsi, 309
		jg .inf
		cmp rsi, -345
		jl .zero
		// Convert unsigned u64 mant in rdi -> xmm0
		test rdi, rdi
		js .u64_hi
		cvtsi2sd xmm0, rdi
		jmp .got_d0
	.u64_hi:
		mov rcx, rdi
		and rdi, 1
		shr rcx, 1
		or rcx, rdi
		cvtsi2sd xmm0, rcx
		addsd xmm0, xmm0
	.got_d0:
		lea r8, [rel _toml_pow10_tbl]
		test rsi, rsi
		jz .fin
		jl .sneg
		xor r9d, r9d
	.sp:
		test rsi, rsi
		jz .fin
		test rsi, 1
		jz .spn
		mulsd xmm0, [r8 + r9 * 8]
	.spn:
		shr rsi, 1
		add r9, 1
		jmp .sp
	.sneg:
		neg rsi
		cmp rsi, 256
		jbe .snm
		divsd xmm0, [r8 + 64]
		sub rsi, 256
	.snm:
		xor r9d, r9d
	.sn:
		test rsi, rsi
		jz .fin
		test rsi, 1
		jz .snn
		divsd xmm0, [r8 + r9 * 8]
	.snn:
		shr rsi, 1
		add r9, 1
		jmp .sn
	.fin:
		movq rax, xmm0
		test rdx, rdx
		jz .ret_ok
		mov rcx, 0x8000000000000000
		xor rax, rcx
	.ret_ok:
		ret
	.inf:
		mov rax, 0x7ff0000000000000
		test rdx, rdx
		jz .ret_ok
		mov rcx, 0x8000000000000000
		or rax, rcx
		ret
	.zero:
		mov rax, rdx
		shl rax, 63
		ret
	end

	// init(p: arg0, src: arg1, len: arg2)
init:
	do
		let p @ abi.arg0, src @ abi.arg1, len @ abi.arg2
		let t0 @ abi.t0

		if p == 0 then
			ret
		end
		mem64[p + TomlParser.src] = src
		mem64[p + TomlParser.len] = len
		t0 = 0
		mem64[p + TomlParser.pos] = t0
		t0 = 1
		mem64[p + TomlParser.line] = t0
		ret
	end

// unescape(src: arg0, len: arg1, dst: arg2, cap: arg3) -> (written: ret0, ok: ret1)
// Decodes TOML v1.0 basic string escapes: \", \\, \b, \f, \n, \r, \t, \uXXXX, \UXXXXXXXX, and line-ending \.
unescape:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let src @ abi.s0, len @ abi.s1, dst @ abi.s2, cap @ abi.s3, idx @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		if a1 == 0 then
			r0 = 0
			r1 = 1
			ret
		end
		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		if a2 == 0 then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out_n: u64, cp: u64, cnt: u64), align 16
			src = a0
			len = a1
			dst = a2
			cap = a3
			idx = 0
			tmp = 0
			mem64[stack + frame.out_n] = tmp

			while idx <u len do
				cb = mem8[src + idx]
				idx += 1
				if cb == 92 then
					if idx >=u len then
						goto .fail
					end
					cb = mem8[src + idx]
					idx += 1
					match cb
						when 34 then
							cb = 34
						when 92 then
							cb = 92
						when 98 then
							cb = 8
						when 102 then
							cb = 12
						when 110 then
							cb = 10
						when 114 then
							cb = 13
						when 116 then
							cb = 9
						when 117, 85 then
							// \uXXXX (4 hex) or \UXXXXXXXX (8 hex) -> UTF-8
							a2 = 4
							if cb == 85 then
								a2 = 8
							end
							tmp = idx
							tmp += a2
							if tmp >u len then
								goto .fail
							end
							tmp = 0
							mem64[stack + frame.cp] = tmp
							mem64[stack + frame.cnt] = a2
							while a2 >u 0 do
								mem64[stack + frame.cnt] = a2
								a0 = mem8[src + idx]
								invoke _toml_hex_val
								if r0 <s 0 then
									goto .fail
								end
								tmp = mem64[stack + frame.cp]
								tmp <<= 4
								tmp |= r0
								mem64[stack + frame.cp] = tmp
								idx += 1
								a2 = mem64[stack + frame.cnt]
								a2 -= 1
							end
							tmp = mem64[stack + frame.cp]
							a0 = 0x10ff
							a0 <<= 8
							a0 |= 0xff
							if tmp >u a0 then
								goto .fail
							end
							a0 = 0xd800
							if tmp >=u a0 then
								a0 = 0xdfff
								if tmp <=u a0 then
									goto .fail
								end
							end
							// Encode Unicode scalar value `tmp` as UTF-8
							a1 = mem64[stack + frame.out_n]
							a3 = 1
							a3 <<= 16
							if tmp <u 0x80 then
								if a1 >=u cap then
									goto .fail
								end
								mem8[dst + a1] = tmp
								a1 += 1
								mem64[stack + frame.out_n] = a1
							elseif tmp <u 0x800 then
								a2 = a1
								a2 += 2
								if a2 >u cap then
									goto .fail
								end
								a0 = dst
								a0 += a1
								cb = tmp
								cb >>= 6
								cb |= 0xc0
								mem8[a0 + 0] = cb
								cb = tmp
								cb &= 0x3f
								cb |= 0x80
								mem8[a0 + 1] = cb
								mem64[stack + frame.out_n] = a2
							elseif tmp <u a3 then
								a2 = a1
								a2 += 3
								if a2 >u cap then
									goto .fail
								end
								a0 = dst
								a0 += a1
								cb = tmp
								cb >>= 12
								cb |= 0xe0
								mem8[a0 + 0] = cb
								cb = tmp
								cb >>= 6
								cb &= 0x3f
								cb |= 0x80
								mem8[a0 + 1] = cb
								cb = tmp
								cb &= 0x3f
								cb |= 0x80
								mem8[a0 + 2] = cb
								mem64[stack + frame.out_n] = a2
							else
								a2 = a1
								a2 += 4
								if a2 >u cap then
									goto .fail
								end
								a0 = dst
								a0 += a1
								cb = tmp
								cb >>= 18
								cb |= 0xf0
								mem8[a0 + 0] = cb
								cb = tmp
								cb >>= 12
								cb &= 0x3f
								cb |= 0x80
								mem8[a0 + 1] = cb
								cb = tmp
								cb >>= 6
								cb &= 0x3f
								cb |= 0x80
								mem8[a0 + 2] = cb
								cb = tmp
								cb &= 0x3f
								cb |= 0x80
								mem8[a0 + 3] = cb
								mem64[stack + frame.out_n] = a2
							end
							continue
						when 32, 9, 10, 13 then
							// Line-ending backslash: back up 1, skip [ \t]*, require \n or \r\n, skip all ws
							idx -= 1
							while idx <u len do
								cb = mem8[src + idx]
								if cb == 32 then
									idx += 1
								elseif cb == 9 then
									idx += 1
								else
									break
								end
							end
							if idx >=u len then
								goto .fail
							end
							cb = mem8[src + idx]
							if cb == 13 then
								idx += 1
								if idx >=u len then
									goto .fail
								end
								cb = mem8[src + idx]
							end
							if cb ~= 10 then
								goto .fail
							end
							idx += 1
							while idx <u len do
								cb = mem8[src + idx]
								match cb
									when 32, 9, 10, 13 then
										idx += 1
									else
										break
								end
							end
							continue
						else
							goto .fail
					end
				end

				a1 = mem64[stack + frame.out_n]
				if a1 >=u cap then
					goto .fail
				end
				mem8[dst + a1] = cb
				a1 += 1
				mem64[stack + frame.out_n] = a1
			end

			r0 = mem64[stack + frame.out_n]
			r1 = 1
			goto .done
			.fail:
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

// next(p: arg0, ev: arg1) -> ev.kind (i64)
next:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let src @ abi.s0, len @ abi.s1, pos @ abi.s2, ln @ abi.s3, ev @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		if a1 == 0 then
			r0 = TOML_ERR
			ret
		end

		// Zero event struct
		tmp = 0
		mem64[a1 + TomlEvent.kind]    = tmp
		mem64[a1 + TomlEvent.line]    = tmp
		mem64[a1 + TomlEvent.key_ptr] = tmp
		mem64[a1 + TomlEvent.key_len] = tmp
		mem64[a1 + TomlEvent.val_ptr] = tmp
		mem64[a1 + TomlEvent.val_len] = tmp
		mem64[a1 + TomlEvent.int_val] = tmp

		if a0 == 0 then
			tmp = TOML_ERR
			mem64[a1 + TomlEvent.kind] = tmp
			r0 = TOML_ERR
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(p_loc: u64, depth: u64, is_itbl: u64, exp_sep: u64), align 16
			mem64[stack + frame.p_loc] = a0
			ev = a1
			src = mem64[a0 + TomlParser.src]
			len = mem64[a0 + TomlParser.len]
			pos = mem64[a0 + TomlParser.pos]
			ln  = mem64[a0 + TomlParser.line]

			tmp:32 := ln:32
			mem64[ev + TomlEvent.line] = tmp

			if src == 0 then
				if len >u 0 then
					goto .ret_err
				end
			end

			// Extract nesting state from upper 32 bits of ln
			tmp = ln
			tmp >>= 32
			cb = tmp
			cb &= 0x1f
			mem64[stack + frame.depth] = cb

			if cb == 0 then
				// ---- Top-level (depth == 0) ----
				a0 = src
				a1 = len
				a2 = pos
				a3 = ln
				invoke _toml_skip_arr_ws
				if r0 <s 0 then
					pos = r0
					ln = r1
					goto .ret_err_upd
				end
				pos = r0
				ln = r1
				a0 = mem64[stack + frame.p_loc]
				mem64[a0 + TomlParser.pos] = pos
				mem64[a0 + TomlParser.line] = ln
				tmp:32 := ln:32
				mem64[ev + TomlEvent.line] = tmp

				if pos >=u len then
					tmp = TOML_EOF
					mem64[ev + TomlEvent.kind] = tmp
					r0 = TOML_EOF
					goto .done
				end

				cb = mem8[src + pos]
				a0 = mem64[stack + frame.p_loc]
				a1 = ev
				if cb == 91 then
					invoke _toml_parse_table
				else
					invoke _toml_parse_kv
				end
				goto .done
			end

			// ---- Inside container (depth > 0) ----
			// expect_sep = (ln >> 37) & 1
			tmp = ln
			tmp >>= 37
			tmp &= 1
			mem64[stack + frame.exp_sep] = tmp

			// Determine container kind at top of stack: bit (depth - 1) of (ln >> 38)
			cb = mem64[stack + frame.depth]
			cb -= 1
			tmp = ln
			tmp >>= 38
			while cb >u 0 do
				tmp >>= 1
				cb -= 1
			end
			tmp &= 1
			mem64[stack + frame.is_itbl] = tmp

			if tmp == 0 then
				// ---- Inside ARRAY [...] ----
				a0 = src
				a1 = len
				a2 = pos
				a3 = ln
				invoke _toml_skip_arr_ws
				if r0 <s 0 then
					ln = r1
					goto .ret_err_upd
				end
				pos = r0
				ln = r1
				tmp:32 := ln:32
				mem64[ev + TomlEvent.line] = tmp

				if pos >=u len then
					goto .ret_err_upd
				end

				cb = mem8[src + pos]
				if cb == 93 then
					goto .close_arr
				end

				tmp = mem64[stack + frame.exp_sep]
				if tmp ~= 0 then
					if cb ~= 44 then
						goto .ret_err_upd
					end
					pos += 1
					a0 = src
					a1 = len
					a2 = pos
					a3 = ln
					invoke _toml_skip_arr_ws
					if r0 <s 0 then
						ln = r1
						goto .ret_err_upd
					end
					pos = r0
					ln = r1
					tmp:32 := ln:32
					mem64[ev + TomlEvent.line] = tmp
					if pos >=u len then
						goto .ret_err_upd
					end
					cb = mem8[src + pos]
					if cb == 93 then
						// Trailing comma before ']' is valid in TOML v1.0 arrays
						goto .close_arr
					end
					// Clear expect_sep bit (bit 37)
					tmp = 1
					tmp <<= 37
					tmp = ~tmp
					ln &= tmp
				end

				a0 = mem64[stack + frame.p_loc]
				mem64[a0 + TomlParser.pos] = pos
				mem64[a0 + TomlParser.line] = ln
				a1 = ev
				invoke _toml_parse_value
				goto .done

				.close_arr:
				pos += 1
				// Decrement depth in bits 32..36
				cb = mem64[stack + frame.depth]
				cb -= 1
				tmp = 0x3f
				tmp <<= 32
				tmp = ~tmp
				ln &= tmp
				tmp = cb
				tmp <<= 32
				ln |= tmp
				if cb == 0 then
					a0 = src
					a1 = len
					a2 = pos
					a3 = ln
					invoke _toml_consume_eol
					if r0 <s 0 then
						ln = r1
						goto .ret_err_upd
					end
					pos = r0
					ln = r1
				else
					// Set expect_sep = 1 for enclosing container
					tmp = 1
					tmp <<= 37
					ln |= tmp
				end
				a0 = mem64[stack + frame.p_loc]
				mem64[a0 + TomlParser.pos] = pos
				mem64[a0 + TomlParser.line] = ln
				tmp = TOML_ARRAY_END
				mem64[ev + TomlEvent.kind] = tmp
				r0 = TOML_ARRAY_END
				goto .done
			else
				// ---- Inside INLINE TABLE { ... } ----
				while pos <u len do
					cb = mem8[src + pos]
					if cb == 32 then
						pos += 1
					elseif cb == 9 then
						pos += 1
					else
						break
					end
				end
				if pos >=u len then
					goto .ret_err_upd
				end

				cb = mem8[src + pos]
				if cb == 125 then
					goto .close_itbl
				end

				tmp = mem64[stack + frame.exp_sep]
				if tmp ~= 0 then
					if cb ~= 44 then
						goto .ret_err_upd
					end
					pos += 1
					while pos <u len do
						cb = mem8[src + pos]
						if cb == 32 then
							pos += 1
						elseif cb == 9 then
							pos += 1
						else
							break
						end
					end
					if pos >=u len then
						goto .ret_err_upd
					end
					cb = mem8[src + pos]
					if cb == 125 then
						// Trailing comma forbidden in TOML v1.0 inline tables
						goto .ret_err_upd
					end
					tmp = 1
					tmp <<= 37
					tmp = ~tmp
					ln &= tmp
				end

				a0 = mem64[stack + frame.p_loc]
				mem64[a0 + TomlParser.pos] = pos
				mem64[a0 + TomlParser.line] = ln
				a1 = ev
				invoke _toml_parse_kv
				goto .done

				.close_itbl:
				pos += 1
				cb = mem64[stack + frame.depth]
				cb -= 1
				tmp = 0x3f
				tmp <<= 32
				tmp = ~tmp
				ln &= tmp
				tmp = cb
				tmp <<= 32
				ln |= tmp
				if cb == 0 then
					a0 = src
					a1 = len
					a2 = pos
					a3 = ln
					invoke _toml_consume_eol
					if r0 <s 0 then
						ln = r1
						goto .ret_err_upd
					end
					pos = r0
					ln = r1
				else
					tmp = 1
					tmp <<= 37
					ln |= tmp
				end
				a0 = mem64[stack + frame.p_loc]
				mem64[a0 + TomlParser.pos] = pos
				mem64[a0 + TomlParser.line] = ln
				tmp = TOML_INLINE_TABLE_END
				mem64[ev + TomlEvent.kind] = tmp
				r0 = TOML_INLINE_TABLE_END
				goto .done
			end

			.ret_err_upd:
			a0 = mem64[stack + frame.p_loc]
			mem64[a0 + TomlParser.pos] = pos
			mem64[a0 + TomlParser.line] = ln
			.ret_err:
			tmp = TOML_ERR
			mem64[ev + TomlEvent.kind] = tmp
			r0 = TOML_ERR
			.done:
		end
		ret
	end

// _toml_parse_table(p: arg0, ev: arg1) -> TOML_TABLE / TOML_ARRAY_TABLE / TOML_ERR
_toml_parse_table:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let src @ abi.s0, len @ abi.s1, pos @ abi.s2, ln @ abi.s3, ev @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(p_loc: u64, is_arr: u64, ok: u64), align 16
			mem64[stack + frame.p_loc] = a0
			ev = a1
			src = mem64[a0 + TomlParser.src]
			len = mem64[a0 + TomlParser.len]
			pos = mem64[a0 + TomlParser.pos]
			ln  = mem64[a0 + TomlParser.line]

			tmp = 0
			mem64[stack + frame.is_arr] = tmp
			mem64[stack + frame.ok] = tmp

			// Consume first '['
			pos += 1
			if pos <u len then
				cb = mem8[src + pos]
				if cb == 91 then
					// Array of tables '[['
					pos += 1
					tmp = 1
					mem64[stack + frame.is_arr] = tmp
				end
			end

			// Skip optional horizontal whitespace
			while pos <u len do
				cb = mem8[src + pos]
				if cb == 32 then
					pos += 1
				elseif cb == 9 then
					pos += 1
				else
					break
				end
			end

			a0 = src
			a1 = len
			a2 = pos
			a3 = ev
			invoke _toml_parse_key
			if r0 >=s 0 then
				pos = r0
				// Skip optional horizontal whitespace before ']' / ']]'
				while pos <u len do
					cb = mem8[src + pos]
					if cb == 32 then
						pos += 1
					elseif cb == 9 then
						pos += 1
					else
						break
					end
				end
				if pos <u len then
					cb = mem8[src + pos]
					if cb == 93 then
						pos += 1
						tmp = mem64[stack + frame.is_arr]
						if tmp ~= 0 then
							if pos <u len then
								cb = mem8[src + pos]
								if cb == 93 then
									pos += 1
									a0 = src
									a1 = len
									a2 = pos
									a3 = ln
									invoke _toml_consume_eol
									if r0 >=s 0 then
										pos = r0
										ln = r1
										tmp = 1
										mem64[stack + frame.ok] = tmp
									end
								end
							end
						else
							a0 = src
							a1 = len
							a2 = pos
							a3 = ln
							invoke _toml_consume_eol
							if r0 >=s 0 then
								pos = r0
								ln = r1
								tmp = 1
								mem64[stack + frame.ok] = tmp
							end
						end
					end
				end
			end

			tmp = mem64[stack + frame.p_loc]
			mem64[tmp + TomlParser.pos]  = pos
			mem64[tmp + TomlParser.line] = ln

			tmp = mem64[stack + frame.ok]
			if tmp ~= 0 then
				tmp = mem64[stack + frame.is_arr]
				if tmp ~= 0 then
					cb = TOML_ARRAY_TABLE
				else
					cb = TOML_TABLE
				end
				mem64[ev + TomlEvent.kind] = cb
				r0 = cb
			else
				tmp = 0
				mem64[ev + TomlEvent.key_ptr] = tmp
				mem64[ev + TomlEvent.key_len] = tmp
				cb = TOML_ERR
				mem64[ev + TomlEvent.kind] = cb
				r0 = TOML_ERR
			end
		end
		ret
	end

// _toml_parse_kv(p: arg0, ev: arg1) -> event kind or TOML_ERR
_toml_parse_kv:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let src @ abi.s0, len @ abi.s1, pos @ abi.s2, ev @ abi.s3, p_reg @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			p_reg = a0
			ev = a1
			src = mem64[p_reg + TomlParser.src]
			len = mem64[p_reg + TomlParser.len]
			pos = mem64[p_reg + TomlParser.pos]

			// 1. Parse key
			a0 = src
			a1 = len
			a2 = pos
			a3 = ev
			invoke _toml_parse_key
			if r0 <s 0 then
				goto .fail
			end
			pos = r0

			// 2. Skip horizontal whitespace and expect '='
			while pos <u len do
				cb = mem8[src + pos]
				if cb == 32 then
					pos += 1
				elseif cb == 9 then
					pos += 1
				else
					break
				end
			end
			if pos >=u len then
				goto .fail
			end
			cb = mem8[src + pos]
			if cb ~= 61 then
				goto .fail
			end
			pos += 1

			// 3. Skip horizontal whitespace before value
			while pos <u len do
				cb = mem8[src + pos]
				if cb == 32 then
					pos += 1
				elseif cb == 9 then
					pos += 1
				else
					break
				end
			end
			if pos >=u len then
				goto .fail
			end

			mem64[p_reg + TomlParser.pos] = pos
			a0 = p_reg
			a1 = ev
			invoke _toml_parse_value
			goto .done

			.fail:
			mem64[p_reg + TomlParser.pos] = pos
			tmp = TOML_ERR
			mem64[ev + TomlEvent.kind] = tmp
			r0 = TOML_ERR
			.done:
		end
		ret
	end

// _toml_parse_value(p: arg0, ev: arg1) -> event kind or TOML_ERR
_toml_parse_value:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let src @ abi.s0, len @ abi.s1, pos @ abi.s2, ln @ abi.s3, ev @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(p_loc: u64, v_start: u64, v_len: u64, res_kind: u64, int_acc: u64, flags_loc: u64, mant: u64, sig_d: u64, dec_exp: u64, exp_val: u64, exp_neg: u64), align 16
			mem64[stack + frame.p_loc] = a0
			ev = a1
			src = mem64[a0 + TomlParser.src]
			len = mem64[a0 + TomlParser.len]
			pos = mem64[a0 + TomlParser.pos]
			ln  = mem64[a0 + TomlParser.line]

			tmp = TOML_ERR
			mem64[stack + frame.res_kind] = tmp
			tmp = 0
			mem64[stack + frame.v_start] = tmp
			mem64[stack + frame.v_len] = tmp
			mem64[stack + frame.int_acc] = tmp
			mem64[stack + frame.flags_loc] = tmp

			if pos >=u len then
				goto .epilogue
			end

			cb = mem8[src + pos]

			// ---- Container: Array '[' ----
			if cb == 91 then
				tmp = ln
				tmp >>= 32
				tmp &= 0x1f
				if tmp >=u 24 then
					goto .epilogue
				end
				pos += 1
				// Push ARRAY (bit = 0 at stack_mask[old_depth]), depth += 1, clear expect_sep
				a2 = 1
				a3 = tmp
				while a3 >u 0 do
					a2 <<= 1
					a3 -= 1
				end
				a2 <<= 38
				a2 = ~a2
				ln &= a2
				a2 = 0x3f
				a2 <<= 32
				a2 = ~a2
				ln &= a2
				tmp += 1
				tmp <<= 32
				ln |= tmp
				tmp = TOML_ARRAY_BEGIN
				mem64[stack + frame.res_kind] = tmp
				goto .epilogue_container
			end

			// ---- Container: Inline Table '{' ----
			if cb == 123 then
				tmp = ln
				tmp >>= 32
				tmp &= 0x1f
				if tmp >=u 24 then
					goto .epilogue
				end
				pos += 1
				// Push INLINE_TABLE (bit = 1 at stack_mask[old_depth]), depth += 1, clear expect_sep
				a2 = 1
				a3 = tmp
				while a3 >u 0 do
					a2 <<= 1
					a3 -= 1
				end
				a2 <<= 38
				ln |= a2
				a2 = 0x3f
				a2 <<= 32
				a2 = ~a2
				ln &= a2
				tmp += 1
				tmp <<= 32
				ln |= tmp
				tmp = TOML_INLINE_TABLE_BEGIN
				mem64[stack + frame.res_kind] = tmp
				goto .epilogue_container
			end

			// ---- Basic string ("..." or """...""") ----
			if cb == 34 then
				// Check for multiline """
				tmp = pos
				tmp += 2
				a2 = 0
				if tmp <u len then
					a0 = src
					a0 += pos
					cb = mem8[a0 + 1]
					if cb == 34 then
						cb = mem8[a0 + 2]
						if cb == 34 then
							a2 = 1
						end
					end
				end

				if a2 ~= 0 then
					// Multiline basic string """..."""
					pos += 3
					// Trim immediate leading newline (\n or \r\n) per TOML v1.0
					if pos <u len then
						cb = mem8[src + pos]
						if cb == 10 then
							pos += 1
							ln += 1
						elseif cb == 13 then
							tmp = pos
							tmp += 1
							if tmp <u len then
								cb = mem8[src + tmp]
								if cb == 10 then
									pos += 2
									ln += 1
								end
							end
						end
					end
					mem64[stack + frame.v_start] = pos
					tmp = 0
					mem64[stack + frame.flags_loc] = tmp
					while pos <u len do
						cb = mem8[src + pos]
						if cb == 34 then
							// Count consecutive quotes
							a3 = 0
							tmp = pos
							while tmp <u len do
								cb = mem8[src + tmp]
								if cb ~= 34 then
									break
								end
								a3 += 1
								tmp += 1
							end
							if a3 >=u 3 then
								if a3 >u 5 then
									break
								end
								// Extra quotes before closing """ belong to string content
								a3 -= 3
								pos += a3
								tmp = pos
								cb = mem64[stack + frame.v_start]
								tmp -= cb
								mem64[stack + frame.v_len] = tmp
								pos += 3
								tmp = 1
								mem64[stack + frame.flags_loc] = tmp
								break
							end
							pos += a3
						elseif cb == 92 then
							pos += 1
							a0 = src
							a1 = len
							a2 = pos
							a3 = 1
							invoke _toml_scan_basic_esc
							if r0 <s 0 then
								break
							end
							pos = r0
							ln += r1
						elseif cb == 10 then
							pos += 1
							ln += 1
						elseif cb == 13 then
							pos += 1
							if pos >=u len then
								break
							end
							cb = mem8[src + pos]
							if cb ~= 10 then
								break
							end
							pos += 1
							ln += 1
						else
							if cb <u 32 then
								if cb ~= 9 then
									break
								end
							end
							pos += 1
						end
					end
					tmp = mem64[stack + frame.flags_loc]
					if tmp == 0 then
						goto .epilogue
					end
					tmp = TOML_KV_STR
					mem64[stack + frame.res_kind] = tmp
					goto .finish_scalar
				else
					// Single-line basic string "..."
					pos += 1
					mem64[stack + frame.v_start] = pos
					tmp = 0
					mem64[stack + frame.flags_loc] = tmp
					while pos <u len do
						cb = mem8[src + pos]
						if cb == 34 then
							tmp = pos
							cb = mem64[stack + frame.v_start]
							tmp -= cb
							mem64[stack + frame.v_len] = tmp
							pos += 1
							tmp = 1
							mem64[stack + frame.flags_loc] = tmp
							break
						elseif cb == 10 then
							break
						elseif cb == 13 then
							break
						elseif cb == 92 then
							pos += 1
							a0 = src
							a1 = len
							a2 = pos
							a3 = 0
							invoke _toml_scan_basic_esc
							if r0 <s 0 then
								break
							end
							pos = r0
						else
							if cb <u 32 then
								if cb ~= 9 then
									break
								end
							end
							pos += 1
						end
					end
					tmp = mem64[stack + frame.flags_loc]
					if tmp == 0 then
						goto .epilogue
					end
					tmp = TOML_KV_STR
					mem64[stack + frame.res_kind] = tmp
					goto .finish_scalar
				end
			end

			// ---- Literal string ('...' or '''...''') ----
			if cb == 39 then
				tmp = pos
				tmp += 2
				a2 = 0
				if tmp <u len then
					a0 = src
					a0 += pos
					cb = mem8[a0 + 1]
					if cb == 39 then
						cb = mem8[a0 + 2]
						if cb == 39 then
							a2 = 1
						end
					end
				end

				if a2 ~= 0 then
					// Multiline literal string '''...'''
					pos += 3
					if pos <u len then
						cb = mem8[src + pos]
						if cb == 10 then
							pos += 1
							ln += 1
						elseif cb == 13 then
							tmp = pos
							tmp += 1
							if tmp <u len then
								cb = mem8[src + tmp]
								if cb == 10 then
									pos += 2
									ln += 1
								end
							end
						end
					end
					mem64[stack + frame.v_start] = pos
					tmp = 0
					mem64[stack + frame.flags_loc] = tmp
					while pos <u len do
						cb = mem8[src + pos]
						if cb == 39 then
							a3 = 0
							tmp = pos
							while tmp <u len do
								cb = mem8[src + tmp]
								if cb ~= 39 then
									break
								end
								a3 += 1
								tmp += 1
							end
							if a3 >=u 3 then
								if a3 >u 5 then
									break
								end
								a3 -= 3
								pos += a3
								tmp = pos
								cb = mem64[stack + frame.v_start]
								tmp -= cb
								mem64[stack + frame.v_len] = tmp
								pos += 3
								tmp = 1
								mem64[stack + frame.flags_loc] = tmp
								break
							end
							pos += a3
						elseif cb == 10 then
							pos += 1
							ln += 1
						elseif cb == 13 then
							pos += 1
							if pos >=u len then
								break
							end
							cb = mem8[src + pos]
							if cb ~= 10 then
								break
							end
							pos += 1
							ln += 1
						else
							pos += 1
						end
					end
					tmp = mem64[stack + frame.flags_loc]
					if tmp == 0 then
						goto .epilogue
					end
					tmp = TOML_KV_STR
					mem64[stack + frame.res_kind] = tmp
					goto .finish_scalar
				else
					// Single-line literal string '...'
					pos += 1
					mem64[stack + frame.v_start] = pos
					tmp = 0
					mem64[stack + frame.flags_loc] = tmp
					while pos <u len do
						cb = mem8[src + pos]
						match cb
							when 39 then
								tmp = pos
								cb = mem64[stack + frame.v_start]
								tmp -= cb
								mem64[stack + frame.v_len] = tmp
								pos += 1
								tmp = 1
								mem64[stack + frame.flags_loc] = tmp
								break
							when 10, 13 then
								break
							else
								pos += 1
						end
					end
					tmp = mem64[stack + frame.flags_loc]
					if tmp == 0 then
						goto .epilogue
					end
					tmp = TOML_KV_STR
					mem64[stack + frame.res_kind] = tmp
					goto .finish_scalar
				end
			end

			// ---- Boolean: true ----
			if cb == 116 then
				tmp = pos
				tmp += 4
				if tmp >u len then
					goto .epilogue
				end
				a0 = src
				a0 += pos
				cb = mem8[a0 + 1]
				if cb ~= 114 then
					goto .epilogue
				end
				cb = mem8[a0 + 2]
				if cb ~= 117 then
					goto .epilogue
				end
				cb = mem8[a0 + 3]
				if cb ~= 101 then
					goto .epilogue
				end
				pos += 4
				tmp = 1
				mem64[stack + frame.int_acc] = tmp
				tmp = TOML_KV_BOOL
				mem64[stack + frame.res_kind] = tmp
				goto .finish_scalar
			end

			// ---- Boolean: false ----
			if cb == 102 then
				tmp = pos
				tmp += 5
				if tmp >u len then
					goto .epilogue
				end
				a0 = src
				a0 += pos
				cb = mem8[a0 + 1]
				if cb ~= 97 then
					goto .epilogue
				end
				cb = mem8[a0 + 2]
				if cb ~= 108 then
					goto .epilogue
				end
				cb = mem8[a0 + 3]
				if cb ~= 115 then
					goto .epilogue
				end
				cb = mem8[a0 + 4]
				if cb ~= 101 then
					goto .epilogue
				end
				pos += 5
				tmp = 0
				mem64[stack + frame.int_acc] = tmp
				tmp = TOML_KV_BOOL
				mem64[stack + frame.res_kind] = tmp
				goto .finish_scalar
			end

			// ---- Numbers: optional sign, inf/nan, 0x/0o/0b int, decimal int, or float ----
			// flags_loc bit 0 = neg, bit 1 = had_sign
			tmp = 0
			match cb
				when 45 then
					tmp = 3
					pos += 1
				when 43 then
					tmp = 2
					pos += 1
			end
			mem64[stack + frame.flags_loc] = tmp

			if pos >=u len then
				goto .epilogue
			end

			cb = mem8[src + pos]
			// Special float: inf / +inf / -inf
			if cb == 105 then
				tmp = pos
				tmp += 3
				if tmp >u len then
					goto .epilogue
				end
				a0 = src
				a0 += pos
				cb = mem8[a0 + 1]
				if cb ~= 110 then
					goto .epilogue
				end
				cb = mem8[a0 + 2]
				if cb ~= 102 then
					goto .epilogue
				end
				pos += 3
				a0 = 0x7ff0
				a0 <<= 48
				tmp = mem64[stack + frame.flags_loc]
				tmp &= 1
				if tmp ~= 0 then
					a1 = 1
					a1 <<= 63
					a0 |= a1
				end
				mem64[stack + frame.int_acc] = a0
				tmp = TOML_KV_FLOAT
				mem64[stack + frame.res_kind] = tmp
				goto .finish_scalar
			end

			// Special float: nan / +nan / -nan
			if cb == 110 then
				tmp = pos
				tmp += 3
				if tmp >u len then
					goto .epilogue
				end
				a0 = src
				a0 += pos
				cb = mem8[a0 + 1]
				if cb ~= 97 then
					goto .epilogue
				end
				cb = mem8[a0 + 2]
				if cb ~= 110 then
					goto .epilogue
				end
				pos += 3
				a0 = 0x7ff8
				a0 <<= 48
				tmp = mem64[stack + frame.flags_loc]
				tmp &= 1
				if tmp ~= 0 then
					a1 = 1
					a1 <<= 63
					a0 |= a1
				end
				mem64[stack + frame.int_acc] = a0
				tmp = TOML_KV_FLOAT
				mem64[stack + frame.res_kind] = tmp
				goto .finish_scalar
			end

			// Check for 0x / 0o / 0b prefixed integers (unsigned only)
			tmp = mem64[stack + frame.flags_loc]
			a2 = 0
			if tmp == 0 then
				if cb == 48 then
					tmp = pos
					tmp += 1
					if tmp <u len then
						cb = mem8[src + tmp]
						match cb
							when 120, 88 then
								a2 = 16
							when 111, 79 then
								a2 = 8
							when 98, 66 then
								a2 = 2
						end
					end
				end
			end

			if a2 ~= 0 then
				// Radix integer (base 16 / 8 / 2) with '_' separators
				pos += 2
				a0 = 0
				a1 = 0
				a3 = 1
				while pos <u len do
					cb = mem8[src + pos]
					if cb == 95 then
						if a3 ~= 0 then
							a3 = 1
							break
						end
						a3 = 1
						pos += 1
						continue
					end
					if a2 == 16 then
						if cb >=u 48 then
							if cb <=u 57 then
								cb -= 48
							elseif cb >=u 65 then
								if cb <=u 70 then
									cb -= 55
								elseif cb >=u 97 then
									if cb <=u 102 then
										cb -= 87
									else
										break
									end
								else
									break
								end
							else
								break
							end
						else
							break
						end
						a0 <<= 4
						a0 |= cb
					elseif a2 == 8 then
						if cb <u 48 then
							break
						end
						if cb >u 55 then
							break
						end
						cb -= 48
						a0 <<= 3
						a0 |= cb
					else
						if cb <u 48 then
							break
						end
						if cb >u 49 then
							break
						end
						cb -= 48
						a0 <<= 1
						a0 |= cb
					end
					a1 += 1
					a3 = 0
					pos += 1
				end
				if a1 == 0 then
					goto .epilogue
				end
				if a3 ~= 0 then
					goto .epilogue
				end
				mem64[stack + frame.int_acc] = a0
				tmp = TOML_KV_INT
				mem64[stack + frame.res_kind] = tmp
				goto .finish_scalar
			end

			// Decimal integer OR float (with '_' separators)
			// Track both exact i64 accumulator (a0) and 19-digit float significand (mant, sig_d, dec_exp)
			a0 = 0
			a1 = 0
			a3 = 1
			tmp = 0
			mem64[stack + frame.mant] = tmp
			mem64[stack + frame.sig_d] = tmp
			mem64[stack + frame.dec_exp] = tmp
			mem64[stack + frame.exp_val] = tmp
			mem64[stack + frame.exp_neg] = tmp

			while pos <u len do
				cb = mem8[src + pos]
				if cb == 95 then
					if a3 ~= 0 then
						a3 = 1
						break
					end
					a3 = 1
					pos += 1
				elseif cb >=u 48 then
					if cb <=u 57 then
						cb -= 48
						// Integer acc
						tmp = a0
						a0 <<= 3
						tmp <<= 1
						a0 += tmp
						a0 += cb
						// Float significand
						tmp = mem64[stack + frame.sig_d]
						if tmp == 0 then
							if cb ~= 0 then
								mem64[stack + frame.mant] = cb
								tmp = 1
								mem64[stack + frame.sig_d] = tmp
							end
						elseif tmp <u 19 then
							a2 = mem64[stack + frame.mant]
							tmp = a2
							a2 <<= 3
							tmp <<= 1
							a2 += tmp
							a2 += cb
							mem64[stack + frame.mant] = a2
							tmp = mem64[stack + frame.sig_d]
							tmp += 1
							mem64[stack + frame.sig_d] = tmp
						else
							a2 = mem64[stack + frame.dec_exp]
							tmp = 10000
							if a2 <s tmp then
								a2 += 1
								mem64[stack + frame.dec_exp] = a2
							end
						end
						a1 += 1
						a3 = 0
						pos += 1
					else
						break
					end
				else
					break
				end
			end

			if a1 == 0 then
				goto .epilogue
			end
			if a3 ~= 0 then
				goto .epilogue
			end

			// Peek for '.' or 'e' / 'E' -> float!
			a2 = 0
			if pos <u len then
				cb = mem8[src + pos]
				if cb == 46 then
					a2 = 1
				elseif cb == 101 then
					a2 = 1
				elseif cb == 69 then
					a2 = 1
				end
			end

			if a2 == 0 then
				// Pure decimal integer
				tmp = mem64[stack + frame.flags_loc]
				tmp &= 1
				if tmp ~= 0 then
					a0 = -a0
				end
				mem64[stack + frame.int_acc] = a0
				tmp = TOML_KV_INT
				mem64[stack + frame.res_kind] = tmp
				goto .finish_scalar
			end

			// Float fractional part (.digits)
			if pos <u len then
				cb = mem8[src + pos]
				if cb == 46 then
					pos += 1
					a1 = 0
					a3 = 1
					while pos <u len do
						cb = mem8[src + pos]
						if cb == 95 then
							if a3 ~= 0 then
								a3 = 1
								break
							end
							a3 = 1
							pos += 1
						elseif cb >=u 48 then
							if cb <=u 57 then
								cb -= 48
								tmp = mem64[stack + frame.sig_d]
								if tmp == 0 then
									if cb == 0 then
										a2 = mem64[stack + frame.dec_exp]
										tmp = -10000
										if a2 >s tmp then
											a2 -= 1
											mem64[stack + frame.dec_exp] = a2
										end
									else
										mem64[stack + frame.mant] = cb
										tmp = 1
										mem64[stack + frame.sig_d] = tmp
										a2 = mem64[stack + frame.dec_exp]
										a2 -= 1
										mem64[stack + frame.dec_exp] = a2
									end
								elseif tmp <u 19 then
									a2 = mem64[stack + frame.mant]
									tmp = a2
									a2 <<= 3
									tmp <<= 1
									a2 += tmp
									a2 += cb
									mem64[stack + frame.mant] = a2
									tmp = mem64[stack + frame.sig_d]
									tmp += 1
									mem64[stack + frame.sig_d] = tmp
									a2 = mem64[stack + frame.dec_exp]
									a2 -= 1
									mem64[stack + frame.dec_exp] = a2
								end
								a1 += 1
								a3 = 0
								pos += 1
							else
								break
							end
						else
							break
						end
					end
					if a1 == 0 then
						goto .epilogue
					end
					if a3 ~= 0 then
						goto .epilogue
					end
				end
			end

			// Float exponent part ([eE][+-]?digits)
			if pos <u len then
				cb = mem8[src + pos]
				a2 = 0
				if cb == 101 then
					a2 = 1
				elseif cb == 69 then
					a2 = 1
				end
				if a2 ~= 0 then
					pos += 1
					if pos >=u len then
						goto .epilogue
					end
					cb = mem8[src + pos]
					if cb == 45 then
						tmp = 1
						mem64[stack + frame.exp_neg] = tmp
						pos += 1
					elseif cb == 43 then
						pos += 1
					end
					a0 = 0
					a1 = 0
					a3 = 1
					while pos <u len do
						cb = mem8[src + pos]
						if cb == 95 then
							if a3 ~= 0 then
								a3 = 1
								break
							end
							a3 = 1
							pos += 1
						elseif cb >=u 48 then
							if cb <=u 57 then
								cb -= 48
								tmp = 10000
								if a0 <u tmp then
									tmp = a0
									a0 <<= 3
									tmp <<= 1
									a0 += tmp
									a0 += cb
								end
								a1 += 1
								a3 = 0
								pos += 1
							else
								break
							end
						else
							break
						end
					end
					if a1 == 0 then
						goto .epilogue
					end
					if a3 ~= 0 then
						goto .epilogue
					end
					tmp = mem64[stack + frame.exp_neg]
					if tmp ~= 0 then
						a0 = -a0
					end
					mem64[stack + frame.exp_val] = a0
				end
			end

			// Scale (mant, dec_exp + exp_val, neg) -> IEEE-754 f64 bits
			a0 = mem64[stack + frame.mant]
			a1 = mem64[stack + frame.dec_exp]
			tmp = mem64[stack + frame.exp_val]
			a1 += tmp
			a2 = mem64[stack + frame.flags_loc]
			a2 &= 1
			invoke _toml_scale_f64_bits
			mem64[stack + frame.int_acc] = r0
			tmp = TOML_KV_FLOAT
			mem64[stack + frame.res_kind] = tmp

			.finish_scalar:
			// Check depth: at depth 0 consume EOL; at depth > 0 verify delimiter and set expect_sep = 1
			tmp = ln
			tmp >>= 32
			tmp &= 0x1f
			if tmp == 0 then
				a0 = src
				a1 = len
				a2 = pos
				a3 = ln
				invoke _toml_consume_eol
				if r0 <s 0 then
					tmp = TOML_ERR
					mem64[stack + frame.res_kind] = tmp
					goto .epilogue
				end
				pos = r0
				ln = r1
			else
				if pos <u len then
					a0 = mem8[src + pos]
					invoke _toml_is_val_delim
					if r0 == 0 then
						tmp = TOML_ERR
						mem64[stack + frame.res_kind] = tmp
						goto .epilogue
					end
				end
				tmp = 1
				tmp <<= 37
				ln |= tmp
			end

			.epilogue_container:
			.epilogue:
			tmp = mem64[stack + frame.p_loc]
			mem64[tmp + TomlParser.pos]  = pos
			mem64[tmp + TomlParser.line] = ln

			cb = mem64[stack + frame.res_kind]
			mem64[ev + TomlEvent.kind] = cb
			if cb == TOML_KV_STR then
				tmp = mem64[stack + frame.v_start]
				tmp += src
				mem64[ev + TomlEvent.val_ptr] = tmp
				tmp = mem64[stack + frame.v_len]
				mem64[ev + TomlEvent.val_len] = tmp
			elseif cb == TOML_KV_INT then
				tmp = mem64[stack + frame.int_acc]
				mem64[ev + TomlEvent.int_val] = tmp
			elseif cb == TOML_KV_BOOL then
				tmp = mem64[stack + frame.int_acc]
				mem64[ev + TomlEvent.int_val] = tmp
			elseif cb == TOML_KV_FLOAT then
				tmp = mem64[stack + frame.int_acc]
				mem64[ev + TomlEvent.int_val] = tmp
			end
			r0 = cb
		end
		ret
	end
end
