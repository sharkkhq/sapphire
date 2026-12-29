#!/usr/bin/env bash
# tests/test_bifrost_ui_bundle.sh — Issue #376: Typed Hydro multi-ISA UI shader bundles
# Verifies:
#   1. 0-byte import on all 6 ABIs and Layer 1 freestanding boundary for
#      std/bifrost/ui2d_shaders.hydro and std/bifrost/ui2d_bundle.hydro.
#   2. 6-ABI contract, pin-safe, lint, and fmt proofs on both modules.
#   3. Typed Hydro BundleWriter construction (deriving ProgramEntry capacity from selected
#      ENTRY_* flags rather than hardcoding counts), entry kinds/lengths/alignment/overflow
#      validation, and core.resolve_program backend selection (SSE2, AVX2, NEON, AMD RDNA2/3,
#      Adreno A7xx, Apple MSL, and ShaderIR fallback).
#   4. Real Bifrost CPU rendering byte-for-byte parity across ShaderIR fallback, SSE2, AVX2,
#      and ARM64 NEON (QEMU AArch64).
#   5. Guarded live AMD RDNA2 hardware execution (Radeon 610M renderD129, POWER_LOW +
#      DEV_FLAG_VALIDATE_PM4 | DEV_FLAG_REQUIRE_GFX) with numerical comparison vs CPU reference.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_bifrost_ui_bundle.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & Layer 1 Freestanding Boundary ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/bifrost/ui2d_shaders.hydro" as uish
import "std/bifrost/ui2d_bundle.hydro" as uib
EOF
for tgt in sysv_x64 aapcs64 win64_x64 win64_a64 darwin_x64 darwin_a64; do
	"$SAP" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
	sz="$(wc -c < "$TMP/imp_${tgt}.bin")"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: importing ui2d_shaders/ui2d_bundle emitted $sz bytes on $tgt"
		exit 1
	fi
done
if grep -nE '(os/linux|abi/linux|syscall|\bsvc\b)' "$ROOT/std/bifrost/ui2d_shaders.hydro" "$ROOT/std/bifrost/ui2d_bundle.hydro"; then
	echo "FAIL: ui2d_shaders.hydro and ui2d_bundle.hydro must remain Layer 1 freestanding"
	exit 1
fi
echo "PASS: 0-byte import across all 6 ABIs and freestanding boundary verified."

echo "=== 2. 6-ABI Contract, Pin-Safe, Lint & Fmt Proofs ==="
"$SAP" check \
	--target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt \
	"$ROOT/std/bifrost/ui2d_shaders.hydro"
"$SAP" check \
	--target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt \
	"$ROOT/std/bifrost/ui2d_bundle.hydro"
echo "PASS: 6-ABI contract/pin-safe/lint/fmt proofs clean."

echo "=== 3. Typed Hydro Multi-ISA Bundle Validation, Selection & CPU Parity ==="
cat > "$TMP/bundle_runner.hydro" <<'EOF'
module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/core.asm" as core
import "std/bifrost/ui2d.hydro" as ui2d
import "std/bifrost/ui2d_shaders.hydro" as uish
import "std/bifrost/ui2d_bundle.hydro" as uib
import "std/os/time.asm" as ostime

const FB_W: u32 = 64
const FB_H: u32 = 64

export struct RenderArgs
	backend_kind: u32
	power:        u32
	dev_flags:    u32
	mapping_scene: u32
	vs_prog:      *const bt.Program
	fs_prog:      *const bt.Program
	arena_ptr:    u64
	arena_bytes:  u64
	out_rgba:     *u8
	metrics:      *u64
end

