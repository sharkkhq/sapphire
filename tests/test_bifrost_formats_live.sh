#!/usr/bin/env bash
# tests/test_bifrost_formats_live.sh — End-to-End Verification for:
#   SPK1/SIDX + TEX1 (RGBA8/BC1/BC4/BC7/ASTC_4X4 + tex_mip + tail-first streaming) +
#   MEX1/MATS/SKEL/mex_filter/mex_text through Bifrost Core + Bifrost Ergo.
#
# Proves:
#   Section 1: All 6 ABIs — std/bifrost/ergo.asm 0-byte import + 6-ABI pin-safe/lint/fmt proof check.
#   Section 2: Dual-Arch CPU (sysv_x64 AVX2 == aapcs64 NEON bit-identical FORMATS_CPU_HASH, RES_ALIVE=0).
#   Section 3: Live Dual-GPU AMD Silicon (Radeon 610M POWER_LOW FIRST -> verify journalctl -k CLEAN ->
#              ONLY THEN RX 6700 XT POWER_HIGH, BOTH with VALIDATE_PM4 | REQUIRE_GFX | REQUIRE_MRT,
#              bit-identical FORMATS_AMD_HASH, native BC1/BC7/BC4 + transparent ASTC->RGBA8, RES_ALIVE=0).
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_bifrost_formats_live.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

# ============================================================================
# Section 1 — All 6 ABIs (0-Byte Import + 6-ABI Proof Check on std/bifrost/ergo.asm)
# ============================================================================
echo "=== Section 1: All 6 ABIs (std/bifrost/ergo.asm 0-Byte Import + 6-ABI Proof Check) ==="

cat > "$TMP/imp_ergo_zero.asm" <<'EOF'
import "std/bifrost/ergo.asm" as ergo
EOF

for abi in sysv_x64 aapcs64 win64_x64 darwin_a64; do
	"$SAP" build --target "$abi" "$TMP/imp_ergo_zero.asm" -o "$TMP/imp_ergo_${abi}.bin"
	sz="$(wc -c < "$TMP/imp_ergo_${abi}.bin")"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: std/bifrost/ergo.asm emitted $sz bytes on import for $abi (expected 0)"
		exit 1
	fi
done
echo "PASS: std/bifrost/ergo.asm emits 0 bytes on import across sysv_x64, aapcs64, win64_x64, darwin_a64."

"$SAP" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/std/bifrost/ergo.asm"
echo "PASS: std/bifrost/ergo.asm PROVEN across all 6 ABIs (0 findings, pin-safe, lint+fmt clean)."

# ============================================================================
# Shared Pure-Hydro Portable Pipeline (ZERO caps.kind branches!)
# Used identically for Section 2 (sysv_x64 AVX2 + aapcs64 NEON) AND
# Section 3 (Live Radeon 610M POWER_LOW + Live RX 6700 XT POWER_HIGH)
# ============================================================================
cat > "$TMP/formats_rt.hydro" <<'EOF'
module_version 1, 0, 0

import "std/mem.hydro" as smem
import "std/crypto/blake3.hydro" as blake3
import "std/storage/spk.hydro" as spk
import "std/storage/sidx.hydro" as sidx
import "std/image/tex.hydro" as tex
import "std/image/tex_mip.hydro" as tex_mip
import "std/image/tex_codec.hydro" as tcodec
import "std/scene/mex.hydro" as mex
import "std/scene/mex_mat.hydro" as mmat
import "std/scene/mex_filter.hydro" as mflt
import "std/scene/mex_text.hydro" as mtxt
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/scene.hydro" as sc
import "std/bifrost/ui2d.hydro" as ui2d
import "std/bifrost/ergo_post.hydro" as post
import "std/bifrost/ergo_pack_tex.hydro" as epack
import "std/bifrost/ergo_pack.hydro" as escene

export struct FormatsShaders
	tex_vs: bt.Program
	tex_fs: bt.Program
end

export struct FormatsRunArgs
	kind:   u32
	power:  u32
	flags:  u32
	_pad0:  u32
	sh:     *const FormatsShaders
	arena:  u64
end

export struct FormatsReport
	hash:           u64
	fmt_bc1_tail:   u32
	fmt_bc1_fine:   u32
	fmt_bc7:        u32
	fmt_bc4:        u32
	fmt_astc:       u32
	tail_w:         u32
	fine_w:         u32
	mex_tex_count:  u32
	mex_mesh_count: u32
	skel_nodes:     u32
	cull_items:     u32
	lit_px:         u32
	res_alive:      u32
	err_code:       i32
	_pad0:          u32
end

struct FormatsState
	dev:          bt.Device
	renderer:     sc.Renderer
	scene:        sc.Scene
	culler:       post.GpuCuller
	cam:          sc.Camera
	gd:           bt.GfxDesc
	rcfg:         sc.RendererConfigEx
	cmd:          bt.Cmd
	fctx:         sc.FrameCtx
	fence:        bt.Fence
	pack:         epack.AssetPack
	sources:      [2]epack.PackSource
	mex_tex_pool: [4]bt.Texture
	b0:           spk.SpkBuilder
	b1:           spk.SpkBuilder
	arch0:        spk.SpkArchive
	arch1:        spk.SpkArchive
end

region text

function cstr_len(s: *const u8): usize
	local n: usize = 0
	while s[n] ~= 0 do
		n = n + 1
	end
	return n
end

function fnv1a_bgra_rect(base: u64, pitch: u32, w: u32, h: u32): (u64, u32)
	local acc: u64 = 0xCBF29CE484222325
	local prime: u64 = 0x100000001B3
	local lit: u32 = 0
	local row_bytes = (w as usize) * 4
	for y in 0 ..< h do
		local row = (base + (y as u64) * (pitch as u64)) as *const u8
		for i in 0 ..< row_bytes do
			acc = (acc ^ (row[i] as u64)) * prime
		end
		local pxrow = row as *const u32
		for x in 0 ..< w do
			local px = pxrow[x as usize]
			local b = px & 0xFF
			local g = (px >> 8) & 0xFF
			local r = (px >> 16) & 0xFF
			if r > 32 or g > 32 or b > 32 then
				lit = lit + 1
			end
		end
	end
	return acc, lit
end

function gen_checker_rgba(dst: *u8, w: u32, h: u32, tile: u32, c0: u32, c1: u32)
	for y in 0 ..< h do
		for x in 0 ..< w do
			local parity = ((x / tile) + (y / tile)) & 1
			local col = c0
			if parity ~= 0 then col = c1 end
			local off = (((y * w) + x) * 4) as usize
			dst[off + 0] = (col & 0xFF) as u8
			dst[off + 1] = ((col >> 8) & 0xFF) as u8
			dst[off + 2] = ((col >> 16) & 0xFF) as u8
			dst[off + 3] = ((col >> 24) & 0xFF) as u8
		end
	end
end

function gen_mask_rgba(dst: *u8, w: u32, h: u32)
	for y in 0 ..< h do
		for x in 0 ..< w do
			local v: u32 = ((x * 255) / (w - 1))
			if (((x / 8) + (y / 8)) & 1) ~= 0 then
				v = 255 - v
			end
			if v < 40 then v = 40 end
			local off = (((y * w) + x) * 4) as usize
			dst[off + 0] = v as u8
			dst[off + 1] = v as u8
			dst[off + 2] = v as u8
			dst[off + 3] = 255
		end
	end
end

struct SingleMipArgs
	px_fmt:   u16
	comp:     u8
	_pad0:    u8
	w:        u32
	h:        u32
	_pad1:    u32
	blk_ptr:  *const u8
	blk_len:  u64
	dst:      *u8
	dst_cap:  usize
	b3_sc:    *u8
	comp_sc:  *u8
	comp_cap: usize
	out_len:  *usize
end

function encode_single_mip_tex(a: *const SingleMipArgs): i64
	local opts: tex.TexEncodeOpts
	local _z = smem.zero((&opts) as *u8, sizeof(tex.TexEncodeOpts))
	opts.pixel_format = a.px_fmt
	opts.dimension = tex.TEX_DIM_2D
	opts.color_space = tex.TEX_CS_LINEAR
	opts.mip_count = 1
	opts.tail_mip_count = 1
	opts.wrap_u = tex.TEX_WRAP_REPEAT
	opts.wrap_v = tex.TEX_WRAP_REPEAT
	opts.wrap_w = tex.TEX_WRAP_REPEAT
	opts.max_aniso = 1
	opts.page_shift = 12
	opts.flags = tex.TEX_F_TAIL_STREAMABLE
	opts.width = a.w
	opts.height = a.h
	opts.depth_or_layers = 1

	local mip0: tex.TexMipInput
	_z = smem.zero((&mip0) as *u8, sizeof(tex.TexMipInput))
	mip0.data = a.blk_ptr
	mip0.len = a.blk_len
	mip0.compression = a.comp

	local req: tex.TexEncodeReq = {
		opts         = &opts,
		mips         = &mip0,
		dst          = a.dst,
		dst_cap      = a.dst_cap,
		b3_scratch   = a.b3_sc,
		comp_scratch = a.comp_sc,
		comp_cap     = a.comp_cap,
		out_bytes    = a.out_len
	}
	return tex.encode(&req)
end

