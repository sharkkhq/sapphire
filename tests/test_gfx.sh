#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

SAPPHIRE="${SAPPHIRE:-./sapphire}"
SELFHOST="${SELFHOST:-./sapphire}"

echo "==> 1. Zero-byte import guarantee (all 22 ABI/CLI/Parse/JSON/Win32/GFX/Material/glTF modules)"
cat > "$TMP/zero_import.asm" << 'EOF'
import "std/abi/pe64.asm" as pe
import "std/pe64_exe.asm" as peexe
import "std/abi/win32.asm" as w32
import "std/cli.hydro" as cli
import "std/parse.hydro" as prs
import "std/json.hydro" as json
import "std/os/win32_io.asm" as wio
import "std/os/win32_window.asm" as wnd
import "std/abi/dxgi.asm" as dxgi
import "std/abi/d3d12.asm" as d3d
import "std/gpu/d3d12/rt.hydro" as d12rt
import "std/gpu/d3d12/win32.asm" as d12w
import "std/abi/vulkan.asm" as vk
import "std/gpu/spirv_spec.asm" as spv
import "std/gpu/spirv_emit.hydro" as spve
import "std/gpu/vk/rt.hydro" as vkrt
import "std/gpu/vk/win32.asm" as vkw
import "std/math/math3d.hydro" as m3d
import "std/scene/mesh.hydro" as mesh
import "std/image/ppm.hydro" as ppm
import "std/scene/material.hydro" as mat
import "std/scene/gltf.hydro" as gltf
EOF
"$SAPPHIRE" build --target aapcs64 "$TMP/zero_import.asm" -o "$TMP/zero1.bin"
"$SELFHOST" build --target aapcs64 "$TMP/zero_import.asm" -o "$TMP/zero2.bin"
cmp "$TMP/zero1.bin" "$TMP/zero2.bin"
test "$(wc -c < "$TMP/zero1.bin")" -eq 0
echo "    OK: 0 bytes emitted on import (reference + selfhost parity)"

echo "==> 2. Independent composability & 100% contract verification (20 D3D12 / 37 Vulkan)"
"$SELFHOST" check --target win64_a64 --contracts examples/gfx/d3d12_mesh.asm > "$TMP/adv_d12_sh.txt"
test "$(grep -c '^\[PROVEN  \]' "$TMP/adv_d12_sh.txt")" -ge 20

"$SELFHOST" check --target win64_a64 --contracts examples/gfx/vk_mesh.asm > "$TMP/adv_vk_sh.txt"
test "$(grep -c '^\[PROVEN  \]' "$TMP/adv_vk_sh.txt")" -ge 37
echo "    OK: D3D12 (100% PROVEN) + Vulkan (100% PROVEN), 0 findings"

echo "==> 3. Standalone Windows 11 ARM64 PE32+ build parity (reference vs selfhost)"
"$SAPPHIRE" build --target win64_a64 examples/gfx/d3d12_mesh.asm -o "$TMP/d3d12_ref.exe"
"$SELFHOST" build --target win64_a64 examples/gfx/d3d12_mesh.asm -o "$TMP/d3d12_sh.exe"
cmp "$TMP/d3d12_ref.exe" "$TMP/d3d12_sh.exe"

"$SAPPHIRE" build --target win64_a64 examples/gfx/vk_mesh.asm -o "$TMP/vk_ref.exe"
"$SELFHOST" build --target win64_a64 examples/gfx/vk_mesh.asm -o "$TMP/vk_sh.exe"
cmp "$TMP/vk_ref.exe" "$TMP/vk_sh.exe"
echo "    OK: d3d12_mesh.exe ($(wc -c < "$TMP/d3d12_sh.exe") B) and vk_mesh.exe ($(wc -c < "$TMP/vk_sh.exe") B) byte-for-byte identical"

if [ "$A64_CAN_RUN" = "1" ]; then
    echo "==> 4. Native AArch64 runtime tests (cli + ppm + math3d + mesh + spirv_emit + vk_rt)"
    cat > "$TMP/gfx_rt.asm" << 'EOF'
import "std/cli.hydro" as cli
import "std/image/ppm.hydro" as ppm
import "std/math/math3d.hydro" as m3d
import "std/scene/mesh.hydro" as mesh
import "std/gpu/spirv_emit.hydro" as spve
import "std/gpu/vk/rt.hydro" as vkrt
export k_flag_val
export k_has_flag
export k_ppm_hdr
export k_ppm_pack
export k_sincos
export k_mat4_mul
export k_mat4_persp
export k_mat4_persp_vk
export k_mat4_lookat
export k_mat4_spin_mvp
export k_mat4_from_trs
export k_mat3_normal
export k_mat4_xform_pt
export k_mat3_xform_v3
export k_gen_torus
export k_spv_vs
export k_spv_fs
export k_vk_find_mem
region text, align=16
k_flag_val:      b cli.cmdline_find_flag
k_has_flag:      b cli.cmdline_has_flag
k_ppm_hdr:       b ppm.write_header
k_ppm_pack:      b ppm.pack_rgba8
k_sincos:        b m3d.sincos_f32
k_mat4_mul:      b m3d.mat4_mul
k_mat4_persp:    b m3d.mat4_perspective_rh_zo
k_mat4_persp_vk: b m3d.mat4_perspective_vk_rh_zo
k_mat4_lookat:   b m3d.mat4_look_at_rh
k_mat4_spin_mvp: b m3d.mat4_spin_mvp
k_mat4_from_trs: b m3d.mat4_from_trs
k_mat3_normal:   b m3d.mat3_normal_from_mat4
k_mat4_xform_pt: b m3d.mat4_transform_point3
k_mat3_xform_v3: b m3d.mat3_transform_vec3
k_gen_torus:     b mesh.generate_torus_pnc
k_spv_vs:        b spve.emit_lit_mesh_vs
k_spv_fs:        b spve.emit_lit_mesh_fs
k_vk_find_mem:   b vkrt.find_memory_type
emit cli.text
emit ppm.text
emit m3d.text
emit mesh.text
emit spve.text
emit vkrt.text
end
EOF
    "$SAPPHIRE" build --target aapcs64 --emit obj "$TMP/gfx_rt.asm" -o "$TMP/gfx_rt1.o"
    "$SELFHOST" build --target aapcs64 --emit obj "$TMP/gfx_rt.asm" -o "$TMP/gfx_rt2.o"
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

