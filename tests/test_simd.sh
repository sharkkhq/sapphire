#!/usr/bin/env bash
set -euo pipefail

KYOGRE="./kyogre"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

CLANG="clang"
if ! clang -x c -c /dev/null -o "$TMP/probe.o" 2>/dev/null; then
    CLANG="clang --no-default-config"
fi
rm -f "$TMP/probe.o"

echo "=== Floating-Point & SIMD Verification Suite ==="

# ----------------------------------------------------------------------------
# 1. AArch64 128-instruction Scalar FP + NEON Oracle vs GNU as & Disasm Round-Trip
# ----------------------------------------------------------------------------
cat > "$TMP/a64_fp_neon.asm" << 'EOF'
entry:
	ldr b0, [x0, 1]
	str b1, [x0, 2]
	ldr h2, [x0, 4]
	str h3, [x0, 6]
	ldr s4, [x0, 8]
	str s5, [x0, 12]
	ldr d6, [x0, 16]
	str d7, [x0, 24]
	ldr q8, [x0, 32]
	str q9, [x0, 48]
	ldur d0, [x0, -8]
	stur q1, [x0, -16]
	ldr d2, [x0, 8]!
	str s3, [x0], 4
	ldr q4, [x0, x1, lsl 4]
	ldp d0, d1, [sp, 16]
	stp d8, d9, [sp, -32]!
	ldp q0, q1, [x0], 32
	stp s0, s1, [x0, 8]
	ld1 {v0.16b}, [x0]
	st1 {v0.4s, v1.4s}, [x0], 32
	ld1 {v2.2d, v3.2d, v4.2d}, [x0], x1
	fadd s0, s1, s2
	fsub d3, d4, d5
	fmul s6, s7, s8
	fdiv d9, d10, d11
	fmax s0, s1, s2
	fmin d0, d1, d2
	fmaxnm s0, s1, s2
	fminnm d0, d1, d2
	fmadd d0, d1, d2, d3
	fmsub s0, s1, s2, s3
	fnmadd d4, d5, d6, d7
	fnmsub s4, s5, s6, s7
	fmov s0, s1
	fabs d2, d3
	fneg s4, s5
	fsqrt d6, d7
	frintn d0, d1
	frintp s0, s1
	frintm d2, d3
	frintz s2, s3
	fcvt d0, s1
	fcvt s2, d3
	fcmp d0, d1
	fcmp s0, 0.0
	fcmpe d2, d3
	fcsel d0, d1, d2, gt
	fmov w0, s0
	fmov s1, w1
	fmov x0, d0
	fmov d1, x1
	fmov d0, 1.5
	fmov s1, -2.0
	scvtf d0, x0
	ucvtf s1, w1
	fcvtzs x2, d0
	fcvtzu w3, s1
	mov v0.16b, v1.16b
	add v0.4s, v1.4s, v2.4s
	sub v3.2d, v4.2d, v5.2d
	mul v6.4s, v7.4s, v8.4s
	mla v0.8h, v1.8h, v2.8h
	mls v0.4s, v1.4s, v2.4s
	sqadd v0.16b, v1.16b, v2.16b
	uqsub v0.8h, v1.8h, v2.8h
	smax v0.4s, v1.4s, v2.4s
	umin v0.16b, v1.16b, v2.16b
	cmeq v0.16b, v1.16b, v2.16b
	cmgt v0.4s, v1.4s, v2.4s
	cmhi v0.16b, v1.16b, v2.16b
	cmtst v0.4s, v1.4s, v2.4s
	and v0.16b, v1.16b, v2.16b
	orr v0.16b, v1.16b, v2.16b
	eor v0.16b, v1.16b, v2.16b
	bic v0.16b, v1.16b, v2.16b
	bsl v0.16b, v1.16b, v2.16b
	fadd v0.4s, v1.4s, v2.4s
	fsub v0.2d, v1.2d, v2.2d
	fmul v0.4s, v1.4s, v2.4s
	fdiv v0.2d, v1.2d, v2.2d
	fmla v0.4s, v1.4s, v2.4s
	fmls v0.2d, v1.2d, v2.2d
	fmla v0.4s, v1.4s, v2.s[3]
	fmul v0.2d, v1.2d, v2.d[1]
	fmax v0.4s, v1.4s, v2.4s
	fmin v0.2d, v1.2d, v2.2d
	fcmeq v0.4s, v1.4s, v2.4s
	fcmgt v0.4s, v1.4s, v2.4s
	faddp v0.4s, v1.4s, v2.4s
	addp v0.4s, v1.4s, v2.4s
	not v0.16b, v1.16b
	cnt v0.16b, v1.16b
	abs v0.4s, v1.4s
	neg v0.2d, v1.2d
	rev64 v0.16b, v1.16b
	rev32 v0.8h, v1.8h
	rev16 v0.16b, v1.16b
	fabs v0.4s, v1.4s
	fneg v0.2d, v1.2d
	fsqrt v0.4s, v1.4s
	scvtf v0.4s, v1.4s
	fcvtzs v0.4s, v1.4s
	cmeq v0.16b, v1.16b, 0
	cmlt v0.4s, v1.4s, 0
	shl v0.4s, v1.4s, 5
	sshr v0.4s, v1.4s, 3
	ushr v0.2d, v1.2d, 7
	addv b0, v1.16b
	addv s0, v1.4s
	umaxv b0, v1.16b
	uzp1 v0.4s, v1.4s, v2.4s
	zip1 v0.16b, v1.16b, v2.16b
	trn2 v0.2d, v1.2d, v2.2d
	ext v0.16b, v1.16b, v2.16b, 4
	tbl v0.16b, {v1.16b}, v2.16b
	dup v0.4s, w0
	dup v0.2d, x0
	dup v0.4s, v1.s[2]
	ins v0.s[1], w3
	ins v0.d[1], v2.d[0]
	umov w0, v1.b[5]
	umov x0, v1.d[1]
	smov x0, v1.h[3]
	movi v0.16b, 0x2a
	movi v1.4s, 0x01
	movi v2.2d, 0
	ret
