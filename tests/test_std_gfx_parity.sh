#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

KYOGRE="${KYOGRE:-./kyogre}"
QEMU_X64="${QEMU_X64:-/usr/local/bin/qemu-x86_64}"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "=== Issue #9: Dual-Arch (aapcs64 + sysv_x64) std/gfx/ Parity Suite ==="

# ----------------------------------------------------------------------------
# Stage 1: Import-only 0-byte guarantee on BOTH aapcs64 and sysv_x64
# ----------------------------------------------------------------------------
echo "==> Stage 1: Zero-byte import check (aapcs64 + sysv_x64)"
cat > "$TMP/zero_import.asm" << 'EOF'
import "std/gfx/ppm.asm" as ppm
import "std/gfx/font5x7.asm" as f57
import "std/gfx/mesh.asm" as mesh
import "std/gfx/material.asm" as mat
import "std/gfx/gltf.asm" as gltf
EOF

"$KYOGRE" build --target aapcs64 "$TMP/zero_import.asm" -o "$TMP/z_a64.bin"
"$KYOGRE" build --target sysv_x64 "$TMP/zero_import.asm" -o "$TMP/z_x64.bin"
test "$(wc -c < "$TMP/z_a64.bin")" -eq 0
test "$(wc -c < "$TMP/z_x64.bin")" -eq 0
echo "    OK: 0 bytes emitted on import for all 5 std/gfx/ modules on both aapcs64 and sysv_x64"

# ----------------------------------------------------------------------------
# Generate minimal valid GLB 2.0 binary fixture (1 triangle mesh, 1 PBR mat, 1 transformed node)
# ----------------------------------------------------------------------------
python3 - "$TMP/fixture.glb" << 'PY'
import json, struct, sys

# 3 interleaved vertices (32B stride):
#   pos: f32x3 (+0), nrm: f32x3 (+12), uv0: u16x2 normalized (+24), col0: u8x4 normalized (+28)
verts = [
    ( 0.0,  1.0, 0.0,   0.0, 0.0, 1.0,   0,     65535,   255,   0,   0, 255),
    (-1.0, -1.0, 0.0,   0.0, 0.0, 1.0,   32768, 0,       0,   255,   0, 255),
    ( 1.0, -1.0, 0.0,   0.0, 0.0, 1.0,   65535, 0,       0,     0, 255, 255),
]
bin_buf = bytearray()
for v in verts:
    bin_buf += struct.pack("<6f2H4B", *v)
assert len(bin_buf) == 96
bin_buf += struct.pack("<3H", 0, 1, 2)
assert len(bin_buf) == 102

doc = {
    "asset": {"version": "2.0"},
    "bufferViews": [
        {"buffer": 0, "byteOffset": 0, "byteLength": 96, "byteStride": 32},
        {"buffer": 0, "byteOffset": 96, "byteLength": 6},
    ],
    "accessors": [
        {"bufferView": 0, "byteOffset": 0,  "componentType": 5126, "count": 3, "type": "VEC3"},
        {"bufferView": 0, "byteOffset": 12, "componentType": 5126, "count": 3, "type": "VEC3"},
        {"bufferView": 0, "byteOffset": 24, "componentType": 5123, "count": 3, "type": "VEC2", "normalized": True},
        {"bufferView": 0, "byteOffset": 28, "componentType": 5121, "count": 3, "type": "VEC4", "normalized": True},
        {"bufferView": 1, "byteOffset": 0,  "componentType": 5123, "count": 3, "type": "SCALAR"},
    ],
    "materials": [
        {
            "pbrMetallicRoughness": {
                "baseColorFactor": [0.95, 0.72, 0.25, 1.0],
                "metallicFactor": 0.9,
                "roughnessFactor": 0.25,
            }
        }
    ],
    "meshes": [
        {
            "primitives": [
                {
                    "attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2, "COLOR_0": 3},
                    "indices": 4,
                    "material": 0,
                }
            ]
        }
    ],
    "nodes": [
        {
            "mesh": 0,
            "translation": [2.0, -1.5, 3.0],
            "rotation": [0.0, 0.0, 0.70710678, 0.70710678],
            "scale": [1.0, 2.0, 0.5],
        }
    ],
}

jbytes = json.dumps(doc, separators=(",", ":")).encode("ascii")
while len(jbytes) % 4 != 0:
    jbytes += b" "
while len(bin_buf) % 4 != 0:
    bin_buf += b"\x00"

total = 12 + 8 + len(jbytes) + 8 + len(bin_buf)
glb = bytearray()
glb += struct.pack("<3I", 0x46546c67, 2, total)
glb += struct.pack("<2I", len(jbytes), 0x4e4f534a)
glb += jbytes
glb += struct.pack("<2I", len(bin_buf), 0x004e4942)
glb += bin_buf

open(sys.argv[1], "wb").write(glb)
PY

# ----------------------------------------------------------------------------
# Build shared dual-arch W^X ELF64 parity harness
# ----------------------------------------------------------------------------
cat > "$TMP/parity_gfx.asm" << 'EOF'
import "std/abi/elf64.asm" as elf
import "std/parse.asm" as prs
import "std/json.asm" as json
import "std/gfx/math3d.asm" as m3d
import "std/gfx/ppm.asm" as ppm
import "std/gfx/font5x7.asm" as f57
import "std/gfx/mesh.asm" as mesh
import "std/gfx/material.asm" as mat
import "std/gfx/gltf.asm" as gltf

if_arch x86
    bits 64
end

org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=text_end - ehdr, rw_vaddr=text_end, rw_filesz=0, rw_memsz=mem_end - text_end)

