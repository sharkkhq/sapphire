#!/usr/bin/env bash
# tests/test_bifrost_mip_live.sh — Live Hardware Verification for Bifrost Multi-Mip,
# Trilinear & Anisotropic Filtering (GFX10.3 SW_4KB_S + BC1 + NPOT).
#
# Proves on real AMD RDNA 2 silicon (Radeon 610M if present -> RX 6700 XT, with
# VALIDATE_PM4 | REQUIRE_GFX and journalctl -k fault-free check):
#   1. 64x64 RGBA8 7-mip chain: exact hardware selection of ALL 7 levels (0..6, incl. 4KiB mip tail)
#   2. Trilinear filtering (LINEAR_MIPMAP_LINEAR): smooth 50/50 blend at LOD 0.5
#   3. Anisotropic filtering (16x vs 1x): 8:1 oblique UV selects mip 3 at 1x, mip 0 at 16x
#   4. 64x64 BC1 7-mip chain: SW_4KB_S bpe=8 swizzle + 4KiB mip tail (mips 0, 2, 5, 6)
#   5. 96x48 NPOT RGBA8 7-mip chain: ShiftCeil NPOT sizing + mip tail (mips 0, 2, 4, 6)
#   6. Guardrails: D32F multi-mip rejected; multi-mip CB render target rejected; RES_ALIVE == 0.
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_bifrost_mip_live.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/mip_rt.hydro" <<'EOF'
import "std/mem.asm" as smem
import "std/image/tex.asm" as tex
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/scene.asm" as sc
import "std/bifrost/ergo_assets.asm" as ast
import "std/bifrost/ergo_pack_tex.asm" as epack

import "std/bifrost/transfers.asm" as tiles

export shader compute paint, local=(8, 8, 1)
	texture target_map: texture2d @ 1
	local row = global_id.x
	local column = global_id.y
	if row < 39 then
		if column < 67 then
			image_store(target_map, column, row, f32x4(column as f32, row as f32, -1.0, 0.5))
		end
	end
end

export struct MipShaders
	vs: bt.Program
	fs: bt.Program
	words: bt.Program
	vectors: bt.Program
	image_words: bt.Program
	image_vectors: bt.Program
	paint_ir: bt.Program
end

export struct MipRunArgs
	kind:   u32
	power:  u32
	flags:  u32
	_pad0:  u32
	sh:     *const MipShaders
	arena:  u64
end

export struct MipReport
	buffer_ns: u64
	image_ns: u64
	vector_buffer_ns: u64
	vector_image_ns: u64
	rgba_mip:   [7]u32   // sampled center BGRA pixels for RGBA8 mips 0..6
	trilinear:  u32      // sampled center BGRA pixel for LOD=0.5 trilinear
	aniso_1x:   u32      // 8:1 oblique with 1x trilinear (expects mip 3 = Yellow)
	aniso_16x:  u32      // 8:1 oblique with 16x aniso (expects mip 0 = Red)
	bc1_mip:    [4]u32   // BC1 mips 0, 2, 5, 6
	npot_mip:   [4]u32   // NPOT 96x48 mips 0, 2, 4, 6
	ergo_auto:  u32      // ast.tex_create_mipmapped 32x32 checker -> mip 5 purple
	pack_mip:   [3]u32   // epack.TEX_MIP_ALL 3-mip TEX1 -> mips 0(R), 1(G), 2(B)
	d32_guard:  i32      // expected ERR_UNSUPPORTED
	rt_guard:   i32      // expected ERR_UNSUPPORTED
	res_alive:  u32
	err_code:   i32
end

struct QuadVert
	x: f32
	y: f32
	u: f32
	v: f32
end

struct MipState
	dev:   bt.Device
	cmd:   bt.Cmd
	fence: bt.Fence
	gd:    bt.GfxDesc
	pass:  bt.Pass
end

region text

function fill_solid_rgba(dst: *u8, w: u32, h: u32, rgba: u32)
	local r = (rgba & 0xFF) as u8
	local g = ((rgba >> 8) & 0xFF) as u8
	local b = ((rgba >> 16) & 0xFF) as u8
	local a = ((rgba >> 24) & 0xFF) as u8
	local n = (w as usize) * (h as usize)
	for i in 0 ..< n do
		local off = i * 4
		dst[off + 0] = r
		dst[off + 1] = g
		dst[off + 2] = b
		dst[off + 3] = a
	end
end

function fill_solid_bc1(dst: *u8, w: u32, h: u32, rgb565: u16)
	local bw = (w + 3) >> 2
	local bh = (h + 3) >> 2
	local n = (bw as usize) * (bh as usize)
	local lo = (rgb565 & 0xFF) as u8
	local hi = ((rgb565 >> 8) & 0xFF) as u8
	for i in 0 ..< n do
		local off = i * 8
		dst[off + 0] = lo
		dst[off + 1] = hi
		dst[off + 2] = lo
		dst[off + 3] = hi
		dst[off + 4] = 0
		dst[off + 5] = 0
		dst[off + 6] = 0
		dst[off + 7] = 0
	end
end

// Emit 6 vertices (2 triangles) for 32x32 pixel cell at (px, py) in 256x256 RT
// with UVs [0..u_max] x [0..v_max].
function write_cell32(dst: *QuadVert, base_idx: usize, px: f32, py: f32, u_max: f32, v_max: f32)
	local x0 = (px / 128.0) - 1.0
	local x1 = ((px + 32.0) / 128.0) - 1.0
	local y0 = 1.0 - (py / 128.0)
	local y1 = 1.0 - ((py + 32.0) / 128.0)
	dst[base_idx + 0] = { x = x0, y = y0, u = 0.0,   v = 0.0   }
	dst[base_idx + 1] = { x = x1, y = y0, u = u_max, v = 0.0   }
	dst[base_idx + 2] = { x = x1, y = y1, u = u_max, v = v_max }
	dst[base_idx + 3] = { x = x0, y = y0, u = 0.0,   v = 0.0   }
	dst[base_idx + 4] = { x = x1, y = y1, u = u_max, v = v_max }
	dst[base_idx + 5] = { x = x0, y = y1, u = 0.0,   v = v_max }
end

function sample_rt_px(base: u64, pitch: u32, x: u32, y: u32): u32
	local row = (base + (y as u64) * (pitch as u64)) as *const u32
	return row[x as usize]
end

// BGRA8 pixel channel check helper (B=bits0..7, G=8..15, R=16..23)
// Packed limits: r_lim = (r_hi << 8) | r_lo, etc.
function check_rgb(px: u32, r_lim: u32, g_lim: u32, b_lim: u32): bool
	local b = px & 0xFF
	local g = (px >> 8) & 0xFF
	local r = (px >> 16) & 0xFF
	return (r >= (r_lim & 0xFF) and r <= (r_lim >> 8)
		and g >= (g_lim & 0xFF) and g <= (g_lim >> 8)
		and b >= (b_lim & 0xFF) and b <= (b_lim >> 8))
end

function mip_color(level: u32): u32
	local cols: [7]u32
	cols[0] = 0xFF0000FF // mip 0: Red
	cols[1] = 0xFF00FF00 // mip 1: Green
	cols[2] = 0xFFFF0000 // mip 2: Blue
	cols[3] = 0xFF00FFFF // mip 3: Yellow
	cols[4] = 0xFFFFFF00 // mip 4: Cyan
	cols[5] = 0xFFFF00FF // mip 5: Magenta
	cols[6] = 0xFFFFFFFF // mip 6: White
	return cols[(level % 7) as usize]
end

function upload_rgba_chain(dev: *bt.Device, tex: *const bt.Texture, scratch: *u8): i32
	local mips = tex.mip_levels
	for m in 0 ..< mips do
		local lay: bt.MipLayout = { ..0 }
		local rc = bf.tex_mip_layout(dev, tex, m, &lay)
		if rc ~= bt.OK then return rc end
		fill_solid_rgba(scratch, lay.width, lay.height, mip_color(m))
		local up: bt.TexMipUpload = {
			src_ptr      = scratch as u64,
			src_pitch    = lay.width * 4,
			mip_level    = m,
			dst_override = 0
		}
		rc = bf.upload_tex_mip(dev, tex, &up)
		if rc ~= bt.OK then return rc end
	end
	return bt.OK
end

function upload_bc1_chain(dev: *bt.Device, tex: *const bt.Texture, scratch: *u8): i32
	local cols: [7]u16
	cols[0] = 0xF800 // mip 0: Red
	cols[1] = 0x07E0 // mip 1: Green
	cols[2] = 0x001F // mip 2: Blue
	cols[3] = 0xFFE0 // mip 3: Yellow
	cols[4] = 0x07FF // mip 4: Cyan
	cols[5] = 0xF81F // mip 5: Magenta
	cols[6] = 0xFFFF // mip 6: White
	local mips = tex.mip_levels
	for m in 0 ..< mips do
		local lay: bt.MipLayout = { ..0 }
		local rc = bf.tex_mip_layout(dev, tex, m, &lay)
		if rc ~= bt.OK then return rc end
		fill_solid_bc1(scratch, lay.width, lay.height, cols[(m % 7) as usize])
		local bw = (lay.width + 3) >> 2
		local up: bt.TexMipUpload = {
			src_ptr      = scratch as u64,
			src_pitch    = bw * 8,
			mip_level    = m,
			dst_override = 0
		}
		rc = bf.upload_tex_mip(dev, tex, &up)
		if rc ~= bt.OK then return rc end
	end
	return bt.OK
end

