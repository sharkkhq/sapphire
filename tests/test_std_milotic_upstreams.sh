#!/usr/bin/env bash
# tests/test_std_milotic_upstreams.sh — Dual-Arch Verification of Milotic-Driven Stdlib Upstreams
# Covers:
#   1. std/image/image.hydro::probe_bytes (TGA 2.0 vs .CUR disambiguation, TEX1 magic)
#   2. std/image/pixel.hydro (premul_rgba8_inplace, rgba8_to_bgra8_inplace, unpremul_bgra8_to_rgba8)
#   3. std/compress/lz4_frame.hydro::frame_compress_scratch & std/storage/spk.hydro::spk_read_scratch_bytes
#   4. std/os/window.asm::evdev_to_hid (all 6 ABIs, negative/OOB/standard keys)
#   5. std/bifrost/ui2d_shaders.hydro + std/bifrost/ui2d.hydro (clamped Mode 4 pill, Mode 6 shadow, Mode 7 border, Adreno VGPRs <= 24)
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

TMP=$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_milotic_up.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Dual-Arch Runtime Verification (image, pixel, lz4_frame, spk, window, ui2d Modes 4/6/7) ==="

cat > "$TMP/rt.hydro" <<'EOF'
import "std/mem.hydro" as smem
import "std/image/types.asm" as it
import "std/image/image.hydro" as img
import "std/image/pixel.hydro" as ipx
import "std/compress/lz4_frame.hydro" as lz4f
import "std/storage/spk.hydro" as spk
import "std/os/window.asm" as oswin
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/ui2d.hydro" as ui2d

export struct Ui2dTestArgs
	vs:        bt.Program
	fs:        bt.Program
	dev_arena: *u8
	batches:   *ui2d.UiBatch
	out_hash:  u64
end