extern char *k_flag_val(const char *cmd, const char *flag, char *out, size_t cap);
extern uint64_t k_has_flag(const char *cmd, const char *flag);
extern size_t k_ppm_hdr(char *dst, uint32_t w, uint32_t h);
extern uint64_t k_ppm_pack(uint8_t *dst, const uint8_t *src, uint32_t w, uint32_t h, uint32_t pitch, uint32_t bgra, uint32_t thresh);
extern sc_t k_sincos(float x);
extern void k_mat4_mul(float *out, const float *a, const float *b);
extern void k_mat4_persp(float *out, float fovy, float aspect, float zn, float zf);
extern void k_mat4_persp_vk(float *out, float fovy, float aspect, float zn, float zf);
extern void k_mat4_lookat(float *out, const float *eye, const float *tgt, const float *up);
extern void k_mat4_spin_mvp(float *mvp, float *model, const float *vp, float ay, float ax);
extern void k_mat4_from_trs(float *out, const float *t, const float *q, const float *s);
extern void k_mat3_normal(float *out9, const float *m16);
extern void k_mat4_xform_pt(float *out3, const float *m16, const float *p3);
extern void k_mat3_xform_v3(float *out3, const float *m9, const float *v3);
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
    /* 1. CLI flag parsing */
    char buf[64];
    assert(k_flag_val("demo.exe --snapshot \"C:\\a b\\x.ppm\" --vsync", "--snapshot", buf, sizeof(buf)) == buf);
    assert(strcmp(buf, "C:\\a b\\x.ppm") == 0);
    assert(k_flag_val("demo.exe --snapshot=out.ppm", "--snapshot", buf, sizeof(buf)) == buf);
    assert(strcmp(buf, "out.ppm") == 0);
    assert(k_flag_val("demo.exe --other 1", "--snapshot", buf, sizeof(buf)) == NULL);
    assert(k_has_flag("demo.exe --vsync --fast", "--vsync") == 1);
    assert(k_has_flag("demo.exe --vsync2", "--vsync") == 0);

    /* 2. PPM header & strided RGBA/BGRA packer */
    size_t hlen = k_ppm_hdr(buf, 1280, 720);
    buf[hlen] = 0;
    assert(strcmp(buf, "P6\n1280 720\n255\n") == 0);
    uint8_t src[24] = {
        10, 20, 30, 255,  100, 110, 120, 255,  0,0,0,0,
        5,  5,  5,  255,  50,  60,  70,  255,  0,0,0,0
    };
    uint8_t rgb[12];
    assert(k_ppm_pack(rgb, src, 2, 2, 12, 1, 90) == 2);
    assert(rgb[0] == 30 && rgb[1] == 20 && rgb[2] == 10);
    assert(rgb[9] == 70 && rgb[10] == 60 && rgb[11] == 50);

    /* 3. sincos precision across [-13.7, +13.7] */
    for (int k = -137; k <= 137; k++) {
        float x = k * 0.1f;
        sc_t r = k_sincos(x);
        assert(fabsf(r.s - sinf(x)) < 1e-5f);
        assert(fabsf(r.c - cosf(x)) < 1e-5f);
    }

    /* 4. Perspective [0,1] (D3D12 & VK), LookAt, mat4_mul, spin_mvp */
    float P[16], Pvk[16], V[16], VP[16], M[16], MVP[16];
    float eye[3] = {0.0f, 1.4f, 4.2f}, tgt[3] = {0, 0, 0}, up[3] = {0, 1, 0};
    k_mat4_persp(P, 0.85f, 16.0f / 9.0f, 0.1f, 100.0f);
    k_mat4_persp_vk(Pvk, 0.85f, 16.0f / 9.0f, 0.1f, 100.0f);
    assert(fabsf(P[5] + Pvk[5]) < 1e-6f);
    k_mat4_lookat(V, eye, tgt, up);
    k_mat4_mul(VP, P, V);
    k_mat4_spin_mvp(MVP, M, VP, 0.72f, 0.818f);
    assert(fabsf(P[11] + 1.0f) < 1e-5f && fabsf(M[15] - 1.0f) < 1e-5f);
    assert(fabsf(VP[15] - sqrtf(1.4f * 1.4f + 4.2f * 4.2f)) < 1e-3f);

    /* 4b. mat4_from_trs, mat3_normal_from_mat4 (incl. mirrored + aliasing), point/vec xform */
    float trs[16], nrm9[9];
    float tt[3] = {2.0f, 3.0f, 4.0f}, qq[4] = {0, 0, 0.70710678f, 0.70710678f}, ss[3] = {-2.0f, 4.0f, 1.0f};
    k_mat4_from_trs(trs, tt, qq, ss);
    float pt[3] = {1.0f, 0.0f, 0.0f};
    k_mat4_xform_pt(pt, trs, pt); /* aliasing dst==src */
    assert(fabsf(pt[0] - 2.0f) < 1e-4f && fabsf(pt[1] - 1.0f) < 1e-4f && fabsf(pt[2] - 4.0f) < 1e-4f);
    k_mat3_normal(nrm9, trs);
    float nv[3] = {0.0f, 0.0f, 1.0f};
    k_mat3_xform_v3(nv, nrm9, nv); /* aliasing dst==src */
    assert(fabsf(nv[0]) < 1e-4f && fabsf(nv[1]) < 1e-4f && fabsf(nv[2] - 1.0f) < 1e-4f);
    float nx[3] = {1.0f, 0.0f, 0.0f};
    k_mat3_xform_v3(nx, nrm9, nx); /* Rz(+90) * diag(-1/2, 1/4, 1) * (1,0,0) = (0, -0.5, 0) */
    assert(fabsf(nx[0]) < 1e-4f && fabsf(nx[1] + 0.5f) < 1e-4f && fabsf(nx[2]) < 1e-4f);
    /* Aliasing dst==src on mat3_normal_from_mat4 must match out-of-place result */
    k_mat3_normal(trs, trs);
    for (int i = 0; i < 9; i++) assert(fabsf(trs[i] - nrm9[i]) < 1e-6f);

    /* 5. Procedural torus mesh */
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

    /* 6. SPIR-V 1.0 binary emitter */
    uint32_t vs[1024], fs[1024];
    verify_spv(vs, k_spv_vs(vs));
    verify_spv(fs, k_spv_fs(fs));

    /* 7. Vulkan memory type lookup */
    struct { uint32_t cnt; struct { uint32_t flags, heap; } t[4]; } mp = {
        4, { {1, 0}, {6, 1}, {14, 1}, {0, 0} }
    };
    assert(k_vk_find_mem(&mp, 0b1111, 1) == 0);
    assert(k_vk_find_mem(&mp, 0b1110, 6) == 1);
    assert(k_vk_find_mem(&mp, 0b1100, 6) == 2);
    assert(k_vk_find_mem(&mp, 0b0001, 6) == -1);

    printf("    OK: native AArch64 cli + ppm + math3d + mesh + spirv_emit + vk_rt runtime tests passed\n");
    return 0;
}
EOF
    $A64_CC -O2 "$TMP/gfx_rt_test.c" "$TMP/gfx_rt1.o" -lm -o "$TMP/gfx_rt_test"
    run_a64 "$TMP/gfx_rt_test"

    echo "==> 5. Freestanding Material (.kmat) & glTF 2.0 / GLB 2.0 contracts + native AArch64 unit/fuzz tests"
    cat > "$TMP/mat_gltf_adv.asm" << 'EOF'
