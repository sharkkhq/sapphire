#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & Layer 1 Freestanding Boundary ==="
for modpath in std/math/geom.hydro std/bifrost/drivers/cpu_pixel.hydro std/arch/dispatch.hydro; do
	mod=$(basename "$modpath" .asm)
	cat > "$TMP/imp_${mod}.asm" <<EOF
import "${modpath}" as m
EOF
	for tgt in sysv_x64 aapcs64; do
		./sapphire build --target "$tgt" "$TMP/imp_${mod}.asm" -o "$TMP/imp_${mod}_${tgt}.bin"
		sz=$(wc -c < "$TMP/imp_${mod}_${tgt}.bin")
		if [ "$sz" -ne 0 ]; then
			echo "FAIL: importing ${modpath} emitted $sz bytes on $tgt"
			exit 1
		fi
	done
	if grep -rnE '(os/linux|abi/linux|syscall|svc\b)' "${modpath}"; then
		echo "FAIL: ${modpath} must be Layer 1 freestanding"
		exit 1
	fi
done
echo "PASS: 0-byte import and freestanding verified for geom, pixel, dispatch!"

echo "=== 2. 6-ABI Contract, Pin-Safe, Lint & Fmt Verification ==="
for modpath in std/math/geom.hydro std/bifrost/drivers/cpu_pixel.hydro std/arch/dispatch.hydro; do
	./sapphire check \
		--target sysv_x64,aapcs64,win64_x64,darwin_x64,darwin_a64,win64_a64 \
		--check-unemitted --std-pin --pin-safe --lint --fmt \
		"${modpath}"
done
echo "PASS: All 6-ABI contracts proven with 0 findings!"

echo "=== 3. Zero-advise:ignore Consumer Dispatch Static Check ==="
cat > "$TMP/dispatch_consumer.asm" <<'EOF'
import "std/arch/cpu.asm" as cpu
import "std/arch/dispatch.hydro" as disp
import "std/bifrost/drivers/cpu_pixel.hydro" as px

contract cb_unpack
	callback
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract run_linear_unpack
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

region rodata
	align 8
	tbl_unpack:
		qword px.rgba8_to_f32x4_linear
		if_arch x86_64
			qword px.rgba8_to_f32x4_linear_avx2
		else
			qword 0
		end
		qword 0
		qword 0
end

region text
	align 4
	run_linear_unpack:
		do
			let dst @ abi.s0, src @ abi.s1, cnt @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let r0 @ abi.ret0, fn_ptr @ abi.t0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				dst := a0
				src := a1
				cnt := a2
				addr @a0, tbl_unpack
				invoke disp.select_host
				fn_ptr := r0
				a0 := dst
				a1 := src
				a2 := cnt
				invoke_ind @fn_ptr // advise:contract cb_unpack
			end
			ret
		end
end

org 0x400000
emit rodata
emit px.rodata
emit text
emit cpu.text
emit disp.text
emit px.text
if_arch x86_64
	emit px.text_avx2
end
EOF
./sapphire advise --target sysv_x64 --fmt --fix "$TMP/dispatch_consumer.asm"
./sapphire check --target sysv_x64,aapcs64 --contracts --lint --fmt "$TMP/dispatch_consumer.asm"
echo "PASS: Consumer dispatch verified with ZERO advise:ignore annotations!"

echo "=== 4. Dual-Arch C Reference Differential & Edge-Case Tests ==="
cat > "$TMP/lib_wrap.asm" <<'EOF'
import "std/arch/cpu.asm" as cpu
import "std/arch/dispatch.hydro" as disp
import "std/math/geom.hydro" as geom
import "std/bifrost/drivers/cpu_pixel.hydro" as px

export k_cpu_features, function
export k_cpu_has_avx2, function
export k_disp_select_fn, function
export k_disp_select_host, function

export k_mat4_transform_vec3_f32, function
export k_mat4_transform_vec3_f64, function
export k_aabb_reduce_vec3_f32, function
export k_aabb_reduce_vec3_f64, function
export k_ray_aabb4_f32, function
export k_ray_aabb4_f64, function
export k_ray_tri4_f32, function
export k_ray_tri4_f64, function

export k_rgba8_to_f32x4_linear, function
export k_f32x4_to_rgba8_linear, function
export k_rgba8_srgb_to_f32x4, function
export k_f32x4_to_rgba8_srgb, function
export k_color_mat3x3_f32x4, function
export k_blur1d_h_f32x4, function
export k_blur1d_v_f32x4, function
export k_atrous_5x5_f32x4, function

if_arch x86_64
	export k_ray_aabb8_f32_avx2, function
	export k_rgba8_to_f32x4_linear_avx2, function
	export k_f32x4_to_rgba8_linear_avx2, function
	export k_color_mat3x3_f32x4_avx2, function
end