EOF

"$KYOGRE" as --arch aarch64 "$TMP/a64_fp_neon.asm" -o "$TMP/a64_our.bin"
as "$TMP/a64_fp_neon.asm" -o "$TMP/a64_gas.o"
objcopy -O binary -j .text "$TMP/a64_gas.o" "$TMP/a64_gas.bin"
cmp "$TMP/a64_our.bin" "$TMP/a64_gas.bin"
"$KYOGRE" dis --arch aarch64 --source "$TMP/a64_our.bin" -o "$TMP/a64_dis.asm"
"$KYOGRE" as --arch aarch64 "$TMP/a64_dis.asm" -o "$TMP/a64_rt.bin"
cmp "$TMP/a64_our.bin" "$TMP/a64_rt.bin"
echo "PASS: AArch64 128 FP/NEON instructions match GNU as BYTE-FOR-BYTE and round-trip via dis!"

# ----------------------------------------------------------------------------
# 2. x86-64 123-instruction SSE2..SSE4.1 + AVX/AVX2/FMA3 Oracle vs Clang & Round-Trip
# ----------------------------------------------------------------------------
cat > "$TMP/x64_simd.asm" << 'EOF'
bits 64
entry:
	movaps xmm0, xmm1
	movapd xmm2, [rdi]
	movups [rsi], xmm3
	movupd xmm4, xmm5
	movdqa xmm8, [rdi + 16]
	movdqu [rsi + 32], xmm15
	movss xmm0, [rdi]
	movsd [rsi], xmm1
	addps xmm0, xmm1
	subpd xmm2, xmm3
	mulps xmm4, xmm5
	divpd xmm6, xmm7
	minps xmm8, xmm9
	maxsd xmm10, xmm11
	sqrtps xmm0, xmm1
	sqrtsd xmm2, xmm3
	xorps xmm0, xmm0
	andpd xmm1, xmm2
	andnps xmm3, xmm4
	orpd xmm5, xmm6
	ucomiss xmm0, xmm1
	comisd xmm2, xmm3
	cmpps xmm0, xmm1, 2
	shufps xmm0, xmm1, 0x4e
	unpcklps xmm0, xmm1
	unpckhpd xmm2, xmm3
	haddps xmm0, xmm1
	roundsd xmm0, xmm1, 3
	blendps xmm0, xmm1, 5
	dpps xmm0, xmm1, 0xf1
	cvtss2sd xmm0, xmm1
	cvtsd2ss xmm2, xmm3
	cvtdq2ps xmm0, xmm1
	cvttps2dq xmm2, xmm3
	cvtsi2sd xmm0, rax
	cvtsi2ss xmm1, ecx
	cvttsd2si rax, xmm0
	cvtss2si edx, xmm1
	paddb xmm0, xmm1
	paddd xmm2, xmm3
	paddq xmm4, xmm5
	psubw xmm6, xmm7
	pmullw xmm0, xmm1
	pmulld xmm2, xmm3
	pmuludq xmm4, xmm5
	pand xmm0, xmm1
	pandn xmm2, xmm3
	por xmm4, xmm5
	pxor xmm6, xmm7
	pcmpeqb xmm0, xmm1
	pcmpeqq xmm2, xmm3
	pcmpgtd xmm4, xmm5
	pcmpgtq xmm6, xmm7
	pminub xmm0, xmm1
	pmaxsd xmm2, xmm3
	pabsd xmm0, xmm1
	pshufb xmm0, xmm1
	ptest xmm0, xmm1
	punpcklbw xmm0, xmm1
	packuswb xmm2, xmm3
	pshufd xmm0, xmm1, 0x1b
	palignr xmm0, xmm1, 4
	pblendw xmm0, xmm1, 0xaa
	pslld xmm0, 3
	psrlq xmm1, 7
	psrad xmm2, 2
	pslldq xmm3, 4
	psrldq xmm4, 8
	psllw xmm5, xmm6
	pmovmskb eax, xmm0
	movmskps ecx, xmm1
	pextrb eax, xmm0, 5
	pextrq rdx, xmm1, 1
	pinsrd xmm0, eax, 2
	pinsrq xmm1, rdx, 1
	movd xmm0, eax
	movq xmm1, rax
	movq rax, xmm1
	vmovaps ymm0, ymm1
	vmovups ymm2, [rdi]
	vmovdqu [rsi], ymm15
	vmovss xmm0, xmm1, xmm2
	vaddps ymm0, ymm1, ymm2
	vsubpd ymm3, ymm4, ymm5
	vmulps ymm8, ymm9, ymm10
	vdivsd xmm0, xmm1, xmm2
	vsqrtpd ymm0, ymm1
	vxorps ymm0, ymm0, ymm0
	vandpd ymm1, ymm2, ymm3
	vcmpps ymm0, ymm1, ymm2, 1
	vshufps ymm0, ymm1, ymm2, 0xe4
	vroundps ymm0, ymm1, 0
	vcvtss2sd xmm0, xmm1, xmm2
	vcvtsi2sd xmm0, xmm1, rax
	vcvttsd2si rcx, xmm0
	vpaddd ymm0, ymm1, ymm2
	vpsubq ymm3, ymm4, ymm5
	vpmulld ymm6, ymm7, ymm8
	vpxor ymm0, ymm0, ymm0
	vpcmpeqb ymm0, ymm1, ymm2
	vpcmpgtq ymm3, ymm4, ymm5
	vpminsd ymm0, ymm1, ymm2
	vpabsd ymm0, ymm1
	vpshufb ymm0, ymm1, ymm2
	vpshufd ymm0, ymm1, 0x1b
	vpslld ymm0, ymm1, 4
	vpsrlq ymm2, ymm3, 8
	vpsrldq ymm4, ymm5, 4
	vpmovmskb eax, ymm0
	vbroadcastss ymm0, xmm1
	vbroadcastsd ymm2, [rdi]
	vpbroadcastd ymm3, xmm4
	vpermq ymm0, ymm1, 0x4e
	vpermd ymm0, ymm1, ymm2
	vperm2i128 ymm0, ymm1, ymm2, 0x21
	vinserti128 ymm0, ymm1, xmm2, 1
	vextracti128 xmm0, ymm1, 1
	vfmadd231ps ymm0, ymm1, ymm2
	vfmadd213pd ymm3, ymm4, ymm5
	vfmsub132ss xmm0, xmm1, xmm2
	vfnmadd231sd xmm3, xmm4, xmm5
	vfnmsub213ps ymm8, ymm9, ymm10
	vzeroupper
	ret
