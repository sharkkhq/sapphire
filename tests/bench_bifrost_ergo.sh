#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

# Standalone Bifrost Ergo hot-loop benchmark suite (real Hydro UI2D batching,
# particles, animation/skinning, and procedural/batched geometry hot loops).
# Usage:
#   tests/bench_bifrost_ergo.sh [json_out_path]
#   tests/bench_bifrost_ergo.sh --json <path> [--json-only]

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE_BIN="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO_BIN="${HYDRO:-$ROOT/hydro}"

JSON_OUT="${JSON_OUT:-}"
JSON_ONLY=0
while [ $# -gt 0 ]; do
	case "$1" in
		--json)
			if [ $# -lt 2 ]; then
				echo "error: --json requires a path" >&2
				exit 2
			fi
			JSON_OUT="$2"
			shift 2
			;;
		--json-only)
			JSON_ONLY=1
			shift
			;;
		-h|--help)
			echo "Usage: $0 [json_out_path] | [--json <path>] [--json-only]"
			exit 0
			;;
		-*)
			echo "error: unknown flag: $1" >&2
			exit 2
			;;
		*)
			if [ -n "$JSON_OUT" ]; then
				echo "error: duplicate output path argument: $1" >&2
				exit 2
			fi
			JSON_OUT="$1"
			shift
			;;
	esac
done

if [ ! -x "$SAPPHIRE_BIN" ]; then
	echo "error: sapphire binary not found or not executable: $SAPPHIRE_BIN" >&2
	exit 1
fi
if [ ! -x "$HYDRO_BIN" ]; then
	echo "error: hydro binary not found or not executable: $HYDRO_BIN" >&2
	exit 1
fi

if [ -z "${TARGET:-}" ]; then
	OS_NAME="$(uname -s)"
	ARCH_NAME="$(uname -m)"
	case "$OS_NAME:$ARCH_NAME" in
		Linux:x86_64)  TARGET="sysv_x64" ;;
		Linux:aarch64) TARGET="aapcs64" ;;
		Darwin:arm64)  TARGET="darwin_a64" ;;
		Darwin:x86_64) TARGET="darwin_x64" ;;
		*)
			echo "error: unsupported host $OS_NAME/$ARCH_NAME (set TARGET explicitly)" >&2
			exit 1
			;;
	esac
fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/bench_bifrost_ergo.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/bench_ergo_core.hydro" <<'EOF'
module_version 1, 0, 0

import "std/os/time.asm" as ostime
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/drivers/sim.asm" as sim
import "std/bifrost/scene.asm" as three
import "std/bifrost/ui2d.asm" as ui2d
import "std/bifrost/ergo_anim.asm" as anim
import "std/bifrost/ergo_assets.asm" as ast

import "std/bifrost/ergo_canvas.asm" as canvas
import "std/bifrost/ergo_graph.asm" as graph

import "std/bifrost/clusters.asm" as clusters

export const NUM_BENCHES: usize = 22
export const NUM_SAMPLES: usize = 32
const WARMUP_ITERS: usize = 5

const IDX_UI_MIXED:      usize = 0
const IDX_UI_ATLAS:      usize = 1
const IDX_UI_TILEMAP:    usize = 2
const IDX_UI_STROKE:     usize = 3
const IDX_PART_EMIT:     usize = 4
const IDX_PART_STEP:     usize = 5
const IDX_PART_BBOARD:   usize = 6
const IDX_PART_PACK:     usize = 7
const IDX_PART_POINTS:   usize = 8
const IDX_ANIM_MIXER:    usize = 9
const IDX_ANIM_SKIN_MAT: usize = 10
const IDX_ANIM_SKIN_CPU: usize = 11
const IDX_ANIM_SKIN_BOX: usize = 12
const IDX_ANIM_QUAT_TRS: usize = 13
const IDX_GEO_PROC:      usize = 14
const IDX_GEO_BATCH:     usize = 15
const IDX_GEO_STREAM:    usize = 16
const IDX_SKIN_VARIED:   usize = 17
const IDX_HIT_STACK:     usize = 18
const IDX_GRAPH:         usize = 19
const IDX_SORTED_BBOARD: usize = 20
const IDX_CLUSTERS: usize = 21

export const EXPECTED_ERROR_CHECKS: u64 = 17

export struct BenchEntry
	total_ns:     u64
	iters:        u64
	ops_per_iter: u64
	aux_u64:      u64
	checksum:     u64
	samples_ptr:  u64
	samples_cnt:  u64
end
const assert(sizeof(BenchEntry) == 56)

export struct ErgoBenchReport
	entries:             [NUM_BENCHES]BenchEntry
	error_checks_passed: u64
	error_checks_total:  u64
	sim_invariants_ok:   u64
	res_alive_at_end:    u64
	err_code:            i32
	_pad0:               u32
end

union F32Bits
	f: f32
	u: u32
end

region text

function f32_bits(v: f32): u32
	local fb: F32Bits = { f = v }
	return fb.u
end

function f32_is_finite(v: f32): bool
	return (f32_bits(v) & 0x7F800000) ~= 0x7F800000
end

function hash_mix(h: u64, v: u64): u64
	local x = (h ^ v) + 0x9e3779b97f4a7c15
	x = (x ^ (x >> 30)) * 0xbf58476d1ce4e5b9
	x = (x ^ (x >> 27)) * 0x94d049bb133111eb
	return x ^ (x >> 31)
end

function record_entry(out: *ErgoBenchReport, idx: usize, samples: *u64, total_ns: u64, ops_per_iter: u64, aux_u64: u64, checksum: u64)
	out.entries[idx] = {
		total_ns     = total_ns,
		iters        = NUM_SAMPLES as u64,
		ops_per_iter = ops_per_iter,
		aux_u64      = aux_u64,
		checksum     = checksum,
		samples_ptr  = samples as u64,
		samples_cnt  = NUM_SAMPLES as u64
	}
end