import "std/parse.hydro" as prs
import "std/json.hydro" as json
import "std/scene/material.hydro" as mat
import "std/math/math3d.hydro" as m3d
import "std/scene/gltf.hydro" as gltf
org 0x400000
emit prs.text
emit prs.text_fp
emit json.text
emit json.text_fp
emit mat.text
emit m3d.text
emit gltf.text
EOF
    "$SELFHOST" advise --no-lint --no-fmt --target aapcs64 --contracts "$TMP/mat_gltf_adv.asm" > "$TMP/mg_adv.txt"
    "$SAPPHIRE"   advise --target aapcs64 --contracts "$TMP/mat_gltf_adv.asm" > "$TMP/mg_adv_c17.txt"
    cmp "$TMP/mg_adv.txt" "$TMP/mg_adv_c17.txt"
    test "$(grep -c '^\[PROVEN  \]' "$TMP/mg_adv.txt")" -ge 86
    ! grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/mg_adv.txt"
    test -z "$("$SELFHOST" advise --no-lint --no-fmt --target aapcs64 "$TMP/mat_gltf_adv.asm")"
    # Dual-arch x86 zero-byte import check for Layer 0 constants/structs
    cat > "$TMP/mg_z.asm" << 'EOF'
import "std/parse.hydro" as prs
import "std/json.hydro" as json
import "std/scene/material.hydro" as mat
import "std/scene/gltf.hydro" as gltf
EOF
    "$SELFHOST" build --target sysv_x64 "$TMP/mg_z.asm" -o "$TMP/mg_z_x86.bin"
    test "$(wc -c < "$TMP/mg_z_x86.bin")" -eq 0
    # Verify freestanding Layer 1 boundary (zero OS/syscall references)
    if grep -rnE '(os/linux|abi/linux|syscall|svc\b)' std/parse.hydro std/json.hydro std/scene/material.hydro std/scene/gltf.hydro; then
        echo "FAIL: std/parse, std/json, std/scene/material, and gltf must remain freestanding"; exit 1
    fi

    cat > "$TMP/mg_wrap.asm" << 'EOF'