EOF

"$KYOGRE" as --arch x86 "$TMP/x64_simd.asm" -o "$TMP/x64_our.bin"
{ echo ".intel_syntax noprefix"; echo ".text"; sed "s/^bits 64//" "$TMP/x64_simd.asm"; } > "$TMP/x64_clang.s"
$CLANG --target=x86_64-linux-gnu -c "$TMP/x64_clang.s" -o "$TMP/x64_clang.o"
objcopy -O binary -j .text "$TMP/x64_clang.o" "$TMP/x64_clang.bin"
cmp "$TMP/x64_our.bin" "$TMP/x64_clang.bin"
"$KYOGRE" dis --arch x86 --bits 64 --source "$TMP/x64_our.bin" -o "$TMP/x64_dis.asm"
"$KYOGRE" as --arch x86 "$TMP/x64_dis.asm" -o "$TMP/x64_rt.bin"
cmp "$TMP/x64_our.bin" "$TMP/x64_rt.bin"
echo "PASS: x86-64 123 SSE2..SSE4.1/AVX/AVX2/FMA3 instructions match clang BYTE-FOR-BYTE and round-trip via dis!"

# ----------------------------------------------------------------------------
# 3. Native AArch64 ELF64 .o Real FP & NEON Kernels Linked & Executed from C
# ----------------------------------------------------------------------------
cat > "$TMP/neon_kernels.asm" << 'EOF'
export dot_f32_neon, function
export count_byte_neon, function
export hypot_scaled_f64, function
export add_vec4_const, function

