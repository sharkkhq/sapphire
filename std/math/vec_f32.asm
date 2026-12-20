// std/math/vec_f32.asm — Layer 1: Freestanding SIMD single-precision (f32) vector math
// Specification: docs/simd-spec.md
// Dependencies: none (genuinely freestanding; requires FP/SIMD unit enabled; reentrant)
// Regions:
//   text          — requires=asimd (AArch64: non-fused + explicit *_fma)
//                 | requires=sse2  (x86-64: non-fused SSE2 baseline)
//   text_avx2     — requires=avx2      (x86-64: non-fused AVX2 without FMA3)
//   text_avx2_fma — requires=avx2+fma3 (x86-64: fused AVX2+FMA3)

module_version 1, 0, 0

if_arch x86
    bits 64
end

// hydro: function add(dst: *f32, a: *const f32, b: *const f32, count: usize)
// hydro: function sub(dst: *f32, a: *const f32, b: *const f32, count: usize)
// hydro: function mul(dst: *f32, a: *const f32, b: *const f32, count: usize)
// Note: scale, axpy, dot, sum, min, max, l2_norm use FP-register ABI (xmm0/s0) and are not GP-callable from Hydro.

if_arch aarch64
    contract add
        inputs    x0, x1, x2, x3
        clobbers  x0..x3, v0..v3, flags
        stack_max 0
        stack_net 0
    end
    contract sub
        inputs    x0, x1, x2, x3
        clobbers  x0..x3, v0..v3, flags
        stack_max 0
        stack_net 0
    end
    contract mul
        inputs    x0, x1, x2, x3
        clobbers  x0..x3, v0..v3, flags
        stack_max 0
        stack_net 0
    end
    contract scale
        inputs    x0, x1, x2, s0
        clobbers  x0..x2, v1..v2, flags
        stack_max 0
        stack_net 0
    end
    contract axpy
        inputs    x0, x1, x2, s0
        clobbers  x0..x2, v1..v4, flags
        stack_max 0
        stack_net 0
    end
    contract axpy_fma
        inputs    x0, x1, x2, s0
        clobbers  x0..x2, v1..v4, flags
        stack_max 0
        stack_net 0
    end
    contract dot
        inputs    x0, x1, x2
        outputs   s0
        clobbers  x0..x2, v0..v7, flags
        stack_max 0
        stack_net 0
    end
    contract dot_fma
        inputs    x0, x1, x2
        outputs   s0
        clobbers  x0..x2, v0..v7, flags
        stack_max 0
        stack_net 0
    end
    contract sum
        inputs    x0, x1
        outputs   s0
        clobbers  x0..x1, v0..v5, flags
        stack_max 0
        stack_net 0
    end
    contract min
        inputs    x0, x1
        outputs   s0
        clobbers  x0..x1, v0..v1, flags
        stack_max 0
        stack_net 0
    end
    contract max
        inputs    x0, x1
        outputs   s0
        clobbers  x0..x1, v0..v1, flags
        stack_max 0
        stack_net 0
    end
    contract l2_norm
        inputs    x0, x1
        outputs   s0
        clobbers  x0..x6, v0..v7, flags
        stack_max 0
        stack_net 0
    end
elseif_arch x86_64
	if_abi win64_x64
	    contract _add_sysv
	        inputs    rdi, rsi, rdx, rcx
	        clobbers  rdi, rsi, rdx, rcx, xmm0..xmm1, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract _sub_sysv
	        inputs    rdi, rsi, rdx, rcx
	        clobbers  rdi, rsi, rdx, rcx, xmm0..xmm1, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract _mul_sysv
	        inputs    rdi, rsi, rdx, rcx
	        clobbers  rdi, rsi, rdx, rcx, xmm0..xmm1, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract _scale_sysv
	        inputs    rdi, rsi, rdx, xmm0
	        clobbers  rdi, rsi, rdx, xmm0..xmm2, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract _axpy_sysv
	        inputs    rdi, rsi, rdx, xmm0
	        clobbers  rdi, rsi, rdx, xmm0..xmm4, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract _dot_sysv
	        inputs    rdi, rsi, rdx
	        outputs   xmm0
	        clobbers  rdi, rsi, rdx, xmm0..xmm7, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract _sum_sysv
	        inputs    rdi, rsi
	        outputs   xmm0
	        clobbers  rdi, rsi, xmm0..xmm4, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract _min_sysv
	        inputs    rdi, rsi
	        outputs   xmm0
	        clobbers  rdi, rsi, xmm0..xmm7, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract _max_sysv
	        inputs    rdi, rsi
	        outputs   xmm0
	        clobbers  rdi, rsi, xmm0..xmm7, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract _l2_norm_sysv
	        inputs    rdi, rsi
	        outputs   xmm0
	        clobbers  rax, rcx, rdx, rdi, rsi, r8, xmm0..xmm7, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract _add_avx2_sysv
	        inputs    rdi, rsi, rdx, rcx
	        clobbers  rdi, rsi, rdx, rcx, ymm0..ymm1, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract _sub_avx2_sysv
	        inputs    rdi, rsi, rdx, rcx
	        clobbers  rdi, rsi, rdx, rcx, ymm0..ymm1, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract _mul_avx2_sysv
	        inputs    rdi, rsi, rdx, rcx
	        clobbers  rdi, rsi, rdx, rcx, ymm0..ymm1, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract _scale_avx2_sysv
	        inputs    rdi, rsi, rdx, xmm0
	        clobbers  rdi, rsi, rdx, ymm0..ymm2, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract _axpy_avx2_sysv
	        inputs    rdi, rsi, rdx, xmm0
	        clobbers  rdi, rsi, rdx, ymm0..ymm4, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract _dot_avx2_sysv
	        inputs    rdi, rsi, rdx
	        outputs   xmm0
	        clobbers  rdi, rsi, rdx, ymm0..ymm7, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract _sum_avx2_sysv
	        inputs    rdi, rsi
	        outputs   xmm0
	        clobbers  rdi, rsi, ymm0..ymm4, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract _axpy_fma_sysv
	        inputs    rdi, rsi, rdx, xmm0
	        clobbers  rdi, rsi, rdx, ymm0..ymm4, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract _dot_fma_sysv
	        inputs    rdi, rsi, rdx
	        outputs   xmm0
	        clobbers  rdi, rsi, rdx, ymm0..ymm7, flags
	        stack_max 0
	        stack_net 0
	    end
		contract add
			inputs    rcx, rdx, r8, r9
			clobbers  rcx, rdx, xmm0..xmm1, flags
			stack_max 24
			stack_net 0
		end
		contract sub
			inputs    rcx, rdx, r8, r9
			clobbers  rcx, rdx, xmm0..xmm1, flags
			stack_max 24
			stack_net 0
		end
		contract mul
			inputs    rcx, rdx, r8, r9
			clobbers  rcx, rdx, xmm0..xmm1, flags
			stack_max 24
			stack_net 0
		end
		contract scale
			inputs    rcx, rdx, r8, xmm3
			clobbers  rcx, rdx, xmm0..xmm2, flags
			stack_max 24
			stack_net 0
		end
		contract axpy
			inputs    rcx, rdx, r8, xmm3
			clobbers  rcx, rdx, xmm0..xmm4, flags
			stack_max 24
			stack_net 0
		end
		contract dot
			inputs    rcx, rdx, r8
			outputs   xmm0
			clobbers  rcx, rdx, xmm0..xmm5, flags
			stack_max 64
			stack_net 0
		end
		contract sum
			inputs    rcx, rdx
			outputs   xmm0
			clobbers  rcx, rdx, xmm0..xmm4, flags
			stack_max 24
			stack_net 0
		end
		contract min
			inputs    rcx, rdx
			outputs   xmm0
			clobbers  rcx, rdx, xmm0..xmm5, flags
			stack_max 64
			stack_net 0
		end
		contract max
			inputs    rcx, rdx
			outputs   xmm0
			clobbers  rcx, rdx, xmm0..xmm5, flags
			stack_max 64
			stack_net 0
		end
		contract l2_norm
			inputs    rcx, rdx
			outputs   xmm0
			clobbers  rax, rcx, rdx, r8, xmm0..xmm5, flags
			stack_max 64
			stack_net 0
		end
		contract add_avx2
			inputs    rcx, rdx, r8, r9
			clobbers  rcx, rdx, ymm0..ymm1, flags
			stack_max 24
			stack_net 0
		end
		contract sub_avx2
			inputs    rcx, rdx, r8, r9
			clobbers  rcx, rdx, ymm0..ymm1, flags
			stack_max 24
			stack_net 0
		end
		contract mul_avx2
			inputs    rcx, rdx, r8, r9
			clobbers  rcx, rdx, ymm0..ymm1, flags
			stack_max 24
			stack_net 0
		end
		contract scale_avx2
			inputs    rcx, rdx, r8, xmm3
			clobbers  rcx, rdx, ymm0..ymm2, flags
			stack_max 24
			stack_net 0
		end
		contract axpy_avx2
			inputs    rcx, rdx, r8, xmm3
			clobbers  rcx, rdx, ymm0..ymm4, flags
			stack_max 24
			stack_net 0
		end
		contract dot_avx2
			inputs    rcx, rdx, r8
			outputs   xmm0
			clobbers  rcx, rdx, ymm0..ymm5, flags
			stack_max 64
			stack_net 0
		end
		contract sum_avx2
			inputs    rcx, rdx
			outputs   xmm0
			clobbers  rcx, rdx, ymm0..ymm4, flags
			stack_max 24
			stack_net 0
		end
		contract axpy_fma
			inputs    rcx, rdx, r8, xmm3
			clobbers  rcx, rdx, ymm0..ymm4, flags
			stack_max 24
			stack_net 0
		end
		contract dot_fma
			inputs    rcx, rdx, r8
			outputs   xmm0
			clobbers  rcx, rdx, ymm0..ymm5, flags
			stack_max 64
			stack_net 0
		end
	else
	    contract add
	        inputs    rdi, rsi, rdx, rcx
	        clobbers  rdi, rsi, rdx, rcx, xmm0..xmm1, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract sub
	        inputs    rdi, rsi, rdx, rcx
	        clobbers  rdi, rsi, rdx, rcx, xmm0..xmm1, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract mul
	        inputs    rdi, rsi, rdx, rcx
	        clobbers  rdi, rsi, rdx, rcx, xmm0..xmm1, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract scale
	        inputs    rdi, rsi, rdx, xmm0
	        clobbers  rdi, rsi, rdx, xmm0..xmm2, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract axpy
	        inputs    rdi, rsi, rdx, xmm0
	        clobbers  rdi, rsi, rdx, xmm0..xmm4, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract dot
	        inputs    rdi, rsi, rdx
	        outputs   xmm0
	        clobbers  rdi, rsi, rdx, xmm0..xmm7, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract sum
	        inputs    rdi, rsi
	        outputs   xmm0
	        clobbers  rdi, rsi, xmm0..xmm4, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract min
	        inputs    rdi, rsi
	        outputs   xmm0
	        clobbers  rdi, rsi, xmm0..xmm7, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract max
	        inputs    rdi, rsi
	        outputs   xmm0
	        clobbers  rdi, rsi, xmm0..xmm7, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract l2_norm
	        inputs    rdi, rsi
	        outputs   xmm0
	        clobbers  rax, rcx, rdx, rdi, rsi, r8, xmm0..xmm7, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract add_avx2
	        inputs    rdi, rsi, rdx, rcx
	        clobbers  rdi, rsi, rdx, rcx, ymm0..ymm1, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract sub_avx2
	        inputs    rdi, rsi, rdx, rcx
	        clobbers  rdi, rsi, rdx, rcx, ymm0..ymm1, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract mul_avx2
	        inputs    rdi, rsi, rdx, rcx
	        clobbers  rdi, rsi, rdx, rcx, ymm0..ymm1, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract scale_avx2
	        inputs    rdi, rsi, rdx, xmm0
	        clobbers  rdi, rsi, rdx, ymm0..ymm2, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract axpy_avx2
	        inputs    rdi, rsi, rdx, xmm0
	        clobbers  rdi, rsi, rdx, ymm0..ymm4, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract dot_avx2
	        inputs    rdi, rsi, rdx
	        outputs   xmm0
	        clobbers  rdi, rsi, rdx, ymm0..ymm7, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract sum_avx2
	        inputs    rdi, rsi
	        outputs   xmm0
	        clobbers  rdi, rsi, ymm0..ymm4, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract axpy_fma
	        inputs    rdi, rsi, rdx, xmm0
	        clobbers  rdi, rsi, rdx, ymm0..ymm4, flags
	        stack_max 0
	        stack_net 0
	    end
	    contract dot_fma
	        inputs    rdi, rsi, rdx
	        outputs   xmm0
	        clobbers  rdi, rsi, rdx, ymm0..ymm7, flags
	        stack_max 0
	        stack_net 0
	    end
	end
