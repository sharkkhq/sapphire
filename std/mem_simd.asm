// std/mem_simd.asm — Layer 1: Freestanding SIMD memory and byte-scanning routines
// Specification: docs/simd-spec.md
// Dependencies: none (genuinely freestanding; requires FP/SIMD unit enabled; reentrant)
// Regions:
//   text       — requires=asimd (AArch64) | requires=sse2 (x86-64)
//   text_avx2  — requires=avx2  (x86-64 only; AVX2 without FMA3; gate via std/arch/cpu.asm)

module_version 1, 0, 0

// hydro: function copy(dst: *u8, src: *const u8, len: usize): *u8
// hydro: function set(dst: *u8, val: u8, len: usize): *u8
// hydro: function zero(dst: *u8, len: usize): *u8
// hydro: function eq(a: *const u8, b: *const u8, len: usize): bool
// hydro: function cmp(a: *const u8, b: *const u8, len: usize): i64
// hydro: function find_byte(ptr: *const u8, len: usize, needle: u8): (usize, bool)
// hydro: function count_byte(ptr: *const u8, len: usize, needle: u8): usize
// hydro: function xor_buf(dst: *u8, src: *const u8, len: usize): *u8

if_arch aarch64
	contract copy
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x5, v0..v3, flags
		stack_max 0
		stack_net 0
	end
	contract set
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x5, v0, flags
		stack_max 0
		stack_net 0
	end
	contract zero
		inputs    x0, x1
		outputs   x0
		clobbers  x1..x5, v0, flags
		stack_max 0
		stack_net 0
	end
	contract eq
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x4, v0..v5, flags
		stack_max 0
		stack_net 0
	end
	contract cmp
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x5, v0..v2, flags
		stack_max 0
		stack_net 0
	end
	contract find_byte
		inputs    x0, x1, x2
		outputs   x0, x1
		clobbers  x2..x6, v0..v6, flags
		stack_max 0
		stack_net 0
	end
	contract count_byte
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x6, v0..v4, flags
		stack_max 0
		stack_net 0
	end
	contract xor_buf
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x6, v0..v3, flags
		stack_max 0
		stack_net 0
	end
elseif_arch x86_64
	if_abi win64_x64
		contract _copy_sysv
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, xmm0..xmm3, flags
			stack_max 0
			stack_net 0
		end
		contract _set_sysv
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rdi, xmm0, flags
			stack_max 0
			stack_net 0
		end
		contract _zero_sysv
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rsi, rdi, xmm0, flags
			stack_max 0
			stack_net 0
		end
		contract _eq_sysv
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		contract _cmp_sysv
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, xmm0..xmm1, flags
			stack_max 0
			stack_net 0
		end
		contract _find_byte_sysv
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, r8, r9, xmm0..xmm1, flags
			stack_max 0
			stack_net 0
		end
		contract _count_byte_sysv
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8, r9, xmm0..xmm2, xmm7, flags
			stack_max 0
			stack_net 0
		end
		contract _xor_buf_sysv
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8, xmm0..xmm3, flags
			stack_max 0
			stack_net 0
		end
		contract _copy_avx2_sysv
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, ymm0..ymm3, flags
			stack_max 0
			stack_net 0
		end
		contract _set_avx2_sysv
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rdi, ymm0, flags
			stack_max 0
			stack_net 0
		end
		contract _zero_avx2_sysv
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rsi, rdi, ymm0, flags
			stack_max 0
			stack_net 0
		end
		contract _eq_avx2_sysv
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, ymm0..ymm1, flags
			stack_max 0
			stack_net 0
		end
		contract _cmp_avx2_sysv
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, ymm0..ymm1, flags
			stack_max 0
			stack_net 0
		end
		contract _find_byte_avx2_sysv
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, r8, r9, ymm0..ymm1, flags
			stack_max 0
			stack_net 0
		end
		contract _count_byte_avx2_sysv
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8, r9, ymm0..ymm3, ymm7, flags
			stack_max 0
			stack_net 0
		end
		contract _xor_buf_avx2_sysv
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8, ymm0..ymm3, flags
			stack_max 0
			stack_net 0
		end
		contract copy
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, rdx, xmm0..xmm3, flags
			stack_max 24
			stack_net 0
		end
		contract set
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, rdx, xmm0, flags
			stack_max 24
			stack_net 0
		end
		contract zero
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, rdx, xmm0, flags
			stack_max 24
			stack_net 0
		end
		contract eq
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, rdx, xmm0..xmm5, flags
			stack_max 24
			stack_net 0
		end
		contract cmp
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, rdx, xmm0..xmm1, flags
			stack_max 24
			stack_net 0
		end
		contract find_byte
			inputs    rcx, rdx, r8
			outputs   rax, rdx
			clobbers  rcx, r8, r9, xmm0..xmm1, flags
			stack_max 24
			stack_net 0
		end
		contract count_byte
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, rdx, r8, r9, xmm0..xmm2, flags
			stack_max 48
			stack_net 0
		end
		contract xor_buf
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, rdx, r8, xmm0..xmm3, flags
			stack_max 24
			stack_net 0
		end
		contract copy_avx2
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, rdx, ymm0..ymm3, flags
			stack_max 24
			stack_net 0
		end
		contract set_avx2
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, rdx, ymm0, flags
			stack_max 24
			stack_net 0
		end
		contract zero_avx2
			inputs    rcx, rdx
			outputs   rax
			clobbers  rcx, rdx, ymm0, flags
			stack_max 24
			stack_net 0
		end
		contract eq_avx2
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, rdx, ymm0..ymm1, flags
			stack_max 24
			stack_net 0
		end
		contract cmp_avx2
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, rdx, ymm0..ymm1, flags
			stack_max 24
			stack_net 0
		end
		contract find_byte_avx2
			inputs    rcx, rdx, r8
			outputs   rax, rdx
			clobbers  rcx, r8, r9, ymm0..ymm1, flags
			stack_max 24
			stack_net 0
		end
		contract count_byte_avx2
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, rdx, r8, r9, ymm0..ymm3, flags
			stack_max 48
			stack_net 0
		end
		contract xor_buf_avx2
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  rcx, rdx, r8, ymm0..ymm3, flags
			stack_max 24
			stack_net 0
		end
	else
		contract copy
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, xmm0..xmm3, flags
			stack_max 0
			stack_net 0
		end
		contract set
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rdi, xmm0, flags
			stack_max 0
			stack_net 0
		end
		contract zero
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rsi, rdi, xmm0, flags
			stack_max 0
			stack_net 0
		end
		contract eq
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, xmm0..xmm5, flags
			stack_max 0
			stack_net 0
		end
		contract cmp
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, xmm0..xmm1, flags
			stack_max 0
			stack_net 0
		end
		contract find_byte
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, r8, r9, xmm0..xmm1, flags
			stack_max 0
			stack_net 0
		end
		contract count_byte
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8, r9, xmm0..xmm2, xmm7, flags
			stack_max 0
			stack_net 0
		end
		contract xor_buf
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8, xmm0..xmm3, flags
			stack_max 0
			stack_net 0
		end
		contract copy_avx2
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, ymm0..ymm3, flags
			stack_max 0
			stack_net 0
		end
		contract set_avx2
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rdi, ymm0, flags
			stack_max 0
			stack_net 0
		end
		contract zero_avx2
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rsi, rdi, ymm0, flags
			stack_max 0
			stack_net 0
		end
		contract eq_avx2
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, ymm0..ymm1, flags
			stack_max 0
			stack_net 0
		end
		contract cmp_avx2
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, ymm0..ymm1, flags
			stack_max 0
			stack_net 0
		end
		contract find_byte_avx2
			inputs    rdi, rsi, rdx
			outputs   rax, rdx
			clobbers  rcx, r8, r9, ymm0..ymm1, flags
			stack_max 0
			stack_net 0
		end
		contract count_byte_avx2
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8, r9, ymm0..ymm3, ymm7, flags
			stack_max 0
			stack_net 0
		end
		contract xor_buf_avx2
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8, ymm0..ymm3, flags
			stack_max 0
			stack_net 0
		end
	end
