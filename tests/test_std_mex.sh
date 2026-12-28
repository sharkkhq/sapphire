#!/usr/bin/env bash
# tests/test_std_mex.sh — 6-ABI & Dual-Arch Verification of std/scene/mex{,_mat,_filter,_text}.asm
# Verifies:
#   1. 0-byte import guarantee & Layer 1 freestanding purity (0 syscalls, pin-safe) across all 6 ABIs
#   2. Strict 6-ABI contract, pin-safety, and formatting proofs (0 violations, 0 unproven, 0 findings)
#   3. Standalone C-ABI object library export (--emit obj) across all 6 ABIs (ELF64 / Mach-O 64 / COFF)
#   4. Full dual-arch (native sysv_x64 + qemu-aarch64) runtime test suite (4/4 suites, 100% MEX1/MATS parity)
set -euo pipefail
ulimit -c 0 2>/dev/null || true
source "$(dirname "$0")/test_common.sh"

TMP=$(mktemp -d /tmp/opencode/test_std_mex.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/scene/mex_mat.hydro
	std/scene/mex.hydro
	std/scene/mex_filter.hydro
	std/scene/mex_text.hydro
)
ALL_ABIS=(sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64)

echo "=== 1. Import-Only Zero-Byte & Layer 1 Freestanding Checks (All 6 ABIs) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/scene/mex_mat.hydro" as mmat
import "std/scene/mex.hydro" as mex
import "std/scene/mex_filter.hydro" as mflt
import "std/scene/mex_text.hydro" as mtxt
EOF

for abi in "${ALL_ABIS[@]}"; do
	./sapphire build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

for mod in "${MODULES[@]}"; do
	if sed 's://.*::' "$mod" | grep -qE '(^|[^a-zA-Z0-9_])(svc|syscall|sys_trap)([^a-zA-Z0-9_]|$)'; then
		echo "FAIL: $mod contains svc/syscall/sys_trap (must be Layer 1 freestanding)"
		exit 1
	fi
	if sed 's://.*::' "$mod" | grep -qE '\b(abi\.s5|r15|x28)\b'; then
		echo "FAIL: $mod touches abi.s5 / r15 / x28 (must be pin-safe)"
		exit 1
	fi
done
echo "PASS: All 4 MEX modules emit 0 bytes on import across all 6 ABIs, have 0 syscalls, and are pin-safe!"

echo "=== 2. 6-ABI Static Contract, Pin-Safety & Formatting Proofs ==="
for mod in "${MODULES[@]}"; do
	echo "--- Checking $mod ---"
	check_out=$(./sapphire check \
		--target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
		--check-unemitted --std-pin --pin-safe --fmt "$mod")
	printf '%s\n' "$check_out"

	for abi in "${ALL_ABIS[@]}"; do
		summary=$(printf '%s\n' "$check_out" | awk -v t="# target: $abi" '
			$0 == t { in_t = 1; next }
			/^# target: / { in_t = 0 }
			in_t && /^# check summary:/ { print }
		')
		if [ -z "$summary" ]; then
			echo "FAIL: missing check summary for $mod on $abi"
			exit 1
		fi
		if ! printf '%s\n' "$summary" | grep -qE '^# check summary: [1-9][0-9]* proven, 0 violated, 0 unproven, 0 findings$'; then
			echo "FAIL: unexpected check summary for $mod on $abi: $summary"
			exit 1
		fi
	done
done
echo "PASS: All 4 MEX modules PROVEN across all 6 ABIs with 0 violated, 0 unproven, 0 findings!"

echo "=== 3. Standalone C-ABI Object Library Export (--emit obj, All 6 ABIs) ==="
cat > "$TMP/mex_lib.asm" <<'EOF'
import "std/mem.hydro" as smem
import "std/hash/crc32c.hydro" as crc32c
import "std/crypto/blake3.hydro" as blake3
import "std/scene/mex_mat.hydro" as mmat
import "std/scene/mex.hydro" as mex
import "std/scene/mex_filter.hydro" as mflt
import "std/scene/mex_text.hydro" as mtxt

export mex_build_mexb, function
export mex_validate_mexb, function
export mex_find_section, function
export mex_lattice_encode_vpos, function
export mex_lattice_decode_pos, function
export mex_pack_qtangent32, function
export mex_unpack_qtangent32, function
export mex_quantize_skin4_compact, function
export mex_build_mats, function
export mex_validate_mats, function
export mex_filter_encode, function
export mex_filter_decode, function
export mex_text_compile_to_mexb, function
export mex_text_write_material, function

region text, exec, align=16
mex_build_mexb:
	do
		tail_invoke mex.mex_build_mexb
	end
mex_validate_mexb:
	do
		tail_invoke mex.mex_validate_mexb
	end
mex_find_section:
	do
		tail_invoke mex.mex_find_section
	end
mex_lattice_encode_vpos:
	do
		tail_invoke mex.mex_lattice_encode_vpos
	end
mex_lattice_decode_pos:
	do
		tail_invoke mex.mex_lattice_decode_pos
	end
mex_pack_qtangent32:
	do
		tail_invoke mex.mex_pack_qtangent32
	end
mex_unpack_qtangent32:
	do
		tail_invoke mex.mex_unpack_qtangent32
	end
mex_quantize_skin4_compact:
	do
		tail_invoke mex.mex_quantize_skin4_compact
	end
mex_build_mats:
	do
		tail_invoke mmat.mex_build_mats
	end
mex_validate_mats:
	do
		tail_invoke mmat.mex_validate_mats
	end
mex_filter_encode:
	do
		tail_invoke mflt.mex_filter_encode
	end
mex_filter_decode:
	do
		tail_invoke mflt.mex_filter_decode
	end
mex_text_compile_to_mexb:
	do
		tail_invoke mtxt.mex_text_compile_to_mexb
	end
mex_text_write_material:
	do
		tail_invoke mtxt.mex_text_write_material
	end

	emit smem.text
	emit crc32c.text
	emit blake3.text
	emit mmat.text
	emit mex.text
	emit mflt.text
	emit mtxt.text
	align 16
	emit crc32c.rodata
	emit mtxt.rodata
end
EOF

for abi in "${ALL_ABIS[@]}"; do
	case "$abi" in
		win64_*) ext="obj" ;;
		*)       ext="o"   ;;
	esac
	obj="$TMP/libmex_${abi}.${ext}"
	./sapphire build --emit obj --target "$abi" "$TMP/mex_lib.asm" -o "$obj"
	sz=$(wc -c < "$obj")
	ro="$TMP/readobj_${abi}.txt"
	llvm-readobj --file-header --sections --symbols "$obj" > "$ro"

	case "$abi" in
		sysv_x64)
			grep -q "Format: elf64-x86-64" "$ro" || { echo "FAIL: $abi not elf64-x86-64"; exit 1; }
			grep -q "Type: Relocatable" "$ro" || { echo "FAIL: $abi not Relocatable"; exit 1; }
			grep -q "Name: mex_validate_mexb" "$ro" || { echo "FAIL: $abi missing mex_validate_mexb"; exit 1; }
			grep -q "Name: mex_validate_mats" "$ro" || { echo "FAIL: $abi missing mex_validate_mats"; exit 1; }
			grep -q "Name: mex_filter_encode" "$ro" || { echo "FAIL: $abi missing mex_filter_encode"; exit 1; }
			grep -q "Name: mex_text_compile_to_mexb" "$ro" || { echo "FAIL: $abi missing mex_text_compile_to_mexb"; exit 1; }
			;;
		aapcs64)
			grep -q "Format: elf64-littleaarch64" "$ro" || { echo "FAIL: $abi not elf64-littleaarch64"; exit 1; }
			grep -q "Type: Relocatable" "$ro" || { echo "FAIL: $abi not Relocatable"; exit 1; }
			grep -q "Name: mex_validate_mexb" "$ro" || { echo "FAIL: $abi missing mex_validate_mexb"; exit 1; }
			grep -q "Name: mex_validate_mats" "$ro" || { echo "FAIL: $abi missing mex_validate_mats"; exit 1; }
			grep -q "Name: mex_filter_encode" "$ro" || { echo "FAIL: $abi missing mex_filter_encode"; exit 1; }
			grep -q "Name: mex_text_compile_to_mexb" "$ro" || { echo "FAIL: $abi missing mex_text_compile_to_mexb"; exit 1; }
			;;
		darwin_x64|darwin_a64)
			grep -q "Format: Mach-O" "$ro" || { echo "FAIL: $abi not Mach-O"; exit 1; }
			grep -q "FileType: Relocatable" "$ro" || { echo "FAIL: $abi not MH_OBJECT Relocatable"; exit 1; }
			grep -q "Name: _mex_validate_mexb" "$ro" || { echo "FAIL: $abi missing _mex_validate_mexb"; exit 1; }
			grep -q "Name: _mex_validate_mats" "$ro" || { echo "FAIL: $abi missing _mex_validate_mats"; exit 1; }
			grep -q "Name: _mex_filter_encode" "$ro" || { echo "FAIL: $abi missing _mex_filter_encode"; exit 1; }
			grep -q "Name: _mex_text_compile_to_mexb" "$ro" || { echo "FAIL: $abi missing _mex_text_compile_to_mexb"; exit 1; }
			;;
		win64_x64|win64_a64)
			grep -q "Format: COFF" "$ro" || { echo "FAIL: $abi not COFF"; exit 1; }
			grep -q "Name: .text" "$ro" || { echo "FAIL: $abi missing .text"; exit 1; }
			grep -q "Name: mex_validate_mexb" "$ro" || { echo "FAIL: $abi missing mex_validate_mexb"; exit 1; }
			grep -q "Name: mex_validate_mats" "$ro" || { echo "FAIL: $abi missing mex_validate_mats"; exit 1; }
			grep -q "Name: mex_filter_encode" "$ro" || { echo "FAIL: $abi missing mex_filter_encode"; exit 1; }
			grep -q "Name: mex_text_compile_to_mexb" "$ro" || { echo "FAIL: $abi missing mex_text_compile_to_mexb"; exit 1; }
			;;
	esac
	echo "PASS: --emit obj $abi -> ${sz} bytes (verified with llvm-readobj)"