// ============================================================================
// Domain 1: Real Hydro UI2D Batching (`std/bifrost/ui2d.asm`)
// ============================================================================
function bench_ui2d_suite(dev: *bt.Device, scratch: u64, samples_base: *u64, out: *ErgoBenchReport): i32
	local ui_pipe: bt.Handle
	local gdesc: bt.GfxDesc = {
		color_count = 1,
		depth_fmt   = bt.FMT_NONE,
		cull        = bt.CULL_NONE,
		blend       = bt.BLEND_ALPHA,
		vb_stride   = ui2d.VERTEX_STRIDE,
		..0
	}
	gdesc.color_fmt[0] = bt.FMT_BGRA8
	if bf.new_gfx(dev, &gdesc, &ui_pipe) ~= bt.OK then return 100 end

	local rt_ui: bt.Texture
	local td: bt.TextureDesc = { width = 64, height = 64, format = bt.FMT_BGRA8, mem = bt.MEM_GPU, ..0 }
	if bf.new_texture(dev, &td, &rt_ui) ~= bt.OK then
		bf.free_pipeline(dev, (ui_pipe.id as u64) | ((ui_pipe.gen as u64) << 32))
		return 101
	end
	local rt_h = ui2d.pack_handle(rt_ui.handle.id, rt_ui.handle.gen)

	// 4 MiB slab: VB(2 MiB) + IB(1 MiB) + UBO(16 KiB) + TexTbl(16 KiB) + CmdIB(256 KiB)
	local slab: bt.Slab
	if bf.alloc_slab(dev, 4194304, bt.MEM_UPLOAD | bt.MEM_CMD, &slab) ~= bt.OK then
		bf.free_texture(dev, &rt_ui)
		bf.free_pipeline(dev, (ui_pipe.id as u64) | ((ui_pipe.gen as u64) << 32))
		return 102
	end
	local vb_buf: bt.Buffer
	local ib_buf: bt.Buffer
	local ubo_buf: bt.Buffer
	local tex_tbl: bt.Buffer
	local cmd_ib: bt.Buffer
	bf.slice_buffer(&slab, 0,       2097152, &vb_buf)
	bf.slice_buffer(&slab, 2097152, 1048576, &ib_buf)
	bf.slice_buffer(&slab, 3145728, 16384,   &ubo_buf)
	bf.slice_buffer(&slab, 3162112, 16384,   &tex_tbl)
	bf.slice_buffer(&slab, 3178496, 262144,  &cmd_ib)

	// Caller scratch layout (starting at `scratch`, ~256 KiB used)
	local batches   = (scratch + 0x00000) as *ui2d.UiBatch      // 256 * 32B = 8 KiB
	local sprites   = (scratch + 0x04000) as *ui2d.UiAtlasSprite // 2048 * 64B = 128 KiB
	local tile_ids  = (scratch + 0x24000) as *u32               // 128*128 * 4B = 64 KiB
	local tile_defs = (scratch + 0x34000) as *ui2d.UiAtlasTile  // 16 * 24B = 384 B
	local poly_pts  = (scratch + 0x35000) as *ui2d.UiPoint      // 128 * 8B = 1 KiB
	local bez_scr   = (scratch + 0x36000) as *ui2d.UiPoint      // 64 * 8B = 512 B

	local batcher: ui2d.Ui2dBatcher
	local ucfg: ui2d.Ui2dConfig = {
		dev         = dev,
		pipe        = ui_pipe,
		vb_buf      = vb_buf,
		ib_buf      = ib_buf,
		ubo_buf     = ubo_buf,
		tex_tbl_buf = tex_tbl,
		batches     = batches,
		max_batches = 256,
		clear_bgra  = 0xFF10141C
	}
	if ui2d.init(&batcher, &ucfg) ~= bt.OK then return 103 end

	// ---- Error checks for UI2D (4 checks) ----
	if ui2d.begin(&batcher, 0, 720) ~= bt.ERR_INVALID then return 104 end
	out.error_checks_passed = out.error_checks_passed + 1

	if ui2d.begin(&batcher, 1280, 720) ~= bt.OK then return 105 end
	if ui2d.pop_scissor(&batcher) ~= bt.ERR_INVALID then return 106 end
	out.error_checks_passed = out.error_checks_passed + 1

	// Tiny-VB batcher to verify atomic ERR_OVERFLOW (zero mutation on overflow)
	local tiny_vb: bt.Buffer
	local tiny_ib: bt.Buffer
	bf.slice_buffer(&slab, 0,       384, &tiny_vb) // capacity = 8 verts = 2 quads
	bf.slice_buffer(&slab, 2097152, 48,  &tiny_ib) // capacity = 12 indices = 2 quads
	local tiny_b: ui2d.Ui2dBatcher
	local tiny_cfg = ucfg
	tiny_cfg.vb_buf = tiny_vb
	tiny_cfg.ib_buf = tiny_ib
	if ui2d.init(&tiny_b, &tiny_cfg) ~= bt.OK then return 107 end
	if ui2d.begin(&tiny_b, 1280, 720) ~= bt.OK then return 108 end
	if ui2d.rect(&tiny_b, 0.0, 0.0, 10.0, 10.0, 0xFFFFFFFF) ~= bt.OK then return 109 end

	// Prepare atlas page, sprites, tilemap, polyline/bezier data
	local page: ui2d.UiAtlasPage = { width = 1024.0, height = 1024.0, inset = 0.5, _pad0 = 0 }
	for i in 0 ..< 2048 do
		local fi = i as f32
		local col = (i & 31) as f32
		local row = (i >> 5) as f32
		sprites[i as usize] = {
			x         = col * 38.0 + 8.0,
			y         = row * 11.0 + 4.0,
			w         = 32.0,
			h         = 32.0,
			region_x  = ((i & 15) as f32) * 64.0,
			region_y  = (((i >> 4) & 15) as f32) * 64.0,
			region_w  = 64.0,
			region_h  = 64.0,
			angle_rad = fi * 0.01745329,
			pivot_x   = 0.5,
			pivot_y   = 0.5,
			scale_x   = 0.85 + ((i & 7) as f32) * 0.05,
			scale_y   = 0.85 + (((i >> 3) & 7) as f32) * 0.05,
			rgba      = 0xE0C0A0FF ^ ((i as u32) << 8),
			flags     = (i as u32) & 3,
			_pad0     = 0
		}
	end
	if ui2d.atlas_batch(&tiny_b, &page, sprites, 4) ~= bt.ERR_OVERFLOW then return 110 end
	if tiny_b.vert_count ~= 4 or tiny_b.index_count ~= 6 or tiny_b.batch_count ~= 1 then return 111 end
	out.error_checks_passed = out.error_checks_passed + 1

	for t in 0 ..< 16 do
		tile_defs[t as usize] = {
			region_x = ((t & 3) as f32) * 64.0,
			region_y = ((t >> 2) as f32) * 64.0,
			region_w = 64.0,
			region_h = 64.0,
			flags    = (t as u32) & 3,
			_pad0    = 0
		}
	end
	for r in 0 ..< 128 do
		for c in 0 ..< 128 do
			local idx = (r * 128 + c) as usize
			if ((r + c) & 7) == 0 then
				tile_ids[idx] = ui2d.TILE_NONE
			else
				tile_ids[idx] = ((r * 5 + c * 3) & 15) as u32
			end
		end
	end
	local tmap: ui2d.UiTilemap = {
		origin_x   = -1024.0,
		origin_y   = -1024.0,
		tile_w     = 32.0,
		tile_h     = 32.0,
		view_x     = 0.0,
		view_y     = 0.0,
		view_w     = 1280.0, // 40 cols visible (cols 32..71)
		view_h     = 768.0,  // 24 rows visible (rows 32..55) -> 960 cells, 120 empty -> 840 quads
		indices    = tile_ids,
		tiles      = tile_defs,
		cols       = 128,
		rows       = 128,
		tile_count = 16,
		rgba       = 0xFFFFFFFF
	}
	if ui2d.tilemap(&tiny_b, &page, &tmap) ~= bt.ERR_OVERFLOW then return 112 end
	if tiny_b.vert_count ~= 4 or tiny_b.index_count ~= 6 or tiny_b.batch_count ~= 1 then return 113 end
	out.error_checks_passed = out.error_checks_passed + 1

	// Build 128-point polyline (zigzag wave -> 127 segments) & cubic bezier control points
	for i in 0 ..< 128 do
		local fi = i as f32
		local s, c = three.sincos_f32(fi * 0.25)
		poly_pts[i as usize] = { x = 40.0 + fi * 9.0, y = 360.0 + s * 140.0 + c * 30.0 }
	end
	local bez_ctrl: [4]ui2d.UiPoint
	bez_ctrl[0] = { x = 40.0,   y = 620.0 }
	bez_ctrl[1] = { x = 360.0,  y = 120.0 }
	bez_ctrl[2] = { x = 920.0,  y = 660.0 }
	bez_ctrl[3] = { x = 1240.0, y = 140.0 }

	// ---- Bench 0: Mixed UI2D Frame (1,344 quads across scissor/texture splits + flush) ----
	local cmd: bt.Cmd
	local smps0 = &samples_base[IDX_UI_MIXED * NUM_SAMPLES]
	local tot0: u64 = 0
	local chk0: u64 = 0x101
	local last_batches0: u64 = 0
	local vb_verts = vb_buf.cpu_va as *const ui2d.UiVertex

	for iter in 0 ..< (WARMUP_ITERS + NUM_SAMPLES) do
		local t0 = ostime.clock_monotonic_ns()
		if ui2d.begin(&batcher, 1280, 720) ~= bt.OK then return 114 end

		// Panel 0 (solid primitives + rounded + shadow + border + outline + disc)
		if ui2d.set_texture(&batcher, 0) ~= bt.OK then return 115 end
		if ui2d.push_scissor(&batcher, 16, 16, 1248, 688) ~= bt.OK then return 116 end
		for i in 0 ..< 256 do
			local fx = ((i & 15) as f32) * 74.0 + 24.0
			local fy = ((i >> 4) as f32) * 40.0 + 24.0
			if ui2d.rect(&batcher, fx, fy, 68.0, 32.0, 0x203040FF) ~= bt.OK then return 117 end
		end
		for i in 0 ..< 64 do
			local fx = ((i & 7) as f32) * 140.0 + 30.0
			local fy = ((i >> 3) as f32) * 76.0 + 30.0
			local rg: ui2d.UiRectGrad = { x = fx, y = fy, w = 128.0, h = 64.0, c_tl = 0xFF4060FF, c_tr = 0x40A0FFFF, c_br = 0x204080FF, c_bl = 0x102040FF }
			if ui2d.rect_grad(&batcher, &rg) ~= bt.OK then return 118 end
			local rr: ui2d.UiRectRounded = { x = fx + 4.0, y = fy + 4.0, w = 120.0, h = 56.0, radius_px = 8.0, rgba = 0x1A2230E0 }
			if ui2d.rect_rounded(&batcher, &rr) ~= bt.OK then return 119 end
			local shd: ui2d.UiShadow = { x = fx, y = fy + 6.0, w = 128.0, h = 64.0, blur_px = 10.0, rgba = 0x00000060 }
			if ui2d.shadow(&batcher, &shd) ~= bt.OK then return 120 end
			local brd: ui2d.UiRectBorder = { x = fx, y = fy, w = 128.0, h = 64.0, radius_px = 8.0, border_px = 2.0, rgba = 0x70C0FFFF, _pad0 = 0 }
			if ui2d.rect_border(&batcher, &brd) ~= bt.OK then return 121 end
			local dsc: ui2d.UiDisc = { cx = fx + 18.0, cy = fy + 18.0, radius = 12.0, angle_rad = 0.25, u0 = 0.0, v0 = 0.0, u1 = 1.0, v1 = 1.0, rgba = 0x44EE99FF, textured = 0 }
			if ui2d.disc(&batcher, &dsc) ~= bt.OK then return 122 end
		end
		for i in 0 ..< 32 do
			local fx = ((i & 7) as f32) * 140.0 + 30.0
			local fy = ((i >> 3) as f32) * 120.0 + 40.0
			local outl: ui2d.UiOutline = { x = fx, y = fy, w = 120.0, h = 40.0, thickness = 2.0, rgba = 0xFFFFFF80 }
			if ui2d.rect_outline(&batcher, &outl) ~= bt.OK then return 123 end
		end

		// Panel 1 (nested scissor + texture slot 1 -> nine_slice + three_slice)
		if ui2d.push_scissor(&batcher, 40, 40, 600, 620) ~= bt.OK then return 124 end
		if ui2d.set_texture(&batcher, tex_tbl.gpu_va + 64) ~= bt.OK then return 125 end
		for i in 0 ..< 32 do
			local fx = ((i & 3) as f32) * 145.0 + 48.0
			local fy = ((i >> 2) as f32) * 74.0 + 48.0
			local ns: ui2d.UiNineSlice = {
				x = fx, y = fy, w = 136.0, h = 66.0,
				pad_l = 10.0, pad_t = 10.0, pad_r = 10.0, pad_b = 10.0,
				u0 = 0.0, v0 = 0.0, u1 = 1.0, v1 = 1.0,
				iu0 = 0.25, iv0 = 0.25, iu1 = 0.75, iv1 = 0.75,
				rgba = 0xE0F0FFFF, _pad0 = 0
			}
			if ui2d.nine_slice(&batcher, &ns) ~= bt.OK then return 126 end
			local ts: ui2d.UiThreeSlice = {
				x = fx, y = fy + 4.0, w = 136.0, h = 24.0,
				pad_l = 8.0, pad_r = 8.0,
				u0 = 0.0, v0 = 0.0, u1 = 1.0, v1 = 1.0,
				iu0 = 0.2, iu1 = 0.8,
				rgba = 0xA0D0FFFF, _pad0 = 0
			}
			if ui2d.three_slice(&batcher, &ts) ~= bt.OK then return 127 end
		end
		if ui2d.pop_scissor(&batcher) ~= bt.OK then return 128 end

		// Panel 2 & 3 (two sibling scissor regions + distinct texture slots for SDF glyphs)
		for pan in 0 ..< 2 do
			local sx = 660 + (pan as i32) * 280
			if ui2d.push_scissor(&batcher, sx, 48, 260, 600) ~= bt.OK then return 129 end
			if ui2d.set_texture(&batcher, tex_tbl.gpu_va + ((pan as u64) + 2) * 64) ~= bt.OK then return 130 end
			for i in 0 ..< 64 do
				local gx = (sx as f32) + ((i & 7) as f32) * 24.0 + 8.0
				local gy = 60.0 + ((i >> 3) as f32) * 28.0
				local gl: ui2d.UiGlyph = {
					x = gx, y = gy, w = 18.0, h = 22.0,
					u0 = 0.0, v0 = 0.0, u1 = 0.125, v1 = 0.125,
					rgba = 0xF4F8FFFF, shadow_rgba = 0x000000A0
				}
				if ui2d.glyph_sdf(&batcher, &gl) ~= bt.OK then return 131 end
			end
			if ui2d.pop_scissor(&batcher) ~= bt.OK then return 132 end
		end
		if ui2d.pop_scissor(&batcher) ~= bt.OK then return 133 end

		if bf.begin(dev, &cmd, &cmd_ib) ~= bt.OK then return 134 end
		if ui2d.flush(&batcher, &cmd, rt_h, 1) ~= bt.OK then return 135 end
		if bf.finish(&cmd) ~= bt.OK then return 136 end
		local t1 = ostime.clock_monotonic_ns()

		if batcher.vert_count ~= 5376 or batcher.index_count ~= 8064 or batcher.batch_count < 4 or cmd.cursor == 0 then
			return 137
		end
		last_batches0 = batcher.batch_count as u64
		chk0 = hash_mix(chk0, (f32_bits(vb_verts[0].sx) as u64) ^ ((f32_bits(vb_verts[5375].sy) as u64) << 32) ^ cmd.cursor)
		if iter >= WARMUP_ITERS then
			local dt = t1 - t0
			smps0[iter - WARMUP_ITERS] = dt
			tot0 = tot0 + dt
		end
	end
	record_entry(out, IDX_UI_MIXED, smps0, tot0, 1344, last_batches0, chk0)

	// ---- Bench 1: UI2D Atlas Sprite Batch (2,048 transformed sprites coalesced into 1 batch) ----
	local smps1 = &samples_base[IDX_UI_ATLAS * NUM_SAMPLES]
	local tot1: u64 = 0
	local chk1: u64 = 0x102
	for iter in 0 ..< (WARMUP_ITERS + NUM_SAMPLES) do
		local t0 = ostime.clock_monotonic_ns()
		if ui2d.begin(&batcher, 1280, 720) ~= bt.OK then return 138 end
		if ui2d.set_texture(&batcher, tex_tbl.gpu_va + 64) ~= bt.OK then return 139 end
		if ui2d.atlas_batch(&batcher, &page, sprites, 2048) ~= bt.OK then return 140 end
		local t1 = ostime.clock_monotonic_ns()

		if batcher.vert_count ~= 8192 or batcher.index_count ~= 12288 or batcher.batch_count ~= 1 then
			return 141
		end
		chk1 = hash_mix(chk1, (f32_bits(vb_verts[4096].sx) as u64) ^ ((f32_bits(vb_verts[8191].u) as u64) << 32))
		if iter >= WARMUP_ITERS then
			local dt = t1 - t0
			smps1[iter - WARMUP_ITERS] = dt
			tot1 = tot1 + dt
		end
	end
	record_entry(out, IDX_UI_ATLAS, smps1, tot1, 2048, 1, chk1)

	// ---- Bench 2: UI2D Viewport-Culled Tilemap (128x128 grid -> 840 visible quads) ----
	local smps2 = &samples_base[IDX_UI_TILEMAP * NUM_SAMPLES]
	local tot2: u64 = 0
	local chk2: u64 = 0x103
	for iter in 0 ..< (WARMUP_ITERS + NUM_SAMPLES) do
		local t0 = ostime.clock_monotonic_ns()
		if ui2d.begin(&batcher, 1280, 720) ~= bt.OK then return 142 end
		if ui2d.set_texture(&batcher, tex_tbl.gpu_va + 128) ~= bt.OK then return 143 end
		if ui2d.tilemap(&batcher, &page, &tmap) ~= bt.OK then return 144 end
		local t1 = ostime.clock_monotonic_ns()

		if batcher.vert_count ~= 3360 or batcher.index_count ~= 5040 or batcher.batch_count ~= 1 then
			return 145
		end
		chk2 = hash_mix(chk2, (f32_bits(vb_verts[0].sx) as u64) ^ ((f32_bits(vb_verts[3359].sy) as u64) << 32))
		if iter >= WARMUP_ITERS then
			local dt = t1 - t0
			smps2[iter - WARMUP_ITERS] = dt
			tot2 = tot2 + dt
		end
	end
	record_entry(out, IDX_UI_TILEMAP, smps2, tot2, 840, 16384, chk2)

	// ---- Bench 3: UI2D Miter-Joined Polylines + Cubic Beziers (756 stroke quads) ----
	local smps3 = &samples_base[IDX_UI_STROKE * NUM_SAMPLES]
	local tot3: u64 = 0
	local chk3: u64 = 0x104
	local pl_desc: ui2d.UiPolyline = { points = poly_pts, count = 128, thickness = 4.5, rgba = 0x60E0FFFF, _pad0 = 0 }
	local bz_desc: ui2d.UiPolyline = { points = &bez_ctrl[0], count = 4, thickness = 3.5, rgba = 0xFF9040FF, _pad0 = 0 }
	for iter in 0 ..< (WARMUP_ITERS + NUM_SAMPLES) do
		local t0 = ostime.clock_monotonic_ns()
		if ui2d.begin(&batcher, 1280, 720) ~= bt.OK then return 146 end
		for _ in 0 ..< 4 do
			if ui2d.polyline(&batcher, &pl_desc) ~= bt.OK then return 147 end
		end
		for _ in 0 ..< 8 do
			if ui2d.bezier(&batcher, &bz_desc, bez_scr, 32) ~= bt.OK then return 148 end
		end
		local t1 = ostime.clock_monotonic_ns()

		// 4 * 127 + 8 * 31 = 508 + 248 = 756 quads -> 3024 verts, 4536 indices
		if batcher.vert_count ~= 3024 or batcher.index_count ~= 4536 then return 149 end
		chk3 = hash_mix(chk3, (f32_bits(vb_verts[0].sx) as u64) ^ ((f32_bits(vb_verts[3023].sy) as u64) << 32))
		if iter >= WARMUP_ITERS then
			local dt = t1 - t0
			smps3[iter - WARMUP_ITERS] = dt
			tot3 = tot3 + dt
		end
	end
	record_entry(out, IDX_UI_STROKE, smps3, tot3, 756, batcher.batch_count as u64, chk3)

	bf.free_slab(dev, &slab)
	bf.free_texture(dev, &rt_ui)
	bf.free_pipeline(dev, (ui_pipe.id as u64) | ((ui_pipe.gen as u64) << 32))
	return 0
