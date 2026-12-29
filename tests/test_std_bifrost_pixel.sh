#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. std/bifrost/drivers/cpu_pixel.hydro 0-Byte Import & Layer 1 Freestanding Boundary ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/bifrost/drivers/cpu_pixel.hydro" as px
EOF
for tgt in sysv_x64 aapcs64 win64_x64 win64_a64 darwin_x64 darwin_a64; do
	./sapphire build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: importing std/bifrost/drivers/cpu_pixel.hydro emitted $sz bytes on $tgt"
		exit 1
	fi
done
if grep -nE '^\s*import |(\bos/linux\b|\babi/linux\b|\bsyscall\b|\bsvc\b)' std/bifrost/drivers/cpu_pixel.hydro | grep -v 'import "std/bifrost/pixel.hydro" as pixel'; then
	echo "FAIL: std/bifrost/drivers/cpu_pixel.hydro must remain Layer 1 freestanding (only std/bifrost/pixel.hydro allowed)"
	exit 1
fi
if grep -nE '^\s*import |(\bos/linux\b|\babi/linux\b|\bsyscall\b|\bsvc\b)' std/bifrost/pixel.hydro; then
	echo "FAIL: std/bifrost/pixel.hydro must remain dependency-free and Layer 1 freestanding"
	exit 1
fi
echo "PASS: 0-byte import on all 6 ABIs, Layer 1 freestanding!"

echo "=== 2. 6-ABI Contract, Pin-Safe, Lint & Fmt Proof ==="
./sapphire check \
	--target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt std/bifrost/drivers/cpu_pixel.hydro
echo "PASS: common 6-ABI contract/fmt/lint proof clean!"

echo "=== 3. Dual-Arch Runtime Differential & Guard-Page Tests ==="
cat > "$TMP/lib_wrap.asm" <<'EOF'
import "std/arch/cpu.asm" as cpu
import "std/bifrost/drivers/cpu_pixel.hydro" as px

export k_cpu_has_avx2, function
export k_swizzle_rb_row, function
export k_swizzle_rb_rect, function
export k_fill_u32_rect, function
export k_premul_rgba8_to_bgra8, function
export k_unpremul_bgra8_to_rgba8, function

if_arch x86_64
	export k_swizzle_rb_row_avx2, function
	export k_swizzle_rb_rect_avx2, function
	export k_fill_u32_rect_avx2, function
end

region text, alloc, exec, align=16
	emit cpu.text
	emit px.text
	if_arch x86_64
		emit px.text_avx2
	end

	align 4
	k_cpu_has_avx2:
		if_arch x86_64
			jmp cpu.has_avx2
		else
			b cpu.has_avx2
		end
	k_swizzle_rb_row:
		if_arch x86_64
			jmp px.swizzle_rb_row
		else
			b px.swizzle_rb_row
		end
	k_swizzle_rb_rect:
		if_arch x86_64
			jmp px.swizzle_rb_rect
		else
			b px.swizzle_rb_rect
		end
	k_fill_u32_rect:
		if_arch x86_64
			jmp px.fill_u32_rect
		else
			b px.fill_u32_rect
		end
	k_premul_rgba8_to_bgra8:
		if_arch x86_64
			jmp px.premul_rgba8_to_bgra8
		else
			b px.premul_rgba8_to_bgra8
		end
	k_unpremul_bgra8_to_rgba8:
		if_arch x86_64
			jmp px.unpremul_bgra8_to_rgba8
		else
			b px.unpremul_bgra8_to_rgba8
		end
	if_arch x86_64
		k_swizzle_rb_row_avx2:
			jmp px.swizzle_rb_row_avx2
		k_swizzle_rb_rect_avx2:
			jmp px.swizzle_rb_rect_avx2
		k_fill_u32_rect_avx2:
			jmp px.fill_u32_rect_avx2
	end

	emit px.rodata
end
EOF

cat > "$TMP/test_main.c" <<'EOF'
#define _GNU_SOURCE
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

extern uint64_t k_cpu_has_avx2(void);
extern void k_swizzle_rb_row(uint32_t *pixels, uint64_t count);
extern void k_swizzle_rb_rect(uint32_t *pixels, uint64_t stride_px, uint64_t width, uint64_t height);
extern void k_fill_u32_rect(uint32_t *pixels, uint64_t stride_px, uint64_t dims_wh, uint32_t color);
extern void k_premul_rgba8_to_bgra8(uint8_t *dst, const uint8_t *src, uint64_t count);
extern void k_unpremul_bgra8_to_rgba8(uint8_t *dst, const uint8_t *src, uint64_t count);

