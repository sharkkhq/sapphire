#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SAPPHIRE="${SAPPHIRE:-./sapphire}"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "=== Wave 3 Lane 5: Dual-Arch (aapcs64 + sysv_x64) std/image/{proc,qoi,tga} & std/math/math3d ==="

# ----------------------------------------------------------------------------
# 1. Import-only 0-byte guarantee on BOTH aapcs64 and sysv_x64
# ----------------------------------------------------------------------------
echo "==> 1. Zero-byte import check (aapcs64 + sysv_x64)"
cat > "$TMP/zero_import.asm" << 'EOF'
import "std/image/proc.hydro" as iproc
import "std/image/qoi.hydro" as qoi
import "std/image/tga.hydro" as tga
import "std/math/math3d.hydro" as m3d
EOF

"$SAPPHIRE" build --target aapcs64 "$TMP/zero_import.asm" -o "$TMP/z_a64.bin"
"$SAPPHIRE" build --target sysv_x64 "$TMP/zero_import.asm" -o "$TMP/z_x64.bin"
test "$(wc -c < "$TMP/z_a64.bin")" -eq 0
test "$(wc -c < "$TMP/z_x64.bin")" -eq 0
echo "    OK: 0 bytes emitted on import for both aapcs64 and sysv_x64"

# ----------------------------------------------------------------------------
# 2. Shared dual-arch W^X ELF64 test binary + --contracts check on BOTH targets
# ----------------------------------------------------------------------------
echo "==> 2. Building shared dual-arch W^X ELF64 test binary & checking contracts"
cat > "$TMP/dual_gfx.asm" << 'EOF'
import "std/abi/elf64.asm" as elf
import "std/mem.hydro" as mem
import "std/image/types.asm" as it
import "std/image/proc.hydro" as iproc
import "std/image/qoi.hydro" as qoi
import "std/image/tga.hydro" as tga
import "std/math/math3d.hydro" as m3d


// Base virtual address for static W^X ELF64 executable
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=text_end - ehdr, rw_vaddr=text_end, rw_filesz=0, rw_memsz=mem_end - text_end)

// ---- Read-only test fixtures ----
align 16
// TGA 1: Type 2 (uncompressed), 24-bit BGR, bottom-up (desc=0x00), 4x3 = 12 pixels (36 bytes)
tga_u24_bu:
    byte 0, 0, 2, 0,0,0,0,0, 0,0, 0,0
    word 4, 3
    byte 24, 0x00
    // Row 0 (bottom, y=2): 4 BGR pixels
    byte 0x10,0x20,0x30, 0x40,0x50,0x60, 0x70,0x80,0x90, 0xa0,0xb0,0xc0
    // Row 1 (mid, y=1)
    byte 0x01,0x02,0x03, 0x04,0x05,0x06, 0x07,0x08,0x09, 0x0a,0x0b,0x0c
    // Row 2 (top, y=0)
    byte 0xff,0x80,0x00, 0x00,0xff,0x80, 0x80,0x00,0xff, 0xde,0xad,0xbe
tga_u24_bu_end:

// TGA 2: Type 2 (uncompressed), 32-bit BGRA, top-down (desc=0x20), 4x3 = 12 pixels (48 bytes)
tga_u32_td:
    byte 0, 0, 2, 0,0,0,0,0, 0,0, 0,0
    word 4, 3
    byte 32, 0x20
    byte 0x10,0x20,0x30,0x40, 0x50,0x60,0x70,0x80, 0x90,0xa0,0xb0,0xc0, 0xd0,0xe0,0xf0,0xff
    byte 0x11,0x22,0x33,0x44, 0x55,0x66,0x77,0x88, 0x99,0xaa,0xbb,0xcc, 0xdd,0xee,0xff,0x00
    byte 0x01,0x02,0x03,0xfe, 0x04,0x05,0x06,0xfd, 0x07,0x08,0x09,0xfc, 0x0a,0x0b,0x0c,0xfb
tga_u32_td_end:

// TGA 3: Type 10 (RLE), 24-bit BGR, bottom-up (desc=0x00), 4x3 = 12 pixels
// Packet 1: RLE run of 5 (0x84) of BGR(0x11,0x22,0x33)
// Packet 2: Raw run of 3 (0x02) of 3 BGR pixels
// Packet 3: RLE run of 4 (0x83) of BGR(0xaa,0xbb,0xcc)
tga_r24_bu:
    byte 0, 0, 10, 0,0,0,0,0, 0,0, 0,0
    word 4, 3
    byte 24, 0x00
    byte 0x84, 0x11,0x22,0x33
    byte 0x02, 0x44,0x55,0x66, 0x77,0x88,0x99, 0x01,0x02,0x03
    byte 0x83, 0xaa,0xbb,0xcc
tga_r24_bu_end:

// TGA 4: Type 10 (RLE), 32-bit BGRA, top-down (desc=0x20), 4x3 = 12 pixels
// Packet 1: Raw run of 2 (0x01) of 2 BGRA pixels
// Packet 2: RLE run of 6 (0x85) of BGRA(0x90,0x80,0x70,0x60)
// Packet 3: RLE run of 4 (0x83) of BGRA(0x12,0x34,0x56,0x78)
tga_r32_td:
    byte 0, 0, 10, 0,0,0,0,0, 0,0, 0,0
    word 4, 3
    byte 32, 0x20
    byte 0x01, 0x10,0x20,0x30,0xf0, 0x40,0x50,0x60,0xe0
    byte 0x85, 0x90,0x80,0x70,0x60
    byte 0x83, 0x12,0x34,0x56,0x78
tga_r32_td_end:

// Invalid QOI buffer (bad magic)
bad_qoi:
    byte 'x','o','i','f', 0,0,0,1, 0,0,0,1, 4,0, 0,0,0,0,0,0,0,1
bad_qoi_end:

// Math3D test inputs
align 16
test_angles:
    f32 -3.7, -1.2, 0.0, 0.73, 1.5707963, 2.5, 6.1, 13.7
test_f_tx:     f32 1.5
test_f_ty:     f32 -2.25
test_f_tz:     f32 3.75
test_f_rx:     f32 0.65
test_f_ry:     f32 -1.15
test_f_fovy:   f32 1.0471976
test_f_aspect: f32 1.7777778
test_f_near:   f32 0.1
test_f_far:    f32 100.0
test_f_spin_y: f32 0.85
test_f_spin_x: f32 -0.42
test_eye:      f32 2.0, 3.0, 5.0
test_target:   f32 0.0, 0.5, -1.0
test_up:       f32 0.0, 1.0, 0.0
test_trs_t:    f32 1.0, -2.0, 3.0
test_trs_q:    f32 0.2, -0.5, 0.3, 0.9
test_trs_s:    f32 2.0, 0.5, -1.5
test_pt3:      f32 1.2, -0.7, 2.4
test_vec3:     f32 0.6, 0.8, 0.0

// Part 2 Math3D test fixtures
test_v3_a:     f32 1.5, -2.0, 3.0
test_v3_b:     f32 -4.0, 0.5, 2.5
test_v3_nrm:   f32 3.0, -4.0, 12.0
test_v3_huge:  f32 1.0e38, 1.0e38, 0.0
test_v3_tiny:  dword 0x00000047, 0x00000000, 0x00000000 // ~1e-43f subnormal
test_v3_zero:  f32 0.0, 0.0, 0.0
test_q_i:      f32 1.0, 0.0, 0.0, 0.0
test_q_j:      f32 0.0, 1.0, 0.0, 0.0
test_q_a:      f32 0.1, -0.3, 0.5, 0.8
test_q_b:      f32 -0.4, 0.2, -0.1, 0.9
test_q_neg_a:  f32 -0.1, 0.3, -0.5, -0.8
test_q_near_a: f32 0.0, 0.0, 0.0, 1.0
test_q_near_b: f32 0.01, 0.0, 0.0, 0.99995
test_q_zero:   f32 0.0, 0.0, 0.0, 0.0
test_ax_x:     f32 2.0, 0.0, 0.0
test_ax_y:     f32 0.0, 3.0, 0.0
test_f_pi2:    f32 1.57079632679
test_f_t0:     f32 0.0
test_f_t25:    f32 0.25
test_f_t50:    f32 0.5
test_f_t100:   f32 1.0
// Non-affine 4x4 with negative determinant (column-major)
test_m4_inv_src:
    f32 -2.0,  1.0, -0.5, -0.3
    f32  0.7,  1.5, -2.0,  0.2
    f32 -1.2,  0.4,  3.0, -0.5
    f32  1.0, -2.5,  0.8,  1.7
