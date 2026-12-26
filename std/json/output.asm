// std/json/output.asm — Layer 1: JSON float formatting & structural streaming writer
// Dependencies: std/json/types.asm, std/json/parse.asm, std/fmt_float.asm

module_version 1, 0, 0

import "types.asm" as jt
import "parse.asm" as jp


// ============================================================================
// Portable Dual-Arch Float Writer Region (`text_fmt`)
// Dependencies: Layer 1 (std/fmt_float.asm) — pure integer, zero FP/SIMD regs
// Guarded by `if_abi none / else` so legacy raw `--target aarch64` / `--target x86`
// callers without `std/fmt_float.asm` remain 100% unaffected.
// ============================================================================

if_abi none
elseif_abi win64_x64
	// Pending std/fmt_float.asm win64_x64 port (abi.arg4/abi.arg5 removal)
else

	import "std/fmt_float.asm" as ff

	// hydro: function writer_f64_bits(w: *JsonWriter, bits: u64): bool
	contract writer_f64_bits
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 320
		stack_net 0
	end

	// hydro: function writer_f32_bits(w: *JsonWriter, bits: u32): bool
	contract writer_f32_bits
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 320
		stack_net 0
	end

	contract _json_w_commit_scratch
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.arg3, abi.t0, abi.t1, flags
		stack_max 64
		stack_net 0
	end

	contract _json_trim_float_buf
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
		stack_max 16
		stack_net 0
	end

	region text_fmt, align=16

	// _json_w_commit_scratch(arg0=w, arg1=src, arg2=n) -> ret0=1 ok / 0 fail
	// Atomic overflow-safe append directly into JsonWriter (handles structural comma/indent state).
	_json_w_commit_scratch:
		do
			let w @ abi.arg0, src @ abi.arg1, n @ abi.arg2
			let dst @ abi.arg3
			let res @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let cur_len @ abi.s0, pad @ abi.s1, pre @ abi.s2, spaces @ abi.s3

			if w == 0 then
				res = 0
				ret
			end
			t0:32 = mem32[w + jt.JsonWriter.err]
			if t0 ~= 0 then
				res = 0
				ret
			end

			frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
				cur_len = mem64[w + jt.JsonWriter.len]
				t1 = mem64[w + jt.JsonWriter.cap]
				if cur_len >u t1 then
					t0 = 1
					mem32[w + jt.JsonWriter.err] = t0:32
					res = 0
					goto .done
				end
				dst = mem64[w + jt.JsonWriter.buf]
				if dst == 0 then
					t0 = 1
					mem32[w + jt.JsonWriter.err] = t0:32
					res = 0
					goto .done
				end

				pad:32 = mem32[w + jt.JsonWriter.pad0]
				pre = 0
				spaces = 0
				t0 = pad
				t0 &= 0x3f
				if t0 ~= 0 then
					t1 = pad
					t1 &= 0x80
					if t1 == 0 then
						t1 = pad
						t1 &= 0x40
						if t1 ~= 0 then
							pre += 1
						end
						t1 = pad
						t1 >>= 8
						t1 &= 0xf
						if t1 ~= 0 then
							spaces = t1
							spaces *= t0
							pre += 1
							pre += spaces
						end
					end
				end

				t1 = mem64[w + jt.JsonWriter.cap]
				t1 -= cur_len
				t0 = pre
				t0 += n
				if t0 >u t1 then
					t0 = 1
					mem32[w + jt.JsonWriter.err] = t0:32
					res = 0
					goto .done
				end

				dst += cur_len
				if pre >u 0 then
					t1 = pad
					t1 &= 0x40
					if t1 ~= 0 then
						t0 = ','
						mem8[dst] = t0
						dst += 1
					end
					t1 = pad
					t1 >>= 8
					t1 &= 0xf
					if t1 ~= 0 then
						t0 = 10
						mem8[dst] = t0
						dst += 1
						t0 = ' '
						while spaces >u 0 do
							mem8[dst] = t0
							dst += 1
							spaces -= 1
						end
					end
				end

				t0 = 0
				while t0 <u n do
					t1 = mem8[src + t0]
					mem8[dst + t0] = t1
					t0 += 1
				end

				cur_len += pre
				cur_len += n
				mem64[w + jt.JsonWriter.len] = cur_len
				t0 = pad
				t0 &= 0x3f
				if t0 ~= 0 then
					pad &= 0xffffffffffffff7f
					pad |= 0x40
					mem32[w + jt.JsonWriter.pad0] = pad:32
				end
				res = 1
				.done:
			end
			ret
		end

	// _json_trim_float_buf(arg0=buf, arg1=len) -> ret0=new_len
	// Strips redundant trailing fractional '0's (and '.' if all fractional digits were '0'),
	// preserving any scientific exponent suffix ('e' / 'E').
	_json_trim_float_buf:
		do
			let buf @ abi.arg0, len @ abi.arg1
			let dot @ abi.arg2, exp @ abi.arg3, p @ abi.s0
			let res @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1

			frame save abi.s0, align 16

				// Find '.' and 'e'
				dot = len
				exp = len
				t0 = 0
				while t0 <u len do
					t1 = mem8[buf + t0]
					if t1 == '.' then
						dot = t0
					elseif t1 == 'e' then
						exp = t0
						break
					elseif t1 == 'E' then
						exp = t0
						break
					end
					t0 += 1
				end

				if dot == len then
					res = len
					goto .trim_done
				end

				// Walk backwards from exp over trailing '0's
				p = exp
				while p >u dot do
					t0 = p
					t0 -= 1
					t1 = mem8[buf + t0]
					if t1 ~= '0' then
						break
					end
					p = t0
				end
				// If only '.' remains at p-1, strip '.' as well
				if p >u 0 then
					t0 = p
					t0 -= 1
					t1 = mem8[buf + t0]
					if t1 == '.' then
						p = t0
					end
				end

				// Shift exponent suffix [exp..len) down to p if any bytes were trimmed
				if p <u exp then
					t0 = exp
					while t0 <u len do
						t1 = mem8[buf + t0]
						mem8[buf + p] = t1
						p += 1
						t0 += 1
					end
					res = p
					goto .trim_done
				end

				res = len
				.trim_done:
			end
			ret
		end

	// writer_f64_bits(arg0=JsonWriter*, arg1=f64_bits) -> ret0=1 ok / 0 fail
	// Emits RFC 8259 "null" for NaN / ±Inf; finite values formatted via std/fmt_float.asm (prec=15, trimmed).
	writer_f64_bits:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let r0 @ abi.ret0, r1 @ abi.ret1
			let t0 @ abi.t0
			let w_s @ abi.s0, bits_s @ abi.s1

			if a0 == 0 then
				r0 = 0
				ret
			end
			t0:32 = mem32[a0 + jt.JsonWriter.err]
			if t0 ~= 0 then
				r0 = 0
				ret
			end

			frame save abi.lr, abi.s0, abi.s1, locals(scratch: u8[48]), align 16
				w_s    = a0
				bits_s = a1

				// Check exponent == 0x7ff (NaN or ±Inf) -> emit RFC 8259 "null"
				t0 = bits_s
				t0 >>= 52
				t0 &= 0x7ff
				if t0 == 0x7ff then
					addr_stack @a1, frame.scratch
					t0 = 'n'
					mem8[a1 + 0] = t0
					t0 = 'u'
					mem8[a1 + 1] = t0
					t0 = 'l'
					mem8[a1 + 2] = t0
					mem8[a1 + 3] = t0
					a0 = w_s
					a2 = 4
					invoke _json_w_commit_scratch
				else
					a0 = bits_s
					addr_stack @a1, frame.scratch
					a2 = 48
					a3 = 15
					invoke ff.write_f64
					if r1 == 0 then
						t0 = 1
						mem32[w_s + jt.JsonWriter.err] = t0:32
						r0 = 0
					else
						a1 = r0
						addr_stack @a0, frame.scratch
						invoke _json_trim_float_buf
						a2 = r0
						a0 = w_s
						addr_stack @a1, frame.scratch
						invoke _json_w_commit_scratch
					end
				end
			end
			ret
		end

	// writer_f32_bits(arg0=JsonWriter*, arg1=f32_bits) -> ret0=1 ok / 0 fail
	// Emits RFC 8259 "null" for NaN / ±Inf; finite values formatted via std/fmt_float.asm (prec=7, trimmed).
	writer_f32_bits:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let r0 @ abi.ret0, r1 @ abi.ret1
			let t0 @ abi.t0
			let w_s @ abi.s0, bits_s @ abi.s1

			if a0 == 0 then
				r0 = 0
				ret
			end
			t0:32 = mem32[a0 + jt.JsonWriter.err]
			if t0 ~= 0 then
				r0 = 0
				ret
			end

			frame save abi.lr, abi.s0, abi.s1, locals(scratch: u8[48]), align 16
				w_s = a0
				// Zero-extend f32_bits to 32 bits so garbage in upper 32 bits is ignored
				a1:32 := a1:32
				bits_s = a1

				// Check exponent == 0xff (NaN or ±Inf) -> emit RFC 8259 "null"
				t0 = bits_s
				t0 >>= 23
				t0 &= 0xff
				if t0 == 0xff then
					addr_stack @a1, frame.scratch
					t0 = 'n'
					mem8[a1 + 0] = t0
					t0 = 'u'
					mem8[a1 + 1] = t0
					t0 = 'l'
					mem8[a1 + 2] = t0
					mem8[a1 + 3] = t0
					a0 = w_s
					a2 = 4
					invoke _json_w_commit_scratch
				else
					a0 = bits_s
					addr_stack @a1, frame.scratch
					a2 = 48
					a3 = 7
					invoke ff.write_f32
					if r1 == 0 then
						t0 = 1
						mem32[w_s + jt.JsonWriter.err] = t0:32
						r0 = 0
					else
						a1 = r0
						addr_stack @a0, frame.scratch
						invoke _json_trim_float_buf
						a2 = r0
						a0 = w_s
						addr_stack @a1, frame.scratch
						invoke _json_w_commit_scratch
					end
				end
			end
			ret
		end

	end