region text
	function handle_u64(h: *const bt.Handle): u64
		return ((h.gen as u64) << 32) | (h.id as u64)
	end

	function push_selected_vs(w: *uib.BundleWriter, mask: u32): i32
		local b: uish.UiShaderBlob
		if (mask & uib.ENTRY_AMD_RDNA2) ~= 0 then
			uish.vs_blob_amd_rdna2(&b)
			local rc = uib.writer_push_native(w, bt.ISA_AMD_RDNA2, &b)
			if rc ~= bt.OK then return rc end
		end
		if (mask & uib.ENTRY_AMD_RDNA3) ~= 0 then
			uish.vs_blob_amd_rdna3(&b)
			local rc = uib.writer_push_native(w, bt.ISA_AMD_RDNA3, &b)
			if rc ~= bt.OK then return rc end
		end
		if (mask & uib.ENTRY_ADRENO_A7XX) ~= 0 then
			uish.vs_blob_adreno_a7xx(&b)
			local rc = uib.writer_push_native(w, bt.ISA_ADRENO_A7XX, &b)
			if rc ~= bt.OK then return rc end
		end
		if (mask & uib.ENTRY_APPLE_MSL) ~= 0 then
			uish.vs_blob_apple_msl(&b)
			local rc = uib.writer_push_native(w, bt.ISA_APPLE_MSL, &b)
			if rc ~= bt.OK then return rc end
		end
		if (mask & uib.ENTRY_SHADER_IR) ~= 0 then
			uish.vs_blob_ir(&b)
			local rc = uib.writer_push_ir(w, &b, uib.STAGE_VERTEX)
			if rc ~= bt.OK then return rc end
		end
		return bt.OK
	end

	function push_selected_fs(w: *uib.BundleWriter, mask: u32): i32
		local b: uish.UiShaderBlob
		if (mask & uib.ENTRY_AMD_RDNA2) ~= 0 then
			uish.fs_blob_amd_rdna2(&b)
			local rc = uib.writer_push_native(w, bt.ISA_AMD_RDNA2, &b)
			if rc ~= bt.OK then return rc end
		end
		if (mask & uib.ENTRY_AMD_RDNA3) ~= 0 then
			uish.fs_blob_amd_rdna3(&b)
			local rc = uib.writer_push_native(w, bt.ISA_AMD_RDNA3, &b)
			if rc ~= bt.OK then return rc end
		end
		if (mask & uib.ENTRY_ADRENO_A7XX) ~= 0 then
			uish.fs_blob_adreno_a7xx(&b)
			local rc = uib.writer_push_native(w, bt.ISA_ADRENO_A7XX, &b)
			if rc ~= bt.OK then return rc end
		end
		if (mask & uib.ENTRY_APPLE_MSL) ~= 0 then
			uish.fs_blob_apple_msl(&b)
			local rc = uib.writer_push_native(w, bt.ISA_APPLE_MSL, &b)
			if rc ~= bt.OK then return rc end
		end
		if (mask & uib.ENTRY_SHADER_IR) ~= 0 then
			uish.fs_blob_ir(&b)
			local rc = uib.writer_push_ir(w, &b, uib.STAGE_FRAGMENT)
			if rc ~= bt.OK then return rc end
		end
		return bt.OK
	end

	// Validate BundleWriter error handling, entry kinds/lengths/alignment, and core.resolve_program.
	export function verify_bundle_metadata(): i32
		local bad_w: uib.BundleWriter
		local one_entry: [1]bt.ProgramEntry
		local bad_blob: uish.UiShaderBlob
		local out_p: bt.Program

		uib.writer_init(&bad_w, &one_entry[0], 1)
		// Empty finish rejected
		if uib.writer_finish(&bad_w, &out_p) ~= bt.ERR_INVALID then return -101 end
		// Zero ptr/len rejected
		bad_blob.code_ptr = 0; bad_blob.code_bytes = 16; bad_blob.full_regs = 0; bad_blob.const_vec4s = 0
		if uib.writer_push_native(&bad_w, bt.ISA_AMD_RDNA2, &bad_blob) ~= bt.ERR_INVALID then return -102 end
		// Misaligned AMD RDNA2 (requires 256B) rejected
		bad_blob.code_ptr = 0x1010; bad_blob.code_bytes = 64
		if uib.writer_push_native(&bad_w, bt.ISA_AMD_RDNA2, &bad_blob) ~= bt.ERR_INVALID then return -103 end
		// Misaligned Adreno A7xx (requires 128B) rejected
		bad_blob.code_ptr = 0x1040; bad_blob.code_bytes = 64
		if uib.writer_push_native(&bad_w, bt.ISA_ADRENO_A7XX, &bad_blob) ~= bt.ERR_INVALID then return -104 end
		// Non-8B ShaderIR length rejected
		bad_blob.code_ptr = 0x1000; bad_blob.code_bytes = 12
		if uib.writer_push_ir(&bad_w, &bad_blob, uib.STAGE_VERTEX) ~= bt.ERR_INVALID then return -105 end
		// Valid IR push succeeds, second push overflows cap=1
		bad_blob.code_ptr = 0x1000; bad_blob.code_bytes = 16
		if uib.writer_push_ir(&bad_w, &bad_blob, uib.STAGE_VERTEX) ~= bt.OK then return -106 end
		if uib.writer_push_ir(&bad_w, &bad_blob, uib.STAGE_VERTEX) ~= bt.ERR_OVERFLOW then return -107 end

		// Multi-ISA GPU + ShaderIR bundle derived from mask (zero hardcoded counts)
		local gpu_mask: u32 = uib.ENTRY_AMD_RDNA2 | uib.ENTRY_AMD_RDNA3 | uib.ENTRY_ADRENO_A7XX | uib.ENTRY_APPLE_MSL | uib.ENTRY_SHADER_IR
		local expected_n: usize = uib.entry_count(gpu_mask)
		if expected_n ~= 5 then return -108 end
		local vs_entries: [8]bt.ProgramEntry
		local fs_entries: [8]bt.ProgramEntry
		local wvs: uib.BundleWriter
		local wfs: uib.BundleWriter
		uib.writer_init(&wvs, &vs_entries[0], expected_n)
		uib.writer_init(&wfs, &fs_entries[0], expected_n)
		if push_selected_vs(&wvs, gpu_mask) ~= bt.OK then return -109 end
		if push_selected_fs(&wfs, gpu_mask) ~= bt.OK then return -110 end
		if wvs.count ~= expected_n or wfs.count ~= expected_n then return -111 end

		local vs_prog: bt.Program
		local fs_prog: bt.Program
		if uib.writer_finish(&wvs, &vs_prog) ~= bt.OK then return -112 end
		if uib.writer_finish(&wfs, &fs_prog) ~= bt.OK then return -113 end
		if vs_prog.kind ~= bt.PROG_BUNDLE or vs_prog.code_bytes ~= expected_n as u64 then return -114 end

		// Verify every entry's kind, non-zero length, and ISA alignment
		for i in 0 as usize ..< expected_n do
			local e = &vs_entries[i]
			if e.prog.code_ptr == 0 or e.prog.code_bytes == 0 then return -115 end
			local areq = uib.required_alignment(e.isa_id)
			if (e.prog.code_ptr & (areq - 1)) ~= 0 then return -116 end
			if e.isa_id == bt.ISA_SHADER_IR then
				if e.prog.kind ~= bt.PROG_SHADER_IR then return -117 end
				if (e.prog.code_bytes & 7) ~= 0 then return -118 end
			else
				if e.prog.kind ~= bt.PROG_NATIVE then return -119 end
			end
		end

		// Verify core.resolve_program picks exact GPU ISA or falls back to SHADER_IR
		local r_rdna2 = core.resolve_program(&vs_prog, bt.ISA_AMD_RDNA2, 0)
		if r_rdna2 == nil or r_rdna2.isa_id ~= bt.ISA_AMD_RDNA2 or r_rdna2.kind ~= bt.PROG_NATIVE then return -120 end
		local r_rdna3 = core.resolve_program(&vs_prog, bt.ISA_AMD_RDNA3, 0)
		if r_rdna3 == nil or r_rdna3.isa_id ~= bt.ISA_AMD_RDNA3 then return -121 end
		local r_adreno = core.resolve_program(&vs_prog, bt.ISA_ADRENO_A7XX, 0)
		if r_adreno == nil or r_adreno.isa_id ~= bt.ISA_ADRENO_A7XX then return -122 end
		local r_msl = core.resolve_program(&vs_prog, bt.ISA_APPLE_MSL, 0)
		if r_msl == nil or r_msl.isa_id ~= bt.ISA_APPLE_MSL then return -123 end
		// Absent ISA (NVIDIA SM80) must fall back to SHADER_IR
		local r_fb = core.resolve_program(&vs_prog, bt.ISA_NVIDIA_SM80, 0)
		if r_fb == nil or r_fb.isa_id ~= bt.ISA_SHADER_IR or r_fb.kind ~= bt.PROG_SHADER_IR then return -124 end
		return bt.OK
	end

	function verify_copy(dev: *bt.Device, cmd_ib: *const bt.Buffer): i32
		local desc: bt.BufferDesc = { size = 256, mem = bt.MEM_UPLOAD | bt.MEM_COHERENT, align = 16, ..0 }
		local buf: bt.Buffer
		local rc = bf.new_buffer(dev, &desc, &buf)
		if rc ~= bt.OK then return -220 end
		local p = buf.cpu_va as *u32
		for i in 0 as usize ..< 8 do p[i] = 0x76543210 end
		local cmd: bt.Cmd; local copy: bt.Copy = { src_va = 0xa1b2c3d4, dst_va = buf.gpu_va, bytes = 19, kind = bt.CopyKind.FILL_U32, ..0 }
		rc = bf.begin(dev, &cmd, cmd_ib)
		if rc == bt.OK then rc = bf.copy(&cmd, &copy) end
		if rc == bt.OK then rc = bf.finish(&cmd) end
		if rc ~= bt.OK then bf.free_buffer(dev, &buf); return -221 end
		for i in 0 as usize ..< 4 do if p[i] ~= 0xa1b2c3d4 then bf.free_buffer(dev, &buf); return -222 end end
		if p[4] ~= 0x76543210 then bf.free_buffer(dev, &buf); return -223 end
		copy.bytes = 4097
		rc = bf.begin(dev, &cmd, cmd_ib)
		if rc == bt.OK then rc = bf.copy(&cmd, &copy) end
		if rc == bt.OK then rc = bf.finish(&cmd) end
		if rc ~= bt.ERR_INVALID then bf.free_buffer(dev, &buf); return -224 end
		bf.free_buffer(dev, &buf)
		return bt.OK
	end

	// Renders a deterministic 64x64 RGBA8 UI2D scene using caller-supplied VS/FS Program bundles.
	export function render_ui_scene(args: *const RenderArgs): (u64, i32)
		local ddesc: bt.DeviceDesc
		ddesc.kind = args.backend_kind
		ddesc.power = args.power
		ddesc.adapter_index = 0
		ddesc.flags = args.dev_flags
		ddesc.path_cstr = 0
		ddesc.mem = args.arena_ptr
		ddesc.mem_bytes = args.arena_bytes
		ddesc.max_buffers = 16
		ddesc.max_textures = 8
		ddesc.max_pipelines = 8
		ddesc.max_slabs = 8
		ddesc.driver_ops = 0

		local dev: bt.Device
		local rc: i32 = bfa.open(&dev, &ddesc)
		if rc ~= bt.OK then
			return 0, rc
		end

		local tdesc: bt.TextureDesc
		tdesc.width = FB_W
		tdesc.height = FB_H
		tdesc.depth = 1
		tdesc.mip_levels = 1
		tdesc.format = bt.FMT_RGBA8
		tdesc.mem = bt.MEM_GPU | bt.MEM_READBACK
		tdesc.filter = 0
		tdesc.wrap = 0
		tdesc.slab = 0
		tdesc.arena = 0
		local rt_tex: bt.Texture
		rc = bf.new_texture(&dev, &tdesc, &rt_tex)
		if rc ~= bt.OK then
			bf.close(&dev)
			return 0, -201
		end

		local gdesc: bt.GfxDesc
		gdesc.vs = args.vs_prog.*
		gdesc.fs = args.fs_prog.*
		gdesc.color_fmt[0] = bt.FMT_RGBA8
		gdesc.color_fmt[1] = 0
		gdesc.color_fmt[2] = 0
		gdesc.color_fmt[3] = 0
		gdesc.color_count = 1
		gdesc.depth_fmt = bt.FMT_NONE
		gdesc.topology = 0
		gdesc.cull = bt.CULL_NONE
		gdesc.front = 0
		gdesc.blend = bt.BLEND_ALPHA
		gdesc.depth_cmp = 0
		gdesc.depth_write = 0
		gdesc.vb_stride = ui2d.VERTEX_STRIDE
		gdesc.flags = 0
		gdesc.depth_bias_const = 0.0
		gdesc.depth_bias_slope = 0.0

		local pipe: bt.Handle
		rc = bf.new_gfx(&dev, &gdesc, &pipe)
		if rc ~= bt.OK then
			bf.free_texture(&dev, &rt_tex)
			bf.close(&dev)
			return 0, -202
		end

		local pipe_u64: u64 = handle_u64(&pipe)
		local bdesc: bt.BufferDesc
		bdesc.mem = bt.MEM_UPLOAD | bt.MEM_COHERENT
		bdesc.align = 256
		bdesc.slab = 0
		bdesc.arena = 0
		bdesc.init_data = 0
		bdesc.init_bytes = 0
		bdesc.flags = 0

		local vb: bt.Buffer; bdesc.size = 4096
		rc = bf.new_buffer(&dev, &bdesc, &vb)
		if rc ~= bt.OK then bf.free_pipeline(&dev, pipe_u64); bf.free_texture(&dev, &rt_tex); bf.close(&dev); return 0, -203 end
		local ib: bt.Buffer; bdesc.size = 2048
		rc = bf.new_buffer(&dev, &bdesc, &ib)
		if rc ~= bt.OK then bf.free_buffer(&dev, &vb); bf.free_pipeline(&dev, pipe_u64); bf.free_texture(&dev, &rt_tex); bf.close(&dev); return 0, -204 end
		local ubo: bt.Buffer; bdesc.size = 256
		rc = bf.new_buffer(&dev, &bdesc, &ubo)
		if rc ~= bt.OK then bf.free_buffer(&dev, &ib); bf.free_buffer(&dev, &vb); bf.free_pipeline(&dev, pipe_u64); bf.free_texture(&dev, &rt_tex); bf.close(&dev); return 0, -205 end
		local ttbl: bt.Buffer; bdesc.size = 256
		rc = bf.new_buffer(&dev, &bdesc, &ttbl)
		if rc ~= bt.OK then bf.free_buffer(&dev, &ubo); bf.free_buffer(&dev, &ib); bf.free_buffer(&dev, &vb); bf.free_pipeline(&dev, pipe_u64); bf.free_texture(&dev, &rt_tex); bf.close(&dev); return 0, -206 end
		local cmd_ib: bt.Buffer; bdesc.size = 16384; bdesc.mem = bt.MEM_CMD | bt.MEM_UPLOAD | bt.MEM_COHERENT
		rc = bf.new_buffer(&dev, &bdesc, &cmd_ib)
		if rc ~= bt.OK then bf.free_buffer(&dev, &ttbl); bf.free_buffer(&dev, &ubo); bf.free_buffer(&dev, &ib); bf.free_buffer(&dev, &vb); bf.free_pipeline(&dev, pipe_u64); bf.free_texture(&dev, &rt_tex); bf.close(&dev); return 0, -207 end

		local batches: [16]ui2d.UiBatch
		local cfg: ui2d.Ui2dConfig
		cfg.dev = &dev
		cfg.pipe = pipe
		cfg.vb_buf = vb
		cfg.ib_buf = ib
		cfg.ubo_buf = ubo
		cfg.tex_tbl_buf = ttbl
		cfg.batches = &batches[0]
		cfg.max_batches = 16
		cfg.clear_bgra = 0xFF14100D

		local uctx: ui2d.Ui2dBatcher
		rc = ui2d.init(&uctx, &cfg)
		if rc ~= bt.OK then
			bf.free_buffer(&dev, &cmd_ib); bf.free_buffer(&dev, &ttbl); bf.free_buffer(&dev, &ubo); bf.free_buffer(&dev, &ib); bf.free_buffer(&dev, &vb)
			bf.free_pipeline(&dev, pipe_u64); bf.free_texture(&dev, &rt_tex); bf.close(&dev)
			return 0, -208
		end

		ui2d.begin(&uctx, FB_W, FB_H)
		// Mode 0: solid navy background panel
		ui2d.rect(&uctx, 4.0, 4.0, 56.0, 56.0, 0xFF203050)
		// Mode 4: rounded cyan button
		local rr: ui2d.UiRectRounded
		rr.x = 10.0; rr.y = 10.0; rr.w = 44.0; rr.h = 20.0; rr.radius_px = 6.0; rr.rgba = 0xFF22AACC
		ui2d.rect_rounded(&uctx, &rr)
		// Mode 3: amber circular disc
		local dc: ui2d.UiDisc
		dc.cx = 22.0; dc.cy = 46.0; dc.radius = 9.0; dc.angle_rad = 0.0
		dc.u0 = 0.0; dc.v0 = 0.0; dc.u1 = 1.0; dc.v1 = 1.0; dc.rgba = 0xFFE8A020; dc.textured = 0
		ui2d.disc(&uctx, &dc)
		// Mode 7: white hollow rounded border
		local rb: ui2d.UiRectBorder
		rb.x = 36.0; rb.y = 36.0; rb.w = 20.0; rb.h = 20.0; rb.radius_px = 4.0; rb.border_px = 2.0; rb.rgba = 0xFFFFFFFF; rb._pad0 = 0
		ui2d.rect_border(&uctx, &rb)

		local sprite_tex: bt.Texture
		if args.mapping_scene ~= 0 then
			if args.backend_kind == bt.BACKEND_CPU then
				rc = verify_copy(&dev, &cmd_ib)
				if rc ~= bt.OK then return 0, rc end
			end
			local grad: ui2d.UiRectRoundedGrad = { x = 3.0, y = 35.0, w = 12.0, h = 14.0, radius_px = 3.0, top_rgba = 0xFF4488FF, bottom_rgba = 0x8844FFFF, ..0 }
			if ui2d.rect_rounded_grad(&uctx, &grad) ~= bt.OK then return 0, -209 end
			local ring: ui2d.UiDisc = { cx = 48.0, cy = 48.0, radius = 7.0, rgba = 0xFFFFFFFF, ..0 }
			if ui2d.disc_ring(&uctx, &ring, 2.0, 0xFF0088FF) ~= bt.OK then return 0, -210 end
			local solid: ui2d.UiDisc = { cx = 3.0, cy = 2.0, radius = 3.0, rgba = 0xFFFFFFFF, ..0 }
			if ui2d.disc_ring(&uctx, &solid, 3.0, 0xFF0000FF) ~= bt.OK then return 0, -225 end
			local transparent: ui2d.UiDisc = { cx = 12.0, cy = 2.0, radius = 3.0, rgba = 0xFFFFFFFF, ..0 }
			if ui2d.disc_ring(&uctx, &transparent, 2.0, 0xFF000000) ~= bt.OK then return 0, -226 end
			transparent.cx = 21.0
			if ui2d.disc_ring(&uctx, &transparent, 4.0, 0xFF000000) ~= bt.OK then return 0, -227 end
			local white: u32 = 0xffffffff
			tdesc.width = 1; tdesc.height = 1
			if bf.new_texture(&dev, &tdesc, &sprite_tex) ~= bt.OK then return 0, -228 end
			local upload: bt.TexMipUpload = { src_ptr = &white as u64, src_pitch = 4, ..0 }
			if bf.upload_tex_mip(&dev, &sprite_tex, &upload) ~= bt.OK then return 0, -229 end
			if ui2d.bind_texture(&uctx, &sprite_tex, bt.Filter.NEAREST, bt.Wrap.CLAMP) ~= bt.OK then return 0, -230 end
			local prev: ui2d.UiSprite = { x = 2.0, y = 60.0, w = 4.0, h = 3.0, u1 = 1.0, v1 = 1.0, rgba = 0xFFFFFFFF, ..0 }
			local next = prev
			if ui2d.sprite_crossfade(&uctx, &prev, &next, 128) ~= bt.OK then return 0, -231 end
			local empty: ui2d.UiSprite = { w = 0.0, h = 0.0, ..0 }
			next.x = 10.0
			if ui2d.sprite_crossfade(&uctx, &empty, &next, 128) ~= bt.OK then return 0, -232 end
			prev.x = 18.0
			if ui2d.sprite_crossfade(&uctx, &prev, &empty, 128) ~= bt.OK then return 0, -233 end
			if ui2d.sprite_crossfade(&uctx, &empty, &empty, 128) ~= bt.OK then return 0, -234 end
		end

		local cmd: bt.Cmd
		local frame_start = ostime.clock_monotonic_ns()
		rc = bf.begin(&dev, &cmd, &cmd_ib)
		if rc == bt.OK then rc = ui2d.flush(&uctx, &cmd, handle_u64(&rt_tex.handle), 1) end
		if rc == bt.OK then rc = bf.finish(&cmd) end
		local fence: bt.Fence
		if rc == bt.OK then rc = bf.submit(&dev, 0, &cmd, &fence) end
		if rc == bt.OK then rc = bf.wait(&dev, &fence, 2000000000) end
		local frame_ns = ostime.clock_monotonic_ns() - frame_start
		if args.metrics ~= nil then
			args.metrics[0] = uctx.batch_count as u64
			args.metrics[1] = 0
			local memory = vb.size + ib.size + ubo.size + ttbl.size + cmd_ib.size + rt_tex.pitch as u64 * FB_H as u64
			if args.mapping_scene ~= 0 then args.metrics[1] = 4; memory += sprite_tex.pitch as u64 * sprite_tex.height as u64 end
			args.metrics[2] = memory
			args.metrics[3] = frame_ns
			args.metrics[4] = args.arena_bytes
		end
		if rc ~= bt.OK then
			bf.free_buffer(&dev, &cmd_ib); bf.free_buffer(&dev, &ttbl); bf.free_buffer(&dev, &ubo); bf.free_buffer(&dev, &ib); bf.free_buffer(&dev, &vb)
			bf.free_pipeline(&dev, pipe_u64); bf.free_texture(&dev, &rt_tex); bf.close(&dev)
			return 0, -210
		end

		// Hash rendered 64x64 RGBA8 pixels (respecting rt_tex.pitch)
		local src = rt_tex.cpu_va as *const u8
		local pitch = rt_tex.pitch as usize
		if args.mapping_scene ~= 0 and args.backend_kind == bt.BACKEND_CPU then
			local p = pitch * 2 + 3 * 4
			if src[p] ~= 255 or src[p + 1] ~= 0 or src[p + 2] ~= 0 or src[p + 3] ~= 255 then return 0, -235 end
			p = pitch * 2 + 12 * 4
			if src[p] ~= 255 or src[p + 1] ~= 255 or src[p + 2] ~= 255 or src[p + 3] ~= 255 then return 0, -236 end
			local clear = pitch * 2 + 30 * 4
			p = pitch * 2 + 14 * 4
			if src[p] ~= src[clear] or src[p + 1] ~= src[clear + 1] or src[p + 2] ~= src[clear + 2] then return 0, -237 end
			p = pitch * 2 + 21 * 4
			if src[p] ~= src[clear] or src[p + 1] ~= src[clear + 1] or src[p + 2] ~= src[clear + 2] then return 0, -238 end
			p = pitch * 61 + 3 * 4
			if src[p] ~= 255 or src[p + 1] ~= 255 or src[p + 2] ~= 255 or src[p + 3] ~= 255 then return 0, -239 end
			p = pitch * 61 + 11 * 4
			if src[p] < 125 or src[p] > 145 or src[p + 1] < 125 or src[p + 1] > 145 or src[p + 2] < 125 or src[p + 2] > 145 then return 0, -240 end
			p = pitch * 61 + 19 * 4
			if src[p] < 125 or src[p] > 145 or src[p + 1] < 125 or src[p + 1] > 145 or src[p + 2] < 125 or src[p + 2] > 145 then return 0, -241 end
		end
		local hash: u64 = 0xcbf29ce484222325
		local non_clear: u32 = 0
		for y in 0 as usize ..< FB_H as usize do
			for x in 0 as usize ..< FB_W as usize do
				local o = y * pitch + x * 4
				local r = src[o]
				local g = src[o + 1]
				local b = src[o + 2]
				local a = src[o + 3]
				if r > 32 or g > 32 or b > 32 then non_clear += 1 end
				if args.out_rgba ~= nil then
					local dst_o = (y * (FB_W as usize) + x) * 4
					args.out_rgba[dst_o] = r
					args.out_rgba[dst_o + 1] = g
					args.out_rgba[dst_o + 2] = b
					args.out_rgba[dst_o + 3] = a
				end
				hash = (hash ^ (r as u64)) * 0x100000001b3
				hash = (hash ^ (g as u64)) * 0x100000001b3
				hash = (hash ^ (b as u64)) * 0x100000001b3
				hash = (hash ^ (a as u64)) * 0x100000001b3
			end
		end

		if args.mapping_scene ~= 0 then bf.free_texture(&dev, &sprite_tex) end
		bf.free_buffer(&dev, &cmd_ib)
		bf.free_buffer(&dev, &ttbl)
		bf.free_buffer(&dev, &ubo)
		bf.free_buffer(&dev, &ib)
		bf.free_buffer(&dev, &vb)
		bf.free_pipeline(&dev, pipe_u64)
		bf.free_texture(&dev, &rt_tex)
		bf.close(&dev)

		if non_clear < 100 then
			return 0, -211
		end
		return hash, bt.OK
	end