// Singular 4x4 (col2 = col0 + col1)
test_m4_sing:
    f32  1.0,  2.0,  3.0,  4.0
    f32  5.0,  6.0,  7.0,  8.0
    f32  6.0,  8.0, 10.0, 12.0
    f32  9.0, 10.0, 11.0, 12.0
test_m4_sentinel:
    f32 42.0, -7.0, 13.5, 99.0
    f32 1.25, 2.5, 3.75, 4.0
    f32 -9.0, 8.0, -7.0, 6.0
    f32 0.5, -0.5, 0.25, -0.25

// Emit library text regions
emit mem.text
emit iproc.text
emit qoi.text
emit tga.text
emit m3d.text

// Portable adapters mapping (src, w, h, dst, cap) & (src, slen, dst, cap, info16) onto std/image/{qoi,tga}
align 16
help_encode_qoi:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ed: it.EncodeDesc, out_sz: u64), align 16
			sv0 = a0
			sv1 = a1
			sv2 = a2
			sv3 = a3
			sv4 = a4
			addr_stack @a0, frame.ed
			a1 = it.EncodeDesc.SIZE
			invoke mem.zero
			t0 = 0
			mem64[stack + frame.out_sz] = t0
			addr_stack @a0, frame.ed
			mem64[a0 + it.EncodeDesc.src] = sv0
			mem64[a0 + it.EncodeDesc.dst] = sv3
			mem64[a0 + it.EncodeDesc.dst_capacity] = sv4
			addr_stack @t0, frame.out_sz
			mem64[a0 + it.EncodeDesc.out_bytes] = t0
			mem32[a0 + it.EncodeDesc.width] = sv1:32
			mem32[a0 + it.EncodeDesc.height] = sv2:32
			t0 = it.FMT_RGBA8
			mem32[a0 + it.EncodeDesc.src_format] = t0:32
			invoke qoi.encode
			if r0 == 0 then
				r0 = mem64[stack + frame.out_sz]
			else
				r0 = 0
			end
		end
		ret
	end

align 16
help_decode_qoi:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dd: it.DecodeDesc, ii: it.ImageInfo), align 16
			sv0 = a0
			sv1 = a1
			sv2 = a2
			sv3 = a3
			sv4 = a4
			addr_stack @a0, frame.dd
			a1 = it.DecodeDesc.SIZE
			invoke mem.zero
			addr_stack @a0, frame.dd
			mem64[a0 + it.DecodeDesc.src] = sv0
			mem64[a0 + it.DecodeDesc.src_len] = sv1
			mem64[a0 + it.DecodeDesc.dst] = sv2
			mem64[a0 + it.DecodeDesc.dst_capacity] = sv3
			addr_stack @t0, frame.ii
			mem64[a0 + it.DecodeDesc.info_out] = t0
			t0 = it.FMT_RGBA8
			mem32[a0 + it.DecodeDesc.desired_format] = t0:32
			invoke qoi.decode
			if r0 == 0 then
				t0:32 = mem32[stack + frame.ii + it.ImageInfo.width]
				mem32[sv4 + 0] = t0:32
				t0:32 = mem32[stack + frame.ii + it.ImageInfo.height]
				mem32[sv4 + 4] = t0:32
				t0 = mem8[stack + frame.ii + it.ImageInfo.channels]
				mem32[sv4 + 8] = t0:32
				t0 = mem16[stack + frame.ii + it.ImageInfo.color_space]
				mem32[sv4 + 12] = t0:32
				r0 = 1
			else
				r0 = 0
			end
		end
		ret
	end

align 16
help_decode_tga:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dd: it.DecodeDesc, ii: it.ImageInfo), align 16
			sv0 = a0
			sv1 = a1
			sv2 = a2
			sv3 = a3
			sv4 = a4
			addr_stack @a0, frame.dd
			a1 = it.DecodeDesc.SIZE
			invoke mem.zero
			addr_stack @a0, frame.dd
			mem64[a0 + it.DecodeDesc.src] = sv0
			mem64[a0 + it.DecodeDesc.src_len] = sv1
			mem64[a0 + it.DecodeDesc.dst] = sv2
			mem64[a0 + it.DecodeDesc.dst_capacity] = sv3
			addr_stack @t0, frame.ii
			mem64[a0 + it.DecodeDesc.info_out] = t0
			t0 = it.FMT_RGBA8
			mem32[a0 + it.DecodeDesc.desired_format] = t0:32
			invoke tga.decode
			if r0 == 0 then
				t0:32 = mem32[stack + frame.ii + it.ImageInfo.width]
				mem32[sv4 + 0] = t0:32
				t0:32 = mem32[stack + frame.ii + it.ImageInfo.height]
				mem32[sv4 + 4] = t0:32
				t0 = mem8[stack + frame.ii + it.ImageInfo.channels]
				mem32[sv4 + 8] = t0:32
				t0 = mem16[stack + frame.ii + it.ImageInfo.color_space]
				mem32[sv4 + 12] = t0:32
				r0 = 1
			else
				r0 = 0
			end
		end
		ret
	end

// ---- Entry Point ----
align 16
_start:
if_arch aarch64
    // Helper: write(1, buf, len) is svc #0 with x8=64
    // 1. generate_checker(buf_chk, 32, 32, 2, 0xff112233, 0x80ddeeff)
    adr x0, buf_chk
    mov x1, 32
    mov x2, 32
    mov x3, 2
    movi w4, 0xff112233
    movi w5, 0x80ddeeff
    bl iproc.generate_checker
    adr x19, out_hdr
    str x0, [x19, 0]                    // [0] chk_ok

    // 2. generate_pbr_tile(buf_pbr, 32, 32)
    adr x0, buf_pbr
    mov x1, 32
    mov x2, 32
    bl iproc.generate_pbr_tile
    str x0, [x19, 8]                    // [8] pbr_ok

    // 3. encode_qoi(buf_pbr, 32, 32, buf_qoi1, 8192)
    adr x0, buf_pbr
    mov x1, 32
    mov x2, 32
    adr x3, buf_qoi1
    mov x4, 8192
    bl help_encode_qoi
    str x0, [x19, 16]                   // [16] qoi1_len
    mov x20, x0

    // 4. decode_qoi(buf_qoi1, qoi1_len, buf_dec1, 4096, info1)
    adr x0, buf_qoi1
    mov x1, x20
    adr x2, buf_dec1
    mov x3, 4096
    adr x4, info1
    bl help_decode_qoi
    str x0, [x19, 24]                   // [24] dec1_ok

    // 5. encode_qoi(buf_chk, 32, 32, buf_qoi2, 8192)
    adr x0, buf_chk
    mov x1, 32
    mov x2, 32
    adr x3, buf_qoi2
    mov x4, 8192
    bl help_encode_qoi
    str x0, [x19, 32]                   // [32] qoi2_len
    mov x20, x0

    // 6. decode_qoi(buf_qoi2, qoi2_len, buf_dec2, 4096, info2)
    adr x0, buf_qoi2
    mov x1, x20
    adr x2, buf_dec2
    mov x3, 4096
    adr x4, info2
    bl help_decode_qoi
    str x0, [x19, 40]                   // [40] dec2_ok

    // 7. decode_qoi(bad_qoi, ...) -> must return 0
    adr x0, bad_qoi
    mov x1, bad_qoi_end - bad_qoi
    adr x2, buf_tga1
    mov x3, 64
    adr x4, info_t1
    bl help_decode_qoi
    str x0, [x19, 48]                   // [48] bad_qoi_ok (expect 0)

    // 8-11. TGA decoders (4 variants)
    adr x0, tga_u24_bu
    mov x1, tga_u24_bu_end - tga_u24_bu
    adr x2, buf_tga1
    mov x3, 48
    adr x4, info_t1
    bl help_decode_tga
    str x0, [x19, 56]

    adr x0, tga_u32_td
    mov x1, tga_u32_td_end - tga_u32_td
    adr x2, buf_tga2
    mov x3, 48
    adr x4, info_t2
    bl help_decode_tga
    str x0, [x19, 64]

    adr x0, tga_r24_bu
    mov x1, tga_r24_bu_end - tga_r24_bu
    adr x2, buf_tga3
    mov x3, 48
    adr x4, info_t3
    bl help_decode_tga
    str x0, [x19, 72]

    adr x0, tga_r32_td
    mov x1, tga_r32_td_end - tga_r32_td
    adr x2, buf_tga4
    mov x3, 48
    adr x4, info_t4
    bl help_decode_tga
    str x0, [x19, 80]

    // 12. Math3D: sincos_f32 x 8 angles
    adr x20, test_angles
    adr x21, out_sincos
    mov x22, 0