end

// ============================================================================
// Domain 2: Real Hydro Particles (`std/bifrost/ergo_anim.asm`)
// ============================================================================
function bench_particles_suite(scratch: u64, samples_base: *u64, out: *ErgoBenchReport): i32
	// Caller scratch layout (~1.4 MiB)
	local pbuf   = (scratch + 0x000000) as *anim.Particle // 4096 * 64B = 256 KiB
	local bb_vs  = (scratch + 0x040000) as *three.Vertex  // 16384 * 48B = 768 KiB
	local bb_ix  = (scratch + 0x100000) as *u32           // 24576 * 4B = 96 KiB
	local pt_tex = (scratch + 0x120000) as *f32           // 4096 * 16 * 4B = 256 KiB

	local sys: anim.ParticleSystem
	local grav: three.Vec3 = { x = 0.0, y = -9.81, z = 0.0 }
	if anim.particle_system_init(&sys, pbuf, 4096, 0xA5A5F0F012345678) ~= bt.OK then return 200 end
	if anim.particle_system_set_forces(&sys, &grav, 0.35) ~= bt.OK then return 201 end

	local em: anim.ParticleEmitter = {
		pos         = { x = 0.0, y = 1.0, z = 0.0 },
		pos_jitter  = { x = 2.0, y = 0.5, z = 2.0 },
		vel_min     = { x = -3.0, y = 4.0, z = -3.0 },
		vel_max     = { x = 3.0, y = 10.0, z = 3.0 },
		life_min    = 0.50,
		life_max    = 1.50,
		size_start  = 0.25,
		size_end    = 0.05,
		color_start = 0xFFFFB040,
		color_end   = 0x003050FF,
		rot_min     = -3.14159,
		rot_max     = 3.14159,
		spin_min    = -4.0,
		spin_max    = 4.0,
		emit_rate   = 8000.0,
		emit_accum  = 0.0,
		flags       = 1,
		_pad0       = 0
	}

	local cam: three.Camera
	cam:perspective(60.0, 1.7777778, 0.1, 200.0)
	cam:set_position(0.0, 4.0, 14.0)
	cam:look_at(0.0, 1.0, 0.0)
	cam:update()

	// ---- Error checks for Particles (4 checks) ----
	if anim.particle_system_step(&sys, -0.016) ~= bt.ERR_INVALID then return 202 end
	out.error_checks_passed = out.error_checks_passed + 1

	local rc_ov, sp_ov = anim.particle_emit_burst(&sys, &em, 5000)
	if rc_ov ~= bt.ERR_OOM or sp_ov ~= 4096 or sys.count ~= 4096 then return 203 end
	out.error_checks_passed = out.error_checks_passed + 1

	local bad_bb: anim.ParticleBillboardDesc = {
		cam = &cam, dst_verts = bb_vs, dst_indices = bb_ix,
		vert_cap = 16, index_cap = 24, pick_base = 0, flags = anim.PARTICLE_BILLBOARD_PICK_ID
	}
	local rc_bb_ov, cnt_bb_ov = anim.particle_build_billboards(&sys, &bad_bb)
	if rc_bb_ov ~= bt.ERR_OVERFLOW or cnt_bb_ov ~= 4096 then return 204 end
	out.error_checks_passed = out.error_checks_passed + 1

	local rc_pk_ov, cnt_pk_ov = anim.particle_pack_rgba32f_tex(&sys, pt_tex, 100)
	if rc_pk_ov ~= bt.ERR_OVERFLOW or cnt_pk_ov ~= 4096 then return 205 end
	out.error_checks_passed = out.error_checks_passed + 1

	// ---- Bench 4: Burst Emit (4,096 particles PRNG + jitter + init) ----
	local smps4 = &samples_base[IDX_PART_EMIT * NUM_SAMPLES]
	local tot4: u64 = 0
	local chk4: u64 = 0x201
	for iter in 0 ..< (WARMUP_ITERS + NUM_SAMPLES) do
		local t0 = ostime.clock_monotonic_ns()
		if anim.particle_system_reset(&sys, 0xCAFEBABE00000001 + (iter as u64)) ~= bt.OK then return 206 end
		local rc, spawned = anim.particle_emit_burst(&sys, &em, 4096)
		local t1 = ostime.clock_monotonic_ns()
		if rc ~= bt.OK or spawned ~= 4096 or sys.count ~= 4096 then return 207 end
		if pbuf[0].id ~= 1 or pbuf[4095].id ~= 4096 then return 208 end
		chk4 = hash_mix(chk4, (f32_bits(pbuf[1234].pos.x) as u64) ^ ((f32_bits(pbuf[4095].vel.y) as u64) << 32))
		if iter >= WARMUP_ITERS then
			local dt = t1 - t0
			smps4[iter - WARMUP_ITERS] = dt
			tot4 = tot4 + dt
		end
	end
	record_entry(out, IDX_PART_EMIT, smps4, tot4, 4096, sys.count as u64, chk4)

	// ---- Bench 5: Steady-State Step + Compaction + Rate Refill (4,096 capacity) ----
	// Prime with staggered ages so every step retires + compacts + refills continuously
	if anim.particle_system_reset(&sys, 0x13579BDF2468ACE0) ~= bt.OK then return 209 end
	local rc_init, sp_init = anim.particle_emit_burst(&sys, &em, 4096)
	if rc_init ~= bt.OK or sp_init ~= 4096 then return 210 end
	for i in 0 ..< 4096 do
		local frac = ((i & 255) as f32) / 256.0
		pbuf[i as usize].age = pbuf[i as usize].lifetime * frac * 0.95
	end

	local smps5 = &samples_base[IDX_PART_STEP * NUM_SAMPLES]
	local tot5: u64 = 0
	local chk5: u64 = 0x202
	local retired_acc: u64 = 0
	local stepped_acc: u64 = 0
	for iter in 0 ..< (WARMUP_ITERS + NUM_SAMPLES) do
		local before_cnt = sys.count
		if before_cnt < 3900 then return 210 end
		local t0 = ostime.clock_monotonic_ns()
		if anim.particle_system_step(&sys, 0.016) ~= bt.OK then return 211 end
		local after_step = sys.count
		local rc_r, sp_r = anim.particle_emit_rate(&sys, &em, 0.016)
		local t1 = ostime.clock_monotonic_ns()
		if rc_r ~= bt.OK and rc_r ~= bt.ERR_OOM then return 212 end
		// Verify strict birth-order preservation & finite coordinates
		if sys.count > 1 then
			local prev_id = pbuf[0].id
			for k in 1 ..< sys.count do
				if pbuf[k as usize].id <= prev_id then return 213 end
				prev_id = pbuf[k as usize].id
			end
		end
		if sys.count == 0 or not f32_is_finite(pbuf[0].pos.x) then return 214 end
		chk5 = hash_mix(chk5, (sys.count as u64) ^ ((sp_r as u64) << 16) ^ ((f32_bits(pbuf[0].pos.y) as u64) << 32))
		if iter >= WARMUP_ITERS then
			local dt = t1 - t0
			smps5[iter - WARMUP_ITERS] = dt
			tot5 = tot5 + dt
			stepped_acc = stepped_acc + (before_cnt as u64)
			if before_cnt >= after_step then
				retired_acc = retired_acc + ((before_cnt - after_step) as u64)
			end
		end
	end
	if retired_acc == 0 then return 214 end
	record_entry(out, IDX_PART_STEP, smps5, tot5, stepped_acc / (NUM_SAMPLES as u64), retired_acc, chk5)

	// Top back up to exact 4,096 live particles for billboard / texture-pack / point benches
	local rc_top, _ = anim.particle_emit_burst(&sys, &em, 4096)
	if (rc_top ~= bt.OK and rc_top ~= bt.ERR_OOM) or sys.count ~= 4096 then return 215 end

	// ---- Bench 6: Camera-Facing Billboards (4,096 particles -> 16,384 verts, 24,576 indices) ----
	local bb_desc: anim.ParticleBillboardDesc = {
		cam         = &cam,
		dst_verts   = bb_vs,
		dst_indices = bb_ix,
		vert_cap    = 16384,
		index_cap   = 24576,
		pick_base   = 0,
		flags       = anim.PARTICLE_BILLBOARD_PICK_ID
	}
	for mode in 0 ..< 2 do
		local bench = IDX_PART_BBOARD
		if mode == 1 then
			bench = IDX_SORTED_BBOARD
			bb_desc.flags = bb_desc.flags | anim.PARTICLE_BACK_TO_FRONT
		end
		local smps6 = &samples_base[bench * NUM_SAMPLES]
		local tot6: u64 = 0
		local chk6: u64 = 0x203
		for iter in 0 ..< (WARMUP_ITERS + NUM_SAMPLES) do
			local t0 = ostime.clock_monotonic_ns()
			local rc, built = anim.particle_build_billboards(&sys, &bb_desc)
			local t1 = ostime.clock_monotonic_ns()
			if rc ~= bt.OK or built ~= 4096 then return 216 end
			chk6 = hash_mix(chk6, (f32_bits(bb_vs[0].px) as u64) ^ ((f32_bits(bb_vs[16383].py) as u64) << 32) ^ (bb_ix[24575] as u64))
			if iter >= WARMUP_ITERS then
				local dt = t1 - t0
				smps6[iter - WARMUP_ITERS] = dt
				tot6 = tot6 + dt
			end
		end
		if mode == 1 then
			local last_depth: f32 = 0.0
			local last_index: u32 = 0
			for i in 0 ..< 4096 do
				local base = bb_ix[i * 6]
				if base >= 16384 or (base & 3) ~= 0 then return 221 end
				local p = &pbuf[(base / 4) as usize].pos
				local depth = p.x * bb_vs[0].nx + p.y * bb_vs[0].ny + p.z * bb_vs[0].nz
				if i > 0 and (depth < last_depth or (depth == last_depth and base <= last_index)) then return 222 end
				last_depth = depth
				last_index = base
				chk6 = hash_mix(chk6, base as u64)
			end
		end
		record_entry(out, bench, smps6, tot6, 4096, 16384, chk6)
	end

	// ---- Bench 7: Particle RGBA32F Texture Pack + AABB Bounds (4,096 particles) ----
	local smps7 = &samples_base[IDX_PART_PACK * NUM_SAMPLES]
	local tot7: u64 = 0
	local chk7: u64 = 0x204
	local aabb: three.Aabb
	for iter in 0 ..< (WARMUP_ITERS + NUM_SAMPLES) do
		local t0 = ostime.clock_monotonic_ns()
		local rc_p, packed = anim.particle_pack_rgba32f_tex(&sys, pt_tex, 4096)
		local rc_b = anim.particle_compute_bounds(&sys, &aabb)
		local t1 = ostime.clock_monotonic_ns()
		if rc_p ~= bt.OK or packed ~= 4096 or rc_b ~= bt.OK then return 217 end
		if aabb.min.x >= aabb.max.x or aabb.min.y >= aabb.max.y then return 218 end
		chk7 = hash_mix(chk7, (f32_bits(pt_tex[0]) as u64) ^ ((f32_bits(aabb.max.y) as u64) << 32))
		if iter >= WARMUP_ITERS then
			local dt = t1 - t0
			smps7[iter - WARMUP_ITERS] = dt
			tot7 = tot7 + dt
		end
	end
	record_entry(out, IDX_PART_PACK, smps7, tot7, 4096, 4, chk7)

	// ---- Bench 8: Particle Point Vertices (4,096 particles) ----
	local smps8 = &samples_base[IDX_PART_POINTS * NUM_SAMPLES]
	local tot8: u64 = 0
	local chk8: u64 = 0x205
	for iter in 0 ..< (WARMUP_ITERS + NUM_SAMPLES) do
		local t0 = ostime.clock_monotonic_ns()
		local rc, built = anim.particle_build_points(&sys, bb_vs, 16384)
		local t1 = ostime.clock_monotonic_ns()
		if rc ~= bt.OK or built ~= 4096 then return 219 end
		chk8 = hash_mix(chk8, (f32_bits(bb_vs[0].px) as u64) ^ ((f32_bits(bb_vs[4095].pz) as u64) << 32))
		if iter >= WARMUP_ITERS then
			local dt = t1 - t0
			smps8[iter - WARMUP_ITERS] = dt
			tot8 = tot8 + dt
		end
	end
	record_entry(out, IDX_PART_POINTS, smps8, tot8, 4096, 4096, chk8)

	return 0
