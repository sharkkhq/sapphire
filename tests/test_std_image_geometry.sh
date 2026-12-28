#!/usr/bin/env bash
# tests/test_std_image_geometry.sh — Dual-Arch (sysv_x64 + aapcs64) verification of std/image/geometry
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

source "$SCRIPT_DIR/test_common.sh"

KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_image_geometry.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
ALL6="sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64"

echo "=== 1. Zero-Byte Import Guarantee (6 ABIs) ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/image/geometry.hydro" as g
EOF
for abi in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$KY" build --target "$abi" "$TMP/imp.asm" -o "$TMP/imp_${abi}.bin"
	sz="$(wc -c < "$TMP/imp_${abi}.bin")"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: std/image/geometry.hydro emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done
echo "PASS: 0-byte import verified on all 6 ABIs."

echo "=== 2. Layer 1 Freestanding Check ==="
for f in std/image/geometry.hydro std/image/geometry.hydro; do
	if sed 's|//.*||' "$ROOT/$f" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $f contains syscall/svc/sys_trap"
		exit 1
	fi
	if sed 's|//.*||' "$ROOT/$f" | grep -qE 'std/(os|abi/linux)|vm\.alloc|alloc_rw|thr\.spawn|os/pool'; then
		echo "FAIL: $f contains OS import or hidden allocation"
		exit 1
	fi
done
if grep -nE '^\s*import\s' "$ROOT/std/image/geometry.hydro" | grep -vq 'std/math/f64_bits.hydro'; then
	echo "FAIL: std/image/geometry.hydro imports non-Layer-1 dependency"
	exit 1
fi
echo "PASS: std/image/geometry is freestanding Layer 1."

echo "=== 3. 6-ABI Contract / Pin-Safe / Lint / Fmt Proofs ==="
OUT="$("$KY" check --target "$ALL6" --check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/std/image/geometry.hydro")"
CLEAN="$(echo "$OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)"
if [ "$CLEAN" -ne 6 ]; then
	echo "$OUT"
	echo "FAIL: geometry.asm clean summaries=$CLEAN/6"
	exit 1
fi
echo "PASS: std/image/geometry.hydro proven with 0 findings on all 6 ABIs."

echo "=== 4. Reproducible Hydro Source Parity ==="
"$HYDRO" check -t portable std/image/geometry.hydro >/dev/null
"$HYDRO" compile -t portable --reproducible std/image/geometry.hydro -o "$TMP/repro.asm"
compare_hydro_assembly "$KY" std/image/geometry.hydro "$TMP/repro.asm"
echo "PASS: geometry.hydro -> geometry.asm reproducible."

echo "=== 5. Dual-Arch Runtime Tests (sysv_x64 + aapcs64) ==="
cat > "$TMP/g_rt.hydro" <<'EOF'
import "std/image/geometry.hydro" as g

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

function _fill_rect(buf: *u8, w: u32, h: u32, rx: u32, ry: u32, rw: u32, rh: u32, r: u8, gr: u8, bl: u8)
	local y: u32 = ry
	while y < ry + rh and y < h do
		local x: u32 = rx
		while x < rx + rw and x < w do
			local o: u64 = ((y as u64) * (w as u64) + (x as u64)) * 4
			buf[o] = r
			buf[o + 1] = gr
			buf[o + 2] = bl
			buf[o + 3] = 255
			x = x + 1
		end
		y = y + 1
	end
end