// ---- Read-only test fixtures ----
align 16
// Strided 4x2 RGBA/BGRA source image (pitch = 20 bytes = 4*4 + 4 pad)
ppm_src_pixels:
    // Row 0: 4 pixels + 4 padding bytes
    byte 10,  20,  30, 255,   80,  90, 100, 255,   5,   5,   5, 255,   200, 100,  50, 255,   0xde, 0xad, 0xbe, 0xef
    // Row 1: 4 pixels + 4 padding bytes
    byte 50,  50,  50, 255,   50,  50,  51, 255,   0, 255,   0, 255,    40,  60,  49, 255,   0xca, 0xfe, 0xba, 0xbe

f57_title:
    byte "KYOGRE GFX", 0
f57_hud_str:
    byte "FPS:60", 0

align 16
mesh_test_angles:
    f32 -3.14159265, -1.57079633, -0.5, 0.0, 0.5, 1.57079633, 2.5, 6.0
f_torus_R:      f32 1.5
f_torus_r:      f32 0.5
f_sphere_r:     f32 1.25
f_crys_r:       f32 1.0
f_crys_hh:      f32 1.5
f_cube_he:      f32 0.75

align 16
f_zero:         f32 0.0
f_half:         f32 0.5
f_one:          f32 1.0
f_one_half:     f32 1.5
f_nan_bits:     dword 0x7fc00000

kmat_text_src:
    byte "# Gold PBR\r\n"
    byte "base_color = 0.95 0.72 0.25 1.0 # comment\r\n"
    byte "emissive = 0.01 0.02 0.0\n"
    byte "metallic = 0.92\n"
    byte "roughness = 0.22\n"
    byte "ao = 0.85\n"
    byte "alpha_mode = mask\n"
    byte "alpha_cutoff = 0.35\n"
    byte "ior = 1.6\n"
    byte "double_sided = true\n"
    byte "base_color_tex = 3\n"
    byte "normal_tex = none\n"
kmat_text_end:

align 16
shade_nrm:      f32 0.0, 0.0, 1.0
shade_view:     f32 0.2, 0.3, 0.9327379
shade_light:    f32 -0.4, 0.6, 0.6928203
shade_vcol:     f32 0.8, 0.9, 1.0, 1.0

gltf_cam_pos:   f32 0.0, 1.0, 5.0
gltf_light_dir: f32 0.0, 0.0, 1.0

align 16
glb_fixture:
    incbin "fixture.glb"
glb_fixture_end:

// ---- Emit all 10 Layer 1 library regions ----
emit prs.text
emit prs.text_fp
emit json.text
emit json.text_fp
emit m3d.text
emit ppm.text
emit f57.text
emit mesh.text
emit mat.text
emit gltf.text

// ---- Dual-Arch Entry Point ----
align 16
_start:
if_arch aarch64
    // ========================================================================
    // 1. std/gfx/ppm.asm (write_header + 7-arg pack_rgba8 RGBA & BGRA)
    // ========================================================================
    adr x0, out_ppm_hdr
    mov w1, 1280
    mov w2, 720
    bl ppm.write_header
    adr x19, out_ppm_meta
    str x0, [x19, 0]

    // RGBA (is_bgra=0, lit_thresh=150)
    adr x0, out_ppm_rgba
    adr x1, ppm_src_pixels
    mov w2, 4
    mov w3, 2
    mov w4, 20
    mov w5, 0
    mov w6, 150
    bl ppm.pack_rgba8
    str x0, [x19, 8]

    // BGRA (is_bgra=1, lit_thresh=150)
    adr x0, out_ppm_bgra
    adr x1, ppm_src_pixels
    mov w2, 4
    mov w3, 2
    mov w4, 20
    mov w5, 1
    mov w6, 150
    bl ppm.pack_rgba8
    str x0, [x19, 16]

    // ========================================================================
    // 2. std/gfx/font5x7.asm (all 7 routines)
    // ========================================================================
    adr x20, out_f57_fb
    adr x21, out_f57_ret

    // 2a. font5x7_draw_titlebar(fb, 160, 160, f57_title)
    mov x0, x20
    mov w1, 160
    mov w2, 160
    adr x3, f57_title
    bl f57.font5x7_draw_titlebar

    // 2b. font5x7_draw_close_btn on lower half (fb + 32*160*4)
    add x0, x20, 20480
    mov w1, 160
    mov w2, 160
    bl f57.font5x7_draw_close_btn

    // 2c. font5x7_fill_rect(fb, 160, 4 | (36<<16), 120 | (24<<16), 0xff223344, 160)
    mov x0, x20
    mov w1, 160
    movi w2, (4 | (36 << 16))
    movi w3, (120 | (24 << 16))
    movi w4, 0xff223344
    mov w5, 160
    bl f57.font5x7_fill_rect

    // 2d. font5x7_draw_char(fb, 160, 8, 40, 'K', 0xff00ff88 | (1<<32))
    mov x0, x20
    mov w1, 160
    mov w2, 8
    mov w3, 40
    mov w4, 'K'
    movi x5, 0x00000001ff00ff88
    bl f57.font5x7_draw_char
    str x0, [x21, 0]

    // 2e. font5x7_draw_str(fb, 160, 18, 40, f57_hud_str, 0xffffcc00 | (1<<32))
    mov x0, x20
    mov w1, 160
    mov w2, 18
    mov w3, 40
    adr x4, f57_hud_str
    movi x5, 0x00000001ffffcc00
    bl f57.font5x7_draw_str
    str x0, [x21, 8]

    // 2f. font5x7_draw_u64(fb, 160, 8, 50, 123456, 0xff88ccff | (1<<32))
    mov x0, x20
    mov w1, 160
    mov w2, 8
    mov w3, 50
    movi x4, 123456
    movi x5, 0x00000001ff88ccff
    bl f57.font5x7_draw_u64
    str x0, [x21, 16]

    // 2g. font5x7_draw_fixed1(fb, 160, 60, 50, 597, 0xffff88aa | (2<<32))
    mov x0, x20
    mov w1, 160
    mov w2, 60
    mov w3, 50
    mov x4, 597
    movi x5, 0x00000002ffff88aa
    bl f57.font5x7_draw_fixed1
    str x0, [x21, 24]

    // ========================================================================
    // 3. std/gfx/mesh.asm (all 6 routines)
    // ========================================================================
    // 3a. mesh_sin_f32 x 8 angles
    adr x20, mesh_test_angles
    adr x21, out_mesh_sin
    mov x22, 0