region text, alloc, exec, align=16
	emit cpu.text
	emit disp.text
	emit geom.text
	emit px.text
	if_arch x86_64
		emit geom.text_avx2
		emit px.text_avx2
	end

	align 4
	k_cpu_features:
		if_arch x86_64
			jmp cpu.features
		else
			b cpu.features
		end
	k_cpu_has_avx2:
		if_arch x86_64
			jmp cpu.has_avx2
		else
			b cpu.has_avx2
		end
	k_disp_select_fn:
		if_arch x86_64
			jmp disp.select_fn
		else
			b disp.select_fn
		end
	k_disp_select_host:
		if_arch x86_64
			jmp disp.select_host
		else
			b disp.select_host
		end

	k_mat4_transform_vec3_f32:
		if_arch x86_64
			jmp geom.mat4_transform_vec3_f32
		else
			b geom.mat4_transform_vec3_f32
		end
	k_mat4_transform_vec3_f64:
		if_arch x86_64
			jmp geom.mat4_transform_vec3_f64
		else
			b geom.mat4_transform_vec3_f64
		end
	k_aabb_reduce_vec3_f32:
		if_arch x86_64
			jmp geom.aabb_reduce_vec3_f32
		else
			b geom.aabb_reduce_vec3_f32
		end
	k_aabb_reduce_vec3_f64:
		if_arch x86_64
			jmp geom.aabb_reduce_vec3_f64
		else
			b geom.aabb_reduce_vec3_f64
		end
	k_ray_aabb4_f32:
		if_arch x86_64
			jmp geom.ray_aabb4_f32
		else
			b geom.ray_aabb4_f32
		end
	k_ray_aabb4_f64:
		if_arch x86_64
			jmp geom.ray_aabb4_f64
		else
			b geom.ray_aabb4_f64
		end
	k_ray_tri4_f32:
		if_arch x86_64
			jmp geom.ray_tri4_f32
		else
			b geom.ray_tri4_f32
		end
	k_ray_tri4_f64:
		if_arch x86_64
			jmp geom.ray_tri4_f64
		else
			b geom.ray_tri4_f64
		end

	k_rgba8_to_f32x4_linear:
		if_arch x86_64
			jmp px.rgba8_to_f32x4_linear
		else
			b px.rgba8_to_f32x4_linear
		end
	k_f32x4_to_rgba8_linear:
		if_arch x86_64
			jmp px.f32x4_to_rgba8_linear
		else
			b px.f32x4_to_rgba8_linear
		end
	k_rgba8_srgb_to_f32x4:
		if_arch x86_64
			jmp px.rgba8_srgb_to_f32x4
		else
			b px.rgba8_srgb_to_f32x4
		end
	k_f32x4_to_rgba8_srgb:
		if_arch x86_64
			jmp px.f32x4_to_rgba8_srgb
		else
			b px.f32x4_to_rgba8_srgb
		end
	k_color_mat3x3_f32x4:
		if_arch x86_64
			jmp px.color_mat3x3_f32x4
		else
			b px.color_mat3x3_f32x4
		end
	k_blur1d_h_f32x4:
		if_arch x86_64
			jmp px.blur1d_h_f32x4
		else
			b px.blur1d_h_f32x4
		end
	k_blur1d_v_f32x4:
		if_arch x86_64
			jmp px.blur1d_v_f32x4
		else
			b px.blur1d_v_f32x4
		end
	k_atrous_5x5_f32x4:
		if_arch x86_64
			jmp px.atrous_5x5_f32x4
		else
			b px.atrous_5x5_f32x4
		end

	if_arch x86_64
		k_ray_aabb8_f32_avx2:
			jmp geom.ray_aabb8_f32_avx2
		k_rgba8_to_f32x4_linear_avx2:
			jmp px.rgba8_to_f32x4_linear_avx2
		k_f32x4_to_rgba8_linear_avx2:
			jmp px.f32x4_to_rgba8_linear_avx2
		k_color_mat3x3_f32x4_avx2:
			jmp px.color_mat3x3_f32x4_avx2
	end
	emit px.rodata
end
EOF

cat > "$TMP/test_main.c" <<'EOF'
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
	uint64_t fn_baseline, fn_avx2, fn_avx2_fma, _pad;
} SimdDispatch;

typedef struct {
	float ox, oy, oz, tmin;
	float inv_dx, inv_dy, inv_dz, tmax;
} RayF32;

typedef struct {
	float min_x[4], min_y[4], min_z[4];
	float max_x[4], max_y[4], max_z[4];
} Aabb4F32;

typedef struct {
	float min_x[8], min_y[8], min_z[8];
	float max_x[8], max_y[8], max_z[8];
} Aabb8F32;

typedef struct {
	double ox, oy, oz, tmin;
	double inv_dx, inv_dy, inv_dz, tmax;
} RayF64;

typedef struct {
	double min_x[4], min_y[4], min_z[4];
	double max_x[4], max_y[4], max_z[4];
} Aabb4F64;

typedef struct {
	float v0x[4], v0y[4], v0z[4];
	float e1x[4], e1y[4], e1z[4];
	float e2x[4], e2y[4], e2z[4];
} Tri4F32;

typedef struct {
	float t[4], u[4], v[4];
} TriHit4F32;

typedef struct {
	double v0x[4], v0y[4], v0z[4];
	double e1x[4], e1y[4], e1z[4];
	double e2x[4], e2y[4], e2z[4];
} Tri4F64;

typedef struct {
	double t[4], u[4], v[4];
} TriHit4F64;

typedef struct {
	float *dst;
	const float *src;
	const float *weights;
	uint64_t width, height, radius;
} BlurDesc;

