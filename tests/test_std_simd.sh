#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

RUN_BENCH=0
if [ "${1:-}" = "--bench" ]; then
    RUN_BENCH=1
fi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. std/simd/ Layer 1 Zero-Byte Import, Freestanding Boundary & SPEC.md ==="
test -f docs/simd-spec.md
cat > "$TMP/import_only.asm" <<'EOF'
import "std/arch/cpu.asm" as cpu
import "std/mem_simd.hydro" as smem
import "std/math/vec_f32.hydro" as sf32
import "std/math/vec_f64.hydro" as sf64
EOF

for arch in aarch64 x86; do
    ./sapphire build --target "$arch" "$TMP/import_only.asm" -o "$TMP/imp_${arch}.bin"
    sz=$(wc -c < "$TMP/imp_${arch}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: importing std/simd/* emitted $sz bytes on $arch (expected 0)"; exit 1
    fi
done

if grep -rnE '(os/linux|abi/linux|syscall|svc\b)' std/arch/cpu.asm std/arch/dispatch.hydro std/mem_simd.hydro std/scan.hydro std/math/vec_f16.hydro std/math/vec_f32.hydro std/math/vec_f64.hydro std/math/gemm.hydro std/math/geom.hydro std/bifrost/drivers/cpu_pixel.hydro; then
    echo "FAIL: SIMD Layer 1 modules must be genuinely freestanding"; exit 1
fi
echo "PASS: std/simd/ emits 0 bytes on import, maintains Layer 1 freestanding boundaries, and ships SPEC.md!"

echo "=== 2. Explicit Region CPU Feature Requirements, --map Exposure & Advisor Hygiene ==="
cat > "$TMP/emit_all_a64.asm" <<'EOF'
import "std/arch/cpu.asm" as cpu
import "std/mem_simd.hydro" as smem
import "std/math/vec_f32.hydro" as sf32
import "std/math/vec_f64.hydro" as sf64

org 0x400000
emit cpu.text
emit smem.text
emit sf32.text
emit sf64.text
EOF

cat > "$TMP/emit_mem_avx2_only.asm" <<'EOF'
import "std/mem_simd.hydro" as smem
import "std/math/vec_f32.hydro" as sf32
bits 64
org 0x400000
emit smem.text
emit smem.text_avx2
emit sf32.text_avx2
EOF

cat > "$TMP/emit_all_x64.asm" <<'EOF'
import "std/arch/cpu.asm" as cpu
import "std/mem_simd.hydro" as smem
import "std/math/vec_f32.hydro" as sf32
import "std/math/vec_f64.hydro" as sf64

bits 64
org 0x400000
emit cpu.text
emit smem.text
emit smem.text_avx2
emit sf32.text
emit sf32.text_avx2
emit sf32.text_avx2_fma
emit sf64.text
emit sf64.text_avx2
emit sf64.text_avx2_fma
EOF

# Verify --map exposes explicit CPU feature requirements (and AVX2 memory/non-fused FP do NOT pull in fma3)
./sapphire build --target aarch64 --map "$TMP/a64.map" "$TMP/emit_all_a64.asm" -o "$TMP/all_a64.bin"
grep -q '^requires:   asimd$' "$TMP/a64.map"

./sapphire build --target x86 --map "$TMP/x64_avx2.map" "$TMP/emit_mem_avx2_only.asm" -o "$TMP/x64_avx2.bin"
grep -q '^requires:   sse2+avx2$' "$TMP/x64_avx2.map"
if grep '\[emitted\]' "$TMP/x64_avx2.map" | grep -q 'fma3'; then
    echo "FAIL: emitted AVX2-only memory/FP region unexpectedly required fma3!"; exit 1
fi

./sapphire build --target x86 --map "$TMP/x64_all.map" "$TMP/emit_all_x64.asm" -o "$TMP/all_x64.bin"
grep -q '^requires:   sse2+avx2+fma3$' "$TMP/x64_all.map"
grep -q 'requires=avx2+fma3' "$TMP/x64_all.map"

# Clean disassembly on both architectures
./sapphire disasm --target aarch64 --org 0x400000 "$TMP/all_a64.bin" > "$TMP/all_a64.dis"
if grep -q '\.word ' "$TMP/all_a64.dis"; then
    echo "FAIL: AArch64 std/simd/ disassembly had undecoded words"; exit 1
fi
./sapphire disasm --target x86 --bits 64 --org 0x400000 "$TMP/all_x64.bin" > "$TMP/all_x64.dis"
if grep -q 'db 0x' "$TMP/all_x64.dis"; then
    echo "FAIL: x86-64 std/simd/ disassembly had undecoded bytes"; exit 1
fi

# Zero advise findings (including cpu-feature-mismatch) and 100% contract proofs
# AArch64: 6 (cpu) + 8 (mem) + 12 (f32) + 10 (f64) = 36 contracts
adv_a64=$(./sapphire advise --no-lint --no-fmt --target aarch64 "$TMP/emit_all_a64.asm")
if [ -n "$adv_a64" ]; then echo "FAIL: aarch64 advise findings:\n$adv_a64"; exit 1; fi
ct_a64=$(./sapphire advise --target aarch64 --contracts "$TMP/emit_all_a64.asm")
p_a64=$(printf '%s\n' "$ct_a64" | grep -c '^\[PROVEN' || true)
if [ "$p_a64" -ne 36 ] || printf '%s\n' "$ct_a64" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    echo "FAIL: expected 36/36 AArch64 contracts PROVEN (got $p_a64):"
    echo "$ct_a64"; exit 1
fi

# x86-64: 6 (cpu) + 16 (mem) + 19 (f32) + 17 (f64) = 58 contracts
adv_x64=$(./sapphire advise --no-lint --no-fmt --target x86 "$TMP/emit_all_x64.asm")
if [ -n "$adv_x64" ]; then echo "FAIL: x86-64 advise findings:\n$adv_x64"; exit 1; fi
ct_x64=$(./sapphire advise --target x86 --contracts "$TMP/emit_all_x64.asm")
p_x64=$(printf '%s\n' "$ct_x64" | grep -c '^\[PROVEN' || true)
if [ "$p_x64" -ne 58 ] || printf '%s\n' "$ct_x64" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    echo "FAIL: expected 58/58 x86-64 contracts PROVEN (got $p_x64):"
    echo "$ct_x64"; exit 1
fi
echo "PASS: --map feature exposure verified, 36/36 AArch64 & 58/58 x86-64 contracts PROVEN, 0 advise findings!"

echo "=== 3. Advisor Mutation Tests (Vector Clobbers & Feature Mismatch) ==="
# Mutate AArch64 mem.copy contract: remove v3 from v0..v3 -> must report VIOLATED
sed 's/clobbers  x1\.\.x5, v0\.\.v3, flags/clobbers  x1..x5, v0..v2, flags/' std/mem_simd.hydro > "$TMP/mem_mut_a64.hydro"
cat > "$TMP/mut_a64.asm" <<EOF
import "$TMP/mem_mut_a64.hydro" as smem
org 0x400000
emit smem.text
EOF
mut_out_a64=$(./sapphire advise --target aarch64 --contracts "$TMP/mut_a64.asm" || true)
if ! printf '%s\n' "$mut_out_a64" | grep -q '^\[VIOLATED\] smem\.copy'; then
    echo "FAIL: AArch64 vector-clobber mutation was not caught by advisor!"; echo "$mut_out_a64"; exit 1
fi

# Mutate x86-64 mem.copy_avx2 contract: remove ymm3 from ymm0..ymm3 -> must report VIOLATED
sed 's/clobbers  rcx, rdx, rsi, rdi, ymm0\.\.ymm3, flags/clobbers  rcx, rdx, rsi, rdi, ymm0..ymm2, flags/' std/mem_simd.hydro > "$TMP/mem_mut_x64.hydro"
cat > "$TMP/mut_x64.asm" <<EOF
import "$TMP/mem_mut_x64.hydro" as smem
bits 64
org 0x400000
emit smem.text_avx2
EOF
mut_out_x64=$(./sapphire advise --target x86 --contracts "$TMP/mut_x64.asm" || true)
if ! printf '%s\n' "$mut_out_x64" | grep -q '^\[VIOLATED\] smem\.copy_avx2'; then
    echo "FAIL: x86-64 YMM vector-clobber mutation was not caught by advisor!"; echo "$mut_out_x64"; exit 1
fi

# Inject FMA3 instruction into an AVX2-only region -> must report cpu-feature-mismatch
cat > "$TMP/mut_feat.asm" <<'EOF'
bits 64
region avx2_only, requires=avx2
    vfmadd231ps ymm0, ymm1, ymm2
    vzeroupper
    ret
end
emit avx2_only
EOF
mut_feat_out=$(./sapphire advise --target x86 "$TMP/mut_feat.asm" || true)
if ! printf '%s\n' "$mut_feat_out" | grep -q '\[cpu-feature-mismatch\]'; then
    echo "FAIL: FMA3 inside AVX2-only region was not caught by advisor!"; echo "$mut_feat_out"; exit 1
fi
# Inject transitive call from requires=sse2 -> helper -> requires=avx2 -> must report cpu-feature-mismatch
cat > "$TMP/mut_trans.asm" <<'EOF'
bits 64
region base_sse2, requires=sse2
entry:
    call mid
    ret
end
region mid_reg
mid:
    call hi_avx2
    ret
end
region hi_reg, requires=avx2
hi_avx2:
    vpxor ymm0, ymm0, ymm0
    vzeroupper
    ret
end
emit base_sse2
emit mid_reg
emit hi_reg
EOF
mut_trans_out=$(./sapphire advise --target x86 "$TMP/mut_trans.asm" || true)
if ! printf '%s\n' "$mut_trans_out" | grep -q '\[cpu-feature-mismatch\]'; then
    echo "FAIL: transitive call from requires=sse2 into AVX2 region was not caught!"; echo "$mut_trans_out"; exit 1
fi
echo "PASS: Advisor mutation tests caught dropped AArch64 v3, dropped x86-64 ymm3, FMA3-in-AVX2-only, and transitive SSE2->AVX2 call!"

echo "=== 4. x86-64 New Instruction Oracle (xgetbv, psadbw, vpsadbw, vextractf128) ==="
cat > "$TMP/x64_extra.asm" <<'EOF'
bits 64
xgetbv
psadbw xmm2, xmm7
vpsadbw ymm2, ymm2, ymm7
vextractf128 xmm4, ymm0, 1
vextractf128 oword [rdi + 16], ymm15, 0
EOF
cat > "$TMP/x64_extra.s" <<'EOF'
.intel_syntax noprefix
.text
xgetbv
psadbw xmm2, xmm7
vpsadbw ymm2, ymm2, ymm7
vextractf128 xmm4, ymm0, 1
vextractf128 xmmword ptr [rdi + 16], ymm15, 0
EOF
./sapphire build --target x86 "$TMP/x64_extra.asm" -o "$TMP/x64_extra_k.bin"
clang $CLANG_FLAGS --target=x86_64-linux-gnu -c "$TMP/x64_extra.s" -o "$TMP/x64_extra_c.o"
objcopy -O binary --only-section=.text "$TMP/x64_extra_c.o" "$TMP/x64_extra_c.bin"
cmp "$TMP/x64_extra_k.bin" "$TMP/x64_extra_c.bin"
echo "PASS: x86-64 oracle (xgetbv/psadbw/vpsadbw/vextractf128) matched clang byte-for-byte!"

echo "=== 5. Native AArch64 Guard-Page, ABI, Randomized Diff, Feature-Decode & Edge-Case Suite ==="
cat > "$TMP/a64_lib.asm" <<'EOF'
import "std/arch/cpu.asm" as cpu
import "std/mem_simd.hydro" as smem
import "std/math/vec_f32.hydro" as sf32
import "std/math/vec_f64.hydro" as sf64

export k_cpu_features, function
export k_cpu_has_avx2, function
export k_cpu_has_fma3, function
export k_cpu_has_avx2_fma, function
export k_cpu_decode_x86, function
export k_mem_copy, function
export k_mem_set, function
export k_mem_zero, function
export k_mem_eq, function
export k_mem_cmp, function
export k_mem_find_byte, function
export k_mem_count_byte, function
export k_mem_xor_buf, function
export k_f32_add, function
export k_f32_sub, function
export k_f32_mul, function
export k_f32_scale, function
export k_f32_axpy, function
export k_f32_axpy_fma, function
export k_f32_dot, function
export k_f32_dot_fma, function
export k_f32_sum, function
export k_f32_min, function
export k_f32_max, function
export k_f32_l2_norm, function
export k_f64_add, function
export k_f64_sub, function
export k_f64_mul, function
export k_f64_scale, function
export k_f64_axpy, function
export k_f64_axpy_fma, function
export k_f64_dot, function
export k_f64_dot_fma, function
export k_f64_sum, function
export k_f64_l2_norm, function
export abi_call_with_sentinels, function

region text, alloc, exec, align=16
k_cpu_features:     b cpu.features
k_cpu_has_avx2:     b cpu.has_avx2
k_cpu_has_fma3:     b cpu.has_fma3
k_cpu_has_avx2_fma: b cpu.has_avx2_fma
k_cpu_decode_x86:   b cpu.decode_x86_features
k_mem_copy:         b smem.copy
k_mem_set:          b smem.set
k_mem_zero:         b smem.zero
k_mem_eq:           b smem.eq
k_mem_cmp:          b smem.cmp
k_mem_find_byte:    b smem.find_byte
k_mem_count_byte:   b smem.count_byte
k_mem_xor_buf:      b smem.xor_buf
k_f32_add:          b sf32.add
k_f32_sub:          b sf32.sub
k_f32_mul:          b sf32.mul
k_f32_scale:        b sf32.scale
k_f32_axpy:         b sf32.axpy
k_f32_axpy_fma:     b sf32.axpy_fma
k_f32_dot:          b sf32.dot
k_f32_dot_fma:      b sf32.dot_fma
k_f32_sum:          b sf32.sum
k_f32_min:          b sf32.min
k_f32_max:          b sf32.max
k_f32_l2_norm:      b sf32.l2_norm
k_f64_add:          b sf64.add
k_f64_sub:          b sf64.sub
k_f64_mul:          b sf64.mul
k_f64_scale:        b sf64.scale
k_f64_axpy:         b sf64.axpy
k_f64_axpy_fma:     b sf64.axpy_fma
k_f64_dot:          b sf64.dot
k_f64_dot_fma:      b sf64.dot_fma
k_f64_sum:          b sf64.sum
k_f64_l2_norm:      b sf64.l2_norm

// abi_call_with_sentinels(fn, a0, a1, a2, a3, d0_arg) -> 1 if ALL callee-saved x19..x28 and d8..d15 preserved, else 0
// Inputs: x0=fn, x1=a0, x2=a1, x3=a2, x4=a3, d0=fp_arg
abi_call_with_sentinels:
    frame save x19, x20, x21, x22, x23, x24, x25, x26, x27, x28, x29, x30, d8, d9, d10, d11, d12, d13, d14, d15, align 16
        mov x9, x0
        mov x0, x1
        mov x1, x2
        mov x2, x3
        mov x3, x4
        // Populate callee-saved GP registers x19..x28 with distinct sentinels
        movz x19, 0x1119, lsl 48
        movz x20, 0x2220, lsl 48
        movz x21, 0x3321, lsl 48
        movz x22, 0x4422, lsl 48
        movz x23, 0x5523, lsl 48
        movz x24, 0x6624, lsl 48
        movz x25, 0x7725, lsl 48
        movz x26, 0x8826, lsl 48
        movz x27, 0x9927, lsl 48
        movz x28, 0xAA28, lsl 48
        // Populate callee-saved SIMD registers d8..d15 with distinct bit patterns
        fmov d8,  x19
        fmov d9,  x20
        fmov d10, x21
        fmov d11, x22
        fmov d12, x23
        fmov d13, x24
        fmov d14, x25
        fmov d15, x26
        blr x9
        // Verify every callee-saved GP and SIMD register survived intact
        mov x10, 0
        movz x11, 0x1119, lsl 48
        eor x12, x19, x11
        orr x10, x10, x12
        fmov x13, d8
        eor x12, x13, x11
        orr x10, x10, x12
        movz x11, 0x2220, lsl 48
        eor x12, x20, x11
        orr x10, x10, x12
        fmov x13, d9
        eor x12, x13, x11
        orr x10, x10, x12
        movz x11, 0x3321, lsl 48
        eor x12, x21, x11
        orr x10, x10, x12
        fmov x13, d10
        eor x12, x13, x11
        orr x10, x10, x12
        movz x11, 0x4422, lsl 48
        eor x12, x22, x11
        orr x10, x10, x12
        fmov x13, d11
        eor x12, x13, x11
        orr x10, x10, x12
        movz x11, 0x5523, lsl 48
        eor x12, x23, x11
        orr x10, x10, x12
        fmov x13, d12
        eor x12, x13, x11
        orr x10, x10, x12
        movz x11, 0x6624, lsl 48
        eor x12, x24, x11
        orr x10, x10, x12
        fmov x13, d13
        eor x12, x13, x11
        orr x10, x10, x12
        movz x11, 0x7725, lsl 48
        eor x12, x25, x11
        orr x10, x10, x12
        fmov x13, d14
        eor x12, x13, x11
        orr x10, x10, x12
        movz x11, 0x8826, lsl 48
        eor x12, x26, x11
        orr x10, x10, x12
        fmov x13, d15
        eor x12, x13, x11
        orr x10, x10, x12
        movz x11, 0x9927, lsl 48
        eor x12, x27, x11
        orr x10, x10, x12
        movz x11, 0xAA28, lsl 48
        eor x12, x28, x11
        orr x10, x10, x12
        cmp x10, 0
        cset x0, eq
    end
    ret

emit cpu.text
emit smem.text
emit sf32.text
emit sf64.text
end
EOF

./sapphire build --target aarch64 --emit obj "$TMP/a64_lib.asm" -o "$TMP/a64_lib.o"

# Compile separate Clang -O3 -ffast-math baselines for apples-to-apples benchmarking
cat > "$TMP/clang_fast.c" <<'EOF'
#include <stddef.h>
float clang_fast_f32_dot(const float *restrict a, const float *restrict b, size_t n) {
    float s = 0.0f;
    for (size_t i = 0; i < n; i++) s += a[i] * b[i];
    return s;
}
double clang_fast_f64_dot(const double *restrict a, const double *restrict b, size_t n) {
    double s = 0.0;
    for (size_t i = 0; i < n; i++) s += a[i] * b[i];
    return s;
}
EOF
$A64_CLANG -O3 -ffast-math -c "$TMP/clang_fast.c" -o "$TMP/clang_fast.o"

# Separate GCC -O3 -ffast-math baselines
cat > "$TMP/gcc_fast.c" <<'EOF'
#include <stddef.h>
float gcc_fast_f32_dot(const float *restrict a, const float *restrict b, size_t n) {
    float s = 0.0f;
    for (size_t i = 0; i < n; i++) s += a[i] * b[i];
    return s;
}
double gcc_fast_f64_dot(const double *restrict a, const double *restrict b, size_t n) {
    double s = 0.0;
    for (size_t i = 0; i < n; i++) s += a[i] * b[i];
    return s;
}
EOF
$A64_CC -O3 -ffast-math -c "$TMP/gcc_fast.c" -o "$TMP/gcc_fast.o"

cat > "$TMP/test_main.c" <<'EOF'
#define _GNU_SOURCE
#include <float.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

typedef struct { uint64_t index; uint64_t ok; } SapphireFindResult;

extern uint64_t k_cpu_features(void);
extern uint64_t k_cpu_has_avx2(void);
extern uint64_t k_cpu_has_fma3(void);
extern uint64_t k_cpu_has_avx2_fma(void);
extern uint64_t k_cpu_decode_x86(uint64_t max_leaf, uint64_t l1_ecx, uint64_t l7_ebx, uint64_t xcr0);
extern void *k_mem_copy(void *dst, const void *src, size_t n);
extern void *k_mem_set(void *dst, int byte_val, size_t n);
extern void *k_mem_zero(void *dst, size_t n);
extern uint64_t k_mem_eq(const void *a, const void *b, size_t n);
extern int64_t  k_mem_cmp(const void *a, const void *b, size_t n);
extern SapphireFindResult k_mem_find_byte(const void *ptr, size_t n, int byte_val);
extern uint64_t k_mem_count_byte(const void *ptr, size_t n, int byte_val);
extern void *k_mem_xor_buf(void *dst, const void *src, size_t n);

extern void k_f32_add(float *dst, const float *a, const float *b, size_t n);
extern void k_f32_sub(float *dst, const float *a, const float *b, size_t n);
extern void k_f32_mul(float *dst, const float *a, const float *b, size_t n);
extern void k_f32_scale(float *dst, const float *a, size_t n, float alpha);
extern void k_f32_axpy(float *dst, const float *x, size_t n, float alpha);
extern void k_f32_axpy_fma(float *dst, const float *x, size_t n, float alpha);
extern float k_f32_dot(const float *a, const float *b, size_t n);
extern float k_f32_dot_fma(const float *a, const float *b, size_t n);
extern float k_f32_sum(const float *a, size_t n);
extern float k_f32_min(const float *a, size_t n);
extern float k_f32_max(const float *a, size_t n);
extern float k_f32_l2_norm(const float *a, size_t n);

extern void k_f64_add(double *dst, const double *a, const double *b, size_t n);
extern void k_f64_sub(double *dst, const double *a, const double *b, size_t n);
extern void k_f64_mul(double *dst, const double *a, const double *b, size_t n);
extern void k_f64_scale(double *dst, const double *a, size_t n, double alpha);
extern void k_f64_axpy(double *dst, const double *x, size_t n, double alpha);
extern void k_f64_axpy_fma(double *dst, const double *x, size_t n, double alpha);
extern double k_f64_dot(const double *a, const double *b, size_t n);
extern double k_f64_dot_fma(const double *a, const double *b, size_t n);
extern double k_f64_sum(const double *a, size_t n);
extern double k_f64_l2_norm(const double *a, size_t n);

extern uint64_t abi_call_with_sentinels(const void *fn, uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3, double fp);
extern float gcc_fast_f32_dot(const float *a, const float *b, size_t n);
extern double gcc_fast_f64_dot(const double *a, const double *b, size_t n);
extern float clang_fast_f32_dot(const float *a, const float *b, size_t n);
extern double clang_fast_f64_dot(const double *a, const double *b, size_t n);

#define CHECK(cond, msg, ...) do { \
    if (!(cond)) { fprintf(stderr, "FAIL: " msg "\n", ##__VA_ARGS__); exit(1); } \
} while (0)

static uint64_t read_fpcr(void) {
    uint64_t v = 0;
    __asm__ volatile("mrs %0, fpcr" : "=r"(v));
    return v;
}

static uint64_t xorshift64(uint64_t *s) {
    uint64_t x = *s;
    x ^= x << 13;
    x ^= x >> 7;
    x ^= x << 17;
    *s = x;
    return x;
}

/* 1. Independent AVX2 / FMA3 feature-probe decoding tests */
static void test_feature_probe(void) {
    CHECK(k_cpu_features() == 1, "aarch64 features == FEAT_BASELINE");
    CHECK(k_cpu_has_avx2() == 0, "aarch64 has_avx2 == 0");
    CHECK(k_cpu_has_fma3() == 0, "aarch64 has_fma3 == 0");
    CHECK(k_cpu_has_avx2_fma() == 0, "aarch64 has_avx2_fma == 0");

    const uint64_t L1_SSE41   = 1u << 19;
    const uint64_t L1_FMA3    = 1u << 12;
    const uint64_t L1_OSXSAVE = 1u << 27;
    const uint64_t L1_AVX     = 1u << 28;
    const uint64_t L7_AVX2    = 1u << 5;
    const uint64_t XCR0_YMM   = 6u;

    /* Neither AVX2 nor FMA3 */
    CHECK(k_cpu_decode_x86(7, L1_SSE41 | L1_OSXSAVE | L1_AVX, 0, XCR0_YMM) == (1 | 2 | 4),
          "decode: AVX only");
    /* AVX2 enabled, FMA3 disabled */
    CHECK(k_cpu_decode_x86(7, L1_SSE41 | L1_OSXSAVE | L1_AVX, L7_AVX2, XCR0_YMM) == (1 | 2 | 4 | 8),
          "decode: AVX2 without FMA3");
    /* FMA3 enabled, AVX2 disabled */
    CHECK(k_cpu_decode_x86(7, L1_SSE41 | L1_OSXSAVE | L1_AVX | L1_FMA3, 0, XCR0_YMM) == (1 | 2 | 4 | 16),
          "decode: FMA3 without AVX2");
    /* Both AVX2 and FMA3 enabled */
    CHECK(k_cpu_decode_x86(7, L1_SSE41 | L1_OSXSAVE | L1_AVX | L1_FMA3, L7_AVX2, XCR0_YMM) == (1 | 2 | 4 | 8 | 16),
          "decode: AVX2 + FMA3");
    /* OSXSAVE disabled -> masks off AVX, AVX2, FMA3 even if CPU bits set */
    CHECK(k_cpu_decode_x86(7, L1_SSE41 | L1_AVX | L1_FMA3, L7_AVX2, XCR0_YMM) == (1 | 2),
          "decode: OSXSAVE=0 suppresses AVX/AVX2/FMA3");
    /* XCR0 missing YMM bit (only XMM=2) -> masks off AVX, AVX2, FMA3 */
    CHECK(k_cpu_decode_x86(7, L1_SSE41 | L1_OSXSAVE | L1_AVX | L1_FMA3, L7_AVX2, 2) == (1 | 2),
          "decode: XCR0 without YMM suppresses AVX/AVX2/FMA3");
    /* max_leaf < 7 -> AVX2 not queried, FMA3 still allowed */
    CHECK(k_cpu_decode_x86(1, L1_OSXSAVE | L1_AVX | L1_FMA3, L7_AVX2, XCR0_YMM) == (1 | 4 | 16),
          "decode: max_leaf=1 suppresses AVX2 while preserving FMA3");
}

/* 2. Hardware MMU Guard-Page tests (catches ANY 1-byte over-read, over-write, under-read, under-write) */
static void test_guard_pages(void) {
    size_t pgsz = (size_t)sysconf(_SC_PAGESIZE);
    /* Layout: [PROT_NONE guard_lo] [RW page0] [RW page1] [PROT_NONE guard_hi] */
    uint8_t *m1 = mmap(NULL, 4 * pgsz, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *m2 = mmap(NULL, 4 * pgsz, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *m3 = mmap(NULL, 4 * pgsz, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    CHECK(m1 != MAP_FAILED && m2 != MAP_FAILED && m3 != MAP_FAILED, "mmap failed");
    CHECK(mprotect(m1, pgsz, PROT_NONE) == 0 && mprotect(m1 + 3 * pgsz, pgsz, PROT_NONE) == 0, "mprotect m1");
    CHECK(mprotect(m2, pgsz, PROT_NONE) == 0 && mprotect(m2 + 3 * pgsz, pgsz, PROT_NONE) == 0, "mprotect m2");
    CHECK(mprotect(m3, pgsz, PROT_NONE) == 0 && mprotect(m3 + 3 * pgsz, pgsz, PROT_NONE) == 0, "mprotect m3");

    uint8_t *lo1 = m1 + pgsz, *hi1 = m1 + 3 * pgsz;
    uint8_t *lo2 = m2 + pgsz, *hi2 = m2 + 3 * pgsz;
    uint8_t *lo3 = m3 + pgsz, *hi3 = m3 + 3 * pgsz;

    static const size_t extra[] = { 239, 240, 241, 255, 256, 257, 1025 };
    for (size_t idx = 0; idx < 132 + sizeof(extra)/sizeof(extra[0]); idx++) {
        size_t len = (idx < 132) ? idx : extra[idx - 132];
        for (int end_side = 0; end_side < 2; end_side++) {
            /* end_side==0: flush against upper guard page; end_side==1: flush against lower guard page */
            uint8_t *p1 = end_side ? lo1 : (hi1 - len);
            uint8_t *p2 = end_side ? lo2 : (hi2 - len);
            for (size_t i = 0; i < len; i++) p2[i] = (uint8_t)((i * 37 + 5) & 0xFF);
            CHECK(k_mem_copy(p1, p2, len) == p1, "gp copy");
            CHECK(k_mem_eq(p1, p2, len) == 1, "gp eq");
            CHECK(k_mem_find_byte(p1, len, 0xFF).ok == (memchr(p1, 0xFF, len) != NULL), "gp find_byte");
            uint64_t ref_c = 0;
            for (size_t i = 0; i < len; i++) ref_c += (p1[i] == 0x2A);
            CHECK(k_mem_count_byte(p1, len, 0x2A) == ref_c, "gp count_byte");
            CHECK(k_mem_xor_buf(p1, p2, len) == p1, "gp xor_buf");
            CHECK(k_mem_set(p1, 0x3C, len) == p1, "gp set");
            CHECK(k_mem_zero(p1, len) == p1, "gp zero");
        }
    }

    /* Guard-page tests for f32 & f64 routines (both ends flush against PROT_NONE) */
    for (size_t n = 0; n <= 35; n++) {
        for (int end_side = 0; end_side < 2; end_side++) {
            float *fd = (float *)(end_side ? lo1 : (hi1 - n * sizeof(float)));
            float *fa = (float *)(end_side ? lo2 : (hi2 - n * sizeof(float)));
            float *fb = (float *)(end_side ? lo3 : (hi3 - n * sizeof(float)));
            for (size_t i = 0; i < n; i++) { fa[i] = (float)(i + 1) * 0.5f; fb[i] = (float)(i + 2) * 0.25f; }
            k_f32_add(fd, fa, fb, n);
            k_f32_sub(fd, fa, fb, n);
            k_f32_mul(fd, fa, fb, n);
            k_f32_scale(fd, fa, n, 2.0f);
            k_f32_axpy(fd, fb, n, 1.5f);
            k_f32_axpy_fma(fd, fb, n, 1.5f);
            (void)k_f32_dot(fa, fb, n);
            (void)k_f32_dot_fma(fa, fb, n);
            (void)k_f32_sum(fa, n);
            (void)k_f32_min(fa, n);
            (void)k_f32_max(fa, n);
            (void)k_f32_l2_norm(fa, n);

            double *dd = (double *)(end_side ? lo1 : (hi1 - n * sizeof(double)));
            double *da = (double *)(end_side ? lo2 : (hi2 - n * sizeof(double)));
            double *db = (double *)(end_side ? lo3 : (hi3 - n * sizeof(double)));
            for (size_t i = 0; i < n; i++) { da[i] = (double)(i + 1) * 0.5; db[i] = (double)(i + 2) * 0.25; }
            k_f64_add(dd, da, db, n);
            k_f64_sub(dd, da, db, n);
            k_f64_mul(dd, da, db, n);
            k_f64_scale(dd, da, n, 2.0);
            k_f64_axpy(dd, db, n, 1.5);
            k_f64_axpy_fma(dd, db, n, 1.5);
            (void)k_f64_dot(da, db, n);
            (void)k_f64_dot_fma(da, db, n);
            (void)k_f64_sum(da, n);
            (void)k_f64_l2_norm(da, n);
        }
    }

    munmap(m1, 4 * pgsz);
    munmap(m2, 4 * pgsz);
    munmap(m3, 4 * pgsz);
}

/* 3. ABI callee-saved GP (x19..x28) + SIMD (d8..d15) + FPCR preservation tests */
static void test_abi_preservation(void) {
    uint8_t b1[256], b2[256];
    float fa[64], fb[64], fd[64];
    double da[64], db[64], dd[64];
    memset(b1, 0x11, sizeof(b1)); memset(b2, 0x22, sizeof(b2));
    for (int i = 0; i < 64; i++) { fa[i] = 1.25f; fb[i] = 2.5f; da[i] = 1.25; db[i] = 2.5; }
    uint64_t fpcr_before = read_fpcr();

    CHECK(abi_call_with_sentinels((const void *)k_cpu_features, 0, 0, 0, 0, 0.0) == 1, "abi cpu.features");
    CHECK(abi_call_with_sentinels((const void *)k_cpu_decode_x86, 7, 0x18001000, 0x20, 6, 0.0) == 1, "abi cpu.decode");
    CHECK(abi_call_with_sentinels((const void *)k_mem_copy, (uint64_t)b1, (uint64_t)b2, 193, 0, 0.0) == 1, "abi mem.copy");
    CHECK(abi_call_with_sentinels((const void *)k_mem_set, (uint64_t)b1, 0x55, 193, 0, 0.0) == 1, "abi mem.set");
    CHECK(abi_call_with_sentinels((const void *)k_mem_zero, (uint64_t)b1, 193, 0, 0, 0.0) == 1, "abi mem.zero");
    CHECK(abi_call_with_sentinels((const void *)k_mem_eq, (uint64_t)b1, (uint64_t)b2, 193, 0, 0.0) == 1, "abi mem.eq");
    CHECK(abi_call_with_sentinels((const void *)k_mem_find_byte, (uint64_t)b1, 193, 0x55, 0, 0.0) == 1, "abi mem.find_byte");
    CHECK(abi_call_with_sentinels((const void *)k_mem_count_byte, (uint64_t)b1, 193, 0x00, 0, 0.0) == 1, "abi mem.count_byte");
    CHECK(abi_call_with_sentinels((const void *)k_mem_xor_buf, (uint64_t)b1, (uint64_t)b2, 193, 0, 0.0) == 1, "abi mem.xor_buf");
    CHECK(abi_call_with_sentinels((const void *)k_f32_add, (uint64_t)fd, (uint64_t)fa, (uint64_t)fb, 53, 0.0) == 1, "abi f32.add");
    CHECK(abi_call_with_sentinels((const void *)k_f32_axpy, (uint64_t)fd, (uint64_t)fb, 53, 0, 1.5) == 1, "abi f32.axpy");
    CHECK(abi_call_with_sentinels((const void *)k_f32_axpy_fma, (uint64_t)fd, (uint64_t)fb, 53, 0, 1.5) == 1, "abi f32.axpy_fma");
    CHECK(abi_call_with_sentinels((const void *)k_f32_dot, (uint64_t)fa, (uint64_t)fb, 53, 0, 0.0) == 1, "abi f32.dot");
    CHECK(abi_call_with_sentinels((const void *)k_f32_dot_fma, (uint64_t)fa, (uint64_t)fb, 53, 0, 0.0) == 1, "abi f32.dot_fma");
    CHECK(abi_call_with_sentinels((const void *)k_f32_min, (uint64_t)fa, 53, 0, 0, 0.0) == 1, "abi f32.min");
    CHECK(abi_call_with_sentinels((const void *)k_f32_max, (uint64_t)fa, 53, 0, 0, 0.0) == 1, "abi f32.max");
    CHECK(abi_call_with_sentinels((const void *)k_f32_l2_norm, (uint64_t)fa, 53, 0, 0, 0.0) == 1, "abi f32.l2_norm");
    CHECK(abi_call_with_sentinels((const void *)k_f64_add, (uint64_t)dd, (uint64_t)da, (uint64_t)db, 53, 0.0) == 1, "abi f64.add");
    CHECK(abi_call_with_sentinels((const void *)k_f64_axpy, (uint64_t)dd, (uint64_t)db, 53, 0, 1.5) == 1, "abi f64.axpy");
    CHECK(abi_call_with_sentinels((const void *)k_f64_axpy_fma, (uint64_t)dd, (uint64_t)db, 53, 0, 1.5) == 1, "abi f64.axpy_fma");
    CHECK(abi_call_with_sentinels((const void *)k_f64_dot, (uint64_t)da, (uint64_t)db, 53, 0, 0.0) == 1, "abi f64.dot");
    CHECK(abi_call_with_sentinels((const void *)k_f64_dot_fma, (uint64_t)da, (uint64_t)db, 53, 0, 0.0) == 1, "abi f64.dot_fma");
    CHECK(abi_call_with_sentinels((const void *)k_f64_l2_norm, (uint64_t)da, 53, 0, 0, 0.0) == 1, "abi f64.l2_norm");

    CHECK(read_fpcr() == fpcr_before, "FPCR modified unexpectedly!");
}

/* 4. Numerical edge-case tests: NaN, +-Inf, +-0.0, subnormals, extreme magnitudes, FMA vs non-FMA */
static void test_numerical_edge_cases(void) {
    /* Empty arrays -> +0.0 (positive zero bit pattern!) */
    float fz = k_f32_dot(NULL, NULL, 0);
    CHECK(fz == 0.0f && !signbit(fz), "f32.dot(0) == +0.0");
    fz = k_f32_dot_fma(NULL, NULL, 0);
    CHECK(fz == 0.0f && !signbit(fz), "f32.dot_fma(0) == +0.0");
    fz = k_f32_sum(NULL, 0);
    CHECK(fz == 0.0f && !signbit(fz), "f32.sum(0) == +0.0");
    fz = k_f32_min(NULL, 0);
    CHECK(fz == 0.0f && !signbit(fz), "f32.min(0) == +0.0");
    fz = k_f32_max(NULL, 0);
    CHECK(fz == 0.0f && !signbit(fz), "f32.max(0) == +0.0");
    fz = k_f32_l2_norm(NULL, 0);
    CHECK(fz == 0.0f && !signbit(fz), "f32.l2_norm(0) == +0.0");
    double dz = k_f64_dot(NULL, NULL, 0);
    CHECK(dz == 0.0 && !signbit(dz), "f64.dot(0) == +0.0");
    dz = k_f64_l2_norm(NULL, 0);
    CHECK(dz == 0.0 && !signbit(dz), "f64.l2_norm(0) == +0.0");

    /* NaN propagation in min, max, sum, dot, l2_norm (in both vector & scalar tail positions) */
    for (size_t pos = 0; pos < 9; pos++) {
        float arr[9] = { 1.0f, -2.0f, 3.0f, 4.0f, -5.0f, 6.0f, 7.0f, -8.0f, 9.0f };
        float ones[9] = { 1, 1, 1, 1, 1, 1, 1, 1, 1 };
        arr[pos] = NAN;
        CHECK(isnan(k_f32_min(arr, 9)), "f32.min NaN at %zu", pos);
        CHECK(isnan(k_f32_max(arr, 9)), "f32.max NaN at %zu", pos);
        CHECK(isnan(k_f32_sum(arr, 9)), "f32.sum NaN at %zu", pos);
        CHECK(isnan(k_f32_dot(arr, ones, 9)), "f32.dot NaN at %zu", pos);
        CHECK(isnan(k_f32_dot_fma(arr, ones, 9)), "f32.dot_fma NaN at %zu", pos);
        CHECK(isnan(k_f32_l2_norm(arr, 9)), "f32.l2_norm NaN at %zu", pos);

        double darr[5] = { 1.0, -2.0, 3.0, 4.0, -5.0 };
        double dones[5] = { 1, 1, 1, 1, 1 };
        if (pos < 5) {
            darr[pos] = (double)NAN;
            CHECK(isnan(k_f64_sum(darr, 5)), "f64.sum NaN");
            CHECK(isnan(k_f64_dot(darr, dones, 5)), "f64.dot NaN");
            CHECK(isnan(k_f64_l2_norm(darr, 5)), "f64.l2_norm NaN");
        }
    }

    /* Inf + signed-zero handling */
    float finf[5] = { 1.0f, -INFINITY, 3.0f, 4.0f, 5.0f };
    CHECK(isinf(k_f32_l2_norm(finf, 5)) && k_f32_l2_norm(finf, 5) > 0.0f, "f32.l2_norm(-Inf) == +Inf");
    CHECK(isinf(k_f32_min(finf, 5)) && k_f32_min(finf, 5) < 0.0f, "f32.min(-Inf) == -Inf");
    float fnz[5] = { -0.0f, -0.0f, -0.0f, -0.0f, -0.0f };
    float zn = k_f32_l2_norm(fnz, 5);
    CHECK(zn == 0.0f && !signbit(zn), "f32.l2_norm(all -0.0) == +0.0");
    float fsz[2] = { -0.0f, +0.0f };
    CHECK(signbit(k_f32_min(fsz, 2)) && !signbit(k_f32_max(fsz, 2)), "f32.min/max signed zero on AArch64");
    double dinf[3] = { 1.0, -INFINITY, 2.0 };
    CHECK(isinf(k_f64_l2_norm(dinf, 3)) && k_f64_l2_norm(dinf, 3) > 0.0, "f64.l2_norm(-Inf) == +Inf");
    double dnz[3] = { -0.0, -0.0, -0.0 };
    double dzn = k_f64_l2_norm(dnz, 3);
    CHECK(dzn == 0.0 && !signbit(dzn), "f64.l2_norm(all -0.0) == +0.0");

    /* Scaled l2_norm: extreme magnitudes (would overflow/underflow naive sum(x^2)) + subnormals! */
    float f_huge[4] = { 1e35f, 1e35f, 1e35f, 1e35f };
    CHECK(fabsf(k_f32_l2_norm(f_huge, 4) - 2e35f) / 2e35f < 1e-6f, "f32.l2_norm 1e35 no overflow");
    float f_tiny[4] = { 1e-35f, 1e-35f, 1e-35f, 1e-35f };
    CHECK(fabsf(k_f32_l2_norm(f_tiny, 4) - 2e-35f) / 2e-35f < 1e-6f, "f32.l2_norm 1e-35 no underflow");
    float f_sub[4] = { 1e-42f, 1e-42f, 1e-42f, 1e-42f };
    CHECK(fabsf(k_f32_l2_norm(f_sub, 4) - 2e-42f) / 2e-42f < 1e-3f, "f32.l2_norm subnormal 1e-42");

    double d_huge[4] = { 1e250, 1e250, 1e250, 1e250 };
    CHECK(fabs(k_f64_l2_norm(d_huge, 4) - 2e250) / 2e250 < 1e-14, "f64.l2_norm 1e250 no overflow");
    double d_tiny[4] = { 1e-250, 1e-250, 1e-250, 1e-250 };
    CHECK(fabs(k_f64_l2_norm(d_tiny, 4) - 2e-250) / 2e-250 < 1e-14, "f64.l2_norm 1e-250 no underflow");
    double d_sub[4] = { 1e-315, 1e-315, 1e-315, 1e-315 };
    CHECK(fabs(k_f64_l2_norm(d_sub, 4) - 2e-315) / 2e-315 < 1e-6, "f64.l2_norm subnormal 1e-315");

    /* Explicit Fused vs Non-Fused rounding divergence proof! */
    /* (1 + 2^-23)^2 - (1 + 2^-22) == 2^-46 under FMA, == 0.0f under non-fused! */
    float fa1 = 1.0f + ldexpf(1.0f, -23);
    float fc1 = -(1.0f + ldexpf(1.0f, -22));
    float y_nf[4] = { fc1, fc1, fc1, fc1 };
    float y_fm[4] = { fc1, fc1, fc1, fc1 };
    float x_v[4]  = { fa1, fa1, fa1, fa1 };
    k_f32_axpy(y_nf, x_v, 4, fa1);
    k_f32_axpy_fma(y_fm, x_v, 4, fa1);
    for (int i = 0; i < 4; i++) {
        CHECK(y_nf[i] == 0.0f, "f32.axpy must be non-fused (got %g)", y_nf[i]);
        CHECK(y_fm[i] == ldexpf(1.0f, -46), "f32.axpy_fma must be fused (got %g)", y_fm[i]);
    }
    /* Same for f64: (1 + 2^-52)^2 - (1 + 2^-51) == 2^-104 under FMA, == 0.0 under non-fused */
    double da1 = 1.0 + ldexp(1.0, -52);
    double dc1 = -(1.0 + ldexp(1.0, -51));
    double dy_nf[2] = { dc1, dc1 }, dy_fm[2] = { dc1, dc1 }, dx_v[2] = { da1, da1 };
    k_f64_axpy(dy_nf, dx_v, 2, da1);
    k_f64_axpy_fma(dy_fm, dx_v, 2, da1);
    for (int i = 0; i < 2; i++) {
        CHECK(dy_nf[i] == 0.0, "f64.axpy must be non-fused (got %.17g)", dy_nf[i]);
        CHECK(dy_fm[i] == ldexp(1.0, -104), "f64.axpy_fma must be fused (got %.17g)", dy_fm[i]);
    }
}

/* 5. Randomized differential testing against scalar references (deterministic seed) */
static void test_randomized_differential(void) {
    uint64_t rng = 0x5EED1234CAFEBABEULL;
    uint8_t sbuf[2200], dbuf[2200], rbuf[2200];

    for (int trial = 0; trial < 2000; trial++) {
        size_t len = (trial < 200) ? (size_t)trial : (size_t)(xorshift64(&rng) % 2049);
        size_t doff = (size_t)(xorshift64(&rng) & 31);
        size_t soff = (size_t)(xorshift64(&rng) & 31);
        uint8_t *dst = dbuf + 32 + doff;
        uint8_t *src = sbuf + 32 + soff;
        for (size_t i = 0; i < len; i++) src[i] = (uint8_t)(xorshift64(&rng) & 0xFF);
        uint8_t needle = (uint8_t)(xorshift64(&rng) & 0xFF);

        k_mem_copy(dst, src, len);
        CHECK(memcmp(dst, src, len) == 0, "rand copy trial=%d len=%zu", trial, len);
        CHECK(k_mem_eq(dst, src, len) == 1, "rand eq=1 trial=%d", trial);
        CHECK(k_mem_cmp(dst, src, len) == 0, "rand cmp=0 trial=%d", trial);
        if (len > 0) {
            size_t flip = (size_t)(xorshift64(&rng) % len);
            dst[flip] ^= 0x80;
            CHECK(k_mem_eq(dst, src, len) == 0, "rand eq=0 trial=%d", trial);
            int64_t want = (int64_t)dst[flip] - (int64_t)src[flip];
            CHECK(k_mem_cmp(dst, src, len) == want, "rand cmp!=0 trial=%d len=%zu flip=%zu got=%lld want=%lld",
                  trial, len, flip, (long long)k_mem_cmp(dst, src, len), (long long)want);
            dst[flip] ^= 0x80;
        }
        SapphireFindResult fr = k_mem_find_byte(src, len, needle);
        const uint8_t *ref_f = memchr(src, needle, len);
        if (ref_f) CHECK(fr.ok == 1 && fr.index == (uint64_t)(ref_f - src), "rand find hit trial=%d", trial);
        else       CHECK(fr.ok == 0 && fr.index == 0, "rand find miss trial=%d", trial);

        uint64_t ref_cnt = 0;
        for (size_t i = 0; i < len; i++) ref_cnt += (src[i] == needle);
        CHECK(k_mem_count_byte(src, len, needle) == ref_cnt, "rand count trial=%d", trial);

        memcpy(rbuf, dst, len);
        for (size_t i = 0; i < len; i++) rbuf[i] ^= src[i];
        k_mem_xor_buf(dst, src, len);
        CHECK(memcmp(dst, rbuf, len) == 0, "rand xor trial=%d", trial);
    }

    float fa[260], fb[260], fd[260];
    double da[260], db[260], dd[260];
    for (int trial = 0; trial < 400; trial++) {
        size_t n = (size_t)(xorshift64(&rng) % 257);
        for (size_t i = 0; i < n; i++) {
            fa[i] = (float)((int64_t)(xorshift64(&rng) % 2001) - 1000) * 0.01f;
            fb[i] = (float)((int64_t)(xorshift64(&rng) % 2001) - 1000) * 0.01f;
            da[i] = (double)((int64_t)(xorshift64(&rng) % 2001) - 1000) * 0.01;
            db[i] = (double)((int64_t)(xorshift64(&rng) % 2001) - 1000) * 0.01;
        }
        k_f32_add(fd, fa, fb, n);
        for (size_t i = 0; i < n; i++) CHECK(fd[i] == fa[i] + fb[i], "rand f32.add");
        k_f32_sub(fd, fa, fb, n);
        for (size_t i = 0; i < n; i++) CHECK(fd[i] == fa[i] - fb[i], "rand f32.sub");
        k_f32_mul(fd, fa, fb, n);
        for (size_t i = 0; i < n; i++) CHECK(fd[i] == fa[i] * fb[i], "rand f32.mul");

        double ref_d = 0.0, ref_s = 0.0, ref_sq = 0.0;
        float rmin = n ? fa[0] : 0.0f, rmax = n ? fa[0] : 0.0f;
        for (size_t i = 0; i < n; i++) {
            ref_d += (double)fa[i] * (double)fb[i];
            ref_s += (double)fa[i];
            ref_sq += (double)fa[i] * (double)fa[i];
            if (fa[i] < rmin) rmin = fa[i];
            if (fa[i] > rmax) rmax = fa[i];
        }
        CHECK(fabs((double)k_f32_dot(fa, fb, n) - ref_d) < 1e-2, "rand f32.dot");
        CHECK(fabs((double)k_f32_dot_fma(fa, fb, n) - ref_d) < 1e-2, "rand f32.dot_fma");
        CHECK(fabs((double)k_f32_sum(fa, n) - ref_s) < 1e-2, "rand f32.sum");
        CHECK(k_f32_min(fa, n) == rmin && k_f32_max(fa, n) == rmax, "rand f32.min/max");
        CHECK(fabs((double)k_f32_l2_norm(fa, n) - sqrt(ref_sq)) < 1e-2, "rand f32.l2_norm");

        double dref_d = 0.0, dref_s = 0.0, dref_sq = 0.0;
        for (size_t i = 0; i < n; i++) {
            dref_d += da[i] * db[i];
            dref_s += da[i];
            dref_sq += da[i] * da[i];
        }
        k_f64_add(dd, da, db, n);
        for (size_t i = 0; i < n; i++) CHECK(dd[i] == da[i] + db[i], "rand f64.add");
        CHECK(fabs(k_f64_dot(da, db, n) - dref_d) < 1e-9, "rand f64.dot");
        CHECK(fabs(k_f64_dot_fma(da, db, n) - dref_d) < 1e-9, "rand f64.dot_fma");
        CHECK(fabs(k_f64_sum(da, n) - dref_s) < 1e-9, "rand f64.sum");
        CHECK(fabs(k_f64_l2_norm(da, n) - sqrt(dref_sq)) < 1e-9, "rand f64.l2_norm");
    }
}

#ifdef DO_BENCH
static double now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC_RAW, &ts);
    return (double)ts.tv_sec * 1e9 + (double)ts.tv_nsec;
}

/* Calibrate single-cycle dependent ADD latency to estimate core GHz when PMCCNTR_EL0 is unavailable */
static double calibrate_ghz(void) {
    uint64_t n = 40000000ULL;
    uint64_t x = 0;
    double t0 = now_ns();
    __asm__ volatile(
        "1:\n"
        "add %0, %0, #1\n"
        "add %0, %0, #1\n"
        "add %0, %0, #1\n"
        "add %0, %0, #1\n"
        "subs %1, %1, #4\n"
        "b.ne 1b\n"
        : "+r"(x), "+r"(n) :: "cc"
    );
    double dt = now_ns() - t0;
    return 40000000.0 / dt; /* cycles / ns == GHz */
}

static double median5(double v[5]) {
    for (int i = 0; i < 5; i++)
        for (int j = i + 1; j < 5; j++)
            if (v[j] < v[i]) { double t = v[i]; v[i] = v[j]; v[j] = t; }
    return v[2];
}

__attribute__((noinline))
static uint64_t c_eq_u64(const uint8_t *a, const uint8_t *b, size_t n) {
    size_t i = 0;
    for (; i + 8 <= n; i += 8) {
        uint64_t va, vb;
        memcpy(&va, a + i, 8);
        memcpy(&vb, b + i, 8);
        if (va != vb) return 0;
    }
    for (; i < n; i++) if (a[i] != b[i]) return 0;
    return 1;
}

__attribute__((noinline))
static uint64_t c_count_byte(const uint8_t *p, size_t n, uint8_t v) {
    uint64_t c = 0;
    for (size_t i = 0; i < n; i++) c += (p[i] == v);
    return c;
}

__attribute__((noinline))
static float c_strict_f32_dot(const float *restrict a, const float *restrict b, size_t n) {
    float s = 0.0f;
    for (size_t i = 0; i < n; i++) s += a[i] * b[i];
    return s;
}

/* Algorithmically equivalent 4-accumulator C -O3 baseline */
__attribute__((noinline))
static float c_4acc_f32_dot(const float *restrict a, const float *restrict b, size_t n) {
    float s0 = 0.0f, s1 = 0.0f, s2 = 0.0f, s3 = 0.0f;
    size_t i = 0;
    for (; i + 4 <= n; i += 4) {
        s0 += a[i] * b[i];
        s1 += a[i + 1] * b[i + 1];
        s2 += a[i + 2] * b[i + 2];
        s3 += a[i + 3] * b[i + 3];
    }
    float s = (s0 + s1) + (s2 + s3);
    for (; i < n; i++) s += a[i] * b[i];
    return s;
}

__attribute__((noinline))
static double c_strict_f64_dot(const double *restrict a, const double *restrict b, size_t n) {
    double s = 0.0;
    for (size_t i = 0; i < n; i++) s += a[i] * b[i];
    return s;
}

__attribute__((noinline))
static double c_4acc_f64_dot(const double *restrict a, const double *restrict b, size_t n) {
    double s0 = 0.0, s1 = 0.0, s2 = 0.0, s3 = 0.0;
    size_t i = 0;
    for (; i + 4 <= n; i += 4) {
        s0 += a[i] * b[i];
        s1 += a[i + 1] * b[i + 1];
        s2 += a[i + 2] * b[i + 2];
        s3 += a[i + 3] * b[i + 3];
    }
    double s = (s0 + s1) + (s2 + s3);
    for (; i < n; i++) s += a[i] * b[i];
    return s;
}

static volatile uint64_t sink_u64;
static volatile float sink_f32;
static volatile double sink_f64;

#define BENCH_CLOBBER(p) __asm__ volatile("" : : "r"(p) : "memory")

#define TIME_MEDIAN_NS(iters, body) ({ \
    double _runs[5]; \
    for (int _w = 0; _w < 1; _w++) { for (size_t _it = 0; _it < ((iters) / 10 + 1); _it++) { body; } } \
    for (int _r = 0; _r < 5; _r++) { \
        double _t0 = now_ns(); \
        for (size_t _it = 0; _it < (iters); _it++) { body; } \
        _runs[_r] = (now_ns() - _t0) / (double)(iters); \
    } \
    median5(_runs); \
})

static void run_benchmarks(void) {
    double ghz = calibrate_ghz();
    printf("\n=== Benchmark Provenance ===\n");
    printf("Methodology: pinned CPU0 (taskset -c 0), CLOCK_MONOTONIC_RAW, warmup + median of 5 runs\n");
    printf("Estimated cycles: calibrated clock %.2f GHz (dependent 1-cycle ADD latency; NOT hardware PMU counters)\n", ghz);
    printf("Cache residency: inferred from working-set size vs reported cache sizes (NOT hardware PMU miss counters)\n");

    /* A. Small-input call overhead */
    uint8_t s1[128], s2[128];
    float sf1[32], sf2[32];
    memset(s1, 0x11, sizeof(s1)); memset(s2, 0x11, sizeof(s2));
    for (int i = 0; i < 32; i++) { sf1[i] = 1.0f; sf2[i] = 2.0f; }
    printf("\n=== A. Small-Input Call Overhead (ns/call, estimated cycles/call) ===\n");
    printf("%-20s %10s %10s %10s\n", "Routine", "0B (ns)", "16B (ns)", "64B (ns)");
    double n0, n16, n64;
    n0  = TIME_MEDIAN_NS(500000, { BENCH_CLOBBER(s1); k_mem_copy(s1, s2, 0); });
    n16 = TIME_MEDIAN_NS(500000, { BENCH_CLOBBER(s1); k_mem_copy(s1, s2, 16); });
    n64 = TIME_MEDIAN_NS(500000, { BENCH_CLOBBER(s1); k_mem_copy(s1, s2, 64); });
    printf("%-20s %7.2f ns %7.2f ns %7.2f ns  (64B ~ %.1f est. cyc)\n", "mem.copy", n0, n16, n64, n64 * ghz);
    n0  = TIME_MEDIAN_NS(500000, { BENCH_CLOBBER(s1); sink_u64 = k_mem_eq(s1, s2, 0); });
    n16 = TIME_MEDIAN_NS(500000, { BENCH_CLOBBER(s1); sink_u64 = k_mem_eq(s1, s2, 16); });
    n64 = TIME_MEDIAN_NS(500000, { BENCH_CLOBBER(s1); sink_u64 = k_mem_eq(s1, s2, 64); });
    printf("%-20s %7.2f ns %7.2f ns %7.2f ns  (64B ~ %.1f est. cyc)\n", "mem.eq", n0, n16, n64, n64 * ghz);
    n0  = TIME_MEDIAN_NS(500000, { BENCH_CLOBBER(sf1); sink_f32 = k_f32_dot_fma(sf1, sf2, 0); });
    n16 = TIME_MEDIAN_NS(500000, { BENCH_CLOBBER(sf1); sink_f32 = k_f32_dot_fma(sf1, sf2, 4); });
    n64 = TIME_MEDIAN_NS(500000, { BENCH_CLOBBER(sf1); sink_f32 = k_f32_dot_fma(sf1, sf2, 16); });
    printf("%-20s %7.2f ns %7.2f ns %7.2f ns  (16f ~ %.1f est. cyc)\n", "f32.dot_fma", n0, n16, n64, n64 * ghz);

    /* B. Working-set tiers (inferred residency from size vs reported 96KB L1d / 12MB L2) */
    const size_t MAX_SZ = 32ULL * 1024 * 1024;
    static const size_t sizes[3]   = { 4096, 262144, 33554432 };
    static const char  *tiers[3]   = { "4KB (inferred L1d)", "256KB (inferred L2)", "32MB (inferred DRAM)" };
    static const size_t iters[3]   = { 40000, 2000, 12 };

    uint8_t *a = aligned_alloc(64, MAX_SZ);
    uint8_t *b = aligned_alloc(64, MAX_SZ);
    memset(a, 0x11, MAX_SZ);
    memset(b, 0x11, MAX_SZ);
    for (size_t i = 0; i < MAX_SZ; i += 17) a[i] = 0x2A;
    float *fa = aligned_alloc(64, MAX_SZ);
    float *fb = aligned_alloc(64, MAX_SZ);
    double *da = aligned_alloc(64, MAX_SZ);
    double *db = aligned_alloc(64, MAX_SZ);
    for (size_t i = 0; i < MAX_SZ / sizeof(float); i++)  { fa[i] = 1.0001f; fb[i] = 0.9999f; }
    for (size_t i = 0; i < MAX_SZ / sizeof(double); i++) { da[i] = 1.0001;  db[i] = 0.9999; }

    void *(*volatile v_memcpy)(void *, const void *, size_t) = memcpy;
    void *(*volatile v_memset)(void *, int, size_t) = memset;
    int (*volatile v_memcmp)(const void *, const void *, size_t) = memcmp;
    void *(*volatile v_memchr)(const void *, int, size_t) = memchr;

    printf("\n=== B. Memory Throughput (GB/s, estimated cyc/byte) ===\n");
    printf("%-16s %-21s %12s %11s %8s\n", "Kernel", "Working Set", "Throughput", "est. cyc/B", "vs Base");
    for (int ti = 0; ti < 3; ti++) {
        size_t sz = sizes[ti], it = iters[ti];
        double tk, tb;
        tk = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(b); k_mem_copy(b, a, sz); });
        tb = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(b); v_memcpy(b, a, sz); });
        printf("%-16s %-21s %7.2f GB/s %10.3f   %6.2fx (glibc memcpy: %.2f GB/s)\n",
               "mem.copy", tiers[ti], (double)sz / tk, (tk / (double)sz) * ghz, tb / tk, (double)sz / tb);

        tk = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(b); k_mem_set(b, 0x5A, sz); });
        tb = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(b); v_memset(b, 0x5A, sz); });
        printf("%-16s %-21s %7.2f GB/s %10.3f   %6.2fx (glibc memset: %.2f GB/s)\n",
               "mem.set", tiers[ti], (double)sz / tk, (tk / (double)sz) * ghz, tb / tk, (double)sz / tb);

        memcpy(b, a, sz);
        tk = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(a); sink_u64 = k_mem_eq(a, b, sz); });
        double teq_c = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(a); sink_u64 = c_eq_u64(a, b, sz); });
        tb = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(a); sink_u64 = (v_memcmp(a, b, sz) == 0); });
        printf("%-16s %-21s %7.2f GB/s %10.3f   %6.2fx (C eq: %.2f GB/s; memcmp==0: %.2f GB/s)\n",
               "mem.eq", tiers[ti], (double)sz / tk, (tk / (double)sz) * ghz, teq_c / tk, (double)sz / teq_c, (double)sz / tb);

        b[sz - 1] = 0xEE;
        tk = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(b); sink_u64 = k_mem_find_byte(b, sz, 0xEE).index; });
        tb = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(b); sink_u64 = (uint64_t)((uint8_t *)v_memchr(b, 0xEE, sz) - b); });
        printf("%-16s %-21s %7.2f GB/s %10.3f   %6.2fx (glibc memchr: %.2f GB/s)\n",
               "mem.find_byte", tiers[ti], (double)sz / tk, (tk / (double)sz) * ghz, tb / tk, (double)sz / tb);

        tk = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(a); sink_u64 = k_mem_count_byte(a, sz, 0x2A); });
        tb = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(a); sink_u64 = c_count_byte(a, sz, 0x2A); });
        printf("%-16s %-21s %7.2f GB/s %10.3f   %6.2fx (GCC -O3: %.2f GB/s)\n",
               "mem.count_byte", tiers[ti], (double)sz / tk, (tk / (double)sz) * ghz, tb / tk, (double)sz / tb);
    }

    printf("\n=== C. Floating-Point Dot Product: Equivalent Semantics Baselines (GFLOP/s, estimated cyc/elem) ===\n");
    printf("%-24s %-21s %12s %11s\n", "Implementation", "Working Set", "GFLOP/s", "est. cyc/el");
    for (int ti = 0; ti < 3; ti++) {
        size_t nf32 = sizes[ti] / sizeof(float), nf64 = sizes[ti] / sizeof(double), it = iters[ti];
        double t;
        t = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(fa); sink_f32 = k_f32_dot(fa, fb, nf32); });
        printf("%-24s %-21s %7.2f GF/s %10.3f\n", "Sapphire f32.dot (non-fma)", tiers[ti], 2.0 * nf32 / t, (t / nf32) * ghz);
        t = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(fa); sink_f32 = k_f32_dot_fma(fa, fb, nf32); });
        printf("%-24s %-21s %7.2f GF/s %10.3f\n", "Sapphire f32.dot_fma", tiers[ti], 2.0 * nf32 / t, (t / nf32) * ghz);
        t = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(fa); sink_f32 = c_strict_f32_dot(fa, fb, nf32); });
        printf("%-24s %-21s %7.2f GF/s %10.3f\n", "GCC -O3 strict f32", tiers[ti], 2.0 * nf32 / t, (t / nf32) * ghz);
        t = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(fa); sink_f32 = c_4acc_f32_dot(fa, fb, nf32); });
        printf("%-24s %-21s %7.2f GF/s %10.3f\n", "GCC -O3 4-acc C f32", tiers[ti], 2.0 * nf32 / t, (t / nf32) * ghz);
        t = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(fa); sink_f32 = gcc_fast_f32_dot(fa, fb, nf32); });
        printf("%-24s %-21s %7.2f GF/s %10.3f\n", "GCC -O3 -ffast-math f32", tiers[ti], 2.0 * nf32 / t, (t / nf32) * ghz);
        t = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(fa); sink_f32 = clang_fast_f32_dot(fa, fb, nf32); });
        printf("%-24s %-21s %7.2f GF/s %10.3f\n", "Clang -O3 -ffast-math", tiers[ti], 2.0 * nf32 / t, (t / nf32) * ghz);

        t = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(da); sink_f64 = k_f64_dot(da, db, nf64); });
        printf("%-24s %-21s %7.2f GF/s %10.3f\n", "Sapphire f64.dot (non-fma)", tiers[ti], 2.0 * nf64 / t, (t / nf64) * ghz);
        t = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(da); sink_f64 = k_f64_dot_fma(da, db, nf64); });
        printf("%-24s %-21s %7.2f GF/s %10.3f\n", "Sapphire f64.dot_fma", tiers[ti], 2.0 * nf64 / t, (t / nf64) * ghz);
        t = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(da); sink_f64 = c_strict_f64_dot(da, db, nf64); });
        printf("%-24s %-21s %7.2f GF/s %10.3f\n", "GCC -O3 strict f64", tiers[ti], 2.0 * nf64 / t, (t / nf64) * ghz);
        t = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(da); sink_f64 = c_4acc_f64_dot(da, db, nf64); });
        printf("%-24s %-21s %7.2f GF/s %10.3f\n", "GCC -O3 4-acc C f64", tiers[ti], 2.0 * nf64 / t, (t / nf64) * ghz);
        t = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(da); sink_f64 = gcc_fast_f64_dot(da, db, nf64); });
        printf("%-24s %-21s %7.2f GF/s %10.3f\n", "GCC -O3 -ffast-math f64", tiers[ti], 2.0 * nf64 / t, (t / nf64) * ghz);
        t = TIME_MEDIAN_NS(it, { BENCH_CLOBBER(da); sink_f64 = clang_fast_f64_dot(da, db, nf64); });
        printf("%-24s %-21s %7.2f GF/s %10.3f\n", "Clang -O3 -ffast-math", tiers[ti], 2.0 * nf64 / t, (t / nf64) * ghz);
    }

    free(a); free(b); free(fa); free(fb); free(da); free(db);
}
#endif