.sc_lp_a64:
    ldr s0, [x20, x22, lsl 2]
    bl m3d.sincos_f32
    str s0, [x21, 0]
    str s1, [x21, 4]
    add x21, x21, 8
    add x22, x22, 1
    cmp x22, 8
    b.lo .sc_lp_a64

    // mat4_identity
    adr x0, out_ident
    bl m3d.mat4_identity

    // mat4_translate
    adr x0, out_trans
    adr x1, test_f_tx
    ldr s0, [x1]
    adr x1, test_f_ty
    ldr s1, [x1]
    adr x1, test_f_tz
    ldr s2, [x1]
    bl m3d.mat4_translate

    // mat4_rot_x
    adr x0, out_rotx
    adr x1, test_f_rx
    ldr s0, [x1]
    bl m3d.mat4_rot_x

    // mat4_rot_y
    adr x0, out_roty
    adr x1, test_f_ry
    ldr s0, [x1]
    bl m3d.mat4_rot_y

    // mat4_mul(out_mul, out_roty, out_rotx)
    adr x0, out_mul
    adr x1, out_roty
    adr x2, out_rotx
    bl m3d.mat4_mul

    // mat4_mul aliasing: out_mul_alias = out_mul * out_trans (in-place dst == a)
    adr x0, out_mul_alias
    adr x1, out_mul
    adr x2, out_ident
    bl m3d.mat4_mul
    adr x0, out_mul_alias
    mov x1, x0
    adr x2, out_trans
    bl m3d.mat4_mul

    // mat4_perspective_rh_zo
    adr x0, out_persp
    adr x1, test_f_fovy
    ldr s0, [x1]
    adr x1, test_f_aspect
    ldr s1, [x1]
    adr x1, test_f_near
    ldr s2, [x1]
    adr x1, test_f_far
    ldr s3, [x1]
    bl m3d.mat4_perspective_rh_zo

    // mat4_perspective_vk_rh_zo
    adr x0, out_persp_vk
    adr x1, test_f_fovy
    ldr s0, [x1]
    adr x1, test_f_aspect
    ldr s1, [x1]
    adr x1, test_f_near
    ldr s2, [x1]
    adr x1, test_f_far
    ldr s3, [x1]
    bl m3d.mat4_perspective_vk_rh_zo

    // mat4_look_at_rh
    adr x0, out_lookat
    adr x1, test_eye
    adr x2, test_target
    adr x3, test_up
    bl m3d.mat4_look_at_rh

    // mat4_spin_mvp(out_spin_mvp, out_spin_model, out_persp, spin_y, spin_x)
    adr x0, out_spin_mvp
    adr x1, out_spin_model
    adr x2, out_persp
    adr x3, test_f_spin_y
    ldr s0, [x3]
    adr x3, test_f_spin_x
    ldr s1, [x3]
    bl m3d.mat4_spin_mvp

    // mat4_from_trs
    adr x0, out_trs
    adr x1, test_trs_t
    adr x2, test_trs_q
    adr x3, test_trs_s
    bl m3d.mat4_from_trs

    // mat3_normal_from_mat4
    adr x0, out_norm3
    adr x1, out_trs
    bl m3d.mat3_normal_from_mat4

    // mat4_transform_point3
    adr x0, out_pt3
    adr x1, out_trs
    adr x2, test_pt3
    bl m3d.mat4_transform_point3

    // mat3_transform_vec3
    adr x0, out_vec3
    adr x1, out_norm3
    adr x2, test_vec3
    bl m3d.mat3_transform_vec3

    // ---- Part 2 Math3D tests (AArch64) ----
    // 1. vec3_dot
    adr x0, test_v3_a
    adr x1, test_v3_b
    bl m3d.vec3_dot
    adr x2, out_v3_dot
    str s0, [x2]

    // 2. vec3_cross & aliasing (dst == a)
    adr x0, out_v3_cross
    adr x1, test_v3_a
    adr x2, test_v3_b
    bl m3d.vec3_cross
    // copy test_v3_a -> out_v3_cross_alias, then cross(dst, dst, b)
    adr x0, out_v3_cross_alias
    adr x1, test_v3_a
    ldr s0, [x1, 0]
    ldr s1, [x1, 4]
    ldr s2, [x1, 8]
    str s0, [x0, 0]
    str s1, [x0, 4]
    str s2, [x0, 8]
    mov x1, x0
    adr x2, test_v3_b
    bl m3d.vec3_cross

    // 3. vec3_normalize (normal, alias, huge 1e38, tiny subnormal, zero)
    adr x0, out_v3_nrm
    adr x1, test_v3_nrm
    bl m3d.vec3_normalize
    adr x0, out_v3_nrm_alias
    adr x1, test_v3_nrm
    ldr s0, [x1, 0]
    ldr s1, [x1, 4]
    ldr s2, [x1, 8]
    str s0, [x0, 0]
    str s1, [x0, 4]
    str s2, [x0, 8]
    mov x1, x0
    bl m3d.vec3_normalize
    adr x0, out_v3_nrm_huge
    adr x1, test_v3_huge
    bl m3d.vec3_normalize
    adr x0, out_v3_nrm_tiny
    adr x1, test_v3_tiny
    bl m3d.vec3_normalize
    adr x0, out_v3_nrm_zero
    adr x1, test_v3_zero
    bl m3d.vec3_normalize

    // 4. quat_mul: i*j=k, j*i=-k, aliasing dst==a
    adr x0, out_q_ij
    adr x1, test_q_i
    adr x2, test_q_j
    bl m3d.quat_mul
    adr x0, out_q_ji
    adr x1, test_q_j
    adr x2, test_q_i
    bl m3d.quat_mul
    adr x0, out_q_mul_alias
    adr x1, test_q_a
    ldr q0, [x1]
    str q0, [x0]
    mov x1, x0
    adr x2, test_q_b
    bl m3d.quat_mul

    // 5. quat_from_axis_angle: X +90, Y +90, zero axis
    adr x0, out_q_ax_x
    adr x1, test_ax_x
    adr x2, test_f_pi2
    ldr s0, [x2]
    bl m3d.quat_from_axis_angle
    adr x0, out_q_ax_y
    adr x1, test_ax_y
    adr x2, test_f_pi2
    ldr s0, [x2]
    bl m3d.quat_from_axis_angle
    adr x0, out_q_ax_zero
    adr x1, test_v3_zero
    adr x2, test_f_pi2
    ldr s0, [x2]
    bl m3d.quat_from_axis_angle

    // 6. quat_to_mat4: X +90, Y +90, zero quat, plus reference rot_x/rot_y +90
    adr x0, out_q2m_x
    adr x1, out_q_ax_x
    bl m3d.quat_to_mat4
    adr x0, out_q2m_y
    adr x1, out_q_ax_y
    bl m3d.quat_to_mat4
    adr x0, out_q2m_zero
    adr x1, test_q_zero
    bl m3d.quat_to_mat4
    adr x0, out_ref_rotx90
    adr x1, test_f_pi2
    ldr s0, [x1]
    bl m3d.mat4_rot_x
    adr x0, out_ref_roty90
    adr x1, test_f_pi2
    ldr s0, [x1]
    bl m3d.mat4_rot_y

    // 7. quat_slerp: t=0, 0.25, 0.5 (aliased dst==a), 1.0, antipodal, near-parallel
    adr x0, out_slerp_0
    adr x1, test_q_a
    adr x2, test_q_b
    adr x3, test_f_t0
    ldr s0, [x3]
    bl m3d.quat_slerp
    adr x0, out_slerp_25
    adr x1, test_q_a
    adr x2, test_q_b
    adr x3, test_f_t25
    ldr s0, [x3]
    bl m3d.quat_slerp
    adr x0, out_slerp_50
    adr x1, test_q_a
    ldr q0, [x1]
    str q0, [x0]
    mov x1, x0
    adr x2, test_q_b
    adr x3, test_f_t50
    ldr s0, [x3]
    bl m3d.quat_slerp
    adr x0, out_slerp_100
    adr x1, test_q_a
    adr x2, test_q_b
    adr x3, test_f_t100
    ldr s0, [x3]
    bl m3d.quat_slerp
    adr x0, out_slerp_anti
    adr x1, test_q_a
    adr x2, test_q_neg_a
    adr x3, test_f_t50
    ldr s0, [x3]
    bl m3d.quat_slerp
    adr x0, out_slerp_near
    adr x1, test_q_near_a
    adr x2, test_q_near_b
    adr x3, test_f_t50
    ldr s0, [x3]
    bl m3d.quat_slerp

    // 8. mat4_inverse: non-affine neg-det, aliased dst==src, singular (sentinel untouched)
    adr x0, out_m4_inv
    adr x1, test_m4_inv_src
    bl m3d.mat4_inverse
    adr x2, out_m4_inv_flags
    str x0, [x2, 0]

    // Aliasing dst == src
    adr x0, out_m4_inv_alias
    adr x1, test_m4_inv_src
    ldr q0, [x1, 0]
    ldr q1, [x1, 16]
    ldr q2, [x1, 32]
    ldr q3, [x1, 48]
    str q0, [x0, 0]
    str q1, [x0, 16]
    str q2, [x0, 32]
    str q3, [x0, 48]
    mov x1, x0
    bl m3d.mat4_inverse
    adr x2, out_m4_inv_flags
    str x0, [x2, 8]

    // Singular: pre-fill sentinel into out_m4_sing_dst, verify untouched
    adr x0, out_m4_sing_dst
    adr x1, test_m4_sentinel
    ldr q0, [x1, 0]
    ldr q1, [x1, 16]
    ldr q2, [x1, 32]
    ldr q3, [x1, 48]
    str q0, [x0, 0]
    str q1, [x0, 16]
    str q2, [x0, 32]
    str q3, [x0, 48]
    adr x1, test_m4_sing
    bl m3d.mat4_inverse
    adr x2, out_m4_inv_flags
    str x0, [x2, 16]

    // Dump entire [out_hdr .. dump_end) to stdout (fd=1) in a write_all loop
    adr x19, out_hdr
    adr x20, dump_end
    sub x20, x20, x19