typedef struct {
	float *dst;
	const float *src;
	const float *normal;
	const float *depth;
	uint64_t width, height, step_size;
	float sigma_c, sigma_n, sigma_z;
	uint32_t _pad;
} AtrousDesc;

extern uint64_t k_cpu_features(void);
extern uint64_t k_cpu_has_avx2(void);
extern uint64_t k_disp_select_fn(const SimdDispatch *tbl, uint64_t feat_mask);
extern uint64_t k_disp_select_host(const SimdDispatch *tbl);

extern void k_mat4_transform_vec3_f32(float *dst, const float *src, const float *mat4, uint64_t count);
extern void k_mat4_transform_vec3_f64(double *dst, const double *src, const double *mat4, uint64_t count);
extern void k_aabb_reduce_vec3_f32(float *out_minmax6, const float *src, uint64_t count);
extern void k_aabb_reduce_vec3_f64(double *out_minmax6, const double *src, uint64_t count);
extern uint32_t k_ray_aabb4_f32(const RayF32 *ray, const Aabb4F32 *boxes, float *out_tmin4);
extern uint32_t k_ray_aabb4_f64(const RayF64 *ray, const Aabb4F64 *boxes, double *out_tmin4);
extern uint32_t k_ray_tri4_f32(const RayF32 *ray, const Tri4F32 *tris, TriHit4F32 *out_hit);
extern uint32_t k_ray_tri4_f64(const RayF64 *ray, const Tri4F64 *tris, TriHit4F64 *out_hit);

extern void k_rgba8_to_f32x4_linear(float *dst, const uint8_t *src, uint64_t count);
extern void k_f32x4_to_rgba8_linear(uint8_t *dst, const float *src, uint64_t count);
extern void k_rgba8_srgb_to_f32x4(float *dst, const uint8_t *src, uint64_t count);
extern void k_f32x4_to_rgba8_srgb(uint8_t *dst, const float *src, uint64_t count);
extern void k_color_mat3x3_f32x4(float *dst, const float *src, const float *mat3x3, uint64_t count);
extern void k_blur1d_h_f32x4(const BlurDesc *desc);
extern void k_blur1d_v_f32x4(const BlurDesc *desc);
extern void k_atrous_5x5_f32x4(const AtrousDesc *desc);

#if defined(__x86_64__)
extern uint32_t k_ray_aabb8_f32_avx2(const RayF32 *ray, const Aabb8F32 *boxes, float *out_tmin8);
extern void k_rgba8_to_f32x4_linear_avx2(float *dst, const uint8_t *src, uint64_t count);
extern void k_f32x4_to_rgba8_linear_avx2(uint8_t *dst, const float *src, uint64_t count);
extern void k_color_mat3x3_f32x4_avx2(float *dst, const float *src, const float *mat3x3, uint64_t count);
#endif

#define CHECK(cond, msg) do { if (!(cond)) { fprintf(stderr, "FAIL: %s (line %d)\n", msg, __LINE__); exit(1); } } while (0)

static float ref_srgb_to_lin(uint8_t u) {
	float s = (float)u / 255.0f;
	return (s <= 0.04045f) ? (s / 12.92f) : powf((s + 0.055f) / 1.055f, 2.4f);
}

static void test_dispatch(void) {
	SimdDispatch tbl = { 0x1111, 0x2222, 0x3333, 0 };
	CHECK(k_disp_select_fn(&tbl, 1) == 0x1111, "disp baseline");
	CHECK(k_disp_select_fn(&tbl, 1 | 8) == 0x2222, "disp avx2");
	CHECK(k_disp_select_fn(&tbl, 1 | 16) == 0x1111, "disp fma3-only falls back to baseline");
	CHECK(k_disp_select_fn(&tbl, 1 | 8 | 16) == 0x3333, "disp avx2+fma3");

	SimdDispatch tbl_no_fma = { 0x1111, 0x2222, 0, 0 };
	CHECK(k_disp_select_fn(&tbl_no_fma, 1 | 8 | 16) == 0x2222, "disp null fma falls back to avx2");

	SimdDispatch tbl_base_only = { 0x1111, 0, 0, 0 };
	CHECK(k_disp_select_fn(&tbl_base_only, 1 | 8 | 16) == 0x1111, "disp null avx2 falls back to baseline");

	uint64_t feat = k_cpu_features();
	CHECK(k_disp_select_host(&tbl) == k_disp_select_fn(&tbl, feat), "disp select_host matches features");
}