int main(void) {
    test_feature_probe();
    test_guard_pages();
    test_abi_preservation();
    test_numerical_edge_cases();
    test_randomized_differential();
    printf("STD_SIMD_OK\n");
#ifdef DO_BENCH
    run_benchmarks();
#endif
    return 0;
}
EOF

BENCH_DEF=""
if [ "$RUN_BENCH" -eq 1 ]; then
    BENCH_DEF="-DDO_BENCH"
fi

$A64_CC -O3 $BENCH_DEF "$TMP/test_main.c" "$TMP/a64_lib.o" "$TMP/gcc_fast.o" "$TMP/clang_fast.o" -lm -o "$TMP/test_gcc"
if [ "$RUN_BENCH" -eq 1 ]; then
    echo "--- Hardware & Toolchain Metadata ---"
    uname -srm
    lscpu | grep -E 'Architecture:|Vendor ID:|CPU\(s\):|L1d|L2' || true
    lscpu -C 2>/dev/null || true
    $A64_CC --version | head -n 1
    $A64_CLANG --version | head -n 1
    out_gcc=$(taskset -c 0 run_a64 "$TMP/test_gcc")
else
    out_gcc=$(run_a64 "$TMP/test_gcc")
fi

if ! printf '%s\n' "$out_gcc" | head -n 1 | grep -qx 'STD_SIMD_OK'; then
    echo "FAIL: GCC native AArch64 std/simd verification failed:"
    echo "$out_gcc"; exit 1
fi
echo "PASS: Native AArch64 guard-page, ABI (x19..x28, d8..d15, FPCR), numerical edge-case, feature-decode & randomized diff tests passed (GCC)!"
if [ "$RUN_BENCH" -eq 1 ]; then
    printf '%s\n' "$out_gcc" | tail -n +2
fi

$A64_CLANG -O3 -fuse-ld=lld "$TMP/test_main.c" "$TMP/a64_lib.o" "$TMP/gcc_fast.o" "$TMP/clang_fast.o" -lm -o "$TMP/test_clang"
out_clang=$(run_a64 "$TMP/test_clang")
if [ "$out_clang" != "STD_SIMD_OK" ]; then
    echo "FAIL: Clang+LLD native AArch64 verification failed: $out_clang"; exit 1
fi
echo "PASS: Native AArch64 suite passed with Clang + LLVM LLD!"
echo "=== ALL AARCH64 & CROSS-ARCH STD/SIMD TESTS PASSED ==="