.msin_lp_a64:
    ldr s0, [x20, x22, lsl 2]
    bl mesh.mesh_sin_f32
    str s0, [x21, x22, lsl 2]
    add x22, x22, 1
    cmp x22, 8
    b.lo .msin_lp_a64

    adr x19, out_mesh_counts

    // 3b. mesh_gen_torus (PNC, u16)
    adr x0, out_torus_pnc_v
    adr x1, out_torus_pnc_i
    mov x2, 6
    mov x3, 4
    adr x4, f_torus_R
    ldr s0, [x4]
    adr x4, f_torus_r
    ldr s1, [x4]
    bl mesh.mesh_gen_torus
    str x0, [x19, 0]
    str x1, [x19, 8]

    // 3c. mesh_gen_torus_pnuv
    adr x0, out_torus_pnuv_v
    adr x1, out_torus_pnuv_i
    mov w2, 10
    mov w3, 6
    mov w4, 4
    adr x5, f_torus_R
    ldr s0, [x5]
    adr x5, f_torus_r
    ldr s1, [x5]
    bl mesh.mesh_gen_torus_pnuv
    str x0, [x19, 16]
    str x1, [x19, 24]

    // 3d. mesh_gen_sphere_pnuv
    adr x0, out_sphere_pnuv_v
    adr x1, out_sphere_pnuv_i
    mov w2, 20
    mov w3, 6
    mov w4, 4
    adr x5, f_sphere_r
    ldr s0, [x5]
    bl mesh.mesh_gen_sphere_pnuv
    str x0, [x19, 32]
    str x1, [x19, 40]

    // 3e. mesh_gen_crystal_pnuv
    adr x0, out_crystal_pnuv_v
    adr x1, out_crystal_pnuv_i
    mov w2, 30
    mov w3, 6
    adr x4, f_crys_r
    ldr s0, [x4]
    adr x4, f_crys_hh
    ldr s1, [x4]
    bl mesh.mesh_gen_crystal_pnuv
    str x0, [x19, 48]
    str x1, [x19, 56]

    // 3f. mesh_gen_cube_pnuv
    adr x0, out_cube_pnuv_v
    adr x1, out_cube_pnuv_i
    mov w2, 40
    adr x3, f_cube_he
    ldr s0, [x3]
    bl mesh.mesh_gen_cube_pnuv
    str x0, [x19, 64]
    str x1, [x19, 72]

    // ========================================================================
    // 4. std/gfx/material.asm (all 8 routines)
    // ========================================================================
    adr x19, out_mat_flags

    // 4a. mat_init_default & mat_init_gltf_default
    adr x0, out_mat_def
    bl mat.mat_init_default
    adr x0, out_mat_gltf
    bl mat.mat_init_gltf_default

    // 4b. mat_is_finite_range (in-range, out-of-range, NaN)
    adr x0, f_half
    ldr s0, [x0]
    adr x0, f_zero
    ldr s1, [x0]
    adr x0, f_one
    ldr s2, [x0]
    bl mat.mat_is_finite_range
    str x0, [x19, 0]

    adr x0, f_one_half
    ldr s0, [x0]
    adr x0, f_zero
    ldr s1, [x0]
    adr x0, f_one
    ldr s2, [x0]
    bl mat.mat_is_finite_range
    str x0, [x19, 8]

    adr x0, f_nan_bits
    ldr s0, [x0]
    adr x0, f_zero
    ldr s1, [x0]
    adr x0, f_one
    ldr s2, [x0]
    bl mat.mat_is_finite_range
    str x0, [x19, 16]

    // 4c. mat_validate (def=1, gltf=1, bad_nan=0)
    adr x0, out_mat_def
    bl mat.mat_validate
    str x0, [x19, 24]

    adr x0, out_mat_gltf
    bl mat.mat_validate
    str x0, [x19, 32]

    adr x0, scratch_bad_mat
    bl mat.mat_init_default
    adr x0, scratch_bad_mat
    adr x1, f_nan_bits
    ldr w2, [x1]
    str w2, [x0, mat.MaterialPbr.roughness]
    bl mat.mat_validate
    str x0, [x19, 40]

    // 4d. mat_parse_text
    adr x0, kmat_text_src
    mov x1, kmat_text_end - kmat_text_src
    adr x2, out_mat_txt
    bl mat.mat_parse_text
    str x0, [x19, 48]

    // 4e. mat_pack_kmat (2 contiguous materials: out_mat_def + out_mat_gltf)
    adr x0, out_kmat_bin
    mov x1, 256
    adr x2, out_mat_def
    mov x3, 2
    bl mat.mat_pack_kmat
    str x0, [x19, 56]
    mov x20, x0

    // 4f. mat_parse_kmat
    adr x0, out_kmat_bin
    mov x1, x20
    adr x2, out_mat_unpacked
    mov x3, 2
    bl mat.mat_parse_kmat
    str x0, [x19, 64]

    // 4g. mat_shade_lit (with vcol & without vcol)
    adr x0, out_mat_txt
    adr x1, shade_nrm
    adr x2, shade_view
    adr x3, shade_light
    adr x4, shade_vcol
    adr x5, out_mat_shade1
    bl mat.mat_shade_lit

    adr x0, out_mat_def
    adr x1, shade_nrm
    adr x2, shade_view
    adr x3, shade_light
    mov x4, 0
    adr x5, out_mat_shade2
    bl mat.mat_shade_lit

    // ========================================================================
    // 5. std/gfx/gltf.asm (5 key entry points)
    // ========================================================================
    adr x19, out_gltf_flags

    // 5a. gltf_parse_glb
    adr x0, glb_fixture
    mov x1, glb_fixture_end - glb_fixture
    adr x2, gltf_asset
    bl gltf.gltf_parse_glb
    str x0, [x19, 0]

    // 5b. gltf_validate_asset
    adr x0, gltf_asset
    bl gltf.gltf_validate_asset
    str x0, [x19, 8]

    // 5c. gltf_node_world_matrix(asset, 0, out_gltf_world)
    adr x0, gltf_asset
    mov x1, 0
    adr x2, out_gltf_world
    bl gltf.gltf_node_world_matrix
    str x0, [x19, 16]

    // 5d. 7-arg gltf_extract_primitive
    adr x0, gltf_asset
    mov x1, 0
    adr x2, out_gltf_verts
    mov x3, 8
    adr x4, out_gltf_idx
    mov x5, 8
    adr x6, out_gltf_counts
    bl gltf.gltf_extract_primitive
    str x0, [x19, 24]

    // 5e. 7-arg gltf_bake_adreno_verts
    adr x0, out_gltf_verts
    mov x1, 3
    adr x2, gltf_asset
    add x2, x2, gltf.GltfAsset.materials
    adr x3, out_gltf_world
    adr x4, gltf_cam_pos
    adr x5, gltf_light_dir
    adr x6, out_adreno_verts
    bl gltf.gltf_bake_adreno_verts
    str x0, [x19, 32]

    // Dump [out_start .. dump_end) to stdout (fd=1)
    adr x19, out_start
    adr x20, dump_end
    sub x20, x20, x19