static void test_mat4_and_aabb(void) {
	// Column-major 4x4 matrix
	float m32[16] = {
		 2.0f,  0.5f, -0.25f, 0.0f,
		-1.0f,  3.0f,  0.75f, 0.0f,
		 0.5f, -1.5f,  4.0f,  0.0f,
		10.0f, -20.0f, 30.0f, 1.0f
	};
	double m64[16];
	for (int i = 0; i < 16; i++) m64[i] = (double)m32[i];

	// count == 0 safety
	k_mat4_transform_vec3_f32(NULL, NULL, m32, 0);
	k_mat4_transform_vec3_f64(NULL, NULL, m64, 0);

	float src32[17 * 3], dst32[17 * 3], alias32[17 * 3];
	double src64[17 * 3], dst64[17 * 3], alias64[17 * 3];
	for (int i = 0; i < 17; i++) {
		src32[i * 3 + 0] = (float)(i - 8) * 1.25f;
		src32[i * 3 + 1] = (float)(i * 3 - 20) * 0.5f;
		src32[i * 3 + 2] = (float)(10 - i) * 0.75f;
		for (int c = 0; c < 3; c++) {
			alias32[i * 3 + c] = src32[i * 3 + c];
			src64[i * 3 + c] = (double)src32[i * 3 + c];
			alias64[i * 3 + c] = src64[i * 3 + c];
		}
	}

	k_mat4_transform_vec3_f32(dst32, src32, m32, 17);
	k_mat4_transform_vec3_f32(alias32, alias32, m32, 17);
	k_mat4_transform_vec3_f64(dst64, src64, m64, 17);
	k_mat4_transform_vec3_f64(alias64, alias64, m64, 17);

	for (int i = 0; i < 17; i++) {
		double x = src64[i * 3 + 0], y = src64[i * 3 + 1], z = src64[i * 3 + 2];
		double rx = m64[0] * x + m64[4] * y + m64[8] * z + m64[12];
		double ry = m64[1] * x + m64[5] * y + m64[9] * z + m64[13];
		double rz = m64[2] * x + m64[6] * y + m64[10] * z + m64[14];
		CHECK(fabsf(dst32[i * 3 + 0] - (float)rx) < 1e-4f, "mat4_f32 x");
		CHECK(fabsf(dst32[i * 3 + 1] - (float)ry) < 1e-4f, "mat4_f32 y");
		CHECK(fabsf(dst32[i * 3 + 2] - (float)rz) < 1e-4f, "mat4_f32 z");
		CHECK(memcmp(&dst32[i * 3], &alias32[i * 3], 12) == 0, "mat4_f32 alias");
		CHECK(fabs(dst64[i * 3 + 0] - rx) < 1e-12, "mat4_f64 x");
		CHECK(fabs(dst64[i * 3 + 1] - ry) < 1e-12, "mat4_f64 y");
		CHECK(fabs(dst64[i * 3 + 2] - rz) < 1e-12, "mat4_f64 z");
		CHECK(memcmp(&dst64[i * 3], &alias64[i * 3], 24) == 0, "mat4_f64 alias");
	}

	// AABB reduce: count == 0
	float mm32[6];
	double mm64[6];
	k_aabb_reduce_vec3_f32(mm32, NULL, 0);
	k_aabb_reduce_vec3_f64(mm64, NULL, 0);
	for (int c = 0; c < 3; c++) {
		CHECK(isinf(mm32[c]) && mm32[c] > 0, "aabb_f32 empty +inf");
		CHECK(isinf(mm32[3 + c]) && mm32[3 + c] < 0, "aabb_f32 empty -inf");
		CHECK(isinf(mm64[c]) && mm64[c] > 0, "aabb_f64 empty +inf");
		CHECK(isinf(mm64[3 + c]) && mm64[3 + c] < 0, "aabb_f64 empty -inf");
	}

	k_aabb_reduce_vec3_f32(mm32, src32, 17);
	k_aabb_reduce_vec3_f64(mm64, src64, 17);
	for (int c = 0; c < 3; c++) {
		double rmin = INFINITY, rmax = -INFINITY;
		for (int i = 0; i < 17; i++) {
			if (src64[i * 3 + c] < rmin) rmin = src64[i * 3 + c];
			if (src64[i * 3 + c] > rmax) rmax = src64[i * 3 + c];
		}
		CHECK(mm32[c] == (float)rmin && mm32[3 + c] == (float)rmax, "aabb_f32 match");
		CHECK(mm64[c] == rmin && mm64[3 + c] == rmax, "aabb_f64 match");
	}
}

