// std/toml/doc.asm — Layer 1: TOML v1.0 document tape & path navigation
// Dependencies: std/toml/types.asm, std/toml/events.asm, std/parse.asm

module_version 1, 0, 0

import "types.asm" as tt
import "events.asm" as ev
import "std/parse.asm" as prs

if_abi win64_x64
	// hydro: function parse_doc(src: *const u8, len: usize, tokens: *TomlToken, cap: u32, out: *TomlDoc): bool
	contract parse_doc
		inputs    rcx, rdx, r8, r9
		outputs   rax
		clobbers  abi.volatile_gp, flags
		stack_max 512
		stack_net 0
	end
else
	// hydro: function parse_doc(src: *const u8, len: usize, tokens: *TomlToken, cap: u32, out: *TomlDoc): bool
	contract parse_doc
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 512
		stack_net 0
	end
end

// hydro: function validate(src: *const u8, len: usize): bool
contract validate
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 608
	stack_net 0
end

// hydro: function first_child(doc: *const TomlDoc, tok_idx: u32): i64
contract first_child
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function next_sibling(doc: *const TomlDoc, tok_idx: u32): i64
contract next_sibling
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function table_get(doc: *const TomlDoc, tbl_idx: i32, key_ptr: *const u8, key_len: usize): i64
contract table_get
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

// hydro: function as_i64(doc: *const TomlDoc, tok_idx: u32): (i64, bool)
contract as_i64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end

// hydro: function as_f64_bits(doc: *const TomlDoc, tok_idx: u32): (u64, bool)
contract as_f64_bits
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, abi.farg0, abi.farg1, flags
	stack_max 1600
	stack_net 0
end

// hydro: function as_bool(doc: *const TomlDoc, tok_idx: u32): (bool, bool)
contract as_bool
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function as_datetime(doc: *const TomlDoc, tok_idx: u32, out: *TomlDateTime): bool
contract as_datetime
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function unescape_tok(doc: *const TomlDoc, tok_idx: u32, dst: *u8, cap: usize): (usize, bool)
contract unescape_tok
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// hydro: function index_structural(src: *const u8, len: usize, out_idx: *u32, out_cap: usize): i64
contract index_structural
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract _toml_doc_scan_key_slow
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

contract _toml_doc_scan_val_scalar
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 224
	stack_net 0
end

contract _toml_doc_scan_ml_str
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// ============================================================================
// Public Contracts — Region text_simd & text_avx2 (6-ABI)
// ============================================================================


region text_doc, align=16

// 256-byte LUT for post-UTF8-validated scanning (0x80..0xFF are NOT stop bytes!)
align 16
_toml_lut_doc:
	byte 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0x0a, 0xc6, 0xc4, 0xc4, 0xc6, 0xc4, 0xc4
	byte 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4, 0xc4
	byte 0x0a, 0x00, 0x40, 0x02, 0x00, 0x00, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00, 0x02, 0x01, 0x00, 0x00
	byte 0x31, 0x31, 0x31, 0x31, 0x31, 0x31, 0x31, 0x31, 0x31, 0x31, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x21, 0x21, 0x21, 0x21, 0x21, 0x21, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01
	byte 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x00, 0x40, 0x02, 0x00, 0x01
	byte 0x00, 0x21, 0x21, 0x21, 0x21, 0x21, 0x21, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01
	byte 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x00, 0x00, 0x02, 0x00, 0xc4
	fill 128, 0x00

	align 4

	// _toml_doc_scan_key_slow(cur: arg0, lim: arg1, out_info: arg2) -> (new_cur_or_0: ret0, flags: ret1)
	// out_info[0] = key_ptr, out_info[1] = key_len. Assumes UTF-8 already validated.
_toml_doc_scan_key_slow:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, out @ abi.s2, lut @ abi.s3, seg_cnt @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(k_start: u64, k_end: u64, q_start: u64, q_len: u64, is_q: u64), align 16
			cur = a0
			lim = a1
			out = a2
			addr.near @lut, _toml_lut_doc
			seg_cnt = 0
			mem64[stack + frame.k_start] = cur
			mem64[stack + frame.k_end] = cur
			tmp = 0
			mem64[stack + frame.q_start] = tmp
			mem64[stack + frame.q_len] = tmp
			mem64[stack + frame.is_q] = tmp

			while cur <u lim do
				cb = mem8[cur]
				if cb == 34 then
					cur += 1
					if seg_cnt == 0 then
						mem64[stack + frame.q_start] = cur
						tmp = 1
						mem64[stack + frame.is_q] = tmp
					end
					a2 = 0
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 64
						if tmp == 0 then
							cur += 1
							continue
						end
						if cb == 34 then
							if seg_cnt == 0 then
								tmp = cur
								cb = mem64[stack + frame.q_start]
								tmp -= cb
								mem64[stack + frame.q_len] = tmp
							end
							cur += 1
							a2 = 1
							break
						elseif cb == 92 then
							cur += 1
							a0 = cur
							a1 = lim
							a2 = 0
							invoke ev._toml_scan_basic_esc
							if r0 == 0 then
								a2 = 0
								break
							end
							tmp = mem64[stack + frame.is_q]
							tmp |= 2
							mem64[stack + frame.is_q] = tmp
							cur = r0
							a2 = 0
						else
							a2 = 0
							break
						end
					end
					if a2 == 0 then
						r0 = 0
						r1 = 0
						goto .done
					end
					seg_cnt += 1
					mem64[stack + frame.k_end] = cur
				elseif cb == 39 then
					cur += 1
					if seg_cnt == 0 then
						mem64[stack + frame.q_start] = cur
						tmp = 1
						mem64[stack + frame.is_q] = tmp
					end
					a2 = 0
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 128
						if tmp == 0 then
							cur += 1
							continue
						end
						if cb == 39 then
							if seg_cnt == 0 then
								tmp = cur
								cb = mem64[stack + frame.q_start]
								tmp -= cb
								mem64[stack + frame.q_len] = tmp
							end
							cur += 1
							a2 = 1
							break
						else
							a2 = 0
							break
						end
					end
					if a2 == 0 then
						r0 = 0
						r1 = 0
						goto .done
					end
					seg_cnt += 1
					mem64[stack + frame.k_end] = cur
				else
					a2 = cur
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 1
						if tmp == 0 then
							break
						end
						cur += 1
					end
					if cur == a2 then
						r0 = 0
						r1 = 0
						goto .done
					end
					seg_cnt += 1
					mem64[stack + frame.k_end] = cur
				end

				a2 = cur
				while a2 <u lim do
					cb = mem8[a2]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					a2 += 1
				end
				if a2 <u lim then
					cb = mem8[a2]
					if cb == 46 then
						a2 += 1
						while a2 <u lim do
							cb = mem8[a2]
							tmp = mem8[lut + cb]
							tmp &= 8
							if tmp == 0 then
								break
							end
							a2 += 1
						end
						if a2 >=u lim then
							r0 = 0
							r1 = 0
							goto .done
						end
						cur = a2
						continue
					end
				end
				break
			end

			if seg_cnt == 0 then
				r0 = 0
				r1 = 0
				goto .done
			end

			r1 = 0
			if seg_cnt >u 1 then
				r1 = tt.TOML_FLAG_DOTTED
			end
			tmp = mem64[stack + frame.is_q]
			cb = tmp
			cb &= 2
			if cb ~= 0 then
				r1 |= tt.TOML_FLAG_KEY_ESCAPED
			end
			if out ~= 0 then
				tmp &= 1
				if seg_cnt == 1 then
					if tmp ~= 0 then
						tmp = mem64[stack + frame.q_start]
						mem64[out + 0] = tmp
						tmp = mem64[stack + frame.q_len]
						mem64[out + 8] = tmp
						r0 = cur
						goto .done
					end
				end
				tmp = mem64[stack + frame.k_start]
				cb = mem64[stack + frame.k_end]
				cb -= tmp
				mem64[out + 0] = tmp
				mem64[out + 8] = cb
			end
			r0 = cur
			.done:
		end
		ret
	end

// _toml_doc_scan_ml_str(cur: arg0, lim: arg1, is_lit: arg2, out_info: arg3) -> (new_cur_or_0: ret0, packed: ret1)
// packed = (line_inc << 8) | flags. Assumes UTF-8 already validated.
_toml_doc_scan_ml_str:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, out @ abi.s2, ln_inc @ abi.s3, fl @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(v_start: u64, qch: u64), align 16
			cur = a0
			lim = a1
			out = a3
			ln_inc = 0
			fl = tt.TOML_FLAG_MULTILINE
			tmp = 34
			if a2 ~= 0 then
				tmp = 39
				fl |= tt.TOML_FLAG_LITERAL
			end
			mem64[stack + frame.qch] = tmp
			cur += 3
			if cur <u lim then
				cb = mem8[cur]
				if cb == 10 then
					cur += 1
					ln_inc += 1
				elseif cb == 13 then
					tmp = cur
					tmp += 1
					if tmp <u lim then
						cb = mem8[tmp]
						if cb == 10 then
							cur += 2
							ln_inc += 1
						end
					end
				end
			end
			mem64[stack + frame.v_start] = cur

			while cur <u lim do
				cb = mem8[cur]
				tmp = mem64[stack + frame.qch]
				if cb == tmp then
					a3 = 0
					a0 = cur
					while a0 <u lim do
						cb = mem8[a0]
						if cb ~= tmp then
							break
						end
						a3 += 1
						a0 += 1
					end
					if a3 >=u 3 then
						if a3 >u 5 then
							goto .fail
						end
						a3 -= 3
						cur += a3
						if out ~= 0 then
							tmp = mem64[stack + frame.v_start]
							cb = cur
							cb -= tmp
							mem64[out + 0] = tmp
							mem64[out + 8] = cb
						end
						cur += 3
						r0 = cur
						r1 = ln_inc
						r1 <<= 8
						r1 |= fl
						goto .done
					end
					cur += a3
				elseif cb == 10 then
					cur += 1
					ln_inc += 1
				elseif cb == 13 then
					cur += 1
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb ~= 10 then
						goto .fail
					end
					cur += 1
					ln_inc += 1
				elseif cb == 92 then
					tmp = fl
					tmp &= tt.TOML_FLAG_LITERAL
					if tmp == 0 then
						fl |= tt.TOML_FLAG_ESCAPED
						cur += 1
						a0 = cur
						a1 = lim
						a2 = 1
						invoke ev._toml_scan_basic_esc
						if r0 == 0 then
							goto .fail
						end
						cur = r0
						ln_inc += r1
					else
						cur += 1
					end
				else
					if cb <u 32 then
						if cb ~= 9 then
							goto .fail
						end
					elseif cb == 0x7f then
						goto .fail
					end
					cur += 1
				end
			end

			.fail:
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