.wr_lp_a64:
    cbz x20, .exit_a64
    mov x0, 1
    mov x1, x19
    mov x2, x20
    mov x8, 64
    svc 0
    cmp x0, 0
    b.le .fail_a64
    add x19, x19, x0
    sub x20, x20, x0
    b .wr_lp_a64
.exit_a64:
    mov x0, 0
    mov x8, 93
    svc 0
.fail_a64:
    mov x0, 1
    mov x8, 93
    svc 0

elseif_arch x86
    and rsp, -16

    // ========================================================================
    // 1. std/gfx/ppm.asm (write_header + 7-arg pack_rgba8 RGBA & BGRA)
    // ========================================================================
    lea r12, [rel out_ppm_meta]

    lea rdi, [rel out_ppm_hdr]
    mov esi, 1280
    mov edx, 720
    call ppm.write_header
    mov [r12 + 0], rax

    // RGBA (is_bgra=0, lit_thresh=150 on stack)
    sub rsp, 16
    mov qword [rsp], 150
    lea rdi, [rel out_ppm_rgba]
    lea rsi, [rel ppm_src_pixels]
    mov edx, 4
    mov ecx, 2
    mov r8d, 20
    xor r9d, r9d
    call ppm.pack_rgba8
    add rsp, 16
    mov [r12 + 8], rax

    // BGRA (is_bgra=1, lit_thresh=150 on stack)
    sub rsp, 16
    mov qword [rsp], 150
    lea rdi, [rel out_ppm_bgra]
    lea rsi, [rel ppm_src_pixels]
    mov edx, 4
    mov ecx, 2
    mov r8d, 20
    mov r9d, 1
    call ppm.pack_rgba8
    add rsp, 16
    mov [r12 + 16], rax

    // ========================================================================
    // 2. std/gfx/font5x7.asm (all 7 routines)
    // ========================================================================
    lea r12, [rel out_f57_fb]
    lea r13, [rel out_f57_ret]

    // 2a. font5x7_draw_titlebar
    mov rdi, r12
    mov esi, 160
    mov edx, 160
    lea rcx, [rel f57_title]
    call f57.font5x7_draw_titlebar

    // 2b. font5x7_draw_close_btn on lower half (fb + 32*160*4)
    lea rdi, [r12 + 20480]
    mov esi, 160
    mov edx, 160
    call f57.font5x7_draw_close_btn

    // 2c. font5x7_fill_rect
    mov rdi, r12
    mov esi, 160
    mov edx, (4 | (36 << 16))
    mov ecx, (120 | (24 << 16))
    mov r8d, 0xff223344
    mov r9d, 160
    call f57.font5x7_fill_rect

    // 2d. font5x7_draw_char
    mov rdi, r12
    mov esi, 160
    mov edx, 8
    mov ecx, 40
    mov r8d, 'K'
    mov r9, 0x00000001ff00ff88
    call f57.font5x7_draw_char
    mov [r13 + 0], rax

    // 2e. font5x7_draw_str
    mov rdi, r12
    mov esi, 160
    mov edx, 18
    mov ecx, 40
    lea r8, [rel f57_hud_str]
    mov r9, 0x00000001ffffcc00
    call f57.font5x7_draw_str
    mov [r13 + 8], rax

    // 2f. font5x7_draw_u64
    mov rdi, r12
    mov esi, 160
    mov edx, 8
    mov ecx, 50
    mov r8d, 123456
    mov r9, 0x00000001ff88ccff
    call f57.font5x7_draw_u64
    mov [r13 + 16], rax

    // 2g. font5x7_draw_fixed1
    mov rdi, r12
    mov esi, 160
    mov edx, 60
    mov ecx, 50
    mov r8d, 597
    mov r9, 0x00000002ffff88aa
    call f57.font5x7_draw_fixed1
    mov [r13 + 24], rax

    // ========================================================================
    // 3. std/gfx/mesh.asm (all 6 routines)
    // ========================================================================
    // 3a. mesh_sin_f32 x 8 angles
    lea r12, [rel mesh_test_angles]
    lea r13, [rel out_mesh_sin]
    xor ebx, ebx