.wr_lp_a64:
    cbz x20, .exit_a64
    mov x0, 1
    mov x1, x19
    mov x2, x20
    mov x8, 64                          // __NR_write
    svc 0
    cmp x0, 0
    b.le .fail_a64
    add x19, x19, x0
    sub x20, x20, x0
    b .wr_lp_a64
.exit_a64:
    mov x0, 0
    mov x8, 93                          // __NR_exit
    svc 0
.fail_a64:
    mov x0, 1
    mov x8, 93
    svc 0

elseif_arch x86
    and rsp, -16
    lea r12, [rel out_hdr]

    // 1. generate_checker(buf_chk, 32, 32, 2, 0xff112233, 0x80ddeeff)
    lea rdi, [rel buf_chk]
    mov esi, 32
    mov edx, 32
    mov ecx, 2
    mov r8d, 0xff112233
    mov r9d, 0x80ddeeff
    call iproc.generate_checker
    mov [r12 + 0], rax

    // 2. generate_pbr_tile(buf_pbr, 32, 32)
    lea rdi, [rel buf_pbr]
    mov esi, 32
    mov edx, 32
    call iproc.generate_pbr_tile
    mov [r12 + 8], rax

    // 3. encode_qoi(buf_pbr, 32, 32, buf_qoi1, 8192)
    lea rdi, [rel buf_pbr]
    mov esi, 32
    mov edx, 32
    lea rcx, [rel buf_qoi1]
    mov r8d, 8192
    call help_encode_qoi
    mov [r12 + 16], rax
    mov r13, rax

    // 4. decode_qoi(buf_qoi1, qoi1_len, buf_dec1, 4096, info1)
    lea rdi, [rel buf_qoi1]
    mov rsi, r13
    lea rdx, [rel buf_dec1]
    mov ecx, 4096
    lea r8, [rel info1]
    call help_decode_qoi
    mov [r12 + 24], rax

    // 5. encode_qoi(buf_chk, 32, 32, buf_qoi2, 8192)
    lea rdi, [rel buf_chk]
    mov esi, 32
    mov edx, 32
    lea rcx, [rel buf_qoi2]
    mov r8d, 8192
    call help_encode_qoi
    mov [r12 + 32], rax
    mov r13, rax

    // 6. decode_qoi(buf_qoi2, qoi2_len, buf_dec2, 4096, info2)
    lea rdi, [rel buf_qoi2]
    mov rsi, r13
    lea rdx, [rel buf_dec2]
    mov ecx, 4096
    lea r8, [rel info2]
    call help_decode_qoi
    mov [r12 + 40], rax

    // 7. decode_qoi(bad_qoi, ...) -> must return 0
    lea rdi, [rel bad_qoi]
    mov esi, bad_qoi_end - bad_qoi
    lea rdx, [rel buf_tga1]
    mov ecx, 64
    lea r8, [rel info_t1]
    call help_decode_qoi
    mov [r12 + 48], rax

    // 8-11. TGA decoders (4 variants)
    lea rdi, [rel tga_u24_bu]
    mov esi, tga_u24_bu_end - tga_u24_bu
    lea rdx, [rel buf_tga1]
    mov ecx, 48
    lea r8, [rel info_t1]
    call help_decode_tga
    mov [r12 + 56], rax

    lea rdi, [rel tga_u32_td]
    mov esi, tga_u32_td_end - tga_u32_td
    lea rdx, [rel buf_tga2]
    mov ecx, 48
    lea r8, [rel info_t2]
    call help_decode_tga
    mov [r12 + 64], rax

    lea rdi, [rel tga_r24_bu]
    mov esi, tga_r24_bu_end - tga_r24_bu
    lea rdx, [rel buf_tga3]
    mov ecx, 48
    lea r8, [rel info_t3]
    call help_decode_tga
    mov [r12 + 72], rax

    lea rdi, [rel tga_r32_td]
    mov esi, tga_r32_td_end - tga_r32_td
    lea rdx, [rel buf_tga4]
    mov ecx, 48
    lea r8, [rel info_t4]
    call help_decode_tga
    mov [r12 + 80], rax

    // 12. Math3D: sincos_f32 x 8 angles
    lea r13, [rel test_angles]
    lea r14, [rel out_sincos]
    xor ebx, ebx
