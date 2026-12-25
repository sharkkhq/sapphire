// std/parse.asm — Layer 1: Freestanding Slice-Bounded Text & Number Scanner (Dual-Arch / 6-ABI)
// Dependencies: none (zero OS, zero libc, zero heap). Emits 0 bytes on import, pin-safe (preserves x18/x28/r15).
// Regions:
//   - text    : pure integer/ASCII scanners (zero FP/SIMD instructions, no requires=)
//   - text_fp : IEEE-754 f64/f32 decimal+scientific scanners (requires=asimd on AArch64, SSE2 on x86-64)
//
// Convention: prefix scanners take (cur, end) and return next_ptr (0 on fail),
// distinct from std/fmt.asm's whole-span (ptr, len) -> (val, ok) parsers.
// All routines are contract-verified by sapphire check --contracts.

module_version 1, 0, 0

// ---- Hydro FFI Signatures (declared once for portable/dual-arch import) ----
// hydro: function skip_ws(cur: *const u8, end: *const u8): *const u8
// hydro: function skip_hws(cur: *const u8, end: *const u8): *const u8
// hydro: function skip_hws_req(cur: *const u8, end: *const u8): *const u8
// hydro: function tok_eq(start: *const u8, end: *const u8, cstr: *const u8): bool
// hydro: function scan_u32(cur: *const u8, end: *const u8): (*const u8, u32)
// hydro: function scan_u64(cur: *const u8, end: *const u8): (*const u8, u64)
// hydro: function scan_i64(cur: *const u8, end: *const u8): (*const u8, i64)
// hydro: function scan_hex_u32(cur: *const u8, end: *const u8): (*const u8, u32)
// hydro: function scan_f64(cur: *const u8, end: *const u8): (*const u8, f64)
// hydro: function scan_f32(cur: *const u8, end: *const u8): (*const u8, f32)
// hydro: function scan_f64_bits(cur: *const u8, end: *const u8): (*const u8, u64)
// hydro: function scan_f32_bits(cur: *const u8, end: *const u8): (*const u8, u32)

if_arch aarch64

	// ============================================================================
	// Machine-Checkable Contracts
	// ============================================================================

	contract skip_ws
		inputs    x0, x1
		outputs   x0
		clobbers  x2, flags
		stack_max 0
		stack_net 0
	end

	contract skip_hws
		inputs    x0, x1
		outputs   x0
		clobbers  x2, flags
		stack_max 0
		stack_net 0
	end

	contract skip_hws_req
		inputs    x0, x1
		outputs   x0
		clobbers  x2, flags
		stack_max 0
		stack_net 0
	end

	contract tok_eq
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x3..x6, flags
		stack_max 0
		stack_net 0
	end

	contract scan_u32
		inputs    x0, x1
		outputs   x0, x1
		clobbers  x2..x6, flags
		stack_max 0
		stack_net 0
	end

	contract scan_u64
		inputs    x0, x1
		outputs   x0, x1
		clobbers  x2..x7, flags
		stack_max 0
		stack_net 0
	end

	contract scan_i64
		inputs    x0, x1
		outputs   x0, x1
		clobbers  x2..x7, x9..x10, flags
		stack_max 0
		stack_net 0
	end

	contract scan_hex_u32
		inputs    x0, x1
		outputs   x0, x1
		clobbers  x2..x5, flags
		stack_max 0
		stack_net 0
	end

	contract scan_f64
		inputs    x0, x1
		outputs   x0, v0
		clobbers  x1..x7, x9..x15, v1..v2, flags
		stack_max 0
		stack_net 0
	end

	contract scan_f32
		inputs    x0, x1
		outputs   x0, v0
		clobbers  x1..x7, x9..x15, v1..v2, flags
		stack_max 16
		stack_net 0
	end

	if_abi none
	else
		contract scan_f64_bits
			inputs    x0, x1
			outputs   x0, x1
			clobbers  x2..x7, x9..x15, v0..v2, flags
			stack_max 16
			stack_net 0
		end

		contract scan_f32_bits
			inputs    x0, x1
			outputs   x0, x1
			clobbers  x2..x7, x9..x15, v0..v2, flags
			stack_max 32
			stack_net 0
		end
	end

	// ============================================================================
	// Region `text` — Pure Scalar/Integer Scanners (Zero FP/SIMD)
	// ============================================================================

	region text, align=16

	// skip_ws(x0=cur, x1=end) -> x0=next (skips space 0x20, tab 0x09, LF 0x0a, CR 0x0d)
	skip_ws:
	.lp:
		cmp x0, x1
		b.hs .done
		ldrb w2, [x0]
		cmp w2, 0x20
		b.eq .adv
		cmp w2, 0x09
		b.eq .adv
		cmp w2, 0x0a
		b.eq .adv
		cmp w2, 0x0d
		b.ne .done
	.adv:
		add x0, x0, 1
		b .lp
	.done:
		ret

		// skip_hws(x0=cur, x1=end) -> x0=next (skips horizontal space 0x20 and tab 0x09)
	skip_hws:
	.lp:
		cmp x0, x1
		b.hs .done
		ldrb w2, [x0]
		cmp w2, 0x20
		b.eq .adv
		cmp w2, 0x09
		b.ne .done
	.adv:
		add x0, x0, 1
		b .lp
	.done:
		ret

		// skip_hws_req(x0=cur, x1=end) -> x0=next (0 if <1 horizontal ws or reaches end)
	skip_hws_req:
		cmp x0, x1
		b.hs .no
		ldrb w2, [x0]
		cmp w2, 0x20
		b.eq .lp
		cmp w2, 0x09
		b.ne .no
	.lp:
		add x0, x0, 1
		cmp x0, x1
		b.hs .no
		ldrb w2, [x0]
		cmp w2, 0x20
		b.eq .lp
		cmp w2, 0x09
		b.eq .lp
		ret
	.no:
		mov x0, 0
		ret

		// tok_eq(x0=start, x1=end, x2=nul_cstr*) -> x0=1 if exact byte match, else 0
	tok_eq:
		mov x3, x0
		mov x4, x2
	.lp:
		ldrb w5, [x4], 1
		cbz w5, .end_str
		cmp x3, x1
		b.hs .no
		ldrb w6, [x3], 1
		cmp w5, w6
		b.ne .no
		b .lp
	.end_str:
		cmp x3, x1
		b.ne .no
		mov x0, 1
		ret
	.no:
		mov x0, 0
		ret

		// scan_u32(x0=cur, x1=end) -> x0=next_ptr (0 on fail), x1=u32_val (zero-extended)
	scan_u32:
		cmp x0, x1
		b.hs .fail
		ldrb w2, [x0]
		sub w3, w2, '0'
		cmp w3, 9
		b.hi .fail
		mov x4, 0
		mov x5, 10
		movi x6, 0xffffffff
	.lp:
		cmp x0, x1
		b.hs .ok
		ldrb w2, [x0]
		sub w3, w2, '0'
		cmp w3, 9
		b.hi .ok
		madd x4, x4, x5, x3
		cmp x4, x6
		b.hi .fail
		add x0, x0, 1
		b .lp
	.ok:
		mov x1, x4
		ret
	.fail:
		mov x0, 0
		mov x1, 0
		ret

		// scan_u64(x0=cur, x1=end) -> x0=next_ptr (0 on fail), x1=u64_val
		// Exact overflow check: reject before acc*10+d when acc > U64_MAX/10 or (acc == U64_MAX/10 && d > 5).
	scan_u64:
		cmp x0, x1
		b.hs .fail
		ldrb w2, [x0]
		sub w3, w2, '0'
		cmp w3, 9
		b.hi .fail
		mov x4, 0
		mov x5, 10
		movi x6, 1844674407370955161        // UINT64_MAX / 10
	.lp:
		cmp x0, x1
		b.hs .ok
		ldrb w2, [x0]
		sub w3, w2, '0'
		cmp w3, 9
		b.hi .ok
		cmp x4, x6
		b.hi .fail
		b.lo .acc
		cmp x3, 5                           // UINT64_MAX % 10
		b.hi .fail
	.acc:
		madd x4, x4, x5, x3
		add x0, x0, 1
		b .lp
	.ok:
		mov x1, x4
		ret
	.fail:
		mov x0, 0
		mov x1, 0
		ret

		// scan_i64(x0=cur, x1=end) -> x0=next_ptr (0 on fail), x1=i64_val
		// Accepts optional '+' or '-', handles exact INT64_MIN (-9223372036854775808) and INT64_MAX.
	scan_i64:
		cmp x0, x1
		b.hs .fail
		mov w9, 0                           // neg = 0
		ldrb w2, [x0]
		cmp w2, '-'
		b.ne .chk_p
		mov w9, 1
		add x0, x0, 1
		b .dig0
	.chk_p:
		cmp w2, '+'
		b.ne .dig0
		add x0, x0, 1
	.dig0:
		cmp x0, x1
		b.hs .fail
		ldrb w2, [x0]
		sub w3, w2, '0'
		cmp w3, 9
		b.hi .fail
		mov x4, 0
		mov x5, 10
		movi x6, 922337203685477580         // INT64_MAX / 10
		mov x10, 7                          // max last digit for positive (8 for negative)
		add x10, x10, x9
	.lp:
		cmp x0, x1
		b.hs .ok
		ldrb w2, [x0]
		sub w3, w2, '0'
		cmp w3, 9
		b.hi .ok
		cmp x4, x6
		b.hi .fail
		b.lo .acc
		cmp x3, x10
		b.hi .fail
	.acc:
		madd x4, x4, x5, x3
		add x0, x0, 1
		b .lp
	.ok:
		cbz w9, .pos
		neg x4, x4                          // works cleanly for 0x8000000000000000 (INT64_MIN)!
	.pos:
		mov x1, x4
		ret
	.fail:
		mov x0, 0
		mov x1, 0
		ret

		// scan_hex_u32(x0=cur, x1=end) -> x0=next_ptr (0 on fail), x1=u32_val
		// Parses 1..8 raw hexadecimal digits [0-9a-fA-F] without 0x prefix; rejects overflow > 32 bits.
	scan_hex_u32:
		cmp x0, x1
		b.hs .fail
		mov x4, 0                           // acc
		mov w5, 0                           // saw_any
	.lp:
		cmp x0, x1
		b.hs .done
		ldrb w2, [x0]
		sub w3, w2, '0'
		cmp w3, 9
		b.ls .got
		orr w2, w2, 0x20                    // lowercase ASCII letter
		sub w3, w2, 'a'
		cmp w3, 5
		b.hi .done
		add w3, w3, 10
	.got:
		mov w5, 1
		// Reject overflow above 32 bits
		lsr x2, x4, 28
		cbnz x2, .fail
		lsl x4, x4, 4
		orr x4, x4, x3
		add x0, x0, 1
		b .lp
	.done:
		cbz w5, .fail
		mov x1, x4
		ret
	.fail:
		mov x0, 0
		mov x1, 0
		ret

	end

	// ============================================================================
	// Region `text_fp` — IEEE-754 f64 & f32 Scanners (requires=asimd)
	// ============================================================================

	region text_fp, exec, requires=asimd, align=16

	// Binary power-of-10 table for O(log exp) scaling: 10^(2^k) for k = 0..8 (10^1 .. 10^256)
	align 8
	_pow10_tbl:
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
		// scan_f64(x0=cur, x1=end) -> x0=next_ptr (0 on fail), d0=f64_val
		// Parses [+-]? digits (.digits)? ([eE][+-]?digits)? using a 19-digit u64 significand,
		// symmetric +/-10000 exponent clamp, and two-step binary power-of-10 scaling (handles subnormals
		// near DBL_TRUE_MIN without divisor overflow!). Rejects Inf/NaN.
	scan_f64:
		cmp x0, x1
		b.hs .fail
		mov w2, 0                           // neg = 0
		ldrb w3, [x0]
		cmp w3, '-'
		b.ne .chk_plus
		mov w2, 1
		add x0, x0, 1
		b .digits
	.chk_plus:
		cmp w3, '+'
		b.ne .digits
		add x0, x0, 1
	.digits:
		mov x12, 0                          // mant (u64, up to 19 significant digits)
		mov w13, 0                          // sig_digits (0..19)
		mov w14, 0                          // dec_exp (signed i32)
		mov w4, 0                           // saw_digit = 0
		mov x15, 10
		movi w11, 10000
		neg w10, w11
	.int_lp:
		cmp x0, x1
		b.hs .chk_seen
		ldrb w3, [x0]
		sub w5, w3, '0'
		cmp w5, 9
		b.hi .chk_dot
		mov w4, 1
		cbnz w13, .int_sig
		cbz w5, .int_adv                    // skip leading zeros
	.int_sig:
		cmp w13, 19
		b.hs .int_extra
		madd x12, x12, x15, x5
		add w13, w13, 1
		b .int_adv
	.int_extra:
		cmp w14, w11
		b.ge .int_adv
		add w14, w14, 1
	.int_adv:
		add x0, x0, 1
		b .int_lp

	.chk_dot:
		cmp w3, '.'
		b.ne .chk_seen
		add x0, x0, 1
	.frac_lp:
		cmp x0, x1
		b.hs .chk_seen
		ldrb w3, [x0]
		sub w5, w3, '0'
		cmp w5, 9
		b.hi .chk_seen
		mov w4, 1
		cbnz w13, .frac_sig
		cbnz w5, .frac_sig
		cmp w14, w10
		b.le .frac_adv
		sub w14, w14, 1
		b .frac_adv
	.frac_sig:
		cmp w13, 19
		b.hs .frac_adv
		madd x12, x12, x15, x5
		add w13, w13, 1
		sub w14, w14, 1
	.frac_adv:
		add x0, x0, 1
		b .frac_lp

	.chk_seen:
		cbz w4, .fail
		mov w7, 0                           // signed exp_val = 0
		cmp x0, x1
		b.hs .apply_exp
		ldrb w3, [x0]
		cmp w3, 'e'
		b.eq .parse_exp
		cmp w3, 'E'
		b.ne .apply_exp
	.parse_exp:
		add x0, x0, 1
		cmp x0, x1
		b.hs .fail
		mov w6, 0                           // exp_neg = 0
		ldrb w3, [x0]
		cmp w3, '-'
		b.ne .exp_plus
		mov w6, 1
		add x0, x0, 1
		b .exp_dig
	.exp_plus:
		cmp w3, '+'
		b.ne .exp_dig
		add x0, x0, 1
	.exp_dig:
		mov w9, 0                           // saw_exp_digit = 0
	.exp_lp:
		cmp x0, x1
		b.hs .exp_done
		ldrb w3, [x0]
		sub w5, w3, '0'
		cmp w5, 9
		b.hi .exp_done
		mov w9, 1
		cmp w7, w11                         // symmetric clamp 10000
		b.hs .exp_skip
		madd w7, w7, w15, w5
	.exp_skip:
		add x0, x0, 1
		b .exp_lp
	.exp_done:
		cbz w9, .fail
		cbz w6, .apply_exp
		neg w7, w7

	.apply_exp:
		cbnz x12, .nonzero
		fmov d0, xzr
		b .finish
	.nonzero:
		add w14, w14, w7                    // eff_exp = dec_exp + exp_val
		add w6, w14, w13
		sub w6, w6, 1                       // floor(log10(|val|))
		cmp w6, 309
		b.gt .fail                          // > DBL_MAX
		cmp w6, -325
		b.ge .scale_d0
		fmov d0, xzr                        // guaranteed underflow to +/-0.0
		b .finish
	.scale_d0:
		ucvtf d0, x12
		adr x11, _pow10_tbl
		cmp w14, 0
		b.eq .finish
		b.lt .scale_neg

		// Positive eff_exp (1..308): binary exponentiation multiply
		mov w5, 0
	.sp_lp:
		cbz w14, .finish
		tst w14, 1
		b.eq .sp_nx
		ldr d1, [x11, x5, lsl 3]
		fmul d0, d0, d1
	.sp_nx:
		lsr w14, w14, 1
		add w5, w5, 1
		b .sp_lp

		// Negative eff_exp (-344..-1): if |eff_exp| > 256, divide by 1e256 first to avoid divisor Inf!
	.scale_neg:
		neg w14, w14
		cmp w14, 256
		b.ls .sn_main
		ldr d1, [x11, 64]                   // 1e256
		fdiv d0, d0, d1
		sub w14, w14, 256
	.sn_main:
		mov w5, 0
	.sn_lp:
		cbz w14, .finish
		tst w14, 1
		b.eq .sn_nx
		ldr d1, [x11, x5, lsl 3]
		fdiv d0, d0, d1
	.sn_nx:
		lsr w14, w14, 1
		add w5, w5, 1
		b .sn_lp

	.finish:
		cbz w2, .chk_fin
		fneg d0, d0
	.chk_fin:
		fmov x5, d0
		movi x6, 0x7ff0000000000000
		and x5, x5, x6
		cmp x5, x6
		b.eq .fail
		ret
	.fail:
		mov x0, 0
		fmov d0, xzr
		ret

		// scan_f32(x0=cur, x1=end) -> x0=next_ptr (0 on fail), s0=f32_val
		// Delegates to scan_f64 -> fcvt s0, d0 with strict IEEE-754 f32 finiteness check.
	scan_f32:
		frame save x30 align 16
			bl scan_f64
			cbz x0, .fail
			fcvt s0, d0
			fmov w5, s0
			movi w6, 0x7f800000
			and w5, w5, w6
			cmp w5, w6
			b.ne .ok
		.fail:
			mov x0, 0
			fmov s0, wzr
		.ok:
		end
		ret

		if_abi none
		else
			// scan_f64_bits(x0=cur, x1=end) -> x0=next_ptr (0 on fail), x1=f64_bits (0 on fail)
		scan_f64_bits:
			frame save x30 align 16
				bl scan_f64
				cbz x0, .fail
				fmov x1, d0
				b .done
			.fail:
				mov x1, 0
			.done:
			end
			ret

			// scan_f32_bits(x0=cur, x1=end) -> x0=next_ptr (0 on fail), x1=f32_bits (zero-extended, 0 on fail)
		scan_f32_bits:
			frame save x30 align 16
				bl scan_f32
				cbz x0, .fail
				fmov w1, s0
				b .done
			.fail:
				mov x1, 0
			.done:
			end
			ret
		end

	end
end