// _toml_doc_scan_val_scalar(cur: arg0, lim: arg1, out_flags: arg2) -> (new_cur_or_0: ret0, kind: ret1)
// Strictly validates bool / int (dec, 0x, 0o, 0b) / float / datetime without float scaling!
_toml_doc_scan_val_scalar:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, out_fl @ abi.s2, acc @ abi.s3, fl @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dt_buf: u8[16]), align 16
			cur = a0
			lim = a1
			out_fl = a2
			fl = 0

			if cur >=u lim then
				goto .fail
			end

			cb = mem8[cur]
			// Boolean true / false
			if cb == 116 then
				tmp = cur
				tmp += 4
				if tmp >u lim then
					goto .fail
				end
				a0:32 = mem32[cur]
				movi @a1, 0x65757274
				if a0 ~= a1 then
					goto .fail
				end
				r0 = tmp
				r1 = tt.TOML_KV_BOOL
				goto .ret_ok
			end
			if cb == 102 then
				tmp = cur
				tmp += 5
				if tmp >u lim then
					goto .fail
				end
				a0:32 = mem32[cur]
				movi @a1, 0x736c6166
				if a0 ~= a1 then
					goto .fail
				end
				cb = mem8[cur + 4]
				if cb ~= 101 then
					goto .fail
				end
				r0 = tmp
				r1 = tt.TOML_KV_BOOL
				goto .ret_ok
			end

			// DateTime check (2 digits + ':' or 4 digits + '-')
			if cb >=u 48 then
				if cb <=u 57 then
					tmp = lim
					tmp -= cur
					a3 = 0
					if tmp >=u 8 then
						a0 = mem8[cur + 2]
						if a0 == 58 then
							a0 = mem8[cur + 1]
							a0 -= 48
							if a0 <=u 9 then
								a3 = 1
							end
						elseif tmp >=u 10 then
							a0 = mem8[cur + 4]
							if a0 == 45 then
								a0 = mem8[cur + 1]
								a0 -= 48
								if a0 <=u 9 then
									a0 = mem8[cur + 2]
									a0 -= 48
									if a0 <=u 9 then
										a0 = mem8[cur + 3]
										a0 -= 48
										if a0 <=u 9 then
											a3 = 1
										end
									end
								end
							end
						end
					end
					if a3 ~= 0 then
						addr.near @a2, _toml_lut_doc
						a3 = cur
						while a3 <u lim do
							cb = mem8[a3]
							tmp = mem8[a2 + cb]
							tmp &= 2
							if tmp ~= 0 then
								if cb == 32 then
									tmp = a3
									tmp -= cur
									if tmp == 10 then
										tmp = a3
										tmp += 1
										if tmp <u lim then
											cb = mem8[tmp]
											if cb >=u 48 then
												if cb <=u 57 then
													a3 += 1
													continue
												end
											end
										end
									end
								end
								break
							end
							a3 += 1
						end
						acc = a3
						a0 = cur
						a1 = acc
						a1 -= cur
						addr_stack @a2, frame.dt_buf
						invoke ev.parse_datetime
						if r0 == 0 then
							goto .fail
						end
						addr_stack @a2, frame.dt_buf
						r1 = mem8[a2 + tt.TomlDateTime.kind]
						r0 = acc
						goto .ret_ok
					end
				end
			end

			// Optional sign
			cb = mem8[cur]
			if cb == 45 then
				fl = 3
				cur += 1
			elseif cb == 43 then
				fl = 2
				cur += 1
			end
			if cur >=u lim then
				goto .fail
			end

			cb = mem8[cur]
			// inf / nan
			if cb == 105 then
				tmp = cur
				tmp += 3
				if tmp >u lim then
					goto .fail
				end
				a0 = mem8[cur + 1]
				if a0 ~= 110 then
					goto .fail
				end
				a0 = mem8[cur + 2]
				if a0 ~= 102 then
					goto .fail
				end
				r0 = tmp
				r1 = tt.TOML_KV_FLOAT
				goto .ret_ok
			end
			if cb == 110 then
				tmp = cur
				tmp += 3
				if tmp >u lim then
					goto .fail
				end
				a0 = mem8[cur + 1]
				if a0 ~= 97 then
					goto .fail
				end
				a0 = mem8[cur + 2]
				if a0 ~= 110 then
					goto .fail
				end
				r0 = tmp
				r1 = tt.TOML_KV_FLOAT
				goto .ret_ok
			end

			// Radix integers: lowercase 0x, 0o, 0b (unsigned only)
			if fl == 0 then
				if cb == 48 then
					tmp = cur
					tmp += 1
					if tmp <u lim then
						cb = mem8[tmp]
						a2 = 0
						if cb == 120 then
							a2 = 16
						elseif cb == 111 then
							a2 = 8
						elseif cb == 98 then
							a2 = 2
						end
						if a2 ~= 0 then
							cur += 2
							acc = 0
							a1 = 0
							a3 = 1
							addr.near @a0, ev._toml_lut_hex
							while cur <u lim do
								cb = mem8[cur]
								if cb == 95 then
									if a3 ~= 0 then
										goto .fail
									end
									a3 = 1
									cur += 1
									continue
								end
								cb = mem8[a0 + cb]
								if cb >=u a2 then
									break
								end
								if a2 == 16 then
									tmp = acc
									tmp >>= 60
									if tmp ~= 0 then
										goto .fail
									end
									acc <<= 4
								elseif a2 == 8 then
									tmp = acc
									tmp >>= 61
									if tmp ~= 0 then
										goto .fail
									end
									acc <<= 3
								else
									tmp = acc
									tmp >>= 63
									if tmp ~= 0 then
										goto .fail
									end
									acc <<= 1
								end
								acc |= cb
								a1 += 1
								a3 = 0
								cur += 1
							end
							if a1 == 0 then
								goto .fail
							end
							if a3 ~= 0 then
								goto .fail
							end
							if acc <s 0 then
								goto .fail
							end
							if out_fl ~= 0 then
								tmp = tt.TOML_FLAG_HEX_INT
								if a2 == 8 then
									tmp = tt.TOML_FLAG_OCT_INT
								elseif a2 == 2 then
									tmp = tt.TOML_FLAG_BIN_INT
								end
								mem64[out_fl] = tmp
							end
							r0 = cur
							r1 = tt.TOML_KV_INT
							goto .done
						end
					end
				end
			end

			// Decimal int or float (strict leading-zero & i64 overflow check)
			cb = mem8[cur]
			if cb <u 48 then
				goto .fail
			end
			if cb >u 57 then
				goto .fail
			end
			if cb == 48 then
				tmp = cur
				tmp += 1
				if tmp <u lim then
					a0 = mem8[tmp]
					if a0 == 95 then
						goto .fail
					end
					if a0 >=u 48 then
						if a0 <=u 57 then
							goto .fail
						end
					end
				end
			end

			acc = 0
			a1 = 0
			a3 = 1
			movi @a0, 922337203685477580
			while cur <u lim do
				cb = mem8[cur]
				if cb == 95 then
					if a3 ~= 0 then
						goto .fail
					end
					a3 = 1
					cur += 1
					continue
				end
				cb -= 48
				if cb >u 9 then
					break
				end
				if acc >u a0 then
					fl |= 4
				elseif acc == a0 then
					tmp = fl
					tmp &= 1
					tmp += 7
					if cb >u tmp then
						fl |= 4
					end
				end
				tmp = acc
				acc <<= 3
				tmp <<= 1
				acc += tmp
				acc += cb
				a1 += 1
				a3 = 0
				cur += 1
			end
			if a1 == 0 then
				goto .fail
			end
			if a3 ~= 0 then
				goto .fail
			end

			a2 = 0
			if cur <u lim then
				cb = mem8[cur]
				if cb == 46 then
					a2 = 1
				elseif cb == 101 then
					a2 = 1
				elseif cb == 69 then
					a2 = 1
				end
			end
			if a2 == 0 then
				tmp = fl
				tmp &= 4
				if tmp ~= 0 then
					goto .fail
				end
				r0 = cur
				r1 = tt.TOML_KV_INT
				goto .ret_ok
			end

			// Fractional part
			if cur <u lim then
				cb = mem8[cur]
				if cb == 46 then
					cur += 1
					a1 = 0
					a3 = 1
					while cur <u lim do
						cb = mem8[cur]
						if cb == 95 then
							if a3 ~= 0 then
								goto .fail
							end
							a3 = 1
							cur += 1
							continue
						end
						cb -= 48
						if cb >u 9 then
							break
						end
						a1 += 1
						a3 = 0
						cur += 1
					end
					if a1 == 0 then
						goto .fail
					end
					if a3 ~= 0 then
						goto .fail
					end
				end
			end

			// Exponent part
			if cur <u lim then
				cb = mem8[cur]
				a2 = 0
				if cb == 101 then
					a2 = 1
				elseif cb == 69 then
					a2 = 1
				end
				if a2 ~= 0 then
					cur += 1
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb == 45 then
						cur += 1
					elseif cb == 43 then
						cur += 1
					end
					a1 = 0
					a3 = 1
					while cur <u lim do
						cb = mem8[cur]
						if cb == 95 then
							if a3 ~= 0 then
								goto .fail
							end
							a3 = 1
							cur += 1
							continue
						end
						cb -= 48
						if cb >u 9 then
							break
						end
						a1 += 1
						a3 = 0
						cur += 1
					end
					if a1 == 0 then
						goto .fail
					end
					if a3 ~= 0 then
						goto .fail
					end
				end
			end

			r0 = cur
			r1 = tt.TOML_KV_FLOAT
			.ret_ok:
			if out_fl ~= 0 then
				tmp = 0
				mem64[out_fl] = tmp
			end
			goto .done

			.fail:
			r0 = 0
			r1 = tt.TOML_ERR
			.done:
		end
		ret
	end

