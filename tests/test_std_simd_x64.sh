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
export k_mem_copy_avx2, function
export k_mem_set_avx2, function
export k_mem_zero_avx2, function
export k_mem_eq_avx2, function
export k_mem_cmp_avx2, function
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
k_mem_cmp:             jmp smem.cmp
k_mem_find_byte:       jmp smem.find_byte
k_mem_count_byte:      jmp smem.count_byte
k_mem_xor_buf:         jmp smem.xor_buf
k_mem_copy_avx2:       jmp smem.copy_avx2
k_mem_set_avx2:        jmp smem.set_avx2
k_mem_zero_avx2:       jmp smem.zero_avx2
k_mem_eq_avx2:         jmp smem.eq_avx2
k_mem_cmp_avx2:        jmp smem.cmp_avx2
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

./sapphire build --target x86 --emit obj "$TMP/x64_lib.asm" -o "$TMP/x64_lib.o"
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
extern void *k_mem_copy_avx2(void *dst, const void *src, size_t n);
extern void *k_mem_set_avx2(void *dst, int byte_val, size_t n);
extern void *k_mem_zero_avx2(void *dst, size_t n);
extern uint64_t k_mem_eq_avx2(const void *a, const void *b, size_t n);
extern int64_t  k_mem_cmp_avx2(const void *a, const void *b, size_t n);
extern SapphireFindResult k_mem_find_byte_avx2(const void *ptr, size_t n, int byte_val);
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
            CHECK(k_mem_cmp(p1, p2, len) == 0, "sse2 gp cmp eq");
            if (len > 0) {
                p1[len - 1] ^= 0x55;
                int64_t w = (int64_t)p1[len - 1] - (int64_t)p2[len - 1];
                CHECK(k_mem_cmp(p1, p2, len) == w, "sse2 gp cmp diff");
                if (k_cpu_has_avx2()) CHECK(k_mem_cmp_avx2(p1, p2, len) == w, "avx2 gp cmp diff");
                p1[len - 1] ^= 0x55;
            }
            if (k_cpu_has_avx2()) {
                CHECK(k_mem_copy_avx2(p1, p2, len) == p1 && memcmp(p1, p2, len) == 0, "avx2 gp copy");
                CHECK(k_mem_eq_avx2(p1, p2, len) == 1, "avx2 gp eq");
                CHECK(k_mem_cmp_avx2(p1, p2, len) == 0, "avx2 gp cmp eq");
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
                SapphireFindResult fr = k_mem_find_byte_avx2(src, len, 0x2A);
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
    /* Compare MXCSR control bits (bits 6..15); bits 0..5 are sticky IEEE-754 status flags (equivalent to AArch64 FPSR). */
    CHECK((read_mxcsr() & ~0x3Fu) == (mxcsr0 & ~0x3Fu), "MXCSR control bits modified unexpectedly!");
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
    # Verify all exported x86-64 symbols (SSE2, AVX2, AVX2+FMA3, ABI trampoline)
    sym_cnt=$(readelf -Ws "$TMP/libstdsimd_x64.so" | grep -cE 'GLOBAL DEFAULT.*k_(cpu|mem|f32|f64)_|abi_call_x64' || true)
    if [ "$sym_cnt" -lt 50 ]; then
        echo "FAIL: expected >= 50 exported x86-64 std/simd symbols (got $sym_cnt)"; exit 1
    fi
    # Execute a freestanding pure-Sapphire x86-64 ELF64 binary under qemu-x86_64 -cpu max (no x86-64 C sysroot needed!)
    cat > "$TMP/x64_qemu_rt.asm" <<'ASM_EOF'
bits 64
org 0x400000
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/mem.hydro" as mem
import "std/os/linux.asm" as linux
import "std/arch/cpu.asm" as cpu
import "std/mem_simd.hydro" as smem
import "std/math/vec_f32.hydro" as sf32
import "std/math/vec_f64.hydro" as sf64

ehdr:
    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
    fill 8, 0
    word elf.ET_EXEC, elf.EM_X86_64
    dword elf.EV_CURRENT
    qword _start, phdr - ehdr, 0
    dword 0
    word elf.Elf64Ehdr.SIZE, elf.Elf64Phdr.SIZE, 1, 0, 0, 0
phdr:
    dword elf.PT_LOAD, elf.PF_R | elf.PF_W | elf.PF_X
    qword 0, ehdr, ehdr, file_end - ehdr, file_end - ehdr, 0x1000

_start:
    and rsp, -16
    call cpu.has_avx2
    test rax, rax
    jz .fail
    call cpu.has_avx2_fma
    test rax, rax
    jz .fail
    lea rdi, [rel buf_a]
    mov rsi, 0x5a
    mov rdx, 73
    call smem.set_avx2
    lea rdi, [rel buf_b]
    lea rsi, [rel buf_a]
    mov rdx, 73
    call smem.copy_avx2
    lea rdi, [rel buf_a]
    lea rsi, [rel buf_b]
    mov rdx, 73
    call smem.eq_avx2
    cmp rax, 1
    jne .fail
    lea rdi, [rel buf_b]
    mov rsi, 73
    mov rdx, 0x5a
    call smem.count_byte_avx2
    cmp rax, 73
    jne .fail
    lea rdi, [rel vec_a]
    lea rsi, [rel vec_a]
    mov rdx, 9
    call sf32.dot
    movd eax, xmm0
    cmp eax, 0x438e8000
    jne .fail
    lea rdi, [rel vec_a]
    lea rsi, [rel vec_a]
    mov rdx, 9
    call sf32.dot_avx2
    movd eax, xmm0
    cmp eax, 0x438e8000
    jne .fail
    lea rdi, [rel vec_a]
    lea rsi, [rel vec_a]
    mov rdx, 9
    call sf32.dot_fma
    movd eax, xmm0
    cmp eax, 0x438e8000
    jne .fail
    lea rdi, [rel fma_y_avx2]
    lea rsi, [rel fma_x]
    mov rdx, 8
    movss xmm0, [rel fma_a]
    call sf32.axpy_avx2
    mov eax, [rel fma_y_avx2]
    test eax, eax
    jnz .fail
    lea rdi, [rel fma_y_fma]
    lea rsi, [rel fma_x]
    mov rdx, 8
    movss xmm0, [rel fma_a]
    call sf32.axpy_fma
    mov eax, [rel fma_y_fma]
    cmp eax, 0x28800000
    jne .fail
    lea rdi, [rel dvec_a]
    lea rsi, [rel dvec_a]
    mov rdx, 5
    call sf64.dot_fma
    movq rax, xmm0
    mov rcx, 0x404b800000000000
    cmp rax, rcx
    jne .fail
    mov rdi, sys.STDOUT
    lea rsi, [rel s_ok]
    mov rdx, s_ok_end - s_ok
    call linux.write_all
    xor rdi, rdi
    call linux.exit
.fail:
    mov rdi, 1
    call linux.exit

emit mem.text
emit linux.text
emit cpu.text
emit smem.text
emit smem.text_avx2
emit sf32.text
emit sf32.text_avx2
emit sf32.text_avx2_fma
emit sf64.text
emit sf64.text_avx2
emit sf64.text_avx2_fma

align 32
vec_a:      f32 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0
align 32
dvec_a:     f64 1.0, 2.0, 3.0, 4.0, 5.0
align 32
fma_a:      dword 0x3f800001
fma_x:      dword 0x3f800001, 0x3f800001, 0x3f800001, 0x3f800001, 0x3f800001, 0x3f800001, 0x3f800001, 0x3f800001
fma_y_avx2: dword 0xbf800002, 0xbf800002, 0xbf800002, 0xbf800002, 0xbf800002, 0xbf800002, 0xbf800002, 0xbf800002
fma_y_fma:  dword 0xbf800002, 0xbf800002, 0xbf800002, 0xbf800002, 0xbf800002, 0xbf800002, 0xbf800002, 0xbf800002
s_ok:       byte "X64_FREESTANDING_SIMD_AVX2_FMA3_OK\n"
s_ok_end:
align 32
buf_a:      fill 128, 0
buf_b:      fill 128, 0
file_end:
ASM_EOF
    ./sapphire build --target x86 "$TMP/x64_qemu_rt.asm" -o "$TMP/x64_qemu_rt"
    chmod +x "$TMP/x64_qemu_rt"
    out=$(qemu-x86_64 -cpu max "$TMP/x64_qemu_rt")
    echo "PASS: x86-64 shared library exports $sym_cnt symbols & qemu-x86_64 freestanding runtime succeeded: $out"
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