end
EOF

cat > "$TMP/bundle_main.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/arch/cpu.asm" as cpu
import "std/os/io.asm" as osio
import "std/os/proc.asm" as osproc
import "std/os/time.asm" as ostime
import "std/fmt.hydro" as fmt
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/ui2d.hydro" as ui2d
import "std/bifrost/ui2d_shaders.hydro" as uish
import "std/bifrost/ui2d_bundle.hydro" as uib
import "$TMP/bundle_runner.hydro" as br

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
			invoke osio.write_all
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
			invoke osio.write_all
		end
		ret
	end

_print_metrics:
	do
		let p @ abi.s0, path @ abi.s1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, align 16
			p := a0
			path := a1
			t0 = ${BIFROST_MAPPING_SCENE:-0}
			if t0 ~= 0 then
				addr.near @a0, msg_path
				a1 = 12
				a2 := path
				invoke _print_kv_hex
				addr.near @a0, msg_draw
				a1 = 5
				a2 = mem64[p]
				invoke _print_kv_hex
				addr.near @a0, msg_upload
				a1 = 7
				a2 = mem64[p + 8]
				invoke _print_kv_hex
				addr.near @a0, msg_memory
				a1 = 7
				a2 = mem64[p + 16]
				invoke _print_kv_hex
				addr.near @a0, msg_frame
				a1 = 9
				a2 = mem64[p + 24]
				invoke _print_kv_hex
				addr.near @a0, msg_arena
				a1 = 6
				a2 = mem64[p + 32]
				invoke _print_kv_hex
			end
		end
		ret
	end