// parse_doc(src: arg0, len: arg1, tokens: arg2, cap: arg3, out: arg4/[rsp+40]) -> 1 on success, 0 on error
// Scalar flat token-tape parser with ZERO artificial nesting depth cap!
parse_doc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, toks @ abi.s2, cnt @ abi.s3, lut @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		// Fetch 5th arg before frame save on win64_x64
		if_abi win64_x64
			mov @tmp, [rsp + 40]
		elseif_arch x86_64
			mov @tmp, r8
		elseif_arch aarch64
			mov @tmp, x4
		end

		if tmp == 0 then
			r0 = 0
			ret
		end
		if a1 >u 0 then
			if a0 == 0 then
				r0 = 0
				ret
			end
		end
		movi @cb, 0xffffffff
		if a1 >u cb then
			r0 = 0
			ret
		end
		movi @cb, 0x7fffffff
		if a3 >u cb then
			r0 = 0
			ret
		end
		if a3 >u 0 then
			if a2 == 0 then
				r0 = 0
				ret
			end
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_loc: u64, len_loc: u64, cap_loc: u64, out_loc: u64, ln_loc: u64, depth_loc: u64, cur_par: i64, last_sib: i64, root_last: i64, exp_sep: u64, k_ptr: u64, k_len: u64, k_fl: u64, v_ptr: u64, v_len: u64, v_fl: u64, kind_loc: u64, info_buf: u64[2]), align 16
			mem64[stack + frame.src_loc] = a0
			mem64[stack + frame.len_loc] = a1
			toks = a2
			mem64[stack + frame.cap_loc] = a3
			mem64[stack + frame.out_loc] = tmp
			cur = a0
			lim = a0
			lim += a1
			cnt = 0

			// Single upfront UTF-8 validation
			invoke ev._toml_validate_utf8_scalar
			if r0 == 0 then
				goto .fail
			end

			addr.near @lut, _toml_lut_doc
			tmp = 1
			mem64[stack + frame.ln_loc] = tmp
			tmp = 0
			mem64[stack + frame.depth_loc] = tmp
			mem64[stack + frame.exp_sep] = tmp
			tmp = -1
			mem64[stack + frame.cur_par] = tmp
			mem64[stack + frame.last_sib] = tmp
			mem64[stack + frame.root_last] = tmp

			.main_lp:
			a0 = mem64[stack + frame.depth_loc]
			if a0 ~= 0 then
				goto .in_container
			end

			// ---- Top-level whitespace & comments ----
			a1 = mem64[stack + frame.ln_loc]
			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 32, 9 then
						cur += 1
					when 10 then
						cur += 1
						a1 += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .fail
						end
						cur += 1
						a1 += 1
					when 35 then
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 4
							if tmp == 0 then
								cur += 1
								continue
							end
							if cb == 10 then
								cur += 1
								a1 += 1
								break
							elseif cb == 13 then
								cur += 1
								if cur >=u lim then
									goto .fail
								end
								cb = mem8[cur]
								if cb ~= 10 then
									goto .fail
								end
								cur += 1
								a1 += 1
								break
							else
								goto .fail
							end
						end
					else
						break
				end
			end
			mem64[stack + frame.ln_loc] = a1

			if cur >=u lim then
				goto .eof
			end

			cb = mem8[cur]
			if cb == 91 then
				// ---- [table] or [[array_table]] ----
				cur += 1
				tmp = tt.TOML_TABLE
				if cur <u lim then
					cb = mem8[cur]
					if cb == 91 then
						cur += 1
						tmp = tt.TOML_ARRAY_TABLE
					end
				end
				mem64[stack + frame.kind_loc] = tmp
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				a2 = cur
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 1
				if tmp ~= 0 then
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 1
						if tmp == 0 then
							break
						end
						cur += 1
					end
					a0 = cur
					while a0 <u lim do
						cb = mem8[a0]
						tmp = mem8[lut + cb]
						tmp &= 8
						if tmp == 0 then
							break
						end
						a0 += 1
					end
					if a0 >=u lim then
						goto .fail
					end
					cb = mem8[a0]
					if cb == 46 then
						a0 = a2
						a1 = lim
						addr_stack @a2, frame.info_buf
						invoke _toml_doc_scan_key_slow
						if r0 == 0 then
							goto .fail
						end
						cur = r0
						mem64[stack + frame.k_fl] = r1
						tmp = mem64[stack + frame.info_buf]
						mem64[stack + frame.k_ptr] = tmp
						tmp = mem64[stack + frame.info_buf + 8]
						mem64[stack + frame.k_len] = tmp
					else
						mem64[stack + frame.k_ptr] = a2
						tmp = cur
						tmp -= a2
						mem64[stack + frame.k_len] = tmp
						tmp = 0
						mem64[stack + frame.k_fl] = tmp
						cur = a0
					end
				else
					a0 = cur
					a1 = lim
					addr_stack @a2, frame.info_buf
					invoke _toml_doc_scan_key_slow
					if r0 == 0 then
						goto .fail
					end
					cur = r0
					mem64[stack + frame.k_fl] = r1
					tmp = mem64[stack + frame.info_buf]
					mem64[stack + frame.k_ptr] = tmp
					tmp = mem64[stack + frame.info_buf + 8]
					mem64[stack + frame.k_len] = tmp
				end
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb ~= 93 then
					goto .fail
				end
				cur += 1
				tmp = mem64[stack + frame.kind_loc]
				if tmp == tt.TOML_ARRAY_TABLE then
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb ~= 93 then
						goto .fail
					end
					cur += 1
				end
				// Emit table token (parent = -1, link root_last, becomes cur_par!)
				tmp = mem64[stack + frame.cap_loc]
				if cnt >=u tmp then
					goto .fail
				end
				a0 = cnt
				a0 <<= 5
				a0 += toks
				tmp = mem64[stack + frame.kind_loc]
				mem8[a0 + tt.TomlToken.kind] = tmp
				tmp = mem64[stack + frame.k_fl]
				mem8[a0 + tt.TomlToken.flags] = tmp
				tmp = 0
				mem16[a0 + tt.TomlToken._pad] = tmp
				tmp = -1
				mem32[a0 + tt.TomlToken.parent] = tmp
				mem32[a0 + tt.TomlToken.next_sibling] = tmp
				tmp = mem64[stack + frame.ln_loc]
				mem32[a0 + tt.TomlToken.line] = tmp
				tmp = mem64[stack + frame.k_ptr]
				cb = mem64[stack + frame.src_loc]
				tmp -= cb
				mem32[a0 + tt.TomlToken.key_off] = tmp
				tmp = mem64[stack + frame.k_len]
				mem32[a0 + tt.TomlToken.key_len] = tmp
				tmp = 0
				mem32[a0 + tt.TomlToken.val_off] = tmp
				mem32[a0 + tt.TomlToken.val_len] = tmp

				a1 = mem64[stack + frame.root_last]
				if a1 >=s 0 then
					a1 <<= 5
					a1 += toks
					mem32[a1 + tt.TomlToken.next_sibling] = cnt
				end
				mem64[stack + frame.root_last] = cnt
				mem64[stack + frame.cur_par] = cnt
				tmp = -1
				mem64[stack + frame.last_sib] = tmp
				cnt += 1
				goto .consume_eol
			end

			// ---- Key-Value Entry (top-level or inline table) ----
			.parse_kv:
			a2 = cur
			cb = mem8[cur]
			tmp = mem8[lut + cb]
			tmp &= 1
			if tmp ~= 0 then
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 1
					if tmp == 0 then
						break
					end
					cur += 1
				end
				a0 = cur
				while a0 <u lim do
					cb = mem8[a0]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					a0 += 1
				end
				if a0 >=u lim then
					goto .fail
				end
				cb = mem8[a0]
				if cb == 61 then
					mem64[stack + frame.k_ptr] = a2
					tmp = cur
					tmp -= a2
					mem64[stack + frame.k_len] = tmp
					tmp = 0
					mem64[stack + frame.k_fl] = tmp
					cur = a0
					cur += 1
					goto .after_eq
				elseif cb == 46 then
					a0 = a2
					a1 = lim
					addr_stack @a2, frame.info_buf
					invoke _toml_doc_scan_key_slow
					if r0 == 0 then
						goto .fail
					end
					cur = r0
					mem64[stack + frame.k_fl] = r1
					tmp = mem64[stack + frame.info_buf]
					mem64[stack + frame.k_ptr] = tmp
					tmp = mem64[stack + frame.info_buf + 8]
					mem64[stack + frame.k_len] = tmp
				else
					goto .fail
				end
			else
				a0 = cur
				a1 = lim
				addr_stack @a2, frame.info_buf
				invoke _toml_doc_scan_key_slow
				if r0 == 0 then
					goto .fail
				end
				cur = r0
				mem64[stack + frame.k_fl] = r1
				tmp = mem64[stack + frame.info_buf]
				mem64[stack + frame.k_ptr] = tmp
				tmp = mem64[stack + frame.info_buf + 8]
				mem64[stack + frame.k_len] = tmp
			end
			while cur <u lim do
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 8
				if tmp == 0 then
					break
				end
				cur += 1
			end
			if cur >=u lim then
				goto .fail
			end
			cb = mem8[cur]
			if cb ~= 61 then
				goto .fail
			end
			cur += 1

			.after_eq:
			while cur <u lim do
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 8
				if tmp == 0 then
					break
				end
				cur += 1
			end
			if cur >=u lim then
				goto .fail
			end

			// ---- Value Dispatch ----
			.parse_val:
			tmp = 0
			mem64[stack + frame.v_fl] = tmp
			cb = mem8[cur]

			// Basic string "..." / """..."""
			if cb == 34 then
				tmp = cur
				tmp += 2
				if tmp <u lim then
					a0 = mem8[cur + 1]
					if a0 == 34 then
						a0 = mem8[cur + 2]
						if a0 == 34 then
							a0 = cur
							a1 = lim
							a2 = 0
							addr_stack @a3, frame.info_buf
							invoke _toml_doc_scan_ml_str
							if r0 == 0 then
								goto .fail
							end
							cur = r0
							mem64[stack + frame.v_fl] = r1
							tmp = mem64[stack + frame.info_buf]
							mem64[stack + frame.v_ptr] = tmp
							tmp = mem64[stack + frame.info_buf + 8]
							mem64[stack + frame.v_len] = tmp
							tmp = tt.TOML_KV_STR
							mem64[stack + frame.kind_loc] = tmp
							goto .emit_scalar
						end
					end
				end
				cur += 1
				mem64[stack + frame.v_ptr] = cur
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 64
					if tmp == 0 then
						cur += 1
						continue
					end
					if cb == 34 then
						tmp = mem64[stack + frame.v_ptr]
						cb = cur
						cb -= tmp
						mem64[stack + frame.v_len] = cb
						cur += 1
						tmp = tt.TOML_KV_STR
						mem64[stack + frame.kind_loc] = tmp
						goto .emit_scalar
					elseif cb == 92 then
						tmp = mem64[stack + frame.v_fl]
						tmp |= tt.TOML_FLAG_ESCAPED
						mem64[stack + frame.v_fl] = tmp
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						match cb
							when 34, 92, 98, 102, 110, 114, 116 then
								cur += 1
							else
								a0 = cur
								a1 = lim
								a2 = 0
								invoke ev._toml_scan_basic_esc
								if r0 == 0 then
									goto .fail
								end
								cur = r0
						end
					else
						goto .fail
					end
				end
				goto .fail
			end

			// Literal string '...' / '''...'''
			if cb == 39 then
				tmp = cur
				tmp += 2
				if tmp <u lim then
					a0 = mem8[cur + 1]
					if a0 == 39 then
						a0 = mem8[cur + 2]
						if a0 == 39 then
							a0 = cur
							a1 = lim
							a2 = 1
							addr_stack @a3, frame.info_buf
							invoke _toml_doc_scan_ml_str
							if r0 == 0 then
								goto .fail
							end
							cur = r0
							mem64[stack + frame.v_fl] = r1
							tmp = mem64[stack + frame.info_buf]
							mem64[stack + frame.v_ptr] = tmp
							tmp = mem64[stack + frame.info_buf + 8]
							mem64[stack + frame.v_len] = tmp
							tmp = tt.TOML_KV_STR
							mem64[stack + frame.kind_loc] = tmp
							goto .emit_scalar
						end
					end
				end
				cur += 1
				mem64[stack + frame.v_ptr] = cur
				tmp = tt.TOML_FLAG_LITERAL
				mem64[stack + frame.v_fl] = tmp
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 128
					if tmp == 0 then
						cur += 1
						continue
					end
					if cb == 39 then
						tmp = mem64[stack + frame.v_ptr]
						cb = cur
						cb -= tmp
						mem64[stack + frame.v_len] = cb
						cur += 1
						tmp = tt.TOML_KV_STR
						mem64[stack + frame.kind_loc] = tmp
						goto .emit_scalar
					else
						goto .fail
					end
				end
				goto .fail
			end

			// Container: Array '[' or Inline Table '{'
			if cb == 91 then
				tmp = tt.TOML_ARRAY_BEGIN
				goto .open_container
			end
			if cb == 123 then
				tmp = tt.TOML_INLINE_TABLE_BEGIN
				.open_container:
				mem64[stack + frame.kind_loc] = tmp
				mem64[stack + frame.v_ptr] = cur
				cur += 1
				a0 = mem64[stack + frame.cap_loc]
				if cnt >=u a0 then
					goto .fail
				end
				a0 = cnt
				a0 <<= 5
				a0 += toks
				mem8[a0 + tt.TomlToken.kind] = tmp
				tmp = mem64[stack + frame.k_fl]
				mem8[a0 + tt.TomlToken.flags] = tmp
				tmp = 0
				mem16[a0 + tt.TomlToken._pad] = tmp
				a1 = mem64[stack + frame.cur_par]
				mem32[a0 + tt.TomlToken.parent] = a1
				tmp = -1
				mem32[a0 + tt.TomlToken.next_sibling] = tmp
				tmp = mem64[stack + frame.ln_loc]
				mem32[a0 + tt.TomlToken.line] = tmp
				tmp = mem64[stack + frame.k_ptr]
				cb = mem64[stack + frame.src_loc]
				if tmp >=u cb then
					tmp -= cb
				else
					tmp = 0
				end
				mem32[a0 + tt.TomlToken.key_off] = tmp
				tmp = mem64[stack + frame.k_len]
				mem32[a0 + tt.TomlToken.key_len] = tmp
				tmp = mem64[stack + frame.v_ptr]
				tmp -= cb
				mem32[a0 + tt.TomlToken.val_off] = tmp
				tmp = 0
				mem32[a0 + tt.TomlToken.val_len] = tmp

				a2 = mem64[stack + frame.last_sib]
				if a2 >=s 0 then
					a2 <<= 5
					a2 += toks
					mem32[a2 + tt.TomlToken.next_sibling] = cnt
				end
				if a1 <s 0 then
					mem64[stack + frame.root_last] = cnt
				end
				mem64[stack + frame.cur_par] = cnt
				tmp = -1
				mem64[stack + frame.last_sib] = tmp
				tmp = 0
				mem64[stack + frame.exp_sep] = tmp
				tmp = mem64[stack + frame.depth_loc]
				tmp += 1
				mem64[stack + frame.depth_loc] = tmp
				cnt += 1
				goto .main_lp
			end

			// Inline fast path: true / false
			if cb == 116 then
				a0 = cur
				a0 += 4
				if a0 >u lim then
					goto .fail
				end
				a1:32 = mem32[cur]
				movi @tmp, 0x65757274
				if a1 ~= tmp then
					goto .fail
				end
				if a0 <u lim then
					cb = mem8[a0]
					tmp = mem8[lut + cb]
					tmp &= 2
					if tmp == 0 then
						goto .fail
					end
				end
				mem64[stack + frame.v_ptr] = cur
				tmp = 4
				mem64[stack + frame.v_len] = tmp
				tmp = tt.TOML_KV_BOOL
				mem64[stack + frame.kind_loc] = tmp
				cur = a0
				goto .emit_scalar
			end
			if cb == 102 then
				a0 = cur
				a0 += 5
				if a0 >u lim then
					goto .fail
				end
				a1:32 = mem32[cur]
				movi @tmp, 0x736c6166
				if a1 ~= tmp then
					goto .fail
				end
				cb = mem8[cur + 4]
				if cb ~= 101 then
					goto .fail
				end
				if a0 <u lim then
					cb = mem8[a0]
					tmp = mem8[lut + cb]
					tmp &= 2
					if tmp == 0 then
						goto .fail
					end
				end
				mem64[stack + frame.v_ptr] = cur
				tmp = 5
				mem64[stack + frame.v_len] = tmp
				tmp = tt.TOML_KV_BOOL
				mem64[stack + frame.kind_loc] = tmp
				cur = a0
				goto .emit_scalar
			end

			// Inline fast path: plain decimal int (0 or [1-9][0-9]{0..17}) & simple decimal float
			if cb >=u 48 then
				if cb <=u 57 then
					a0 = cur
					a0 += 1
					if cb ~= 48 then
						a1 = lim
						a1 -= cur
						if a1 >u 18 then
							a1 = 18
						end
						a1 += cur
						while a0 <u a1 do
							cb = mem8[a0]
							cb -= 48
							if cb >u 9 then
								break
							end
							a0 += 1
						end
					end
					if a0 >=u lim then
						mem64[stack + frame.v_ptr] = cur
						tmp = a0
						tmp -= cur
						mem64[stack + frame.v_len] = tmp
						tmp = tt.TOML_KV_INT
						mem64[stack + frame.kind_loc] = tmp
						cur = a0
						goto .emit_scalar
					end
					cb = mem8[a0]
					tmp = mem8[lut + cb]
					tmp &= 2
					if tmp ~= 0 then
						mem64[stack + frame.v_ptr] = cur
						tmp = a0
						tmp -= cur
						mem64[stack + frame.v_len] = tmp
						tmp = tt.TOML_KV_INT
						mem64[stack + frame.kind_loc] = tmp
						cur = a0
						goto .emit_scalar
					end
					if cb == 46 then
						a0 += 1
						a1 = a0
						while a0 <u lim do
							cb = mem8[a0]
							cb -= 48
							if cb >u 9 then
								break
							end
							a0 += 1
						end
						if a0 >u a1 then
							if a0 >=u lim then
								mem64[stack + frame.v_ptr] = cur
								tmp = a0
								tmp -= cur
								mem64[stack + frame.v_len] = tmp
								tmp = tt.TOML_KV_FLOAT
								mem64[stack + frame.kind_loc] = tmp
								cur = a0
								goto .emit_scalar
							end
							cb = mem8[a0]
							tmp = mem8[lut + cb]
							tmp &= 2
							if tmp ~= 0 then
								mem64[stack + frame.v_ptr] = cur
								tmp = a0
								tmp -= cur
								mem64[stack + frame.v_len] = tmp
								tmp = tt.TOML_KV_FLOAT
								mem64[stack + frame.kind_loc] = tmp
								cur = a0
								goto .emit_scalar
							end
						end
					end
				end
			end

			// Scalar fallback: signed/radix/underscore/19-digit int, exp/inf/nan float, datetime
			mem64[stack + frame.v_ptr] = cur
			a0 = cur
			a1 = lim
			addr_stack @a2, frame.v_fl
			invoke _toml_doc_scan_val_scalar
			if r0 == 0 then
				goto .fail
			end
			tmp = r0
			cb = mem64[stack + frame.v_ptr]
			tmp -= cb
			mem64[stack + frame.v_len] = tmp
			mem64[stack + frame.kind_loc] = r1
			cur = r0

			.emit_scalar:
			tmp = mem64[stack + frame.cap_loc]
			if cnt >=u tmp then
				goto .fail
			end
			a0 = cnt
			a0 <<= 5
			a0 += toks
			tmp = mem64[stack + frame.kind_loc]
			mem8[a0 + tt.TomlToken.kind] = tmp
			tmp = mem64[stack + frame.k_fl]
			cb = mem64[stack + frame.v_fl]
			tmp |= cb
			mem8[a0 + tt.TomlToken.flags] = tmp
			tmp = 0
			mem16[a0 + tt.TomlToken._pad] = tmp
			a1 = mem64[stack + frame.cur_par]
			mem32[a0 + tt.TomlToken.parent] = a1
			tmp = -1
			mem32[a0 + tt.TomlToken.next_sibling] = tmp
			tmp = mem64[stack + frame.ln_loc]
			mem32[a0 + tt.TomlToken.line] = tmp
			cb >>= 8
			if cb ~= 0 then
				tmp += cb
				mem64[stack + frame.ln_loc] = tmp
			end
			cb = mem64[stack + frame.src_loc]
			tmp = mem64[stack + frame.k_ptr]
			if tmp >=u cb then
				tmp -= cb
			else
				tmp = 0
			end
			mem32[a0 + tt.TomlToken.key_off] = tmp
			tmp = mem64[stack + frame.k_len]
			mem32[a0 + tt.TomlToken.key_len] = tmp
			tmp = mem64[stack + frame.v_ptr]
			tmp -= cb
			mem32[a0 + tt.TomlToken.val_off] = tmp
			tmp = mem64[stack + frame.v_len]
			mem32[a0 + tt.TomlToken.val_len] = tmp

			a2 = mem64[stack + frame.last_sib]
			if a2 >=s 0 then
				a2 <<= 5
				a2 += toks
				mem32[a2 + tt.TomlToken.next_sibling] = cnt
			end
			mem64[stack + frame.last_sib] = cnt
			if a1 <s 0 then
				mem64[stack + frame.root_last] = cnt
			end
			cnt += 1

			// Post-scalar delimiter or EOL
			tmp = mem64[stack + frame.depth_loc]
			if tmp ~= 0 then
				if cur <u lim then
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 2
					if tmp == 0 then
						goto .fail
					end
				end
				tmp = 1
				mem64[stack + frame.exp_sep] = tmp
				goto .main_lp
			end

			.consume_eol:
			a1 = mem64[stack + frame.ln_loc]
			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 10 then
						cur += 1
						a1 += 1
						mem64[stack + frame.ln_loc] = a1
						goto .main_lp
					when 32, 9 then
						cur += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .fail
						end
						cur += 1
						a1 += 1
						mem64[stack + frame.ln_loc] = a1
						goto .main_lp
					when 35 then
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 4
							if tmp == 0 then
								cur += 1
								continue
							end
							if cb == 10 then
								cur += 1
								a1 += 1
								mem64[stack + frame.ln_loc] = a1
								goto .main_lp
							elseif cb == 13 then
								cur += 1
								if cur >=u lim then
									goto .fail
								end
								cb = mem8[cur]
								if cb ~= 10 then
									goto .fail
								end
								cur += 1
								a1 += 1
								mem64[stack + frame.ln_loc] = a1
								goto .main_lp
							else
								goto .fail
							end
						end
						mem64[stack + frame.ln_loc] = a1
						goto .main_lp
					else
						goto .fail
				end
			end
			mem64[stack + frame.ln_loc] = a1
			goto .main_lp

			// ---- Inside Container (ARRAY or INLINE_TABLE; zero depth cap!) ----
			.in_container:
			a0 = mem64[stack + frame.cur_par]
			a0 <<= 5
			a0 += toks
			cb = mem8[a0 + tt.TomlToken.kind]
			if cb == tt.TOML_INLINE_TABLE_BEGIN then
				goto .in_itbl
			end

			// Inside ARRAY [...]
			a1 = mem64[stack + frame.ln_loc]
			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 32, 9 then
						cur += 1
					when 10 then
						cur += 1
						a1 += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .fail
						end
						cur += 1
						a1 += 1
					when 35 then
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 4
							if tmp == 0 then
								cur += 1
								continue
							end
							if cb == 10 then
								cur += 1
								a1 += 1
								break
							elseif cb == 13 then
								cur += 1
								if cur >=u lim then
									goto .fail
								end
								cb = mem8[cur]
								if cb ~= 10 then
									goto .fail
								end
								cur += 1
								a1 += 1
								break
							else
								goto .fail
							end
						end
					else
						break
				end
			end
			mem64[stack + frame.ln_loc] = a1
			if cur >=u lim then
				goto .fail
			end
			cb = mem8[cur]
			if cb == 93 then
				goto .close_cont
			end
			tmp = mem64[stack + frame.exp_sep]
			if tmp ~= 0 then
				if cb ~= 44 then
					goto .fail
				end
				cur += 1
				a1 = mem64[stack + frame.ln_loc]
				while cur <u lim do
					cb = mem8[cur]
					match cb
						when 32, 9 then
							cur += 1
						when 10 then
							cur += 1
							a1 += 1
						when 13 then
							cur += 1
							if cur >=u lim then
								goto .fail
							end
							cb = mem8[cur]
							if cb ~= 10 then
								goto .fail
							end
							cur += 1
							a1 += 1
						when 35 then
							cur += 1
							while cur <u lim do
								cb = mem8[cur]
								tmp = mem8[lut + cb]
								tmp &= 4
								if tmp == 0 then
									cur += 1
									continue
								end
								if cb == 10 then
									cur += 1
									a1 += 1
									break
								elseif cb == 13 then
									cur += 1
									if cur >=u lim then
										goto .fail
									end
									cb = mem8[cur]
									if cb ~= 10 then
										goto .fail
									end
									cur += 1
									a1 += 1
									break
								else
									goto .fail
								end
							end
						else
							break
					end
				end
				mem64[stack + frame.ln_loc] = a1
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb == 93 then
					goto .close_cont
				end
				tmp = 0
				mem64[stack + frame.exp_sep] = tmp
			end
			tmp = 0
			mem64[stack + frame.k_ptr] = tmp
			mem64[stack + frame.k_len] = tmp
			mem64[stack + frame.k_fl] = tmp
			goto .parse_val

			// Inside INLINE TABLE { ... }
			.in_itbl:
			while cur <u lim do
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 8
				if tmp == 0 then
					break
				end
				cur += 1
			end
			if cur >=u lim then
				goto .fail
			end
			cb = mem8[cur]
			if cb == 125 then
				goto .close_cont
			end
			tmp = mem64[stack + frame.exp_sep]
			if tmp ~= 0 then
				if cb ~= 44 then
					goto .fail
				end
				cur += 1
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb == 125 then
					goto .fail
				end
				tmp = 0
				mem64[stack + frame.exp_sep] = tmp
			end
			goto .parse_kv

			.close_cont:
			cur += 1
			a0 = mem64[stack + frame.cur_par]
			a1 = a0
			a1 <<= 5
			a1 += toks
			tmp:32 = mem32[a1 + tt.TomlToken.parent]
			tmp = sext32(tmp)
			mem64[stack + frame.cur_par] = tmp
			mem64[stack + frame.last_sib] = a0
			tmp = mem64[stack + frame.depth_loc]
			tmp -= 1
			mem64[stack + frame.depth_loc] = tmp
			if tmp == 0 then
				goto .consume_eol
			end
			tmp = 1
			mem64[stack + frame.exp_sep] = tmp
			goto .main_lp

			.eof:
			a0 = mem64[stack + frame.out_loc]
			tmp = mem64[stack + frame.src_loc]
			mem64[a0 + tt.TomlDoc.src] = tmp
			tmp = mem64[stack + frame.len_loc]
			mem64[a0 + tt.TomlDoc.len] = tmp
			mem64[a0 + tt.TomlDoc.tokens] = toks
			mem32[a0 + tt.TomlDoc.count] = cnt
			tmp = mem64[stack + frame.cap_loc]
			mem32[a0 + tt.TomlDoc.cap] = tmp
			r0 = 1
			goto .done

			.fail:
			r0 = 0
			.done:
		end
		ret
	end