end

// ============================================================================
// Portable 6-ABI Structural JsonWriter Helpers (`text_writer`)
// Automatic comma-state & optional pretty-indent tracking stored in jt.JsonWriter.pad0.
// Preserves 100% 32-byte JsonWriter ABI and backwards compatibility with legacy callers.
// ============================================================================

if_abi none
else

	// hydro: function writer_set_indent(w: *JsonWriter, spaces: u32)
	contract writer_set_indent
		inputs    abi.arg0, abi.arg1
		outputs   none
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function writer_object_begin(w: *JsonWriter): bool
	contract writer_object_begin
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function writer_object_end(w: *JsonWriter): bool
	contract writer_object_end
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function writer_array_begin(w: *JsonWriter): bool
	contract writer_array_begin
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function writer_array_end(w: *JsonWriter): bool
	contract writer_array_end
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function writer_key(w: *JsonWriter, key_ptr: *const u8, key_len: usize): bool
	contract writer_key
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 192
		stack_net 0
	end

	contract _json_tw_open
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	contract _json_tw_close
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	region text_writer, align=16

	// writer_set_indent(arg0=JsonWriter*, arg1=spaces_u32)
	// Sets spaces per nesting level (0 = compact, 1..15 = pretty, clamped to 15).
	writer_set_indent:
		do
			let w @ abi.arg0, n_sp @ abi.arg1
			let t0 @ abi.t0, t1 @ abi.t1

			if w == 0 then
				ret
			end
			t0:32 := n_sp:32
			if t0 >u 15 then
				t0 = 15
			end
			t0 <<= 8
			t1:32 = mem32[w + jt.JsonWriter.pad0]
			t1 &= 0xfffffffffffff0ff
			t1 |= t0
			mem32[w + jt.JsonWriter.pad0] = t1:32
			ret
		end

	// _json_tw_open(arg0=w, arg1=open_char '{' or '[') -> ret0=1 ok / 0 fail
	_json_tw_open:
		do
			let w_in @ abi.arg0, ch_in @ abi.arg1
			let res @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let cur_len @ abi.s0, pad @ abi.s1, pre @ abi.s2, spaces @ abi.s3, dst @ abi.s4

			if w_in == 0 then
				res = 0
				ret
			end
			t0:32 = mem32[w_in + jt.JsonWriter.err]
			if t0 ~= 0 then
				res = 0
				ret
			end

			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				cur_len = mem64[w_in + jt.JsonWriter.len]
				t1 = mem64[w_in + jt.JsonWriter.cap]
				if cur_len >u t1 then
					t0 = 1
					mem32[w_in + jt.JsonWriter.err] = t0:32
					res = 0
					goto .done
				end
				dst = mem64[w_in + jt.JsonWriter.buf]
				if dst == 0 then
					t0 = 1
					mem32[w_in + jt.JsonWriter.err] = t0:32
					res = 0
					goto .done
				end

				pad:32 = mem32[w_in + jt.JsonWriter.pad0]
				t0 = pad
				t0 &= 0x3f
				if t0 >=u 63 then
					t0 = 1
					mem32[w_in + jt.JsonWriter.err] = t0:32
					res = 0
					goto .done
				end

				pre = 0
				spaces = 0
				if t0 ~= 0 then
					t1 = pad
					t1 &= 0x80
					if t1 == 0 then
						t1 = pad
						t1 &= 0x40
						if t1 ~= 0 then
							pre += 1
						end
						t1 = pad
						t1 >>= 8
						t1 &= 0xf
						if t1 ~= 0 then
							spaces = t1
							spaces *= t0
							pre += 1
							pre += spaces
						end
					end
				end

				t1 = mem64[w_in + jt.JsonWriter.cap]
				t1 -= cur_len
				t0 = pre
				t0 += 1
				if t0 >u t1 then
					t0 = 1
					mem32[w_in + jt.JsonWriter.err] = t0:32
					res = 0
					goto .done
				end

				dst += cur_len
				if pre >u 0 then
					t1 = pad
					t1 &= 0x40
					if t1 ~= 0 then
						t0 = ','
						mem8[dst] = t0
						dst += 1
					end
					t1 = pad
					t1 >>= 8
					t1 &= 0xf
					if t1 ~= 0 then
						t0 = 10
						mem8[dst] = t0
						dst += 1
						t0 = ' '
						while spaces >u 0 do
							mem8[dst] = t0
							dst += 1
							spaces -= 1
						end
					end
				end
				mem8[dst] = ch_in
				cur_len += pre
				cur_len += 1
				mem64[w_in + jt.JsonWriter.len] = cur_len

				// Push depth += 1, clear need_comma (bit 6) and after_key (bit 7)
				t0 = pad
				t0 &= 0x3f
				t0 += 1
				pad &= 0xffffffffffffff00
				pad |= t0
				mem32[w_in + jt.JsonWriter.pad0] = pad:32
				res = 1
				.done:
			end
			ret
		end

	// _json_tw_close(arg0=w, arg1=close_char '}' or ']') -> ret0=1 ok / 0 fail
	_json_tw_close:
		do
			let w_in @ abi.arg0, ch_in @ abi.arg1
			let res @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let cur_len @ abi.s0, pad @ abi.s1, pre @ abi.s2, spaces @ abi.s3, dst @ abi.s4

			if w_in == 0 then
				res = 0
				ret
			end
			t0:32 = mem32[w_in + jt.JsonWriter.err]
			if t0 ~= 0 then
				res = 0
				ret
			end

			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				cur_len = mem64[w_in + jt.JsonWriter.len]
				t1 = mem64[w_in + jt.JsonWriter.cap]
				if cur_len >u t1 then
					t0 = 1
					mem32[w_in + jt.JsonWriter.err] = t0:32
					res = 0
					goto .done
				end
				dst = mem64[w_in + jt.JsonWriter.buf]
				if dst == 0 then
					t0 = 1
					mem32[w_in + jt.JsonWriter.err] = t0:32
					res = 0
					goto .done
				end

				pad:32 = mem32[w_in + jt.JsonWriter.pad0]
				t0 = pad
				t0 &= 0x3f
				if t0 == 0 then
					t0 = 1
					mem32[w_in + jt.JsonWriter.err] = t0:32
					res = 0
					goto .done
				end
				t1 = pad
				t1 &= 0x80
				if t1 ~= 0 then
					t0 = 1
					mem32[w_in + jt.JsonWriter.err] = t0:32
					res = 0
					goto .done
				end

				// Pop depth -= 1
				t0 -= 1
				pre = 0
				spaces = 0
				t1 = pad
				t1 &= 0x40
				if t1 ~= 0 then
					t1 = pad
					t1 >>= 8
					t1 &= 0xf
					if t1 ~= 0 then
						spaces = t1
						spaces *= t0
						pre = 1
						pre += spaces
					end
				end

				t1 = mem64[w_in + jt.JsonWriter.cap]
				t1 -= cur_len
				t1 -= 0
				if pre >=u t1 then
					t0 = 1
					mem32[w_in + jt.JsonWriter.err] = t0:32
					res = 0
					goto .done
				end

				dst += cur_len
				if pre >u 0 then
					t1 = 10
					mem8[dst] = t1
					dst += 1
					t1 = ' '
					while spaces >u 0 do
						mem8[dst] = t1
						dst += 1
						spaces -= 1
					end
				end
				mem8[dst] = ch_in
				cur_len += pre
				cur_len += 1
				mem64[w_in + jt.JsonWriter.len] = cur_len

				// Update pad0: new depth = t0, after_key = 0, need_comma = (t0 > 0 ? 1 : 0)
				pad &= 0xffffffffffffff00
				pad |= t0
				if t0 ~= 0 then
					pad |= 0x40
				end
				mem32[w_in + jt.JsonWriter.pad0] = pad:32
				res = 1
				.done:
			end
			ret
		end

	writer_object_begin:
		do
			let delim @ abi.arg1
			delim = '{'
			tail_invoke _json_tw_open
		end

	writer_object_end:
		do
			let delim @ abi.arg1
			delim = '}'
			tail_invoke _json_tw_close
		end

	writer_array_begin:
		do
			let delim @ abi.arg1
			delim = '['
			tail_invoke _json_tw_open
		end

	writer_array_end:
		do
			let delim @ abi.arg1
			delim = ']'
			tail_invoke _json_tw_close
		end

	// writer_key(arg0=JsonWriter*, arg1=key_ptr, arg2=key_len) -> ret0=1 ok / 0 fail
	// Emits optional ',' and indent, then escaped JSON key string, then ':' (or ': ' when indented).
	writer_key:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let r0 @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let w_s @ abi.s0, kp_s @ abi.s1, kl_s @ abi.s2, orig_len @ abi.s3, orig_pad @ abi.s4

			if a0 == 0 then
				r0 = 0
				ret
			end
			t0:32 = mem32[a0 + jt.JsonWriter.err]
			if t0 ~= 0 then
				r0 = 0
				ret
			end

			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				w_s = a0
				kp_s = a1
				kl_s = a2
				orig_len = mem64[w_s + jt.JsonWriter.len]
				orig_pad:32 = mem32[w_s + jt.JsonWriter.pad0]

				// Must be inside an object (depth > 0) and not already after_key
				t0 = orig_pad
				t0 &= 0x3f
				if t0 == 0 then
					t0 = 1
					mem32[w_s + jt.JsonWriter.err] = t0:32
					r0 = 0
					goto .done
				end
				t1 = orig_pad
				t1 &= 0x80
				if t1 ~= 0 then
					t0 = 1
					mem32[w_s + jt.JsonWriter.err] = t0:32
					r0 = 0
					goto .done
				end

				t1 = mem64[w_s + jt.JsonWriter.cap]
				if orig_len >u t1 then
					t0 = 1
					mem32[w_s + jt.JsonWriter.err] = t0:32
					r0 = 0
					goto .done
				end
				a1 = mem64[w_s + jt.JsonWriter.buf]
				if a1 == 0 then
					t0 = 1
					mem32[w_s + jt.JsonWriter.err] = t0:32
					r0 = 0
					goto .done
				end

				// Compute prefix: optional ',' + optional ('\n' + depth*indent spaces)
				a2 = 0
				t1 = orig_pad
				t1 &= 0x40
				if t1 ~= 0 then
					a2 += 1
				end
				t1 = orig_pad
				t1 >>= 8
				t1 &= 0xf
				if t1 ~= 0 then
					t1 *= t0
					a2 += 1
					a2 += t1
				end

				t1 = mem64[w_s + jt.JsonWriter.cap]
				t1 -= orig_len
				if a2 >u t1 then
					t0 = 1
					mem32[w_s + jt.JsonWriter.err] = t0:32
					r0 = 0
					goto .done
				end

				// Write prefix bytes
				a1 += orig_len
				t1 = orig_pad
				t1 &= 0x40
				if t1 ~= 0 then
					t1 = ','
					mem8[a1] = t1
					a1 += 1
				end
				t1 = orig_pad
				t1 >>= 8
				t1 &= 0xf
				if t1 ~= 0 then
					t0 = orig_pad
					t0 &= 0x3f
					t1 *= t0
					t0 = 10
					mem8[a1] = t0
					a1 += 1
					t0 = ' '
					while t1 >u 0 do
						mem8[a1] = t0
						a1 += 1
						t1 -= 1
					end
				end

				t0 = orig_len
				t0 += a2
				mem64[w_s + jt.JsonWriter.len] = t0

				// Set after_key = 1 so jp.writer_string does NOT emit another comma/indent
				t0 = orig_pad
				t0 |= 0x80
				mem32[w_s + jt.JsonWriter.pad0] = t0:32

				a0 = w_s
				a1 = kp_s
				a2 = kl_s
				invoke jp.writer_string
				if r0 == 0 then
					mem64[w_s + jt.JsonWriter.len] = orig_len
					mem32[w_s + jt.JsonWriter.pad0] = orig_pad:32
					r0 = 0
					goto .done
				end

				// Append ':' (and ' ' if indented)
				t0 = orig_pad
				t0 >>= 8
				t0 &= 0xf
				a2 = 1
				if t0 ~= 0 then
					a2 = 2
				end
				a0 = mem64[w_s + jt.JsonWriter.len]
				t1 = mem64[w_s + jt.JsonWriter.cap]
				t1 -= a0
				if a2 >u t1 then
					mem64[w_s + jt.JsonWriter.len] = orig_len
					mem32[w_s + jt.JsonWriter.pad0] = orig_pad:32
					t0 = 1
					mem32[w_s + jt.JsonWriter.err] = t0:32
					r0 = 0
					goto .done
				end
				a1 = mem64[w_s + jt.JsonWriter.buf]
				a1 += a0
				t1 = ':'
				mem8[a1] = t1
				if a2 == 2 then
					t1 = ' '
					mem8[a1 + 1] = t1
				end
				a0 += a2
				mem64[w_s + jt.JsonWriter.len] = a0

				// Leave after_key = 1, need_comma = 0 for the upcoming value
				t0 = orig_pad
				t0 &= 0xffffffffffffffbf
				t0 |= 0x80
				mem32[w_s + jt.JsonWriter.pad0] = t0:32
				r0 = 1
				.done:
			end
			ret
		end

	end

end
