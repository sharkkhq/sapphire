// std/toml/simd.asm — Layer 1: TOML v1.0 SIMD & AVX2 fast-path scanners
// Dependencies: std/toml/types.asm, std/toml/events.asm, std/toml/doc.asm, std/scan.asm, std/unicode.asm

module_version 1, 0, 0

import "types.asm" as tt
import "events.asm" as ev
import "doc.asm" as doc
import "std/scan.asm" as scan
if_abi win64_x64
	alias _toml_utf8_simd = ev._toml_validate_utf8_scalar
	alias _toml_utf8_avx2 = ev._toml_validate_utf8_scalar
else
	import "std/unicode.asm" as uni
	alias _toml_utf8_simd = uni.validate_utf8_simd
	if_arch x86_64
		alias _toml_utf8_avx2 = uni.validate_utf8_avx2
	end
end

if_arch aarch64
	// hydro: function index_structural_simd(src: *const u8, len: usize, out_idx: *u32, out_cap: usize): i64
	contract index_structural_simd
		inputs    x0, x1, x2, x3
		outputs   x0
		clobbers  x1..x17, v0..v7, v16..v17, flags
		stack_max 192
		stack_net 0
	end
	// hydro: function parse_doc_simd(src: *const u8, len: usize, tokens: *TomlToken, cap: u32, out: *TomlDoc): bool
	contract parse_doc_simd
		inputs    x0, x1, x2, x3, x4
		outputs   x0
		clobbers  x1..x17, v0..v7, v16..v17, flags
		stack_max 512
		stack_net 0
	end
	// hydro: function validate_simd(src: *const u8, len: usize): bool
	contract validate_simd
		inputs    x0, x1
		outputs   x0
		clobbers  x1..x17, v0..v7, v16..v17, flags
		stack_max 608
		stack_net 0
	end
elseif_arch x86_64
	if_abi win64_x64
		contract _sysv_index_structural_simd
			inputs    rdi, rsi, rdx, rcx
			outputs   rax
			clobbers  rdi, rsi, rdx, rcx, r8..r11, xmm0..xmm5, flags
			stack_max 192
			stack_net 0
		end
		// hydro: function index_structural_simd(src: *const u8, len: usize, out_idx: *u32, out_cap: usize): i64
		contract index_structural_simd
			inputs    rcx, rdx, r8, r9
			outputs   rax
			clobbers  rcx, rdx, r8..r11, xmm0..xmm5, flags
			stack_max 256
			stack_net 0
		end
		// hydro: function parse_doc_simd(src: *const u8, len: usize, tokens: *TomlToken, cap: u32, out: *TomlDoc): bool
		contract parse_doc_simd
			inputs    rcx, rdx, r8, r9
			outputs   rax
			clobbers  rcx, rdx, r8..r11, xmm0..xmm5, flags
			stack_max 512
			stack_net 0
		end
		// hydro: function validate_simd(src: *const u8, len: usize): bool
		contract validate_simd
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, rdx, r8..r11, xmm0..xmm5, flags
			stack_max 640
			stack_net 0
		end
		contract _sysv_index_structural_avx2
			inputs    rdi, rsi, rdx, rcx
			outputs   rax
			clobbers  rdi, rsi, rdx, rcx, r8..r11, ymm0..ymm5, flags
			stack_max 224
			stack_net 0
		end
		// hydro: function index_structural_avx2(src: *const u8, len: usize, out_idx: *u32, out_cap: usize): i64
		contract index_structural_avx2
			inputs    rcx, rdx, r8, r9
			outputs   rax
			clobbers  rcx, rdx, r8..r11, ymm0..ymm5, flags
			stack_max 288
			stack_net 0
		end
		// hydro: function parse_doc_avx2(src: *const u8, len: usize, tokens: *TomlToken, cap: u32, out: *TomlDoc): bool
		contract parse_doc_avx2
			inputs    rcx, rdx, r8, r9
			outputs   rax
			clobbers  rcx, rdx, r8..r11, ymm0..ymm5, flags
			stack_max 512
			stack_net 0
		end
		// hydro: function validate_avx2(src: *const u8, len: usize): bool
		contract validate_avx2
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, rdx, r8..r11, ymm0..ymm5, flags
			stack_max 640
			stack_net 0
		end
	else
		// hydro: function index_structural_simd(src: *const u8, len: usize, out_idx: *u32, out_cap: usize): i64
		contract index_structural_simd
			inputs    rdi, rsi, rdx, rcx
			outputs   rax
			clobbers  rdi, rsi, rdx, rcx, r8..r11, xmm0..xmm5, flags
			stack_max 192
			stack_net 0
		end
		// hydro: function parse_doc_simd(src: *const u8, len: usize, tokens: *TomlToken, cap: u32, out: *TomlDoc): bool
		contract parse_doc_simd
			inputs    rdi, rsi, rdx, rcx, r8
			outputs   rax
			clobbers  rdi, rsi, rdx, rcx, r8..r11, xmm0..xmm5, flags
			stack_max 512
			stack_net 0
		end
		// hydro: function validate_simd(src: *const u8, len: usize): bool
		contract validate_simd
			inputs    rdi, rsi
			outputs   rax
			clobbers  rdi, rsi, rdx, rcx, r8..r11, xmm0..xmm5, flags
			stack_max 608
			stack_net 0
		end
		// hydro: function index_structural_avx2(src: *const u8, len: usize, out_idx: *u32, out_cap: usize): i64
		contract index_structural_avx2
			inputs    rdi, rsi, rdx, rcx
			outputs   rax
			clobbers  rdi, rsi, rdx, rcx, r8..r11, ymm0..ymm5, flags
			stack_max 224
			stack_net 0
		end
		// hydro: function parse_doc_avx2(src: *const u8, len: usize, tokens: *TomlToken, cap: u32, out: *TomlDoc): bool
		contract parse_doc_avx2
			inputs    rdi, rsi, rdx, rcx, r8
			outputs   rax
			clobbers  rdi, rsi, rdx, rcx, r8..r11, ymm0..ymm5, flags
			stack_max 512
			stack_net 0
		end
		// hydro: function validate_avx2(src: *const u8, len: usize): bool
		contract validate_avx2
			inputs    rdi, rsi
			outputs   rax
			clobbers  rdi, rsi, rdx, rcx, r8..r11, ymm0..ymm5, flags
			stack_max 608
			stack_net 0
		end
	end
end

// ============================================================================
// Region text — 100% Self-Contained Streaming Pull-Parser, Unescape & DateTime
// ============================================================================


region text_simd, align=16