// validate(src: arg0, len: arg1) -> 1 if valid TOML v1.0 + UTF-8, else 0 (0 heap memory!)
validate:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, depth @ abi.s2, exp_sep @ abi.s3, lut @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		if a1 == 0 then
			r0 = 1
			ret
		end
		if a0 == 0 then
			r0 = 0
			ret
		end

		// 256-byte bitset on stack = 2048 container nesting levels, 0 heap memory!
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stk: u8[256]), align 16
			cur = a0
			lim = a0
			lim += a1
			invoke ev._toml_validate_utf8_scalar
			if r0 == 0 then
				goto .fail
			end
			addr.near @lut, _toml_lut_doc
			depth = 0
			exp_sep = 0

			.v_lp:
			if depth ~= 0 then
				goto .v_cont
			end
			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 32, 9, 10 then
						cur += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .fail
						end
						cur += 1
					when 35 then
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 4
							if tmp == 0 then
								cur += 1
								continue
							end
							if cb == 10 then
								cur += 1
								break
							elseif cb == 13 then
								cur += 1
								if cur >=u lim then
									goto .fail
								end
								cb = mem8[cur]
								if cb ~= 10 then
									goto .fail
								end
								cur += 1
								break
							else
								goto .fail
							end
						end
					else
						break
				end
			end
			if cur >=u lim then
				r0 = 1
				goto .done
			end

			cb = mem8[cur]
			if cb == 91 then
				cur += 1
				a3 = 0
				if cur <u lim then
					cb = mem8[cur]
					if cb == 91 then
						cur += 1
						a3 = 1
					end
				end
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				a0 = cur
				a1 = lim
				a2 = 0
				// Save a3 in exp_sep (0 at depth 0)
				exp_sep = a3
				invoke _toml_doc_scan_key_slow
				if r0 == 0 then
					goto .fail
				end
				cur = r0
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb ~= 93 then
					goto .fail
				end
				cur += 1
				if exp_sep ~= 0 then
					exp_sep = 0
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb ~= 93 then
						goto .fail
					end
					cur += 1
				end
				goto .v_eol
			end

			.v_kv:
			a2 = cur
			cb = mem8[cur]
			tmp = mem8[lut + cb]
			tmp &= 1
			if tmp ~= 0 then
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 1
					if tmp == 0 then
						break
					end
					cur += 1
				end
				a0 = cur
				while a0 <u lim do
					cb = mem8[a0]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					a0 += 1
				end
				if a0 >=u lim then
					goto .fail
				end
				cb = mem8[a0]
				if cb == 61 then
					cur = a0
					cur += 1
					goto .v_after_eq
				elseif cb == 46 then
					a0 = a2
					a1 = lim
					a2 = 0
					invoke _toml_doc_scan_key_slow
					if r0 == 0 then
						goto .fail
					end
					cur = r0
				else
					goto .fail
				end
			else
				a0 = cur
				a1 = lim
				a2 = 0
				invoke _toml_doc_scan_key_slow
				if r0 == 0 then
					goto .fail
				end
				cur = r0
			end
			while cur <u lim do
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 8
				if tmp == 0 then
					break
				end
				cur += 1
			end
			if cur >=u lim then
				goto .fail
			end
			cb = mem8[cur]
			if cb ~= 61 then
				goto .fail
			end
			cur += 1

			.v_after_eq:
			while cur <u lim do
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 8
				if tmp == 0 then
					break
				end
				cur += 1
			end
			if cur >=u lim then
				goto .fail
			end

			.v_val:
			cb = mem8[cur]
			if cb == 34 then
				tmp = cur
				tmp += 2
				if tmp <u lim then
					a0 = mem8[cur + 1]
					if a0 == 34 then
						a0 = mem8[cur + 2]
						if a0 == 34 then
							a0 = cur
							a1 = lim
							a2 = 0
							a3 = 0
							invoke _toml_doc_scan_ml_str
							if r0 == 0 then
								goto .fail
							end
							cur = r0
							goto .v_post_scalar
						end
					end
				end
				cur += 1
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 64
					if tmp == 0 then
						cur += 1
						continue
					end
					if cb == 34 then
						cur += 1
						goto .v_post_scalar
					elseif cb == 92 then
						cur += 1
						a0 = cur
						a1 = lim
						a2 = 0
						invoke ev._toml_scan_basic_esc
						if r0 == 0 then
							goto .fail
						end
						cur = r0
					else
						goto .fail
					end
				end
				goto .fail
			end

			if cb == 39 then
				tmp = cur
				tmp += 2
				if tmp <u lim then
					a0 = mem8[cur + 1]
					if a0 == 39 then
						a0 = mem8[cur + 2]
						if a0 == 39 then
							a0 = cur
							a1 = lim
							a2 = 1
							a3 = 0
							invoke _toml_doc_scan_ml_str
							if r0 == 0 then
								goto .fail
							end
							cur = r0
							goto .v_post_scalar
						end
					end
				end
				cur += 1
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 128
					if tmp == 0 then
						cur += 1
						continue
					end
					if cb == 39 then
						cur += 1
						goto .v_post_scalar
					else
						goto .fail
					end
				end
				goto .fail
			end

			if cb == 91 then
				if depth >=u 2048 then
					goto .fail
				end
				cur += 1
				// Clear bit depth in stk
				a0 = depth
				a0 >>= 3
				a1 = depth
				a1 &= 7
				a2 = 1
				a2 <<= a1
				a2 = ~a2
				addr_stack @a3, frame.stk
				cb = mem8[a3 + a0]
				cb &= a2
				mem8[a3 + a0] = cb
				depth += 1
				exp_sep = 0
				goto .v_lp
			end
			if cb == 123 then
				if depth >=u 2048 then
					goto .fail
				end
				cur += 1
				// Set bit depth in stk
				a0 = depth
				a0 >>= 3
				a1 = depth
				a1 &= 7
				a2 = 1
				a2 <<= a1
				addr_stack @a3, frame.stk
				cb = mem8[a3 + a0]
				cb |= a2
				mem8[a3 + a0] = cb
				depth += 1
				exp_sep = 0
				goto .v_lp
			end

			a0 = cur
			a1 = lim
			a2 = 0
			invoke _toml_doc_scan_val_scalar
			if r0 == 0 then
				goto .fail
			end
			cur = r0

			.v_post_scalar:
			if depth ~= 0 then
				if cur <u lim then
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 2
					if tmp == 0 then
						goto .fail
					end
				end
				exp_sep = 1
				goto .v_lp
			end

			.v_eol:
			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 10 then
						cur += 1
						goto .v_lp
					when 32, 9 then
						cur += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .fail
						end
						cur += 1
						goto .v_lp
					when 35 then
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 4
							if tmp == 0 then
								cur += 1
								continue
							end
							if cb == 10 then
								cur += 1
								goto .v_lp
							elseif cb == 13 then
								cur += 1
								if cur >=u lim then
									goto .fail
								end
								cb = mem8[cur]
								if cb ~= 10 then
									goto .fail
								end
								cur += 1
								goto .v_lp
							else
								goto .fail
							end
						end
						goto .v_lp
					else
						goto .fail
				end
			end
			goto .v_lp

			.v_cont:
			a0 = depth
			a0 -= 1
			a1 = a0
			a1 >>= 3
			a2 = a0
			a2 &= 7
			addr_stack @a3, frame.stk
			cb = mem8[a3 + a1]
			cb >>= a2
			cb &= 1
			if cb ~= 0 then
				// Inline table
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 8
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb == 125 then
					cur += 1
					depth -= 1
					if depth == 0 then
						goto .v_eol
					end
					exp_sep = 1
					goto .v_lp
				end
				if exp_sep ~= 0 then
					if cb ~= 44 then
						goto .fail
					end
					cur += 1
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 8
						if tmp == 0 then
							break
						end
						cur += 1
					end
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb == 125 then
						goto .fail
					end
					exp_sep = 0
				end
				goto .v_kv
			end

			// Array
			while cur <u lim do
				cb = mem8[cur]
				match cb
					when 32, 9, 10 then
						cur += 1
					when 13 then
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb ~= 10 then
							goto .fail
						end
						cur += 1
					when 35 then
						cur += 1
						while cur <u lim do
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 4
							if tmp == 0 then
								cur += 1
								continue
							end
							if cb == 10 then
								cur += 1
								break
							elseif cb == 13 then
								cur += 1
								if cur >=u lim then
									goto .fail
								end
								cb = mem8[cur]
								if cb ~= 10 then
									goto .fail
								end
								cur += 1
								break
							else
								goto .fail
							end
						end
					else
						break
				end
			end
			if cur >=u lim then
				goto .fail
			end
			cb = mem8[cur]
			if cb == 93 then
				cur += 1
				depth -= 1
				if depth == 0 then
					goto .v_eol
				end
				exp_sep = 1
				goto .v_lp
			end
			if exp_sep ~= 0 then
				if cb ~= 44 then
					goto .fail
				end
				cur += 1
				while cur <u lim do
					cb = mem8[cur]
					match cb
						when 32, 9, 10 then
							cur += 1
						when 13 then
							cur += 1
							if cur >=u lim then
								goto .fail
							end
							cb = mem8[cur]
							if cb ~= 10 then
								goto .fail
							end
							cur += 1
						when 35 then
							cur += 1
							while cur <u lim do
								cb = mem8[cur]
								tmp = mem8[lut + cb]
								tmp &= 4
								if tmp == 0 then
									cur += 1
									continue
								end
								if cb == 10 then
									cur += 1
									break
								elseif cb == 13 then
									cur += 1
									if cur >=u lim then
										goto .fail
									end
									cb = mem8[cur]
									if cb ~= 10 then
										goto .fail
									end
									cur += 1
									break
								else
									goto .fail
								end
							end
						else
							break
					end
				end
				if cur >=u lim then
					goto .fail
				end
				cb = mem8[cur]
				if cb == 93 then
					cur += 1
					depth -= 1
					if depth == 0 then
						goto .v_eol
					end
					exp_sep = 1
					goto .v_lp
				end
				exp_sep = 0
			end
			goto .v_val

			.fail:
			r0 = 0
			.done:
		end
		ret
	end

