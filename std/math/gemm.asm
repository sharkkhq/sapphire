// std/math/gemm.asm — Layer 1: Freestanding SIMD GEMM / GEMV / Q8-GEMV
// Dependencies: none (genuinely freestanding; requires FP/SIMD unit enabled; reentrant)
// Regions:
//   text — requires=asimd (AArch64 NEON) | requires=sse2 (x86-64 SSE2)

module_version 1, 0, 0

if_arch x86
	bits 64
end

// hydro: function matmul_f32(m: usize, n: usize, k: usize, a: *const f32, b: *const f32, c: *f32)
// hydro: function matmul_acc_f32(m: usize, n: usize, k: usize, a: *const f32, b: *const f32, c: *f32)
// hydro: function matvec_f32(m: usize, n: usize, a: *const f32, x: *const f32, y: *f32)
// hydro: function matvec_q8(m: usize, n: usize, a_i8: *const i8, scales_f32: *const f32, x_f32: *const f32, y_f32: *f32)

if_arch aarch64
	contract matmul_f32
		inputs    x0, x1, x2, x3, x4, x5
		clobbers  x0, x3, x5, x6, x9..x12, v0..v2, flags
		stack_max 0
		stack_net 0
	end

	contract matmul_acc_f32
		inputs    x0, x1, x2, x3, x4, x5
		clobbers  x0, x3, x5, x6, x9..x12, v0..v2, flags
		stack_max 0
		stack_net 0
	end

	contract matvec_f32
		inputs    x0, x1, x2, x3, x4
		clobbers  x0, x2, x4, x9..x10, v0..v2, flags
		stack_max 0
		stack_net 0
	end

	contract matvec_q8
		inputs    x0, x1, x2, x3, x4, x5
		clobbers  x0, x2, x3, x5, x9..x11, v0..v3, flags
		stack_max 0
		stack_net 0
	end
elseif_arch x86_64
	if_abi win64_x64
		contract _matmul_f32_sysv
			inputs    rdi, rsi, rdx, rcx, r8, r9
			clobbers  rax, rdi, rcx, r9, r10, r11, xmm0..xmm2, flags
			stack_max 8
			stack_net 0
		end
		contract _matmul_acc_f32_sysv
			inputs    rdi, rsi, rdx, rcx, r8, r9
			clobbers  rax, rdi, rcx, r9, r10, r11, xmm0..xmm2, flags
			stack_max 8
			stack_net 0
		end
		contract _matvec_f32_sysv
			inputs    rdi, rsi, rdx, rcx, r8
			clobbers  rdi, rdx, r8, r10, r11, xmm0..xmm2, flags
			stack_max 0
			stack_net 0
		end
		contract _matvec_q8_sysv
			inputs    rdi, rsi, rdx, rcx, r8, r9
			clobbers  rax, rdi, rdx, rcx, r9, r10, r11, xmm0..xmm2, flags
			stack_max 0
			stack_net 0
		end
		contract matmul_f32
			inputs    rcx, rdx, r8, r9
			clobbers  rax, rcx, rdx, r8, r9, r10, r11, xmm0..xmm2, flags
			stack_max 32
			stack_net 0
		end
		contract matmul_acc_f32
			inputs    rcx, rdx, r8, r9
			clobbers  rax, rcx, rdx, r8, r9, r10, r11, xmm0..xmm2, flags
			stack_max 32
			stack_net 0
		end
		contract matvec_f32
			inputs    rcx, rdx, r8, r9
			clobbers  rcx, rdx, r8, r9, r10, r11, xmm0..xmm2, flags
			stack_max 24
			stack_net 0
		end
		contract matvec_q8
			inputs    rcx, rdx, r8, r9
			clobbers  rax, rcx, rdx, r8, r9, r10, r11, xmm0..xmm2, flags
			stack_max 24
			stack_net 0
		end
	else
		contract matmul_f32
			inputs    rdi, rsi, rdx, rcx, r8, r9
			clobbers  rax, rdi, rcx, r9, r10, r11, xmm0..xmm2, flags
			stack_max 8
			stack_net 0
		end

		contract matmul_acc_f32
			inputs    rdi, rsi, rdx, rcx, r8, r9
			clobbers  rax, rdi, rcx, r9, r10, r11, xmm0..xmm2, flags
			stack_max 8
			stack_net 0
		end

		contract matvec_f32
			inputs    rdi, rsi, rdx, rcx, r8
			clobbers  rdi, rdx, r8, r10, r11, xmm0..xmm2, flags
			stack_max 0
			stack_net 0
		end

		contract matvec_q8
			inputs    rdi, rsi, rdx, rcx, r8, r9
			clobbers  rax, rdi, rdx, rcx, r9, r10, r11, xmm0..xmm2, flags
			stack_max 0
			stack_net 0
		end
	end
