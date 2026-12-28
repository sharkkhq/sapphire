#!/usr/bin/env bash
# tests/test_std_image_metrics.sh — Dual-Arch (sysv_x64 + aapcs64) verification of std/image/metrics
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

source "$SCRIPT_DIR/test_common.sh"

KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_image_metrics.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
ALL6="sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64"

echo "=== 1. Zero-Byte Import Guarantee (6 ABIs) ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/image/metrics.hydro" as m
EOF
for abi in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$KY" build --target "$abi" "$TMP/imp.asm" -o "$TMP/imp_${abi}.bin"
	sz="$(wc -c < "$TMP/imp_${abi}.bin")"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: std/image/metrics.hydro emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done
echo "PASS: 0-byte import verified on all 6 ABIs."

echo "=== 2. Layer 1 Freestanding Check ==="
for f in std/image/metrics.hydro std/image/metrics.hydro; do
	if sed 's|//.*||' "$ROOT/$f" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $f contains syscall/svc/sys_trap"
		exit 1
	fi
	if sed 's|//.*||' "$ROOT/$f" | grep -qE 'std/(os|abi/linux)|vm\.alloc|alloc_rw|thr\.spawn|os/pool'; then
		echo "FAIL: $f contains OS import or hidden allocation"
		exit 1
	fi
done
if grep -nE '^\s*import\s' "$ROOT/std/image/metrics.hydro" | grep -vq 'std/math/f64_bits.hydro'; then
	echo "FAIL: std/image/metrics.hydro imports non-Layer-1 dependency"
	exit 1
fi
echo "PASS: std/image/metrics is freestanding Layer 1."

echo "=== 3. 6-ABI Contract / Pin-Safe / Lint / Fmt Proofs ==="
OUT="$("$KY" check --target "$ALL6" --check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/std/image/metrics.hydro")"
CLEAN="$(echo "$OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)"
if [ "$CLEAN" -ne 6 ]; then
	echo "$OUT"
	echo "FAIL: metrics.asm clean summaries=$CLEAN/6"
	exit 1
fi
echo "PASS: std/image/metrics.hydro proven with 0 findings on all 6 ABIs."

echo "=== 4. Reproducible Hydro Source Parity ==="
"$HYDRO" check -t portable std/image/metrics.hydro >/dev/null
"$HYDRO" compile -t portable --reproducible std/image/metrics.hydro -o "$TMP/repro.asm"
compare_hydro_assembly "$KY" std/image/metrics.hydro "$TMP/repro.asm"
echo "PASS: metrics.hydro -> metrics.asm reproducible."

echo "=== 5. Dual-Arch Runtime Tests (sysv_x64 + aapcs64) ==="
cat > "$TMP/m_rt.hydro" <<'EOF'
import "std/image/metrics.hydro" as m

region text

function _ptr(b: *u8, off: u64): *u8
	return ((b as u64) + off) as *u8
end

function _abs(x: f64): f64
	if x < 0.0 then
		return -x
	end
	return x
end

function _set_px(buf: *u8, w: u32, x: u32, y: u32, r: u8, g: u8, b: u8, a: u8)
	local o: u64 = ((y as u64) * (w as u64) + (x as u64)) * 4
	buf[o] = r
	buf[o + 1] = g
	buf[o + 2] = b
	buf[o + 3] = a
end

function _fill_pattern(buf: *u8, w: u32, h: u32, dr: i64, dg: i64, db: i64)
	local y: u32 = 0
	while y < h do
		local x: u32 = 0
		while x < w do
			local r: i64 = (((x * 7 + y * 3) % 200) as i64) + 20 + dr
			local g: i64 = (((x * 3 + y * 5) % 200) as i64) + 20 + dg
			local b: i64 = (((x * 5 + y * 7) % 200) as i64) + 20 + db
			if r < 0 then r = 0 end
			if r > 255 then r = 255 end
			if g < 0 then g = 0 end
			if g > 255 then g = 255 end
			if b < 0 then b = 0 end
			if b > 255 then b = 255 end
			_set_px(buf, w, x, y, r as u8, g as u8, b as u8, 255)
			x = x + 1
		end
		y = y + 1
	end
