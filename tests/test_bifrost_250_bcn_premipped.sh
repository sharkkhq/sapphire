#!/usr/bin/env bash
# tests/test_bifrost_250_bcn_premipped.sh — Issue #250 Verification:
#   1. 6-ABI --check-unemitted --std-pin --pin-safe --lint --fmt (0 findings) on all modified modules
#   2. Reproducibility check on std/bifrost/ergo_assets.hydro
#   3. Dual-arch CPU (sysv_x64 native + aapcs64 QEMU) + live AMD GPU (driver_amd) runtime verification:
#      - ergo.tex_create_premipped with real encoded BC1, BC3, BC4, BC5, BC7 (+ ASTC_4X4 on CPU)
#        8x8 -> 4x4 -> 2x2 -> 1x1 multi-mip chains (distinct solid colors per mip level)
#      - Fragment shader sampling mips 0, 1, 2, 3 and verifying exact RGBA readback on CPU & AMD
#      - Negative tests: truncated mip_data_len -> INVALID, BC6H_UF16 on CPU -> UNSUPPORTED,
#        ASTC_4X4 on AMD -> UNSUPPORTED
#      - Zero duplicate symbols when emitting BOTH bfa.core AND ergo.pack_deps (+ ergo.assets)
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_bifrost_250.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 6-ABI Contract, Pin-Safety, Lint & Fmt Proofs ==="
for f in \
	std/gpu/cpu/abi.hydro \
	std/bifrost/core.asm \
	std/bifrost/drivers/cpu.asm \
	std/gpu/intel/mi_regs.asm \
	std/bifrost/drivers/intel.asm \
	std/bifrost/ergo_assets.hydro \
	std/bifrost/ergo.asm; do
	"$SAP" check --target sysv_x64,aapcs64,win64_x64,darwin_x64,darwin_a64,win64_a64 \
		--check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/$f" >/dev/null
done
echo "PASS 1: All 7 modified modules proven clean across all 6 ABIs (0 findings)!"

echo "=== 2. ergo_assets.asm Reproducibility Check ==="
(cd "$ROOT" && "$HYDRO" compile --reproducible std/bifrost/ergo_assets.hydro -o "$TMP/ergo_assets_repro.asm")
compare_hydro_assembly "$SAP" "$ROOT/std/bifrost/ergo_assets.hydro" "$TMP/ergo_assets_repro.asm"
echo "PASS 2: std/bifrost/ergo_assets.hydro matches the reproducible Hydro build after formatting!"

echo "=== 3. Dual-Arch CPU + Live AMD GPU BCn/ASTC + tex_create_premipped Runtime Test ==="
cat > "$TMP/t250.hydro" <<'EOF'
module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/ergo_assets.hydro" as ast
import "std/bifrost/scene.hydro" as scene
import "std/image/tex_codec.hydro" as tcodec

const TEX_FMT_BC1:      u16 = 1
const TEX_FMT_BC3:      u16 = 3
const TEX_FMT_BC4:      u16 = 4
const TEX_FMT_BC5:      u16 = 5
const TEX_FMT_BC7:      u16 = 7
const TEX_FMT_ASTC_4X4: u16 = 8

export struct Progs250
	vs: bt.Program
	fs: bt.Program
end

export struct State250
	dev:      bt.Device
	cmd:      bt.Cmd
	mem:      [131072]u8
	rgba_tmp: [256]u8   // up to 8x8x4 = 256B
	mip_buf:  [340]u8   // (64 + 16 + 4 + 1) packed 32-bit texels
end

struct TexLink
	uv: f32x2
end

export shader vertex tex_vs
	input  pos: f32x4 @ in_pos
	input  uv:  f32x4 @ in_uv
	output clip: f32x4 @ clip_pos
	output link: TexLink @ varyings
	clip = pos
	link.uv = uv.xy
end

export shader fragment tex_fs
	texture tex0: texture2d @ 0
	mrt 0, rgba
	input  link: TexLink @ varyings
	output out_col: f32x4 @ mrt0
	out_col = sample2d(tex0, link.uv)
end

region text

function fill_solid(buf: *u8, count: u32, r: u8, g: u8, b: u8, a: u8)
	for i in 0 ..< count do
		local off: usize = (i as usize) * 4
		buf[off + 0] = r
		buf[off + 1] = g
		buf[off + 2] = b
		buf[off + 3] = a
	end
end

function read_px(base: u64, pitch: u32, x: u32, y: u32): u32
	local off: u64 = (y as u64) * (pitch as u64) + (x as u64) * 4
	local p = (base + off) as *const u32
	return p[0]
end

// BGRA8 pixel channel tolerance check (expected R, G, B, A in 0..255, tol in 0..255)
function check_bgra(px: u32, er: u32, eg: u32, eb: u32, ea: u32, tol: u32): bool
	local b: u32 = px & 255
	local g: u32 = (px >> 8) & 255
	local r: u32 = (px >> 16) & 255
	local a: u32 = (px >> 24) & 255
	local dr: u32 = 0
	if r >= er then dr = r - er else dr = er - r end
	local dg: u32 = 0
	if g >= eg then dg = g - eg else dg = eg - g end
	local db: u32 = 0
	if b >= eb then db = b - eb else db = eb - b end
	local da: u32 = 0
	if a >= ea then da = a - ea else da = ea - a end
	if dr > tol or dg > tol or db > tol or da > tol then
		return false
	end
	return true
end

function write_quad(vp: *f32, idx: u32, x0: f32, x1: f32, u_max: f32)
	// 6 vertices * 12 floats (pos: f32x4 @ +0, col: f32x4 @ +16, uv: f32x4 @ +32; stride = 48B)
	local base: usize = (idx as usize) * 72
	// Tri 0: (x0,-1), (x1,-1), (x1,1)
	vp[base +  0] = x0; vp[base +  1] = -1.0; vp[base +  2] = 0.0; vp[base +  3] = 1.0
	vp[base +  8] = 0.0; vp[base +  9] = 0.0; vp[base + 10] = 0.0; vp[base + 11] = 0.0

	vp[base + 12] = x1; vp[base + 13] = -1.0; vp[base + 14] = 0.0; vp[base + 15] = 1.0
	vp[base + 20] = u_max; vp[base + 21] = 0.0; vp[base + 22] = 0.0; vp[base + 23] = 0.0

	vp[base + 24] = x1; vp[base + 25] = 1.0; vp[base + 26] = 0.0; vp[base + 27] = 1.0
	vp[base + 32] = u_max; vp[base + 33] = u_max; vp[base + 34] = 0.0; vp[base + 35] = 0.0

	// Tri 1: (x0,-1), (x1,1), (x0,1)
	vp[base + 36] = x0; vp[base + 37] = -1.0; vp[base + 38] = 0.0; vp[base + 39] = 1.0
	vp[base + 44] = 0.0; vp[base + 45] = 0.0; vp[base + 46] = 0.0; vp[base + 47] = 0.0

	vp[base + 48] = x1; vp[base + 49] = 1.0; vp[base + 50] = 0.0; vp[base + 51] = 1.0
	vp[base + 56] = u_max; vp[base + 57] = u_max; vp[base + 58] = 0.0; vp[base + 59] = 0.0

	vp[base + 60] = x0; vp[base + 61] = 1.0; vp[base + 62] = 0.0; vp[base + 63] = 1.0
	vp[base + 68] = 0.0; vp[base + 69] = u_max; vp[base + 70] = 0.0; vp[base + 71] = 0.0
