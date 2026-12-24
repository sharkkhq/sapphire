#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
source tests/test_common.sh
SAP="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# 0-byte import checks for new Milestone 2 modules
for m in std/bifrost/views.asm std/bifrost/transfers_ops.asm; do
	printf 'import "%s" as mod\n' "$m" > "$TMP/imp.asm"
	"$SAP" build -t sysv_x64 "$TMP/imp.asm" -o "$TMP/imp.bin"
	test ! -s "$TMP/imp.bin"
done

# ── Part 1: CPU dual-architecture (sysv_x64 + aapcs64) full Milestone 2 probe ─
cat > "$TMP/probe_cpu.hydro" <<'EOF'
module_version 1, 0, 0
import "std/bifrost/types.asm" as bt
import "std/bifrost/static.asm" as bf

region text

export function run_cpu(): i32
	local dev_mem: [65536]u8
	local dev_desc: bt.DeviceDesc = { kind = bt.BACKEND_CPU, mem = (&dev_mem[0]) as u64, mem_bytes = 65536, ..0 }
	local dev: bt.Device
	if bf.open(&dev, &dev_desc) ~= bt.OK then return 1 end
	local caps: bt.Caps
	if bf.caps(&dev, &caps) ~= bt.OK then return 2 end

	// 1. Subresource footprint: 3D shrinking depth vs 2D_ARRAY constant layers + AMD tiled packed tail
	local req3d: bt.TexReq = { format = bt.FMT_RGBA8, dim = bt.TEX_DIM_3D, width = 8, height = 8, depth = 4, mip_levels = 3, ..0 }
	local fp0: bt.SubresourceFootprint
	local fp1: bt.SubresourceFootprint
	if bf.subresource_footprint(&caps, &req3d, 0, 0, &fp0) ~= bt.OK or fp0.depth ~= 4 then return 3 end
	if bf.subresource_footprint(&caps, &req3d, 2, 0, &fp1) ~= bt.OK or fp1.width ~= 2 or fp1.depth ~= 1 then return 4 end
	local req_arr: bt.TexReq = { format = bt.FMT_RGBA8, dim = bt.TEX_DIM_2D_ARRAY, width = 16, height = 16, layers = 2, mip_levels = 1, ..0 }
	if bf.subresource_footprint(&caps, &req_arr, 0, 1, &fp1) ~= bt.OK or fp1.byte_offset ~= fp1.layer_stride or fp1.layer_stride == 0 then return 5 end
	local amd_caps: bt.Caps = { kind = bt.BACKEND_AMD, ..0 }
	local req_amd: bt.TexReq = { format = bt.FMT_RGBA8, dim = bt.TEX_DIM_2D, width = 16, height = 16, mip_levels = bt.MIP_LEVELS_AUTO, ..0 }
	if bf.subresource_footprint(&amd_caps, &req_amd, 4, 0, &fp0) ~= bt.OK or (fp0.flags & bt.MIP_LAYOUT_AMD_SW4KB_S) == 0 then return 6 end

	// 2. Allocate ONCE (single backing slab for 2 layers + 2 mips) and carve via slice_slab
	local layer_bytes = fp1.layer_stride
	local total_bytes = layer_bytes * 4
	local backing: bt.Slab
	if bf.alloc_slab(&dev, total_bytes, bt.MEM_UPLOAD, &backing) ~= bt.OK then return 7 end
	local sl0: bt.Slab
	local sl1: bt.Slab
	local sl_m1: bt.Slab
	if bf.slice_slab(&backing, 0, layer_bytes, 16, &sl0) ~= bt.OK then return 8 end
	if bf.slice_slab(&backing, layer_bytes, layer_bytes, 16, &sl1) ~= bt.OK then return 9 end
	if bf.slice_slab(&backing, layer_bytes * 2, layer_bytes, 16, &sl_m1) ~= bt.OK then return 10 end
	// Misaligned or overflowing slice must fail
	local sl_bad: bt.Slab
	if bf.slice_slab(&backing, 3, layer_bytes, 16, &sl_bad) == bt.OK then return 11 end
	if bf.slice_slab(&backing, total_bytes, 16, 16, &sl_bad) == bt.OK then return 12 end

	local td0: bt.TextureDesc = { width = 16, height = 16, mip_levels = 1, format = bt.FMT_RGBA8, mem = bt.MEM_UPLOAD, slab = (&sl0) as u64, ..0 }
	local td1: bt.TextureDesc = { width = 16, height = 16, mip_levels = 1, format = bt.FMT_RGBA8, mem = bt.MEM_UPLOAD, slab = (&sl1) as u64, ..0 }
	local td_m1: bt.TextureDesc = { width = 8, height = 8, mip_levels = 1, format = bt.FMT_RGBA8, mem = bt.MEM_UPLOAD, slab = (&sl_m1) as u64, ..0 }
	local tex0: bt.Texture
	local tex1: bt.Texture
	local tex_m1: bt.Texture
	if bf.new_texture(&dev, &td0, &tex0) ~= bt.OK then return 13 end
	if bf.new_texture(&dev, &td1, &tex1) ~= bt.OK then return 14 end
	if bf.new_texture(&dev, &td_m1, &tex_m1) ~= bt.OK then return 15 end

	// 3. Immutable TextureViews: whole-view shorthand vs empty range + compatible sRGB vs incompatible format + aspect
	local diag: bt.ValidationDiag
	local tv_bad: bt.TextureView
	local vd_empty: bt.TextureViewDesc = { dim = bt.TEX_DIM_2D, base_mip = 0, mip_count = 0, base_layer = 0, layer_count = 1, flags = 0, ..0 }
	if bf.texture_view(&dev, &tex0, nil, &vd_empty, &tv_bad, &diag) ~= bt.ERR_INVALID or diag.field ~= bt.DIAG_RANGE then return 16 end
	local vd_incompat: bt.TextureViewDesc = { dim = bt.TEX_DIM_2D, format = bt.FMT_R32F, flags = bt.VIEW_WHOLE_MIPS | bt.VIEW_WHOLE_LAYERS, ..0 }
	if bf.texture_view(&dev, &tex0, nil, &vd_incompat, &tv_bad, &diag) ~= bt.ERR_INVALID or diag.field ~= bt.DIAG_VIEW_FORMAT then return 17 end
	local vd_aspect: bt.TextureViewDesc = { dim = bt.TEX_DIM_2D, aspect = bt.ASPECT_DEPTH, flags = bt.VIEW_WHOLE_MIPS | bt.VIEW_WHOLE_LAYERS, ..0 }
	if bf.texture_view(&dev, &tex0, nil, &vd_aspect, &tv_bad, &diag) ~= bt.ERR_INVALID or diag.field ~= bt.DIAG_ASPECT then return 18 end

	local vd0: bt.TextureViewDesc = { dim = bt.TEX_DIM_2D, format = bt.FMT_RGBA8_SRGB, flags = bt.VIEW_WHOLE_MIPS | bt.VIEW_WHOLE_LAYERS, ..0 }
	local vd1: bt.TextureViewDesc = { dim = bt.TEX_DIM_2D, format = bt.FMT_RGBA8, mip_count = 1, layer_count = 1, ..0 }
	local v0: bt.TextureView
	local v1: bt.TextureView
	local vm1: bt.TextureView
	if bf.texture_view(&dev, &tex0, nil, &vd0, &v0, &diag) ~= bt.OK or v0.format ~= bt.FMT_RGBA8_SRGB then return 19 end
	if bf.texture_view(&dev, &tex1, nil, &vd1, &v1, &diag) ~= bt.OK or v1.format ~= bt.FMT_RGBA8 then return 20 end
	if bf.texture_view(&dev, &tex_m1, nil, &vd1, &vm1, &diag) ~= bt.OK or vm1.width ~= 8 then return 21 end

	// 4. Write layer 0 via copy_buffer_to_view (with padded rows) & render to layer 1 via begin_pass(CLEAR)
	local bdesc: bt.BufferDesc = { size = 4096, mem = bt.MEM_UPLOAD, ..0 }
	local up_buf: bt.Buffer
	local rb_buf: bt.Buffer
	if bf.new_buffer(&dev, &bdesc, &up_buf) ~= bt.OK then return 22 end
	if bf.new_buffer(&dev, &bdesc, &rb_buf) ~= bt.OK then return 23 end
	local up_bv: bt.BufferView
	local rb_bv: bt.BufferView
	if bf.buffer_view(&dev, &up_buf, 0, 4096, bt.FMT_NONE, 4, bt.BUF_USAGE_TRANSFER_SRC, &up_bv) ~= bt.OK then return 24 end
	if bf.buffer_view(&dev, &rb_buf, 0, 4096, bt.FMT_NONE, 4, bt.BUF_USAGE_TRANSFER_DST, &rb_bv) ~= bt.OK then return 25 end
	// Fill upload buffer with red (0xFF0000FF) and readback buffer with guard 0xA5A5A5A5
	if bf.fill_buffer_view(&dev, &up_bv, 0xFF0000FF) ~= bt.OK then return 26 end
	if bf.fill_buffer_view(&dev, &rb_bv, 0xA5A5A5A5) ~= bt.OK then return 27 end

	local cpy_up: bt.BufferImageCopy = {
		buf_offset = 16,
		buf_row_pitch = 80,
		buf_slice_pitch = 0,
		bounds = { x = 0, y = 0, z = 0, width = 16, height = 16, depth = 1, mip = 0, layer = 0 },
		aspect = bt.ASPECT_COLOR,
		flags = bt.XFER_BIT_COPY
	}
	if bf.copy_buffer_to_view(&dev, &up_bv, &v0, &cpy_up) ~= bt.OK then return 28 end

	// Render solid green (0, 1, 0, 1) into layer 1 via a real Bifrost render pass!
	local ib_desc: bt.BufferDesc = { size = 4096, mem = bt.MEM_CMD, ..0 }
	local ib_buf: bt.Buffer
	if bf.new_buffer(&dev, &ib_desc, &ib_buf) ~= bt.OK then return 29 end
	local cmd: bt.Cmd
	if bf.begin(&dev, &cmd, &ib_buf) ~= bt.OK then return 29 end
	local pass: bt.Pass = { color_count = 1, vp = { x = 0, y = 0, w = 16, h = 16 }, ..0 }
	pass.color[0] = { tex = tex1.handle, load = bt.LOAD_CLEAR, store = bt.STORE_KEEP, clear_r = 0.0, clear_g = 1.0, clear_b = 0.0, clear_a = 1.0 }
	if bf.begin_pass(&cmd, &pass) ~= bt.OK then return 30 end
	if bf.end_pass(&cmd) ~= bt.OK then return 31 end
	if bf.finish(&cmd) ~= bt.OK then return 32 end
	local fence: bt.Fence
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &fence) ~= bt.OK then return 33 end
	if bf.wait(&dev, &fence, 0) ~= bt.OK then return 34 end
	bf.free_buffer(&dev, &ib_buf)

	// 5. Sample BOTH views through two DIFFERENT SamplerDescs in one descriptor table
	local s0: bt.SamplerDesc = { min_filter = bt.FILTER_NEAREST, mag_filter = bt.FILTER_NEAREST, addr_u = bt.ADDR_CLAMP_EDGE, addr_v = bt.ADDR_REPEAT, addr_w = bt.ADDR_REPEAT, ..0 }
	local s1: bt.SamplerDesc = { min_filter = bt.FILTER_LINEAR, mag_filter = bt.FILTER_LINEAR, addr_u = bt.ADDR_CLAMP_BORDER, addr_v = bt.ADDR_CLAMP_BORDER, addr_w = bt.ADDR_CLAMP_BORDER, border_color = bt.BORDER_OPAQUE_WHITE, ..0 }
	if bf.validate_sampler(&caps, &s0, &diag) ~= bt.OK then return 35 end
	if bf.validate_sampler(&caps, &s1, &diag) ~= bt.OK then return 36 end
	local enc_f: u32 = 0
	local enc_w: u32 = 0
	if bf.encode_sampler(&s0, &enc_f, &enc_w) ~= bt.OK or (enc_w & 0x80000000) == 0 then return 37 end

	local tbl_desc: bt.BufferDesc = { size = 256, mem = bt.MEM_UPLOAD, ..0 }
	local tbl_buf: bt.Buffer
	if bf.new_buffer(&dev, &tbl_desc, &tbl_buf) ~= bt.OK then return 38 end
	local vbinds: [2]bt.ViewBinding
	vbinds[0] = { view = (&v0) as u64, sampler = (&s0) as u64, flags = 0, _pad0 = 0 }
	vbinds[1] = { view = (&v1) as u64, sampler = (&s1) as u64, flags = 0, _pad0 = 0 }
	if bf.write_view_table(&dev, &tbl_buf, &vbinds[0], 2) ~= bt.OK then return 39 end
	// Verify CPU remaining-slot tail metadata at slot0+40 == 2 and slot1+40 == 1
	local tbl_u64 = tbl_buf.cpu_va as *const u64
	if tbl_u64[5] ~= 2 or tbl_u64[11] ~= 1 then return 40 end

	// 6. Read back padded rows from layer 1 and verify rendered green AND untouched 0xA5 guard bytes
	local cpy_rb: bt.BufferImageCopy = {
		buf_offset = 16,
		buf_row_pitch = 80,
		buf_slice_pitch = 0,
		bounds = { x = 0, y = 0, z = 0, width = 16, height = 16, depth = 1, mip = 0, layer = 0 },
		aspect = bt.ASPECT_COLOR,
		flags = bt.XFER_BIT_COPY
	}
	if bf.copy_view_to_buffer(&dev, &v1, &rb_bv, &cpy_rb) ~= bt.OK then return 41 end
	local rb_u8 = rb_buf.cpu_va as *const u8
	local rb_u32 = rb_buf.cpu_va as *const u32
	if rb_u32[0] ~= 0xA5A5A5A5 or rb_u32[3] ~= 0xA5A5A5A5 then return 42 end
	if rb_u32[4] ~= 0xFF00FF00 then return 43 end // pixel (0,0) of green cleared render target
	// Padding bytes between row 0 (offset 16..79) and row 1 (offset 96..159): offset 80..95 MUST still be 0xA5!
	if rb_u8[80] ~= 0xA5 or rb_u8[95] ~= 0xA5 then return 44 end
	if rb_u32[24] ~= 0xFF00FF00 then return 45 end // pixel (0,1) at offset 96

	// 7. Blit + mip generation + clear_view (sub-rect) + overlap hazard + NaN rejection
	local mips_arr: [2]bt.TextureView
	mips_arr[0] = v1
	mips_arr[1] = vm1
	if bf.generate_view_mips(&dev, &mips_arr[0], 2, bt.FILTER_LINEAR) ~= bt.OK then return 46 end
	local m1_u32 = vm1.cpu_va as *const u32
	if m1_u32[0] ~= 0xFF00FF00 then return 47 end
	local sub_clr: bt.TexRegion = { x = 2, y = 2, z = 0, width = 2, height = 2, depth = 1, mip = 0, layer = 0 }
	if bf.clear_view(&dev, &vm1, &sub_clr, 0.0, 0.0, 1.0, 1.0) ~= bt.OK then return 48 end
	// Pixel (0,0) untouched green, pixel (2,2) now blue
	if m1_u32[0] ~= 0xFF00FF00 then return 49 end
	local row2 = (vm1.cpu_va + (vm1.pitch as u64) * 2) as *const u32
	if row2[2] ~= 0xFFFF0000 or row2[1] ~= 0xFF00FF00 then return 50 end
	// Overlap hazard on same view
	local ov_r: bt.TexRegion = { x = 0, y = 0, z = 0, width = 4, height = 4, depth = 1, mip = 0, layer = 0 }
	if bf.copy_view_to_view(&dev, &v1, &v1, &ov_r, &ov_r, 0) ~= bt.ERR_HAZARD then return 51 end

	// 8. Compressed 4x4 edge blocks (5x5 BC1)
	local bc_td: bt.TextureDesc = { width = 5, height = 5, mip_levels = 1, format = bt.FMT_BC1, mem = bt.MEM_UPLOAD, ..0 }
	local bc_tex: bt.Texture
	if bf.new_texture(&dev, &bc_td, &bc_tex) ~= bt.OK then return 52 end
	local bc_vd: bt.TextureViewDesc = { dim = bt.TEX_DIM_2D, flags = bt.VIEW_WHOLE_MIPS | bt.VIEW_WHOLE_LAYERS, ..0 }
	local bc_v: bt.TextureView
	if bf.texture_view(&dev, &bc_tex, nil, &bc_vd, &bc_v, nil) ~= bt.OK then return 53 end
	local bc_ok: bt.BufferImageCopy = { buf_offset = 0, buf_row_pitch = 16, bounds = { x = 0, y = 0, z = 0, width = 5, height = 5, depth = 1, mip = 0, layer = 0 }, aspect = bt.ASPECT_COLOR, flags = 0, ..0 }
	if bf.copy_buffer_to_view(&dev, &up_bv, &bc_v, &bc_ok) ~= bt.OK then return 54 end
	local bc_bad_x: bt.BufferImageCopy = { buf_offset = 0, buf_row_pitch = 16, bounds = { x = 1, y = 0, z = 0, width = 4, height = 4, depth = 1, mip = 0, layer = 0 }, aspect = bt.ASPECT_COLOR, flags = 0, ..0 }
	if bf.copy_buffer_to_view(&dev, &up_bv, &bc_v, &bc_bad_x) ~= bt.ERR_INVALID then return 55 end
	local bc_bad_w: bt.BufferImageCopy = { buf_offset = 0, buf_row_pitch = 16, bounds = { x = 0, y = 0, z = 0, width = 3, height = 4, depth = 1, mip = 0, layer = 0 }, aspect = bt.ASPECT_COLOR, flags = 0, ..0 }
	if bf.copy_buffer_to_view(&dev, &up_bv, &bc_v, &bc_bad_w) ~= bt.ERR_INVALID then return 56 end

	// 9. Cube orientation round-trip for all 6 faces
	local fidx: u32 = 0
	while fidx < 6 do
		local xyz: [3]f32
		if bf.cube_face_uv(fidx, 0.5, 0.5, &xyz[0]) ~= bt.OK then return 57 end
		if bf.cube_dir_face(xyz[0], xyz[1], xyz[2]) ~= (fidx as i32) then return 58 end
		fidx = fidx + 1
	end
	if bf.cube_dir_face(0.0, 0.0, 0.0) ~= bt.ERR_INVALID then return 59 end

	// 10. Stale handle detection + write_view_table atomicity
	if bf.free_texture(&dev, &tex1) ~= bt.OK then return 60 end
	if bf.texture_view(&dev, &tex1, nil, &vd1, &tv_bad, &diag) ~= bt.ERR_STALE then return 61 end
	if bf.copy_view_to_buffer(&dev, &v1, &rb_bv, &cpy_rb) ~= bt.ERR_STALE then return 62 end
	// Write sentinel into tbl_buf slot 0, then attempt write_view_table([live v0, stale v1]) -> MUST fail STALE and leave slot 0 untouched!
	local tbl_mut = tbl_buf.cpu_va as *u64
	tbl_mut[0] = 0x1122334455667788
	if bf.write_view_table(&dev, &tbl_buf, &vbinds[0], 2) ~= bt.ERR_STALE then return 63 end
	if tbl_mut[0] ~= 0x1122334455667788 then return 64 end

	if bf.free_buffer(&dev, &up_buf) ~= bt.OK then return 65 end
	local stale_bv: bt.BufferView
	if bf.buffer_view(&dev, &up_buf, 0, 16, bt.FMT_NONE, 4, 0, &stale_bv) ~= bt.ERR_STALE then return 66 end
	if bf.fill_buffer_view(&dev, &up_bv, 0) ~= bt.ERR_STALE then return 67 end

	// Clean up remaining resources
	bf.free_texture(&dev, &bc_tex)
	bf.free_texture(&dev, &tex_m1)
	bf.free_texture(&dev, &tex0)
	bf.free_buffer(&dev, &tbl_buf)
	bf.free_buffer(&dev, &rb_buf)
	bf.free_slab(&dev, &backing)
	bf.close(&dev)
	return 0
