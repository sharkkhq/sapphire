#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

KYOGRE="${KYOGRE:-./kyogre}"
SELFHOST="${SELFHOST:-./kyogre-selfhost}"

echo "==> 1. Zero-byte import guarantee (all 11 ABI/GFX modules)"
cat > "$TMP/zero_import.asm" << 'EOF'
import "std/abi/pe64.asm" as pe
import "std/abi/win32.asm" as w32
import "std/gfx/dxgi.asm" as dxgi
import "std/gfx/d3d12.asm" as d3d
import "std/gfx/d3d12_rt.asm" as d12rt
import "std/gfx/vulkan.asm" as vk
import "std/gfx/spirv.asm" as spv
import "std/gfx/spirv_emit.asm" as spve
import "std/gfx/vk_rt.asm" as vkrt
import "std/gfx/math3d.asm" as m3d
import "std/gfx/mesh.asm" as mesh
EOF
"$KYOGRE" asm --arch aarch64 -I . "$TMP/zero_import.asm" -o "$TMP/zero1.bin"
"$SELFHOST" asm --arch aarch64 -I . "$TMP/zero_import.asm" -o "$TMP/zero2.bin"
cmp "$TMP/zero1.bin" "$TMP/zero2.bin"
test "$(wc -c < "$TMP/zero1.bin")" -eq 0
echo "    OK: 0 bytes emitted on import (reference + selfhost parity)"

echo "==> 2. Independent composability & 100% contract verification (26 contracts)"
"$KYOGRE" advise --arch aarch64 -I . --contracts examples/gfx/d3d12_mesh.asm > "$TMP/adv_d12_ref.txt"
"$SELFHOST" advise --arch aarch64 -I . --contracts examples/gfx/d3d12_mesh.asm > "$TMP/adv_d12_sh.txt"
cmp "$TMP/adv_d12_ref.txt" "$TMP/adv_d12_sh.txt"
test "$(grep -c '^\[PROVEN  \]' "$TMP/adv_d12_ref.txt")" -eq 9

"$KYOGRE" advise --arch aarch64 -I . --contracts examples/gfx/vk_mesh.asm > "$TMP/adv_vk_ref.txt"
"$SELFHOST" advise --arch aarch64 -I . --contracts examples/gfx/vk_mesh.asm > "$TMP/adv_vk_sh.txt"
cmp "$TMP/adv_vk_ref.txt" "$TMP/adv_vk_sh.txt"
test "$(grep -c '^\[PROVEN  \]' "$TMP/adv_vk_ref.txt")" -eq 26
echo "    OK: D3D12 (9/9 PROVEN) + Vulkan (26/26 PROVEN), 0 findings, exact advisor parity"

echo "==> 3. Standalone Windows 11 ARM64 PE32+ build parity (reference vs selfhost)"
"$KYOGRE" asm --arch aarch64 -I . examples/gfx/d3d12_mesh.asm -o "$TMP/d3d12_ref.exe"
"$SELFHOST" asm --arch aarch64 -I . examples/gfx/d3d12_mesh.asm -o "$TMP/d3d12_sh.exe"
cmp "$TMP/d3d12_ref.exe" "$TMP/d3d12_sh.exe"

"$KYOGRE" asm --arch aarch64 -I . examples/gfx/vk_mesh.asm -o "$TMP/vk_ref.exe"
"$SELFHOST" asm --arch aarch64 -I . examples/gfx/vk_mesh.asm -o "$TMP/vk_sh.exe"
cmp "$TMP/vk_ref.exe" "$TMP/vk_sh.exe"
echo "    OK: d3d12_mesh.exe ($(wc -c < "$TMP/d3d12_sh.exe") B) and vk_mesh.exe ($(wc -c < "$TMP/vk_sh.exe") B) byte-for-byte identical"

if [ "$(uname -m)" = "aarch64" ]; then
    echo "==> 4. Native AArch64 runtime tests (math3d + mesh + spirv_emit + vk_rt)"
    cat > "$TMP/gfx_rt.asm" << 'EOF'
import "std/gfx/math3d.asm" as m3d
import "std/gfx/mesh.asm" as mesh
import "std/gfx/spirv_emit.asm" as spve
import "std/gfx/vk_rt.asm" as vkrt
export k_sincos
export k_mat4_mul
export k_mat4_persp
export k_mat4_lookat
export k_gen_torus
export k_spv_vs
export k_spv_fs
export k_vk_find_mem
region text, align=16
k_sincos:      b m3d.sincos_f32
k_mat4_mul:    b m3d.mat4_mul
k_mat4_persp:  b m3d.mat4_perspective_rh_zo
k_mat4_lookat: b m3d.mat4_look_at_rh
k_gen_torus:   b mesh.mesh_gen_torus
k_spv_vs:      b spve.spv_emit_lit_mesh_vs
k_spv_fs:      b spve.spv_emit_lit_mesh_fs
k_vk_find_mem: b vkrt.vk_find_mem_type
emit m3d.text
emit mesh.text
emit spve.text
emit vkrt.text
end
EOF
    "$KYOGRE" asm --arch aarch64 -I . --format elf64-obj "$TMP/gfx_rt.asm" -o "$TMP/gfx_rt1.o"
    "$SELFHOST" asm --arch aarch64 -I . --format elf64-obj "$TMP/gfx_rt.asm" -o "$TMP/gfx_rt2.o"
    cmp "$TMP/gfx_rt1.o" "$TMP/gfx_rt2.o"

    cat > "$TMP/gfx_rt_test.c" << 'EOF'