end

// Encode an 8x8 -> 4x4 -> 2x2 -> 1x1 4-mip chain with distinct solid colors per mip:
//   mip 0 (8x8): (r0,g0,b0,a0)
//   mip 1 (4x4): (r1,g1,b1,a1)
//   mip 2 (2x2): (r2,g2,b2,a2)
//   mip 3 (1x1): (r3,g3,b3,a3)
// Returns total encoded bytes, or 0 on error.
function encode_4mip_chain(st: *State250, codec_fmt: u16, c0: u32, c1: u32, c2: u32, c3: u32): u64
	local colors: [4]u32
	colors[0] = c0
	colors[1] = c1
	colors[2] = c2
	colors[3] = c3
	local off: usize = 0
	local mw: u32 = 8
	local mh: u32 = 8
	for m in 0 ..< 4 do
		local c: u32 = colors[m]
		local r: u8 = (c & 255) as u8
		local g: u8 = ((c >> 8) & 255) as u8
		local b: u8 = ((c >> 16) & 255) as u8
		local a: u8 = ((c >> 24) & 255) as u8
		fill_solid(&st.rgba_tmp[0], mw * mh, r, g, b, a)
		local dst = ((&st.mip_buf[0] as usize) + off) as *u8
		local written, err = tcodec.encode_blocks(codec_fmt, &st.rgba_tmp[0], mw, mh, dst, 256 - off)
		if err ~= 0 or written == 0 then return 0 end
		off = off + written
		mw = mw >> 1
		mh = mh >> 1
	end
	return off as u64
end

struct FmtRunCtx
	ib_buf:  *const bt.Buffer
	tbl_buf: *const bt.Buffer
	rt_col:  *const bt.Texture
	pipe:    *const bt.Handle
	vb_va:   u64
end

struct FmtTestCase
	bf_fmt:    u32
	codec_fmt: u16
	_pad0:     u16
	c0:        u32
	c1:        u32
	c2:        u32
	c3:        u32
	e0:        u32
	e1:        u32
	e2:        u32
	e3:        u32
	err_base:  i32
	wrap:      u32
end

function test_format_4mip(st: *State250, rctx: *const FmtRunCtx, tc: *const FmtTestCase): i32
	local total_len: u64 = 0
	local packed_color = tc.bf_fmt == bt.FMT_RGB10A2 or tc.bf_fmt == bt.FMT_R11G11B10F
	local tolerance: u32 = 8
	if packed_color then
		tolerance = 0
		local pixels = (&st.mip_buf[0]) as *u32
		// At x=8 the sample is 75% of the way from column 3 to column 4.
		for i in 0 ..< 64 do
			if (i & 7) < 4 then pixels[i] = tc.c1 else pixels[i] = tc.c0 end
		end
		for i in 64 ..< 80 do pixels[i] = tc.c1 end
		for i in 80 ..< 84 do pixels[i] = tc.c2 end
		pixels[84] = tc.c3
		total_len = 340
	elseif tc.codec_fmt == 0 then
		// Four 8x8 blocks, then one per tail level. Index zero selects endpoint zero.
		local words = (&st.mip_buf[0]) as *u64
		local stride: usize = 2
		if tc.bf_fmt == bt.FMT_BC4_SNORM then stride = 1 end
		for block in 0 ..< 7 do
			local pos = (block as usize) * stride
			words[pos] = 0x40
			if tc.bf_fmt == bt.FMT_BC2 or tc.bf_fmt == bt.FMT_BC2_SRGB then
				words[pos] = 0xAAAAAAAAAAAAAAAA
				words[pos + 1] = 0x8000 // RGB565 red 16/31
				if tc.wrap == bt.WRAP_MIRROR and (block == 1 or block == 3) then words[pos + 1] = 0x07E0 end
			elseif tc.bf_fmt == bt.FMT_BC5_SNORM then
				words[pos + 1] = 0x81 // -1 clamps to zero on BGRA8 export
			elseif tc.bf_fmt == bt.FMT_BC6H_SF16 then
				// Mode 11: explicit 10-bit endpoints, signed red ~1.0.
				words[pos] = 3 | (248 << 5)
				words[pos + 1] = 0
			end
		end
		total_len = (stride * 56) as u64
	else
		total_len = encode_4mip_chain(st, tc.codec_fmt, tc.c0, tc.c1, tc.c2, tc.c3)
	end
	if total_len == 0 then return tc.err_base + 1 end

	local tex: bt.Texture
	local pdesc: ast.PremippedTextureDesc = {
		dev          = &st.dev,
		mip_data     = &st.mip_buf[0],
		mip_data_len = total_len,
		width        = 8,
		height       = 8,
		format       = tc.bf_fmt,
		mip_levels   = bt.MIP_LEVELS_AUTO,
		mem_flags    = bt.MEM_UPLOAD | bt.MEM_GPU,
		filter       = bt.FILTER_NEAREST_MIPMAP_NEAREST,
		wrap         = tc.wrap,
		_pad0        = 0,
		out_tex      = &tex
	}
	local rc = ast.tex_create_premipped(&pdesc)
	if rc ~= bt.OK then return tc.err_base + 2 end
	if tex.mip_levels ~= 4 then
		bf.free_texture(&st.dev, &tex)
		return tc.err_base + 3
	end

	local sampled: scene.Texture2D = {
		tex = &tex, min_filter = scene.NEAREST_MIPMAP_NEAREST_FILTER,
		mag_filter = scene.NEAREST_FILTER, wrap = tc.wrap, generate_mipmaps = 1, ..0
	}
	if packed_color then
		sampled.min_filter = scene.LINEAR_MIPMAP_NEAREST_FILTER
		sampled.mag_filter = scene.LINEAR_FILTER
	end
	rc = scene.texture2d_bind_table(&st.dev, rctx.tbl_buf, &sampled, 1)
	if rc ~= bt.OK then
		bf.free_texture(&st.dev, &tex)
		return tc.err_base + 4
	end

	rc = bf.begin(&st.dev, &st.cmd, rctx.ib_buf)
	if rc ~= bt.OK then bf.free_texture(&st.dev, &tex); return tc.err_base + 5 end

	local pass: bt.Pass = {
		color_count = 1,
		vp = { x = 0, y = 0, w = 64, h = 64 },
		..0
	}
	if tc.bf_fmt == bt.FMT_BC2 then
		pass.color[0].tex = tex.handle
		if bf.begin_pass(&st.cmd, &pass) ~= bt.ERR_UNSUPPORTED then return 94 end
	end
	pass.color[0] = { tex = rctx.rt_col.handle, load = bt.LOAD_CLEAR, store = bt.STORE_KEEP, clear_r = 0.0, clear_g = 0.0, clear_b = 0.0, clear_a = 1.0 }
	rc = bf.begin_pass(&st.cmd, &pass)
	if rc ~= bt.OK then bf.free_texture(&st.dev, &tex); return tc.err_base + 6 end

	local dr: bt.Draw = {
		pipeline     = rctx.pipe[0],
		vb_va        = rctx.vb_va,
		count        = 24,
		instances    = 1,
		vb_stride    = 48,
		tex_table_va = rctx.tbl_buf.gpu_va,
		..0
	}
	if st.dev.kind == bt.BACKEND_CPU and tc.bf_fmt == bt.FMT_BC1 then
		dr.idx_type = bt.IDX_U8
		dr.ib_va = rctx.vb_va + 2048
		if bf.draw(&st.cmd, &dr) ~= bt.ERR_UNSUPPORTED then return 102 end
		dr.idx_type = bt.IDX_NONE
		dr.ib_va = 0
	end
	if tc.wrap == bt.WRAP_MIRROR then
		dr.ib_va = rctx.vb_va + 2048
		dr.idx_type = bt.IDX_U8
		dr.first_index = 25
	end
	if tc.wrap == bt.WRAP_BORDER then
		local indirect: bt.IndirectDraw = {
			pipeline = dr.pipeline, vb_va = dr.vb_va, vb_stride = dr.vb_stride,
			tex_table_va = dr.tex_table_va, args_va = rctx.vb_va + 2304,
			ib_va = rctx.vb_va + 2048, idx_type = bt.IDX_U8, max_draws = 1, ..0
		}
		rc = bf.draw_indirect(&st.cmd, &indirect)
	else
		rc = bf.draw(&st.cmd, &dr)
	end
	if rc ~= bt.OK then bf.free_texture(&st.dev, &tex); return tc.err_base + 7 end

	bf.end_pass(&st.cmd)
	bf.barrier(&st.cmd, bt.BARRIER_TO_HOST)
	bf.finish(&st.cmd)

	local fence: bt.Fence
	rc = bf.submit(&st.dev, bt.QUEUE_GFX, &st.cmd, &fence)
	if rc ~= bt.OK then bf.free_texture(&st.dev, &tex); return tc.err_base + 8 end
	rc = bf.wait(&st.dev, &fence, 5000000000)
	if rc ~= bt.OK then bf.free_texture(&st.dev, &tex); return tc.err_base + 9 end

	// Sample center pixel of each of the 4 quads: x=8 (mip0), 24 (mip1), 40 (mip2), 56 (mip3), y=32
	local px0 = read_px(rctx.rt_col.cpu_va, rctx.rt_col.pitch, 8, 32)
	local px1 = read_px(rctx.rt_col.cpu_va, rctx.rt_col.pitch, 24, 32)
	local px2 = read_px(rctx.rt_col.cpu_va, rctx.rt_col.pitch, 40, 32)
	local px3 = read_px(rctx.rt_col.cpu_va, rctx.rt_col.pitch, 56, 32)

	bf.free_texture(&st.dev, &tex)

	if not check_bgra(px0, tc.e0 & 255, (tc.e0 >> 8) & 255, (tc.e0 >> 16) & 255, (tc.e0 >> 24) & 255, tolerance) then return tc.err_base + 10 end
	if not check_bgra(px1, tc.e1 & 255, (tc.e1 >> 8) & 255, (tc.e1 >> 16) & 255, (tc.e1 >> 24) & 255, tolerance) then return tc.err_base + 11 end
	if not check_bgra(px2, tc.e2 & 255, (tc.e2 >> 8) & 255, (tc.e2 >> 16) & 255, (tc.e2 >> 24) & 255, tolerance) then return tc.err_base + 12 end
	if not check_bgra(px3, tc.e3 & 255, (tc.e3 >> 8) & 255, (tc.e3 >> 16) & 255, (tc.e3 >> 24) & 255, tolerance) then return tc.err_base + 13 end
	return 0