done

echo "=== 4. Dual-Arch Runtime Test Suite (Native sysv_x64 + QEMU aapcs64) ==="
cat > "$TMP/test_core.hydro" <<'HYDRO_EOF'
// Complete Verification & Adversarial Test Suite for std/scene/mex{,_mat,_filter,_text}.asm

module_version 1, 0, 0

import "std/mem.hydro" as smem
import "std/crypto/blake3.hydro" as blake3
import "std/scene/mex.hydro" as mex
import "std/scene/mex_mat.hydro" as mmat
import "std/scene/mex_filter.hydro" as mflt
import "std/scene/mex_text.hydro" as mtxt

region text

function cstr_len(s: *const u8): usize
    local n: usize = 0
    while s[n] ~= 0 do
        n += 1
    end
    return n
end

function reseal_mexb(buf: *u8, len: usize)
    local hdr: mex.MexHeader
    local _p: *u8 = smem.copy((&hdr) as *u8, buf, sizeof(mex.MexHeader))
    blake3.hash(((buf as usize) + 128) as *const u8, (hdr.file_bytes - 128) as usize, &hdr.payload_blake3[0], 32)
    hdr.header_crc32c = mex.mex_header_crc32c(&hdr)
    _p = smem.copy(buf, (&hdr) as *const u8, sizeof(mex.MexHeader))
end

// ============================================================================
// Test 1: Static Multi-Chunk 0-ULP Lattice Round-Trip + qtangent32 + mex_filter
// ============================================================================
export function test_static_multichunk_and_filter(arena: *u8, arena_sz: usize): i32
    if arena_sz < 65536 then return 1 end
    local _p: *u8 = 0 as *u8

    local chunks: [2]mex.MexVertexChunk
    _p = smem.zero((&chunks[0]) as *u8, sizeof(mex.MexVertexChunk) * 2)
    chunks[0].base_i32[0] = 0
    chunks[0].base_i32[1] = 0
    chunks[0].base_i32[2] = 0
    chunks[0].first_vertex = 0
    chunks[0].vertex_count = 3
    chunks[0].first_meshlet = 0
    chunks[0].meshlet_count = 1

    chunks[1].base_i32[0] = 65535
    chunks[1].base_i32[1] = 0
    chunks[1].base_i32[2] = 0
    chunks[1].first_vertex = 3
    chunks[1].vertex_count = 3
    chunks[1].first_meshlet = 1
    chunks[1].meshlet_count = 1

    local vpos: [6]mex.MexVpos
    local rc: i32 = mex.mex_lattice_encode_vpos(0, 0, 0, &chunks[0], 0x00FF, &vpos[0])
    if rc ~= mex.MEX_OK then return 2 end
    rc = mex.mex_lattice_encode_vpos(65535, 123, 45, &chunks[0], 0x00FF, &vpos[1])
    if rc ~= mex.MEX_OK then return 3 end
    rc = mex.mex_lattice_encode_vpos(32768, 500, 10, &chunks[0], 0x00FF, &vpos[2])
    if rc ~= mex.MEX_OK then return 4 end

    rc = mex.mex_lattice_encode_vpos(65535, 123, 45, &chunks[1], 0x00FF, &vpos[3])
    if rc ~= mex.MEX_OK then return 5 end
    rc = mex.mex_lattice_encode_vpos(65600, 200, 45, &chunks[1], 0x00FF, &vpos[4])
    if rc ~= mex.MEX_OK then return 6 end
    rc = mex.mex_lattice_encode_vpos(65700, 123, 90, &chunks[1], 0x00FF, &vpos[5])
    if rc ~= mex.MEX_OK then return 7 end

    local exps: [4]i32
    exps[0] = -63
    exps[1] = -14
    exps[2] = 0
    exps[3] = 40
    local ei: u32 = 0
    while ei < 4 do
        local sc, sc_rc = mex.mex_grid_scale_f32(exps[ei])
        if sc_rc ~= mex.MEX_OK then return 8 end
        local p0: mex.MexDecodedPos
        local p1: mex.MexDecodedPos
        if mex.mex_lattice_decode_pos(&chunks[0], &vpos[1], sc, &p0) ~= mex.MEX_OK then return 9 end
        if mex.mex_lattice_decode_pos(&chunks[1], &vpos[3], sc, &p1) ~= mex.MEX_OK then return 10 end
        if mex.mex_f32_to_bits(p0.x) ~= mex.mex_f32_to_bits(p1.x) then return 11 end
        if mex.mex_f32_to_bits(p0.y) ~= mex.mex_f32_to_bits(p1.y) then return 12 end
        if mex.mex_f32_to_bits(p0.z) ~= mex.mex_f32_to_bits(p1.z) then return 13 end
        ei += 1
    end

    local qt: u32 = mex.mex_pack_qtangent32(0.1, -0.2, 0.3, 0.92736, -1.0)
    local qf: mex.MexQuatFrame
    mex.mex_unpack_qtangent32(qt, &qf)
    if qf.b_sign ~= -1.0 then return 14 end
    local qlen2: f32 = qf.qx * qf.qx + qf.qy * qf.qy + qf.qz * qf.qz + qf.qw * qf.qw
    if qlen2 < 0.99 or qlen2 > 1.01 then return 15 end

    local vattr: [6]mex.MexVattr
    local i: u32 = 0
    while i < 6 do
        vattr[i].qtangent32 = qt
        vattr[i].uv0_f16x2 = 0x3C003C00
        i += 1
    end

    local mverts: [6]u16
    mverts[0] = 0
    mverts[1] = 1
    mverts[2] = 2
    mverts[3] = 0
    mverts[4] = 1
    mverts[5] = 2

    local mtris: [8]u8
    mtris[0] = 0
    mtris[1] = 1
    mtris[2] = 2
    mtris[3] = 0
    mtris[4] = 0
    mtris[5] = 1
    mtris[6] = 2
    mtris[7] = 0

    local mdesc: [2]mex.MexMeshletDesc
    _p = smem.zero((&mdesc[0]) as *u8, sizeof(mex.MexMeshletDesc) * 2)
    mdesc[0].bound_radius = 1.0
    mdesc[0].chunk_and_mat = 0
    mdesc[0].counts_flags_lod = 3 | (1 << 8) | (mex.MEX_MLT_F_STATIC_CONE_VALID << 16)
    mdesc[1].bound_radius = 1.0
    mdesc[1].mverts_byte_off = 6
    mdesc[1].mtris_byte_off = 4
    mdesc[1].chunk_and_mat = 1
    mdesc[1].counts_flags_lod = 3 | (1 << 8) | (mex.MEX_MLT_F_STATIC_CONE_VALID << 16)

    local mcones: [2]mex.MexMeshletCone
    mcones[0].packed_cone = 0x7F007F00
    mcones[1].packed_cone = 0x7F007F00

    local flt_enc: [64]u8
    local flt_dec: [64]u8
    local n1, e1 = mflt.mex_filter_encode(mex.MEX_SEC_VPOS, (&vpos[0]) as *const u8, sizeof(mex.MexVpos) * 6, &flt_enc[0], 64)
    if e1 ~= mex.MEX_OK or n1 ~= 48 then return 16 end
    local n2, e2 = mflt.mex_filter_decode(mex.MEX_SEC_VPOS, &flt_enc[0], n1, &flt_dec[0], 64)
    if e2 ~= mex.MEX_OK or n2 ~= 48 or not smem.eq((&vpos[0]) as *const u8, &flt_dec[0], 48) then return 17 end

    local n3, e3 = mflt.mex_filter_encode(mex.MEX_SEC_VATTR, (&vattr[0]) as *const u8, 48, &flt_enc[0], 64)
    if e3 ~= mex.MEX_OK then return 18 end
    local n4, e4 = mflt.mex_filter_decode(mex.MEX_SEC_VATTR, &flt_enc[0], n3, &flt_dec[0], 64)
    if e4 ~= mex.MEX_OK or not smem.eq((&vattr[0]) as *const u8, &flt_dec[0], 48) then return 19 end

    local n5, e5 = mflt.mex_filter_encode(mex.MEX_SEC_MVERTS, (&mverts[0]) as *const u8, 12, &flt_enc[0], 64)
    if e5 ~= mex.MEX_OK then return 20 end
    local n6, e6 = mflt.mex_filter_decode(mex.MEX_SEC_MVERTS, &flt_enc[0], n5, &flt_dec[0], 64)
    if e6 ~= mex.MEX_OK or not smem.eq((&mverts[0]) as *const u8, &flt_dec[0], 12) then return 21 end

    local n7, e7 = mflt.mex_filter_encode(mex.MEX_SEC_MTRIS, &mtris[0], 8, &flt_enc[0], 64)
    if e7 ~= mex.MEX_OK then return 22 end
    local n8, e8 = mflt.mex_filter_decode(mex.MEX_SEC_MTRIS, &flt_enc[0], n7, &flt_dec[0], 64)
    if e8 ~= mex.MEX_OK or not smem.eq(&mtris[0], &flt_dec[0], 8) then return 23 end

    local opts: mex.MexBuildOpts
    _p = smem.zero((&opts) as *u8, sizeof(mex.MexBuildOpts))
    opts.kind = mex.MEX_KIND_MESH
    opts.page_shift = 0
    opts.grid_exp = -14
    opts.flags = mex.MEX_HDR_F_STATIC_MESH
    opts.static_conservative_radius = 10.0
    opts.vertex_count = 6
    opts.meshlet_count = 2
    opts.vchunk_count = 2

    local secs: [7]mex.MexBuildSection
    secs[0].kind = mex.MEX_SEC_VCHUNKS
    secs[0].flags = mex.MEX_SEC_F_GPU_UPLOAD
    secs[0].data = (&chunks[0]) as *const u8
    secs[0].byte_len = 64
    secs[0].elem_count = 2
    secs[0].elem_stride = 32

    secs[1].kind = mex.MEX_SEC_VPOS
    secs[1].flags = mex.MEX_SEC_F_GPU_UPLOAD
    secs[1].data = (&vpos[0]) as *const u8
    secs[1].byte_len = 48
    secs[1].elem_count = 6
    secs[1].elem_stride = 8

    secs[2].kind = mex.MEX_SEC_VATTR
    secs[2].flags = mex.MEX_SEC_F_GPU_UPLOAD
    secs[2].data = (&vattr[0]) as *const u8
    secs[2].byte_len = 48
    secs[2].elem_count = 6
    secs[2].elem_stride = 8

    secs[3].kind = mex.MEX_SEC_MVERTS
    secs[3].flags = mex.MEX_SEC_F_GPU_UPLOAD
    secs[3].data = (&mverts[0]) as *const u8
    secs[3].byte_len = 12
    secs[3].elem_count = 6
    secs[3].elem_stride = 2

    secs[4].kind = mex.MEX_SEC_MTRIS
    secs[4].flags = mex.MEX_SEC_F_GPU_UPLOAD
    secs[4].data = &mtris[0]
    secs[4].byte_len = 8
    secs[4].elem_count = 8
    secs[4].elem_stride = 1

    secs[5].kind = mex.MEX_SEC_MDESC
    secs[5].flags = mex.MEX_SEC_F_GPU_UPLOAD
    secs[5].data = (&mdesc[0]) as *const u8
    secs[5].byte_len = 64
    secs[5].elem_count = 2
    secs[5].elem_stride = 32

    secs[6].kind = mex.MEX_SEC_MCONES
    secs[6].flags = mex.MEX_SEC_F_GPU_UPLOAD
    secs[6].data = (&mcones[0]) as *const u8
    secs[6].byte_len = 8
    secs[6].elem_count = 2
    secs[6].elem_stride = 4

    local out_sz, b_rc = mex.mex_build_mexb(&opts, &secs[0], 7, arena, 32768)
    if b_rc ~= mex.MEX_OK or out_sz == 0 then return 24 end

    local scratch: *u8 = ((arena as usize) + 32768) as *u8
    if mex.mex_validate_mexb(arena, out_sz, scratch, 32768) ~= mex.MEX_OK then return 25 end
    return 0