// Helper: push baseline host CPU SIMD (SSE2 on x64, NEON on a64) into (wvs=arg0, wfs=arg1)
align 4
if_arch x86_64
_push_host_baseline_cpu:
	do
		let wvs @ abi.s0, wfs @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, abi.s0, abi.s1, locals(blob: uish.UiShaderBlob), align 16
			wvs := a0
			wfs := a1
			addr_stack @a0, frame.blob
			invoke uish.vs_blob_cpu_sse2
			a0 := wvs
			a1 = bt.ISA_CPU_SSE2
			addr_stack @a2, frame.blob
			invoke uib.writer_push_native
			addr_stack @a0, frame.blob
			invoke uish.fs_blob_cpu_sse2
			a0 := wfs
			a1 = bt.ISA_CPU_SSE2
			addr_stack @a2, frame.blob
			invoke uib.writer_push_native
		end
		ret
	end
else
_push_host_baseline_cpu:
	do
		let wvs @ abi.s0, wfs @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, abi.s0, abi.s1, locals(blob: uish.UiShaderBlob), align 16
			wvs := a0
			wfs := a1
			addr_stack @a0, frame.blob
			invoke uish.vs_blob_cpu_neon
			a0 := wvs
			a1 = bt.ISA_CPU_NEON
			addr_stack @a2, frame.blob
			invoke uib.writer_push_native
			addr_stack @a0, frame.blob
			invoke uish.fs_blob_cpu_neon
			a0 := wfs
			a1 = bt.ISA_CPU_NEON
			addr_stack @a2, frame.blob
			invoke uib.writer_push_native
		end
		ret
	end