end

// Check complete S# words on both host architectures without submitting a draw.
function check_sampler_state(tbl: *const bt.Buffer): i32
	local amd: bt.Device = { kind = bt.BACKEND_AMD, flags = bt.CAP_SAMPLER_STATE, ..0 }
	local tex: bt.Texture = { gpu_va = 0x100000, width = 64, height = 64, pitch = 256, format = bt.FMT_RGBA8, mip_levels = 4, ..0 }
	local pair: [2]bt.TexBinding
	pair[0] = {
		tex = (&tex) as u64,
		filter = bt.FILTER_LINEAR_MIPMAP_LINEAR | bt.FILTER_ANISO_16X | (0x2000 << bt.FILTER_LOD_BIAS_SHIFT),
		wrap = bt.WRAP_CLAMP | ((bt.WRAP_MIRROR + 1) << bt.WRAP_V_SHIFT) | (bt.BORDER_OPAQUE_WHITE << bt.WRAP_BORDER_SHIFT) | bt.WRAP_LOD_RANGE | (0x180 << bt.WRAP_MIN_LOD_SHIFT) | (0xFFF << bt.WRAP_MAX_LOD_SHIFT)
	}
	pair[1] = { tex = (&tex) as u64, ..0 }
	if bf.write_tex_table(&amd, tbl, &pair[0], 2) ~= bt.OK then return 120 end
	local w = tbl.cpu_va as *u32
	if w[8] ~= 0x1082088A or w[9] ~= 0x0A300180 or w[10] ~= 0x08F02000 or w[11] ~= 0x80000000 then return 121 end
	if w[20] ~= 0x10000000 or w[21] ~= 0x00300000 or w[22] ~= 0 or w[23] ~= 0 then return 122 end

	// Both limits saturate at LAST_LEVEL, including the single-level case.
	pair[0].wrap = bt.WRAP_LOD_RANGE | (0xE00 << bt.WRAP_MIN_LOD_SHIFT) | (0xFFF << bt.WRAP_MAX_LOD_SHIFT)
	pair[0].filter = bt.FILTER_LINEAR_MIPMAP_LINEAR | (0x1FFF << bt.FILTER_LOD_BIAS_SHIFT)
	if bf.write_tex_table(&amd, tbl, &pair[0], 1) ~= bt.OK then return 123 end
	if w[9] ~= 0x00300300 or w[10] ~= 0x08501FFF then return 124 end
	tex.mip_levels = 1
	if bf.write_tex_table(&amd, tbl, &pair[0], 1) ~= bt.OK then return 125 end
	if w[9] ~= 0 or w[10] ~= 0x00501FFF then return 126 end

	for i in 0 ..< 24 do w[i] = 0xDEADBEEF end
	pair[1].wrap = 5 << bt.WRAP_V_SHIFT
	if bf.write_tex_table(&amd, tbl, &pair[0], 2) ~= bt.ERR_INVALID then return 127 end
	pair[1].wrap = 3 << bt.WRAP_BORDER_SHIFT
	if bf.write_tex_table(&amd, tbl, &pair[0], 2) ~= bt.ERR_INVALID then return 128 end
	pair[1].wrap = 0
	pair[1].filter = 1 << 12
	if bf.write_tex_table(&amd, tbl, &pair[0], 2) ~= bt.ERR_INVALID then return 129 end
	local fallback: bt.Device = { kind = bt.BACKEND_CPU, ..0 }
	if bf.write_tex_table(&fallback, tbl, &pair[0], 1) ~= bt.ERR_UNSUPPORTED then return 130 end
	fallback.kind = bt.BACKEND_NVIDIA
	pair[0].wrap = 0
	if bf.write_tex_table(&fallback, tbl, &pair[0], 1) ~= bt.ERR_UNSUPPORTED then return 131 end
	for i in 0 ..< 24 do if w[i] ~= 0xDEADBEEF then return 132 end end

	// Raw GFX10 depth compare occupies filter bits [11:9] and S# WORD0 bits [14:12].
	local flags: [8]u32
	flags[0] = bt.FILTER_COMPARE_NEVER
	flags[1] = bt.FILTER_COMPARE_LESS
	flags[2] = bt.FILTER_COMPARE_EQUAL
	flags[3] = bt.FILTER_COMPARE_LEQUAL
	flags[4] = bt.FILTER_COMPARE_GREATER
	flags[5] = bt.FILTER_COMPARE_NOT_EQUAL
	flags[6] = bt.FILTER_COMPARE_GEQUAL
	flags[7] = bt.FILTER_COMPARE_ALWAYS
	tex.mip_levels = 4
	pair[0].wrap = 0
	for code in 0 ..< 8 do
		local compare: u32 = (code as u32) << bt.FILTER_COMPARE_SHIFT
		if flags[code] ~= compare then return 133 end
		pair[0].filter = bt.FILTER_LINEAR_MIPMAP_LINEAR | compare
		if bf.write_tex_table(&amd, tbl, &pair[0], 1) ~= bt.OK then return 134 end
		if w[8] ~= (0x10000000 | (compare << 3)) or w[9] ~= 0x00300000 or w[10] ~= 0x08500000 then return 139 end
	end
	// Default compare zero leaves the word without compare bits, and without CAP_SAMPLER_STATE
	// a nonzero compare field is unsupported and nothing is published.
	pair[0].filter = bt.FILTER_LINEAR_MIPMAP_LINEAR
	if bf.write_tex_table(&amd, tbl, &pair[0], 1) ~= bt.OK then return 135 end
	if w[8] ~= 0x10000000 then return 136 end
	local legacy: bt.Device = { kind = bt.BACKEND_AMD, ..0 }
	for i in 0 ..< 12 do w[i] = 0xDEADBEEF end
	pair[0].filter = bt.FILTER_LINEAR_MIPMAP_LINEAR | (6 << bt.FILTER_COMPARE_SHIFT)
	if bf.write_tex_table(&legacy, tbl, &pair[0], 1) ~= bt.ERR_UNSUPPORTED then return 137 end
	for i in 0 ..< 12 do if w[i] ~= 0xDEADBEEF then return 138 end end
	return 0