end

if_arch aarch64
region text, requires=asimd
    align 4
    // add — elementwise dst[i] = a[i] + b[i] (IEEE-754)
    add:
    .v8:
        cmp x3, 8
        b.lo .v4
        ldp q0, q1, [x1], 32
        ldp q2, q3, [x2], 32
        fadd v0.4s, v0.4s, v2.4s
        fadd v1.4s, v1.4s, v3.4s
        stp q0, q1, [x0], 32
        sub x3, x3, 8
        b .v8
    .v4:
        cmp x3, 4
        b.lo .s1
        ldr q0, [x1], 16
        ldr q1, [x2], 16
        fadd v0.4s, v0.4s, v1.4s
        str q0, [x0], 16
        sub x3, x3, 4
    .s1:
        cbz x3, .done
        ldr s0, [x1], 4
        ldr s1, [x2], 4
        fadd s0, s0, s1
        str s0, [x0], 4
        sub x3, x3, 1
        b .s1
    .done:
        ret

    // sub — elementwise dst[i] = a[i] - b[i] (IEEE-754)
    sub:
    .v8:
        cmp x3, 8
        b.lo .v4
        ldp q0, q1, [x1], 32
        ldp q2, q3, [x2], 32
        fsub v0.4s, v0.4s, v2.4s
        fsub v1.4s, v1.4s, v3.4s
        stp q0, q1, [x0], 32
        sub x3, x3, 8
        b .v8
    .v4:
        cmp x3, 4
        b.lo .s1
        ldr q0, [x1], 16
        ldr q1, [x2], 16
        fsub v0.4s, v0.4s, v1.4s
        str q0, [x0], 16
        sub x3, x3, 4
    .s1:
        cbz x3, .done
        ldr s0, [x1], 4
        ldr s1, [x2], 4
        fsub s0, s0, s1
        str s0, [x0], 4
        sub x3, x3, 1
        b .s1
    .done:
        ret

    // mul — elementwise dst[i] = a[i] * b[i] (IEEE-754)
    mul:
    .v8:
        cmp x3, 8
        b.lo .v4
        ldp q0, q1, [x1], 32
        ldp q2, q3, [x2], 32
        fmul v0.4s, v0.4s, v2.4s
        fmul v1.4s, v1.4s, v3.4s
        stp q0, q1, [x0], 32
        sub x3, x3, 8
        b .v8
    .v4:
        cmp x3, 4
        b.lo .s1
        ldr q0, [x1], 16
        ldr q1, [x2], 16
        fmul v0.4s, v0.4s, v1.4s
        str q0, [x0], 16
        sub x3, x3, 4
    .s1:
        cbz x3, .done
        ldr s0, [x1], 4
        ldr s1, [x2], 4
        fmul s0, s0, s1
        str s0, [x0], 4
        sub x3, x3, 1
        b .s1
    .done:
        ret

    // scale — dst[i] = a[i] * alpha (IEEE-754)
    scale:
    .v8:
        cmp x2, 8
        b.lo .v4
        ldp q1, q2, [x1], 32
        fmul v1.4s, v1.4s, v0.s[0]
        fmul v2.4s, v2.4s, v0.s[0]
        stp q1, q2, [x0], 32
        sub x2, x2, 8
        b .v8
    .v4:
        cmp x2, 4
        b.lo .s1
        ldr q1, [x1], 16
        fmul v1.4s, v1.4s, v0.s[0]
        str q1, [x0], 16
        sub x2, x2, 4
    .s1:
        cbz x2, .done
        ldr s1, [x1], 4
        fmul s1, s1, s0
        str s1, [x0], 4
        sub x2, x2, 1
        b .s1
    .done:
        ret

    // axpy — NON-FUSED SAXPY: dst[i] = round(dst[i] + round(alpha * x[i])) (2 roundings)
    axpy:
    .v8:
        cmp x2, 8
        b.lo .v4
        ldp q1, q2, [x0]
        ldp q3, q4, [x1], 32
        fmul v3.4s, v3.4s, v0.s[0]
        fmul v4.4s, v4.4s, v0.s[0]
        fadd v1.4s, v1.4s, v3.4s
        fadd v2.4s, v2.4s, v4.4s
        stp q1, q2, [x0], 32
        sub x2, x2, 8
        b .v8
    .v4:
        cmp x2, 4
        b.lo .s1
        ldr q1, [x0]
        ldr q3, [x1], 16
        fmul v3.4s, v3.4s, v0.s[0]
        fadd v1.4s, v1.4s, v3.4s
        str q1, [x0], 16
        sub x2, x2, 4
    .s1:
        cbz x2, .done
        ldr s1, [x0]
        ldr s3, [x1], 4
        fmul s3, s3, s0
        fadd s1, s1, s3
        str s1, [x0], 4
        sub x2, x2, 1
        b .s1
    .done:
        ret

    // axpy_fma — FUSED SAXPY: dst[i] = fma(alpha, x[i], dst[i]) (single rounding)
    axpy_fma:
    .v8:
        cmp x2, 8
        b.lo .v4
        ldp q1, q2, [x0]
        ldp q3, q4, [x1], 32
        fmla v1.4s, v3.4s, v0.s[0]
        fmla v2.4s, v4.4s, v0.s[0]
        stp q1, q2, [x0], 32
        sub x2, x2, 8
        b .v8
    .v4:
        cmp x2, 4
        b.lo .s1
        ldr q1, [x0]
        ldr q3, [x1], 16
        fmla v1.4s, v3.4s, v0.s[0]
        str q1, [x0], 16
        sub x2, x2, 4
    .s1:
        cbz x2, .done
        ldr s1, [x0]
        ldr s3, [x1], 4
        fmadd s1, s3, s0, s1
        str s1, [x0], 4
        sub x2, x2, 1
        b .s1
    .done:
        ret

    // dot — NON-FUSED 4-accumulator dot product (two roundings per term; +0.0 if count == 0)
    dot:
        movi v0.16b, 0
        movi v1.16b, 0
        movi v2.16b, 0
        movi v3.16b, 0
    .v16:
        cmp x2, 16
        b.lo .combine
        ldp q4, q5, [x0], 32
        ldp q6, q7, [x1], 32
        fmul v4.4s, v4.4s, v6.4s
        fmul v5.4s, v5.4s, v7.4s
        fadd v0.4s, v0.4s, v4.4s
        fadd v1.4s, v1.4s, v5.4s
        ldp q4, q5, [x0], 32
        ldp q6, q7, [x1], 32
        fmul v4.4s, v4.4s, v6.4s
        fmul v5.4s, v5.4s, v7.4s
        fadd v2.4s, v2.4s, v4.4s
        fadd v3.4s, v3.4s, v5.4s
        sub x2, x2, 16
        b .v16
    .combine:
        fadd v0.4s, v0.4s, v1.4s
        fadd v2.4s, v2.4s, v3.4s
        fadd v0.4s, v0.4s, v2.4s
    .v4:
        cmp x2, 4
        b.lo .reduce
        ldr q4, [x0], 16
        ldr q5, [x1], 16
        fmul v4.4s, v4.4s, v5.4s
        fadd v0.4s, v0.4s, v4.4s
        sub x2, x2, 4
        b .v4
    .reduce:
        faddp v0.4s, v0.4s, v0.4s
        faddp v0.4s, v0.4s, v0.4s
    .s1:
        cbz x2, .done
        ldr s4, [x0], 4
        ldr s5, [x1], 4
        fmul s4, s4, s5
        fadd s0, s0, s4
        sub x2, x2, 1
        b .s1
    .done:
        ret

    // dot_fma — FUSED 4-accumulator FMA dot product (single rounding per term; +0.0 if count == 0)
    dot_fma:
        movi v0.16b, 0
        movi v1.16b, 0
        movi v2.16b, 0
        movi v3.16b, 0
    .v16:
        cmp x2, 16
        b.lo .combine
        ldp q4, q5, [x0], 32
        ldp q6, q7, [x1], 32
        fmla v0.4s, v4.4s, v6.4s
        fmla v1.4s, v5.4s, v7.4s
        ldp q4, q5, [x0], 32
        ldp q6, q7, [x1], 32
        fmla v2.4s, v4.4s, v6.4s
        fmla v3.4s, v5.4s, v7.4s
        sub x2, x2, 16
        b .v16
    .combine:
        fadd v0.4s, v0.4s, v1.4s
        fadd v2.4s, v2.4s, v3.4s
        fadd v0.4s, v0.4s, v2.4s
    .v4:
        cmp x2, 4
        b.lo .reduce
        ldr q4, [x0], 16
        ldr q5, [x1], 16
        fmla v0.4s, v4.4s, v5.4s
        sub x2, x2, 4
        b .v4
    .reduce:
        faddp v0.4s, v0.4s, v0.4s
        faddp v0.4s, v0.4s, v0.4s
    .s1:
        cbz x2, .done
        ldr s4, [x0], 4
        ldr s5, [x1], 4
        fmadd s0, s4, s5, s0
        sub x2, x2, 1
        b .s1
    .done:
        ret

    // sum — 4-accumulator horizontal sum (+0.0 if count == 0)
    sum:
        movi v0.16b, 0
        movi v1.16b, 0
        movi v2.16b, 0
        movi v3.16b, 0
    .v16:
        cmp x1, 16
        b.lo .combine
        ldp q4, q5, [x0], 32
        fadd v0.4s, v0.4s, v4.4s
        fadd v1.4s, v1.4s, v5.4s
        ldp q4, q5, [x0], 32
        fadd v2.4s, v2.4s, v4.4s
        fadd v3.4s, v3.4s, v5.4s
        sub x1, x1, 16
        b .v16
    .combine:
        fadd v0.4s, v0.4s, v1.4s
        fadd v2.4s, v2.4s, v3.4s
        fadd v0.4s, v0.4s, v2.4s
    .v4:
        cmp x1, 4
        b.lo .reduce
        ldr q4, [x0], 16
        fadd v0.4s, v0.4s, v4.4s
        sub x1, x1, 4
        b .v4
    .reduce:
        faddp v0.4s, v0.4s, v0.4s
        faddp v0.4s, v0.4s, v0.4s
    .s1:
        cbz x1, .done
        ldr s4, [x0], 4
        fadd s0, s0, s4
        sub x1, x1, 1
        b .s1
    .done:
        ret

    // min — NaN-propagating minimum (returns +0.0 if count == 0)
    min:
        cbnz x1, .nonempty
        movi v0.16b, 0
        ret
    .nonempty:
        ldr s0, [x0]
        dup v0.4s, v0.s[0]
    .v4:
        cmp x1, 4
        b.lo .reduce
        ldr q1, [x0], 16
        fmin v0.4s, v0.4s, v1.4s
        sub x1, x1, 4
        b .v4
    .reduce:
        ext v1.16b, v0.16b, v0.16b, 8
        fmin v0.4s, v0.4s, v1.4s
        ext v1.16b, v0.16b, v0.16b, 4
        fmin s0, s0, s1
    .s1:
        cbz x1, .done
        ldr s1, [x0], 4
        fmin s0, s0, s1
        sub x1, x1, 1
        b .s1
    .done:
        ret

    // max — NaN-propagating maximum (returns +0.0 if count == 0)
    max:
        cbnz x1, .nonempty
        movi v0.16b, 0
        ret
    .nonempty:
        ldr s0, [x0]
        dup v0.4s, v0.s[0]
    .v4:
        cmp x1, 4
        b.lo .reduce
        ldr q1, [x0], 16
        fmax v0.4s, v0.4s, v1.4s
        sub x1, x1, 4
        b .v4
    .reduce:
        ext v1.16b, v0.16b, v0.16b, 8
        fmax v0.4s, v0.4s, v1.4s
        ext v1.16b, v0.16b, v0.16b, 4
        fmax s0, s0, s1
    .s1:
        cbz x1, .done
        ldr s1, [x0], 4
        fmax s0, s0, s1
        sub x1, x1, 1
        b .s1
    .done:
        ret

    // l2_norm — 2-pass max-scaled Euclidean norm (reduces avoidable intermediate overflow/underflow; see docs/simd-spec.md)
    //   Pass 1: scale = max_i |a[i]| (NaN-propagating)
    //   Pass 2: sum((a[i] * (1/scale))^2) for normal scale, or sum((a[i]/scale)^2) for subnormals
    l2_norm:
        cbnz x1, .pass1
        movi v0.16b, 0
        ret
    .pass1:
        mov x2, x0                  // save ptr
        mov x3, x1                  // save count
        movi v0.16b, 0
    .p1_v4:
        cmp x1, 4
        b.lo .p1_red
        ldr q1, [x0], 16
        fabs v1.4s, v1.4s
        fmax v0.4s, v0.4s, v1.4s
        sub x1, x1, 4
        b .p1_v4
    .p1_red:
        ext v1.16b, v0.16b, v0.16b, 8
        fmax v0.4s, v0.4s, v1.4s
        ext v1.16b, v0.16b, v0.16b, 4
        fmax s0, s0, s1
    .p1_s1:
        cbz x1, .check_scale
        ldr s1, [x0], 4
        fabs s1, s1
        fmax s0, s0, s1
        sub x1, x1, 1
        b .p1_s1
    .check_scale:
        fmov w4, s0
        and w5, w4, 0x7fffffff
        cbz w5, .ret_zero           // all zeros (+0.0 / -0.0) -> +0.0
        movz w6, 0x7f80, lsl 16
        cmp w5, w6
        b.hs .ret_scale             // +Inf or NaN -> return scale directly
        movz w6, 0x0380, lsl 16     // 2^-120 threshold (avoid overflow in 1/scale for subnormals)
        cmp w5, w6
        b.lo .pass2_div
        // Normal scale fast path: inv = 1.0f / scale
        fmov s7, s0
        fmov s6, 1.0
        fdiv s6, s6, s7
        dup v6.4s, v6.s[0]
        movi v0.16b, 0
        movi v1.16b, 0
        movi v2.16b, 0
        movi v3.16b, 0
    .p2_v16:
        cmp x3, 16
        b.lo .p2_comb
        ldp q4, q5, [x2], 32
        fmul v4.4s, v4.4s, v6.4s
        fmul v5.4s, v5.4s, v6.4s
        fmul v4.4s, v4.4s, v4.4s
        fmul v5.4s, v5.4s, v5.4s
        fadd v0.4s, v0.4s, v4.4s
        fadd v1.4s, v1.4s, v5.4s
        ldp q4, q5, [x2], 32
        fmul v4.4s, v4.4s, v6.4s
        fmul v5.4s, v5.4s, v6.4s
        fmul v4.4s, v4.4s, v4.4s
        fmul v5.4s, v5.4s, v5.4s
        fadd v2.4s, v2.4s, v4.4s
        fadd v3.4s, v3.4s, v5.4s
        sub x3, x3, 16
        b .p2_v16
    .p2_comb:
        fadd v0.4s, v0.4s, v1.4s
        fadd v2.4s, v2.4s, v3.4s
        fadd v0.4s, v0.4s, v2.4s
    .p2_v4:
        cmp x3, 4
        b.lo .p2_red
        ldr q4, [x2], 16
        fmul v4.4s, v4.4s, v6.4s
        fmul v4.4s, v4.4s, v4.4s
        fadd v0.4s, v0.4s, v4.4s
        sub x3, x3, 4
        b .p2_v4
    .p2_red:
        faddp v0.4s, v0.4s, v0.4s
        faddp v0.4s, v0.4s, v0.4s
    .p2_s1:
        cbz x3, .finish
        ldr s4, [x2], 4
        fmul s4, s4, s6
        fmul s4, s4, s4
        fadd s0, s0, s4
        sub x3, x3, 1
        b .p2_s1
    .pass2_div:
        // Subnormal / near-underflow safe path: divide by scale directly
        fmov s7, s0
        dup v6.4s, v7.s[0]
        movi v0.16b, 0
    .pd_v4:
        cmp x3, 4
        b.lo .pd_red
        ldr q4, [x2], 16
        fdiv v4.4s, v4.4s, v6.4s
        fmul v4.4s, v4.4s, v4.4s
        fadd v0.4s, v0.4s, v4.4s
        sub x3, x3, 4
        b .pd_v4
    .pd_red:
        faddp v0.4s, v0.4s, v0.4s
        faddp v0.4s, v0.4s, v0.4s
    .pd_s1:
        cbz x3, .finish
        ldr s4, [x2], 4
        fdiv s4, s4, s7
        fmul s4, s4, s4
        fadd s0, s0, s4
        sub x3, x3, 1
        b .pd_s1
    .finish:
        fsqrt s0, s0
        fmul s0, s0, s7
        ret
    .ret_zero:
        movi v0.16b, 0
    .ret_scale:
        ret
