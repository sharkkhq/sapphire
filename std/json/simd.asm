// std/json/simd.asm — Layer 1: JSON SIMD & AVX2 fast-path scanners and validators
// Dependencies: std/json/types.asm, std/json/parse.asm, std/scan.asm, std/mem.asm

module_version 1, 0, 0

import "types.asm" as jt
import "parse.asm" as jp


// ============================================================================
// Opt-in SIMD JSON Stage-1 Structural Indexer, Fast Writer & Validator
// Regions:
//   - text_simd : json_index_structural (scalar), json_index_structural_simd (SSE2/NEON),
//                 writer_string_simd, validate_simd
//   - text_avx2 : (x86-64 only) json_index_structural_avx2, writer_string_avx2, validate_avx2
// Dependencies: Layer 1 only (std/scan.asm, std/mem.asm). Emits 0 bytes on import.
// ============================================================================

if_abi none
else

	import "std/scan.asm" as jscan
	import "std/mem.asm" as jmem

	// hydro: function json_index_structural(src: *const u8, len: usize, out_idx: *u32, out_cap: usize): i64
	contract json_index_structural
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 128
		stack_net 0
	end

	contract _jval_utf8_step
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	contract _jval_scan_number
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 64
		stack_net 0
	end

	if_arch aarch64
		// hydro: function json_index_structural_simd(src: *const u8, len: usize, out_idx: *u32, out_cap: usize): i64
		contract json_index_structural_simd
			inputs    x0, x1, x2, x3
			outputs   x0
			clobbers  x1..x17, v0..v7, v16..v23, flags
			stack_max 256
			stack_net 0
		end

		contract _jval_scan_string_simd
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile_gp, v0..v6, flags
			stack_max 192
			stack_net 0
		end

		// hydro: function writer_string_simd(w: *JsonWriter, ptr: *const u8, len: usize): bool
		contract writer_string_simd
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, v0..v6, flags
			stack_max 192
			stack_net 0
		end

		// hydro: function validate_simd(src: *const u8, len: usize): bool
		contract validate_simd
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile_gp, v0..v6, flags
			stack_max 384
			stack_net 0
		end
	elseif_arch x86_64
		if_abi win64_x64
			contract _sysv_json_index_structural_simd
				inputs    rdi, rsi, rdx, rcx
				outputs   rax
				clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
				stack_max 256
				stack_net 0
			end

			// hydro: function json_index_structural_simd(src: *const u8, len: usize, out_idx: *u32, out_cap: usize): i64
			contract json_index_structural_simd
				inputs    rcx, rdx, r8, r9
				outputs   rax
				clobbers  rcx, rdx, r8..r11, xmm0..xmm5, flags
				stack_max 320
				stack_net 0
			end

			contract _sysv_json_index_structural_avx2
				inputs    rdi, rsi, rdx, rcx
				outputs   rax
				clobbers  rcx, rdx, rsi, rdi, r8..r11, ymm0..ymm5, flags
				stack_max 256
				stack_net 0
			end

			// hydro: function json_index_structural_avx2(src: *const u8, len: usize, out_idx: *u32, out_cap: usize): i64
			contract json_index_structural_avx2
				inputs    rcx, rdx, r8, r9
				outputs   rax
				clobbers  rcx, rdx, r8..r11, ymm0..ymm5, flags
				stack_max 320
				stack_net 0
			end
		else
			// hydro: function json_index_structural_simd(src: *const u8, len: usize, out_idx: *u32, out_cap: usize): i64
			contract json_index_structural_simd
				inputs    rdi, rsi, rdx, rcx
				outputs   rax
				clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
				stack_max 256
				stack_net 0
			end

			// hydro: function json_index_structural_avx2(src: *const u8, len: usize, out_idx: *u32, out_cap: usize): i64
			contract json_index_structural_avx2
				inputs    rdi, rsi, rdx, rcx
				outputs   rax
				clobbers  rcx, rdx, rsi, rdi, r8..r11, ymm0..ymm5, flags
				stack_max 256
				stack_net 0
			end
		end

		contract _jval_scan_string_simd
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 224
			stack_net 0
		end

		// hydro: function writer_string_simd(w: *JsonWriter, ptr: *const u8, len: usize): bool
		contract writer_string_simd
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 224
			stack_net 0
		end

		// hydro: function validate_simd(src: *const u8, len: usize): bool
		contract validate_simd
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 416
			stack_net 0
		end

		contract _jval_scan_string_avx2
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile_gp, ymm0..ymm5, flags
			stack_max 224
			stack_net 0
		end

		// hydro: function writer_string_avx2(w: *JsonWriter, ptr: *const u8, len: usize): bool
		contract writer_string_avx2
			inputs    abi.arg0, abi.arg1, abi.arg2
			outputs   abi.ret0
			clobbers  abi.volatile_gp, ymm0..ymm5, flags
			stack_max 224
			stack_net 0
		end

		// hydro: function validate_avx2(src: *const u8, len: usize): bool
		contract validate_avx2
			inputs    abi.arg0, abi.arg1
			outputs   abi.ret0
			clobbers  abi.volatile_gp, ymm0..ymm5, flags
			stack_max 416
			stack_net 0
		end
	end

	region text_simd, align=16

	align 16
	_jsimd_hex_lc: byte "0123456789abcdef"

	// json_index_structural(arg0=src, arg1=len, arg2=out_idx, arg3=out_cap) -> ret0=count (>=0), -1 overflow/arg, -2 unclosed string
	align 4
	json_index_structural: // advise:ignore prefix-stutter
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let r0 @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let src_s @ abi.s0, len_s @ abi.s1, out_s @ abi.s2, cap_s @ abi.s3, cnt_s @ abi.s4
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(in_str: u64, esc: u64, prev_sc: u64, idx: u64), align 16
				src_s := a0
				len_s := a1
				out_s := a2
				cap_s := a3
				if len_s == 0 then
					r0 = 0
					goto .done
				end
				if src_s == 0 then
					r0 = -1
					goto .done
				end
				movi @t0, 0xffffffff
				if len_s >u t0 then
					r0 = -1
					goto .done
				end
				if out_s == 0 then
					if cap_s >u 0 then
						r0 = -1
						goto .done
					end
				end
				cnt_s = 0
				t0 = 0
				mem64[stack + frame.in_str] = t0
				mem64[stack + frame.esc] = t0
				mem64[stack + frame.prev_sc] = t0
				mem64[stack + frame.idx] = t0
				.lp:
				t0 = mem64[stack + frame.idx]
				if t0 >=u len_s then
					goto .eof
				end
				a0 = mem8[src_s + t0]
				// was_esc in a1
				a1 = mem64[stack + frame.esc]
				// next esc = (c == '\\' && was_esc == 0) ? 1 : 0
				t1 = 0
				if a0 == '\\' then
					if a1 == 0 then
						t1 = 1
					end
				end
				mem64[stack + frame.esc] = t1
				// is_qt = (c == '"' && was_esc == 0) ? 1 : 0 in a2
				a2 = 0
				if a0 == '"' then
					if a1 == 0 then
						a2 = 1
					end
				end
				a3 = mem64[stack + frame.in_str]
				if a3 ~= 0 then
					if a2 ~= 0 then
						t1 = 0
						mem64[stack + frame.in_str] = t1
					end
					t1 = 0
					mem64[stack + frame.prev_sc] = t1
					goto .next_ch
				end
				// Outside string
				if a2 ~= 0 then
					t1 = 1
					mem64[stack + frame.in_str] = t1
					t1 = 0
					mem64[stack + frame.prev_sc] = t1
					if cnt_s >=u cap_s then
						r0 = -1
						goto .done
					end
					t1 := cnt_s
					t1 <<= 2
					mem32[out_s + t1] = t0:32
					cnt_s += 1
					goto .next_ch
				end
				// Check structural op: { } [ ] : ,
				t1 := a0
				t1 |= 0x20
				if t1 == 0x7b then
					goto .emit_op
				end
				if t1 == 0x7d then
					goto .emit_op
				end
				if a0 == ':' then
					goto .emit_op
				end
				if a0 == ',' then
					goto .emit_op
				end
				// Check whitespace: 0x20, 0x09, 0x0a, 0x0d
				if a0 == 0x20 then
					t1 = 0
					mem64[stack + frame.prev_sc] = t1
					goto .next_ch
				end
				if a0 == 0x09 then
					t1 = 0
					mem64[stack + frame.prev_sc] = t1
					goto .next_ch
				end
				if a0 == 0x0a then
					t1 = 0
					mem64[stack + frame.prev_sc] = t1
					goto .next_ch
				end
				if a0 == 0x0d then
					t1 = 0
					mem64[stack + frame.prev_sc] = t1
					goto .next_ch
				end
				// Primitive byte
				a1 = mem64[stack + frame.prev_sc]
				if a1 == 0 then
					if cnt_s >=u cap_s then
						r0 = -1
						goto .done
					end
					t1 := cnt_s
					t1 <<= 2
					mem32[out_s + t1] = t0:32
					cnt_s += 1
					t1 = 1
					mem64[stack + frame.prev_sc] = t1
				end
				goto .next_ch
				.emit_op:
				t1 = 0
				mem64[stack + frame.prev_sc] = t1
				if cnt_s >=u cap_s then
					r0 = -1
					goto .done
				end
				t1 := cnt_s
				t1 <<= 2
				mem32[out_s + t1] = t0:32
				cnt_s += 1
				.next_ch:
				t0 += 1
				mem64[stack + frame.idx] = t0
				goto .lp
				.eof:
				a3 = mem64[stack + frame.in_str]
				if a3 ~= 0 then
					r0 = -2
					goto .done
				end
				r0 := cnt_s
				.done:
			end
			ret
		end

	if_arch aarch64
		align 16
		_js_bitmask_16:
			byte 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80
			byte 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80

			// json_index_structural_simd(x0=src, x1=len, x2=out_idx, x3=out_cap) -> x0=count (>=0), -1 overflow/arg, -2 unclosed string
			// NEON 64-byte Stage-1 structural indexer (4x16B -> addp 64-bit masks -> carry-propagating backslash + prefix-XOR string mask).
			align 4
		json_index_structural_simd: // advise:ignore prefix-stutter
			frame save x19..x27, locals(pad: u8[64], prev_esc: u64, prev_str: u64, prev_sc: u64), align 16
				cbz x1, .ret_zero
				cbz x0, .ret_err
				movi x9, 0xffffffff
				cmp x1, x9
				b.hi .ret_err
				cbnz x2, .args_ok
				cbnz x3, .ret_err
			.args_ok:
				mov x19, x0                 // src
				mov x20, x1                 // len
				mov x21, x2                 // out_idx
				mov x22, x3                 // out_cap
				mov x23, 0                  // base offset
				mov x24, 0                  // count
				str xzr, [sp, frame.prev_esc]
				str xzr, [sp, frame.prev_str]
				str xzr, [sp, frame.prev_sc]

				// Preload NEON constants into v16..v23 (caller-saved on all AArch64 ABIs!)
				adr x9, _js_bitmask_16
				ldr q16, [x9]               // v16 = bitmask
				mov w9, 0x5c
				dup v17.16b, w9             // v17 = '\'
				mov w9, 0x22
				dup v18.16b, w9             // v18 = '"'
				mov w9, 0x20
				dup v19.16b, w9             // v19 = ' ' (also | 0x20 mask!)
				mov w9, 0x09
				dup v20.16b, w9             // v20 = '\t'
				mov w9, 0x0a
				dup v21.16b, w9             // v21 = '\n'
				mov w9, 0x0d
				dup v22.16b, w9             // v22 = '\r'

			.blk_lp:
				cmp x23, x20
				b.hs .eof
				sub x9, x20, x23            // rem
				cmp x9, 64
				b.lo .partial_blk
				add x25, x19, x23           // blk_ptr = src + base
				b .do_64
			.partial_blk:
				// Copy rem bytes into stack pad[0..rem) and pad rem..63 with 0x20 (' ')
				add x25, sp, frame.pad
				add x10, x19, x23
				mov x11, 0
			.cp_lp:
				cmp x11, x9
				b.hs .pad_sp
				ldrb w12, [x10, x11]
				strb w12, [x25, x11]
				add x11, x11, 1
				b .cp_lp
			.pad_sp:
				mov w12, 0x20
			.ps_lp:
				cmp x11, 64
				b.hs .do_64
				strb w12, [x25, x11]
				add x11, x11, 1
				b .ps_lp

			.do_64:
				ldp q0, q1, [x25]
				ldp q2, q3, [x25, 32]

				// 1) bs mask ('\\') -> x8
				cmeq v4.16b, v0.16b, v17.16b
				cmeq v5.16b, v1.16b, v17.16b
				cmeq v6.16b, v2.16b, v17.16b
				cmeq v7.16b, v3.16b, v17.16b
				and v4.16b, v4.16b, v16.16b
				and v5.16b, v5.16b, v16.16b
				and v6.16b, v6.16b, v16.16b
				and v7.16b, v7.16b, v16.16b
				addp v4.16b, v4.16b, v5.16b
				addp v6.16b, v6.16b, v7.16b
				addp v4.16b, v4.16b, v6.16b
				addp v4.16b, v4.16b, v4.16b
				umov x8, v4.d[0]

				// 2) qt mask ('"') -> x9
				cmeq v4.16b, v0.16b, v18.16b
				cmeq v5.16b, v1.16b, v18.16b
				cmeq v6.16b, v2.16b, v18.16b
				cmeq v7.16b, v3.16b, v18.16b
				and v4.16b, v4.16b, v16.16b
				and v5.16b, v5.16b, v16.16b
				and v6.16b, v6.16b, v16.16b
				and v7.16b, v7.16b, v16.16b
				addp v4.16b, v4.16b, v5.16b
				addp v6.16b, v6.16b, v7.16b
				addp v4.16b, v4.16b, v6.16b
				addp v4.16b, v4.16b, v4.16b
				umov x9, v4.d[0]

				// 3) ws mask (' ', '\t', '\n', '\r') -> x10
				cmeq v4.16b, v0.16b, v19.16b
				cmeq v23.16b, v0.16b, v20.16b
				orr v4.16b, v4.16b, v23.16b
				cmeq v23.16b, v0.16b, v21.16b
				orr v4.16b, v4.16b, v23.16b
				cmeq v23.16b, v0.16b, v22.16b
				orr v4.16b, v4.16b, v23.16b

				cmeq v5.16b, v1.16b, v19.16b
				cmeq v23.16b, v1.16b, v20.16b
				orr v5.16b, v5.16b, v23.16b
				cmeq v23.16b, v1.16b, v21.16b
				orr v5.16b, v5.16b, v23.16b
				cmeq v23.16b, v1.16b, v22.16b
				orr v5.16b, v5.16b, v23.16b

				cmeq v6.16b, v2.16b, v19.16b
				cmeq v23.16b, v2.16b, v20.16b
				orr v6.16b, v6.16b, v23.16b
				cmeq v23.16b, v2.16b, v21.16b
				orr v6.16b, v6.16b, v23.16b
				cmeq v23.16b, v2.16b, v22.16b
				orr v6.16b, v6.16b, v23.16b

				cmeq v7.16b, v3.16b, v19.16b
				cmeq v23.16b, v3.16b, v20.16b
				orr v7.16b, v7.16b, v23.16b
				cmeq v23.16b, v3.16b, v21.16b
				orr v7.16b, v7.16b, v23.16b
				cmeq v23.16b, v3.16b, v22.16b
				orr v7.16b, v7.16b, v23.16b

				and v4.16b, v4.16b, v16.16b
				and v5.16b, v5.16b, v16.16b
				and v6.16b, v6.16b, v16.16b
				and v7.16b, v7.16b, v16.16b
				addp v4.16b, v4.16b, v5.16b
				addp v6.16b, v6.16b, v7.16b
				addp v4.16b, v4.16b, v6.16b
				addp v4.16b, v4.16b, v4.16b
				umov x10, v4.d[0]

				// 4) struct_op mask ({ } [ ] : ,) -> x11
				// Use v23 as temp constant for 0x7b, 0x7d, 0x3a, 0x2c
				mov w12, 0x7b
				dup v23.16b, w12
				orr v4.16b, v0.16b, v19.16b
				cmeq v4.16b, v4.16b, v23.16b
				orr v5.16b, v1.16b, v19.16b
				cmeq v5.16b, v5.16b, v23.16b
				orr v6.16b, v2.16b, v19.16b
				cmeq v6.16b, v6.16b, v23.16b
				orr v7.16b, v3.16b, v19.16b
				cmeq v7.16b, v7.16b, v23.16b

				mov w12, 0x7d
				dup v23.16b, w12
				orr v0.16b, v0.16b, v19.16b
				// Note: ':' (0x3a) | 0x20 == 0x3a, ',' (0x2c) | 0x20 == 0x2c!
				// Wait: 0x1a | 0x20 == 0x3a, 0x0c | 0x20 == 0x2c, so compare original v0..v3 for ':' and ','!
				// Reload v0..v3? No! Keep v0..v3 untouched by using v23 for orr!
				// Re-load v0..v3 cleanly (already L1-hot in 2 cycles)
				ldp q0, q1, [x25]
				ldp q2, q3, [x25, 32]
				orr v23.16b, v0.16b, v19.16b
				mov w12, 0x7d
				dup v0.16b, w12
				cmeq v23.16b, v23.16b, v0.16b
				orr v4.16b, v4.16b, v23.16b
				orr v23.16b, v1.16b, v19.16b
				cmeq v23.16b, v23.16b, v0.16b
				orr v5.16b, v5.16b, v23.16b
				orr v23.16b, v2.16b, v19.16b
				cmeq v23.16b, v23.16b, v0.16b
				orr v6.16b, v6.16b, v23.16b
				orr v23.16b, v3.16b, v19.16b
				cmeq v23.16b, v23.16b, v0.16b
				orr v7.16b, v7.16b, v23.16b

				ldp q0, q1, [x25]
				ldp q2, q3, [x25, 32]
				mov w12, 0x3a
				dup v23.16b, w12
				cmeq v23.16b, v0.16b, v23.16b
				orr v4.16b, v4.16b, v23.16b
				dup v23.16b, w12
				cmeq v23.16b, v1.16b, v23.16b
				orr v5.16b, v5.16b, v23.16b
				dup v23.16b, w12
				cmeq v23.16b, v2.16b, v23.16b
				orr v6.16b, v6.16b, v23.16b
				dup v23.16b, w12
				cmeq v23.16b, v3.16b, v23.16b
				orr v7.16b, v7.16b, v23.16b

				mov w12, 0x2c
				dup v23.16b, w12
				cmeq v0.16b, v0.16b, v23.16b
				orr v4.16b, v4.16b, v0.16b
				cmeq v1.16b, v1.16b, v23.16b
				orr v5.16b, v5.16b, v1.16b
				cmeq v2.16b, v2.16b, v23.16b
				orr v6.16b, v6.16b, v2.16b
				cmeq v3.16b, v3.16b, v23.16b
				orr v7.16b, v7.16b, v3.16b

				and v4.16b, v4.16b, v16.16b
				and v5.16b, v5.16b, v16.16b
				and v6.16b, v6.16b, v16.16b
				and v7.16b, v7.16b, v16.16b
				addp v4.16b, v4.16b, v5.16b
				addp v6.16b, v6.16b, v7.16b
				addp v4.16b, v4.16b, v6.16b
				addp v4.16b, v4.16b, v4.16b
				umov x11, v4.d[0]

				// ---- 64-bit Stage-1 Reducer ----
				// Odd-backslash-run carry across 64-byte blocks
				ldr x12, [sp, frame.prev_esc]       // prev_esc (0|1)
				bic x8, x8, x12                     // pe = bs & ~prev_esc
				lsl x13, x8, 1
				bic x13, x8, x13                    // starts = pe & ~(pe << 1)
				movi x14, 0x5555555555555555
				movi x15, 0xaaaaaaaaaaaaaaaa
				and x16, x13, x14                   // even_starts
				and x17, x13, x15                   // odd_starts
				add x26, x8, x16                    // even_end
				eor x26, x26, x8
				and x26, x26, x15                   // even-run escaped
				adds x27, x8, x17                   // odd_end (C flag = next prev_esc!)
				cset x13, cs
				str x13, [sp, frame.prev_esc]
				eor x27, x27, x8
				and x27, x27, x14                   // odd-run escaped
				orr x26, x26, x27
				orr x26, x26, x12                   // escaped

				// Unescaped quotes & prefix-XOR string mask
				bic x9, x9, x26                     // unesc_qt = qt & ~escaped
				mov x12, x9
				eor x12, x12, x12, lsl 1
				eor x12, x12, x12, lsl 2
				eor x12, x12, x12, lsl 4
				eor x12, x12, x12, lsl 8
				eor x12, x12, x12, lsl 16
				eor x12, x12, x12, lsl 32
				ldr x13, [sp, frame.prev_str]
				eor x12, x12, x13                   // in_string = m
				asr x13, x12, 63
				str x13, [sp, frame.prev_str]

				// Structural token mask
				orr x10, x10, x11                   // op_or_ws
				orr x13, x10, x12
				orr x13, x13, x9
				mvn x13, x13                        // scalars = ~(op_or_ws | in_string | unesc_qt)
				ldr x14, [sp, frame.prev_sc]
				orr x14, x14, x13, lsl 1            // prev_scalars_shifted
				lsr x15, x13, 63
				str x15, [sp, frame.prev_sc]
				bic x13, x13, x14                   // prim_starts
				bic x11, x11, x12                   // struct_op & ~in_string
				and x9, x9, x12                     // unesc_qt & in_string
				orr x13, x13, x11
				orr x13, x13, x9                    // structurals!

				// Emit offsets via rbit + clz + blsr
			.emit_lp:
				cbz x13, .next_blk
				cmp x24, x22
				b.hs .ret_err
				rbit x14, x13
				clz x14, x14
				add w15, w23, w14
				str w15, [x21, x24, lsl 2]
				add x24, x24, 1
				sub x14, x13, 1
				and x13, x13, x14
				b .emit_lp

			.next_blk:
				add x23, x23, 64
				b .blk_lp

			.eof:
				ldr x12, [sp, frame.prev_str]
				cbnz x12, .ret_unclosed
				mov x0, x24
				b .done
			.ret_zero:
				mov x0, 0
				b .done
			.ret_err:
				mov x0, -1
				b .done
			.ret_unclosed:
				mov x0, -2
			.done:
			end
			ret

		elseif_arch x86_64
			align 16
		_js_bs_16:   byte 0x5c,0x5c,0x5c,0x5c, 0x5c,0x5c,0x5c,0x5c, 0x5c,0x5c,0x5c,0x5c, 0x5c,0x5c,0x5c,0x5c
		_js_qt_16:   byte 0x22,0x22,0x22,0x22, 0x22,0x22,0x22,0x22, 0x22,0x22,0x22,0x22, 0x22,0x22,0x22,0x22
		_js_ws20_16: byte 0x20,0x20,0x20,0x20, 0x20,0x20,0x20,0x20, 0x20,0x20,0x20,0x20, 0x20,0x20,0x20,0x20
		_js_ws09_16: byte 0x09,0x09,0x09,0x09, 0x09,0x09,0x09,0x09, 0x09,0x09,0x09,0x09, 0x09,0x09,0x09,0x09
		_js_ws0a_16: byte 0x0a,0x0a,0x0a,0x0a, 0x0a,0x0a,0x0a,0x0a, 0x0a,0x0a,0x0a,0x0a, 0x0a,0x0a,0x0a,0x0a
		_js_ws0d_16: byte 0x0d,0x0d,0x0d,0x0d, 0x0d,0x0d,0x0d,0x0d, 0x0d,0x0d,0x0d,0x0d, 0x0d,0x0d,0x0d,0x0d
		_js_lb_16:   byte 0x7b,0x7b,0x7b,0x7b, 0x7b,0x7b,0x7b,0x7b, 0x7b,0x7b,0x7b,0x7b, 0x7b,0x7b,0x7b,0x7b
		_js_rb_16:   byte 0x7d,0x7d,0x7d,0x7d, 0x7d,0x7d,0x7d,0x7d, 0x7d,0x7d,0x7d,0x7d, 0x7d,0x7d,0x7d,0x7d
		_js_col_16:  byte 0x3a,0x3a,0x3a,0x3a, 0x3a,0x3a,0x3a,0x3a, 0x3a,0x3a,0x3a,0x3a, 0x3a,0x3a,0x3a,0x3a
		_js_com_16:  byte 0x2c,0x2c,0x2c,0x2c, 0x2c,0x2c,0x2c,0x2c, 0x2c,0x2c,0x2c,0x2c, 0x2c,0x2c,0x2c,0x2c

		if_abi win64_x64
			align 4
			json_index_structural_simd: // advise:ignore prefix-stutter
				frame save rdi, rsi, align 16
					mov rdi, rcx
					mov rsi, rdx
					mov rdx, r8
					mov rcx, r9
					call _sysv_json_index_structural_simd
				end
				ret
		end

		// json_index_structural_simd(rdi=src, rsi=len, rdx=out_idx, rcx=out_cap) -> rax=count (>=0), -1 overflow/arg, -2 unclosed string
		// SSE2 64-byte Stage-1 structural indexer using ONLY xmm0..xmm5 (win64_x64 XMM6-15 safe!).
		align 4
		if_abi win64_x64
			_sysv_json_index_structural_simd:
			else
			json_index_structural_simd: // advise:ignore prefix-stutter
		end
		frame save rbx, rbp, r12, r13, r14, locals(pad: u8[64], src_p: u64, len_v: u64, cap_v: u64, prev_esc: u64, prev_str: u64, prev_sc: u64), align 16
			test rsi, rsi
			jz .ret_zero
			test rdi, rdi
			jz .ret_err
			mov eax, 0xffffffff
			cmp rsi, rax
			ja .ret_err
			test rdx, rdx
			jnz .args_ok
			test rcx, rcx
			jnz .ret_err
			.args_ok:
				mov [rsp + frame.src_p], rdi
				mov [rsp + frame.len_v], rsi
				mov [rsp + frame.cap_v], rcx
				mov qword [rsp + frame.prev_esc], 0
				mov qword [rsp + frame.prev_str], 0
				mov qword [rsp + frame.prev_sc], 0
				xor ebx, ebx                // base offset
				mov rbp, rdx                // out_idx
				xor r14d, r14d              // count

			.blk_lp:
				mov rax, [rsp + frame.len_v]
				cmp rbx, rax
				jae .eof
				sub rax, rbx                // rem
				cmp rax, 64
				jb .partial_blk
				mov r12, [rsp + frame.src_p]
				add r12, rbx                // blk_ptr = src + base
				jmp .do_64
			.partial_blk:
				lea r12, [rsp + frame.pad]
				mov rdi, [rsp + frame.src_p]
				add rdi, rbx
				xor ecx, ecx
			.cp_lp:
				cmp rcx, rax
				jae .pad_sp
				mov dl, [rdi + rcx]
				mov [r12 + rcx], dl
				add rcx, 1
				jmp .cp_lp
			.pad_sp:
				cmp rcx, 64
				jae .do_64
				mov byte [r12 + rcx], 0x20
				add rcx, 1
				jmp .pad_sp

			.do_64:
				xor r8d, r8d                // bs
				xor r9d, r9d                // qt
				xor r10d, r10d              // ws
				xor r11d, r11d              // op
				xor ecx, ecx                // chunk offset 0, 16, 32, 48
			.c16_lp:
				movdqu xmm0, oword [r12 + rcx]
				// bs
				movdqa xmm1, xmm0
				pcmpeqb xmm1, oword [rip + _js_bs_16]
				pmovmskb eax, xmm1
				shl rax, cl
				or r8, rax
				// qt
				movdqa xmm1, xmm0
				pcmpeqb xmm1, oword [rip + _js_qt_16]
				pmovmskb eax, xmm1
				shl rax, cl
				or r9, rax
				// ws
				movdqa xmm1, xmm0
				pcmpeqb xmm1, oword [rip + _js_ws20_16]
				movdqa xmm2, xmm0
				pcmpeqb xmm2, oword [rip + _js_ws09_16]
				por xmm1, xmm2
				movdqa xmm2, xmm0
				pcmpeqb xmm2, oword [rip + _js_ws0a_16]
				por xmm1, xmm2
				movdqa xmm2, xmm0
				pcmpeqb xmm2, oword [rip + _js_ws0d_16]
				por xmm1, xmm2
				pmovmskb eax, xmm1
				shl rax, cl
				or r10, rax
				// struct_op ({ } [ ] : ,)
				movdqa xmm3, xmm0
				por xmm3, oword [rip + _js_ws20_16]
				movdqa xmm1, xmm3
				pcmpeqb xmm1, oword [rip + _js_lb_16]
				pcmpeqb xmm3, oword [rip + _js_rb_16]
				por xmm1, xmm3
				movdqa xmm2, xmm0
				pcmpeqb xmm2, oword [rip + _js_col_16]
				por xmm1, xmm2
				pcmpeqb xmm0, oword [rip + _js_com_16]
				por xmm1, xmm0
				pmovmskb eax, xmm1
				shl rax, cl
				or r11, rax

				add ecx, 16
				cmp ecx, 64
				jb .c16_lp

				// ---- 64-bit Stage-1 Reducer ----
				mov rdx, [rsp + frame.prev_esc]
				mov rax, rdx
				not rax
				and r8, rax                 // pe = bs & ~prev_esc
				lea rax, [r8 + r8]
				not rax
				and rax, r8                 // starts = pe & ~(pe << 1)
				mov r13, 0x5555555555555555
				mov rcx, rax
				and rcx, r13                // even_starts
				mov rdi, 0xaaaaaaaaaaaaaaaa
				and rdi, rax                // odd_starts
				lea rsi, [r8 + rcx]         // even_end
				xor rsi, r8
				mov rax, 0xaaaaaaaaaaaaaaaa
				and rsi, rax                // even-run escaped
				mov rcx, r8
				add rcx, rdi                // odd_end (CF = next prev_esc!)
				setc al
				movzx eax, al
				mov [rsp + frame.prev_esc], rax
				xor rcx, r8
				and rcx, r13                // odd-run escaped
				or rsi, rcx
				or rsi, rdx                 // escaped

				// Unescaped quotes & prefix-XOR string mask
				not rsi
				and r9, rsi                 // unesc_qt = qt & ~escaped
				mov rax, r9
				lea rcx, [rax + rax]
				xor rax, rcx
				mov rcx, rax
				shl rcx, 2
				xor rax, rcx
				mov rcx, rax
				shl rcx, 4
				xor rax, rcx
				mov rcx, rax
				shl rcx, 8
				xor rax, rcx
				mov rcx, rax
				shl rcx, 16
				xor rax, rcx
				mov rcx, rax
				shl rcx, 32
				xor rax, rcx
				xor rax, [rsp + frame.prev_str] // in_string = m
				mov rcx, rax
				sar rcx, 63
				mov [rsp + frame.prev_str], rcx

				// Structural token mask
				or r10, r11                 // op_or_ws
				mov rcx, r10
				or rcx, rax
				or rcx, r9
				not rcx                     // scalars
				lea rdx, [rcx + rcx]
				or rdx, [rsp + frame.prev_sc]
				mov rsi, rcx
				shr rsi, 63
				mov [rsp + frame.prev_sc], rsi
				not rdx
				and rdx, rcx                // prim_starts
				mov rcx, rax
				not rcx
				and r11, rcx                // struct_op & ~in_string
				and r9, rax                 // unesc_qt & in_string
				or rdx, r11
				or rdx, r9                  // structurals!

				mov r13, [rsp + frame.cap_v]
			.emit_lp:
				test rdx, rdx
				jz .next_blk
				cmp r14, r13
				jae .ret_err
				bsf rax, rdx
				add eax, ebx
				mov [rbp + r14 * 4], eax
				add r14, 1
				lea rcx, [rdx - 1]
				and rdx, rcx
				jmp .emit_lp

			.next_blk:
				add rbx, 64
				jmp .blk_lp

			.eof:
				cmp qword [rsp + frame.prev_str], 0
				jne .ret_unclosed
				mov rax, r14
				jmp .done
			.ret_zero:
				xor eax, eax
				jmp .done
			.ret_err:
				mov rax, -1
				jmp .done
			.ret_unclosed:
				mov rax, -2
			.done:
		end
		ret
	end

	// ---- Portable 6-ABI Helpers for SIMD Writer & Validator ----

	// _jval_utf8_step(arg0=cur, arg1=end) -> ret0=next_ptr (0 on invalid UTF-8)
	// Strictly validates one multi-byte UTF-8 sequence starting at *cur (>= 0x80) per RFC 8259 §8.1.
	align 4
	_jval_utf8_step:
		do
			let cur @ abi.arg0, end_p @ abi.arg1
			let r0 @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let rem @ abi.arg2, ch1 @ abi.arg3
			t0 = mem8[cur]
			if t0 <u 0xc2 then
				r0 = 0
				ret
			end
			rem := end_p
			rem -= cur
			if t0 <u 0xe0 then
				// 2-byte UTF-8: C2..DF 80..BF
				if rem <u 2 then
					r0 = 0
					ret
				end
				ch1 = mem8[cur + 1]
				ch1 &= 0xc0
				if ch1 ~= 0x80 then
					r0 = 0
					ret
				end
				r0 := cur
				r0 += 2
				ret
			end
			if t0 <u 0xf0 then
				// 3-byte UTF-8: E0 A0..BF | ED 80..9F (no surrogates!) | others 80..BF
				if rem <u 3 then
					r0 = 0
					ret
				end
				ch1 = mem8[cur + 1]
				t1 = mem8[cur + 2]
				t1 &= 0xc0
				if t1 ~= 0x80 then
					r0 = 0
					ret
				end
				if t0 == 0xe0 then
					if ch1 <u 0xa0 then
						r0 = 0
						ret
					end
					if ch1 >u 0xbf then
						r0 = 0
						ret
					end
				elseif t0 == 0xed then
					if ch1 <u 0x80 then
						r0 = 0
						ret
					end
					if ch1 >u 0x9f then
						r0 = 0
						ret
					end
				else
					ch1 &= 0xc0
					if ch1 ~= 0x80 then
						r0 = 0
						ret
					end
				end
				r0 := cur
				r0 += 3
				ret
			end
			if t0 >u 0xf4 then
				r0 = 0
				ret
			end
			// 4-byte UTF-8: F0 90..BF | F1..F3 80..BF | F4 80..8F
			if rem <u 4 then
				r0 = 0
				ret
			end
			t1 = mem8[cur + 2]
			t1 &= 0xc0
			if t1 ~= 0x80 then
				r0 = 0
				ret
			end
			t1 = mem8[cur + 3]
			t1 &= 0xc0
			if t1 ~= 0x80 then
				r0 = 0
				ret
			end
			ch1 = mem8[cur + 1]
			if t0 == 0xf0 then
				if ch1 <u 0x90 then
					r0 = 0
					ret
				end
				if ch1 >u 0xbf then
					r0 = 0
					ret
				end
			elseif t0 == 0xf4 then
				if ch1 <u 0x80 then
					r0 = 0
					ret
				end
				if ch1 >u 0x8f then
					r0 = 0
					ret
				end
			else
				ch1 &= 0xc0
				if ch1 ~= 0x80 then
					r0 = 0
					ret
				end
			end
			r0 := cur
			r0 += 4
			ret
		end

	// _jval_scan_number(arg0=cur, arg1=end) -> ret0=next_ptr (0 on fail)
	// Strict RFC 8259 §6 number scanner (self-contained for text_simd / text_avx2).
	align 4
	_jval_scan_number:
		do
			let p @ abi.arg0, end_p @ abi.arg1
			let r0 @ abi.ret0
			let c @ abi.t0, d @ abi.t1
			if p >=u end_p then
				r0 = 0
				ret
			end
			c = mem8[p]
			if c == '-' then
				p += 1
				if p >=u end_p then
					r0 = 0
					ret
				end
				c = mem8[p]
			end
			if c == '0' then
				p += 1
				if p >=u end_p then
					r0 := p
					ret
				end
				c = mem8[p]
				d := c
				d -= '0'
				if d <=u 9 then
					r0 = 0
					ret
				end
			else
				d := c
				d -= '1'
				if d >u 8 then
					r0 = 0
					ret
				end
				p += 1
				while p <u end_p do
					c = mem8[p]
					d := c
					d -= '0'
					if d >u 9 then
						break
					end
					p += 1
				end
			end
			if p <u end_p then
				c = mem8[p]
				if c == '.' then
					p += 1
					if p >=u end_p then
						r0 = 0
						ret
					end
					c = mem8[p]
					d := c
					d -= '0'
					if d >u 9 then
						r0 = 0
						ret
					end
					p += 1
					while p <u end_p do
						c = mem8[p]
						d := c
						d -= '0'
						if d >u 9 then
							break
						end
						p += 1
					end
				end
			end
			if p <u end_p then
				c = mem8[p]
				c |= 0x20
				if c == 'e' then
					p += 1
					if p >=u end_p then
						r0 = 0
						ret
					end
					c = mem8[p]
					if c == '+' then
						p += 1
					elseif c == '-' then
						p += 1
					end
					if p >=u end_p then
						r0 = 0
						ret
					end
					c = mem8[p]
					d := c
					d -= '0'
					if d >u 9 then
						r0 = 0
						ret
					end
					p += 1
					while p <u end_p do
						c = mem8[p]
						d := c
						d -= '0'
						if d >u 9 then
							break
						end
						p += 1
					end
				end
			end
			r0 := p
			ret
		end

	// _jval_scan_string_simd(arg0=cur_at_quote, arg1=end) -> ret0=after_quote (0 on fail)
	// Uses jscan.scan_json_str_simd + 8-byte SWAR high-bit check so invalid UTF-8 is strictly rejected!
	align 4
	_jval_scan_string_simd:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let r0 @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let cur @ abi.s0, end_p @ abi.s1, run_end @ abi.s2, hi_mask @ abi.s3, p @ abi.s4
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				cur := a0
				end_p := a1
				if cur >=u end_p then
					r0 = 0
					goto .done
				end
				t0 = mem8[cur]
				if t0 ~= '"' then
					r0 = 0
					goto .done
				end
				cur += 1
				movi @hi_mask, 0x8080808080808080
				.lp:
				if cur >=u end_p then
					r0 = 0
					goto .done
				end
				a0 := cur
				a1 := end_p
				a1 -= cur
				invoke jscan.scan_json_str_simd
				// Verify [cur .. cur + r0) for any non-ASCII byte (>= 0x80) via 8B SWAR
				p := cur
				run_end := cur
				run_end += r0
				.swar_lp:
				t0 := run_end
				t0 -= p
				if t0 <u 8 then
					goto .tail_chk
				end
				t1 = mem64[p]
				t1 &= hi_mask
				if t1 ~= 0 then
					goto .utf8_slow
				end
				p += 8
				goto .swar_lp
				.tail_chk:
				while p <u run_end do
					t0 = mem8[p]
					if t0 >=u 0x80 then
						goto .utf8_slow
					end
					p += 1
				end
				cur := run_end
				goto .at_stop
				.utf8_slow:
				// Validate every byte in [p .. run_end) strictly
				while p <u run_end do
					t0 = mem8[p]
					if t0 <u 0x80 then
						p += 1
					else
						a0 := p
						a1 := run_end
						invoke _jval_utf8_step
						if r0 == 0 then
							goto .done
						end
						p := r0
					end
				end
				cur := run_end
				.at_stop:
				if cur >=u end_p then
					r0 = 0
					goto .done
				end
				t0 = mem8[cur]
				if t0 == '"' then
					r0 := cur
					r0 += 1
					goto .done
				end
				if t0 <u 0x20 then
					r0 = 0
					goto .done
				end
				// Must be '\' escape
				cur += 1
				if cur >=u end_p then
					r0 = 0
					goto .done
				end
				t0 = mem8[cur]
				cur += 1
				if t0 == '"' then
					goto .lp
				end
				if t0 == '\\' then
					goto .lp
				end
				if t0 == '/' then
					goto .lp
				end
				if t0 == 'b' then
					goto .lp
				end
				if t0 == 'f' then
					goto .lp
				end
				if t0 == 'n' then
					goto .lp
				end
				if t0 == 'r' then
					goto .lp
				end
				if t0 == 't' then
					goto .lp
				end
				if t0 ~= 'u' then
					r0 = 0
					goto .done
				end
				t0 := end_p
				t0 -= cur
				if t0 <u 4 then
					r0 = 0
					goto .done
				end
				p = 0
				while p <u 4 do
					t0 = mem8[cur + p]
					t1 := t0
					t1 -= '0'
					if t1 >u 9 then
						t0 |= 0x20
						t0 -= 'a'
						if t0 >u 5 then
							r0 = 0
							goto .done
						end
					end
					p += 1
				end
				cur += 4
				goto .lp
				.done:
			end
			ret
		end

	// writer_string_simd(arg0=JsonWriter*, arg1=ptr, arg2=len) -> ret0=1 ok / 0 fail (atomic)
	// SIMD-accelerated JSON string serializer using scan_json_str_simd + mem.copy for unescaped runs!
	align 4
	writer_string_simd:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let r0 @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let w_s @ abi.s0, src_s @ abi.s1, len_s @ abi.s2, cur_s @ abi.s3, off_s @ abi.s4
			if a0 == 0 then
				r0 = 0
				ret
			end
			t0:32 = mem32[a0 + jt.JsonWriter.err]
			if t0 ~= 0 then
				r0 = 0
				ret
			end
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saved_len: u64, cap_v: u64, buf_p: u64), align 16
				w_s := a0
				src_s := a1
				len_s := a2
				if len_s >u 0 then
					if src_s == 0 then
						goto .ovf_no_rb
					end
				end
				cur_s = mem64[w_s + jt.JsonWriter.len]
				mem64[stack + frame.saved_len] = cur_s
				t0 = mem64[w_s + jt.JsonWriter.cap]
				mem64[stack + frame.cap_v] = t0
				t1 = mem64[w_s + jt.JsonWriter.buf]
				if t1 == 0 then
					goto .ovf
				end
				mem64[stack + frame.buf_p] = t1
				if cur_s >u t0 then
					goto .ovf
				end

				// Structural comma/indent prefix when depth > 0 and after_key == 0
				a0:32 = mem32[w_s + jt.JsonWriter.pad0]
				a1 := a0
				a1 &= 0x3f
				if a1 ~= 0 then
					a2 := a0
					a2 &= 0x80
					if a2 == 0 then
						a2 := a0
						a2 &= 0x40
						if a2 ~= 0 then
							t0 = mem64[stack + frame.cap_v]
							if cur_s >=u t0 then
								goto .ovf
							end
							t1 = mem64[stack + frame.buf_p]
							t0 = ','
							mem8[t1 + cur_s] = t0
							cur_s += 1
						end
						a2 := a0
						a2 >>= 8
						a2 &= 0xf
						if a2 ~= 0 then
							t0 = mem64[stack + frame.cap_v]
							if cur_s >=u t0 then
								goto .ovf
							end
							t1 = mem64[stack + frame.buf_p]
							t0 = 10
							mem8[t1 + cur_s] = t0
							cur_s += 1
							a2 *= a1
							while a2 >u 0 do
								t0 = mem64[stack + frame.cap_v]
								if cur_s >=u t0 then
									goto .ovf
								end
								t1 = mem64[stack + frame.buf_p]
								t0 = ' '
								mem8[t1 + cur_s] = t0
								cur_s += 1
								a2 -= 1
							end
						end
					end
				end

				// Opening '"'
				t0 = mem64[stack + frame.cap_v]
				if cur_s >=u t0 then
					goto .ovf
				end
				t1 = mem64[stack + frame.buf_p]
				t0 = '"'
				mem8[t1 + cur_s] = t0
				cur_s += 1

				off_s = 0
				.lp:
				if off_s >=u len_s then
					goto .close_q
				end
				a0 := src_s
				a0 += off_s
				a1 := len_s
				a1 -= off_s
				invoke jscan.scan_json_str_simd
				if r0 >u 0 then
					t0 = mem64[stack + frame.cap_v]
					t0 -= cur_s
					if r0 >u t0 then
						goto .ovf
					end
					a2 := r0
					a0 = mem64[stack + frame.buf_p]
					a0 += cur_s
					a1 := src_s
					a1 += off_s
					cur_s += a2
					off_s += a2
					invoke jmem.copy
				end
				if off_s >=u len_s then
					goto .close_q
				end
				// Escape single special byte at src_s[off_s]
				a0 = mem8[src_s + off_s]
				off_s += 1
				a1 = 0
				if a0 == '"' then
					a1 = '"'
				elseif a0 == '\\' then
					a1 = '\\'
				elseif a0 == 8 then
					a1 = 'b'
				elseif a0 == 12 then
					a1 = 'f'
				elseif a0 == 10 then
					a1 = 'n'
				elseif a0 == 13 then
					a1 = 'r'
				elseif a0 == 9 then
					a1 = 't'
				end
				if a1 ~= 0 then
					t0 = mem64[stack + frame.cap_v]
					t0 -= cur_s
					if t0 <u 2 then
						goto .ovf
					end
					t1 = mem64[stack + frame.buf_p]
					t0 = '\\'
					mem8[t1 + cur_s] = t0
					cur_s += 1
					mem8[t1 + cur_s] = a1
					cur_s += 1
					goto .lp
				end
				// Control byte < 0x20 -> \u00XX (6 bytes)
				t0 = mem64[stack + frame.cap_v]
				t0 -= cur_s
				if t0 <u 6 then
					goto .ovf
				end
				t1 = mem64[stack + frame.buf_p]
				t1 += cur_s
				a1 = '\\'
				mem8[t1 + 0] = a1
				a1 = 'u'
				mem8[t1 + 1] = a1
				a1 = '0'
				mem8[t1 + 2] = a1
				mem8[t1 + 3] = a1
				addr @a2, _jsimd_hex_lc
				t0 := a0
				t0 >>= 4
				t0 = mem8[a2 + t0]
				mem8[t1 + 4] = t0
				t0 := a0
				t0 &= 15
				t0 = mem8[a2 + t0]
				mem8[t1 + 5] = t0
				cur_s += 6
				goto .lp

				.close_q:
				t0 = mem64[stack + frame.cap_v]
				if cur_s >=u t0 then
					goto .ovf
				end
				t1 = mem64[stack + frame.buf_p]
				t0 = '"'
				mem8[t1 + cur_s] = t0
				cur_s += 1
				mem64[w_s + jt.JsonWriter.len] = cur_s
				t0:32 = mem32[w_s + jt.JsonWriter.pad0]
				t1 := t0
				t1 &= 0x3f
				if t1 ~= 0 then
					t0 &= 0xffffffffffffff7f
					t0 |= 0x40
					mem32[w_s + jt.JsonWriter.pad0] = t0:32
				end
				r0 = 1
				goto .done

				.ovf:
				t0 = mem64[stack + frame.saved_len]
				mem64[w_s + jt.JsonWriter.len] = t0
				.ovf_no_rb:
				t0 = 1
				mem32[w_s + jt.JsonWriter.err] = t0:32
				r0 = 0
				.done:
			end
			ret
		end

	// validate_simd(arg0=src, arg1=len) -> ret0=1 valid RFC 8259 JSON / 0 invalid
	// Fast SIMD RFC 8259 validator using skip_json_ws_simd + _jval_scan_string_simd.
	align 4
	validate_simd:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let r0 @ abi.ret0
			let t0 @ abi.t0, t1 @ abi.t1
			let cur @ abi.s0, end_p @ abi.s1, depth @ abi.s2, stk_p @ abi.s3
			if a0 == 0 then
				r0 = 0
				ret
			end
			if a1 == 0 then
				r0 = 0
				ret
			end
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(stk: u8[64]), align 16
				cur := a0
				end_p := a0
				end_p += a1
				depth = 0
				addr_stack @stk_p, frame.stk

				.expect_val:
				a0 := cur
				a1 := end_p
				a1 -= cur
				invoke jscan.skip_json_ws_simd
				cur += r0
				if cur >=u end_p then
					goto .bad
				end
				t0 = mem8[cur]
				if t0 == '{' then
					goto .open_obj
				end
				if t0 == '[' then
					goto .open_arr
				end
				if t0 == '"' then
					a0 := cur
					a1 := end_p
					invoke _jval_scan_string_simd
					if r0 == 0 then
						goto .bad
					end
					cur := r0
					goto .after_val
				end
				if t0 == 't' then
					t1 := end_p
					t1 -= cur
					if t1 <u 4 then
						goto .bad
					end
					t1 = mem8[cur + 1]
					if t1 ~= 'r' then
						goto .bad
					end
					t1 = mem8[cur + 2]
					if t1 ~= 'u' then
						goto .bad
					end
					t1 = mem8[cur + 3]
					if t1 ~= 'e' then
						goto .bad
					end
					cur += 4
					goto .after_val
				end
				if t0 == 'f' then
					t1 := end_p
					t1 -= cur
					if t1 <u 5 then
						goto .bad
					end
					t1 = mem8[cur + 1]
					if t1 ~= 'a' then
						goto .bad
					end
					t1 = mem8[cur + 2]
					if t1 ~= 'l' then
						goto .bad
					end
					t1 = mem8[cur + 3]
					if t1 ~= 's' then
						goto .bad
					end
					t1 = mem8[cur + 4]
					if t1 ~= 'e' then
						goto .bad
					end
					cur += 5
					goto .after_val
				end
				if t0 == 'n' then
					t1 := end_p
					t1 -= cur
					if t1 <u 4 then
						goto .bad
					end
					t1 = mem8[cur + 1]
					if t1 ~= 'u' then
						goto .bad
					end
					t1 = mem8[cur + 2]
					if t1 ~= 'l' then
						goto .bad
					end
					t1 = mem8[cur + 3]
					if t1 ~= 'l' then
						goto .bad
					end
					cur += 4
					goto .after_val
				end
				a0 := cur
				a1 := end_p
				invoke _jval_scan_number
				if r0 == 0 then
					goto .bad
				end
				cur := r0
				goto .after_val

				.open_arr:
				if depth >=u jt.JSON_MAX_DEPTH then
					goto .bad
				end
				t0 = 0
				mem8[stk_p + depth] = t0
				depth += 1
				cur += 1
				a0 := cur
				a1 := end_p
				a1 -= cur
				invoke jscan.skip_json_ws_simd
				cur += r0
				if cur >=u end_p then
					goto .bad
				end
				t0 = mem8[cur]
				if t0 ~= ']' then
					goto .expect_val
				end
				cur += 1
				depth -= 1
				goto .after_val

				.open_obj:
				if depth >=u jt.JSON_MAX_DEPTH then
					goto .bad
				end
				t0 = 1
				mem8[stk_p + depth] = t0
				depth += 1
				cur += 1
				a0 := cur
				a1 := end_p
				a1 -= cur
				invoke jscan.skip_json_ws_simd
				cur += r0
				if cur >=u end_p then
					goto .bad
				end
				t0 = mem8[cur]
				if t0 ~= '}' then
					goto .expect_key
				end
				cur += 1
				depth -= 1
				goto .after_val

				.expect_key:
				a0 := cur
				a1 := end_p
				invoke _jval_scan_string_simd
				if r0 == 0 then
					goto .bad
				end
				cur := r0
				a0 := cur
				a1 := end_p
				a1 -= cur
				invoke jscan.skip_json_ws_simd
				cur += r0
				if cur >=u end_p then
					goto .bad
				end
				t0 = mem8[cur]
				if t0 ~= ':' then
					goto .bad
				end
				cur += 1
				goto .expect_val

				.after_val:
				if depth == 0 then
					goto .root_done
				end
				a0 := cur
				a1 := end_p
				a1 -= cur
				invoke jscan.skip_json_ws_simd
				cur += r0
				if cur >=u end_p then
					goto .bad
				end
				t0 = mem8[cur]
				t1 := depth
				t1 -= 1
				t1 = mem8[stk_p + t1]
				if t1 == 0 then
					if t0 == ',' then
						cur += 1
						goto .expect_val
					end
					if t0 ~= ']' then
						goto .bad
					end
					cur += 1
					depth -= 1
					goto .after_val
				else
					if t0 == ',' then
						cur += 1
						a0 := cur
						a1 := end_p
						a1 -= cur
						invoke jscan.skip_json_ws_simd
						cur += r0
						goto .expect_key
					end
					if t0 ~= '}' then
						goto .bad
					end
					cur += 1
					depth -= 1
					goto .after_val
				end

				.root_done:
				a0 := cur
				a1 := end_p
				a1 -= cur
				invoke jscan.skip_json_ws_simd
				cur += r0
				if cur ~= end_p then
					goto .bad
				end
				r0 = 1
				goto .done
				.bad:
				r0 = 0
				.done:
			end
			ret
		end

	end

	if_arch x86_64
		region text_avx2, requires=avx2, align=16

		if_abi win64_x64
			align 4
			json_index_structural_avx2: // advise:ignore prefix-stutter
				frame save rdi, rsi, align 16
					mov rdi, rcx
					mov rsi, rdx
					mov rdx, r8
					mov rcx, r9
					call _sysv_json_index_structural_avx2
				end
				ret
		end

		// json_index_structural_avx2(rdi=src, rsi=len, rdx=out_idx, rcx=out_cap) -> rax=count (>=0), -1 overflow/arg, -2 unclosed string
		// AVX2 64-byte Stage-1 structural indexer (2x32B) using ONLY ymm0..ymm5 (win64_x64 safe, vzeroupper on every ymm exit!).
		align 4
		if_abi win64_x64
			_sysv_json_index_structural_avx2:
			else
			json_index_structural_avx2: // advise:ignore prefix-stutter
		end
		frame save rbx, rbp, r12, r13, r14, locals(pad: u8[64], src_p: u64, len_v: u64, cap_v: u64, prev_esc: u64, prev_str: u64, prev_sc: u64), align 16
			test rsi, rsi
			jz .ret_zero
			test rdi, rdi
			jz .ret_err
			mov eax, 0xffffffff
			cmp rsi, rax
			ja .ret_err
			test rdx, rdx
			jnz .args_ok
			test rcx, rcx
			jnz .ret_err
			.args_ok:
				mov [rsp + frame.src_p], rdi
				mov [rsp + frame.len_v], rsi
				mov [rsp + frame.cap_v], rcx
				mov qword [rsp + frame.prev_esc], 0
				mov qword [rsp + frame.prev_str], 0
				mov qword [rsp + frame.prev_sc], 0
				xor ebx, ebx                // base offset
				mov rbp, rdx                // out_idx
				xor r14d, r14d              // count

			.blk_lp:
				mov rax, [rsp + frame.len_v]
				cmp rbx, rax
				jae .eof
				sub rax, rbx                // rem
				cmp rax, 64
				jb .partial_blk
				mov r12, [rsp + frame.src_p]
				add r12, rbx                // blk_ptr = src + base
				jmp .do_64
			.partial_blk:
				lea r12, [rsp + frame.pad]
				mov rdi, [rsp + frame.src_p]
				add rdi, rbx
				xor ecx, ecx
			.cp_lp:
				cmp rcx, rax
				jae .pad_sp
				mov dl, [rdi + rcx]
				mov [r12 + rcx], dl
				add rcx, 1
				jmp .cp_lp
			.pad_sp:
				cmp rcx, 64
				jae .do_64
				mov byte [r12 + rcx], 0x20
				add rcx, 1
				jmp .pad_sp

			.do_64:
				vmovdqu ymm0, yword [r12]
				vmovdqu ymm1, yword [r12 + 32]

				// bs ('\\') -> r8
				vbroadcasti128 ymm2, oword [rip + _js_bs_16]
				vpcmpeqb ymm3, ymm0, ymm2
				vpcmpeqb ymm4, ymm1, ymm2
				vpmovmskb r8d, ymm3
				vpmovmskb eax, ymm4
				shl rax, 32
				or r8, rax

				// qt ('"') -> r9
				vbroadcasti128 ymm2, oword [rip + _js_qt_16]
				vpcmpeqb ymm3, ymm0, ymm2
				vpcmpeqb ymm4, ymm1, ymm2
				vpmovmskb r9d, ymm3
				vpmovmskb eax, ymm4
				shl rax, 32
				or r9, rax

				// ws (' ', '\t', '\n', '\r') -> r10
				vbroadcasti128 ymm2, oword [rip + _js_ws20_16]
				vpcmpeqb ymm3, ymm0, ymm2
				vpcmpeqb ymm4, ymm1, ymm2
				vbroadcasti128 ymm2, oword [rip + _js_ws09_16]
				vpcmpeqb ymm5, ymm0, ymm2
				vpor ymm3, ymm3, ymm5
				vpcmpeqb ymm5, ymm1, ymm2
				vpor ymm4, ymm4, ymm5
				vbroadcasti128 ymm2, oword [rip + _js_ws0a_16]
				vpcmpeqb ymm5, ymm0, ymm2
				vpor ymm3, ymm3, ymm5
				vpcmpeqb ymm5, ymm1, ymm2
				vpor ymm4, ymm4, ymm5
				vbroadcasti128 ymm2, oword [rip + _js_ws0d_16]
				vpcmpeqb ymm5, ymm0, ymm2
				vpor ymm3, ymm3, ymm5
				vpcmpeqb ymm5, ymm1, ymm2
				vpor ymm4, ymm4, ymm5
				vpmovmskb r10d, ymm3
				vpmovmskb eax, ymm4
				shl rax, 32
				or r10, rax

				// struct_op ({ } [ ] : ,) -> r11
				vbroadcasti128 ymm2, oword [rip + _js_ws20_16]
				vpor ymm3, ymm0, ymm2
				vpor ymm4, ymm1, ymm2
				vbroadcasti128 ymm2, oword [rip + _js_lb_16]
				vpcmpeqb ymm5, ymm3, ymm2
				vbroadcasti128 ymm2, oword [rip + _js_rb_16]
				vpcmpeqb ymm3, ymm3, ymm2
				vpor ymm3, ymm3, ymm5
				vpcmpeqb ymm5, ymm4, ymm2
				vbroadcasti128 ymm2, oword [rip + _js_lb_16]
				vpcmpeqb ymm4, ymm4, ymm2
				vpor ymm4, ymm4, ymm5
				vbroadcasti128 ymm2, oword [rip + _js_col_16]
				vpcmpeqb ymm5, ymm0, ymm2
				vpor ymm3, ymm3, ymm5
				vpcmpeqb ymm5, ymm1, ymm2
				vpor ymm4, ymm4, ymm5
				vbroadcasti128 ymm2, oword [rip + _js_com_16]
				vpcmpeqb ymm5, ymm0, ymm2
				vpor ymm3, ymm3, ymm5
				vpcmpeqb ymm5, ymm1, ymm2
				vpor ymm4, ymm4, ymm5
				vpmovmskb r11d, ymm3
				vpmovmskb eax, ymm4
				shl rax, 32
				or r11, rax

				// ---- 64-bit Stage-1 Reducer ----
				mov rdx, [rsp + frame.prev_esc]
				mov rax, rdx
				not rax
				and r8, rax                 // pe = bs & ~prev_esc
				lea rax, [r8 + r8]
				not rax
				and rax, r8                 // starts
				mov r13, 0x5555555555555555
				mov rcx, rax
				and rcx, r13                // even_starts
				mov rdi, 0xaaaaaaaaaaaaaaaa
				and rdi, rax                // odd_starts
				lea rsi, [r8 + rcx]
				xor rsi, r8
				mov rax, 0xaaaaaaaaaaaaaaaa
				and rsi, rax
				mov rcx, r8
				add rcx, rdi
				setc al
				movzx eax, al
				mov [rsp + frame.prev_esc], rax
				xor rcx, r8
				and rcx, r13
				or rsi, rcx
				or rsi, rdx                 // escaped

				not rsi
				and r9, rsi                 // unesc_qt
				mov rax, r9
				lea rcx, [rax + rax]
				xor rax, rcx
				mov rcx, rax
				shl rcx, 2
				xor rax, rcx
				mov rcx, rax
				shl rcx, 4
				xor rax, rcx
				mov rcx, rax
				shl rcx, 8
				xor rax, rcx
				mov rcx, rax
				shl rcx, 16
				xor rax, rcx
				mov rcx, rax
				shl rcx, 32
				xor rax, rcx
				xor rax, [rsp + frame.prev_str]
				mov rcx, rax
				sar rcx, 63
				mov [rsp + frame.prev_str], rcx

				or r10, r11
				mov rcx, r10
				or rcx, rax
				or rcx, r9
				not rcx
				lea rdx, [rcx + rcx]
				or rdx, [rsp + frame.prev_sc]
				mov rsi, rcx
				shr rsi, 63
				mov [rsp + frame.prev_sc], rsi
				not rdx
				and rdx, rcx
				mov rcx, rax
				not rcx
				and r11, rcx
				and r9, rax
				or rdx, r11
				or rdx, r9

				mov r13, [rsp + frame.cap_v]
			.emit_lp:
				test rdx, rdx
				jz .next_blk
				cmp r14, r13
				jae .ret_err_vzu
				bsf rax, rdx
				add eax, ebx
				mov [rbp + r14 * 4], eax
				add r14, 1
				lea rcx, [rdx - 1]
				and rdx, rcx
				jmp .emit_lp

			.next_blk:
				add rbx, 64
				jmp .blk_lp

			.eof:
				vzeroupper
				cmp qword [rsp + frame.prev_str], 0
				jne .ret_unclosed
				mov rax, r14
				jmp .done
			.ret_err_vzu:
				vzeroupper
				mov rax, -1
				jmp .done
			.ret_zero:
				xor eax, eax
				jmp .done
			.ret_err:
				mov rax, -1
				jmp .done
			.ret_unclosed:
				mov rax, -2
			.done:
		end
			ret

		// _jval_scan_string_avx2(arg0=cur_at_quote, arg1=end) -> ret0=after_quote (0 on fail)
		align 4
		_jval_scan_string_avx2:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1
				let r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1
				let cur @ abi.s0, end_p @ abi.s1, run_end @ abi.s2, hi_mask @ abi.s3, p @ abi.s4
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					cur := a0
					end_p := a1
					if cur >=u end_p then
						r0 = 0
						goto .done
					end
					t0 = mem8[cur]
					if t0 ~= '"' then
						r0 = 0
						goto .done
					end
					cur += 1
					movi @hi_mask, 0x8080808080808080
					.lp:
					if cur >=u end_p then
						r0 = 0
						goto .done
					end
					a0 := cur
					a1 := end_p
					a1 -= cur
					invoke jscan.scan_json_str_avx2
					p := cur
					run_end := cur
					run_end += r0
					.swar_lp:
					t0 := run_end
					t0 -= p
					if t0 <u 8 then
						goto .tail_chk
					end
					t1 = mem64[p]
					t1 &= hi_mask
					if t1 ~= 0 then
						goto .utf8_slow
					end
					p += 8
					goto .swar_lp
					.tail_chk:
					while p <u run_end do
						t0 = mem8[p]
						if t0 >=u 0x80 then
							goto .utf8_slow
						end
						p += 1
					end
					cur := run_end
					goto .at_stop
					.utf8_slow:
					while p <u run_end do
						t0 = mem8[p]
						if t0 <u 0x80 then
							p += 1
						else
							a0 := p
							a1 := run_end
							invoke _jval_utf8_step
							if r0 == 0 then
								goto .done
							end
							p := r0
						end
					end
					cur := run_end
					.at_stop:
					if cur >=u end_p then
						r0 = 0
						goto .done
					end
					t0 = mem8[cur]
					if t0 == '"' then
						r0 := cur
						r0 += 1
						goto .done
					end
					if t0 <u 0x20 then
						r0 = 0
						goto .done
					end
					cur += 1
					if cur >=u end_p then
						r0 = 0
						goto .done
					end
					t0 = mem8[cur]
					cur += 1
					if t0 == '"' then
						goto .lp
					end
					if t0 == '\\' then
						goto .lp
					end
					if t0 == '/' then
						goto .lp
					end
					if t0 == 'b' then
						goto .lp
					end
					if t0 == 'f' then
						goto .lp
					end
					if t0 == 'n' then
						goto .lp
					end
					if t0 == 'r' then
						goto .lp
					end
					if t0 == 't' then
						goto .lp
					end
					if t0 ~= 'u' then
						r0 = 0
						goto .done
					end
					t0 := end_p
					t0 -= cur
					if t0 <u 4 then
						r0 = 0
						goto .done
					end
					p = 0
					while p <u 4 do
						t0 = mem8[cur + p]
						t1 := t0
						t1 -= '0'
						if t1 >u 9 then
							t0 |= 0x20
							t0 -= 'a'
							if t0 >u 5 then
								r0 = 0
								goto .done
							end
						end
						p += 1
					end
					cur += 4
					goto .lp
					.done:
				end
				ret
			end

		// writer_string_avx2(arg0=JsonWriter*, arg1=ptr, arg2=len) -> ret0=1 ok / 0 fail (atomic)
		align 4
		writer_string_avx2:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1
				let w_s @ abi.s0, src_s @ abi.s1, len_s @ abi.s2, cur_s @ abi.s3, off_s @ abi.s4
				if a0 == 0 then
					r0 = 0
					ret
				end
				t0:32 = mem32[a0 + jt.JsonWriter.err]
				if t0 ~= 0 then
					r0 = 0
					ret
				end
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saved_len: u64, cap_v: u64, buf_p: u64), align 16
					w_s := a0
					src_s := a1
					len_s := a2
					if len_s >u 0 then
						if src_s == 0 then
							goto .ovf_no_rb
						end
					end
					cur_s = mem64[w_s + jt.JsonWriter.len]
					mem64[stack + frame.saved_len] = cur_s
					t0 = mem64[w_s + jt.JsonWriter.cap]
					mem64[stack + frame.cap_v] = t0
					t1 = mem64[w_s + jt.JsonWriter.buf]
					if t1 == 0 then
						goto .ovf
					end
					mem64[stack + frame.buf_p] = t1
					if cur_s >u t0 then
						goto .ovf
					end

					a0:32 = mem32[w_s + jt.JsonWriter.pad0]
					a1 := a0
					a1 &= 0x3f
					if a1 ~= 0 then
						a2 := a0
						a2 &= 0x80
						if a2 == 0 then
							a2 := a0
							a2 &= 0x40
							if a2 ~= 0 then
								t0 = mem64[stack + frame.cap_v]
								if cur_s >=u t0 then
									goto .ovf
								end
								t1 = mem64[stack + frame.buf_p]
								t0 = ','
								mem8[t1 + cur_s] = t0
								cur_s += 1
							end
							a2 := a0
							a2 >>= 8
							a2 &= 0xf
							if a2 ~= 0 then
								t0 = mem64[stack + frame.cap_v]
								if cur_s >=u t0 then
									goto .ovf
								end
								t1 = mem64[stack + frame.buf_p]
								t0 = 10
								mem8[t1 + cur_s] = t0
								cur_s += 1
								a2 *= a1
								while a2 >u 0 do
									t0 = mem64[stack + frame.cap_v]
									if cur_s >=u t0 then
										goto .ovf
									end
									t1 = mem64[stack + frame.buf_p]
									t0 = ' '
									mem8[t1 + cur_s] = t0
									cur_s += 1
									a2 -= 1
								end
							end
						end
					end

					t0 = mem64[stack + frame.cap_v]
					if cur_s >=u t0 then
						goto .ovf
					end
					t1 = mem64[stack + frame.buf_p]
					t0 = '"'
					mem8[t1 + cur_s] = t0
					cur_s += 1

					off_s = 0
					.lp:
					if off_s >=u len_s then
						goto .close_q
					end
					a0 := src_s
					a0 += off_s
					a1 := len_s
					a1 -= off_s
					invoke jscan.scan_json_str_avx2
					if r0 >u 0 then
						t0 = mem64[stack + frame.cap_v]
						t0 -= cur_s
						if r0 >u t0 then
							goto .ovf
						end
						a2 := r0
						a0 = mem64[stack + frame.buf_p]
						a0 += cur_s
						a1 := src_s
						a1 += off_s
						cur_s += a2
						off_s += a2
						invoke jmem.copy
					end
					if off_s >=u len_s then
						goto .close_q
					end
					a0 = mem8[src_s + off_s]
					off_s += 1
					a1 = 0
					if a0 == '"' then
						a1 = '"'
					elseif a0 == '\\' then
						a1 = '\\'
					elseif a0 == 8 then
						a1 = 'b'
					elseif a0 == 12 then
						a1 = 'f'
					elseif a0 == 10 then
						a1 = 'n'
					elseif a0 == 13 then
						a1 = 'r'
					elseif a0 == 9 then
						a1 = 't'
					end
					if a1 ~= 0 then
						t0 = mem64[stack + frame.cap_v]
						t0 -= cur_s
						if t0 <u 2 then
							goto .ovf
						end
						t1 = mem64[stack + frame.buf_p]
						t0 = '\\'
						mem8[t1 + cur_s] = t0
						cur_s += 1
						mem8[t1 + cur_s] = a1
						cur_s += 1
						goto .lp
					end
					t0 = mem64[stack + frame.cap_v]
					t0 -= cur_s
					if t0 <u 6 then
						goto .ovf
					end
					t1 = mem64[stack + frame.buf_p]
					t1 += cur_s
					a1 = '\\'
					mem8[t1 + 0] = a1
					a1 = 'u'
					mem8[t1 + 1] = a1
					a1 = '0'
					mem8[t1 + 2] = a1
					mem8[t1 + 3] = a1
					addr @a2, _jsimd_hex_lc
					t0 := a0
					t0 >>= 4
					t0 = mem8[a2 + t0]
					mem8[t1 + 4] = t0
					t0 := a0
					t0 &= 15
					t0 = mem8[a2 + t0]
					mem8[t1 + 5] = t0
					cur_s += 6
					goto .lp

					.close_q:
					t0 = mem64[stack + frame.cap_v]
					if cur_s >=u t0 then
						goto .ovf
					end
					t1 = mem64[stack + frame.buf_p]
					t0 = '"'
					mem8[t1 + cur_s] = t0
					cur_s += 1
					mem64[w_s + jt.JsonWriter.len] = cur_s
					t0:32 = mem32[w_s + jt.JsonWriter.pad0]
					t1 := t0
					t1 &= 0x3f
					if t1 ~= 0 then
						t0 &= 0xffffffffffffff7f
						t0 |= 0x40
						mem32[w_s + jt.JsonWriter.pad0] = t0:32
					end
					r0 = 1
					goto .done

					.ovf:
					t0 = mem64[stack + frame.saved_len]
					mem64[w_s + jt.JsonWriter.len] = t0
					.ovf_no_rb:
					t0 = 1
					mem32[w_s + jt.JsonWriter.err] = t0:32
					r0 = 0
					.done:
				end
				ret
			end

		// validate_avx2(arg0=src, arg1=len) -> ret0=1 valid RFC 8259 JSON / 0 invalid
		align 4
		validate_avx2:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1
				let r0 @ abi.ret0
				let t0 @ abi.t0, t1 @ abi.t1
				let cur @ abi.s0, end_p @ abi.s1, depth @ abi.s2, stk_p @ abi.s3
				if a0 == 0 then
					r0 = 0
					ret
				end
				if a1 == 0 then
					r0 = 0
					ret
				end
				frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(stk: u8[64]), align 16
					cur := a0
					end_p := a0
					end_p += a1
					depth = 0
					addr_stack @stk_p, frame.stk

					.expect_val:
					a0 := cur
					a1 := end_p
					a1 -= cur
					invoke jscan.skip_json_ws_avx2
					cur += r0
					if cur >=u end_p then
						goto .bad
					end
					t0 = mem8[cur]
					if t0 == '{' then
						goto .open_obj
					end
					if t0 == '[' then
						goto .open_arr
					end
					if t0 == '"' then
						a0 := cur
						a1 := end_p
						invoke _jval_scan_string_avx2
						if r0 == 0 then
							goto .bad
						end
						cur := r0
						goto .after_val
					end
					if t0 == 't' then
						t1 := end_p
						t1 -= cur
						if t1 <u 4 then
							goto .bad
						end
						t1 = mem8[cur + 1]
						if t1 ~= 'r' then
							goto .bad
						end
						t1 = mem8[cur + 2]
						if t1 ~= 'u' then
							goto .bad
						end
						t1 = mem8[cur + 3]
						if t1 ~= 'e' then
							goto .bad
						end
						cur += 4
						goto .after_val
					end
					if t0 == 'f' then
						t1 := end_p
						t1 -= cur
						if t1 <u 5 then
							goto .bad
						end
						t1 = mem8[cur + 1]
						if t1 ~= 'a' then
							goto .bad
						end
						t1 = mem8[cur + 2]
						if t1 ~= 'l' then
							goto .bad
						end
						t1 = mem8[cur + 3]
						if t1 ~= 's' then
							goto .bad
						end
						t1 = mem8[cur + 4]
						if t1 ~= 'e' then
							goto .bad
						end
						cur += 5
						goto .after_val
					end
					if t0 == 'n' then
						t1 := end_p
						t1 -= cur
						if t1 <u 4 then
							goto .bad
						end
						t1 = mem8[cur + 1]
						if t1 ~= 'u' then
							goto .bad
						end
						t1 = mem8[cur + 2]
						if t1 ~= 'l' then
							goto .bad
						end
						t1 = mem8[cur + 3]
						if t1 ~= 'l' then
							goto .bad
						end
						cur += 4
						goto .after_val
					end
					a0 := cur
					a1 := end_p
					invoke _jval_scan_number
					if r0 == 0 then
						goto .bad
					end
					cur := r0
					goto .after_val

					.open_arr:
					if depth >=u jt.JSON_MAX_DEPTH then
						goto .bad
					end
					t0 = 0
					mem8[stk_p + depth] = t0
					depth += 1
					cur += 1
					a0 := cur
					a1 := end_p
					a1 -= cur
					invoke jscan.skip_json_ws_avx2
					cur += r0
					if cur >=u end_p then
						goto .bad
					end
					t0 = mem8[cur]
					if t0 ~= ']' then
						goto .expect_val
					end
					cur += 1
					depth -= 1
					goto .after_val

					.open_obj:
					if depth >=u jt.JSON_MAX_DEPTH then
						goto .bad
					end
					t0 = 1
					mem8[stk_p + depth] = t0
					depth += 1
					cur += 1
					a0 := cur
					a1 := end_p
					a1 -= cur
					invoke jscan.skip_json_ws_avx2
					cur += r0
					if cur >=u end_p then
						goto .bad
					end
					t0 = mem8[cur]
					if t0 ~= '}' then
						goto .expect_key
					end
					cur += 1
					depth -= 1
					goto .after_val

					.expect_key:
					a0 := cur
					a1 := end_p
					invoke _jval_scan_string_avx2
					if r0 == 0 then
						goto .bad
					end
					cur := r0
					a0 := cur
					a1 := end_p
					a1 -= cur
					invoke jscan.skip_json_ws_avx2
					cur += r0
					if cur >=u end_p then
						goto .bad
					end
					t0 = mem8[cur]
					if t0 ~= ':' then
						goto .bad
					end
					cur += 1
					goto .expect_val

					.after_val:
					if depth == 0 then
						goto .root_done
					end
					a0 := cur
					a1 := end_p
					a1 -= cur
					invoke jscan.skip_json_ws_avx2
					cur += r0
					if cur >=u end_p then
						goto .bad
					end
					t0 = mem8[cur]
					t1 := depth
					t1 -= 1
					t1 = mem8[stk_p + t1]
					if t1 == 0 then
						if t0 == ',' then
							cur += 1
							goto .expect_val
						end
						if t0 ~= ']' then
							goto .bad
						end
						cur += 1
						depth -= 1
						goto .after_val
					else
						if t0 == ',' then
							cur += 1
							a0 := cur
							a1 := end_p
							a1 -= cur
							invoke jscan.skip_json_ws_avx2
							cur += r0
							goto .expect_key
						end
						if t0 ~= '}' then
							goto .bad
						end
						cur += 1
						depth -= 1
						goto .after_val
					end

					.root_done:
					a0 := cur
					a1 := end_p
					a1 -= cur
					invoke jscan.skip_json_ws_avx2
					cur += r0
					if cur ~= end_p then
						goto .bad
					end
					r0 = 1
					goto .done
					.bad:
					r0 = 0
					.done:
				end
				ret
			end

		end
	end

end