// first_child(doc: arg0, tok_idx: arg1) -> child index (i64) or -1
first_child:
	do
		let doc @ abi.arg0, idx @ abi.arg1
		let toks @ abi.arg2, cnt @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let res @ abi.ret0

		if doc == 0 then
			res = -1
			ret
		end
		idx:32 := idx:32
		cnt:32 = mem32[doc + tt.TomlDoc.count]
		if idx >=u cnt then
			res = -1
			ret
		end
		toks = mem64[doc + tt.TomlDoc.tokens]
		t0 = idx
		t0 <<= 5
		t0 += toks
		t1 = mem8[t0 + tt.TomlToken.kind]
		match t1
			when tt.TOML_TABLE, tt.TOML_ARRAY_TABLE, tt.TOML_ARRAY_BEGIN, tt.TOML_INLINE_TABLE_BEGIN then
				t0 = idx
				t0 += 1
				if t0 >=u cnt then
					res = -1
					ret
				end
				t1 = t0
				t1 <<= 5
				t1 += toks
				t1:32 = mem32[t1 + tt.TomlToken.parent]
				t1 = sext32(t1)
				if t1 == idx then
					res := t0
					ret
				end
		end
		res = -1
		ret
	end

// next_sibling(doc: arg0, tok_idx: arg1) -> sibling index (i64) or -1
next_sibling:
	do
		let doc @ abi.arg0, idx @ abi.arg1
		let toks @ abi.arg2, cnt @ abi.arg3
		let t0 @ abi.t0
		let res @ abi.ret0

		if doc == 0 then
			res = -1
			ret
		end
		idx:32 := idx:32
		cnt:32 = mem32[doc + tt.TomlDoc.count]
		if idx >=u cnt then
			res = -1
			ret
		end
		toks = mem64[doc + tt.TomlDoc.tokens]
		t0 = idx
		t0 <<= 5
		t0 += toks
		res:32 = mem32[t0 + tt.TomlToken.next_sibling]
		res = sext32(res)
		ret
	end