end

elseif_arch x86_64
region text, requires=sse2
	if_abi win64_x64
		add:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _add_sysv
			pop rsi
			pop rdi
			ret
		sub:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _sub_sysv
			pop rsi
			pop rdi
			ret
		mul:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _mul_sysv
			pop rsi
			pop rdi
			ret
		scale:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			movaps xmm0, xmm3
			call _scale_sysv
			pop rsi
			pop rdi
			ret
		axpy:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			movaps xmm0, xmm3
			call _axpy_sysv
			pop rsi
			pop rdi
			ret
		dot:
			push rdi
			push rsi
			sub rsp, 40
			movdqu oword [rsp + 0], xmm6
			movdqu oword [rsp + 16], xmm7
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _dot_sysv
			movdqu xmm6, oword [rsp + 0]
			movdqu xmm7, oword [rsp + 16]
			add rsp, 40
			pop rsi
			pop rdi
			ret
		sum:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			call _sum_sysv
			pop rsi
			pop rdi
			ret
		min:
			push rdi
			push rsi
			sub rsp, 40
			movdqu oword [rsp + 0], xmm6
			movdqu oword [rsp + 16], xmm7
			mov rdi, rcx
			mov rsi, rdx
			call _min_sysv
			movdqu xmm6, oword [rsp + 0]
			movdqu xmm7, oword [rsp + 16]
			add rsp, 40
			pop rsi
			pop rdi
			ret
		max:
			push rdi
			push rsi
			sub rsp, 40
			movdqu oword [rsp + 0], xmm6
			movdqu oword [rsp + 16], xmm7
			mov rdi, rcx
			mov rsi, rdx
			call _max_sysv
			movdqu xmm6, oword [rsp + 0]
			movdqu xmm7, oword [rsp + 16]
			add rsp, 40
			pop rsi
			pop rdi
			ret
		l2_norm:
			push rdi
			push rsi
			sub rsp, 40
			movdqu oword [rsp + 0], xmm6
			movdqu oword [rsp + 16], xmm7
			mov rdi, rcx
			mov rsi, rdx
			call _l2_norm_sysv
			movdqu xmm6, oword [rsp + 0]
			movdqu xmm7, oword [rsp + 16]
			add rsp, 40
			pop rsi
			pop rdi
			ret
	end
    // add — SSE2 elementwise dst[i] = a[i] + b[i]
    if_abi win64_x64
        _add_sysv:
    else
        add:
    end
    .v8:
        cmp rcx, 8
        jb .v4
        movups xmm0, oword [rsi]
        movups xmm1, oword [rdx]
        addps xmm0, xmm1
        movups oword [rdi], xmm0
        movups xmm0, oword [rsi + 16]
        movups xmm1, oword [rdx + 16]
        addps xmm0, xmm1
        movups oword [rdi + 16], xmm0
        add rdi, 32
        add rsi, 32
        add rdx, 32
        sub rcx, 8
        jmp .v8
    .v4:
        cmp rcx, 4
        jb .s1
        movups xmm0, oword [rsi]
        movups xmm1, oword [rdx]
        addps xmm0, xmm1
        movups oword [rdi], xmm0
        add rdi, 16
        add rsi, 16
        add rdx, 16
        sub rcx, 4
    .s1:
        test rcx, rcx
        jz .done
        movss xmm0, dword [rsi]
        addss xmm0, dword [rdx]
        movss dword [rdi], xmm0
        add rdi, 4
        add rsi, 4
        add rdx, 4
        sub rcx, 1
        jmp .s1
    .done:
        ret

    // sub — SSE2 elementwise dst[i] = a[i] - b[i]
    if_abi win64_x64
        _sub_sysv:
    else
        sub:
    end
    .v8:
        cmp rcx, 8
        jb .v4
        movups xmm0, oword [rsi]
        movups xmm1, oword [rdx]
        subps xmm0, xmm1
        movups oword [rdi], xmm0
        movups xmm0, oword [rsi + 16]
        movups xmm1, oword [rdx + 16]
        subps xmm0, xmm1
        movups oword [rdi + 16], xmm0
        add rdi, 32
        add rsi, 32
        add rdx, 32
        sub rcx, 8
        jmp .v8
    .v4:
        cmp rcx, 4
        jb .s1
        movups xmm0, oword [rsi]
        movups xmm1, oword [rdx]
        subps xmm0, xmm1
        movups oword [rdi], xmm0
        add rdi, 16
        add rsi, 16
        add rdx, 16
        sub rcx, 4
    .s1:
        test rcx, rcx
        jz .done
        movss xmm0, dword [rsi]
        subss xmm0, dword [rdx]
        movss dword [rdi], xmm0
        add rdi, 4
        add rsi, 4
        add rdx, 4
        sub rcx, 1
        jmp .s1
    .done:
        ret

    // mul — SSE2 elementwise dst[i] = a[i] * b[i]
    if_abi win64_x64
        _mul_sysv:
    else
        mul:
    end
    .v8:
        cmp rcx, 8
        jb .v4
        movups xmm0, oword [rsi]
        movups xmm1, oword [rdx]
        mulps xmm0, xmm1
        movups oword [rdi], xmm0
        movups xmm0, oword [rsi + 16]
        movups xmm1, oword [rdx + 16]
        mulps xmm0, xmm1
        movups oword [rdi + 16], xmm0
        add rdi, 32
        add rsi, 32
        add rdx, 32
        sub rcx, 8
        jmp .v8
    .v4:
        cmp rcx, 4
        jb .s1
        movups xmm0, oword [rsi]
        movups xmm1, oword [rdx]
        mulps xmm0, xmm1
        movups oword [rdi], xmm0
        add rdi, 16
        add rsi, 16
        add rdx, 16
        sub rcx, 4
    .s1:
        test rcx, rcx
        jz .done
        movss xmm0, dword [rsi]
        mulss xmm0, dword [rdx]
        movss dword [rdi], xmm0
        add rdi, 4
        add rsi, 4
        add rdx, 4
        sub rcx, 1
        jmp .s1
    .done:
        ret

    // scale — SSE2 dst[i] = a[i] * alpha
    if_abi win64_x64
        _scale_sysv:
    else
        scale:
    end
        shufps xmm0, xmm0, 0
    .v8:
        cmp rdx, 8
        jb .v4
        movups xmm1, oword [rsi]
        movups xmm2, oword [rsi + 16]
        mulps xmm1, xmm0
        mulps xmm2, xmm0
        movups oword [rdi], xmm1
        movups oword [rdi + 16], xmm2
        add rdi, 32
        add rsi, 32
        sub rdx, 8
        jmp .v8
    .v4:
        cmp rdx, 4
        jb .s1
        movups xmm1, oword [rsi]
        mulps xmm1, xmm0
        movups oword [rdi], xmm1
        add rdi, 16
        add rsi, 16
        sub rdx, 4
    .s1:
        test rdx, rdx
        jz .done
        movss xmm1, dword [rsi]
        mulss xmm1, xmm0
        movss dword [rdi], xmm1
        add rdi, 4
        add rsi, 4
        sub rdx, 1
        jmp .s1
    .done:
        ret

    // axpy — SSE2 NON-FUSED SAXPY (two roundings per term)
    if_abi win64_x64
        _axpy_sysv:
    else
        axpy:
    end
        shufps xmm0, xmm0, 0
    .v8:
        cmp rdx, 8
        jb .v4
        movups xmm1, oword [rsi]
        movups xmm2, oword [rsi + 16]
        mulps xmm1, xmm0
        mulps xmm2, xmm0
        movups xmm3, oword [rdi]
        movups xmm4, oword [rdi + 16]
        addps xmm3, xmm1
        addps xmm4, xmm2
        movups oword [rdi], xmm3
        movups oword [rdi + 16], xmm4
        add rdi, 32
        add rsi, 32
        sub rdx, 8
        jmp .v8
    .v4:
        cmp rdx, 4
        jb .s1
        movups xmm1, oword [rsi]
        mulps xmm1, xmm0
        addps xmm1, oword [rdi]
        movups oword [rdi], xmm1
        add rdi, 16
        add rsi, 16
        sub rdx, 4
    .s1:
        test rdx, rdx
        jz .done
        movss xmm1, dword [rsi]
        mulss xmm1, xmm0
        addss xmm1, dword [rdi]
        movss dword [rdi], xmm1
        add rdi, 4
        add rsi, 4
        sub rdx, 1
        jmp .s1
    .done:
        ret

    // dot — SSE2 NON-FUSED 4-accumulator dot product (+0.0 if count == 0)
    if_abi win64_x64
        _dot_sysv:
    else
        dot:
    end
        xorps xmm0, xmm0
        xorps xmm1, xmm1
        xorps xmm2, xmm2
        xorps xmm3, xmm3
    .v16:
        cmp rdx, 16
        jb .combine
        movups xmm4, oword [rdi]
        movups xmm5, oword [rdi + 16]
        movups xmm6, oword [rdi + 32]
        movups xmm7, oword [rdi + 48]
        mulps xmm4, oword [rsi]
        mulps xmm5, oword [rsi + 16]
        mulps xmm6, oword [rsi + 32]
        mulps xmm7, oword [rsi + 48]
        addps xmm0, xmm4
        addps xmm1, xmm5
        addps xmm2, xmm6
        addps xmm3, xmm7
        add rdi, 64
        add rsi, 64
        sub rdx, 16
        jmp .v16
    .combine:
        addps xmm0, xmm1
        addps xmm2, xmm3
        addps xmm0, xmm2
    .v4:
        cmp rdx, 4
        jb .reduce
        movups xmm4, oword [rdi]
        mulps xmm4, oword [rsi]
        addps xmm0, xmm4
        add rdi, 16
        add rsi, 16
        sub rdx, 4
        jmp .v4
    .reduce:
        movhlps xmm4, xmm0
        addps xmm0, xmm4
        pshufd xmm4, xmm0, 1
        addss xmm0, xmm4
    .s1:
        test rdx, rdx
        jz .done
        movss xmm4, dword [rdi]
        mulss xmm4, dword [rsi]
        addss xmm0, xmm4
        add rdi, 4
        add rsi, 4
        sub rdx, 1
        jmp .s1
    .done:
        ret

    // sum — SSE2 4-accumulator horizontal sum (+0.0 if count == 0)
    if_abi win64_x64
        _sum_sysv:
    else
        sum:
    end
        xorps xmm0, xmm0
        xorps xmm1, xmm1
        xorps xmm2, xmm2
        xorps xmm3, xmm3
    .v16:
        cmp rsi, 16
        jb .combine
        addps xmm0, oword [rdi]
        addps xmm1, oword [rdi + 16]
        addps xmm2, oword [rdi + 32]
        addps xmm3, oword [rdi + 48]
        add rdi, 64
        sub rsi, 16
        jmp .v16
    .combine:
        addps xmm0, xmm1
        addps xmm2, xmm3
        addps xmm0, xmm2
    .v4:
        cmp rsi, 4
        jb .reduce
        addps xmm0, oword [rdi]
        add rdi, 16
        sub rsi, 4
        jmp .v4
    .reduce:
        movhlps xmm4, xmm0
        addps xmm0, xmm4
        pshufd xmm4, xmm0, 1
        addss xmm0, xmm4
    .s1:
        test rsi, rsi
        jz .done
        addss xmm0, dword [rdi]
        add rdi, 4
        sub rsi, 1
        jmp .s1
    .done:
        ret

    // min — SSE2 4-accumulator NaN-propagating minimum (+0.0 if count == 0)
    if_abi win64_x64
        _min_sysv:
    else
        min:
    end
        test rsi, rsi
        jnz .nonempty
        xorps xmm0, xmm0
        ret
    .nonempty:
        movss xmm0, dword [rdi]
        shufps xmm0, xmm0, 0
        cmp rsi, 16
        jb .v4
        movaps xmm3, xmm0
        movaps xmm4, xmm0
        movaps xmm5, xmm0
    .v16:
        cmp rsi, 16
        jb .comb16
        movups xmm1, oword [rdi]
        movaps xmm2, xmm0
        cmpps xmm2, xmm1, 3
        minps xmm0, xmm1
        orps xmm0, xmm2
        movups xmm6, oword [rdi + 16]
        movaps xmm7, xmm3
        cmpps xmm7, xmm6, 3
        minps xmm3, xmm6
        orps xmm3, xmm7
        movups xmm1, oword [rdi + 32]
        movaps xmm2, xmm4
        cmpps xmm2, xmm1, 3
        minps xmm4, xmm1
        orps xmm4, xmm2
        movups xmm6, oword [rdi + 48]
        movaps xmm7, xmm5
        cmpps xmm7, xmm6, 3
        minps xmm5, xmm6
        orps xmm5, xmm7
        add rdi, 64
        sub rsi, 16
        jmp .v16
    .comb16:
        movaps xmm2, xmm0
        cmpps xmm2, xmm3, 3
        minps xmm0, xmm3
        orps xmm0, xmm2
        movaps xmm7, xmm4
        cmpps xmm7, xmm5, 3
        minps xmm4, xmm5
        orps xmm4, xmm7
        movaps xmm2, xmm0
        cmpps xmm2, xmm4, 3
        minps xmm0, xmm4
        orps xmm0, xmm2
    .v4:
        cmp rsi, 4
        jb .reduce
        movups xmm1, oword [rdi]
        movaps xmm2, xmm0
        cmpps xmm2, xmm1, 3         // UNORD: 0xFFFFFFFF (qNaN) iff either operand is NaN
        minps xmm0, xmm1
        orps xmm0, xmm2
        add rdi, 16
        sub rsi, 4
        jmp .v4
    .reduce:
        movhlps xmm1, xmm0
        movaps xmm2, xmm0
        cmpps xmm2, xmm1, 3
        minps xmm0, xmm1
        orps xmm0, xmm2
        pshufd xmm1, xmm0, 1
        movaps xmm2, xmm0
        cmpss xmm2, xmm1, 3
        minss xmm0, xmm1
        orps xmm0, xmm2
    .s1:
        test rsi, rsi
        jz .done
        movss xmm1, dword [rdi]
        movaps xmm2, xmm0
        cmpss xmm2, xmm1, 3
        minss xmm0, xmm1
        orps xmm0, xmm2
        add rdi, 4
        sub rsi, 1
        jmp .s1
    .done:
        ret

    // max — SSE2 4-accumulator NaN-propagating maximum (+0.0 if count == 0)
    if_abi win64_x64
        _max_sysv:
    else
        max:
    end
        test rsi, rsi
        jnz .nonempty
        xorps xmm0, xmm0
        ret
    .nonempty:
        movss xmm0, dword [rdi]
        shufps xmm0, xmm0, 0
        cmp rsi, 16
        jb .v4
        movaps xmm3, xmm0
        movaps xmm4, xmm0
        movaps xmm5, xmm0
    .v16:
        cmp rsi, 16
        jb .comb16
        movups xmm1, oword [rdi]
        movaps xmm2, xmm0
        cmpps xmm2, xmm1, 3
        maxps xmm0, xmm1
        orps xmm0, xmm2
        movups xmm6, oword [rdi + 16]
        movaps xmm7, xmm3
        cmpps xmm7, xmm6, 3
        maxps xmm3, xmm6
        orps xmm3, xmm7
        movups xmm1, oword [rdi + 32]
        movaps xmm2, xmm4
        cmpps xmm2, xmm1, 3
        maxps xmm4, xmm1
        orps xmm4, xmm2
        movups xmm6, oword [rdi + 48]
        movaps xmm7, xmm5
        cmpps xmm7, xmm6, 3
        maxps xmm5, xmm6
        orps xmm5, xmm7
        add rdi, 64
        sub rsi, 16
        jmp .v16
    .comb16:
        movaps xmm2, xmm0
        cmpps xmm2, xmm3, 3
        maxps xmm0, xmm3
        orps xmm0, xmm2
        movaps xmm7, xmm4
        cmpps xmm7, xmm5, 3
        maxps xmm4, xmm5
        orps xmm4, xmm7
        movaps xmm2, xmm0
        cmpps xmm2, xmm4, 3
        maxps xmm0, xmm4
        orps xmm0, xmm2
    .v4:
        cmp rsi, 4
        jb .reduce
        movups xmm1, oword [rdi]
        movaps xmm2, xmm0
        cmpps xmm2, xmm1, 3
        maxps xmm0, xmm1
        orps xmm0, xmm2
        add rdi, 16
        sub rsi, 4
        jmp .v4
    .reduce:
        movhlps xmm1, xmm0
        movaps xmm2, xmm0
        cmpps xmm2, xmm1, 3
        maxps xmm0, xmm1
        orps xmm0, xmm2
        pshufd xmm1, xmm0, 1
        movaps xmm2, xmm0
        cmpss xmm2, xmm1, 3
        maxss xmm0, xmm1
        orps xmm0, xmm2
    .s1:
        test rsi, rsi
        jz .done
        movss xmm1, dword [rdi]
        movaps xmm2, xmm0
        cmpss xmm2, xmm1, 3
        maxss xmm0, xmm1
        orps xmm0, xmm2
        add rdi, 4
        sub rsi, 1
        jmp .s1
    .done:
        ret

    // l2_norm — SSE2 2-pass max-scaled Euclidean norm (reduces avoidable intermediate overflow/underflow; see docs/simd-spec.md)
    if_abi win64_x64
        _l2_norm_sysv:
    else
        l2_norm:
    end
        test rsi, rsi
        jnz .pass1
        xorps xmm0, xmm0
        ret
    .pass1:
        mov rdx, rdi                // save ptr
        mov r8, rsi                 // save count
        pcmpeqd xmm6, xmm6
        psrld xmm6, 1               // 0x7FFFFFFF abs mask
        xorps xmm0, xmm0
        cmp rsi, 16
        jb .p1_v4
        xorps xmm3, xmm3
        xorps xmm4, xmm4
        xorps xmm5, xmm5
    .p1_v16:
        cmp rsi, 16
        jb .p1_c16
        movups xmm1, oword [rdi]
        andps xmm1, xmm6
        movaps xmm2, xmm0
        cmpps xmm2, xmm1, 3
        maxps xmm0, xmm1
        orps xmm0, xmm2
        movups xmm1, oword [rdi + 16]
        andps xmm1, xmm6
        movaps xmm2, xmm3
        cmpps xmm2, xmm1, 3
        maxps xmm3, xmm1
        orps xmm3, xmm2
        movups xmm1, oword [rdi + 32]
        andps xmm1, xmm6
        movaps xmm2, xmm4
        cmpps xmm2, xmm1, 3
        maxps xmm4, xmm1
        orps xmm4, xmm2
        movups xmm1, oword [rdi + 48]
        andps xmm1, xmm6
        movaps xmm2, xmm5
        cmpps xmm2, xmm1, 3
        maxps xmm5, xmm1
        orps xmm5, xmm2
        add rdi, 64
        sub rsi, 16
        jmp .p1_v16
    .p1_c16:
        movaps xmm2, xmm0
        cmpps xmm2, xmm3, 3
        maxps xmm0, xmm3
        orps xmm0, xmm2
        movaps xmm2, xmm4
        cmpps xmm2, xmm5, 3
        maxps xmm4, xmm5
        orps xmm4, xmm2
        movaps xmm2, xmm0
        cmpps xmm2, xmm4, 3
        maxps xmm0, xmm4
        orps xmm0, xmm2
    .p1_v4:
        cmp rsi, 4
        jb .p1_red
        movups xmm1, oword [rdi]
        andps xmm1, xmm6
        movaps xmm2, xmm0
        cmpps xmm2, xmm1, 3
        maxps xmm0, xmm1
        orps xmm0, xmm2
        add rdi, 16
        sub rsi, 4
        jmp .p1_v4
    .p1_red:
        movhlps xmm1, xmm0
        movaps xmm2, xmm0
        cmpps xmm2, xmm1, 3
        maxps xmm0, xmm1
        orps xmm0, xmm2
        pshufd xmm1, xmm0, 1
        movaps xmm2, xmm0
        cmpss xmm2, xmm1, 3
        maxss xmm0, xmm1
        orps xmm0, xmm2
    .p1_s1:
        test rsi, rsi
        jz .check_scale
        movss xmm1, dword [rdi]
        andps xmm1, xmm6
        movaps xmm2, xmm0
        cmpss xmm2, xmm1, 3
        maxss xmm0, xmm1
        orps xmm0, xmm2
        add rdi, 4
        sub rsi, 1
        jmp .p1_s1
    .check_scale:
        movd eax, xmm0
        and eax, 0x7fffffff
        jz .ret_zero
        cmp eax, 0x7f800000
        jae .ret_scale              // +Inf or NaN
        cmp eax, 0x03800000         // 2^-120 threshold
        jb .pass2_div
        // Normal scale fast path
        movaps xmm7, xmm0
        mov ecx, 0x3f800000         // 1.0f
        movd xmm6, ecx
        divss xmm6, xmm7
        shufps xmm6, xmm6, 0
        xorps xmm0, xmm0
        xorps xmm1, xmm1
        xorps xmm2, xmm2
        xorps xmm3, xmm3
    .p2_v16:
        cmp r8, 16
        jb .p2_comb
        movups xmm4, oword [rdx]
        movups xmm5, oword [rdx + 16]
        mulps xmm4, xmm6
        mulps xmm5, xmm6
        mulps xmm4, xmm4
        mulps xmm5, xmm5
        addps xmm0, xmm4
        addps xmm1, xmm5
        movups xmm4, oword [rdx + 32]
        movups xmm5, oword [rdx + 48]
        mulps xmm4, xmm6
        mulps xmm5, xmm6
        mulps xmm4, xmm4
        mulps xmm5, xmm5
        addps xmm2, xmm4
        addps xmm3, xmm5
        add rdx, 64
        sub r8, 16
        jmp .p2_v16
    .p2_comb:
        addps xmm0, xmm1
        addps xmm2, xmm3
        addps xmm0, xmm2
    .p2_v4:
        cmp r8, 4
        jb .p2_red
        movups xmm4, oword [rdx]
        mulps xmm4, xmm6
        mulps xmm4, xmm4
        addps xmm0, xmm4
        add rdx, 16
        sub r8, 4
        jmp .p2_v4
    .p2_red:
        movhlps xmm4, xmm0
        addps xmm0, xmm4
        pshufd xmm4, xmm0, 1
        addss xmm0, xmm4
    .p2_s1:
        test r8, r8
        jz .finish
        movss xmm4, dword [rdx]
        mulss xmm4, xmm6
        mulss xmm4, xmm4
        addss xmm0, xmm4
        add rdx, 4
        sub r8, 1
        jmp .p2_s1
    .pass2_div:
        // Subnormal safe path: divide by scale directly
        movaps xmm7, xmm0
        movaps xmm6, xmm0
        shufps xmm6, xmm6, 0
        xorps xmm0, xmm0
    .pd_v4:
        cmp r8, 4
        jb .pd_red
        movups xmm4, oword [rdx]
        divps xmm4, xmm6
        mulps xmm4, xmm4
        addps xmm0, xmm4
        add rdx, 16
        sub r8, 4
        jmp .pd_v4
    .pd_red:
        movhlps xmm4, xmm0
        addps xmm0, xmm4
        pshufd xmm4, xmm0, 1
        addss xmm0, xmm4
    .pd_s1:
        test r8, r8
        jz .finish
        movss xmm4, dword [rdx]
        divss xmm4, xmm7
        mulss xmm4, xmm4
        addss xmm0, xmm4
        add rdx, 4
        sub r8, 1
        jmp .pd_s1
    .finish:
        sqrtss xmm0, xmm0
        mulss xmm0, xmm7
        ret
    .ret_zero:
        xorps xmm0, xmm0
    .ret_scale:
        ret
