#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
HOST_ARCH="$(uname -m)"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_std_gfx_blur_surface.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import & 6-ABI Proofs (blur.asm + surface.asm) ==="
cat > "$TMP/imp_only.asm" <<'EOF'
import "std/draw2d/blur.hydro" as blur
import "std/draw2d/surface.hydro" as surf
EOF
for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/imp_only.asm" -o "$TMP/imp_$abi.bin"
	[ "$(wc -c < "$TMP/imp_$abi.bin")" -eq 0 ] || { echo "FAIL: 0-byte import on $abi"; exit 1; }
	for mod in std/draw2d/blur.hydro std/draw2d/surface.hydro; do
		out="$("$SAPPHIRE" check --target "$abi" --check-unemitted --std-pin --pin-safe --lint --fmt "$mod")"
		echo "$out" | grep -q "0 violated, 0 unproven, 0 findings" || {
			echo "FAIL: 6-ABI check on $mod ($abi):"
			echo "$out"
			exit 1
		}
	done
done
echo "  PASS: 0-byte import & 100% contracts PROVEN (0 findings) across all 6 ABIs"

echo "=== 2. Dual-Arch Runtime & Cross-Arch Bit-Parity Tests ==="
cat > "$TMP/suite.hydro" <<'EOF'
import "std/draw2d/blit.hydro" as blit
import "std/draw2d/color.hydro" as col
import "std/draw2d/blur.hydro" as blur
import "std/draw2d/surface.hydro" as surf

export struct GfxArena
	fb:       [4096]u32        // 64x64 primary ARGB framebuffer
	src_tex:  [1024]u32        // 32x32 source texture for Retina blit & crossfade
	alt_tex:  [1024]u32        // 32x32 second source for crossfade
	scratch:  [16384]u32       // 64 KiB scratch for blur rows / pyramid / corner clip
	hashes:   [16]u64          // FNV-1a 64-bit hashes per subtest for cross-arch bit-parity
end

region text

function fnv1a_u32(ptr: *const u32, count: u64): u64
	local h: u64 = 0xCBF29CE484222325
	local i: u64 = 0
	while i < count do
		local v: u64 = ptr[i] as u64
		h = h ^ (v & 0xFF);         h = h * 0x100000001B3
		h = h ^ ((v >> 8) & 0xFF);  h = h * 0x100000001B3
		h = h ^ ((v >> 16) & 0xFF); h = h * 0x100000001B3
		h = h ^ ((v >> 24) & 0xFF); h = h * 0x100000001B3
		i = i + 1
	end
	return h
end

function clear_u32(ptr: *u32, count: u64, val: u32)
	local i: u64 = 0
	while i < count do
		ptr[i] = val
		i = i + 1
	end
end