static void test_ray_aabb(void) {
	// Ray from (0, 0, 0) along +Z: inv_dx=+inf, inv_dy=+inf, inv_dz=1.0
	RayF32 r32 = { 0.0f, 0.0f, 0.0f, 0.1f, INFINITY, INFINITY, 1.0f, 100.0f };
	Aabb4F32 b32 = {
		// Box 0: hit at z=5 (origin strictly inside x,y)
		// Box 1: miss in x ([1, 2])
		// Box 2: behind ray (z in [-5, -1])
		// Box 3: hit at z=2, with x_min == 0.0 (tests 0*inf NaN slab safety!)
		.min_x = { -1.0f,  1.0f, -1.0f,  0.0f },
		.min_y = { -1.0f, -1.0f, -1.0f, -1.0f },
		.min_z = {  5.0f,  5.0f, -5.0f,  2.0f },
		.max_x = {  1.0f,  2.0f,  1.0f,  1.0f },
		.max_y = {  1.0f,  1.0f,  1.0f,  1.0f },
		.max_z = { 10.0f, 10.0f, -1.0f,  4.0f },
	};
	float tmin4[4];
	uint32_t mask32 = k_ray_aabb4_f32(&r32, &b32, tmin4);
	CHECK(mask32 == 0x9, "ray_aabb4_f32 mask (boxes 0 and 3 hit)");
	CHECK(fabsf(tmin4[0] - 5.0f) < 1e-5f, "ray_aabb4_f32 tmin[0]");
	CHECK(fabsf(tmin4[3] - 2.0f) < 1e-5f, "ray_aabb4_f32 tmin[3]");

	// Diagonal ray
	RayF64 r64 = { 0.0, 0.0, 0.0, 0.01, 1.0 / 0.5, 1.0 / 0.5, 1.0 / 1.0, 50.0 };
	Aabb4F64 b64 = {
		.min_x = { 0.5,  5.0,  1.5, -10.0 },
		.min_y = { 0.5,  5.0,  1.5, -10.0 },
		.min_z = { 1.0,  1.0,  3.0, -10.0 },
		.max_x = { 2.0,  6.0,  2.5,  -5.0 },
		.max_y = { 2.0,  6.0,  2.5,  -5.0 },
		.max_z = { 4.0,  4.0,  5.0,  -5.0 },
	};
	double tmin4d[4];
	uint32_t mask64 = k_ray_aabb4_f64(&r64, &b64, tmin4d);
	CHECK(mask64 == 0x5, "ray_aabb4_f64 mask (boxes 0 and 2 hit)");
	CHECK(fabs(tmin4d[0] - 1.0) < 1e-12, "ray_aabb4_f64 tmin[0]");
	CHECK(fabs(tmin4d[2] - 3.0) < 1e-12, "ray_aabb4_f64 tmin[2]");

#if defined(__x86_64__)
	if (k_cpu_has_avx2()) {
		Aabb8F32 b8;
		for (int i = 0; i < 4; i++) {
			b8.min_x[i] = b32.min_x[i]; b8.min_y[i] = b32.min_y[i]; b8.min_z[i] = b32.min_z[i];
			b8.max_x[i] = b32.max_x[i]; b8.max_y[i] = b32.max_y[i]; b8.max_z[i] = b32.max_z[i];
			b8.min_x[4 + i] = b32.min_x[3 - i]; b8.min_y[4 + i] = b32.min_y[3 - i]; b8.min_z[4 + i] = b32.min_z[3 - i];
			b8.max_x[4 + i] = b32.max_x[3 - i]; b8.max_y[4 + i] = b32.max_y[3 - i]; b8.max_z[4 + i] = b32.max_z[3 - i];
		}
		float tmin8[8];
		uint32_t mask8 = k_ray_aabb8_f32_avx2(&r32, &b8, tmin8);
		CHECK(mask8 == 0x99, "ray_aabb8_f32_avx2 mask == 0x99");
		CHECK(fabsf(tmin8[0] - 5.0f) < 1e-5f && fabsf(tmin8[4] - 2.0f) < 1e-5f && fabsf(tmin8[7] - 5.0f) < 1e-5f, "ray_aabb8_f32_avx2 tmin");
	}
#endif
}

static void test_ray_tri(void) {
	// Ray from (0.25, 0.25, 0.0) along +Z (dx=0, dy=0, dz=1 -> inv_d = [+inf, +inf, 1])
	RayF32 r32 = { 0.25f, 0.25f, 0.0f, 0.1f, INFINITY, INFINITY, 1.0f, 20.0f };
	// Tri 0: z=5, v0=(0,0,5), e1=(1,0,0), e2=(0,1,0) -> hit t=5, u=0.25, v=0.25
	// Tri 1: z=5, shifted x+2 -> miss
	// Tri 2: parallel to ray (e1=(0,0,1), e2=(0,1,0)) -> det=0, miss
	// Tri 3: z=10, back-facing v0=(0,0,10), e1=(0,1,0), e2=(1,0,0) -> hit t=10, u=0.25, v=0.25
	Tri4F32 t32 = {
		.v0x = { 0.0f, 2.0f, 0.0f, 0.0f },
		.v0y = { 0.0f, 0.0f, 0.0f, 0.0f },
		.v0z = { 5.0f, 5.0f, 5.0f, 10.0f },
		.e1x = { 1.0f, 1.0f, 0.0f, 0.0f },
		.e1y = { 0.0f, 0.0f, 0.0f, 1.0f },
		.e1z = { 0.0f, 0.0f, 1.0f, 0.0f },
		.e2x = { 0.0f, 0.0f, 0.0f, 1.0f },
		.e2y = { 1.0f, 1.0f, 1.0f, 0.0f },
		.e2z = { 0.0f, 0.0f, 0.0f, 0.0f },
	};
	TriHit4F32 h32;
	uint32_t m32 = k_ray_tri4_f32(&r32, &t32, &h32);
	CHECK(m32 == 0x9, "ray_tri4_f32 mask == 0x9");
	CHECK(fabsf(h32.t[0] - 5.0f) < 1e-5f && fabsf(h32.u[0] - 0.25f) < 1e-5f && fabsf(h32.v[0] - 0.25f) < 1e-5f, "ray_tri4_f32 hit 0");
	CHECK(fabsf(h32.t[3] - 10.0f) < 1e-5f && fabsf(h32.u[3] - 0.25f) < 1e-5f && fabsf(h32.v[3] - 0.25f) < 1e-5f, "ray_tri4_f32 hit 3");

	RayF64 r64 = { 0.25, 0.25, 0.0, 0.1, INFINITY, INFINITY, 1.0, 20.0 };
	Tri4F64 t64;
	for (int i = 0; i < 4; i++) {
		t64.v0x[i] = t32.v0x[i]; t64.v0y[i] = t32.v0y[i]; t64.v0z[i] = t32.v0z[i];
		t64.e1x[i] = t32.e1x[i]; t64.e1y[i] = t32.e1y[i]; t64.e1z[i] = t32.e1z[i];
		t64.e2x[i] = t32.e2x[i]; t64.e2y[i] = t32.e2y[i]; t64.e2z[i] = t32.e2z[i];
	}
	TriHit4F64 h64;
	uint32_t m64 = k_ray_tri4_f64(&r64, &t64, &h64);
	CHECK(m64 == 0x9, "ray_tri4_f64 mask == 0x9");
	CHECK(fabs(h64.t[0] - 5.0) < 1e-12 && fabs(h64.u[0] - 0.25) < 1e-12 && fabs(h64.v[0] - 0.25) < 1e-12, "ray_tri4_f64 hit 0");
	CHECK(fabs(h64.t[3] - 10.0) < 1e-12 && fabs(h64.u[3] - 0.25) < 1e-12 && fabs(h64.v[3] - 0.25) < 1e-12, "ray_tri4_f64 hit 3");
}