region text

	function fnv1a_u32(ptr: *const u32, count: u64): u64
		local h: u64 = 14695981039346656037
		local i: u64 = 0
		while i < count do
			local v: u32 = ptr[i]
			h = (h ^ ((v & 0xFF) as u64)) * 1099511628211
			h = (h ^ (((v >> 8) & 0xFF) as u64)) * 1099511628211
			h = (h ^ (((v >> 16) & 0xFF) as u64)) * 1099511628211
			h = (h ^ (((v >> 24) & 0xFF) as u64)) * 1099511628211
			i += 1
		end
		return h
	end

	export function run_all(args: *Ui2dTestArgs): i32
		// 1. TGA 2.0 vs .CUR disambiguation in probe_bytes
		local tga_hdr: [44]u8
		smem.set(&tga_hdr[0], 0, 44)
		// Uncompressed true-color TGA starts with 00 00 02 00 (same as .CUR!)
		tga_hdr[2] = 2
		// Without footer -> CUR
		if img.probe_bytes(&tga_hdr[0], 44) ~= (it.CODEC_CUR as u32) then return 1 end
		// With 18-byte "TRUEVISION-XFILE.\0" footer -> TGA
		local ftr: *const u8 = "TRUEVISION-XFILE."
		for k in 0 ..< 17 do
			tga_hdr[(26 + k) as usize] = ftr[k as usize]
		end
		tga_hdr[43] = 0
		if img.probe_bytes(&tga_hdr[0], 44) ~= (it.CODEC_TGA as u32) then return 2 end

		// TEX1 magic probe
		local tex_mag: [4]u8
		tex_mag[0] = 84; tex_mag[1] = 69; tex_mag[2] = 88; tex_mag[3] = 49
		if img.probe_bytes(&tex_mag[0], 4) ~= (it.CODEC_TEX1 as u32) then return 3 end

		// Regression: valid PNG containing "TRUEVISION-XFILE.\0" trailing bytes MUST still probe as PNG (not TGA!)
		local png_tga: [44]u8
		for k in 0 ..< 44 do png_tga[k as usize] = 0 end
		png_tga[0] = 0x89; png_tga[1] = 0x50; png_tga[2] = 0x4E; png_tga[3] = 0x47
		png_tga[4] = 0x0D; png_tga[5] = 0x0A; png_tga[6] = 0x1A; png_tga[7] = 0x0A
		for k in 0 ..< 17 do
			png_tga[(26 + k) as usize] = ftr[k as usize]
		end
		png_tga[43] = 0
		if img.probe_bytes(&png_tga[0], 44) ~= (it.CODEC_PNG as u32) then return 32 end

		// 2. std/image/pixel.hydro premul / rgba8_to_bgra8 / unpremul round-trip (including in-place!)
		local px: [12]u8
		// px0: opaque (200, 100, 50, 255)
		px[0] = 200; px[1] = 100; px[2] = 50;  px[3] = 255
		// px1: 50% alpha (200, 100, 50, 128) -> premul (100, 50, 25, 128)
		px[4] = 200; px[5] = 100; px[6] = 50;  px[7] = 128
		// px2: transparent (200, 100, 50, 0) -> premul (0, 0, 0, 0)
		px[8] = 200; px[9] = 100; px[10] = 50; px[11] = 0

		if ipx.rgba8_to_bgra8_inplace(&px[0], 3, true) ~= (it.OK as i32) then return 4 end
		// Check BGRA8 premul: px0=(50,100,200,255), px1=(25,50,100,128), px2=(0,0,0,0)
		if px[0] ~= 50 or px[1] ~= 100 or px[2] ~= 200 or px[3] ~= 255 then return 5 end
		if px[4] ~= 25 or px[5] ~= 50  or px[6] ~= 100 or px[7] ~= 128 then return 6 end
		if px[8] ~= 0  or px[9] ~= 0   or px[10] ~= 0  or px[11] ~= 0  then return 7 end

		// In-place unpremul BGRA8 -> RGBA8
		if ipx.unpremul_bgra8_to_rgba8(&px[0], &px[0], 3) ~= (it.OK as i32) then return 8 end
		if px[0] ~= 200 or px[1] ~= 100 or px[2] ~= 50 or px[3] ~= 255 then return 9 end
		if px[4] < 198 or px[4] > 202 or px[5] < 98 or px[5] > 102 or px[7] ~= 128 then return 10 end
		if px[8] ~= 0 or px[9] ~= 0 or px[10] ~= 0 or px[11] ~= 0 then return 11 end

		// premul_rgba8_inplace null/zero edge checks
		if ipx.premul_rgba8_inplace(0 as *u8, 0) ~= (it.OK as i32) then return 12 end
		if ipx.premul_rgba8_inplace(0 as *u8, 1) ~= (it.ERR_INVALID as i32) then return 13 end

		// 3. lz4_frame & spk scratch helpers
		if lz4f.frame_compress_scratch(0) ~= 4096 then return 14 end
		if lz4f.frame_compress_scratch(1) ~= 4096 then return 15 end
		if lz4f.frame_compress_scratch(2) ~= 147456 then return 16 end
		if lz4f.frame_compress_scratch(9) ~= 147456 then return 17 end

		if spk.spk_read_scratch_bytes(spk.SPK_COMP_NONE as u32, 0) ~= 1872 then return 18 end
		if spk.spk_read_scratch_bytes(spk.SPK_COMP_LZ4 as u32, 262144) ~= 262144 then return 19 end
		if spk.spk_read_scratch_bytes(spk.SPK_COMP_ZSTD as u32, 262144) ~= 262144 + 147456 then return 20 end
		if spk.spk_read_scratch_bytes(spk.SPK_COMP_CORPHISH as u32, 65536) ~= (65536 + spk.spk_corphish_dec_scratch(65536)) then return 21 end
		if spk.spk_read_scratch_bytes(spk.SPK_COMP_CORPHISH as u32, 262144) ~= (262144 + spk.spk_corphish_dec_scratch(262144)) then return 33 end
		if spk.spk_read_scratch_bytes(spk.SPK_COMP_CORPHISH as u32, 1048576) ~= (1048576 + spk.spk_corphish_dec_scratch(1048576)) then return 34 end

		// 4. oswin.evdev_to_hid
		if oswin.evdev_to_hid(-1) ~= 0 then return 22 end
		if oswin.evdev_to_hid(0) ~= 0 then return 23 end
		if oswin.evdev_to_hid(1) ~= 0x29 then return 24 end   // Esc
		if oswin.evdev_to_hid(28) ~= 0x28 then return 25 end  // Enter
		if oswin.evdev_to_hid(30) ~= 0x04 then return 26 end  // A
		if oswin.evdev_to_hid(57) ~= 0x2C then return 27 end  // Space
		if oswin.evdev_to_hid(88) ~= 0x45 then return 28 end  // F12
		if oswin.evdev_to_hid(103) ~= 0x52 then return 29 end // Up
		if oswin.evdev_to_hid(125) ~= 0xE3 then return 30 end // LMeta
		if oswin.evdev_to_hid(128) ~= 0 then return 31 end    // OOB

		// 5. Bifrost UI2D Modes 4 (clamped pill), 6 (elevation shadow), 7 (hollow rounded border)
		local dev: bt.Device
		local dd: bt.DeviceDesc = {
			kind      = bt.BACKEND_CPU,
			power     = bt.POWER_LOW,
			flags     = 0,
			mem       = args.dev_arena as u64,
			mem_bytes = 65536,
			..0
		}
		if bfa.open(&dev, &dd) ~= bt.OK then return 40 end

		local slab: bt.Slab
		if bf.alloc_slab(&dev, 524288, bt.MEM_UPLOAD | bt.MEM_READBACK | bt.MEM_CMD, &slab) ~= bt.OK then
			bf.close(&dev)
			return 41
		end
		local ib_cmd: bt.Buffer
		local vb_buf: bt.Buffer
		local ib_buf: bt.Buffer
		local ubo_buf: bt.Buffer
		local tex_tbl: bt.Buffer
		bf.slice_buffer(&slab, 0, 65536, &ib_cmd)
		bf.slice_buffer(&slab, 65536, 262144, &vb_buf)
		bf.slice_buffer(&slab, 327680, 131072, &ib_buf)
		bf.slice_buffer(&slab, 458752, 16384, &ubo_buf)
		bf.slice_buffer(&slab, 475136, 32768, &tex_tbl)

		local rt_tex: bt.Texture
		local td: bt.TextureDesc = {
			width  = 160,
			height = 120,
			format = bt.FMT_BGRA8,
			mem    = bt.MEM_GPU | bt.MEM_READBACK,
			..0
		}
		if bf.new_texture(&dev, &td, &rt_tex) ~= bt.OK then
			bf.free_slab(&dev, &slab)
			bf.close(&dev)
			return 42
		end

		local pipe: bt.Handle
		local gdesc: bt.GfxDesc = {
			vs          = args.vs,
			fs          = args.fs,
			color_count = 1,
			depth_fmt   = bt.FMT_NONE,
			cull        = bt.CULL_NONE,
			blend       = bt.BLEND_ALPHA,
			vb_stride   = ui2d.VERTEX_STRIDE,
			..0
		}
		gdesc.color_fmt[0] = bt.FMT_BGRA8
		if bf.new_gfx(&dev, &gdesc, &pipe) ~= bt.OK then
			bf.free_texture(&dev, &rt_tex)
			bf.free_slab(&dev, &slab)
			bf.close(&dev)
			return 43
		end

		local ucfg: ui2d.Ui2dConfig = {
			dev         = &dev,
			pipe        = pipe,
			vb_buf      = vb_buf,
			ib_buf      = ib_buf,
			ubo_buf     = ubo_buf,
			tex_tbl_buf = tex_tbl,
			batches     = args.batches,
			max_batches = 64,
			clear_bgra  = 0xFF000000,
		}
		local ui: ui2d.Ui2dBatcher
		if ui2d.init(&ui, &ucfg) ~= bt.OK then return 44 end
		if ui2d.begin(&ui, 160, 120) ~= bt.OK then return 45 end

		// 5a. Mode 4 clamped pill: 60x20 with r=255.0 (must clamp to 10.0, solid red center, black corner!)
		local pill: ui2d.UiRectRounded = { x = 10.0, y = 10.0, w = 60.0, h = 20.0, radius_px = 255.0, rgba = 0xFF0000FF }
		if ui2d.rect_rounded(&ui, &pill) ~= bt.OK then return 46 end

		// 5b. Mode 6 soft elevation shadow: white shadow at (10, 50, 40, 30), blur=8.0
		local sh: ui2d.UiShadow = { x = 10.0, y = 50.0, w = 40.0, h = 30.0, blur_px = 8.0, rgba = 0xFFFFFFFF }
		if ui2d.shadow(&ui, &sh) ~= bt.OK then return 47 end

		// 5c. Mode 7 hollow rounded border: 60x40 at (90, 20), r=8, border=3, green
		local bd: ui2d.UiRectBorder = { x = 90.0, y = 20.0, w = 60.0, h = 40.0, radius_px = 8.0, border_px = 3.0, rgba = 0x00FF00FF, _pad0 = 0 }
		if ui2d.rect_border(&ui, &bd) ~= bt.OK then return 48 end

		// 5d. Regression: Mode 7 fractional border_px=1.5 with radius_px=2.0 must NOT leak +512 into radius
		local bd_frac: ui2d.UiRectBorder = { x = 90.0, y = 70.0, w = 50.0, h = 30.0, radius_px = 2.0, border_px = 1.5, rgba = 0x0000FFFF, _pad0 = 0 }
		if ui2d.rect_border(&ui, &bd_frac) ~= bt.OK then return 58 end

		local cmd: bt.Cmd
		local fence: bt.Fence
		if bf.begin(&dev, &cmd, &ib_cmd) ~= bt.OK then return 49 end
		if ui2d.flush(&ui, &cmd, ui2d.pack_handle(rt_tex.handle.id, rt_tex.handle.gen), 1) ~= bt.OK then return 50 end
		if bf.barrier(&cmd, bt.BARRIER_TO_HOST) ~= bt.OK then return 51 end
		if bf.finish(&cmd) ~= bt.OK then return 52 end
		if bf.submit(&dev, bt.QUEUE_GFX, &cmd, &fence) ~= bt.OK then return 53 end
		if bf.wait(&dev, &fence, 0xFFFFFFFFFFFFFFFF) ~= bt.OK then return 54 end

		local fb: *const u32 = rt_tex.cpu_va as *const u32
		local pitch_px: u64 = (rt_tex.pitch as u64) >> 2

		// Pill center (40, 20) MUST be solid red (R > 240); corner (10, 10) MUST be black (R < 15)
		local p_mid: u32 = fb[(20 * pitch_px + 40) as usize]
		local p_cor: u32 = fb[(10 * pitch_px + 10) as usize]
		if ((p_mid >> 16) & 0xFF) < 240 or ((p_cor >> 16) & 0xFF) > 15 then return 55 end

		// Shadow center (30, 65) bright (>200), halo outside box (8, 65) soft (>10 and <240)
		local s_mid: u32 = fb[(65 * pitch_px + 30) as usize]
		local s_halo: u32 = fb[(65 * pitch_px + 8) as usize]
		if (s_mid & 0xFF) < 200 or (s_halo & 0xFF) < 10 or (s_halo & 0xFF) > 240 then return 56 end

		// Border top stroke (120, 21) solid green (>220), interior (120, 40) hollow black (<10)
		local b_edge: u32 = fb[(21 * pitch_px + 120) as usize]
		local b_in: u32 = fb[(40 * pitch_px + 120) as usize]
		if ((b_edge >> 8) & 0xFF) < 220 or ((b_in >> 8) & 0xFF) > 10 then return 57 end

		// Fractional border_px=1.5 (rounded to 2px) with r=2.0 at (90, 70): near-corner (92, 71) MUST be blue (>180), interior (115, 85) black (<10)
		local bf_cor: u32 = fb[(71 * pitch_px + 92) as usize]
		local bf_in: u32 = fb[(85 * pitch_px + 115) as usize]
		if (bf_cor & 0xFF) < 180 or (bf_in & 0xFF) > 10 then return 59 end

		args.out_hash = fnv1a_u32(fb, 120 * pitch_px)

		bf.free_pipeline(&dev, ui2d.pack_handle(pipe.id, pipe.gen))
		bf.free_texture(&dev, &rt_tex)
		bf.free_slab(&dev, &slab)
		bf.close(&dev)
		return 0
	end