end

// Helper: on x86-64 push AVX2 entries into (wvs=arg0, wfs=arg1); no-op on ARM64
align 4
if_arch x86_64
_push_host_avx2_cpu:
	do
		let wvs @ abi.s0, wfs @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, abi.s0, abi.s1, locals(blob: uish.UiShaderBlob), align 16
			wvs := a0
			wfs := a1
			addr_stack @a0, frame.blob
			invoke uish.vs_blob_cpu_avx2
			a0 := wvs
			a1 = bt.ISA_CPU_AVX2
			addr_stack @a2, frame.blob
			invoke uib.writer_push_native
			addr_stack @a0, frame.blob
			invoke uish.fs_blob_cpu_avx2
			a0 := wfs
			a1 = bt.ISA_CPU_AVX2
			addr_stack @a2, frame.blob
			invoke uib.writer_push_native
		end
		ret
	end
else
_push_host_avx2_cpu:
	do
		ret
	end
end

align 4
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, err @ abi.s0
		let h_ir @ abi.s1, h_base @ abi.s2, h_fast @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(wvs: uib.BundleWriter, wfs: uib.BundleWriter, vs_e: bt.ProgramEntry[4], fs_e: bt.ProgramEntry[4], vs_p: bt.Program, fs_p: bt.Program, blob: uish.UiShaderBlob, rargs: br.RenderArgs, metrics: u64[5]), align 16
			// 1. Metadata, alignment, overflow & core.resolve_program verification
			invoke br.verify_bundle_metadata
			if r0:32 ~= 0 then
				err := r0
				goto .fail
			end

			// Common RenderArgs setup
			t0:32 = bt.BACKEND_CPU
			mem32[stack + frame.rargs + br.RenderArgs.backend_kind] = t0:32
			t0:32 = bt.Power.ANY
			mem32[stack + frame.rargs + br.RenderArgs.power] = t0:32
			t0:32 = 0
			mem32[stack + frame.rargs + br.RenderArgs.dev_flags] = t0:32
			t0 = ${BIFROST_MAPPING_SCENE:-0}
			mem32[stack + frame.rargs + br.RenderArgs.mapping_scene] = t0:32
			addr_stack @t0, frame.vs_p
			mem64[stack + frame.rargs + br.RenderArgs.vs_prog] = t0
			addr_stack @t0, frame.fs_p
			mem64[stack + frame.rargs + br.RenderArgs.fs_prog] = t0
			addr.near @t0, g_arena
			mem64[stack + frame.rargs + br.RenderArgs.arena_ptr] = t0
			movi @t0, 65536
			mem64[stack + frame.rargs + br.RenderArgs.arena_bytes] = t0
			t0 = 0
			mem64[stack + frame.rargs + br.RenderArgs.out_rgba] = t0
			addr_stack @t0, frame.metrics
			mem64[stack + frame.rargs + br.RenderArgs.metrics] = t0

			// 2. Render with pure ShaderIR-only bundle (explicit fallback test)
			addr_stack @a0, frame.wvs
			addr_stack @a1, frame.vs_e
			a2 = 1
			invoke uib.writer_init
			addr_stack @a0, frame.blob
			invoke uish.vs_blob_ir
			addr_stack @a0, frame.wvs
			addr_stack @a1, frame.blob
			a2 = uib.STAGE_VERTEX
			invoke uib.writer_push_ir
			addr_stack @a0, frame.wvs
			addr_stack @a1, frame.vs_p
			invoke uib.writer_finish

			addr_stack @a0, frame.wfs
			addr_stack @a1, frame.fs_e
			a2 = 1
			invoke uib.writer_init
			addr_stack @a0, frame.blob
			invoke uish.fs_blob_ir
			addr_stack @a0, frame.wfs
			addr_stack @a1, frame.blob
			a2 = uib.STAGE_FRAGMENT
			invoke uib.writer_push_ir
			addr_stack @a0, frame.wfs
			addr_stack @a1, frame.fs_p
			invoke uib.writer_finish

			addr_stack @a0, frame.rargs
			invoke br.render_ui_scene
			if r1:32 ~= 0 then
				err := r1
				goto .fail
			end
			h_ir := r0
			addr_stack @a0, frame.metrics
			a1 = 0
			invoke _print_metrics

			// 3. Render with baseline CPU SIMD + ShaderIR bundle (SSE2 on x64, NEON on a64)
			addr_stack @a0, frame.wvs
			addr_stack @a1, frame.vs_e
			a2 = 2
			invoke uib.writer_init
			addr_stack @a0, frame.wfs
			addr_stack @a1, frame.fs_e
			a2 = 2
			invoke uib.writer_init
			addr_stack @a0, frame.wvs
			addr_stack @a1, frame.wfs
			invoke _push_host_baseline_cpu
			addr_stack @a0, frame.blob
			invoke uish.vs_blob_ir
			addr_stack @a0, frame.wvs
			addr_stack @a1, frame.blob
			a2 = uib.STAGE_VERTEX
			invoke uib.writer_push_ir
			addr_stack @a0, frame.wvs
			addr_stack @a1, frame.vs_p
			invoke uib.writer_finish
			addr_stack @a0, frame.blob
			invoke uish.fs_blob_ir
			addr_stack @a0, frame.wfs
			addr_stack @a1, frame.blob
			a2 = uib.STAGE_FRAGMENT
			invoke uib.writer_push_ir
			addr_stack @a0, frame.wfs
			addr_stack @a1, frame.fs_p
			invoke uib.writer_finish

			addr_stack @a0, frame.rargs
			invoke br.render_ui_scene
			if r1:32 ~= 0 then
				err := r1
				goto .fail
			end
			h_base := r0
			addr_stack @a0, frame.metrics
			a1 = 1
			invoke _print_metrics
			if h_base ~= h_ir then
				err = -301
				goto .fail
			end

			// 4. When host supports AVX2: render with multi-ISA SSE2 + AVX2 + ShaderIR bundle
			invoke cpu.has_avx2
			addr.near @a0, msg_simd
			a1 = 10
			a2 := r0
			invoke _print_kv_hex
			invoke cpu.has_avx2
			if r0 ~= 0 then
				addr_stack @a0, frame.wvs
				addr_stack @a1, frame.vs_e
				a2 = 3
				invoke uib.writer_init
				addr_stack @a0, frame.wfs
				addr_stack @a1, frame.fs_e
				a2 = 3
				invoke uib.writer_init
				addr_stack @a0, frame.wvs
				addr_stack @a1, frame.wfs
				invoke _push_host_baseline_cpu
				addr_stack @a0, frame.wvs
				addr_stack @a1, frame.wfs
				invoke _push_host_avx2_cpu
				addr_stack @a0, frame.blob
				invoke uish.vs_blob_ir
				addr_stack @a0, frame.wvs
				addr_stack @a1, frame.blob
				a2 = uib.STAGE_VERTEX
				invoke uib.writer_push_ir
				addr_stack @a0, frame.wvs
				addr_stack @a1, frame.vs_p
				invoke uib.writer_finish
				addr_stack @a0, frame.blob
				invoke uish.fs_blob_ir
				addr_stack @a0, frame.wfs
				addr_stack @a1, frame.blob
				a2 = uib.STAGE_FRAGMENT
				invoke uib.writer_push_ir
				addr_stack @a0, frame.wfs
				addr_stack @a1, frame.fs_p
				invoke uib.writer_finish

				addr_stack @a0, frame.rargs
				invoke br.render_ui_scene
				if r1:32 ~= 0 then
					err := r1
					goto .fail
				end
				h_fast := r0
				addr_stack @a0, frame.metrics
				a1 = 2
				invoke _print_metrics
				if h_fast ~= h_ir then
					err = -302
					goto .fail
				end
			end

			addr.near @a0, msg_ok
			a1 = 12
			a2 := h_ir
			invoke _print_kv_hex
			a0 = 0
			invoke osproc.exit

			.fail:
			addr.near @a0, msg_fail
			a1 = 5
			a2 := err
			invoke _print_kv_hex
			a0 = 1
			invoke osproc.exit
		end
	end