end

if_arch aarch64
	region text, requires=asimd
	align 4
	// matmul_f32(m=x0, n=x1, k=x2, a=x3, b=x4, c=x5): C[m*n] = A[m*k] * B[k*n]
	matmul_f32:
		cbz x0, .nn_ret
		cbz x1, .nn_ret
		mul x9, x0, x1
		mov x10, x5
		movi v0.16b, 0
	.nn_z4:
		cmp x9, 4
		b.lo .nn_z1
		str q0, [x10], 16
		sub x9, x9, 4
		b .nn_z4
	.nn_z1:
		cbz x9, matmul_acc_f32
		str s0, [x10], 4
		sub x9, x9, 1
		b .nn_z1
	.nn_ret:
		ret

		// matmul_acc_f32(m=x0, n=x1, k=x2, a=x3, b=x4, c=x5): C[m*n] += A[m*k] * B[k*n]
	matmul_acc_f32:
		cbz x0, .acc_ret
		cbz x1, .acc_ret
		cbz x2, .acc_ret
		lsl x12, x1, 2
	.acc_i:
		mov x9, x2
		mov x10, x4
	.acc_p:
		ldr s0, [x3], 4
		dup v0.4s, v0.s[0]
		mov x11, x5
		mov x6, x1
	.acc_j4:
		cmp x6, 4
		b.lo .acc_j1
		ldr q1, [x10], 16
		ldr q2, [x11]
		fmla v2.4s, v1.4s, v0.4s
		str q2, [x11], 16
		sub x6, x6, 4
		b .acc_j4
	.acc_j1:
		cbz x6, .acc_p_next
		ldr s1, [x10], 4
		ldr s2, [x11]
		fmul s1, s1, s0
		fadd s2, s2, s1
		str s2, [x11], 4
		sub x6, x6, 1
		b .acc_j1
	.acc_p_next:
		sub x9, x9, 1
		cbnz x9, .acc_p
		add x5, x5, x12
		sub x0, x0, 1
		cbnz x0, .acc_i
	.acc_ret:
		ret

		// matvec_f32(m=x0, n=x1, a=x2, x=x3, y=x4): y[m] = A[m*n] * x[n]
	matvec_f32:
		cbz x0, .mv_ret
	.mv_i:
		movi v0.16b, 0
		mov x9, x1
		mov x10, x3
	.mv_j4:
		cmp x9, 4
		b.lo .mv_red
		ldr q1, [x2], 16
		ldr q2, [x10], 16
		fmla v0.4s, v1.4s, v2.4s
		sub x9, x9, 4
		b .mv_j4
	.mv_red:
		faddp v0.4s, v0.4s, v0.4s
		faddp v0.4s, v0.4s, v0.4s
	.mv_j1:
		cbz x9, .mv_store
		ldr s1, [x2], 4
		ldr s2, [x10], 4
		fmul s1, s1, s2
		fadd s0, s0, s1
		sub x9, x9, 1
		b .mv_j1
	.mv_store:
		str s0, [x4], 4
		sub x0, x0, 1
		cbnz x0, .mv_i
	.mv_ret:
		ret

		// matvec_q8(m=x0, n=x1, a_i8=x2, scales=x3, x=x4, y=x5): y[i] = scales[i] * sum_j (float(a_i8[i*n+j]) * x[j])
	matvec_q8:
		cbz x0, .q8_ret
	.q8_i:
		movi v0.16b, 0
		mov x9, x1
		mov x10, x4
	.q8_j4:
		cmp x9, 4
		b.lo .q8_red
		ldr s1, [x2], 4
		sxtl v1.8h, v1.8b
		sxtl v1.4s, v1.4h
		scvtf v1.4s, v1.4s
		ldr q2, [x10], 16
		fmla v0.4s, v1.4s, v2.4s
		sub x9, x9, 4
		b .q8_j4
	.q8_red:
		faddp v0.4s, v0.4s, v0.4s
		faddp v0.4s, v0.4s, v0.4s
	.q8_j1:
		cbz x9, .q8_store
		ldrsb w11, [x2], 1
		scvtf s1, w11
		ldr s2, [x10], 4
		fmul s1, s1, s2
		fadd s0, s0, s1
		sub x9, x9, 1
		b .q8_j1
	.q8_store:
		ldr s3, [x3], 4
		fmul s0, s0, s3
		str s0, [x5], 4
		sub x0, x0, 1
		cbnz x0, .q8_i
	.q8_ret:
		ret
	end