.sc_lp_x64:
    movss xmm0, [r13 + rbx * 4]
    call m3d.sincos_f32
    movss [r14 + 0], xmm0
    movss [r14 + 4], xmm1
    add r14, 8
    inc rbx
    cmp rbx, 8
    jb .sc_lp_x64

    // mat4_identity
    lea rdi, [rel out_ident]
    call m3d.mat4_identity

    // mat4_translate
    lea rdi, [rel out_trans]
    movss xmm0, [rel test_f_tx]
    movss xmm1, [rel test_f_ty]
    movss xmm2, [rel test_f_tz]
    call m3d.mat4_translate

    // mat4_rot_x
    lea rdi, [rel out_rotx]
    movss xmm0, [rel test_f_rx]
    call m3d.mat4_rot_x

    // mat4_rot_y
    lea rdi, [rel out_roty]
    movss xmm0, [rel test_f_ry]
    call m3d.mat4_rot_y

    // mat4_mul
    lea rdi, [rel out_mul]
    lea rsi, [rel out_roty]
    lea rdx, [rel out_rotx]
    call m3d.mat4_mul

    // mat4_mul aliasing
    lea rdi, [rel out_mul_alias]
    lea rsi, [rel out_mul]
    lea rdx, [rel out_ident]
    call m3d.mat4_mul
    lea rdi, [rel out_mul_alias]
    mov rsi, rdi
    lea rdx, [rel out_trans]
    call m3d.mat4_mul

    // mat4_perspective_rh_zo
    lea rdi, [rel out_persp]
    movss xmm0, [rel test_f_fovy]
    movss xmm1, [rel test_f_aspect]
    movss xmm2, [rel test_f_near]
    movss xmm3, [rel test_f_far]
    call m3d.mat4_perspective_rh_zo

    // mat4_perspective_vk_rh_zo
    lea rdi, [rel out_persp_vk]
    movss xmm0, [rel test_f_fovy]
    movss xmm1, [rel test_f_aspect]
    movss xmm2, [rel test_f_near]
    movss xmm3, [rel test_f_far]
    call m3d.mat4_perspective_vk_rh_zo

    // mat4_look_at_rh
    lea rdi, [rel out_lookat]
    lea rsi, [rel test_eye]
    lea rdx, [rel test_target]
    lea rcx, [rel test_up]
    call m3d.mat4_look_at_rh

    // mat4_spin_mvp
    lea rdi, [rel out_spin_mvp]
    lea rsi, [rel out_spin_model]
    lea rdx, [rel out_persp]
    movss xmm0, [rel test_f_spin_y]
    movss xmm1, [rel test_f_spin_x]
    call m3d.mat4_spin_mvp

    // mat4_from_trs
    lea rdi, [rel out_trs]
    lea rsi, [rel test_trs_t]
    lea rdx, [rel test_trs_q]
    lea rcx, [rel test_trs_s]
    call m3d.mat4_from_trs

    // mat3_normal_from_mat4
    lea rdi, [rel out_norm3]
    lea rsi, [rel out_trs]
    call m3d.mat3_normal_from_mat4

    // mat4_transform_point3
    lea rdi, [rel out_pt3]
    lea rsi, [rel out_trs]
    lea rdx, [rel test_pt3]
    call m3d.mat4_transform_point3

    // mat3_transform_vec3
    lea rdi, [rel out_vec3]
    lea rsi, [rel out_norm3]
    lea rdx, [rel test_vec3]
    call m3d.mat3_transform_vec3

    // ---- Part 2 Math3D tests (SysV x86-64) ----
    // 1. vec3_dot
    lea rdi, [rel test_v3_a]
    lea rsi, [rel test_v3_b]
    call m3d.vec3_dot
    movss [rel out_v3_dot], xmm0

    // 2. vec3_cross & aliasing (dst == a)
    lea rdi, [rel out_v3_cross]
    lea rsi, [rel test_v3_a]
    lea rdx, [rel test_v3_b]
    call m3d.vec3_cross
    lea rdi, [rel out_v3_cross_alias]
    lea rsi, [rel test_v3_a]
    movss xmm0, [rsi + 0]
    movss xmm1, [rsi + 4]
    movss xmm2, [rsi + 8]
    movss [rdi + 0], xmm0
    movss [rdi + 4], xmm1
    movss [rdi + 8], xmm2
    mov rsi, rdi
    lea rdx, [rel test_v3_b]
    call m3d.vec3_cross

    // 3. vec3_normalize (normal, alias, huge 1e38, tiny subnormal, zero)
    lea rdi, [rel out_v3_nrm]
    lea rsi, [rel test_v3_nrm]
    call m3d.vec3_normalize
    lea rdi, [rel out_v3_nrm_alias]
    lea rsi, [rel test_v3_nrm]
    movss xmm0, [rsi + 0]
    movss xmm1, [rsi + 4]
    movss xmm2, [rsi + 8]
    movss [rdi + 0], xmm0
    movss [rdi + 4], xmm1
    movss [rdi + 8], xmm2
    mov rsi, rdi
    call m3d.vec3_normalize
    lea rdi, [rel out_v3_nrm_huge]
    lea rsi, [rel test_v3_huge]
    call m3d.vec3_normalize
    lea rdi, [rel out_v3_nrm_tiny]
    lea rsi, [rel test_v3_tiny]
    call m3d.vec3_normalize
    lea rdi, [rel out_v3_nrm_zero]
    lea rsi, [rel test_v3_zero]
    call m3d.vec3_normalize

    // 4. quat_mul: i*j=k, j*i=-k, aliasing dst==a
    lea rdi, [rel out_q_ij]
    lea rsi, [rel test_q_i]
    lea rdx, [rel test_q_j]
    call m3d.quat_mul
    lea rdi, [rel out_q_ji]
    lea rsi, [rel test_q_j]
    lea rdx, [rel test_q_i]
    call m3d.quat_mul
    lea rdi, [rel out_q_mul_alias]
    lea rsi, [rel test_q_a]
    movups xmm0, [rsi]
    movups [rdi], xmm0
    mov rsi, rdi
    lea rdx, [rel test_q_b]
    call m3d.quat_mul

    // 5. quat_from_axis_angle: X +90, Y +90, zero axis
    lea rdi, [rel out_q_ax_x]
    lea rsi, [rel test_ax_x]
    movss xmm0, [rel test_f_pi2]
    call m3d.quat_from_axis_angle
    lea rdi, [rel out_q_ax_y]
    lea rsi, [rel test_ax_y]
    movss xmm0, [rel test_f_pi2]
    call m3d.quat_from_axis_angle
    lea rdi, [rel out_q_ax_zero]
    lea rsi, [rel test_v3_zero]
    movss xmm0, [rel test_f_pi2]
    call m3d.quat_from_axis_angle

    // 6. quat_to_mat4: X +90, Y +90, zero quat, plus reference rot_x/rot_y +90
    lea rdi, [rel out_q2m_x]
    lea rsi, [rel out_q_ax_x]
    call m3d.quat_to_mat4
    lea rdi, [rel out_q2m_y]
    lea rsi, [rel out_q_ax_y]
    call m3d.quat_to_mat4
    lea rdi, [rel out_q2m_zero]
    lea rsi, [rel test_q_zero]
    call m3d.quat_to_mat4
    lea rdi, [rel out_ref_rotx90]
    movss xmm0, [rel test_f_pi2]
    call m3d.mat4_rot_x
    lea rdi, [rel out_ref_roty90]
    movss xmm0, [rel test_f_pi2]
    call m3d.mat4_rot_y

    // 7. quat_slerp: t=0, 0.25, 0.5 (aliased dst==a), 1.0, antipodal, near-parallel
    lea rdi, [rel out_slerp_0]
    lea rsi, [rel test_q_a]
    lea rdx, [rel test_q_b]
    movss xmm0, [rel test_f_t0]
    call m3d.quat_slerp
    lea rdi, [rel out_slerp_25]
    lea rsi, [rel test_q_a]
    lea rdx, [rel test_q_b]
    movss xmm0, [rel test_f_t25]
    call m3d.quat_slerp
    lea rdi, [rel out_slerp_50]
    lea rsi, [rel test_q_a]
    movups xmm0, [rsi]
    movups [rdi], xmm0
    mov rsi, rdi
    lea rdx, [rel test_q_b]
    movss xmm0, [rel test_f_t50]
    call m3d.quat_slerp
    lea rdi, [rel out_slerp_100]
    lea rsi, [rel test_q_a]
    lea rdx, [rel test_q_b]
    movss xmm0, [rel test_f_t100]
    call m3d.quat_slerp
    lea rdi, [rel out_slerp_anti]
    lea rsi, [rel test_q_a]
    lea rdx, [rel test_q_neg_a]
    movss xmm0, [rel test_f_t50]
    call m3d.quat_slerp
    lea rdi, [rel out_slerp_near]
    lea rsi, [rel test_q_near_a]
    lea rdx, [rel test_q_near_b]
    movss xmm0, [rel test_f_t50]
    call m3d.quat_slerp

    // 8. mat4_inverse: non-affine neg-det, aliased dst==src, singular (sentinel untouched)
    lea rdi, [rel out_m4_inv]
    lea rsi, [rel test_m4_inv_src]
    call m3d.mat4_inverse
    lea r14, [rel out_m4_inv_flags]
    mov [r14 + 0], rax

    lea rdi, [rel out_m4_inv_alias]
    lea rsi, [rel test_m4_inv_src]
    movups xmm0, [rsi + 0]
    movups xmm1, [rsi + 16]
    movups xmm2, [rsi + 32]
    movups xmm3, [rsi + 48]
    movups [rdi + 0], xmm0
    movups [rdi + 16], xmm1
    movups [rdi + 32], xmm2
    movups [rdi + 48], xmm3
    mov rsi, rdi
    call m3d.mat4_inverse
    mov [r14 + 8], rax

    lea rdi, [rel out_m4_sing_dst]
    lea rsi, [rel test_m4_sentinel]
    movups xmm0, [rsi + 0]
    movups xmm1, [rsi + 16]
    movups xmm2, [rsi + 32]
    movups xmm3, [rsi + 48]
    movups [rdi + 0], xmm0
    movups [rdi + 16], xmm1
    movups [rdi + 32], xmm2
    movups [rdi + 48], xmm3
    lea rsi, [rel test_m4_sing]
    call m3d.mat4_inverse
    mov [r14 + 16], rax

    // Dump [out_hdr .. dump_end) to stdout (fd=1)
    lea r12, [rel out_hdr]
    lea r13, [rel dump_end]
    sub r13, r12