end
EOF

./hydro compile "$TMP/rt.hydro" -o "$TMP/rt.asm"

cat > "$TMP/main.asm" <<EOF
import "std/host_exe.asm" as host
import "std/mem.hydro" as smem
import "std/fmt.hydro" as fmt
import "std/os/io.asm" as osio
import "std/image/image.hydro" as img
import "std/image/pixel.hydro" as ipx
import "std/compress/lz4.hydro" as lz4
import "std/compress/lz4_frame.hydro" as lz4f
import "std/compress/zstd.hydro" as zstd
import "std/compress/corphish.hydro" as crph
import "std/hash/crc32c.hydro" as crc32c
import "std/hash/xxhash.hydro" as xxh
import "std/crypto/blake3.hydro" as blake3
import "std/storage/spk.hydro" as spk
import "std/os/window.asm" as oswin
import "std/os/linux_window.asm" as lwin
import "std/os/wayland.asm" as wl
import "std/os/x11.asm" as x11c
import "std/os/linux.asm" as lnx
import "std/bifrost/types.asm" as bt
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/ui2d.hydro" as ui2d
import "std/bifrost/ui2d_shaders.hydro" as uish
import "std/gpu/cpu/abi.hydro" as cabi
import "$TMP/rt.asm" as rt

if_arch aarch64
	CPU_ISA = cabi.CPU_ISA_NEON