end

export function run_metrics_tests(base: *u8): i64
	// Memory layout in 512 KiB BSS scratch:
	//   0..16384    : ref RGBA (32x32x4 = 4096)
	//   16384..32768: cand RGBA (32x32x4 = 4096)
	//   32768..49152: map f32 (32x32x4 = 4096)
	//   49152..65536: magma RGBA (32x32x4 = 4096)
	//   65536..524288: work scratch (458752 B)
	local ref_b: *u8 = _ptr(base, 0)
	local cand_b: *u8 = _ptr(base, 16384)
	local map_f: *f32 = _ptr(base, 32768) as *f32
	local magma_b: *u8 = _ptr(base, 49152)
	local scr: *u8 = _ptr(base, 65536)
	local scr_len: u64 = 458752

	local w: u32 = 32
	local h: u32 = 32
	_fill_pattern(ref_b, w, h, 0, 0, 0)
	_fill_pattern(cand_b, w, h, 0, 0, 0)

	local d: m.CompareDesc
	d.ref_rgba = ref_b as *const u8
	d.cand_rgba = cand_b as *const u8
	d.width = w
	d.height = h
	d.ref_stride = 0
	d.cand_stride = 0
	d.roi_x = 0
	d.roi_y = 0
	d.roi_w = 0
	d.roi_h = 0
	d.ignore_rects = nil
	d.ignore_count = 0
	d.tolerance = 0

	// 1. Identical images: exact pixel_diff, SSIM == 1.0, FLIP == 0.0
	local pd: m.PixelDiffResult
	if m.pixel_diff(&d, &pd) ~= m.OK then return 10 end
	if pd.exact_match ~= 1 or pd.changed_pixels ~= 0 or pd.total_pixels ~= 1024 then return 11 end
	if pd.mae_rgb ~= 0.0 or pd.rmse_rgb ~= 0.0 or pd.psnr_db ~= 999.0 then return 12 end
	if pd.hist0 ~= 1024 then return 13 end

	local wk: m.MetricWork
	wk.scratch = scr
	wk.scratch_len = scr_len
	wk.out_map_f32 = map_f
	wk.param_f64 = 67.0

	local ss: m.SsimResult
	if m.ssim(&d, &wk, &ss) ~= m.OK then return 14 end
	if _abs(ss.mean - 1.0) > 1.0e-5 or _abs(ss.min_val - 1.0) > 1.0e-5 or ss.dssim > 1.0e-5 then return 15 end
	if _abs(ss.luminance - 1.0) > 1.0e-5 or _abs(ss.contrast - 1.0) > 1.0e-5 or _abs(ss.structure - 1.0) > 1.0e-5 then return 16 end

	local fl: m.FlipResult
	if m.flip_ldr(&d, &wk, &fl) ~= m.OK then return 17 end
	if fl.mean ~= 0.0 or fl.max_val ~= 0.0 or fl.weighted_median ~= 0.0 or fl.p95 ~= 0.0 then return 18 end

	// 2. Constant +10 R, -6 G, +2 B shift -> exact MAE, bias, tolerance, PSNR, SSIM, FLIP
	_fill_pattern(cand_b, w, h, 10, -6, 2)
	d.tolerance = 8
	if m.pixel_diff(&d, &pd) ~= m.OK then return 20 end
	if pd.exact_match ~= 0 or pd.changed_pixels ~= 1024 or pd.changed_gt_tol ~= 1024 then return 21 end
	if _abs(pd.mae_r - 10.0) > 1.0e-6 or _abs(pd.bias_r - 10.0) > 1.0e-6 then return 22 end
	if _abs(pd.mae_g - 6.0) > 1.0e-6 or _abs(pd.bias_g + 6.0) > 1.0e-6 then return 23 end
	if _abs(pd.mae_b - 2.0) > 1.0e-6 or _abs(pd.bias_b - 2.0) > 1.0e-6 then return 24 end
	if pd.max_abs_diff ~= 10 or pd.hist9_32 ~= 1024 then return 25 end
	// MSE = (100 + 36 + 4)/3 = 46.6667 -> RMSE = 6.8313, PSNR = 31.44 dB
	if _abs(pd.rmse_rgb - 6.8313005) > 1.0e-4 then return 26 end
	if _abs(pd.psnr_db - 31.4407) > 1.0e-2 then return 27 end

	// 3. Localized bright defect + ignore_rect masking
	_fill_pattern(cand_b, w, h, 0, 0, 0)
	local y: u32 = 8
	while y < 16 do
		local x: u32 = 8
		while x < 16 do
			_set_px(cand_b, w, x, y, 255, 0, 255, 255)
			x = x + 1
		end
		y = y + 1
	end
	d.tolerance = 0
	if m.pixel_diff(&d, &pd) ~= m.OK then return 30 end
	if pd.changed_pixels ~= 64 then return 31 end
	if m.ssim(&d, &wk, &ss) ~= m.OK then return 32 end
	if ss.mean >= 0.99 or ss.min_val >= 0.6 then return 33 end
	if m.flip_ldr(&d, &wk, &fl) ~= m.OK then return 34 end
	if fl.mean <= 0.01 or fl.max_val <= 0.5 or fl.p95 <= 0.1 then return 35 end
	if fl.max_x < 6 or fl.max_x > 18 or fl.max_y < 6 or fl.max_y > 18 then return 36 end

	// Mask out the 8x8 defect with ignore_rects -> pixel_diff becomes exact match!
	local ign: m.Rect
	ign.x = 8
	ign.y = 8
	ign.w = 8
	ign.h = 8
	d.ignore_rects = &ign as *const m.Rect
	d.ignore_count = 1
	if m.pixel_diff(&d, &pd) ~= m.OK then return 37 end
	if pd.exact_match ~= 1 or pd.total_pixels ~= 960 then return 38 end
	d.ignore_rects = nil
	d.ignore_count = 0

	// 4. Magma heatmap rendering monotonicity (0.0 -> dark, 0.5 -> mid magenta, 1.0 -> bright yellow)
	map_f[0] = 0.0
	map_f[1] = 0.5
	map_f[2] = 1.0
	if m.flip_to_magma_rgba8(map_f as *const f32, 3, 1, magma_b) ~= m.OK then return 40 end
	if magma_b[0] > 5 or magma_b[3] ~= 255 then return 41 end
	if magma_b[4] < 150 or magma_b[7] ~= 255 then return 42 end
	if magma_b[8] < 245 or magma_b[9] < 245 or magma_b[11] ~= 255 then return 43 end

	// 5. Adversarial edge cases: 1x1, 3x3 odd npix + unaligned scratch + exact scratch sizing,
	//    NaN/huge ppd, half-ROI rejection, out_map aliasing rejection, NaN magma input
	local d1: m.CompareDesc
	d1.ref_rgba = ref_b as *const u8
	d1.cand_rgba = cand_b as *const u8
	d1.width = 1
	d1.height = 1
	d1.ref_stride = 0
	d1.cand_stride = 0
	d1.roi_x = 0
	d1.roi_y = 0
	d1.roi_w = 0
	d1.roi_h = 0
	d1.ignore_rects = nil
	d1.ignore_count = 0
	d1.tolerance = 0

	// 1x1 with unaligned scratch+1 and exact scratch sizes
	local n1_s: u64 = m.ssim_scratch_size(1, 1)
	local n1_f: u64 = m.flip_scratch_size(1, 1, 67000)
	wk.scratch = _ptr(scr, 1)
	wk.scratch_len = n1_s
	wk.out_map_f32 = nil
	wk.param_f64 = 67.0
	if m.ssim(&d1, &wk, &ss) ~= m.OK then return 55 end
	wk.scratch_len = n1_f
	if m.flip_ldr(&d1, &wk, &fl) ~= m.OK then return 56 end

	// 3x3 odd npix with fractional ppd 22.2144999 (exact scratch sizing) + NaN/huge ppd clamping
	d1.width = 3
	d1.height = 3
	local n3_f: u64 = m.flip_scratch_size(3, 3, 22214)
	wk.scratch = _ptr(scr, 3)
	wk.scratch_len = n3_f
	wk.param_f64 = 22.2144999
	if m.flip_ldr(&d1, &wk, &fl) ~= m.OK then return 57 end
	// NaN ppd defaults to 67.0 safely
	local zero_f: f64 = 0.0
	local nan_f64: f64 = zero_f / zero_f
	wk.scratch = scr
	wk.scratch_len = m.flip_scratch_size(3, 3, 67000)
	wk.param_f64 = nan_f64
	if m.flip_ldr(&d1, &wk, &fl) ~= m.OK then return 58 end
	if _abs(fl.ppd_used - 67.0) > 1.0e-6 then return 59 end

	// Half-specified ROI rejected
	d1.roi_w = 2
	d1.roi_h = 0
	if m.pixel_diff(&d1, &pd) ~= m.ERR_INVALID then return 60 end
	d1.roi_w = 0

	// out_map_f32 aliasing scratch rejected
	wk.scratch = scr
	wk.scratch_len = m.ssim_scratch_size(3, 3)
	wk.out_map_f32 = _ptr(scr, 16) as *f32
	if m.ssim(&d1, &wk, &ss) ~= m.ERR_INVALID then return 61 end
	wk.out_map_f32 = nil

	// NaN in flip_to_magma_rgba8 safely maps to dark stop 0
	map_f[0] = nan_f64 as f32
	if m.flip_to_magma_rgba8(map_f as *const f32, 1, 1, magma_b) ~= m.OK then return 62 end
	if magma_b[0] > 5 or magma_b[3] ~= 255 then return 63 end

	// 6. Negative argument & small buffer rejection
	if m.pixel_diff(nil, &pd) ~= m.ERR_INVALID then return 50 end
	if m.ssim_scratch_size(0, 10) ~= 0 then return 51 end
	if m.flip_scratch_size(10, 0, 67000) ~= 0 then return 52 end
	wk.scratch_len = 64
	if m.ssim(&d, &wk, &ss) ~= m.ERR_BUFFER then return 53 end
	if m.flip_ldr(&d, &wk, &fl) ~= m.ERR_BUFFER then return 54 end
	return 0