.wr_lp_x64:
    test r13, r13
    jz .exit_x64
    mov eax, 1                          // __NR_write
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
    mov eax, 60                         // __NR_exit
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
    // Output header: 11 x u64 = 88 bytes
    out_hdr:        reserve u64[11]
    // ImageInfo outputs: 6 x 16 = 96 bytes
    info1:          reserve u8[16]
    info2:          reserve u8[16]
    info_t1:        reserve u8[16]
    info_t2:        reserve u8[16]
    info_t3:        reserve u8[16]
    info_t4:        reserve u8[16]
    // Image buffers:
    buf_chk:        reserve u8[4096]        // 32x32x4
    buf_pbr:        reserve u8[4096]        // 32x32x4
    buf_qoi1:       reserve u8[8192]        // encoded pbr_tile
    buf_dec1:       reserve u8[4096]        // decoded pbr_tile
    buf_qoi2:       reserve u8[8192]        // encoded checker
    buf_dec2:       reserve u8[4096]        // decoded checker
    buf_tga1:       reserve u8[48]          // 4x3x4
    buf_tga2:       reserve u8[48]          // 4x3x4
    buf_tga3:       reserve u8[48]          // 4x3x4
    buf_tga4:       reserve u8[48]          // 4x3x4
    // Math3D outputs:
    out_sincos:     reserve f32[16]         // 8 x (sin, cos)
    out_ident:      reserve f32[16]
    out_trans:      reserve f32[16]
    out_rotx:       reserve f32[16]
    out_roty:       reserve f32[16]
    out_mul:        reserve f32[16]
    out_mul_alias:  reserve f32[16]
    out_persp:      reserve f32[16]
    out_persp_vk:   reserve f32[16]
    out_lookat:     reserve f32[16]
    out_spin_mvp:   reserve f32[16]
    out_spin_model: reserve f32[16]
    out_trs:        reserve f32[16]
    out_norm3:      reserve f32[9]
    out_pt3:        reserve f32[3]
    out_vec3:       reserve f32[3]
    // Part 2 Math3D outputs:
    out_v3_dot:         reserve f32[1]
    out_v3_cross:       reserve f32[3]
    out_v3_cross_alias: reserve f32[3]
    out_v3_nrm:         reserve f32[3]
    out_v3_nrm_alias:   reserve f32[3]
    out_v3_nrm_huge:    reserve f32[3]
    out_v3_nrm_tiny:    reserve f32[3]
    out_v3_nrm_zero:    reserve f32[3]
    out_v3_pad:         reserve f32[1]
    out_q_ij:           reserve f32[4]
    out_q_ji:           reserve f32[4]
    out_q_mul_alias:    reserve f32[4]
    out_q_ax_x:         reserve f32[4]
    out_q_ax_y:         reserve f32[4]
    out_q_ax_zero:      reserve f32[4]
    out_q2m_x:          reserve f32[16]
    out_q2m_y:          reserve f32[16]
    out_q2m_zero:       reserve f32[16]
    out_ref_rotx90:     reserve f32[16]
    out_ref_roty90:     reserve f32[16]
    out_slerp_0:        reserve f32[4]
    out_slerp_25:       reserve f32[4]
    out_slerp_50:       reserve f32[4]
    out_slerp_100:      reserve f32[4]
    out_slerp_anti:     reserve f32[4]
    out_slerp_near:     reserve f32[4]
    out_m4_inv:         reserve f32[16]
    out_m4_inv_alias:   reserve f32[16]
    out_m4_sing_dst:    reserve f32[16]
    out_m4_inv_flags:   reserve u64[3]
    dump_end:
    mem_end:
end
EOF

"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMP/dual_gfx.asm" > "$TMP/contracts.txt"
cat "$TMP/contracts.txt"
[ "$(grep -cE '^# check summary: [1-9][0-9]* proven, 0 violated, 0 unproven, 0 findings$' "$TMP/contracts.txt")" -eq 2 ]
echo "    OK: sysv_x64 & aapcs64 (ALL PROVEN each, 0 findings)"

# ----------------------------------------------------------------------------
# 3. Build & execute freestanding W^X ELF64 binaries on aapcs64 + sysv_x64
# ----------------------------------------------------------------------------
echo "==> 3. Running freestanding W^X ELF64 binaries (aapcs64 native + sysv_x64 via qemu-x86_64)"
"$SAPPHIRE" build --target aapcs64 "$TMP/dual_gfx.asm" -o "$TMP/dual_a64"
"$SAPPHIRE" build --target sysv_x64 "$TMP/dual_gfx.asm" -o "$TMP/dual_x64"
chmod +x "$TMP/dual_a64" "$TMP/dual_x64"

run_a64 "$TMP/dual_a64" > "$TMP/out_a64.bin"
run_x64 "$TMP/dual_x64" > "$TMP/out_x64.bin"

python3 - "$TMP/out_a64.bin" "$TMP/out_x64.bin" << 'PY'
import math, struct, sys

a64 = open(sys.argv[1], "rb").read()
x64 = open(sys.argv[2], "rb").read()
assert len(a64) == len(x64), f"dump size mismatch: {len(a64)} vs {len(x64)}"

off = 0
def take(n):
    global off
    s = (a64[off:off+n], x64[off:off+n])
    off += n
    return s

# 1. Header (11 x u64)
ha, hx = take(88)
assert ha == hx, "out_hdr mismatch between aapcs64 and sysv_x64!"
hdr = struct.unpack("<11Q", ha)
chk_ok, pbr_ok, qoi1_len, dec1_ok, qoi2_len, dec2_ok, bad_qoi_ok, t1_ok, t2_ok, t3_ok, t4_ok = hdr
assert chk_ok == 1 and pbr_ok == 1
assert qoi1_len > 22 and dec1_ok == 1
assert qoi2_len > 22 and dec2_ok == 1
assert bad_qoi_ok == 0, f"bad_qoi should fail, got {bad_qoi_ok}"
assert (t1_ok, t2_ok, t3_ok, t4_ok) == (1, 1, 1, 1)

# 2. ImageInfo structs (6 x 16B)
i1a, i1x = take(16); assert i1a == i1x and struct.unpack("<4I", i1a) == (32, 32, 4, 0)
i2a, i2x = take(16); assert i2a == i2x and struct.unpack("<4I", i2a) == (32, 32, 4, 0)
it1a, it1x = take(16); assert it1a == it1x and struct.unpack("<4I", it1a) == (4, 3, 3, 0)
it2a, it2x = take(16); assert it2a == it2x and struct.unpack("<4I", it2a) == (4, 3, 4, 0)
it3a, it3x = take(16); assert it3a == it3x and struct.unpack("<4I", it3a) == (4, 3, 3, 0)
it4a, it4x = take(16); assert it4a == it4x and struct.unpack("<4I", it4a) == (4, 3, 4, 0)

