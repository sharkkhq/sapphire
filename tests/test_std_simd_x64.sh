#!/usr/bin/env bash
set -euo pipefail

# Native x86-64 verification harness for std/simd/
# - Builds & links x86-64 ELF64 .o (SSE2 + AVX2-only + AVX2+FMA3 + ABI sentinel trampoline)
# - Runs natively on x86_64 hosts or under qemu-x86_64 if installed
# - On AArch64-only hosts without qemu-x86_64, verifies object linkability and explicitly
#   reports that native x86-64 execution is pending on an x86-64 machine.

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

CLANG_FLAGS=""
if ! printf 'int main(void){return 0;}\n' | clang -x c - -o "$TMP/probe" >/dev/null 2>&1; then
    CLANG_FLAGS="--no-default-config"
fi

echo "=== x86-64 std/simd/ Object Build, ABI/Guard-Page/31B-Align Harness ==="

cat > "$TMP/x64_lib.asm" <<'EOF'
bits 64
import "std/simd/cpu.asm" as cpu
import "std/simd/mem.asm" as smem
import "std/simd/f32.asm" as sf32
import "std/simd/f64.asm" as sf64

export k_cpu_features, function
export k_cpu_has_avx2, function
export k_cpu_has_fma3, function
export k_cpu_has_avx2_fma, function
export k_cpu_decode_x86, function

export k_mem_copy, function
export k_mem_set, function
export k_mem_zero, function
export k_mem_eq, function
export k_mem_find_byte, function
export k_mem_count_byte, function
export k_mem_xor_buf, function
export k_mem_copy_avx2, function
export k_mem_set_avx2, function
export k_mem_zero_avx2, function
export k_mem_eq_avx2, function
export k_mem_find_byte_avx2, function
export k_mem_count_byte_avx2, function
export k_mem_xor_buf_avx2, function

export k_f32_add, function
export k_f32_sub, function
export k_f32_mul, function
export k_f32_scale, function
export k_f32_axpy, function
export k_f32_dot, function
export k_f32_sum, function
export k_f32_min, function
export k_f32_max, function
export k_f32_l2_norm, function
export k_f32_add_avx2, function
export k_f32_sub_avx2, function
export k_f32_mul_avx2, function
export k_f32_scale_avx2, function
export k_f32_axpy_avx2, function
export k_f32_dot_avx2, function
export k_f32_sum_avx2, function
export k_f32_axpy_fma, function
export k_f32_dot_fma, function

export k_f64_add, function
export k_f64_sub, function
export k_f64_mul, function
export k_f64_scale, function
export k_f64_axpy, function
export k_f64_dot, function
export k_f64_sum, function
export k_f64_l2_norm, function
export k_f64_add_avx2, function
export k_f64_sub_avx2, function
export k_f64_mul_avx2, function
export k_f64_scale_avx2, function
export k_f64_axpy_avx2, function
export k_f64_dot_avx2, function
export k_f64_sum_avx2, function
export k_f64_axpy_fma, function
export k_f64_dot_fma, function

export abi_call_x64, function

region text, alloc, exec, align=16
k_cpu_features:        jmp cpu.features
k_cpu_has_avx2:        jmp cpu.has_avx2
k_cpu_has_fma3:        jmp cpu.has_fma3
k_cpu_has_avx2_fma:    jmp cpu.has_avx2_fma
k_cpu_decode_x86:      jmp cpu.decode_x86_features

k_mem_copy:            jmp smem.copy
k_mem_set:             jmp smem.set
k_mem_zero:            jmp smem.zero
k_mem_eq:              jmp smem.eq
k_mem_find_byte:       jmp smem.find_byte
k_mem_count_byte:      jmp smem.count_byte
k_mem_xor_buf:         jmp smem.xor_buf
k_mem_copy_avx2:       jmp smem.copy_avx2
k_mem_set_avx2:        jmp smem.set_avx2
k_mem_zero_avx2:       jmp smem.zero_avx2
k_mem_eq_avx2:         jmp smem.eq_avx2
k_mem_find_byte_avx2:  jmp smem.find_byte_avx2
k_mem_count_byte_avx2: jmp smem.count_byte_avx2
k_mem_xor_buf_avx2:    jmp smem.xor_buf_avx2