end

region text_avx2, requires=avx2
	if_abi win64_x64
		add_avx2:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _add_avx2_sysv
			pop rsi
			pop rdi
			ret
		sub_avx2:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _sub_avx2_sysv
			pop rsi
			pop rdi
			ret
		mul_avx2:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _mul_avx2_sysv
			pop rsi
			pop rdi
			ret
		scale_avx2:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			movaps xmm0, xmm3
			call _scale_avx2_sysv
			pop rsi
			pop rdi
			ret
		axpy_avx2:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			movaps xmm0, xmm3
			call _axpy_avx2_sysv
			pop rsi
			pop rdi
			ret
		dot_avx2:
			push rdi
			push rsi
			sub rsp, 40
			movdqu oword [rsp + 0], xmm6
			movdqu oword [rsp + 16], xmm7
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _dot_avx2_sysv
			movdqu xmm6, oword [rsp + 0]
			movdqu xmm7, oword [rsp + 16]
			add rsp, 40
			pop rsi
			pop rdi
			ret
		sum_avx2:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			call _sum_avx2_sysv
			pop rsi
			pop rdi
			ret
	end
    // add_avx2 — AVX2 (no FMA3) 16-float/iter dst[i] = a[i] + b[i]
    if_abi win64_x64
        _add_avx2_sysv:
    else
        add_avx2:
    end
    .v16:
        cmp rcx, 16
        jb .v8
        vmovups ymm0, ymmword [rsi]
        vmovups ymm1, ymmword [rsi + 32]
        vaddps ymm0, ymm0, ymmword [rdx]
        vaddps ymm1, ymm1, ymmword [rdx + 32]
        vmovups ymmword [rdi], ymm0
        vmovups ymmword [rdi + 32], ymm1
        add rdi, 64
        add rsi, 64
        add rdx, 64
        sub rcx, 16
        jmp .v16
    .v8:
        cmp rcx, 8
        jb .s1
        vmovups ymm0, ymmword [rsi]
        vaddps ymm0, ymm0, ymmword [rdx]
        vmovups ymmword [rdi], ymm0
        add rdi, 32
        add rsi, 32
        add rdx, 32
        sub rcx, 8
    .s1:
        test rcx, rcx
        jz .done
        vmovss xmm0, dword [rsi]
        vaddss xmm0, xmm0, dword [rdx]
        vmovss dword [rdi], xmm0
        add rdi, 4
        add rsi, 4
        add rdx, 4
        sub rcx, 1
        jmp .s1
    .done:
        vzeroupper
        ret

    // sub_avx2 — AVX2 (no FMA3) 16-float/iter dst[i] = a[i] - b[i]
    if_abi win64_x64
        _sub_avx2_sysv:
    else
        sub_avx2:
    end
    .v16:
        cmp rcx, 16
        jb .v8
        vmovups ymm0, ymmword [rsi]
        vmovups ymm1, ymmword [rsi + 32]
        vsubps ymm0, ymm0, ymmword [rdx]
        vsubps ymm1, ymm1, ymmword [rdx + 32]
        vmovups ymmword [rdi], ymm0
        vmovups ymmword [rdi + 32], ymm1
        add rdi, 64
        add rsi, 64
        add rdx, 64
        sub rcx, 16
        jmp .v16
    .v8:
        cmp rcx, 8
        jb .s1
        vmovups ymm0, ymmword [rsi]
        vsubps ymm0, ymm0, ymmword [rdx]
        vmovups ymmword [rdi], ymm0
        add rdi, 32
        add rsi, 32
        add rdx, 32
        sub rcx, 8
    .s1:
        test rcx, rcx
        jz .done
        vmovss xmm0, dword [rsi]
        vsubss xmm0, xmm0, dword [rdx]
        vmovss dword [rdi], xmm0
        add rdi, 4
        add rsi, 4
        add rdx, 4
        sub rcx, 1
        jmp .s1
    .done:
        vzeroupper
        ret

    // mul_avx2 — AVX2 (no FMA3) 16-float/iter dst[i] = a[i] * b[i]
    if_abi win64_x64
        _mul_avx2_sysv:
    else
        mul_avx2:
    end
    .v16:
        cmp rcx, 16
        jb .v8
        vmovups ymm0, ymmword [rsi]
        vmovups ymm1, ymmword [rsi + 32]
        vmulps ymm0, ymm0, ymmword [rdx]
        vmulps ymm1, ymm1, ymmword [rdx + 32]
        vmovups ymmword [rdi], ymm0
        vmovups ymmword [rdi + 32], ymm1
        add rdi, 64
        add rsi, 64
        add rdx, 64
        sub rcx, 16
        jmp .v16
    .v8:
        cmp rcx, 8
        jb .s1
        vmovups ymm0, ymmword [rsi]
        vmulps ymm0, ymm0, ymmword [rdx]
        vmovups ymmword [rdi], ymm0
        add rdi, 32
        add rsi, 32
        add rdx, 32
        sub rcx, 8
    .s1:
        test rcx, rcx
        jz .done
        vmovss xmm0, dword [rsi]
        vmulss xmm0, xmm0, dword [rdx]
        vmovss dword [rdi], xmm0
        add rdi, 4
        add rsi, 4
        add rdx, 4
        sub rcx, 1
        jmp .s1
    .done:
        vzeroupper
        ret

    // scale_avx2 — AVX2 (no FMA3) dst[i] = a[i] * alpha
    if_abi win64_x64
        _scale_avx2_sysv:
    else
        scale_avx2:
    end
        vbroadcastss ymm0, xmm0
    .v16:
        cmp rdx, 16
        jb .v8
        vmulps ymm1, ymm0, ymmword [rsi]
        vmulps ymm2, ymm0, ymmword [rsi + 32]
        vmovups ymmword [rdi], ymm1
        vmovups ymmword [rdi + 32], ymm2
        add rdi, 64
        add rsi, 64
        sub rdx, 16
        jmp .v16
    .v8:
        cmp rdx, 8
        jb .s1
        vmulps ymm1, ymm0, ymmword [rsi]
        vmovups ymmword [rdi], ymm1
        add rdi, 32
        add rsi, 32
        sub rdx, 8
    .s1:
        test rdx, rdx
        jz .done
        vmulss xmm1, xmm0, dword [rsi]
        vmovss dword [rdi], xmm1
        add rdi, 4
        add rsi, 4
        sub rdx, 1
        jmp .s1
    .done:
        vzeroupper
        ret

    // axpy_avx2 — AVX2 NON-FUSED SAXPY (no FMA3 required; two roundings per term)
    if_abi win64_x64
        _axpy_avx2_sysv:
    else
        axpy_avx2:
    end
        vbroadcastss ymm0, xmm0
    .v16:
        cmp rdx, 16
        jb .v8
        vmulps ymm1, ymm0, ymmword [rsi]
        vmulps ymm2, ymm0, ymmword [rsi + 32]
        vaddps ymm3, ymm1, ymmword [rdi]
        vaddps ymm4, ymm2, ymmword [rdi + 32]
        vmovups ymmword [rdi], ymm3
        vmovups ymmword [rdi + 32], ymm4
        add rdi, 64
        add rsi, 64
        sub rdx, 16
        jmp .v16
    .v8:
        cmp rdx, 8
        jb .s1
        vmulps ymm1, ymm0, ymmword [rsi]
        vaddps ymm3, ymm1, ymmword [rdi]
        vmovups ymmword [rdi], ymm3
        add rdi, 32
        add rsi, 32
        sub rdx, 8
    .s1:
        test rdx, rdx
        jz .done
        vmulss xmm1, xmm0, dword [rsi]
        vaddss xmm3, xmm1, dword [rdi]
        vmovss dword [rdi], xmm3
        add rdi, 4
        add rsi, 4
        sub rdx, 1
        jmp .s1
    .done:
        vzeroupper
        ret

    // dot_avx2 — AVX2 NON-FUSED 4-accumulator dot product (no FMA3 required)
    if_abi win64_x64
        _dot_avx2_sysv:
    else
        dot_avx2:
    end
        vxorps ymm0, ymm0, ymm0
        vxorps ymm1, ymm1, ymm1
        vxorps ymm2, ymm2, ymm2
        vxorps ymm3, ymm3, ymm3
    .v32:
        cmp rdx, 32
        jb .combine
        vmovups ymm4, ymmword [rdi]
        vmovups ymm5, ymmword [rdi + 32]
        vmovups ymm6, ymmword [rdi + 64]
        vmovups ymm7, ymmword [rdi + 96]
        vmulps ymm4, ymm4, ymmword [rsi]
        vmulps ymm5, ymm5, ymmword [rsi + 32]
        vmulps ymm6, ymm6, ymmword [rsi + 64]
        vmulps ymm7, ymm7, ymmword [rsi + 96]
        vaddps ymm0, ymm0, ymm4
        vaddps ymm1, ymm1, ymm5
        vaddps ymm2, ymm2, ymm6
        vaddps ymm3, ymm3, ymm7
        add rdi, 128
        add rsi, 128
        sub rdx, 32
        jmp .v32
    .combine:
        vaddps ymm0, ymm0, ymm1
        vaddps ymm2, ymm2, ymm3
        vaddps ymm0, ymm0, ymm2
    .v8:
        cmp rdx, 8
        jb .reduce
        vmovups ymm4, ymmword [rdi]
        vmulps ymm4, ymm4, ymmword [rsi]
        vaddps ymm0, ymm0, ymm4
        add rdi, 32
        add rsi, 32
        sub rdx, 8
        jmp .v8
    .reduce:
        vextractf128 xmm4, ymm0, 1
        vaddps xmm0, xmm0, xmm4
        vpshufd xmm4, xmm0, 0x4E
        vaddps xmm0, xmm0, xmm4
        vpshufd xmm4, xmm0, 0x01
        vaddss xmm0, xmm0, xmm4
    .s1:
        test rdx, rdx
        jz .done
        vmovss xmm4, dword [rdi]
        vmulss xmm4, xmm4, dword [rsi]
        vaddss xmm0, xmm0, xmm4
        add rdi, 4
        add rsi, 4
        sub rdx, 1
        jmp .s1
    .done:
        vzeroupper
        ret

    // sum_avx2 — AVX2 4-accumulator horizontal sum (no FMA3 required)
    if_abi win64_x64
        _sum_avx2_sysv:
    else
        sum_avx2:
    end
        vxorps ymm0, ymm0, ymm0
        vxorps ymm1, ymm1, ymm1
        vxorps ymm2, ymm2, ymm2
        vxorps ymm3, ymm3, ymm3
    .v32:
        cmp rsi, 32
        jb .combine
        vaddps ymm0, ymm0, ymmword [rdi]
        vaddps ymm1, ymm1, ymmword [rdi + 32]
        vaddps ymm2, ymm2, ymmword [rdi + 64]
        vaddps ymm3, ymm3, ymmword [rdi + 96]
        add rdi, 128
        sub rsi, 32
        jmp .v32
    .combine:
        vaddps ymm0, ymm0, ymm1
        vaddps ymm2, ymm2, ymm3
        vaddps ymm0, ymm0, ymm2
    .v8:
        cmp rsi, 8
        jb .reduce
        vaddps ymm0, ymm0, ymmword [rdi]
        add rdi, 32
        sub rsi, 8
        jmp .v8
    .reduce:
        vextractf128 xmm4, ymm0, 1
        vaddps xmm0, xmm0, xmm4
        vpshufd xmm4, xmm0, 0x4E
        vaddps xmm0, xmm0, xmm4
        vpshufd xmm4, xmm0, 0x01
        vaddss xmm0, xmm0, xmm4
    .s1:
        test rsi, rsi
        jz .done
        vaddss xmm0, xmm0, dword [rdi]
        add rdi, 4
        sub rsi, 1
        jmp .s1
    .done:
        vzeroupper
        ret