region rodata, alloc, align=16
vec4_bias:
	f32 10.0, 20.0, 30.0, 40.0
scale_const:
	f64 2.5
offset_const:
	f64 1.25
end

region text, alloc, exec, align=16
// float dot_f32_neon(const float *a, const float *b, size_t n)
dot_f32_neon:
	movi v0.4s, 0
.vec_loop:
	cmp x2, 4
	b.lo .scalar_tail
	ld1 {v1.4s}, [x0], 16
	ld1 {v2.4s}, [x1], 16
	fmla v0.4s, v1.4s, v2.4s
	sub x2, x2, 4
	b .vec_loop
.scalar_tail:
	faddp v0.4s, v0.4s, v0.4s
	faddp v0.4s, v0.4s, v0.4s
.s_loop:
	cbz x2, .done
	ldr s1, [x0], 4
	ldr s2, [x1], 4
	fmadd s0, s1, s2, s0
	sub x2, x2, 1
	b .s_loop
.done:
	ret

// uint64_t count_byte_neon(const uint8_t *buf, size_t n, uint8_t needle)
count_byte_neon:
	mov x3, 0
	dup v1.16b, w2
	movi v3.16b, 1
.vloop:
	cmp x1, 16
	b.lo .tail
	ld1 {v0.16b}, [x0], 16
	cmeq v0.16b, v0.16b, v1.16b
	and v0.16b, v0.16b, v3.16b
	addv b2, v0.16b
	umov w4, v2.b[0]
	add x3, x3, x4
	sub x1, x1, 16
	b .vloop
.tail:
	cbz x1, .ret
	ldrb w4, [x0], 1
	cmp w4, w2
	b.ne .next
	add x3, x3, 1
.next:
	sub x1, x1, 1
	b .tail
.ret:
	mov x0, x3
	ret

// double hypot_scaled_f64(double a, double b)
// Computes sqrt(a*a + b*b) * 2.5 + 1.25 while using & explicitly saving callee-saved d8, d9!
hypot_scaled_f64:
	frame save d8, d9
		fmul d8, d0, d0
		fmadd d8, d1, d1, d8
		fsqrt d8, d8
		adrp x0, scale_const
		ldr d9, [x0, lo12(scale_const)]
		adrp x1, offset_const
		ldr d2, [x1, lo12(offset_const)]
		fmadd d0, d8, d9, d2
	end
	ret