k_f32_add:             jmp sf32.add
k_f32_sub:             jmp sf32.sub
k_f32_mul:             jmp sf32.mul
k_f32_scale:           jmp sf32.scale
k_f32_axpy:            jmp sf32.axpy
k_f32_dot:             jmp sf32.dot
k_f32_sum:             jmp sf32.sum
k_f32_min:             jmp sf32.min
k_f32_max:             jmp sf32.max
k_f32_l2_norm:         jmp sf32.l2_norm
k_f32_add_avx2:        jmp sf32.add_avx2
k_f32_sub_avx2:        jmp sf32.sub_avx2
k_f32_mul_avx2:        jmp sf32.mul_avx2
k_f32_scale_avx2:      jmp sf32.scale_avx2
k_f32_axpy_avx2:       jmp sf32.axpy_avx2
k_f32_dot_avx2:        jmp sf32.dot_avx2
k_f32_sum_avx2:        jmp sf32.sum_avx2
k_f32_axpy_fma:        jmp sf32.axpy_fma
k_f32_dot_fma:         jmp sf32.dot_fma

k_f64_add:             jmp sf64.add
k_f64_sub:             jmp sf64.sub
k_f64_mul:             jmp sf64.mul
k_f64_scale:           jmp sf64.scale
k_f64_axpy:            jmp sf64.axpy
k_f64_dot:             jmp sf64.dot
k_f64_sum:             jmp sf64.sum
k_f64_l2_norm:         jmp sf64.l2_norm
k_f64_add_avx2:        jmp sf64.add_avx2
k_f64_sub_avx2:        jmp sf64.sub_avx2
k_f64_mul_avx2:        jmp sf64.mul_avx2
k_f64_scale_avx2:      jmp sf64.scale_avx2
k_f64_axpy_avx2:       jmp sf64.axpy_avx2
k_f64_dot_avx2:        jmp sf64.dot_avx2
k_f64_sum_avx2:        jmp sf64.sum_avx2
k_f64_axpy_fma:        jmp sf64.axpy_fma
k_f64_dot_fma:         jmp sf64.dot_fma

// abi_call_x64(fn, a0, a1, a2, a3, fp_arg) -> 1 if callee-saved rbx/rbp/r12..r15 preserved
// SysV AMD64: rdi=fn, rsi=a0, rdx=a1, rcx=a2, r8=a3, xmm0=fp_arg
abi_call_x64:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8                      // 16-byte stack alignment before call
    mov rax, rdi
    mov rdi, rsi
    mov rsi, rdx
    mov rdx, rcx
    mov rcx, r8
    mov rbx, 0x1111222233334444
    mov rbp, 0x2222333344445555
    mov r12, 0x3333444455556666
    mov r13, 0x4444555566667777
    mov r14, 0x5555666677778888
    mov r15, 0x6666777788889999
    call rax
    xor r10, r10
    mov r11, 0x1111222233334444
    xor rbx, r11
    or r10, rbx
    mov r11, 0x2222333344445555
    xor rbp, r11
    or r10, rbp
    mov r11, 0x3333444455556666
    xor r12, r11
    or r10, r12
    mov r11, 0x4444555566667777
    xor r13, r11
    or r10, r13
    mov r11, 0x5555666677778888
    xor r14, r11
    or r10, r14
    mov r11, 0x6666777788889999
    xor r15, r11
    or r10, r15
    xor eax, eax
    test r10, r10
    sete al
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

emit cpu.text
emit smem.text
emit smem.text_avx2
emit sf32.text
emit sf32.text_avx2
emit sf32.text_avx2_fma
emit sf64.text
emit sf64.text_avx2
emit sf64.text_avx2_fma
end
EOF

./kyogre as --arch x86 --format elf64-obj -I . "$TMP/x64_lib.asm" -o "$TMP/x64_lib.o"
ld.lld -shared "$TMP/x64_lib.o" -o "$TMP/libstdsimd_x64.so"
echo "PASS: x86-64 ELF64 .o (SSE2 + AVX2 + AVX2/FMA3 + ABI trampoline) assembled & linked via ld.lld!"