// table_get(doc: arg0, tbl_idx: arg1, key_ptr: arg2, key_len: arg3) -> token index (i64) or -1
// tbl_idx == -1 searches root-level keys and table headers!
table_get:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let src @ abi.s0, toks @ abi.s1, kptr @ abi.s2, klen @ abi.s3, idx @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1

		if a0 == 0 then
			r0 = -1
			ret
		end
		if a3 >u 0 then
			if a2 == 0 then
				r0 = -1
				ret
			end
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			src = mem64[a0 + tt.TomlDoc.src]
			toks = mem64[a0 + tt.TomlDoc.tokens]
			kptr = a2
			klen = a3
			a1 = sext32(a1)
			t0:32 = mem32[a0 + tt.TomlDoc.count]
			if t0 == 0 then
				r0 = -1
				goto .done
			end
			t1 = -1
			if a1 == t1 then
				idx = 0
			elseif a1 <s 0 then
				r0 = -1
				goto .done
			else
				if a1 >=u t0 then
					r0 = -1
					goto .done
				end
				invoke first_child
				if r0 <s 0 then
					goto .done
				end
				idx = r0
			end

			while idx >=s 0 do
				a0 = idx
				a0 <<= 5
				a0 += toks
				t0:32 = mem32[a0 + tt.TomlToken.key_len]
				if t0 == klen then
					a1:32 = mem32[a0 + tt.TomlToken.key_off]
					a1 += src
					a2 = 0
					a3 = 1
					while a2 <u klen do
						t0 = mem8[a1 + a2]
						t1 = mem8[kptr + a2]
						if t0 ~= t1 then
							a3 = 0
							break
						end
						a2 += 1
					end
					if a3 ~= 0 then
						r0 = idx
						goto .done
					end
				end
				idx:32 = mem32[a0 + tt.TomlToken.next_sibling]
				idx = sext32(idx)
			end
			r0 = -1
			.done:
		end
		ret
	end