elseif_arch x86_64
	region text, requires=sse2
	if_abi win64_x64
		matmul_f32:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			mov r8, qword [rsp + 56]
			mov r9, qword [rsp + 64]
			call _matmul_f32_sysv
			pop rsi
			pop rdi
			ret

		matmul_acc_f32:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			mov r8, qword [rsp + 56]
			mov r9, qword [rsp + 64]
			call _matmul_acc_f32_sysv
			pop rsi
			pop rdi
			ret

		matvec_f32:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			mov r8, qword [rsp + 56]
			call _matvec_f32_sysv
			pop rsi
			pop rdi
			ret

		matvec_q8:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			mov r8, qword [rsp + 56]
			mov r9, qword [rsp + 64]
			call _matvec_q8_sysv
			pop rsi
			pop rdi
			ret
	end

	// matmul_f32(m=rdi, n=rsi, k=rdx, a=rcx, b=r8, c=r9): C[m*n] = A[m*k] * B[k*n]
	if_abi win64_x64
		_matmul_f32_sysv:
		else
		matmul_f32:
	end
		test rdi, rdi
		jz .nn_ret
		test rsi, rsi
		jz .nn_ret
		mov rax, rdi
		imul rax, rsi
		mov r10, r9
		xorps xmm0, xmm0
	.nn_z4:
		cmp rax, 4
		jb .nn_z1
		movups oword [r10], xmm0
		add r10, 16
		sub rax, 4
		jmp .nn_z4
	.nn_z1:
		test rax, rax
		if_abi win64_x64
			jz _matmul_acc_f32_sysv
		else
			jz matmul_acc_f32
		end
		movss dword [r10], xmm0
		add r10, 4
		sub rax, 1
		jmp .nn_z1
	.nn_ret:
		ret

		// matmul_acc_f32(m=rdi, n=rsi, k=rdx, a=rcx, b=r8, c=r9): C[m*n] += A[m*k] * B[k*n]
		if_abi win64_x64
		_matmul_acc_f32_sysv:
		else
		matmul_acc_f32:
		end
		test rdi, rdi
		jz .acc_ret
		test rsi, rsi
		jz .acc_ret
		test rdx, rdx
		jz .acc_ret
		push rbx
	.acc_i:
		mov r10, rdx
		mov r11, r8
	.acc_p:
		movss xmm0, dword [rcx]
		shufps xmm0, xmm0, 0
		add rcx, 4
		mov rax, r9
		mov rbx, rsi
	.acc_j4:
		cmp rbx, 4
		jb .acc_j1
		movups xmm1, oword [r11]
		mulps xmm1, xmm0
		movups xmm2, oword [rax]
		addps xmm2, xmm1
		movups oword [rax], xmm2
		add r11, 16
		add rax, 16
		sub rbx, 4
		jmp .acc_j4
	.acc_j1:
		test rbx, rbx
		jz .acc_p_next
		movss xmm1, dword [r11]
		mulss xmm1, xmm0
		addss xmm1, dword [rax]
		movss dword [rax], xmm1
		add r11, 4
		add rax, 4
		sub rbx, 1
		jmp .acc_j1
	.acc_p_next:
		sub r10, 1
		jnz .acc_p
		mov r9, rax
		sub rdi, 1
		jnz .acc_i
		pop rbx
	.acc_ret:
		ret

		// matvec_f32(m=rdi, n=rsi, a=rdx, x=rcx, y=r8): y[m] = A[m*n] * x[n]
		if_abi win64_x64
		_matvec_f32_sysv:
		else
		matvec_f32:
		end
		test rdi, rdi
		jz .mv_ret
	.mv_i:
		xorps xmm0, xmm0
		mov r10, rsi
		mov r11, rcx
	.mv_j4:
		cmp r10, 4
		jb .mv_red
		movups xmm1, oword [rdx]
		movups xmm2, oword [r11]
		mulps xmm1, xmm2
		addps xmm0, xmm1
		add rdx, 16
		add r11, 16
		sub r10, 4
		jmp .mv_j4
	.mv_red:
		movaps xmm1, xmm0
		movhlps xmm1, xmm0
		addps xmm0, xmm1
		movaps xmm1, xmm0
		shufps xmm1, xmm0, 1
		addss xmm0, xmm1
	.mv_j1:
		test r10, r10
		jz .mv_store
		movss xmm1, dword [rdx]
		mulss xmm1, dword [r11]
		addss xmm0, xmm1
		add rdx, 4
		add r11, 4
		sub r10, 1
		jmp .mv_j1
	.mv_store:
		movss dword [r8], xmm0
		add r8, 4
		sub rdi, 1
		jnz .mv_i
	.mv_ret:
		ret

		// matvec_q8(m=rdi, n=rsi, a_i8=rdx, scales=rcx, x=r8, y=r9): y[i] = scales[i] * sum_j (float(a_i8[i*n+j]) * x[j])
		if_abi win64_x64
		_matvec_q8_sysv:
		else
		matvec_q8:
		end
		test rdi, rdi
		jz .q8_ret
	.q8_i:
		xorps xmm0, xmm0
		mov r10, rsi
		mov r11, r8
	.q8_j4:
		cmp r10, 4
		jb .q8_red
		movd xmm1, dword [rdx]
		punpcklbw xmm1, xmm1
		punpcklwd xmm1, xmm1
		psrad xmm1, 24
		cvtdq2ps xmm1, xmm1
		movups xmm2, oword [r11]
		mulps xmm1, xmm2
		addps xmm0, xmm1
		add rdx, 4
		add r11, 16
		sub r10, 4
		jmp .q8_j4
	.q8_red:
		movaps xmm1, xmm0
		movhlps xmm1, xmm0
		addps xmm0, xmm1
		movaps xmm1, xmm0
		shufps xmm1, xmm0, 1
		addss xmm0, xmm1
	.q8_j1:
		test r10, r10
		jz .q8_store
		movsx eax, byte [rdx]
		cvtsi2ss xmm1, eax
		mulss xmm1, dword [r11]
		addss xmm0, xmm1
		add rdx, 1
		add r11, 4
		sub r10, 1
		jmp .q8_j1
	.q8_store:
		mulss xmm0, dword [rcx]
		movss dword [r9], xmm0
		add rcx, 4
		add r9, 4
		sub rdi, 1
		jnz .q8_i
	.q8_ret:
		ret
	end
end