end

// ============================================================================
// Test 2: Skinned + Morphed Rig/Clip Round-Trip, Hamilton Quantization & Seam-Twins
// ============================================================================
export function test_skinned_morphed_seam_twins(arena: *u8, arena_sz: usize): i32
    if arena_sz < 65536 then return 100 end
    local _p: *u8 = 0 as *u8

    local j_a: [4]u16
    local w_a: [4]f32
    j_a[0] = 7
    j_a[1] = 3
    j_a[2] = 9
    j_a[3] = 0
    w_a[0] = 0.5
    w_a[1] = 0.5
    w_a[2] = 0.0
    w_a[3] = 0.0

    local j_b: [4]u16
    local w_b: [4]f32
    j_b[0] = 3
    j_b[1] = 7
    j_b[2] = 0
    j_b[3] = 12
    w_b[0] = 0.5
    w_b[1] = 0.5
    w_b[2] = 0.0
    w_b[3] = 0.0

    local sk_a: mex.MexSkin4Compact
    local sk_b: mex.MexSkin4Compact
    if mex.mex_quantize_skin4_compact(&j_a[0], &w_a[0], &sk_a) ~= mex.MEX_OK then return 101 end
    if mex.mex_quantize_skin4_compact(&j_b[0], &w_b[0], &sk_b) ~= mex.MEX_OK then return 102 end
    if sk_a.joints_u8x4 ~= sk_b.joints_u8x4 or sk_a.weights_u8x4 ~= sk_b.weights_u8x4 then return 103 end

    local sum255: u32 = (sk_a.weights_u8x4 & 0xFF) + ((sk_a.weights_u8x4 >> 8) & 0xFF) + ((sk_a.weights_u8x4 >> 16) & 0xFF) + ((sk_a.weights_u8x4 >> 24) & 0xFF)
    if sum255 ~= 255 then return 104 end
    if (sk_a.joints_u8x4 & 0xFF) ~= 3 then return 105 end

    local j_w: [4]u16
    local w_w: [4]f32
    j_w[0] = 500
    j_w[1] = 200
    j_w[2] = 300
    j_w[3] = 0
    w_w[0] = 0.33333334
    w_w[1] = 0.33333334
    w_w[2] = 0.33333334
    w_w[3] = 0.0
    local sk_w: mex.MexSkin4Wide
    if mex.mex_quantize_skin4_wide(&j_w[0], &w_w[0], &sk_w) ~= mex.MEX_OK then return 106 end
    local sum65535: u32 = (sk_w.weights_01 & 0xFFFF) + (sk_w.weights_01 >> 16) + (sk_w.weights_23 & 0xFFFF) + (sk_w.weights_23 >> 16)
    if sum65535 ~= 65535 then return 107 end

    local chunk: mex.MexVertexChunk
    _p = smem.zero((&chunk) as *u8, sizeof(mex.MexVertexChunk))
    chunk.vertex_count = 3
    chunk.meshlet_count = 1

    local vpos: [3]mex.MexVpos
    if mex.mex_lattice_encode_vpos(100, 200, 300, &chunk, 0x01FF, &vpos[0]) ~= mex.MEX_OK then return 108 end
    if mex.mex_lattice_encode_vpos(100, 200, 300, &chunk, 0x01FF, &vpos[1]) ~= mex.MEX_OK then return 109 end
    if mex.mex_lattice_encode_vpos(500, 600, 700, &chunk, 0x00FF, &vpos[2]) ~= mex.MEX_OK then return 110 end

    local vskin: [3]mex.MexSkin4Compact
    _p = smem.copy((&vskin[0]) as *u8, (&sk_a) as *const u8, sizeof(mex.MexSkin4Compact))
    _p = smem.copy((&vskin[1]) as *u8, (&sk_b) as *const u8, sizeof(mex.MexSkin4Compact))
    _p = smem.copy((&vskin[2]) as *u8, (&sk_a) as *const u8, sizeof(mex.MexSkin4Compact))

    local vmorph: [2]mex.MexMorphDelta
    vmorph[0].vertex_and_target = 0 | (0 << 16)
    vmorph[0].dxy_s16x2 = 0x00100020
    vmorph[0].dz_dn_s16x2 = 0x00000030
    vmorph[1].vertex_and_target = 1 | (0 << 16)
    vmorph[1].dxy_s16x2 = 0x00100020
    vmorph[1].dz_dn_s16x2 = 0x00000030

    local bones: [8]mex.MexBone
    _p = smem.zero((&bones[0]) as *u8, sizeof(mex.MexBone) * 8)
    local bi: u32 = 0
    while bi < 8 do
        bones[bi].name_hash = bi + 1
        bones[bi].parent_idx = (bi as i32) - 1
        bones[bi].bind_q[3] = 1.0
        bi += 1
    end

    local clip: mex.MexClipHeader
    _p = smem.zero((&clip) as *u8, sizeof(mex.MexClipHeader))
    clip.name_hash = 42
    clip.duration_sec = 1.0
    clip.sample_rate_hz = 30.0

    local opts: mex.MexBuildOpts
    _p = smem.zero((&opts) as *u8, sizeof(mex.MexBuildOpts))
    opts.kind = mex.MEX_KIND_ASSET
    opts.page_shift = 0
    opts.grid_exp = -14
    opts.flags = mex.MEX_HDR_F_SKINNED | mex.MEX_HDR_F_MORPHED
    opts.max_morph_disp_m = 0.05
    opts.vertex_count = 3
    opts.bone_count = 8
    opts.clip_count = 1
    opts.vchunk_count = 1

    local secs: [6]mex.MexBuildSection
    secs[0].kind = mex.MEX_SEC_VCHUNKS
    secs[0].flags = mex.MEX_SEC_F_GPU_UPLOAD
    secs[0].data = (&chunk) as *const u8
    secs[0].byte_len = 32
    secs[0].elem_count = 1
    secs[0].elem_stride = 32

    secs[1].kind = mex.MEX_SEC_VPOS
    secs[1].flags = mex.MEX_SEC_F_GPU_UPLOAD
    secs[1].data = (&vpos[0]) as *const u8
    secs[1].byte_len = 24
    secs[1].elem_count = 3
    secs[1].elem_stride = 8

    secs[2].kind = mex.MEX_SEC_VSKIN
    secs[2].flags = mex.MEX_SEC_F_GPU_UPLOAD | mex.MEX_SEC_F_SKIN_4COMPACT
    secs[2].data = (&vskin[0]) as *const u8
    secs[2].byte_len = 24
    secs[2].elem_count = 3
    secs[2].elem_stride = 8

    secs[3].kind = mex.MEX_SEC_VMORPH
    secs[3].flags = mex.MEX_SEC_F_GPU_UPLOAD
    secs[3].data = (&vmorph[0]) as *const u8
    secs[3].byte_len = 24
    secs[3].elem_count = 2
    secs[3].elem_stride = 12

    secs[4].kind = mex.MEX_SEC_SKEL
    secs[4].flags = 0
    secs[4].data = (&bones[0]) as *const u8
    secs[4].byte_len = 512
    secs[4].elem_count = 8
    secs[4].elem_stride = 64

    secs[5].kind = mex.MEX_SEC_CLIPS
    secs[5].flags = 0
    secs[5].data = (&clip) as *const u8
    secs[5].byte_len = 48
    secs[5].elem_count = 1
    secs[5].elem_stride = 48

    local out_sz, b_rc = mex.mex_build_mexb(&opts, &secs[0], 6, arena, 32768)
    if b_rc ~= mex.MEX_OK then return 111 end

    local scratch: *u8 = ((arena as usize) + 32768) as *u8
    if mex.mex_validate_mexb(arena, out_sz, scratch, 32768) ~= mex.MEX_OK then return 112 end

    local j_m: [4]u16
    local w_m: [4]f32
    j_m[0] = 3
    j_m[1] = 7
    j_m[2] = 0
    j_m[3] = 0
    w_m[0] = 0.6
    w_m[1] = 0.4
    w_m[2] = 0.0
    w_m[3] = 0.0
    if mex.mex_quantize_skin4_compact(&j_m[0], &w_m[0], &vskin[1]) ~= mex.MEX_OK then return 113 end
    local out_sz2, b_rc2 = mex.mex_build_mexb(&opts, &secs[0], 6, arena, 32768)
    if b_rc2 ~= mex.MEX_OK then return 113 end
    if mex.mex_validate_mexb(arena, out_sz2, scratch, 32768) ~= mex.MEX_ERR_INVAL then return 114 end

    if mex.mex_lattice_encode_vpos(100, 200, 300, &chunk, 0x03FF, &vpos[1]) ~= mex.MEX_OK then return 115 end
    local out_sz3, b_rc3 = mex.mex_build_mexb(&opts, &secs[0], 6, arena, 32768)
    if b_rc3 ~= mex.MEX_OK then return 116 end
    if mex.mex_validate_mexb(arena, out_sz3, scratch, 32768) ~= mex.MEX_OK then return 117 end

    return test_skel_ext_roundtrip(arena, scratch)