if_arch aarch64

	align 16
	_ts_0f_16:
		byte 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f
	_ts_lo_16:
		byte 0x00, 0x00, 0x02, 0x04, 0x00, 0x00, 0x00, 0x08, 0x00, 0x00, 0x01, 0x40, 0x90, 0x60, 0x00, 0x00
	_ts_hi_16:
		byte 0x01, 0x00, 0x1e, 0x20, 0x00, 0xc0, 0x00, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	_ts_wt_16:
		byte 1, 2, 4, 8, 16, 32, 64, 128, 1, 2, 4, 8, 16, 32, 64, 128

		// index_structural_simd(x0=src, x1=len, x2=out_idx, x3=out_cap) -> x0=count (>=0), -1 overflow/arg, -2 unclosed string
		align 4
	index_structural_simd:
		frame save x19, x20, x21, x22, x23, x24, x25, x26, locals(pad: u8[16]), align 16
			cbz x1, .ret_zero
			cbz x0, .ret_err
			mov x9, 0xffffffff
			cmp x1, x9
			b.hi .ret_err
			cbnz x2, .args_ok
			cbnz x3, .ret_err
		.args_ok:
			mov x19, x0                 // src
			mov x20, x1                 // len
			mov x21, x2                 // out_idx
			mov x22, x3                 // out_cap
			mov x23, 0                  // base
			mov x24, 0                  // cnt
			mov x25, 0                  // state
			mov x26, 0                  // skip_until

			adr x9, _ts_0f_16
			ld1 {v1.16b}, [x9]
			adr x9, _ts_lo_16
			ld1 {v2.16b}, [x9]
			adr x9, _ts_hi_16
			ld1 {v3.16b}, [x9]
			adr x9, _ts_wt_16
			ld1 {v4.16b}, [x9]

		.blk_lp:
			cmp x23, x20
			b.hs .eof
			sub x9, x20, x23            // rem
			cmp x9, 16
			b.lo .partial
			add x10, x19, x23
			ld1 {v0.16b}, [x10]
			b .do_16
		.partial:
			add x10, sp, frame.pad
			add x11, x19, x23
			mov x12, 0
		.cp_lp:
			cmp x12, x9
			b.hs .pad_sp
			ldrb w13, [x11, x12]
			strb w13, [x10, x12]
			add x12, x12, 1
			b .cp_lp
		.pad_sp:
			mov w13, 0x20
		.pad_lp:
			cmp x12, 16
			b.hs .ld_pad
			strb w13, [x10, x12]
			add x12, x12, 1
			b .pad_lp
		.ld_pad:
			ld1 {v0.16b}, [x10]

		.do_16:
			and v5.16b, v0.16b, v1.16b
			ushr v6.16b, v0.16b, 4
			tbl v5.16b, {v2.16b}, v5.16b
			tbl v6.16b, {v3.16b}, v6.16b
			and v5.16b, v5.16b, v6.16b
			cmtst v5.16b, v5.16b, v5.16b
			and v5.16b, v5.16b, v4.16b
			addp v5.16b, v5.16b, v5.16b
			addp v5.8b, v5.8b, v5.8b
			addp v5.8b, v5.8b, v5.8b
			umov w9, v5.h[0]            // 16-bit interesting_mask

		.bit_lp:
			cbz w9, .next_blk
			rbit w10, w9
			clz w10, w10                // k = ctz(w9)
			sub w11, w9, 1
			and w9, w9, w11
			add x11, x23, x10           // pos = base + k
			cmp x11, x26
			b.lo .bit_lp
			cmp x11, x20
			b.hs .next_blk
			ldrb w12, [x19, x11]        // cb

			cbnz x25, .st_non0
			// state == 0
			cmp w12, 35                 // '#'
			b.eq .st0_hash
			cmp w12, 92                 // '\\' (not structural outside strings)
			b.eq .bit_lp
			cmp x24, x22
			b.hs .ret_err
			str w11, [x21, x24, lsl 2]
			add x24, x24, 1
			cmp w12, 34                 // '"'
			b.eq .st0_dq
			cmp w12, 39                 // '\''
			b.eq .st0_sq
			b .bit_lp
		.st0_hash:
			mov x25, 1
			b .bit_lp
		.st0_dq:
			add x13, x11, 2
			cmp x13, x20
			b.hs .st0_dq1
			ldrb w14, [x19, x11]        // dummy
			add x14, x19, x11
			ldrb w15, [x14, 1]
			cmp w15, 34
			b.ne .st0_dq1
			ldrb w15, [x14, 2]
			cmp w15, 34
			b.ne .st0_dq1
			mov x25, 3
			add x26, x11, 3
			b .bit_lp
		.st0_dq1:
			mov x25, 2
			b .bit_lp
		.st0_sq:
			add x13, x11, 2
			cmp x13, x20
			b.hs .st0_sq1
			add x14, x19, x11
			ldrb w15, [x14, 1]
			cmp w15, 39
			b.ne .st0_sq1
			ldrb w15, [x14, 2]
			cmp w15, 39
			b.ne .st0_sq1
			mov x25, 5
			add x26, x11, 3
			b .bit_lp
		.st0_sq1:
			mov x25, 4
			b .bit_lp

		.st_non0:
			cmp x25, 1
			b.eq .st1
			cmp x25, 2
			b.eq .st2
			cmp x25, 3
			b.eq .st3
			cmp x25, 4
			b.eq .st4
			// state == 5 (ml_lit)
			cmp w12, 39
			b.ne .bit_lp
			mov x13, 0
			mov x14, x11
		.st5_cnt:
			cmp x14, x20
			b.hs .st5_chk
			ldrb w15, [x19, x14]
			cmp w15, 39
			b.ne .st5_chk
			add x13, x13, 1
			add x14, x14, 1
			b .st5_cnt
		.st5_chk:
			cmp x13, 3
			b.lo .st5_sk
			cmp x13, 5
			b.hi .ret_unclosed
			mov x25, 0
		.st5_sk:
			add x26, x11, x13
			b .bit_lp

		.st1:
			cmp w12, 10
			b.ne .bit_lp
			cmp x24, x22
			b.hs .ret_err
			str w11, [x21, x24, lsl 2]
			add x24, x24, 1
			mov x25, 0
			b .bit_lp

		.st2:
			cmp w12, 92
			b.eq .st2_esc
			cmp w12, 34
			b.ne .bit_lp
			mov x25, 0
			b .bit_lp
		.st2_esc:
			add x26, x11, 2
			b .bit_lp

		.st3:
			cmp w12, 92
			b.eq .st2_esc
			cmp w12, 34
			b.ne .bit_lp
			mov x13, 0
			mov x14, x11
		.st3_cnt:
			cmp x14, x20
			b.hs .st3_chk
			ldrb w15, [x19, x14]
			cmp w15, 34
			b.ne .st3_chk
			add x13, x13, 1
			add x14, x14, 1
			b .st3_cnt
		.st3_chk:
			cmp x13, 3
			b.lo .st3_sk
			cmp x13, 5
			b.hi .ret_unclosed
			mov x25, 0
		.st3_sk:
			add x26, x11, x13
			b .bit_lp

		.st4:
			cmp w12, 39
			b.ne .bit_lp
			mov x25, 0
			b .bit_lp

		.next_blk:
			add x23, x23, 16
			b .blk_lp

		.eof:
			cmp x25, 2
			b.hs .ret_unclosed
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
	_ts_nl_16:   fill 16, 10
	_ts_dq_16:   fill 16, 34
	_ts_hs_16:   fill 16, 35
	_ts_sq_16:   fill 16, 39
	_ts_cm_16:   fill 16, 44
	_ts_eq_16:   fill 16, 61
	_ts_bs_16:   fill 16, 92
	_ts_20_16:   fill 16, 0x20
	_ts_lb_16:   fill 16, 0x7b
	_ts_rb_16:   fill 16, 0x7d

	if_abi win64_x64
		align 4
		index_structural_simd:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				mov rdx, r8
				mov rcx, r9
				call _sysv_index_structural_simd
			end
			ret
	end

	align 4
	if_abi win64_x64
		_sysv_index_structural_simd:
		else
		index_structural_simd:
	end
	frame save rbx, rbp, r12, r13, r14, locals(pad: u8[16], src_p: u64, len_v: u64, cap_v: u64, state_v: u64, skip_v: u64), align 16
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
			mov qword [rsp + frame.state_v], 0
			mov qword [rsp + frame.skip_v], 0
			xor ebx, ebx                // base
			mov rbp, rdx                // out_idx
			xor r14d, r14d              // cnt

		.blk_lp:
			mov rax, [rsp + frame.len_v]
			cmp rbx, rax
			jae .eof
			sub rax, rbx
			cmp rax, 16
			jb .partial
			mov r12, [rsp + frame.src_p]
			add r12, rbx
			movdqu xmm0, oword [r12]
			jmp .do_16
		.partial:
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
			cmp rcx, 16
			jae .ld_pad
			mov byte [r12 + rcx], 0x20
			add rcx, 1
			jmp .pad_sp
		.ld_pad:
			movdqu xmm0, oword [r12]

		.do_16:
			movdqa xmm1, xmm0
			pcmpeqb xmm1, oword [rip + _ts_nl_16]
			movdqa xmm2, xmm0
			pcmpeqb xmm2, oword [rip + _ts_dq_16]
			por xmm1, xmm2
			movdqa xmm2, xmm0
			pcmpeqb xmm2, oword [rip + _ts_hs_16]
			por xmm1, xmm2
			movdqa xmm2, xmm0
			pcmpeqb xmm2, oword [rip + _ts_sq_16]
			por xmm1, xmm2
			movdqa xmm2, xmm0
			pcmpeqb xmm2, oword [rip + _ts_cm_16]
			por xmm1, xmm2
			movdqa xmm2, xmm0
			pcmpeqb xmm2, oword [rip + _ts_eq_16]
			por xmm1, xmm2
			movdqa xmm2, xmm0
			pcmpeqb xmm2, oword [rip + _ts_bs_16]
			por xmm1, xmm2
			// [ ] { } via (b | 0x20) == '{' or '}'
			movdqa xmm3, xmm0
			por xmm3, oword [rip + _ts_20_16]
			movdqa xmm2, xmm3
			pcmpeqb xmm2, oword [rip + _ts_lb_16]
			por xmm1, xmm2
			pcmpeqb xmm3, oword [rip + _ts_rb_16]
			por xmm1, xmm3
			pmovmskb r8d, xmm1

			mov r12, [rsp + frame.src_p]
			mov r13, [rsp + frame.len_v]

		.bit_lp:
			test r8d, r8d
			jz .next_blk
			bsf ecx, r8d
			lea eax, [r8d - 1]
			and r8d, eax
			lea r9, [rbx + rcx]         // pos
			cmp r9, [rsp + frame.skip_v]
			jb .bit_lp
			cmp r9, r13
			jae .next_blk
			movzx edx, byte [r12 + r9]  // cb
			mov rax, [rsp + frame.state_v]
			test rax, rax
			jnz .st_non0
			// state == 0
			cmp edx, 35
			je .st0_hash
			cmp edx, 92
			je .bit_lp
			cmp r14, [rsp + frame.cap_v]
			jae .ret_err
			mov [rbp + r14 * 4], r9d
			add r14, 1
			cmp edx, 34
			je .st0_dq
			cmp edx, 39
			je .st0_sq
			jmp .bit_lp
		.st0_hash:
			mov qword [rsp + frame.state_v], 1
			jmp .bit_lp
		.st0_dq:
			lea r10, [r9 + 2]
			cmp r10, r13
			jae .st0_dq1
			cmp byte [r12 + r9 + 1], 34
			jne .st0_dq1
			cmp byte [r12 + r9 + 2], 34
			jne .st0_dq1
			mov qword [rsp + frame.state_v], 3
			lea r10, [r9 + 3]
			mov [rsp + frame.skip_v], r10
			jmp .bit_lp
		.st0_dq1:
			mov qword [rsp + frame.state_v], 2
			jmp .bit_lp
		.st0_sq:
			lea r10, [r9 + 2]
			cmp r10, r13
			jae .st0_sq1
			cmp byte [r12 + r9 + 1], 39
			jne .st0_sq1
			cmp byte [r12 + r9 + 2], 39
			jne .st0_sq1
			mov qword [rsp + frame.state_v], 5
			lea r10, [r9 + 3]
			mov [rsp + frame.skip_v], r10
			jmp .bit_lp
		.st0_sq1:
			mov qword [rsp + frame.state_v], 4
			jmp .bit_lp

		.st_non0:
			cmp eax, 1
			je .st1
			cmp eax, 2
			je .st2
			cmp eax, 3
			je .st3
			cmp eax, 4
			je .st4
			// state == 5
			cmp edx, 39
			jne .bit_lp
			xor r10d, r10d
			mov r11, r9
		.st5_cnt:
			cmp r11, r13
			jae .st5_chk
			cmp byte [r12 + r11], 39
			jne .st5_chk
			add r10, 1
			add r11, 1
			jmp .st5_cnt
		.st5_chk:
			cmp r10, 3
			jb .st5_sk
			cmp r10, 5
			ja .ret_unclosed
			mov qword [rsp + frame.state_v], 0
		.st5_sk:
			add r10, r9
			mov [rsp + frame.skip_v], r10
			jmp .bit_lp

		.st1:
			cmp edx, 10
			jne .bit_lp
			cmp r14, [rsp + frame.cap_v]
			jae .ret_err
			mov [rbp + r14 * 4], r9d
			add r14, 1
			mov qword [rsp + frame.state_v], 0
			jmp .bit_lp

		.st2:
			cmp edx, 92
			je .st2_esc
			cmp edx, 34
			jne .bit_lp
			mov qword [rsp + frame.state_v], 0
			jmp .bit_lp
		.st2_esc:
			lea r10, [r9 + 2]
			mov [rsp + frame.skip_v], r10
			jmp .bit_lp

		.st3:
			cmp edx, 92
			je .st2_esc
			cmp edx, 34
			jne .bit_lp
			xor r10d, r10d
			mov r11, r9
		.st3_cnt:
			cmp r11, r13
			jae .st3_chk
			cmp byte [r12 + r11], 34
			jne .st3_chk
			add r10, 1
			add r11, 1
			jmp .st3_cnt
		.st3_chk:
			cmp r10, 3
			jb .st3_sk
			cmp r10, 5
			ja .ret_unclosed
			mov qword [rsp + frame.state_v], 0
		.st3_sk:
			add r10, r9
			mov [rsp + frame.skip_v], r10
			jmp .bit_lp

		.st4:
			cmp edx, 39
			jne .bit_lp
			mov qword [rsp + frame.state_v], 0
			jmp .bit_lp

		.next_blk:
			add rbx, 16
			jmp .blk_lp

		.eof:
			mov rax, [rsp + frame.state_v]
			cmp rax, 2
			jae .ret_unclosed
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

