#!/usr/bin/env bash
# tests/test_std_gfx_win64.sh — Issue #127 verification:
#   - 0-byte import & Layer 1 purity across all 6 ABIs
#   - 6-ABI contract & pin-safety verification (--contracts --pin-safe)
#   - Native Linux win64_x64 runtime execution with callee-saved sentinels
#     (rdi, rsi, rbx, r15, xmm6..xmm15) covering _blit_udiv64, _ttf_sdiv64,
#     blit, ttf, boxdraw, icon, qoi, image, math3d, mesh, font5x7, material.
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
ALL_ABIS="sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64"

TMP=$(mktemp -d /tmp/opencode/test_std_gfx_win64.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_gfx_win64.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & Pin-Safety Check across ALL 6 ABIs ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/draw2d/blit.hydro" as blit
import "std/font/ttf.hydro" as ttf
import "std/draw2d/sdf.hydro" as sdf
import "std/font/boxdraw.hydro" as bd
import "std/draw2d/icon.hydro" as icon
import "std/image/types.asm" as it
import "std/image/qoi.hydro" as qoi
import "std/image/proc.hydro" as iproc
import "std/math/math3d.hydro" as m3d
import "std/font/font5x7.hydro" as f57
import "std/scene/mesh.hydro" as mesh
import "std/scene/material.hydro" as mat
import "std/scene/gltf.hydro" as gltf
import "std/image/png.hydro" as png

assert m3d.Vec3.SIZE == 12
assert m3d.Vec4.SIZE == 16
assert m3d.Quat.SIZE == 16
assert m3d.Mat4.SIZE == 64
EOF

for tgt in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $tgt (expected 0)"
		exit 1
	fi
done
echo "PASS: All Layer 1 std graphics modules emit 0 bytes on import and export Vec3/Vec4/Quat/Mat4 across all 6 ABIs."

echo "=== 2. Emitted 6-ABI Contract & Pin-Safety Proofs (--contracts --pin-safe) ==="
cat > "$TMP/emit_all_gfx.asm" <<'EOF'
import "std/parse.hydro" as prs
import "std/json.hydro" as js
import "std/draw2d/blit.hydro" as blit
import "std/font/ttf.hydro" as ttf
import "std/draw2d/sdf.hydro" as sdf
import "std/font/boxdraw.hydro" as bd
import "std/draw2d/icon.hydro" as icon
import "std/image/qoi.hydro" as qoi
import "std/image/proc.hydro" as iproc
import "std/math/math3d.hydro" as m3d
import "std/font/font5x7.hydro" as f57
import "std/scene/mesh.hydro" as mesh
import "std/scene/material.hydro" as mat
import "std/scene/gltf.hydro" as gltf

org 0x400000
emit prs.text
emit prs.text_fp
emit js.text
emit js.text_fp
emit blit.text
emit blit.text_op
emit ttf.text
emit sdf.text
emit bd.text
emit icon.text
emit qoi.text
emit iproc.text
emit m3d.text
emit f57.text
emit mesh.text
emit mat.text
emit gltf.text
EOF

check_out=$("$SAPPHIRE" check --target "$ALL_ABIS" --contracts --pin-safe "$TMP/emit_all_gfx.asm")
for tgt in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	summary=$(printf '%s\n' "$check_out" | awk -v t="# target: $tgt" '
		$0 == t { in_t = 1; next }
		/^# target: / { in_t = 0 }
		in_t && /^# check summary:/ { print }
	')
	if ! printf '%s\n' "$summary" | grep -qE '^# check summary: [1-9][0-9]* proven, 0 violated, 0 unproven, 0 findings$'; then
		echo "FAIL: unexpected combined check summary on $tgt: $summary"
		printf '%s\n' "$check_out"
		exit 1
	fi
	echo "PASS [$tgt]: $summary"
done

echo "=== 3. Native win64_x64 Runtime Execution (Callee-Saved Sentinels: rdi, rsi, rbx, r15, xmm6..xmm15) ==="
cat > "$TMP/test_gfx_win64_rt.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/parse.hydro" as prs
import "std/json.hydro" as js
import "std/compress/deflate.hydro" as deflate
import "std/draw2d/blit.hydro" as blit
import "std/font/ttf.hydro" as ttf
import "std/draw2d/sdf.hydro" as sdf
import "std/font/boxdraw.hydro" as bd
import "std/draw2d/icon.hydro" as icon
import "std/image/types.asm" as it
import "std/image/qoi.hydro" as qoi
import "std/image/png.hydro" as png
import "std/image/proc.hydro" as iproc
import "std/math/math3d.hydro" as m3d
import "std/font/font5x7.hydro" as f57
import "std/scene/mesh.hydro" as mesh
import "std/scene/material.hydro" as mat
import "std/scene/gltf.hydro" as gltf

VADDR = 0x400000
org VADDR

emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

// Load Win64 callee-saved sentinels: rdi, rsi, rbx, r15, xmm6..xmm15
load_sentinels:
	mov rdi, 0x1122334455667788
	mov rsi, 0x99aabbccddeeff01
	mov rbx, 0x13579bdf2468ace0
	mov r15, 0xdeadbeefcafebabe
	lea rax, [rel xmm_sentinels]
	movdqu xmm6,  [rax + 0]
	movdqu xmm7,  [rax + 16]
	movdqu xmm8,  [rax + 32]
	movdqu xmm9,  [rax + 48]
	movdqu xmm10, [rax + 64]
	movdqu xmm11, [rax + 80]
	movdqu xmm12, [rax + 96]
	movdqu xmm13, [rax + 112]
	movdqu xmm14, [rax + 128]
	movdqu xmm15, [rax + 144]
	ret

// Verify all Win64 callee-saved sentinels without clobbering rax/rdx/xmm0!
check_sentinels:
	mov r10, 0x1122334455667788
	cmp rdi, r10
	jne .fail_rdi
	mov r10, 0x99aabbccddeeff01
	cmp rsi, r10
	jne .fail_rsi
	mov r10, 0x13579bdf2468ace0
	cmp rbx, r10
	jne .fail_rbx
	mov r10, 0xdeadbeefcafebabe
	cmp r15, r10
	jne .fail_r15

	// Check xmm6..xmm15 by comparing 16 bytes each against xmm_sentinels via tmp_xmm_save
	lea r11, [rel tmp_xmm_save]
	movdqu [r11 + 0],   xmm6
	movdqu [r11 + 16],  xmm7
	movdqu [r11 + 32],  xmm8
	movdqu [r11 + 48],  xmm9
	movdqu [r11 + 64],  xmm10
	movdqu [r11 + 80],  xmm11
	movdqu [r11 + 96],  xmm12
	movdqu [r11 + 112], xmm13
	movdqu [r11 + 128], xmm14
	movdqu [r11 + 144], xmm15
	lea r9, [rel xmm_sentinels]
	xor rcx, rcx
.xlp:
	mov r10, [r11 + rcx]
	cmp r10, [r9 + rcx]
	jne .fail_xmm
	add rcx, 8
	cmp rcx, 160
	jb .xlp
	ret

.fail_rdi:
	mov edi, 90
	jmp do_exit
.fail_rsi:
	mov edi, 91
	jmp do_exit
.fail_rbx:
	mov edi, 92
	jmp do_exit
.fail_r15:
	mov edi, 93
	jmp do_exit
.fail_xmm:
	mov edi, 94
	jmp do_exit

do_exit:
	mov eax, 60
	syscall

_start:
	// Align rsp to 16 bytes and reserve 64B (32B shadow space + 32B stack args)
	and rsp, -16
	sub rsp, 64

	// ---- 1. blit._blit_udiv64 (#DE fix on win64_x64!) ----
	call load_sentinels
	mov rcx, 1000
	mov rdx, 7
	call blit._blit_udiv64
	call check_sentinels
	cmp rax, 142
	jne .fail_1

	call load_sentinels
	mov rcx, 42
	xor rdx, rdx
	call blit._blit_udiv64
	call check_sentinels
	test rax, rax
	jnz .fail_1

	// ---- 2. ttf._ttf_sdiv64 (#DE fix on win64_x64!) ----
	call load_sentinels
	mov rcx, -1000
	mov rdx, 7
	call ttf._ttf_sdiv64
	call check_sentinels
	cmp rax, -142
	jne .fail_2

	call load_sentinels
	mov rcx, 42
	xor rdx, rdx
	call ttf._ttf_sdiv64
	call check_sentinels
	test rax, rax
	jnz .fail_2

	call load_sentinels
	mov rcx, 42
	mov rdx, -1
	call ttf._ttf_sdiv64
	call check_sentinels
	cmp rax, -42
	jne .fail_2

	// ---- 3. blit.surface_init (5 args) + fill_rect (6 args) + fill_rect_op (3 args) + vgrad_rect (6 args) ----
	call load_sentinels
	lea rcx, [rel surf]
	lea rdx, [rel fb]
	mov r8d, 16
	mov r9d, 16
	mov qword [rsp + 32], 16
	call blit.surface_init
	call check_sentinels
	test rax, rax
	jnz .fail_3

	call load_sentinels
	lea rcx, [rel surf]
	mov edx, 2
	mov r8d, 2
	mov r9d, 4
	mov qword [rsp + 32], 4
	mov r10d, 0xff112233
	mov [rsp + 40], r10
	call blit.fill_rect
	call check_sentinels
	lea r10, [rel fb]
	mov eax, [r10 + (2 * 16 + 2) * 4]
	cmp eax, 0xff112233
	jne .fail_3

	// fill_rect_op (<= 4-arg BlitRect descriptor!)
	lea r10, [rel rect_op]
	mov dword [r10 + 0], 6
	mov dword [r10 + 4], 6
	mov dword [r10 + 8], 2
	mov dword [r10 + 12], 2
	call load_sentinels
	lea rcx, [rel surf]
	lea rdx, [rel rect_op]
	mov r8d, 0xff445566
	call blit.fill_rect_op
	call check_sentinels
	lea r10, [rel fb]
	mov eax, [r10 + (6 * 16 + 6) * 4]
	cmp eax, 0xff445566
	jne .fail_3

	// vgrad_rect (6 args, calls _blit_udiv64 internally!)
	call load_sentinels
	lea rcx, [rel surf]
	mov edx, 0
	mov r8d, 0
	mov r9d, (4 << 16) | 4
	mov r10d, 0xff000000
	mov [rsp + 32], r10
	mov r10d, 0xffffffff
	mov [rsp + 40], r10
	call blit.vgrad_rect
	call check_sentinels
	lea r10, [rel fb]
	mov eax, [r10 + 0]
	cmp eax, 0xff000000
	jne .fail_3
	mov eax, [r10 + (3 * 16 + 0) * 4]
	cmp eax, 0xffffffff
	jne .fail_3

	// ---- 4. boxdraw.render_mask + icon.dilate_bold (6 args) + ttf.draw_tofu ----
	call load_sentinels
	lea rcx, [rel mask_a]
	mov edx, 0x2500
	mov r8d, (8 << 16) | 8
	mov r9d, 8
	call bd.render_mask
	call check_sentinels
	cmp rax, 1
	jne .fail_4

	call load_sentinels
	lea rcx, [rel mask_b]
	lea rdx, [rel mask_a]
	mov r8d, 8
	mov r9d, 8
	mov qword [rsp + 32], 8
	mov qword [rsp + 40], 8
	call icon.dilate_bold
	call check_sentinels
	test rax, rax
	jnz .fail_4

	call load_sentinels
	lea rcx, [rel mask_a]
	mov edx, 8
	mov r8d, 8
	call ttf.draw_tofu
	call check_sentinels

	// ---- 5 & 6. iproc.generate_checker (6 args) + qoi.encode + qoi.decode ----
	call load_sentinels
	lea rcx, [rel fb]
	mov rdx, 8
	mov r8, 8
	mov r9, 1
	mov r10d, 0xff112233
	mov [rsp + 32], r10
	mov r10d, 0xffaabbcc
	mov [rsp + 40], r10
	call iproc.generate_checker
	call check_sentinels
	cmp rax, 1
	jne .fail_5

	lea r10, [rel img_ed]
	lea r11, [rel fb]
	mov [r10 + it.EncodeDesc.src], r11
	lea r11, [rel qoi_buf]
	mov [r10 + it.EncodeDesc.dst], r11
	mov qword [r10 + it.EncodeDesc.dst_capacity], 1024
	lea r11, [rel out_len]
	mov [r10 + it.EncodeDesc.out_bytes], r11
	mov dword [r10 + it.EncodeDesc.width], 8
	mov dword [r10 + it.EncodeDesc.height], 8
	mov dword [r10 + it.EncodeDesc.src_format], it.FMT_RGBA8
	call load_sentinels
	lea rcx, [rel img_ed]
	call qoi.encode
	call check_sentinels
	test eax, eax
	jnz .fail_5
	mov r12, [rel out_len]
	cmp r12, 22
	jb .fail_5

	lea r10, [rel img_dd]
	lea r11, [rel qoi_buf]
	mov [r10 + it.DecodeDesc.src], r11
	mov [r10 + it.DecodeDesc.src_len], r12
	lea r11, [rel fb2]
	mov [r10 + it.DecodeDesc.dst], r11
	mov qword [r10 + it.DecodeDesc.dst_capacity], 256
	lea r11, [rel img_info]
	mov [r10 + it.DecodeDesc.info_out], r11
	mov dword [r10 + it.DecodeDesc.desired_format], it.FMT_RGBA8
	call load_sentinels
	lea rcx, [rel img_dd]
	call qoi.decode
	call check_sentinels
	test eax, eax
	jnz .fail_6
	lea r10, [rel fb]
	lea r11, [rel fb2]
	mov eax, [r10]
	cmp eax, [r11]
	jne .fail_6

	// ---- 7. math3d (identity, rot_y, mul, orbit_mvp_f32, inverse) with xmm6..xmm15 sentinels! ----
	call load_sentinels
	lea rcx, [rel mat_a]
	call m3d.mat4_identity
	call check_sentinels

	call load_sentinels
	lea rcx, [rel mat_b]
	movss xmm1, [rel f_half]
	call m3d.mat4_rot_y
	call check_sentinels

	call load_sentinels
	lea rcx, [rel mat_c]
	lea rdx, [rel mat_a]
	lea r8, [rel mat_b]
	call m3d.mat4_mul
	call check_sentinels

	call load_sentinels
	lea rcx, [rel mat_a]
	lea rdx, [rel mat_c]
	call m3d.mat4_inverse
	call check_sentinels
	cmp rax, 1
	jne .fail_7

	// orbit_mvp_f32 (8 args: rcx, xmm1..xmm3, [rsp+32..56]!)
	call load_sentinels
	lea rcx, [rel mat_a]
	movss xmm1, [rel f_half]
	movss xmm2, [rel f_half]
	movss xmm3, [rel f_one]
	mov eax, [rel f_one]
	mov [rsp + 32], eax
	mov eax, [rel f_two]
	mov [rsp + 40], eax
	mov eax, [rel f_one]
	mov [rsp + 48], eax
	mov eax, [rel f_half]
	mov [rsp + 56], eax
	call m3d.orbit_mvp_f32
	call check_sentinels

	// ---- 8. mesh.generate_cube + mesh.generate_torus_pnc (clobbered xmm6..xmm15 before fix!) ----
	call load_sentinels
	lea rcx, [rel mesh_vbuf]
	lea rdx, [rel mesh_ibuf]
	mov r8d, 0xffcc8844
	movss xmm3, [rel f_one]
	call mesh.generate_cube
	call check_sentinels
	cmp rax, 24
	jne .fail_8
	cmp rdx, 36
	jne .fail_8

	call load_sentinels
	lea rcx, [rel mesh_vbuf]
	lea rdx, [rel mesh_ibuf]
	mov r8d, 4
	mov r9d, 4
	mov eax, [rel f_two]
	mov [rsp + 32], eax
	mov eax, [rel f_half]
	mov [rsp + 40], eax
	call mesh.generate_torus_pnc
	call check_sentinels
	cmp rax, 25
	jne .fail_8

	// ---- 9. font5x7.fill_rect (6 args) + draw_titlebar (4 args) ----
	call load_sentinels
	lea rcx, [rel fb_big]
	mov edx, 64
	mov r8d, 0
	mov r9d, (8 << 16) | 8
	mov r10d, 0xff223344
	mov [rsp + 32], r10
	mov qword [rsp + 40], 64
	call f57.fill_rect
	call check_sentinels
	lea r10, [rel fb_big]
	mov eax, [r10]
	cmp eax, 0xff223344
	jne .fail_9

	call load_sentinels
	lea rcx, [rel fb_big]
	mov edx, 64
	mov r8d, 64
	lea r9, [rel title_str]
	call f57.draw_titlebar
	call check_sentinels

	// ---- 10. material.init_default + validate + shade_lit (6 args, clobbered xmm6..xmm15!) ----
	call load_sentinels
	lea rcx, [rel pbr_mat]
	call mat.init_default
	call check_sentinels

	call load_sentinels
	lea rcx, [rel pbr_mat]
	call mat.validate
	call check_sentinels
	cmp rax, 1
	jne .fail_10

	call load_sentinels
	lea rcx, [rel pbr_mat]
	lea rdx, [rel vec_n]
	lea r8, [rel vec_v]
	lea r9, [rel vec_l]
	mov qword [rsp + 32], 0
	lea r10, [rel vec_out]
	mov [rsp + 40], r10
	call mat.shade_lit
	call check_sentinels

	// ---- 11. gltf.validate + gltf.extract_primitive (7 args!) + gltf.bake_adreno_vertices (7 args!) ----
	// Populate minimal valid 1-triangle GltfAsset in gltf_scene
	lea r10, [rel gltf_scene]
	lea r11, [rel tri_bin]
	mov qword [r10 + gltf.GltfAsset.bin_ptr], r11
	mov qword [r10 + gltf.GltfAsset.bin_len], 36
	mov dword [r10 + gltf.GltfAsset.num_views], 1
	mov dword [r10 + gltf.GltfAsset.num_accessors], 1
	mov dword [r10 + gltf.GltfAsset.num_prims], 1
	// views[0]: offset=0, length=36, stride=0
	mov dword [r10 + gltf.GltfAsset.views + gltf.GltfBufferView.byte_length], 36
	// accessors[0]: buffer_view=0, comp_type=5126 (F32), count=3, elem_comps=3 (VEC3)
	mov dword [r10 + gltf.GltfAsset.accessors + gltf.GltfAccessor.comp_type], 5126
	mov dword [r10 + gltf.GltfAsset.accessors + gltf.GltfAccessor.count], 3
	mov dword [r10 + gltf.GltfAsset.accessors + gltf.GltfAccessor.elem_comps], 3
	// prims[0]: attr_pos=0, attr_nrm/uv0/col0/indices/material=GLTF_NONE, mode=4
	mov eax, 0xffffffff
	mov dword [r10 + gltf.GltfAsset.prims + gltf.GltfPrimitive.attr_pos], 0
	mov dword [r10 + gltf.GltfAsset.prims + gltf.GltfPrimitive.attr_nrm], eax
	mov dword [r10 + gltf.GltfAsset.prims + gltf.GltfPrimitive.attr_uv0], eax
	mov dword [r10 + gltf.GltfAsset.prims + gltf.GltfPrimitive.attr_col0], eax
	mov dword [r10 + gltf.GltfAsset.prims + gltf.GltfPrimitive.indices], eax
	mov dword [r10 + gltf.GltfAsset.prims + gltf.GltfPrimitive.material], eax
	mov dword [r10 + gltf.GltfAsset.prims + gltf.GltfPrimitive.mode], 4

	call load_sentinels
	lea rcx, [rel gltf_scene]
	call gltf.validate
	call check_sentinels
	cmp rax, 1
	jne .fail_11

	// extract_primitive(asset, prim_idx=0, verts_out, max_verts=4, idx_out, max_idx=6, out_nv_ni)
	call load_sentinels
	lea rcx, [rel gltf_scene]
	xor edx, edx
	lea r8, [rel gltf_verts]
	mov r9, 4
	lea r10, [rel gltf_idx]
	mov [rsp + 32], r10
	mov qword [rsp + 40], 6
	lea r10, [rel gltf_nv_ni]
	mov [rsp + 48], r10
	call gltf.extract_primitive
	call check_sentinels
	cmp rax, 1
	jne .fail_11
	lea r10, [rel gltf_nv_ni]
	cmp dword [r10 + 0], 3
	jne .fail_11
	cmp dword [r10 + 4], 3
	jne .fail_11

	// bake_adreno_vertices(verts, count=3, mat=pbr_mat, model=0, cam_pos=vec_v, light_dir=vec_l, out=adreno_out)
	call load_sentinels
	lea rcx, [rel gltf_verts]
	mov rdx, 3
	lea r8, [rel pbr_mat]
	xor r9d, r9d
	lea r10, [rel vec_v]
	mov [rsp + 32], r10
	lea r10, [rel vec_l]
	mov [rsp + 40], r10
	lea r10, [rel adreno_out]
	mov [rsp + 48], r10
	call gltf.bake_adreno_vertices
	call check_sentinels
	cmp rax, 1
	jne .fail_11

	// ---- 12. sdf.combine_coverage + sdf.smoothstep_inv + sdf.disc_ring ----
	call load_sentinels
	mov ecx, 0xffffffff
	mov edx, 128
	mov r8d, 0xff000000
	mov r9d, 127
	call sdf.combine_coverage
	call check_sentinels

	call load_sentinels
	mov ecx, 128
	call sdf.smoothstep_inv
	call check_sentinels

	lea r10, [rel disc_op]
	mov dword [r10 + sdf.SdfDiscRing.cx16], 128
	mov dword [r10 + sdf.SdfDiscRing.cy16], 128
	mov dword [r10 + sdf.SdfDiscRing.r16], 64
	mov dword [r10 + sdf.SdfDiscRing.rim16], 16
	mov dword [r10 + sdf.SdfDiscRing.fill_premul], 0xff224466
	mov dword [r10 + sdf.SdfDiscRing.rim_premul], 0xffffffff
	call load_sentinels
	lea rcx, [rel surf]
	lea rdx, [rel disc_op]
	call sdf.disc_ring
	call check_sentinels

	// ---- 13. png.encode + png.decode RGBA8 round-trip ----
	lea r10, [rel png_ed]
	lea r11, [rel fb]
	mov [r10 + it.EncodeDesc.src], r11
	lea r11, [rel png_buf]
	mov [r10 + it.EncodeDesc.dst], r11
	mov qword [r10 + it.EncodeDesc.dst_capacity], 1024
	lea r11, [rel png_sbuf]
	mov [r10 + it.EncodeDesc.scratch_ptr], r11
	mov qword [r10 + it.EncodeDesc.scratch_len], 16384
	lea r11, [rel out_len]
	mov [r10 + it.EncodeDesc.out_bytes], r11
	mov dword [r10 + it.EncodeDesc.width], 4
	mov dword [r10 + it.EncodeDesc.height], 4
	mov dword [r10 + it.EncodeDesc.src_format], it.FMT_RGBA8

	call load_sentinels
	lea rcx, [rel png_ed]
	call png.encode
	call check_sentinels
	test eax, eax
	jnz .fail_13
	mov r12, [rel out_len]

	lea r10, [rel png_dd]
	lea r11, [rel png_buf]
	mov [r10 + it.DecodeDesc.src], r11
	mov [r10 + it.DecodeDesc.src_len], r12
	lea r11, [rel fb2]
	mov [r10 + it.DecodeDesc.dst], r11
	mov qword [r10 + it.DecodeDesc.dst_capacity], 256
	lea r11, [rel png_sbuf]
	mov [r10 + it.DecodeDesc.scratch_ptr], r11
	mov qword [r10 + it.DecodeDesc.scratch_len], 16384
	lea r11, [rel png_info]
	mov [r10 + it.DecodeDesc.info_out], r11
	mov dword [r10 + it.DecodeDesc.desired_format], it.FMT_RGBA8

	call load_sentinels
	lea rcx, [rel png_dd]
	call png.decode
	call check_sentinels
	test eax, eax
	jnz .fail_13
	lea r10, [rel png_info]
	cmp dword [r10 + it.ImageInfo.width], 4
	jne .fail_13
	cmp dword [r10 + it.ImageInfo.height], 4
	jne .fail_13
	lea r10, [rel fb]
	lea r11, [rel fb2]
	mov eax, [r10]
	cmp eax, [r11]
	jne .fail_13

	xor edi, edi
	jmp do_exit

.fail_1:
	mov edi, 1
	jmp do_exit
.fail_2:
	mov edi, 2
	jmp do_exit
.fail_3:
	mov edi, 3
	jmp do_exit
.fail_4:
	mov edi, 4
	jmp do_exit
.fail_5:
	mov edi, 5
	jmp do_exit
.fail_6:
	mov edi, 6
	jmp do_exit
.fail_7:
	mov edi, 7
	jmp do_exit
.fail_8:
	mov edi, 8
	jmp do_exit
.fail_9:
	mov edi, 9
	jmp do_exit
.fail_10:
	mov edi, 10
	jmp do_exit
.fail_11:
	mov edi, 11
	jmp do_exit
.fail_13:
	mov edi, 13
	jmp do_exit

emit deflate.rodata
emit prs.text
emit prs.text_fp
emit js.text
emit js.text_fp
emit deflate.text
emit blit.text
emit blit.text_op
emit ttf.text
emit sdf.text
emit bd.text
emit icon.text
emit qoi.text
emit png.text
emit iproc.text
emit m3d.text
emit f57.text
emit mesh.text
emit mat.text
emit gltf.text

align 16
xmm_sentinels:
	qword 0x6001600260036004, 0x6005600660076008
	qword 0x7001700270037004, 0x7005700670077008
	qword 0x8001800280038004, 0x8005800680078008
	qword 0x9001900290039004, 0x9005900690079008
	qword 0xa001a002a003a004, 0xa005a006a007a008
	qword 0xb001b002b003b004, 0xb005b006b007b008
	qword 0xc001c002c003c004, 0xc005c006c007c008
	qword 0xd001d002d003d004, 0xd005d006d007d008
	qword 0xe001e002e003e004, 0xe005e006e007e008
	qword 0xf001f002f003f004, 0xf005f006f007f008

f_half: f32 0.5
f_one:  f32 1.0
f_two:  f32 2.0
vec_n:  f32 0.0, 1.0, 0.0
vec_v:  f32 0.0, 0.0, 1.0
vec_l:  f32 0.57735, 0.57735, 0.57735
vec_lc: f32 1.0, 1.0, 1.0
tri_bin: f32 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0
title_str: byte "WIN64", 0

align 4096
_text_end:

region bss, nobits, align=16
tmp_xmm_save: reserve u8[160]
surf:         reserve u8[48]
rect_op:      reserve u8[16]
fb:           reserve u32[256]
fb2:          reserve u32[256]
fb_big:       reserve u32[2048]
mask_a:       reserve u8[64]
mask_b:       reserve u8[64]
qoi_buf:      reserve u8[1024]
img_info:     reserve it.ImageInfo
img_ed:       reserve it.EncodeDesc
img_dd:       reserve it.DecodeDesc
out_len:      reserve u64
mat_a:        reserve f32[16]
mat_b:        reserve f32[16]
mat_c:        reserve f32[16]
mesh_vbuf:    reserve u8[4096]
mesh_ibuf:    reserve u32[1024]
pbr_mat:      reserve u8[128]
vec_out:      reserve f32[4]
gltf_scene:   reserve u8[12288]
gltf_verts:   reserve u8[256]
gltf_idx:     reserve u32[16]
gltf_nv_ni:   reserve u32[4]
adreno_out:   reserve u8[256]
disc_op:      reserve u8[32]
png_ed:       reserve it.EncodeDesc
png_dd:       reserve it.DecodeDesc
png_info:     reserve it.ImageInfo
png_buf:      reserve u8[1024]
png_sbuf:     reserve u8[16384]
_mem_end:
end
emit bss
EOF

"$SAPPHIRE" build --target win64_x64 "$TMP/test_gfx_win64_rt.asm" -o "$TMP/test_gfx_win64_rt"
chmod +x "$TMP/test_gfx_win64_rt"
run_x64 "$TMP/test_gfx_win64_rt"
echo "PASS: Native win64_x64 runtime execution passed all 13 groups with rdi/rsi/rbx/r15/xmm6..xmm15 sentinels intact and 0 #DE faults!"
echo "ALL STD/GFX WIN64 TESTS PASSED!"