// void add_vec4_const(float *out, const float *in) -> out[0..3] = in[0..3] + {10,20,30,40}
// Exercises R_AARCH64_LDST128_ABS_LO12_NC via `ldr q1, [x2, lo12(vec4_bias)]`!
add_vec4_const:
	ldr q0, [x1]
	adrp x2, vec4_bias
	ldr q1, [x2, lo12(vec4_bias)]
	fadd v0.4s, v0.4s, v1.4s
	str q0, [x0]
	ret
end
EOF

cat > "$TMP/simd_driver.c" << 'EOF'
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

extern float dot_f32_neon(const float *a, const float *b, size_t n);
extern uint64_t count_byte_neon(const uint8_t *buf, size_t n, uint8_t needle);
extern double hypot_scaled_f64(double a, double b);
extern void add_vec4_const(float *out, const float *in);

int main(void) {
    float a[10] = { 1.0f, 2.0f, 3.0f, 4.0f, 5.0f, 6.0f, 7.0f, 8.0f, 9.0f, 10.0f };
    float b[10] = { 2.0f, 0.5f, 1.0f, 3.0f, 2.0f, 1.0f, 0.5f, 4.0f, 1.0f, 2.5f };
    // 2 + 1 + 3 + 12 + 10 + 6 + 3.5 + 32 + 9 + 25 = 103.5
    float d = dot_f32_neon(a, b, 10);
    if (fabsf(d - 103.5f) > 1e-5f) { fprintf(stderr, "FAIL dot=%f\n", d); return 1; }

    const char *text = "bananas and bandanas across 37 bytes!";
    uint64_t cnt = count_byte_neon((const uint8_t *)text, strlen(text), 'a');
    // b(a)n(a)n(a)s (a)nd b(a)nd(a)n(a)s (a)cross = 8 'a's
    if (cnt != 8) { fprintf(stderr, "FAIL count=%llu\n", (unsigned long long)cnt); return 2; }

    // sqrt(3^2 + 4^2) * 2.5 + 1.25 = 5 * 2.5 + 1.25 = 13.75
    double h = hypot_scaled_f64(3.0, 4.0);
    if (fabs(h - 13.75) > 1e-12) { fprintf(stderr, "FAIL hypot=%f\n", h); return 3; }

    float in4[4] = { 1.5f, 2.5f, 3.5f, 4.5f };
    float out4[4] = { 0 };
    add_vec4_const(out4, in4);
    if (fabsf(out4[0] - 11.5f) > 1e-5f || fabsf(out4[1] - 22.5f) > 1e-5f ||
        fabsf(out4[2] - 33.5f) > 1e-5f || fabsf(out4[3] - 44.5f) > 1e-5f) {
        fprintf(stderr, "FAIL vec4=%f,%f,%f,%f\n", out4[0], out4[1], out4[2], out4[3]);
        return 4;
    }

    printf("SIMD_OK:dot=%.1f,cnt=%llu,hypot=%.2f,vec4=%.1f\n",
           d, (unsigned long long)cnt, h, out4[3]);
    return 0;
}
EOF

"$KYOGRE" asm --arch aarch64 --format elf64-obj "$TMP/neon_kernels.asm" -o "$TMP/neon_kernels.o"
readelf -rW "$TMP/neon_kernels.o" | grep -q "R_AARCH64_LDST128_ABS_LO12_NC"

gcc -O2 "$TMP/simd_driver.c" "$TMP/neon_kernels.o" -lm -o "$TMP/simd_gcc"
OUT=$("$TMP/simd_gcc")
[ "$OUT" = "SIMD_OK:dot=103.5,cnt=8,hypot=13.75,vec4=44.5" ]
echo "PASS: Native AArch64 NEON/FP kernels linked & executed with GCC: $OUT"

$CLANG -O2 -fuse-ld=lld "$TMP/simd_driver.c" "$TMP/neon_kernels.o" -lm -o "$TMP/simd_lld"
OUT=$("$TMP/simd_lld")
[ "$OUT" = "SIMD_OK:dot=103.5,cnt=8,hypot=13.75,vec4=44.5" ]
echo "PASS: Native AArch64 NEON/FP kernels linked & executed with Clang + LLVM LLD: $OUT"

echo "=== ALL FLOATING-POINT & SIMD TESTS PASSED ==="