end

function test_skel_ext_roundtrip(arena: *u8, scratch: *u8): i32
    local _p: *u8 = 0 as *u8

    local chunk: mex.MexVertexChunk
    _p = smem.zero((&chunk) as *u8, sizeof(mex.MexVertexChunk))
    chunk.vertex_count = 3
    chunk.meshlet_count = 1

    local vpos: [3]mex.MexVpos
    if mex.mex_lattice_encode_vpos(100, 200, 300, &chunk, 0x00FF, &vpos[0]) ~= mex.MEX_OK then return 118 end
    if mex.mex_lattice_encode_vpos(200, 300, 400, &chunk, 0x00FF, &vpos[1]) ~= mex.MEX_OK then return 118 end
    if mex.mex_lattice_encode_vpos(500, 600, 700, &chunk, 0x00FF, &vpos[2]) ~= mex.MEX_OK then return 118 end

    local ebones: [4]mex.MexBone
    _p = smem.zero((&ebones[0]) as *u8, sizeof(mex.MexBone) * 4)
    local ebi: u32 = 0
    while ebi < 4 do
        ebones[ebi].parent_idx = (ebi as i32) - 1
        ebones[ebi].bind_q[3] = 1.0
        ebones[ebi].bind_s[0] = 1.0
        ebones[ebi].bind_s[1] = 1.0
        ebones[ebi].bind_s[2] = 1.0
        ebi += 1
    end

    local eibms: [64]f32
    _p = smem.zero((&eibms[0]) as *u8, 64 * 4)
    ebi = 0
    while ebi < 4 do
        local base_m: u32 = ebi * 16
        eibms[base_m + 0]  = 1.0 + (ebi as f32) * 0.25
        eibms[base_m + 5]  = 1.0 - (ebi as f32) * 0.125
        eibms[base_m + 10] = 1.0
        eibms[base_m + 12] = -0.5 * ((ebi + 1) as f32)
        eibms[base_m + 13] = 0.75 * (ebi as f32)
        eibms[base_m + 14] = 0.125 * ((ebi + 2) as f32)
        eibms[base_m + 15] = 1.0
        ebi += 1
    end

    local enames: [128]u8
    _p = smem.zero(&enames[0], 128)
    _p = smem.copy(&enames[0],  "pelvis", 6)
    _p = smem.copy(&enames[32], "spine_01", 8)
    _p = smem.copy(&enames[64], "weaponrootright", 15)
    _p = smem.copy(&enames[96], "head", 4)

    local skel_inp: mex.MexSkelExtInput
    skel_inp.bones = &ebones[0]
    skel_inp.ibms_f32 = &eibms[0]
    skel_inp.names_flat = &enames[0]
    skel_inp.name_stride = 32
    skel_inp.bone_count = 4
    skel_inp.pad0 = 0

    local skel_ext_buf: [1024]u8
    local skel_ext_sz, skel_ext_rc = mex.mex_skel_build_extended(&skel_inp, &skel_ext_buf[0], 1024)
    if skel_ext_rc ~= mex.MEX_OK or skel_ext_sz ~= (4 * 128 + 7 + 9 + 16 + 5) then return 118 end

    local ej: [4]u16
    local ew: [4]f32
    ej[0] = 0
    ej[1] = 2
    ej[2] = 0
    ej[3] = 0
    ew[0] = 0.75
    ew[1] = 0.25
    ew[2] = 0.0
    ew[3] = 0.0
    local esk: mex.MexSkin4Compact
    if mex.mex_quantize_skin4_compact(&ej[0], &ew[0], &esk) ~= mex.MEX_OK then return 119 end
    local vskin: [3]mex.MexSkin4Compact
    _p = smem.copy((&vskin[0]) as *u8, (&esk) as *const u8, sizeof(mex.MexSkin4Compact))
    _p = smem.copy((&vskin[1]) as *u8, (&esk) as *const u8, sizeof(mex.MexSkin4Compact))
    _p = smem.copy((&vskin[2]) as *u8, (&esk) as *const u8, sizeof(mex.MexSkin4Compact))

    local eopts: mex.MexBuildOpts
    _p = smem.zero((&eopts) as *u8, sizeof(mex.MexBuildOpts))
    eopts.kind = mex.MEX_KIND_ASSET
    eopts.page_shift = 0
    eopts.grid_exp = -14
    eopts.flags = mex.MEX_HDR_F_SKINNED
    eopts.vertex_count = 3
    eopts.bone_count = 4
    eopts.vchunk_count = 1

    local esecs: [4]mex.MexBuildSection
    esecs[0].kind = mex.MEX_SEC_VCHUNKS
    esecs[0].flags = mex.MEX_SEC_F_GPU_UPLOAD
    esecs[0].data = (&chunk) as *const u8
    esecs[0].byte_len = 32
    esecs[0].elem_count = 1
    esecs[0].elem_stride = 32

    esecs[1].kind = mex.MEX_SEC_VPOS
    esecs[1].flags = mex.MEX_SEC_F_GPU_UPLOAD
    esecs[1].data = (&vpos[0]) as *const u8
    esecs[1].byte_len = 24
    esecs[1].elem_count = 3
    esecs[1].elem_stride = 8

    esecs[2].kind = mex.MEX_SEC_VSKIN
    esecs[2].flags = mex.MEX_SEC_F_GPU_UPLOAD | mex.MEX_SEC_F_SKIN_4COMPACT
    esecs[2].data = (&vskin[0]) as *const u8
    esecs[2].byte_len = 24
    esecs[2].elem_count = 3
    esecs[2].elem_stride = 8

    esecs[3].kind = mex.MEX_SEC_SKEL
    esecs[3].flags = mex.MEX_SEC_F_SKEL_HAS_IBMS_NAMES
    esecs[3].data = &skel_ext_buf[0]
    esecs[3].byte_len = skel_ext_sz as u64
    esecs[3].elem_count = 4
    esecs[3].elem_stride = 64

    local out_sz4, b_rc4 = mex.mex_build_mexb(&eopts, &esecs[0], 4, arena, 32768)
    if b_rc4 ~= mex.MEX_OK then return 120 end
    if mex.mex_validate_mexb(arena, out_sz4, scratch, 32768) ~= mex.MEX_OK then return 121 end

    local sk_desc: mex.MexSectionDesc
    if mex.mex_find_section(arena, out_sz4, mex.MEX_SEC_SKEL, &sk_desc) ~= mex.MEX_OK then return 122 end
    local sk_ptr: *const u8 = ((arena as usize) + (sk_desc.byte_off as usize)) as *const u8

    ebi = 0
    while ebi < 4 do
        local got_ibm: [16]f32
        if mex.mex_skel_read_ibm(sk_ptr, &sk_desc, ebi, &got_ibm[0]) ~= mex.MEX_OK then
            return 123
        end
        local k: u32 = 0
        while k < 16 do
            if mex.mex_f32_to_bits(got_ibm[k]) ~= mex.mex_f32_to_bits(eibms[ebi * 16 + k]) then
                return 124
            end
            k += 1
        end

        local got_name: [32]u8
        local nlen, nrc = mex.mex_skel_read_name(sk_ptr, &sk_desc, ebi, &got_name[0], 32)
        if nrc ~= mex.MEX_OK or got_name[nlen] ~= 0 then return 125 end
        local exp_slot: *const u8 = &enames[(ebi as usize) * 32]
        local exp_len: usize = cstr_len(exp_slot)
        if nlen ~= exp_len or not smem.eq(&got_name[0], exp_slot, exp_len) then return 126 end

        local b_chk: mex.MexBone
        _p = smem.copy((&b_chk) as *u8, ((sk_ptr as usize) + (ebi as usize) * sizeof(mex.MexBone)) as *const u8, sizeof(mex.MexBone))
        if b_chk.name_hash ~= mex.mex_bone_name_hash(&got_name[0], nlen) then return 127 end
        ebi += 1
    end

    local dummy_ibm: [16]f32
    if mex.mex_skel_read_ibm(sk_ptr, &sk_desc, 4, &dummy_ibm[0]) ~= mex.MEX_ERR_RANGE then return 128 end
    local tiny_name: [4]u8
    local _tn0, tn_rc = mex.mex_skel_read_name(sk_ptr, &sk_desc, 2, &tiny_name[0], 4)
    if tn_rc ~= mex.MEX_ERR_NOSPACE then return 129 end

    return 0