// as_i64(doc: arg0, tok_idx: arg1) -> (val: ret0, ok: ret1)
as_i64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, acc @ abi.s2, neg @ abi.s3, fl @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		a1:32 := a1:32
		tmp:32 = mem32[a0 + tt.TomlDoc.count]
		if a1 >=u tmp then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			a2 = mem64[a0 + tt.TomlDoc.tokens]
			a1 <<= 5
			a2 += a1
			cb = mem8[a2 + tt.TomlToken.kind]
			if cb ~= tt.TOML_KV_INT then
				goto .fail
			end
			fl = mem8[a2 + tt.TomlToken.flags]
			cur = mem64[a0 + tt.TomlDoc.src]
			tmp:32 = mem32[a2 + tt.TomlToken.val_off]
			cur += tmp
			lim:32 = mem32[a2 + tt.TomlToken.val_len]
			lim += cur
			if cur >=u lim then
				goto .fail
			end

			acc = 0
			neg = 0
			tmp = fl
			tmp &= (tt.TOML_FLAG_HEX_INT | tt.TOML_FLAG_OCT_INT | tt.TOML_FLAG_BIN_INT)
			if tmp ~= 0 then
				a1 = lim
				a1 -= cur
				if a1 <u 2 then
					goto .fail
				end
				cur += 2
				addr.near @a0, ev._toml_lut_hex
				if tmp == tt.TOML_FLAG_HEX_INT then
					while cur <u lim do
						cb = mem8[cur]
						cur += 1
						if cb == 95 then
							continue
						end
						cb = mem8[a0 + cb]
						if cb >=u 16 then
							goto .fail
						end
						a1 = acc
						a1 >>= 60
						if a1 ~= 0 then
							goto .fail
						end
						acc <<= 4
						acc |= cb
						neg += 1
					end
				elseif tmp == tt.TOML_FLAG_OCT_INT then
					while cur <u lim do
						cb = mem8[cur]
						cur += 1
						if cb == 95 then
							continue
						end
						cb -= 48
						if cb >=u 8 then
							goto .fail
						end
						a1 = acc
						a1 >>= 61
						if a1 ~= 0 then
							goto .fail
						end
						acc <<= 3
						acc |= cb
						neg += 1
					end
				else
					while cur <u lim do
						cb = mem8[cur]
						cur += 1
						if cb == 95 then
							continue
						end
						cb -= 48
						if cb >=u 2 then
							goto .fail
						end
						a1 = acc
						a1 >>= 63
						if a1 ~= 0 then
							goto .fail
						end
						acc <<= 1
						acc |= cb
						neg += 1
					end
				end
				if neg == 0 then
					goto .fail
				end
				if acc <s 0 then
					goto .fail
				end
				r0 = acc
				r1 = 1
				goto .done
			end

			cb = mem8[cur]
			if cb == 45 then
				neg = 1
				cur += 1
			elseif cb == 43 then
				cur += 1
			end
			while cur <u lim do
				cb = mem8[cur]
				cur += 1
				if cb == 95 then
					continue
				end
				cb -= 48
				tmp = acc
				acc <<= 3
				tmp <<= 1
				acc += tmp
				acc += cb
			end
			if neg ~= 0 then
				acc = -acc
			end
			r0 = acc
			r1 = 1
			goto .done

			.fail:
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

// as_f64_bits(doc: arg0, tok_idx: arg1) -> (f64_bits: ret0, ok: ret1)
// Uses prs.scale_f64_bits for exact Clinger + Eisel-Lemire + BigInt IEEE-754 rounding!
as_f64_bits:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, mant @ abi.s2, dec_exp @ abi.s3, sig_d @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		a1:32 := a1:32
		tmp:32 = mem32[a0 + tt.TomlDoc.count]
		if a1 >=u tmp then
			r0 = 0
			r1 = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(neg_loc: u64), align 16
			a2 = mem64[a0 + tt.TomlDoc.tokens]
			a1 <<= 5
			a2 += a1
			cb = mem8[a2 + tt.TomlToken.kind]
			if cb ~= tt.TOML_KV_FLOAT then
				goto .fail
			end
			cur = mem64[a0 + tt.TomlDoc.src]
			tmp:32 = mem32[a2 + tt.TomlToken.val_off]
			cur += tmp
			lim:32 = mem32[a2 + tt.TomlToken.val_len]
			lim += cur
			if cur >=u lim then
				goto .fail
			end

			tmp = 0
			cb = mem8[cur]
			if cb == 45 then
				tmp = 1
				cur += 1
			elseif cb == 43 then
				cur += 1
			end
			mem64[stack + frame.neg_loc] = tmp
			if cur >=u lim then
				goto .fail
			end

			cb = mem8[cur]
			if cb == 105 then
				movi @r0, 0x7ff0000000000000
				if tmp ~= 0 then
					movi @a1, 0x8000000000000000
					r0 |= a1
				end
				r1 = 1
				goto .done
			end
			if cb == 110 then
				movi @r0, 0x7ff8000000000000
				if tmp ~= 0 then
					movi @a1, 0x8000000000000000
					r0 |= a1
				end
				r1 = 1
				goto .done
			end

			mant = 0
			dec_exp = 0
			sig_d = 0
			// Integer digits
			while cur <u lim do
				cb = mem8[cur]
				if cb == 95 then
					cur += 1
					continue
				end
				cb -= 48
				if cb >u 9 then
					break
				end
				if sig_d == 0 then
					if cb ~= 0 then
						mant = cb
						sig_d = 1
					end
				elseif sig_d <u 19 then
					tmp = mant
					mant <<= 3
					tmp <<= 1
					mant += tmp
					mant += cb
					sig_d += 1
				else
					tmp = 10000
					if dec_exp <s tmp then
						dec_exp += 1
					end
				end
				cur += 1
			end

			// Fractional digits
			if cur <u lim then
				cb = mem8[cur]
				if cb == 46 then
					cur += 1
					while cur <u lim do
						cb = mem8[cur]
						if cb == 95 then
							cur += 1
							continue
						end
						cb -= 48
						if cb >u 9 then
							break
						end
						if sig_d == 0 then
							if cb == 0 then
								tmp = -10000
								if dec_exp >s tmp then
									dec_exp -= 1
								end
							else
								mant = cb
								sig_d = 1
								dec_exp -= 1
							end
						elseif sig_d <u 19 then
							tmp = mant
							mant <<= 3
							tmp <<= 1
							mant += tmp
							mant += cb
							sig_d += 1
							dec_exp -= 1
						end
						cur += 1
					end
				end
			end

			// Exponent digits
			if cur <u lim then
				cb = mem8[cur]
				a2 = 0
				if cb == 101 then
					a2 = 1
				elseif cb == 69 then
					a2 = 1
				end
				if a2 ~= 0 then
					cur += 1
					if cur >=u lim then
						goto .fail
					end
					a3 = 0
					cb = mem8[cur]
					if cb == 45 then
						a3 = 1
						cur += 1
					elseif cb == 43 then
						cur += 1
					end
					if cur >=u lim then
						goto .fail
					end
					a1 = 0
					while cur <u lim do
						cb = mem8[cur]
						if cb == 95 then
							cur += 1
							continue
						end
						cb -= 48
						if cb >u 9 then
							break
						end
						tmp = 10000
						if a1 <u tmp then
							tmp = a1
							a1 <<= 3
							tmp <<= 1
							a1 += tmp
							a1 += cb
						end
						cur += 1
					end
					if a3 ~= 0 then
						a1 = -a1
					end
					dec_exp += a1
				end
			end

			a0 = mant
			a1 = dec_exp
			a2 = mem64[stack + frame.neg_loc]
			invoke prs.scale_f64_bits
			r1 = 1
			goto .done

			.fail:
			r0 = 0
			r1 = 0
			.done:
		end
		ret
	end