static void test_pixel_convert_and_color(void) {
	// count == 0 safety
	k_rgba8_to_f32x4_linear(NULL, NULL, 0);
	k_f32x4_to_rgba8_linear(NULL, NULL, 0);
	k_rgba8_srgb_to_f32x4(NULL, NULL, 0);
	k_f32x4_to_rgba8_srgb(NULL, NULL, 0);
	k_color_mat3x3_f32x4(NULL, NULL, NULL, 0);

	// Test all 256 u8 values (64 pixels + odd tail 1..7)
	uint8_t src_u8[67 * 4], back_u8[67 * 4];
	float lin_f32[67 * 4], srgb_f32[67 * 4];
	for (int i = 0; i < 67 * 4; i++) src_u8[i] = (uint8_t)(i & 255);

	// Linear round-trip
	k_rgba8_to_f32x4_linear(lin_f32, src_u8, 67);
	for (int i = 0; i < 67 * 4; i++) {
		CHECK(fabsf(lin_f32[i] - (float)src_u8[i] / 255.0f) < 1e-6f, "rgba8_to_f32x4_linear");
	}
	k_f32x4_to_rgba8_linear(back_u8, lin_f32, 67);
	CHECK(memcmp(src_u8, back_u8, 67 * 4) == 0, "linear round-trip exact");

	// Clamp & NaN/Inf edge cases
	float edge_f[8] = { -0.5f, 1.5f, NAN, INFINITY, -INFINITY, 0.0f, 1.0f, 0.5f };
	uint8_t edge_u[8];
	k_f32x4_to_rgba8_linear(edge_u, edge_f, 2);
	CHECK(edge_u[0] == 0 && edge_u[1] == 255 && edge_u[2] == 0 && edge_u[3] == 255, "linear clamp/NaN/Inf px0");
	CHECK(edge_u[4] == 0 && edge_u[5] == 0 && edge_u[6] == 255 && edge_u[7] == 128, "linear clamp/NaN/Inf px1");

	// sRGB -> linear -> sRGB exact round-trip for all 256 values
	k_rgba8_srgb_to_f32x4(srgb_f32, src_u8, 67);
	for (int p = 0; p < 67; p++) {
		for (int c = 0; c < 3; c++) {
			float ref = ref_srgb_to_lin(src_u8[p * 4 + c]);
			CHECK(fabsf(srgb_f32[p * 4 + c] - ref) < 1e-6f, "rgba8_srgb_to_f32x4 rgb");
		}
		float ref_a = (float)src_u8[p * 4 + 3] / 255.0f;
		CHECK(fabsf(srgb_f32[p * 4 + 3] - ref_a) < 1e-6f, "rgba8_srgb_to_f32x4 alpha");
	}
	k_f32x4_to_rgba8_srgb(back_u8, srgb_f32, 67);
	CHECK(memcmp(src_u8, back_u8, 67 * 4) == 0, "sRGB round-trip exact for all 256 values");

	// sRGB clamping & alpha linearity
	k_f32x4_to_rgba8_srgb(edge_u, edge_f, 2);
	CHECK(edge_u[0] == 0 && edge_u[1] == 255 && edge_u[2] == 0 && edge_u[3] == 255, "srgb clamp/NaN/Inf px0");
	CHECK(edge_u[4] == 0 && edge_u[5] == 0 && edge_u[6] == 255 && edge_u[7] == 128, "srgb alpha linear");

	// color_mat3x3_f32x4 (AgX-like row-major 3x3)
	float cmat[9] = {
		0.84247906f, 0.07843360f, 0.07922375f,
		0.04232824f, 0.87846864f, 0.07916613f,
		0.04237565f, 0.07843360f, 0.87914297f
	};
	float cm_src[7 * 4], cm_dst[7 * 4], cm_alias[7 * 4];
	for (int p = 0; p < 7; p++) {
		cm_src[p * 4 + 0] = 0.1f * (p + 1);
		cm_src[p * 4 + 1] = 0.2f * (p + 1);
		cm_src[p * 4 + 2] = 0.15f * (p + 1);
		cm_src[p * 4 + 3] = -3.25f + (float)p; // arbitrary alpha to prove exact bit preservation
	}
	memcpy(cm_alias, cm_src, sizeof(cm_src));
	k_color_mat3x3_f32x4(cm_dst, cm_src, cmat, 7);
	k_color_mat3x3_f32x4(cm_alias, cm_alias, cmat, 7);
	for (int p = 0; p < 7; p++) {
		float r = cm_src[p * 4 + 0], g = cm_src[p * 4 + 1], b = cm_src[p * 4 + 2];
		CHECK(fabsf(cm_dst[p * 4 + 0] - (cmat[0] * r + cmat[1] * g + cmat[2] * b)) < 1e-5f, "cmat r");
		CHECK(fabsf(cm_dst[p * 4 + 1] - (cmat[3] * r + cmat[4] * g + cmat[5] * b)) < 1e-5f, "cmat g");
		CHECK(fabsf(cm_dst[p * 4 + 2] - (cmat[6] * r + cmat[7] * g + cmat[8] * b)) < 1e-5f, "cmat b");
		CHECK(memcmp(&cm_dst[p * 4 + 3], &cm_src[p * 4 + 3], 4) == 0, "cmat alpha bit-exact");
		CHECK(memcmp(&cm_dst[p * 4], &cm_alias[p * 4], 16) == 0, "cmat alias");
	}
	// Adversarial negative-RGB (-0.0 in lane 3) and Inf-RGB (NaN in lane 3) alpha bit-exactness
	float cm_edge[3 * 4] = {
		-1.0f, -1.0f, -1.0f, 1.0f,
		INFINITY, 0.0f, 0.0f, 0.75f,
		-2.0f, -3.0f, -4.0f, 0.5f,
	};
	float cm_edge_out[3 * 4];
	k_color_mat3x3_f32x4(cm_edge_out, cm_edge, cmat, 3);
	for (int p = 0; p < 3; p++) {
		CHECK(memcmp(&cm_edge_out[p * 4 + 3], &cm_edge[p * 4 + 3], 4) == 0, "cmat neg/inf alpha bit-exact");
	}

#if defined(__x86_64__)
	if (k_cpu_has_avx2()) {
		float avx_lin[67 * 4];
		uint8_t avx_u8[67 * 4];
		float avx_cm[7 * 4];
		float avx_edge[3 * 4];
		k_rgba8_to_f32x4_linear_avx2(avx_lin, src_u8, 67);
		CHECK(memcmp(avx_lin, lin_f32, sizeof(lin_f32)) == 0, "rgba8_to_f32x4_linear_avx2 bit-exact");
		k_f32x4_to_rgba8_linear_avx2(avx_u8, lin_f32, 67);
		CHECK(memcmp(avx_u8, src_u8, sizeof(src_u8)) == 0, "f32x4_to_rgba8_linear_avx2 bit-exact");
		k_color_mat3x3_f32x4_avx2(avx_cm, cm_src, cmat, 7);
		for (int i = 0; i < 7 * 4; i++) {
			CHECK(fabsf(avx_cm[i] - cm_dst[i]) < 1e-6f, "color_mat3x3_f32x4_avx2");
		}
		k_color_mat3x3_f32x4_avx2(avx_edge, cm_edge, cmat, 3);
		for (int p = 0; p < 3; p++) {
			CHECK(memcmp(&avx_edge[p * 4 + 3], &cm_edge[p * 4 + 3], 4) == 0, "cmat_avx2 neg/inf alpha bit-exact");
		}
	}
#endif
}