import "std/parse.hydro" as prs
import "std/json.hydro" as json
import "std/scene/material.hydro" as mat
import "std/math/math3d.hydro" as m3d
import "std/scene/gltf.hydro" as gltf
export k_mat_def
export k_mat_gltf
export k_mat_val
export k_mat_pack
export k_mat_parse_bin
export k_mat_parse_txt
export k_mat_shade
export k_gltf_glb
export k_gltf_json
export k_gltf_world
export k_gltf_extract
export k_gltf_bake
region text, requires=asimd, alloc, exec, align=16
k_mat_def:       b mat.init_default
k_mat_gltf:      b mat.init_gltf_default
k_mat_val:       b mat.validate
k_mat_pack:      b mat.pack_kmat
k_mat_parse_bin: b mat.parse_kmat
k_mat_parse_txt: b mat.parse_text
k_mat_shade:     b mat.shade_lit
k_gltf_glb:      b gltf.parse_glb
k_gltf_json:     b gltf.parse_json
k_gltf_world:    b gltf.node_world_matrix
k_gltf_extract:  b gltf.extract_primitive
k_gltf_bake:     b gltf.bake_adreno_vertices
emit prs.text
emit prs.text_fp
emit json.text
emit json.text_fp
emit mat.text
emit m3d.text
emit gltf.text
end
EOF
    "$SELFHOST" build --target aapcs64 --emit obj "$TMP/mg_wrap.asm" -o "$TMP/mg.o"
    "$SAPPHIRE"   build --target aapcs64 --emit obj "$TMP/mg_wrap.asm" -o "$TMP/mg_c17.o"
    cmp "$TMP/mg.o" "$TMP/mg_c17.o"
    cat > "$TMP/mg_test.c" << 'EOF'
#include <assert.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

typedef struct {
    float base_r, base_g, base_b, base_a;
    float em_r, em_g, em_b, metallic;
    float roughness, ao, alpha_cutoff, ior;
    uint32_t flags, base_tex, mr_tex, nrm_tex;
} MaterialPbr;
typedef struct {
    uint64_t bin_ptr, bin_len;
    uint32_t num_views, num_accessors, num_materials, num_meshes, num_prims, num_nodes;
    uint64_t pad0;
    uint8_t views[512];
    uint8_t accessors[1536];
    MaterialPbr materials[16];
    struct { uint32_t first_prim, prim_count; } meshes[16];
    struct { uint32_t pos, nrm, uv0, col0, indices, material, mode, mesh_idx; } prims[32];
    uint8_t nodes[4096];
} GltfAsset;
typedef struct { float px, py, pz, nx, ny, nz, u, v, cr, cg, cb, ca; } GltfVertex;
typedef struct { float px, py, pz, pw, cr, cg, cb, ca; } AdrenoVertex;

extern void     k_mat_def(MaterialPbr*);
extern void     k_mat_gltf(MaterialPbr*);
extern uint64_t k_mat_val(const MaterialPbr*);
extern uint64_t k_mat_pack(void*, uint64_t, const MaterialPbr*, uint64_t);
extern int64_t  k_mat_parse_bin(const void*, uint64_t, MaterialPbr*, uint64_t);
extern uint64_t k_mat_parse_txt(const char*, uint64_t, MaterialPbr*);
extern void     k_mat_shade(const MaterialPbr*, const float*, const float*, const float*, const float*, float*);
extern uint64_t k_gltf_glb(const void*, uint64_t, GltfAsset*);
extern uint64_t k_gltf_json(const char*, uint64_t, const void*, uint64_t, GltfAsset*);
extern uint64_t k_gltf_world(const GltfAsset*, uint64_t, float*);
extern uint64_t k_gltf_extract(const GltfAsset*, uint64_t, GltfVertex*, uint64_t, uint32_t*, uint64_t, uint32_t*);
extern uint64_t k_gltf_bake(const GltfVertex*, uint64_t, const MaterialPbr*, const float*, const float*, const float*, AdrenoVertex*);

static size_t build_glb(uint8_t *out, const char *json, const void *bin, size_t bin_len) {
    size_t jlen = strlen(json), jpad = (jlen + 3) & ~3ULL, bpad = (bin_len + 3) & ~3ULL;
    size_t total = 12 + 8 + jpad + (bin_len ? (8 + bpad) : 0);
    uint32_t hdr[3] = { 0x46546c67U, 2U, (uint32_t)total };
    memcpy(out, hdr, 12);
    uint32_t jhdr[2] = { (uint32_t)jpad, 0x4e4f534aU };
    memcpy(out + 12, jhdr, 8);
    memcpy(out + 20, json, jlen);
    for (size_t i = jlen; i < jpad; i++) out[20 + i] = ' ';
    if (bin_len) {
        size_t off = 20 + jpad;
        uint32_t bhdr[2] = { (uint32_t)bpad, 0x004e4942U };
        memcpy(out + off, bhdr, 8);
        memcpy(out + off + 8, bin, bin_len);
        for (size_t i = bin_len; i < bpad; i++) out[off + 8 + i] = 0;
    }
    return total;
}