.msin_lp_x64:
    movss xmm0, [r12 + rbx * 4]
    call mesh.mesh_sin_f32
    movss [r13 + rbx * 4], xmm0
    inc rbx
    cmp rbx, 8
    jb .msin_lp_x64

    lea r12, [rel out_mesh_counts]

    // 3b. mesh_gen_torus (PNC, u16)
    lea rdi, [rel out_torus_pnc_v]
    lea rsi, [rel out_torus_pnc_i]
    mov edx, 6
    mov ecx, 4
    movss xmm0, [rel f_torus_R]
    movss xmm1, [rel f_torus_r]
    call mesh.mesh_gen_torus
    mov [r12 + 0], rax
    mov [r12 + 8], rdx

    // 3c. mesh_gen_torus_pnuv
    lea rdi, [rel out_torus_pnuv_v]
    lea rsi, [rel out_torus_pnuv_i]
    mov edx, 10
    mov ecx, 6
    mov r8d, 4
    movss xmm0, [rel f_torus_R]
    movss xmm1, [rel f_torus_r]
    call mesh.mesh_gen_torus_pnuv
    mov [r12 + 16], rax
    mov [r12 + 24], rdx

    // 3d. mesh_gen_sphere_pnuv
    lea rdi, [rel out_sphere_pnuv_v]
    lea rsi, [rel out_sphere_pnuv_i]
    mov edx, 20
    mov ecx, 6
    mov r8d, 4
    movss xmm0, [rel f_sphere_r]
    call mesh.mesh_gen_sphere_pnuv
    mov [r12 + 32], rax
    mov [r12 + 40], rdx

    // 3e. mesh_gen_crystal_pnuv
    lea rdi, [rel out_crystal_pnuv_v]
    lea rsi, [rel out_crystal_pnuv_i]
    mov edx, 30
    mov ecx, 6
    movss xmm0, [rel f_crys_r]
    movss xmm1, [rel f_crys_hh]
    call mesh.mesh_gen_crystal_pnuv
    mov [r12 + 48], rax
    mov [r12 + 56], rdx

    // 3f. mesh_gen_cube_pnuv
    lea rdi, [rel out_cube_pnuv_v]
    lea rsi, [rel out_cube_pnuv_i]
    mov edx, 40
    movss xmm0, [rel f_cube_he]
    call mesh.mesh_gen_cube_pnuv
    mov [r12 + 64], rax
    mov [r12 + 72], rdx

    // ========================================================================
    // 4. std/gfx/material.asm (all 8 routines)
    // ========================================================================
    lea r12, [rel out_mat_flags]

    // 4a. mat_init_default & mat_init_gltf_default
    lea rdi, [rel out_mat_def]
    call mat.mat_init_default
    lea rdi, [rel out_mat_gltf]
    call mat.mat_init_gltf_default

    // 4b. mat_is_finite_range (in-range, out-of-range, NaN)
    movss xmm0, [rel f_half]
    movss xmm1, [rel f_zero]
    movss xmm2, [rel f_one]
    call mat.mat_is_finite_range
    mov [r12 + 0], rax

    movss xmm0, [rel f_one_half]
    movss xmm1, [rel f_zero]
    movss xmm2, [rel f_one]
    call mat.mat_is_finite_range
    mov [r12 + 8], rax

    movss xmm0, [rel f_nan_bits]
    movss xmm1, [rel f_zero]
    movss xmm2, [rel f_one]
    call mat.mat_is_finite_range
    mov [r12 + 16], rax

    // 4c. mat_validate (def=1, gltf=1, bad_nan=0)
    lea rdi, [rel out_mat_def]
    call mat.mat_validate
    mov [r12 + 24], rax

    lea rdi, [rel out_mat_gltf]
    call mat.mat_validate
    mov [r12 + 32], rax

    lea rdi, [rel scratch_bad_mat]
    call mat.mat_init_default
    lea rdi, [rel scratch_bad_mat]
    mov eax, [rel f_nan_bits]
    mov [rdi + mat.MaterialPbr.roughness], eax
    call mat.mat_validate
    mov [r12 + 40], rax

    // 4d. mat_parse_text
    lea rdi, [rel kmat_text_src]
    mov esi, kmat_text_end - kmat_text_src
    lea rdx, [rel out_mat_txt]
    call mat.mat_parse_text
    mov [r12 + 48], rax

    // 4e. mat_pack_kmat
    lea rdi, [rel out_kmat_bin]
    mov esi, 256
    lea rdx, [rel out_mat_def]
    mov ecx, 2
    call mat.mat_pack_kmat
    mov [r12 + 56], rax
    mov r13, rax

    // 4f. mat_parse_kmat
    lea rdi, [rel out_kmat_bin]
    mov rsi, r13
    lea rdx, [rel out_mat_unpacked]
    mov ecx, 2
    call mat.mat_parse_kmat
    mov [r12 + 64], rax

    // 4g. mat_shade_lit (with vcol & without vcol)
    lea rdi, [rel out_mat_txt]
    lea rsi, [rel shade_nrm]
    lea rdx, [rel shade_view]
    lea rcx, [rel shade_light]
    lea r8,  [rel shade_vcol]
    lea r9,  [rel out_mat_shade1]
    call mat.mat_shade_lit

    lea rdi, [rel out_mat_def]
    lea rsi, [rel shade_nrm]
    lea rdx, [rel shade_view]
    lea rcx, [rel shade_light]
    xor r8d, r8d
    lea r9,  [rel out_mat_shade2]
    call mat.mat_shade_lit

    // ========================================================================
    // 5. std/gfx/gltf.asm (5 key entry points)
    // ========================================================================
    lea r12, [rel out_gltf_flags]

    // 5a. gltf_parse_glb
    lea rdi, [rel glb_fixture]
    mov esi, glb_fixture_end - glb_fixture
    lea rdx, [rel gltf_asset]
    call gltf.gltf_parse_glb
    mov [r12 + 0], rax

    // 5b. gltf_validate_asset
    lea rdi, [rel gltf_asset]
    call gltf.gltf_validate_asset
    mov [r12 + 8], rax

    // 5c. gltf_node_world_matrix(asset, 0, out_gltf_world)
    lea rdi, [rel gltf_asset]
    xor esi, esi
    lea rdx, [rel out_gltf_world]
    call gltf.gltf_node_world_matrix
    mov [r12 + 16], rax

    // 5d. 7-arg gltf_extract_primitive
    sub rsp, 16
    lea rax, [rel out_gltf_counts]
    mov qword [rsp], rax
    lea rdi, [rel gltf_asset]
    xor esi, esi
    lea rdx, [rel out_gltf_verts]
    mov ecx, 8
    lea r8,  [rel out_gltf_idx]
    mov r9d, 8
    call gltf.gltf_extract_primitive
    add rsp, 16
    mov [r12 + 24], rax

    // 5e. 7-arg gltf_bake_adreno_verts
    sub rsp, 16
    lea rax, [rel out_adreno_verts]
    mov qword [rsp], rax
    lea rdi, [rel out_gltf_verts]
    mov esi, 3
    lea rdx, [rel gltf_asset]
    add rdx, gltf.GltfAsset.materials
    lea rcx, [rel out_gltf_world]
    lea r8,  [rel gltf_cam_pos]
    lea r9,  [rel gltf_light_dir]
    call gltf.gltf_bake_adreno_verts
    add rsp, 16
    mov [r12 + 32], rax

    // Dump [out_start .. dump_end) to stdout (fd=1)
    lea r12, [rel out_start]
    lea r13, [rel dump_end]
    sub r13, r12