end

// ============================================================================
// Domain 3: Real Hydro Animation & Skeletal Skinning (`ergo_anim.asm`)
// ============================================================================
function bench_anim_suite(scratch: u64, samples_base: *u64, out: *ErgoBenchReport): i32
	// Caller scratch layout (~480 KiB)
	local nodes_p   = (scratch + 0x00000) as *three.SceneNode    // 128 * 512B = 64 KiB
	local lights_p  = (scratch + 0x10000) as *three.Light        // 4 * 64B = 256 B
	local key_times = (scratch + 0x11000) as *f32                // 32 * 4B = 128 B
	local key_vals  = (scratch + 0x12000) as *f32                // 192 * 32 * 4 * 4B = 96 KiB
	local samplers  = (scratch + 0x2A000) as *anim.AnimSampler   // 192 * 24B = 4.5 KiB
	local channels  = (scratch + 0x2C000) as *anim.AnimChannel   // 192 * 16B = 3 KiB
	local tracks    = (scratch + 0x2D000) as *anim.AnimTrack     // 4 * 32B = 128 B
	local j_nodes   = (scratch + 0x2E000) as *u64                // 64 * 8B = 512 B
	local inv_binds = (scratch + 0x2F000) as *three.Mat4         // 64 * 64B = 4 KiB
	local out_mats  = (scratch + 0x30000) as *three.Mat4         // 64 * 64B = 4 KiB
	local skin_tex  = (scratch + 0x31000) as *f32                // 64 * 16 * 4B = 4 KiB
	local src_verts = (scratch + 0x34000) as *three.Vertex       // 2048 * 48B = 96 KiB
	local dst_verts = (scratch + 0x4C000) as *three.Vertex       // 2048 * 48B = 96 KiB
	local weights   = (scratch + 0x64000) as *anim.SkinVertWeight // 2048 * 24B = 48 KiB

	local scene: three.Scene
	if scene:init(nodes_p, 128, lights_p, 4) ~= bt.OK then return 300 end

	// Build 64-joint skeleton: 8 chains x depth 8
	local root_h = scene:add_group()
	if root_h == 0 then return 301 end
	for ch_i in 0 ..< 8 do
		local parent_h = root_h
		for d in 0 ..< 8 do
			local j = ch_i * 8 + d
			local nh = scene:add_group()
			if nh == 0 then return 302 end
			if scene:set_parent(nh, parent_h) ~= bt.OK then return 303 end
			scene:set_position(nh, ((ch_i as f32) - 3.5) * 0.25, 0.35, 0.0)
			j_nodes[j as usize] = nh
			parent_h = nh
		end
	end
	scene:update_world_matrices()

	// Build 32 keyframe times in [0.0 .. 3.1] and 192 channels (pos, rot, scale per joint)
	for k in 0 ..< 32 do
		key_times[k as usize] = (k as f32) * 0.1
	end
	for j in 0 ..< 64 do
		local fj = j as f32
		// Sampler 3*j + 0: POS (3 floats/key)
		local s_pos = (j * 3 + 0) as usize
		local v_pos = &key_vals[s_pos * 128]
		for k in 0 ..< 32 do
			local ang = ((k as f32) * 0.2) + fj * 0.1
			local sn, cv = three.sincos_f32(ang)
			v_pos[(k * 3 + 0) as usize] = sn * 0.15
			v_pos[(k * 3 + 1) as usize] = 0.35 + cv * 0.05
			v_pos[(k * 3 + 2) as usize] = sn * 0.08
		end
		samplers[s_pos] = { times = key_times, values = v_pos, key_count = 32, interp = anim.ANIM_INTERP_LINEAR }
		channels[s_pos] = { node_h = j_nodes[j as usize], path = anim.ANIM_PATH_POS, sampler_idx = s_pos as u32 }

		// Sampler 3*j + 1: ROT (4 floats/key, unit Quat)
		local s_rot = (j * 3 + 1) as usize
		local v_rot = &key_vals[s_rot * 128]
		local axis: three.Vec3 = { x = 0.2, y = 0.9, z = 0.38 }
		for k in 0 ..< 32 do
			local q: anim.Quat
			anim.quat_from_axis_angle(&q, &axis, ((k as f32) * 0.12) + fj * 0.05)
			v_rot[(k * 4 + 0) as usize] = q.x
			v_rot[(k * 4 + 1) as usize] = q.y
			v_rot[(k * 4 + 2) as usize] = q.z
			v_rot[(k * 4 + 3) as usize] = q.w
		end
		samplers[s_rot] = { times = key_times, values = v_rot, key_count = 32, interp = anim.ANIM_INTERP_LINEAR }
		channels[s_rot] = { node_h = j_nodes[j as usize], path = anim.ANIM_PATH_ROT, sampler_idx = s_rot as u32 }

		// Sampler 3*j + 2: SCALE (3 floats/key, slightly non-uniform to exercise cofactor normal path!)
		local s_scl = (j * 3 + 2) as usize
		local v_scl = &key_vals[s_scl * 128]
		for k in 0 ..< 32 do
			local s_mod = 0.95 + 0.1 * ((k & 3) as f32) * 0.33
			v_scl[(k * 3 + 0) as usize] = s_mod
			v_scl[(k * 3 + 1) as usize] = 1.02
			v_scl[(k * 3 + 2) as usize] = 1.0 / s_mod
		end
		samplers[s_scl] = { times = key_times, values = v_scl, key_count = 32, interp = anim.ANIM_INTERP_LINEAR }
		channels[s_scl] = { node_h = j_nodes[j as usize], path = anim.ANIM_PATH_SCALE, sampler_idx = s_scl as u32 }

		// Inverse bind matrix (invert initial world pose)
		three.mat4_identity(&inv_binds[j as usize])
		inv_binds[j as usize].m[7] = -0.35 * ((j & 7) as f32)
	end

	local clip: anim.AnimClip = {
		samplers      = samplers,
		sampler_count = 192,
		channels      = channels,
		channel_count = 192,
		duration      = 3.1,
		looping       = 1
	}
	local mixer: anim.AnimMixer
	if anim.anim_mixer_init(&mixer, tracks, 4) ~= bt.OK then return 304 end
	if anim.anim_mixer_play(&mixer, &clip, 1.0, 1) < 0 then return 305 end

	local skin: anim.Skin = {
		joint_nodes   = j_nodes,
		inv_bind_mats = inv_binds,
		joint_count   = 64,
		_pad0         = 0
	}

	// Build 2,048 skinned vertices with 4 normalized joint weights each
	for i in 0 ..< 2048 do
		local fi = i as f32
		local ang = fi * 0.0314159
		local sn, cv = three.sincos_f32(ang)
		src_verts[i as usize] = {
			px = cv * 0.6, py = (fi / 2048.0) * 2.8, pz = sn * 0.6, pw = 1.0,
			nx = cv, ny = 0.0, nz = sn, nw = 1.0,
			u = (i & 31) as f32 / 32.0, v = fi / 2048.0, cr = 1.0, cg = 1.0
		}
		local j0 = ((i >> 5) & 63) as u16
		local j1 = ((j0 + 1) & 63) as u16
		local j2 = ((j0 + 8) & 63) as u16
		local j3 = ((j0 + 9) & 63) as u16
		weights[i as usize].joints[0] = j0
		weights[i as usize].joints[1] = j1
		weights[i as usize].joints[2] = j2
		weights[i as usize].joints[3] = j3
		weights[i as usize].weights[0] = 0.50
		weights[i as usize].weights[1] = 0.25
		weights[i as usize].weights[2] = 0.15
		weights[i as usize].weights[3] = 0.10
	end

	local deform_desc: anim.SkinDeformDesc = {
		src_verts    = src_verts,
		skin_weights = weights,
		joint_mats   = out_mats,
		dst_verts    = dst_verts,
		vert_count   = 2048,
		joint_count  = 64
	}

	// ---- Error checks for Animation / Skinning (3 checks) ----
	if anim.skin_compute_matrices(nil, &scene, out_mats) ~= bt.ERR_INVALID then return 306 end
	out.error_checks_passed = out.error_checks_passed + 1

	local bad_def = deform_desc
	bad_def.joint_count = 0
	if anim.skin_deform_vertices_cpu(&bad_def) ~= bt.ERR_INVALID then return 307 end
	out.error_checks_passed = out.error_checks_passed + 1

	local bad_mixer: anim.AnimMixer
	if anim.anim_mixer_init(&bad_mixer, nil, 4) ~= bt.ERR_INVALID then return 308 end
	out.error_checks_passed = out.error_checks_passed + 1

	// ---- Bench 9: AnimMixer Update (192 channels x 32 keys) + 64-Joint World Hierarchy ----
	local smps9 = &samples_base[IDX_ANIM_MIXER * NUM_SAMPLES]
	local tot9: u64 = 0
	local chk9: u64 = 0x301
	local leaf_pos: three.Vec3
	for iter in 0 ..< (WARMUP_ITERS + NUM_SAMPLES) do
		local t0 = ostime.clock_monotonic_ns()
		anim.anim_mixer_update(&mixer, &scene, 0.037)
		scene:update_world_matrices()
		local t1 = ostime.clock_monotonic_ns()

		if scene:node_world_pos(j_nodes[63], &leaf_pos) ~= bt.OK then return 309 end
		if not f32_is_finite(leaf_pos.x) or not f32_is_finite(leaf_pos.y) then return 310 end
		chk9 = hash_mix(chk9, (f32_bits(leaf_pos.x) as u64) ^ ((f32_bits(leaf_pos.y) as u64) << 32))
		if iter >= WARMUP_ITERS then
			local dt = t1 - t0
			smps9[iter - WARMUP_ITERS] = dt
			tot9 = tot9 + dt
		end
	end
	record_entry(out, IDX_ANIM_MIXER, smps9, tot9, 192, 64, chk9)

	// ---- Bench 10: Skin Matrix Palette Compute + RGBA32F Pack (16 x 64 = 1,024 joints/sample) ----
	local smps10 = &samples_base[IDX_ANIM_SKIN_MAT * NUM_SAMPLES]
	local tot10: u64 = 0
	local chk10: u64 = 0x302
	for iter in 0 ..< (WARMUP_ITERS + NUM_SAMPLES) do
		local t0 = ostime.clock_monotonic_ns()
		for _ in 0 ..< 16 do
			if anim.skin_compute_matrices(&skin, &scene, out_mats) ~= bt.OK then return 311 end
			if anim.skin_pack_rgba32f_tex(out_mats, 64, skin_tex) ~= 64 then return 312 end
		end
		local t1 = ostime.clock_monotonic_ns()
		chk10 = hash_mix(chk10, (f32_bits(skin_tex[0]) as u64) ^ ((f32_bits(skin_tex[255]) as u64) << 32))
		if iter >= WARMUP_ITERS then
			local dt = t1 - t0
			smps10[iter - WARMUP_ITERS] = dt
			tot10 = tot10 + dt
		end
	end
	record_entry(out, IDX_ANIM_SKIN_MAT, smps10, tot10, 1024, 64, chk10)

	// ---- Bench 11: CPU Linear Blend Skinning (2,048 vertices x 4 bone weights, cofactor normals) ----
	local smps11 = &samples_base[IDX_ANIM_SKIN_CPU * NUM_SAMPLES]
	local tot11: u64 = 0
	local chk11: u64 = 0x303
	for iter in 0 ..< (WARMUP_ITERS + NUM_SAMPLES) do
		local t0 = ostime.clock_monotonic_ns()
		if anim.skin_deform_vertices_cpu(&deform_desc) ~= bt.OK then return 313 end
		local t1 = ostime.clock_monotonic_ns()
		if not f32_is_finite(dst_verts[0].px) or not f32_is_finite(dst_verts[2047].nx) then return 314 end
		chk11 = hash_mix(chk11, (f32_bits(dst_verts[0].px) as u64) ^ ((f32_bits(dst_verts[2047].py) as u64) << 32))
		if iter >= WARMUP_ITERS then
			local dt = t1 - t0
			smps11[iter - WARMUP_ITERS] = dt
			tot11 = tot11 + dt
		end
	end
	record_entry(out, IDX_ANIM_SKIN_CPU, smps11, tot11, 2048, 4, chk11)

	// ---- Bench 12: CPU Linear Blend Skinning + AABB Reduction (2,048 vertices) ----
	local smps12 = &samples_base[IDX_ANIM_SKIN_BOX * NUM_SAMPLES]
	local tot12: u64 = 0
	local chk12: u64 = 0x304
	local sk_aabb: three.Aabb
	for iter in 0 ..< (WARMUP_ITERS + NUM_SAMPLES) do
		local t0 = ostime.clock_monotonic_ns()
		if anim.skin_deform_vertices_cpu_bounds(&deform_desc, &sk_aabb) ~= bt.OK then return 315 end
		local t1 = ostime.clock_monotonic_ns()
		if sk_aabb.min.x >= sk_aabb.max.x or sk_aabb.min.y >= sk_aabb.max.y then return 316 end
		chk12 = hash_mix(chk12, (f32_bits(sk_aabb.min.x) as u64) ^ ((f32_bits(sk_aabb.max.z) as u64) << 32))
		if iter >= WARMUP_ITERS then
			local dt = t1 - t0
			smps12[iter - WARMUP_ITERS] = dt
			tot12 = tot12 + dt
		end
	end
	record_entry(out, IDX_ANIM_SKIN_BOX, smps12, tot12, 2048, 4, chk12)

	// Break weight locality without changing the palette or influence count.
	for i in 0 ..< 2048 do
		local shift = ((i & 31) as f32) * 0.001
		weights[i].weights[2] = 0.15 + shift
		weights[i].weights[3] = 0.10 - shift
	end
	local varied = &samples_base[IDX_SKIN_VARIED * NUM_SAMPLES]
	local total: u64 = 0
	local digest: u64 = 0x305
	for iter in 0 ..< (WARMUP_ITERS + NUM_SAMPLES) do
		local start = ostime.clock_monotonic_ns()
		if anim.skin_deform_vertices_cpu(&deform_desc) ~= bt.OK then return 317 end
		local elapsed = ostime.clock_monotonic_ns() - start
		if iter >= WARMUP_ITERS then
			varied[iter - WARMUP_ITERS] = elapsed
			total += elapsed
		end
	end
	local words = dst_verts as *const u64
	for i in 0 ..< (2048 * 6) do digest = hash_mix(digest, words[i]) end
	record_entry(out, IDX_SKIN_VARIED, varied, total, 2048, 4, digest)

	// ---- Bench 13: Quat SLERP + TRS Mat4 Hot Loop (2,048x per sample) ----
	local smps13 = &samples_base[IDX_ANIM_QUAT_TRS * NUM_SAMPLES]
	local tot13: u64 = 0
	local chk13: u64 = 0x305
	local qa: anim.Quat
	local qb: anim.Quat
	local qout: anim.Quat
	local ax_a: three.Vec3 = { x = 0.3, y = 0.8, z = 0.5 }
	local ax_b: three.Vec3 = { x = -0.6, y = 0.5, z = 0.6 }
	anim.quat_from_axis_angle(&qa, &ax_a, 0.45)
	anim.quat_from_axis_angle(&qb, &ax_b, 2.15)
	local pos_v: three.Vec3 = { x = 1.5, y = -0.75, z = 3.25 }
	local scl_v: three.Vec3 = { x = 1.1, y = 0.9, z = 1.05 }
	local mtmp: three.Mat4
	for iter in 0 ..< (WARMUP_ITERS + NUM_SAMPLES) do
		local t0 = ostime.clock_monotonic_ns()
		for i in 0 ..< 2048 do
			local frac = ((i & 255) as f32) * (1.0 / 256.0)
			anim.quat_slerp(&qout, &qa, &qb, frac)
			anim.mat4_trs_quat(&mtmp, &pos_v, &qout, &scl_v)
		end
		local t1 = ostime.clock_monotonic_ns()
		if not f32_is_finite(mtmp.m[0]) then return 317 end
		chk13 = hash_mix(chk13, (f32_bits(mtmp.m[0]) as u64) ^ ((f32_bits(mtmp.m[10]) as u64) << 32))
		if iter >= WARMUP_ITERS then
			local dt = t1 - t0
			smps13[iter - WARMUP_ITERS] = dt
			tot13 = tot13 + dt
		end
	end
	record_entry(out, IDX_ANIM_QUAT_TRS, smps13, tot13, 2048, 0, chk13)

	return 0