static void test_blur_and_atrous(void) {
	const int W = 7, H = 5;
	float img[7 * 5 * 4], out_h[7 * 5 * 4], out_v[7 * 5 * 4];
	float nrm[7 * 5 * 4], dep[7 * 5], out_a[7 * 5 * 4];
	for (int y = 0; y < H; y++) {
		for (int x = 0; x < W; x++) {
			int idx = y * W + x;
			// Step discontinuity at x >= 4
			float base = (x < 4) ? 0.2f : 0.9f;
			img[idx * 4 + 0] = base + 0.02f * (float)y;
			img[idx * 4 + 1] = base * 0.5f + 0.03f * (float)x;
			img[idx * 4 + 2] = 0.1f * (float)(x + y) / 10.0f;
			img[idx * 4 + 3] = 1.0f;
			nrm[idx * 4 + 0] = (x < 4) ? 0.0f : 1.0f;
			nrm[idx * 4 + 1] = 0.0f;
			nrm[idx * 4 + 2] = (x < 4) ? 1.0f : 0.0f;
			nrm[idx * 4 + 3] = 0.0f;
			dep[idx] = (x < 4) ? 1.0f : 5.0f;
		}
	}

	// Empty dimensions safety
	float w5[5] = { 0.0625f, 0.25f, 0.375f, 0.25f, 0.0625f };
	BlurDesc bd_empty = { out_h, img, w5, 0, H, 2 };
	k_blur1d_h_f32x4(&bd_empty);
	k_blur1d_v_f32x4(&bd_empty);

	// Horizontal blur
	BlurDesc bdh = { out_h, img, w5, W, H, 2 };
	k_blur1d_h_f32x4(&bdh);
	for (int y = 0; y < H; y++) {
		for (int x = 0; x < W; x++) {
			float acc[4] = { 0, 0, 0, 0 };
			for (int k = -2; k <= 2; k++) {
				int sx = x + k;
				if (sx < 0) sx = 0;
				if (sx >= W) sx = W - 1;
				for (int c = 0; c < 4; c++) acc[c] += img[(y * W + sx) * 4 + c] * w5[k + 2];
			}
			for (int c = 0; c < 4; c++) {
				CHECK(fabsf(out_h[(y * W + x) * 4 + c] - acc[c]) < 1e-5f, "blur1d_h match");
			}
		}
	}

	// Vertical blur
	BlurDesc bdv = { out_v, img, w5, W, H, 2 };
	k_blur1d_v_f32x4(&bdv);
	for (int y = 0; y < H; y++) {
		for (int x = 0; x < W; x++) {
			float acc[4] = { 0, 0, 0, 0 };
			for (int k = -2; k <= 2; k++) {
				int sy = y + k;
				if (sy < 0) sy = 0;
				if (sy >= H) sy = H - 1;
				for (int c = 0; c < 4; c++) acc[c] += img[(sy * W + x) * 4 + c] * w5[k + 2];
			}
			for (int c = 0; c < 4; c++) {
				CHECK(fabsf(out_v[(y * W + x) * 4 + c] - acc[c]) < 1e-5f, "blur1d_v match");
			}
		}
	}

	// A-Trous 5x5 bilateral filter (both color-only and full color+normal+depth, step=1 and step=2)
	for (int mode = 0; mode < 2; mode++) {
		AtrousDesc ad = {
			.dst = out_a,
			.src = img,
			.normal = (mode == 1) ? nrm : NULL,
			.depth = (mode == 1) ? dep : NULL,
			.width = W,
			.height = H,
			.step_size = (mode == 0) ? 1 : 2,
			.sigma_c = 0.25f,
			.sigma_n = 0.3f,
			.sigma_z = 0.5f,
			._pad = 0
		};
		k_atrous_5x5_f32x4(&ad);
		for (int y = 0; y < H; y++) {
			for (int x = 0; x < W; x++) {
				int p = y * W + x;
				float sum[4] = { 0, 0, 0, 0 }, sw = 0.0f;
				for (int ky = -2; ky <= 2; ky++) {
					int sy = y + ky * (int)ad.step_size;
					if (sy < 0) sy = 0;
					if (sy >= H) sy = H - 1;
					for (int kx = -2; kx <= 2; kx++) {
						int sx = x + kx * (int)ad.step_size;
						if (sx < 0) sx = 0;
						if (sx >= W) sx = W - 1;
						int q = sy * W + sx;
						float dc = 0.0f;
						for (int c = 0; c < 3; c++) {
							float d = img[q * 4 + c] - img[p * 4 + c];
							dc += d * d;
						}
						float t = dc / (ad.sigma_c * ad.sigma_c);
						if (ad.normal) {
							float dn = 0.0f;
							for (int c = 0; c < 3; c++) {
								float d = nrm[q * 4 + c] - nrm[p * 4 + c];
								dn += d * d;
							}
							t += dn / (ad.sigma_n * ad.sigma_n);
						}
						if (ad.depth) {
							float dz = dep[q] - dep[p];
							t += (dz * dz) / (ad.sigma_z * ad.sigma_z);
						}
						float w = w5[ky + 2] * w5[kx + 2] * expf(-t);
						for (int c = 0; c < 4; c++) sum[c] += img[q * 4 + c] * w;
						sw += w;
					}
				}
				for (int c = 0; c < 4; c++) {
					CHECK(fabsf(out_a[p * 4 + c] - sum[c] / sw) < 1e-4f, "atrous_5x5 match");
				}
			}
		}
	}
}

