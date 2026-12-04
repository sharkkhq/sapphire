#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

KYOGRE="${KYOGRE:-./kyogre}"
QEMU_X64="${QEMU_X64:-/usr/local/bin/qemu-x86_64}"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "=== Wave 3 Lane 5: Dual-Arch (aapcs64 + sysv_x64) std/gfx/image & std/gfx/math3d ==="

# ----------------------------------------------------------------------------
# 1. Import-only 0-byte guarantee on BOTH aapcs64 and sysv_x64
# ----------------------------------------------------------------------------
echo "==> 1. Zero-byte import check (aapcs64 + sysv_x64)"
cat > "$TMP/zero_import.asm" << 'EOF'
import "std/gfx/image.asm" as img
import "std/gfx/math3d.asm" as m3d
EOF

"$KYOGRE" build --target aapcs64 "$TMP/zero_import.asm" -o "$TMP/z_a64.bin"
"$KYOGRE" build --target sysv_x64 "$TMP/zero_import.asm" -o "$TMP/z_x64.bin"
test "$(wc -c < "$TMP/z_a64.bin")" -eq 0
test "$(wc -c < "$TMP/z_x64.bin")" -eq 0
echo "    OK: 0 bytes emitted on import for both aapcs64 and sysv_x64"

# ----------------------------------------------------------------------------
# 2. Shared dual-arch W^X ELF64 test binary + --contracts check on BOTH targets
# ----------------------------------------------------------------------------
echo "==> 2. Building shared dual-arch W^X ELF64 test binary & checking contracts"
cat > "$TMP/dual_gfx.asm" << 'EOF'
import "std/abi/elf64.asm" as elf
import "std/gfx/image.asm" as img
import "std/gfx/math3d.asm" as m3d

if_arch x86
    bits 64
end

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

// Emit both library text regions
emit img.text
emit m3d.text