.wr_lp_x64:
    test r13, r13
    jz .exit_x64
    mov eax, 1
    mov edi, 1
    mov rsi, r12
    mov rdx, r13
    syscall
    test rax, rax
    jle .fail_x64
    add r12, rax
    sub r13, rax
    jmp .wr_lp_x64
.exit_x64:
    mov eax, 60
    xor edi, edi
    syscall
.fail_x64:
    mov eax, 60
    mov edi, 1
    syscall
end

align 0x1000
text_end:

// ---- RW BSS (page-aligned for strict W^X) ----
region bss, address=text_end
    out_start:
    // 1. PPM outputs
    out_ppm_meta:       reserve u64[3]          // 24B: hdr_len, rgba_lit, bgra_lit
    out_ppm_hdr:        reserve u8[32]          // 32B
    out_ppm_rgba:       reserve u8[24]          // 24B (4x2x3)
    out_ppm_bgra:       reserve u8[24]          // 24B (4x2x3)

    // 2. Font5x7 outputs
    out_f57_ret:        reserve u64[4]          // 32B: char, str, u64, fixed1 next_x
    out_f57_fb:         reserve u32[10240]      // 40960B (160x64x4)

    // 3. Mesh outputs
    out_mesh_sin:       reserve f32[8]          // 32B
    out_mesh_counts:    reserve u64[10]         // 80B: 5 x (nv, ni)
    out_torus_pnc_v:    reserve u8[1264]        // 35 * 36B = 1260B (+4B align pad)
    out_torus_pnc_i:    reserve u16[144]        // 288B
    out_torus_pnuv_v:   reserve u8[1120]        // 35 * 32B
    out_torus_pnuv_i:   reserve u32[144]        // 576B
    out_sphere_pnuv_v:  reserve u8[1120]        // 35 * 32B
    out_sphere_pnuv_i:  reserve u32[144]        // 576B
    out_crystal_pnuv_v: reserve u8[1152]        // 36 * 32B
    out_crystal_pnuv_i: reserve u32[36]         // 144B
    out_cube_pnuv_v:    reserve u8[768]         // 24 * 32B
    out_cube_pnuv_i:    reserve u32[36]         // 144B

    // 4. Material outputs
    out_mat_flags:      reserve u64[9]          // 72B
    out_mat_def:        reserve u8[64]          // 64B (contiguous with out_mat_gltf!)
    out_mat_gltf:       reserve u8[64]          // 64B
    out_mat_txt:        reserve u8[64]          // 64B
    out_kmat_bin:       reserve u8[256]         // 256B (144B used)
    out_mat_unpacked:   reserve u8[128]         // 128B (2 x 64B)
    out_mat_shade1:     reserve f32[4]          // 16B
    out_mat_shade2:     reserve f32[4]          // 16B

    // 5. glTF outputs
    out_gltf_flags:     reserve u64[5]          // 40B
    out_gltf_counts:    reserve u32[2]          // 8B: (nv, ni)
    out_gltf_world:     reserve f32[16]         // 64B
    out_gltf_verts:     reserve u8[384]         // 8 * 48B (3 * 48B = 144B used)
    out_gltf_idx:       reserve u32[8]          // 32B (3 * 4B = 12B used)
    out_adreno_verts:   reserve u8[256]         // 8 * 32B (3 * 32B = 96B used)
    dump_end:

    // Non-dumped scratch
    scratch_bad_mat:    reserve u8[64]
    gltf_asset:         reserve u8[8368]
    mem_end:
end
EOF

# ----------------------------------------------------------------------------
# Stage 2: Dual-arch contract verification (0 violated, 0 unproven, 0 findings)
# ----------------------------------------------------------------------------
echo "==> Stage 2: Dual-arch contract verification (sysv_x64 + aapcs64)"
"$KYOGRE" check --target sysv_x64,aapcs64 --contracts "$TMP/parity_gfx.asm" > "$TMP/contracts.txt"
python3 - "$TMP/contracts.txt" << 'PY'
import re, sys

txt = open(sys.argv[1]).read()
matches = re.findall(r"(\d+) proven, (\d+) violated, (\d+) unproven, (\d+) findings", txt)
assert len(matches) == 2, f"Expected 2 target summaries (sysv_x64 + aapcs64), got {len(matches)}:\n{txt}"
for i, (p, v, u, f) in enumerate(matches):
    p, v, u, f = int(p), int(v), int(u), int(f)
    assert p > 0 and v == 0 and u == 0 and f == 0, f"Target {i} contract failure: {p} proven, {v} violated, {u} unproven, {f} findings\n{txt}"
print(f"    OK: dual-arch contracts 100% PROVEN (target0={matches[0][0]}, target1={matches[1][0]}, 0 violated, 0 unproven, 0 findings)")
PY

# ----------------------------------------------------------------------------
# Stage 3: Dual-arch W^X ELF64 runtime parity (aapcs64 native vs sysv_x64 QEMU)
# ----------------------------------------------------------------------------
echo "==> Stage 3: Building & running freestanding W^X ELF64 parity binaries"
"$KYOGRE" build --target aapcs64 "$TMP/parity_gfx.asm" -o "$TMP/parity_a64"
"$KYOGRE" build --target sysv_x64 "$TMP/parity_gfx.asm" -o "$TMP/parity_x64"
chmod +x "$TMP/parity_a64" "$TMP/parity_x64"

run_a64 "$TMP/parity_a64" > "$TMP/out_a64.bin"
"$QEMU_X64" "$TMP/parity_x64" > "$TMP/out_x64.bin"

python3 - "$TMP/out_a64.bin" "$TMP/out_x64.bin" << 'PY'
import math, struct, sys

a64 = open(sys.argv[1], "rb").read()
x64 = open(sys.argv[2], "rb").read()
assert len(a64) == len(x64), f"dump size mismatch: {len(a64)} vs {len(x64)}"

off = 0
def take(n):
    global off
    pair = (a64[off:off+n], x64[off:off+n])
    off += n
    return pair

def check_floats(name, ba, bx, tol):
    assert len(ba) == len(bx) and len(ba) % 4 == 0
    n = len(ba) // 4
    fa = struct.unpack(f"<{n}f", ba)
    fx = struct.unpack(f"<{n}f", bx)
    worst = 0.0
    for i, (va, vx) in enumerate(zip(fa, fx)):
        assert math.isfinite(va) and math.isfinite(vx), f"{name}[{i}] non-finite: a64={va} x64={vx}"
        err = abs(va - vx)
        if err > worst:
            worst = err
        assert err <= tol, f"{name}[{i}] mismatch: a64={va} vs x64={vx} (err={err} > {tol})"
    return fa, fx, worst

# ---- 1. PPM (byte-identical) ----
ma, mx = take(24)
assert ma == mx, "ppm meta mismatch!"
hdr_len, rgba_lit, bgra_lit = struct.unpack("<3Q", ma)
assert hdr_len == 16, f"expected hdr_len=16, got {hdr_len}"
assert rgba_lit == 4 and bgra_lit == 4, f"expected lit=4, got rgba={rgba_lit} bgra={bgra_lit}"

ha, hx = take(32)
assert ha == hx and ha[:hdr_len] == b"P6\n1280 720\n255\n", f"ppm header bad: {ha[:hdr_len]!r}"

ra, rx = take(24)
ba, bx = take(24)
assert ra == rx, "ppm pack_rgba8 RGBA mismatch!"
assert ba == bx, "ppm pack_rgba8 BGRA mismatch!"
assert list(ra[0:3]) == [10, 20, 30] and list(ba[0:3]) == [30, 20, 10]
assert list(ra[9:12]) == [200, 100, 50] and list(ba[9:12]) == [50, 100, 200]
print("    OK: std/gfx/ppm.asm byte-identical (write_header + 7-arg pack_rgba8 RGBA/BGRA)")

# ---- 2. Font5x7 (byte-identical) ----
fra, frx = take(32)
assert fra == frx, "font5x7 return values mismatch!"
nx_char, nx_str, nx_u64, nx_fix = struct.unpack("<4Q", fra)
assert nx_char == 14, f"draw_char next_x={nx_char}"
assert nx_str == 18 + 6 * 6, f"draw_str next_x={nx_str}"
assert nx_u64 == 8 + 6 * 6, f"draw_u64 next_x={nx_u64}"
assert nx_fix == 60 + 4 * 12, f"draw_fixed1 next_x={nx_fix}"