emit uish.ir
emit uish.meta_ir
emit uish.amd_rdna2
emit uish.meta_amd_rdna2
emit uish.amd_rdna3
emit uish.meta_amd_rdna3
emit uish.adreno_a7xx
emit uish.meta_adreno_a7xx
emit uish.apple_msl
emit uish.meta_apple_msl
if_arch x86_64
	emit uish.cpu_sse2
	emit uish.meta_cpu_sse2
	emit uish.cpu_avx2
	emit uish.meta_cpu_avx2
else
	emit uish.cpu_neon
	emit uish.meta_cpu_neon
end

emit smem.text
emit cpu.text
emit osio.text
emit osproc.text
emit ostime.text
emit fmt.text
emit bfa.core
emit ui2d.text
emit uib.text
emit br.text

msg_ok:   byte "BUNDLE_HASH="
msg_fail: byte "FAIL="
msg_simd: byte "SIMD_AVX2="
msg_path: byte "METRIC_PATH="
msg_draw: byte "DRAW="
msg_upload: byte "UPLOAD="
msg_memory: byte "MEMORY="
msg_frame: byte "FRAME_NS="
msg_arena: byte "ARENA="

text_end:
align 4096
g_arena:
bss_end = g_arena + 65536
EOF

"$SAP" build --target sysv_x64 "$TMP/bundle_main.asm" -o "$TMP/bundle_x64"
"$SAP" build --target aapcs64  "$TMP/bundle_main.asm" -o "$TMP/bundle_a64"
chmod +x "$TMP/bundle_x64" "$TMP/bundle_a64"