cat > "$TMP/test_x64.c" <<'EOF'
#define _GNU_SOURCE
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

typedef struct { uint64_t index; uint64_t ok; } KyogreFindResult;

extern uint64_t k_cpu_features(void);
extern uint64_t k_cpu_has_avx2(void);
extern uint64_t k_cpu_has_fma3(void);
extern uint64_t k_cpu_has_avx2_fma(void);
extern uint64_t k_cpu_decode_x86(uint64_t max_leaf, uint64_t l1_ecx, uint64_t l7_ebx, uint64_t xcr0);
extern void *k_mem_copy(void *dst, const void *src, size_t n);
extern void *k_mem_set(void *dst, int byte_val, size_t n);
extern void *k_mem_zero(void *dst, size_t n);
extern uint64_t k_mem_eq(const void *a, const void *b, size_t n);
extern KyogreFindResult k_mem_find_byte(const void *ptr, size_t n, int byte_val);
extern uint64_t k_mem_count_byte(const void *ptr, size_t n, int byte_val);
extern void *k_mem_xor_buf(void *dst, const void *src, size_t n);
extern void *k_mem_copy_avx2(void *dst, const void *src, size_t n);
extern void *k_mem_set_avx2(void *dst, int byte_val, size_t n);
extern void *k_mem_zero_avx2(void *dst, size_t n);
extern uint64_t k_mem_eq_avx2(const void *a, const void *b, size_t n);
extern KyogreFindResult k_mem_find_byte_avx2(const void *ptr, size_t n, int byte_val);
extern uint64_t k_mem_count_byte_avx2(const void *ptr, size_t n, int byte_val);
extern void *k_mem_xor_buf_avx2(void *dst, const void *src, size_t n);

extern void k_f32_axpy(float *dst, const float *x, size_t n, float alpha);
extern float k_f32_dot(const float *a, const float *b, size_t n);
extern float k_f32_min(const float *a, size_t n);
extern float k_f32_max(const float *a, size_t n);
extern float k_f32_l2_norm(const float *a, size_t n);
extern void k_f32_axpy_avx2(float *dst, const float *x, size_t n, float alpha);
extern float k_f32_dot_avx2(const float *a, const float *b, size_t n);
extern void k_f32_axpy_fma(float *dst, const float *x, size_t n, float alpha);
extern float k_f32_dot_fma(const float *a, const float *b, size_t n);

extern void k_f64_axpy(double *dst, const double *x, size_t n, double alpha);
extern double k_f64_dot(const double *a, const double *b, size_t n);
extern double k_f64_l2_norm(const double *a, size_t n);
extern void k_f64_axpy_avx2(double *dst, const double *x, size_t n, double alpha);
extern double k_f64_dot_avx2(const double *a, const double *b, size_t n);
extern void k_f64_axpy_fma(double *dst, const double *x, size_t n, double alpha);
extern double k_f64_dot_fma(const double *a, const double *b, size_t n);

extern uint64_t abi_call_x64(const void *fn, uint64_t a0, uint64_t a1, uint64_t a2, uint64_t a3, double fp);