fba, fbx = take(40960)
assert fba == fbx, "font5x7 framebuffer mismatch between aapcs64 and sysv_x64!"
assert any(b != 0 for b in fba), "font5x7 framebuffer unexpectedly all zeros!"
print("    OK: std/gfx/font5x7.asm byte-identical (all 7 routines, 40960B framebuffer + 4 return values)")

# ---- 3. Mesh (exact counts, byte-identical indices, floats within 5e-4) ----
sa, sx = take(32)
msin_a, msin_x, w_sin = check_floats("mesh_sin_f32", sa, sx, 5e-4)

ca, cx = take(80)
assert ca == cx, "mesh vertex/index counts mismatch!"
counts = struct.unpack("<10Q", ca)
assert counts == (35, 144, 35, 144, 35, 144, 36, 36, 24, 36), f"unexpected mesh counts: {counts}"

mesh_specs = [
    ("mesh_gen_torus",        1264, 1260, 288),
    ("mesh_gen_torus_pnuv",   1120, 1120, 576),
    ("mesh_gen_sphere_pnuv",  1120, 1120, 576),
    ("mesh_gen_crystal_pnuv", 1152, 1152, 144),
    ("mesh_gen_cube_pnuv",     768,  768, 144),
]
w_mesh = w_sin
for name, valloc, vused, ibytes in mesh_specs:
    va, vx = take(valloc)
    ia, ix = take(ibytes)
    assert ia == ix, f"{name} index buffer mismatch!"
    _, _, w = check_floats(name, va[:vused], vx[:vused], 5e-4)
    if w > w_mesh:
        w_mesh = w
print(f"    OK: std/gfx/mesh.asm parity (all 6 routines, exact counts, byte-identical indices, max float delta={w_mesh:.2e} <= 5e-4)")

# ---- 4. Material (pack/parse/validate byte-identical, shade_lit within 1e-5) ----
mfa, mfx = take(72)
assert mfa == mfx, "material flags/return values mismatch!"
mf = struct.unpack("<9Q", mfa)
assert mf == (1, 0, 0, 1, 1, 0, 1, 144, 2), f"unexpected material flags: {mf}"

mdef_a, mdef_x = take(64); assert mdef_a == mdef_x, "mat_init_default mismatch!"
mglt_a, mglt_x = take(64); assert mglt_a == mglt_x, "mat_init_gltf_default mismatch!"
mtxt_a, mtxt_x = take(64); assert mtxt_a == mtxt_x, "mat_parse_text mismatch!"
kbin_a, kbin_x = take(256); assert kbin_a[:144] == kbin_x[:144], "mat_pack_kmat mismatch!"
munp_a, munp_x = take(128)
assert munp_a == munp_x, "mat_parse_kmat mismatch!"
assert munp_a == mdef_a + mglt_a, "mat_parse_kmat round-trip mismatch!"

sh1_a, sh1_x = take(16)
sh2_a, sh2_x = take(16)
s1a, _, w_sh1 = check_floats("mat_shade_lit(vcol)", sh1_a, sh1_x, 1e-5)
s2a, _, w_sh2 = check_floats("mat_shade_lit(null)", sh2_a, sh2_x, 1e-5)
assert s1a[0] > 0.0 and s1a[3] == 1.0 and s2a[0] > 0.0 and s2a[3] == 1.0
print(f"    OK: std/gfx/material.asm parity (all 8 routines, pack/parse/validate byte-identical, shade_lit max delta={max(w_sh1, w_sh2):.2e} <= 1e-5)")

# ---- 5. glTF (exact counts & float parity within 1e-5) ----
gfa, gfx = take(40)
assert gfa == gfx, "gltf return flags mismatch!"
gf = struct.unpack("<5Q", gfa)
assert gf == (1, 1, 1, 1, 1), f"unexpected gltf flags: {gf}"

gca, gcx = take(8)
assert gca == gcx and struct.unpack("<2I", gca) == (3, 3), f"gltf extract counts bad: {struct.unpack('<2I', gca)}"

gwa, gwx = take(64)
wma, _, w_gw = check_floats("gltf_node_world_matrix", gwa, gwx, 1e-5)
assert abs(wma[12] - 2.0) < 1e-5 and abs(wma[13] - (-1.5)) < 1e-5 and abs(wma[14] - 3.0) < 1e-5

gva, gvx = take(384)
_, _, w_gv = check_floats("gltf_extract_primitive(verts)", gva[:144], gvx[:144], 1e-5)

gia, gix = take(32)
assert gia[:12] == gix[:12] and struct.unpack("<3I", gia[:12]) == (0, 1, 2), "gltf indices mismatch!"

ava, avx = take(256)
ad_a, _, w_av = check_floats("gltf_bake_adreno_verts", ava[:96], avx[:96], 1e-5)
assert ad_a[3] == 1.0 and ad_a[4] > 0.0 and ad_a[7] == 1.0

w_gltf = max(w_gw, w_gv, w_av)
print(f"    OK: std/gfx/gltf.asm parity (parse_glb + validate + world_matrix + 7-arg extract + 7-arg bake, max float delta={w_gltf:.2e} <= 1e-5)")

assert off == len(a64), f"unconsumed dump bytes: {off} != {len(a64)}"
print("PASS: All 5 dual-arch std/gfx/ modules verified (aapcs64 native vs sysv_x64 QEMU)!")
PY