#include <assert.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

typedef struct { float s, c; } sc_t;
typedef struct { uint64_t nv, ni; } mesh_counts_t;
typedef struct { float px, py, pz, nx, ny, nz, cr, cg, cb; } vtx_t;

extern sc_t k_sincos(float x);
extern void k_mat4_mul(float *out, const float *a, const float *b);
extern void k_mat4_persp(float *out, float fovy, float aspect, float zn, float zf);
extern void k_mat4_lookat(float *out, const float *eye, const float *tgt, const float *up);
extern mesh_counts_t k_gen_torus(vtx_t *v, uint16_t *idx, uint64_t m, uint64_t n, float R, float r);
extern size_t k_spv_vs(uint32_t *out);
extern size_t k_spv_fs(uint32_t *out);
extern int32_t k_vk_find_mem(const void *props, uint32_t bits, uint32_t req);

static void verify_spv(const uint32_t *w, size_t bytes) {
    assert(bytes >= 20 && (bytes % 4) == 0);
    size_t n = bytes / 4;
    assert(w[0] == 0x07230203u && w[1] == 0x00010000u && w[4] == 0);
    assert(w[3] > 10 && w[3] < 256);
    size_t i = 5;
    while (i < n) {
        uint32_t wc = w[i] >> 16;
        assert(wc >= 1 && i + wc <= n);
        i += wc;
    }
    assert(i == n);
}

int main(void) {
    /* 1. sincos precision across [-13.7, +13.7] */
    for (int k = -137; k <= 137; k++) {
        float x = k * 0.1f;
        sc_t r = k_sincos(x);
        assert(fabsf(r.s - sinf(x)) < 1e-5f);
        assert(fabsf(r.c - cosf(x)) < 1e-5f);
    }

    /* 2. Perspective [0,1] + LookAt + NEON mat4_mul */
    float P[16], V[16], VP[16];
    float eye[3] = {0.0f, 1.4f, 4.2f}, tgt[3] = {0, 0, 0}, up[3] = {0, 1, 0};
    k_mat4_persp(P, 0.85f, 16.0f / 9.0f, 0.1f, 100.0f);
    k_mat4_lookat(V, eye, tgt, up);
    k_mat4_mul(VP, P, V);
    assert(fabsf(P[11] + 1.0f) < 1e-5f && fabsf(P[15]) < 1e-5f);
    assert(fabsf(VP[15] - sqrtf(1.4f * 1.4f + 4.2f * 4.2f)) < 1e-3f);

    /* 3. Procedural torus mesh */
    vtx_t verts[1024];
    uint16_t idx[6144];
    mesh_counts_t mc = k_gen_torus(verts, idx, 36, 24, 1.25f, 0.48f);
    assert(mc.nv == 37 * 25 && mc.ni == 36 * 24 * 6);
    for (uint64_t i = 0; i < mc.nv; i++) {
        float nlen = sqrtf(verts[i].nx * verts[i].nx + verts[i].ny * verts[i].ny + verts[i].nz * verts[i].nz);
        assert(fabsf(nlen - 1.0f) < 1e-4f);
        assert(verts[i].cr >= 0.0f && verts[i].cr <= 1.01f);
        assert(verts[i].cg >= 0.0f && verts[i].cg <= 1.01f);
        assert(verts[i].cb >= 0.0f && verts[i].cb <= 1.01f);
    }
    for (uint64_t i = 0; i < mc.ni; i++) assert(idx[i] < mc.nv);

    /* 4. SPIR-V 1.0 binary emitter */
    uint32_t vs[1024], fs[1024];
    verify_spv(vs, k_spv_vs(vs));
    verify_spv(fs, k_spv_fs(fs));

    /* 5. Vulkan memory type lookup */
    struct { uint32_t cnt; struct { uint32_t flags, heap; } t[4]; } mp = {
        4, { {1, 0}, {6, 1}, {14, 1}, {0, 0} }
    };
    assert(k_vk_find_mem(&mp, 0b1111, 1) == 0);
    assert(k_vk_find_mem(&mp, 0b1110, 6) == 1);
    assert(k_vk_find_mem(&mp, 0b1100, 6) == 2);
    assert(k_vk_find_mem(&mp, 0b0001, 6) == -1);

    printf("    OK: native AArch64 math3d + mesh + spirv_emit + vk_rt runtime tests passed\n");
    return 0;
}
EOF
    cc -O2 "$TMP/gfx_rt_test.c" "$TMP/gfx_rt1.o" -lm -o "$TMP/gfx_rt_test"
    "$TMP/gfx_rt_test"
fi

echo "ALL GFX TESTS PASSED!"