# 3. Image buffers — exact byte-identical parity between aapcs64 and sysv_x64!
chk_a, chk_x = take(4096); assert chk_a == chk_x, "generate_checker mismatch!"
pbr_a, pbr_x = take(4096); assert pbr_a == pbr_x, "generate_pbr_tile mismatch!"
qoi1_a, qoi1_x = take(8192); assert qoi1_a[:qoi1_len] == qoi1_x[:qoi1_len], "encode_qoi(pbr) wire mismatch!"
dec1_a, dec1_x = take(4096); assert dec1_a == dec1_x and dec1_a == pbr_a, "decode_qoi(pbr) round-trip mismatch!"
qoi2_a, qoi2_x = take(8192); assert qoi2_a[:qoi2_len] == qoi2_x[:qoi2_len], "encode_qoi(chk) wire mismatch!"
dec2_a, dec2_x = take(4096); assert dec2_a == dec2_x and dec2_a == chk_a, "decode_qoi(chk) round-trip mismatch!"

tga1_a, tga1_x = take(48); assert tga1_a == tga1_x, "TGA u24 bottom-up mismatch!"
tga2_a, tga2_x = take(48); assert tga2_a == tga2_x, "TGA u32 top-down mismatch!"
tga3_a, tga3_x = take(48); assert tga3_a == tga3_x, "TGA rle24 bottom-up mismatch!"
tga4_a, tga4_x = take(48); assert tga4_a == tga4_x, "TGA rle32 top-down mismatch!"

# Spot-check TGA pixel values (BGR->RGBA & bottom-up row flip)
# tga1 row 0 (top) came from source row 2: BGR(0xff,0x80,0x00) -> RGBA(0x00,0x80,0xff,0xff)
assert list(tga1_a[0:4]) == [0x00, 0x80, 0xff, 0xff], f"tga1 top-left bad: {list(tga1_a[0:4])}"
# tga1 row 2 (bottom) came from source row 0: BGR(0x10,0x20,0x30) -> RGBA(0x30,0x20,0x10,0xff)
assert list(tga1_a[32:36]) == [0x30, 0x20, 0x10, 0xff], f"tga1 bottom-left bad: {list(tga1_a[32:36])}"
# tga2 top-down pixel 0: BGRA(0x10,0x20,0x30,0x40) -> RGBA(0x30,0x20,0x10,0x40)
assert list(tga2_a[0:4]) == [0x30, 0x20, 0x10, 0x40]
# tga3 bottom-up RLE: last 4 pixels (top row, y=0) are BGR(0xaa,0xbb,0xcc) -> RGBA(0xcc,0xbb,0xaa,0xff)
assert list(tga3_a[0:4]) == [0xcc, 0xbb, 0xaa, 0xff]
# tga4 top-down RLE: pixel 0 is BGRA(0x10,0x20,0x30,0xf0) -> RGBA(0x30,0x20,0x10,0xf0)
assert list(tga4_a[0:4]) == [0x30, 0x20, 0x10, 0xf0]

print(f"    OK: image byte-identical parity (checker 4096B, pbr_tile 4096B, QOI {qoi1_len}B/{qoi2_len}B round-trips, 4x TGA)")

# 4. Math3D outputs — all 14 routines within 1e-5 between aapcs64 and sysv_x64
def check_floats(name, n, tol=1e-5):
    ba, bx = take(n * 4)
    fa = struct.unpack(f"<{n}f", ba)
    fx = struct.unpack(f"<{n}f", bx)
    max_err = 0.0
    for i, (va, vx) in enumerate(zip(fa, fx)):
        err = abs(va - vx)
        if err > max_err:
            max_err = err
        assert err <= tol, f"{name}[{i}] mismatch: a64={va} vs x64={vx} (err={err})"
    return fa, fx, max_err

angles = [-3.7, -1.2, 0.0, 0.73, 1.5707963, 2.5, 6.1, 13.7]
sc_a, sc_x, sc_err = check_floats("sincos_f32", 16)
for i, ang in enumerate(angles):
    assert abs(sc_x[2*i] - math.sin(ang)) < 1e-5, f"sin({ang})={sc_x[2*i]} vs {math.sin(ang)}"
    assert abs(sc_x[2*i+1] - math.cos(ang)) < 1e-5, f"cos({ang})={sc_x[2*i+1]} vs {math.cos(ang)}"

names = [
    ("mat4_identity", 16),
    ("mat4_translate", 16),
    ("mat4_rot_x", 16),
    ("mat4_rot_y", 16),
    ("mat4_mul", 16),
    ("mat4_mul_alias", 16),
    ("mat4_perspective_rh_zo", 16),
    ("mat4_perspective_vk_rh_zo", 16),
    ("mat4_look_at_rh", 16),
    ("mat4_spin_mvp", 16),
    ("mat4_spin_model", 16),
    ("mat4_from_trs", 16),
    ("mat3_normal_from_mat4", 9),
    ("mat4_transform_point3", 3),
    ("mat3_transform_vec3", 3),
]
worst = sc_err
for nm, cnt in names:
    _, _, err = check_floats(nm, cnt)
    if err > worst:
        worst = err

# 5. Part 2 Math3D routines — dual-arch parity AND exact mathematical verification!
def approx_eq(got, exp, tol, label):
    assert len(got) == len(exp), f"{label}: len mismatch"
    for i, (g, e) in enumerate(zip(got, exp)):
        assert abs(g - e) <= tol, f"{label}[{i}]: got {g}, expected {e} (diff={abs(g-e):.2e} > {tol})"

def norm4(q):
    n = math.sqrt(sum(c*c for c in q))
    return tuple(c / n for c in q)

def ref_slerp(qa, qb, t):
    a = norm4(qa)
    b = norm4(qb)
    d = sum(x*y for x, y in zip(a, b))
    if d < 0.0:
        b = tuple(-y for y in b)
        d = -d
    d = min(1.0, max(0.0, d))
    if d > 0.9995:
        r = tuple(x + t*(y - x) for x, y in zip(a, b))
        return norm4(r)
    th = math.acos(d)
    s = math.sin(th)
    w0 = math.sin((1.0 - t) * th) / s
    w1 = math.sin(t * th) / s
    return tuple(w0*x + w1*y for x, y in zip(a, b))

def mmul4(A, B):
    # column-major flat 16 floats
    out = [0.0] * 16
    for c in range(4):
        for r in range(4):
            out[c*4 + r] = sum(A[k*4 + r] * B[c*4 + k] for k in range(4))
    return out

# 1. vec3_dot
v3_dot_a, v3_dot_x, e = check_floats("vec3_dot", 1); worst = max(worst, e)
approx_eq(v3_dot_a, [0.5], 1e-6, "vec3_dot")

# 2. vec3_cross & aliasing
v3_cr_a, _, e = check_floats("vec3_cross", 3); worst = max(worst, e)
v3_cra_a, _, e = check_floats("vec3_cross_alias", 3); worst = max(worst, e)
# (1.5,-2,3) x (-4,0.5,2.5) = (-2*2.5 - 3*0.5, 3*(-4) - 1.5*2.5, 1.5*0.5 - (-2)*(-4)) = (-6.5, -15.75, -7.25)
approx_eq(v3_cr_a, [-6.5, -15.75, -7.25], 1e-5, "vec3_cross")
approx_eq(v3_cra_a, [-6.5, -15.75, -7.25], 1e-5, "vec3_cross_alias")