end

end
EOF

"$HYDRO" compile -t portable "$TMP/m_rt.hydro" -o "$TMP/m_rt.asm"

cat > "$TMP/m_host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/math/f64_bits.hydro" as fb
import "std/image/metrics.hydro" as m
import "$TMP/m_rt.asm" as rt

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			addr @a0, bss_scratch
			invoke rt.run_metrics_tests
			a0 := r0
			invoke osproc.exit
		end
		ret
	end

emit osproc.text
emit fb.text
emit m.text
emit rt.text

align 0x1000
text_end:

region bss, nobits
bss_scratch: reserve u8[524288]
end
emit bss
mem_end:
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts -I "$TMP" "$TMP/m_host.asm" >/dev/null
"$KY" build --target sysv_x64 -I "$TMP" "$TMP/m_host.asm" -o "$TMP/m_x64"
"$KY" build --target aapcs64 -I "$TMP" "$TMP/m_host.asm" -o "$TMP/m_a64"
chmod +x "$TMP/m_x64" "$TMP/m_a64"

set +e
run_x64 "$TMP/m_x64"
rc_x64=$?
run_a64 "$TMP/m_a64"
rc_a64=$?
set -e
if [ "$rc_x64" -ne 0 ]; then
	echo "FAIL: sysv_x64 runtime tests failed with code $rc_x64"
	exit 1
fi
echo "PASS: sysv_x64 runtime tests"
if [ "$rc_a64" -ne 0 ]; then
	echo "FAIL: aapcs64 runtime tests failed with code $rc_a64"
	exit 1
fi
echo "PASS: aapcs64 runtime tests"

echo "=== ALL std/image/metrics TESTS PASSED ==="
