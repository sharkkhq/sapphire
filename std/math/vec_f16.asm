// std/math/vec_f16.asm — Layer 1: Freestanding SIMD IEEE-754 binary16 (f16) <-> binary32 (f32) conversion
// Specification: docs/simd-spec.md
// Dependencies: none (genuinely freestanding; requires FP/SIMD unit enabled; reentrant)
// Regions:
//   text — requires=asimd (AArch64: NEON fcvtl/fcvtl2/fcvtn/fcvtn2 + scalar fcvt)
//        | requires=sse2  (x86-64: baseline SSE2 4-wide + exact IEEE-754 RNE scalar tail)

module_version 1, 0, 0

if_arch x86
	bits 64
end

// hydro: function to_f32(dst: *f32, src: *const u16, count: usize)
// hydro: function from_f32(dst: *u16, src: *const f32, count: usize)

if_arch aarch64
	contract to_f32
		inputs    x0, x1, x2
		clobbers  x0..x2, v0..v2, flags
		stack_max 0
		stack_net 0
	end
	contract from_f32
		inputs    x0, x1, x2
		clobbers  x0..x2, v0..v2, flags
		stack_max 0
		stack_net 0
	end
elseif_arch x86_64
	if_abi win64_x64
		contract _to_f32_sysv
			inputs    rdi, rsi, rdx
			clobbers  rax, rcx, rdx, rdi, rsi, r8..r9, xmm0..xmm14, flags
			stack_max 0
			stack_net 0
		end
		contract _from_f32_sysv
			inputs    rdi, rsi, rdx
			clobbers  rax, rcx, rdx, rdi, rsi, r8..r11, xmm0..xmm9, flags
			stack_max 0
			stack_net 0
		end
		contract to_f32
			inputs    rcx, rdx, r8
			clobbers  rax, rcx, rdx, r8..r9, xmm0..xmm5, flags
			stack_max 176
			stack_net 0
		end
		contract from_f32
			inputs    rcx, rdx, r8
			clobbers  rax, rcx, rdx, r8..r11, xmm0..xmm5, flags
			stack_max 96
			stack_net 0
		end
	else
		contract to_f32
			inputs    rdi, rsi, rdx
			clobbers  rax, rcx, rdx, rdi, rsi, r8..r9, xmm0..xmm14, flags
			stack_max 0
			stack_net 0
		end
		contract from_f32
			inputs    rdi, rsi, rdx
			clobbers  rax, rcx, rdx, rdi, rsi, r8..r11, xmm0..xmm9, flags
			stack_max 0
			stack_net 0
		end
	end
end

if_arch aarch64
	region text, requires=asimd
	align 4
	// to_f32(dst: *f32, src: *const u16, count: usize)
	// Exact IEEE-754 binary16 -> binary32 conversion
	to_f32:
	.v8:
		cmp x2, 8
		b.lo .v4
		ldr q0, [x1], 16
		fcvtl v1.4s, v0.4h
		fcvtl2 v2.4s, v0.8h
		stp q1, q2, [x0], 32
		sub x2, x2, 8
		b .v8
	.v4:
		cmp x2, 4
		b.lo .s1
		ldr d0, [x1], 8
		fcvtl v1.4s, v0.4h
		str q1, [x0], 16
		sub x2, x2, 4
	.s1:
		cbz x2, .done
		ldr h0, [x1], 2
		fcvt s0, h0
		str s0, [x0], 4
		sub x2, x2, 1
		b .s1
	.done:
		ret

		// from_f32(dst: *u16, src: *const f32, count: usize)
		// Exact IEEE-754 binary32 -> binary16 conversion (round-to-nearest-even)
	from_f32:
	.v8:
		cmp x2, 8
		b.lo .v4
		ldp q0, q1, [x1], 32
		fcvtn v2.4h, v0.4s
		fcvtn2 v2.8h, v1.4s
		str q2, [x0], 16
		sub x2, x2, 8
		b .v8
	.v4:
		cmp x2, 4
		b.lo .s1
		ldr q0, [x1], 16
		fcvtn v0.4h, v0.4s
		str d0, [x0], 8
		sub x2, x2, 4
	.s1:
		cbz x2, .done
		ldr s0, [x1], 4
		fcvt h0, s0
		str h0, [x0], 2
		sub x2, x2, 1
		b .s1
	.done:
		ret
	end