if_arch x86_64
	bits 64

	// ============================================================================
	// Machine-Checkable Contracts (x86-64 SysV / Darwin / Win64)
	// ============================================================================

	if_abi win64_x64
		contract skip_ws
			inputs    rcx, rdx
			outputs   rax
			clobbers  r8, flags
			stack_max 0
			stack_net 0
		end

		contract skip_hws
			inputs    rcx, rdx
			outputs   rax
			clobbers  r8, flags
			stack_max 0
			stack_net 0
		end

		contract skip_hws_req
			inputs    rcx, rdx
			outputs   rax
			clobbers  r8, flags
			stack_max 0
			stack_net 0
		end

		contract tok_eq
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, r8, r9, r10, flags
			stack_max 0
			stack_net 0
		end

		contract scan_u32
			inputs    rcx, rdx
			outputs   rax, rdx
			clobbers  rcx, r8, r9, r11, flags
			stack_max 0
			stack_net 0
		end

		contract scan_u64
			inputs    rcx, rdx
			outputs   rax, rdx
			clobbers  rcx, r8, r9, r10, r11, flags
			stack_max 0
			stack_net 0
		end

		contract scan_i64
			inputs    rcx, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, flags
			stack_max 0
			stack_net 0
		end

		contract scan_hex_u32
			inputs    rcx, rdx
			outputs   rax, rdx
			clobbers  rcx, r8, r9, r11, flags
			stack_max 0
			stack_net 0
		end

		contract _sysv_scan_f64
			inputs    rdi, rsi
			outputs   rax, xmm0
			clobbers  rcx, rdx, rdi, r8..r11, xmm1, xmm2, flags
			stack_max 64
			stack_net 0
		end

		contract scan_f64
			inputs    rcx, rdx
			outputs   rax, xmm0
			clobbers  rcx, rdx, r8..r11, xmm1, xmm2, flags
			stack_max 96
			stack_net 0
		end

		contract scan_f32
			inputs    rcx, rdx
			outputs   rax, xmm0
			clobbers  rcx, rdx, r8..r11, xmm1, xmm2, flags
			stack_max 144
			stack_net 0
		end

		contract scan_f64_bits
			inputs    rcx, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm2, flags
			stack_max 144
			stack_net 0
		end

		contract scan_f32_bits
			inputs    rcx, rdx
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm2, flags
			stack_max 192
			stack_net 0
		end
	else
		contract skip_ws
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, flags
			stack_max 0
			stack_net 0
		end

		contract skip_hws
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, flags
			stack_max 0
			stack_net 0
		end

		contract skip_hws_req
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, flags
			stack_max 0
			stack_net 0
		end

		contract tok_eq
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rdi, r8, flags
			stack_max 0
			stack_net 0
		end

		contract scan_u32
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, r8, r9, flags
			stack_max 0
			stack_net 0
		end

		contract scan_u64
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, r8, r9, r10, flags
			stack_max 0
			stack_net 0
		end

		contract scan_i64
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, r8..r11, flags
			stack_max 0
			stack_net 0
		end

		contract scan_hex_u32
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, r8, r9, flags
			stack_max 0
			stack_net 0
		end

		contract scan_f64
			inputs    rdi, rsi
			outputs   rax, xmm0
			clobbers  rcx, rdx, rdi, r8..r11, xmm1, xmm2, flags
			stack_max 64
			stack_net 0
		end

		contract scan_f32
			inputs    rdi, rsi
			outputs   rax, xmm0
			clobbers  rcx, rdx, rdi, r8..r11, xmm1, xmm2, flags
			stack_max 80
			stack_net 0
		end

		if_abi none
		else
			contract scan_f64_bits
				inputs    rdi, rsi
				outputs   rax, rdx
				clobbers  rcx, rdi, r8..r11, xmm0..xmm2, flags
				stack_max 80
				stack_net 0
			end

			contract scan_f32_bits
				inputs    rdi, rsi
				outputs   rax, rdx
				clobbers  rcx, rdi, r8..r11, xmm0..xmm2, flags
				stack_max 96
				stack_net 0
			end
		end
	end

	// ============================================================================
	// Region `text` — Pure Scalar/Integer Scanners (Zero FP/SIMD)
	// ============================================================================

	region text, align=16

	if_abi win64_x64
		// skip_ws(rcx=cur, rdx=end) -> rax=next (skips space 0x20, tab 0x09, LF 0x0a, CR 0x0d)
		skip_ws:
			mov rax, rcx
		.lp:
			cmp rax, rdx
			jae .done
			movzx r8d, byte [rax]
			cmp r8d, 0x20
			je .adv
			cmp r8d, 0x09
			je .adv
			cmp r8d, 0x0a
			je .adv
			cmp r8d, 0x0d
			jne .done
		.adv:
			add rax, 1
			jmp .lp
		.done:
			ret

			// skip_hws(rcx=cur, rdx=end) -> rax=next (skips horizontal space 0x20 and tab 0x09)
		skip_hws:
			mov rax, rcx
		.lp:
			cmp rax, rdx
			jae .done
			movzx r8d, byte [rax]
			cmp r8d, 0x20
			je .adv
			cmp r8d, 0x09
			jne .done
		.adv:
			add rax, 1
			jmp .lp
		.done:
			ret

			// skip_hws_req(rcx=cur, rdx=end) -> rax=next (0 if <1 horizontal ws or reaches end)
		skip_hws_req:
			mov rax, rcx
			cmp rax, rdx
			jae .no
			movzx r8d, byte [rax]
			cmp r8d, 0x20
			je .lp
			cmp r8d, 0x09
			jne .no
		.lp:
			add rax, 1
			cmp rax, rdx
			jae .no
			movzx r8d, byte [rax]
			cmp r8d, 0x20
			je .lp
			cmp r8d, 0x09
			je .lp
			ret
		.no:
			xor eax, eax
			ret

			// tok_eq(rcx=start, rdx=end, r8=nul_cstr*) -> rax=1 if exact byte match, else 0
		tok_eq:
		.lp:
			movzx r9d, byte [r8]
			test r9d, r9d
			jz .end_str
			cmp rcx, rdx
			jae .no
			movzx r10d, byte [rcx]
			cmp r9d, r10d
			jne .no
			add rcx, 1
			add r8, 1
			jmp .lp
		.end_str:
			cmp rcx, rdx
			jne .no
			mov eax, 1
			ret
		.no:
			xor eax, eax
			ret

			// scan_u32(rcx=cur, rdx=end) -> rax=next_ptr (0 on fail), rdx=u32_val (zero-extended)
		scan_u32:
			mov rax, rcx
			mov r11, rdx
			cmp rax, r11
			jae .fail
			movzx ecx, byte [rax]
			sub ecx, '0'
			cmp ecx, 9
			ja .fail
			xor edx, edx
			mov r8d, 0xffffffff
		.lp:
			cmp rax, r11
			jae .ok
			movzx ecx, byte [rax]
			sub ecx, '0'
			cmp ecx, 9
			ja .ok
			imul rdx, rdx, 10
			add rdx, rcx
			cmp rdx, r8
			ja .fail
			add rax, 1
			jmp .lp
		.ok:
			ret
		.fail:
			xor eax, eax
			xor edx, edx
			ret

			// scan_u64(rcx=cur, rdx=end) -> rax=next_ptr (0 on fail), rdx=u64_val
		scan_u64:
			mov rax, rcx
			mov r11, rdx
			cmp rax, r11
			jae .fail
			movzx ecx, byte [rax]
			sub ecx, '0'
			cmp ecx, 9
			ja .fail
			xor edx, edx
			mov r8, 1844674407370955161         // UINT64_MAX / 10
		.lp:
			cmp rax, r11
			jae .ok
			movzx ecx, byte [rax]
			sub ecx, '0'
			cmp ecx, 9
			ja .ok
			cmp rdx, r8
			ja .fail
			jb .acc
			cmp ecx, 5
			ja .fail
		.acc:
			imul rdx, rdx, 10
			add rdx, rcx
			add rax, 1
			jmp .lp
		.ok:
			ret
		.fail:
			xor eax, eax
			xor edx, edx
			ret

			// scan_i64(rcx=cur, rdx=end) -> rax=next_ptr (0 on fail), rdx=i64_val
		scan_i64:
			mov rax, rcx
			mov r11, rdx
			cmp rax, r11
			jae .fail
			xor r9d, r9d                        // neg = 0
			movzx ecx, byte [rax]
			cmp ecx, '-'
			jne .chk_p
			mov r9d, 1
			add rax, 1
			jmp .dig0
		.chk_p:
			cmp ecx, '+'
			jne .dig0
			add rax, 1
		.dig0:
			cmp rax, r11
			jae .fail
			movzx ecx, byte [rax]
			sub ecx, '0'
			cmp ecx, 9
			ja .fail
			xor edx, edx
			mov r8, 922337203685477580          // INT64_MAX / 10
			lea r10d, [r9d + 7]                 // 7 for +, 8 for -
		.lp:
			cmp rax, r11
			jae .ok
			movzx ecx, byte [rax]
			sub ecx, '0'
			cmp ecx, 9
			ja .ok
			cmp rdx, r8
			ja .fail
			jb .acc
			cmp ecx, r10d
			ja .fail
		.acc:
			imul rdx, rdx, 10
			add rdx, rcx
			add rax, 1
			jmp .lp
		.ok:
			test r9d, r9d
			jz .pos
			neg rdx
		.pos:
			ret
		.fail:
			xor eax, eax
			xor edx, edx
			ret

			// scan_hex_u32(rcx=cur, rdx=end) -> rax=next_ptr (0 on fail), rdx=u32_val
		scan_hex_u32:
			mov rax, rcx
			mov r11, rdx
			cmp rax, r11
			jae .fail
			xor edx, edx                        // acc
			xor r8d, r8d                        // saw_any
		.lp:
			cmp rax, r11
			jae .done
			movzx ecx, byte [rax]
			mov r9d, ecx
			sub r9d, '0'
			cmp r9d, 9
			jbe .got
			or ecx, 0x20
			mov r9d, ecx
			sub r9d, 'a'
			cmp r9d, 5
			ja .done
			add r9d, 10
		.got:
			mov r8d, 1
			mov rcx, rdx
			shr rcx, 28
			test rcx, rcx
			jnz .fail
			shl rdx, 4
			or rdx, r9
			add rax, 1
			jmp .lp
		.done:
			test r8d, r8d
			jz .fail
			ret
		.fail:
			xor eax, eax
			xor edx, edx
			ret
		else
			// skip_ws(rdi=cur, rsi=end) -> rax=next (skips space 0x20, tab 0x09, LF 0x0a, CR 0x0d)
		skip_ws:
			mov rax, rdi
		.lp:
			cmp rax, rsi
			jae .done
			movzx ecx, byte [rax]
			cmp ecx, 0x20
			je .adv
			cmp ecx, 0x09
			je .adv
			cmp ecx, 0x0a
			je .adv
			cmp ecx, 0x0d
			jne .done
		.adv:
			add rax, 1
			jmp .lp
		.done:
			ret

			// skip_hws(rdi=cur, rsi=end) -> rax=next (skips horizontal space 0x20 and tab 0x09)
		skip_hws:
			mov rax, rdi
		.lp:
			cmp rax, rsi
			jae .done
			movzx ecx, byte [rax]
			cmp ecx, 0x20
			je .adv
			cmp ecx, 0x09
			jne .done
		.adv:
			add rax, 1
			jmp .lp
		.done:
			ret

			// skip_hws_req(rdi=cur, rsi=end) -> rax=next (0 if <1 horizontal ws or reaches end)
		skip_hws_req:
			mov rax, rdi
			cmp rax, rsi
			jae .no
			movzx ecx, byte [rax]
			cmp ecx, 0x20
			je .lp
			cmp ecx, 0x09
			jne .no
		.lp:
			add rax, 1
			cmp rax, rsi
			jae .no
			movzx ecx, byte [rax]
			cmp ecx, 0x20
			je .lp
			cmp ecx, 0x09
			je .lp
			ret
		.no:
			xor eax, eax
			ret

			// tok_eq(rdi=start, rsi=end, rdx=nul_cstr*) -> rax=1 if exact byte match, else 0
		tok_eq:
		.lp:
			movzx ecx, byte [rdx]
			test ecx, ecx
			jz .end_str
			cmp rdi, rsi
			jae .no
			movzx r8d, byte [rdi]
			cmp ecx, r8d
			jne .no
			add rdi, 1
			add rdx, 1
			jmp .lp
		.end_str:
			cmp rdi, rsi
			jne .no
			mov eax, 1
			ret
		.no:
			xor eax, eax
			ret

			// scan_u32(rdi=cur, rsi=end) -> rax=next_ptr (0 on fail), rdx=u32_val (zero-extended)
		scan_u32:
			mov rax, rdi
			cmp rax, rsi
			jae .fail
			movzx ecx, byte [rax]
			sub ecx, '0'
			cmp ecx, 9
			ja .fail
			xor edx, edx
			mov r8d, 0xffffffff
		.lp:
			cmp rax, rsi
			jae .ok
			movzx ecx, byte [rax]
			sub ecx, '0'
			cmp ecx, 9
			ja .ok
			imul rdx, rdx, 10
			add rdx, rcx
			cmp rdx, r8
			ja .fail
			add rax, 1
			jmp .lp
		.ok:
			ret
		.fail:
			xor eax, eax
			xor edx, edx
			ret

			// scan_u64(rdi=cur, rsi=end) -> rax=next_ptr (0 on fail), rdx=u64_val
		scan_u64:
			mov rax, rdi
			cmp rax, rsi
			jae .fail
			movzx ecx, byte [rax]
			sub ecx, '0'
			cmp ecx, 9
			ja .fail
			xor edx, edx
			mov r8, 1844674407370955161         // UINT64_MAX / 10
		.lp:
			cmp rax, rsi
			jae .ok
			movzx ecx, byte [rax]
			sub ecx, '0'
			cmp ecx, 9
			ja .ok
			cmp rdx, r8
			ja .fail
			jb .acc
			cmp ecx, 5
			ja .fail
		.acc:
			imul rdx, rdx, 10
			add rdx, rcx
			add rax, 1
			jmp .lp
		.ok:
			ret
		.fail:
			xor eax, eax
			xor edx, edx
			ret

			// scan_i64(rdi=cur, rsi=end) -> rax=next_ptr (0 on fail), rdx=i64_val
		scan_i64:
			mov rax, rdi
			cmp rax, rsi
			jae .fail
			xor r9d, r9d                        // neg = 0
			movzx ecx, byte [rax]
			cmp ecx, '-'
			jne .chk_p
			mov r9d, 1
			add rax, 1
			jmp .dig0
		.chk_p:
			cmp ecx, '+'
			jne .dig0
			add rax, 1
		.dig0:
			cmp rax, rsi
			jae .fail
			movzx ecx, byte [rax]
			sub ecx, '0'
			cmp ecx, 9
			ja .fail
			xor edx, edx
			mov r8, 922337203685477580          // INT64_MAX / 10
			lea r10d, [r9d + 7]                 // 7 for +, 8 for -
		.lp:
			cmp rax, rsi
			jae .ok
			movzx ecx, byte [rax]
			sub ecx, '0'
			cmp ecx, 9
			ja .ok
			cmp rdx, r8
			ja .fail
			jb .acc
			cmp ecx, r10d
			ja .fail
		.acc:
			imul rdx, rdx, 10
			add rdx, rcx
			add rax, 1
			jmp .lp
		.ok:
			test r9d, r9d
			jz .pos
			neg rdx
		.pos:
			ret
		.fail:
			xor eax, eax
			xor edx, edx
			ret

			// scan_hex_u32(rdi=cur, rsi=end) -> rax=next_ptr (0 on fail), rdx=u32_val
		scan_hex_u32:
			mov rax, rdi
			cmp rax, rsi
			jae .fail
			xor edx, edx                        // acc
			xor r8d, r8d                        // saw_any
		.lp:
			cmp rax, rsi
			jae .done
			movzx ecx, byte [rax]
			mov r9d, ecx
			sub r9d, '0'
			cmp r9d, 9
			jbe .got
			or ecx, 0x20
			mov r9d, ecx
			sub r9d, 'a'
			cmp r9d, 5
			ja .done
			add r9d, 10
		.got:
			mov r8d, 1
			mov rcx, rdx
			shr rcx, 28
			test rcx, rcx
			jnz .fail
			shl rdx, 4
			or rdx, r9
			add rax, 1
			jmp .lp
		.done:
			test r8d, r8d
			jz .fail
			ret
		.fail:
			xor eax, eax
			xor edx, edx
			ret
	end

	end

	// ============================================================================
	// Region `text_fp` — IEEE-754 f64 & f32 Scanners (SSE2)
	// ============================================================================

	region text_fp, exec, align=16

	align 16
	_pow10_tbl:
		f64 1e1
		f64 1e2
		f64 1e4
		f64 1e8
		f64 1e16
		f64 1e32
		f64 1e64
		f64 1e128
		f64 1e256

		align 16
	_f64_sign: qword 0x8000000000000000, 0
	_f64_2p63: f64 9223372036854775808.0

	// scan_f64(arg0=cur, arg1=end) -> rax=next_ptr (0 on fail), xmm0=f64_val
	align 16
	if_abi win64_x64
		scan_f64:
			frame save rdi, rsi, align 16
				mov rdi, rcx
				mov rsi, rdx
				call _sysv_scan_f64
			end
			ret

			align 16
		_sysv_scan_f64:
		else
		scan_f64:
	end
	frame save rbx, rbp, r12, r13, r14, align 16
		mov rax, rdi
		cmp rax, rsi
		jae .fail
		xor ebx, ebx                    // neg = 0
		movzx ecx, byte [rax]
		cmp ecx, '-'
		jne .chk_plus
		mov ebx, 1
		add rax, 1
		jmp .digits
		.chk_plus:
			cmp ecx, '+'
			jne .digits
			add rax, 1
		.digits:
			xor r12, r12                    // mant (u64, up to 19 sig digits)
			xor r13d, r13d                  // sig_digits (0..19)
			xor r14d, r14d                  // dec_exp (i32)
			xor ebp, ebp                    // saw_digit = 0
		.int_lp:
			cmp rax, rsi
			jae .chk_seen
			movzx ecx, byte [rax]
			mov edx, ecx
			sub edx, '0'
			cmp edx, 9
			ja .chk_dot
			mov ebp, 1
			test r13d, r13d
			jnz .int_sig
			test edx, edx
			jz .int_adv
		.int_sig:
			cmp r13d, 19
			jae .int_extra
			imul r12, r12, 10
			add r12, rdx
			add r13d, 1
			jmp .int_adv
		.int_extra:
			cmp r14d, 10000
			jge .int_adv
			add r14d, 1
		.int_adv:
			add rax, 1
			jmp .int_lp

		.chk_dot:
			cmp ecx, '.'
			jne .chk_seen
			add rax, 1
		.frac_lp:
			cmp rax, rsi
			jae .chk_seen
			movzx ecx, byte [rax]
			mov edx, ecx
			sub edx, '0'
			cmp edx, 9
			ja .chk_seen
			mov ebp, 1
			test r13d, r13d
			jnz .frac_sig
			test edx, edx
			jnz .frac_sig
			cmp r14d, -10000
			jle .frac_adv
			sub r14d, 1
			jmp .frac_adv
		.frac_sig:
			cmp r13d, 19
			jae .frac_adv
			imul r12, r12, 10
			add r12, rdx
			add r13d, 1
			sub r14d, 1
		.frac_adv:
			add rax, 1
			jmp .frac_lp

		.chk_seen:
			test ebp, ebp
			jz .fail
			xor r8d, r8d                    // exp_val = 0
			cmp rax, rsi
			jae .apply_exp
			movzx ecx, byte [rax]
			cmp ecx, 'e'
			je .parse_exp
			cmp ecx, 'E'
			jne .apply_exp
		.parse_exp:
			add rax, 1
			cmp rax, rsi
			jae .fail
			xor r9d, r9d                    // exp_neg = 0
			movzx ecx, byte [rax]
			cmp ecx, '-'
			jne .exp_plus
			mov r9d, 1
			add rax, 1
			jmp .exp_dig
		.exp_plus:
			cmp ecx, '+'
			jne .exp_dig
			add rax, 1
		.exp_dig:
			xor r10d, r10d                  // saw_exp_digit = 0
		.exp_lp:
			cmp rax, rsi
			jae .exp_done
			movzx ecx, byte [rax]
			mov edx, ecx
			sub edx, '0'
			cmp edx, 9
			ja .exp_done
			mov r10d, 1
			cmp r8d, 10000
			jae .exp_skip
			imul r8d, r8d, 10
			add r8d, edx
		.exp_skip:
			add rax, 1
			jmp .exp_lp
		.exp_done:
			test r10d, r10d
			jz .fail
			test r9d, r9d
			jz .apply_exp
			neg r8d

		.apply_exp:
			test r12, r12
			jnz .nonzero
			xorpd xmm0, xmm0
			jmp .finish
		.nonzero:
			add r14d, r8d                   // eff_exp = dec_exp + exp_val
			lea ecx, [r14d + r13d]
			sub ecx, 1                      // floor(log10(|val|))
			cmp ecx, 309
			jg .fail
			cmp ecx, -325
			jge .scale_d0
			xorpd xmm0, xmm0
			jmp .finish
		.scale_d0:
			// Unsigned u64 -> f64 conversion (exact for <= 19 digits; handles bit 63 if set)
			test r12, r12
			js .u64_hi
			cvtsi2sd xmm0, r12
			jmp .have_d0
		.u64_hi:
			mov rcx, r12
			shr rcx, 1
			mov rdx, r12
			and edx, 1
			or rcx, rdx
			cvtsi2sd xmm0, rcx
			addsd xmm0, xmm0
		.have_d0:
			lea r11, [rel _pow10_tbl]
			test r14d, r14d
			jz .finish
			js .scale_neg

			// Positive eff_exp (1..308)
			xor ecx, ecx
		.sp_lp:
			test r14d, r14d
			jz .finish
			test r14d, 1
			jz .sp_nx
			mulsd xmm0, [r11 + rcx * 8]
		.sp_nx:
			shr r14d, 1
			add ecx, 1
			jmp .sp_lp

		.scale_neg:
			neg r14d
			cmp r14d, 256
			jbe .sn_main
			divsd xmm0, [r11 + 64]          // 1e256
			sub r14d, 256
		.sn_main:
			xor ecx, ecx
		.sn_lp:
			test r14d, r14d
			jz .finish
			test r14d, 1
			jz .sn_nx
			divsd xmm0, [r11 + rcx * 8]
		.sn_nx:
			shr r14d, 1
			add ecx, 1
			jmp .sn_lp

		.finish:
			test ebx, ebx
			jz .chk_fin
			xorpd xmm0, [rel _f64_sign]
		.chk_fin:
			movq rcx, xmm0
			mov rdx, 0x7ff0000000000000
			and rcx, rdx
			cmp rcx, rdx
			je .fail
			jmp .done
		.fail:
			xor eax, eax
			xorpd xmm0, xmm0
		.done:
	end
		ret

	// scan_f32(arg0=cur, arg1=end) -> rax=next_ptr (0 on fail), xmm0=f32_val
	align 16
	scan_f32:
		if_abi win64_x64
			frame locals(shadow: u8[32]), align 16
				call scan_f64
				test rax, rax
				jz .fail
				cvtsd2ss xmm0, xmm0
				movd ecx, xmm0
				and ecx, 0x7f800000
				cmp ecx, 0x7f800000
				jne .ok
			.fail:
				xor eax, eax
				xorps xmm0, xmm0
			.ok:
			end
			ret
		else
			frame align 16
				call scan_f64
				test rax, rax
				jz .fail
				cvtsd2ss xmm0, xmm0
				movd ecx, xmm0
				and ecx, 0x7f800000
				cmp ecx, 0x7f800000
				jne .ok
			.fail:
				xor eax, eax
				xorps xmm0, xmm0
			.ok:
			end
			ret
		end

		if_abi none
		else
			// scan_f64_bits(arg0=cur, arg1=end) -> rax=next_ptr (0 on fail), rdx=f64_bits (0 on fail)
			align 16
		scan_f64_bits:
			if_abi win64_x64
				frame locals(shadow: u8[32]), align 16
					call scan_f64
					test rax, rax
					jz .fail
					movq rdx, xmm0
					jmp .done
				.fail:
					xor edx, edx
				.done:
				end
				ret
			else
				frame align 16
					call scan_f64
					test rax, rax
					jz .fail
					movq rdx, xmm0
					jmp .done
				.fail:
					xor edx, edx
				.done:
				end
				ret
			end

			// scan_f32_bits(arg0=cur, arg1=end) -> rax=next_ptr (0 on fail), rdx=f32_bits (zero-extended, 0 on fail)
			align 16
		scan_f32_bits:
			if_abi win64_x64
				frame locals(shadow: u8[32]), align 16
					call scan_f32
					test rax, rax
					jz .fail
					movd edx, xmm0
					jmp .done
				.fail:
					xor edx, edx
				.done:
				end
				ret
			else
				frame align 16
					call scan_f32
					test rax, rax
					jz .fail
					movd edx, xmm0
					jmp .done
				.fail:
					xor edx, edx
				.done:
				end
				ret
			end
		end

	end