end

export function run_250(st: *State250, ops: *const bt.DriverOps, progs: *const Progs250, is_amd: u32): i32
	local ddesc: bt.DeviceDesc = {
		mem       = (&st.mem[0]) as u64,
		mem_bytes = 131072,
		power     = bt.POWER_LOW,
		flags     = bt.DEV_FLAG_REQUIRE_GFX,
		..0
	}
	if is_amd ~= 0 then
		ddesc.flags = ddesc.flags | bt.DEV_FLAG_VALIDATE_PM4
		if is_amd == 2 then ddesc.power = bt.POWER_HIGH end
	end
	local rc = bf.open_ops(&st.dev, &ddesc, ops)
	if rc ~= bt.OK then return 1 end

	// Verify capabilities
	local caps: bt.Caps
	rc = bf.caps(&st.dev, &caps)
	if rc ~= bt.OK then bf.close(&st.dev); return 2 end
	if (caps.flags & bt.CAP_BCN) == 0 then bf.close(&st.dev); return 3 end
	if is_amd == 0 then
		if (caps.flags & bt.CAP_ASTC) == 0 then bf.close(&st.dev); return 4 end
		if (caps.flags & bt.CAP_SAMPLER_STATE) ~= 0 then bf.close(&st.dev); return 112 end
	else
		if (caps.flags & bt.CAP_SAMPLER_STATE) == 0 then bf.close(&st.dev); return 113 end
	end

	// Negative test 1: truncated mip_data_len -> bt.ERR_INVALID
	local neg_tex: bt.Texture
	local pneg: ast.PremippedTextureDesc = {
		dev          = &st.dev,
		mip_data     = &st.mip_buf[0],
		mip_data_len = 55, // 8x8 BC1 4-mip chain requires 56 bytes!
		width        = 8,
		height       = 8,
		format       = bt.FMT_BC1,
		mip_levels   = bt.MIP_LEVELS_AUTO,
		mem_flags    = bt.MEM_UPLOAD | bt.MEM_GPU,
		filter       = bt.FILTER_NEAREST_MIPMAP_NEAREST,
		wrap         = 1,
		_pad0        = 0,
		out_tex      = &neg_tex
	}
	rc = ast.tex_create_premipped(&pneg)
	if rc ~= bt.ERR_INVALID then bf.close(&st.dev); return 5 end

	// Negative test 2: invalid format 0 -> bt.ERR_INVALID
	pneg.mip_data_len = 256
	pneg.format = 0
	rc = ast.tex_create_premipped(&pneg)
	if rc ~= bt.ERR_INVALID then bf.close(&st.dev); return 6 end

	// Negative test 3: unsupported format (BC6H_UF16 on CPU, ASTC_4X4 on AMD) -> bt.ERR_UNSUPPORTED
	local td_unsup: bt.TextureDesc = {
		width = 8, height = 8, depth = 1, mip_levels = 1,
		format = bt.FMT_BC6H_UF16, mem = bt.MEM_UPLOAD | bt.MEM_GPU,
		..0
	}
	if is_amd ~= 0 then
		td_unsup.format = bt.FMT_ASTC_4X4
	end
	local filtered: u32 = bt.USAGE_SAMPLE | bt.USAGE_LINEAR
	if bf.format_usage(&caps, td_unsup.format) ~= 0 then bf.close(&st.dev); return 71 end
	if bf.format_usage(&caps, bt.FMT_BC1) ~= filtered then bf.close(&st.dev); return 72 end
	if bf.format_usage(&caps, 0xFFFFFFFF) ~= 0 then bf.close(&st.dev); return 73 end
	local storage_bit: u32 = 0
	if (caps.flags & bt.CAP_STORAGE_IMAGE) ~= 0 then storage_bit = bt.USAGE_STORAGE end
	if bf.format_usage(&caps, bt.FMT_BGRA8) ~= (filtered | bt.USAGE_COLOR | storage_bit) then bf.close(&st.dev); return 74 end
	if bf.format_usage(&caps, bt.FMT_R32U) ~= (bt.USAGE_SAMPLE | bt.USAGE_COLOR | storage_bit) then bf.close(&st.dev); return 75 end
	if (bf.format_usage(&caps, bt.FMT_D32F) & (bt.USAGE_DEPTH | bt.USAGE_COLOR)) ~= bt.USAGE_DEPTH then bf.close(&st.dev); return 76 end
	if bf.format_usage(nil, bt.FMT_RGBA8) ~= 0 then bf.close(&st.dev); return 77 end
	local limited = caps
	limited.flags = bt.CAP_GFX
	if bf.format_usage(&limited, bt.FMT_BC1) ~= 0 then bf.close(&st.dev); return 78 end
	limited.flags = 0
	if bf.format_usage(&limited, bt.FMT_RGBA8) ~= 0 then bf.close(&st.dev); return 79 end
	limited.flags = bt.CAP_GFX
	limited.kind = bt.BACKEND_METAL
	if bf.format_usage(&limited, bt.FMT_RG16F) ~= 0 then bf.close(&st.dev); return 80 end
	if (bf.format_usage(&limited, bt.FMT_RGBA8_SRGB) & bt.USAGE_COLOR) == 0 then bf.close(&st.dev); return 81 end
	limited.kind = bt.BACKEND_INTEL
	if (bf.format_usage(&limited, bt.FMT_R32U) & bt.USAGE_COLOR) ~= 0 then bf.close(&st.dev); return 82 end
	limited.kind = bt.BACKEND_ADRENO
	if (bf.format_usage(&limited, bt.FMT_R32U) & bt.USAGE_COLOR) == 0 then bf.close(&st.dev); return 83 end
	limited.kind = bt.BACKEND_NVIDIA
	if (bf.format_usage(&limited, bt.FMT_RGBA32F) & bt.USAGE_COLOR) == 0 then bf.close(&st.dev); return 84 end
	rc = bf.new_texture(&st.dev, &td_unsup, &neg_tex)
	if rc ~= bt.ERR_UNSUPPORTED then bf.close(&st.dev); return 7 end

	local extent = td_unsup
	extent.format = bt.FMT_RGBA8
	extent.depth = 2
	rc = bf.new_texture(&st.dev, &extent, &neg_tex)
	if is_amd ~= 0 then
		if rc ~= bt.ERR_UNSUPPORTED then return 85 end
		extent.depth = 1
		extent.width = 16385
		if bf.new_texture(&st.dev, &extent, &neg_tex) ~= bt.ERR_INVALID then return 86 end
		extent.width = 1
		extent.height = 16385
		if bf.new_texture(&st.dev, &extent, &neg_tex) ~= bt.ERR_INVALID then return 87 end
	else
		if rc ~= bt.OK or neg_tex.cpu_va == 0 then return 88 end
		local slices = neg_tex.cpu_va as *u8
		slices[0] = 17
		slices[(neg_tex.pitch * extent.height) as usize] = 42
		if slices[0] ~= 17 then return 89 end
		if bf.free_texture(&st.dev, &neg_tex) ~= bt.OK then return 90 end
	end

	if is_amd == 0 then
		extent.depth = 1
		extent.wrap = bt.WRAP_MIRROR
		if bf.new_texture(&st.dev, &extent, &neg_tex) ~= bt.ERR_UNSUPPORTED then return 96 end
	end

	// TextureDesc sampler state follows the same encoding as TexBinding: extended
	// fields (V/border/LOD range/bias) are AMD-only and must be rejected elsewhere
	// whatever the mip count selects.
	local sampler_td: bt.TextureDesc = {
		width = 64, height = 64, depth = 1, mip_levels = 1,
		format = bt.FMT_RGBA8, mem = bt.MEM_UPLOAD | bt.MEM_GPU, ..0
	}
	sampler_td.wrap = bt.WRAP_CLAMP | ((bt.WRAP_REPEAT + 1) << bt.WRAP_V_SHIFT)
	if is_amd == 0 then
		if bf.new_texture(&st.dev, &sampler_td, &neg_tex) ~= bt.ERR_UNSUPPORTED then return 114 end
		sampler_td.mip_levels = bt.MIP_LEVELS_AUTO
		if bf.new_texture(&st.dev, &sampler_td, &neg_tex) ~= bt.ERR_UNSUPPORTED then return 115 end
		sampler_td.mip_levels = 1
		sampler_td.wrap = bt.WRAP_CLAMP
		sampler_td.filter = bt.FILTER_LINEAR | (0x100 << bt.FILTER_LOD_BIAS_SHIFT)
		if bf.new_texture(&st.dev, &sampler_td, &neg_tex) ~= bt.ERR_UNSUPPORTED then return 116 end
	else
		// AMD: extended sampler state is accepted for both single-mip and auto chains.
		if bf.new_texture(&st.dev, &sampler_td, &neg_tex) ~= bt.OK then return 114 end
		if bf.free_texture(&st.dev, &neg_tex) ~= bt.OK then return 115 end
		sampler_td.wrap = bt.WRAP_BORDER | (bt.BORDER_OPAQUE_WHITE << bt.WRAP_BORDER_SHIFT)
		sampler_td.mip_levels = bt.MIP_LEVELS_AUTO
		if bf.new_texture(&st.dev, &sampler_td, &neg_tex) ~= bt.OK then return 116 end
		if bf.free_texture(&st.dev, &neg_tex) ~= bt.OK then return 117 end
		sampler_td.mip_levels = 1
		sampler_td.wrap = bt.WRAP_CLAMP | (3 << bt.WRAP_BORDER_SHIFT)
		if bf.new_texture(&st.dev, &sampler_td, &neg_tex) ~= bt.ERR_INVALID then return 118 end
		sampler_td.wrap = bt.WRAP_CLAMP
		sampler_td.filter = 256
		if bf.new_texture(&st.dev, &sampler_td, &neg_tex) ~= bt.ERR_INVALID then return 119 end
	end

	// Allocate slabs: VB + tex_table + IB
	local slab: bt.Slab
	rc = bf.alloc_slab(&st.dev, 65536, bt.MEM_UPLOAD, &slab)
	if rc ~= bt.OK then bf.close(&st.dev); return 8 end

	local ib_slab: bt.Slab
	rc = bf.alloc_slab(&st.dev, 262144, bt.MEM_UPLOAD, &ib_slab)
	if rc ~= bt.OK then bf.free_slab(&st.dev, &slab); bf.close(&st.dev); return 9 end
	local ib_buf: bt.Buffer
	bf.slice_buffer(&ib_slab, 0, 262144, &ib_buf)

	local tbl_buf: bt.Buffer
	bf.slice_buffer(&slab, 4096, 4096, &tbl_buf)

	// Descriptor-only checks also run without AMD hardware. Bit 13 is PITCH_MSB on GFX10.3.
	local device: bt.Device = { kind = bt.BACKEND_AMD, ..0 }
	local wide: bt.Texture = { gpu_va = 0x100000, width = 16384, height = 1, pitch = 32768, format = bt.FMT_BC4_SNORM, ..0 }
	local binding: bt.TexBinding = { tex = (&wide) as u64, wrap = bt.WRAP_MIRROR, ..0 }
	local words = tbl_buf.cpu_va as *u32
	if bf.write_tex_table(&device, &tbl_buf, &binding, 1) ~= bt.OK then return 97 end
	if words[4] ~= 16383 or words[8] ~= 0x10000049 then return 98 end
	wide.width = 16385
	if bf.write_tex_table(&device, &tbl_buf, &binding, 1) ~= bt.ERR_INVALID then return 99 end
	wide.width = 16384
	wide.pitch = 33024
	if bf.write_tex_table(&device, &tbl_buf, &binding, 1) ~= bt.ERR_INVALID then return 100 end
	if words[4] ~= 16383 or words[8] ~= 0x10000049 then return 101 end

	// Offline exact AMD sampler descriptors + invalid input matrix (runs on every backend).
	rc = check_sampler_state(&tbl_buf)
	if rc ~= 0 then return rc end

	// 4 quads spanning x = [-1, -0.5], [-0.5, 0], [0, 0.5], [0.5, 1] (each 16px wide on 64px RT):
	//   Quad 0: u_max = 1.0  -> du/dx * 8 = 0.5 -> LOD = -1 -> mip 0 (8x8)
	//   Quad 1: u_max = 4.0  -> du/dx * 8 = 2.0 -> LOD =  1 -> mip 1 (4x4)
	//   Quad 2: u_max = 8.0  -> du/dx * 8 = 4.0 -> LOD =  2 -> mip 2 (2x2)
	//   Quad 3: u_max = 16.0 -> du/dx * 8 = 8.0 -> LOD =  3 -> mip 3 (1x1)
	local vp = slab.cpu_va as *f32
	write_quad(vp, 0, -1.0, -0.5, 1.0)
	write_quad(vp, 1, -0.5,  0.0, 4.0)
	write_quad(vp, 2,  0.0,  0.5, 8.0)
	write_quad(vp, 3,  0.5,  1.0, 16.0)

	local rt_col: bt.Texture
	local td_rt: bt.TextureDesc = { width = 64, height = 64, format = bt.FMT_BGRA8, mem = bt.MEM_GPU | bt.MEM_READBACK, ..0 }
	rc = bf.new_texture(&st.dev, &td_rt, &rt_col)
	if rc ~= bt.OK then return 10 end

	local pipe: bt.Handle
	local gd: bt.GfxDesc = {
		vs = progs.vs, fs = progs.fs, color_count = 1,
		cull = bt.CULL_NONE, vb_stride = 48, ..0
	}
	gd.color_fmt[0] = bt.FMT_BGRA8
	rc = bf.new_gfx(&st.dev, &gd, &pipe)
	if rc ~= bt.OK then return 11 end

	local rctx: FmtRunCtx = {
		ib_buf  = &ib_buf,
		tbl_buf = &tbl_buf,
		rt_col  = &rt_col,
		pipe    = &pipe,
		vb_va   = slab.gpu_va
	}

	// Packed RGBA u32: R | (G<<8) | (B<<16) | (A<<24)
	local c_red:    u32 = 0xFF0000FF
	local c_green:  u32 = 0xFF00FF00
	local c_blue:   u32 = 0xFFFF0000
	local c_yellow: u32 = 0xFF00FFFF

	// 1. BC1 (8x8 -> 4x4 -> 2x2 -> 1x1)
	local tc: FmtTestCase = {
		bf_fmt = bt.FMT_BC1, codec_fmt = TEX_FMT_BC1, _pad0 = 0,
		c0 = c_red, c1 = c_green, c2 = c_blue, c3 = c_yellow,
		e0 = c_red, e1 = c_green, e2 = c_blue, e3 = c_yellow,
		err_base = 100, wrap = bt.WRAP_CLAMP
	}
	rc = test_format_4mip(st, &rctx, &tc)
	if rc ~= 0 then return rc end

	// 2. BC3 (with distinct alpha on each mip!)
	local a0: u32 = 0xFF0000FF // red, a=255
	local a1: u32 = 0x8000FF00 // green, a=128
	local a2: u32 = 0x40FF0000 // blue, a=64
	local a3: u32 = 0xC000FFFF // yellow, a=192
	tc = {
		bf_fmt = bt.FMT_BC3, codec_fmt = TEX_FMT_BC3, _pad0 = 0,
		c0 = a0, c1 = a1, c2 = a2, c3 = a3,
		e0 = a0, e1 = a1, e2 = a2, e3 = a3,
		err_base = 200, wrap = bt.WRAP_CLAMP
	}
	rc = test_format_4mip(st, &rctx, &tc)
	if rc ~= 0 then return rc end

	// 3. BC4 (single-channel R -> sampled as (R, 0, 0, 255) on both CPU and AMD!)
	local r0_c: u32 = 0xFF0000FF // R=255
	local r1_c: u32 = 0xFF000080 // R=128
	local r2_c: u32 = 0xFF000040 // R=64
	local r3_c: u32 = 0xFF0000C0 // R=192
	tc = {
		bf_fmt = bt.FMT_BC4, codec_fmt = TEX_FMT_BC4, _pad0 = 0,
		c0 = r0_c, c1 = r1_c, c2 = r2_c, c3 = r3_c,
		e0 = r0_c, e1 = r1_c, e2 = r2_c, e3 = r3_c,
		err_base = 300, wrap = bt.WRAP_CLAMP
	}
	rc = test_format_4mip(st, &rctx, &tc)
	if rc ~= 0 then return rc end

	// 4. BC5 (two-channel RG -> sampled as (R, G, 0, 255) on both CPU and AMD!)
	local rg0: u32 = 0xFF0000FF // R=255, G=0
	local rg1: u32 = 0xFF00FF00 // R=0,   G=255
	local rg2: u32 = 0xFF008080 // R=128, G=128
	local rg3: u32 = 0xFF00FFFF // R=255, G=255
	tc = {
		bf_fmt = bt.FMT_BC5, codec_fmt = TEX_FMT_BC5, _pad0 = 0,
		c0 = rg0, c1 = rg1, c2 = rg2, c3 = rg3,
		e0 = rg0, e1 = rg1, e2 = rg2, e3 = rg3,
		err_base = 400, wrap = bt.WRAP_CLAMP
	}
	rc = test_format_4mip(st, &rctx, &tc)
	if rc ~= 0 then return rc end

	// 5. BC7 (full RGBA)
	tc = {
		bf_fmt = bt.FMT_BC7, codec_fmt = TEX_FMT_BC7, _pad0 = 0,
		c0 = c_red, c1 = c_green, c2 = c_blue, c3 = c_yellow,
		e0 = c_red, e1 = c_green, e2 = c_blue, e3 = c_yellow,
		err_base = 500, wrap = bt.WRAP_CLAMP
	}
	rc = test_format_4mip(st, &rctx, &tc)
	if rc ~= 0 then return rc end

	// 6. ASTC_4X4 on CPU (full RGBA 4-mip chain!)
	if is_amd == 0 then
		tc = {
			bf_fmt = bt.FMT_ASTC_4X4, codec_fmt = TEX_FMT_ASTC_4X4, _pad0 = 0,
			c0 = c_red, c1 = c_green, c2 = c_blue, c3 = c_yellow,
			e0 = c_red, e1 = c_green, e2 = c_blue, e3 = c_yellow,
			err_base = 600, wrap = bt.WRAP_CLAMP
		}
		rc = test_format_4mip(st, &rctx, &tc)
		if rc ~= 0 then return rc end
	end

	for fmt in bt.FMT_RGB10A2 ..< (bt.FMT_R11G11B10F + 1) do
		if is_amd == 0 then
			if bf.format_usage(&caps, fmt as u32) ~= 0 then return 103 end
			td_unsup.format = fmt as u32
			if bf.new_texture(&st.dev, &td_unsup, &neg_tex) ~= bt.ERR_UNSUPPORTED then return 104 end
		else
			if bf.format_usage(&caps, fmt as u32) ~= (filtered | bt.USAGE_COLOR | storage_bit) then return 105 end
			tc = { bf_fmt = fmt as u32, e0 = 0xFF0040BF, e1 = c_green, e2 = c_blue, e3 = c_yellow, wrap = bt.WRAP_CLAMP, err_base = 140, ..0 }
			if fmt == bt.FMT_RGB10A2 then
				tc.c0 = 0xC00003FF; tc.c1 = 0xC00FFC00; tc.c2 = 0xFFF00000; tc.c3 = 0x800FFFFF
				tc.e3 = 0xAA00FFFF
			else
				// 1.0 has biased exponent 15 and zero mantissa in each field.
				tc.c0 = 15 << 6; tc.c1 = 15 << 17; tc.c2 = 15 << 27; tc.c3 = tc.c0 | tc.c1
			end
			rc = test_format_4mip(st, &rctx, &tc)
			if rc ~= 0 then return rc end
		end
	end

	for fmt in bt.FMT_BC2 ..< (bt.FMT_BC6H_SF16 + 1) do
		if is_amd == 0 then
			if bf.format_usage(&caps, fmt as u32) ~= 0 then return 91 end
			td_unsup.format = fmt as u32
			if bf.new_texture(&st.dev, &td_unsup, &neg_tex) ~= bt.ERR_UNSUPPORTED then return 92 end
		else
			if bf.format_usage(&caps, fmt as u32) ~= filtered then return 93 end
			local expected: u32 = 0xFF000081
			if fmt == bt.FMT_BC2 then expected = 0xAA000084 end
			if fmt == bt.FMT_BC2_SRGB then expected = 0xAA00003B end
			if fmt == bt.FMT_BC6H_SF16 then expected = c_red end
			tc = { bf_fmt = fmt as u32, e0 = expected, e1 = expected, e2 = expected, e3 = expected, wrap = bt.WRAP_CLAMP, err_base = 100 + ((fmt as i32) - bt.FMT_BC2) * 20, ..0 }
			rc = test_format_4mip(st, &rctx, &tc)
			if rc ~= 0 then return rc end
		end
	end

	if is_amd ~= 0 then
		if (caps.flags & bt.CAP_INDEX_U8) == 0 then return 95 end
		local indices = (slab.cpu_va + 2048) as *u8
		for n in 0 ..< 96 do indices[n] = 0 end
		for n in 0 ..< 24 do indices[n + 25] = n as u8 end
		local args = (slab.cpu_va + 2304) as *bt.IndirectDrawCmd
		args[0] = { index_count = 24, instance_count = 1, first_index = 25, ..0 }
		// Center U=1.78 mirrors into the red half; repeat and clamp select green.
		for vertex in 0 ..< 6 do
			local u = vertex * 12 + 8
			vp[u] = vp[u] + 1.25
		end
		tc = { bf_fmt = bt.FMT_BC2, wrap = bt.WRAP_MIRROR, e0 = 0xAA000084, e1 = 0xAA000084, e2 = 0xAA000084, e3 = 0xAA000084, err_base = 200, ..0 }
		rc = test_format_4mip(st, &rctx, &tc)
		if rc ~= 0 then return rc end
		tc = { bf_fmt = bt.FMT_BC2, wrap = bt.WRAP_BORDER, err_base = 220, ..0 }
		rc = test_format_4mip(st, &rctx, &tc)
		if rc ~= 0 then return rc end
	end

	bf.free_pipeline(&st.dev, (pipe.id as u64) | ((pipe.gen as u64) << 32))
	bf.free_texture(&st.dev, &rt_col)
	bf.free_slab(&st.dev, &ib_slab)
	bf.free_slab(&st.dev, &slab)
	bf.close(&st.dev)
	return 0