end

if_arch aarch64
	region text, requires=asimd
	align 4
	// copy — 64B-unrolled NEON copy of non-overlapping [src, src+len) to [dst, dst+len)
	//   Requires   : AArch64 ASIMD (NEON)
	//   Convention : Single value (x0)
	//   Inputs     : x0=dst, x1=src, x2=len
	//   Outputs    : x0=dst
	//   Clobbers   : x1..x5, v0..v3, flags
	//   Stack      : 0 bytes (leaf)
	//   Memory     : reads [src, src+len), writes [dst, dst+len)
	//   Preconds   : ranges must not overlap; valid pointers when len > 0
	//   Calls      : none (leaf)
	copy:
		mov x3, x0
		mov x4, x0
		cmp x2, 16
		b.lo .small
	.q64:
		cmp x2, 64
		b.lo .q16
		ldp q0, q1, [x1], 32
		ldp q2, q3, [x1], 32
		stp q0, q1, [x4], 32
		stp q2, q3, [x4], 32
		sub x2, x2, 64
		b .q64
	.q16:
		cmp x2, 16
		b.lo .qtail
		ldr q0, [x1], 16
		str q0, [x4], 16
		sub x2, x2, 16
		b .q16
	.qtail:
		cbz x2, .done
		add x1, x1, x2
		sub x1, x1, 16
		add x4, x4, x2
		sub x4, x4, 16
		ldr q0, [x1]
		str q0, [x4]
		b .done
	.small:
		tbz x2, 3, .s4
		ldr x5, [x1], 8
		str x5, [x4], 8
	.s4:
		tbz x2, 2, .s2
		ldr w5, [x1], 4
		str w5, [x4], 4
	.s2:
		tbz x2, 1, .s1
		ldrh w5, [x1], 2
		strh w5, [x4], 2
	.s1:
		tbz x2, 0, .done
		ldrb w5, [x1]
		strb w5, [x4]
	.done:
		mov x0, x3
		ret

		// set — 64B-unrolled NEON fill of [dst, dst+len) with low 8 bits of byte_val
		//   Requires   : AArch64 ASIMD (NEON)
		//   Convention : Single value (x0)
		//   Inputs     : x0=dst, x1=byte_val, x2=len
		//   Outputs    : x0=dst
		//   Clobbers   : x1..x5, v0, flags
		//   Stack      : 0 bytes (leaf)
		//   Memory     : writes [dst, dst+len)
		//   Preconds   : valid dst when len > 0
		//   Calls      : none (leaf)
	set:
		mov x3, x0
		mov x4, x0
		dup v0.16b, w1
		cmp x2, 16
		b.lo .small
	.q64:
		cmp x2, 64
		b.lo .q16
		stp q0, q0, [x4], 32
		stp q0, q0, [x4], 32
		sub x2, x2, 64
		b .q64
	.q16:
		cmp x2, 16
		b.lo .qtail
		str q0, [x4], 16
		sub x2, x2, 16
		b .q16
	.qtail:
		cbz x2, .done
		add x4, x4, x2
		sub x4, x4, 16
		str q0, [x4]
		b .done
	.small:
		fmov x5, d0
		tbz x2, 3, .s4
		str x5, [x4], 8
	.s4:
		tbz x2, 2, .s2
		str w5, [x4], 4
	.s2:
		tbz x2, 1, .s1
		strh w5, [x4], 2
	.s1:
		tbz x2, 0, .done
		strb w5, [x4]
	.done:
		mov x0, x3
		ret

		// zero — 64B-unrolled NEON zero-fill of [dst, dst+len)
		//   Requires   : AArch64 ASIMD (NEON)
		//   Convention : Single value (x0)
		//   Inputs     : x0=dst, x1=len
		//   Outputs    : x0=dst
		//   Clobbers   : x1..x5, v0, flags
		//   Stack      : 0 bytes (leaf)
		//   Memory     : writes [dst, dst+len)
		//   Preconds   : valid dst when len > 0
		//   Calls      : none (leaf)
	zero:
		mov x3, x0
		mov x4, x0
		movi v0.16b, 0
		cmp x1, 16
		b.lo .small
	.q64:
		cmp x1, 64
		b.lo .q16
		stp q0, q0, [x4], 32
		stp q0, q0, [x4], 32
		sub x1, x1, 64
		b .q64
	.q16:
		cmp x1, 16
		b.lo .qtail
		str q0, [x4], 16
		sub x1, x1, 16
		b .q16
	.qtail:
		cbz x1, .done
		add x4, x4, x1
		sub x4, x4, 16
		str q0, [x4]
		b .done
	.small:
		tbz x1, 3, .s4
		str xzr, [x4], 8
	.s4:
		tbz x1, 2, .s2
		str wzr, [x4], 4
	.s2:
		tbz x1, 1, .s1
		strh wzr, [x4], 2
	.s1:
		tbz x1, 0, .done
		strb wzr, [x4]
	.done:
		mov x0, x3
		ret

		// eq — NEON byte-equality check of [a, a+len) and [b, b+len)
		//   Requires   : AArch64 ASIMD (NEON)
		//   Convention : Single value (x0)
		//   Inputs     : x0=a, x1=b, x2=len
		//   Outputs    : x0=1 if equal, 0 otherwise
		//   Clobbers   : x1..x4, v0..v5, flags
		//   Stack      : 0 bytes (leaf)
		//   Memory     : reads [a, a+len), [b, b+len)
		//   Preconds   : valid pointers when len > 0
		//   Calls      : none (leaf)
	eq:
		cmp x2, 16
		b.lo .small
	.q64:
		cmp x2, 64
		b.lo .q16
		ldp q0, q1, [x0], 32
		ldp q2, q3, [x1], 32
		eor v0.16b, v0.16b, v2.16b
		eor v1.16b, v1.16b, v3.16b
		orr v0.16b, v0.16b, v1.16b
		ldp q2, q3, [x0], 32
		ldp q4, q5, [x1], 32
		eor v2.16b, v2.16b, v4.16b
		eor v3.16b, v3.16b, v5.16b
		orr v2.16b, v2.16b, v3.16b
		orr v0.16b, v0.16b, v2.16b
		umaxv b0, v0.16b
		umov w3, v0.b[0]
		cbnz w3, .no
		sub x2, x2, 64
		b .q64
	.q16:
		cmp x2, 16
		b.lo .qtail
		ldr q0, [x0], 16
		ldr q1, [x1], 16
		eor v0.16b, v0.16b, v1.16b
		umaxv b0, v0.16b
		umov w3, v0.b[0]
		cbnz w3, .no
		sub x2, x2, 16
		b .q16
	.qtail:
		cbz x2, .yes
		add x0, x0, x2
		sub x0, x0, 16
		add x1, x1, x2
		sub x1, x1, 16
		ldr q0, [x0]
		ldr q1, [x1]
		eor v0.16b, v0.16b, v1.16b
		umaxv b0, v0.16b
		umov w3, v0.b[0]
		cbnz w3, .no
		b .yes
	.small:
		cmp x2, 8
		b.lo .b1
		ldr x3, [x0], 8
		ldr x4, [x1], 8
		cmp x3, x4
		b.ne .no
		sub x2, x2, 8
	.b1:
		cbz x2, .yes
		ldrb w3, [x0], 1
		ldrb w4, [x1], 1
		cmp w3, w4
		b.ne .no
		sub x2, x2, 1
		b .b1
	.yes:
		mov x0, 1
		ret
	.no:
		mov x0, 0
		ret

		// cmp — 16B NEON lexicographical unsigned byte compare of [a, a+len) vs [b, b+len)
		//   Requires   : AArch64 ASIMD (NEON)
		//   Convention : Single value (x0 = u8(a[i]) - u8(b[i]) as i64, or 0 if equal)
		//   Inputs     : x0=a, x1=b, x2=len
		//   Outputs    : x0=signed difference
		//   Clobbers   : x1..x5, v0..v2, flags
		//   Stack      : 0 bytes (leaf)
		//   Memory     : reads [a, a+len), [b, b+len)
		//   Preconds   : valid pointers when len > 0
		//   Calls      : none (leaf)
	cmp:
		cmp x2, 16
		b.lo .small
	.q16:
		cmp x2, 16
		b.lo .qtail
		ldr q0, [x0], 16
		ldr q1, [x1], 16
		eor v0.16b, v0.16b, v1.16b
		umaxv b2, v0.16b
		umov w3, v2.b[0]
		cbnz w3, .diff16_back
		sub x2, x2, 16
		b .q16
	.qtail:
		cbz x2, .eq
		add x0, x0, x2
		sub x0, x0, 16
		add x1, x1, x2
		sub x1, x1, 16
		ldr q0, [x0]
		ldr q1, [x1]
		eor v0.16b, v0.16b, v1.16b
		umaxv b2, v0.16b
		umov w3, v2.b[0]
		cbnz w3, .diff16
		b .eq
	.diff16_back:
		sub x0, x0, 16
		sub x1, x1, 16
	.diff16:
		umov x3, v0.d[0]
		cbz x3, .diff_hi
		rbit x3, x3
		clz x3, x3
		lsr x3, x3, 3
		ldrb w4, [x0, x3]
		ldrb w5, [x1, x3]
		sub x0, x4, x5
		ret
	.diff_hi:
		umov x3, v0.d[1]
		rbit x3, x3
		clz x3, x3
		lsr x3, x3, 3
		add x3, x3, 8
		ldrb w4, [x0, x3]
		ldrb w5, [x1, x3]
		sub x0, x4, x5
		ret
	.small:
		cmp x2, 8
		b.lo .b1
		ldr x3, [x0]
		ldr x4, [x1]
		eor x5, x3, x4
		cbnz x5, .diff8
		add x0, x0, 8
		add x1, x1, 8
		sub x2, x2, 8
	.b1:
		cbz x2, .eq
		ldrb w4, [x0], 1
		ldrb w5, [x1], 1
		cmp w4, w5
		b.ne .ret_b
		sub x2, x2, 1
		b .b1
	.diff8:
		rbit x5, x5
		clz x5, x5
		lsr x5, x5, 3
		ldrb w4, [x0, x5]
		ldrb w5, [x1, x5]
	.ret_b:
		sub x0, x4, x5
		ret
	.eq:
		mov x0, 0
		ret

		// find_byte — 64B-unrolled NEON search for first occurrence of byte_val in [ptr, ptr+len)
		//   Requires   : AArch64 ASIMD (NEON)
		//   Convention : Value and success boolean (x0=index, x1=ok; 1=found, 0=not found with x0=0)
		//   Inputs     : x0=ptr, x1=len, x2=byte_val (low 8 bits)
		//   Outputs    : x0=index (0 on failure), x1=ok (1 or 0)
		//   Clobbers   : x2..x6, v0..v6, flags
		//   Stack      : 0 bytes (leaf)
		//   Memory     : reads [ptr, ptr+len)
		//   Preconds   : valid ptr when len > 0
		//   Calls      : none (leaf)
	find_byte:
		dup v0.16b, w2
		mov x3, x0
		mov x4, x1
	.q64:
		cmp x4, 64
		b.lo .q16
		ldp q1, q2, [x3]
		ldp q3, q4, [x3, 32]
		cmeq v1.16b, v1.16b, v0.16b
		cmeq v2.16b, v2.16b, v0.16b
		cmeq v3.16b, v3.16b, v0.16b
		cmeq v4.16b, v4.16b, v0.16b
		orr v5.16b, v1.16b, v2.16b
		orr v6.16b, v3.16b, v4.16b
		orr v5.16b, v5.16b, v6.16b
		umaxv b5, v5.16b
		umov w6, v5.b[0]
		cbnz w6, .q16
		add x3, x3, 64
		sub x4, x4, 64
		b .q64
	.q16:
		cmp x4, 16
		b.lo .tail
		ldr q1, [x3]
		cmeq v2.16b, v1.16b, v0.16b
		umaxv b3, v2.16b
		umov w5, v3.b[0]
		cbnz w5, .found_vec
		add x3, x3, 16
		sub x4, x4, 16
		b .q16
	.found_vec:
		sub x3, x3, x0
		umov x5, v2.d[0]
		cbnz x5, .found_lane
		add x3, x3, 8
		umov x5, v2.d[1]
	.found_lane:
		rbit x5, x5
		clz x5, x5
		lsr x5, x5, 3
		add x0, x3, x5
		mov x1, 1
		ret
	.tail:
		and w2, w2, 0xff
	.b1:
		cbz x4, .not_found
		ldrb w5, [x3]
		cmp w5, w2
		b.eq .found_scalar
		add x3, x3, 1
		sub x4, x4, 1
		b .b1
	.found_scalar:
		sub x0, x3, x0
		mov x1, 1
		ret
	.not_found:
		mov x0, 0
		mov x1, 0
		ret

		// count_byte — NEON byte-frequency count of byte_val in [ptr, ptr+len)
		//   Requires   : AArch64 ASIMD (NEON)
		//   Convention : Single value (x0)
		//   Inputs     : x0=ptr, x1=len, x2=byte_val (low 8 bits)
		//   Outputs    : x0=occurrence count
		//   Clobbers   : x1..x6, v0..v4, flags
		//   Stack      : 0 bytes (leaf)
		//   Memory     : reads [ptr, ptr+len)
		//   Preconds   : valid ptr when len > 0
		//   Calls      : none (leaf)
	count_byte:
		dup v0.16b, w2
		mov x3, 0
	.chunk:
		// Flush at most 15 vectors (240 bytes): 15 * 16 = 240 <= 255 (overflow-free u8 addv)
		cmp x1, 16
		b.lo .tail
		movi v3.16b, 0
		mov x5, 15
	.q16:
		ldr q1, [x0], 16
		cmeq v2.16b, v1.16b, v0.16b
		sub v3.16b, v3.16b, v2.16b
		sub x1, x1, 16
		sub x5, x5, 1
		cbz x5, .flush
		cmp x1, 16
		b.hs .q16
	.flush:
		addv b4, v3.16b
		umov w6, v4.b[0]
		add x3, x3, x6
		b .chunk
	.tail:
		and w2, w2, 0xff
	.b1:
		cbz x1, .done
		ldrb w5, [x0], 1
		cmp w5, w2
		cset x6, eq
		add x3, x3, x6
		sub x1, x1, 1
		b .b1
	.done:
		mov x0, x3
		ret

		// xor_buf — NEON streaming XOR: dst[i] ^= src[i] for i in [0, len)
		//   Requires   : AArch64 ASIMD (NEON)
		//   Convention : Single value (x0)
		//   Inputs     : x0=dst, x1=src, x2=len
		//   Outputs    : x0=dst
		//   Clobbers   : x1..x6, v0..v3, flags
		//   Stack      : 0 bytes (leaf)
		//   Memory     : reads [src, src+len), reads & writes [dst, dst+len)
		//   Preconds   : valid pointers when len > 0; non-overlapping or identical dst==src
		//   Calls      : none (leaf)
	xor_buf:
		mov x3, x0
		mov x4, x0
	.q32:
		cmp x2, 32
		b.lo .q16
		ldp q0, q1, [x4]
		ldp q2, q3, [x1], 32
		eor v0.16b, v0.16b, v2.16b
		eor v1.16b, v1.16b, v3.16b
		stp q0, q1, [x4], 32
		sub x2, x2, 32
		b .q32
	.q16:
		cmp x2, 16
		b.lo .w8
		ldr q0, [x4]
		ldr q1, [x1], 16
		eor v0.16b, v0.16b, v1.16b
		str q0, [x4], 16
		sub x2, x2, 16
		b .q16
	.w8:
		cmp x2, 8
		b.lo .b1
		ldr x5, [x4]
		ldr x6, [x1], 8
		eor x5, x5, x6
		str x5, [x4], 8
		sub x2, x2, 8
	.b1:
		cbz x2, .done
		ldrb w5, [x4]
		ldrb w6, [x1], 1
		eor w5, w5, w6
		strb w5, [x4], 1
		sub x2, x2, 1
		b .b1
	.done:
		mov x0, x3
		ret

	end