export function run_geom_tests(base: *u8): i64
	// 64x64 test images (16 KiB each), composite 192x64 (48 KiB), scratch (400 KiB)
	local ref_b: *u8 = _ptr(base, 0)
	local cand_b: *u8 = _ptr(base, 16384)
	local comp_b: *u8 = _ptr(base, 32768)
	local scr: *u8 = _ptr(base, 98304)
	local scr_len: u64 = 425984

	local w: u32 = 64
	local h: u32 = 64

	// Draw identical UI box on dark bg: box at (16, 20, 24, 16)
	_fill_rect(ref_b, w, h, 0, 0, w, h, 24, 24, 37)
	_fill_rect(ref_b, w, h, 16, 20, 24, 16, 166, 227, 161)
	_fill_rect(cand_b, w, h, 0, 0, w, h, 24, 24, 37)
	_fill_rect(cand_b, w, h, 16, 20, 24, 16, 166, 227, 161)

	local d: g.GeomCompareDesc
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

	// 1. Identical edge comparison -> IoU == 1.0, chamfer == 0.0, border_clip == 0
	local er: g.EdgeCompareResult
	if g.edge_compare(&d, scr, scr_len, &er) ~= g.OK then return 10 end
	if _abs(er.edge_iou - 1.0) > 1.0e-6 or er.chamfer_mean_px > 1.0e-6 then return 11 end
	if er.border_clip_mask ~= 0 or er.edge_px_ref == 0 then return 12 end

	// 2. Single-image analysis -> detects exact margins (top=20, left=16, right=24, bottom=28)
	local sr: g.SingleGeomResult
	if g.edge_analyze_single(&d, scr, scr_len, &sr) ~= g.OK then return 15 end
	if sr.margin_top ~= 20 or sr.margin_left ~= 16 then return 16 end
	if sr.margin_right ~= 24 or sr.margin_bottom ~= 28 then return 17 end
	if sr.edge_density <= 0.0 or sr.border_clip_mask ~= 0 then return 18 end

	// 3. Shift box +6 px right, +3 px down -> cluster_regions detects 1 region with shift (+6, +3)
	_fill_rect(cand_b, w, h, 0, 0, w, h, 24, 24, 37)
	_fill_rect(cand_b, w, h, 22, 23, 24, 16, 166, 227, 161)
	if g.edge_compare(&d, scr, scr_len, &er) ~= g.OK then return 20 end
	if er.edge_iou >= 0.9 or er.chamfer_mean_px <= 0.5 then return 21 end

	local regs: [8]g.DiffRegion
	local cw: g.ClusterWork
	cw.scratch = scr
	cw.scratch_len = scr_len
	cw.flip_map_f32 = nil
	cw.ssim_map_f32 = nil
	cw.out_regions = &regs[0]
	cw.out_cap = 8
	cw.merge_pad = 4
	cw.thresh_f32 = 0.0
	cw.max_shift = 16
	cw.total_found = 0
	cw._pad = 0

	local nreg: i64 = g.cluster_regions(&d, &cw)
	if nreg < 1 then return 22 end
	if regs[0].id ~= 1 or regs[0].changed_px == 0 then return 23 end
	// Shift estimate should detect positive dx (~+6) and positive dy (~+3)
	if regs[0].shift_dx < 3 or regs[0].shift_dx > 9 then return 24 end
	if regs[0].shift_dy < 1 or regs[0].shift_dy > 5 then return 25 end

	// 4. Right-border clipping detection: extend bright box all the way to x=63
	_fill_rect(cand_b, w, h, 48, 10, 16, 40, 243, 139, 168)
	if g.edge_compare(&d, scr, scr_len, &er) ~= g.OK then return 30 end
	if (er.border_clip_mask & 8) == 0 then return 31 end

	// 5. Composite rendering (modes 0, 1, 2) produces valid opaque RGBA8
	local cd: g.CompositeDesc
	cd.ref_rgba = ref_b as *const u8
	cd.cand_rgba = cand_b as *const u8
	cd.heat_rgba = nil
	cd.regions = &regs[0] as *const g.DiffRegion
	cd.dst_rgba = comp_b
	cd.src_w = w
	cd.src_h = h
	cd.dst_w = 128
	cd.dst_h = 64
	cd.region_count = nreg as u32
	cd.mode = 1
	if g.build_composite_rgba8(&cd) ~= g.OK then return 40 end
	if comp_b[3] ~= 255 or comp_b[(64 * 128 - 1) * 4 + 3] ~= 255 then return 41 end
	cd.mode = 2
	if g.build_composite_rgba8(&cd) ~= g.OK then return 42 end

	// 6. Adversarial edge cases: 1x1 changed pixel (tests kmax & off-by-one), unaligned scratch+1,
	//    out_cap == 0 / out_regions == nil (reports total_found), half-ROI rejection
	_fill_rect(ref_b, 1, 1, 0, 0, 1, 1, 10, 10, 10)
	_fill_rect(cand_b, 1, 1, 0, 0, 1, 1, 240, 240, 240)
	local d1: g.GeomCompareDesc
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
	if g.edge_compare(&d1, _ptr(scr, 1), g.edge_scratch_size(1, 1), &er) ~= g.OK then return 53 end
	cw.scratch = _ptr(scr, 1)
	cw.scratch_len = g.cluster_scratch_size(1, 1)
	cw.out_regions = nil
	cw.out_cap = 0
	cw.merge_pad = 1
	local n1: i64 = g.cluster_regions(&d1, &cw)
	if n1 ~= 0 or cw.total_found ~= 1 then return 54 end
	cw.out_regions = &regs[0]
	cw.out_cap = 8
	if g.cluster_regions(&d1, &cw) ~= 1 then return 55 end
	d1.roi_w = 1
	d1.roi_h = 0
	if g.edge_compare(&d1, scr, g.edge_scratch_size(1, 1), &er) ~= g.ERR_INVALID then return 56 end

	// 7. Negative checks
	if g.edge_scratch_size(0, 10) ~= 0 or g.cluster_scratch_size(10, 0) ~= 0 then return 50 end
	if g.edge_compare(nil, scr, scr_len, &er) ~= g.ERR_INVALID then return 51 end
	if g.edge_compare(&d, scr, 32, &er) ~= g.ERR_BUFFER then return 52 end
	return 0
end

end
EOF

"$HYDRO" compile -t portable "$TMP/g_rt.hydro" -o "$TMP/g_rt.asm"

cat > "$TMP/g_host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/math/f64_bits.hydro" as fb
import "std/image/geometry.hydro" as g
import "$TMP/g_rt.asm" as rt

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			addr @a0, bss_scratch
			invoke rt.run_geom_tests
			a0 := r0
			invoke osproc.exit
		end
		ret
	end

emit osproc.text
emit fb.text
emit g.text
emit rt.text

align 0x1000
text_end:

region bss, nobits
bss_scratch: reserve u8[524288]
end
emit bss
mem_end:
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts -I "$TMP" "$TMP/g_host.asm" >/dev/null
"$KY" build --target sysv_x64 -I "$TMP" "$TMP/g_host.asm" -o "$TMP/g_x64"
"$KY" build --target aapcs64 -I "$TMP" "$TMP/g_host.asm" -o "$TMP/g_a64"
chmod +x "$TMP/g_x64" "$TMP/g_a64"

set +e
run_x64 "$TMP/g_x64"
rc_x64=$?
run_a64 "$TMP/g_a64"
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

echo "=== ALL std/image/geometry TESTS PASSED ==="