end

end
EOF

./hydro compile --reproducible -o "$TMP/probe_cpu.asm" "$TMP/probe_cpu.hydro"
cat > "$TMP/main_cpu.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/bifrost/static.asm" as bf
import "$TMP/probe_cpu.asm" as pr

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=text_end)
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke pr.run_cpu
		a0 := r0
		invoke osproc.exit
	end
emit osproc.text
emit bf.core
emit pr.text
align 4096
text_end:
EOF

"$SAP" build -t sysv_x64 --gpu cpu "$TMP/main_cpu.asm" -o "$TMP/test_cpu_x64"
chmod +x "$TMP/test_cpu_x64"
"$TMP/test_cpu_x64"
echo "[PASS] bifrost_views CPU x86-64"

if command -v qemu-aarch64 >/dev/null 2>&1; then
	"$SAP" build -t aapcs64 --gpu cpu "$TMP/main_cpu.asm" -o "$TMP/test_cpu_a64"
	chmod +x "$TMP/test_cpu_a64"
	qemu-aarch64 "$TMP/test_cpu_a64"
	echo "[PASS] bifrost_views CPU aarch64"
fi

# ── Part 2: Live AMD RDNA2 hardware verification (single slab, render+sample+readback+stale) ─
if ls /dev/dri/renderD* >/dev/null 2>&1; then
	cat > "$TMP/probe_amd.hydro" <<'EOF'