#if defined(__x86_64__)
extern void k_swizzle_rb_row_avx2(uint32_t *pixels, uint64_t count);
extern void k_swizzle_rb_rect_avx2(uint32_t *pixels, uint64_t stride_px, uint64_t width, uint64_t height);
extern void k_fill_u32_rect_avx2(uint32_t *pixels, uint64_t stride_px, uint64_t dims_wh, uint32_t color);
#endif

#define CHECK(cond, msg, ...) do { \
	if (!(cond)) { fprintf(stderr, "FAIL: " msg "\n", ##__VA_ARGS__); exit(1); } \
} while (0)

typedef struct {
	uint8_t *base;
	uint8_t *lo;
	uint8_t *hi;
	size_t map_len;
} Guard;

static Guard guard_alloc(size_t data_bytes) {
	size_t pgsz = (size_t)sysconf(_SC_PAGESIZE);
	size_t pages = (data_bytes + pgsz - 1) / pgsz;
	if (pages == 0) pages = 1;
	Guard g;
	g.map_len = (pages + 2) * pgsz;
	g.base = mmap(NULL, g.map_len, PROT_READ | PROT_WRITE,
	              MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
	CHECK(g.base != MAP_FAILED, "mmap failed");
	CHECK(mprotect(g.base, pgsz, PROT_NONE) == 0, "mprotect lo");
	CHECK(mprotect(g.base + (pages + 1) * pgsz, pgsz, PROT_NONE) == 0, "mprotect hi");
	g.lo = g.base + pgsz;
	g.hi = g.lo + pages * pgsz;
	return g;
}

static void guard_free(Guard *g) {
	munmap(g->base, g->map_len);
}

static uint32_t rb_swap_ref(uint32_t v) {
	return (v & 0xFF00FF00u) | ((v & 0x000000FFu) << 16) | ((v >> 16) & 0x000000FFu);
}

static uint8_t premul_ref(uint8_t c, uint8_t a) {
	uint32_t t = (uint32_t)c * (uint32_t)a + 128u;
	return (uint8_t)((t + (t >> 8)) >> 8);
}

static uint8_t unpremul_ref(uint8_t c, uint8_t a) {
	if (a == 0) return 0;
	uint32_t q = ((uint32_t)c * 255u + (uint32_t)(a >> 1)) / (uint32_t)a;
	return (uint8_t)(q > 255u ? 255u : q);
}

static void test_rb_row(void) {
	Guard g = guard_alloc(34 * 4 + 64);
	for (uint64_t count = 0; count <= 33; count++) {
		for (int side = 0; side < 2; side++) {
			uint8_t *base = side ? g.lo : (g.hi - count * 4);
			size_t bytes = (size_t)count * 4;
			for (size_t i = 0; i < bytes; i++) base[i] = (uint8_t)(i * 37 + count * 11 + 5);
			uint8_t *tmp = malloc(bytes ? bytes : 1);
			CHECK(tmp != NULL, "malloc");
			if (bytes) memcpy(tmp, base, bytes);
			k_swizzle_rb_row((uint32_t *)base, count);
			for (uint64_t i = 0; i < count; i++) {
				uint32_t got;
				memcpy(&got, base + i * 4, 4);
				uint32_t orig;
				memcpy(&orig, tmp + i * 4, 4);
				CHECK(got == rb_swap_ref(orig), "rb_row count=%llu side=%d i=%llu",
				      (unsigned long long)count, side, (unsigned long long)i);
			}
			free(tmp);
		}
	}
	/* Unaligned base pointers and untouched sentinels */
	uint8_t buf[256];
	for (uint8_t *p = buf; p < buf + 256; p++) *p = 0xA5;
	for (size_t off = 1; off <= 3; off++) {
		for (uint64_t count = 1; count <= 17; count++) {
			memset(buf, 0xA5, sizeof(buf));
			uint8_t *p = buf + 32 + off;
			size_t bytes = (size_t)count * 4;
			for (size_t i = 0; i < bytes; i++) p[i] = (uint8_t)(i * 13 + off);
			uint8_t *ref = malloc(bytes);
			memcpy(ref, p, bytes);
			k_swizzle_rb_row((uint32_t *)p, count);
			for (uint64_t i = 0; i < count; i++) {
				uint32_t got, orig;
				memcpy(&got, p + i * 4, 4);
				memcpy(&orig, ref + i * 4, 4);
				CHECK(got == rb_swap_ref(orig), "rb_row unaligned off=%zu count=%llu",
				      off, (unsigned long long)count);
			}
			CHECK(buf[32 + off - 1] == 0xA5, "rb_row underwrite sentinel");
			CHECK(p[bytes] == 0xA5, "rb_row overwrite sentinel");
			free(ref);
		}
	}
	/* count == 0 with null / guard-page pointer */
	k_swizzle_rb_row(NULL, 0);
	k_swizzle_rb_row((uint32_t *)g.hi, 0);
	guard_free(&g);
}

static void test_rb_rect_and_fill(void) {
	Guard g = guard_alloc(64 * 6 * 4 + 128);
	const uint32_t color = 0xA1B2C3D4u;
	for (uint64_t width = 0; width <= 33; width++) {
		for (uint64_t height = 0; height <= 4; height++) {
			uint64_t stride = width + 3;
			if (stride == 0) stride = 5;
			size_t total = (size_t)(stride * height * 4);
			uint8_t *base = g.hi - total;
			/* ensure total <= guard data area; clipped for safety */
			if ((size_t)(stride * height * 4) > (size_t)(g.hi - g.lo) - 128) {
				stride = width + 1;
				total = (size_t)(stride * height * 4);
				base = g.hi - total;
			}
			/* Rect swizzle */
			for (size_t i = 0; i < total; i++) base[i] = (uint8_t)(i * 29 + width * 7 + height * 3 + 1);
			uint8_t *ref = malloc(total ? total : 1);
			memcpy(ref, base, total);
			k_swizzle_rb_rect((uint32_t *)base, stride, width, height);
			for (uint64_t y = 0; y < height; y++) {
				for (uint64_t x = 0; x < stride; x++) {
					uint32_t got, orig;
					memcpy(&got, base + (y * stride + x) * 4, 4);
					memcpy(&orig, ref + (y * stride + x) * 4, 4);
					uint32_t want = (x < width) ? rb_swap_ref(orig) : orig;
					CHECK(got == want, "rb_rect w=%llu h=%llu stride=%llu y=%llu x=%llu",
					      (unsigned long long)width, (unsigned long long)height,
					      (unsigned long long)stride, (unsigned long long)y,
					      (unsigned long long)x);
				}
			}
			/* Fill */
			for (size_t i = 0; i < total; i++) base[i] = (uint8_t)(i * 17 + 9);
			memcpy(ref, base, total);
			uint64_t dims = width | (height << 32);
			k_fill_u32_rect((uint32_t *)base, stride, dims, color);
			for (uint64_t y = 0; y < height; y++) {
				for (uint64_t x = 0; x < stride; x++) {
					uint32_t got, orig;
					memcpy(&got, base + (y * stride + x) * 4, 4);
					memcpy(&orig, ref + (y * stride + x) * 4, 4);
					uint32_t want = (x < width) ? color : orig;
					CHECK(got == want, "fill w=%llu h=%llu stride=%llu y=%llu x=%llu",
					      (unsigned long long)width, (unsigned long long)height,
					      (unsigned long long)stride, (unsigned long long)y,
					      (unsigned long long)x);
				}
			}
#if defined(__x86_64__)
			if (k_cpu_has_avx2()) {
				/* AVX2 row/rect/fill must be bit-exact with SSE2 baseline */
				for (size_t i = 0; i < total; i++) base[i] = ref[i];
				k_swizzle_rb_rect_avx2((uint32_t *)base, stride, width, height);
				for (uint64_t y = 0; y < height; y++) {
					for (uint64_t x = 0; x < width; x++) {
						uint32_t got, orig;
						memcpy(&got, base + (y * stride + x) * 4, 4);
						memcpy(&orig, ref + (y * stride + x) * 4, 4);
						CHECK(got == rb_swap_ref(orig), "rb_rect_avx2 w=%llu h=%llu",
						      (unsigned long long)width, (unsigned long long)height);
					}
				}
				for (size_t i = 0; i < total; i++) base[i] = ref[i];
				k_fill_u32_rect_avx2((uint32_t *)base, stride, dims, color);
				for (uint64_t y = 0; y < height; y++) {
					for (uint64_t x = 0; x < width; x++) {
						uint32_t got;
						memcpy(&got, base + (y * stride + x) * 4, 4);
						CHECK(got == color, "fill_avx2 w=%llu h=%llu",
						      (unsigned long long)width, (unsigned long long)height);
					}
				}
			}
#endif
			free(ref);
		}
	}
	/* Empty dimensions: NULL / guard pointers must not be touched */
	k_swizzle_rb_rect(NULL, 0, 0, 0);
	k_swizzle_rb_rect((uint32_t *)g.hi, 4, 0, 3);
	k_swizzle_rb_rect((uint32_t *)g.hi, 4, 3, 0);
	k_fill_u32_rect(NULL, 0, 0, color);
	k_fill_u32_rect((uint32_t *)g.hi, 4, (uint64_t)3 | ((uint64_t)0 << 32), color);
	k_fill_u32_rect((uint32_t *)g.hi, 4, (uint64_t)3 | ((uint64_t)0 << 32), color);

	/* Unaligned base + sentinels for rect/fill */
	uint8_t buf[1024];
	for (size_t off = 1; off <= 3; off++) {
		for (size_t i = 0; i < sizeof(buf); i++) buf[i] = 0x5A;
		uint64_t w = 9, h = 3, stride = 11;
		uint8_t *p = buf + 16 + off;
		for (uint64_t y = 0; y < h; y++)
			for (uint64_t x = 0; x < stride; x++)
				for (int b = 0; b < 4; b++)
					p[(y * stride + x) * 4 + b] = (uint8_t)(y * 40 + x * 5 + b + off);
		k_swizzle_rb_rect((uint32_t *)p, stride, w, h);
		CHECK(buf[16 + off - 1] == 0x5A, "rb_rect underwrite sentinel");
		CHECK(p[stride * h * 4] == 0x5A, "rb_rect overwrite sentinel");
		for (size_t i = 0; i < sizeof(buf); i++) buf[i] = 0x5A;
		k_fill_u32_rect((uint32_t *)p, stride, w | (h << 32), color);
		CHECK(buf[16 + off - 1] == 0x5A, "fill underwrite sentinel");
		CHECK(p[stride * h * 4] == 0x5A, "fill overwrite sentinel");
	}
	guard_free(&g);
}

static void test_premul_unpremul(void) {
	const uint64_t N = 65536;
	uint8_t *in = malloc(N * 4);
	uint8_t *out = malloc(N * 4);
	uint8_t *ref = malloc(N * 4);
	uint8_t *inplace = malloc(N * 4);
	CHECK(in && out && ref && inplace, "malloc large");

	/* Exhaustive all 256 alpha x 256 channel pairs (RGBA -> premul BGRA) */
	for (uint64_t i = 0; i < N; i++) {
		uint8_t a = (uint8_t)(i >> 8);
		uint8_t c = (uint8_t)(i & 255);
		/* distinct channel ordering via r=c, g=(c^0x5A), b=(c+1), a */
		in[i * 4 + 0] = c;
		in[i * 4 + 1] = (uint8_t)(c ^ 0x5A);
		in[i * 4 + 2] = (uint8_t)(c + 1);
		in[i * 4 + 3] = a;
		ref[i * 4 + 0] = premul_ref((uint8_t)(c + 1), a);
		ref[i * 4 + 1] = premul_ref((uint8_t)(c ^ 0x5A), a);
		ref[i * 4 + 2] = premul_ref(c, a);
		ref[i * 4 + 3] = a;
	}
	memcpy(inplace, in, N * 4);
	k_premul_rgba8_to_bgra8(out, in, N);
	k_premul_rgba8_to_bgra8(inplace, inplace, N);
	CHECK(memcmp(out, ref, N * 4) == 0, "premul exhaustive mismatch");
	CHECK(memcmp(inplace, ref, N * 4) == 0, "premul in-place mismatch");

	/* Exhaustive all 256 alpha x 256 channel pairs (premul BGRA -> straight RGBA) */
	for (uint64_t i = 0; i < N; i++) {
		uint8_t a = (uint8_t)(i >> 8);
		uint8_t c = (uint8_t)(i & 255);
		in[i * 4 + 0] = c;
		in[i * 4 + 1] = (uint8_t)(c ^ 0xA5);
		in[i * 4 + 2] = (uint8_t)(c + 3);
		in[i * 4 + 3] = a;
		ref[i * 4 + 0] = unpremul_ref((uint8_t)(c + 3), a);
		ref[i * 4 + 1] = unpremul_ref((uint8_t)(c ^ 0xA5), a);
		ref[i * 4 + 2] = unpremul_ref(c, a);
		ref[i * 4 + 3] = a;
	}
	memcpy(inplace, in, N * 4);
	k_unpremul_bgra8_to_rgba8(out, in, N);
	k_unpremul_bgra8_to_rgba8(inplace, inplace, N);
	CHECK(memcmp(out, ref, N * 4) == 0, "unpremul exhaustive mismatch");
	CHECK(memcmp(inplace, ref, N * 4) == 0, "unpremul in-place mismatch");

	/* Explicit endianness & alpha==255 copy / alpha==0 zero / clamp */
	uint8_t one[4] = { 10, 20, 30, 128 };
	uint8_t res[4];
	k_premul_rgba8_to_bgra8(res, one, 1);
	CHECK(res[0] == premul_ref(30, 128) && res[1] == premul_ref(20, 128) &&
	      res[2] == premul_ref(10, 128) && res[3] == 128, "premul BGRA order");
	uint8_t one2[4] = { 0x11, 0x22, 0x33, 255 };
	k_premul_rgba8_to_bgra8(res, one2, 1);
	CHECK(res[0] == 0x33 && res[1] == 0x22 && res[2] == 0x11 && res[3] == 255,
	      "premul alpha255 identity swap");
	uint8_t one3[4] = { 77, 88, 99, 0 };
	k_premul_rgba8_to_bgra8(res, one3, 1);
	CHECK(res[0] == 0 && res[1] == 0 && res[2] == 0 && res[3] == 0, "premul alpha0 zero");
	uint8_t unp[4] = { 0xFF, 0x10, 0x20, 1 };
	k_unpremul_bgra8_to_rgba8(res, unp, 1);
	CHECK(res[0] == 255 && res[1] == 255 && res[2] == 255 && res[3] == 1,
	      "unpremul clamp exceeds 255");
	uint8_t unp0[4] = { 9, 8, 7, 0 };
	k_unpremul_bgra8_to_rgba8(res, unp0, 1);
	CHECK(res[0] == 0 && res[1] == 0 && res[2] == 0 && res[3] == 0, "unpremul alpha0 zero");
	uint8_t unp255[4] = { 0x12, 0x34, 0x56, 255 };
	k_unpremul_bgra8_to_rgba8(res, unp255, 1);
	CHECK(res[0] == 0x56 && res[1] == 0x34 && res[2] == 0x12 && res[3] == 255,
	      "unpremul alpha255 copy");

	/* Guard-page & tail coverage counts 0..33, out-of-place and in-place */
	Guard g = guard_alloc(33 * 4 + 64);
	for (uint64_t count = 0; count <= 33; count++) {
		size_t bytes = (size_t)count * 4;
		for (int side = 0; side < 2; side++) {
			uint8_t *base = side ? g.lo : (g.hi - bytes);
			for (size_t i = 0; i < bytes; i++) base[i] = (uint8_t)(i * 53 + count * 3 + 7);
			uint8_t *copy = malloc(bytes ? bytes : 1);
			uint8_t *tmp = malloc(bytes ? bytes : 1);
			if (bytes) memcpy(copy, base, bytes);
			/* premul in-place */
			k_premul_rgba8_to_bgra8(base, base, count);
			for (uint64_t p = 0; p < count; p++) {
				uint8_t a = copy[p * 4 + 3];
				CHECK(base[p * 4 + 0] == premul_ref(copy[p * 4 + 2], a), "gp premul b");
				CHECK(base[p * 4 + 1] == premul_ref(copy[p * 4 + 1], a), "gp premul g");
				CHECK(base[p * 4 + 2] == premul_ref(copy[p * 4 + 0], a), "gp premul r");
				CHECK(base[p * 4 + 3] == a, "gp premul a");
			}
			/* unpremul in-place from random premul bytes */
			for (size_t i = 0; i < bytes; i++) base[i] = (uint8_t)(i * 71 + count * 5 + 3);
			if (bytes) memcpy(tmp, base, bytes);
			k_unpremul_bgra8_to_rgba8(base, base, count);
			for (uint64_t p = 0; p < count; p++) {
				uint8_t a = tmp[p * 4 + 3];
				CHECK(base[p * 4 + 0] == unpremul_ref(tmp[p * 4 + 2], a), "gp unpremul r");
				CHECK(base[p * 4 + 1] == unpremul_ref(tmp[p * 4 + 1], a), "gp unpremul g");
				CHECK(base[p * 4 + 2] == unpremul_ref(tmp[p * 4 + 0], a), "gp unpremul b");
				CHECK(base[p * 4 + 3] == a, "gp unpremul a");
			}
			free(copy);
			free(tmp);
		}
	}
	/* Null & count 0 */
	k_premul_rgba8_to_bgra8(NULL, NULL, 0);
	k_unpremul_bgra8_to_rgba8(NULL, NULL, 0);
	k_premul_rgba8_to_bgra8((uint8_t *)g.hi, (uint8_t *)g.hi, 0);
	k_unpremul_bgra8_to_rgba8((uint8_t *)g.hi, (uint8_t *)g.hi, 0);

	/* Unaligned dst/src with sentinels */
	uint8_t sbuf[256], dbuf[256];
	for (size_t off = 1; off <= 3; off++) {
		for (size_t i = 0; i < sizeof(sbuf); i++) sbuf[i] = (uint8_t)(i * 3 + off);
		memset(dbuf, 0xCC, sizeof(dbuf));
		uint8_t *s = sbuf + 16 + off;
		uint8_t *d = dbuf + 32 + off;
		k_premul_rgba8_to_bgra8(d, s, 11);
		CHECK(dbuf[32 + off - 1] == 0xCC, "premul underwrite sentinel");
		CHECK(d[11 * 4] == 0xCC, "premul overwrite sentinel");
		k_unpremul_bgra8_to_rgba8(d, d, 11);
		CHECK(dbuf[32 + off - 1] == 0xCC, "unpremul in-place underwrite sentinel");
		CHECK(d[11 * 4] == 0xCC, "unpremul in-place overwrite sentinel");
	}

	free(in);
	free(out);
	free(ref);
	free(inplace);
	guard_free(&g);
}

int main(void) {
	test_rb_row();
	test_rb_rect_and_fill();
	test_premul_unpremul();
	printf("STD_DRAW2D_PIXEL_INT_OK\n");
	return 0;
}
EOF

if [ "$X64_CAN_RUN" -eq 1 ]; then
	./sapphire build --target sysv_x64 --emit obj "$TMP/lib_wrap.asm" -o "$TMP/lib_x64.o"
	$CLANG -O2 -Wall -Wextra "$TMP/test_main.c" "$TMP/lib_x64.o" -o "$TMP/test_x64"
	echo "--- Running sysv_x64 ---"
	out64=$(run_x64 "$TMP/test_x64")
	printf '%s\n' "$out64" | grep -qx 'STD_DRAW2D_PIXEL_INT_OK'
	echo "PASS: sysv_x64 pixel int suite passed!"
fi

if [ "$A64_CAN_RUN" -eq 1 ]; then
	./sapphire build --target aapcs64 --emit obj "$TMP/lib_wrap.asm" -o "$TMP/lib_a64.o"
	"$A64_CC" -O2 -Wall -Wextra "$TMP/test_main.c" "$TMP/lib_a64.o" -o "$TMP/test_a64"
	echo "--- Running aapcs64 ---"
	outa64=$(run_a64 "$TMP/test_a64")
	printf '%s\n' "$outa64" | grep -qx 'STD_DRAW2D_PIXEL_INT_OK'
	echo "PASS: aapcs64 pixel int suite passed!"
fi

if [ "$X64_CAN_RUN" -ne 1 ] && [ "$A64_CAN_RUN" -ne 1 ]; then
	echo "FAIL: neither x86-64 nor AArch64 execution available"
	exit 1
fi

echo "PASS: tests/test_std_bifrost_pixel.sh"