end

end
EOF

"$HYDRO" compile "$TMP/t250.hydro" -o "$TMP/t250.asm"

cat > "$TMP/host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/io.asm" as osio
import "std/os/proc.asm" as osproc
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/ergo.asm" as ergo
import "std/bifrost/drivers/cpu.asm" as dcpu
import "std/bifrost/drivers/amd.asm" as damd
import "$TMP/t250.asm" as t250

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

if_arch x86
	TEST_CPU_ISA = bt.ISA_CPU_AVX2
else
	TEST_CPU_ISA = bt.ISA_CPU_NEON
end

align 8
clear_channels:
	qword 0, 0
	dword 0x3f000000, 0xbf800000, 0x3e800000, 0x3f800000
clear_packed:
	qword 0, 0
	// R=2^-20, G=1+1/128 (tie to even), B=+inf, A=-1
	dword 0x35800000, 0x3f810000, 0x7f800000, 0xbf800000
clear_negative:
	qword 0, 0
	dword 0xbf800000, 0, 0, 0
clear_uniform:
	qword 0, 0
	dword 0xbf800000, 0xbf800000, 0xbf800000, 0xbf800000

align 4
_fill_prog:
	do
		let dst @ abi.arg0, ptr @ abi.arg1, sz @ abi.arg2, fr @ abi.arg3, cv @ abi.arg4, isa @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1
		t0 = 0
		t1 = 0
		while t1 <u bt.Program.SIZE do
			mem64[dst + t1] = t0
			t1 += 8
		end
		mem64[dst + bt.Program.code_ptr] = ptr
		mem32[dst + bt.Program.code_bytes] = sz:32
		mem32[dst + bt.Program.full_regs] = fr:32
		mem32[dst + bt.Program.const_vec4s] = cv:32
		t0:32 = bt.ProgramKind.NATIVE
		mem32[dst + bt.Program.kind] = t0:32
		mem32[dst + bt.Program.isa_id] = isa:32
		ret
	end