else
	CPU_ISA = cabi.CPU_ISA_SSE2
end

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

align 16
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, err @ abi.s0
		frame save abi.lr, abi.s0, locals(args: rt.Ui2dTestArgs, hbuf: u8[32]), align 16
			addr_stack @a0, frame.args
			a1 = 0
			movi @a2, rt.Ui2dTestArgs.SIZE
			invoke smem.set

			t0:32 = bt.ProgramKind.NATIVE
			mem32[stack + frame.args + rt.Ui2dTestArgs.vs + bt.Program.kind] = t0:32
			mem32[stack + frame.args + rt.Ui2dTestArgs.fs + bt.Program.kind] = t0:32
			t0:32 = CPU_ISA
			mem32[stack + frame.args + rt.Ui2dTestArgs.vs + bt.Program.isa_id] = t0:32
			mem32[stack + frame.args + rt.Ui2dTestArgs.fs + bt.Program.isa_id] = t0:32
			addr @t0, sh_vs
			mem64[stack + frame.args + rt.Ui2dTestArgs.vs + bt.Program.code_ptr] = t0
			addr @t0, sh_fs
			mem64[stack + frame.args + rt.Ui2dTestArgs.fs + bt.Program.code_ptr] = t0
			addr @t0, g_dev_arena
			mem64[stack + frame.args + rt.Ui2dTestArgs.dev_arena] = t0
			addr @t0, g_batches
			mem64[stack + frame.args + rt.Ui2dTestArgs.batches] = t0

			addr_stack @a0, frame.args
			invoke rt.run_all
			err := r0
			if err:32 == 0 then
				addr_stack @a0, frame.hbuf
				a1 = 32
				a2 = mem64[stack + frame.args + rt.Ui2dTestArgs.out_hash]
				invoke fmt.u64_hex
				a2 := r0
				addr_stack @a1, frame.hbuf
				t0 = 10
				mem8[a1 + a2] = t0:32
				a2 += 1
				a0 = 1
				invoke osio.write_all
			end
			r0 := err
		end
		ret
	end