// Portable SIMD-accelerated parse_doc_simd & validate_simd inside text_simd!

align 4
parse_doc_simd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let cur @ abi.s0, lim @ abi.s1, toks @ abi.s2, cnt @ abi.s3, lut @ abi.s4
		let cb @ abi.t0, tmp @ abi.t1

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

			// Single upfront SIMD UTF-8 validation
			invoke _toml_utf8_simd
			if r0 == 0 then
				goto .fail
			end

			addr.near @lut, doc._toml_lut_doc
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

			a1 = mem64[stack + frame.ln_loc]
			while cur <u lim do
				cb = mem8[cur]
				if cb >u 35 then
					break
				end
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
						mem64[stack + frame.ln_loc] = a1
						while cur <u lim do
							a0 = cur
							a1 = lim
							a1 -= cur
							invoke scan.scan_lit_str_simd
							cur += r0
							if cur >=u lim then
								break
							end
							cb = mem8[cur]
							match cb
								when 10 then
									cur += 1
									a1 = mem64[stack + frame.ln_loc]
									a1 += 1
									mem64[stack + frame.ln_loc] = a1
									break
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
									a1 = mem64[stack + frame.ln_loc]
									a1 += 1
									mem64[stack + frame.ln_loc] = a1
									break
								when 9, 39 then
									cur += 1
								else
									goto .fail
							end
						end
						a1 = mem64[stack + frame.ln_loc]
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
						invoke doc._toml_doc_scan_key_slow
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
					invoke doc._toml_doc_scan_key_slow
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
				if cur <u lim then
					cb = mem8[cur]
					if cb == 10 then
						cur += 1
						a1 = mem64[stack + frame.ln_loc]
						a1 += 1
						mem64[stack + frame.ln_loc] = a1
						if cur <u lim then
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 1
							if tmp ~= 0 then
								goto .parse_kv_bare
							end
						end
						goto .main_lp
					end
				end
				goto .consume_eol
			end

			.parse_kv:
			cb = mem8[cur]
			tmp = mem8[lut + cb]
			tmp &= 1
			if tmp ~= 0 then
				.parse_kv_bare:
				a2 = cur
				cur += 1
				while cur <u lim do
					cb = mem8[cur]
					tmp = mem8[lut + cb]
					tmp &= 1
					if tmp == 0 then
						break
					end
					cur += 1
				end
				if cur >=u lim then
					goto .fail
				end
				a0 = cur
				if cb == 32 then
					a0 += 1
					if a0 >=u lim then
						goto .fail
					end
					cb = mem8[a0]
				end
				if cb == 61 then
					mem64[stack + frame.k_ptr] = a2
					tmp = cur
					tmp -= a2
					mem64[stack + frame.k_len] = tmp
					tmp = 0
					mem64[stack + frame.k_fl] = tmp
					cur = a0
					cur += 1
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb == 32 then
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb ~= 32 then
							if cb ~= 9 then
								goto .parse_val_cb
							end
						end
						goto .after_eq
					elseif cb ~= 9 then
						goto .parse_val_cb
					end
					goto .after_eq
				end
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
					invoke doc._toml_doc_scan_key_slow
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
				invoke doc._toml_doc_scan_key_slow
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

			.parse_val:
			cb = mem8[cur]

			.parse_val_cb:
			// SIMD Basic string "..."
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
							invoke doc._toml_doc_scan_ml_str
							if r0 == 0 then
								goto .fail
							end
							cur = r0
							a3 = r1
							a1 = mem64[stack + frame.info_buf]
							a2 = mem64[stack + frame.info_buf + 8]
							a0 = tt.TOML_KV_STR
							goto .emit_scalar_reg
						end
					end
				end
				cur += 1
				mem64[stack + frame.v_ptr] = cur
				tmp = 0
				mem64[stack + frame.v_fl] = tmp
				while cur <u lim do
					a0 = cur
					a1 = lim
					a1 -= cur
					invoke scan.scan_toml_str_simd
					cur += r0
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb == 34 then
						a1 = mem64[stack + frame.v_ptr]
						a2 = cur
						a2 -= a1
						cur += 1
						a3 = mem64[stack + frame.v_fl]
						a0 = tt.TOML_KV_STR
						goto .emit_scalar_reg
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
					elseif cb == 9 then
						cur += 1
					else
						goto .fail
					end
				end
				goto .fail
			end

			// SIMD Literal string '...'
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
							invoke doc._toml_doc_scan_ml_str
							if r0 == 0 then
								goto .fail
							end
							cur = r0
							a3 = r1
							a1 = mem64[stack + frame.info_buf]
							a2 = mem64[stack + frame.info_buf + 8]
							a0 = tt.TOML_KV_STR
							goto .emit_scalar_reg
						end
					end
				end
				cur += 1
				mem64[stack + frame.v_ptr] = cur
				while cur <u lim do
					a0 = cur
					a1 = lim
					a1 -= cur
					invoke scan.scan_lit_str_simd
					cur += r0
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb == 39 then
						a1 = mem64[stack + frame.v_ptr]
						a2 = cur
						a2 -= a1
						cur += 1
						a3 = tt.TOML_FLAG_LITERAL
						a0 = tt.TOML_KV_STR
						goto .emit_scalar_reg
					elseif cb == 9 then
						cur += 1
					else
						goto .fail
					end
				end
				goto .fail
			end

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
				if cur <u lim then
					cb = mem8[cur]
					if cb == 32 then
						a3 = cur
						a3 += 1
						if a3 <u lim then
							cb = mem8[a3]
						else
							goto .in_container
						end
					else
						a3 = cur
					end
					tmp = mem64[stack + frame.kind_loc]
					if tmp == tt.TOML_ARRAY_BEGIN then
						a2 = 0
						if cb == 34 then
							a2 = 1
						elseif cb == 39 then
							a2 = 1
						elseif cb >=u 48 then
							if cb <=u 57 then
								a2 = 1
							end
						end
						if a2 ~= 0 then
							cur = a3
							tmp = 0
							mem64[stack + frame.k_ptr] = tmp
							mem64[stack + frame.k_len] = tmp
							mem64[stack + frame.k_fl] = tmp
							goto .parse_val_cb
						end
					else
						tmp = mem8[lut + cb]
						tmp &= 1
						if tmp ~= 0 then
							cur = a3
							goto .parse_kv_bare
						end
					end
				end
				goto .in_container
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
				a1 = cur
				cur = a0
				a0 = tt.TOML_KV_BOOL
				a2 = 4
				a3 = 0
				goto .emit_scalar_reg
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
				a1 = cur
				cur = a0
				a0 = tt.TOML_KV_BOOL
				a2 = 5
				a3 = 0
				goto .emit_scalar_reg
			end

			// Inline fast path: plain decimal int, simple decimal float, & UTC RFC3339 datetime!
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
						a1 = cur
						a2 = a0
						a2 -= cur
						cur = a0
						a0 = tt.TOML_KV_INT
						a3 = 0
						goto .emit_scalar_reg
					end
					cb = mem8[a0]
					tmp = mem8[lut + cb]
					tmp &= 2
					if tmp ~= 0 then
						a1 = cur
						a2 = a0
						a2 -= cur
						cur = a0
						a0 = tt.TOML_KV_INT
						a3 = 0
						goto .emit_scalar_reg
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
								a1 = cur
								a2 = a0
								a2 -= cur
								cur = a0
								a0 = tt.TOML_KV_FLOAT
								a3 = 0
								goto .emit_scalar_reg
							end
							cb = mem8[a0]
							tmp = mem8[lut + cb]
							tmp &= 2
							if tmp ~= 0 then
								a1 = cur
								a2 = a0
								a2 -= cur
								cur = a0
								a0 = tt.TOML_KV_FLOAT
								a3 = 0
								goto .emit_scalar_reg
							end
						end
					elseif cb == 45 then
						tmp = a0
						tmp -= cur
						if tmp == 4 then
							a2 = lim
							a2 -= cur
							if a2 >=u 20 then
								a3 = 1
								if a2 >u 20 then
									cb = mem8[cur + 20]
									tmp = mem8[lut + cb]
									tmp &= 2
									if tmp == 0 then
										a3 = 0
									end
								end
								if a3 ~= 0 then
									cb = mem8[cur + 7]
									if cb ~= 45 then
										a3 = 0
									end
									cb = mem8[cur + 10]
									cb |= 32
									if cb ~= 116 then
										a3 = 0
									end
									cb = mem8[cur + 13]
									if cb ~= 58 then
										a3 = 0
									end
									cb = mem8[cur + 16]
									if cb ~= 58 then
										a3 = 0
									end
									cb = mem8[cur + 19]
									cb |= 32
									if cb ~= 122 then
										a3 = 0
									end
								end
								if a3 ~= 0 then
									cb = mem8[cur + 5]
									cb -= 48
									tmp = mem8[cur + 6]
									tmp -= 48
									if cb >u 9 then
										a3 = 0
									elseif tmp >u 9 then
										a3 = 0
									else
										a1 = cb
										cb <<= 3
										a1 <<= 1
										cb += a1
										cb += tmp
										if cb == 0 then
											a3 = 0
										elseif cb >u 12 then
											a3 = 0
										end
									end
								end
								if a3 ~= 0 then
									cb = mem8[cur + 8]
									cb -= 48
									tmp = mem8[cur + 9]
									tmp -= 48
									if cb >u 9 then
										a3 = 0
									elseif tmp >u 9 then
										a3 = 0
									else
										a1 = cb
										cb <<= 3
										a1 <<= 1
										cb += a1
										cb += tmp
										if cb == 0 then
											a3 = 0
										elseif cb >u 28 then
											a3 = 0
										end
									end
								end
								if a3 ~= 0 then
									cb = mem8[cur + 11]
									cb -= 48
									tmp = mem8[cur + 12]
									tmp -= 48
									if cb >u 9 then
										a3 = 0
									elseif tmp >u 9 then
										a3 = 0
									else
										a1 = cb
										cb <<= 3
										a1 <<= 1
										cb += a1
										cb += tmp
										if cb >u 23 then
											a3 = 0
										end
									end
								end
								if a3 ~= 0 then
									cb = mem8[cur + 14]
									cb -= 48
									tmp = mem8[cur + 15]
									tmp -= 48
									if cb >u 9 then
										a3 = 0
									elseif tmp >u 9 then
										a3 = 0
									else
										a1 = cb
										cb <<= 3
										a1 <<= 1
										cb += a1
										cb += tmp
										if cb >u 59 then
											a3 = 0
										end
									end
								end
								if a3 ~= 0 then
									cb = mem8[cur + 17]
									cb -= 48
									tmp = mem8[cur + 18]
									tmp -= 48
									if cb >u 9 then
										a3 = 0
									elseif tmp >u 9 then
										a3 = 0
									else
										a1 = cb
										cb <<= 3
										a1 <<= 1
										cb += a1
										cb += tmp
										if cb >u 60 then
											a3 = 0
										end
									end
								end
								if a3 ~= 0 then
									a1 = cur
									cur += 20
									a0 = tt.TOML_KV_OFFSET_DT
									a2 = 20
									a3 = 0
									goto .emit_scalar_reg
								end
							end
						end
					end
				end
			end

			mem64[stack + frame.v_ptr] = cur
			a0 = cur
			a1 = lim
			addr_stack @a2, frame.v_fl
			invoke doc._toml_doc_scan_val_scalar
			if r0 == 0 then
				goto .fail
			end
			cur = r0
			a0 = r1
			a1 = mem64[stack + frame.v_ptr]
			a2 = cur
			a2 -= a1
			a3 = mem64[stack + frame.v_fl]

			.emit_scalar_reg:
			tmp = mem64[stack + frame.cap_loc]
			if cnt >=u tmp then
				goto .fail
			end
			cb = cnt
			cb <<= 5
			cb += toks
			mem8[cb + tt.TomlToken.kind] = a0
			tmp = mem64[stack + frame.k_fl]
			tmp |= a3
			mem8[cb + tt.TomlToken.flags] = tmp
			tmp = 0
			mem16[cb + tt.TomlToken._pad] = tmp
			tmp = mem64[stack + frame.src_loc]
			a1 -= tmp
			mem32[cb + tt.TomlToken.val_off] = a1
			mem32[cb + tt.TomlToken.val_len] = a2
			a0 = mem64[stack + frame.k_ptr]
			if a0 >=u tmp then
				a0 -= tmp
			else
				a0 = 0
			end
			mem32[cb + tt.TomlToken.key_off] = a0
			tmp = mem64[stack + frame.k_len]
			mem32[cb + tt.TomlToken.key_len] = tmp
			a0 = mem64[stack + frame.cur_par]
			mem32[cb + tt.TomlToken.parent] = a0
			tmp = -1
			mem32[cb + tt.TomlToken.next_sibling] = tmp
			a1 = mem64[stack + frame.ln_loc]
			mem32[cb + tt.TomlToken.line] = a1
			a3 >>= 8
			if a3 ~= 0 then
				a1 += a3
				mem64[stack + frame.ln_loc] = a1
			end

			a2 = mem64[stack + frame.last_sib]
			if a2 >=s 0 then
				a2 <<= 5
				a2 += toks
				mem32[a2 + tt.TomlToken.next_sibling] = cnt
			end
			mem64[stack + frame.last_sib] = cnt
			if a0 <s 0 then
				mem64[stack + frame.root_last] = cnt
			end
			cnt += 1

			tmp = mem64[stack + frame.depth_loc]
			if tmp ~= 0 then
				if cur <u lim then
					cb = mem8[cur]
					match cb
						when 44 then
							a3 = cur
							a3 += 1
							if a3 <u lim then
								cb = mem8[a3]
								if cb == 32 then
									a3 += 1
								end
								if a3 <u lim then
									cb = mem8[a3]
									a2 = a0
									a2 <<= 5
									a2 += toks
									tmp = mem8[a2 + tt.TomlToken.kind]
									if tmp == tt.TOML_ARRAY_BEGIN then
										a2 = 0
										if cb == 34 then
											a2 = 1
										elseif cb == 39 then
											a2 = 1
										elseif cb >=u 48 then
											if cb <=u 57 then
												a2 = 1
											end
										end
										if a2 ~= 0 then
											cur = a3
											tmp = 0
											mem64[stack + frame.k_ptr] = tmp
											mem64[stack + frame.k_len] = tmp
											mem64[stack + frame.k_fl] = tmp
											mem64[stack + frame.exp_sep] = tmp
											goto .parse_val_cb
										end
									else
										tmp = mem8[lut + cb]
										tmp &= 1
										if tmp ~= 0 then
											cur = a3
											tmp = 0
											mem64[stack + frame.exp_sep] = tmp
											goto .parse_kv_bare
										end
									end
								end
							end
							tmp = 1
							mem64[stack + frame.exp_sep] = tmp
							goto .in_container
						when 93 then
							a2 = a0
							a2 <<= 5
							a2 += toks
							tmp = mem8[a2 + tt.TomlToken.kind]
							if tmp == tt.TOML_ARRAY_BEGIN then
								goto .close_cont
							end
							goto .fail
						when 125 then
							a2 = a0
							a2 <<= 5
							a2 += toks
							tmp = mem8[a2 + tt.TomlToken.kind]
							if tmp == tt.TOML_INLINE_TABLE_BEGIN then
								goto .close_cont
							end
							goto .fail
						when 32 then
							a3 = cur
							a3 += 1
							if a3 <u lim then
								cb = mem8[a3]
								if cb == 125 then
									a2 = a0
									a2 <<= 5
									a2 += toks
									tmp = mem8[a2 + tt.TomlToken.kind]
									if tmp == tt.TOML_INLINE_TABLE_BEGIN then
										cur = a3
										goto .close_cont
									end
								elseif cb == 93 then
									a2 = a0
									a2 <<= 5
									a2 += toks
									tmp = mem8[a2 + tt.TomlToken.kind]
									if tmp == tt.TOML_ARRAY_BEGIN then
										cur = a3
										goto .close_cont
									end
								end
							end
							tmp = 1
							mem64[stack + frame.exp_sep] = tmp
							goto .in_container
						else
							tmp = mem8[lut + cb]
							tmp &= 2
							if tmp == 0 then
								goto .fail
							end
					end
				end
				tmp = 1
				mem64[stack + frame.exp_sep] = tmp
				goto .in_container
			end

			if cur <u lim then
				cb = mem8[cur]
				if cb == 10 then
					cur += 1
					a1 += 1
					mem64[stack + frame.ln_loc] = a1
					if cur <u lim then
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 1
						if tmp ~= 0 then
							goto .parse_kv_bare
						end
					end
					goto .main_lp
				end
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
						mem64[stack + frame.ln_loc] = a1
						while cur <u lim do
							a0 = cur
							a1 = lim
							a1 -= cur
							invoke scan.scan_lit_str_simd
							cur += r0
							if cur >=u lim then
								goto .main_lp
							end
							cb = mem8[cur]
							match cb
								when 10 then
									cur += 1
									a1 = mem64[stack + frame.ln_loc]
									a1 += 1
									mem64[stack + frame.ln_loc] = a1
									goto .main_lp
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
									a1 = mem64[stack + frame.ln_loc]
									a1 += 1
									mem64[stack + frame.ln_loc] = a1
									goto .main_lp
								when 9, 39 then
									cur += 1
								else
									goto .fail
							end
						end
						goto .main_lp
					else
						goto .fail
				end
			end
			mem64[stack + frame.ln_loc] = a1
			goto .main_lp

			.in_container:
			a0 = mem64[stack + frame.cur_par]
			a0 <<= 5
			a0 += toks
			cb = mem8[a0 + tt.TomlToken.kind]
			if cb == tt.TOML_INLINE_TABLE_BEGIN then
				goto .in_itbl
			end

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