align 4
_start:
	if_arch x86
		mov rdi, [rsp]
	end
	if_arch aarch64
		ldr x0, [sp]
	end
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, is_amd @ abi.s0

		is_amd = 0
		if a0 >=u 2 then
			is_amd = a0
			is_amd -= 1
		end

		// Native clear words for (0.5, -1, 0.25, 1), independent of GPU availability.
		a0 = bt.Format.R11G11B10F
		addr.near @a1, clear_packed
		invoke damd._clear_word
		movi @a2:32, (31 << 27) | (15 << 17) | 1
		if r0 ~= a2 then
			goto .bad_clear
		end
		a0 = bt.Format.RGB10A2
		addr.near @a1, clear_channels
		invoke damd._clear_word
		movi @a2:32, (3 << 30) | (256 << 20) | 512
		if r0 ~= a2 then
			goto .bad_clear
		end
		a0 = bt.Format.R8
		addr.near @a1, clear_negative
		invoke damd._clear_word
		if r0 ~= 0 then
			goto .bad_clear
		end
		a0 = bt.Format.R8
		addr.near @a1, clear_channels
		invoke damd._clear_word
		movi @a2:32, 0x80808080
		if r0 ~= a2 then
			goto .bad_clear
		end
		a0 = bt.Format.RG16F
		addr.near @a1, clear_channels
		invoke damd._clear_word
		movi @a2:32, 0xbc003800
		if r0 ~= a2 then
			goto .bad_clear
		end
		a0 = bt.Format.RGBA8_SRGB
		addr.near @a1, clear_channels
		invoke damd._clear_word
		movi @a2:32, 0xff8900bc
		if r0 ~= a2 then
			goto .bad_clear
		end
		a0 = bt.Format.RGBA8_SNORM
		addr.near @a1, clear_channels
		invoke damd._clear_word
		movi @a2:32, 0x7f208140
		if r0 ~= a2 then
			goto .bad_clear
		end
		a0 = bt.Format.RGBA32F
		addr.near @a1, clear_uniform
		invoke damd._clear_word
		movi @a2:32, 0xbf800000
		if r0 ~= a2 then
			goto .bad_clear
		end
		a0 = bt.Format.RGBA32F
		addr.near @a1, clear_channels
		invoke damd._clear_word
		a2 = bt.Status.UNSUPPORTED
		if r0 ~= a2 then
			.bad_clear:
			a0 = 117
			invoke osproc.exit
		end

		if is_amd ~= 0 then
			addr.near @a0, g_progs + t250.Progs250.vs
			addr.near @a1, s_vs_amd
			movi @a2, s_vs_amd.SIZE
			movi @a3, s_vs_amd.FULLREGS
			movi @a4, s_vs_amd.CONSTVEC4S
			a5 = bt.ISA_AMD_RDNA2
			invoke _fill_prog
			addr.near @a0, g_progs + t250.Progs250.fs
			addr.near @a1, s_fs_amd
			movi @a2, s_fs_amd.SIZE
			movi @a3, s_fs_amd.FULLREGS
			movi @a4, s_fs_amd.CONSTVEC4S
			a5 = bt.ISA_AMD_RDNA2
			invoke _fill_prog
		else
			addr.near @a0, g_progs + t250.Progs250.vs
			addr.near @a1, s_vs_cpu
			movi @a2, s_vs_cpu.SIZE
			movi @a3, s_vs_cpu.FULLREGS
			movi @a4, s_vs_cpu.CONSTVEC4S
			a5 = TEST_CPU_ISA
			invoke _fill_prog
			addr.near @a0, g_progs + t250.Progs250.fs
			addr.near @a1, s_fs_cpu
			movi @a2, s_fs_cpu.SIZE
			movi @a3, s_fs_cpu.FULLREGS
			movi @a4, s_fs_cpu.CONSTVEC4S
			a5 = TEST_CPU_ISA
			invoke _fill_prog
		end

		addr.near @a0, g_ops
		if is_amd ~= 0 then
			invoke damd.get_ops
		else
			invoke dcpu.get_ops
		end

		addr.near @a0, g_st
		addr.near @a1, g_ops
		addr.near @a2, g_progs
		a3 := is_amd
		invoke t250.run_250
		a0 := r0
		invoke osproc.exit
	end