end

// ============================================================================
// Test 3: .mex Text -> MEX_KIND_MAT & MEX_KIND_ASSET -> Unaligned +3 Round-Trip
// ============================================================================
export function test_text_and_unaligned_roundtrip(arena: *u8, arena_sz: usize): i32
    if arena_sz < 327680 then return 200 end
    local _p: *u8 = 0 as *u8

    local scratch: *u8 = arena
    local mexb_buf: *u8 = ((arena as usize) + 262144) as *u8
    local unaligned_buf: *u8 = ((arena as usize) + 278528 + 3) as *u8

    local mat_src: *const u8 = "mex 1\nunits m\ncoords y-up right-handed\n\nref steel_alb blake3:d4735e3a265e16eee03f59718b9b5d03019c07d8b6c51f90da3a666eec13ab35 hint \"tex/steel_alb.tex\"\nmaterial plate_steel\n    pipeline pbr_opaque\n    base_color 0.72 0.74 0.78 1\n    roughness 0.35\n    metallic 0.92\n    albedo_tex @steel_alb\n    flags two_sided\nend\n"
    local mat_len: usize = cstr_len(mat_src)
    local sz1, rc1 = mtxt.mex_text_compile_to_mexb(mat_src, mat_len, scratch, 262144, mexb_buf, 16384)
    if rc1 ~= mex.MEX_OK or sz1 < 128 then return 201 end

    _p = smem.copy(unaligned_buf, mexb_buf, sz1)
    if mex.mex_validate_mexb(unaligned_buf, sz1, scratch, 16384) ~= mex.MEX_OK then return 202 end

    local hdr: mex.MexHeader
    _p = smem.copy((&hdr) as *u8, unaligned_buf, sizeof(mex.MexHeader))
    if hdr.kind ~= mex.MEX_KIND_MAT then return 203 end

    local mats_sec: mex.MexSectionDesc
    if mex.mex_find_section(unaligned_buf, sz1, mex.MEX_SEC_MATS, &mats_sec) ~= mex.MEX_OK then return 204 end
    local mats_ptr: *const u8 = ((unaligned_buf as usize) + (mats_sec.byte_off as usize)) as *const u8
    if mmat.mex_validate_mats(mats_ptr, mats_sec.byte_len as usize) ~= mex.MEX_OK then return 205 end

    local mp: mmat.MexMaterialParams
    mmat.mex_mat_params_default(&mp)
    mp.base_color_factor[0] = -0.0
    mp.emissive_factor_and_ior[0] = 0.5
    mp.roughness_factor = 0.25
    mp.metallic_factor = 0.75
    mp.clearcoat_factor = 0.5
    mp.clearcoat_roughness = 0.12
    mp.material_flags = mmat.MEX_MAT_F_DOUBLE_SIDED | mmat.MEX_MAT_F_CLEARCOAT
    local txt_out: [512]u8
    local tlen, wrc = mtxt.mex_text_write_material("gold", 4, &mp, &txt_out[0], 512)
    if wrc ~= mex.MEX_OK or tlen == 0 then return 206 end
    local sz_w, rc_w = mtxt.mex_text_compile_to_mexb(&txt_out[0], tlen, scratch, 262144, mexb_buf, 16384)
    if rc_w ~= mex.MEX_OK then return 207 end
    if mex.mex_validate_mexb(mexb_buf, sz_w, scratch, 16384) ~= mex.MEX_OK then return 208 end

    local _bad_n, bad_wrc = mtxt.mex_text_write_material("bad name", 8, &mp, &txt_out[0], 512)
    if bad_wrc ~= mex.MEX_ERR_SYNTAX then return 212 end

    local asset_src: *const u8 = "mex 1\nunits cm\ncoords y-up right-handed\n\nmaterial clay\n    base_color 0.8 0.5 0.4 1\n    roughness 0.6\n    metallic 0\nend\n\nmesh tri_prop\n    v 0 0 0 0 1 0 0 0\n    v 100 0 0 0 1 0 1 0\n    v 0 100 0 0 1 0 0 1\n    tri 0 1 2\nend\n"
    local asset_len: usize = cstr_len(asset_src)
    local sz2, rc2 = mtxt.mex_text_compile_to_mexb(asset_src, asset_len, scratch, 262144, mexb_buf, 16384)
    if rc2 ~= mex.MEX_OK or sz2 < 128 then return 209 end

    _p = smem.copy(unaligned_buf, mexb_buf, sz2)
    if mex.mex_validate_mexb(unaligned_buf, sz2, scratch, 16384) ~= mex.MEX_OK then return 210 end
    _p = smem.copy((&hdr) as *u8, unaligned_buf, sizeof(mex.MexHeader))
    if hdr.kind ~= mex.MEX_KIND_ASSET or hdr.vertex_count ~= 3 then return 211 end

    return 0
end