end

// ============================================================================
// Domain 4: Real Hydro Geometry Hot Loops (`scene.asm` & `ergo_assets.asm`)
// ============================================================================
function bench_geometry_suite(dev: *bt.Device, samples_base: *u64, out: *ErgoBenchReport): i32
	local pipe: bt.Handle
	local gdesc: bt.GfxDesc = {
		color_count = 1, depth_fmt = bt.FMT_D32F,
		cull = bt.CULL_BACK, vb_stride = three.VERTEX_STRIDE, ..0
	}
	gdesc.color_fmt[0] = bt.FMT_BGRA8
	if bf.new_gfx(dev, &gdesc, &pipe) ~= bt.OK then return 400 end

	local rt_dep: bt.Texture
	local td_dep: bt.TextureDesc = { width = 64, height = 64, format = bt.FMT_D32F, mem = bt.MEM_GPU, ..0 }
	if bf.new_texture(dev, &td_dep, &rt_dep) ~= bt.OK then return 401 end

	local slots: [2]bt.SwapSlot
	local sc: bt.Swapchain
	local scd: bt.SwapchainDesc = {
		slots_ptr = (&slots[0]) as u64, slot_count = 2,
		width = 64, height = 64, format = bt.FMT_BGRA8, ..0
	}
	if bf.new_swapchain(dev, &sc, &scd) ~= bt.OK then return 402 end

	local renderer: three.Renderer
	local rcfg: three.RendererConfig = {
		standard_pipe  = pipe,
		basic_pipe     = pipe,
		depth_tex      = rt_dep.handle,
		ib_bytes       = 65536,
		ubo_bytes      = 65536,
		geo_slab_bytes = 2097152, // 2 MiB geometry slab
		clear_bgra     = 0xFF000000,
		flags          = 0
	}
	if renderer:init(dev, &sc, &rcfg) ~= bt.OK then return 403 end

	// Slabs for StaticBatch (VB: 1 MiB, IB: 512 KiB) and DynamicMeshStream (VB: 1 MiB, IB: 256 KiB)
	local sb_slab: bt.Slab
	local ds_slab: bt.Slab
	if bf.alloc_slab(dev, 1572864, bt.MEM_UPLOAD, &sb_slab) ~= bt.OK then return 404 end
	if bf.alloc_slab(dev, 1310720, bt.MEM_UPLOAD, &ds_slab) ~= bt.OK then return 405 end
	local sb_vb: bt.Buffer
	local sb_ib: bt.Buffer
	local ds_vb: bt.Buffer
	local ds_ib: bt.Buffer
	bf.slice_buffer(&sb_slab, 0,       1048576, &sb_vb)
	bf.slice_buffer(&sb_slab, 1048576, 524288,  &sb_ib)
	bf.slice_buffer(&ds_slab, 0,       1048576, &ds_vb)
	bf.slice_buffer(&ds_slab, 1048576, 262144,  &ds_ib)

	// ---- Error checks for Geometry (5 checks) ----
	local bad_geo: three.Geometry
	if three.allocate_geometry(&renderer, 0, 12, &bad_geo) ~= bt.ERR_INVALID then return 406 end
	out.error_checks_passed = out.error_checks_passed + 1

	local bad_cyl: ast.CylinderDesc = { radius_top = 0.5, radius_bot = 0.5, height = 1.0, radial_segs = 2, height_segs = 1, open_ended = 0 }
	if ast.cylinder_geometry(&renderer, &bad_cyl, &bad_geo) ~= bt.ERR_INVALID then return 407 end
	out.error_checks_passed = out.error_checks_passed + 1

	if ast.icosphere_geometry(&renderer, 0.0, 2, &bad_geo) ~= bt.ERR_INVALID then return 408 end
	out.error_checks_passed = out.error_checks_passed + 1

	// Build source icosphere (subdiv=2 -> 300 verts, 960 indices) for static batch error check + benchmark
	local src_ico: three.Geometry
	if ast.icosphere_geometry(&renderer, 0.5, 2, &src_ico) ~= bt.OK then return 409 end

	local tiny_sb: three.StaticBatch
	if three.static_batch_init(&tiny_sb, &sb_vb, &sb_ib, 100, 100) ~= bt.OK then return 410 end
	local id_mat: three.Mat4
	three.mat4_identity(&id_mat)
	if three.static_batch_add(&tiny_sb, &src_ico, &id_mat, 0) ~= bt.ERR_OOM then return 411 end
	if tiny_sb.vert_count ~= 0 or tiny_sb.idx_count ~= 0 then return 412 end
	out.error_checks_passed = out.error_checks_passed + 1

	local tiny_ds: three.DynamicMeshStream
	if three.dyn_stream_init(&tiny_ds, &ds_vb, &ds_ib, 3) ~= bt.OK then return 413 end
	three.dyn_stream_begin_frame(&tiny_ds, 0)
	if three.dyn_stream_alloc(&tiny_ds, 50000, 100, &bad_geo) ~= bt.ERR_OOM then return 414 end
	out.error_checks_passed = out.error_checks_passed + 1

	// ---- Bench 14: Procedural Geometry Suite (Box + Sphere + Torus + Cylinder + Capsule + Icosphere) ----
	local cyl_d: ast.CylinderDesc = { radius_top = 0.4, radius_bot = 0.6, height = 1.5, radial_segs = 32, height_segs = 4, open_ended = 0 }
	local cap_d: ast.CapsuleDesc  = { radius = 0.45, length = 1.0, cap_segs = 8, radial_segs = 24 }
	local g_box: three.Geometry
	local g_sph: three.Geometry
	local g_tor: three.Geometry
	local g_cyl: three.Geometry
	local g_cap: three.Geometry
	local g_ico: three.Geometry

	local smps14 = &samples_base[IDX_GEO_PROC * NUM_SAMPLES]
	local tot14: u64 = 0
	local chk14: u64 = 0x401
	local tot_verts14: u64 = 0
	local tot_idx14: u64 = 0
	for iter in 0 ..< (WARMUP_ITERS + NUM_SAMPLES) do
		local t0 = ostime.clock_monotonic_ns()
		renderer.geo_cursor = 0
		if three.box_geometry(&renderer, 1.0, 1.0, 1.0, &g_box) ~= bt.OK then return 415 end
		if three.sphere_geometry(&renderer, 1.0, 32, 16, &g_sph) ~= bt.OK then return 416 end
		if three.torus_geometry(&renderer, 1.0, 0.3, 24, 32, &g_tor) ~= bt.OK then return 417 end
		if ast.cylinder_geometry(&renderer, &cyl_d, &g_cyl) ~= bt.OK then return 418 end
		if ast.capsule_geometry(&renderer, &cap_d, &g_cap) ~= bt.OK then return 419 end
		if ast.icosphere_geometry(&renderer, 1.0, 3, &g_ico) ~= bt.OK then return 420 end
		local t1 = ostime.clock_monotonic_ns()

		tot_verts14 = (g_box.vert_count + g_sph.vert_count + g_tor.vert_count + g_cyl.vert_count + g_cap.vert_count + g_ico.vert_count) as u64
		tot_idx14   = (g_box.idx_count + g_sph.idx_count + g_tor.idx_count + g_cyl.idx_count + g_cap.idx_count + g_ico.idx_count) as u64
		if tot_verts14 == 0 or tot_idx14 == 0 then return 421 end
		local ico_vs = g_ico.vb_cpu as *const three.Vertex
		chk14 = hash_mix(chk14, (f32_bits(ico_vs[0].px) as u64) ^ ((f32_bits(ico_vs[(g_ico.vert_count - 1) as usize].nz) as u64) << 32) ^ tot_verts14)
		if iter >= WARMUP_ITERS then
			local dt = t1 - t0
			smps14[iter - WARMUP_ITERS] = dt
			tot14 = tot14 + dt
		end
	end
	record_entry(out, IDX_GEO_PROC, smps14, tot14, tot_verts14, tot_idx14, chk14)

	// ---- Bench 15: StaticBatch Merge (64 x 300-vert icosphere -> 19,200 verts, 61,440 indices) ----
	renderer.geo_cursor = 0
	if ast.icosphere_geometry(&renderer, 0.5, 2, &src_ico) ~= bt.OK then return 422 end
	local xforms: [64]three.Mat4
	for i in 0 ..< 64 do
		local fi = i as f32
		local p: three.Vec3 = { x = ((i & 7) as f32) * 1.5 - 5.25, y = ((i >> 3) as f32) * 1.5 - 5.25, z = -3.0 }
		local r: three.Vec3 = { x = fi * 0.11, y = fi * 0.17, z = fi * 0.07 }
		local s: three.Vec3 = { x = 1.2, y = 0.85, z = 1.05 } // non-uniform scale exercises cofactor normal matrix
		three.mat4_trs(&xforms[i as usize], &p, &r, &s)
	end

	local sb: three.StaticBatch
	local merged_geo: three.Geometry
	local smps15 = &samples_base[IDX_GEO_BATCH * NUM_SAMPLES]
	local tot15: u64 = 0
	local chk15: u64 = 0x402
	local sb_vs = sb_vb.cpu_va as *const three.Vertex
	for iter in 0 ..< (WARMUP_ITERS + NUM_SAMPLES) do
		local t0 = ostime.clock_monotonic_ns()
		if three.static_batch_init(&sb, &sb_vb, &sb_ib, 20480, 65536) ~= bt.OK then return 423 end
		for i in 0 ..< 64 do
			local tint_pick: u64 = 0xFF80C0E0 | (((i as u64) + 1) << 32)
			if three.static_batch_add(&sb, &src_ico, &xforms[i as usize], tint_pick) ~= bt.OK then return 424 end
		end
		if three.static_batch_finish(&sb, &merged_geo) ~= bt.OK then return 425 end
		local t1 = ostime.clock_monotonic_ns()

		if merged_geo.vert_count ~= 19200 or merged_geo.idx_count ~= 61440 or merged_geo.bound_radius <= 0.0 then
			return 426
		end
		chk15 = hash_mix(chk15, (f32_bits(sb_vs[0].px) as u64) ^ ((f32_bits(sb_vs[19199].nx) as u64) << 32) ^ (f32_bits(merged_geo.bound_radius) as u64))
		if iter >= WARMUP_ITERS then
			local dt = t1 - t0
			smps15[iter - WARMUP_ITERS] = dt
			tot15 = tot15 + dt
		end
	end
	record_entry(out, IDX_GEO_BATCH, smps15, tot15, 19200, 61440, chk15)

	// ---- Bench 16: DynamicMeshStream 3-Slot Ring Allocation (3 frames x 512 allocs = 1,536/sample) ----
	local dstream: three.DynamicMeshStream
	if three.dyn_stream_init(&dstream, &ds_vb, &ds_ib, 3) ~= bt.OK then return 427 end
	local smps16 = &samples_base[IDX_GEO_STREAM * NUM_SAMPLES]
	local tot16: u64 = 0
	local chk16: u64 = 0x403
	local dgeo: three.Geometry
	for iter in 0 ..< (WARMUP_ITERS + NUM_SAMPLES) do
		local t0 = ostime.clock_monotonic_ns()
		for slot in 0 ..< 3 do
			three.dyn_stream_begin_frame(&dstream, slot as u32)
			for _ in 0 ..< 512 do
				if three.dyn_stream_alloc(&dstream, 12, 18, &dgeo) ~= bt.OK then return 428 end
			end
		end
		local t1 = ostime.clock_monotonic_ns()
		if (dgeo.vb_va & 63) ~= 0 or (dgeo.ib_va & 63) ~= 0 then return 429 end
		chk16 = hash_mix(chk16, dgeo.vb_va ^ dgeo.ib_va)
		if iter >= WARMUP_ITERS then
			local dt = t1 - t0
			smps16[iter - WARMUP_ITERS] = dt
			tot16 = tot16 + dt
		end
	end
	record_entry(out, IDX_GEO_STREAM, smps16, tot16, 1536, 3, chk16)

	// Clean teardown
	bf.free_slab(dev, &ds_slab)
	bf.free_slab(dev, &sb_slab)
	renderer:destroy()
	bf.free_swapchain(&sc)
	bf.free_texture(dev, &rt_dep)
	bf.free_pipeline(dev, (pipe.id as u64) | ((pipe.gen as u64) << 32))
	return 0