end

region text_avx2_fma, requires=avx2+fma3
	if_abi win64_x64
		axpy_fma:
			push rdi
			push rsi
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			movaps xmm0, xmm3
			call _axpy_fma_sysv
			pop rsi
			pop rdi
			ret
		dot_fma:
			push rdi
			push rsi
			sub rsp, 40
			movdqu oword [rsp + 0], xmm6
			movdqu oword [rsp + 16], xmm7
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _dot_fma_sysv
			movdqu xmm6, oword [rsp + 0]
			movdqu xmm7, oword [rsp + 16]
			add rsp, 40
			pop rsi
			pop rdi
			ret
	end
    // axpy_fma — FUSED AVX2 + FMA3 SAXPY (single rounding per term)
    if_abi win64_x64
        _axpy_fma_sysv:
    else
        axpy_fma:
    end
        vbroadcastss ymm0, xmm0
    .v16:
        cmp rdx, 16
        jb .v8
        vmovups ymm1, ymmword [rdi]
        vmovups ymm2, ymmword [rdi + 32]
        vmovups ymm3, ymmword [rsi]
        vmovups ymm4, ymmword [rsi + 32]
        vfmadd231ps ymm1, ymm3, ymm0
        vfmadd231ps ymm2, ymm4, ymm0
        vmovups ymmword [rdi], ymm1
        vmovups ymmword [rdi + 32], ymm2
        add rdi, 64
        add rsi, 64
        sub rdx, 16
        jmp .v16
    .v8:
        cmp rdx, 8
        jb .s1
        vmovups ymm1, ymmword [rdi]
        vmovups ymm3, ymmword [rsi]
        vfmadd231ps ymm1, ymm3, ymm0
        vmovups ymmword [rdi], ymm1
        add rdi, 32
        add rsi, 32
        sub rdx, 8
    .s1:
        test rdx, rdx
        jz .done
        vmovss xmm1, dword [rdi]
        vmovss xmm3, dword [rsi]
        vfmadd231ss xmm1, xmm3, xmm0
        vmovss dword [rdi], xmm1
        add rdi, 4
        add rsi, 4
        sub rdx, 1
        jmp .s1
    .done:
        vzeroupper
        ret

    // dot_fma — FUSED AVX2 + FMA3 32-float/iter 4-accumulator dot product (single rounding)
    if_abi win64_x64
        _dot_fma_sysv:
    else
        dot_fma:
    end
        vxorps ymm0, ymm0, ymm0
        vxorps ymm1, ymm1, ymm1
        vxorps ymm2, ymm2, ymm2
        vxorps ymm3, ymm3, ymm3
    .v32:
        cmp rdx, 32
        jb .combine
        vmovups ymm4, ymmword [rdi]
        vmovups ymm5, ymmword [rdi + 32]
        vmovups ymm6, ymmword [rdi + 64]
        vmovups ymm7, ymmword [rdi + 96]
        vfmadd231ps ymm0, ymm4, ymmword [rsi]
        vfmadd231ps ymm1, ymm5, ymmword [rsi + 32]
        vfmadd231ps ymm2, ymm6, ymmword [rsi + 64]
        vfmadd231ps ymm3, ymm7, ymmword [rsi + 96]
        add rdi, 128
        add rsi, 128
        sub rdx, 32
        jmp .v32
    .combine:
        vaddps ymm0, ymm0, ymm1
        vaddps ymm2, ymm2, ymm3
        vaddps ymm0, ymm0, ymm2
    .v8:
        cmp rdx, 8
        jb .reduce
        vmovups ymm4, ymmword [rdi]
        vfmadd231ps ymm0, ymm4, ymmword [rsi]
        add rdi, 32
        add rsi, 32
        sub rdx, 8
        jmp .v8
    .reduce:
        vextractf128 xmm4, ymm0, 1
        vaddps xmm0, xmm0, xmm4
        vpshufd xmm4, xmm0, 0x4E
        vaddps xmm0, xmm0, xmm4
        vpshufd xmm4, xmm0, 0x01
        vaddss xmm0, xmm0, xmm4
    .s1:
        test rdx, rdx
        jz .done
        vmovss xmm4, dword [rdi]
        vfmadd231ss xmm0, xmm4, dword [rsi]
        add rdi, 4
        add rsi, 4
        sub rdx, 1
        jmp .s1
    .done:
        vzeroupper
        ret
end
else
    assert 0
end