// ============================================================================
// Test 4: Full Adversarial Matrix + Audit Regression Proofs
// ============================================================================
export function test_adversarial_matrix(arena: *u8, arena_sz: usize): i32
    if arena_sz < 458752 then return 300 end
    local _p: *u8 = 0 as *u8

    local scratch: *u8 = arena
    local bin_buf: *u8 = ((arena as usize) + 262144) as *u8
    local gen_buf: *u8 = ((arena as usize) + 278528) as *u8

    local cone: mex.MexMeshletCone
    cone.packed_cone = 0x7F007F00
    local opts: mex.MexBuildOpts
    _p = smem.zero((&opts) as *u8, sizeof(mex.MexBuildOpts))
    opts.kind = mex.MEX_KIND_MESH
    opts.page_shift = 0
    opts.grid_exp = -14
    opts.flags = mex.MEX_HDR_F_SKINNED
    local sec1: mex.MexBuildSection
    sec1.kind = mex.MEX_SEC_MCONES
    sec1.flags = mex.MEX_SEC_F_GPU_UPLOAD
    sec1.data = (&cone) as *const u8
    sec1.byte_len = 4
    sec1.elem_count = 1
    sec1.elem_stride = 4
    local sz, rc = mex.mex_build_mexb(&opts, &sec1, 1, bin_buf, 16384)
    if rc ~= mex.MEX_OK then return 301 end
    if mex.mex_validate_mexb(bin_buf, sz, scratch, 16384) ~= mex.MEX_ERR_INVAL then return 302 end

    local md: mex.MexMeshletDesc
    _p = smem.zero((&md) as *u8, sizeof(mex.MexMeshletDesc))
    md.bound_radius = 1.0
    md.counts_flags_lod = 3 | (1 << 8) | (mex.MEX_MLT_F_STATIC_CONE_VALID << 16)
    opts.meshlet_count = 1
    sec1.kind = mex.MEX_SEC_MDESC
    sec1.data = (&md) as *const u8
    sec1.byte_len = 32
    sec1.elem_count = 1
    sec1.elem_stride = 32
    local sz2, rc2 = mex.mex_build_mexb(&opts, &sec1, 1, bin_buf, 16384)
    if rc2 ~= mex.MEX_OK then return 303 end
    if mex.mex_validate_mexb(bin_buf, sz2, scratch, 16384) ~= mex.MEX_ERR_INVAL then return 304 end

    local bones: [2]mex.MexBone
    _p = smem.zero((&bones[0]) as *u8, sizeof(mex.MexBone) * 2)
    bones[0].parent_idx = -1
    bones[1].parent_idx = 1
    opts.flags = 0
    opts.meshlet_count = 0
    opts.bone_count = 2
    sec1.kind = mex.MEX_SEC_SKEL
    sec1.flags = 0
    sec1.data = (&bones[0]) as *const u8
    sec1.byte_len = 128
    sec1.elem_count = 2
    sec1.elem_stride = 64
    local sz3, rc3 = mex.mex_build_mexb(&opts, &sec1, 1, bin_buf, 16384)
    if rc3 ~= mex.MEX_OK then return 305 end
    if mex.mex_validate_mexb(bin_buf, sz3, scratch, 16384) ~= mex.MEX_ERR_INVAL then return 306 end

    local _sc0, r_lo = mex.mex_grid_scale_f32(-64)
    if r_lo ~= mex.MEX_ERR_INVAL then return 307 end
    local _sc1, r_hi = mex.mex_grid_scale_f32(41)
    if r_hi ~= mex.MEX_ERR_INVAL then return 308 end
    if mex.mex_verify_grid_scale(-14, 1.0) then return 309 end

    local mp: mmat.MexMaterialParams
    mmat.mex_mat_params_default(&mp)
    mp.roughness_factor = 0.0
    if mmat.mex_validate_material_params(&mp, 0) ~= mex.MEX_ERR_INVAL then return 310 end

    mmat.mex_mat_params_default(&mp)
    mp.base_color_factor[0] = mex.mex_bits_to_f32(0x7FC00000)
    if mmat.mex_validate_material_params(&mp, 0) ~= mex.MEX_ERR_INVAL then return 311 end

    mmat.mex_mat_params_default(&mp)
    mp.tex_bindless_idx[0] = 0xFF000001
    if mmat.mex_validate_material_params(&mp, 0) ~= mex.MEX_ERR_INVAL then return 312 end

    mmat.mex_mat_params_default(&mp)
    mp.material_flags = mmat.MEX_MAT_F_LAYER_BLEND | mmat.MEX_MAT_F_MODULATE2X
    if mmat.mex_validate_material_params(&mp, 0) ~= mex.MEX_OK then return 313 end

    local lb_slot: mmat.MexMaterialSlotDesc
    _p = smem.zero((&lb_slot) as *u8, sizeof(mmat.MexMaterialSlotDesc))
    lb_slot.cull_mode = 1
    lb_slot.color_write_mask = 0x0F
    lb_slot.depth_flags = 0x03
    local lb_mbi: mmat.MexMatsBuildInput
    _p = smem.zero((&lb_mbi) as *u8, sizeof(mmat.MexMatsBuildInput))
    lb_mbi.material_count = 1
    lb_mbi.slots = &lb_slot
    lb_mbi.params = &mp
    local lb_sz, lb_rc = mmat.mex_build_mats(&lb_mbi, bin_buf, 4096)
    if lb_rc ~= mex.MEX_OK then return 313 end
    if mmat.mex_validate_mats(bin_buf, lb_sz) ~= mex.MEX_OK then return 313 end

    mmat.mex_mat_params_default(&mp)
    mp.material_flags = 1 << 13
    if mmat.mex_validate_material_params(&mp, 0) ~= mex.MEX_ERR_INVAL then return 313 end

    local bom_txt: [48]u8
    bom_txt[0] = 0xEF
    bom_txt[1] = 0xBB
    bom_txt[2] = 0xBF
    _p = smem.copy(&bom_txt[3], "mex 1\nunits m\ncoords y-up right-handed\n", 39)
    local _b0, bom_rc = mtxt.mex_text_compile_to_mexb(&bom_txt[0], 42, scratch, 262144, bin_buf, 16384)
    if bom_rc ~= mex.MEX_ERR_SYNTAX then return 314 end

    local cr_txt: [48]u8
    _p = smem.copy(&cr_txt[0], "mex 1\nunits m\ncoords y-up right-handed\n", 39)
    cr_txt[5] = 13
    local _b1, cr_rc = mtxt.mex_text_compile_to_mexb(&cr_txt[0], 39, scratch, 262144, bin_buf, 16384)
    if cr_rc ~= mex.MEX_ERR_SYNTAX then return 315 end

    local gpos: usize = 0
    _p = smem.copy(gen_buf, "mex 1\nunits m\ncoords y-up right-handed\nmesh big\n", 48)
    gpos = 48
    local vi: u32 = 0
    while vi < 4096 do
        _p = smem.copy(((gen_buf as usize) + gpos) as *u8, "v 0 0 0 0 1 0 0 0\n", 18)
        gpos += 18
        vi += 1
    end
    _p = smem.copy(((gen_buf as usize) + gpos) as *u8, "end\n", 4)
    gpos += 4
    local _b2, lim_rc = mtxt.mex_text_compile_to_mexb(gen_buf, gpos, scratch, 262144, bin_buf, 16384)
    if lim_rc ~= mex.MEX_ERR_LIMIT then return 316 end

    local fwd_src: *const u8 = "mex 1\nunits m\ncoords y-up right-handed\nmaterial m\n    albedo_tex @missing\nend\n"
    local _b3, fwd_rc = mtxt.mex_text_compile_to_mexb(fwd_src, cstr_len(fwd_src), scratch, 262144, bin_buf, 16384)
    if fwd_rc ~= mex.MEX_ERR_INVAL then return 317 end

    local trav_src: *const u8 = "mex 1\nunits m\ncoords y-up right-handed\nref bad blake3:d4735e3a265e16eee03f59718b9b5d03019c07d8b6c51f90da3a666eec13ab35 hint \"../secret.tex\"\n"
    local _b4, trav_rc = mtxt.mex_text_compile_to_mexb(trav_src, cstr_len(trav_src), scratch, 262144, bin_buf, 16384)
    if trav_rc ~= mex.MEX_ERR_INVAL then return 318 end

    bones[1].parent_idx = 0
    local sz4, rc4 = mex.mex_build_mexb(&opts, &sec1, 1, bin_buf, 16384)
    if rc4 ~= mex.MEX_OK then return 319 end
    if mex.mex_validate_mexb(bin_buf, sz4, scratch, 16384) ~= mex.MEX_OK then return 320 end

    bin_buf[sz4 - 1] ^= 0xFF
    if mex.mex_validate_mexb(bin_buf, sz4, scratch, 16384) ~= mex.MEX_ERR_CORRUPT then return 321 end
    bin_buf[sz4 - 1] ^= 0xFF

    bin_buf[0x84] ^= 0x01
    if mex.mex_validate_mexb(bin_buf, sz4, scratch, 16384) ~= mex.MEX_ERR_CORRUPT then return 324 end
    bin_buf[0x84] ^= 0x01

    bin_buf[0x1C] ^= 0x01
    if mex.mex_validate_mexb(bin_buf, sz4, scratch, 16384) ~= mex.MEX_ERR_CORRUPT then return 322 end
    bin_buf[0x1C] ^= 0x01

    local hdr: mex.MexHeader
    _p = smem.copy((&hdr) as *u8, bin_buf, sizeof(mex.MexHeader))
    hdr.flags = 1 << 10
    _p = smem.copy(bin_buf, (&hdr) as *const u8, sizeof(mex.MexHeader))
    reseal_mexb(bin_buf, sz4)
    if mex.mex_validate_mexb(bin_buf, sz4, scratch, 16384) ~= mex.MEX_ERR_INVAL then return 323 end

    local c0: mex.MexVertexChunk
    _p = smem.zero((&c0) as *u8, sizeof(mex.MexVertexChunk))
    c0.vertex_count = 2
    local vp2: [2]mex.MexVpos
    _p = smem.zero((&vp2[0]) as *u8, sizeof(mex.MexVpos) * 2)
    local vm2: [2]mex.MexMorphDelta
    vm2[0].vertex_and_target = 0 | (0 << 16)
    vm2[0].dxy_s16x2 = 1
    vm2[0].dz_dn_s16x2 = 2
    vm2[1].vertex_and_target = 1 | (0 << 16)
    vm2[1].dxy_s16x2 = 1
    vm2[1].dz_dn_s16x2 = 2

    local mopts: mex.MexBuildOpts
    _p = smem.zero((&mopts) as *u8, sizeof(mex.MexBuildOpts))
    mopts.kind = mex.MEX_KIND_MESH
    mopts.grid_exp = -14
    mopts.flags = mex.MEX_HDR_F_MORPHED
    mopts.vertex_count = 2
    mopts.vchunk_count = 1
    local msecs: [3]mex.MexBuildSection
    msecs[0].kind = mex.MEX_SEC_VCHUNKS
    msecs[0].flags = mex.MEX_SEC_F_GPU_UPLOAD
    msecs[0].data = (&c0) as *const u8
    msecs[0].byte_len = 32
    msecs[0].elem_count = 1
    msecs[0].elem_stride = 32
    msecs[1].kind = mex.MEX_SEC_VPOS
    msecs[1].flags = mex.MEX_SEC_F_GPU_UPLOAD
    msecs[1].data = (&vp2[0]) as *const u8
    msecs[1].byte_len = 16
    msecs[1].elem_count = 2
    msecs[1].elem_stride = 8
    msecs[2].kind = mex.MEX_SEC_VMORPH
    msecs[2].flags = mex.MEX_SEC_F_GPU_UPLOAD
    msecs[2].data = (&vm2[0]) as *const u8
    msecs[2].byte_len = 24
    msecs[2].elem_count = 2
    msecs[2].elem_stride = 0
    local sz_m0, rc_m0 = mex.mex_build_mexb(&mopts, &msecs[0], 3, bin_buf, 16384)
    if rc_m0 ~= mex.MEX_OK then return 325 end
    if mex.mex_validate_mexb(bin_buf, sz_m0, scratch, 16384) ~= mex.MEX_ERR_INVAL then return 326 end

    msecs[2].elem_stride = 12
    vm2[0].vertex_and_target = 1 | (0 << 16)
    vm2[1].vertex_and_target = 0 | (0 << 16)
    local sz_m1, rc_m1 = mex.mex_build_mexb(&mopts, &msecs[0], 3, bin_buf, 16384)
    if rc_m1 ~= mex.MEX_OK then return 327 end
    if mex.mex_validate_mexb(bin_buf, sz_m1, scratch, 16384) ~= mex.MEX_ERR_INVAL then return 328 end

    local ov_chunks: [17]mex.MexVertexChunk
    _p = smem.zero((&ov_chunks[0]) as *u8, sizeof(mex.MexVertexChunk) * 17)
    local oci: u32 = 0
    while oci < 17 do
        ov_chunks[oci].first_vertex = 0
        ov_chunks[oci].vertex_count = 2
        oci += 1
    end
    vm2[0].vertex_and_target = 0 | (0 << 16)
    vm2[1].vertex_and_target = 1 | (0 << 16)
    mopts.vchunk_count = 17
    msecs[0].data = (&ov_chunks[0]) as *const u8
    msecs[0].byte_len = 17 * 32
    msecs[0].elem_count = 17
    local sz_ov, rc_ov = mex.mex_build_mexb(&mopts, &msecs[0], 3, bin_buf, 16384)
    if rc_ov ~= mex.MEX_OK then return 329 end
    if mex.mex_validate_mexb(bin_buf, sz_ov, scratch, 16384) ~= mex.MEX_ERR_INVAL then return 330 end

    local wrap_sec: mex.MexBuildSection
    wrap_sec.kind = mex.MEX_SEC_REGI
    wrap_sec.flags = 0
    wrap_sec.data = bin_buf
    wrap_sec.byte_len = 0xFFFFFFFFFFFFFFF0
    wrap_sec.elem_count = 0
    wrap_sec.elem_stride = 0
    local _wsz, w_rc = mex.mex_build_mexb(&mopts, &wrap_sec, 1, bin_buf, 16384)
    if w_rc ~= mex.MEX_ERR_NOSPACE then return 331 end

    mopts.vchunk_count = 0
    mopts.flags = 0
    local sz_novc, rc_novc = mex.mex_build_mexb(&mopts, &msecs[1], 1, bin_buf, 16384)
    if rc_novc ~= mex.MEX_OK then return 332 end
    if mex.mex_validate_mexb(bin_buf, sz_novc, scratch, 16384) ~= mex.MEX_ERR_INVAL then return 333 end

    local slot_ok: mmat.MexMaterialSlotDesc
    _p = smem.zero((&slot_ok) as *u8, sizeof(mmat.MexMaterialSlotDesc))
    slot_ok.cull_mode = 1
    slot_ok.color_write_mask = 0x0F
    slot_ok.depth_flags = 0x03
    mmat.mex_mat_params_default(&mp)
    local ld_bad: mmat.MexLossDisclosure
    _p = smem.zero((&ld_bad) as *u8, sizeof(mmat.MexLossDisclosure))
    ld_bad.material_index = 0
    ld_bad.loss_code = 1
    ld_bad.severity = 0
    ld_bad.detail_str_off = 9999
    ld_bad.detail_str_len = 10
    local mbi: mmat.MexMatsBuildInput
    _p = smem.zero((&mbi) as *u8, sizeof(mmat.MexMatsBuildInput))
    mbi.material_count = 1
    mbi.loss_disclosure_count = 1
    mbi.slots = &slot_ok
    mbi.params = &mp
    mbi.losses = &ld_bad
    local _msz0, mrc0 = mmat.mex_build_mats(&mbi, bin_buf, 4096)
    if mrc0 ~= mex.MEX_ERR_INVAL then return 334 end

    mbi.loss_disclosure_count = 0
    local msz1, mrc1 = mmat.mex_build_mats(&mbi, bin_buf, 4096)
    if mrc1 ~= mex.MEX_OK then return 335 end
    local mhdr: mmat.MexMatSectionHeader
    _p = smem.copy((&mhdr) as *u8, bin_buf, sizeof(mmat.MexMatSectionHeader))
    mhdr.params_off = mhdr.slots_off
    _p = smem.copy(bin_buf, (&mhdr) as *const u8, sizeof(mmat.MexMatSectionHeader))
    if mmat.mex_validate_mats(bin_buf, msz1) ~= mex.MEX_ERR_INVAL then return 336 end

    local sub_in: f32 = mex.mex_bits_to_f32(0x00080000)
    local sub_out: f32 = mex.mex_f32_sqrt(sub_in)
    local exp_bits: u32 = ((127 - 65) as u32) << 23
    if mex.mex_f32_to_bits(sub_out) ~= exp_bits then return 337 end

    local ov_buf: [32]u8
    local _fn0, f_rc0 = mflt.mex_filter_encode(mex.MEX_SEC_VPOS, &ov_buf[0], 16, &ov_buf[8], 16)
    if f_rc0 ~= mex.MEX_ERR_INVAL then return 338 end
    local _fn1, f_rc1 = mflt.mex_filter_decode(mex.MEX_SEC_VPOS, &ov_buf[0], 16, &ov_buf[0], 16)
    if f_rc1 ~= mex.MEX_ERR_INVAL then return 339 end

    local bad_utf8: [48]u8
    _p = smem.copy(&bad_utf8[0], "mex 1\nunits m\ncoords y-up right-handed\n// ", 42)
    bad_utf8[42] = 0xC0
    bad_utf8[43] = 0xAF
    bad_utf8[44] = 10
    local _bu0, bu_rc = mtxt.mex_text_compile_to_mexb(&bad_utf8[0], 45, scratch, 262144, bin_buf, 16384)
    if bu_rc ~= mex.MEX_ERR_SYNTAX then return 340 end

    bad_utf8[42] = 0x00
    bad_utf8[43] = 65
    local _bu1, nul_rc = mtxt.mex_text_compile_to_mexb(&bad_utf8[0], 45, scratch, 262144, bin_buf, 16384)
    if nul_rc ~= mex.MEX_ERR_SYNTAX then return 341 end

    return test_skel_ext_adversarial(scratch, bin_buf)