end

function bench_retained(scratch: u64, samples: *u64, out: *ErgoBenchReport): i32
	local c: canvas.Canvas
	if canvas.init(&c, scratch as *canvas.Node, 1025, 256, 256) ~= bt.OK then return 601 end
	for i in 0 ..< 1024 do
		if canvas.add_rect(&c, 0, 0.0, 0.0, 64.0, 64.0, 0xFFFFFFFF) == canvas.NODE_NONE then return 602 end
	end
	local hits = (scratch + 0x40000) as *u32
	local times = &samples[IDX_HIT_STACK * NUM_SAMPLES]
	local total: u64 = 0
	local digest: u64 = 0x601
	for iter in 0 ..< (WARMUP_ITERS + NUM_SAMPLES) do
		local start = ostime.clock_monotonic_ns()
		local found = canvas.hit_test_all(&c, 32.0, 32.0, hits, 1024)
		local elapsed = ostime.clock_monotonic_ns() - start
		if found ~= 1024 then return 603 end
		for i in 0 ..< 1024 do
			if hits[i] ~= (1024 as u32) - (i as u32) then return 604 end
			digest = hash_mix(digest, hits[i] as u64)
		end
		if iter >= WARMUP_ITERS then
			times[iter - WARMUP_ITERS] = elapsed
			total += elapsed
		end
	end
	record_entry(out, IDX_HIT_STACK, times, total, 1024, 1024, digest)

	// Reverse creation order plus a shared transient with readers on both sides of its writer.
	local g: graph.Graph
	local plan: graph.Plan
	if g:init(scratch as *graph.Resource, 1025, (scratch + 0x20000) as *graph.Pass, 1024, (scratch + 0x30000) as *graph.Use, 2048) ~= bt.OK then return 605 end
	if plan:init((scratch + 0x40000) as *u32, 1024, (scratch + 0x50000) as *graph.TransientSlot, 2, nil, 0) ~= bt.OK then return 606 end
	local pd: graph.PassDesc = { queue = bt.QUEUE_COMPUTE, flags = graph.PASS_FLAG_SIDE_EFFECT, ..0 }
	for i in 0 ..< 1025 do
		if g:add_buffer(256, bt.MEM_GPU, 0, i as u32, nil) ~= bt.OK then return 607 end
	end
	for i in 0 ..< 1024 do
		if g:add_pass(&pd, nil) ~= bt.OK then return 608 end
		if g:add_use(i as u32, (1023 as u32) - (i as u32), 0, graph.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 609 end
		local access: u32 = graph.ACCESS_READ_SAMPLED
		if i == 512 then access = graph.ACCESS_WRITE_STORAGE end
		if g:add_use(i as u32, 1024, 0, access, 0) ~= bt.OK then return 610 end
	end
	local bytes = graph.scratch_bytes(g.pass_count, g.resource_count, g.use_count)
	times = &samples[IDX_GRAPH * NUM_SAMPLES]
	total = 0
	digest = 0x602
	for iter in 0 ..< (WARMUP_ITERS + NUM_SAMPLES) do
		local start = ostime.clock_monotonic_ns()
		if g:compile(&plan, (scratch + 0x60000) as *u8, bytes) ~= bt.OK then return 611 end
		local elapsed = ostime.clock_monotonic_ns() - start
		if plan.order_count ~= 1024 or plan.order[0] ~= 512 or plan.slot_count ~= 2 then return 612 end
		for i in 0 ..< 1024 do digest = hash_mix(digest, plan.order[i] as u64) end
		if iter >= WARMUP_ITERS then
			times[iter - WARMUP_ITERS] = elapsed
			total += elapsed
		end
	end
	record_entry(out, IDX_GRAPH, times, total, 1024, bytes, digest)

	local scene: three.Scene
	if scene:init(scratch as *three.SceneNode, 1, (scratch + 0x1000) as *three.Light, 64) ~= bt.OK then return 613 end
	for i in 0 ..< 64 do
		local x = ((i % 8) as f32) - 3.5
		local y = ((i / 8) as f32) - 3.5
		if scene:add_point_light(x, y, -10.0, 0xffffff, 1.0) ~= bt.OK then return 614 end
		if scene:set_light_range(i as u32, 2.0) ~= bt.OK then return 615 end
	end
	local cfg: clusters.Config
	if clusters.config_init(&cfg, 16, 9, 8, 64) ~= bt.OK then return 616 end
	if clusters.config_perspective(&cfg, 60.0, 1.777778, 0.1, 32.0) ~= bt.OK then return 617 end
	local ranges = (scratch + 0x8000) as *clusters.Range
	local indices = (scratch + 0x10000) as *u32
	times = &samples[IDX_CLUSTERS * NUM_SAMPLES]
	total = 0
	digest = 0x603
	local assignments: u32 = 0
	for iter in 0 ..< (WARMUP_ITERS + NUM_SAMPLES) do
		local start = ostime.clock_monotonic_ns()
		local rc, count = clusters.build(&scene, &cfg, ranges, indices, 73728)
		local elapsed = ostime.clock_monotonic_ns() - start
		if rc ~= bt.OK or count == 0 then return 618 end
		assignments = count
		for i in 0 ..< count do digest = hash_mix(digest, indices[i] as u64) end
		if iter >= WARMUP_ITERS then
			times[iter - WARMUP_ITERS] = elapsed
			total += elapsed
		end
	end
	record_entry(out, IDX_CLUSTERS, times, total, 1152, assignments as u64, digest)
	return 0
end

// ============================================================================
// Entry Point
// ============================================================================
export function run_ergo_bench(arena: *u8, out: *ErgoBenchReport): i32
	out.* = { ..0 }
	out.error_checks_total = EXPECTED_ERROR_CHECKS

	// Arena layout (32 MiB BSS):
	//   [0x0000000 .. 0x0000100)  256 B   SIM DriverOps
	//   [0x0000100 .. 0x1000000)  ~16 MiB SIM DeviceDesc.mem (virtual VRAM)
	//   [0x1000000 .. 0x1010000)   64 KiB Per-sample timing arrays (NUM_BENCHES * NUM_SAMPLES * 8B)
	//   [0x1010000 .. 0x2000000)  ~16 MiB Caller scratch for UI2D / Particles / Anim
	local base = arena as u64
	local ops_p = base as *bt.DriverOps
	ops_p.* = { ..0 }
	sim.get_ops(ops_p)

	local dev: bt.Device
	local dd: bt.DeviceDesc = {
		kind          = bt.BACKEND_SIM,
		mem           = base + 256,
		mem_bytes     = 16777216 - 256,
		max_buffers   = 64,
		max_textures  = 64,
		max_pipelines = 32,
		max_slabs     = 64,
		driver_ops    = base,
		..0
	}
	if bf.open(&dev, &dd) ~= bt.OK then
		out.err_code = 1
		return 1
	end

	local samples_base = (base + 0x1000000) as *u64
	local scratch      = base + 0x1010000

	local rc = bench_ui2d_suite(&dev, scratch, samples_base, out)
	if rc ~= 0 then out.err_code = rc; bf.close(&dev); return rc end

	rc = bench_particles_suite(scratch, samples_base, out)
	if rc ~= 0 then out.err_code = rc; bf.close(&dev); return rc end

	rc = bench_anim_suite(scratch, samples_base, out)
	if rc ~= 0 then out.err_code = rc; bf.close(&dev); return rc end

	rc = bench_geometry_suite(&dev, samples_base, out)
	if rc ~= 0 then out.err_code = rc; bf.close(&dev); return rc end

	rc = bench_retained(scratch, samples_base, out)
	if rc ~= 0 then out.err_code = rc; bf.close(&dev); return rc end

	// Final error/leak/invariant check (#17)
	out.res_alive_at_end = dev.res_alive as u64
	local inv_rc = sim.check_invariants(&dev)
	if dev.res_alive ~= 0 or inv_rc ~= bt.OK then
		out.sim_invariants_ok = 0
		out.err_code = 500
		bf.close(&dev)
		return 500
	end
	out.sim_invariants_ok = 1
	out.error_checks_passed = out.error_checks_passed + 1

	if bf.close(&dev) ~= bt.OK then
		out.err_code = 501
		return 501
	end
	return 0
end

end
EOF

"$HYDRO_BIN" compile -t portable --reproducible -I "$ROOT" "$TMP/bench_ergo_core.hydro" -o "$TMP/bench_ergo_core.asm"

cat > "$TMP/bench_ergo_host.asm" <<EOF
import "std/host_exe.asm" as host
import "std/mem.asm" as smem
import "std/os/io.asm" as osio
import "std/os/time.asm" as ostime
import "std/fmt.asm" as fmt
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as core
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/ergo.asm" as ergo
import "std/bifrost/ergo_canvas.asm" as canvas
import "std/bifrost/ergo_graph.asm" as graph
import "std/bifrost/clusters.asm" as clusters
import "$TMP/bench_ergo_core.asm" as bc

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=bss_end)
emit host.start_main(entry_fn=main)