// as_bool(doc: arg0, tok_idx: arg1) -> (val: ret0, ok: ret1)
as_bool:
	do
		let doc @ abi.arg0, idx @ abi.arg1
		let toks @ abi.arg2, src @ abi.arg3
		let t0 @ abi.t0
		let r0 @ abi.ret0, r1 @ abi.ret1

		if doc == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		idx:32 := idx:32
		t0:32 = mem32[doc + tt.TomlDoc.count]
		if idx >=u t0 then
			r0 = 0
			r1 = 0
			ret
		end
		toks = mem64[doc + tt.TomlDoc.tokens]
		t0 = idx
		t0 <<= 5
		toks += t0
		t0 = mem8[toks + tt.TomlToken.kind]
		if t0 ~= tt.TOML_KV_BOOL then
			r0 = 0
			r1 = 0
			ret
		end
		src = mem64[doc + tt.TomlDoc.src]
		t0:32 = mem32[toks + tt.TomlToken.val_off]
		t0 = mem8[src + t0]
		if t0 == 116 then
			r0 = 1
			r1 = 1
			ret
		elseif t0 == 102 then
			r0 = 0
			r1 = 1
			ret
		end
		r0 = 0
		r1 = 0
		ret
	end

// as_datetime(doc: arg0, tok_idx: arg1, out: arg2) -> bool
as_datetime:
	do
		let doc @ abi.arg0, idx @ abi.arg1, out @ abi.arg2
		let toks @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0

		if doc == 0 then
			r0 = 0
			ret
		end
		if out == 0 then
			r0 = 0
			ret
		end
		idx:32 := idx:32
		t0:32 = mem32[doc + tt.TomlDoc.count]
		if idx >=u t0 then
			r0 = 0
			ret
		end
		toks = mem64[doc + tt.TomlDoc.tokens]
		t0 = idx
		t0 <<= 5
		toks += t0
		t0 = mem8[toks + tt.TomlToken.kind]
		if t0 <u tt.TOML_KV_OFFSET_DT then
			r0 = 0
			ret
		end
		if t0 >u tt.TOML_KV_LOCAL_TIME then
			r0 = 0
			ret
		end
		t0 = mem64[doc + tt.TomlDoc.src]
		t1:32 = mem32[toks + tt.TomlToken.val_off]
		t0 += t1
		idx:32 = mem32[toks + tt.TomlToken.val_len]
		doc := t0
		tail_invoke ev.parse_datetime
	end

// unescape_tok(doc: arg0, tok_idx: arg1, dst: arg2, cap: arg3) -> (written: ret0, ok: ret1)
// O(1) fast 8-byte memcpy when (flags & tt.TOML_FLAG_ESCAPED) == 0!
unescape_tok:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if a0 == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		a1:32 := a1:32
		t0:32 = mem32[a0 + tt.TomlDoc.count]
		if a1 >=u t0 then
			r0 = 0
			r1 = 0
			ret
		end
		t1 = mem64[a0 + tt.TomlDoc.tokens]
		t0 = a1
		t0 <<= 5
		t1 += t0
		t0 = mem8[t1 + tt.TomlToken.kind]
		if t0 ~= tt.TOML_KV_STR then
			r0 = 0
			r1 = 0
			ret
		end
		t0 = mem64[a0 + tt.TomlDoc.src]
		a0:32 = mem32[t1 + tt.TomlToken.val_off]
		a0 += t0
		a1:32 = mem32[t1 + tt.TomlToken.val_len]
		t0 = mem8[t1 + tt.TomlToken.flags]
		t0 &= tt.TOML_FLAG_ESCAPED
		if t0 ~= 0 then
			tail_invoke ev.unescape
		end
		// Fast clean memcpy!
		if a1 >u a3 then
			r0 = 0
			r1 = 0
			ret
		end
		if a1 == 0 then
			r0 = 0
			r1 = 1
			ret
		end
		if a2 == 0 then
			r0 = 0
			r1 = 0
			ret
		end
		t1 = a1
		while a1 >=u 8 do
			t0 = mem64[a0]
			mem64[a2] = t0
			a0 += 8
			a2 += 8
			a1 -= 8
		end
		while a1 >u 0 do
			t0 = mem8[a0]
			mem8[a2] = t0
			a0 += 1
			a2 += 1
			a1 -= 1
		end
		r0 := t1
		r1 = 1
		ret
	end

// index_structural(src: arg0, len: arg1, out_idx: arg2, out_cap: arg3) -> count (>=0), -1 overflow/arg, -2 unclosed string
// Scalar Stage-1 TOML structural indexer (exact parity with _simd and _avx2).
index_structural:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let src @ abi.s0, slen @ abi.s1, out @ abi.s2, cap @ abi.s3, cnt @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

		if a1 == 0 then
			r0 = 0
			ret
		end
		if a0 == 0 then
			r0 = -1
			ret
		end
		movi @tmp, 0xffffffff
		if a1 >u tmp then
			r0 = -1
			ret
		end
		if a2 == 0 then
			if a3 >u 0 then
				r0 = -1
				ret
			end
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			src = a0
			slen = a1
			out = a2
			cap = a3
			cnt = 0
			a0 = 0  // pos
			a1 = 0  // state: 0=norm, 1=comment, 2=basic_str, 3=ml_basic, 4=lit_str, 5=ml_lit

			while a0 <u slen do
				cb = mem8[src + a0]
				match a1
					when 0 then
						match cb
							when 91, 93, 123, 125, 61, 44, 10 then
								if cnt >=u cap then
									r0 = -1
									goto .done
								end
								tmp = cnt
								tmp <<= 2
								mem32[out + tmp] = a0
								cnt += 1
								a0 += 1
							when 35 then
								a1 = 1
								a0 += 1
							when 34 then
								if cnt >=u cap then
									r0 = -1
									goto .done
								end
								tmp = cnt
								tmp <<= 2
								mem32[out + tmp] = a0
								cnt += 1
								tmp = a0
								tmp += 2
								if tmp <u slen then
									tmp = src
									tmp += a0
									a2 = mem8[tmp + 1]
									if a2 == 34 then
										a2 = mem8[tmp + 2]
										if a2 == 34 then
											a1 = 3
											a0 += 3
											continue
										end
									end
								end
								a1 = 2
								a0 += 1
							when 39 then
								if cnt >=u cap then
									r0 = -1
									goto .done
								end
								tmp = cnt
								tmp <<= 2
								mem32[out + tmp] = a0
								cnt += 1
								tmp = a0
								tmp += 2
								if tmp <u slen then
									tmp = src
									tmp += a0
									a2 = mem8[tmp + 1]
									if a2 == 39 then
										a2 = mem8[tmp + 2]
										if a2 == 39 then
											a1 = 5
											a0 += 3
											continue
										end
									end
								end
								a1 = 4
								a0 += 1
							else
								a0 += 1
						end
					when 1 then
						if cb == 10 then
							if cnt >=u cap then
								r0 = -1
								goto .done
							end
							tmp = cnt
							tmp <<= 2
							mem32[out + tmp] = a0
							cnt += 1
							a1 = 0
						end
						a0 += 1
					when 2 then
						if cb == 92 then
							a0 += 2
						elseif cb == 34 then
							a1 = 0
							a0 += 1
						else
							a0 += 1
						end
					when 3 then
						if cb == 92 then
							a0 += 2
						elseif cb == 34 then
							a2 = 0
							tmp = a0
							while tmp <u slen do
								cb = mem8[src + tmp]
								if cb ~= 34 then
									break
								end
								a2 += 1
								tmp += 1
							end
							if a2 >=u 3 then
								if a2 >u 5 then
									r0 = -2
									goto .done
								end
								a1 = 0
							end
							a0 += a2
						else
							a0 += 1
						end
					when 4 then
						if cb == 39 then
							a1 = 0
						end
						a0 += 1
					else
						if cb == 39 then
							a2 = 0
							tmp = a0
							while tmp <u slen do
								cb = mem8[src + tmp]
								if cb ~= 39 then
									break
								end
								a2 += 1
								tmp += 1
							end
							if a2 >=u 3 then
								if a2 >u 5 then
									r0 = -2
									goto .done
								end
								a1 = 0
							end
							a0 += a2
						else
							a0 += 1
						end
				end
			end

			if a1 >=u 2 then
				r0 = -2
				goto .done
			end
			r0 = cnt
			.done:
		end
		ret
	end
end