elseif_arch x86_64
	region text, requires=sse2
	if_abi win64_x64
		copy:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _copy_sysv
			pop rsi
			pop rdi
			ret
		set:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _set_sysv
			pop rsi
			pop rdi
			ret
		zero:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			call _zero_sysv
			pop rsi
			pop rdi
			ret
		eq:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _eq_sysv
			pop rsi
			pop rdi
			ret
		cmp:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _cmp_sysv
			pop rsi
			pop rdi
			ret
		find_byte:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _find_byte_sysv
			pop rsi
			pop rdi
			ret
		count_byte:
			push rdi
			push rsi
			sub rsp, 24
			movdqu oword [rsp], xmm7
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _count_byte_sysv
			movdqu xmm7, oword [rsp]
			add rsp, 24
			pop rsi
			pop rdi
			ret
		xor_buf:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _xor_buf_sysv
			pop rsi
			pop rdi
			ret
	end
	// copy — 64B-unrolled SSE2 copy of non-overlapping [src, src+len) to [dst, dst+len)
	//   Requires   : x86-64 SSE2 (baseline)
	//   Convention : Single value (rax)
	//   Inputs     : rdi=dst, rsi=src, rdx=len
	//   Outputs    : rax=dst
	//   Clobbers   : rcx, rdx, rsi, rdi, xmm0..xmm3, flags
	//   Stack      : 0 bytes (leaf)
	//   Memory     : reads [src, src+len), writes [dst, dst+len)
	//   Preconds   : ranges must not overlap; valid pointers when len > 0
	//   Calls      : none (leaf)
	if_abi win64_x64
		_copy_sysv:
		else
		copy:
	end
		mov rax, rdi
		cmp rdx, 16
		jb .small
	.q64:
		cmp rdx, 64
		jb .q16
		movdqu xmm0, oword [rsi]
		movdqu xmm1, oword [rsi + 16]
		movdqu xmm2, oword [rsi + 32]
		movdqu xmm3, oword [rsi + 48]
		movdqu oword [rdi], xmm0
		movdqu oword [rdi + 16], xmm1
		movdqu oword [rdi + 32], xmm2
		movdqu oword [rdi + 48], xmm3
		add rsi, 64
		add rdi, 64
		sub rdx, 64
		jmp .q64
	.q16:
		cmp rdx, 16
		jb .qtail
		movdqu xmm0, oword [rsi]
		movdqu oword [rdi], xmm0
		add rsi, 16
		add rdi, 16
		sub rdx, 16
		jmp .q16
	.qtail:
		test rdx, rdx
		jz .done
		movdqu xmm0, oword [rsi + rdx - 16]
		movdqu oword [rdi + rdx - 16], xmm0
		ret
	.small:
		test dl, 8
		jz .s4
		mov rcx, qword [rsi]
		mov qword [rdi], rcx
		add rsi, 8
		add rdi, 8
	.s4:
		test dl, 4
		jz .s2
		mov ecx, dword [rsi]
		mov dword [rdi], ecx
		add rsi, 4
		add rdi, 4
	.s2:
		test dl, 2
		jz .s1
		movzx ecx, word [rsi]
		mov word [rdi], cx
		add rsi, 2
		add rdi, 2
	.s1:
		test dl, 1
		jz .done
		movzx ecx, byte [rsi]
		mov byte [rdi], cl
	.done:
		ret

		// set — 64B-unrolled SSE2 fill of [dst, dst+len) with low 8 bits of byte_val
		//   Requires   : x86-64 SSE2 (baseline)
		//   Convention : Single value (rax)
		//   Inputs     : rdi=dst, rsi=byte_val, rdx=len
		//   Outputs    : rax=dst
		//   Clobbers   : rcx, rdx, rdi, xmm0, flags
		//   Stack      : 0 bytes (leaf)
		//   Memory     : writes [dst, dst+len)
		//   Preconds   : valid dst when len > 0
		//   Calls      : none (leaf)
		if_abi win64_x64
		_set_sysv:
		else
		set:
		end
		mov rax, rdi
		movd xmm0, esi
		punpcklbw xmm0, xmm0
		punpcklwd xmm0, xmm0
		pshufd xmm0, xmm0, 0
		cmp rdx, 16
		jb .small
	.q64:
		cmp rdx, 64
		jb .q16
		movdqu oword [rdi], xmm0
		movdqu oword [rdi + 16], xmm0
		movdqu oword [rdi + 32], xmm0
		movdqu oword [rdi + 48], xmm0
		add rdi, 64
		sub rdx, 64
		jmp .q64
	.q16:
		cmp rdx, 16
		jb .qtail
		movdqu oword [rdi], xmm0
		add rdi, 16
		sub rdx, 16
		jmp .q16
	.qtail:
		test rdx, rdx
		jz .done
		movdqu oword [rdi + rdx - 16], xmm0
		ret
	.small:
		movq rcx, xmm0
		test dl, 8
		jz .s4
		mov qword [rdi], rcx
		add rdi, 8
	.s4:
		test dl, 4
		jz .s2
		mov dword [rdi], ecx
		add rdi, 4
	.s2:
		test dl, 2
		jz .s1
		mov word [rdi], cx
		add rdi, 2
	.s1:
		test dl, 1
		jz .done
		mov byte [rdi], cl
	.done:
		ret

		// zero — 64B-unrolled SSE2 zero-fill of [dst, dst+len)
		//   Requires   : x86-64 SSE2 (baseline)
		//   Convention : Single value (rax)
		//   Inputs     : rdi=dst, rsi=len
		//   Outputs    : rax=dst
		//   Clobbers   : rcx, rsi, rdi, xmm0, flags
		//   Stack      : 0 bytes (leaf)
		//   Memory     : writes [dst, dst+len)
		//   Preconds   : valid dst when len > 0
		//   Calls      : none (leaf)
		if_abi win64_x64
		_zero_sysv:
		else
		zero:
		end
		mov rax, rdi
		pxor xmm0, xmm0
		cmp rsi, 16
		jb .small
	.q64:
		cmp rsi, 64
		jb .q16
		movdqu oword [rdi], xmm0
		movdqu oword [rdi + 16], xmm0
		movdqu oword [rdi + 32], xmm0
		movdqu oword [rdi + 48], xmm0
		add rdi, 64
		sub rsi, 64
		jmp .q64
	.q16:
		cmp rsi, 16
		jb .qtail
		movdqu oword [rdi], xmm0
		add rdi, 16
		sub rsi, 16
		jmp .q16
	.qtail:
		test rsi, rsi
		jz .done
		movdqu oword [rdi + rsi - 16], xmm0
		ret
	.small:
		xor ecx, ecx
		test sil, 8
		jz .s4
		mov qword [rdi], rcx
		add rdi, 8
	.s4:
		test sil, 4
		jz .s2
		mov dword [rdi], ecx
		add rdi, 4
	.s2:
		test sil, 2
		jz .s1
		mov word [rdi], cx
		add rdi, 2
	.s1:
		test sil, 1
		jz .done
		mov byte [rdi], cl
	.done:
		ret

		// eq — SSE2 byte-equality check of [a, a+len) and [b, b+len)
		//   Requires   : x86-64 SSE2 (baseline)
		//   Convention : Single value (rax)
		//   Inputs     : rdi=a, rsi=b, rdx=len
		//   Outputs    : rax=1 if equal, 0 otherwise
		//   Clobbers   : rcx, rdx, rsi, rdi, xmm0..xmm5, flags
		//   Stack      : 0 bytes (leaf)
		//   Memory     : reads [a, a+len), [b, b+len)
		//   Preconds   : valid pointers when len > 0
		//   Calls      : none (leaf)
		if_abi win64_x64
		_eq_sysv:
		else
		eq:
		end
		cmp rdx, 16
		jb .small
	.q64:
		cmp rdx, 64
		jb .q16
		movdqu xmm0, oword [rdi]
		movdqu xmm1, oword [rsi]
		pcmpeqb xmm0, xmm1
		movdqu xmm2, oword [rdi + 16]
		movdqu xmm3, oword [rsi + 16]
		pcmpeqb xmm2, xmm3
		pand xmm0, xmm2
		movdqu xmm4, oword [rdi + 32]
		movdqu xmm5, oword [rsi + 32]
		pcmpeqb xmm4, xmm5
		pand xmm0, xmm4
		movdqu xmm2, oword [rdi + 48]
		movdqu xmm3, oword [rsi + 48]
		pcmpeqb xmm2, xmm3
		pand xmm0, xmm2
		pmovmskb eax, xmm0
		cmp eax, 0xffff
		jne .no
		add rdi, 64
		add rsi, 64
		sub rdx, 64
		jmp .q64
	.q16:
		cmp rdx, 16
		jb .qtail
		movdqu xmm0, oword [rdi]
		movdqu xmm1, oword [rsi]
		pcmpeqb xmm0, xmm1
		pmovmskb eax, xmm0
		cmp eax, 0xffff
		jne .no
		add rdi, 16
		add rsi, 16
		sub rdx, 16
		jmp .q16
	.qtail:
		test rdx, rdx
		jz .yes
		movdqu xmm0, oword [rdi + rdx - 16]
		movdqu xmm1, oword [rsi + rdx - 16]
		pcmpeqb xmm0, xmm1
		pmovmskb eax, xmm0
		cmp eax, 0xffff
		jne .no
		jmp .yes
	.small:
		cmp rdx, 8
		jb .b1
		mov rax, qword [rdi]
		mov rcx, qword [rsi]
		cmp rax, rcx
		jne .no
		add rdi, 8
		add rsi, 8
		sub rdx, 8
	.b1:
		test rdx, rdx
		jz .yes
		movzx eax, byte [rdi]
		movzx ecx, byte [rsi]
		cmp eax, ecx
		jne .no
		add rdi, 1
		add rsi, 1
		sub rdx, 1
		jmp .b1
	.yes:
		mov eax, 1
		ret
	.no:
		xor eax, eax
		ret

		// cmp — 16B SSE2 lexicographical unsigned byte compare of [a, a+len) vs [b, b+len)
		//   Requires   : x86-64 SSE2
		//   Convention : Single value (rax = u8(a[i]) - u8(b[i]) as i64, or 0 if equal)
		//   Inputs     : rdi=a, rsi=b, rdx=len
		//   Outputs    : rax=signed difference
		//   Clobbers   : rcx, rdx, rsi, rdi, xmm0..xmm1, flags
		//   Stack      : 0 bytes (leaf)
		//   Memory     : reads [a, a+len), [b, b+len)
		//   Preconds   : valid pointers when len > 0
		//   Calls      : none (leaf)
		if_abi win64_x64
		_cmp_sysv:
		else
		cmp:
		end
		cmp rdx, 16
		jb .small
	.q16:
		cmp rdx, 16
		jb .qtail
		movdqu xmm0, oword [rdi]
		movdqu xmm1, oword [rsi]
		pcmpeqb xmm0, xmm1
		pmovmskb eax, xmm0
		xor eax, 0xffff
		jnz .diff16
		add rdi, 16
		add rsi, 16
		sub rdx, 16
		jmp .q16
	.qtail:
		test rdx, rdx
		jz .eq
		add rdi, rdx
		sub rdi, 16
		add rsi, rdx
		sub rsi, 16
		movdqu xmm0, oword [rdi]
		movdqu xmm1, oword [rsi]
		pcmpeqb xmm0, xmm1
		pmovmskb eax, xmm0
		xor eax, 0xffff
		jnz .diff16
		jmp .eq
	.diff16:
		bsf eax, eax
		movzx ecx, byte [rsi + rax]
		movzx eax, byte [rdi + rax]
		sub rax, rcx
		ret
	.small:
		cmp rdx, 8
		jb .b1
		mov rax, qword [rdi]
		mov rcx, qword [rsi]
		xor rax, rcx
		jnz .diff8
		add rdi, 8
		add rsi, 8
		sub rdx, 8
	.b1:
		test rdx, rdx
		jz .eq
		movzx eax, byte [rdi]
		movzx ecx, byte [rsi]
		cmp eax, ecx
		jne .ret_b
		add rdi, 1
		add rsi, 1
		sub rdx, 1
		jmp .b1
	.diff8:
		bsf rax, rax
		shr rax, 3
		movzx ecx, byte [rsi + rax]
		movzx eax, byte [rdi + rax]
	.ret_b:
		sub rax, rcx
		ret
	.eq:
		xor eax, eax
		ret

		// find_byte — SSE2 search for first occurrence of byte_val in [ptr, ptr+len)
		//   Requires   : x86-64 SSE2 (baseline)
		//   Convention : Value and success boolean (rax=index, rdx=ok; 1=found, 0=not found with rax=0)
		//   Inputs     : rdi=ptr, rsi=len, rdx=byte_val (low 8 bits)
		//   Outputs    : rax=index (0 on failure), rdx=ok (1 or 0)
		//   Clobbers   : rcx, r8, r9, xmm0..xmm1, flags
		//   Stack      : 0 bytes (leaf)
		//   Memory     : reads [ptr, ptr+len)
		//   Preconds   : valid ptr when len > 0
		//   Calls      : none (leaf)
		if_abi win64_x64
		_find_byte_sysv:
		else
		find_byte:
		end
		movzx r9d, dl
		movd xmm0, r9d
		punpcklbw xmm0, xmm0
		punpcklwd xmm0, xmm0
		pshufd xmm0, xmm0, 0
		xor r8d, r8d
		mov rcx, rsi
	.q16:
		cmp rcx, 16
		jb .b1
		movdqu xmm1, oword [rdi + r8]
		pcmpeqb xmm1, xmm0
		pmovmskb eax, xmm1
		test eax, eax
		jnz .found_vec
		add r8, 16
		sub rcx, 16
		jmp .q16
	.found_vec:
		bsf eax, eax
		add rax, r8
		mov edx, 1
		ret
	.b1:
		test rcx, rcx
		jz .not_found
		movzx eax, byte [rdi + r8]
		cmp eax, r9d
		je .found_scalar
		add r8, 1
		sub rcx, 1
		jmp .b1
	.found_scalar:
		mov rax, r8
		mov edx, 1
		ret
	.not_found:
		xor eax, eax
		xor edx, edx
		ret

		// count_byte — SSE2 byte-frequency count of byte_val in [ptr, ptr+len) (no POPCNT required)
		//   Requires   : x86-64 SSE2 (baseline)
		//   Convention : Single value (rax)
		//   Inputs     : rdi=ptr, rsi=len, rdx=byte_val (low 8 bits)
		//   Outputs    : rax=occurrence count
		//   Clobbers   : rcx, rdx, rsi, rdi, r8, r9, xmm0..xmm2, xmm7, flags
		//   Stack      : 0 bytes (leaf)
		//   Memory     : reads [ptr, ptr+len)
		//   Preconds   : valid ptr when len > 0
		//   Calls      : none (leaf)
		if_abi win64_x64
		_count_byte_sysv:
		else
		count_byte:
		end
		movzx r9d, dl
		movd xmm0, r9d
		punpcklbw xmm0, xmm0
		punpcklwd xmm0, xmm0
		pshufd xmm0, xmm0, 0
		pxor xmm7, xmm7
		xor eax, eax
	.chunk:
		cmp rsi, 16
		jb .b1
		pxor xmm2, xmm2
		mov r8d, 255
	.q16:
		movdqu xmm1, oword [rdi]
		pcmpeqb xmm1, xmm0
		psubb xmm2, xmm1
		add rdi, 16
		sub rsi, 16
		sub r8d, 1
		jz .flush
		cmp rsi, 16
		jae .q16
	.flush:
		psadbw xmm2, xmm7
		movq rcx, xmm2
		add rax, rcx
		punpckhqdq xmm2, xmm2
		movq rcx, xmm2
		add rax, rcx
		jmp .chunk
	.b1:
		test rsi, rsi
		jz .done
		movzx ecx, byte [rdi]
		xor edx, edx
		cmp ecx, r9d
		sete dl
		add rax, rdx
		add rdi, 1
		sub rsi, 1
		jmp .b1
	.done:
		ret

		// xor_buf — SSE2 streaming XOR: dst[i] ^= src[i] for i in [0, len)
		//   Requires   : x86-64 SSE2 (baseline)
		//   Convention : Single value (rax)
		//   Inputs     : rdi=dst, rsi=src, rdx=len
		//   Outputs    : rax=dst
		//   Clobbers   : rcx, rdx, rsi, rdi, r8, xmm0..xmm3, flags
		//   Stack      : 0 bytes (leaf)
		//   Memory     : reads [src, src+len), reads & writes [dst, dst+len)
		//   Preconds   : valid pointers when len > 0; non-overlapping or identical dst==src
		//   Calls      : none (leaf)
		if_abi win64_x64
		_xor_buf_sysv:
		else
		xor_buf:
		end
		mov rax, rdi
	.q32:
		cmp rdx, 32
		jb .q16
		movdqu xmm0, oword [rdi]
		movdqu xmm1, oword [rdi + 16]
		movdqu xmm2, oword [rsi]
		movdqu xmm3, oword [rsi + 16]
		pxor xmm0, xmm2
		pxor xmm1, xmm3
		movdqu oword [rdi], xmm0
		movdqu oword [rdi + 16], xmm1
		add rdi, 32
		add rsi, 32
		sub rdx, 32
		jmp .q32
	.q16:
		cmp rdx, 16
		jb .w8
		movdqu xmm0, oword [rdi]
		movdqu xmm1, oword [rsi]
		pxor xmm0, xmm1
		movdqu oword [rdi], xmm0
		add rdi, 16
		add rsi, 16
		sub rdx, 16
		jmp .q16
	.w8:
		cmp rdx, 8
		jb .b1
		mov rcx, qword [rdi]
		mov r8, qword [rsi]
		xor rcx, r8
		mov qword [rdi], rcx
		add rdi, 8
		add rsi, 8
		sub rdx, 8
	.b1:
		test rdx, rdx
		jz .done
		movzx ecx, byte [rdi]
		movzx r8d, byte [rsi]
		xor ecx, r8d
		mov byte [rdi], cl
		add rdi, 1
		add rsi, 1
		sub rdx, 1
		jmp .b1
	.done:
		ret
	end