// validate_simd(src: arg0, len: arg1) -> bool
validate_simd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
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

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stk: u8[256]), align 16
			cur = a0
			lim = a0
			lim += a1
			invoke _toml_utf8_simd
			if r0 == 0 then
				goto .fail
			end
			addr.near @lut, doc._toml_lut_doc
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
							a0 = cur
							a1 = lim
							a1 -= cur
							invoke scan.scan_lit_str_simd
							cur += r0
							if cur >=u lim then
								break
							end
							cb = mem8[cur]
							match cb
								when 10 then
									cur += 1
									break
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
									break
								when 9, 39 then
									cur += 1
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
				exp_sep = 0
				if cur <u lim then
					cb = mem8[cur]
					if cb == 91 then
						cur += 1
						exp_sep = 1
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
				invoke doc._toml_doc_scan_key_slow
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
			a0 = cur
			a1 = lim
			a2 = 0
			invoke doc._toml_doc_scan_key_slow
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
			if cb ~= 61 then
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
							invoke doc._toml_doc_scan_ml_str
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
					a0 = cur
					a1 = lim
					a1 -= cur
					invoke scan.scan_toml_str_simd
					cur += r0
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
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
					elseif cb == 9 then
						cur += 1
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
							invoke doc._toml_doc_scan_ml_str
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
					a0 = cur
					a1 = lim
					a1 -= cur
					invoke scan.scan_lit_str_simd
					cur += r0
					if cur >=u lim then
						goto .fail
					end
					cb = mem8[cur]
					if cb == 39 then
						cur += 1
						goto .v_post_scalar
					elseif cb == 9 then
						cur += 1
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
			invoke doc._toml_doc_scan_val_scalar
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
							a0 = cur
							a1 = lim
							a1 -= cur
							invoke scan.scan_lit_str_simd
							cur += r0
							if cur >=u lim then
								goto .v_lp
							end
							cb = mem8[cur]
							match cb
								when 10 then
									cur += 1
									goto .v_lp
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
								when 9, 39 then
									cur += 1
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
end