end

function test_skel_ext_adversarial(scratch: *u8, bin_buf: *u8): i32
    local _p: *u8 = 0 as *u8

    local sbones: [2]mex.MexBone
    _p = smem.zero((&sbones[0]) as *u8, sizeof(mex.MexBone) * 2)
    sbones[0].parent_idx = -1
    sbones[1].parent_idx = 0
    local sibms: [32]f32
    _p = smem.zero((&sibms[0]) as *u8, 32 * 4)
    sibms[0] = 1.0
    sibms[5] = 1.0
    sibms[10] = 1.0
    sibms[15] = 1.0
    sibms[16] = 1.0
    sibms[21] = 1.0
    sibms[26] = 1.0
    sibms[31] = 1.0
    local snames: [64]u8
    _p = smem.zero(&snames[0], 64)
    _p = smem.copy(&snames[0], "pelvis", 6)
    _p = smem.copy(&snames[32], "head", 4)

    local sinp: mex.MexSkelExtInput
    sinp.bones = &sbones[0]
    sinp.ibms_f32 = &sibms[0]
    sinp.names_flat = &snames[0]
    sinp.name_stride = 32
    sinp.bone_count = 2
    sinp.pad0 = 0

    local sbuf: [512]u8
    local sbuf_mut: [512]u8
    local ssz, src = mex.mex_skel_build_extended(&sinp, &sbuf[0], 512)
    if src ~= mex.MEX_OK then return 342 end

    local sopts: mex.MexBuildOpts
    _p = smem.zero((&sopts) as *u8, sizeof(mex.MexBuildOpts))
    sopts.kind = mex.MEX_KIND_RIG
    sopts.grid_exp = -14
    sopts.bone_count = 2
    local ssec: mex.MexBuildSection
    ssec.kind = mex.MEX_SEC_SKEL
    ssec.flags = mex.MEX_SEC_F_SKEL_HAS_IBMS_NAMES
    ssec.data = &sbuf[0]
    ssec.byte_len = ssz as u64
    ssec.elem_count = 2
    ssec.elem_stride = 64

    local s_ok_sz, s_ok_rc = mex.mex_build_mexb(&sopts, &ssec, 1, bin_buf, 16384)
    if s_ok_rc ~= mex.MEX_OK then return 343 end
    if mex.mex_validate_mexb(bin_buf, s_ok_sz, scratch, 16384) ~= mex.MEX_OK then return 344 end

    local nan_f: f32 = mex.mex_bits_to_f32(0x7FC00000)
    sibms[3] = nan_f
    local _nsz, nrc_b = mex.mex_skel_build_extended(&sinp, &sbuf_mut[0], 512)
    if nrc_b ~= mex.MEX_ERR_INVAL then return 345 end
    sibms[3] = 0.0
    _p = smem.copy(&sbuf_mut[0], &sbuf[0], ssz)
    _p = smem.copy(&sbuf_mut[2 * 64 + 12], (&nan_f) as *const u8, 4)
    ssec.data = &sbuf_mut[0]
    local s_nan_sz, s_nan_rc = mex.mex_build_mexb(&sopts, &ssec, 1, bin_buf, 16384)
    if s_nan_rc ~= mex.MEX_OK then return 346 end
    if mex.mex_validate_mexb(bin_buf, s_nan_sz, scratch, 16384) ~= mex.MEX_ERR_INVAL then return 347 end

    ssec.data = &sbuf[0]
    ssec.byte_len = (ssz - 1) as u64
    local s_tr_sz, s_tr_rc = mex.mex_build_mexb(&sopts, &ssec, 1, bin_buf, 16384)
    if s_tr_rc ~= mex.MEX_OK then return 348 end
    if mex.mex_validate_mexb(bin_buf, s_tr_sz, scratch, 16384) ~= mex.MEX_ERR_INVAL then return 349 end

    _p = smem.copy(&sbuf_mut[0], &sbuf[0], ssz)
    sbuf_mut[ssz] = 0x42
    ssec.data = &sbuf_mut[0]
    ssec.byte_len = (ssz + 1) as u64
    local s_ga_sz, s_ga_rc = mex.mex_build_mexb(&sopts, &ssec, 1, bin_buf, 16384)
    if s_ga_rc ~= mex.MEX_OK then return 350 end
    if mex.mex_validate_mexb(bin_buf, s_ga_sz, scratch, 16384) ~= mex.MEX_ERR_INVAL then return 351 end

    _p = smem.copy(&sbuf_mut[0], &sbuf[0], ssz)
    sbuf_mut[0] ^= 0x01
    ssec.data = &sbuf_mut[0]
    ssec.byte_len = ssz as u64
    local s_mh_sz, s_mh_rc = mex.mex_build_mexb(&sopts, &ssec, 1, bin_buf, 16384)
    if s_mh_rc ~= mex.MEX_OK then return 352 end
    if mex.mex_validate_mexb(bin_buf, s_mh_sz, scratch, 16384) ~= mex.MEX_ERR_INVAL then return 353 end

    _p = smem.copy(&sbuf_mut[0], &sbuf[0], ssz)
    sbuf_mut[2 * 128] = 0xC0
    sbuf_mut[2 * 128 + 1] = 0xAF
    local bad_h: u32 = mex.mex_bone_name_hash(&sbuf_mut[2 * 128], 6)
    _p = smem.copy(&sbuf_mut[0], (&bad_h) as *const u8, 4)
    ssec.data = &sbuf_mut[0]
    local s_u8_sz, s_u8_rc = mex.mex_build_mexb(&sopts, &ssec, 1, bin_buf, 16384)
    if s_u8_rc ~= mex.MEX_OK then return 354 end
    if mex.mex_validate_mexb(bin_buf, s_u8_sz, scratch, 16384) ~= mex.MEX_ERR_INVAL then return 355 end

    local c0: mex.MexVertexChunk
    _p = smem.zero((&c0) as *u8, sizeof(mex.MexVertexChunk))
    c0.vertex_count = 2
    local vp2: [2]mex.MexVpos
    _p = smem.zero((&vp2[0]) as *u8, sizeof(mex.MexVpos) * 2)
    local mopts: mex.MexBuildOpts
    _p = smem.zero((&mopts) as *u8, sizeof(mex.MexBuildOpts))
    mopts.kind = mex.MEX_KIND_MESH
    mopts.grid_exp = -14
    mopts.vertex_count = 2
    mopts.vchunk_count = 1
    local msecs: [2]mex.MexBuildSection
    msecs[0].kind = mex.MEX_SEC_VCHUNKS
    msecs[0].flags = mex.MEX_SEC_F_GPU_UPLOAD
    msecs[0].data = (&c0) as *const u8
    msecs[0].byte_len = 32
    msecs[0].elem_count = 1
    msecs[0].elem_stride = 32
    msecs[1].kind = mex.MEX_SEC_VPOS
    msecs[1].flags = mex.MEX_SEC_F_GPU_UPLOAD | mex.MEX_SEC_F_SKEL_HAS_IBMS_NAMES
    msecs[1].data = (&vp2[0]) as *const u8
    msecs[1].byte_len = 16
    msecs[1].elem_count = 2
    msecs[1].elem_stride = 8
    local s_vp_sz, s_vp_rc = mex.mex_build_mexb(&mopts, &msecs[0], 2, bin_buf, 16384)
    if s_vp_rc ~= mex.MEX_OK then return 356 end
    if mex.mex_validate_mexb(bin_buf, s_vp_sz, scratch, 16384) ~= mex.MEX_ERR_INVAL then return 357 end

    return 0