OUT_X64="$(run_x64 "$TMP/bundle_x64")"
H_X64="$(printf '%s\n' "$OUT_X64" | grep '^BUNDLE_HASH=')"
EXPECTED_HASH="BUNDLE_HASH=f8167539b4405c6d"
if [ "${BIFROST_MAPPING_SCENE:-0}" = 1 ]; then EXPECTED_HASH="BUNDLE_HASH=8acb75873b57679c"; fi
if [ "$H_X64" != "$EXPECTED_HASH" ]; then
	echo "FAIL: framebuffer hash regression on sysv_x64 (got $H_X64, expected $EXPECTED_HASH)!"
	exit 1
fi
X64_PATH=SSE2
if printf '%s\n' "$OUT_X64" | grep -q '^SIMD_AVX2=1$'; then X64_PATH='SSE2 == AVX2'; else echo 'SKIP: x86 AVX2 unavailable; tested scalar ShaderIR/SSE2 only'; fi
echo "  sysv_x64 (scalar ShaderIR == $X64_PATH): $H_X64"
printf '%s\n' "$OUT_X64" | grep -E '^(METRIC_PATH|DRAW|UPLOAD|MEMORY|FRAME_NS|ARENA)=' || true
if command -v qemu-aarch64 >/dev/null 2>&1; then
	OUT_A64="$(run_a64 "$TMP/bundle_a64")"
	H_A64="$(printf '%s\n' "$OUT_A64" | grep '^BUNDLE_HASH=')"
	echo "  aapcs64  (ShaderIR == NEON): $H_A64"
	printf '%s\n' "$OUT_A64" | grep -E '^(METRIC_PATH|DRAW|UPLOAD|MEMORY|FRAME_NS|ARENA)=' || true
	if [ "$H_X64" != "$H_A64" ]; then echo "FAIL: framebuffer hash mismatch between sysv_x64 ($H_X64) and aapcs64 ($H_A64)!"; exit 1; fi
else
	echo 'SKIP: qemu-aarch64 unavailable; ARM64 NEON not run'
fi
echo "PASS: rendered ShaderIR and selected CPU paths are byte-for-byte identical ($H_X64)!"

echo "=== 4. Optional Live AMD RDNA2 Hardware Comparison (Radeon 610M POWER_LOW) ==="
if [ "${BIFROST_LIVE_AMD:-0}" = 1 ] && [ -r /dev/dri/renderD129 ]; then
	cat > "$TMP/bundle_amd.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/io.asm" as osio
import "std/os/proc.asm" as osproc
import "std/os/time.asm" as ostime
import "std/fmt.hydro" as fmt
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/ui2d.hydro" as ui2d
import "std/bifrost/ui2d_shaders.hydro" as uish
import "std/bifrost/ui2d_bundle.hydro" as uib
import "$TMP/bundle_runner.hydro" as br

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
			invoke osio.write_all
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
			invoke osio.write_all
		end
		ret
	end