end

// ============================================================================
// Exact Decimal -> IEEE-754 f64 Parser (pure GP, freestanding, zero heap)
// ============================================================================
// Accepts exact spans matching:
//   [+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)? | [+-]?Infinity | NaN
// No leading/trailing whitespace is skipped. All finite inputs are rounded
// to nearest-even with 0 ULP error via:
//   1. Clinger exact integer path (<=15 sig digits, |exp10| <= 22)
//   2. Eisel-Lemire 128-bit table path (<=19 sig digits, exp10 in [-342,308])
//   3. Exact stack BigInt comparison fallback (arbitrary precision, <=768 stored
//      significant digits + sticky bit; zero heap allocation)

if_abi none
else
	// hydro: function parse_f64_exact(ptr: *const u8, len: usize): (u64, bool)
	contract parse_f64_exact
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract _pf64_mul128
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract _pf64_shl64
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract _pf64_shr64
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract _pf64_clz64
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract _pf64_bitlen64
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract _pf64_big_mul_add
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract _pf64_big_mul_pow5
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract _pf64_big_shl
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract _pf64_big_shr1
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract _pf64_big_bitlen
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract _pf64_big_cmp
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract _pf64_big_sub
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract _pf64_dec_to_f64
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract _pf64_rat_to_f64
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract _pf64_clinger
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	contract _pf64_eisel_lemire
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end

	// hydro: function scale_f64_bits(mant: u64, exp10: i64, neg: bool): u64
	contract scale_f64_bits
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile_gp, abi.farg0, abi.farg1, flags
		stack_max 1408
		stack_net 0
	end

	// hydro: function parse_dec2(ptr: *const u8, end: *const u8): (u64, bool)
	contract parse_dec2
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function parse_dec4(ptr: *const u8, end: *const u8): (u64, bool)
	contract parse_dec4
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0, abi.ret1
		clobbers  abi.volatile_gp, flags
		stack_max 0
		stack_net 0
	end

	region text, align=16

	align 4
	_pf64_mul128:
		do
			let a @ abi.arg0, b @ abi.arg1
			let lo @ abi.t0, hi @ abi.t1
			let r0 @ abi.ret0, r1 @ abi.ret1
			if_arch aarch64
				mul @lo, @a, @b
				umulh @hi, @a, @b
			elseif_arch x86_64
				mov rax, @a
				mul @b
				mov @lo, rax
				mov @hi, rdx
			end
			r0 = lo
			r1 = hi
			ret
		end

	align 4
	_pf64_shl64:
		do
			let x @ abi.arg0, n @ abi.arg1
			let r0 @ abi.ret0
			r0 := x
			if_arch aarch64
				lsl @r0, @r0, @n
			elseif_arch x86_64
				mov rcx, @n
				shl @r0, cl
			end
			ret
		end

	align 4
	_pf64_shr64:
		do
			let x @ abi.arg0, n @ abi.arg1
			let r0 @ abi.ret0
			r0 := x
			if_arch aarch64
				lsr @r0, @r0, @n
			elseif_arch x86_64
				mov rcx, @n
				shr @r0, cl
			end
			ret
		end

	align 4
	_pf64_clz64:
		do
			let x @ abi.arg0
			let n @ abi.t0, t @ abi.t1, s @ abi.arg1
			let r0 @ abi.ret0
			if x == 0 then
				r0 = 64
				ret
			end
			n = 0
			t := x
			s = t
			s >>= 32
			if s == 0 then
				n += 32
				t <<= 32
			end
			s = t
			s >>= 48
			if s == 0 then
				n += 16
				t <<= 16
			end
			s = t
			s >>= 56
			if s == 0 then
				n += 8
				t <<= 8
			end
			s = t
			s >>= 60
			if s == 0 then
				n += 4
				t <<= 4
			end
			s = t
			s >>= 62
			if s == 0 then
				n += 2
				t <<= 2
			end
			s = t
			s >>= 63
			if s == 0 then
				n += 1
			end
			r0 := n
			ret
		end

	align 4
	_pf64_bitlen64:
		do
			let c @ abi.t0
			let r0 @ abi.ret0
			frame save abi.lr, align 16
				invoke _pf64_clz64
				c = 64
				c -= r0
				r0 := c
			end
			ret
		end

	// _pf64_big_mul_add(a, alen, mul, add) -> nlen
	align 4
	_pf64_big_mul_add:
		do
			let a @ abi.arg0, nlen @ abi.arg1, mul @ abi.arg2, carry @ abi.arg3
			let i @ abi.t0, v @ abi.t1
			let r0 @ abi.ret0
			i = 0
			while i <u nlen do
				v = mem32[a + i * 4]
				v *= mul
				v += carry
				mem32[a + i * 4] = v
				carry = v
				carry >>= 32
				i += 1
			end
			while carry ~= 0 do
				mem32[a + nlen * 4] = carry
				nlen += 1
				carry >>= 32
			end
			r0 := nlen
			ret
		end

	// _pf64_big_mul_pow5(a, alen, exp5) -> nlen
	align 4
	_pf64_big_mul_pow5:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let a @ abi.s0, nlen @ abi.s1, e @ abi.s2, p5 @ abi.s3
			let r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
				a := a0
				nlen := a1
				e := a2
				while e >=u 13 do
					a0 := a
					a1 := nlen
					movi @a2, 1220703125
					a3 = 0
					invoke _pf64_big_mul_add
					nlen := r0
					e -= 13
				end
				if e ~= 0 then
					p5 = 1
					a3 = 5
					while e ~= 0 do
						p5 *= a3
						e -= 1
					end
					a0 := a
					a1 := nlen
					a2 := p5
					a3 = 0
					invoke _pf64_big_mul_add
					nlen := r0
				end
				r0 := nlen
			end
			ret
		end

	// _pf64_big_shl(a, alen, bits) -> nlen
	align 4
	_pf64_big_shl:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let a @ abi.s0, nlen @ abi.s1, ws @ abi.s2, bs @ abi.s3
			let i @ abi.t0, v @ abi.t1
			let r0 @ abi.ret0
			frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
				a := a0
				nlen := a1
				if nlen == 0 then
					r0 = 0
					goto .done
				end
				if a2 == 0 then
					r0 := nlen
					goto .done
				end
				ws := a2
				ws >>= 5
				bs := a2
				bs &= 31
				// word shift high-to-low
				i = nlen
				while i ~= 0 do
					i -= 1
					v = i
					v += ws
					a0 = mem32[a + i * 4]
					mem32[a + v * 4] = a0
				end
				i = 0
				v = 0
				while i <u ws do
					mem32[a + i * 4] = v
					i += 1
				end
				nlen += ws
				// bit-level shift (bs iterations of 1-bit shift over nlen limbs)
				a3 = 0
				.bit_outer:
				if a3 >=u bs then
					goto .bit_done
				end
				a1 = 0                 // carry bit (0 or 1)
				i = 0
				.bit_inner:
				if i >=u nlen then
					goto .bit_inner_done
				end
				v = mem32[a + i * 4]
				a0 = v
				a0 >>= 31              // top bit
				v <<= 1
				v |= a1
				mem32[a + i * 4] = v
				a1 = a0
				i += 1
				goto .bit_inner
				.bit_inner_done:
				if a1 == 0 then
					goto .bit_next
				end
				mem32[a + nlen * 4] = a1
				nlen += 1
				.bit_next:
				a3 += 1
				goto .bit_outer
				.bit_done:
				r0 := nlen
				.done:
			end
			ret
		end

	// _pf64_big_shr1(a, alen) -> nlen
	align 4
	_pf64_big_shr1:
		do
			let a @ abi.arg0, alen @ abi.arg1
			let i @ abi.t0, v @ abi.t1, carry @ abi.arg2, ncarry @ abi.arg3
			let r0 @ abi.ret0
			carry = 0
			i = alen
			while i ~= 0 do
				i -= 1
				v = mem32[a + i * 4]
				ncarry = v
				ncarry &= 1
				ncarry <<= 31
				v >>= 1
				v |= carry
				mem32[a + i * 4] = v
				carry = ncarry
			end
			while alen ~= 0 do
				i = alen
				i -= 1
				v = mem32[a + i * 4]
				if v ~= 0 then
					goto .done
				end
				alen -= 1
			end
			.done:
			r0 := alen
			ret
		end

	// _pf64_big_bitlen(a, alen) -> bits
	align 4
	_pf64_big_bitlen:
		do
			let a @ abi.arg0, alen @ abi.arg1
			let t @ abi.t0, b @ abi.t1
			let r0 @ abi.ret0
			if alen == 0 then
				r0 = 0
				ret
			end
			t = alen
			t -= 1
			t = mem32[a + t * 4]
			b = 0
			while t ~= 0 do
				t >>= 1
				b += 1
			end
			t = alen
			t -= 1
			t <<= 5
			t += b
			r0 := t
			ret
		end

	// _pf64_big_cmp(a, alen, b, blen) -> -1 | 0 | 1
	align 4
	_pf64_big_cmp:
		do
			let a @ abi.arg0, alen @ abi.arg1, b @ abi.arg2, blen @ abi.arg3
			let va @ abi.t0, vb @ abi.t1
			let r0 @ abi.ret0
			if alen >u blen then
				r0 = 1
				ret
			end
			if alen <u blen then
				r0 = -1
				ret
			end
			while alen ~= 0 do
				alen -= 1
				va = mem32[a + alen * 4]
				vb = mem32[b + alen * 4]
				if va >u vb then
					r0 = 1
					ret
				end
				if va <u vb then
					r0 = -1
					ret
				end
			end
			r0 = 0
			ret
		end

	// _pf64_big_sub(a, alen, b, blen) -> nlen
	align 4
	_pf64_big_sub:
		do
			let a @ abi.s0, b @ abi.s1
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let i @ abi.t0, av @ abi.t1
			let r0 @ abi.ret0
			frame save abi.s0, abi.s1, locals(borrow: u64, bv: u64), align 16
				a := a0
				b := a2
				a0 = 0
				mem64[stack + frame.borrow] = a0
				i = 0
				while i <u a1 do
					av = mem32[a + i * 4]
					a0 = 0
					mem64[stack + frame.bv] = a0
					if i <u a3 then
						a0 = mem32[b + i * 4]
						mem64[stack + frame.bv] = a0
					end
					a2 = mem64[stack + frame.bv]
					a0 = mem64[stack + frame.borrow]
					a2 += a0
					a0 = a2
					if av >=u a0 then
						av -= a0
						a2 = 0
						mem64[stack + frame.borrow] = a2
					else
						av -= a0
						a2 = 1
						mem64[stack + frame.borrow] = a2
					end
					mem32[a + i * 4] = av
					i += 1
				end
				while a1 ~= 0 do
					i = a1
					i -= 1
					av = mem32[a + i * 4]
					if av ~= 0 then
						goto .bs_done
					end
					a1 -= 1
				end
				.bs_done:
				r0 := a1
			end
			ret
		end

	// _pf64_dec_to_f64(digs, ndig, exp10) -> bits
	// Exact arbitrary-precision decimal -> binary64 (round-to-nearest-even),
	// stack arrays only (0 heap), <=768 stored significant digits + sticky bit.
	align 4
	_pf64_dec_to_f64:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let digs_p @ abi.s0, ndig @ abi.s1, exp10 @ abi.s2, nlen @ abi.s3, dlen @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(num: u32[128], den: u32[128], pnum: u64, pden: u64, p: u64, chunk: u64, mul: u64, cnt: u64, d: u64, bn: u64, bd: u64, target: u64, sv: u64, qv: u64, top: u64, iv: u64), align 16
				digs_p := a0
				ndig := a1
				exp10 := a2
				addr_stack @t0, frame.num
				mem64[stack + frame.pnum] = t0
				addr_stack @t0, frame.den
				mem64[stack + frame.pden] = t0

				// mag = ndig + exp10 (signed); early overflow/underflow
				t0 := ndig
				t0 += exp10
				if t0 >s 310 then
					movi @r0, 0x7FF0000000000000
					goto .df_done
				end
				t0 += 324
				if t0 <s 0 then
					r0 = 0
					goto .df_done
				end

				nlen = 0
				dlen = 1
				t0 = mem64[stack + frame.pden]
				t1 = 1
				mem32[t0] = t1

				// Parse decimal digits into `num` in 9-digit chunks.
				t1 = 0
				mem64[stack + frame.p] = t1
				.chunk_loop:
				t0 = mem64[stack + frame.p]
				if t0 >=u ndig then
					goto .chunks_done
				end
				t1 = 0
				mem64[stack + frame.chunk] = t1
				t1 = 1
				mem64[stack + frame.mul] = t1
				t1 = 0
				mem64[stack + frame.cnt] = t1
				movi @a0, 10
				.digit_loop:
				t0 = mem64[stack + frame.p]
				if t0 >=u ndig then
					goto .digit_done
				end
				t1 = mem64[stack + frame.cnt]
				if t1 >=u 9 then
					goto .digit_done
				end
				t1 = mem8[digs_p + t0]
				t1 -= 48
				mem64[stack + frame.d] = t1
				t0 = mem64[stack + frame.chunk]
				t0 *= a0
				a1 = mem64[stack + frame.d]
				t0 += a1
				mem64[stack + frame.chunk] = t0
				t1 = mem64[stack + frame.mul]
				t1 *= a0
				mem64[stack + frame.mul] = t1
				t0 = mem64[stack + frame.p]
				t0 += 1
				mem64[stack + frame.p] = t0
				t1 = mem64[stack + frame.cnt]
				t1 += 1
				mem64[stack + frame.cnt] = t1
				goto .digit_loop
				.digit_done:
				a0 = mem64[stack + frame.pnum]
				a1 := nlen
				a2 = mem64[stack + frame.mul]
				a3 = mem64[stack + frame.chunk]
				invoke _pf64_big_mul_add
				nlen := r0
				goto .chunk_loop
				.chunks_done:
				if nlen == 0 then
					r0 = 0
					goto .df_done
				end
				if exp10 >s 0 then
					a0 = mem64[stack + frame.pnum]
					a1 := nlen
					a2 := exp10
					invoke _pf64_big_mul_pow5
					nlen := r0
				elseif exp10 <s 0 then
					t0 = 0
					t0 -= exp10
					a0 = mem64[stack + frame.pden]
					a1 := dlen
					a2 := t0
					invoke _pf64_big_mul_pow5
					dlen := r0
				end

				a0 = mem64[stack + frame.pnum]
				a1 := nlen
				invoke _pf64_big_bitlen
				mem64[stack + frame.bn] = r0
				a0 = mem64[stack + frame.pden]
				a1 := dlen
				invoke _pf64_big_bitlen
				mem64[stack + frame.bd] = r0

				// est_log2 = exp10 + bn - bd; target = est_log2 - 52 (clamp -1074)
				t0 = mem64[stack + frame.bn]
				t0 += exp10
				a1 = mem64[stack + frame.bd]
				t0 -= a1
				t0 -= 52
				a1 = t0
				a1 += 1074
				if a1 <s 0 then
					t0 = -1074
				end
				mem64[stack + frame.target] = t0
				// s = exp10 - target
				a1 = exp10
				a1 -= t0
				mem64[stack + frame.sv] = a1
				if a1 >s 0 then
					a0 = mem64[stack + frame.pnum]
					a1 := nlen
					a2 = mem64[stack + frame.sv]
					invoke _pf64_big_shl
					nlen := r0
				elseif a1 <s 0 then
					t0 = 0
					t0 -= a1
					a0 = mem64[stack + frame.pden]
					a1 := dlen
					a2 := t0
					invoke _pf64_big_shl
					dlen := r0
				end

				// q = floor(num / den) with binary long division
				t1 = 0
				mem64[stack + frame.qv] = t1
				a0 = mem64[stack + frame.pnum]
				a1 := nlen
				invoke _pf64_big_bitlen
				mem64[stack + frame.bn] = r0
				a0 = mem64[stack + frame.pden]
				a1 := dlen
				invoke _pf64_big_bitlen
				mem64[stack + frame.bd] = r0
				t0 = mem64[stack + frame.bn]
				a1 = mem64[stack + frame.bd]
				t0 -= a1
				if t0 <s 0 then
					goto .div_done
				end
				mem64[stack + frame.top] = t0
				if t0 >s 0 then
					a0 = mem64[stack + frame.pden]
					a1 := dlen
					a2 = mem64[stack + frame.top]
					invoke _pf64_big_shl
					dlen := r0
				end
				t0 = mem64[stack + frame.top]
				mem64[stack + frame.iv] = t0
				.div_loop:
				a0 = mem64[stack + frame.pnum]
				a1 := nlen
				a2 = mem64[stack + frame.pden]
				a3 := dlen
				invoke _pf64_big_cmp
				if r0 <s 0 then
					goto .div_next
				end
				a0 = mem64[stack + frame.pnum]
				a1 := nlen
				a2 = mem64[stack + frame.pden]
				a3 := dlen
				invoke _pf64_big_sub
				nlen := r0
				t0 = mem64[stack + frame.qv]
				t0 <<= 1
				t0 |= 1
				mem64[stack + frame.qv] = t0
				goto .div_shift
				.div_next:
				t0 = mem64[stack + frame.qv]
				t0 <<= 1
				mem64[stack + frame.qv] = t0
				.div_shift:
				t0 = mem64[stack + frame.iv]
				if t0 == 0 then
					goto .div_done
				end
				a0 = mem64[stack + frame.pden]
				a1 := dlen
				invoke _pf64_big_shr1
				dlen := r0
				t0 = mem64[stack + frame.iv]
				t0 -= 1
				mem64[stack + frame.iv] = t0
				goto .div_loop
				.div_done:

				// If normal target_exp > -1074 and q < 2^52, refine by one bit.
				t0 = mem64[stack + frame.target]
				a1 = t0
				a1 += 1074
				if a1 <=s 0 then
					goto .no_refine
				end
				movi @a0, 0x0010000000000000
				t1 = mem64[stack + frame.qv]
				if t1 >=u a0 then
					goto .no_refine
				end
				t0 -= 1
				mem64[stack + frame.target] = t0
				a0 = mem64[stack + frame.pnum]
				a1 := nlen
				a2 = 1
				invoke _pf64_big_shl
				nlen := r0
				t1 = mem64[stack + frame.qv]
				t1 <<= 1
				mem64[stack + frame.qv] = t1
				a0 = mem64[stack + frame.pnum]
				a1 := nlen
				a2 = mem64[stack + frame.pden]
				a3 := dlen
				invoke _pf64_big_cmp
				if r0 >=s 0 then
					a0 = mem64[stack + frame.pnum]
					a1 := nlen
					a2 = mem64[stack + frame.pden]
					a3 := dlen
					invoke _pf64_big_sub
					nlen := r0
					t1 = mem64[stack + frame.qv]
					t1 |= 1
					mem64[stack + frame.qv] = t1
				end
				.no_refine:

				// Round to nearest-even using remainder (if nonzero).
				if nlen == 0 then
					goto .no_round
				end
				a0 = mem64[stack + frame.pnum]
				a1 := nlen
				a2 = 1
				invoke _pf64_big_shl
				nlen := r0
				a0 = mem64[stack + frame.pnum]
				a1 := nlen
				a2 = mem64[stack + frame.pden]
				a3 := dlen
				invoke _pf64_big_cmp
				t0 = r0
				if t0 >s 0 then
					goto .inc_q
				end
				if t0 <s 0 then
					goto .no_round
				end
				t1 = mem64[stack + frame.qv]
				t1 &= 1
				if t1 == 0 then
					goto .no_round
				end
				.inc_q:
				t1 = mem64[stack + frame.qv]
				t1 += 1
				mem64[stack + frame.qv] = t1
				.no_round:
				movi @a0, 0x0020000000000000
				t1 = mem64[stack + frame.qv]
				if t1 ~= a0 then
					goto .no_carry
				end
				t1 >>= 1
				mem64[stack + frame.qv] = t1
				t0 = mem64[stack + frame.target]
				t0 += 1
				mem64[stack + frame.target] = t0
				.no_carry:
				// subnormal iff target_exp == -1074 and q < 2^52
				t0 = mem64[stack + frame.target]
				a1 = 0
				a1 -= 1074
				if t0 ~= a1 then
					goto .pack_normal
				end
				movi @a0, 0x0010000000000000
				t1 = mem64[stack + frame.qv]
				if t1 >=u a0 then
					goto .pack_normal
				end
				r0 := t1
				goto .df_done
				.pack_normal:
				t0 = mem64[stack + frame.target]
				t0 += 1075
				if t0 >=u 2047 then
					movi @r0, 0x7FF0000000000000
					goto .df_done
				end
				t0 <<= 52
				movi @a0, 0x000FFFFFFFFFFFFF
				t1 = mem64[stack + frame.qv]
				t1 &= a0
				t0 |= t1
				r0 := t0
				.df_done:
			end
			ret
		end

	// _pf64_rat_to_f64(nlo, nhi, d, e2) -> positive normal f64 bits
	// Exact rounding of (N / D) * 2^e2 with N 128-bit, D < 2^63.
	align 4
	_pf64_rat_to_f64:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let nlo @ abi.s0, nhi @ abi.s1, dv @ abi.s2, ev @ abi.s3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(xlo: u64, xhi: u64, bn: u64, bd: u64, sv: u64, qv: u64, rem: u64, cnt: u64, bq: u64), align 16
				nlo := a0
				nhi := a1
				dv := a2
				ev := a3

				if nhi ~= 0 then
					a0 := nhi
					invoke _pf64_bitlen64
					mem64[stack + frame.bn] = r0
					t0 = mem64[stack + frame.bn]
					t0 += 64
					mem64[stack + frame.bn] = t0
				else
					a0 := nlo
					invoke _pf64_bitlen64
					mem64[stack + frame.bn] = r0
				end
				a0 := dv
				invoke _pf64_bitlen64
				mem64[stack + frame.bd] = r0

				// s = 53 + bD - bN
				t0 = mem64[stack + frame.bd]
				t0 += 53
				a1 = mem64[stack + frame.bn]
				t0 -= a1
				mem64[stack + frame.sv] = t0
				mem64[stack + frame.xlo] = nlo
				mem64[stack + frame.xhi] = nhi

				if t0 >s 0 then
					mem64[stack + frame.cnt] = t0
					.shl_n_loop:
					t0 = mem64[stack + frame.cnt]
					if t0 == 0 then
						goto .shl_n_done
					end
					t1 = mem64[stack + frame.xhi]
					t1 <<= 1
					a0 = mem64[stack + frame.xlo]
					a1 = a0
					a1 >>= 63
					t1 |= a1
					a0 <<= 1
					mem64[stack + frame.xhi] = t1
					mem64[stack + frame.xlo] = a0
					t0 -= 1
					mem64[stack + frame.cnt] = t0
					goto .shl_n_loop
					.shl_n_done:
				elseif t0 <s 0 then
					a0 = 0
					a0 -= t0
					mem64[stack + frame.cnt] = a0
					.shl_d_loop:
					t0 = mem64[stack + frame.cnt]
					if t0 == 0 then
						goto .shl_d_done
					end
					dv <<= 1
					t0 -= 1
					mem64[stack + frame.cnt] = t0
					goto .shl_d_loop
					.shl_d_done:
				end

				// 128/64 binary long division: q = floor(N / D), rem = N mod D
				t0 = 0
				mem64[stack + frame.qv] = t0
				mem64[stack + frame.rem] = t0
				t0 = 128
				mem64[stack + frame.cnt] = t0
				.div_loop:
				t0 = mem64[stack + frame.cnt]
				if t0 == 0 then
					goto .div_done
				end
				t0 = mem64[stack + frame.xhi]
				a0 = t0
				a0 >>= 63
				t0 <<= 1
				a1 = mem64[stack + frame.xlo]
				a2 = a1
				a2 >>= 63
				t0 |= a2
				mem64[stack + frame.xhi] = t0
				a1 <<= 1
				mem64[stack + frame.xlo] = a1
				a2 = mem64[stack + frame.rem]
				a2 <<= 1
				a2 |= a0
				a3 = mem64[stack + frame.qv]
				a3 <<= 1
				if a2 >=u dv then
					a2 -= dv
					a3 |= 1
				end
				mem64[stack + frame.rem] = a2
				mem64[stack + frame.qv] = a3
				t0 = mem64[stack + frame.cnt]
				t0 -= 1
				mem64[stack + frame.cnt] = t0
				goto .div_loop
				.div_done:
				a0 = mem64[stack + frame.qv]
				invoke _pf64_bitlen64
				mem64[stack + frame.bq] = r0
				t0 = mem64[stack + frame.bq]
				if t0 == 53 then
					a0 = mem64[stack + frame.rem]
					a0 <<= 1
					if a0 >u dv then
						goto .round_up
					end
					if a0 <u dv then
						goto .after_round
					end
					t1 = mem64[stack + frame.qv]
					t1 &= 1
					if t1 == 0 then
						goto .after_round
					end
					.round_up:
					t1 = mem64[stack + frame.qv]
					t1 += 1
					mem64[stack + frame.qv] = t1
					.after_round:
				elseif t0 == 54 then
					t1 = mem64[stack + frame.qv]
					a0 = t1
					a0 &= 1
					t1 >>= 1
					mem64[stack + frame.qv] = t1
					ev += 1
					if a0 ~= 0 then
						a1 = mem64[stack + frame.rem]
						if a1 ~= 0 then
							t1 += 1
							mem64[stack + frame.qv] = t1
						else
							a2 = t1
							a2 &= 1
							if a2 ~= 0 then
								t1 += 1
								mem64[stack + frame.qv] = t1
							end
						end
					end
				else
					r0 = 0
					goto .rt_done
				end

				movi @a0, 0x0020000000000000
				t1 = mem64[stack + frame.qv]
				if t1 ~= a0 then
					goto .no_carry
				end
				t1 >>= 1
				mem64[stack + frame.qv] = t1
				ev += 1
				.no_carry:
				// biased = ev - sv + 1075; frac = q & 0x000FFFFFFFFFFFFF
				t0 := ev
				a1 = mem64[stack + frame.sv]
				t0 -= a1
				t0 += 1075
				t0 <<= 52
				movi @a0, 0x000FFFFFFFFFFFFF
				t1 = mem64[stack + frame.qv]
				t1 &= a0
				t0 |= t1
				r0 := t0
				.rt_done:
			end
			ret
		end

	// _pf64_clinger(mant, exp10) -> positive normal f64 bits
	align 4
	_pf64_clinger:
		do
			let mant @ abi.arg0, exp @ abi.arg1
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let d @ abi.s0, e2 @ abi.s1, p5 @ abi.s2, k @ abi.s3
			let t0 @ abi.t0, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(lo: u64, hi: u64, kk: u64), align 16
				e2 := exp
				if exp <s 0 then
					k = 0
					k -= exp
				else
					k := exp
				end
				p5 = 1
				mem64[stack + frame.kk] = k
				.mul5:
				t0 = mem64[stack + frame.kk]
				if t0 == 0 then
					goto .mul5_done
				end
				movi @a2, 5
				p5 *= a2
				t0 -= 1
				mem64[stack + frame.kk] = t0
				goto .mul5
				.mul5_done:
				if exp <s 0 then
					mem64[stack + frame.lo] = mant
					t0 = 0
					mem64[stack + frame.hi] = t0
					d := p5
				else
					a0 := mant
					a1 := p5
					invoke _pf64_mul128
					mem64[stack + frame.lo] = r0
					mem64[stack + frame.hi] = r1
					d = 1
				end
				a0 = mem64[stack + frame.lo]
				a1 = mem64[stack + frame.hi]
				a2 := d
				a3 := e2
				invoke _pf64_rat_to_f64
			end
			ret
		end

	// _pf64_eisel_lemire(mant, q) -> (bits, ok) ; ok=0 -> caller BigInt fallback
	align 4
	_pf64_eisel_lemire:
		do
			let mant @ abi.arg0, qv @ abi.arg1
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let w @ abi.s0, qs @ abi.s1, plo @ abi.s2, phi @ abi.s3, hi @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lo: u64, maint: u64, lz: u64, power2: u64, upper: u64, idx: u64), align 16
				w := mant
				qs := qv
				a0 := qv
				a0 += 342
				if a0 >=u 651 then
					if qs <s 0 then
						r0 = 0
					else
						movi @r0, 0x7FF0000000000000
					end
					r1 = 1
					goto .el_done
				end
				mem64[stack + frame.idx] = a0

				a0 := w
				invoke _pf64_clz64
				mem64[stack + frame.lz] = r0
				a0 := w
				a1 = mem64[stack + frame.lz]
				invoke _pf64_shl64
				w := r0

				a0 = mem64[stack + frame.idx]
				a0 <<= 4
				addr @a2, _pf64_pow5_table
				hi = mem64[a2 + a0]
				a1 = a0
				a1 += 8
				a3 = mem64[a2 + a1]
				mem64[stack + frame.lo] = a3

				a0 := w
				a1 := hi
				invoke _pf64_mul128
				plo := r0
				phi := r1
				t0 = phi
				t0 &= 0x1ff
				if t0 == 0x1ff then
					a0 := w
					a1 = mem64[stack + frame.lo]
					invoke _pf64_mul128
					a0 = plo
					a0 += r1
					if a0 <u r1 then
						phi += 1
					end
					plo := a0
					// Lemire carry-ambiguity bailout: if low 9 bits of phi are still all 1s and plo >= 2^64-2,
					// truncated table error + dropped mullo can flip rounding -> fall back to exact BigInt.
					t0 = phi
					t0 &= 0x1ff
					if t0 == 0x1ff then
						t1 = -2
						if plo >=u t1 then
							r0 = 0
							r1 = 0
							goto .el_done
						end
					end
				end

				t0 = phi
				t0 >>= 63
				mem64[stack + frame.upper] = t0
				if t0 ~= 0 then
					t1 = phi
					t1 >>= 10
					mem64[stack + frame.maint] = t1
				else
					t1 = phi
					t1 >>= 9
					mem64[stack + frame.maint] = t1
				end

				// power2 = floor(217706*q / 65536) + 63 + upperbit - lz + 1023
				if qs <s 0 then
					a0 = 0
					a0 -= qs
					movi @a1, 217706
					a0 *= a1
					movi @a1, 65535
					a0 += a1
					a0 >>= 16
					a0 = -a0
				else
					a0 := qs
					movi @a1, 217706
					a0 *= a1
					a0 >>= 16
				end
				a0 += 63
				a0 += 1023
				a1 = mem64[stack + frame.upper]
				a0 += a1
				a1 = mem64[stack + frame.lz]
				a0 -= a1
				mem64[stack + frame.power2] = a0
				if a0 <=s 0 then
					r0 = 0
					r1 = 0
					goto .el_done
				end

				// Near-tie suspicion (both even and odd halfway ties) -> fall back to exact BigInt.
				if plo <=u 1 then
					t1 = mem64[stack + frame.maint]
					t0 = t1
					t0 &= 1
					if t0 == 1 then
						t0 = mem64[stack + frame.upper]
						if t0 ~= 0 then
							t1 <<= 10
						else
							t1 <<= 9
						end
						if t1 == phi then
							r0 = 0
							r1 = 0
							goto .el_done
						end
					end
				end

				t0 = mem64[stack + frame.maint]
				t1 = t0
				t1 &= 1
				t0 += t1
				t0 >>= 1
				mem64[stack + frame.maint] = t0

				movi @a0, 0x0020000000000000
				if t0 >=u a0 then
					t0 >>= 1
					a1 = mem64[stack + frame.power2]
					a1 += 1
					mem64[stack + frame.power2] = a1
				end
				movi @a0, 0xFFEFFFFFFFFFFFFF
				t0 &= a0
				mem64[stack + frame.maint] = t0

				t0 = mem64[stack + frame.power2]
				if t0 >=u 2047 then
					movi @a0, 2047
					mem64[stack + frame.power2] = a0
					t1 = 0
					mem64[stack + frame.maint] = t1
				end
				t0 = mem64[stack + frame.power2]
				t0 <<= 52
				a0 = mem64[stack + frame.maint]
				t0 |= a0
				r0 := t0
				r1 = 1
				.el_done:
			end
			ret
		end

	// parse_f64_exact(ptr, len) -> (bits, ok)
	align 4
	parse_f64_exact: // advise:ignore prefix-stutter
		do
			let ptr @ abi.s0, slen @ abi.s1, digs @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(digs_buf: u8[800], p: u64, neg: u64, sig: u64, mant: u64, ndig: u64, exp10: u64, trunc: u64, sticky: u64, saw: u64, expv: u64, eneg: u64, edig: u64, c: u64, d: u64, total: u64, tmp: u64), align 16
				ptr := a0
				slen := a1
				addr_stack @digs, frame.digs_buf

				if slen == 0 then
					goto .pf_fail
				end
				// exact unsigned "NaN" -> canonical +qNaN
				if slen == 3 then
					t0 = mem8[ptr]
					if t0 == 78 then
						t0 = mem8[ptr + 1]
						if t0 == 97 then
							t0 = mem8[ptr + 2]
							if t0 == 78 then
								movi @r0, 0x7FF8000000000000
								r1 = 1
								goto .pf_done
							end
						end
					end
				end

				t1 = 0
				mem64[stack + frame.p] = t1
				mem64[stack + frame.neg] = t1
				t0 = mem8[ptr]
				if t0 == 45 then
					t1 = 1
					mem64[stack + frame.neg] = t1
					mem64[stack + frame.p] = t1
				elseif t0 == 43 then
					t1 = 1
					mem64[stack + frame.p] = t1
				end

				// [+-]?Infinity (exact span)
				t0 = slen
				t1 = mem64[stack + frame.p]
				t0 -= t1
				if t0 == 8 then
					a0 := ptr
					a0 += t1
					t1 = 1
					mem64[stack + frame.tmp] = t1
					t0 = mem8[a0]
					if t0 ~= 73 then
						t1 = 0
						mem64[stack + frame.tmp] = t1
					end
					t0 = mem8[a0 + 1]
					if t0 ~= 110 then
						t1 = 0
						mem64[stack + frame.tmp] = t1
					end
					t0 = mem8[a0 + 2]
					if t0 ~= 102 then
						t1 = 0
						mem64[stack + frame.tmp] = t1
					end
					t0 = mem8[a0 + 3]
					if t0 ~= 105 then
						t1 = 0
						mem64[stack + frame.tmp] = t1
					end
					t0 = mem8[a0 + 4]
					if t0 ~= 110 then
						t1 = 0
						mem64[stack + frame.tmp] = t1
					end
					t0 = mem8[a0 + 5]
					if t0 ~= 105 then
						t1 = 0
						mem64[stack + frame.tmp] = t1
					end
					t0 = mem8[a0 + 6]
					if t0 ~= 116 then
						t1 = 0
						mem64[stack + frame.tmp] = t1
					end
					t0 = mem8[a0 + 7]
					if t0 ~= 121 then
						t1 = 0
						mem64[stack + frame.tmp] = t1
					end
					t0 = mem64[stack + frame.tmp]
					if t0 ~= 0 then
						movi @r0, 0x7FF0000000000000
						r1 = 1
						goto .pf_finish_sign
					end
				end

				t1 = 0
				mem64[stack + frame.sig] = t1
				mem64[stack + frame.mant] = t1
				mem64[stack + frame.ndig] = t1
				mem64[stack + frame.exp10] = t1
				mem64[stack + frame.trunc] = t1
				mem64[stack + frame.sticky] = t1
				mem64[stack + frame.saw] = t1
				movi @a0, 10

				// ---- integer part ----
				.int_loop:
				t0 = mem64[stack + frame.p]
				if t0 >=u slen then
					goto .int_done
				end
				t1 = mem8[ptr + t0]
				mem64[stack + frame.c] = t1
				t1 -= 48
				if t1 >u 9 then
					goto .int_done
				end
				a2 = 1
				mem64[stack + frame.saw] = a2
				mem64[stack + frame.d] = t1
				t0 = mem64[stack + frame.ndig]
				if t0 ~= 0 then
					goto .int_sig
				end
				t1 = mem64[stack + frame.d]
				if t1 ~= 0 then
					goto .int_sig
				end
				goto .int_adv
				.int_sig:
				t0 = mem64[stack + frame.sig]
				if t0 >=u 19 then
					a2 = 1
					mem64[stack + frame.trunc] = a2
					goto .int_store
				end
				t0 = mem64[stack + frame.mant]
				movi @a1, 10
				t0 *= a1
				t1 = mem64[stack + frame.d]
				t0 += t1
				mem64[stack + frame.mant] = t0
				t0 = mem64[stack + frame.sig]
				t0 += 1
				mem64[stack + frame.sig] = t0
				.int_store:
				t0 = mem64[stack + frame.ndig]
				if t0 >=u 768 then
					t1 = mem64[stack + frame.d]
					if t1 ~= 0 then
						a2 = 1
						mem64[stack + frame.sticky] = a2
					end
					t1 = mem64[stack + frame.exp10]
					t1 += 1
					mem64[stack + frame.exp10] = t1
				else
					t1 = mem64[stack + frame.c]
					mem8[digs + t0] = t1
					t0 += 1
					mem64[stack + frame.ndig] = t0
				end
				.int_adv:
				t0 = mem64[stack + frame.p]
				t0 += 1
				mem64[stack + frame.p] = t0
				goto .int_loop
				.int_done:

				// ---- optional fractional part ----
				t0 = mem64[stack + frame.p]
				if t0 >=u slen then
					goto .chk_seen
				end
				t0 = mem8[ptr + t0]
				if t0 ~= 46 then
					goto .chk_seen
				end
				t0 = mem64[stack + frame.p]
				t0 += 1
				mem64[stack + frame.p] = t0
				.frac_loop:
				t0 = mem64[stack + frame.p]
				if t0 >=u slen then
					goto .chk_seen
				end
				t1 = mem8[ptr + t0]
				mem64[stack + frame.c] = t1
				t1 -= 48
				if t1 >u 9 then
					goto .chk_seen
				end
				a2 = 1
				mem64[stack + frame.saw] = a2
				mem64[stack + frame.d] = t1
				t0 = mem64[stack + frame.ndig]
				if t0 ~= 0 then
					goto .frac_sig
				end
				t1 = mem64[stack + frame.d]
				if t1 ~= 0 then
					goto .frac_sig
				end
				// leading fractional zero: exp10 -= 1 (cannot overflow i64 since bounded by slen)
				t1 = mem64[stack + frame.exp10]
				t1 -= 1
				mem64[stack + frame.exp10] = t1
				goto .frac_adv
				.frac_sig:
				t0 = mem64[stack + frame.sig]
				if t0 >=u 19 then
					a2 = 1
					mem64[stack + frame.trunc] = a2
					goto .frac_store
				end
				t0 = mem64[stack + frame.mant]
				movi @a1, 10
				t0 *= a1
				t1 = mem64[stack + frame.d]
				t0 += t1
				mem64[stack + frame.mant] = t0
				t0 = mem64[stack + frame.sig]
				t0 += 1
				mem64[stack + frame.sig] = t0
				.frac_store:
				t0 = mem64[stack + frame.ndig]
				if t0 >=u 768 then
					t1 = mem64[stack + frame.d]
					if t1 ~= 0 then
						a2 = 1
						mem64[stack + frame.sticky] = a2
					end
				else
					t1 = mem64[stack + frame.c]
					mem8[digs + t0] = t1
					t0 += 1
					mem64[stack + frame.ndig] = t0
					t1 = mem64[stack + frame.exp10]
					t1 -= 1
					mem64[stack + frame.exp10] = t1
				end
				.frac_adv:
				t0 = mem64[stack + frame.p]
				t0 += 1
				mem64[stack + frame.p] = t0
				goto .frac_loop

				.chk_seen:
				t0 = mem64[stack + frame.saw]
				if t0 == 0 then
					goto .pf_fail
				end
				t1 = 0
				mem64[stack + frame.expv] = t1
				t0 = mem64[stack + frame.p]
				if t0 >=u slen then
					goto .after_exp
				end
				t0 = mem8[ptr + t0]
				if t0 == 101 then
					goto .parse_exp
				end
				if t0 ~= 69 then
					goto .after_exp
				end
				.parse_exp:
				t0 = mem64[stack + frame.p]
				t0 += 1
				mem64[stack + frame.p] = t0
				a2 = 0
				mem64[stack + frame.eneg] = a2
				if t0 <u slen then
					t1 = mem8[ptr + t0]
					if t1 == 45 then
						a2 = 1
						mem64[stack + frame.eneg] = a2
						t0 += 1
						mem64[stack + frame.p] = t0
					elseif t1 == 43 then
						t0 += 1
						mem64[stack + frame.p] = t0
					end
				end
				a2 = 0
				mem64[stack + frame.edig] = a2
				mem64[stack + frame.expv] = a2
				.exp_loop:
				t0 = mem64[stack + frame.p]
				if t0 >=u slen then
					goto .exp_done
				end
				t1 = mem8[ptr + t0]
				t1 -= 48
				if t1 >u 9 then
					goto .exp_done
				end
				a2 = 1
				mem64[stack + frame.edig] = a2
				t0 = mem64[stack + frame.expv]
				movi @a1, 1000000000000
				if t0 <u a1 then
					movi @a2, 10
					t0 *= a2
					t0 += t1
					mem64[stack + frame.expv] = t0
				end
				t0 = mem64[stack + frame.p]
				t0 += 1
				mem64[stack + frame.p] = t0
				goto .exp_loop
				.exp_done:
				t0 = mem64[stack + frame.edig]
				if t0 == 0 then
					goto .pf_fail
				end
				t0 = mem64[stack + frame.eneg]
				if t0 ~= 0 then
					t1 = mem64[stack + frame.expv]
					t1 = -t1
					mem64[stack + frame.expv] = t1
				end
				.after_exp:
				t0 = mem64[stack + frame.p]
				if t0 ~= slen then
					goto .pf_fail
				end
				// total_exp = exp10 + expv
				t0 = mem64[stack + frame.exp10]
				t1 = mem64[stack + frame.expv]
				t0 += t1
				mem64[stack + frame.total] = t0
				t1 = mem64[stack + frame.ndig]
				if t1 == 0 then
					r0 = 0
					r1 = 1
					goto .pf_finish_sign
				end

				// ---- Fast path 1: Clinger (<=15 sig digits, |exp10| <= 22) ----
				t0 = mem64[stack + frame.trunc]
				if t0 ~= 0 then
					goto .pf_bigint
				end
				t0 = mem64[stack + frame.sig]
				if t0 >u 15 then
					goto .pf_try_el
				end
				t1 = mem64[stack + frame.total]
				t1 += 22
				if t1 <u 45 then
					a0 = mem64[stack + frame.mant]
					a1 = mem64[stack + frame.total]
					invoke _pf64_clinger
					r1 = 1
					goto .pf_finish_sign
				end
				.pf_try_el:
				t0 = mem64[stack + frame.sig]
				if t0 >u 19 then
					goto .pf_bigint
				end
				a0 = mem64[stack + frame.mant]
				a1 = mem64[stack + frame.total]
				invoke _pf64_eisel_lemire
				if r1 ~= 0 then
					goto .pf_finish_sign
				end
				goto .pf_bigint

				.pf_bigint:
				t0 = mem64[stack + frame.sticky]
				if t0 ~= 0 then
					t0 = mem64[stack + frame.ndig]
					a2 = 49
					mem8[digs + t0] = a2
					t0 += 1
					mem64[stack + frame.ndig] = t0
					t1 = mem64[stack + frame.total]
					t1 -= 1
					mem64[stack + frame.total] = t1
				else
					.strip_loop:
					t0 = mem64[stack + frame.ndig]
					if t0 <=u 1 then
						goto .strip_done
					end
					t0 -= 1
					t1 = mem8[digs + t0]
					if t1 ~= 48 then
						goto .strip_done
					end
					mem64[stack + frame.ndig] = t0
					t1 = mem64[stack + frame.total]
					t1 += 1
					mem64[stack + frame.total] = t1
					goto .strip_loop
					.strip_done:
				end
				a0 := digs
				a1 = mem64[stack + frame.ndig]
				a2 = mem64[stack + frame.total]
				invoke _pf64_dec_to_f64
				r1 = 1
				goto .pf_finish_sign

				.pf_finish_sign:
				t0 = mem64[stack + frame.neg]
				if t0 ~= 0 then
					movi @t1, 0x8000000000000000
					r0 |= t1
				end
				goto .pf_done
				.pf_fail:
				r0 = 0
				r1 = 0
				.pf_done:
			end
			ret
		end

	// Powers of five 5^-342 .. 5^308 (128-bit normalized, pair per entry)
	align 8
	_pf64_pow5_table:
		qword 0xeef453d6923bd65a, 0x113faa2906a13b3f
		qword 0x9558b4661b6565f8, 0x4ac7ca59a424c507
		qword 0xbaaee17fa23ebf76, 0x5d79bcf00d2df649
		qword 0xe95a99df8ace6f53, 0xf4d82c2c107973dc
		qword 0x91d8a02bb6c10594, 0x79071b9b8a4be869
		qword 0xb64ec836a47146f9, 0x9748e2826cdee284
		qword 0xe3e27a444d8d98b7, 0xfd1b1b2308169b25
		qword 0x8e6d8c6ab0787f72, 0xfe30f0f5e50e20f7
		qword 0xb208ef855c969f4f, 0xbdbd2d335e51a935
		qword 0xde8b2b66b3bc4723, 0xad2c788035e61382
		qword 0x8b16fb203055ac76, 0x4c3bcb5021afcc31
		qword 0xaddcb9e83c6b1793, 0xdf4abe242a1bbf3d
		qword 0xd953e8624b85dd78, 0xd71d6dad34a2af0d
		qword 0x87d4713d6f33aa6b, 0x8672648c40e5ad68
		qword 0xa9c98d8ccb009506, 0x680efdaf511f18c2
		qword 0xd43bf0effdc0ba48, 0x0212bd1b2566def2
		qword 0x84a57695fe98746d, 0x014bb630f7604b57
		qword 0xa5ced43b7e3e9188, 0x419ea3bd35385e2d
		qword 0xcf42894a5dce35ea, 0x52064cac828675b9
		qword 0x818995ce7aa0e1b2, 0x7343efebd1940993
		qword 0xa1ebfb4219491a1f, 0x1014ebe6c5f90bf8
		qword 0xca66fa129f9b60a6, 0xd41a26e077774ef6
		qword 0xfd00b897478238d0, 0x8920b098955522b4
		qword 0x9e20735e8cb16382, 0x55b46e5f5d5535b0
		qword 0xc5a890362fddbc62, 0xeb2189f734aa831d
		qword 0xf712b443bbd52b7b, 0xa5e9ec7501d523e4
		qword 0x9a6bb0aa55653b2d, 0x47b233c92125366e
		qword 0xc1069cd4eabe89f8, 0x999ec0bb696e840a
		qword 0xf148440a256e2c76, 0xc00670ea43ca250d
		qword 0x96cd2a865764dbca, 0x380406926a5e5728
		qword 0xbc807527ed3e12bc, 0xc605083704f5ecf2
		qword 0xeba09271e88d976b, 0xf7864a44c633682e
		qword 0x93445b8731587ea3, 0x7ab3ee6afbe0211d
		qword 0xb8157268fdae9e4c, 0x5960ea05bad82964
		qword 0xe61acf033d1a45df, 0x6fb92487298e33bd
		qword 0x8fd0c16206306bab, 0xa5d3b6d479f8e056
		qword 0xb3c4f1ba87bc8696, 0x8f48a4899877186c
		qword 0xe0b62e2929aba83c, 0x331acdabfe94de87
		qword 0x8c71dcd9ba0b4925, 0x9ff0c08b7f1d0b14
		qword 0xaf8e5410288e1b6f, 0x07ecf0ae5ee44dd9
		qword 0xdb71e91432b1a24a, 0xc9e82cd9f69d6150
		qword 0x892731ac9faf056e, 0xbe311c083a225cd2
		qword 0xab70fe17c79ac6ca, 0x6dbd630a48aaf406
		qword 0xd64d3d9db981787d, 0x092cbbccdad5b108
		qword 0x85f0468293f0eb4e, 0x25bbf56008c58ea5
		qword 0xa76c582338ed2621, 0xaf2af2b80af6f24e
		qword 0xd1476e2c07286faa, 0x1af5af660db4aee1
		qword 0x82cca4db847945ca, 0x50d98d9fc890ed4d
		qword 0xa37fce126597973c, 0xe50ff107bab528a0
		qword 0xcc5fc196fefd7d0c, 0x1e53ed49a96272c8
		qword 0xff77b1fcbebcdc4f, 0x25e8e89c13bb0f7a
		qword 0x9faacf3df73609b1, 0x77b191618c54e9ac
		qword 0xc795830d75038c1d, 0xd59df5b9ef6a2417
		qword 0xf97ae3d0d2446f25, 0x4b0573286b44ad1d
		qword 0x9becce62836ac577, 0x4ee367f9430aec32
		qword 0xc2e801fb244576d5, 0x229c41f793cda73f
		qword 0xf3a20279ed56d48a, 0x6b43527578c1110f
		qword 0x9845418c345644d6, 0x830a13896b78aaa9
		qword 0xbe5691ef416bd60c, 0x23cc986bc656d553
		qword 0xedec366b11c6cb8f, 0x2cbfbe86b7ec8aa8
		qword 0x94b3a202eb1c3f39, 0x7bf7d71432f3d6a9
		qword 0xb9e08a83a5e34f07, 0xdaf5ccd93fb0cc53
		qword 0xe858ad248f5c22c9, 0xd1b3400f8f9cff68
		qword 0x91376c36d99995be, 0x23100809b9c21fa1
		qword 0xb58547448ffffb2d, 0xabd40a0c2832a78a
		qword 0xe2e69915b3fff9f9, 0x16c90c8f323f516c
		qword 0x8dd01fad907ffc3b, 0xae3da7d97f6792e3
		qword 0xb1442798f49ffb4a, 0x99cd11cfdf41779c
		qword 0xdd95317f31c7fa1d, 0x40405643d711d583
		qword 0x8a7d3eef7f1cfc52, 0x482835ea666b2572
		qword 0xad1c8eab5ee43b66, 0xda3243650005eecf
		qword 0xd863b256369d4a40, 0x90bed43e40076a82
		qword 0x873e4f75e2224e68, 0x5a7744a6e804a291
		qword 0xa90de3535aaae202, 0x711515d0a205cb36
		qword 0xd3515c2831559a83, 0x0d5a5b44ca873e03
		qword 0x8412d9991ed58091, 0xe858790afe9486c2
		qword 0xa5178fff668ae0b6, 0x626e974dbe39a872
		qword 0xce5d73ff402d98e3, 0xfb0a3d212dc8128f
		qword 0x80fa687f881c7f8e, 0x7ce66634bc9d0b99
		qword 0xa139029f6a239f72, 0x1c1fffc1ebc44e80
		qword 0xc987434744ac874e, 0xa327ffb266b56220
		qword 0xfbe9141915d7a922, 0x4bf1ff9f0062baa8
		qword 0x9d71ac8fada6c9b5, 0x6f773fc3603db4a9
		qword 0xc4ce17b399107c22, 0xcb550fb4384d21d3
		qword 0xf6019da07f549b2b, 0x7e2a53a146606a48
		qword 0x99c102844f94e0fb, 0x2eda7444cbfc426d
		qword 0xc0314325637a1939, 0xfa911155fefb5308
		qword 0xf03d93eebc589f88, 0x793555ab7eba27ca
		qword 0x96267c7535b763b5, 0x4bc1558b2f3458de
		qword 0xbbb01b9283253ca2, 0x9eb1aaedfb016f16
		qword 0xea9c227723ee8bcb, 0x465e15a979c1cadc
		qword 0x92a1958a7675175f, 0x0bfacd89ec191ec9
		qword 0xb749faed14125d36, 0xcef980ec671f667b
		qword 0xe51c79a85916f484, 0x82b7e12780e7401a
		qword 0x8f31cc0937ae58d2, 0xd1b2ecb8b0908810
		qword 0xb2fe3f0b8599ef07, 0x861fa7e6dcb4aa15
		qword 0xdfbdcece67006ac9, 0x67a791e093e1d49a
		qword 0x8bd6a141006042bd, 0xe0c8bb2c5c6d24e0
		qword 0xaecc49914078536d, 0x58fae9f773886e18
		qword 0xda7f5bf590966848, 0xaf39a475506a899e
		qword 0x888f99797a5e012d, 0x6d8406c952429603
		qword 0xaab37fd7d8f58178, 0xc8e5087ba6d33b83
		qword 0xd5605fcdcf32e1d6, 0xfb1e4a9a90880a64
		qword 0x855c3be0a17fcd26, 0x5cf2eea09a55067f
		qword 0xa6b34ad8c9dfc06f, 0xf42faa48c0ea481e
		qword 0xd0601d8efc57b08b, 0xf13b94daf124da26
		qword 0x823c12795db6ce57, 0x76c53d08d6b70858
		qword 0xa2cb1717b52481ed, 0x54768c4b0c64ca6e
		qword 0xcb7ddcdda26da268, 0xa9942f5dcf7dfd09
		qword 0xfe5d54150b090b02, 0xd3f93b35435d7c4c
		qword 0x9efa548d26e5a6e1, 0xc47bc5014a1a6daf
		qword 0xc6b8e9b0709f109a, 0x359ab6419ca1091b
		qword 0xf867241c8cc6d4c0, 0xc30163d203c94b62
		qword 0x9b407691d7fc44f8, 0x79e0de63425dcf1d
		qword 0xc21094364dfb5636, 0x985915fc12f542e4
		qword 0xf294b943e17a2bc4, 0x3e6f5b7b17b2939d
		qword 0x979cf3ca6cec5b5a, 0xa705992ceecf9c42
		qword 0xbd8430bd08277231, 0x50c6ff782a838353
		qword 0xece53cec4a314ebd, 0xa4f8bf5635246428
		qword 0x940f4613ae5ed136, 0x871b7795e136be99
		qword 0xb913179899f68584, 0x28e2557b59846e3f
		qword 0xe757dd7ec07426e5, 0x331aeada2fe589cf
		qword 0x9096ea6f3848984f, 0x3ff0d2c85def7621
		qword 0xb4bca50b065abe63, 0x0fed077a756b53a9
		qword 0xe1ebce4dc7f16dfb, 0xd3e8495912c62894
		qword 0x8d3360f09cf6e4bd, 0x64712dd7abbbd95c
		qword 0xb080392cc4349dec, 0xbd8d794d96aacfb3
		qword 0xdca04777f541c567, 0xecf0d7a0fc5583a0
		qword 0x89e42caaf9491b60, 0xf41686c49db57244
		qword 0xac5d37d5b79b6239, 0x311c2875c522ced5
		qword 0xd77485cb25823ac7, 0x7d633293366b828b
		qword 0x86a8d39ef77164bc, 0xae5dff9c02033197
		qword 0xa8530886b54dbdeb, 0xd9f57f830283fdfc
		qword 0xd267caa862a12d66, 0xd072df63c324fd7b
		qword 0x8380dea93da4bc60, 0x4247cb9e59f71e6d
		qword 0xa46116538d0deb78, 0x52d9be85f074e608
		qword 0xcd795be870516656, 0x67902e276c921f8b
		qword 0x806bd9714632dff6, 0x00ba1cd8a3db53b6
		qword 0xa086cfcd97bf97f3, 0x80e8a40eccd228a4
		qword 0xc8a883c0fdaf7df0, 0x6122cd128006b2cd
		qword 0xfad2a4b13d1b5d6c, 0x796b805720085f81
		qword 0x9cc3a6eec6311a63, 0xcbe3303674053bb0
		qword 0xc3f490aa77bd60fc, 0xbedbfc4411068a9c
		qword 0xf4f1b4d515acb93b, 0xee92fb5515482d44
		qword 0x991711052d8bf3c5, 0x751bdd152d4d1c4a
		qword 0xbf5cd54678eef0b6, 0xd262d45a78a0635d
		qword 0xef340a98172aace4, 0x86fb897116c87c34
		qword 0x9580869f0e7aac0e, 0xd45d35e6ae3d4da0
		qword 0xbae0a846d2195712, 0x8974836059cca109
		qword 0xe998d258869facd7, 0x2bd1a438703fc94b
		qword 0x91ff83775423cc06, 0x7b6306a34627ddcf
		qword 0xb67f6455292cbf08, 0x1a3bc84c17b1d542
		qword 0xe41f3d6a7377eeca, 0x20caba5f1d9e4a93
		qword 0x8e938662882af53e, 0x547eb47b7282ee9c
		qword 0xb23867fb2a35b28d, 0xe99e619a4f23aa43
		qword 0xdec681f9f4c31f31, 0x6405fa00e2ec94d4
		qword 0x8b3c113c38f9f37e, 0xde83bc408dd3dd04
		qword 0xae0b158b4738705e, 0x9624ab50b148d445
		qword 0xd98ddaee19068c76, 0x3badd624dd9b0957
		qword 0x87f8a8d4cfa417c9, 0xe54ca5d70a80e5d6
		qword 0xa9f6d30a038d1dbc, 0x5e9fcf4ccd211f4c
		qword 0xd47487cc8470652b, 0x7647c3200069671f
		qword 0x84c8d4dfd2c63f3b, 0x29ecd9f40041e073
		qword 0xa5fb0a17c777cf09, 0xf468107100525890
		qword 0xcf79cc9db955c2cc, 0x7182148d4066eeb4
		qword 0x81ac1fe293d599bf, 0xc6f14cd848405530
		qword 0xa21727db38cb002f, 0xb8ada00e5a506a7c
		qword 0xca9cf1d206fdc03b, 0xa6d90811f0e4851c
		qword 0xfd442e4688bd304a, 0x908f4a166d1da663
		qword 0x9e4a9cec15763e2e, 0x9a598e4e043287fe
		qword 0xc5dd44271ad3cdba, 0x40eff1e1853f29fd
		qword 0xf7549530e188c128, 0xd12bee59e68ef47c
		qword 0x9a94dd3e8cf578b9, 0x82bb74f8301958ce
		qword 0xc13a148e3032d6e7, 0xe36a52363c1faf01
		qword 0xf18899b1bc3f8ca1, 0xdc44e6c3cb279ac1
		qword 0x96f5600f15a7b7e5, 0x29ab103a5ef8c0b9
		qword 0xbcb2b812db11a5de, 0x7415d448f6b6f0e7
		qword 0xebdf661791d60f56, 0x111b495b3464ad21
		qword 0x936b9fcebb25c995, 0xcab10dd900beec34
		qword 0xb84687c269ef3bfb, 0x3d5d514f40eea742
		qword 0xe65829b3046b0afa, 0x0cb4a5a3112a5112
		qword 0x8ff71a0fe2c2e6dc, 0x47f0e785eaba72ab
		qword 0xb3f4e093db73a093, 0x59ed216765690f56
		qword 0xe0f218b8d25088b8, 0x306869c13ec3532c
		qword 0x8c974f7383725573, 0x1e414218c73a13fb
		qword 0xafbd2350644eeacf, 0xe5d1929ef90898fa
		qword 0xdbac6c247d62a583, 0xdf45f746b74abf39
		qword 0x894bc396ce5da772, 0x6b8bba8c328eb783
		qword 0xab9eb47c81f5114f, 0x066ea92f3f326564
		qword 0xd686619ba27255a2, 0xc80a537b0efefebd
		qword 0x8613fd0145877585, 0xbd06742ce95f5f36
		qword 0xa798fc4196e952e7, 0x2c48113823b73704
		qword 0xd17f3b51fca3a7a0, 0xf75a15862ca504c5
		qword 0x82ef85133de648c4, 0x9a984d73dbe722fb
		qword 0xa3ab66580d5fdaf5, 0xc13e60d0d2e0ebba
		qword 0xcc963fee10b7d1b3, 0x318df905079926a8
		qword 0xffbbcfe994e5c61f, 0xfdf17746497f7052
		qword 0x9fd561f1fd0f9bd3, 0xfeb6ea8bedefa633
		qword 0xc7caba6e7c5382c8, 0xfe64a52ee96b8fc0
		qword 0xf9bd690a1b68637b, 0x3dfdce7aa3c673b0
		qword 0x9c1661a651213e2d, 0x06bea10ca65c084e
		qword 0xc31bfa0fe5698db8, 0x486e494fcff30a62
		qword 0xf3e2f893dec3f126, 0x5a89dba3c3efccfa
		qword 0x986ddb5c6b3a76b7, 0xf89629465a75e01c
		qword 0xbe89523386091465, 0xf6bbb397f1135823
		qword 0xee2ba6c0678b597f, 0x746aa07ded582e2c
		qword 0x94db483840b717ef, 0xa8c2a44eb4571cdc
		qword 0xba121a4650e4ddeb, 0x92f34d62616ce413
		qword 0xe896a0d7e51e1566, 0x77b020baf9c81d17
		qword 0x915e2486ef32cd60, 0x0ace1474dc1d122e
		qword 0xb5b5ada8aaff80b8, 0x0d819992132456ba
		qword 0xe3231912d5bf60e6, 0x10e1fff697ed6c69
		qword 0x8df5efabc5979c8f, 0xca8d3ffa1ef463c1
		qword 0xb1736b96b6fd83b3, 0xbd308ff8a6b17cb2
		qword 0xddd0467c64bce4a0, 0xac7cb3f6d05ddbde
		qword 0x8aa22c0dbef60ee4, 0x6bcdf07a423aa96b
		qword 0xad4ab7112eb3929d, 0x86c16c98d2c953c6
		qword 0xd89d64d57a607744, 0xe871c7bf077ba8b7
		qword 0x87625f056c7c4a8b, 0x11471cd764ad4972
		qword 0xa93af6c6c79b5d2d, 0xd598e40d3dd89bcf
		qword 0xd389b47879823479, 0x4aff1d108d4ec2c3
		qword 0x843610cb4bf160cb, 0xcedf722a585139ba
		qword 0xa54394fe1eedb8fe, 0xc2974eb4ee658828
		qword 0xce947a3da6a9273e, 0x733d226229feea32
		qword 0x811ccc668829b887, 0x0806357d5a3f525f
		qword 0xa163ff802a3426a8, 0xca07c2dcb0cf26f7
		qword 0xc9bcff6034c13052, 0xfc89b393dd02f0b5
		qword 0xfc2c3f3841f17c67, 0xbbac2078d443ace2
		qword 0x9d9ba7832936edc0, 0xd54b944b84aa4c0d
		qword 0xc5029163f384a931, 0x0a9e795e65d4df11
		qword 0xf64335bcf065d37d, 0x4d4617b5ff4a16d5
		qword 0x99ea0196163fa42e, 0x504bced1bf8e4e45
		qword 0xc06481fb9bcf8d39, 0xe45ec2862f71e1d6
		qword 0xf07da27a82c37088, 0x5d767327bb4e5a4c
		qword 0x964e858c91ba2655, 0x3a6a07f8d510f86f
		qword 0xbbe226efb628afea, 0x890489f70a55368b
		qword 0xeadab0aba3b2dbe5, 0x2b45ac74ccea842e
		qword 0x92c8ae6b464fc96f, 0x3b0b8bc90012929d
		qword 0xb77ada0617e3bbcb, 0x09ce6ebb40173744
		qword 0xe55990879ddcaabd, 0xcc420a6a101d0515
		qword 0x8f57fa54c2a9eab6, 0x9fa946824a12232d
		qword 0xb32df8e9f3546564, 0x47939822dc96abf9
		qword 0xdff9772470297ebd, 0x59787e2b93bc56f7
		qword 0x8bfbea76c619ef36, 0x57eb4edb3c55b65a
		qword 0xaefae51477a06b03, 0xede622920b6b23f1
		qword 0xdab99e59958885c4, 0xe95fab368e45eced
		qword 0x88b402f7fd75539b, 0x11dbcb0218ebb414
		qword 0xaae103b5fcd2a881, 0xd652bdc29f26a119
		qword 0xd59944a37c0752a2, 0x4be76d3346f0495f
		qword 0x857fcae62d8493a5, 0x6f70a4400c562ddb
		qword 0xa6dfbd9fb8e5b88e, 0xcb4ccd500f6bb952
		qword 0xd097ad07a71f26b2, 0x7e2000a41346a7a7
		qword 0x825ecc24c873782f, 0x8ed400668c0c28c8
		qword 0xa2f67f2dfa90563b, 0x728900802f0f32fa
		qword 0xcbb41ef979346bca, 0x4f2b40a03ad2ffb9
		qword 0xfea126b7d78186bc, 0xe2f610c84987bfa8
		qword 0x9f24b832e6b0f436, 0x0dd9ca7d2df4d7c9
		qword 0xc6ede63fa05d3143, 0x91503d1c79720dbb
		qword 0xf8a95fcf88747d94, 0x75a44c6397ce912a
		qword 0x9b69dbe1b548ce7c, 0xc986afbe3ee11aba
		qword 0xc24452da229b021b, 0xfbe85badce996168
		qword 0xf2d56790ab41c2a2, 0xfae27299423fb9c3
		qword 0x97c560ba6b0919a5, 0xdccd879fc967d41a
		qword 0xbdb6b8e905cb600f, 0x5400e987bbc1c920
		qword 0xed246723473e3813, 0x290123e9aab23b68
		qword 0x9436c0760c86e30b, 0xf9a0b6720aaf6521
		qword 0xb94470938fa89bce, 0xf808e40e8d5b3e69
		qword 0xe7958cb87392c2c2, 0xb60b1d1230b20e04
		qword 0x90bd77f3483bb9b9, 0xb1c6f22b5e6f48c2
		qword 0xb4ecd5f01a4aa828, 0x1e38aeb6360b1af3
		qword 0xe2280b6c20dd5232, 0x25c6da63c38de1b0
		qword 0x8d590723948a535f, 0x579c487e5a38ad0e
		qword 0xb0af48ec79ace837, 0x2d835a9df0c6d851
		qword 0xdcdb1b2798182244, 0xf8e431456cf88e65
		qword 0x8a08f0f8bf0f156b, 0x1b8e9ecb641b58ff
		qword 0xac8b2d36eed2dac5, 0xe272467e3d222f3f
		qword 0xd7adf884aa879177, 0x5b0ed81dcc6abb0f
		qword 0x86ccbb52ea94baea, 0x98e947129fc2b4e9
		qword 0xa87fea27a539e9a5, 0x3f2398d747b36224
		qword 0xd29fe4b18e88640e, 0x8eec7f0d19a03aad
		qword 0x83a3eeeef9153e89, 0x1953cf68300424ac
		qword 0xa48ceaaab75a8e2b, 0x5fa8c3423c052dd7
		qword 0xcdb02555653131b6, 0x3792f412cb06794d
		qword 0x808e17555f3ebf11, 0xe2bbd88bbee40bd0
		qword 0xa0b19d2ab70e6ed6, 0x5b6aceaeae9d0ec4
		qword 0xc8de047564d20a8b, 0xf245825a5a445275
		qword 0xfb158592be068d2e, 0xeed6e2f0f0d56712
		qword 0x9ced737bb6c4183d, 0x55464dd69685606b
		qword 0xc428d05aa4751e4c, 0xaa97e14c3c26b886
		qword 0xf53304714d9265df, 0xd53dd99f4b3066a8
		qword 0x993fe2c6d07b7fab, 0xe546a8038efe4029
		qword 0xbf8fdb78849a5f96, 0xde98520472bdd033
		qword 0xef73d256a5c0f77c, 0x963e66858f6d4440
		qword 0x95a8637627989aad, 0xdde7001379a44aa8
		qword 0xbb127c53b17ec159, 0x5560c018580d5d52
		qword 0xe9d71b689dde71af, 0xaab8f01e6e10b4a6
		qword 0x9226712162ab070d, 0xcab3961304ca70e8
		qword 0xb6b00d69bb55c8d1, 0x3d607b97c5fd0d22
		qword 0xe45c10c42a2b3b05, 0x8cb89a7db77c506a
		qword 0x8eb98a7a9a5b04e3, 0x77f3608e92adb242
		qword 0xb267ed1940f1c61c, 0x55f038b237591ed3
		qword 0xdf01e85f912e37a3, 0x6b6c46dec52f6688
		qword 0x8b61313bbabce2c6, 0x2323ac4b3b3da015
		qword 0xae397d8aa96c1b77, 0xabec975e0a0d081a
		qword 0xd9c7dced53c72255, 0x96e7bd358c904a21
		qword 0x881cea14545c7575, 0x7e50d64177da2e54
		qword 0xaa242499697392d2, 0xdde50bd1d5d0b9e9
		qword 0xd4ad2dbfc3d07787, 0x955e4ec64b44e864
		qword 0x84ec3c97da624ab4, 0xbd5af13bef0b113e
		qword 0xa6274bbdd0fadd61, 0xecb1ad8aeacdd58e
		qword 0xcfb11ead453994ba, 0x67de18eda5814af2
		qword 0x81ceb32c4b43fcf4, 0x80eacf948770ced7
		qword 0xa2425ff75e14fc31, 0xa1258379a94d028d
		qword 0xcad2f7f5359a3b3e, 0x096ee45813a04330
		qword 0xfd87b5f28300ca0d, 0x8bca9d6e188853fc
		qword 0x9e74d1b791e07e48, 0x775ea264cf55347e
		qword 0xc612062576589dda, 0x95364afe032a819e
		qword 0xf79687aed3eec551, 0x3a83ddbd83f52205
		qword 0x9abe14cd44753b52, 0xc4926a9672793543
		qword 0xc16d9a0095928a27, 0x75b7053c0f178294
		qword 0xf1c90080baf72cb1, 0x5324c68b12dd6339
		qword 0x971da05074da7bee, 0xd3f6fc16ebca5e04
		qword 0xbce5086492111aea, 0x88f4bb1ca6bcf585
		qword 0xec1e4a7db69561a5, 0x2b31e9e3d06c32e6
		qword 0x9392ee8e921d5d07, 0x3aff322e62439fd0
		qword 0xb877aa3236a4b449, 0x09befeb9fad487c3
		qword 0xe69594bec44de15b, 0x4c2ebe687989a9b4
		qword 0x901d7cf73ab0acd9, 0x0f9d37014bf60a11
		qword 0xb424dc35095cd80f, 0x538484c19ef38c95
		qword 0xe12e13424bb40e13, 0x2865a5f206b06fba
		qword 0x8cbccc096f5088cb, 0xf93f87b7442e45d4
		qword 0xafebff0bcb24aafe, 0xf78f69a51539d749
		qword 0xdbe6fecebdedd5be, 0xb573440e5a884d1c
		qword 0x89705f4136b4a597, 0x31680a88f8953031
		qword 0xabcc77118461cefc, 0xfdc20d2b36ba7c3e
		qword 0xd6bf94d5e57a42bc, 0x3d32907604691b4d
		qword 0x8637bd05af6c69b5, 0xa63f9a49c2c1b110
		qword 0xa7c5ac471b478423, 0x0fcf80dc33721d54
		qword 0xd1b71758e219652b, 0xd3c36113404ea4a9
		qword 0x83126e978d4fdf3b, 0x645a1cac083126ea
		qword 0xa3d70a3d70a3d70a, 0x3d70a3d70a3d70a4
		qword 0xcccccccccccccccc, 0xcccccccccccccccd
		qword 0x8000000000000000, 0x0000000000000000
		qword 0xa000000000000000, 0x0000000000000000
		qword 0xc800000000000000, 0x0000000000000000
		qword 0xfa00000000000000, 0x0000000000000000
		qword 0x9c40000000000000, 0x0000000000000000
		qword 0xc350000000000000, 0x0000000000000000
		qword 0xf424000000000000, 0x0000000000000000
		qword 0x9896800000000000, 0x0000000000000000
		qword 0xbebc200000000000, 0x0000000000000000
		qword 0xee6b280000000000, 0x0000000000000000
		qword 0x9502f90000000000, 0x0000000000000000
		qword 0xba43b74000000000, 0x0000000000000000
		qword 0xe8d4a51000000000, 0x0000000000000000
		qword 0x9184e72a00000000, 0x0000000000000000
		qword 0xb5e620f480000000, 0x0000000000000000
		qword 0xe35fa931a0000000, 0x0000000000000000
		qword 0x8e1bc9bf04000000, 0x0000000000000000
		qword 0xb1a2bc2ec5000000, 0x0000000000000000
		qword 0xde0b6b3a76400000, 0x0000000000000000
		qword 0x8ac7230489e80000, 0x0000000000000000
		qword 0xad78ebc5ac620000, 0x0000000000000000
		qword 0xd8d726b7177a8000, 0x0000000000000000
		qword 0x878678326eac9000, 0x0000000000000000
		qword 0xa968163f0a57b400, 0x0000000000000000
		qword 0xd3c21bcecceda100, 0x0000000000000000
		qword 0x84595161401484a0, 0x0000000000000000
		qword 0xa56fa5b99019a5c8, 0x0000000000000000
		qword 0xcecb8f27f4200f3a, 0x0000000000000000
		qword 0x813f3978f8940984, 0x4000000000000000
		qword 0xa18f07d736b90be5, 0x5000000000000000
		qword 0xc9f2c9cd04674ede, 0xa400000000000000
		qword 0xfc6f7c4045812296, 0x4d00000000000000
		qword 0x9dc5ada82b70b59d, 0xf020000000000000
		qword 0xc5371912364ce305, 0x6c28000000000000
		qword 0xf684df56c3e01bc6, 0xc732000000000000
		qword 0x9a130b963a6c115c, 0x3c7f400000000000
		qword 0xc097ce7bc90715b3, 0x4b9f100000000000
		qword 0xf0bdc21abb48db20, 0x1e86d40000000000
		qword 0x96769950b50d88f4, 0x1314448000000000
		qword 0xbc143fa4e250eb31, 0x17d955a000000000
		qword 0xeb194f8e1ae525fd, 0x5dcfab0800000000
		qword 0x92efd1b8d0cf37be, 0x5aa1cae500000000
		qword 0xb7abc627050305ad, 0xf14a3d9e40000000
		qword 0xe596b7b0c643c719, 0x6d9ccd05d0000000
		qword 0x8f7e32ce7bea5c6f, 0xe4820023a2000000
		qword 0xb35dbf821ae4f38b, 0xdda2802c8a800000
		qword 0xe0352f62a19e306e, 0xd50b2037ad200000
		qword 0x8c213d9da502de45, 0x4526f422cc340000
		qword 0xaf298d050e4395d6, 0x9670b12b7f410000
		qword 0xdaf3f04651d47b4c, 0x3c0cdd765f114000
		qword 0x88d8762bf324cd0f, 0xa5880a69fb6ac800
		qword 0xab0e93b6efee0053, 0x8eea0d047a457a00
		qword 0xd5d238a4abe98068, 0x72a4904598d6d880
		qword 0x85a36366eb71f041, 0x47a6da2b7f864750
		qword 0xa70c3c40a64e6c51, 0x999090b65f67d924
		qword 0xd0cf4b50cfe20765, 0xfff4b4e3f741cf6d
		qword 0x82818f1281ed449f, 0xbff8f10e7a8921a4
		qword 0xa321f2d7226895c7, 0xaff72d52192b6a0d
		qword 0xcbea6f8ceb02bb39, 0x9bf4f8a69f764490
		qword 0xfee50b7025c36a08, 0x02f236d04753d5b4
		qword 0x9f4f2726179a2245, 0x01d762422c946590
		qword 0xc722f0ef9d80aad6, 0x424d3ad2b7b97ef5
		qword 0xf8ebad2b84e0d58b, 0xd2e0898765a7deb2
		qword 0x9b934c3b330c8577, 0x63cc55f49f88eb2f
		qword 0xc2781f49ffcfa6d5, 0x3cbf6b71c76b25fb
		qword 0xf316271c7fc3908a, 0x8bef464e3945ef7a
		qword 0x97edd871cfda3a56, 0x97758bf0e3cbb5ac
		qword 0xbde94e8e43d0c8ec, 0x3d52eeed1cbea317
		qword 0xed63a231d4c4fb27, 0x4ca7aaa863ee4bdd
		qword 0x945e455f24fb1cf8, 0x8fe8caa93e74ef6a
		qword 0xb975d6b6ee39e436, 0xb3e2fd538e122b44
		qword 0xe7d34c64a9c85d44, 0x60dbbca87196b616
		qword 0x90e40fbeea1d3a4a, 0xbc8955e946fe31cd
		qword 0xb51d13aea4a488dd, 0x6babab6398bdbe41
		qword 0xe264589a4dcdab14, 0xc696963c7eed2dd1
		qword 0x8d7eb76070a08aec, 0xfc1e1de5cf543ca2
		qword 0xb0de65388cc8ada8, 0x3b25a55f43294bcb
		qword 0xdd15fe86affad912, 0x49ef0eb713f39ebe
		qword 0x8a2dbf142dfcc7ab, 0x6e3569326c784337
		qword 0xacb92ed9397bf996, 0x49c2c37f07965404
		qword 0xd7e77a8f87daf7fb, 0xdc33745ec97be906
		qword 0x86f0ac99b4e8dafd, 0x69a028bb3ded71a3
		qword 0xa8acd7c0222311bc, 0xc40832ea0d68ce0c
		qword 0xd2d80db02aabd62b, 0xf50a3fa490c30190
		qword 0x83c7088e1aab65db, 0x792667c6da79e0fa
		qword 0xa4b8cab1a1563f52, 0x577001b891185938
		qword 0xcde6fd5e09abcf26, 0xed4c0226b55e6f86
		qword 0x80b05e5ac60b6178, 0x544f8158315b05b4
		qword 0xa0dc75f1778e39d6, 0x696361ae3db1c721
		qword 0xc913936dd571c84c, 0x03bc3a19cd1e38e9
		qword 0xfb5878494ace3a5f, 0x04ab48a04065c723
		qword 0x9d174b2dcec0e47b, 0x62eb0d64283f9c76
		qword 0xc45d1df942711d9a, 0x3ba5d0bd324f8394
		qword 0xf5746577930d6500, 0xca8f44ec7ee36479
		qword 0x9968bf6abbe85f20, 0x7e998b13cf4e1ecb
		qword 0xbfc2ef456ae276e8, 0x9e3fedd8c321a67e
		qword 0xefb3ab16c59b14a2, 0xc5cfe94ef3ea101e
		qword 0x95d04aee3b80ece5, 0xbba1f1d158724a12
		qword 0xbb445da9ca61281f, 0x2a8a6e45ae8edc97
		qword 0xea1575143cf97226, 0xf52d09d71a3293bd
		qword 0x924d692ca61be758, 0x593c2626705f9c56
		qword 0xb6e0c377cfa2e12e, 0x6f8b2fb00c77836c
		qword 0xe498f455c38b997a, 0x0b6dfb9c0f956447
		qword 0x8edf98b59a373fec, 0x4724bd4189bd5eac
		qword 0xb2977ee300c50fe7, 0x58edec91ec2cb657
		qword 0xdf3d5e9bc0f653e1, 0x2f2967b66737e3ed
		qword 0x8b865b215899f46c, 0xbd79e0d20082ee74
		qword 0xae67f1e9aec07187, 0xecd8590680a3aa11
		qword 0xda01ee641a708de9, 0xe80e6f4820cc9495
		qword 0x884134fe908658b2, 0x3109058d147fdcdd
		qword 0xaa51823e34a7eede, 0xbd4b46f0599fd415
		qword 0xd4e5e2cdc1d1ea96, 0x6c9e18ac7007c91a
		qword 0x850fadc09923329e, 0x03e2cf6bc604ddb0
		qword 0xa6539930bf6bff45, 0x84db8346b786151c
		qword 0xcfe87f7cef46ff16, 0xe612641865679a63
		qword 0x81f14fae158c5f6e, 0x4fcb7e8f3f60c07e
		qword 0xa26da3999aef7749, 0xe3be5e330f38f09d
		qword 0xcb090c8001ab551c, 0x5cadf5bfd3072cc5
		qword 0xfdcb4fa002162a63, 0x73d9732fc7c8f7f6
		qword 0x9e9f11c4014dda7e, 0x2867e7fddcdd9afa
		qword 0xc646d63501a1511d, 0xb281e1fd541501b8
		qword 0xf7d88bc24209a565, 0x1f225a7ca91a4226
		qword 0x9ae757596946075f, 0x3375788de9b06958
		qword 0xc1a12d2fc3978937, 0x0052d6b1641c83ae
		qword 0xf209787bb47d6b84, 0xc0678c5dbd23a49a
		qword 0x9745eb4d50ce6332, 0xf840b7ba963646e0
		qword 0xbd176620a501fbff, 0xb650e5a93bc3d898
		qword 0xec5d3fa8ce427aff, 0xa3e51f138ab4cebe
		qword 0x93ba47c980e98cdf, 0xc66f336c36b10137
		qword 0xb8a8d9bbe123f017, 0xb80b0047445d4184
		qword 0xe6d3102ad96cec1d, 0xa60dc059157491e5
		qword 0x9043ea1ac7e41392, 0x87c89837ad68db2f
		qword 0xb454e4a179dd1877, 0x29babe4598c311fb
		qword 0xe16a1dc9d8545e94, 0xf4296dd6fef3d67a
		qword 0x8ce2529e2734bb1d, 0x1899e4a65f58660c
		qword 0xb01ae745b101e9e4, 0x5ec05dcff72e7f8f
		qword 0xdc21a1171d42645d, 0x76707543f4fa1f73
		qword 0x899504ae72497eba, 0x6a06494a791c53a8
		qword 0xabfa45da0edbde69, 0x0487db9d17636892
		qword 0xd6f8d7509292d603, 0x45a9d2845d3c42b6
		qword 0x865b86925b9bc5c2, 0x0b8a2392ba45a9b2
		qword 0xa7f26836f282b732, 0x8e6cac7768d7141e
		qword 0xd1ef0244af2364ff, 0x3207d795430cd926
		qword 0x8335616aed761f1f, 0x7f44e6bd49e807b8
		qword 0xa402b9c5a8d3a6e7, 0x5f16206c9c6209a6
		qword 0xcd036837130890a1, 0x36dba887c37a8c0f
		qword 0x802221226be55a64, 0xc2494954da2c9789
		qword 0xa02aa96b06deb0fd, 0xf2db9baa10b7bd6c
		qword 0xc83553c5c8965d3d, 0x6f92829494e5acc7
		qword 0xfa42a8b73abbf48c, 0xcb772339ba1f17f9
		qword 0x9c69a97284b578d7, 0xff2a760414536efb
		qword 0xc38413cf25e2d70d, 0xfef5138519684aba
		qword 0xf46518c2ef5b8cd1, 0x7eb258665fc25d69
		qword 0x98bf2f79d5993802, 0xef2f773ffbd97a61
		qword 0xbeeefb584aff8603, 0xaafb550ffacfd8fa
		qword 0xeeaaba2e5dbf6784, 0x95ba2a53f983cf38
		qword 0x952ab45cfa97a0b2, 0xdd945a747bf26183
		qword 0xba756174393d88df, 0x94f971119aeef9e4
		qword 0xe912b9d1478ceb17, 0x7a37cd5601aab85d
		qword 0x91abb422ccb812ee, 0xac62e055c10ab33a
		qword 0xb616a12b7fe617aa, 0x577b986b314d6009
		qword 0xe39c49765fdf9d94, 0xed5a7e85fda0b80b
		qword 0x8e41ade9fbebc27d, 0x14588f13be847307
		qword 0xb1d219647ae6b31c, 0x596eb2d8ae258fc8
		qword 0xde469fbd99a05fe3, 0x6fca5f8ed9aef3bb
		qword 0x8aec23d680043bee, 0x25de7bb9480d5854
		qword 0xada72ccc20054ae9, 0xaf561aa79a10ae6a
		qword 0xd910f7ff28069da4, 0x1b2ba1518094da04
		qword 0x87aa9aff79042286, 0x90fb44d2f05d0842
		qword 0xa99541bf57452b28, 0x353a1607ac744a53
		qword 0xd3fa922f2d1675f2, 0x42889b8997915ce8
		qword 0x847c9b5d7c2e09b7, 0x69956135febada11
		qword 0xa59bc234db398c25, 0x43fab9837e699095
		qword 0xcf02b2c21207ef2e, 0x94f967e45e03f4bb
		qword 0x8161afb94b44f57d, 0x1d1be0eebac278f5
		qword 0xa1ba1ba79e1632dc, 0x6462d92a69731732
		qword 0xca28a291859bbf93, 0x7d7b8f7503cfdcfe
		qword 0xfcb2cb35e702af78, 0x5cda735244c3d43e
		qword 0x9defbf01b061adab, 0x3a0888136afa64a7
		qword 0xc56baec21c7a1916, 0x088aaa1845b8fdd0
		qword 0xf6c69a72a3989f5b, 0x8aad549e57273d45
		qword 0x9a3c2087a63f6399, 0x36ac54e2f678864b
		qword 0xc0cb28a98fcf3c7f, 0x84576a1bb416a7dd
		qword 0xf0fdf2d3f3c30b9f, 0x656d44a2a11c51d5
		qword 0x969eb7c47859e743, 0x9f644ae5a4b1b325
		qword 0xbc4665b596706114, 0x873d5d9f0dde1fee
		qword 0xeb57ff22fc0c7959, 0xa90cb506d155a7ea
		qword 0x9316ff75dd87cbd8, 0x09a7f12442d588f2
		qword 0xb7dcbf5354e9bece, 0x0c11ed6d538aeb2f
		qword 0xe5d3ef282a242e81, 0x8f1668c8a86da5fa
		qword 0x8fa475791a569d10, 0xf96e017d694487bc
		qword 0xb38d92d760ec4455, 0x37c981dcc395a9ac
		qword 0xe070f78d3927556a, 0x85bbe253f47b1417
		qword 0x8c469ab843b89562, 0x93956d7478ccec8e
		qword 0xaf58416654a6babb, 0x387ac8d1970027b2
		qword 0xdb2e51bfe9d0696a, 0x06997b05fcc0319e
		qword 0x88fcf317f22241e2, 0x441fece3bdf81f03
		qword 0xab3c2fddeeaad25a, 0xd527e81cad7626c3
		qword 0xd60b3bd56a5586f1, 0x8a71e223d8d3b074
		qword 0x85c7056562757456, 0xf6872d5667844e49
		qword 0xa738c6bebb12d16c, 0xb428f8ac016561db
		qword 0xd106f86e69d785c7, 0xe13336d701beba52
		qword 0x82a45b450226b39c, 0xecc0024661173473
		qword 0xa34d721642b06084, 0x27f002d7f95d0190
		qword 0xcc20ce9bd35c78a5, 0x31ec038df7b441f4
		qword 0xff290242c83396ce, 0x7e67047175a15271
		qword 0x9f79a169bd203e41, 0x0f0062c6e984d386
		qword 0xc75809c42c684dd1, 0x52c07b78a3e60868
		qword 0xf92e0c3537826145, 0xa7709a56ccdf8a82
		qword 0x9bbcc7a142b17ccb, 0x88a66076400bb691
		qword 0xc2abf989935ddbfe, 0x6acff893d00ea435
		qword 0xf356f7ebf83552fe, 0x0583f6b8c4124d43
		qword 0x98165af37b2153de, 0xc3727a337a8b704a
		qword 0xbe1bf1b059e9a8d6, 0x744f18c0592e4c5c
		qword 0xeda2ee1c7064130c, 0x1162def06f79df73
		qword 0x9485d4d1c63e8be7, 0x8addcb5645ac2ba8
		qword 0xb9a74a0637ce2ee1, 0x6d953e2bd7173692
		qword 0xe8111c87c5c1ba99, 0xc8fa8db6ccdd0437
		qword 0x910ab1d4db9914a0, 0x1d9c9892400a22a2
		qword 0xb54d5e4a127f59c8, 0x2503beb6d00cab4b
		qword 0xe2a0b5dc971f303a, 0x2e44ae64840fd61d
		qword 0x8da471a9de737e24, 0x5ceaecfed289e5d2
		qword 0xb10d8e1456105dad, 0x7425a83e872c5f47
		qword 0xdd50f1996b947518, 0xd12f124e28f77719
		qword 0x8a5296ffe33cc92f, 0x82bd6b70d99aaa6f
		qword 0xace73cbfdc0bfb7b, 0x636cc64d1001550b
		qword 0xd8210befd30efa5a, 0x3c47f7e05401aa4e
		qword 0x8714a775e3e95c78, 0x65acfaec34810a71
		qword 0xa8d9d1535ce3b396, 0x7f1839a741a14d0d
		qword 0xd31045a8341ca07c, 0x1ede48111209a050
		qword 0x83ea2b892091e44d, 0x934aed0aab460432
		qword 0xa4e4b66b68b65d60, 0xf81da84d5617853f
		qword 0xce1de40642e3f4b9, 0x36251260ab9d668e
		qword 0x80d2ae83e9ce78f3, 0xc1d72b7c6b426019
		qword 0xa1075a24e4421730, 0xb24cf65b8612f81f
		qword 0xc94930ae1d529cfc, 0xdee033f26797b627
		qword 0xfb9b7cd9a4a7443c, 0x169840ef017da3b1
		qword 0x9d412e0806e88aa5, 0x8e1f289560ee864e
		qword 0xc491798a08a2ad4e, 0xf1a6f2bab92a27e2
		qword 0xf5b5d7ec8acb58a2, 0xae10af696774b1db
		qword 0x9991a6f3d6bf1765, 0xacca6da1e0a8ef29
		qword 0xbff610b0cc6edd3f, 0x17fd090a58d32af3
		qword 0xeff394dcff8a948e, 0xddfc4b4cef07f5b0
		qword 0x95f83d0a1fb69cd9, 0x4abdaf101564f98e
		qword 0xbb764c4ca7a4440f, 0x9d6d1ad41abe37f1
		qword 0xea53df5fd18d5513, 0x84c86189216dc5ed
		qword 0x92746b9be2f8552c, 0x32fd3cf5b4e49bb4
		qword 0xb7118682dbb66a77, 0x3fbc8c33221dc2a1
		qword 0xe4d5e82392a40515, 0x0fabaf3feaa5334a
		qword 0x8f05b1163ba6832d, 0x29cb4d87f2a7400e
		qword 0xb2c71d5bca9023f8, 0x743e20e9ef511012
		qword 0xdf78e4b2bd342cf6, 0x914da9246b255416
		qword 0x8bab8eefb6409c1a, 0x1ad089b6c2f7548e
		qword 0xae9672aba3d0c320, 0xa184ac2473b529b1
		qword 0xda3c0f568cc4f3e8, 0xc9e5d72d90a2741e
		qword 0x8865899617fb1871, 0x7e2fa67c7a658892
		qword 0xaa7eebfb9df9de8d, 0xddbb901b98feeab7
		qword 0xd51ea6fa85785631, 0x552a74227f3ea565
		qword 0x8533285c936b35de, 0xd53a88958f87275f
		qword 0xa67ff273b8460356, 0x8a892abaf368f137
		qword 0xd01fef10a657842c, 0x2d2b7569b0432d85
		qword 0x8213f56a67f6b29b, 0x9c3b29620e29fc73
		qword 0xa298f2c501f45f42, 0x8349f3ba91b47b8f
		qword 0xcb3f2f7642717713, 0x241c70a936219a73
		qword 0xfe0efb53d30dd4d7, 0xed238cd383aa0110
		qword 0x9ec95d1463e8a506, 0xf4363804324a40aa
		qword 0xc67bb4597ce2ce48, 0xb143c6053edcd0d5
		qword 0xf81aa16fdc1b81da, 0xdd94b7868e94050a
		qword 0x9b10a4e5e9913128, 0xca7cf2b4191c8326
		qword 0xc1d4ce1f63f57d72, 0xfd1c2f611f63a3f0
		qword 0xf24a01a73cf2dccf, 0xbc633b39673c8cec
		qword 0x976e41088617ca01, 0xd5be0503e085d813
		qword 0xbd49d14aa79dbc82, 0x4b2d8644d8a74e18
		qword 0xec9c459d51852ba2, 0xddf8e7d60ed1219e
		qword 0x93e1ab8252f33b45, 0xcabb90e5c942b503
		qword 0xb8da1662e7b00a17, 0x3d6a751f3b936243
		qword 0xe7109bfba19c0c9d, 0x0cc512670a783ad4
		qword 0x906a617d450187e2, 0x27fb2b80668b24c5
		qword 0xb484f9dc9641e9da, 0xb1f9f660802dedf6
		qword 0xe1a63853bbd26451, 0x5e7873f8a0396973
		qword 0x8d07e33455637eb2, 0xdb0b487b6423e1e8
		qword 0xb049dc016abc5e5f, 0x91ce1a9a3d2cda62
		qword 0xdc5c5301c56b75f7, 0x7641a140cc7810fb
		qword 0x89b9b3e11b6329ba, 0xa9e904c87fcb0a9d
		qword 0xac2820d9623bf429, 0x546345fa9fbdcd44
		qword 0xd732290fbacaf133, 0xa97c177947ad4095
		qword 0x867f59a9d4bed6c0, 0x49ed8eabcccc485d
		qword 0xa81f301449ee8c70, 0x5c68f256bfff5a74
		qword 0xd226fc195c6a2f8c, 0x73832eec6fff3111
		qword 0x83585d8fd9c25db7, 0xc831fd53c5ff7eab
		qword 0xa42e74f3d032f525, 0xba3e7ca8b77f5e55
		qword 0xcd3a1230c43fb26f, 0x28ce1bd2e55f35eb
		qword 0x80444b5e7aa7cf85, 0x7980d163cf5b81b3
		qword 0xa0555e361951c366, 0xd7e105bcc332621f
		qword 0xc86ab5c39fa63440, 0x8dd9472bf3fefaa7
		qword 0xfa856334878fc150, 0xb14f98f6f0feb951
		qword 0x9c935e00d4b9d8d2, 0x6ed1bf9a569f33d3
		qword 0xc3b8358109e84f07, 0x0a862f80ec4700c8
		qword 0xf4a642e14c6262c8, 0xcd27bb612758c0fa
		qword 0x98e7e9cccfbd7dbd, 0x8038d51cb897789c
		qword 0xbf21e44003acdd2c, 0xe0470a63e6bd56c3
		qword 0xeeea5d5004981478, 0x1858ccfce06cac74
		qword 0x95527a5202df0ccb, 0x0f37801e0c43ebc8
		qword 0xbaa718e68396cffd, 0xd30560258f54e6ba
		qword 0xe950df20247c83fd, 0x47c6b82ef32a2069
		qword 0x91d28b7416cdd27e, 0x4cdc331d57fa5441
		qword 0xb6472e511c81471d, 0xe0133fe4adf8e952
		qword 0xe3d8f9e563a198e5, 0x58180fddd97723a6
		qword 0x8e679c2f5e44ff8f, 0x570f09eaa7ea7648

		// parse_dec2(ptr, end) -> (value, ok): exactly 2 ASCII decimal digits, SWAR validated
		align 4
	parse_dec2: // advise:ignore prefix-stutter
		do
			let ptr @ abi.arg0, stop @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let cur @ abi.t0, tmp @ abi.t1
			let r0 @ abi.ret0, r1 @ abi.ret1
			if stop <u ptr then
				goto .fail
			end
			tmp = stop
			tmp -= ptr
			if tmp <u 2 then
				goto .fail
			end
			tmp = mem16[ptr]
			cur = tmp
			movi @a2, 0xF0F0
			cur &= a2
			movi @a3, 0x3030
			if cur ~= a3 then
				goto .fail
			end
			cur = tmp
			movi @a2, 0x0F0F
			cur &= a2
			a3 = cur
			movi @a2, 0x0606
			a3 += a2
			movi @a2, 0xF0F0
			a3 &= a2
			if a3 ~= 0 then
				goto .fail
			end
			// pair = ((cur * 10) + (cur >> 8)) & 0xFF
			tmp = cur
			tmp <<= 3
			a2 = cur
			a2 <<= 1
			tmp += a2
			a2 = cur
			a2 >>= 8
			tmp += a2
			movi @a2, 0xFF
			tmp &= a2
			r0 = tmp
			r1 = 1
			goto .done
			.fail:
			r0 = 0
			r1 = 0
			.done:
			ret
		end

	// parse_dec4(ptr, end) -> (value, ok): exactly 4 ASCII decimal digits, SWAR validated
	align 4
	parse_dec4: // advise:ignore prefix-stutter
		do
			let ptr @ abi.arg0, stop @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let cur @ abi.t0, tmp @ abi.t1
			let r0 @ abi.ret0, r1 @ abi.ret1
			if stop <u ptr then
				goto .fail
			end
			tmp = stop
			tmp -= ptr
			if tmp <u 4 then
				goto .fail
			end
			cur = mem32[ptr]
			tmp = cur
			movi @a2, 0xF0F0F0F0
			tmp &= a2
			movi @a3, 0x30303030
			if tmp ~= a3 then
				goto .fail
			end
			tmp = cur
			movi @a2, 0x0F0F0F0F
			tmp &= a2
			a3 = tmp
			movi @a2, 0x06060606
			a3 += a2
			movi @a2, 0xF0F0F0F0
			a3 &= a2
			if a3 ~= 0 then
				goto .fail
			end
			a2 = tmp
			a2 >>= 16
			movi @a3, 0xFFFF
			tmp &= a3
			// pair_lo -> a3
			a3 = tmp
			a3 <<= 3
			cur = tmp
			cur <<= 1
			a3 += cur
			cur = tmp
			cur >>= 8
			a3 += cur
			movi @cur, 0xFF
			a3 &= cur
			// pair_hi -> cur
			cur = a2
			cur <<= 3
			tmp = a2
			tmp <<= 1
			cur += tmp
			tmp = a2
			tmp >>= 8
			cur += tmp
			movi @tmp, 0xFF
			cur &= tmp
			// result = pair_lo * 100 + pair_hi
			tmp = a3
			tmp <<= 6
			a2 = a3
			a2 <<= 5
			tmp += a2
			a2 = a3
			a2 <<= 2
			tmp += a2
			tmp += cur
			r0 = tmp
			r1 = 1
			goto .done
			.fail:
			r0 = 0
			r1 = 0
			.done:
			ret
		end
	end

	region text_fp

	align 16
	_pf64_pow10_23:
		f64 1e0
		f64 1e1
		f64 1e2
		f64 1e3
		f64 1e4
		f64 1e5
		f64 1e6
		f64 1e7
		f64 1e8
		f64 1e9
		f64 1e10
		f64 1e11
		f64 1e12
		f64 1e13
		f64 1e14
		f64 1e15
		f64 1e16
		f64 1e17
		f64 1e18
		f64 1e19
		f64 1e20
		f64 1e21
		f64 1e22

		// scale_f64_bits(mant, exp10, neg) -> IEEE-754 f64 bits
		// Clinger exact 1-op fast path; Eisel-Lemire 128-bit path; exact BigInt fallback.
		align 4
	scale_f64_bits:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1
			let r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, locals(digs: u8[24], mant_v: u64, exp_v: u64, sign_v: u64), align 16
				a3 = 0
				if a2 ~= 0 then
					movi @a3, 0x8000000000000000
				end
				mem64[stack + frame.sign_v] = a3
				if a0 == 0 then
					r0 := a3
					goto .done
				end
				if a1 >s 308 then
					movi @r0, 0x7FF0000000000000
					r0 |= a3
					goto .done
				end
				movi @t0, 342
				t0 = -t0
				if a1 <s t0 then
					r0 := a3
					goto .done
				end
				mem64[stack + frame.mant_v] = a0
				mem64[stack + frame.exp_v] = a1
				// Clinger exact path: mant < 2^53 and -22 <= exp10 <= 22
				movi @t0, 0x0020000000000000
				if a0 <u t0 then
					movi @t0, 22
					t0 = -t0
					if a1 >=s t0 then
						if a1 <=s 22 then
							if_arch aarch64
								ucvtf d0, @a0
							elseif_arch x86_64
								cvtsi2sd xmm0, @a0
							end
							t0 = a1
							if t0 <s 0 then
								t0 = -t0
							end
							t0 <<= 3
							addr @t1, _pf64_pow10_23
							t1 += t0
							t1 = mem64[t1]
							if_arch aarch64
								fmov d1, @t1
							elseif_arch x86_64
								movq xmm1, @t1
							end
							if a1 <s 0 then
								if_arch aarch64
									fdiv d0, d0, d1
								elseif_arch x86_64
									divsd xmm0, xmm1
								end
							else
								if_arch aarch64
									fmul d0, d0, d1
								elseif_arch x86_64
									mulsd xmm0, xmm1
								end
							end
							if_arch aarch64
								fmov @r0, d0
							elseif_arch x86_64
								movq @r0, xmm0
							end
							r0 |= a3
							goto .done
						end
					end
				end
				// Eisel-Lemire 128-bit path
				invoke _pf64_eisel_lemire
				if r1 ~= 0 then
					t0 = mem64[stack + frame.sign_v]
					r0 |= t0
					goto .done
				end
				// Exact fallback: decimal digits of mant -> _pf64_dec_to_f64
				addr_stack @a3, frame.digs
				a3 += 24
				t0 = mem64[stack + frame.mant_v]
				movi @t1, 0xcccccccccccccccd
				while t0 ~= 0 do
					if_arch aarch64
						umulh @a0, @t0, @t1
						lsr @a0, @a0, 3
					elseif_arch x86_64
						mov rax, @t0
						mul @t1
						mov @a0, rdx
						shr @a0, 3
					end
					a1 = a0
					a1 <<= 2
					a1 += a0
					a1 <<= 1
					t0 -= a1
					t0 += '0'
					a3 -= 1
					mem8[a3] = t0
					t0 = a0
				end
				a0 = a3
				addr_stack @t0, frame.digs
				t0 += 24
				t0 -= a0
				a1 = t0
				a2 = mem64[stack + frame.exp_v]
				invoke _pf64_dec_to_f64
				t0 = mem64[stack + frame.sign_v]
				r0 |= t0
				.done:
			end
			ret
		end
	end
end