else
	assert 0
end

if_arch x86_64
	region text_avx2, exec, requires=avx2
	if_abi win64_x64
		copy_avx2:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _copy_avx2_sysv
			pop rsi
			pop rdi
			ret
		set_avx2:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _set_avx2_sysv
			pop rsi
			pop rdi
			ret
		zero_avx2:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			call _zero_avx2_sysv
			pop rsi
			pop rdi
			ret
		eq_avx2:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _eq_avx2_sysv
			pop rsi
			pop rdi
			ret
		cmp_avx2:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _cmp_avx2_sysv
			pop rsi
			pop rdi
			ret
		find_byte_avx2:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _find_byte_avx2_sysv
			pop rsi
			pop rdi
			ret
		count_byte_avx2:
			push rdi
			push rsi
			sub rsp, 24
			movdqu oword [rsp], xmm7
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _count_byte_avx2_sysv
			movdqu xmm7, oword [rsp]
			add rsp, 24
			pop rsi
			pop rdi
			ret
		xor_buf_avx2:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _xor_buf_avx2_sysv
			pop rsi
			pop rdi
			ret
	end
	// copy_avx2 — 128B-unrolled AVX2 copy of non-overlapping [src, src+len) to [dst, dst+len)
	//   Requires   : x86-64 AVX2 (explicitly gate via std/arch/cpu.asm)
	//   Convention : Single value (rax)
	//   Inputs     : rdi=dst, rsi=src, rdx=len
	//   Outputs    : rax=dst
	//   Clobbers   : rcx, rdx, rsi, rdi, ymm0..ymm3, flags
	//   Stack      : 0 bytes (leaf)
	//   Memory     : reads [src, src+len), writes [dst, dst+len)
	//   Preconds   : ranges must not overlap; valid pointers when len > 0
	//   Calls      : none (leaf)
	if_abi win64_x64
		_copy_avx2_sysv:
		else
		copy_avx2:
	end
		mov rax, rdi
		cmp rdx, 32
		jb .small
		cmp rdx, 64
		ja .q128
		vmovdqu ymm0, ymmword [rsi]
		vmovdqu ymm1, ymmword [rsi + rdx - 32]
		vmovdqu ymmword [rdi], ymm0
		vmovdqu ymmword [rdi + rdx - 32], ymm1
		vzeroupper
		ret
	.q128:
		cmp rdx, 128
		jb .q32
		vmovdqu ymm0, ymmword [rsi]
		vmovdqu ymm1, ymmword [rsi + 32]
		vmovdqu ymm2, ymmword [rsi + 64]
		vmovdqu ymm3, ymmword [rsi + 96]
		vmovdqu ymmword [rdi], ymm0
		vmovdqu ymmword [rdi + 32], ymm1
		vmovdqu ymmword [rdi + 64], ymm2
		vmovdqu ymmword [rdi + 96], ymm3
		add rsi, 128
		add rdi, 128
		sub rdx, 128
		jmp .q128
	.q32:
		cmp rdx, 32
		jb .qtail
		vmovdqu ymm0, ymmword [rsi]
		vmovdqu ymmword [rdi], ymm0
		add rsi, 32
		add rdi, 32
		sub rdx, 32
		jmp .q32
	.qtail:
		test rdx, rdx
		jz .done_v
		vmovdqu ymm0, ymmword [rsi + rdx - 32]
		vmovdqu ymmword [rdi + rdx - 32], ymm0
	.done_v:
		vzeroupper
		ret
	.small:
		test dl, 16
		jz .s8
		vmovdqu xmm0, oword [rsi]
		vmovdqu oword [rdi], xmm0
		add rsi, 16
		add rdi, 16
	.s8:
		test dl, 8
		jz .s4
		mov rcx, qword [rsi]
		mov qword [rdi], rcx
		add rsi, 8
		add rdi, 8
	.s4:
		test dl, 4
		jz .s2
		mov ecx, dword [rsi]
		mov dword [rdi], ecx
		add rsi, 4
		add rdi, 4
	.s2:
		test dl, 2
		jz .s1
		movzx ecx, word [rsi]
		mov word [rdi], cx
		add rsi, 2
		add rdi, 2
	.s1:
		test dl, 1
		jz .done
		movzx ecx, byte [rsi]
		mov byte [rdi], cl
	.done:
		ret

		// set_avx2 — 128B-unrolled AVX2 fill of [dst, dst+len) with low 8 bits of byte_val
		//   Requires   : x86-64 AVX2
		//   Convention : Single value (rax)
		//   Inputs     : rdi=dst, rsi=byte_val, rdx=len
		//   Outputs    : rax=dst
		//   Clobbers   : rcx, rdx, rdi, ymm0, flags
		//   Stack      : 0 bytes (leaf)
		//   Memory     : writes [dst, dst+len)
		//   Preconds   : valid dst when len > 0
		//   Calls      : none (leaf)
		if_abi win64_x64
		_set_avx2_sysv:
		else
		set_avx2:
		end
		mov rax, rdi
		vmovd xmm0, esi
		vpbroadcastb ymm0, xmm0
		cmp rdx, 32
		jb .small
	.q128:
		cmp rdx, 128
		jb .q32
		vmovdqu ymmword [rdi], ymm0
		vmovdqu ymmword [rdi + 32], ymm0
		vmovdqu ymmword [rdi + 64], ymm0
		vmovdqu ymmword [rdi + 96], ymm0
		add rdi, 128
		sub rdx, 128
		jmp .q128
	.q32:
		cmp rdx, 32
		jb .qtail
		vmovdqu ymmword [rdi], ymm0
		add rdi, 32
		sub rdx, 32
		jmp .q32
	.qtail:
		test rdx, rdx
		jz .done_v
		vmovdqu ymmword [rdi + rdx - 32], ymm0
	.done_v:
		vzeroupper
		ret
	.small:
		test dl, 16
		jz .s8
		vmovdqu oword [rdi], xmm0
		add rdi, 16
	.s8:
		vmovq rcx, xmm0
		test dl, 8
		jz .s4
		mov qword [rdi], rcx
		add rdi, 8
	.s4:
		test dl, 4
		jz .s2
		mov dword [rdi], ecx
		add rdi, 4
	.s2:
		test dl, 2
		jz .s1
		mov word [rdi], cx
		add rdi, 2
	.s1:
		test dl, 1
		jz .done_v
		mov byte [rdi], cl
		vzeroupper
		ret

		// zero_avx2 — 128B-unrolled AVX2 zero-fill of [dst, dst+len)
		//   Requires   : x86-64 AVX2
		//   Convention : Single value (rax)
		//   Inputs     : rdi=dst, rsi=len
		//   Outputs    : rax=dst
		//   Clobbers   : rcx, rsi, rdi, ymm0, flags
		//   Stack      : 0 bytes (leaf)
		//   Memory     : writes [dst, dst+len)
		//   Preconds   : valid dst when len > 0
		//   Calls      : none (leaf)
		if_abi win64_x64
		_zero_avx2_sysv:
		else
		zero_avx2:
		end
		mov rax, rdi
		vpxor ymm0, ymm0, ymm0
		cmp rsi, 32
		jb .small
	.q128:
		cmp rsi, 128
		jb .q32
		vmovdqu ymmword [rdi], ymm0
		vmovdqu ymmword [rdi + 32], ymm0
		vmovdqu ymmword [rdi + 64], ymm0
		vmovdqu ymmword [rdi + 96], ymm0
		add rdi, 128
		sub rsi, 128
		jmp .q128
	.q32:
		cmp rsi, 32
		jb .qtail
		vmovdqu ymmword [rdi], ymm0
		add rdi, 32
		sub rsi, 32
		jmp .q32
	.qtail:
		test rsi, rsi
		jz .done_v
		vmovdqu ymmword [rdi + rsi - 32], ymm0
	.done_v:
		vzeroupper
		ret
	.small:
		test sil, 16
		jz .s8
		vmovdqu oword [rdi], xmm0
		add rdi, 16
	.s8:
		xor ecx, ecx
		test sil, 8
		jz .s4
		mov qword [rdi], rcx
		add rdi, 8
	.s4:
		test sil, 4
		jz .s2
		mov dword [rdi], ecx
		add rdi, 4
	.s2:
		test sil, 2
		jz .s1
		mov word [rdi], cx
		add rdi, 2
	.s1:
		test sil, 1
		jz .done_v
		mov byte [rdi], cl
		vzeroupper
		ret

		// eq_avx2 — AVX2 32B byte-equality check of [a, a+len) and [b, b+len)
		//   Requires   : x86-64 AVX2
		//   Convention : Single value (rax)
		//   Inputs     : rdi=a, rsi=b, rdx=len
		//   Outputs    : rax=1 if equal, 0 otherwise
		//   Clobbers   : rcx, rdx, rsi, rdi, ymm0..ymm1, flags
		//   Stack      : 0 bytes (leaf)
		//   Memory     : reads [a, a+len), [b, b+len)
		//   Preconds   : valid pointers when len > 0
		//   Calls      : none (leaf)
		if_abi win64_x64
		_eq_avx2_sysv:
		else
		eq_avx2:
		end
		cmp rdx, 32
		jb .small
	.q32:
		cmp rdx, 32
		jb .qtail
		vmovdqu ymm0, ymmword [rdi]
		vpcmpeqb ymm0, ymm0, ymmword [rsi]
		vpmovmskb eax, ymm0
		cmp eax, -1
		jne .no_v
		add rdi, 32
		add rsi, 32
		sub rdx, 32
		jmp .q32
	.qtail:
		test rdx, rdx
		jz .yes_v
		vmovdqu ymm0, ymmword [rdi + rdx - 32]
		vpcmpeqb ymm0, ymm0, ymmword [rsi + rdx - 32]
		vpmovmskb eax, ymm0
		cmp eax, -1
		jne .no_v
	.yes_v:
		mov eax, 1
		vzeroupper
		ret
	.no_v:
		xor eax, eax
		vzeroupper
		ret
	.small:
		cmp rdx, 8
		jb .b1
		mov rax, qword [rdi]
		mov rcx, qword [rsi]
		cmp rax, rcx
		jne .no
		add rdi, 8
		add rsi, 8
		sub rdx, 8
		jmp .small
	.b1:
		test rdx, rdx
		jz .yes
		movzx eax, byte [rdi]
		movzx ecx, byte [rsi]
		cmp eax, ecx
		jne .no
		add rdi, 1
		add rsi, 1
		sub rdx, 1
		jmp .b1
	.yes:
		mov eax, 1
		ret
	.no:
		xor eax, eax
		ret

		// cmp_avx2 — AVX2 32B lexicographical unsigned byte compare of [a, a+len) vs [b, b+len)
		//   Requires   : x86-64 AVX2
		//   Convention : Single value (rax = u8(a[i]) - u8(b[i]) as i64, or 0 if equal)
		//   Inputs     : rdi=a, rsi=b, rdx=len
		//   Outputs    : rax=signed difference
		//   Clobbers   : rcx, rdx, rsi, rdi, ymm0..ymm1, flags
		//   Stack      : 0 bytes (leaf)
		//   Memory     : reads [a, a+len), [b, b+len)
		//   Preconds   : valid pointers when len > 0
		//   Calls      : none (leaf)
		if_abi win64_x64
		_cmp_avx2_sysv:
		else
		cmp_avx2:
		end
		cmp rdx, 32
		jb .small
	.q32:
		cmp rdx, 32
		jb .qtail
		vmovdqu ymm0, ymmword [rdi]
		vpcmpeqb ymm0, ymm0, ymmword [rsi]
		vpmovmskb eax, ymm0
		not eax
		test eax, eax
		jnz .diff32_v
		add rdi, 32
		add rsi, 32
		sub rdx, 32
		jmp .q32
	.qtail:
		test rdx, rdx
		jz .eq_v
		add rdi, rdx
		sub rdi, 32
		add rsi, rdx
		sub rsi, 32
		vmovdqu ymm0, ymmword [rdi]
		vpcmpeqb ymm0, ymm0, ymmword [rsi]
		vpmovmskb eax, ymm0
		not eax
		test eax, eax
		jnz .diff32_v
	.eq_v:
		xor eax, eax
		vzeroupper
		ret
	.diff32_v:
		bsf eax, eax
		movzx ecx, byte [rsi + rax]
		movzx eax, byte [rdi + rax]
		sub rax, rcx
		vzeroupper
		ret
	.small:
		cmp rdx, 8
		jb .b1
		mov rax, qword [rdi]
		mov rcx, qword [rsi]
		xor rax, rcx
		jnz .diff8
		add rdi, 8
		add rsi, 8
		sub rdx, 8
		jmp .small
	.b1:
		test rdx, rdx
		jz .eq
		movzx eax, byte [rdi]
		movzx ecx, byte [rsi]
		cmp eax, ecx
		jne .ret_b
		add rdi, 1
		add rsi, 1
		sub rdx, 1
		jmp .b1
	.diff8:
		bsf rax, rax
		shr rax, 3
		movzx ecx, byte [rsi + rax]
		movzx eax, byte [rdi + rax]
	.ret_b:
		sub rax, rcx
		ret
	.eq:
		xor eax, eax
		ret

		// find_byte_avx2 — AVX2 32B search for first occurrence of byte_val in [ptr, ptr+len)
		//   Requires   : x86-64 AVX2
		//   Convention : Value and success boolean (rax=index, rdx=ok)
		//   Inputs     : rdi=ptr, rsi=len, rdx=byte_val (low 8 bits)
		//   Outputs    : rax=index (0 on failure), rdx=ok (1 or 0)
		//   Clobbers   : rcx, r8, r9, ymm0..ymm1, flags
		//   Stack      : 0 bytes (leaf)
		//   Memory     : reads [ptr, ptr+len)
		//   Preconds   : valid ptr when len > 0
		//   Calls      : none (leaf)
		if_abi win64_x64
		_find_byte_avx2_sysv:
		else
		find_byte_avx2:
		end
		movzx r9d, dl
		vmovd xmm0, r9d
		vpbroadcastb ymm0, xmm0
		xor r8d, r8d
		mov rcx, rsi
	.q32:
		cmp rcx, 32
		jb .b1
		vpcmpeqb ymm1, ymm0, ymmword [rdi + r8]
		vpmovmskb eax, ymm1
		test eax, eax
		jnz .found_vec
		add r8, 32
		sub rcx, 32
		jmp .q32
	.found_vec:
		bsf eax, eax
		add rax, r8
		mov edx, 1
		vzeroupper
		ret
	.b1:
		test rcx, rcx
		jz .not_found
		movzx eax, byte [rdi + r8]
		cmp eax, r9d
		je .found_scalar
		add r8, 1
		sub rcx, 1
		jmp .b1
	.found_scalar:
		mov rax, r8
		mov edx, 1
		vzeroupper
		ret
	.not_found:
		xor eax, eax
		xor edx, edx
		vzeroupper
		ret

		// count_byte_avx2 — AVX2 32B byte-frequency count of byte_val in [ptr, ptr+len)
		//   Requires   : x86-64 AVX2
		//   Convention : Single value (rax)
		//   Inputs     : rdi=ptr, rsi=len, rdx=byte_val (low 8 bits)
		//   Outputs    : rax=occurrence count
		//   Clobbers   : rcx, rdx, rsi, rdi, r8, r9, ymm0..ymm3, ymm7, flags
		//   Stack      : 0 bytes (leaf)
		//   Memory     : reads [ptr, ptr+len)
		//   Preconds   : valid ptr when len > 0
		//   Calls      : none (leaf)
		if_abi win64_x64
		_count_byte_avx2_sysv:
		else
		count_byte_avx2:
		end
		movzx r9d, dl
		vmovd xmm0, r9d
		vpbroadcastb ymm0, xmm0
		vpxor ymm7, ymm7, ymm7
		xor eax, eax
	.chunk:
		cmp rsi, 32
		jb .b1
		vpxor ymm2, ymm2, ymm2
		mov r8d, 255
	.q32:
		vpcmpeqb ymm1, ymm0, ymmword [rdi]
		vpsubb ymm2, ymm2, ymm1
		add rdi, 32
		sub rsi, 32
		sub r8d, 1
		jz .flush
		cmp rsi, 32
		jae .q32
	.flush:
		vpsadbw ymm2, ymm2, ymm7
		vextracti128 xmm3, ymm2, 1
		vpaddq xmm2, xmm2, xmm3
		vmovq rcx, xmm2
		add rax, rcx
		vpunpckhqdq xmm2, xmm2, xmm2
		vmovq rcx, xmm2
		add rax, rcx
		jmp .chunk
	.b1:
		test rsi, rsi
		jz .done
		movzx ecx, byte [rdi]
		xor edx, edx
		cmp ecx, r9d
		sete dl
		add rax, rdx
		add rdi, 1
		sub rsi, 1
		jmp .b1
	.done:
		vzeroupper
		ret

		// xor_buf_avx2 — AVX2 streaming XOR: dst[i] ^= src[i] for i in [0, len)
		//   Requires   : x86-64 AVX2
		//   Convention : Single value (rax)
		//   Inputs     : rdi=dst, rsi=src, rdx=len
		//   Outputs    : rax=dst
		//   Clobbers   : rcx, rdx, rsi, rdi, r8, ymm0..ymm3, flags
		//   Stack      : 0 bytes (leaf)
		//   Memory     : reads [src, src+len), reads & writes [dst, dst+len)
		//   Preconds   : valid pointers when len > 0; non-overlapping or identical dst==src
		//   Calls      : none (leaf)
		if_abi win64_x64
		_xor_buf_avx2_sysv:
		else
		xor_buf_avx2:
		end
		mov rax, rdi
	.q64:
		cmp rdx, 64
		jb .q32
		vmovdqu ymm0, ymmword [rdi]
		vmovdqu ymm1, ymmword [rdi + 32]
		vpxor ymm0, ymm0, ymmword [rsi]
		vpxor ymm1, ymm1, ymmword [rsi + 32]
		vmovdqu ymmword [rdi], ymm0
		vmovdqu ymmword [rdi + 32], ymm1
		add rdi, 64
		add rsi, 64
		sub rdx, 64
		jmp .q64
	.q32:
		cmp rdx, 32
		jb .w8
		vmovdqu ymm0, ymmword [rdi]
		vpxor ymm0, ymm0, ymmword [rsi]
		vmovdqu ymmword [rdi], ymm0
		add rdi, 32
		add rsi, 32
		sub rdx, 32
		jmp .q32
	.w8:
		cmp rdx, 8
		jb .b1
		mov rcx, qword [rdi]
		mov r8, qword [rsi]
		xor rcx, r8
		mov qword [rdi], rcx
		add rdi, 8
		add rsi, 8
		sub rdx, 8
		jmp .w8
	.b1:
		test rdx, rdx
		jz .done
		movzx ecx, byte [rdi]
		movzx r8d, byte [rsi]
		xor ecx, r8d
		mov byte [rdi], cl
		add rdi, 1
		add rsi, 1
		sub rdx, 1
		jmp .b1
	.done:
		vzeroupper
		ret
	end
end