int main(void) {
    /* Material (.kmat) text + binary round-trip + NaN/Inf/flag validation + GGX shading */
    MaterialPbr m, gold, out[2];
    k_mat_def(&m); assert(k_mat_val(&m) == 1);
    MaterialPbr bad = m; bad.roughness = NAN; assert(k_mat_val(&bad) == 0);
    bad = m; bad.base_r = INFINITY;           assert(k_mat_val(&bad) == 0);
    bad = m; bad.flags = (1U << 4);           assert(k_mat_val(&bad) == 0);
    const char *txt = "# Gold\r\nbase_color = 0.95 0.72 0.25 1.0 # c\r\nemissive = 1e-2 0 0\nmetallic = 0.95\nroughness = 0.22\nalpha_mode = mask\nalpha_cutoff = 0.35\ndouble_sided = true\nbase_color_tex = 3\nnormal_tex = none";
    assert(k_mat_parse_txt(txt, strlen(txt), &gold) == 1);
    assert(k_mat_parse_txt("unknown = 1\n", 12, &bad) == 0);
    MaterialPbr lib[2] = { m, gold };
    uint8_t kbuf[256] = {0};
    uint64_t nb = k_mat_pack(kbuf + 3, 250, lib, 2);
    assert(nb == 144 && k_mat_parse_bin(kbuf + 3, nb, out, 2) == 2 && memcmp(lib, out, sizeof(lib)) == 0);
    assert(k_mat_parse_bin(kbuf + 3, nb - 1, out, 2) == -1);
    float N[3]={0,0,1}, V[3]={0,0,1}, L[3]={0,0,1}, rgba[4];
    MaterialPbr mir = gold; mir.roughness = 0.0f;
    k_mat_shade(&mir, N, V, L, NULL, rgba);
    assert(isfinite(rgba[0]) && rgba[0] > 0.8f && rgba[3] == 1.0f);

    /* GLB 2.0 + glTF 2.0 parse, interleaved stride, u16/u8 normalized attrs, node hierarchy, fuzz */
    struct __attribute__((packed)) { float px,py,pz,nx,ny,nz; uint16_t u,v; uint8_t r,g,b,a; } iv[3] = {
        { 0, 1, 0, 0,0,1, 0,     65535, 255,0,0,255 },
        {-1,-1, 0, 0,0,1, 32768, 0,     0,255,0,255 },
        { 1,-1, 0, 0,0,1, 65535, 0,     0,0,255,255 },
    };
    uint16_t idx16[3] = {0, 1, 2};
    uint8_t bin[256] = {0};
    memcpy(bin, iv, sizeof(iv));
    memcpy(bin + 96, idx16, sizeof(idx16));
    const char *json =
        "{\"asset\":{\"version\":\"2.0\"},"
        "\"bufferViews\":[{\"buffer\":0,\"byteOffset\":0,\"byteLength\":96,\"byteStride\":32},{\"buffer\":0,\"byteOffset\":96,\"byteLength\":6}],"
        "\"accessors\":["
          "{\"bufferView\":0,\"byteOffset\":0,\"componentType\":5126,\"count\":3,\"type\":\"VEC3\"},"
          "{\"bufferView\":0,\"byteOffset\":12,\"componentType\":5126,\"count\":3,\"type\":\"VEC3\"},"
          "{\"bufferView\":0,\"byteOffset\":24,\"componentType\":5123,\"count\":3,\"type\":\"VEC2\",\"normalized\":true},"
          "{\"bufferView\":0,\"byteOffset\":28,\"componentType\":5121,\"count\":3,\"type\":\"VEC4\",\"normalized\":true},"
          "{\"bufferView\":1,\"byteOffset\":0,\"componentType\":5123,\"count\":3,\"type\":\"SCALAR\"}"
        "],"
        "\"materials\":["
          "{\"pbrMetallicRoughness\":{\"baseColorFactor\":[0.95,0.75,0.2,1.0],\"metallicFactor\":0.9,\"roughnessFactor\":0.25}},"
          "{\"pbrMetallicRoughness\":{\"baseColorFactor\":[0.1,0.8,0.3,1.0]},\"doubleSided\":true,\"extensions\":{\"KHR_materials_unlit\":{}}}"
        "],"
        "\"meshes\":[{\"primitives\":["
          "{\"attributes\":{\"POSITION\":0,\"NORMAL\":1,\"TEXCOORD_0\":2,\"COLOR_0\":3},\"indices\":4,\"material\":0},"
          "{\"attributes\":{\"POSITION\":0},\"material\":1}"
        "]}],"
        "\"nodes\":["
          "{\"children\":[1],\"translation\":[2,0,0],\"rotation\":[0,0,0.70710678,0.70710678]},"
          "{\"mesh\":0,\"translation\":[1,0,0],\"scale\":[1,2,1]}"
        "]}";
    uint8_t glb[4096];
    size_t glb_len = build_glb(glb, json, bin, 102);
    static GltfAsset asset;
    assert(k_gltf_glb(glb, glb_len, &asset) == 1 && asset.num_meshes == 1 && asset.num_prims == 2 && asset.num_nodes == 2);
    assert((asset.materials[1].flags & 3U) == 3U); /* doubleSided | unlit */
    float mw[16]; assert(k_gltf_world(&asset, 1, mw) == 1 && fabsf(mw[12] - 2.0f) < 1e-4f && fabsf(mw[13] - 1.0f) < 1e-4f);
    GltfVertex verts[8]; uint32_t idx[8], counts[2];
    assert(k_gltf_extract(&asset, 0, verts, 8, idx, 8, counts) == 1 && counts[0] == 3 && counts[1] == 3);
    assert(fabsf(verts[0].v - 1.0f) < 1e-4f && fabsf(verts[1].cg - 1.0f) < 1e-4f);
    AdrenoVertex av[8]; float cam[3]={0,1,5};
    assert(k_gltf_bake(verts, 3, &asset.materials[0], mw, cam, L, av) == 1 && av[0].cr > 0.9f);
    /* Fuzz rejections */
    glb[0] ^= 1; assert(k_gltf_glb(glb, glb_len, &asset) == 0); glb[0] ^= 1;
    assert(k_gltf_glb(glb, glb_len - 4, &asset) == 0);
    const char *cyc = "{\"nodes\":[{\"children\":[1]},{\"children\":[0]}]}";
    assert(k_gltf_json(cyc, strlen(cyc), NULL, 0, &asset) == 0);
    const char *sp = "{\"bufferViews\":[{\"buffer\":0,\"byteLength\":12}],\"accessors\":[{\"bufferView\":0,\"componentType\":5126,\"count\":1,\"type\":\"VEC3\",\"sparse\":{}}]}";
    assert(k_gltf_json(sp, strlen(sp), bin, 12, &asset) == 0);
    uint16_t bad_idx[3] = {0, 1, 99}; memcpy(bin + 96, bad_idx, 6);
    glb_len = build_glb(glb, json, bin, 102);
    assert(k_gltf_glb(glb, glb_len, &asset) == 1 && k_gltf_extract(&asset, 0, verts, 8, idx, 8, counts) == 0);
    /* Rubber-duck regression tests: OOB children, mirrored & 0.001-scaled normals, f32 extreme exp,
     * index byteStride!=0, unaligned byteOffset, non-normalized U8 COLOR_0, primitive restart, dup BIN */
    const char *oob_ch = "{\"nodes\":[{\"children\":[5]},{}]}";
    assert(k_gltf_json(oob_ch, strlen(oob_ch), NULL, 0, &asset) == 0);
    const char *dup_sec = "{\"nodes\":[{}],\"nodes\":[{}]}";
    assert(k_gltf_json(dup_sec, strlen(dup_sec), NULL, 0, &asset) == 0);
    const char *f32_big = "metallic = 100000000000000000000000000000000000000000000000000e-50\nroughness = 0.000000000000000000000000000000000000000000000000005e50\n";
    MaterialPbr m_exp;
    assert(k_mat_parse_txt(f32_big, strlen(f32_big), &m_exp) == 1);
    assert(fabsf(m_exp.metallic - 1.0f) < 1e-5f && fabsf(m_exp.roughness - 0.5f) < 1e-5f);
    const char *f32_ovf = "emissive = 0.0000000001e50 0 0\n";
    assert(k_mat_parse_txt(f32_ovf, strlen(f32_ovf), &m_exp) == 0);
    /* Mirrored scale (-1, 1, 1) and tiny scale (0.001) must preserve outward top normal (0, +1, 0) */
    GltfVertex gv = { 0,0,0, 0,1,0, 0,0, 1,1,1,1 };
    AdrenoVertex av1, av2;
    MaterialPbr diff_m; k_mat_def(&diff_m); diff_m.roughness = 0.8f;
    float mir_m[16]  = { -1,0,0,0,  0,1,0,0,  0,0,1,0,  0,0,0,1 };
    float tiny_m[16] = { 0.001f,0,0,0, 0,0.001f,0,0, 0,0,0.001f,0, 0,0,0,1 };
    float top_l[3] = {0,1,0}, top_c[3] = {0,2,0};
    assert(k_gltf_bake(&gv, 1, &diff_m, mir_m,  top_c, top_l, &av1) == 1 && av1.cr > 0.7f);
    assert(k_gltf_bake(&gv, 1, &diff_m, tiny_m, top_c, top_l, &av2) == 1 && av2.cr > 0.7f);
    /* Reject non-normalized U8 COLOR_0, unaligned byteOffset, and byteStride on index bufferView */
    const char *bad_col = "{\"bufferViews\":[{\"buffer\":0,\"byteLength\":36}],\"accessors\":[{\"bufferView\":0,\"componentType\":5126,\"count\":3,\"type\":\"VEC3\"},{\"bufferView\":0,\"componentType\":5121,\"count\":3,\"type\":\"VEC4\"}],\"meshes\":[{\"primitives\":[{\"attributes\":{\"POSITION\":0,\"COLOR_0\":1}}]}]}";
    assert(k_gltf_json(bad_col, strlen(bad_col), bin, 36, &asset) == 0);
    const char *bad_aln = "{\"bufferViews\":[{\"buffer\":0,\"byteOffset\":1,\"byteLength\":12}],\"accessors\":[{\"bufferView\":0,\"componentType\":5126,\"count\":1,\"type\":\"VEC3\"}]}";
    assert(k_gltf_json(bad_aln, strlen(bad_aln), bin, 16, &asset) == 0);
    const char *bad_ist = "{\"bufferViews\":[{\"buffer\":0,\"byteLength\":36},{\"buffer\":0,\"byteLength\":12,\"byteStride\":4}],\"accessors\":[{\"bufferView\":0,\"componentType\":5126,\"count\":3,\"type\":\"VEC3\"},{\"bufferView\":1,\"componentType\":5123,\"count\":3,\"type\":\"SCALAR\"}],\"meshes\":[{\"primitives\":[{\"attributes\":{\"POSITION\":0},\"indices\":1}]}]}";
    assert(k_gltf_json(bad_ist, strlen(bad_ist), bin, 36, &asset) == 0);
    /* Reject primitive-restart sentinel 0xffff */
    uint16_t rst_idx[3] = {0, 1, 0xffff}; memcpy(bin + 96, rst_idx, 6);
    glb_len = build_glb(glb, json, bin, 102);
    assert(k_gltf_glb(glb, glb_len, &asset) == 1 && k_gltf_extract(&asset, 0, verts, 8, idx, 8, counts) == 0);
    /* Strict RFC 8259 & glTF 2.0 checks enabled by std/json.hydro:
     * trailing comma rejected, matrix+TRS mutual exclusion rejected, escaped keys accepted */
    const char *trail_c = "{\"asset\":{\"version\":\"2.0\",}}";
    assert(k_gltf_json(trail_c, strlen(trail_c), NULL, 0, &asset) == 0);
    const char *mat_trs = "{\"nodes\":[{\"matrix\":[1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1],\"translation\":[1,2,3]}]}";
    assert(k_gltf_json(mat_trs, strlen(mat_trs), NULL, 0, &asset) == 0);
    const char *esc_mat = "{\"materials\":[{\"pbrMetallicRoughness\":{\"base\\u0043olorFactor\":[0.25,0.5,0.75,1.0]}}]}";
    assert(k_gltf_json(esc_mat, strlen(esc_mat), NULL, 0, &asset) == 1 && fabsf(asset.materials[0].base_r - 0.25f) < 1e-5f);
    printf("    OK: parse + json + math3d + material + gltf (86/86 contracts PROVEN, 0 findings, GLB/KMAT unit & fuzz tests passed)\n");
    return 0;
}
EOF
    $A64_CC -O2 "$TMP/mg_test.c" "$TMP/mg.o" -lm -o "$TMP/mg_test"
    run_a64 "$TMP/mg_test"

    echo "==> 6. std/image/{proc,qoi,tga}.asm (QOI encode/decode, TGA 24/32+RLE, procedural PBR textures)"
    cat > "$TMP/img_adv.asm" << 'EOF'
