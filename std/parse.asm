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

	region text_fp, requires=asimd, align=16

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

	region text_fp, align=16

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