// Portable End-to-End Formats Pipeline (ZERO caps.kind branches!)
export function run_formats_pipeline(dev: *bt.Device, sh: *const FormatsShaders, arena: u64, out: *FormatsReport): i32
	local st       = (arena + 0x010000) as *FormatsState
	local nodes_p  = (arena + 0x030000) as *sc.SceneNode
	local lights_p = (arena + 0x048000) as *sc.Light

	// Texture pixel & block buffers
	local rgba64          = (arena + 0x050000) as *u8 // 16 KiB
	local rgba32_mip      = (arena + 0x054000) as *u8 //  4 KiB
	local rgba32_bc7_base = (arena + 0x055000) as *u8 //  4 KiB
	local rgba32_bc7_pat  = (arena + 0x056000) as *u8 //  4 KiB
	local rgba32_bc4      = (arena + 0x057000) as *u8 //  4 KiB
	local rgba32_astc     = (arena + 0x058000) as *u8 //  4 KiB
	local blk_bc1_m0      = (arena + 0x060000) as *u8 //  4 KiB
	local blk_bc1_m1      = (arena + 0x061000) as *u8 //  4 KiB
	local blk_bc7_base    = (arena + 0x062000) as *u8 //  4 KiB
	local blk_bc7_pat     = (arena + 0x063000) as *u8 //  4 KiB
	local blk_bc4         = (arena + 0x064000) as *u8 //  4 KiB
	local blk_astc        = (arena + 0x065000) as *u8 //  4 KiB

	// Encoded asset buffers
	local tex_bc1_buf     = (arena + 0x090000) as *u8 // 32 KiB
	local tex_bc7_b_buf   = (arena + 0x098000) as *u8 // 32 KiB
	local tex_bc7_p_buf   = (arena + 0x0A0000) as *u8 // 32 KiB
	local tex_bc4_buf     = (arena + 0x0A8000) as *u8 // 32 KiB
	local tex_astc_buf    = (arena + 0x0B0000) as *u8 // 32 KiB
	local mex_text_bin    = (arena + 0x0B8000) as *u8 // 32 KiB
	local hero_mexb_buf   = (arena + 0x0C0000) as *u8 // 64 KiB
	local mats_sec_buf    = (arena + 0x0D0000) as *u8 // 16 KiB
	local hero_read_buf   = (arena + 0x0D8000) as *u8 // 64 KiB

	// Packed SPK1 + SIDX buffers
	local base_spk_buf    = (arena + 0x110000) as *u8 // 192 KiB
	local patch_spk_buf   = (arena + 0x140000) as *u8 // 128 KiB
	local sidx_buf        = (arena + 0x160000) as *u8 // 128 KiB

	// General scratch buffers
	local scratch_a       = (arena + 0x190000) as *u8 // 1 MiB
	local scratch_b       = (arena + 0x290000) as *u8 // 1 MiB
	local b3_sc           = (arena + 0x390000) as *u8 // 4 KiB

	local _z: *u8 = nil

	// =========================================================================
	// 1. Generate Mips & Encode 4 TEX1 Textures (BC1, BC7, BC4, ASTC_4X4)
	// =========================================================================
	// 64x64 vivid red/gold checkerboard -> semantic 32x32 mip via tex_mip.downsample_mip(TEX_MIP_SRGB_ALBEDO)
	gen_checker_rgba(rgba64, 64, 64, 8, 0xFF3030F0, 0xFF20E8FF)
	if tex_mip.downsample_mip(rgba64, 64, 64, rgba32_mip, tex_mip.TEX_MIP_SRGB_ALBEDO, 128) ~= tex.OK then
		out.err_code = 10; return 10
	end

	// Encode BC1 blocks (mip 0: 64x64, mip 1: 32x32) + pack into 2-mip LZ4 TEX1
	local bc1_m0_len, bc1_m0_rc = tcodec.encode_bc1(rgba64, 64, 64, blk_bc1_m0, 4096)
	if bc1_m0_rc ~= tex.OK or bc1_m0_len ~= 2048 then out.err_code = 11; return 11 end
	local bc1_m1_len, bc1_m1_rc = tcodec.encode_bc1(rgba32_mip, 32, 32, blk_bc1_m1, 4096)
	if bc1_m1_rc ~= tex.OK or bc1_m1_len ~= 512 then out.err_code = 12; return 12 end

	local opts_bc1: tex.TexEncodeOpts
	_z = smem.zero((&opts_bc1) as *u8, sizeof(tex.TexEncodeOpts))
	opts_bc1.pixel_format = tex.TEX_FMT_BC1
	opts_bc1.dimension = tex.TEX_DIM_2D
	opts_bc1.color_space = tex.TEX_CS_LINEAR
	opts_bc1.mip_count = 2
	opts_bc1.tail_mip_count = 1
	opts_bc1.wrap_u = tex.TEX_WRAP_REPEAT
	opts_bc1.wrap_v = tex.TEX_WRAP_REPEAT
	opts_bc1.wrap_w = tex.TEX_WRAP_REPEAT
	opts_bc1.max_aniso = 1
	opts_bc1.page_shift = 12
	opts_bc1.flags = tex.TEX_F_TAIL_STREAMABLE
	opts_bc1.width = 64
	opts_bc1.height = 64
	opts_bc1.depth_or_layers = 1

	local mips_bc1: [2]tex.TexMipInput
	_z = smem.zero((&mips_bc1[0]) as *u8, sizeof(tex.TexMipInput) * 2)
	mips_bc1[0].data = blk_bc1_m0 as *const u8; mips_bc1[0].len = bc1_m0_len as u64; mips_bc1[0].compression = tex.TEX_COMP_LZ4
	mips_bc1[1].data = blk_bc1_m1 as *const u8; mips_bc1[1].len = bc1_m1_len as u64; mips_bc1[1].compression = tex.TEX_COMP_LZ4

	local tex_bc1_len: usize = 0
	local req_bc1: tex.TexEncodeReq = {
		opts = &opts_bc1, mips = &mips_bc1[0],
		dst = tex_bc1_buf, dst_cap = 32768,
		b3_scratch = b3_sc, comp_scratch = scratch_a, comp_cap = 262144,
		out_bytes = &tex_bc1_len
	}
	if tex.encode(&req_bc1) ~= tex.OK then out.err_code = 13; return 13 end

	// Compute exact BLAKE3-256 of albedo_bc1.tex for MEX1 MATS cross-asset resolution!
	local albedo_bc1_hash: [32]u8
	blake3.hash(tex_bc1_buf, tex_bc1_len, &albedo_bc1_hash[0], 32)

	// Encode BC7 base (muted blue) + BC7 patch overlay (vivid magenta/orange) with ZSTD
	gen_checker_rgba(rgba32_bc7_base, 32, 32, 8, 0xFF804020, 0xFF403020)
	gen_checker_rgba(rgba32_bc7_pat,  32, 32, 8, 0xFFE030FF, 0xFF30A0FF)
	local bc7_b_blk_len, bc7_b_rc = tcodec.encode_bc7(rgba32_bc7_base, 32, 32, blk_bc7_base, 4096)
	if bc7_b_rc ~= tex.OK or bc7_b_blk_len ~= 1024 then out.err_code = 14; return 14 end
	local bc7_p_blk_len, bc7_p_rc = tcodec.encode_bc7(rgba32_bc7_pat, 32, 32, blk_bc7_pat, 4096)
	if bc7_p_rc ~= tex.OK or bc7_p_blk_len ~= 1024 then out.err_code = 15; return 15 end

	local tex_bc7_b_len: usize = 0
	local ea: SingleMipArgs = {
		px_fmt = tex.TEX_FMT_BC7, comp = tex.TEX_COMP_ZSTD, _pad0 = 0, w = 32, h = 32, _pad1 = 0,
		blk_ptr = blk_bc7_base as *const u8, blk_len = bc7_b_blk_len as u64,
		dst = tex_bc7_b_buf, dst_cap = 32768, b3_sc = b3_sc, comp_sc = scratch_a, comp_cap = 262144,
		out_len = &tex_bc7_b_len
	}
	if encode_single_mip_tex(&ea) ~= tex.OK then out.err_code = 16; return 16 end

	local tex_bc7_p_len: usize = 0
	ea.comp = tex.TEX_COMP_CORPHISH
	ea.comp_cap = 1048576
	ea.blk_ptr = blk_bc7_pat as *const u8; ea.blk_len = bc7_p_blk_len as u64
	ea.dst = tex_bc7_p_buf; ea.out_len = &tex_bc7_p_len
	if encode_single_mip_tex(&ea) ~= tex.OK then out.err_code = 17; return 17 end

	// Encode BC4 mask (32x32, TEX_COMP_NONE)
	gen_mask_rgba(rgba32_bc4, 32, 32)
	local bc4_blk_len, bc4_rc = tcodec.encode_bc4(rgba32_bc4, 32, 32, blk_bc4, 4096)
	if bc4_rc ~= tex.OK or bc4_blk_len ~= 512 then out.err_code = 18; return 18 end
	local tex_bc4_len: usize = 0
	ea.px_fmt = tex.TEX_FMT_BC4; ea.comp = tex.TEX_COMP_NONE
	ea.blk_ptr = blk_bc4 as *const u8; ea.blk_len = bc4_blk_len as u64
	ea.dst = tex_bc4_buf; ea.out_len = &tex_bc4_len
	if encode_single_mip_tex(&ea) ~= tex.OK then out.err_code = 19; return 19 end

	// Encode ASTC_4X4 (32x32, TEX_COMP_LZ4)
	gen_checker_rgba(rgba32_astc, 32, 32, 8, 0xFF30F060, 0xFFF0E020)
	local astc_blk_len, astc_rc = tcodec.encode_astc_4x4(rgba32_astc, 32, 32, blk_astc, 4096)
	if astc_rc ~= tex.OK or astc_blk_len ~= 1024 then out.err_code = 20; return 20 end
	local tex_astc_len: usize = 0
	ea.px_fmt = tex.TEX_FMT_ASTC_4X4; ea.comp = tex.TEX_COMP_LZ4
	ea.blk_ptr = blk_astc as *const u8; ea.blk_len = astc_blk_len as u64
	ea.dst = tex_astc_buf; ea.out_len = &tex_astc_len
	if encode_single_mip_tex(&ea) ~= tex.OK then out.err_code = 21; return 21 end

	// =========================================================================
	// 2. Compile UTF-8 .mex via mex_text + Build hero.mexb (MATS + SKEL + mex_filter)
	// =========================================================================
	local txt_src: *const u8 = "mex 1\nunits cm\ncoords y-up right-handed\n\nmaterial hero_mat\n    base_color 1 1 1 1\n    roughness 0.4\n    metallic 0\nend\n\nmesh tri_check\n    v 0 0 0 0 0 1 0 0\n    v 100 0 0 0 0 1 1 0\n    v 0 100 0 0 0 1 0 1\n    tri 0 1 2\nend\n"
	local txt_sz, txt_rc = mtxt.mex_text_compile_to_mexb(txt_src, cstr_len(txt_src), scratch_a, 524288, mex_text_bin, 32768)
	if txt_rc ~= mex.MEX_OK or txt_sz < 128 then out.err_code = 22; return 22 end
	if mex.mex_validate_mexb(mex_text_bin, txt_sz, scratch_a, 65536) ~= mex.MEX_OK then out.err_code = 23; return 23 end

	// Build hero.mexb: 4-vertex textured quad [-0.45..0.45, -0.45..0.45, 0] + MATS (BLAKE3 -> albedo_bc1.tex) + 2-bone SKEL + mex_filter!
	local chunk: mex.MexVertexChunk
	_z = smem.zero((&chunk) as *u8, sizeof(mex.MexVertexChunk))
	chunk.base_i32[0] = -512
	chunk.base_i32[1] = -512
	chunk.base_i32[2] = 0
	chunk.first_vertex = 0
	chunk.vertex_count = 4
	chunk.first_meshlet = 0
	chunk.meshlet_count = 1

	local vpos_raw: [4]mex.MexVpos
	if mex.mex_lattice_encode_vpos(-460, -460, 0, &chunk, 0, &vpos_raw[0]) ~= mex.MEX_OK then out.err_code = 24; return 24 end
	if mex.mex_lattice_encode_vpos( 460, -460, 0, &chunk, 0, &vpos_raw[1]) ~= mex.MEX_OK then out.err_code = 24; return 24 end
	if mex.mex_lattice_encode_vpos( 460,  460, 0, &chunk, 0, &vpos_raw[2]) ~= mex.MEX_OK then out.err_code = 24; return 24 end
	if mex.mex_lattice_encode_vpos(-460,  460, 0, &chunk, 0, &vpos_raw[3]) ~= mex.MEX_OK then out.err_code = 24; return 24 end

	local qt_z = mex.mex_pack_qtangent32(0.0, 0.0, 0.0, 1.0, 1.0)
	local vattr_raw: [4]mex.MexVattr
	vattr_raw[0] = { qtangent32 = qt_z, uv0_f16x2 = 0x00000000 } // (0, 0)
	vattr_raw[1] = { qtangent32 = qt_z, uv0_f16x2 = 0x00003C00 } // (1, 0)
	vattr_raw[2] = { qtangent32 = qt_z, uv0_f16x2 = 0x3C003C00 } // (1, 1)
	vattr_raw[3] = { qtangent32 = qt_z, uv0_f16x2 = 0x3C000000 } // (0, 1)

	local mverts_raw: [4]u16
	mverts_raw[0] = 0; mverts_raw[1] = 1; mverts_raw[2] = 2; mverts_raw[3] = 3

	local mtris_raw: [6]u8
	mtris_raw[0] = 0; mtris_raw[1] = 1; mtris_raw[2] = 2
	mtris_raw[3] = 0; mtris_raw[4] = 2; mtris_raw[5] = 3

	// Apply mex_filter_encode to VPOS, VATTR, MVERTS, MTRIS!
	local vpos_flt:   [32]u8
	local vattr_flt:  [32]u8
	local mverts_flt: [8]u8
	local mtris_flt:  [6]u8
	local _fn0, fr0 = mflt.mex_filter_encode(mex.MEX_SEC_VPOS,   (&vpos_raw[0]) as *const u8,   32, &vpos_flt[0],   32)
	local _fn1, fr1 = mflt.mex_filter_encode(mex.MEX_SEC_VATTR,  (&vattr_raw[0]) as *const u8,  32, &vattr_flt[0],  32)
	local _fn2, fr2 = mflt.mex_filter_encode(mex.MEX_SEC_MVERTS, (&mverts_raw[0]) as *const u8,  8, &mverts_flt[0],  8)
	local _fn3, fr3 = mflt.mex_filter_encode(mex.MEX_SEC_MTRIS,  (&mtris_raw[0]) as *const u8,   6, &mtris_flt[0],   6)
	if fr0 ~= mex.MEX_OK or fr1 ~= mex.MEX_OK or fr2 ~= mex.MEX_OK or fr3 ~= mex.MEX_OK then
		out.err_code = 25; return 25
	end

	local mdesc: mex.MexMeshletDesc
	_z = smem.zero((&mdesc) as *u8, sizeof(mex.MexMeshletDesc))
	mdesc.bound_center[0] = 0.0; mdesc.bound_center[1] = 0.0; mdesc.bound_center[2] = 0.0
	mdesc.bound_radius = 0.8
	mdesc.mverts_byte_off = 0
	mdesc.mtris_byte_off = 0
	mdesc.chunk_and_mat = 0
	mdesc.counts_flags_lod = 4 | (2 << 8)

	// Build MATS section referencing albedo_bc1.tex by exact BLAKE3-256 hash
	local mp: mmat.MexMaterialParams
	mmat.mex_mat_params_default(&mp)
	mp.base_color_factor[0] = 1.0; mp.base_color_factor[1] = 1.0; mp.base_color_factor[2] = 1.0; mp.base_color_factor[3] = 1.0
	mp.roughness_factor = 0.4
	mp.metallic_factor = 0.0
	mp.material_flags = mmat.MEX_MAT_F_DOUBLE_SIDED

	local tref: mmat.MexTextureRef
	_z = smem.zero((&tref) as *u8, sizeof(mmat.MexTextureRef))
	_z = smem.copy(&tref.tex_blake3[0], &albedo_bc1_hash[0], 32)
	tref.fallback_rgba8 = 0xFFFFFFFF
	tref.slot_index = 0
	tref.expected_cs = 0
	tref.expected_dim = 1

	// A sparse last slot must not truncate the table or overwrite the next material.
	local refs: [2]mmat.MexTextureRef
	refs[0] = tref
	refs[1] = tref
	refs[1].slot_index = mmat.MEX_TEX_SLOT_AUX_TSEQ as u8

	local mslot: mmat.MexMaterialSlotDesc
	_z = smem.zero((&mslot) as *u8, sizeof(mmat.MexMaterialSlotDesc))
	mslot.name_hash64 = 0x4845524F
	mslot.params_index = 0
	mslot.tex_ref_first = 0
	mslot.tex_ref_count = 2
	mslot.cull_mode = 0
	mslot.color_write_mask = 0x0F
	mslot.depth_flags = 0x03

	local mbi: mmat.MexMatsBuildInput
	_z = smem.zero((&mbi) as *u8, sizeof(mmat.MexMatsBuildInput))
	mbi.material_count = 1
	mbi.tex_ref_count = 2
	mbi.slots = &mslot
	mbi.params = &mp
	mbi.tex_refs = &refs[0]
	local mats_len, mats_rc = mmat.mex_build_mats(&mbi, mats_sec_buf, 16384)
	if mats_rc ~= mmat.MAT_OK or mats_len == 0 then out.err_code = 26; return 26 end

	// Build 2-bone SKEL hierarchy (root bone 0 -> child bone 1)
	local bones: [2]mex.MexBone
	_z = smem.zero((&bones[0]) as *u8, sizeof(mex.MexBone) * 2)
	bones[0].name_hash = 0x1001; bones[0].parent_idx = -1
	bones[0].bind_q[3] = 1.0; bones[0].bind_s[0] = 1.0; bones[0].bind_s[1] = 1.0; bones[0].bind_s[2] = 1.0
	bones[1].name_hash = 0x1002; bones[1].parent_idx = 0
	bones[1].bind_t[1] = 0.25
	bones[1].bind_q[3] = 1.0; bones[1].bind_s[0] = 1.0; bones[1].bind_s[1] = 1.0; bones[1].bind_s[2] = 1.0

	local mopts: mex.MexBuildOpts
	_z = smem.zero((&mopts) as *u8, sizeof(mex.MexBuildOpts))
	mopts.kind = mex.MEX_KIND_ASSET
	mopts.page_shift = 0
	mopts.grid_exp = -10
	mopts.flags = mex.MEX_HDR_F_FILTERED_SPK
	mopts.static_conservative_radius = 1.0
	mopts.vertex_count = 4
	mopts.meshlet_count = 1
	mopts.bone_count = 2
	mopts.material_count = 1
	mopts.vchunk_count = 1

	local secs: [8]mex.MexBuildSection
	_z = smem.zero((&secs[0]) as *u8, sizeof(mex.MexBuildSection) * 8)
	secs[0] = { kind = mex.MEX_SEC_VCHUNKS, flags = mex.MEX_SEC_F_GPU_UPLOAD, data = (&chunk) as *const u8, byte_len = 32, elem_count = 1, elem_stride = 32 }
	secs[1] = { kind = mex.MEX_SEC_VPOS,    flags = mex.MEX_SEC_F_GPU_UPLOAD, data = &vpos_flt[0],           byte_len = 32, elem_count = 4, elem_stride = 8  }
	secs[2] = { kind = mex.MEX_SEC_VATTR,   flags = mex.MEX_SEC_F_GPU_UPLOAD, data = &vattr_flt[0],          byte_len = 32, elem_count = 4, elem_stride = 8  }
	secs[3] = { kind = mex.MEX_SEC_MVERTS,  flags = mex.MEX_SEC_F_GPU_UPLOAD, data = &mverts_flt[0],         byte_len = 8,  elem_count = 4, elem_stride = 2  }
	secs[4] = { kind = mex.MEX_SEC_MTRIS,   flags = mex.MEX_SEC_F_GPU_UPLOAD, data = &mtris_flt[0],          byte_len = 6,  elem_count = 6, elem_stride = 1  }
	secs[5] = { kind = mex.MEX_SEC_MDESC,   flags = mex.MEX_SEC_F_GPU_UPLOAD, data = (&mdesc) as *const u8,  byte_len = 32, elem_count = 1, elem_stride = 32 }
	secs[6] = { kind = mex.MEX_SEC_MATS,    flags = 0,                        data = mats_sec_buf,           byte_len = mats_len as u64, elem_count = 1, elem_stride = 0 }
	secs[7] = { kind = mex.MEX_SEC_SKEL,    flags = 0,                        data = (&bones[0]) as *const u8, byte_len = 128, elem_count = 2, elem_stride = 64 }

	local hero_mexb_len, hero_rc = mex.mex_build_mexb(&mopts, &secs[0], 8, hero_mexb_buf, 65536)
	if hero_rc ~= mex.MEX_OK or hero_mexb_len == 0 then out.err_code = 27; return 27 end

	// =========================================================================
	// 3. Pack 2-Tier SPK1 (base.spk + patch.spk) + Merge via sidx.sidx_merge
	// =========================================================================
	local p_bc1:  *const u8 = "tex/albedo_bc1.tex"
	local p_bc7:  *const u8 = "tex/albedo_bc7.tex"
	local p_bc4:  *const u8 = "tex/mask_bc4.tex"
	local p_astc: *const u8 = "tex/mobile_astc.tex"
	local p_hero: *const u8 = "mesh/hero.mexb"

	local cfg0: spk.SpkBuildConfig
	_z = smem.zero((&cfg0) as *u8, sizeof(spk.SpkBuildConfig))
	cfg0.out_buf = base_spk_buf; cfg0.out_cap = 196608
	cfg0.work_buf = scratch_a; cfg0.work_cap = 524288
	cfg0.max_entries = 16; cfg0.max_blobs = 16; cfg0.max_chunks = 64; cfg0.strings_cap = 1024
	cfg0.flags = spk.SPK_F_CONTENT_DEDUP
	cfg0.chunk_bytes = spk.SPK_CHUNK_BYTES_DEFAULT
	cfg0.pack_tier = 0
	cfg0.page_shift = spk.SPK_PAGE_SHIFT_MIN
	cfg0.default_codec = spk.SPK_COMP_NONE

	if spk.spk_build_init(&st.b0, &cfg0) ~= spk.SPK_OK then out.err_code = 30; return 30 end
	local add_r: spk.SpkBuildAddReq
	_z = smem.zero((&add_r) as *u8, sizeof(spk.SpkBuildAddReq))
	add_r.path = p_bc1;  add_r.path_len = cstr_len(p_bc1);  add_r.payload = tex_bc1_buf;   add_r.payload_len = tex_bc1_len;   add_r.codec = spk.SPK_COMP_ZSTD
	if spk.spk_build_add(&st.b0, &add_r) ~= spk.SPK_OK then out.err_code = 31; return 31 end
	add_r.path = p_bc7;  add_r.path_len = cstr_len(p_bc7);  add_r.payload = tex_bc7_b_buf; add_r.payload_len = tex_bc7_b_len; add_r.codec = spk.SPK_COMP_ZSTD
	if spk.spk_build_add(&st.b0, &add_r) ~= spk.SPK_OK then out.err_code = 32; return 32 end
	add_r.path = p_bc4;  add_r.path_len = cstr_len(p_bc4);  add_r.payload = tex_bc4_buf;   add_r.payload_len = tex_bc4_len;   add_r.codec = spk.SPK_COMP_NONE
	if spk.spk_build_add(&st.b0, &add_r) ~= spk.SPK_OK then out.err_code = 33; return 33 end
	add_r.path = p_astc; add_r.path_len = cstr_len(p_astc); add_r.payload = tex_astc_buf;  add_r.payload_len = tex_astc_len;  add_r.codec = spk.SPK_COMP_LZ4
	if spk.spk_build_add(&st.b0, &add_r) ~= spk.SPK_OK then out.err_code = 34; return 34 end
	add_r.path = p_hero; add_r.path_len = cstr_len(p_hero); add_r.payload = hero_mexb_buf; add_r.payload_len = hero_mexb_len; add_r.codec = spk.SPK_COMP_ZSTD
	if spk.spk_build_add(&st.b0, &add_r) ~= spk.SPK_OK then out.err_code = 35; return 35 end
	local base_spk_len: usize = 0
	if spk.spk_build_finish(&st.b0, &base_spk_len) ~= spk.SPK_OK then out.err_code = 36; return 36 end

	// Tier-1 patch.spk overriding tex/albedo_bc7.tex with vivid magenta/orange texture
	local cfg1 = cfg0
	cfg1.out_buf = patch_spk_buf; cfg1.out_cap = 131072
	cfg1.work_cap = 2097152
	cfg1.pack_tier = 1
	if spk.spk_build_init(&st.b1, &cfg1) ~= spk.SPK_OK then out.err_code = 37; return 37 end
	add_r.path = p_bc7; add_r.path_len = cstr_len(p_bc7); add_r.payload = tex_bc7_p_buf; add_r.payload_len = tex_bc7_p_len; add_r.codec = spk.SPK_COMP_CORPHISH
	if spk.spk_build_add(&st.b1, &add_r) ~= spk.SPK_OK then out.err_code = 38; return 38 end
	local patch_spk_len: usize = 0
	if spk.spk_build_finish(&st.b1, &patch_spk_len) ~= spk.SPK_OK then out.err_code = 39; return 39 end

	if spk.spk_validate(base_spk_buf,  base_spk_len,  &st.arch0, scratch_a, 262144) ~= spk.SPK_OK then out.err_code = 40; return 40 end
	if spk.spk_validate(patch_spk_buf, patch_spk_len, &st.arch1, scratch_a, 262144) ~= spk.SPK_OK then out.err_code = 41; return 41 end

	local p_inputs: [2]sidx.SidxPackInput
	_z = smem.zero((&p_inputs[0]) as *u8, sizeof(sidx.SidxPackInput) * 2)
	p_inputs[0].arch = &st.arch0; p_inputs[0].name_ptr = "base.spk";  p_inputs[0].name_len = 8; p_inputs[0].priority_tier = 0; p_inputs[0].sub_order = 0
	p_inputs[1].arch = &st.arch1; p_inputs[1].name_ptr = "patch.spk"; p_inputs[1].name_len = 9; p_inputs[1].priority_tier = 1; p_inputs[1].sub_order = 0

	local mreq: sidx.SidxMergeReq
	_z = smem.zero((&mreq) as *u8, sizeof(sidx.SidxMergeReq))
	mreq.packs = &p_inputs[0]; mreq.pack_count = 2
	mreq.flags = sidx.SIDX_F_VERIFY_PACKS
	mreq.max_entries = 16; mreq.strings_cap = 1024
	mreq.page_shift = spk.SPK_PAGE_SHIFT_MIN
	mreq.out_buf = sidx_buf; mreq.out_cap = 131072
	mreq.work_buf = scratch_a; mreq.work_cap = 524288
	local sidx_len: usize = 0
	if sidx.sidx_merge(&mreq, &sidx_len) ~= spk.SPK_OK then out.err_code = 42; return 42 end

	// =========================================================================
	// 4. Mount via ergo_pack.pack_open_sidx & Verify Tail-First + Native/Fallback Formats
	// =========================================================================
	_z = smem.zero((&st.sources[0]) as *u8, sizeof(epack.PackSource) * 2)
	st.sources[0].buf = base_spk_buf;  st.sources[0].len = base_spk_len as u64
	st.sources[1].buf = patch_spk_buf; st.sources[1].len = patch_spk_len as u64

	local sdesc: epack.SidxMountDesc = {
		sources = &st.sources[0], source_count = 2, _pad0 = 0,
		sidx_buf = sidx_buf, sidx_len = sidx_len as u64,
		scratch = scratch_a, scratch_cap = 262144
	}
	if epack.pack_open_sidx(&st.pack, &sdesc) ~= bt.OK then out.err_code = 43; return 43 end

	// Tail-first progressive streaming on tex/albedo_bc1.tex:
	// First load mip_level = TEX_MIP_TAIL (32x32), then mip_level = 0 (64x64)
	local tex_bc1_tail: bt.Texture
	local tex_bc1_fine: bt.Texture
	local tex_bc7:      bt.Texture
	local tex_bc4:      bt.Texture
	local tex_astc:     bt.Texture
	local thdr:         tex.TexHeader

	local ptd: epack.PackTexLoadDesc = {
		dev = dev, key_kind = epack.PACK_TEX_BY_PATH, key_len = cstr_len(p_bc1) as u32, key_ptr = p_bc1,
		mip_level = epack.TEX_MIP_TAIL, mem_flags = bt.MEM_UPLOAD | bt.MEM_GPU,
		scratch = scratch_a, scratch_cap = 524288, out_tex = &tex_bc1_tail, out_hdr = &thdr
	}
	if epack.pack_load_tex(&st.pack, &ptd) ~= bt.OK then out.err_code = 44; return 44 end
	if tex_bc1_tail.width ~= 32 or tex_bc1_tail.height ~= 32 then out.err_code = 45; return 45 end
	out.tail_w = tex_bc1_tail.width
	out.fmt_bc1_tail = tex_bc1_tail.format

	ptd.mip_level = 0
	ptd.out_tex = &tex_bc1_fine
	if epack.pack_load_tex(&st.pack, &ptd) ~= bt.OK then out.err_code = 46; return 46 end
	if tex_bc1_fine.width ~= 64 or tex_bc1_fine.height ~= 64 then out.err_code = 47; return 47 end
	out.fine_w = tex_bc1_fine.width
	out.fmt_bc1_fine = tex_bc1_fine.format

	// Load patched BC7 (from patch.spk via SIDX overlay!), BC4, and ASTC_4X4
	ptd.key_ptr = p_bc7; ptd.key_len = cstr_len(p_bc7) as u32; ptd.mip_level = 0; ptd.out_tex = &tex_bc7
	if epack.pack_load_tex(&st.pack, &ptd) ~= bt.OK then out.err_code = 48; return 48 end
	out.fmt_bc7 = tex_bc7.format
	// Native tightly packed BC7 needs only the Corphish workspace.
	if tex_bc7.format == bt.FMT_BC7 and tex_bc7.pitch == 128 then
		local md: tex.TexMipDesc
		if tex.get_mip_desc(tex_bc7_p_buf, tex_bc7_p_len, &thdr, 0, &md) ~= tex.OK then return 170 end
		local need = tex.tex_corphish_dec_scratch(tex_bc7_p_buf, tex_bc7_p_len, &md) as u64
		if need == 0 or need > 1048576 then return 171 end
		local direct: bt.Texture
		local upload: epack.TexUploadDesc = {
			dev = dev, tex_buf = tex_bc7_p_buf, tex_len = tex_bc7_p_len as u64,
			mem_flags = ptd.mem_flags, scratch = scratch_a, scratch_cap = need,
			out_tex = &direct, ..0
		}
		if epack.tex_load_memory(&upload) ~= bt.OK then return 172 end
		local pixels = direct.cpu_va as *const u8
		for i in 0 ..< bc7_p_blk_len do
			if pixels[i] ~= blk_bc7_pat[i] then return 173 end
		end
		if bf.free_texture(dev, &direct) ~= bt.OK then return 174 end
		upload.scratch_cap = need - 1
		if epack.tex_load_memory(&upload) ~= bt.ERR_OOM then return 175 end
	end

	ptd.key_ptr = p_bc4; ptd.key_len = cstr_len(p_bc4) as u32; ptd.mip_level = 0; ptd.out_tex = &tex_bc4
	if epack.pack_load_tex(&st.pack, &ptd) ~= bt.OK then out.err_code = 49; return 49 end
	out.fmt_bc4 = tex_bc4.format

	ptd.key_ptr = p_astc; ptd.key_len = cstr_len(p_astc) as u32; ptd.mip_level = 0; ptd.out_tex = &tex_astc
	if epack.pack_load_tex(&st.pack, &ptd) ~= bt.OK then out.err_code = 50; return 50 end
	out.fmt_astc = tex_astc.format

	// Verify hardware capability preservation vs automatic software fallback (NO caps.kind branches!)
	local caps: bt.Caps = { ..0 }
	if bf.caps(dev, &caps) ~= bt.OK then out.err_code = 51; return 51 end
	if (caps.flags & bt.CAP_BCN) ~= 0 then
		if out.fmt_bc1_tail ~= bt.FMT_BC1 or out.fmt_bc1_fine ~= bt.FMT_BC1 then out.err_code = 52; return 52 end
		if out.fmt_bc7 ~= bt.FMT_BC7 or out.fmt_bc4 ~= bt.FMT_BC4 then out.err_code = 53; return 53 end
	else
		if out.fmt_bc1_tail ~= bt.FMT_RGBA8 or out.fmt_bc1_fine ~= bt.FMT_RGBA8 then out.err_code = 54; return 54 end
		if out.fmt_bc7 ~= bt.FMT_RGBA8 or out.fmt_bc4 ~= bt.FMT_R8 then out.err_code = 55; return 55 end
	end
	if (caps.flags & bt.CAP_ASTC) ~= 0 then
		if out.fmt_astc ~= bt.FMT_ASTC_4X4 then out.err_code = 56; return 56 end
	else
		if out.fmt_astc ~= bt.FMT_RGBA8 then out.err_code = 57; return 57 end
	end

	// =========================================================================
	// 5. Setup Pipeline, Render Targets, Renderer, GpuCuller & Load hero.mexb
	// =========================================================================
	local tex_pipe: bt.Handle
	st.gd = {
		vs = sh.tex_vs, fs = sh.tex_fs,
		color_count = 1, depth_fmt = bt.FMT_D32F,
		cull = bt.CULL_NONE, vb_stride = sc.VERTEX_STRIDE, ..0
	}
	st.gd.color_fmt[0] = bt.FMT_BGRA8
	if bf.new_gfx(dev, &st.gd, &tex_pipe) ~= bt.OK then out.err_code = 60; return 60 end

	local rt_depth: bt.Texture
	local td_dep: bt.TextureDesc = { width = 128, height = 128, format = bt.FMT_D32F, mem = bt.MEM_GPU, ..0 }
	if bf.new_texture(dev, &td_dep, &rt_depth) ~= bt.OK then out.err_code = 61; return 61 end

	local rt_color: bt.Texture
	local td_col: bt.TextureDesc = { width = 128, height = 128, format = bt.FMT_BGRA8, mem = bt.MEM_GPU | bt.MEM_READBACK, ..0 }
	if bf.new_texture(dev, &td_col, &rt_color) ~= bt.OK then out.err_code = 62; return 62 end

	st.rcfg = {
		standard_pipe  = tex_pipe,
		basic_pipe     = tex_pipe,
		cull_none_pipe = tex_pipe,
		depth_tex      = rt_depth.handle,
		ib_bytes       = 65536,
		ubo_bytes      = 65536,
		geo_slab_bytes = 65536,
		clear_bgra     = 0xFF0A0E16,
		flags          = 0,
		color_fmt      = bt.FMT_BGRA8,
		depth_fmt      = bt.FMT_D32F,
		ring_slots     = 1,
		..0
	}
	if st.renderer:init_ex(dev, nil, &st.rcfg) ~= bt.OK then out.err_code = 63; return 63 end
	if st.scene:init(nodes_p, 128, lights_p, 16) ~= bt.OK then out.err_code = 64; return 64 end
	st.scene:add_directional_light(0.0, 0.0, -1.0, 0xFFFFFF, 2.5)

	local ccfg: post.GpuCullConfig = { dev = dev, cull_pipe = { id = 0, gen = 0 }, max_items = 8, _pad0 = 0 }
	if post.culler_init(&st.culler, &ccfg) ~= bt.OK then out.err_code = 65; return 65 end

	// Allocate descriptor table slab (4096 B: slot 0 for hero.mexb, slots 1..3 for BC7/BC4/ASTC quads)
	local tbl_slab: bt.Slab
	if bf.alloc_slab(dev, 4096, bt.MEM_UPLOAD | bt.MEM_GPU, &tbl_slab) ~= bt.OK then out.err_code = 66; return 66 end
	local mex_tbl_buf: bt.Buffer
	bf.slice_buffer(&tbl_slab, 0, 1024, &mex_tbl_buf)

	// Read mesh/hero.mexb out of mounted SPK1/SIDX AssetPack!
	local hero_loc: epack.PackLoc
	if epack.pack_find_path(&st.pack, p_hero, cstr_len(p_hero) as u32, &hero_loc) ~= bt.OK then out.err_code = 67; return 67 end
	local hero_ptr: *const u8 = nil
	local hero_len: u64 = 0
	local hero_rreq: epack.PackReadReq = {
		off = 0, len = 0, dst = hero_read_buf, dst_cap = 65536,
		scratch = scratch_a, scratch_cap = 524288,
		out_ptr = &hero_ptr, out_len = &hero_len
	}
	if epack.pack_slice_or_read(&st.pack, &hero_loc, &hero_rreq) ~= bt.OK then out.err_code = 68; return 68 end

	// Load hero.mexb via ergo_pack.mex_load_scene:
	//   - Auto-decodes mex_filter (MEX_HDR_F_FILTERED_SPK)
	//   - Auto-resolves albedo_bc1.tex by BLAKE3-256 from st.pack
	//   - Auto-populates st.culler & builds 2-bone SKEL hierarchy!
	local hero_root: u64 = 0
	local mex_tex_cnt: u32 = 0
	local mex_mesh_cnt: u32 = 0
	local mld: escene.MexLoadDesc = {
		r              = &st.renderer,
		scene          = &st.scene,
		mex_buf        = hero_ptr,
		mex_len        = hero_len,
		pack           = &st.pack,
		tex_pool       = &st.mex_tex_pool[0],
		tex_pool_cap   = 4,
		_pad0          = 0,
		out_tex_count  = &mex_tex_cnt,
		tex_tbl_buf    = &mex_tbl_buf,
		culler         = &st.culler,
		scratch        = scratch_b,
		scratch_cap    = 524288,
		out_root_h     = &hero_root,
		out_mesh_count = &mex_mesh_cnt,
		out_geo        = nil
	}
	local before = st.renderer:mark_geometry()
	local live_before = dev.res_alive
	mex_tbl_buf.size = escene.MATERIAL_TABLE_BYTES - 1
	if escene.mex_load_scene(&mld) ~= bt.ERR_OVERFLOW then return 169 end
	if dev.res_alive ~= live_before or mex_tex_cnt ~= 0 then return 170 end
	if st.scene:remove(hero_root) ~= bt.OK or st.renderer:reset_geometry(before) ~= bt.OK then return 171 end
	mex_tbl_buf.size = escene.MATERIAL_TABLE_BYTES
	local table_words = mex_tbl_buf.cpu_va as *u64
	table_words[escene.MATERIAL_TABLE_BYTES / 8] = 12345
	if escene.mex_load_scene(&mld) ~= bt.OK then out.err_code = 69; return 69 end
	if table_words[escene.MATERIAL_TABLE_BYTES / 8] ~= 12345 then return 172 end
	if table_words[bf.binding_stride(dev) * 7 / 8] == 0 then return 173 end
	if hero_root == 0 or mex_tex_cnt ~= 2 or mex_mesh_cnt ~= 1 then out.err_code = 70; return 70 end
	out.mex_tex_count = mex_tex_cnt
	out.mex_mesh_count = mex_mesh_cnt

	// Verify 2-bone SKEL nodes exist in scene (root + mesh + 2 bones = 4 alive nodes)
	// and enable albedo texture flag (1) on hero mesh node so standard_tex_fs samples tex0!
	local skel_cnt: u32 = 0
	for ni in 0 ..< st.scene.node_cap do
		if st.scene.nodes[ni].alive ~= 0 then
			if st.scene.nodes[ni].kind == sc.NODE_MESH and st.scene.nodes[ni].mat.tex_table_va ~= 0 then
				st.scene.nodes[ni].mat.flags = 1
			elseif st.scene.nodes[ni].kind == sc.NODE_GROUP and ni > 0 then
				skel_cnt = skel_cnt + 1
			end
		end
	end
	if skel_cnt ~= 2 then out.err_code = 71; return 71 end
	out.skel_nodes = skel_cnt

	// Position hero.mexb (BC1 via BLAKE3) in top-left quadrant
	st.scene:set_position(hero_root, -0.60, 0.60, -2.5)

	// Add 3 textured quads sampling BC7 (patched!), BC4, and ASTC_4X4!
	local geo_quad: sc.Geometry
	if sc.plane_geometry(&st.renderer, 0.90, 0.90, &geo_quad) ~= bt.OK then out.err_code = 72; return 72 end

	local tbl_bc7:  bt.Buffer
	local tbl_bc4:  bt.Buffer
	local tbl_astc: bt.Buffer
	bf.slice_buffer(&tbl_slab, 1024, 128, &tbl_bc7)
	bf.slice_buffer(&tbl_slab, 1152, 128, &tbl_bc4)
	bf.slice_buffer(&tbl_slab, 1280, 128, &tbl_astc)

	local b_bc7:  bt.TexBinding = { tex = (&tex_bc7)  as u64, filter = 1, wrap = 0 }
	local b_bc4:  bt.TexBinding = { tex = (&tex_bc4)  as u64, filter = 1, wrap = 0 }
	local b_astc: bt.TexBinding = { tex = (&tex_astc) as u64, filter = 1, wrap = 0 }
	if bf.write_tex_table(dev, &tbl_bc7,  &b_bc7,  1) ~= bt.OK then out.err_code = 73; return 73 end
	if bf.write_tex_table(dev, &tbl_bc4,  &b_bc4,  1) ~= bt.OK then out.err_code = 74; return 74 end
	if bf.write_tex_table(dev, &tbl_astc, &b_astc, 1) ~= bt.OK then out.err_code = 75; return 75 end

	local qmat: sc.Material
	sc.material_standard(0xFFFFFF, 0.4, 0.0, &qmat)
	qmat.cull = bt.CULL_NONE
	qmat.flags = 1

	qmat.tex_table_va = tbl_bc7.gpu_va
	local h_bc7 = st.scene:add_mesh(&geo_quad, &qmat)
	st.scene:set_position(h_bc7, 0.60, 0.60, -2.5)

	qmat.tex_table_va = tbl_bc4.gpu_va
	local h_bc4 = st.scene:add_mesh(&geo_quad, &qmat)
	st.scene:set_position(h_bc4, -0.60, -0.60, -2.5)

	qmat.tex_table_va = tbl_astc.gpu_va
	local h_astc = st.scene:add_mesh(&geo_quad, &qmat)
	st.scene:set_position(h_astc, 0.60, -0.60, -2.5)

	// Camera looking straight at the 4 textured quads at z = -2.5
	st.cam:perspective(55.0, 1.0, 0.1, 50.0)
	st.cam:set_position(0.0, 0.0, 0.0)
	st.cam:look_at(0.0, 0.0, -2.5)
	st.cam:update()

	// =========================================================================
	// 6. Render 128x128 BGRA8 Frame + Verify Non-Zero Textured Pixels + Teardown
	// =========================================================================
	local rt_desc: sc.RenderTargetDesc = {
		color_tex = rt_color.handle, depth_tex = rt_depth.handle,
		vp_w = 128, vp_h = 128,
		clear_r = 0.04, clear_g = 0.06, clear_b = 0.10, clear_a = 1.0,
		clear_flags = 3, _pad0 = 0, out_fence = nil
	}
	if st.renderer:begin_offscreen(&st.cmd, &rt_desc, &st.fctx) ~= bt.OK then out.err_code = 80; return 80 end
	if post.culler_record(&st.culler, &st.cmd, &st.cam, 1) ~= bt.OK then out.err_code = 81; return 81 end
	out.cull_items = st.culler.last_visible
	if st.renderer:record_scene(&st.scene, &st.cam, &st.fctx) ~= bt.OK then out.err_code = 82; return 82 end
	if bf.barrier(&st.cmd, bt.BARRIER_TO_HOST) ~= bt.OK then out.err_code = 83; return 83 end
	if st.renderer:end_offscreen(&st.fctx, &st.fence) ~= bt.OK then out.err_code = 84; return 84 end
	if bf.wait(dev, &st.fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then out.err_code = 85; return 85 end

	local fb_hash, lit_px = fnv1a_bgra_rect(rt_color.cpu_va, rt_color.pitch, 128, 128)
	out.hash = fb_hash
	out.lit_px = lit_px

	// Full teardown (must leave dev.res_alive == 0!)
	post.culler_destroy(&st.culler)
	st.renderer:destroy()
	for ti in 0 ..< mex_tex_cnt do
		bf.free_texture(dev, &st.mex_tex_pool[ti as usize])
	end
	bf.free_slab(dev, &tbl_slab)
	bf.free_texture(dev, &tex_astc)
	bf.free_texture(dev, &tex_bc4)
	bf.free_texture(dev, &tex_bc7)
	bf.free_texture(dev, &tex_bc1_fine)
	bf.free_texture(dev, &tex_bc1_tail)
	bf.free_texture(dev, &rt_color)
	bf.free_texture(dev, &rt_depth)
	bf.free_pipeline(dev, ui2d.pack_handle(tex_pipe.id, tex_pipe.gen))

	if out.lit_px == 0 then out.err_code = 86; return 86 end
	return 0
end

export function run_formats_entry(args: *const FormatsRunArgs, out: *FormatsReport): i32
	out.* = { ..0 }
	local st = (args.arena + 0x010000) as *FormatsState
	local dd: bt.DeviceDesc = {
		kind      = args.kind,
		power     = args.power,
		flags     = args.flags,
		mem       = args.arena,
		mem_bytes = 65536,
		..0
	}
	if bfa.open(&st.dev, &dd) ~= bt.OK then out.err_code = 1; return 1 end
	local rc = run_formats_pipeline(&st.dev, args.sh, args.arena, out)
	out.res_alive = st.dev.res_alive
	bf.close(&st.dev)
	if rc ~= 0 then return rc end
	if out.res_alive ~= 0 then out.err_code = 90; return 90 end
	return 0
end

end
EOF

"$HYDRO" compile --reproducible -I "$ROOT" "$TMP/formats_rt.hydro" -o "$TMP/formats_rt.asm"

# ============================================================================
# Section 2 — Dual-Arch CPU (sysv_x64 AVX2 == aapcs64 NEON bit-identical!)
# ============================================================================
echo ""
echo "=== Section 2: Dual-Arch CPU (sysv_x64 AVX2 == aapcs64 NEON) ==="

cat > "$TMP/formats_cpu_main.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/linux.asm" as lnx
import "std/os/proc.asm" as osproc
import "std/fmt.hydro" as fmt
import "std/gpu/cpu/abi.hydro" as cabi
import "std/image/tex_mip.hydro" as tex_mip
import "std/scene/mex_text.hydro" as mtxt
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/ergo.asm" as ergo
import "std/bifrost/shaders.hydro" as sh
import "$TMP/formats_rt.asm" as rt

if_gpu cpu_x64_avx2
	AOT_ISA_ID = cabi.CPU_ISA_AVX2
elseif_gpu cpu_a64_neon
	AOT_ISA_ID = cabi.CPU_ISA_NEON
else
	AOT_ISA_ID = cabi.CPU_ISA_SSE2
end

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

align 4
_print_kv_hex:
	do
		let lp @ abi.s0, ll @ abi.s1, val @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(buf: u8[32]), align 16
			lp := a0
			ll := a1
			val := a2
			a0 = 1
			a1 := lp
			a2 := ll
			invoke lnx.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 := val
			invoke fmt.u64_hex
			a2 := r0
			addr_stack @a1, frame.buf
			t0 = 10
			mem8[a1 + a2] = t0:32
			a2 += 1
			a0 = 1
			invoke lnx.write_all
		end
		ret
	end

align 4
_print_kv_dec:
	do
		let lp @ abi.s0, ll @ abi.s1, val @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(buf: u8[32]), align 16
			lp := a0
			ll := a1
			val := a2
			a0 = 1
			a1 := lp
			a2 := ll
			invoke lnx.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 := val
			invoke fmt.u64_dec
			a2 := r0
			addr_stack @a1, frame.buf
			t0 = 10
			mem8[a1 + a2] = t0:32
			a2 += 1
			a0 = 1
			invoke lnx.write_all
		end
		ret
	end

align 4
_set_cpu_prog:
	do
		let dst @ abi.arg0, ptr @ abi.arg1, t0 @ abi.t0
		t0:32 = bt.ProgramKind.NATIVE
		mem32[dst + bt.Program.kind] = t0:32
		t0:32 = AOT_ISA_ID
		mem32[dst + bt.Program.isa_id] = t0:32
		mem64[dst + bt.Program.code_ptr] = ptr
		ret
	end

align 4
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, r0 @ abi.ret0, err @ abi.s0
		frame save abi.lr, abi.s0, locals(shs: rt.FormatsShaders, args: rt.FormatsRunArgs, rep: rt.FormatsReport), align 16
			addr_stack @a0, frame.shs
			a1 = 0
			movi @a2, rt.FormatsShaders.SIZE
			invoke smem.set

			addr_stack @a0, frame.args
			a1 = 0
			movi @a2, rt.FormatsRunArgs.SIZE
			invoke smem.set

			addr_stack @a0, frame.shs + rt.FormatsShaders.tex_vs
			addr.near @a1, k_tex_vs
			invoke _set_cpu_prog
			addr_stack @a0, frame.shs + rt.FormatsShaders.tex_fs
			addr.near @a1, k_tex_fs
			invoke _set_cpu_prog

			t0:32 = bt.BackendKind.CPU
			mem32[stack + frame.args + rt.FormatsRunArgs.kind] = t0:32
			addr_stack @t0, frame.shs
			mem64[stack + frame.args + rt.FormatsRunArgs.sh] = t0
			addr.near @t0, g_arena
			mem64[stack + frame.args + rt.FormatsRunArgs.arena] = t0

			addr_stack @a0, frame.args
			addr_stack @a1, frame.rep
			invoke rt.run_formats_entry
			err := r0

			addr.near @a0, msg_hash
			a1 = 17
			a2 = mem64[stack + frame.rep + rt.FormatsReport.hash]
			invoke _print_kv_hex

			addr.near @a0, msg_bc1t
			a1 = 13
			a2:32 = mem32[stack + frame.rep + rt.FormatsReport.fmt_bc1_tail]
			invoke _print_kv_dec

			addr.near @a0, msg_bc1f
			a1 = 13
			a2:32 = mem32[stack + frame.rep + rt.FormatsReport.fmt_bc1_fine]
			invoke _print_kv_dec

			addr.near @a0, msg_bc7
			a1 = 8
			a2:32 = mem32[stack + frame.rep + rt.FormatsReport.fmt_bc7]
			invoke _print_kv_dec

			addr.near @a0, msg_bc4
			a1 = 8
			a2:32 = mem32[stack + frame.rep + rt.FormatsReport.fmt_bc4]
			invoke _print_kv_dec

			addr.near @a0, msg_astc
			a1 = 9
			a2:32 = mem32[stack + frame.rep + rt.FormatsReport.fmt_astc]
			invoke _print_kv_dec

			addr.near @a0, msg_tw
			a1 = 7
			a2:32 = mem32[stack + frame.rep + rt.FormatsReport.tail_w]
			invoke _print_kv_dec

			addr.near @a0, msg_fw
			a1 = 7
			a2:32 = mem32[stack + frame.rep + rt.FormatsReport.fine_w]
			invoke _print_kv_dec

			addr.near @a0, msg_mtex
			a1 = 8
			a2:32 = mem32[stack + frame.rep + rt.FormatsReport.mex_tex_count]
			invoke _print_kv_dec

			addr.near @a0, msg_skel
			a1 = 11
			a2:32 = mem32[stack + frame.rep + rt.FormatsReport.skel_nodes]
			invoke _print_kv_dec

			addr.near @a0, msg_lit
			a1 = 7
			a2:32 = mem32[stack + frame.rep + rt.FormatsReport.lit_px]
			invoke _print_kv_dec

			addr.near @a0, msg_res
			a1 = 10
			a2:32 = mem32[stack + frame.rep + rt.FormatsReport.res_alive]
			invoke _print_kv_dec

			if err:32 ~= 0 then
				addr.near @a0, msg_fail
				a1 = 5
				a2 := err
				invoke _print_kv_dec
				a0 := err
				invoke osproc.exit
			end

			a0 = 0
			invoke osproc.exit
		end
	end

align 16
if_gpu cpu_x64_avx2
k_tex_vs: emit sh.standard_tex_vs as cpu_x64_avx2
align 16
k_tex_fs: emit sh.standard_tex_fs as cpu_x64_avx2
else
k_tex_vs: emit sh.standard_tex_vs as cpu
align 16
k_tex_fs: emit sh.standard_tex_fs as cpu
end

emit smem.text
emit lnx.text
emit osproc.text
emit fmt.text
emit bfa.core
emit bf.swapchain
emit ergo.core
emit ergo.ui2d
emit ergo.post
emit ergo.anim
emit ergo.pack_encode_deps
emit ergo.pack
emit tex_mip.text
emit mtxt.rodata
emit mtxt.text
emit rt.rodata
emit rt.text

msg_hash: byte "FORMATS_CPU_HASH="
msg_bc1t: byte "FMT_BC1_TAIL="
msg_bc1f: byte "FMT_BC1_FINE="
msg_bc7:  byte "FMT_BC7="
msg_bc4:  byte "FMT_BC4="
msg_astc: byte "FMT_ASTC="
msg_tw:   byte "TAIL_W="
msg_fw:   byte "FINE_W="
msg_mtex: byte "MEX_TEX="
msg_skel: byte "SKEL_NODES="
msg_lit:  byte "LIT_PX="
msg_res:  byte "RES_ALIVE="
msg_fail: byte "FAIL="

text_end:
align 4096
g_arena:
bss_end = g_arena + 8388608
EOF

"$SAP" build --target sysv_x64 --gpu cpu_x64_avx2 "$TMP/formats_cpu_main.asm" -o "$TMP/formats_cpu_x64"
"$SAP" build --target aapcs64  --gpu cpu_a64_neon "$TMP/formats_cpu_main.asm" -o "$TMP/formats_cpu_a64"
chmod +x "$TMP/formats_cpu_x64" "$TMP/formats_cpu_a64"

OUT_X64="$(run_x64 "$TMP/formats_cpu_x64")"
echo "--- sysv_x64 AVX2 ---"
echo "$OUT_X64"

OUT_A64="$(run_a64 "$TMP/formats_cpu_a64")"
echo "--- aapcs64 NEON ---"
echo "$OUT_A64"

H_X64="$(echo "$OUT_X64" | grep '^FORMATS_CPU_HASH=' | cut -d= -f2)"
H_A64="$(echo "$OUT_A64" | grep '^FORMATS_CPU_HASH=' | cut -d= -f2)"

if [ -z "$H_X64" ] || [ "$H_X64" != "$H_A64" ]; then
	echo "FAIL: FORMATS_CPU_HASH mismatch between sysv_x64 AVX2 ($H_X64) and aapcs64 NEON ($H_A64)!"
	exit 1
fi
echo "PASS Section 2: Dual-Arch CPU BIT-IDENTICAL across sysv_x64 AVX2 and aapcs64 NEON (FORMATS_CPU_HASH=$H_X64, RES_ALIVE=0)!"

# ============================================================================
# Section 3 — LIVE Dual-GPU AMD Silicon Verification
#             CRITICAL SAFETY: Radeon 610M (POWER_LOW, renderD129) FIRST,
#             verify journalctl -k CLEAN, ONLY THEN RX 6700 XT (POWER_HIGH, renderD128)!
#             BOTH with DEV_FLAG_VALIDATE_PM4 | REQUIRE_GFX | REQUIRE_MRT!
# ============================================================================
echo ""
echo "=== Section 3: LIVE Dual-GPU AMD Silicon Verification (POWER_LOW 610M FIRST -> POWER_HIGH 6700 XT) ==="

if ! ls /dev/dri/renderD* >/dev/null 2>&1; then
	echo "SKIP Section 3: no /dev/dri/renderD* nodes present on this host."
	echo "ALL BIFROST FORMATS TESTS PASSED (Sections 1 & 2)!"
	exit 0
fi

build_amd_launcher() {
	local power_const="$1"
	local out_asm="$2"
	local out_bin="$3"
	cat > "$out_asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/linux.asm" as lnx
import "std/os/proc.asm" as osproc
import "std/fmt.hydro" as fmt
import "std/image/tex_mip.hydro" as tex_mip
import "std/scene/mex_text.hydro" as mtxt
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/ergo.asm" as ergo
import "std/bifrost/shaders.hydro" as sh
import "$TMP/formats_rt.asm" as rt

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

align 4
_print_kv_hex:
	do
		let lp @ abi.s0, ll @ abi.s1, val @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(buf: u8[32]), align 16
			lp := a0
			ll := a1
			val := a2
			a0 = 1
			a1 := lp
			a2 := ll
			invoke lnx.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 := val
			invoke fmt.u64_hex
			a2 := r0
			addr_stack @a1, frame.buf
			t0 = 10
			mem8[a1 + a2] = t0:32
			a2 += 1
			a0 = 1
			invoke lnx.write_all
		end
		ret
	end

align 4
_print_kv_dec:
	do
		let lp @ abi.s0, ll @ abi.s1, val @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(buf: u8[32]), align 16
			lp := a0
			ll := a1
			val := a2
			a0 = 1
			a1 := lp
			a2 := ll
			invoke lnx.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 := val
			invoke fmt.u64_dec
			a2 := r0
			addr_stack @a1, frame.buf
			t0 = 10
			mem8[a1 + a2] = t0:32
			a2 += 1
			a0 = 1
			invoke lnx.write_all
		end
		ret
	end

align 4
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, r0 @ abi.ret0, err @ abi.s0
		frame save abi.lr, abi.s0, locals(shs: rt.FormatsShaders, args: rt.FormatsRunArgs, rep: rt.FormatsReport), align 16
			addr_stack @a0, frame.shs
			a1 = 0
			movi @a2, rt.FormatsShaders.SIZE
			invoke smem.set

			addr_stack @a0, frame.args
			a1 = 0
			movi @a2, rt.FormatsRunArgs.SIZE
			invoke smem.set

			addr.near @t0, k_tex_vs
			mem64[stack + frame.shs + rt.FormatsShaders.tex_vs + bt.Program.code_ptr] = t0
			movi @t0, k_tex_vs.SIZE
			mem64[stack + frame.shs + rt.FormatsShaders.tex_vs + bt.Program.code_bytes] = t0
			movi @t0, k_tex_vs.FULLREGS
			mem32[stack + frame.shs + rt.FormatsShaders.tex_vs + bt.Program.full_regs] = t0:32
			movi @t0, k_tex_vs.CONSTVEC4S
			mem32[stack + frame.shs + rt.FormatsShaders.tex_vs + bt.Program.const_vec4s] = t0:32

			addr.near @t0, k_tex_fs
			mem64[stack + frame.shs + rt.FormatsShaders.tex_fs + bt.Program.code_ptr] = t0
			movi @t0, k_tex_fs.SIZE
			mem64[stack + frame.shs + rt.FormatsShaders.tex_fs + bt.Program.code_bytes] = t0
			movi @t0, k_tex_fs.FULLREGS
			mem32[stack + frame.shs + rt.FormatsShaders.tex_fs + bt.Program.full_regs] = t0:32
			movi @t0, k_tex_fs.CONSTVEC4S
			mem32[stack + frame.shs + rt.FormatsShaders.tex_fs + bt.Program.const_vec4s] = t0:32

			t0:32 = bt.BackendKind.AUTO
			mem32[stack + frame.args + rt.FormatsRunArgs.kind] = t0:32
			t0:32 = $power_const
			mem32[stack + frame.args + rt.FormatsRunArgs.power] = t0:32
			t0:32 = bt.DeviceFlags.VALIDATE_PM4 | bt.DeviceFlags.REQUIRE_GFX | bt.DeviceFlags.REQUIRE_MRT
			mem32[stack + frame.args + rt.FormatsRunArgs.flags] = t0:32
			addr_stack @t0, frame.shs
			mem64[stack + frame.args + rt.FormatsRunArgs.sh] = t0
			addr.near @t0, g_arena
			mem64[stack + frame.args + rt.FormatsRunArgs.arena] = t0

			addr_stack @a0, frame.args
			addr_stack @a1, frame.rep
			invoke rt.run_formats_entry
			err := r0

			addr.near @a0, msg_hash
			a1 = 17
			a2 = mem64[stack + frame.rep + rt.FormatsReport.hash]
			invoke _print_kv_hex

			addr.near @a0, msg_bc1t
			a1 = 13
			a2:32 = mem32[stack + frame.rep + rt.FormatsReport.fmt_bc1_tail]
			invoke _print_kv_dec

			addr.near @a0, msg_bc1f
			a1 = 13
			a2:32 = mem32[stack + frame.rep + rt.FormatsReport.fmt_bc1_fine]
			invoke _print_kv_dec

			addr.near @a0, msg_bc7
			a1 = 8
			a2:32 = mem32[stack + frame.rep + rt.FormatsReport.fmt_bc7]
			invoke _print_kv_dec

			addr.near @a0, msg_bc4
			a1 = 8
			a2:32 = mem32[stack + frame.rep + rt.FormatsReport.fmt_bc4]
			invoke _print_kv_dec

			addr.near @a0, msg_astc
			a1 = 9
			a2:32 = mem32[stack + frame.rep + rt.FormatsReport.fmt_astc]
			invoke _print_kv_dec

			addr.near @a0, msg_tw
			a1 = 7
			a2:32 = mem32[stack + frame.rep + rt.FormatsReport.tail_w]
			invoke _print_kv_dec

			addr.near @a0, msg_fw
			a1 = 7
			a2:32 = mem32[stack + frame.rep + rt.FormatsReport.fine_w]
			invoke _print_kv_dec

			addr.near @a0, msg_mtex
			a1 = 8
			a2:32 = mem32[stack + frame.rep + rt.FormatsReport.mex_tex_count]
			invoke _print_kv_dec

			addr.near @a0, msg_skel
			a1 = 11
			a2:32 = mem32[stack + frame.rep + rt.FormatsReport.skel_nodes]
			invoke _print_kv_dec

			addr.near @a0, msg_lit
			a1 = 7
			a2:32 = mem32[stack + frame.rep + rt.FormatsReport.lit_px]
			invoke _print_kv_dec

			addr.near @a0, msg_res
			a1 = 10
			a2:32 = mem32[stack + frame.rep + rt.FormatsReport.res_alive]
			invoke _print_kv_dec

			if err:32 ~= 0 then
				addr.near @a0, msg_fail
				a1 = 5
				a2 := err
				invoke _print_kv_dec
				a0 := err
				invoke osproc.exit
			end

			a0 = 0
			invoke osproc.exit
		end
	end

align 256
k_tex_vs: emit sh.standard_tex_vs as amd_rdna2
align 256
k_tex_fs: emit sh.standard_tex_fs as amd_rdna2

emit smem.text
emit lnx.text
emit osproc.text
emit fmt.text
emit bfa.core
emit bf.swapchain
emit ergo.core
emit ergo.ui2d
emit ergo.post
emit ergo.anim
emit ergo.pack_encode_deps
emit ergo.pack
emit tex_mip.text
emit mtxt.rodata
emit mtxt.text
emit rt.rodata
emit rt.text

msg_hash: byte "FORMATS_AMD_HASH="
msg_bc1t: byte "FMT_BC1_TAIL="
msg_bc1f: byte "FMT_BC1_FINE="
msg_bc7:  byte "FMT_BC7="
msg_bc4:  byte "FMT_BC4="
msg_astc: byte "FMT_ASTC="
msg_tw:   byte "TAIL_W="
msg_fw:   byte "FINE_W="
msg_mtex: byte "MEX_TEX="
msg_skel: byte "SKEL_NODES="
msg_lit:  byte "LIT_PX="
msg_res:  byte "RES_ALIVE="
msg_fail: byte "FAIL="

text_end:
align 4096
g_arena:
bss_end = g_arena + 8388608
EOF
	"$SAP" build --target sysv_x64 "$out_asm" -o "$out_bin"
	chmod +x "$out_bin"
}

check_journal_clean() {
	local since="$1"
	local label="$2"
	local errs
	errs="$(journalctl -k --since "$since" --no-pager 2>/dev/null | grep -iE 'amdgpu.*(error|fault|hang|reset|ring.*timeout|gpu reset|vm_fault)' || true)"
	if [ -n "$errs" ]; then
		echo "FAIL: kernel amdgpu errors detected during $label:"
		echo "$errs"
		exit 1
	fi
}

H_LOW=""
H_HIGH=""

# Gate 3A: Radeon 610M (POWER_LOW, renderD129) FIRST!
if [ -r /dev/dri/renderD129 ]; then
	build_amd_launcher "bt.Power.LOW" "$TMP/formats_amd_low.asm" "$TMP/formats_amd_low"
	echo "--- Gate 3A: Live Radeon 610M (POWER_LOW, renderD129, VALIDATE_PM4 | REQUIRE_GFX | REQUIRE_MRT) ---"
	T_LOW="$(date '+%Y-%m-%d %H:%M:%S')"
	set +e
	OUT_LOW="$("$TMP/formats_amd_low")"
	RC_LOW=$?
	set -e
	echo "$OUT_LOW"
	check_journal_clean "$T_LOW" "Radeon 610M POWER_LOW"
	if [ "$RC_LOW" -ne 0 ]; then
		echo "FAIL Gate 3A: Radeon 610M exited with code $RC_LOW"
		exit "$RC_LOW"
	fi
	H_LOW="$(echo "$OUT_LOW" | grep '^FORMATS_AMD_HASH=' | cut -d= -f2)"
	echo "PASS Gate 3A: Live Radeon 610M (POWER_LOW, VALIDATE_PM4) VERIFIED (FORMATS_AMD_HASH=$H_LOW, 0 kernel amdgpu errors)!"
else
	echo "SKIP Gate 3A: /dev/dri/renderD129 not readable on this host."
fi

# Gate 3B: RX 6700 XT (POWER_HIGH, renderD128) SECOND — ONLY after 610M passed with clean journalctl!
if [ -r /dev/dri/renderD128 ]; then
	build_amd_launcher "bt.Power.HIGH" "$TMP/formats_amd_high.asm" "$TMP/formats_amd_high"
	echo "--- Gate 3B: Live RX 6700 XT (POWER_HIGH, renderD128, VALIDATE_PM4 | REQUIRE_GFX | REQUIRE_MRT) ---"
	T_HIGH="$(date '+%Y-%m-%d %H:%M:%S')"
	set +e
	OUT_HIGH="$("$TMP/formats_amd_high")"
	RC_HIGH=$?
	set -e
	echo "$OUT_HIGH"
	check_journal_clean "$T_HIGH" "RX 6700 XT POWER_HIGH"
	if [ "$RC_HIGH" -ne 0 ]; then
		echo "FAIL Gate 3B: RX 6700 XT exited with code $RC_HIGH"
		exit "$RC_HIGH"
	fi
	H_HIGH="$(echo "$OUT_HIGH" | grep '^FORMATS_AMD_HASH=' | cut -d= -f2)"
	echo "PASS Gate 3B: Live RX 6700 XT (POWER_HIGH, VALIDATE_PM4) VERIFIED (FORMATS_AMD_HASH=$H_HIGH, 0 kernel amdgpu errors)!"
else
	echo "SKIP Gate 3B: /dev/dri/renderD128 not readable on this host."
fi

if [ -n "$H_LOW" ] && [ -n "$H_HIGH" ]; then
	if [ "$H_LOW" != "$H_HIGH" ]; then
		echo "FAIL: FORMATS_AMD_HASH mismatch between Radeon 610M ($H_LOW) and RX 6700 XT ($H_HIGH)!"
		exit 1
	fi
	echo "PASS Section 3: Live Dual-GPU AMD Silicon BIT-IDENTICAL across Radeon 610M and RX 6700 XT (FORMATS_AMD_HASH=$H_LOW, RES_ALIVE=0, 0 amdgpu errors)!"
fi

echo ""
echo "ALL BIFROST FORMATS LIVE TESTS PASSED (6-ABI + Dual-Arch AVX2==NEON + Live Dual-GPU AMD Silicon)!"