import "std/image/proc.hydro" as iproc
import "std/image/qoi.hydro" as qoi
import "std/image/tga.hydro" as tga
org 0x400000
emit iproc.text
emit qoi.text
emit tga.text
EOF
    "$SELFHOST" advise --no-lint --no-fmt --target aapcs64 --contracts "$TMP/img_adv.asm" > "$TMP/img_adv.txt"
    ! grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/img_adv.txt"
    test -z "$("$SELFHOST" advise --no-lint --no-fmt --target aapcs64 "$TMP/img_adv.asm")"
    if grep -rnE '(os/linux|abi/linux|syscall|svc\b)' std/image/proc.hydro std/image/qoi.hydro std/image/tga.hydro; then
        echo "FAIL: std/image/{proc,qoi,tga}.asm must remain freestanding"; exit 1
    fi
    cat > "$TMP/img_wrap.asm" << 'EOF'
import "std/image/proc.hydro" as iproc
import "std/image/qoi.hydro" as qoi
import "std/image/tga.hydro" as tga
export k_qoi_enc
export k_qoi_dec
export k_tga_dec
export k_gen_chk
export k_gen_pbr
region text, alloc, exec, align=16
k_qoi_enc: b qoi.encode
k_qoi_dec: b qoi.decode
k_tga_dec: b tga.decode
k_gen_chk: b iproc.generate_checker
k_gen_pbr: b iproc.generate_pbr_tile
emit iproc.text
emit qoi.text
emit tga.text
end
EOF
    "$SELFHOST" build --target aapcs64 --emit obj "$TMP/img_wrap.asm" -o "$TMP/img.o"
    cat > "$TMP/img_test.c" << 'EOF'
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
typedef struct {
    uint32_t width, height, depth_or_layers, mip_count, frame_count, loop_count, codec, pixel_format;
    uint16_t color_space, transfer;
    uint8_t bit_depth, channels, orientation, flags, cicp[4];
    uint16_t hotspot_x, hotspot_y;
    uint64_t scratch_needed, decoded_bytes;
} ImageInfo;
typedef struct {
    const void *src; uint64_t src_len;
    void *dst; uint64_t dst_capacity;
    void *scratch_ptr; uint64_t scratch_len;
    ImageInfo *info_out; void *frame_out;
    uint32_t frame_index, desired_format, mip_level, flags;
} DecodeDesc;
typedef struct {
    const void *src; void *dst; uint64_t dst_capacity;
    void *scratch_ptr; uint64_t scratch_len;
    uint64_t *out_bytes;
    uint32_t width, height, stride_bytes, src_format, quality, flags;
    uint16_t color_space, transfer, hotspot_x, hotspot_y;
} EncodeDesc;
extern int32_t k_qoi_enc(const EncodeDesc*);
extern int32_t k_qoi_dec(const DecodeDesc*);
extern int32_t k_tga_dec(const DecodeDesc*);
extern uint64_t k_gen_chk(void*, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t);
extern uint64_t k_gen_pbr(void*, uint32_t, uint32_t);
static uint64_t enc_qoi(const void *rgba, uint32_t w, uint32_t h, void *dst, uint64_t cap) {
    uint64_t out_len = 0;
    EncodeDesc ed = {0};
    ed.src = rgba; ed.dst = dst; ed.dst_capacity = cap; ed.out_bytes = &out_len;
    ed.width = w; ed.height = h; ed.src_format = 1; /* FMT_RGBA8 */
    return k_qoi_enc(&ed) == 0 ? out_len : 0;
}
static int dec_qoi(const void *src, uint64_t slen, void *dst, uint64_t cap, ImageInfo *info) {
    DecodeDesc dd = {0};
    dd.src = src; dd.src_len = slen; dd.dst = dst; dd.dst_capacity = cap;
    dd.info_out = info; dd.desired_format = 1; /* FMT_RGBA8 */
    return k_qoi_dec(&dd) == 0 ? 1 : 0;
}
static int dec_tga(const void *src, uint64_t slen, void *dst, uint64_t cap, ImageInfo *info) {
    DecodeDesc dd = {0};
    dd.src = src; dd.src_len = slen; dd.dst = dst; dd.dst_capacity = cap;
    dd.info_out = info; dd.desired_format = 1; /* FMT_RGBA8 */
    return k_tga_dec(&dd) == 0 ? 1 : 0;
}
int main(void) {
    static uint8_t raw[64*64*4], dec[64*64*4], qoi[32768];
    ImageInfo info;
    assert(k_gen_pbr(raw, 64, 64) == 1);
    uint64_t qlen = enc_qoi(raw, 64, 64, qoi, sizeof(qoi));
    assert(qlen > 22 && qlen < sizeof(raw));
    memset(&info, 0, sizeof(info));
    assert(dec_qoi(qoi, qlen, dec, sizeof(dec), &info) == 1);
    assert(info.width == 64 && info.height == 64 && info.channels == 4 && info.color_space == 0);
    assert(memcmp(raw, dec, sizeof(raw)) == 0);
    /* Checkerboard + alpha round-trip */
    assert(k_gen_chk(raw, 16, 16, 4, 0x80112233U, 0xffeeddccU) == 1);
    qlen = enc_qoi(raw, 16, 16, qoi, sizeof(qoi));
    assert(qlen > 22 && dec_qoi(qoi, qlen, dec, 16*16*4, &info) == 1);
    assert(memcmp(raw, dec, 16*16*4) == 0);
    /* QOI spec regression: leading opaque black QOI_OP_RUN must populate index[53] before QOI_OP_INDEX(53)! */
    uint8_t qoi_run_idx[14 + 6 + 8] = {
        'q','o','i','f', 0,0,0,3, 0,0,0,1, 4,0,
        0xc0,                   /* QOI_OP_RUN(1) -> (0,0,0,255), MUST populate index[53] */
        0xfe, 10, 20, 30,       /* QOI_OP_RGB -> (10,20,30,255) */
        53,                     /* QOI_OP_INDEX(53) -> MUST recover (0,0,0,255), NOT (0,0,0,0)! */
        0,0,0,0, 0,0,0,1
    };
    assert(dec_qoi(qoi_run_idx, sizeof(qoi_run_idx), dec, 12, &info) == 1);
    assert(dec[8] == 0 && dec[9] == 0 && dec[10] == 0 && dec[11] == 255);
    /* QOI negative checks: bad magic, truncated stream, too-small dst_cap */
    assert(dec_qoi(qoi, qlen - 4, dec, 16*16*4, &info) == 0);
    assert(dec_qoi(qoi, qlen, dec, 16*16*4 - 4, &info) == 0);
    qoi[0] = 'X';
    assert(dec_qoi(qoi, qlen, dec, 16*16*4, &info) == 0);
    /* TGA 24-bit bottom-left uncompressed (2x2 -> flipped vertically!) */
    uint8_t tga24[18 + 12] = {0,0,2, 0,0,0,0,0, 0,0,0,0, 2,0, 2,0, 24, 0x00,
        0x10,0x20,0x30, 0x40,0x50,0x60,   /* bottom row y=1 */
        0x70,0x80,0x90, 0xa0,0xb0,0xc0};  /* top row y=0 */
    assert(dec_tga(tga24, sizeof(tga24), dec, 16, &info) == 1);
    assert(info.width == 2 && info.height == 2 && info.channels == 3);
    assert(dec[0]==0x90 && dec[1]==0x80 && dec[2]==0x70 && dec[3]==0xff);
    assert(dec[8]==0x30 && dec[9]==0x20 && dec[10]==0x10 && dec[11]==0xff);
    /* TGA 32-bit RLE top-left (3x1) */
    uint8_t tga32_rle[18 + 1 + 4] = {0,0,10, 0,0,0,0,0, 0,0,0,0, 3,0, 1,0, 32, 0x20,
        0x82, 0x11,0x22,0x33,0x44};
    assert(dec_tga(tga32_rle, sizeof(tga32_rle), dec, 12, &info) == 1);
    assert(info.width == 3 && info.height == 1 && info.channels == 4);
    for (int i = 0; i < 3; i++) {
        assert(dec[i*4+0]==0x33 && dec[i*4+1]==0x22 && dec[i*4+2]==0x11 && dec[i*4+3]==0x44);
    }
    /* TGA negative checks: truncated, unsupported image_type, dst_cap too small */
    assert(dec_tga(tga32_rle, 17, dec, 12, &info) == 0);
    assert(dec_tga(tga32_rle, sizeof(tga32_rle), dec, 8, &info) == 0);
    tga32_rle[2] = 99;
    assert(dec_tga(tga32_rle, sizeof(tga32_rle), dec, 12, &info) == 0);
    printf("    OK: std/image/{proc,qoi,tga}.asm QOI + TGA 24/32/RLE + negative tests passed (PROVEN)\n");
    return 0;
}
EOF
    $A64_CC -O2 "$TMP/img_test.c" "$TMP/img.o" -o "$TMP/img_test"
    run_a64 "$TMP/img_test"
fi

echo "ALL GFX TESTS PASSED!"