// Compare every byte, including padding and untouched mip-tail gaps.
function check_tiles(dev: *bt.Device, ib: *const bt.Buffer, sh: *const MipShaders, reference: *u8, format: u32, pixel: u32, sampled: *const bt.Texture, native: bool, elapsed: *u64): i32
	local desc: bt.TextureDesc = { width = 67, height = 39, format = format, mem = bt.MEM_GPU | bt.MEM_UPLOAD, mip_levels = bt.MIP_LEVELS_AUTO, ..0 }
	local count: u32 = 0
	if sampled ~= nil then count = sampled.mip_levels end
	local image: bt.Texture
	if bf.new_texture(dev, &desc, &image) ~= bt.OK then return 61 end
	local base: bt.MipLayout
	if bf.tex_mip_layout(dev, &image, 0, &base) ~= bt.OK then return 62 end
	local bytes = base.byte_off + base.size_bytes
	if bytes > 131072 or image.cpu_va == 0 then return 63 end
	local _a = smem.set(reference, 165, bytes as usize)
	local _b = smem.set(image.cpu_va as *u8, 165, bytes as usize)
	local slab: bt.Slab
	count = count + image.mip_levels
	local descriptor_bytes = (count as u64) * 48
	if bf.alloc_slab(dev, 65536 + 16 + descriptor_bytes, bt.MEM_UPLOAD | bt.MEM_GPU, &slab) ~= bt.OK then return 64 end
	local src: bt.Buffer
	bf.slice_buffer(&slab, 0, 65536, &src)
	local words = src.cpu_va as *u32
	for i in 0 ..< 16384 do words[i] = (i as u32) * 2654435761 + 1 end
	words[0] = 0x7f800001
	words[1] = 0x80000000
	words[2] = 0xffffffff
	local cd: bt.ComputeDesc = { prog = sh.words, ..0 }
	if pixel == 16 then cd.prog = sh.vectors end
	local pipelines: tiles.Pipelines = { ..0 }
	local pipeline = &pipelines.words
	if pixel == 16 then pipeline = &pipelines.vectors end
	local descriptors: bt.Buffer = { ..0 }
	local desc_buf: bt.Buffer = { ..0 }
	if native then
		local dbd: bt.BufferDesc = { size = descriptor_bytes, align = 16, mem = bt.MEM_UPLOAD | bt.MEM_COHERENT, ..0 }
		if bf.new_buffer(dev, &dbd, &desc_buf) ~= bt.OK then return 86 end
		descriptors = desc_buf
		descriptors.size = descriptor_bytes
		pipelines.descriptors = &descriptors
		cd.prog = sh.image_words
		pipeline = &pipelines.image_words
		if pixel == 16 then
			cd.prog = sh.image_vectors
			pipeline = &pipelines.image_vectors
		end
		local isa = cd.prog.isa_id
		if isa == bt.ISA_AMD_RDNA2 then cd.prog.isa_id = bt.ISA_AMD_RDNA3 else cd.prog.isa_id = bt.ISA_AMD_RDNA2 end
		if bf.new_compute(dev, &cd, pipeline) ~= bt.ERR_UNSUPPORTED then return 82 end
		cd.prog.isa_id = bt.ISA_INTEL_XE
		if bf.new_compute(dev, &cd, pipeline) ~= bt.ERR_UNSUPPORTED then return 96 end
		cd.prog.isa_id = isa
	end
	if bf.new_compute(dev, &cd, pipeline) ~= bt.OK then return 65 end
	local cmd: bt.Cmd = { ..0 }
	if bf.begin(dev, &cmd, ib) ~= bt.OK then return 66 end
	local pitch = (desc.width + 5) * pixel
	local short = src
	short.size = (pitch * (desc.height - 1) + pixel * desc.width - 1) as u64
	if tiles.record(&cmd, &pipelines, &short, pitch, &image, 0) ~= bt.ERR_OVERFLOW then return 67 end
	short = src
	short.gpu_va = image.gpu_va + base.byte_off
	if tiles.record(&cmd, &pipelines, &short, pitch, &image, 0) ~= bt.ERR_INVALID then return 68 end
	if tiles.record(&cmd, &pipelines, ib, pitch, &image, 0) ~= bt.ERR_INVALID then return 77 end
	local stale = image
	stale.handle.gen = 0
	if tiles.record(&cmd, &pipelines, &src, pitch, &stale, 0) ~= bt.ERR_INVALID then return 78 end
	if tiles.record(&cmd, &pipelines, &src, pitch, &image, image.mip_levels) ~= bt.ERR_INVALID then return 79 end
	if native then
		local saved = descriptors
		descriptors.size = 47
		if tiles.record(&cmd, &pipelines, &src, pitch, &image, 0) ~= bt.ERR_OVERFLOW then return 87 end
		descriptors = ib.*
		if tiles.record(&cmd, &pipelines, &src, pitch, &image, 0) ~= bt.ERR_INVALID then return 88 end
		descriptors = saved
	end
	if bf.timestamp(&cmd, slab.gpu_va + 65536, 1) ~= bt.OK then return 83 end
	for level in 0 ..< image.mip_levels do
		local offset = (level as u64) * 256
		local slice: bt.Buffer
		bf.slice_buffer(&slab, offset, 65536 - offset, &slice)
		local upload: bt.TexMipUpload = { src_ptr = slice.cpu_va, src_pitch = pitch, mip_level = level, dst_override = reference as u64 }
		if bf.upload_tex_mip(dev, &image, &upload) ~= bt.OK then return 69 end
		if tiles.record(&cmd, &pipelines, &slice, pitch, &image, level) ~= bt.OK then return 70 end
	end
	if bf.timestamp(&cmd, slab.gpu_va + 65544, 1) ~= bt.OK then return 84 end
	// Hardware filtering below samples a separate chain populated only by compute.
	if sampled ~= nil then
		local offset: u64 = 32768
		for level in 0 ..< sampled.mip_levels do
			local w = sampled.width >> level
			local h = sampled.height >> level
			local length = (w * h * 4) as u64
			local slice: bt.Buffer
			if bf.slice_buffer(&slab, offset, length, &slice) ~= bt.OK then return 80 end
			fill_solid_rgba(slice.cpu_va as *u8, w, h, mip_color(level))
			if tiles.record(&cmd, &pipelines, &slice, w * 4, sampled, level) ~= bt.OK then return 81 end
			offset = offset + length
		end
	end
	if native and descriptors.size ~= 0 then return 89 end
	if bf.barrier(&cmd, bt.BARRIER_COMPUTE | bt.BARRIER_TO_HOST | bt.BARRIER_TO_GFX) ~= bt.OK then return 71 end
	if bf.finish(&cmd) ~= bt.OK then return 72 end
	local fence: bt.Fence = { ..0 }
	if bf.submit(dev, bt.QUEUE_GFX, &cmd, &fence) ~= bt.OK then return 73 end
	if bf.wait(dev, &fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 74 end
	if elapsed ~= nil then
		local ticks = (slab.cpu_va + 65536) as *const u64
		local caps: bt.Caps
		if bf.caps(dev, &caps) ~= bt.OK or caps.clock_hz == 0 or ticks[1] <= ticks[0] then return 85 end
		elapsed.* = (ticks[1] - ticks[0]) * 1000000000 / caps.clock_hz
	end
	if smem.cmp(reference, image.cpu_va as *const u8, bytes as usize) ~= 0 then return 75 end
	if bf.free_pipeline(dev, (pipeline.id as u64) | ((pipeline.gen as u64) << 32)) ~= bt.OK then return 76 end
	if native and pixel == 16 then
		// Exercise the general intrinsic via IR fallback, with reversed coordinates and a nonzero slot.
		local entries: [2]bt.ProgramEntry
		entries[0] = { isa_id = bt.ISA_AMD_RDNA3, prog = sh.image_vectors, ..0 }
		if sh.image_vectors.isa_id == bt.ISA_AMD_RDNA3 then entries[0].isa_id = bt.ISA_AMD_RDNA2 end
		entries[0].prog.isa_id = entries[0].isa_id
		entries[1] = { isa_id = bt.ISA_SHADER_IR, prog = sh.paint_ir, ..0 }
		cd.prog = { kind = bt.PROG_BUNDLE, code_ptr = (&entries[0]) as u64, code_bytes = 2, ..0 }
		if bf.new_compute(dev, &cd, pipeline) ~= bt.OK then return 97 end
		descriptors = desc_buf
		descriptors.size = descriptor_bytes
		local bindings: [2]bt.TexBinding
		bindings[0] = { tex = (&image) as u64, first_mip = 1, mip_count = 1, ..0 }
		bindings[paint.target_map_SLOT] = { tex = (&image) as u64, mip_count = 1, ..0 }
		if bf.write_tex_table(dev, &descriptors, &bindings[0], 2) ~= bt.OK then return 99 end
		local play: bt.BindingLayout = {
			magic = bt.SIG_MAGIC, version = bt.SIG_VERSION, dev_kind = bt.BACKEND_AMD,
			mode = bt.LAYOUT_FAST_INLINE, stages = bt.STAGE_COMPUTE, binding_count = 2,
			img_count = 2, table_align = 16, table_bytes = 96, _priv_tex_stride = 48, ..0
		}
		local ptbl: bt.BindingTable = {
			magic = bt.SIG_MAGIC, version = bt.SIG_VERSION, dev_kind = bt.BACKEND_AMD, gen = 1,
			layout_ptr = (&play) as u64, gpu_va = descriptors.gpu_va, cpu_va = descriptors.cpu_va,
			byte_size = 96, owner = descriptors.handle, mode = bt.LAYOUT_FAST_INLINE,
			img_count = 2, active_count = 2, ..0
		}
		local grid: bt.Dispatch = { pipeline = pipeline.*, gx = 5, gy = 9, gz = 1, bindings = (&ptbl) as u64, ..0 }
		if bf.begin(dev, &cmd, ib) ~= bt.OK or bf.dispatch(&cmd, &grid) ~= bt.OK then return 100 end
		if bf.barrier(&cmd, bt.BARRIER_COMPUTE | bt.BARRIER_TO_HOST) ~= bt.OK or bf.finish(&cmd) ~= bt.OK then return 101 end
		if bf.submit(dev, bt.QUEUE_GFX, &cmd, &fence) ~= bt.OK or bf.wait(dev, &fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 102 end
		local colors = src.cpu_va as *f32
		for y in 0 ..< 39 do
			for x in 0 ..< 67 do
				local i = (y * 67 + x) * 4
				colors[i] = x as f32
				colors[i + 1] = y as f32
				colors[i + 2] = -1.0
				colors[i + 3] = 0.5
			end
		end
		local up: bt.TexMipUpload = { src_ptr = src.cpu_va, src_pitch = 67 * 16, dst_override = reference as u64, ..0 }
		if bf.upload_tex_mip(dev, &image, &up) ~= bt.OK then return 103 end
		if smem.cmp(reference, image.cpu_va as *const u8, bytes as usize) ~= 0 then return 104 end
		if bf.free_pipeline(dev, (pipeline.id as u64) | ((pipeline.gen as u64) << 32)) ~= bt.OK then return 105 end
	end
	if native then bf.free_buffer(dev, &desc_buf) end
	bf.free_slab(dev, &slab)
	bf.free_texture(dev, &image)
	return 0
end

function check_image_descriptors(): i32
	local state: bt.ResTable = { ..0 }
	local device: bt.Device = { kind = bt.BACKEND_AMD, state = (&state) as u64, ..0 }
	local image: bt.Texture = { width = 67, height = 39, mip_levels = 7, format = bt.FMT_RGBA32F, gpu_va = 0x100000, ..0 }
	local binding: bt.TexBinding = { tex = (&image) as u64, first_mip = 3, mip_count = 1, ..0 }
	local words: [12]u32
	local table: bt.Buffer = { cpu_va = (&words[0]) as u64, size = 48, ..0 }
	state.isa_id = bt.ISA_AMD_RDNA2
	if bf.write_tex_table(&device, &table, &binding, 1) ~= bt.OK then return 90 end
	if words[1] ~= 0x84d00000 or words[2] ~= 0x80098010 or words[3] ~= 0x90533fac or words[5] ~= 0x400060 then return 91 end
	state.isa_id = bt.ISA_AMD_RDNA3
	if bf.write_tex_table(&device, &table, &binding, 1) ~= bt.OK then return 92 end
	if words[1] ~= 0x83f60000 or words[2] ~= 0x98010 or words[3] ~= 0x90533fac or words[5] ~= 0x400000 then return 93 end
	image.format = bt.FMT_R32U
	if bf.write_tex_table(&device, &table, &binding, 1) ~= bt.OK or words[1] ~= 0x81460000 then return 94 end
	image.width = 16385
	if bf.write_tex_table(&device, &table, &binding, 1) ~= bt.ERR_OVERFLOW then return 95 end
	return 0
end

function run_mip_test(dev: *bt.Device, sh: *const MipShaders, arena: u64, out: *MipReport): i32
	local descriptor_status = check_image_descriptors()
	if descriptor_status ~= 0 then return descriptor_status end
	local st = (arena + 0x010000) as *MipState
	local scratch = (arena + 0x040000) as *u8

	// 1. Verify calc_mip_levels & resolve_mip_levels
	if bf.calc_mip_levels(64, 64) ~= 7 then out.err_code = 10; return 10 end
	if bf.calc_mip_levels(96, 48) ~= 7 then out.err_code = 11; return 11 end
	if bf.resolve_mip_levels(64, 64, 0) ~= 1 then out.err_code = 12; return 12 end
	if bf.resolve_mip_levels(64, 64, 999) ~= 7 then out.err_code = 13; return 13 end

	// Check device capabilities (BC1 hardware support + AMD-specific guardrails)
	local caps: bt.Caps = { ..0 }
	if bf.caps(dev, &caps) ~= bt.OK then out.err_code = 131; return 131 end
	if (caps.flags & bt.CAP_MIP_VIEWS) == 0 then return 132 end
	local has_bcn: bool = (caps.flags & bt.CAP_BCN) ~= 0
	local can_write = caps.kind == bt.BACKEND_AMD
	if ((bf.format_usage(&caps, bt.FMT_RGBA8) & bt.USAGE_MIP_WRITE) ~= 0) ~= can_write then return 133 end
	if ((bf.format_usage(&caps, bt.FMT_RGBA32F) & bt.USAGE_MIP_WRITE) ~= 0) ~= can_write then return 134 end
	if (bf.format_usage(&caps, bt.FMT_BC7) & bt.USAGE_MIP_WRITE) ~= 0 then return 135 end
	if (bf.format_usage(&caps, bt.FMT_RGBA16F) & bt.USAGE_MIP_WRITE) ~= 0 then return 136 end

	// 2. Guardrail (AMD): D32F multi-mip must return ERR_UNSUPPORTED
	if caps.kind == bt.BACKEND_AMD then
		local bad_d32: bt.Texture = { ..0 }
		local td_d32: bt.TextureDesc = { width = 64, height = 64, format = bt.FMT_D32F, mem = bt.MEM_GPU, mip_levels = 4, ..0 }
		out.d32_guard = bf.new_texture(dev, &td_d32, &bad_d32)
		if out.d32_guard ~= bt.ERR_UNSUPPORTED then out.err_code = 14; return 14 end
	end

	// 3. Create 256x256 BGRA8 render target
	local rt: bt.Texture = { ..0 }
	local td_rt: bt.TextureDesc = { width = 256, height = 256, format = bt.FMT_BGRA8, mem = bt.MEM_GPU | bt.MEM_READBACK, mip_levels = 1, ..0 }
	if bf.new_texture(dev, &td_rt, &rt) ~= bt.OK then out.err_code = 15; return 15 end

	// 4. Create multi-mip textures:
	//    tex_rgba: 64x64 RGBA8, full chain (MIP_LEVELS_AUTO -> 7 mips)
	//    tex_bc1:  64x64 BC1,   full chain (7 mips, when CAP_BCN)
	//    tex_npot: 96x48 RGBA8, full chain (7 mips)
	local tex_rgba: bt.Texture = { ..0 }
	local td_rgba: bt.TextureDesc = { width = 64, height = 64, format = bt.FMT_RGBA8, mem = bt.MEM_UPLOAD | bt.MEM_GPU, mip_levels = bt.MIP_LEVELS_AUTO, ..0 }
	if can_write then
		local resources = dev.state as *const bt.ResTable
		if resources.isa_id ~= sh.image_words.isa_id then return 106 end
		td_rgba.mem = bt.MEM_GPU
	end
	if bf.new_texture(dev, &td_rgba, &tex_rgba) ~= bt.OK then out.err_code = 16; return 16 end
	if tex_rgba.mip_levels ~= 7 then out.err_code = 17; return 17 end

	local tex_bc1: bt.Texture = { ..0 }
	if has_bcn then
		local td_bc1: bt.TextureDesc = { width = 64, height = 64, format = bt.FMT_BC1, mem = bt.MEM_UPLOAD | bt.MEM_GPU, mip_levels = bt.MIP_LEVELS_AUTO, ..0 }
		if bf.new_texture(dev, &td_bc1, &tex_bc1) ~= bt.OK then out.err_code = 18; return 18 end
		if tex_bc1.mip_levels ~= 7 then out.err_code = 19; return 19 end
	end

	local tex_npot: bt.Texture = { ..0 }
	local td_npot: bt.TextureDesc = { width = 96, height = 48, format = bt.FMT_RGBA8, mem = bt.MEM_UPLOAD | bt.MEM_GPU, mip_levels = bt.MIP_LEVELS_AUTO, ..0 }
	if bf.new_texture(dev, &td_npot, &tex_npot) ~= bt.OK then out.err_code = 20; return 20 end
	if tex_npot.mip_levels ~= 7 then out.err_code = 21; return 21 end

	// Keep the sampled RGBA chain untouched until the GPU transfer on supported devices.
	if not can_write and upload_rgba_chain(dev, &tex_rgba, scratch) ~= bt.OK then out.err_code = 22; return 22 end
	if has_bcn then
		if upload_bc1_chain(dev, &tex_bc1, scratch) ~= bt.OK then out.err_code = 23; return 23 end
	end
	if upload_rgba_chain(dev, &tex_npot, scratch) ~= bt.OK then out.err_code = 24; return 24 end

	// 4b. Ergo Three.js `ast.tex_create_mipmapped` on a 32x32 Red/Blue checkerboard -> mip 5 (1x1) averages to Purple (128,0,128)!
	local chk_src = (arena + 0x060000) as *u8
	local chk_sc  = (arena + 0x070000) as *u8
	if ast.tex_gen_checkerboard(chk_src, 32, 1, 0xFFFF0000FF0000FF) ~= bt.OK then out.err_code = 241; return 241 end
	local tex_auto: bt.Texture = { ..0 }
	local mtd: ast.MipTextureDesc = {
		dev         = dev,
		src_rgba8   = chk_src as *const u8,
		width       = 32,
		height      = 32,
		format      = bt.FMT_RGBA8,
		mip_levels  = bt.MIP_LEVELS_AUTO,
		mem_flags   = bt.MEM_UPLOAD | bt.MEM_GPU,
		filter      = bt.FILTER_LINEAR_MIPMAP_LINEAR,
		wrap        = 0,
		_pad0       = 0,
		scratch     = chk_sc,
		scratch_cap = 32768,
		out_tex     = &tex_auto
	}
	if ast.tex_create_mipmapped(&mtd) ~= bt.OK then out.err_code = 242; return 242 end
	if tex_auto.mip_levels ~= 6 then out.err_code = 243; return 243 end

	// 4c. Ergo `epack.TEX_MIP_ALL` full-chain TEX1 streaming: encode 3-mip 32x32 RGBA8 TEX1 (R, G, B) & load ALL mips in 1 call!
	local tex1_dst = (arena + 0x080000) as *u8
	local b3_sc    = (arena + 0x090000) as *u8
	local pack_sc  = (arena + 0x0A0000) as *u8
	local m0_buf   = (arena + 0x0C0000) as *u8
	local m1_buf   = (arena + 0x0C2000) as *u8
	local m2_buf   = (arena + 0x0C3000) as *u8
	fill_solid_rgba(m0_buf, 32, 32, 0xFF0000FF) // Red
	fill_solid_rgba(m1_buf, 16, 16, 0xFF00FF00) // Green
	fill_solid_rgba(m2_buf,  8,  8, 0xFFFF0000) // Blue
	local eopts: tex.TexEncodeOpts
	local _z0 = smem.zero((&eopts) as *u8, sizeof(tex.TexEncodeOpts))
	eopts.pixel_format    = tex.TEX_FMT_RGBA8
	eopts.dimension       = tex.TEX_DIM_2D
	eopts.color_space     = tex.TEX_CS_LINEAR
	eopts.mip_count       = 3
	eopts.tail_mip_count  = 1
	eopts.wrap_u          = tex.TEX_WRAP_REPEAT
	eopts.wrap_v          = tex.TEX_WRAP_REPEAT
	eopts.wrap_w          = tex.TEX_WRAP_REPEAT
	eopts.max_aniso       = 1
	eopts.page_shift      = 12
	eopts.flags           = tex.TEX_F_TAIL_STREAMABLE
	eopts.width           = 32
	eopts.height          = 32
	eopts.depth_or_layers = 1
	local minps: [3]tex.TexMipInput
	local _z1 = smem.zero((&minps[0]) as *u8, sizeof(tex.TexMipInput) * 3)
	minps[0].data = m0_buf as *const u8; minps[0].len = 32 * 32 * 4; minps[0].compression = tex.TEX_COMP_NONE
	minps[1].data = m1_buf as *const u8; minps[1].len = 16 * 16 * 4; minps[1].compression = tex.TEX_COMP_NONE
	minps[2].data = m2_buf as *const u8; minps[2].len =  8 *  8 * 4; minps[2].compression = tex.TEX_COMP_NONE
	local tex1_len: usize = 0
	local ereq: tex.TexEncodeReq = {
		opts         = &eopts,
		mips         = &minps[0],
		dst          = tex1_dst,
		dst_cap      = 65536,
		b3_scratch   = b3_sc,
		comp_scratch = nil,
		comp_cap     = 0,
		out_bytes    = &tex1_len
	}
	if tex.encode(&ereq) ~= tex.OK then out.err_code = 248; return 248 end
	local tex_pack: bt.Texture = { ..0 }
	local tud: epack.TexUploadDesc = {
		dev         = dev,
		tex_buf     = tex1_dst as *const u8,
		tex_len     = tex1_len as u64,
		mip_level   = epack.TEX_MIP_ALL,
		mem_flags   = bt.MEM_UPLOAD | bt.MEM_GPU,
		scratch     = pack_sc,
		scratch_cap = 131072,
		out_tex     = &tex_pack,
		out_hdr     = nil
	}
	if epack.tex_load_memory(&tud) ~= bt.OK then out.err_code = 249; return 249 end
	if tex_pack.mip_levels ~= 3 then out.err_code = 250; return 250 end

	// 5. Create graphics pipeline (vb_stride = 16: x, y, u, v)
	local pipe: bt.Handle = { id = 0, gen = 0 }
	st.gd = {
		vs = sh.vs, fs = sh.fs,
		color_count = 1, depth_fmt = 0,
		cull = bt.CULL_NONE, vb_stride = 16, ..0
	}
	st.gd.color_fmt[0] = bt.FMT_BGRA8
	if bf.new_gfx(dev, &st.gd, &pipe) ~= bt.OK then out.err_code = 25; return 25 end

	// 6. Allocate command IB slab, vertex buffer slab, and descriptor table slab
	local ib_slab: bt.Slab = { ..0 }
	if bf.alloc_slab(dev, 65536, bt.MEM_UPLOAD | bt.MEM_GPU, &ib_slab) ~= bt.OK then out.err_code = 251; return 251 end
	local ib_buf: bt.Buffer = { ..0 }
	bf.slice_buffer(&ib_slab, 0, 65536, &ib_buf)
	if can_write then
		for attempt in 0 ..< 2 do
			local native = attempt == 1
			local scalar = &out.buffer_ns
			local vector = &out.vector_buffer_ns
			if native then scalar = &out.image_ns; vector = &out.vector_image_ns end
			local rc = check_tiles(dev, &ib_buf, sh, scratch, bt.FMT_RGBA8, 4, &tex_rgba, native, scalar)
			if rc ~= 0 then out.err_code = rc; return rc end
			rc = check_tiles(dev, &ib_buf, sh, scratch, bt.FMT_RGBA32F, 16, nil, native, vector)
			if rc ~= 0 then out.err_code = rc + 20; return rc + 20 end
		end
	end

	local vb_slab: bt.Slab = { ..0 }
	if bf.alloc_slab(dev, 4096, bt.MEM_UPLOAD | bt.MEM_GPU, &vb_slab) ~= bt.OK then out.err_code = 26; return 26 end
	local vb_buf: bt.Buffer = { ..0 }
	bf.slice_buffer(&vb_slab, 0, 4096, &vb_buf)
	local verts = vb_buf.cpu_va as *QuadVert

	local tbl_slab: bt.Slab = { ..0 }
	if bf.alloc_slab(dev, 4096, bt.MEM_UPLOAD | bt.MEM_GPU, &tbl_slab) ~= bt.OK then out.err_code = 27; return 27 end

	// Write 8 descriptor tables (each at offset i*256), exercising Three.js `sc.Texture2D` on slots 2, 5, 6!
	local tbl_bufs: [8]bt.Buffer
	local bind: bt.TexBinding = { ..0 }
	local t2d: sc.Texture2D = { ..0 }

	bf.slice_buffer(&tbl_slab, 0, 256, &tbl_bufs[0])
	bind = { tex = (&tex_rgba) as u64, filter = bt.FILTER_LINEAR_MIPMAP_NEAREST, wrap = 0, ..0 }
	if bf.write_tex_table(dev, &tbl_bufs[0], &bind, 1) ~= bt.OK then out.err_code = 28; return 28 end

	bf.slice_buffer(&tbl_slab, 256, 256, &tbl_bufs[1])
	bind = { tex = (&tex_rgba) as u64, filter = bt.FILTER_LINEAR_MIPMAP_LINEAR, wrap = 0, ..0 }
	if bf.write_tex_table(dev, &tbl_bufs[1], &bind, 1) ~= bt.OK then out.err_code = 29; return 29 end

	// Slot 2: 16x anisotropy (hardware via texture2d_bind_table when caps.max_anisotropy >= 16; explicit software opt-in via texture2d_to_binding + write_tex_table on driver_cpu)
	bf.slice_buffer(&tbl_slab, 512, 256, &tbl_bufs[2])
	sc.texture2d_init(&tex_rgba, &t2d)
	t2d.anisotropy = 16
	if caps.max_anisotropy >= 16 then
		if sc.texture2d_bind_table(dev, &tbl_bufs[2], &t2d, 1) ~= bt.OK then out.err_code = 30; return 30 end
	else
		sc.texture2d_to_binding(&t2d, &bind)
		if bf.write_tex_table(dev, &tbl_bufs[2], &bind, 1) ~= bt.OK then out.err_code = 30; return 30 end
	end

	bf.slice_buffer(&tbl_slab, 768, 256, &tbl_bufs[3])
	if has_bcn then
		bind = { tex = (&tex_bc1) as u64, filter = bt.FILTER_LINEAR_MIPMAP_NEAREST, wrap = 0, ..0 }
		if bf.write_tex_table(dev, &tbl_bufs[3], &bind, 1) ~= bt.OK then out.err_code = 31; return 31 end
	end

	bf.slice_buffer(&tbl_slab, 1024, 256, &tbl_bufs[4])
	bind = { tex = (&tex_npot) as u64, filter = bt.FILTER_LINEAR_MIPMAP_NEAREST, wrap = 0, ..0 }
	if bf.write_tex_table(dev, &tbl_bufs[4], &bind, 1) ~= bt.OK then out.err_code = 32; return 32 end

	// Slot 5: Ergo `ast.tex_create_mipmapped` via `sc.Texture2D`
	bf.slice_buffer(&tbl_slab, 1280, 256, &tbl_bufs[5])
	sc.texture2d_init(&tex_auto, &t2d)
	t2d.min_filter = sc.LINEAR_MIPMAP_NEAREST_FILTER
	if sc.texture2d_bind_table(dev, &tbl_bufs[5], &t2d, 1) ~= bt.OK then out.err_code = 321; return 321 end

	// Slot 6: Ergo `epack.TEX_MIP_ALL` via `sc.Texture2D`
	bf.slice_buffer(&tbl_slab, 1536, 256, &tbl_bufs[6])
	sc.texture2d_init(&tex_pack, &t2d)
	t2d.min_filter = sc.LINEAR_MIPMAP_NEAREST_FILTER
	if sc.texture2d_bind_table(dev, &tbl_bufs[6], &t2d, 1) ~= bt.OK then out.err_code = 322; return 322 end

	bf.slice_buffer(&tbl_slab, 1792, 256, &tbl_bufs[7])
	bind = { tex = (&tex_rgba) as u64, filter = bt.FILTER_LINEAR_MIPMAP_NEAREST, first_mip = 2, mip_count = 2, ..0 }
	if bf.write_tex_table(dev, &tbl_bufs[7], &bind, 1) ~= bt.OK then return 323 end

	// Build 24 test quads (32x32 pixel cells in 256x256 RT):
	// Row 0 (y=0..32): RGBA8 mips 0..6 (cells 0..6), Trilinear LOD=0.5 (cell 7)
	write_cell32(verts,  0,   0.0,  0.0,  0.5,  0.5) // q0: mip 0 (Red)
	write_cell32(verts,  6,  32.0,  0.0,  1.0,  1.0) // q1: mip 1 (Green)
	write_cell32(verts, 12,  64.0,  0.0,  2.0,  2.0) // q2: mip 2 (Blue)
	write_cell32(verts, 18,  96.0,  0.0,  4.0,  4.0) // q3: mip 3 (Yellow)
	write_cell32(verts, 24, 128.0,  0.0,  8.0,  8.0) // q4: mip 4 (Cyan)
	write_cell32(verts, 30, 160.0,  0.0, 16.0, 16.0) // q5: mip 5 (Magenta)
	write_cell32(verts, 36, 192.0,  0.0, 32.0, 32.0) // q6: mip 6 (White)
	write_cell32(verts, 42, 224.0,  0.0, 0.70710678, 0.70710678) // q7: Trilinear LOD=0.5

	// Row 1 (y=32..64): Aniso 1x (cell 0) vs Aniso 16x (cell 1)
	write_cell32(verts, 48,   0.0, 32.0, 0.5, 4.0) // q8: 1x trilinear -> Yellow (mip 3)
	write_cell32(verts, 54,  32.0, 32.0, 0.5, 4.0) // q9: 16x aniso -> Red (mip 0)

	// Row 2 (y=64..96): BC1 mips 0, 2, 5, 6 (cells 0..3)
	write_cell32(verts, 60,   0.0, 64.0,  0.5,  0.5) // q10: BC1 mip 0 (Red)
	write_cell32(verts, 66,  32.0, 64.0,  2.0,  2.0) // q11: BC1 mip 2 (Blue)
	write_cell32(verts, 72,  64.0, 64.0, 16.0, 16.0) // q12: BC1 mip 5 (Magenta)
	write_cell32(verts, 78,  96.0, 64.0, 32.0, 32.0) // q13: BC1 mip 6 (White)

	// Row 3 (y=96..128): NPOT 96x48 mips 0, 2, 4, 6 (cells 0..3)
	write_cell32(verts, 84,   0.0, 96.0,  0.33333334,  0.66666669) // q14: NPOT mip 0 (Red)
	write_cell32(verts, 90,  32.0, 96.0,  1.33333337,  2.66666675) // q15: NPOT mip 2 (Blue)
	write_cell32(verts, 96,  64.0, 96.0,  5.33333349, 10.66666698) // q16: NPOT mip 4 (Cyan)
	write_cell32(verts, 102, 96.0, 96.0, 21.33333397, 42.66666794) // q17: NPOT mip 6 (White)

	// Row 4 (y=128..160): Ergo `ast.tex_create_mipmapped` (32x32 @ LOD 5 -> Purple, cell 0) +
	//                     Ergo `epack.TEX_MIP_ALL` (32x32 @ LOD 0, 1, 2 -> Red, Green, Blue, cells 1..3)
	write_cell32(verts, 108,  0.0, 128.0, 32.0, 32.0) // q18: tex_auto mip 5 (Purple)
	write_cell32(verts, 114, 32.0, 128.0,  1.0,  1.0) // q19: tex_pack mip 0 (Red)
	write_cell32(verts, 120, 64.0, 128.0,  2.0,  2.0) // q20: tex_pack mip 1 (Green)
	write_cell32(verts, 126, 96.0, 128.0,  4.0,  4.0) // q21: tex_pack mip 2 (Blue)

	// Restrict the same RGBA allocation to levels 2 and 3. Force both clamps.
	write_cell32(verts, 132, 128.0, 128.0, 0.125, 0.125)
	write_cell32(verts, 138, 160.0, 128.0, 32.0, 32.0)

	// 7. Guardrail (AMD): begin_pass with multi-mip texture as color0 must return ERR_UNSUPPORTED!
	if bf.begin(dev, &st.cmd, &ib_buf) ~= bt.OK then out.err_code = 33; return 33 end
	if caps.kind == bt.BACKEND_AMD then
		local bad_pass: bt.Pass = { ..0 }
		bad_pass.color_count = 1
		bad_pass.color[0].tex = tex_rgba.handle
		bad_pass.color[0].load = bt.LOAD_CLEAR
		out.rt_guard = bf.begin_pass(&st.cmd, &bad_pass)
		if out.rt_guard ~= bt.ERR_UNSUPPORTED then out.err_code = 34; return 34 end
	end

	// 8. Record real render pass into 256x256 RT
	st.pass = { ..0 }
	st.pass.color_count = 1
	st.pass.color[0].tex = rt.handle
	st.pass.color[0].load = bt.LOAD_CLEAR
	st.pass.color[0].clear_a = 1.0
	if bf.begin_pass(&st.cmd, &st.pass) ~= bt.OK then out.err_code = 35; return 35 end
	local pipe_h: u64 = (pipe.id as u64) | ((pipe.gen as u64) << 32)
	if bf.bind(&st.cmd, pipe_h) ~= bt.OK then out.err_code = 36; return 36 end
	local vp: bt.Viewport = { x = 0, y = 0, w = 256, h = 256 }
	if bf.viewport(&st.cmd, &vp) ~= bt.OK then out.err_code = 37; return 37 end

	local dr: bt.Draw = {
		pipeline     = pipe,
		vb_va        = vb_buf.gpu_va,
		vb_stride    = 16,
		instances    = 1,
		..0
	}

	// Draw RGBA8 mips 0..6 (slot 0, verts 0..42)
	dr.vb_va = vb_buf.gpu_va + (0 * 16); dr.count = 42; dr.tex_table_va = tbl_bufs[0].gpu_va
	if bf.draw(&st.cmd, &dr) ~= bt.OK then out.err_code = 40; return 40 end

	// Draw Trilinear + Aniso 1x (slot 1, verts 42..54)
	dr.vb_va = vb_buf.gpu_va + (42 * 16); dr.count = 12; dr.tex_table_va = tbl_bufs[1].gpu_va
	if bf.draw(&st.cmd, &dr) ~= bt.OK then out.err_code = 42; return 42 end

	// Draw Aniso 16x (slot 2, verts 54..60)
	dr.vb_va = vb_buf.gpu_va + (54 * 16); dr.count = 6; dr.tex_table_va = tbl_bufs[2].gpu_va
	if bf.draw(&st.cmd, &dr) ~= bt.OK then out.err_code = 44; return 44 end

	// Draw BC1 mips 0, 2, 5, 6 (slot 3, verts 60..84)
	if has_bcn then
		dr.vb_va = vb_buf.gpu_va + (60 * 16); dr.count = 24; dr.tex_table_va = tbl_bufs[3].gpu_va
		if bf.draw(&st.cmd, &dr) ~= bt.OK then out.err_code = 46; return 46 end
	end

	// Draw NPOT mips 0, 2, 4, 6 (slot 4, verts 84..108)
	dr.vb_va = vb_buf.gpu_va + (84 * 16); dr.count = 24; dr.tex_table_va = tbl_bufs[4].gpu_va
	if bf.draw(&st.cmd, &dr) ~= bt.OK then out.err_code = 48; return 48 end

	// Draw Ergo tex_create_mipmapped @ LOD 5 (slot 5, verts 108..114)
	dr.vb_va = vb_buf.gpu_va + (108 * 16); dr.count = 6; dr.tex_table_va = tbl_bufs[5].gpu_va
	if bf.draw(&st.cmd, &dr) ~= bt.OK then out.err_code = 481; return 481 end

	// Draw Ergo epack.TEX_MIP_ALL mips 0, 1, 2 (slot 6, verts 114..132)
	dr.vb_va = vb_buf.gpu_va + (114 * 16); dr.count = 18; dr.tex_table_va = tbl_bufs[6].gpu_va
	if bf.draw(&st.cmd, &dr) ~= bt.OK then out.err_code = 482; return 482 end

	dr.vb_va = vb_buf.gpu_va + (132 * 16); dr.count = 12; dr.tex_table_va = tbl_bufs[7].gpu_va
	if bf.draw(&st.cmd, &dr) ~= bt.OK then return 483 end
	if bf.end_pass(&st.cmd) ~= bt.OK then out.err_code = 49; return 49 end
	if bf.barrier(&st.cmd, bt.BARRIER_TO_HOST) ~= bt.OK then out.err_code = 50; return 50 end
	if bf.finish(&st.cmd) ~= bt.OK then out.err_code = 51; return 51 end
	if bf.submit(dev, bt.QUEUE_GFX, &st.cmd, &st.fence) ~= bt.OK then out.err_code = 52; return 52 end
	if bf.wait(dev, &st.fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then out.err_code = 53; return 53 end

	// 9. Read back center pixel of every 32x32 cell!
	for i in 0 ..< 7 do
		out.rgba_mip[i as usize] = sample_rt_px(rt.cpu_va, rt.pitch, ((i as u32) * 32) + 16, 16)
	end
	out.trilinear = sample_rt_px(rt.cpu_va, rt.pitch, 240, 16)
	out.aniso_1x  = sample_rt_px(rt.cpu_va, rt.pitch,  16, 48)
	out.aniso_16x = sample_rt_px(rt.cpu_va, rt.pitch,  48, 48)
	for i in 0 ..< 4 do
		out.bc1_mip[i as usize]  = sample_rt_px(rt.cpu_va, rt.pitch, ((i as u32) * 32) + 16,  80)
		out.npot_mip[i as usize] = sample_rt_px(rt.cpu_va, rt.pitch, ((i as u32) * 32) + 16, 112)
	end
	out.ergo_auto   = sample_rt_px(rt.cpu_va, rt.pitch,  16, 144)
	out.pack_mip[0] = sample_rt_px(rt.cpu_va, rt.pitch,  48, 144)
	out.pack_mip[1] = sample_rt_px(rt.cpu_va, rt.pitch,  80, 144)
	out.pack_mip[2] = sample_rt_px(rt.cpu_va, rt.pitch, 112, 144)

	local view_first = sample_rt_px(rt.cpu_va, rt.pitch, 144, 144)
	local view_last = sample_rt_px(rt.cpu_va, rt.pitch, 176, 144)

	// 10. Full teardown before checking pixel assertions (always leaves RES_ALIVE == 0!)
	bf.free_slab(dev, &tbl_slab)
	bf.free_slab(dev, &vb_slab)
	bf.free_slab(dev, &ib_slab)
	bf.free_pipeline(dev, pipe_h)
	bf.free_texture(dev, &tex_pack)
	bf.free_texture(dev, &tex_auto)
	bf.free_texture(dev, &tex_npot)
	if has_bcn then
		bf.free_texture(dev, &tex_bc1)
	end
	bf.free_texture(dev, &tex_rgba)
	bf.free_texture(dev, &rt)

	// 11. Verify EVERY mip level, trilinear blend, 16x aniso, BC1, and NPOT!
	local HI  : u32 = (255 << 8) | 240
	local LO  : u32 = (15  << 8) | 0
	local MID : u32 = (175 << 8) | 80
	local HI_BC : u32 = (255 << 8) | 230
	local LO_BC : u32 = (20  << 8) | 0

	if not check_rgb(out.rgba_mip[0], HI,  LO,  LO)  then out.err_code = 60; return 60 end // Red
	if not check_rgb(out.rgba_mip[1], LO,  HI,  LO)  then out.err_code = 61; return 61 end // Green
	if not check_rgb(out.rgba_mip[2], LO,  LO,  HI)  then out.err_code = 62; return 62 end // Blue
	if not check_rgb(out.rgba_mip[3], HI,  HI,  LO)  then out.err_code = 63; return 63 end // Yellow
	if not check_rgb(out.rgba_mip[4], LO,  HI,  HI)  then out.err_code = 64; return 64 end // Cyan
	if not check_rgb(out.rgba_mip[5], HI,  LO,  HI)  then out.err_code = 65; return 65 end // Magenta
	if not check_rgb(out.rgba_mip[6], HI,  HI,  HI)  then out.err_code = 66; return 66 end // White

	if view_first ~= out.rgba_mip[2] then out.err_code = 90; return 90 end
	if view_last ~= out.rgba_mip[3] then out.err_code = 91; return 91 end

	// Trilinear blend at LOD=0.5: 50% Red + 50% Green
	if not check_rgb(out.trilinear, MID, MID, LO)    then out.err_code = 67; return 67 end

	// Aniso 1x -> Yellow (mip 3); Aniso 16x -> Red (mip 0)!
	if not check_rgb(out.aniso_1x,  (255 << 8) | 200, (255 << 8) | 200, LO_BC) then out.err_code = 68; return 68 end
	if not check_rgb(out.aniso_16x, (255 << 8) | 220, (40 << 8) | 0,    LO_BC) then out.err_code = 69; return 69 end

	// BC1 mips 0 (Red), 2 (Blue), 5 (Magenta), 6 (White) when CAP_BCN
	if has_bcn then
		if not check_rgb(out.bc1_mip[0], HI_BC, LO_BC, LO_BC) then out.err_code = 70; return 70 end
		if not check_rgb(out.bc1_mip[1], LO_BC, LO_BC, HI_BC) then out.err_code = 71; return 71 end
		if not check_rgb(out.bc1_mip[2], HI_BC, LO_BC, HI_BC) then out.err_code = 72; return 72 end
		if not check_rgb(out.bc1_mip[3], HI_BC, HI_BC, HI_BC) then out.err_code = 73; return 73 end
	end

	// NPOT 96x48 mips 0 (Red), 2 (Blue), 4 (Cyan), 6 (White)
	if not check_rgb(out.npot_mip[0], HI, LO, LO) then out.err_code = 74; return 74 end
	if not check_rgb(out.npot_mip[1], LO, LO, HI) then out.err_code = 75; return 75 end
	if not check_rgb(out.npot_mip[2], LO, HI, HI) then out.err_code = 76; return 76 end
	if not check_rgb(out.npot_mip[3], HI, HI, HI) then out.err_code = 77; return 77 end

	// Ergo Three.js `tex_create_mipmapped` (Red+Blue checker -> Purple @ mip 5) + `TEX_MIP_ALL` (R, G, B)
	if not check_rgb(out.ergo_auto,   MID, LO, MID) then out.err_code = 78; return 78 end
	if not check_rgb(out.pack_mip[0], HI,  LO, LO)  then out.err_code = 79; return 79 end
	if not check_rgb(out.pack_mip[1], LO,  HI, LO)  then out.err_code = 80; return 80 end
	if not check_rgb(out.pack_mip[2], LO,  LO, HI)  then out.err_code = 81; return 81 end

	return 0
end

export function run_mip_entry(args: *const MipRunArgs, out: *MipReport): i32
	out.* = { ..0 }
	local st = (args.arena + 0x010000) as *MipState
	local dd: bt.DeviceDesc = {
		kind      = args.kind,
		power     = args.power,
		flags     = args.flags,
		mem       = args.arena,
		mem_bytes = 65536,
		..0
	}
	if bfa.open(&st.dev, &dd) ~= bt.OK then out.err_code = 1; return 1 end
	local rc = run_mip_test(&st.dev, args.sh, args.arena, out)
	out.res_alive = st.dev.res_alive
	bf.close(&st.dev)
	if rc ~= 0 then out.err_code = rc; return rc end
	if out.res_alive ~= 0 then out.err_code = 90; return 90 end
	return 0
end

end
EOF

if [[ ${BIFROST_IMAGE_FIRST:-0} == 1 ]]; then
	sed -i 's/local native = attempt == 1/local native = attempt == 0/' "$TMP/mip_rt.hydro"
fi
"$HYDRO" compile --reproducible -I "$ROOT" "$TMP/mip_rt.hydro" -o "$TMP/mip_rt.asm"

cat > "$TMP/mip_amd_main.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.asm" as smem
import "std/os/linux.asm" as lnx
import "std/os/proc.asm" as osproc
import "std/fmt.asm" as fmt
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/ergo.asm" as ergo
import "std/bifrost/transfers.asm" as tiles
import "$TMP/mip_rt.asm" as rt

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

shader vertex mip_vs
	v8 = in_pos.z
	v9 = in_pos.w
	v4 = in_pos.x
	v5 = in_pos.y
	v6 = 0
	v7 = 1065353216
	end_shader
end

shader fragment mip_fs
	texture tex0 @ 0
	v4 = bary(0)
	v5 = bary_last(1)
	(v0, v1, v2, v3) = sample2d(tex0, v4, v5)
	end_shader
end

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
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let rc_s @ abi.s0
		frame save abi.lr, abi.s0, locals(sh: rt.MipShaders, args: rt.MipRunArgs, rep: rt.MipReport), align 16
			addr_stack @a0, frame.sh
			a1 = 0
			movi @a2, rt.MipShaders.SIZE
			invoke smem.set

			addr_stack @a0, frame.args
			a1 = 0
			movi @a2, rt.MipRunArgs.SIZE
			invoke smem.set

			addr.near @t0, k_mip_vs
			mem64[stack + frame.sh + rt.MipShaders.vs + bt.Program.code_ptr] = t0
			movi @t0, k_mip_vs.SIZE
			mem64[stack + frame.sh + rt.MipShaders.vs + bt.Program.code_bytes] = t0
			movi @t0, k_mip_vs.FULLREGS
			mem32[stack + frame.sh + rt.MipShaders.vs + bt.Program.full_regs] = t0:32
			movi @t0, k_mip_vs.CONSTVEC4S
			mem32[stack + frame.sh + rt.MipShaders.vs + bt.Program.const_vec4s] = t0:32

			addr.near @t0, k_mip_fs
			mem64[stack + frame.sh + rt.MipShaders.fs + bt.Program.code_ptr] = t0
			movi @t0, k_mip_fs.SIZE
			mem64[stack + frame.sh + rt.MipShaders.fs + bt.Program.code_bytes] = t0
			movi @t0, k_mip_fs.FULLREGS
			mem32[stack + frame.sh + rt.MipShaders.fs + bt.Program.full_regs] = t0:32
			movi @t0, k_mip_fs.CONSTVEC4S
			mem32[stack + frame.sh + rt.MipShaders.fs + bt.Program.const_vec4s] = t0:32

			addr_stack @a0, frame.sh + rt.MipShaders.words
			addr.near @a1, tile_programs
			a2 = 5
			invoke bf.bind_programs
			t0:32 = bt.BackendKind.AMD
			mem32[stack + frame.args + rt.MipRunArgs.kind] = t0:32
			t0:32 = POWER_PREF
			mem32[stack + frame.args + rt.MipRunArgs.power] = t0:32
			t0:32 = bt.DeviceFlags.VALIDATE_PM4 | bt.DeviceFlags.REQUIRE_GFX
			mem32[stack + frame.args + rt.MipRunArgs.flags] = t0:32
			addr_stack @t0, frame.sh
			mem64[stack + frame.args + rt.MipRunArgs.sh] = t0
			addr.near @t0, test_arena
			mem64[stack + frame.args + rt.MipRunArgs.arena] = t0

			addr_stack @a0, frame.args
			addr_stack @a1, frame.rep
			invoke rt.run_mip_entry
			rc_s := r0

			addr.near @a0, s_m0
			movi @a1, s_m0_end - s_m0
			a2:32 = mem32[stack + frame.rep + rt.MipReport.rgba_mip + 0]
			invoke _print_kv_hex
			addr.near @a0, s_m1
			movi @a1, s_m1_end - s_m1
			a2:32 = mem32[stack + frame.rep + rt.MipReport.rgba_mip + 4]
			invoke _print_kv_hex
			addr.near @a0, s_m2
			movi @a1, s_m2_end - s_m2
			a2:32 = mem32[stack + frame.rep + rt.MipReport.rgba_mip + 8]
			invoke _print_kv_hex
			addr.near @a0, s_m3
			movi @a1, s_m3_end - s_m3
			a2:32 = mem32[stack + frame.rep + rt.MipReport.rgba_mip + 12]
			invoke _print_kv_hex
			addr.near @a0, s_m4
			movi @a1, s_m4_end - s_m4
			a2:32 = mem32[stack + frame.rep + rt.MipReport.rgba_mip + 16]
			invoke _print_kv_hex
			addr.near @a0, s_m5
			movi @a1, s_m5_end - s_m5
			a2:32 = mem32[stack + frame.rep + rt.MipReport.rgba_mip + 20]
			invoke _print_kv_hex
			addr.near @a0, s_m6
			movi @a1, s_m6_end - s_m6
			a2:32 = mem32[stack + frame.rep + rt.MipReport.rgba_mip + 24]
			invoke _print_kv_hex
			addr.near @a0, s_tri
			movi @a1, s_tri_end - s_tri
			a2:32 = mem32[stack + frame.rep + rt.MipReport.trilinear]
			invoke _print_kv_hex
			addr.near @a0, s_a1
			movi @a1, s_a1_end - s_a1
			a2:32 = mem32[stack + frame.rep + rt.MipReport.aniso_1x]
			invoke _print_kv_hex
			addr.near @a0, s_a16
			movi @a1, s_a16_end - s_a16
			a2:32 = mem32[stack + frame.rep + rt.MipReport.aniso_16x]
			invoke _print_kv_hex
			addr.near @a0, s_bc0
			movi @a1, s_bc0_end - s_bc0
			a2:32 = mem32[stack + frame.rep + rt.MipReport.bc1_mip + 0]
			invoke _print_kv_hex
			addr.near @a0, s_bc2
			movi @a1, s_bc2_end - s_bc2
			a2:32 = mem32[stack + frame.rep + rt.MipReport.bc1_mip + 4]
			invoke _print_kv_hex
			addr.near @a0, s_bc5
			movi @a1, s_bc5_end - s_bc5
			a2:32 = mem32[stack + frame.rep + rt.MipReport.bc1_mip + 8]
			invoke _print_kv_hex
			addr.near @a0, s_bc6
			movi @a1, s_bc6_end - s_bc6
			a2:32 = mem32[stack + frame.rep + rt.MipReport.bc1_mip + 12]
			invoke _print_kv_hex
			addr.near @a0, s_np0
			movi @a1, s_np0_end - s_np0
			a2:32 = mem32[stack + frame.rep + rt.MipReport.npot_mip + 0]
			invoke _print_kv_hex
			addr.near @a0, s_np2
			movi @a1, s_np2_end - s_np2
			a2:32 = mem32[stack + frame.rep + rt.MipReport.npot_mip + 4]
			invoke _print_kv_hex
			addr.near @a0, s_np4
			movi @a1, s_np4_end - s_np4
			a2:32 = mem32[stack + frame.rep + rt.MipReport.npot_mip + 8]
			invoke _print_kv_hex
			addr.near @a0, s_np6
			movi @a1, s_np6_end - s_np6
			a2:32 = mem32[stack + frame.rep + rt.MipReport.npot_mip + 12]
			invoke _print_kv_hex
			addr.near @a0, s_buffer_time
			a1 = 10
			a2 = mem64[stack + frame.rep + rt.MipReport.buffer_ns]
			invoke _print_kv_dec
			addr.near @a0, s_image_time
			a1 = 9
			a2 = mem64[stack + frame.rep + rt.MipReport.image_ns]
			invoke _print_kv_dec
			addr.near @a0, s_vector_buffer_time
			a1 = 17
			a2 = mem64[stack + frame.rep + rt.MipReport.vector_buffer_ns]
			invoke _print_kv_dec
			addr.near @a0, s_vector_image_time
			a1 = 16
			a2 = mem64[stack + frame.rep + rt.MipReport.vector_image_ns]
			invoke _print_kv_dec
			addr.near @a0, s_err
			movi @a1, s_err_end - s_err
			a2:32 = mem32[stack + frame.rep + rt.MipReport.err_code]
			invoke _print_kv_dec
			addr.near @a0, s_res
			movi @a1, s_res_end - s_res
			a2:32 = mem32[stack + frame.rep + rt.MipReport.res_alive]
			invoke _print_kv_dec

			a0 := rc_s
			invoke osproc.exit
		end
	end

align 256
k_mip_vs: emit mip_vs as gpu.target

emit tiles.shaders
emit tiles.image_shader
tile_programs: emit tiles.programs
emit tiles.image_program
dword bt.ProgramKind.SHADER_IR, bt.ISA_SHADER_IR
qword k_paint - $, k_paint.SIZE
dword k_paint.INSTRLEN, 0, 0, 0, 0, 0
dword k_paint.LOCAL_X, k_paint.LOCAL_Y, k_paint.LOCAL_Z, k_paint.NUM_BUFS
k_paint: emit rt.paint as shader_ir
s_buffer_time: byte "BUFFER_NS="
s_image_time: byte "IMAGE_NS="
s_vector_buffer_time: byte "VECTOR_BUFFER_NS="
s_vector_image_time: byte "VECTOR_IMAGE_NS="

align 256
k_mip_fs: emit mip_fs as gpu.target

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
emit ergo.assets
emit ergo.pack_encode_deps
emit ergo.pack
emit tiles.text
emit rt.text

s_m0:   byte "RGBA_MIP0=0x"
s_m0_end:
s_m1:   byte "RGBA_MIP1=0x"
s_m1_end:
s_m2:   byte "RGBA_MIP2=0x"
s_m2_end:
s_m3:   byte "RGBA_MIP3=0x"
s_m3_end:
s_m4:   byte "RGBA_MIP4=0x"
s_m4_end:
s_m5:   byte "RGBA_MIP5=0x"
s_m5_end:
s_m6:   byte "RGBA_MIP6=0x"
s_m6_end:
s_tri:  byte "TRILINEAR=0x"
s_tri_end:
s_a1:   byte "ANISO_1X=0x"
s_a1_end:
s_a16:  byte "ANISO_16X=0x"
s_a16_end:
s_bc0:  byte "BC1_MIP0=0x"
s_bc0_end:
s_bc2:  byte "BC1_MIP2=0x"
s_bc2_end:
s_bc5:  byte "BC1_MIP5=0x"
s_bc5_end:
s_bc6:  byte "BC1_MIP6=0x"
s_bc6_end:
s_np0:  byte "NPOT_MIP0=0x"
s_np0_end:
s_np2:  byte "NPOT_MIP2=0x"
s_np2_end:
s_np4:  byte "NPOT_MIP4=0x"
s_np4_end:
s_np6:  byte "NPOT_MIP6=0x"
s_np6_end:
s_err:  byte "ERR_CODE="
s_err_end:
s_res:  byte "RES_ALIVE="
s_res_end:

text_end:

align 4096
test_arena:
bss_end = test_arena + 0x200000
EOF

# Cross-build the complete command path, including program relocation, without
# submitting a binary for the wrong generation to the live device.
sed 's/POWER_PREF/bt.POWER_LOW/g' "$TMP/mip_amd_main.asm" > "$TMP/mip_cross.asm"
for target in amd_rdna2 amd_rdna3; do
	"$SAP" build --target sysv_x64 --gpu "$target" "$TMP/mip_cross.asm" -o "$TMP/cross_$target"
done

run_gpu_target() {
	local label="$1"
	local power_const="$2"
	echo "=== Live AMD Silicon ($label) ==="
	sed "s/POWER_PREF/$power_const/g" "$TMP/mip_amd_main.asm" > "$TMP/mip_${label}.asm"
	"$SAP" build --target sysv_x64 --gpu "${BIFROST_AMD_TARGET:-amd_rdna2}" "$TMP/mip_${label}.asm" -o "$TMP/mip_${label}"
	chmod +x "$TMP/mip_${label}"
	local ts
	ts="$(date '+%Y-%m-%d %H:%M:%S')"
	local rc=0
	local runs=${BIFROST_MIP_RUNS:-1}
	[[ $runs =~ ^[1-9][0-9]*$ ]] || { echo 'BIFROST_MIP_RUNS must be positive' >&2; exit 1; }
	for ((i=0; i<runs; i++)); do
		"$TMP/mip_${label}" || { rc=$?; break; }
	done
	if [ "$rc" -ne 0 ]; then
		echo "FAIL: $label returned exit code $rc"
		exit 1
	fi
	if command -v journalctl >/dev/null 2>&1; then
		local faults
		faults="$(journalctl -k --since "$ts" 2>/dev/null | grep -iE 'amdgpu.*(fault|hang|reset|ring.*timeout|VM_L2)' || true)"
		if [ -n "$faults" ]; then
			echo "FAIL: kernel amdgpu fault detected after $label:"
			echo "$faults"
			exit 1
		fi
	fi
	echo "PASS: $label multi-mip + trilinear + 16x aniso + BC1 + NPOT clean (0 GPU faults)!"
}

cat > "$TMP/mip_cpu_main.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.asm" as smem
import "std/os/linux.asm" as lnx
import "std/os/proc.asm" as osproc
import "std/fmt.asm" as fmt
import "std/gpu/cpu/abi.asm" as cabi
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/ergo.asm" as ergo
import "std/bifrost/transfers.asm" as tiles
import "$TMP/mip_rt.asm" as rt

if_gpu cpu_x64_avx2
	AOT_ISA_ID = cabi.CPU_ISA_AVX2
	IS_IR = 0
elseif_gpu cpu_x64_sse2
	AOT_ISA_ID = cabi.CPU_ISA_SSE2
	IS_IR = 0
elseif_gpu cpu_a64_neon
	AOT_ISA_ID = cabi.CPU_ISA_NEON
	IS_IR = 0
else
	AOT_ISA_ID = 0
	IS_IR = 1
end

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

shader vertex mip_vs
	v8 = in_pos.z
	v9 = in_pos.w
	v4 = in_pos.x
	v5 = in_pos.y
	v6 = 0
	v7 = 1065353216
	end_shader
end

shader fragment mip_fs
	texture tex0 @ 0
	v4 = bary(0)
	v5 = bary_last(1)
	(v0, v1, v2, v3) = sample2d(tex0, v4, v5)
	end_shader
end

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
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
		let rc_s @ abi.s0
		frame save abi.lr, abi.s0, locals(sh: rt.MipShaders, args: rt.MipRunArgs, rep: rt.MipReport), align 16
			addr_stack @a0, frame.sh
			a1 = 0
			movi @a2, rt.MipShaders.SIZE
			invoke smem.set

			addr_stack @a0, frame.args
			a1 = 0
			movi @a2, rt.MipRunArgs.SIZE
			invoke smem.set

			t0:32 = IS_IR
			if t0:32 ~= 0 then
				t0:32 = bt.ProgramKind.SHADER_IR
				mem32[stack + frame.sh + rt.MipShaders.vs + bt.Program.kind] = t0:32
				addr.near @t0, k_mip_vs
				mem64[stack + frame.sh + rt.MipShaders.vs + bt.Program.code_ptr] = t0
				movi @t0, k_mip_vs.SIZE
				mem64[stack + frame.sh + rt.MipShaders.vs + bt.Program.code_bytes] = t0

				t0:32 = bt.ProgramKind.SHADER_IR
				mem32[stack + frame.sh + rt.MipShaders.fs + bt.Program.kind] = t0:32
				addr.near @t0, k_mip_fs
				mem64[stack + frame.sh + rt.MipShaders.fs + bt.Program.code_ptr] = t0
				movi @t0, k_mip_fs.SIZE
				mem64[stack + frame.sh + rt.MipShaders.fs + bt.Program.code_bytes] = t0
			else
				t0:32 = bt.ProgramKind.NATIVE
				mem32[stack + frame.sh + rt.MipShaders.vs + bt.Program.kind] = t0:32
				t0:32 = AOT_ISA_ID
				mem32[stack + frame.sh + rt.MipShaders.vs + bt.Program.isa_id] = t0:32
				addr.near @t0, k_mip_vs
				mem64[stack + frame.sh + rt.MipShaders.vs + bt.Program.code_ptr] = t0

				t0:32 = bt.ProgramKind.NATIVE
				mem32[stack + frame.sh + rt.MipShaders.fs + bt.Program.kind] = t0:32
				t0:32 = AOT_ISA_ID
				mem32[stack + frame.sh + rt.MipShaders.fs + bt.Program.isa_id] = t0:32
				addr.near @t0, k_mip_fs
				mem64[stack + frame.sh + rt.MipShaders.fs + bt.Program.code_ptr] = t0
			end

			t0:32 = bt.BackendKind.CPU
			mem32[stack + frame.args + rt.MipRunArgs.kind] = t0:32
			addr_stack @t0, frame.sh
			mem64[stack + frame.args + rt.MipRunArgs.sh] = t0
			addr.near @t0, test_arena
			mem64[stack + frame.args + rt.MipRunArgs.arena] = t0

			addr_stack @a0, frame.args
			addr_stack @a1, frame.rep
			invoke rt.run_mip_entry
			rc_s := r0

			addr.near @a0, s_m0
			movi @a1, s_m0_end - s_m0
			a2:32 = mem32[stack + frame.rep + rt.MipReport.rgba_mip + 0]
			invoke _print_kv_hex
			addr.near @a0, s_m1
			movi @a1, s_m1_end - s_m1
			a2:32 = mem32[stack + frame.rep + rt.MipReport.rgba_mip + 4]
			invoke _print_kv_hex
			addr.near @a0, s_m2
			movi @a1, s_m2_end - s_m2
			a2:32 = mem32[stack + frame.rep + rt.MipReport.rgba_mip + 8]
			invoke _print_kv_hex
			addr.near @a0, s_m3
			movi @a1, s_m3_end - s_m3
			a2:32 = mem32[stack + frame.rep + rt.MipReport.rgba_mip + 12]
			invoke _print_kv_hex
			addr.near @a0, s_m4
			movi @a1, s_m4_end - s_m4
			a2:32 = mem32[stack + frame.rep + rt.MipReport.rgba_mip + 16]
			invoke _print_kv_hex
			addr.near @a0, s_m5
			movi @a1, s_m5_end - s_m5
			a2:32 = mem32[stack + frame.rep + rt.MipReport.rgba_mip + 20]
			invoke _print_kv_hex
			addr.near @a0, s_m6
			movi @a1, s_m6_end - s_m6
			a2:32 = mem32[stack + frame.rep + rt.MipReport.rgba_mip + 24]
			invoke _print_kv_hex
			addr.near @a0, s_tri
			movi @a1, s_tri_end - s_tri
			a2:32 = mem32[stack + frame.rep + rt.MipReport.trilinear]
			invoke _print_kv_hex
			addr.near @a0, s_a1
			movi @a1, s_a1_end - s_a1
			a2:32 = mem32[stack + frame.rep + rt.MipReport.aniso_1x]
			invoke _print_kv_hex
			addr.near @a0, s_a16
			movi @a1, s_a16_end - s_a16
			a2:32 = mem32[stack + frame.rep + rt.MipReport.aniso_16x]
			invoke _print_kv_hex
			addr.near @a0, s_np0
			movi @a1, s_np0_end - s_np0
			a2:32 = mem32[stack + frame.rep + rt.MipReport.npot_mip + 0]
			invoke _print_kv_hex
			addr.near @a0, s_np2
			movi @a1, s_np2_end - s_np2
			a2:32 = mem32[stack + frame.rep + rt.MipReport.npot_mip + 4]
			invoke _print_kv_hex
			addr.near @a0, s_np4
			movi @a1, s_np4_end - s_np4
			a2:32 = mem32[stack + frame.rep + rt.MipReport.npot_mip + 8]
			invoke _print_kv_hex
			addr.near @a0, s_np6
			movi @a1, s_np6_end - s_np6
			a2:32 = mem32[stack + frame.rep + rt.MipReport.npot_mip + 12]
			invoke _print_kv_hex
			addr.near @a0, s_err
			movi @a1, s_err_end - s_err
			a2:32 = mem32[stack + frame.rep + rt.MipReport.err_code]
			invoke _print_kv_dec
			addr.near @a0, s_res
			movi @a1, s_res_end - s_res
			a2:32 = mem32[stack + frame.rep + rt.MipReport.res_alive]
			invoke _print_kv_dec

			a0 := rc_s
			invoke osproc.exit
		end
	end

align 16
if_gpu cpu_x64_avx2
k_mip_vs: emit mip_vs as cpu_x64_avx2
align 16
k_mip_fs: emit mip_fs as cpu_x64_avx2
elseif_gpu cpu_x64_sse2
k_mip_vs: emit mip_vs as cpu_x64_sse2
align 16
k_mip_fs: emit mip_fs as cpu_x64_sse2
elseif_gpu cpu_a64_neon
k_mip_vs: emit mip_vs as cpu_a64_neon
align 16
k_mip_fs: emit mip_fs as cpu_a64_neon
else
k_mip_vs: emit mip_vs as shader_ir
align 16
k_mip_fs: emit mip_fs as shader_ir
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
emit ergo.assets
emit ergo.pack_encode_deps
emit ergo.pack
emit tiles.text
emit rt.text

s_m0:   byte "RGBA_MIP0=0x"
s_m0_end:
s_m1:   byte "RGBA_MIP1=0x"
s_m1_end:
s_m2:   byte "RGBA_MIP2=0x"
s_m2_end:
s_m3:   byte "RGBA_MIP3=0x"
s_m3_end:
s_m4:   byte "RGBA_MIP4=0x"
s_m4_end:
s_m5:   byte "RGBA_MIP5=0x"
s_m5_end:
s_m6:   byte "RGBA_MIP6=0x"
s_m6_end:
s_tri:  byte "TRILINEAR=0x"
s_tri_end:
s_a1:   byte "ANISO_1X=0x"
s_a1_end:
s_a16:  byte "ANISO_16X=0x"
s_a16_end:
s_np0:  byte "NPOT_MIP0=0x"
s_np0_end:
s_np2:  byte "NPOT_MIP2=0x"
s_np2_end:
s_np4:  byte "NPOT_MIP4=0x"
s_np4_end:
s_np6:  byte "NPOT_MIP6=0x"
s_np6_end:
s_err:  byte "ERR_CODE="
s_err_end:
s_res:  byte "RES_ALIVE="
s_res_end:

text_end:

align 4096
test_arena:
bss_end = test_arena + 0x200000
EOF

run_cpu_target() {
	local label="$1"
	local target="$2"
	local gpu="$3"
	local runner="$4"
	echo "=== CPU Backend ($label: $target / $gpu) ==="
	"$SAP" build --target "$target" --gpu "$gpu" "$TMP/mip_cpu_main.asm" -o "$TMP/mip_${label}"
	chmod +x "$TMP/mip_${label}"
	local rc=0
	if [ -n "$runner" ]; then
		"$runner" "$TMP/mip_${label}" || rc=$?
	else
		"$TMP/mip_${label}" || rc=$?
	fi
	if [ "$rc" -ne 0 ]; then
		echo "FAIL: $label returned exit code $rc"
		exit 1
	fi
	echo "PASS: $label multi-mip + trilinear + 16x aniso + NPOT clean!"
}

run_cpu_target "cpu_avx2"  "sysv_x64" "cpu_x64_avx2" ""
run_cpu_target "cpu_sse2"  "sysv_x64" "cpu_x64_sse2" ""
run_cpu_target "cpu_ir"    "sysv_x64" "shader_ir"    ""
if command -v qemu-aarch64 >/dev/null 2>&1; then
	run_cpu_target "cpu_neon" "aapcs64" "cpu_a64_neon" "qemu-aarch64"
fi

if [ -e /dev/dri/renderD128 ]; then
	run_gpu_target "amd_power_low" "bt.POWER_LOW"
	run_gpu_target "amd_power_high" "bt.POWER_HIGH"
else
	echo "SKIP: no /dev/dri/renderD128 present"
fi