// Verify ZERO duplicate symbols when emitting BOTH bfa.core AND ergo.pack_deps (+ ergo.assets)!
emit smem.text
emit osio.text
emit osproc.text
emit bfa.core
emit bf.swapchain
emit ergo.core
emit ergo.assets
emit ergo.pack_encode_deps
emit t250.text

align 16
s_vs_amd: emit t250.tex_vs as amd_rdna2
s_fs_amd: emit t250.tex_fs as amd_rdna2
if_arch x86
	align 16
	s_vs_cpu: emit t250.tex_vs as cpu_x64_avx2
	s_fs_cpu: emit t250.tex_fs as cpu_x64_avx2
else
	align 16
	s_vs_cpu: emit t250.tex_vs as cpu_a64_neon
	s_fs_cpu: emit t250.tex_fs as cpu_a64_neon
end

align 4096
text_end:
region bss, address=text_end
	g_st:    reserve u8[t250.State250.SIZE], align=16
	g_ops:   reserve u8[bt.DriverOps.SIZE], align=16
	g_progs: reserve u8[t250.Progs250.SIZE], align=16
	align 4096
	bss_end:
end
EOF

"$SAP" build --target sysv_x64 "$TMP/host.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
"$SAP" build --target aapcs64 "$TMP/host.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
echo "PASS 3a: Built dual-arch binaries with BOTH bfa.core + ergo.pack_deps + ergo.assets (0 duplicate symbols)!"

run_x64 "$TMP/test_x64"
echo "PASS 3b: sysv_x64 CPU passed BC1/BC3/BC4/BC5/BC7/ASTC_4X4 4-mip chains + negative checks!"

run_a64 "$TMP/test_a64"
echo "PASS 3c: aapcs64 (QEMU) CPU passed BC1/BC3/BC4/BC5/BC7/ASTC_4X4 4-mip chains + negative checks!"

if [ -e /dev/dri/renderD128 ]; then
	run_x64 "$TMP/test_x64" amd
	if [ -e /dev/dri/renderD129 ]; then
		run_x64 "$TMP/test_x64" amd high
	fi
	echo "PASS 3d: AMD RGB10A2/R11G11B10F filtering, BC1-7 sampling, mirror/border addressing and direct/indirect u8 indices."
else
	echo "SKIP 3d: No /dev/dri/renderD128 present"
fi

echo "ALL ISSUE #250 CHECKS PASSED!"