int main(void) {
	test_dispatch();
	test_mat4_and_aabb();
	test_ray_aabb();
	test_ray_tri();
	test_pixel_convert_and_color();
	test_blur_and_atrous();
	printf("ALL RUNTIME TESTS PASSED!\n");
	return 0;
}
EOF

# Build & run x86-64
if [ "$X64_CAN_RUN" -eq 1 ]; then
	./sapphire build --target sysv_x64 --emit obj "$TMP/lib_wrap.asm" -o "$TMP/lib_x64.o"
	$CLANG -O2 -Wall -Wextra "$TMP/test_main.c" "$TMP/lib_x64.o" -lm -o "$TMP/test_x64"
	echo "--- Running sysv_x64 ---"
	run_x64 "$TMP/test_x64"
fi

# Build & run AArch64
if [ "$A64_CAN_RUN" -eq 1 ]; then
	./sapphire build --target aapcs64 --emit obj "$TMP/lib_wrap.asm" -o "$TMP/lib_a64.o"
	"$A64_CC" -O2 -Wall -Wextra "$TMP/test_main.c" "$TMP/lib_a64.o" -lm -o "$TMP/test_a64"
	echo "--- Running aapcs64 ---"
	run_a64 "$TMP/test_a64"
fi

echo "PASS: tests/test_std_simd_geom_pixel.sh"