align 256
sh_vs: emit uish.ui2d_vs as cpu
align 256
sh_fs: emit uish.ui2d_fs as cpu

emit_once smem.text
emit_once fmt.text
emit_once osio.text
emit_once lnx.text
emit_once lnx.ipc
emit_once lnx.net
emit_once wl.text
emit_once x11c.text
emit_once lwin.text
emit_once oswin.text
emit_once img.text
emit_once ipx.text
emit_once lz4.text
emit_once xxh.rodata
emit_once xxh.text
emit_once lz4f.text
emit_once crc32c.rodata
emit_once crc32c.text
emit_once blake3.text
emit_once zstd.text
emit_once crph.rodata
emit_once crph.text
emit_once spk.decode
emit_once bfa.core
emit_once ui2d.text
emit_once rt.text
align 16
emit_once rt.rodata

align host.PAGE_SIZE
text_end:
region bss, nobits, address=text_end
	g_dev_arena: reserve u8[65536], align=16
	g_batches:   reserve u8[64 * ui2d.UiBatch.SIZE], align=16
mem_end:
end
EOF

./sapphire build --target sysv_x64 "$TMP/main.asm" -o "$TMP/run_x64"
./sapphire build --target aapcs64 "$TMP/main.asm" -o "$TMP/run_a64"
chmod +x "$TMP/run_x64" "$TMP/run_a64"

H_X64=$(run_x64 "$TMP/run_x64")
H_A64=$(run_a64 "$TMP/run_a64")
echo "  sysv_x64 hash: $H_X64"
echo "  aapcs64  hash: $H_A64"
test "$H_X64" = "$H_A64" || { echo "FAIL: x64 != a64 hash ($H_X64 vs $H_A64)" >&2; exit 1; }

echo "=== 2. Adreno A7xx VGPR Budget Check (ui2d_fs <= 24 VGPRs) ==="
cat > "$TMP/adreno_check.asm" <<'EOF'
import "std/bifrost/ui2d_shaders.hydro" as uish
align 256
vs_a7: emit uish.ui2d_vs as adreno_a7xx
align 256
fs_a7: emit uish.ui2d_fs as adreno_a7xx
assert vs_a7.FULLREGS <= 24
assert fs_a7.FULLREGS <= 24
EOF
./sapphire build --target aapcs64 "$TMP/adreno_check.asm" -o "$TMP/adreno_check.bin"
echo "PASS: Adreno A7xx ui2d_vs & ui2d_fs verified <= 24 VGPRs!"
echo "PASS: test_std_milotic_upstreams.sh"