elseif_arch x86_64
	region text, requires=sse2
	// to_f32(dst: *f32, src: *const u16, count: usize)
	// Exact IEEE-754 binary16 -> binary32 conversion (baseline SSE2)
	if_abi win64_x64
		to_f32:
			push rdi
			push rsi
			sub rsp, 152
			movdqu oword [rsp + 0], xmm6
			movdqu oword [rsp + 16], xmm7
			movdqu oword [rsp + 32], xmm8
			movdqu oword [rsp + 48], xmm9
			movdqu oword [rsp + 64], xmm10
			movdqu oword [rsp + 80], xmm11
			movdqu oword [rsp + 96], xmm12
			movdqu oword [rsp + 112], xmm13
			movdqu oword [rsp + 128], xmm14
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _to_f32_sysv
			movdqu xmm6, oword [rsp + 0]
			movdqu xmm7, oword [rsp + 16]
			movdqu xmm8, oword [rsp + 32]
			movdqu xmm9, oword [rsp + 48]
			movdqu xmm10, oword [rsp + 64]
			movdqu xmm11, oword [rsp + 80]
			movdqu xmm12, oword [rsp + 96]
			movdqu xmm13, oword [rsp + 112]
			movdqu xmm14, oword [rsp + 128]
			add rsp, 152
			pop rsi
			pop rdi
			ret
		_to_f32_sysv:
		else
		to_f32:
	end
		cmp rdx, 4
		jb .s1

	// Materialize 4-wide SSE2 constants in registers (zero rodata)
		mov eax, 0x00400000
		movd xmm6, eax
		pshufd xmm6, xmm6, 0         // qNaN quiet bit
		mov eax, 0x80000000
		movd xmm7, eax
		pshufd xmm7, xmm7, 0         // f32 sign mask
		pxor xmm8, xmm8              // zero (for punpcklwd)
		mov eax, 0x00007FFF
		movd xmm9, eax
		pshufd xmm9, xmm9, 0         // f16 abs mask
		mov eax, 0x38000000
		movd xmm10, eax
		pshufd xmm10, xmm10, 0       // 112 << 23 (normal exp bias)
		mov eax, 0x38800000
		movd xmm11, eax
		pshufd xmm11, xmm11, 0       // 2^-14 (subnormal magic float)
		mov eax, 0x00000400
		movd xmm12, eax
		pshufd xmm12, xmm12, 0       // exp == 0 threshold
		mov eax, 0x00007BFF
		movd xmm13, eax
		pshufd xmm13, xmm13, 0       // exp == 31 threshold
		mov eax, 0x00007C00
		movd xmm14, eax
		pshufd xmm14, xmm14, 0       // NaN threshold

	.v4:
		cmp rdx, 4
		jb .s1
		movq xmm0, qword [rsi]
		punpcklwd xmm0, xmm8         // 4 x u16 -> 4 x u32
		movdqa xmm1, xmm0
		pslld xmm1, 16
		pand xmm1, xmm7              // xmm1 = f32 sign bit
		pand xmm0, xmm9              // xmm0 = abs_h (0..0x7FFF)

		movdqa xmm2, xmm0
		pslld xmm2, 13               // xmm2 = (exp << 23) | (mant << 13)

		// Normal / Inf / NaN path
		movdqa xmm3, xmm2
		paddd xmm3, xmm10            // normal: ((exp + 112) << 23) | (mant << 13)
		movdqa xmm4, xmm0
		pcmpgtd xmm4, xmm13          // mask(exp == 31)
		pand xmm4, xmm10
		paddd xmm3, xmm4             // exp=31 -> f32 exp=255 (0x7F800000 | mant<<13)
		movdqa xmm5, xmm0
		pcmpgtd xmm5, xmm14          // mask(NaN)
		pand xmm5, xmm6
		por xmm3, xmm5               // quieten NaN (set bit 22), Inf untouched

		// Subnormal / Zero path: (mant<<13 | 0x38800000) - 0x38800000 = mant * 2^-24
		por xmm2, xmm11
		subps xmm2, xmm11

		// Select subnormal/zero where abs_h < 0x0400, else normal/Inf/NaN
		movdqa xmm4, xmm12
		pcmpgtd xmm4, xmm0           // mask(exp == 0)
		pand xmm2, xmm4
		pandn xmm4, xmm3
		por xmm2, xmm4
		por xmm2, xmm1               // apply sign bit

		movdqu oword [rdi], xmm2
		add rdi, 16
		add rsi, 8
		sub rdx, 4
		jmp .v4

	.s1:
		test rdx, rdx
		jz .done
		movzx eax, word [rsi]
		mov r9d, eax
		and r9d, 0x8000
		shl r9d, 16                  // r9d = sign
		and eax, 0x7FFF              // eax = abs_h
		cmp eax, 0x0400
		jb .s1_sub
		cmp eax, 0x7C00
		jae .s1_inf_nan
		// Normal
		shl eax, 13
		add eax, 0x38000000
		or eax, r9d
		jmp .s1_store
	.s1_inf_nan:
		mov r8d, eax
		shl eax, 13
		add eax, 0x70000000
		cmp r8d, 0x7C00
		je .s1_inf_done
		or eax, 0x00400000           // quieten NaN
	.s1_inf_done:
		or eax, r9d
		jmp .s1_store
	.s1_sub:
		test eax, eax
		jz .s1_zero
		bsr r8d, eax                 // k = highest set bit (0..9)
		mov ecx, 23
		sub ecx, r8d                 // shift = 23 - k
		shl eax, cl                  // bit k -> bit 23 (implicit 1)
		add r8d, 102                 // (k + 103) - 1
		shl r8d, 23
		add eax, r8d
		or eax, r9d
		jmp .s1_store
	.s1_zero:
		mov eax, r9d
	.s1_store:
		mov dword [rdi], eax
		add rdi, 4
		add rsi, 2
		sub rdx, 1
		jmp .s1
	.done:
		ret

		// from_f32(dst: *u16, src: *const f32, count: usize)
		// Exact IEEE-754 binary32 -> binary16 conversion with RNE (baseline SSE2)
		if_abi win64_x64
		from_f32:
			push rdi
			push rsi
			sub rsp, 72
			movdqu oword [rsp + 0], xmm6
			movdqu oword [rsp + 16], xmm7
			movdqu oword [rsp + 32], xmm8
			movdqu oword [rsp + 48], xmm9
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _from_f32_sysv
			movdqu xmm6, oword [rsp + 0]
			movdqu xmm7, oword [rsp + 16]
			movdqu xmm8, oword [rsp + 32]
			movdqu xmm9, oword [rsp + 48]
			add rsp, 72
			pop rsi
			pop rdi
			ret
		_from_f32_sysv:
		else
		from_f32:
		end
		cmp rdx, 4
		jb .s1

		// Materialize 4-wide SSE2 constants in registers (zero rodata)
		mov eax, 0x7FFFFFFF
		movd xmm4, eax
		pshufd xmm4, xmm4, 0         // abs mask
		mov eax, 0x387FFFFF
		movd xmm5, eax
		pshufd xmm5, xmm5, 0         // min normal - 1
		mov eax, 0x477FF000
		movd xmm6, eax
		pshufd xmm6, xmm6, 0         // overflow threshold (65520.0)
		mov eax, 0x00000001
		movd xmm7, eax
		pshufd xmm7, xmm7, 0         // lsb mask
		mov eax, 0xC8000FFF
		movd xmm8, eax
		pshufd xmm8, xmm8, 0         // -0x38000000 + 0x00000FFF
		mov eax, 0x00008000
		movd xmm9, eax
		pshufd xmm9, xmm9, 0         // f16 sign mask

	.v4:
		cmp rdx, 4
		jb .s1
		movdqu xmm0, oword [rsi]
		movdqa xmm1, xmm0
		pand xmm1, xmm4              // xmm1 = abs_u
		movdqa xmm2, xmm1
		pcmpgtd xmm2, xmm5           // abs_u >= 0x38800000
		movdqa xmm3, xmm6
		pcmpgtd xmm3, xmm1           // abs_u < 0x477FF000
		pand xmm2, xmm3
		movmskps eax, xmm2
		cmp eax, 0x0F
		jne .v4_slow

		// Fast path: all 4 lanes in normal f16 range [0x38800000, 0x477FF000)
		psrld xmm0, 16
		pand xmm0, xmm9              // sign16
		movdqa xmm2, xmm1
		psrld xmm2, 13
		pand xmm2, xmm7              // lsb = (abs_u >> 13) & 1
		paddd xmm1, xmm8             // abs_u - 0x38000000 + 0x00000FFF
		paddd xmm1, xmm2             // + lsb (RNE)
		psrld xmm1, 13
		por xmm0, xmm1               // 4 x u16 in low 16 bits of each u32 lane
		pslld xmm0, 16
		psrad xmm0, 16               // sign-extend to i32 so packssdw is lossless
		packssdw xmm0, xmm0
		movq qword [rdi], xmm0
		add rdi, 8
		add rsi, 16
		sub rdx, 4
		jmp .v4

	.v4_slow:
		mov r10d, 4
		jmp .scalar_body

	.s1:
		test rdx, rdx
		jz .done
		xor r10d, r10d

	.scalar_body:
		mov eax, dword [rsi]
		mov r9d, eax
		shr r9d, 16
		and r9d, 0x8000              // r9d = sign16
		and eax, 0x7FFFFFFF          // eax = abs_u
		cmp eax, 0x477FF000
		jae .s_ovf_nan
		cmp eax, 0x38800000
		jb .s_sub
		// Normal RNE
		mov ecx, eax
		shr ecx, 13
		and ecx, 1
		add eax, 0xC8000FFF
		add eax, ecx
		shr eax, 13
		or eax, r9d
		jmp .s_store
	.s_ovf_nan:
		cmp eax, 0x7F800000
		ja .s_nan
		mov eax, 0x7C00
		or eax, r9d
		jmp .s_store
	.s_nan:
		shr eax, 13
		and eax, 0x03FF
		or eax, 0x7E00
		or eax, r9d
		jmp .s_store
	.s_sub:
		cmp eax, 0x33000000
		jbe .s_zero
		mov ecx, eax
		shr ecx, 23                  // exp (102..112)
		mov r8d, 126
		sub r8d, ecx                 // shift = 126 - exp (14..24)
		and eax, 0x007FFFFF
		or eax, 0x00800000           // 24-bit significand
		mov ecx, r8d
		mov r11d, eax
		shr r11d, cl
		and r11d, 1                  // lsb
		add eax, r11d
		sub ecx, 1                   // shift - 1
		mov r11d, 1
		shl r11d, cl
		sub r11d, 1                  // (1 << (shift - 1)) - 1
		add eax, r11d
		mov ecx, r8d
		shr eax, cl
		or eax, r9d
		jmp .s_store
	.s_zero:
		mov eax, r9d
	.s_store:
		mov word [rdi], ax
		add rdi, 2
		add rsi, 4
		sub rdx, 1
		test r10d, r10d
		jz .s1_next
		sub r10d, 1
		jnz .scalar_body
		jmp .v4
	.s1_next:
		test rdx, rdx
		jnz .scalar_body
	.done:
		ret
	end
end