#define CHECK(cond, msg, ...) do { \
    if (!(cond)) { fprintf(stderr, "FAIL: " msg "\n", ##__VA_ARGS__); exit(1); } \
} while (0)

static uint32_t read_mxcsr(void) {
    uint32_t v = 0;
    __asm__ volatile("stmxcsr %0" : "=m"(v));
    return v;
}

int main(void) {
    uint64_t feats = k_cpu_features();
    CHECK((feats & 1) == 1, "x86-64 baseline SSE2 bit must be set");
    CHECK(k_cpu_has_avx2() == ((feats & 8) != 0), "has_avx2 consistent");
    CHECK(k_cpu_has_fma3() == ((feats & 16) != 0), "has_fma3 consistent");
    CHECK(k_cpu_has_avx2_fma() == (((feats & 24) == 24)), "has_avx2_fma consistent");
    /* Independent feature-decode checks */
    CHECK(k_cpu_decode_x86(7, (1u<<27)|(1u<<28), 1u<<5, 6) == (1|4|8), "decode AVX2 without FMA3");
    CHECK(k_cpu_decode_x86(7, (1u<<27)|(1u<<28)|(1u<<12), 0, 6) == (1|4|16), "decode FMA3 without AVX2");

    uint32_t mxcsr0 = read_mxcsr();
    size_t pgsz = (size_t)sysconf(_SC_PAGESIZE);
    uint8_t *m1 = mmap(NULL, 4 * pgsz, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *m2 = mmap(NULL, 4 * pgsz, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    mprotect(m1, pgsz, PROT_NONE); mprotect(m1 + 3 * pgsz, pgsz, PROT_NONE);
    mprotect(m2, pgsz, PROT_NONE); mprotect(m2 + 3 * pgsz, pgsz, PROT_NONE);

    /* Guard-page + alignment offsets 0..31 (full 256-bit YMM alignment sweep!) */
    for (size_t len = 0; len <= 140; len++) {
        for (int end_side = 0; end_side < 2; end_side++) {
            uint8_t *p1 = end_side ? (m1 + pgsz) : (m1 + 3 * pgsz - len);
            uint8_t *p2 = end_side ? (m2 + pgsz) : (m2 + 3 * pgsz - len);
            for (size_t i = 0; i < len; i++) p2[i] = (uint8_t)((i * 29 + 7) & 0xFF);
            CHECK(k_mem_copy(p1, p2, len) == p1 && memcmp(p1, p2, len) == 0, "sse2 gp copy");
            CHECK(k_mem_eq(p1, p2, len) == 1, "sse2 gp eq");
            if (k_cpu_has_avx2()) {
                CHECK(k_mem_copy_avx2(p1, p2, len) == p1 && memcmp(p1, p2, len) == 0, "avx2 gp copy");
                CHECK(k_mem_eq_avx2(p1, p2, len) == 1, "avx2 gp eq");
                CHECK(k_mem_set_avx2(p1, 0x5C, len) == p1, "avx2 gp set");
                CHECK(k_mem_zero_avx2(p1, len) == p1, "avx2 gp zero");
            }
        }
    }
    uint8_t a31[512], b31[512];
    for (size_t i = 0; i < sizeof(a31); i++) a31[i] = (uint8_t)(i * 13 + 3);
    for (size_t off = 0; off < 32; off++) {
        for (size_t len = 0; len <= 160; len += 7) {
            uint8_t *dst = b31 + 32 + off;
            uint8_t *src = a31 + 32 + ((off * 5) & 31);
            if (k_cpu_has_avx2()) {
                k_mem_copy_avx2(dst, src, len);
                CHECK(memcmp(dst, src, len) == 0, "avx2 align31 copy off=%zu len=%zu", off, len);
                CHECK(k_mem_eq_avx2(dst, src, len) == 1, "avx2 align31 eq");
                KyogreFindResult fr = k_mem_find_byte_avx2(src, len, 0x2A);
                const uint8_t *rf = memchr(src, 0x2A, len);
                CHECK(fr.ok == (rf != NULL), "avx2 align31 find");
                uint64_t rc = 0; for (size_t k = 0; k < len; k++) rc += (src[k] == 0x2A);
                CHECK(k_mem_count_byte_avx2(src, len, 0x2A) == rc, "avx2 align31 count");
                k_mem_xor_buf_avx2(dst, src, len);
                for (size_t k = 0; k < len; k++) CHECK(dst[k] == 0, "avx2 align31 xor");
            }
        }
    }

    /* Numerical edge cases + FMA vs non-FMA rounding check */
    float f_huge[4] = { 1e35f, 1e35f, 1e35f, 1e35f };
    float f_sub[4]  = { 1e-42f, 1e-42f, 1e-42f, 1e-42f };
    CHECK(fabsf(k_f32_l2_norm(f_huge, 4) - 2e35f) / 2e35f < 1e-6f, "x64 f32 l2_norm huge");
    CHECK(fabsf(k_f32_l2_norm(f_sub, 4) - 2e-42f) / 2e-42f < 1e-3f, "x64 f32 l2_norm subnormal");
    float fnan[5] = { 1.0f, 2.0f, NAN, 4.0f, 5.0f };
    CHECK(isnan(k_f32_min(fnan, 5)) && isnan(k_f32_max(fnan, 5)) && isnan(k_f32_l2_norm(fnan, 5)), "x64 NaN prop");

    float fa1 = 1.0f + ldexpf(1.0f, -23), fc1 = -(1.0f + ldexpf(1.0f, -22));
    float y_sse[8], y_avx2[8], y_fma[8], xv[8];
    for (int i = 0; i < 8; i++) { y_sse[i] = y_avx2[i] = y_fma[i] = fc1; xv[i] = fa1; }
    k_f32_axpy(y_sse, xv, 8, fa1);
    CHECK(y_sse[0] == 0.0f, "x64 SSE2 axpy non-fused");
    if (k_cpu_has_avx2()) {
        k_f32_axpy_avx2(y_avx2, xv, 8, fa1);
        CHECK(y_avx2[0] == 0.0f, "x64 AVX2 axpy_avx2 non-fused");
    }
    if (k_cpu_has_avx2_fma()) {
        k_f32_axpy_fma(y_fma, xv, 8, fa1);
        CHECK(y_fma[0] == ldexpf(1.0f, -46), "x64 AVX2+FMA3 axpy_fma fused");
    }

    CHECK(abi_call_x64((const void *)k_mem_copy, (uint64_t)b31, (uint64_t)a31, 131, 0, 0.0) == 1, "x64 ABI mem.copy");
    CHECK(abi_call_x64((const void *)k_f32_l2_norm, (uint64_t)f_huge, 4, 0, 0, 0.0) == 1, "x64 ABI f32.l2_norm");
    CHECK(read_mxcsr() == mxcsr0, "MXCSR modified unexpectedly!");
    munmap(m1, 4 * pgsz); munmap(m2, 4 * pgsz);
    printf("X64_STD_SIMD_OK (feats=0x%llx)\n", (unsigned long long)feats);
    return 0;
}
EOF

HOST_ARCH=$(uname -m)
if [ "$HOST_ARCH" = "x86_64" ]; then
    clang $CLANG_FLAGS -O3 "$TMP/test_x64.c" "$TMP/x64_lib.o" -lm -o "$TMP/test_x64"
    out=$("$TMP/test_x64")
    echo "PASS: Native x86-64 execution succeeded: $out"
elif command -v qemu-x86_64 >/dev/null 2>&1; then
    clang $CLANG_FLAGS --target=x86_64-linux-gnu -O3 -fuse-ld=lld "$TMP/test_x64.c" "$TMP/x64_lib.o" -lm -o "$TMP/test_x64"
    out=$(qemu-x86_64 "$TMP/test_x64")
    echo "PASS: Emulated x86-64 execution (qemu-x86_64) succeeded: $out"
else
    # Verify all exported x86-64 symbols (SSE2, AVX2, AVX2+FMA3, ABI trampoline) are present in libstdsimd_x64.so
    sym_cnt=$(readelf -Ws "$TMP/libstdsimd_x64.so" | grep -cE 'GLOBAL DEFAULT.*k_(cpu|mem|f32|f64)_|abi_call_x64' || true)
    if [ "$sym_cnt" -lt 50 ]; then
        echo "FAIL: expected >= 50 exported x86-64 std/simd symbols (got $sym_cnt)"; exit 1
    fi
    echo "PASS: x86-64 shared library exports $sym_cnt verified symbols (SSE2 + AVX2 + AVX2/FMA3 + ABI trampoline)!"
    echo "NOTE: Native x86-64 execution SKIPPED (host is $HOST_ARCH and qemu-x86_64 is not installed)."
    echo "      Run tests/test_std_simd_x64.sh on an x86-64 host to complete native x86-64 runtime verification."
fi