write_u64:
	do
		let val @ abi.arg0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		frame save abi.lr, locals(buf: u8[32]), align 16
			a2 := val
			addr_stack @a0, frame.buf
			a1 = 32
			invoke fmt.u64_dec
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all
		end
		ret
	end

print_kv:
	do
		let lbl @ abi.arg0, lsz @ abi.arg1, val @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let v_s @ abi.s0
		frame save abi.lr, abi.s0, align 16
			v_s := val
			a2 := lsz
			a1 := lbl
			a0 = osio.STDOUT_FD
			invoke osio.write_all
			a0 := v_s
			invoke write_u64
			a0 = osio.STDOUT_FD
			addr.near @a1, s_nl
			a2 = 1
			invoke osio.write_all
		end
		ret
	end

print_bench_kv:
	do
		let bidx @ abi.arg0, suf @ abi.arg1, ssz @ abi.arg2, val @ abi.arg3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let i_s @ abi.s0, p_s @ abi.s1, l_s @ abi.s2, v_s @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			i_s := bidx
			p_s := suf
			l_s := ssz
			v_s := val
			a0 = osio.STDOUT_FD
			addr.near @a1, s_bpre
			a2 = 6
			invoke osio.write_all
			a0 := i_s
			invoke write_u64
			a0 = osio.STDOUT_FD
			a1 := p_s
			a2 := l_s
			invoke osio.write_all
			a0 := v_s
			invoke write_u64
			a0 = osio.STDOUT_FD
			addr.near @a1, s_nl
			a2 = 1
			invoke osio.write_all
		end
		ret
	end