export function run_all(a: *GfxArena): u64
	local bs: blit.BlitSurface
	if blit.surface_init(&bs, &a.fb[0], 64, 64, 64) ~= 0 then
		return 1
	end

	// ---- 1. 16x AA rounded & bordered boxes + bevel ----
	clear_u32(&a.fb[0], 4096, 0)
	local square: surf.CornerBoxSpec = { width = 3, height = 3, fill_top_argb = 0x80CC4433, fill_bottom_argb = 0x80CC4433, ..0 }
	surf.draw_bordered_box_ex(&bs, &square)
	if a.fb[0] ~= 0x80CC4433 or a.fb[65] ~= 0x80CC4433 then return 13 end
	clear_u32(&a.fb[0], 4096, 0xFFF0F2F5)
	local rbox: surf.RoundedBoxSpec
	rbox.x = 4; rbox.y = 4; rbox.width = 24; rbox.height = 20; rbox.radius_px = 6; rbox._pad = 0
	rbox.fill_top = 0xFF4A90E2; rbox.fill_bottom = 0xFF1D5BBF
	rbox.border_color = 0xFF0E3A80; rbox.highlight_color = 0x40FFFFFF
	surf.draw_bordered_box(&bs, &rbox)
	// Center pixel must be filled (not background), outer corner (4,4) must stay background
	if a.fb[14 * 64 + 16] == 0xFFF0F2F5 then return 10 end
	if a.fb[4 * 64 + 4] ~= 0xFFF0F2F5 then return 11 end

	local cbox: surf.CornerBoxSpec
	cbox.x = 32; cbox.y = 8; cbox.width = 26; cbox.height = 22
	cbox.radius_tl = 8; cbox.radius_tr = 2; cbox.radius_br = 8; cbox.radius_bl = 2
	cbox.fill_top_argb = 0xE0FF9933; cbox.fill_bottom_argb = 0xE0CC4400
	cbox.border_argb = 0xFF551100; cbox.border_width_px = 2
	cbox.border_sides_mask = surf.BORDER_SIDE_ALL | surf.BOX_FLAG_OUTSET_BEVEL
	cbox.inner_highlight_argb = 0x30FFFFFF
	surf.draw_bordered_box_ex(&bs, &cbox)
	if a.fb[18 * 64 + 44] == 0xFFF0F2F5 then return 12 end
	a.hashes[0] = fnv1a_u32(&a.fb[0], 4096)

	// ---- 2. Corner clip save & restore round-trip ----
	local pre_hash: u64 = a.hashes[0]
	local clip: surf.CornerClipSpec
	clip.x = 10; clip.y = 10; clip.width = 40; clip.height = 40
	clip.radius_tl = 8; clip.radius_tr = 8; clip.radius_br = 8; clip.radius_bl = 8
	clip.buf = &a.scratch[0] as u64
	if surf.corner_clip_bytes(&clip) == 0 then return 20 end
	surf.corner_clip_save(&bs, &clip)
	// Paint over corner (10,10) then restore
	a.fb[10 * 64 + 10] = 0xFF00FF00
	surf.corner_clip_restore(&bs, &clip)
	if fnv1a_u32(&a.fb[0], 4096) ~= pre_hash then return 21 end
	a.hashes[1] = fnv1a_u32(&a.fb[0], 4096)

	// ---- 3. Retina blit (1:1 linear rounded + downscale) & crossfade ----
	local y: u32 = 0
	while y < 32 do
		local x: u32 = 0
		while x < 32 do
			local r: u32 = (x * 8) & 0xFF
			local g: u32 = (y * 8) & 0xFF
			a.src_tex[(y * 32 + x) as u64] = 0xFF000000 | (r << 16) | (g << 8) | 0x80
			a.alt_tex[(y * 32 + x) as u64] = 0xFF204060 | ((255 - r) << 16)
			x = x + 1
		end
		y = y + 1
	end
	clear_u32(&a.fb[0], 4096, 0xFF101820)
	local rblit: surf.RetinaBlitSpec
	rblit.src_pixels = &a.src_tex[0] as u64
	rblit.src_width = 32; rblit.src_height = 32; rblit.src_stride_px = 32
	rblit.dst_x = 4; rblit.dst_y = 4; rblit.dst_width = 24; rblit.dst_height = 24
	rblit.corner_radius = 5; rblit.flags = surf.BLIT_FLAG_BILINEAR; rblit._pad = 0
	surf.blit_retina(&bs, &rblit)
	if a.fb[16 * 64 + 16] == 0xFF101820 then return 30 end
	if a.fb[4 * 64 + 4] ~= 0xFF101820 then return 31 end

	// Crossfade uses (x, y) in BOTH dst and prev/next buffers (keep strictly inside 32x32 src_tex/alt_tex!)
	clear_u32(&a.fb[0], 4096, 0xFF101820)
	local xfade: surf.CrossfadeRectSpec
	xfade.prev_pixels = &a.src_tex[0] as u64
	xfade.next_pixels = &a.alt_tex[0] as u64
	xfade.src_stride_px = 32
	xfade.x = 4; xfade.y = 4; xfade.width = 24; xfade.height = 24
	xfade.alpha_u8 = 128; xfade._pad = 0
	surf.crossfade_xrgb_rect(&bs, &xfade)
	if a.fb[16 * 64 + 16] == 0xFF101820 then return 32 end
	a.hashes[2] = fnv1a_u32(&a.fb[0], 4096)

	// ---- 4. Separable box blur + linear-light backdrop blur + CSS Gaussian ----
	clear_u32(&a.fb[0], 4096, 0xFF000000)
	local py: u32 = 16
	while py < 48 do
		local px: u32 = 16
		while px < 48 do
			a.fb[(py * 64 + px) as u64] = 0xFFFFFFFF
			px = px + 1
		end
		py = py + 1
	end
	blur.box_separable(&a.fb[0], 64, 64, 64, 3, &a.scratch[0])
	// Edge pixel (15, 32) should now be strictly between 0 and 255
	local edge_box: u32 = a.fb[32 * 64 + 15] & 0xFF
	if edge_box == 0 or edge_box == 255 then return 40 end
	a.hashes[3] = fnv1a_u32(&a.fb[0], 4096)

	// Reset sharp white square and run linear-light Gaussian CSS blur
	clear_u32(&a.fb[0], 4096, 0xFF000000)
	py = 16
	while py < 48 do
		local px: u32 = 16
		while px < 48 do
			a.fb[(py * 64 + px) as u64] = 0xFFFFFFFF
			px = px + 1
		end
		py = py + 1
	end
	blur.gaussian_css(&a.fb[0], 64, 64, 64, 4, &a.scratch[0])
	local edge_lin: u32 = a.fb[32 * 64 + 15] & 0xFF
	if edge_lin == 0 or edge_lin == 255 then return 41 end
	a.hashes[4] = fnv1a_u32(&a.fb[0], 4096)

	// ---- 5. Pyramid Gaussian CSS rect blur (with rounded mask & grade) ----
	local plan: blur.BlurPyramidPlan
	blur.plan_pyramid(48, 48, 8, &plan)
	if plan.dw == 0 or plan.dh == 0 then return 50 end

	local grect: blur.BlurGaussRectSpec
	grect.box_x0 = 8; grect.box_y0 = 8; grect.box_w = 48; grect.box_h = 48
	grect.r_tl = 6; grect.r_tr = 6; grect.r_br = 6; grect.r_bl = 6
	grect.sigma_px = 6; grect.flags = blur.FLAG_OPAQUE
	grect.scratch_ptr = &a.scratch[0] as u64
	grect.scratch_bytes = 65536
	grect.src_x0 = 0; grect.src_y0 = 0; grect.src_w = 64; grect.src_h = 64
	blur.gaussian_css_rect(&bs, &grect)
	a.hashes[5] = fnv1a_u32(&a.fb[0], 4096)

	// ---- 6. Analytic SDF drop shadows (draw_elevation_shadow + _ex) ----
	clear_u32(&a.fb[0], 4096, 0xFFFFFFFF)
	local sh: blur.ShadowSpec
	sh.x = 16; sh.y = 14; sh.width = 32; sh.height = 24
	sh.corner_radius = 6; sh.offset_y = 4; sh.spread = 8; sh.alpha = 160
	blur.draw_elevation_shadow(&bs, &sh)
	// Below the shadow rect at (32, 42) must be darkened (< 0xFF)
	if (a.fb[42 * 64 + 32] & 0xFF) >= 0xF8 then return 60 end
	a.hashes[6] = fnv1a_u32(&a.fb[0], 4096)

	local shx: blur.ShadowSpecEx
	shx.x = 16; shx.y = 14; shx.width = 32; shx.height = 24
	shx.corner_radius = 6; shx.offset_y = 4; shx.spread = 8; shx.alpha = 140
	shx.offset_x = 3; shx.color_rgb = 0x00103060
	blur.draw_elevation_shadow_ex(&bs, &shx)
	a.hashes[7] = fnv1a_u32(&a.fb[0], 4096)

	// ---- 7. Helper to hash framebuffer after assembly-level draw_line_segment (7-arg C ABI) ----
	return 0