// ---- Entry Point ----
align 16
_start:
if_arch aarch64
    // Helper: write(1, buf, len) is svc #0 with x8=64
    // 1. img_gen_checker(buf_chk, 32, 32, 2, 0xff112233, 0x80ddeeff)
    adr x0, buf_chk
    mov x1, 32
    mov x2, 32
    mov x3, 2
    movi w4, 0xff112233
    movi w5, 0x80ddeeff
    bl img.img_gen_checker
    adr x19, out_hdr
    str x0, [x19, 0]                    // [0] chk_ok

    // 2. img_gen_pbr_tile(buf_pbr, 32, 32)
    adr x0, buf_pbr
    mov x1, 32
    mov x2, 32
    bl img.img_gen_pbr_tile
    str x0, [x19, 8]                    // [8] pbr_ok

    // 3. img_encode_qoi(buf_pbr, 32, 32, buf_qoi1, 8192)
    adr x0, buf_pbr
    mov x1, 32
    mov x2, 32
    adr x3, buf_qoi1
    mov x4, 8192
    bl img.img_encode_qoi
    str x0, [x19, 16]                   // [16] qoi1_len
    mov x20, x0

    // 4. img_decode_qoi(buf_qoi1, qoi1_len, buf_dec1, 4096, info1)
    adr x0, buf_qoi1
    mov x1, x20
    adr x2, buf_dec1
    mov x3, 4096
    adr x4, info1
    bl img.img_decode_qoi
    str x0, [x19, 24]                   // [24] dec1_ok

    // 5. img_encode_qoi(buf_chk, 32, 32, buf_qoi2, 8192)
    adr x0, buf_chk
    mov x1, 32
    mov x2, 32
    adr x3, buf_qoi2
    mov x4, 8192
    bl img.img_encode_qoi
    str x0, [x19, 32]                   // [32] qoi2_len
    mov x20, x0

    // 6. img_decode_qoi(buf_qoi2, qoi2_len, buf_dec2, 4096, info2)
    adr x0, buf_qoi2
    mov x1, x20
    adr x2, buf_dec2
    mov x3, 4096
    adr x4, info2
    bl img.img_decode_qoi
    str x0, [x19, 40]                   // [40] dec2_ok

    // 7. img_decode_qoi(bad_qoi, ...) -> must return 0
    adr x0, bad_qoi
    mov x1, bad_qoi_end - bad_qoi
    adr x2, buf_tga1
    mov x3, 64
    adr x4, info_t1
    bl img.img_decode_qoi
    str x0, [x19, 48]                   // [48] bad_qoi_ok (expect 0)

    // 8-11. TGA decoders (4 variants)
    adr x0, tga_u24_bu
    mov x1, tga_u24_bu_end - tga_u24_bu
    adr x2, buf_tga1
    mov x3, 48
    adr x4, info_t1
    bl img.img_decode_tga
    str x0, [x19, 56]

    adr x0, tga_u32_td
    mov x1, tga_u32_td_end - tga_u32_td
    adr x2, buf_tga2
    mov x3, 48
    adr x4, info_t2
    bl img.img_decode_tga
    str x0, [x19, 64]

    adr x0, tga_r24_bu
    mov x1, tga_r24_bu_end - tga_r24_bu
    adr x2, buf_tga3
    mov x3, 48
    adr x4, info_t3
    bl img.img_decode_tga
    str x0, [x19, 72]

    adr x0, tga_r32_td
    mov x1, tga_r32_td_end - tga_r32_td
    adr x2, buf_tga4
    mov x3, 48
    adr x4, info_t4
    bl img.img_decode_tga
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

    // 1. img_gen_checker(buf_chk, 32, 32, 2, 0xff112233, 0x80ddeeff)
    lea rdi, [rel buf_chk]
    mov esi, 32
    mov edx, 32
    mov ecx, 2
    mov r8d, 0xff112233
    mov r9d, 0x80ddeeff
    call img.img_gen_checker
    mov [r12 + 0], rax

    // 2. img_gen_pbr_tile(buf_pbr, 32, 32)
    lea rdi, [rel buf_pbr]
    mov esi, 32
    mov edx, 32
    call img.img_gen_pbr_tile
    mov [r12 + 8], rax

    // 3. img_encode_qoi(buf_pbr, 32, 32, buf_qoi1, 8192)
    lea rdi, [rel buf_pbr]
    mov esi, 32
    mov edx, 32
    lea rcx, [rel buf_qoi1]
    mov r8d, 8192
    call img.img_encode_qoi
    mov [r12 + 16], rax
    mov r13, rax

    // 4. img_decode_qoi(buf_qoi1, qoi1_len, buf_dec1, 4096, info1)
    lea rdi, [rel buf_qoi1]
    mov rsi, r13
    lea rdx, [rel buf_dec1]
    mov ecx, 4096
    lea r8, [rel info1]
    call img.img_decode_qoi
    mov [r12 + 24], rax

    // 5. img_encode_qoi(buf_chk, 32, 32, buf_qoi2, 8192)
    lea rdi, [rel buf_chk]
    mov esi, 32
    mov edx, 32
    lea rcx, [rel buf_qoi2]
    mov r8d, 8192
    call img.img_encode_qoi
    mov [r12 + 32], rax
    mov r13, rax

    // 6. img_decode_qoi(buf_qoi2, qoi2_len, buf_dec2, 4096, info2)
    lea rdi, [rel buf_qoi2]
    mov rsi, r13
    lea rdx, [rel buf_dec2]
    mov ecx, 4096
    lea r8, [rel info2]
    call img.img_decode_qoi
    mov [r12 + 40], rax

    // 7. img_decode_qoi(bad_qoi, ...) -> must return 0
    lea rdi, [rel bad_qoi]
    mov esi, bad_qoi_end - bad_qoi
    lea rdx, [rel buf_tga1]
    mov ecx, 64
    lea r8, [rel info_t1]
    call img.img_decode_qoi
    mov [r12 + 48], rax

    // 8-11. TGA decoders (4 variants)
    lea rdi, [rel tga_u24_bu]
    mov esi, tga_u24_bu_end - tga_u24_bu
    lea rdx, [rel buf_tga1]
    mov ecx, 48
    lea r8, [rel info_t1]
    call img.img_decode_tga
    mov [r12 + 56], rax

    lea rdi, [rel tga_u32_td]
    mov esi, tga_u32_td_end - tga_u32_td
    lea rdx, [rel buf_tga2]
    mov ecx, 48
    lea r8, [rel info_t2]
    call img.img_decode_tga
    mov [r12 + 64], rax

    lea rdi, [rel tga_r24_bu]
    mov esi, tga_r24_bu_end - tga_r24_bu
    lea rdx, [rel buf_tga3]
    mov ecx, 48
    lea r8, [rel info_t3]
    call img.img_decode_tga
    mov [r12 + 72], rax

    lea rdi, [rel tga_r32_td]
    mov esi, tga_r32_td_end - tga_r32_td
    lea rdx, [rel buf_tga4]
    mov ecx, 48
    lea r8, [rel info_t4]
    call img.img_decode_tga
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
    dump_end:
    mem_end:
end
EOF

"$KYOGRE" check --target sysv_x64,aapcs64 --contracts "$TMP/dual_gfx.asm" > "$TMP/contracts.txt"
cat "$TMP/contracts.txt"
grep -q "21 proven, 0 violated, 0 unproven, 0 findings" "$TMP/contracts.txt"
grep -q "19 proven, 0 violated, 0 unproven, 0 findings" "$TMP/contracts.txt"
echo "    OK: sysv_x64 (21/21 PROVEN, 0 findings) & aapcs64 (19/19 PROVEN, 0 findings)"

# ----------------------------------------------------------------------------
# 3. Build & execute freestanding W^X ELF64 binaries on aapcs64 + sysv_x64
# ----------------------------------------------------------------------------
echo "==> 3. Running freestanding W^X ELF64 binaries (aapcs64 native + sysv_x64 via qemu-x86_64)"
"$KYOGRE" build --target aapcs64 "$TMP/dual_gfx.asm" -o "$TMP/dual_a64"
"$KYOGRE" build --target sysv_x64 "$TMP/dual_gfx.asm" -o "$TMP/dual_x64"
chmod +x "$TMP/dual_a64" "$TMP/dual_x64"

run_a64 "$TMP/dual_a64" > "$TMP/out_a64.bin"
"$QEMU_X64" "$TMP/dual_x64" > "$TMP/out_x64.bin"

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
chk_a, chk_x = take(4096); assert chk_a == chk_x, "img_gen_checker mismatch!"
pbr_a, pbr_x = take(4096); assert pbr_a == pbr_x, "img_gen_pbr_tile mismatch!"
qoi1_a, qoi1_x = take(8192); assert qoi1_a[:qoi1_len] == qoi1_x[:qoi1_len], "img_encode_qoi(pbr) wire mismatch!"
dec1_a, dec1_x = take(4096); assert dec1_a == dec1_x and dec1_a == pbr_a, "img_decode_qoi(pbr) round-trip mismatch!"
qoi2_a, qoi2_x = take(8192); assert qoi2_a[:qoi2_len] == qoi2_x[:qoi2_len], "img_encode_qoi(chk) wire mismatch!"
dec2_a, dec2_x = take(4096); assert dec2_a == dec2_x and dec2_a == chk_a, "img_decode_qoi(chk) round-trip mismatch!"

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

assert off == len(a64), f"unconsumed bytes: {off} vs {len(a64)}"
print(f"    OK: all 14 math3d routines match between aapcs64 & sysv_x64 (max abs diff = {worst:.2e} <= 1e-5)")
PY

# ----------------------------------------------------------------------------
# 4. Existing AArch64 GFX regression suite
# ----------------------------------------------------------------------------
echo "==> 4. Running existing tests/test_gfx.sh (zero regressions)"
bash tests/test_gfx.sh

echo "=== PASS: tests/test_std_gfx_dual.sh ==="