print_bench_samples:
	do
		let bidx @ abi.arg0, sptr @ abi.arg1, scnt @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let p_s @ abi.s0, c_s @ abi.s1, k_s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			p_s := sptr
			c_s := scnt
			k_s := bidx
			a0 = osio.STDOUT_FD
			addr.near @a1, s_bpre
			a2 = 6
			invoke osio.write_all
			a0 := k_s
			invoke write_u64
			a0 = osio.STDOUT_FD
			addr.near @a1, s_bsmp
			a2 = 9
			invoke osio.write_all
			k_s = 0
			while k_s <u c_s do
				if k_s ~= 0 then
					a0 = osio.STDOUT_FD
					addr.near @a1, s_comma
					a2 = 1
					invoke osio.write_all
				end
				a0 = mem64[p_s + k_s * 8]
				invoke write_u64
				k_s += 1
			end
			a0 = osio.STDOUT_FD
			addr.near @a1, s_nl
			a2 = 1
			invoke osio.write_all
		end
		ret
	end

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let idx @ abi.s0, ep @ abi.s1, rc_s @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(rep: bc.ErgoBenchReport), align 16
			addr.near @a0, g_bench_arena
			addr_stack @a1, frame.rep
			invoke bc.run_ergo_bench
			rc_s := r0
			if rc_s ~= 0 then
				addr.near @a0, k_err
				a1 = 9
				a2 := rc_s
				invoke print_kv
				r0 := rc_s
				goto .done
			end

			idx = 0
			addr_stack @ep, frame.rep
			while idx <u bc.NUM_BENCHES do
				a0 := idx
				addr.near @a1, s_btot
				a2 = 10
				a3 = mem64[ep + bc.BenchEntry.total_ns]
				invoke print_bench_kv

				a0 := idx
				addr.near @a1, s_bitr
				a2 = 7
				a3 = mem64[ep + bc.BenchEntry.iters]
				invoke print_bench_kv

				a0 := idx
				addr.near @a1, s_bops
				a2 = 5
				a3 = mem64[ep + bc.BenchEntry.ops_per_iter]
				invoke print_bench_kv

				a0 := idx
				addr.near @a1, s_baux
				a2 = 5
				a3 = mem64[ep + bc.BenchEntry.aux_u64]
				invoke print_bench_kv

				a0 := idx
				addr.near @a1, s_bchk
				a2 = 10
				a3 = mem64[ep + bc.BenchEntry.checksum]
				invoke print_bench_kv

				a0 := idx
				a1 = mem64[ep + bc.BenchEntry.samples_ptr]
				a2 = mem64[ep + bc.BenchEntry.samples_cnt]
				invoke print_bench_samples

				ep += bc.BenchEntry.SIZE
				idx += 1
			end

			addr.near @a0, k_ecp
			a1 = 20
			a2 = mem64[stack + frame.rep + bc.ErgoBenchReport.error_checks_passed]
			invoke print_kv

			addr.near @a0, k_ect
			a1 = 19
			a2 = mem64[stack + frame.rep + bc.ErgoBenchReport.error_checks_total]
			invoke print_kv

			addr.near @a0, k_inv
			a1 = 18
			a2 = mem64[stack + frame.rep + bc.ErgoBenchReport.sim_invariants_ok]
			invoke print_kv

			addr.near @a0, k_ral
			a1 = 17
			a2 = mem64[stack + frame.rep + bc.ErgoBenchReport.res_alive_at_end]
			invoke print_kv

			r0 = 0
			.done:
		end
		ret
	end

emit smem.text
emit osio.text
emit ostime.text
emit fmt.text
emit bf.core
emit bf.swapchain
emit ergo.core
emit ergo.ui2d
emit ergo.anim
emit ergo.geo
emit canvas.text
emit graph.text
emit clusters.text
emit bc.text

s_bpre:  byte "bench_"
s_btot:  byte "_total_ns="
s_bitr:  byte "_iters="
s_bops:  byte "_ops="
s_baux:  byte "_aux="
s_bchk:  byte "_checksum="
s_bsmp:  byte "_samples="
k_ecp:   byte "error_checks_passed="
k_ect:   byte "error_checks_total="
k_inv:   byte "sim_invariants_ok="
k_ral:   byte "res_alive_at_end="
k_err:   byte "err_code="
s_comma: byte ","
s_nl:    byte 10

align host.PAGE_SIZE
text_end:
emit host.footer
align 4096
g_bench_arena:
bss_end = g_bench_arena + 33554432
EOF

"$SAPPHIRE_BIN" build --target "$TARGET" "$TMP/bench_ergo_host.asm" -o "$TMP/bench_ergo"
chmod +x "$TMP/bench_ergo"

set +e
"$TMP/bench_ergo" > "$TMP/raw.txt"
RUN_RC=$?
set -e
if [ "$RUN_RC" -ne 0 ]; then
	echo "FAIL: bench_ergo exited with code $RUN_RC" >&2
	cat "$TMP/raw.txt" >&2
	exit "$RUN_RC"
fi

JSON_OUT="$JSON_OUT" JSON_ONLY="$JSON_ONLY" TARGET="$TARGET" \
GIT_SHA="$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)" \
python3 - "$TMP/raw.txt" <<'PY'
import json
import os
import statistics
import sys

SPECS = [
    (0,  "ui2d",      "ui_mixed_frame_flush",   "quad",     "batches"),
    (1,  "ui2d",      "ui_atlas_batch",         "sprite",   "batches"),
    (2,  "ui2d",      "ui_tilemap_culled",      "quad",     "grid_cells"),
    (3,  "ui2d",      "ui_polyline_bezier",     "quad",     "batches"),
    (4,  "particles", "particles_emit_burst",   "particle", "live_count"),
    (5,  "particles", "particles_step_compact", "particle", "retired_total"),
    (6,  "particles", "particles_billboards",   "particle", "vertices"),
    (7,  "particles", "particles_pack_bounds",  "particle", "tex_rows"),
    (8,  "particles", "particles_build_points", "particle", "vertices"),
    (9,  "anim",      "anim_mixer_skeleton",    "channel",  "joints"),
    (10, "anim",      "anim_skin_matrices",     "joint",    "joints_per_skin"),
    (11, "anim",      "anim_skin_deform_cpu",   "vertex",   "weights_per_vert"),
    (12, "anim",      "anim_skin_deform_box",   "vertex",   "weights_per_vert"),
    (13, "anim",      "anim_quat_slerp_trs",    "transform","unused"),
    (14, "geometry",  "geo_procedural_suite",   "vertex",   "indices"),
    (15, "geometry",  "geo_static_batch_merge", "vertex",   "indices"),
    (16, "geometry",  "geo_dyn_stream_ring",    "alloc",    "ring_slots"),
    (17, "anim",      "anim_skin_varied",       "vertex",   "weights_per_vert"),
    (18, "ui2d",      "canvas_hit_stack",       "node",     "hits"),
    (20, "particles", "particles_sorted", "particle", "vertices"),
    (19, "graph",     "graph_compile",          "pass",     "scratch_bytes"),
    (21, "lighting",  "cluster_assign",         "cell",     "assignments"),
]

kv = {}
samples = {}
with open(sys.argv[1], "r", encoding="utf-8") as fh:
    for line in fh:
        line = line.strip()
        if "=" not in line:
            continue
        k, v = line.split("=", 1)
        if k.endswith("_samples"):
            samples[k] = [int(x) for x in v.split(",") if x]
        else:
            kv[k] = int(v)

def calc_stats_us(arr_ns):
    if not arr_ns:
        return {"min_us": 0.0, "p50_us": 0.0, "p95_us": 0.0, "mad_us": 0.0}
    s = sorted(x / 1000.0 for x in arr_ns)
    p50 = statistics.median(s)
    p95 = s[min(int(len(s) * 0.95), len(s) - 1)]
    mad = statistics.median(abs(x - p50) for x in s)
    return {
        "min_us": round(s[0], 2),
        "p50_us": round(p50, 2),
        "p95_us": round(p95, 2),
        "mad_us": round(mad, 2),
    }

errors = []
ecp = kv.get("error_checks_passed", -1)
ect = kv.get("error_checks_total", -1)
inv = kv.get("sim_invariants_ok", 0)
ral = kv.get("res_alive_at_end", -1)

if ecp != ect or ect <= 0:
    errors.append(f"error checks mismatch: passed={ecp} total={ect}")
if inv != 1:
    errors.append(f"sim_invariants_ok={inv} (expected 1)")
if ral != 0:
    errors.append(f"res_alive_at_end={ral} (expected 0)")

benchmarks = {}
for idx, domain, name, unit, aux_name in SPECS:
    pre = f"bench_{idx}"
    for req in ("total_ns", "iters", "ops", "aux", "checksum"):
        if f"{pre}_{req}" not in kv:
            errors.append(f"missing key {pre}_{req}")
    if errors:
        continue
    tot_ns = kv[f"{pre}_total_ns"]
    iters = kv[f"{pre}_iters"]
    ops = kv[f"{pre}_ops"]
    aux = kv[f"{pre}_aux"]
    chk = kv[f"{pre}_checksum"]
    smp = samples.get(f"{pre}_samples", [])
    if iters <= 0 or ops <= 0 or len(smp) != iters or min(smp) <= 0 or sum(smp) != tot_ns or chk == 0:
        errors.append(
            f"invalid benchmark record {name}: iters={iters} ops={ops} "
            f"samples={len(smp)} total_ns={tot_ns} checksum={chk}"
        )
        continue
    st = calc_stats_us(smp)
    mean_ns = tot_ns / iters
    mean_us = mean_ns / 1000.0
    ns_per_op = mean_ns / ops
    m_ops_s = (1000.0 / ns_per_op) if ns_per_op > 0 else 0.0
    entry = {
        "domain": domain,
        "unit": unit,
        "iters": iters,
        "ops_per_iter": ops,
        "total_ns": tot_ns,
        "mean_us": round(mean_us, 2),
        "min_us": st["min_us"],
        "p50_us": st["p50_us"],
        "p95_us": st["p95_us"],
        "mad_us": st["mad_us"],
        "ns_per_op": round(ns_per_op, 2),
        "m_ops_per_s": round(m_ops_s, 3),
        "checksum": f"0x{chk:016x}",
    }
    if aux_name != "unused":
        entry[aux_name] = aux
    benchmarks[name] = entry

if errors:
    for e in errors:
        print(f"FAIL: {e}", file=sys.stderr)
    sys.exit(1)

report = {
    "meta": {
        "suite": "bifrost_ergo_hydro",
        "git_sha": os.environ.get("GIT_SHA", "unknown"),
        "target": os.environ.get("TARGET", "unknown"),
        "error_checks_passed": ecp,
        "error_checks_total": ect,
        "sim_invariants_ok": inv == 1,
        "res_alive_at_end": ral,
        "all_ok": True,
    },
    "benchmarks": benchmarks,
}

out_path = os.environ.get("JSON_OUT", "")
if out_path:
    parent = os.path.dirname(os.path.abspath(out_path))
    if parent:
        os.makedirs(parent, exist_ok=True)
    with open(out_path, "w", encoding="utf-8") as fh:
        json.dump(report, fh, indent=2)

if os.environ.get("JSON_ONLY", "0") == "1":
    print(json.dumps(report, indent=2))
    sys.exit(0)

print("\n==================== BIFROST ERGO HYDRO BENCHMARK REPORT =======================")
print(f"Target: {report['meta']['target']} | commit {report['meta']['git_sha']} | error_checks={ecp}/{ect} | sim_invariants=OK | leaks={ral}")
print("--------------------------------------------------------------------------------")
print(f"{'Domain':<10} {'Benchmark':<24} {'Ops/it':>7} {'p50 us':>9} {'p95 us':>9} {'MAD':>6} {'ns/op':>8} {'Mops/s':>8}")
print("--------------------------------------------------------------------------------")
for _, domain, name, _, _ in SPECS:
    b = benchmarks[name]
    print(
        f"{domain:<10} {name:<24} {b['ops_per_iter']:>7} "
        f"{b['p50_us']:>9.2f} {b['p95_us']:>9.2f} {b['mad_us']:>6.2f} "
        f"{b['ns_per_op']:>8.2f} {b['m_ops_per_s']:>8.3f}"
    )
print("--------------------------------------------------------------------------------")
print("BENCH_JSON=" + json.dumps(report, separators=(",", ":")))
if out_path:
    print(f"JSON report written to: {out_path}")
print("================================================================================")
PY