align 4
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1, err @ abi.s0, max_diff @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(wvs: uib.BundleWriter, wfs: uib.BundleWriter, vs_e: bt.ProgramEntry[2], fs_e: bt.ProgramEntry[2], vs_p: bt.Program, fs_p: bt.Program, blob: uish.UiShaderBlob, rargs: br.RenderArgs), align 16
			// Build multi-ISA AMD RDNA2 + ShaderIR bundle
			addr_stack @a0, frame.wvs
			addr_stack @a1, frame.vs_e
			a2 = 2
			invoke uib.writer_init
			addr_stack @a0, frame.blob
			invoke uish.vs_blob_amd_rdna2
			addr_stack @a0, frame.wvs
			a1 = bt.ISA_AMD_RDNA2
			addr_stack @a2, frame.blob
			invoke uib.writer_push_native
			addr_stack @a0, frame.blob
			invoke uish.vs_blob_ir
			addr_stack @a0, frame.wvs
			addr_stack @a1, frame.blob
			a2 = uib.STAGE_VERTEX
			invoke uib.writer_push_ir
			addr_stack @a0, frame.wvs
			addr_stack @a1, frame.vs_p
			invoke uib.writer_finish

			addr_stack @a0, frame.wfs
			addr_stack @a1, frame.fs_e
			a2 = 2
			invoke uib.writer_init
			addr_stack @a0, frame.blob
			invoke uish.fs_blob_amd_rdna2
			addr_stack @a0, frame.wfs
			a1 = bt.ISA_AMD_RDNA2
			addr_stack @a2, frame.blob
			invoke uib.writer_push_native
			addr_stack @a0, frame.blob
			invoke uish.fs_blob_ir
			addr_stack @a0, frame.wfs
			addr_stack @a1, frame.blob
			a2 = uib.STAGE_FRAGMENT
			invoke uib.writer_push_ir
			addr_stack @a0, frame.wfs
			addr_stack @a1, frame.fs_p
			invoke uib.writer_finish

			// 1. CPU ShaderIR reference render into g_fb_cpu
			t0:32 = bt.BACKEND_CPU
			mem32[stack + frame.rargs + br.RenderArgs.backend_kind] = t0:32
			t0:32 = bt.Power.ANY
			mem32[stack + frame.rargs + br.RenderArgs.power] = t0:32
			t0:32 = 0
			mem32[stack + frame.rargs + br.RenderArgs.dev_flags] = t0:32
			t0 = ${BIFROST_MAPPING_SCENE:-0}
			mem32[stack + frame.rargs + br.RenderArgs.mapping_scene] = t0:32
			addr_stack @t0, frame.vs_p
			mem64[stack + frame.rargs + br.RenderArgs.vs_prog] = t0
			addr_stack @t0, frame.fs_p
			mem64[stack + frame.rargs + br.RenderArgs.fs_prog] = t0
			addr.near @t0, g_arena
			mem64[stack + frame.rargs + br.RenderArgs.arena_ptr] = t0
			movi @t0, 65536
			mem64[stack + frame.rargs + br.RenderArgs.arena_bytes] = t0
			addr.near @t0, g_fb_cpu
			mem64[stack + frame.rargs + br.RenderArgs.out_rgba] = t0
			t0 = 0
			mem64[stack + frame.rargs + br.RenderArgs.metrics] = t0
			addr_stack @a0, frame.rargs
			invoke br.render_ui_scene
			if r1:32 ~= 0 then
				err := r1
				goto .fail
			end

			// 2. Live AMD RDNA2 render (POWER_LOW + VALIDATE_PM4 | REQUIRE_GFX) into g_fb_amd
			t0:32 = bt.BACKEND_AUTO
			mem32[stack + frame.rargs + br.RenderArgs.backend_kind] = t0:32
			t0:32 = bt.Power.LOW
			mem32[stack + frame.rargs + br.RenderArgs.power] = t0:32
			t0:32 = bt.DEV_FLAG_VALIDATE_PM4 | bt.DEV_FLAG_REQUIRE_GFX
			mem32[stack + frame.rargs + br.RenderArgs.dev_flags] = t0:32
			addr.near @t0, g_fb_amd
			mem64[stack + frame.rargs + br.RenderArgs.out_rgba] = t0
			addr_stack @a0, frame.rargs
			invoke br.render_ui_scene
			if r1:32 ~= 0 then
				err := r1
				goto .fail
			end

			// 3. Numerical comparison: compute max per-channel absolute difference across 64x64x4 bytes
			addr.near @a0, g_fb_cpu
			addr.near @a1, g_fb_amd
			a2 = 0
			movi @r0, 16384
			max_diff = 0
			while a2 <u r0 do
				t0:32 = mem8[a0 + a2]
				t1:32 = mem8[a1 + a2]
				if t0:32 >=u t1:32 then
					t0:32 -= t1:32
				else
					t1:32 -= t0:32
					t0:32 := t1:32
				end
				if t0:32 >u max_diff:32 then
					max_diff:32 := t0:32
				end
				a2 += 1
			end

			addr.near @a0, msg_amd
			a1 = 13
			a2 := max_diff
			invoke _print_kv_hex
			if max_diff >u 2 then
				err = -401
				goto .fail
			end
			a0 = 0
			invoke osproc.exit

			.fail:
			addr.near @a0, msg_fail
			a1 = 5
			a2 := err
			invoke _print_kv_hex
			a0 = 1
			invoke osproc.exit
		end
	end

emit uish.ir
emit uish.meta_ir
emit uish.amd_rdna2
emit uish.meta_amd_rdna2

emit smem.text
emit osio.text
emit osproc.text
emit ostime.text
emit fmt.text
emit bfa.core
emit ui2d.text
emit uib.text
emit br.text

msg_amd:  byte "AMD_MAX_DIFF="
msg_fail: byte "FAIL="

text_end:
align 4096
g_arena:
g_fb_cpu = g_arena + 65536
g_fb_amd = g_fb_cpu + 32768
bss_end = g_fb_amd + 32768
EOF
	"$SAP" build --target sysv_x64 "$TMP/bundle_amd.asm" -o "$TMP/bundle_amd_x64"
	chmod +x "$TMP/bundle_amd_x64"
	T_START="$(date '+%Y-%m-%d %H:%M:%S')"
	AMD_OUT="$("$TMP/bundle_amd_x64")"
	echo "  live AMD RDNA2 (610M POWER_LOW + VALIDATE_PM4): $AMD_OUT"
	AMD_ERRS="$(journalctl -k --since "$T_START" --no-pager 2>/dev/null | grep -iE 'amdgpu.*(error|fault|hang|reset|ring.*timeout|gpu reset|vm_fault)' || true)"
	if [ -n "$AMD_ERRS" ]; then
		echo "FAIL: kernel amdgpu errors detected during live run:"
		echo "$AMD_ERRS"
		exit 1
	fi
	echo "PASS: live AMD RDNA2 multi-ISA bundle verified against CPU reference (max channel diff <= 2, 0 kernel errors)!"
else
	echo "SKIP: optional live AMD disabled (set BIFROST_LIVE_AMD=1) or /dev/dri/renderD129 unavailable."
fi

echo "PASS: tests/test_bifrost_ui_bundle.sh"