end

end // region text
HYDRO_EOF

./hydro compile -t portable --reproducible "$TMP/test_core.hydro" -o "$TMP/test_core.asm"

cat > "$TMP/host_test.asm" <<EOF
org 0x400000
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as lsys
import "std/os/io.asm" as osio
import "std/mem.hydro" as smem
import "std/hash/crc32c.hydro" as crc32c
import "std/crypto/blake3.hydro" as blake3
import "std/scene/mex.hydro" as mex
import "std/scene/mex_mat.hydro" as mmat
import "std/scene/mex_filter.hydro" as mflt
import "std/scene/mex_text.hydro" as mtxt
import "$TMP/test_core.asm" as tc

ARENA_BYTES = 524288

ehdr:
	emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=bss_end)

contract print_str
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract report_result
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract host_main
	inputs    none
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_net 0
end

align 16
_start:
if_arch aarch64
	bl host_main
	mov x8, lsys.SYS_EXIT_GROUP
	svc 0
	brk 0
else
	and rsp, -16
	call host_main
	mov rdi, rax
	mov eax, lsys.SYS_EXIT_GROUP
	syscall
	ud2
end

align 16
print_str:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, align 16
			a2 := a1
			a1 := a0
			a0 = osio.STDOUT_FD
			invoke osio.write_all
		end
		ret
	end

align 16
report_result:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let s_name @ abi.s0, s_len @ abi.s1, s_rc @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_name := a0
			s_len  := a1
			s_rc   := a2
			if s_rc:32 == 0 then
				addr @a0, s_pass
				a1 = 6
				invoke print_str
				a0 := s_name
				a1 := s_len
				invoke print_str
				addr @a0, s_nl
				a1 = 1
				invoke print_str
			else
				addr @a0, s_fail
				a1 = 6
				invoke print_str
				a0 := s_name
				a1 := s_len
				invoke print_str
				addr @a0, s_nl
				a1 = 1
				invoke print_str
				addr @t0, n_fail
				t1 = mem64[t0]
				t1 += 1
				mem64[t0] = t1
			end
		end
		ret
	end

align 16
host_main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			addr @a0, test_arena
			movi @a1, ARENA_BYTES
			invoke tc.test_static_multichunk_and_filter
			a2 := r0
			addr @a0, s_t1
			a1 = s_t1_len
			invoke report_result

			addr @a0, test_arena
			movi @a1, ARENA_BYTES
			invoke tc.test_skinned_morphed_seam_twins
			a2 := r0
			addr @a0, s_t2
			a1 = s_t2_len
			invoke report_result

			addr @a0, test_arena
			movi @a1, ARENA_BYTES
			invoke tc.test_text_and_unaligned_roundtrip
			a2 := r0
			addr @a0, s_t3
			a1 = s_t3_len
			invoke report_result

			addr @a0, test_arena
			movi @a1, ARENA_BYTES
			invoke tc.test_adversarial_matrix
			a2 := r0
			addr @a0, s_t4
			a1 = s_t4_len
			invoke report_result

			addr @t0, n_fail
			t1 = mem64[t0]
			if t1 == 0 then
				addr @a0, s_all_ok
				a1 = s_all_ok_len
				invoke print_str
				r0 = 0
			else
				r0 = 1
			end
		end
		ret
	end

emit osio.text
emit smem.text
emit crc32c.text
emit blake3.text
emit mex.text
emit mmat.text
emit mflt.text
emit mtxt.text
emit tc.text

align 16
emit crc32c.rodata
emit mtxt.rodata
emit tc.rodata

s_pass:     byte "PASS: "
s_fail:     byte "FAIL: "
s_nl:       byte 10
s_t1:       byte "static_multichunk_0ulp_and_filter"
s_t1_len    = 33
s_t2:       byte "skinned_morphed_hamilton_seam_twins"
s_t2_len    = 35
s_t3:       byte "text_compile_and_unaligned_plus3_roundtrip"
s_t3_len    = 42
s_t4:       byte "adversarial_validation_matrix"
s_t4_len    = 29
s_all_ok:   byte "ALL MEX TESTS PASSED (4/4 suites)", 10
s_all_ok_len = 34
text_end:
align 0x1000
file_end:

region bss, address=file_end
bss_start:
	n_fail:     reserve u64, align=8
	test_arena: reserve u8[ARENA_BYTES], align=16
bss_end:
end
EOF

./sapphire build --target sysv_x64 -o "$TMP/mex_test_x64" "$TMP/host_test.asm"
chmod +x "$TMP/mex_test_x64"
echo "--- Running native sysv_x64 ---"
"$TMP/mex_test_x64"

./sapphire build --target aapcs64 -o "$TMP/mex_test_arm64" "$TMP/host_test.asm"
chmod +x "$TMP/mex_test_arm64"
echo "--- Running qemu-aarch64 aapcs64 ---"
run_a64 "$TMP/mex_test_arm64"

echo "=== ALL std/scene/mex{,_mat,_filter,_text}.asm VERIFICATION CHECKS PASSED ==="