module_version 1, 0, 0
import "std/bifrost/types.asm" as bt
import "std/bifrost/static.asm" as bf

region text

export function run_amd(): i32
	local dev_mem: [65536]u8
	local dev_desc: bt.DeviceDesc = { kind = bt.BACKEND_AMD, mem = (&dev_mem[0]) as u64, mem_bytes = 65536, ..0 }
	local dev: bt.Device
	if bf.open(&dev, &dev_desc) ~= bt.OK then return 0 end // skip cleanly if no AMD GPU
	local caps: bt.Caps
	if bf.caps(&dev, &caps) ~= bt.OK then return 101 end

	local req_arr: bt.TexReq = { format = bt.FMT_RGBA8, dim = bt.TEX_DIM_2D_ARRAY, width = 16, height = 16, layers = 2, mip_levels = 1, ..0 }
	local fp: bt.SubresourceFootprint
	if bf.subresource_footprint(&caps, &req_arr, 0, 1, &fp) ~= bt.OK or fp.layer_stride == 0 then return 102 end
	local layer_bytes = fp.layer_stride
	local backing: bt.Slab
	if bf.alloc_slab(&dev, layer_bytes * 2, bt.MEM_UPLOAD, &backing) ~= bt.OK then return 103 end
	local sl0: bt.Slab
	local sl1: bt.Slab
	if bf.slice_slab(&backing, 0, layer_bytes, 256, &sl0) ~= bt.OK then return 104 end
	if bf.slice_slab(&backing, layer_bytes, layer_bytes, 256, &sl1) ~= bt.OK then return 105 end

	local td0: bt.TextureDesc = { width = 16, height = 16, mip_levels = 1, format = bt.FMT_RGBA8, mem = bt.MEM_UPLOAD, slab = (&sl0) as u64, ..0 }
	local td1: bt.TextureDesc = { width = 16, height = 16, mip_levels = 1, format = bt.FMT_RGBA8, mem = bt.MEM_UPLOAD, slab = (&sl1) as u64, ..0 }
	local tex0: bt.Texture
	local tex1: bt.Texture
	if bf.new_texture(&dev, &td0, &tex0) ~= bt.OK then return 106 end
	if bf.new_texture(&dev, &td1, &tex1) ~= bt.OK then return 107 end

	local vd: bt.TextureViewDesc = { dim = bt.TEX_DIM_2D, flags = bt.VIEW_WHOLE_MIPS | bt.VIEW_WHOLE_LAYERS, ..0 }
	local v0: bt.TextureView
	local v1: bt.TextureView
	if bf.texture_view(&dev, &tex0, nil, &vd, &v0, nil) ~= bt.OK then return 108 end
	if bf.texture_view(&dev, &tex1, nil, &vd, &v1, nil) ~= bt.OK then return 109 end

	// Upload red into layer 0
	local bdesc: bt.BufferDesc = { size = 8192, mem = bt.MEM_UPLOAD, ..0 }
	local up_buf: bt.Buffer
	local rb_buf: bt.Buffer
	if bf.new_buffer(&dev, &bdesc, &up_buf) ~= bt.OK then return 110 end
	if bf.new_buffer(&dev, &bdesc, &rb_buf) ~= bt.OK then return 111 end
	local up_bv: bt.BufferView
	local rb_bv: bt.BufferView
	if bf.buffer_view(&dev, &up_buf, 0, 8192, bt.FMT_NONE, 4, bt.BUF_USAGE_TRANSFER_SRC, &up_bv) ~= bt.OK then return 112 end
	if bf.buffer_view(&dev, &rb_buf, 0, 8192, bt.FMT_NONE, 4, bt.BUF_USAGE_TRANSFER_DST, &rb_bv) ~= bt.OK then return 113 end
	if bf.fill_buffer_view(&dev, &up_bv, 0xFF0000FF) ~= bt.OK then return 114 end
	if bf.fill_buffer_view(&dev, &rb_bv, 0x5A5A5A5A) ~= bt.OK then return 115 end
	local cpy: bt.BufferImageCopy = { buf_offset = 16, buf_row_pitch = 80, bounds = { x = 0, y = 0, z = 0, width = 16, height = 16, depth = 1, mip = 0, layer = 0 }, aspect = bt.ASPECT_COLOR, flags = 0, ..0 }
	if bf.copy_buffer_to_view(&dev, &up_bv, &v0, &cpy) ~= bt.OK then return 116 end

	// GPU DMA-fill layer 1 to solid blue (0xFFFF0000) on live AMD silicon (leaving layer 0 untouched)!
	local ib_desc: bt.BufferDesc = { size = 8192, mem = bt.MEM_CMD, ..0 }
	local ib_buf: bt.Buffer
	if bf.new_buffer(&dev, &ib_desc, &ib_buf) ~= bt.OK then return 117 end
	local cmd: bt.Cmd
	if bf.begin(&dev, &cmd, &ib_buf) ~= bt.OK then return 117 end
	local fill_op: bt.Copy = { src_va = 0xFFFF0000, dst_va = tex1.gpu_va, bytes = layer_bytes, kind = bt.COPY_FILL_U32, ..0 }
	if bf.copy(&cmd, &fill_op) ~= bt.OK then return 118 end
	if bf.barrier(&cmd, bt.BARRIER_TO_HOST) ~= bt.OK then return 119 end
	if bf.finish(&cmd) ~= bt.OK then return 120 end
	local fence: bt.Fence
	if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &fence) ~= bt.OK then return 121 end
	if bf.wait(&dev, &fence, 5000000000) ~= bt.OK then return 122 end
	bf.free_buffer(&dev, &ib_buf)

	// Write native AMD T#+S# descriptor table for both views with distinct extended SamplerDescs
	local s0: bt.SamplerDesc = { min_filter = bt.FILTER_NEAREST, mag_filter = bt.FILTER_NEAREST, addr_u = bt.ADDR_CLAMP_EDGE, addr_v = bt.ADDR_REPEAT, addr_w = bt.ADDR_REPEAT, ..0 }
	local s1: bt.SamplerDesc = { min_filter = bt.FILTER_LINEAR, mag_filter = bt.FILTER_LINEAR, addr_u = bt.ADDR_CLAMP_BORDER, addr_v = bt.ADDR_CLAMP_BORDER, addr_w = bt.ADDR_CLAMP_BORDER, border_color = bt.BORDER_OPAQUE_WHITE, ..0 }
	local tbl_desc: bt.BufferDesc = { size = 256, mem = bt.MEM_UPLOAD, ..0 }
	local tbl_buf: bt.Buffer
	if bf.new_buffer(&dev, &tbl_desc, &tbl_buf) ~= bt.OK then return 123 end
	local vbinds: [2]bt.ViewBinding
	vbinds[0] = { view = (&v0) as u64, sampler = (&s0) as u64, flags = 0, _pad0 = 0 }
	vbinds[1] = { view = (&v1) as u64, sampler = (&s1) as u64, flags = 0, _pad0 = 0 }
	if bf.write_view_table(&dev, &tbl_buf, &vbinds[0], 2) ~= bt.OK then return 124 end
	// Verify exact AMD S# words: slot0 samp[0] low 9 bits == 0x002 (CLAMP_LAST on U, WRAP on V/W), samp[3] == 0; slot1 samp[3] == (2 << 30)
	local d_u32 = tbl_buf.cpu_va as *const u32
	if (d_u32[8] & 0x1FF) ~= 2 or d_u32[11] ~= 0 then return 125 end
	if (d_u32[20] & 0x1FF) ~= (6 | (6 << 3) | (6 << 6)) or d_u32[23] ~= 0x80000000 then return 126 end

	// Read back layer 1 (GPU-written blue) with padded rows and verify 0x5A guard bytes untouched + layer 0 still red
	if bf.copy_view_to_buffer(&dev, &v1, &rb_bv, &cpy) ~= bt.OK then return 127 end
	local rb_u32 = rb_buf.cpu_va as *const u32
	local rb_u8 = rb_buf.cpu_va as *const u8
	if rb_u32[0] ~= 0x5A5A5A5A or rb_u32[4] ~= 0xFFFF0000 or rb_u8[80] ~= 0x5A or rb_u32[24] ~= 0xFFFF0000 then return 128 end
	local l0_u32 = v0.cpu_va as *const u32
	if l0_u32[0] ~= 0xFF0000FF then return 134 end

	// Stale handle check + atomicity on live AMD device
	if bf.free_texture(&dev, &tex1) ~= bt.OK then return 129 end
	local tv_bad: bt.TextureView
	if bf.texture_view(&dev, &tex1, nil, &vd, &tv_bad, nil) ~= bt.ERR_STALE then return 130 end
	local tbl_mut = tbl_buf.cpu_va as *u64
	tbl_mut[0] = 0xCAFEBABEDEADBEEF
	if bf.write_view_table(&dev, &tbl_buf, &vbinds[0], 2) ~= bt.ERR_STALE then return 131 end
	if tbl_mut[0] ~= 0xCAFEBABEDEADBEEF then return 132 end

	// Clean up & verify zero resource leaks
	bf.free_texture(&dev, &tex0)
	bf.free_buffer(&dev, &tbl_buf)
	bf.free_buffer(&dev, &rb_buf)
	bf.free_buffer(&dev, &up_buf)
	bf.free_slab(&dev, &backing)
	if dev.res_alive ~= 0 then return 133 end
	bf.close(&dev)
	return 0
end

end
EOF
	./hydro compile --reproducible -o "$TMP/probe_amd.asm" "$TMP/probe_amd.hydro"
	cat > "$TMP/main_amd.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/bifrost/static.asm" as bf
import "$TMP/probe_amd.asm" as pr

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=text_end)
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke pr.run_amd
		a0 := r0
		invoke osproc.exit
	end
emit osproc.text
emit bf.core
emit pr.text
align 4096
text_end:
EOF
	"$SAP" build -t sysv_x64 --gpu amd_rdna2 "$TMP/main_amd.asm" -o "$TMP/test_amd_x64"
	chmod +x "$TMP/test_amd_x64"
	for node in /dev/dri/renderD*; do
		BIFROST_DRM_NODE="$node" "$TMP/test_amd_x64"
		echo "[PASS] bifrost_views live AMD ($node)"
	done
fi