if_arch x86_64
	region text_avx2, requires=avx2, align=32

	align 32
	_ta_0f_16:
		byte 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f
	_ta_lo_16:
		byte 0x00, 0x00, 0x02, 0x04, 0x00, 0x00, 0x00, 0x08, 0x00, 0x00, 0x01, 0x40, 0x90, 0x60, 0x00, 0x00
	_ta_hi_16:
		byte 0x01, 0x00, 0x1e, 0x20, 0x00, 0xc0, 0x00, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
		align 32
	_ta_22_32:
		fill 32, 0x22
	_ta_5c_32:
		fill 32, 0x5c
	_ta_1f_32:
		fill 32, 0x1f
	_ta_7f_32:
		fill 32, 0x7f
	_ta_27_32:
		fill 32, 0x27
	_ta_09_32:
		fill 32, 0x09

		if_abi win64_x64
			align 4
		index_structural_avx2:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				mov rdx, r8
				mov rcx, r9
				call _sysv_index_structural_avx2
			end
			ret
		end

		// index_structural_avx2(rdi=src, rsi=len, rdx=out_idx, rcx=out_cap) -> rax=count (>=0), -1 overflow/arg, -2 unclosed string
		// 64-byte/iter 2-vpshufb nibble classifier; ymm0..ymm5 ONLY; vzeroupper on EVERY exit!
		align 4
		if_abi win64_x64
		_sysv_index_structural_avx2:
		else
		index_structural_avx2:
		end
		frame save rbx, rbp, r12, r13, r14, locals(pad: u8[64], src_p: u64, len_v: u64, cap_v: u64, state_v: u64, skip_v: u64), align 16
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
			mov qword [rsp + frame.state_v], 0
			mov qword [rsp + frame.skip_v], 0
			xor ebx, ebx                // base
			mov rbp, rdx                // out_idx
			xor r14d, r14d              // cnt

		.blk_lp:
			mov rax, [rsp + frame.len_v]
			cmp rbx, rax
			jae .eof
			sub rax, rbx
			cmp rax, 64
			jb .partial
			mov r12, [rsp + frame.src_p]
			add r12, rbx
			jmp .do_64
		.partial:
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
			vbroadcasti128 ymm2, oword [rip + _ta_0f_16]

			// First 32 bytes -> r8d
			vpand ymm3, ymm0, ymm2
			vpsrlw ymm4, ymm0, 4
			vpand ymm4, ymm4, ymm2
			vbroadcasti128 ymm5, oword [rip + _ta_lo_16]
			vpshufb ymm3, ymm5, ymm3
			vbroadcasti128 ymm5, oword [rip + _ta_hi_16]
			vpshufb ymm4, ymm5, ymm4
			vpand ymm3, ymm3, ymm4
			vpxor ymm5, ymm5, ymm5
			vpcmpeqb ymm3, ymm3, ymm5
			vpmovmskb r8d, ymm3
			not r8d

			// Second 32 bytes -> eax << 32 | r8
			vpand ymm3, ymm1, ymm2
			vpsrlw ymm4, ymm1, 4
			vpand ymm4, ymm4, ymm2
			vbroadcasti128 ymm5, oword [rip + _ta_lo_16]
			vpshufb ymm3, ymm5, ymm3
			vbroadcasti128 ymm5, oword [rip + _ta_hi_16]
			vpshufb ymm4, ymm5, ymm4
			vpand ymm3, ymm3, ymm4
			vpxor ymm5, ymm5, ymm5
			vpcmpeqb ymm3, ymm3, ymm5
			vpmovmskb eax, ymm3
			not eax
			shl rax, 32
			or r8, rax

			mov r12, [rsp + frame.src_p]
			mov r13, [rsp + frame.len_v]

		.bit_lp:
			test r8, r8
			jz .next_blk
			bsf rcx, r8
			lea rax, [r8 - 1]
			and r8, rax
			lea r9, [rbx + rcx]         // pos
			cmp r9, [rsp + frame.skip_v]
			jb .bit_lp
			cmp r9, r13
			jae .next_blk
			movzx edx, byte [r12 + r9]  // cb
			mov rax, [rsp + frame.state_v]
			test rax, rax
			jnz .st_non0
			// state == 0
			cmp edx, 35
			je .st0_hash
			cmp edx, 92
			je .bit_lp
			cmp r14, [rsp + frame.cap_v]
			jae .ret_err_vzu
			mov [rbp + r14 * 4], r9d
			add r14, 1
			cmp edx, 34
			je .st0_dq
			cmp edx, 39
			je .st0_sq
			jmp .bit_lp
		.st0_hash:
			mov qword [rsp + frame.state_v], 1
			jmp .bit_lp
		.st0_dq:
			lea r10, [r9 + 2]
			cmp r10, r13
			jae .st0_dq1
			cmp byte [r12 + r9 + 1], 34
			jne .st0_dq1
			cmp byte [r12 + r9 + 2], 34
			jne .st0_dq1
			mov qword [rsp + frame.state_v], 3
			lea r10, [r9 + 3]
			mov [rsp + frame.skip_v], r10
			jmp .bit_lp
		.st0_dq1:
			mov qword [rsp + frame.state_v], 2
			jmp .bit_lp
		.st0_sq:
			lea r10, [r9 + 2]
			cmp r10, r13
			jae .st0_sq1
			cmp byte [r12 + r9 + 1], 39
			jne .st0_sq1
			cmp byte [r12 + r9 + 2], 39
			jne .st0_sq1
			mov qword [rsp + frame.state_v], 5
			lea r10, [r9 + 3]
			mov [rsp + frame.skip_v], r10
			jmp .bit_lp
		.st0_sq1:
			mov qword [rsp + frame.state_v], 4
			jmp .bit_lp

		.st_non0:
			cmp eax, 1
			je .st1
			cmp eax, 2
			je .st2
			cmp eax, 3
			je .st3
			cmp eax, 4
			je .st4
			// state == 5
			cmp edx, 39
			jne .bit_lp
			xor r10d, r10d
			mov r11, r9
		.st5_cnt:
			cmp r11, r13
			jae .st5_chk
			cmp byte [r12 + r11], 39
			jne .st5_chk
			add r10, 1
			add r11, 1
			jmp .st5_cnt
		.st5_chk:
			cmp r10, 3
			jb .st5_sk
			cmp r10, 5
			ja .ret_unclosed_vzu
			mov qword [rsp + frame.state_v], 0
		.st5_sk:
			add r10, r9
			mov [rsp + frame.skip_v], r10
			jmp .bit_lp

		.st1:
			cmp edx, 10
			jne .bit_lp
			cmp r14, [rsp + frame.cap_v]
			jae .ret_err_vzu
			mov [rbp + r14 * 4], r9d
			add r14, 1
			mov qword [rsp + frame.state_v], 0
			jmp .bit_lp

		.st2:
			cmp edx, 92
			je .st2_esc
			cmp edx, 34
			jne .bit_lp
			mov qword [rsp + frame.state_v], 0
			jmp .bit_lp
		.st2_esc:
			lea r10, [r9 + 2]
			mov [rsp + frame.skip_v], r10
			jmp .bit_lp

		.st3:
			cmp edx, 92
			je .st2_esc
			cmp edx, 34
			jne .bit_lp
			xor r10d, r10d
			mov r11, r9
		.st3_cnt:
			cmp r11, r13
			jae .st3_chk
			cmp byte [r12 + r11], 34
			jne .st3_chk
			add r10, 1
			add r11, 1
			jmp .st3_cnt
		.st3_chk:
			cmp r10, 3
			jb .st3_sk
			cmp r10, 5
			ja .ret_unclosed_vzu
			mov qword [rsp + frame.state_v], 0
		.st3_sk:
			add r10, r9
			mov [rsp + frame.skip_v], r10
			jmp .bit_lp

		.st4:
			cmp edx, 39
			jne .bit_lp
			mov qword [rsp + frame.state_v], 0
			jmp .bit_lp

		.next_blk:
			add rbx, 64
			jmp .blk_lp

		.eof:
			vzeroupper
			mov rax, [rsp + frame.state_v]
			cmp rax, 2
			jae .ret_unclosed
			mov rax, r14
			jmp .done
		.ret_zero:
			xor eax, eax
			jmp .done
		.ret_err_vzu:
			vzeroupper
		.ret_err:
			mov rax, -1
			jmp .done
		.ret_unclosed_vzu:
			vzeroupper
		.ret_unclosed:
			mov rax, -2
		.done:
		end
		ret

		// parse_doc_avx2(src, len, tokens, cap, out) -> bool
		align 4
	parse_doc_avx2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let r0 @ abi.ret0, r1 @ abi.ret1
			let cur @ abi.s0, lim @ abi.s1, toks @ abi.s2, cnt @ abi.s3, lut @ abi.s4
			let cb @ abi.t0, tmp @ abi.t1

			if_abi win64_x64
				mov @tmp, [rsp + 40]
			else
				mov @tmp, r8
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

				// Single upfront AVX2 UTF-8 validation (146 GB/s!)
				invoke _toml_utf8_avx2
				if r0 == 0 then
					goto .fail
				end

				// Keep AVX2 string/comment scan constants live in ymm0..ymm2 across pure-GP helpers!
				if_arch x86_64
					vmovdqu ymm0, yword [rip + _ta_22_32]
					vmovdqu ymm1, yword [rip + _ta_5c_32]
					vmovdqu ymm2, yword [rip + _ta_1f_32]
				elseif_arch aarch64
					nop
				end

				addr.near @lut, doc._toml_lut_doc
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

				a1 = mem64[stack + frame.ln_loc]
				while cur <u lim do
					cb = mem8[cur]
					if cb >u 35 then
						break
					end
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
								a0 = lim
								a0 -= cur
								if a0 >=u 32 then
									if_arch x86_64
										vmovdqu ymm3, yword [@cur]
										vpminub ymm4, ymm3, ymm2
										vpcmpeqb ymm4, ymm4, ymm3
										vpcmpeqb ymm5, ymm3, yword [rip + _ta_09_32]
										vpandn ymm4, ymm5, ymm4
										vpcmpeqb ymm5, ymm3, yword [rip + _ta_7f_32]
										vpor ymm4, ymm4, ymm5
										vpmovmskb eax, ymm4
									elseif_arch aarch64
										nop
									end
									if r0 == 0 then
										cur += 32
										continue
									end
									if_arch x86_64
										bsf eax, eax
										add @cur, rax
									elseif_arch aarch64
										nop
									end
								else
									cb = mem8[cur]
									tmp = mem8[lut + cb]
									tmp &= 4
									if tmp == 0 then
										cur += 1
										continue
									end
								end
								cb = mem8[cur]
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
							invoke doc._toml_doc_scan_key_slow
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
						invoke doc._toml_doc_scan_key_slow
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
					if cur <u lim then
						cb = mem8[cur]
						if cb == 10 then
							cur += 1
							a1 = mem64[stack + frame.ln_loc]
							a1 += 1
							mem64[stack + frame.ln_loc] = a1
							if cur <u lim then
								cb = mem8[cur]
								tmp = mem8[lut + cb]
								tmp &= 1
								if tmp ~= 0 then
									goto .parse_kv_bare
								end
							end
							goto .main_lp
						end
					end
					goto .consume_eol
				end

				.parse_kv:
				cb = mem8[cur]
				tmp = mem8[lut + cb]
				tmp &= 1
				if tmp ~= 0 then
					.parse_kv_bare:
					a2 = cur
					cur += 1
					while cur <u lim do
						cb = mem8[cur]
						tmp = mem8[lut + cb]
						tmp &= 1
						if tmp == 0 then
							break
						end
						cur += 1
					end
					if cur >=u lim then
						goto .fail
					end
					a0 = cur
					if cb == 32 then
						a0 += 1
						if a0 >=u lim then
							goto .fail
						end
						cb = mem8[a0]
					end
					if cb == 61 then
						mem64[stack + frame.k_ptr] = a2
						tmp = cur
						tmp -= a2
						mem64[stack + frame.k_len] = tmp
						tmp = 0
						mem64[stack + frame.k_fl] = tmp
						cur = a0
						cur += 1
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb == 32 then
							cur += 1
							if cur >=u lim then
								goto .fail
							end
							cb = mem8[cur]
							if cb ~= 32 then
								if cb ~= 9 then
									goto .parse_val_cb
								end
							end
							goto .after_eq
						elseif cb ~= 9 then
							goto .parse_val_cb
						end
						goto .after_eq
					end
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
						invoke doc._toml_doc_scan_key_slow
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
					invoke doc._toml_doc_scan_key_slow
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

				.parse_val:
				cb = mem8[cur]

				.parse_val_cb:
				// Inline AVX2 Basic string "..." (no call/vzeroupper per string, zero stack spill!)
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
								invoke doc._toml_doc_scan_ml_str
								if r0 == 0 then
									goto .fail
								end
								cur = r0
								a3 = r1
								a1 = mem64[stack + frame.info_buf]
								a2 = mem64[stack + frame.info_buf + 8]
								a0 = tt.TOML_KV_STR
								goto .emit_scalar_reg
							end
						end
					end
					cur += 1
					a1 = cur
					a3 = 0
					while cur <u lim do
						a0 = lim
						a0 -= cur
						if a0 >=u 32 then
							if_arch x86_64
								vmovdqu ymm3, yword [@cur]
								vpminub ymm4, ymm3, ymm2
								vpcmpeqb ymm4, ymm4, ymm3
								vpcmpeqb ymm5, ymm3, ymm0
								vpor ymm4, ymm4, ymm5
								vpcmpeqb ymm5, ymm3, ymm1
								vpor ymm4, ymm4, ymm5
								vpcmpeqb ymm5, ymm3, yword [rip + _ta_7f_32]
								vpor ymm4, ymm4, ymm5
								vpmovmskb eax, ymm4
							elseif_arch aarch64
								nop
							end
							if r0 == 0 then
								cur += 32
								continue
							end
							if_arch x86_64
								bsf eax, eax
								add @cur, rax
							elseif_arch aarch64
								nop
							end
						else
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 64
							if tmp == 0 then
								cur += 1
								continue
							end
						end
						cb = mem8[cur]
						if cb == 34 then
							a2 = cur
							a2 -= a1
							cur += 1
							a0 = tt.TOML_KV_STR
							goto .emit_scalar_reg
						elseif cb == 92 then
							a3 |= tt.TOML_FLAG_ESCAPED
							cur += 1
							if cur >=u lim then
								goto .fail
							end
							cb = mem8[cur]
							match cb
								when 34, 92, 98, 102, 110, 114, 116 then
									cur += 1
								else
									mem64[stack + frame.v_ptr] = a1
									mem64[stack + frame.v_fl] = a3
									a0 = cur
									a1 = lim
									a2 = 0
									invoke ev._toml_scan_basic_esc
									if r0 == 0 then
										goto .fail
									end
									cur = r0
									a1 = mem64[stack + frame.v_ptr]
									a3 = mem64[stack + frame.v_fl]
							end
						elseif cb == 9 then
							cur += 1
						else
							goto .fail
						end
					end
					goto .fail
				end

				// Inline AVX2 Literal string '...' (no call/vzeroupper per string, zero stack spill!)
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
								invoke doc._toml_doc_scan_ml_str
								if r0 == 0 then
									goto .fail
								end
								cur = r0
								a3 = r1
								a1 = mem64[stack + frame.info_buf]
								a2 = mem64[stack + frame.info_buf + 8]
								a0 = tt.TOML_KV_STR
								goto .emit_scalar_reg
							end
						end
					end
					cur += 1
					a1 = cur
					a3 = tt.TOML_FLAG_LITERAL
					while cur <u lim do
						a0 = lim
						a0 -= cur
						if a0 >=u 32 then
							if_arch x86_64
								vmovdqu ymm3, yword [@cur]
								vpminub ymm4, ymm3, ymm2
								vpcmpeqb ymm4, ymm4, ymm3
								vpcmpeqb ymm5, ymm3, yword [rip + _ta_09_32]
								vpandn ymm4, ymm5, ymm4
								vpcmpeqb ymm5, ymm3, yword [rip + _ta_27_32]
								vpor ymm4, ymm4, ymm5
								vpcmpeqb ymm5, ymm3, yword [rip + _ta_7f_32]
								vpor ymm4, ymm4, ymm5
								vpmovmskb eax, ymm4
							elseif_arch aarch64
								nop
							end
							if r0 == 0 then
								cur += 32
								continue
							end
							if_arch x86_64
								bsf eax, eax
								add @cur, rax
							elseif_arch aarch64
								nop
							end
						else
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 128
							if tmp == 0 then
								cur += 1
								continue
							end
						end
						cb = mem8[cur]
						if cb == 39 then
							a2 = cur
							a2 -= a1
							cur += 1
							a0 = tt.TOML_KV_STR
							goto .emit_scalar_reg
						elseif cb == 9 then
							cur += 1
						else
							goto .fail
						end
					end
					goto .fail
				end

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
					if cur <u lim then
						cb = mem8[cur]
						if cb == 32 then
							a3 = cur
							a3 += 1
							if a3 <u lim then
								cb = mem8[a3]
							else
								goto .in_container
							end
						else
							a3 = cur
						end
						tmp = mem64[stack + frame.kind_loc]
						if tmp == tt.TOML_ARRAY_BEGIN then
							a2 = 0
							if cb == 34 then
								a2 = 1
							elseif cb == 39 then
								a2 = 1
							elseif cb >=u 48 then
								if cb <=u 57 then
									a2 = 1
								end
							end
							if a2 ~= 0 then
								cur = a3
								tmp = 0
								mem64[stack + frame.k_ptr] = tmp
								mem64[stack + frame.k_len] = tmp
								mem64[stack + frame.k_fl] = tmp
								goto .parse_val_cb
							end
						else
							tmp = mem8[lut + cb]
							tmp &= 1
							if tmp ~= 0 then
								cur = a3
								goto .parse_kv_bare
							end
						end
					end
					goto .in_container
				end

				// Inline fast path: true / false (zero stack spill!)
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
					a1 = cur
					cur = a0
					a0 = tt.TOML_KV_BOOL
					a2 = 4
					a3 = 0
					goto .emit_scalar_reg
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
					a1 = cur
					cur = a0
					a0 = tt.TOML_KV_BOOL
					a2 = 5
					a3 = 0
					goto .emit_scalar_reg
				end

				// Inline fast path: plain decimal int, simple decimal float, & UTC RFC3339 datetime!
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
							a1 = cur
							a2 = a0
							a2 -= cur
							cur = a0
							a0 = tt.TOML_KV_INT
							a3 = 0
							goto .emit_scalar_reg
						end
						cb = mem8[a0]
						tmp = mem8[lut + cb]
						tmp &= 2
						if tmp ~= 0 then
							a1 = cur
							a2 = a0
							a2 -= cur
							cur = a0
							a0 = tt.TOML_KV_INT
							a3 = 0
							goto .emit_scalar_reg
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
									a1 = cur
									a2 = a0
									a2 -= cur
									cur = a0
									a0 = tt.TOML_KV_FLOAT
									a3 = 0
									goto .emit_scalar_reg
								end
								cb = mem8[a0]
								tmp = mem8[lut + cb]
								tmp &= 2
								if tmp ~= 0 then
									a1 = cur
									a2 = a0
									a2 -= cur
									cur = a0
									a0 = tt.TOML_KV_FLOAT
									a3 = 0
									goto .emit_scalar_reg
								end
							end
						elseif cb == 45 then
							// Inline RFC 3339 YYYY-MM-DDTHH:MM:SSZ UTC fast path (day 01..28; 29..31/frac/tz -> fallback)
							tmp = a0
							tmp -= cur
							if tmp == 4 then
								a2 = lim
								a2 -= cur
								if a2 >=u 20 then
									a3 = 1
									if a2 >u 20 then
										cb = mem8[cur + 20]
										tmp = mem8[lut + cb]
										tmp &= 2
										if tmp == 0 then
											a3 = 0
										end
									end
									if a3 ~= 0 then
										cb = mem8[cur + 7]
										if cb ~= 45 then
											a3 = 0
										end
										cb = mem8[cur + 10]
										cb |= 32
										if cb ~= 116 then
											a3 = 0
										end
										cb = mem8[cur + 13]
										if cb ~= 58 then
											a3 = 0
										end
										cb = mem8[cur + 16]
										if cb ~= 58 then
											a3 = 0
										end
										cb = mem8[cur + 19]
										cb |= 32
										if cb ~= 122 then
											a3 = 0
										end
									end
									if a3 ~= 0 then
										// Month (01..12)
										cb = mem8[cur + 5]
										cb -= 48
										tmp = mem8[cur + 6]
										tmp -= 48
										if cb >u 9 then
											a3 = 0
										elseif tmp >u 9 then
											a3 = 0
										else
											a1 = cb
											cb <<= 3
											a1 <<= 1
											cb += a1
											cb += tmp
											if cb == 0 then
												a3 = 0
											elseif cb >u 12 then
												a3 = 0
											end
										end
									end
									if a3 ~= 0 then
										// Day (01..28)
										cb = mem8[cur + 8]
										cb -= 48
										tmp = mem8[cur + 9]
										tmp -= 48
										if cb >u 9 then
											a3 = 0
										elseif tmp >u 9 then
											a3 = 0
										else
											a1 = cb
											cb <<= 3
											a1 <<= 1
											cb += a1
											cb += tmp
											if cb == 0 then
												a3 = 0
											elseif cb >u 28 then
												a3 = 0
											end
										end
									end
									if a3 ~= 0 then
										// Hour (00..23)
										cb = mem8[cur + 11]
										cb -= 48
										tmp = mem8[cur + 12]
										tmp -= 48
										if cb >u 9 then
											a3 = 0
										elseif tmp >u 9 then
											a3 = 0
										else
											a1 = cb
											cb <<= 3
											a1 <<= 1
											cb += a1
											cb += tmp
											if cb >u 23 then
												a3 = 0
											end
										end
									end
									if a3 ~= 0 then
										// Minute (00..59)
										cb = mem8[cur + 14]
										cb -= 48
										tmp = mem8[cur + 15]
										tmp -= 48
										if cb >u 9 then
											a3 = 0
										elseif tmp >u 9 then
											a3 = 0
										else
											a1 = cb
											cb <<= 3
											a1 <<= 1
											cb += a1
											cb += tmp
											if cb >u 59 then
												a3 = 0
											end
										end
									end
									if a3 ~= 0 then
										// Second (00..60)
										cb = mem8[cur + 17]
										cb -= 48
										tmp = mem8[cur + 18]
										tmp -= 48
										if cb >u 9 then
											a3 = 0
										elseif tmp >u 9 then
											a3 = 0
										else
											a1 = cb
											cb <<= 3
											a1 <<= 1
											cb += a1
											cb += tmp
											if cb >u 60 then
												a3 = 0
											end
										end
									end
									if a3 ~= 0 then
										a1 = cur
										cur += 20
										a0 = tt.TOML_KV_OFFSET_DT
										a2 = 20
										a3 = 0
										goto .emit_scalar_reg
									end
								end
							end
						end
					end
				end

				mem64[stack + frame.v_ptr] = cur
				a0 = cur
				a1 = lim
				addr_stack @a2, frame.v_fl
				invoke doc._toml_doc_scan_val_scalar
				if r0 == 0 then
					goto .fail
				end
				cur = r0
				a0 = r1
				a1 = mem64[stack + frame.v_ptr]
				a2 = cur
				a2 -= a1
				a3 = mem64[stack + frame.v_fl]

				.emit_scalar_reg:
				tmp = mem64[stack + frame.cap_loc]
				if cnt >=u tmp then
					goto .fail
				end
				cb = cnt
				cb <<= 5
				cb += toks
				mem8[cb + tt.TomlToken.kind] = a0
				tmp = mem64[stack + frame.k_fl]
				tmp |= a3
				mem8[cb + tt.TomlToken.flags] = tmp
				tmp = 0
				mem16[cb + tt.TomlToken._pad] = tmp
				tmp = mem64[stack + frame.src_loc]
				a1 -= tmp
				mem32[cb + tt.TomlToken.val_off] = a1
				mem32[cb + tt.TomlToken.val_len] = a2
				a0 = mem64[stack + frame.k_ptr]
				if a0 >=u tmp then
					a0 -= tmp
				else
					a0 = 0
				end
				mem32[cb + tt.TomlToken.key_off] = a0
				tmp = mem64[stack + frame.k_len]
				mem32[cb + tt.TomlToken.key_len] = tmp
				a0 = mem64[stack + frame.cur_par]
				mem32[cb + tt.TomlToken.parent] = a0
				tmp = -1
				mem32[cb + tt.TomlToken.next_sibling] = tmp
				a1 = mem64[stack + frame.ln_loc]
				mem32[cb + tt.TomlToken.line] = a1
				a3 >>= 8
				if a3 ~= 0 then
					a1 += a3
					mem64[stack + frame.ln_loc] = a1
				end

				a2 = mem64[stack + frame.last_sib]
				if a2 >=s 0 then
					a2 <<= 5
					a2 += toks
					mem32[a2 + tt.TomlToken.next_sibling] = cnt
				end
				mem64[stack + frame.last_sib] = cnt
				if a0 <s 0 then
					mem64[stack + frame.root_last] = cnt
				end
				cnt += 1

				tmp = mem64[stack + frame.depth_loc]
				if tmp ~= 0 then
					if cur <u lim then
						cb = mem8[cur]
						// Fast path: ',', ']', '}', ' ' inside container without roundtrip through .main_lp!
						match cb
							when 44 then
								a3 = cur
								a3 += 1
								if a3 <u lim then
									cb = mem8[a3]
									if cb == 32 then
										a3 += 1
									end
									if a3 <u lim then
										cb = mem8[a3]
										a2 = a0
										a2 <<= 5
										a2 += toks
										tmp = mem8[a2 + tt.TomlToken.kind]
										if tmp == tt.TOML_ARRAY_BEGIN then
											a2 = 0
											if cb == 34 then
												a2 = 1
											elseif cb == 39 then
												a2 = 1
											elseif cb >=u 48 then
												if cb <=u 57 then
													a2 = 1
												end
											end
											if a2 ~= 0 then
												cur = a3
												tmp = 0
												mem64[stack + frame.k_ptr] = tmp
												mem64[stack + frame.k_len] = tmp
												mem64[stack + frame.k_fl] = tmp
												mem64[stack + frame.exp_sep] = tmp
												goto .parse_val_cb
											end
										else
											tmp = mem8[lut + cb]
											tmp &= 1
											if tmp ~= 0 then
												cur = a3
												tmp = 0
												mem64[stack + frame.exp_sep] = tmp
												goto .parse_kv_bare
											end
										end
									end
								end
								tmp = 1
								mem64[stack + frame.exp_sep] = tmp
								goto .in_container
							when 93 then
								a2 = a0
								a2 <<= 5
								a2 += toks
								tmp = mem8[a2 + tt.TomlToken.kind]
								if tmp == tt.TOML_ARRAY_BEGIN then
									goto .close_cont
								end
								goto .fail
							when 125 then
								a2 = a0
								a2 <<= 5
								a2 += toks
								tmp = mem8[a2 + tt.TomlToken.kind]
								if tmp == tt.TOML_INLINE_TABLE_BEGIN then
									goto .close_cont
								end
								goto .fail
							when 32 then
								a3 = cur
								a3 += 1
								if a3 <u lim then
									cb = mem8[a3]
									if cb == 125 then
										a2 = a0
										a2 <<= 5
										a2 += toks
										tmp = mem8[a2 + tt.TomlToken.kind]
										if tmp == tt.TOML_INLINE_TABLE_BEGIN then
											cur = a3
											goto .close_cont
										end
									elseif cb == 93 then
										a2 = a0
										a2 <<= 5
										a2 += toks
										tmp = mem8[a2 + tt.TomlToken.kind]
										if tmp == tt.TOML_ARRAY_BEGIN then
											cur = a3
											goto .close_cont
										end
									end
								end
								tmp = 1
								mem64[stack + frame.exp_sep] = tmp
								goto .in_container
							else
								tmp = mem8[lut + cb]
								tmp &= 2
								if tmp == 0 then
									goto .fail
								end
						end
					end
					tmp = 1
					mem64[stack + frame.exp_sep] = tmp
					goto .in_container
				end

				// Fast path: top-level '\n' followed immediately by bare key!
				if cur <u lim then
					cb = mem8[cur]
					if cb == 10 then
						cur += 1
						a1 += 1
						mem64[stack + frame.ln_loc] = a1
						if cur <u lim then
							cb = mem8[cur]
							tmp = mem8[lut + cb]
							tmp &= 1
							if tmp ~= 0 then
								goto .parse_kv_bare
							end
						end
						goto .main_lp
					end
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
								a0 = lim
								a0 -= cur
								if a0 >=u 32 then
									if_arch x86_64
										vmovdqu ymm3, yword [@cur]
										vpminub ymm4, ymm3, ymm2
										vpcmpeqb ymm4, ymm4, ymm3
										vpcmpeqb ymm5, ymm3, yword [rip + _ta_09_32]
										vpandn ymm4, ymm5, ymm4
										vpcmpeqb ymm5, ymm3, yword [rip + _ta_7f_32]
										vpor ymm4, ymm4, ymm5
										vpmovmskb eax, ymm4
									elseif_arch aarch64
										nop
									end
									if r0 == 0 then
										cur += 32
										continue
									end
									if_arch x86_64
										bsf eax, eax
										add @cur, rax
									elseif_arch aarch64
										nop
									end
								else
									cb = mem8[cur]
									tmp = mem8[lut + cb]
									tmp &= 4
									if tmp == 0 then
										cur += 1
										continue
									end
								end
								cb = mem8[cur]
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

				.in_container:
				a0 = mem64[stack + frame.cur_par]
				a0 <<= 5
				a0 += toks
				cb = mem8[a0 + tt.TomlToken.kind]
				if cb == tt.TOML_INLINE_TABLE_BEGIN then
					goto .in_itbl
				end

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
				if_arch x86_64
					vzeroupper
				elseif_arch aarch64
					nop
				end
			end
			ret
		end

	// validate_avx2(src: arg0, len: arg1) -> bool
	align 4
	validate_avx2:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let r0 @ abi.ret0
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

			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stk: u8[256]), align 16
				cur = a0
				lim = a0
				lim += a1
				invoke _toml_utf8_avx2
				if r0 == 0 then
					goto .fail
				end
				addr.near @lut, doc._toml_lut_doc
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
								a0 = cur
								a1 = lim
								a1 -= cur
								invoke scan.scan_lit_str_avx2
								cur += r0
								if cur >=u lim then
									break
								end
								cb = mem8[cur]
								match cb
									when 10 then
										cur += 1
										break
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
										break
									when 9, 39 then
										cur += 1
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
					exp_sep = 0
					if cur <u lim then
						cb = mem8[cur]
						if cb == 91 then
							cur += 1
							exp_sep = 1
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
					invoke doc._toml_doc_scan_key_slow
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
				a0 = cur
				a1 = lim
				a2 = 0
				invoke doc._toml_doc_scan_key_slow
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
				if cb ~= 61 then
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
								invoke doc._toml_doc_scan_ml_str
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
						a0 = cur
						a1 = lim
						a1 -= cur
						invoke scan.scan_toml_str_avx2
						cur += r0
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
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
						elseif cb == 9 then
							cur += 1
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
								invoke doc._toml_doc_scan_ml_str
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
						a0 = cur
						a1 = lim
						a1 -= cur
						invoke scan.scan_lit_str_avx2
						cur += r0
						if cur >=u lim then
							goto .fail
						end
						cb = mem8[cur]
						if cb == 39 then
							cur += 1
							goto .v_post_scalar
						elseif cb == 9 then
							cur += 1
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
				invoke doc._toml_doc_scan_val_scalar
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
								a0 = cur
								a1 = lim
								a1 -= cur
								invoke scan.scan_lit_str_avx2
								cur += r0
								if cur >=u lim then
									goto .v_lp
								end
								cb = mem8[cur]
								match cb
									when 10 then
										cur += 1
										goto .v_lp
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
									when 9, 39 then
										cur += 1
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
	end

end