# 3. vec3_normalize (normal, alias, huge 1e38, tiny subnormal, zero)
v3_n_a, _, e = check_floats("vec3_normalize", 3); worst = max(worst, e)
v3_na_a, _, e = check_floats("vec3_normalize_alias", 3); worst = max(worst, e)
v3_nh_a, _, e = check_floats("vec3_normalize_huge", 3); worst = max(worst, e)
v3_nt_a, _, e = check_floats("vec3_normalize_tiny", 3); worst = max(worst, e)
v3_nz_a, _, e = check_floats("vec3_normalize_zero", 3); worst = max(worst, e)
approx_eq(v3_n_a, [3.0/13.0, -4.0/13.0, 12.0/13.0], 1e-6, "vec3_normalize")
approx_eq(v3_na_a, [3.0/13.0, -4.0/13.0, 12.0/13.0], 1e-6, "vec3_normalize_alias")
s2 = math.sqrt(0.5)
approx_eq(v3_nh_a, [s2, s2, 0.0], 1e-6, "vec3_normalize_huge")
approx_eq(v3_nt_a, [1.0, 0.0, 0.0], 1e-6, "vec3_normalize_tiny")
approx_eq(v3_nz_a, [0.0, 0.0, 0.0], 0.0, "vec3_normalize_zero")
take(4) # out_v3_pad

# 4. quat_mul: i*j=k, j*i=-k, aliasing dst==a
q_ij_a, _, e = check_floats("quat_mul(i,j)", 4); worst = max(worst, e)
q_ji_a, _, e = check_floats("quat_mul(j,i)", 4); worst = max(worst, e)
q_ma_a, _, e = check_floats("quat_mul_alias", 4); worst = max(worst, e)
approx_eq(q_ij_a, [0.0, 0.0, 1.0, 0.0], 1e-6, "i*j=k")
approx_eq(q_ji_a, [0.0, 0.0, -1.0, 0.0], 1e-6, "j*i=-k")
qa = (0.1, -0.3, 0.5, 0.8); qb = (-0.4, 0.2, -0.1, 0.9)
exp_qab = (
    qa[3]*qb[0] + qa[0]*qb[3] + qa[1]*qb[2] - qa[2]*qb[1],
    qa[3]*qb[1] - qa[0]*qb[2] + qa[1]*qb[3] + qa[2]*qb[0],
    qa[3]*qb[2] + qa[0]*qb[1] - qa[1]*qb[0] + qa[2]*qb[3],
    qa[3]*qb[3] - qa[0]*qb[0] - qa[1]*qb[1] - qa[2]*qb[2],
)
approx_eq(q_ma_a, exp_qab, 1e-6, "quat_mul_alias")

# 5. quat_from_axis_angle
q_axx_a, _, e = check_floats("quat_from_axis_angle(X)", 4); worst = max(worst, e)
q_axy_a, _, e = check_floats("quat_from_axis_angle(Y)", 4); worst = max(worst, e)
q_ax0_a, _, e = check_floats("quat_from_axis_angle(0)", 4); worst = max(worst, e)
approx_eq(q_axx_a, [s2, 0.0, 0.0, s2], 1e-5, "quat_from_axis_angle(X,+90)")
approx_eq(q_axy_a, [0.0, s2, 0.0, s2], 1e-5, "quat_from_axis_angle(Y,+90)")
approx_eq(q_ax0_a, [0.0, 0.0, 0.0, 1.0], 0.0, "quat_from_axis_angle(0)")

# 6. quat_to_mat4 vs mat4_rot_x / mat4_rot_y (+90° X carries +Y->+Z; +90° Y carries +Z->+X)
q2m_x_a, _, e = check_floats("quat_to_mat4(X)", 16); worst = max(worst, e)
q2m_y_a, _, e = check_floats("quat_to_mat4(Y)", 16); worst = max(worst, e)
q2m_0_a, _, e = check_floats("quat_to_mat4(0)", 16); worst = max(worst, e)
ref_rx90, _, e = check_floats("ref_rot_x90", 16); worst = max(worst, e)
ref_ry90, _, e = check_floats("ref_rot_y90", 16); worst = max(worst, e)
approx_eq(q2m_x_a, ref_rx90, 1e-5, "quat_to_mat4(X,+90) vs mat4_rot_x")
approx_eq(q2m_y_a, ref_ry90, 1e-5, "quat_to_mat4(Y,+90) vs mat4_rot_y")
# Verify col1 of +90X is (0,0,1,0) (+Y -> +Z) and col2 of +90Y is (1,0,0,0) (+Z -> +X)
approx_eq(q2m_x_a[4:8], [0.0, 0.0, 1.0, 0.0], 1e-5, "+90X: +Y -> +Z")
approx_eq(q2m_y_a[8:12], [1.0, 0.0, 0.0, 0.0], 1e-5, "+90Y: +Z -> +X")
ident16 = [1.0 if (i % 5 == 0) else 0.0 for i in range(16)]
approx_eq(q2m_0_a, ident16, 1e-6, "quat_to_mat4(0) == I")

# 7. quat_slerp
sl0_a, _, e = check_floats("quat_slerp(0.0)", 4); worst = max(worst, e)
sl25_a, _, e = check_floats("quat_slerp(0.25)", 4); worst = max(worst, e)
sl50_a, _, e = check_floats("quat_slerp(0.5,alias)", 4); worst = max(worst, e)
sl100_a, _, e = check_floats("quat_slerp(1.0)", 4); worst = max(worst, e)
sl_anti_a, _, e = check_floats("quat_slerp(antipodal)", 4); worst = max(worst, e)
sl_near_a, _, e = check_floats("quat_slerp(near)", 4); worst = max(worst, e)
approx_eq(sl0_a, ref_slerp(qa, qb, 0.0), 1e-5, "slerp(0.0)")
approx_eq(sl25_a, ref_slerp(qa, qb, 0.25), 1e-5, "slerp(0.25)")
approx_eq(sl50_a, ref_slerp(qa, qb, 0.5), 1e-5, "slerp(0.5,alias)")
approx_eq(sl100_a, ref_slerp(qa, qb, 1.0), 1e-5, "slerp(1.0)")
# Antipodal: dot(q, -q) = -1 -> negated to +q -> result is unit norm4(qa)
approx_eq(sl_anti_a, norm4(qa), 1e-5, "slerp(q,-q,0.5)")
approx_eq(sl_near_a, ref_slerp((0.0,0.0,0.0,1.0), (0.01,0.0,0.0,0.99995), 0.5), 1e-5, "slerp(near)")

# 8. mat4_inverse: non-affine neg-det, aliasing dst==src, singular (sentinel untouched)
m4i_a, _, e = check_floats("mat4_inverse", 16); worst = max(worst, e)
m4ia_a, _, e = check_floats("mat4_inverse_alias", 16); worst = max(worst, e)
m4s_a, m4s_x = take(64)
assert m4s_a == m4s_x, "singular sentinel mismatch between arches!"
fl_a, fl_x = take(24)
assert fl_a == fl_x, "mat4_inverse return flags mismatch between arches!"
ok_inv, ok_alias, ok_sing = struct.unpack("<3Q", fl_a)
assert (ok_inv, ok_alias, ok_sing) == (1, 1, 0), f"bad mat4_inverse flags: {(ok_inv, ok_alias, ok_sing)}"
src_m = [
    -2.0,  1.0, -0.5, -0.3,
     0.7,  1.5, -2.0,  0.2,
    -1.2,  0.4,  3.0, -0.5,
     1.0, -2.5,  0.8,  1.7,
]
approx_eq(mmul4(src_m, m4i_a), ident16, 1e-5, "M * inv(M) == I")
approx_eq(mmul4(m4i_a, src_m), ident16, 1e-5, "inv(M) * M == I")
approx_eq(m4ia_a, m4i_a, 1e-6, "mat4_inverse alias == non-alias")
sentinel = [
    42.0, -7.0, 13.5, 99.0,
    1.25, 2.5, 3.75, 4.0,
    -9.0, 8.0, -7.0, 6.0,
    0.5, -0.5, 0.25, -0.25,
]
assert struct.unpack("<16f", m4s_a) == tuple(sentinel), "singular mat4_inverse modified dst!"

assert off == len(a64), f"unconsumed bytes: {off} vs {len(a64)}"
print(f"    OK: all 22 math3d routines match between aapcs64 & sysv_x64 (max abs diff = {worst:.2e} <= 1e-5)")
PY

# ----------------------------------------------------------------------------
# 4. Existing AArch64 GFX regression suite
# ----------------------------------------------------------------------------
echo "==> 4. Running existing tests/test_gfx.sh (zero regressions)"
SAPPHIRE="$SAPPHIRE" bash tests/test_gfx.sh

echo "=== PASS: tests/test_std_gfx_dual.sh ==="
