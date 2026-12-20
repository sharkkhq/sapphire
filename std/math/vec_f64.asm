// std/math/vec_f64.asm — Layer 1: Freestanding SIMD double-precision (f64) vector math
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

// hydro: function add(dst: *f64, a: *const f64, b: *const f64, count: usize)
// hydro: function sub(dst: *f64, a: *const f64, b: *const f64, count: usize)
// hydro: function mul(dst: *f64, a: *const f64, b: *const f64, count: usize)
// Note: scale, axpy, dot, sum, l2_norm use FP-register ABI (xmm0/d0) and are not GP-callable from Hydro.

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
        inputs    x0, x1, x2, d0
        clobbers  x0..x2, v1..v2, flags
        stack_max 0
        stack_net 0
    end
    contract axpy
        inputs    x0, x1, x2, d0
        clobbers  x0..x2, v1..v4, flags
        stack_max 0
        stack_net 0
    end
    contract axpy_fma
        inputs    x0, x1, x2, d0
        clobbers  x0..x2, v1..v4, flags
        stack_max 0
        stack_net 0
    end
    contract dot
        inputs    x0, x1, x2
        outputs   d0
        clobbers  x0..x2, v0..v7, flags
        stack_max 0
        stack_net 0
    end
    contract dot_fma
        inputs    x0, x1, x2
        outputs   d0
        clobbers  x0..x2, v0..v7, flags
        stack_max 0
        stack_net 0
    end
    contract sum
        inputs    x0, x1
        outputs   d0
        clobbers  x0..x1, v0..v5, flags
        stack_max 0
        stack_net 0
    end
    contract l2_norm
        inputs    x0, x1
        outputs   d0
        clobbers  x0..x5, v0..v7, flags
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
	    contract _l2_norm_sysv
	        inputs    rdi, rsi
	        outputs   xmm0
	        clobbers  rax, rdx, rdi, rsi, r8, xmm0..xmm7, flags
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
		contract l2_norm
			inputs    rcx, rdx
			outputs   xmm0
			clobbers  rax, rdx, r8, xmm0..xmm5, flags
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
	    contract l2_norm
	        inputs    rdi, rsi
	        outputs   xmm0
	        clobbers  rax, rdx, rdi, rsi, r8, xmm0..xmm7, flags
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
    .v4:
        cmp x3, 4
        b.lo .v2
        ldp q0, q1, [x1], 32
        ldp q2, q3, [x2], 32
        fadd v0.2d, v0.2d, v2.2d
        fadd v1.2d, v1.2d, v3.2d
        stp q0, q1, [x0], 32
        sub x3, x3, 4
        b .v4
    .v2:
        cmp x3, 2
        b.lo .s1
        ldr q0, [x1], 16
        ldr q1, [x2], 16
        fadd v0.2d, v0.2d, v1.2d
        str q0, [x0], 16
        sub x3, x3, 2
    .s1:
        cbz x3, .done
        ldr d0, [x1]
        ldr d1, [x2]
        fadd d0, d0, d1
        str d0, [x0]
    .done:
        ret

    // sub — elementwise dst[i] = a[i] - b[i] (IEEE-754)
    sub:
    .v4:
        cmp x3, 4
        b.lo .v2
        ldp q0, q1, [x1], 32
        ldp q2, q3, [x2], 32
        fsub v0.2d, v0.2d, v2.2d
        fsub v1.2d, v1.2d, v3.2d
        stp q0, q1, [x0], 32
        sub x3, x3, 4
        b .v4
    .v2:
        cmp x3, 2
        b.lo .s1
        ldr q0, [x1], 16
        ldr q1, [x2], 16
        fsub v0.2d, v0.2d, v1.2d
        str q0, [x0], 16
        sub x3, x3, 2
    .s1:
        cbz x3, .done
        ldr d0, [x1]
        ldr d1, [x2]
        fsub d0, d0, d1
        str d0, [x0]
    .done:
        ret

    // mul — elementwise dst[i] = a[i] * b[i] (IEEE-754)
    mul:
    .v4:
        cmp x3, 4
        b.lo .v2
        ldp q0, q1, [x1], 32
        ldp q2, q3, [x2], 32
        fmul v0.2d, v0.2d, v2.2d
        fmul v1.2d, v1.2d, v3.2d
        stp q0, q1, [x0], 32
        sub x3, x3, 4
        b .v4
    .v2:
        cmp x3, 2
        b.lo .s1
        ldr q0, [x1], 16
        ldr q1, [x2], 16
        fmul v0.2d, v0.2d, v1.2d
        str q0, [x0], 16
        sub x3, x3, 2
    .s1:
        cbz x3, .done
        ldr d0, [x1]
        ldr d1, [x2]
        fmul d0, d0, d1
        str d0, [x0]
    .done:
        ret

    // scale — dst[i] = a[i] * alpha (IEEE-754)
    scale:
    .v4:
        cmp x2, 4
        b.lo .v2
        ldp q1, q2, [x1], 32
        fmul v1.2d, v1.2d, v0.d[0]
        fmul v2.2d, v2.2d, v0.d[0]
        stp q1, q2, [x0], 32
        sub x2, x2, 4
        b .v4
    .v2:
        cmp x2, 2
        b.lo .s1
        ldr q1, [x1], 16
        fmul v1.2d, v1.2d, v0.d[0]
        str q1, [x0], 16
        sub x2, x2, 2
    .s1:
        cbz x2, .done
        ldr d1, [x1]
        fmul d1, d1, d0
        str d1, [x0]
    .done:
        ret

    // axpy — NON-FUSED DAXPY: dst[i] = round(dst[i] + round(alpha * x[i])) (2 roundings)
    axpy:
    .v4:
        cmp x2, 4
        b.lo .v2
        ldp q1, q2, [x0]
        ldp q3, q4, [x1], 32
        fmul v3.2d, v3.2d, v0.d[0]
        fmul v4.2d, v4.2d, v0.d[0]
        fadd v1.2d, v1.2d, v3.2d
        fadd v2.2d, v2.2d, v4.2d
        stp q1, q2, [x0], 32
        sub x2, x2, 4
        b .v4
    .v2:
        cmp x2, 2
        b.lo .s1
        ldr q1, [x0]
        ldr q3, [x1], 16
        fmul v3.2d, v3.2d, v0.d[0]
        fadd v1.2d, v1.2d, v3.2d
        str q1, [x0], 16
        sub x2, x2, 2
    .s1:
        cbz x2, .done
        ldr d1, [x0]
        ldr d3, [x1]
        fmul d3, d3, d0
        fadd d1, d1, d3
        str d1, [x0]
    .done:
        ret

    // axpy_fma — FUSED DAXPY: dst[i] = fma(alpha, x[i], dst[i]) (single rounding)
    axpy_fma:
    .v4:
        cmp x2, 4
        b.lo .v2
        ldp q1, q2, [x0]
        ldp q3, q4, [x1], 32
        fmla v1.2d, v3.2d, v0.d[0]
        fmla v2.2d, v4.2d, v0.d[0]
        stp q1, q2, [x0], 32
        sub x2, x2, 4
        b .v4
    .v2:
        cmp x2, 2
        b.lo .s1
        ldr q1, [x0]
        ldr q3, [x1], 16
        fmla v1.2d, v3.2d, v0.d[0]
        str q1, [x0], 16
        sub x2, x2, 2
    .s1:
        cbz x2, .done
        ldr d1, [x0]
        ldr d3, [x1]
        fmadd d1, d3, d0, d1
        str d1, [x0]
    .done:
        ret

    // dot — NON-FUSED 4-accumulator dot product (two roundings per term; +0.0 if count == 0)
    dot:
        movi v0.16b, 0
        movi v1.16b, 0
        movi v2.16b, 0
        movi v3.16b, 0
    .v8:
        cmp x2, 8
        b.lo .combine
        ldp q4, q5, [x0], 32
        ldp q6, q7, [x1], 32
        fmul v4.2d, v4.2d, v6.2d
        fmul v5.2d, v5.2d, v7.2d
        fadd v0.2d, v0.2d, v4.2d
        fadd v1.2d, v1.2d, v5.2d
        ldp q4, q5, [x0], 32
        ldp q6, q7, [x1], 32
        fmul v4.2d, v4.2d, v6.2d
        fmul v5.2d, v5.2d, v7.2d
        fadd v2.2d, v2.2d, v4.2d
        fadd v3.2d, v3.2d, v5.2d
        sub x2, x2, 8
        b .v8
    .combine:
        fadd v0.2d, v0.2d, v1.2d
        fadd v2.2d, v2.2d, v3.2d
        fadd v0.2d, v0.2d, v2.2d
    .v2:
        cmp x2, 2
        b.lo .reduce
        ldr q4, [x0], 16
        ldr q5, [x1], 16
        fmul v4.2d, v4.2d, v5.2d
        fadd v0.2d, v0.2d, v4.2d
        sub x2, x2, 2
        b .v2
    .reduce:
        faddp v0.2d, v0.2d, v0.2d
    .s1:
        cbz x2, .done
        ldr d4, [x0]
        ldr d5, [x1]
        fmul d4, d4, d5
        fadd d0, d0, d4
    .done:
        ret

    // dot_fma — FUSED 4-accumulator FMA dot product (single rounding; +0.0 if count == 0)
    dot_fma:
        movi v0.16b, 0
        movi v1.16b, 0
        movi v2.16b, 0
        movi v3.16b, 0
    .v8:
        cmp x2, 8
        b.lo .combine
        ldp q4, q5, [x0], 32
        ldp q6, q7, [x1], 32
        fmla v0.2d, v4.2d, v6.2d
        fmla v1.2d, v5.2d, v7.2d
        ldp q4, q5, [x0], 32
        ldp q6, q7, [x1], 32
        fmla v2.2d, v4.2d, v6.2d
        fmla v3.2d, v5.2d, v7.2d
        sub x2, x2, 8
        b .v8
    .combine:
        fadd v0.2d, v0.2d, v1.2d
        fadd v2.2d, v2.2d, v3.2d
        fadd v0.2d, v0.2d, v2.2d
    .v2:
        cmp x2, 2
        b.lo .reduce
        ldr q4, [x0], 16
        ldr q5, [x1], 16
        fmla v0.2d, v4.2d, v5.2d
        sub x2, x2, 2
        b .v2
    .reduce:
        faddp v0.2d, v0.2d, v0.2d
    .s1:
        cbz x2, .done
        ldr d4, [x0]
        ldr d5, [x1]
        fmadd d0, d4, d5, d0
    .done:
        ret

    // sum — 4-accumulator horizontal sum (+0.0 if count == 0)
    sum:
        movi v0.16b, 0
        movi v1.16b, 0
        movi v2.16b, 0
        movi v3.16b, 0
    .v8:
        cmp x1, 8
        b.lo .combine
        ldp q4, q5, [x0], 32
        fadd v0.2d, v0.2d, v4.2d
        fadd v1.2d, v1.2d, v5.2d
        ldp q4, q5, [x0], 32
        fadd v2.2d, v2.2d, v4.2d
        fadd v3.2d, v3.2d, v5.2d
        sub x1, x1, 8
        b .v8
    .combine:
        fadd v0.2d, v0.2d, v1.2d
        fadd v2.2d, v2.2d, v3.2d
        fadd v0.2d, v0.2d, v2.2d
    .v2:
        cmp x1, 2
        b.lo .reduce
        ldr q4, [x0], 16
        fadd v0.2d, v0.2d, v4.2d
        sub x1, x1, 2
        b .v2
    .reduce:
        faddp v0.2d, v0.2d, v0.2d
    .s1:
        cbz x1, .done
        ldr d4, [x0]
        fadd d0, d0, d4
    .done:
        ret

    // l2_norm — 2-pass max-scaled Euclidean norm (reduces avoidable intermediate overflow/underflow; see docs/simd-spec.md)
    l2_norm:
        cbnz x1, .pass1
        movi v0.16b, 0
        ret
    .pass1:
        mov x2, x0
        mov x3, x1
        movi v0.16b, 0
    .p1_v2:
        cmp x1, 2
        b.lo .p1_red
        ldr q1, [x0], 16
        fabs v1.2d, v1.2d
        fmax v0.2d, v0.2d, v1.2d
        sub x1, x1, 2
        b .p1_v2
    .p1_red:
        ext v1.16b, v0.16b, v0.16b, 8
        fmax d0, d0, d1
    .p1_s1:
        cbz x1, .check_scale
        ldr d1, [x0]
        fabs d1, d1
        fmax d0, d0, d1
    .check_scale:
        fmov x4, d0
        lsl x4, x4, 1
        cbz x4, .ret_zero           // +0.0 / -0.0 -> +0.0
        lsr x5, x4, 53              // 11-bit exponent (0..2047)
        cmp x5, 2047
        b.eq .ret_scale             // +Inf or NaN
        cmp x5, 64                  // < 2^-960 (subnormal / near-underflow)
        b.lo .pass2_div
        // Normal scale fast path: inv = 1.0 / scale
        fmov d7, d0
        fmov d6, 1.0
        fdiv d6, d6, d7
        dup v6.2d, v6.d[0]
        movi v0.16b, 0
        movi v1.16b, 0
        movi v2.16b, 0
        movi v3.16b, 0
    .p2_v8:
        cmp x3, 8
        b.lo .p2_comb
        ldp q4, q5, [x2], 32
        fmul v4.2d, v4.2d, v6.2d
        fmul v5.2d, v5.2d, v6.2d
        fmul v4.2d, v4.2d, v4.2d
        fmul v5.2d, v5.2d, v5.2d
        fadd v0.2d, v0.2d, v4.2d
        fadd v1.2d, v1.2d, v5.2d
        ldp q4, q5, [x2], 32
        fmul v4.2d, v4.2d, v6.2d
        fmul v5.2d, v5.2d, v6.2d
        fmul v4.2d, v4.2d, v4.2d
        fmul v5.2d, v5.2d, v5.2d
        fadd v2.2d, v2.2d, v4.2d
        fadd v3.2d, v3.2d, v5.2d
        sub x3, x3, 8
        b .p2_v8
    .p2_comb:
        fadd v0.2d, v0.2d, v1.2d
        fadd v2.2d, v2.2d, v3.2d
        fadd v0.2d, v0.2d, v2.2d
    .p2_v2:
        cmp x3, 2
        b.lo .p2_red
        ldr q4, [x2], 16
        fmul v4.2d, v4.2d, v6.2d
        fmul v4.2d, v4.2d, v4.2d
        fadd v0.2d, v0.2d, v4.2d
        sub x3, x3, 2
        b .p2_v2
    .p2_red:
        faddp v0.2d, v0.2d, v0.2d
    .p2_s1:
        cbz x3, .finish
        ldr d4, [x2]
        fmul d4, d4, d6
        fmul d4, d4, d4
        fadd d0, d0, d4
        b .finish
    .pass2_div:
        // Subnormal safe path: divide by scale directly
        fmov d7, d0
        dup v6.2d, v7.d[0]
        movi v0.16b, 0
    .pd_v2:
        cmp x3, 2
        b.lo .pd_red
        ldr q4, [x2], 16
        fdiv v4.2d, v4.2d, v6.2d
        fmul v4.2d, v4.2d, v4.2d
        fadd v0.2d, v0.2d, v4.2d
        sub x3, x3, 2
        b .pd_v2
    .pd_red:
        faddp v0.2d, v0.2d, v0.2d
    .pd_s1:
        cbz x3, .finish
        ldr d4, [x2]
        fdiv d4, d4, d7
        fmul d4, d4, d4
        fadd d0, d0, d4
    .finish:
        fsqrt d0, d0
        fmul d0, d0, d7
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
    .v4:
        cmp rcx, 4
        jb .v2
        movupd xmm0, oword [rsi]
        movupd xmm1, oword [rdx]
        addpd xmm0, xmm1
        movupd oword [rdi], xmm0
        movupd xmm0, oword [rsi + 16]
        movupd xmm1, oword [rdx + 16]
        addpd xmm0, xmm1
        movupd oword [rdi + 16], xmm0
        add rdi, 32
        add rsi, 32
        add rdx, 32
        sub rcx, 4
        jmp .v4
    .v2:
        cmp rcx, 2
        jb .s1
        movupd xmm0, oword [rsi]
        movupd xmm1, oword [rdx]
        addpd xmm0, xmm1
        movupd oword [rdi], xmm0
        add rdi, 16
        add rsi, 16
        add rdx, 16
        sub rcx, 2
    .s1:
        test rcx, rcx
        jz .done
        movsd xmm0, qword [rsi]
        addsd xmm0, qword [rdx]
        movsd qword [rdi], xmm0
    .done:
        ret

    // sub — SSE2 elementwise dst[i] = a[i] - b[i]
    if_abi win64_x64
        _sub_sysv:
    else
        sub:
    end
    .v4:
        cmp rcx, 4
        jb .v2
        movupd xmm0, oword [rsi]
        movupd xmm1, oword [rdx]
        subpd xmm0, xmm1
        movupd oword [rdi], xmm0
        movupd xmm0, oword [rsi + 16]
        movupd xmm1, oword [rdx + 16]
        subpd xmm0, xmm1
        movupd oword [rdi + 16], xmm0
        add rdi, 32
        add rsi, 32
        add rdx, 32
        sub rcx, 4
        jmp .v4
    .v2:
        cmp rcx, 2
        jb .s1
        movupd xmm0, oword [rsi]
        movupd xmm1, oword [rdx]
        subpd xmm0, xmm1
        movupd oword [rdi], xmm0
        add rdi, 16
        add rsi, 16
        add rdx, 16
        sub rcx, 2
    .s1:
        test rcx, rcx
        jz .done
        movsd xmm0, qword [rsi]
        subsd xmm0, qword [rdx]
        movsd qword [rdi], xmm0
    .done:
        ret

    // mul — SSE2 elementwise dst[i] = a[i] * b[i]
    if_abi win64_x64
        _mul_sysv:
    else
        mul:
    end
    .v4:
        cmp rcx, 4
        jb .v2
        movupd xmm0, oword [rsi]
        movupd xmm1, oword [rdx]
        mulpd xmm0, xmm1
        movupd oword [rdi], xmm0
        movupd xmm0, oword [rsi + 16]
        movupd xmm1, oword [rdx + 16]
        mulpd xmm0, xmm1
        movupd oword [rdi + 16], xmm0
        add rdi, 32
        add rsi, 32
        add rdx, 32
        sub rcx, 4
        jmp .v4
    .v2:
        cmp rcx, 2
        jb .s1
        movupd xmm0, oword [rsi]
        movupd xmm1, oword [rdx]
        mulpd xmm0, xmm1
        movupd oword [rdi], xmm0
        add rdi, 16
        add rsi, 16
        add rdx, 16
        sub rcx, 2
    .s1:
        test rcx, rcx
        jz .done
        movsd xmm0, qword [rsi]
        mulsd xmm0, qword [rdx]
        movsd qword [rdi], xmm0
    .done:
        ret

    // scale — SSE2 dst[i] = a[i] * alpha
    if_abi win64_x64
        _scale_sysv:
    else
        scale:
    end
        unpcklpd xmm0, xmm0
    .v4:
        cmp rdx, 4
        jb .v2
        movupd xmm1, oword [rsi]
        movupd xmm2, oword [rsi + 16]
        mulpd xmm1, xmm0
        mulpd xmm2, xmm0
        movupd oword [rdi], xmm1
        movupd oword [rdi + 16], xmm2
        add rdi, 32
        add rsi, 32
        sub rdx, 4
        jmp .v4
    .v2:
        cmp rdx, 2
        jb .s1
        movupd xmm1, oword [rsi]
        mulpd xmm1, xmm0
        movupd oword [rdi], xmm1
        add rdi, 16
        add rsi, 16
        sub rdx, 2
    .s1:
        test rdx, rdx
        jz .done
        movsd xmm1, qword [rsi]
        mulsd xmm1, xmm0
        movsd qword [rdi], xmm1
    .done:
        ret

    // axpy — SSE2 NON-FUSED DAXPY (two roundings per term)
    if_abi win64_x64
        _axpy_sysv:
    else
        axpy:
    end
        unpcklpd xmm0, xmm0
    .v4:
        cmp rdx, 4
        jb .v2
        movupd xmm1, oword [rsi]
        movupd xmm2, oword [rsi + 16]
        mulpd xmm1, xmm0
        mulpd xmm2, xmm0
        movupd xmm3, oword [rdi]
        movupd xmm4, oword [rdi + 16]
        addpd xmm3, xmm1
        addpd xmm4, xmm2
        movupd oword [rdi], xmm3
        movupd oword [rdi + 16], xmm4
        add rdi, 32
        add rsi, 32
        sub rdx, 4
        jmp .v4
    .v2:
        cmp rdx, 2
        jb .s1
        movupd xmm1, oword [rsi]
        mulpd xmm1, xmm0
        addpd xmm1, oword [rdi]
        movupd oword [rdi], xmm1
        add rdi, 16
        add rsi, 16
        sub rdx, 2
    .s1:
        test rdx, rdx
        jz .done
        movsd xmm1, qword [rsi]
        mulsd xmm1, xmm0
        addsd xmm1, qword [rdi]
        movsd qword [rdi], xmm1
    .done:
        ret

    // dot — SSE2 NON-FUSED 4-accumulator dot product (+0.0 if count == 0)
    if_abi win64_x64
        _dot_sysv:
    else
        dot:
    end
        xorpd xmm0, xmm0
        xorpd xmm1, xmm1
        xorpd xmm2, xmm2
        xorpd xmm3, xmm3
    .v8:
        cmp rdx, 8
        jb .combine
        movupd xmm4, oword [rdi]
        movupd xmm5, oword [rdi + 16]
        movupd xmm6, oword [rdi + 32]
        movupd xmm7, oword [rdi + 48]
        mulpd xmm4, oword [rsi]
        mulpd xmm5, oword [rsi + 16]
        mulpd xmm6, oword [rsi + 32]
        mulpd xmm7, oword [rsi + 48]
        addpd xmm0, xmm4
        addpd xmm1, xmm5
        addpd xmm2, xmm6
        addpd xmm3, xmm7
        add rdi, 64
        add rsi, 64
        sub rdx, 8
        jmp .v8
    .combine:
        addpd xmm0, xmm1
        addpd xmm2, xmm3
        addpd xmm0, xmm2
    .v2:
        cmp rdx, 2
        jb .reduce
        movupd xmm4, oword [rdi]
        mulpd xmm4, oword [rsi]
        addpd xmm0, xmm4
        add rdi, 16
        add rsi, 16
        sub rdx, 2
        jmp .v2
    .reduce:
        movapd xmm4, xmm0
        unpckhpd xmm4, xmm4
        addsd xmm0, xmm4
    .s1:
        test rdx, rdx
        jz .done
        movsd xmm4, qword [rdi]
        mulsd xmm4, qword [rsi]
        addsd xmm0, xmm4
    .done:
        ret

    // sum — SSE2 4-accumulator horizontal sum (+0.0 if count == 0)
    if_abi win64_x64
        _sum_sysv:
    else
        sum:
    end
        xorpd xmm0, xmm0
        xorpd xmm1, xmm1
        xorpd xmm2, xmm2
        xorpd xmm3, xmm3
    .v8:
        cmp rsi, 8
        jb .combine
        addpd xmm0, oword [rdi]
        addpd xmm1, oword [rdi + 16]
        addpd xmm2, oword [rdi + 32]
        addpd xmm3, oword [rdi + 48]
        add rdi, 64
        sub rsi, 8
        jmp .v8
    .combine:
        addpd xmm0, xmm1
        addpd xmm2, xmm3
        addpd xmm0, xmm2
    .v2:
        cmp rsi, 2
        jb .reduce
        addpd xmm0, oword [rdi]
        add rdi, 16
        sub rsi, 2
        jmp .v2
    .reduce:
        movapd xmm4, xmm0
        unpckhpd xmm4, xmm4
        addsd xmm0, xmm4
    .s1:
        test rsi, rsi
        jz .done
        addsd xmm0, qword [rdi]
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
        xorpd xmm0, xmm0
        ret
    .pass1:
        mov rdx, rdi
        mov r8, rsi
        pcmpeqd xmm6, xmm6
        psrlq xmm6, 1               // 0x7FFFFFFFFFFFFFFF abs mask
        xorpd xmm0, xmm0
    .p1_v2:
        cmp rsi, 2
        jb .p1_red
        movupd xmm1, oword [rdi]
        andpd xmm1, xmm6
        movapd xmm2, xmm0
        cmppd xmm2, xmm1, 3
        maxpd xmm0, xmm1
        orpd xmm0, xmm2
        add rdi, 16
        sub rsi, 2
        jmp .p1_v2
    .p1_red:
        movapd xmm1, xmm0
        unpckhpd xmm1, xmm1
        movapd xmm2, xmm0
        cmpsd xmm2, xmm1, 3
        maxsd xmm0, xmm1
        orpd xmm0, xmm2
    .p1_s1:
        test rsi, rsi
        jz .check_scale
        movsd xmm1, qword [rdi]
        andpd xmm1, xmm6
        movapd xmm2, xmm0
        cmpsd xmm2, xmm1, 3
        maxsd xmm0, xmm1
        orpd xmm0, xmm2
    .check_scale:
        movq rax, xmm0
        shl rax, 1
        jz .ret_zero
        shr rax, 53
        cmp eax, 2047
        je .ret_scale               // +Inf or NaN
        cmp eax, 64                 // < 2^-960
        jb .pass2_div
        // Normal scale fast path
        movapd xmm7, xmm0
        mov rax, 0x3ff0000000000000 // 1.0
        movq xmm6, rax
        divsd xmm6, xmm7
        unpcklpd xmm6, xmm6
        xorpd xmm0, xmm0
        xorpd xmm1, xmm1
        xorpd xmm2, xmm2
        xorpd xmm3, xmm3
    .p2_v8:
        cmp r8, 8
        jb .p2_comb
        movupd xmm4, oword [rdx]
        movupd xmm5, oword [rdx + 16]
        mulpd xmm4, xmm6
        mulpd xmm5, xmm6
        mulpd xmm4, xmm4
        mulpd xmm5, xmm5
        addpd xmm0, xmm4
        addpd xmm1, xmm5
        movupd xmm4, oword [rdx + 32]
        movupd xmm5, oword [rdx + 48]
        mulpd xmm4, xmm6
        mulpd xmm5, xmm6
        mulpd xmm4, xmm4
        mulpd xmm5, xmm5
        addpd xmm2, xmm4
        addpd xmm3, xmm5
        add rdx, 64
        sub r8, 8
        jmp .p2_v8
    .p2_comb:
        addpd xmm0, xmm1
        addpd xmm2, xmm3
        addpd xmm0, xmm2
    .p2_v2:
        cmp r8, 2
        jb .p2_red
        movupd xmm4, oword [rdx]
        mulpd xmm4, xmm6
        mulpd xmm4, xmm4
        addpd xmm0, xmm4
        add rdx, 16
        sub r8, 2
        jmp .p2_v2
    .p2_red:
        movapd xmm4, xmm0
        unpckhpd xmm4, xmm4
        addsd xmm0, xmm4
    .p2_s1:
        test r8, r8
        jz .finish
        movsd xmm4, qword [rdx]
        mulsd xmm4, xmm6
        mulsd xmm4, xmm4
        addsd xmm0, xmm4
        jmp .finish
    .pass2_div:
        // Subnormal safe path: divide by scale directly
        movapd xmm7, xmm0
        movapd xmm6, xmm0
        unpcklpd xmm6, xmm6
        xorpd xmm0, xmm0
    .pd_v2:
        cmp r8, 2
        jb .pd_red
        movupd xmm4, oword [rdx]
        divpd xmm4, xmm6
        mulpd xmm4, xmm4
        addpd xmm0, xmm4
        add rdx, 16
        sub r8, 2
        jmp .pd_v2
    .pd_red:
        movapd xmm4, xmm0
        unpckhpd xmm4, xmm4
        addsd xmm0, xmm4
    .pd_s1:
        test r8, r8
        jz .finish
        movsd xmm4, qword [rdx]
        divsd xmm4, xmm7
        mulsd xmm4, xmm4
        addsd xmm0, xmm4
    .finish:
        sqrtsd xmm0, xmm0
        mulsd xmm0, xmm7
        ret
    .ret_zero:
        xorpd xmm0, xmm0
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
    // add_avx2 — AVX2 (no FMA3) 8-double/iter dst[i] = a[i] + b[i]
    if_abi win64_x64
        _add_avx2_sysv:
    else
        add_avx2:
    end
    .v8:
        cmp rcx, 8
        jb .v4
        vmovupd ymm0, ymmword [rsi]
        vmovupd ymm1, ymmword [rsi + 32]
        vaddpd ymm0, ymm0, ymmword [rdx]
        vaddpd ymm1, ymm1, ymmword [rdx + 32]
        vmovupd ymmword [rdi], ymm0
        vmovupd ymmword [rdi + 32], ymm1
        add rdi, 64
        add rsi, 64
        add rdx, 64
        sub rcx, 8
        jmp .v8
    .v4:
        cmp rcx, 4
        jb .s1
        vmovupd ymm0, ymmword [rsi]
        vaddpd ymm0, ymm0, ymmword [rdx]
        vmovupd ymmword [rdi], ymm0
        add rdi, 32
        add rsi, 32
        add rdx, 32
        sub rcx, 4
    .s1:
        test rcx, rcx
        jz .done
        vmovsd xmm0, qword [rsi]
        vaddsd xmm0, xmm0, qword [rdx]
        vmovsd qword [rdi], xmm0
        add rdi, 8
        add rsi, 8
        add rdx, 8
        sub rcx, 1
        jmp .s1
    .done:
        vzeroupper
        ret

    // sub_avx2 — AVX2 (no FMA3) 8-double/iter dst[i] = a[i] - b[i]
    if_abi win64_x64
        _sub_avx2_sysv:
    else
        sub_avx2:
    end
    .v8:
        cmp rcx, 8
        jb .v4
        vmovupd ymm0, ymmword [rsi]
        vmovupd ymm1, ymmword [rsi + 32]
        vsubpd ymm0, ymm0, ymmword [rdx]
        vsubpd ymm1, ymm1, ymmword [rdx + 32]
        vmovupd ymmword [rdi], ymm0
        vmovupd ymmword [rdi + 32], ymm1
        add rdi, 64
        add rsi, 64
        add rdx, 64
        sub rcx, 8
        jmp .v8
    .v4:
        cmp rcx, 4
        jb .s1
        vmovupd ymm0, ymmword [rsi]
        vsubpd ymm0, ymm0, ymmword [rdx]
        vmovupd ymmword [rdi], ymm0
        add rdi, 32
        add rsi, 32
        add rdx, 32
        sub rcx, 4
    .s1:
        test rcx, rcx
        jz .done
        vmovsd xmm0, qword [rsi]
        vsubsd xmm0, xmm0, qword [rdx]
        vmovsd qword [rdi], xmm0
        add rdi, 8
        add rsi, 8
        add rdx, 8
        sub rcx, 1
        jmp .s1
    .done:
        vzeroupper
        ret

    // mul_avx2 — AVX2 (no FMA3) 8-double/iter dst[i] = a[i] * b[i]
    if_abi win64_x64
        _mul_avx2_sysv:
    else
        mul_avx2:
    end
    .v8:
        cmp rcx, 8
        jb .v4
        vmovupd ymm0, ymmword [rsi]
        vmovupd ymm1, ymmword [rsi + 32]
        vmulpd ymm0, ymm0, ymmword [rdx]
        vmulpd ymm1, ymm1, ymmword [rdx + 32]
        vmovupd ymmword [rdi], ymm0
        vmovupd ymmword [rdi + 32], ymm1
        add rdi, 64
        add rsi, 64
        add rdx, 64
        sub rcx, 8
        jmp .v8
    .v4:
        cmp rcx, 4
        jb .s1
        vmovupd ymm0, ymmword [rsi]
        vmulpd ymm0, ymm0, ymmword [rdx]
        vmovupd ymmword [rdi], ymm0
        add rdi, 32
        add rsi, 32
        add rdx, 32
        sub rcx, 4
    .s1:
        test rcx, rcx
        jz .done
        vmovsd xmm0, qword [rsi]
        vmulsd xmm0, xmm0, qword [rdx]
        vmovsd qword [rdi], xmm0
        add rdi, 8
        add rsi, 8
        add rdx, 8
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
        vbroadcastsd ymm0, xmm0
    .v8:
        cmp rdx, 8
        jb .v4
        vmulpd ymm1, ymm0, ymmword [rsi]
        vmulpd ymm2, ymm0, ymmword [rsi + 32]
        vmovupd ymmword [rdi], ymm1
        vmovupd ymmword [rdi + 32], ymm2
        add rdi, 64
        add rsi, 64
        sub rdx, 8
        jmp .v8
    .v4:
        cmp rdx, 4
        jb .s1
        vmulpd ymm1, ymm0, ymmword [rsi]
        vmovupd ymmword [rdi], ymm1
        add rdi, 32
        add rsi, 32
        sub rdx, 4
    .s1:
        test rdx, rdx
        jz .done
        vmulsd xmm1, xmm0, qword [rsi]
        vmovsd qword [rdi], xmm1
        add rdi, 8
        add rsi, 8
        sub rdx, 1
        jmp .s1
    .done:
        vzeroupper
        ret

    // axpy_avx2 — AVX2 NON-FUSED DAXPY (no FMA3 required; two roundings per term)
    if_abi win64_x64
        _axpy_avx2_sysv:
    else
        axpy_avx2:
    end
        vbroadcastsd ymm0, xmm0
    .v8:
        cmp rdx, 8
        jb .v4
        vmulpd ymm1, ymm0, ymmword [rsi]
        vmulpd ymm2, ymm0, ymmword [rsi + 32]
        vaddpd ymm3, ymm1, ymmword [rdi]
        vaddpd ymm4, ymm2, ymmword [rdi + 32]
        vmovupd ymmword [rdi], ymm3
        vmovupd ymmword [rdi + 32], ymm4
        add rdi, 64
        add rsi, 64
        sub rdx, 8
        jmp .v8
    .v4:
        cmp rdx, 4
        jb .s1
        vmulpd ymm1, ymm0, ymmword [rsi]
        vaddpd ymm3, ymm1, ymmword [rdi]
        vmovupd ymmword [rdi], ymm3
        add rdi, 32
        add rsi, 32
        sub rdx, 4
    .s1:
        test rdx, rdx
        jz .done
        vmulsd xmm1, xmm0, qword [rsi]
        vaddsd xmm3, xmm1, qword [rdi]
        vmovsd qword [rdi], xmm3
        add rdi, 8
        add rsi, 8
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
        vxorpd ymm0, ymm0, ymm0
        vxorpd ymm1, ymm1, ymm1
        vxorpd ymm2, ymm2, ymm2
        vxorpd ymm3, ymm3, ymm3
    .v16:
        cmp rdx, 16
        jb .combine
        vmovupd ymm4, ymmword [rdi]
        vmovupd ymm5, ymmword [rdi + 32]
        vmovupd ymm6, ymmword [rdi + 64]
        vmovupd ymm7, ymmword [rdi + 96]
        vmulpd ymm4, ymm4, ymmword [rsi]
        vmulpd ymm5, ymm5, ymmword [rsi + 32]
        vmulpd ymm6, ymm6, ymmword [rsi + 64]
        vmulpd ymm7, ymm7, ymmword [rsi + 96]
        vaddpd ymm0, ymm0, ymm4
        vaddpd ymm1, ymm1, ymm5
        vaddpd ymm2, ymm2, ymm6
        vaddpd ymm3, ymm3, ymm7
        add rdi, 128
        add rsi, 128
        sub rdx, 16
        jmp .v16
    .combine:
        vaddpd ymm0, ymm0, ymm1
        vaddpd ymm2, ymm2, ymm3
        vaddpd ymm0, ymm0, ymm2
    .v4:
        cmp rdx, 4
        jb .reduce
        vmovupd ymm4, ymmword [rdi]
        vmulpd ymm4, ymm4, ymmword [rsi]
        vaddpd ymm0, ymm0, ymm4
        add rdi, 32
        add rsi, 32
        sub rdx, 4
        jmp .v4
    .reduce:
        vextractf128 xmm4, ymm0, 1
        vaddpd xmm0, xmm0, xmm4
        vunpckhpd xmm4, xmm0, xmm0
        vaddsd xmm0, xmm0, xmm4
    .s1:
        test rdx, rdx
        jz .done
        vmovsd xmm4, qword [rdi]
        vmulsd xmm4, xmm4, qword [rsi]
        vaddsd xmm0, xmm0, xmm4
        add rdi, 8
        add rsi, 8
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
        vxorpd ymm0, ymm0, ymm0
        vxorpd ymm1, ymm1, ymm1
        vxorpd ymm2, ymm2, ymm2
        vxorpd ymm3, ymm3, ymm3
    .v16:
        cmp rsi, 16
        jb .combine
        vaddpd ymm0, ymm0, ymmword [rdi]
        vaddpd ymm1, ymm1, ymmword [rdi + 32]
        vaddpd ymm2, ymm2, ymmword [rdi + 64]
        vaddpd ymm3, ymm3, ymmword [rdi + 96]
        add rdi, 128
        sub rsi, 16
        jmp .v16
    .combine:
        vaddpd ymm0, ymm0, ymm1
        vaddpd ymm2, ymm2, ymm3
        vaddpd ymm0, ymm0, ymm2
    .v4:
        cmp rsi, 4
        jb .reduce
        vaddpd ymm0, ymm0, ymmword [rdi]
        add rdi, 32
        sub rsi, 4
        jmp .v4
    .reduce:
        vextractf128 xmm4, ymm0, 1
        vaddpd xmm0, xmm0, xmm4
        vunpckhpd xmm4, xmm0, xmm0
        vaddsd xmm0, xmm0, xmm4
    .s1:
        test rsi, rsi
        jz .done
        vaddsd xmm0, xmm0, qword [rdi]
        add rdi, 8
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
    // axpy_fma — FUSED AVX2 + FMA3 DAXPY (single rounding per term)
    if_abi win64_x64
        _axpy_fma_sysv:
    else
        axpy_fma:
    end
        vbroadcastsd ymm0, xmm0
    .v8:
        cmp rdx, 8
        jb .v4
        vmovupd ymm1, ymmword [rdi]
        vmovupd ymm2, ymmword [rdi + 32]
        vmovupd ymm3, ymmword [rsi]
        vmovupd ymm4, ymmword [rsi + 32]
        vfmadd231pd ymm1, ymm3, ymm0
        vfmadd231pd ymm2, ymm4, ymm0
        vmovupd ymmword [rdi], ymm1
        vmovupd ymmword [rdi + 32], ymm2
        add rdi, 64
        add rsi, 64
        sub rdx, 8
        jmp .v8
    .v4:
        cmp rdx, 4
        jb .s1
        vmovupd ymm1, ymmword [rdi]
        vmovupd ymm3, ymmword [rsi]
        vfmadd231pd ymm1, ymm3, ymm0
        vmovupd ymmword [rdi], ymm1
        add rdi, 32
        add rsi, 32
        sub rdx, 4
    .s1:
        test rdx, rdx
        jz .done
        vmovsd xmm1, qword [rdi]
        vmovsd xmm3, qword [rsi]
        vfmadd231sd xmm1, xmm3, xmm0
        vmovsd qword [rdi], xmm1
        add rdi, 8
        add rsi, 8
        sub rdx, 1
        jmp .s1
    .done:
        vzeroupper
        ret

    // dot_fma — FUSED AVX2 + FMA3 16-double/iter 4-accumulator dot product (single rounding)
    if_abi win64_x64
        _dot_fma_sysv:
    else
        dot_fma:
    end
        vxorpd ymm0, ymm0, ymm0
        vxorpd ymm1, ymm1, ymm1
        vxorpd ymm2, ymm2, ymm2
        vxorpd ymm3, ymm3, ymm3
    .v16:
        cmp rdx, 16
        jb .combine
        vmovupd ymm4, ymmword [rdi]
        vmovupd ymm5, ymmword [rdi + 32]
        vmovupd ymm6, ymmword [rdi + 64]
        vmovupd ymm7, ymmword [rdi + 96]
        vfmadd231pd ymm0, ymm4, ymmword [rsi]
        vfmadd231pd ymm1, ymm5, ymmword [rsi + 32]
        vfmadd231pd ymm2, ymm6, ymmword [rsi + 64]
        vfmadd231pd ymm3, ymm7, ymmword [rsi + 96]
        add rdi, 128
        add rsi, 128
        sub rdx, 16
        jmp .v16
    .combine:
        vaddpd ymm0, ymm0, ymm1
        vaddpd ymm2, ymm2, ymm3
        vaddpd ymm0, ymm0, ymm2
    .v4:
        cmp rdx, 4
        jb .reduce
        vmovupd ymm4, ymmword [rdi]
        vfmadd231pd ymm0, ymm4, ymmword [rsi]
        add rdi, 32
        add rsi, 32
        sub rdx, 4
        jmp .v4
    .reduce:
        vextractf128 xmm4, ymm0, 1
        vaddpd xmm0, xmm0, xmm4
        vunpckhpd xmm4, xmm0, xmm0
        vaddsd xmm0, xmm0, xmm4
    .s1:
        test rdx, rdx
        jz .done
        vmovsd xmm4, qword [rdi]
        vfmadd231sd xmm0, xmm4, qword [rsi]
        add rdi, 8
        add rsi, 8
        sub rdx, 1
        jmp .s1
    .done:
        vzeroupper
        ret
end
else
    assert 0
end