end

export function hash_fb_into(a: *GfxArena, slot: u64): u64
	local h: u64 = fnv1a_u32(&a.fb[0], 4096)
	a.hashes[slot] = h
	// Verify diagonal midpoint (32, 32) and 3px stroke neighbors (32, 31) & (31, 32) were drawn,
	// while off-line pixel (32, 28) stays white.
	if a.fb[32 * 64 + 32] == 0xFFFFFFFF then
		return 70
	end
	if a.fb[31 * 64 + 32] == 0xFFFFFFFF or a.fb[32 * 64 + 31] == 0xFFFFFFFF then
		return 71
	end
	if a.fb[28 * 64 + 32] ~= 0xFFFFFFFF then
		return 72
	end
	return 0
end
end
EOF

"$HYDRO" compile "$TMP/suite.hydro" -o "$TMP/suite.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys
import "std/math/fixed.hydro" as mf
import "std/draw2d/blit.hydro" as blit
import "std/draw2d/color.hydro" as col
import "std/draw2d/blur.hydro" as blur
import "std/draw2d/surface.hydro" as surf
import "$TMP/suite.asm" as suite

org hex.ORG_BASE
emit hex.header_wx(entry=_start, text_end=text_end, mem_end=mem_end)

region text, align=16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, t0 @ abi.t0, sv0 @ abi.s0
		frame save abi.lr, abi.s0, locals(bs: blit.BlitSurface), align 16
			addr @a0, arena
			invoke suite.run_all
			sv0 := r0
			if sv0 == 0 then
				// Test 7-arg surf.draw_line_segment from (8,8) to (56,56), thickness 3px (Q4)
				addr_stack @a0, frame.bs
				addr @a1, arena
				a2 = 64
				a3 = 64
				a4 = 64
				invoke blit.surface_init
				// Clear fb to white first (reuse arena.fb)
				addr @a0, arena
				a1 = 4096
				movi @t0, 0xFFFFFFFF
				while a1 ~= 0 do
					mem32[a0] = t0:32
					a0 += 4
					a1 -= 1
				end
				addr_stack @a0, frame.bs
				a1 = 8 << 4
				a2 = 8 << 4
				a3 = 56 << 4
				a4 = 56 << 4
				a5 = 3 << 4
				movi @t0, 0xFFCC2211
				if_arch aarch64
					mov w6, @t0:32
					bl surf.draw_line_segment
				elseif_arch x86_64
					sub rsp, 16
					mov dword [rsp], @t0:32
					call surf.draw_line_segment
					add rsp, 16
				end
				addr @a0, arena
				a1 = 8
				invoke suite.hash_fb_into
				sv0 := r0
			end
			if sv0 == 0 then
				a0 = 1
				addr @a1, arena
				movi @t0, suite.GfxArena.hashes
				a1 += t0
				a2 = 72
				sys_trap lsys.SYS_WRITE
			end
			a0 := sv0
			sys_trap lsys.SYS_EXIT
		end
	end
	emit suite.text
	emit surf.text
	emit blur.text
	emit blit.text
	emit col.text
	emit mf.text
end

emit text
emit col.rodata
emit mf.rodata
align 4096
text_end:

region bss, address=text_end
	arena: reserve u8[suite.GfxArena.SIZE], align=16
mem_end:
end
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/run_x64"
chmod +x "$TMP/run_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/run_a64"
chmod +x "$TMP/run_a64"

if [ "$HOST_ARCH" = "x86_64" ]; then
	"$TMP/run_x64" > "$TMP/out_x64.bin"
	echo "  PASS: sysv_x64 blur + surface runtime (8 subtests)"
	if command -v qemu-aarch64 >/dev/null 2>&1; then
		qemu-aarch64 "$TMP/run_a64" > "$TMP/out_a64.bin"
		cmp "$TMP/out_x64.bin" "$TMP/out_a64.bin"
		echo "  PASS: aapcs64 QEMU bit-identical framebuffer hashes (64B)"
	fi
elif [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
	"$TMP/run_a64" > "$TMP/out_a64.bin"
	echo "  PASS: aapcs64 blur + surface runtime (8 subtests)"
fi

echo "=== ALL STD GFX BLUR + SURFACE TESTS PASSED ==="
