#!/usr/bin/env bash
# tests/test_std_svg.sh — Dual-Arch Verification Suite for std/svg/document
# Verifies:
#   1. Co-located .hydro/.asm reproducibility, 0-byte import, Layer-1 freestanding,
#      and strict pin-safe/no-SIMD/contract/format proof across all 6 ABIs.
#   2. Dual-arch runtime (sysv_x64 native + aapcs64 QEMU) SVG -> VEX conversion:
#      paths, primitives, groups, transforms, viewBox, paints, opacity, visibility,
#      null-output sizing, exact-capacity output, buffer-too-small reporting,
#      and explicit rejection of lossy/unsupported SVG constructs.
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_std_svg.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

ALL6="sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64"
ALL6_LIST="sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64"
SRC_H="std/svg/document.hydro"
SRC_A="std/svg/document.asm"

echo "=== 1. Reproducibility, 0-Byte Import, Freestanding & 6-ABI Proofs ==="
"$HYDRO" check "$SRC_H" >/dev/null
"$HYDRO" compile --reproducible "$SRC_H" -o "$TMP/repro.asm"
compare_hydro_assembly "$SAPPHIRE" "$SRC_A" "$TMP/repro.asm" || {
	echo "FAIL: $SRC_A is not reproducible from $SRC_H"
	exit 1
}
if grep -nE '(std/os/|std/io\.asm|\bsys_trap\b|\bsyscall\b|\bsvc\b)' "$SRC_A"; then
	echo "FAIL: $SRC_A violates Layer-1 freestanding boundary"
	exit 1
fi
if ! grep -qE '^module_version[[:space:]]+1,[[:space:]]*0,[[:space:]]*0$' "$SRC_A"; then
	echo "FAIL: $SRC_A missing module_version 1, 0, 0"
	exit 1
fi
if ! grep -q '// hydro: function convert(input: \*const u8, length: usize, output: \*u8, capacity: usize): (usize, u32)' "$SRC_A"; then
	echo "FAIL: $SRC_A missing accurate Hydro FFI annotation for convert"
	exit 1
fi

printf 'import "%s" as svg\n' "$SRC_A" > "$TMP/import_only.asm"
for abi in $ALL6_LIST; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: importing $SRC_A emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done
echo "PASS: 0-byte import across all 6 ABIs."

CHK_OUT=$("$SAPPHIRE" check \
	--target "$ALL6" --no-simd --check-unemitted --std-pin --pin-safe \
	--contracts --fmt --failures-only "$SRC_A" 2>&1)
if printf '%s\n' "$CHK_OUT" | grep -qE '(VIOLATED|UNPROVEN|[1-9][0-9]* violated|[1-9][0-9]* unproven|[1-9][0-9]* findings)'; then
	echo "FAIL: strict check failed for $SRC_A"
	printf '%s\n' "$CHK_OUT"
	exit 1
fi
targets=$(printf '%s\n' "$CHK_OUT" | grep -c '^# target: ' || true)
clean=$(printf '%s\n' "$CHK_OUT" | grep -cE '^# check summary: [0-9]+ proven, 0 violated, 0 unproven, 0 findings$' || true)
if [ "$targets" -ne 6 ] || [ "$clean" -ne 6 ]; then
	echo "FAIL: expected 6 clean 6-ABI summaries (targets=$targets clean=$clean)"
	printf '%s\n' "$CHK_OUT"
	exit 1
fi
echo "PASS: reproducible, freestanding, and 0 violated/unproven/findings across all 6 ABIs."

echo "=== 2. Dual-Arch Runtime Verification (sysv_x64 native + aapcs64 QEMU) ==="
cat > "$TMP/driver.hydro" <<'HYDRO'
import "std/svg/document.asm" as svg

region text

function _slen(s: *const u8): usize
	local i: usize = 0
	while s[i] ~= 0 do i += 1 end
	return i
end

function _eq(a: *const u8, alen: usize, b: *const u8): bool
	local bl: usize = _slen(b)
	if alen ~= bl then return false end
	local i: usize = 0
	while i < alen do
		if a[i] ~= b[i] then return false end
		i += 1
	end
	return true
end

function _ok_case(inp: *const u8, exp: *const u8, buf: *u8): i64
	local sl: usize = _slen(inp)
	local n, e = svg.convert(inp, sl, nil, 0)
	if e ~= svg.OK then return 10 end
	if n == 0 then return 11 end
	// sizing pass ignores capacity/non-null output; null output exact size
	local n0, e0 = svg.convert(inp, sl, nil, 123)
	if e0 ~= svg.OK or n0 ~= n then return 12 end
	local w, e2 = svg.convert(inp, sl, buf, 4096)
	if e2 ~= svg.OK then return 13 end
	if w ~= n then return 14 end
	if not _eq(buf, w, exp) then return 15 end
	// buffer too small: reports required size and ERR_BUFFER, no write past capacity
	local small: [8]u8
	local j: usize = 0
	while j < 8 do
		small[j] = 0xAA
		j += 1
	end
	local w2, e3 = svg.convert(inp, sl, &small[0], 4)
	if e3 ~= svg.ERR_BUFFER then return 16 end
	if w2 ~= n then return 17 end
	if small[4] ~= 0xAA or small[5] ~= 0xAA or small[6] ~= 0xAA or small[7] ~= 0xAA then return 18 end
	// exact capacity succeeds
	local w3, e4 = svg.convert(inp, sl, buf, n)
	if e4 ~= svg.OK or w3 ~= n then return 19 end
	if not _eq(buf, w3, exp) then return 20 end
	return 0
end

function _err_case(inp: *const u8, want: u32): i64
	local sl: usize = _slen(inp)
	local n, e = svg.convert(inp, sl, nil, 0)
	if e ~= want then return 30 end
	if n ~= 0 then return 31 end
	local buf: [256]u8
	local w, e2 = svg.convert(inp, sl, &buf[0], 256)
	if e2 ~= want then return 32 end
	if w ~= 0 then return 33 end
	return 0
end

export function run(): i64
	local buf: [4096]u8
	local rc: i64 = 0

	local n_nil, e_nil = svg.convert(nil, 0, nil, 0)
	if n_nil ~= 0 or e_nil ~= svg.ERR_BAD_ARG then return 2 end
	local n_zero, e_zero = svg.convert("x", 0, nil, 0)
	if n_zero ~= 0 or e_zero ~= svg.ERR_BAD_ARG then return 3 end

	// --- Supported primitives / paints / sizing ---
	rc = _ok_case("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"100\" height=\"100\"><rect x=\"10\" y=\"20\" width=\"30\" height=\"40\" fill=\"#ff0000\"/></svg>",
		"vex 1\ncanvas 100 100\n\nfill #FF0000\nrect 10 20 30 40\n", &buf[0])
	if rc ~= 0 then return 100 + rc end

	rc = _ok_case("<svg viewBox=\"0 0 24 24\"><circle cx=\"12\" cy=\"12\" r=\"10\" fill=\"#3084d7\"/></svg>",
		"vex 1\ncanvas 24 24\n\nfill #3084D7\ncircle 12 12 10\n", &buf[0])
	if rc ~= 0 then return 200 + rc end

	rc = _ok_case("<svg viewBox=\"0 0 10 10\"><ellipse cx=\"5\" cy=\"5\" rx=\"4\" ry=\"2\" fill=\"#abcdef\"/></svg>",
		"vex 1\ncanvas 10 10\n\nfill #ABCDEF\nellipse 5 5 4 2\n", &buf[0])
	if rc ~= 0 then return 300 + rc end

	rc = _ok_case("<svg viewBox=\"0 0 10 10\"><line x1=\"0\" y1=\"0\" x2=\"10\" y2=\"10\" stroke=\"#000000\" stroke-width=\"2\"/></svg>",
		"vex 1\ncanvas 10 10\n\nstroke #000000\nwidth 2\npath\n    move 0 0\n    line 10 10\nend\n", &buf[0])
	if rc ~= 0 then return 400 + rc end

	rc = _ok_case("<svg viewBox=\"0 0 10 10\"><polygon points=\"1,1 8,1 4,8\" fill=\"rebeccapurple\"/></svg>",
		"vex 1\ncanvas 10 10\n\nfill #663399\npolygon 1 1 8 1 4 8\n", &buf[0])
	if rc ~= 0 then return 500 + rc end

	rc = _ok_case("<svg viewBox=\"0 0 10 10\"><polyline points=\"0,0 5,5 10,0\" fill=\"none\" stroke=\"#ff0000\"/></svg>",
		"vex 1\ncanvas 10 10\n\nfill none\nstroke #FF0000\npath\n    move 0 0\n    line 5 5\n    line 10 0\nend\n", &buf[0])
	if rc ~= 0 then return 600 + rc end

	rc = _ok_case("<svg viewBox=\"0 0 100 100\"><path d=\"M10 10 h20 v20 l10 10 q5 5 10 0 t10 0 c1 1 2 2 3 3 s2 2 3 3 z\" fill=\"#000\"/></svg>",
		"vex 1\ncanvas 100 100\n\npath\n    move 10 10\n    line 30 10\n    line 30 30\n    line 40 40\n    quad 45 45 50 40\n    quad 55 35 60 40\n    cubic 61 41 62 42 63 43\n    cubic 64 44 65 45 66 46\n    close\nend\n", &buf[0])
	if rc ~= 0 then return 700 + rc end

	rc = _ok_case("<svg viewBox=\"0 0 10 10\"><path d=\"M0 5a5 5 0 0110 0a5 5 0 01-10 0Z\" fill=\"#123456\"/></svg>",
		"vex 1\ncanvas 10 10\n\nfill #123456\npath\n    move 0 5\n    arc 5 5 0 0 1 10 5\n    arc 5 5 0 0 1 0 5\n    close\nend\n", &buf[0])
	if rc ~= 0 then return 800 + rc end

	rc = _ok_case("<svg viewBox=\"0 0 10 10\"><rect x=\"0\" y=\"0\" width=\"10\" height=\"10\" rx=\"2\"/></svg>",
		"vex 1\ncanvas 10 10\n\nroundrect 0 0 10 10 2\n", &buf[0])
	if rc ~= 0 then return 900 + rc end

	rc = _ok_case("<svg viewBox=\"0 0 10 10\"><g fill=\"#00ff00\"><rect x=\"0\" y=\"0\" width=\"5\" height=\"5\"/><circle cx=\"1\" cy=\"1\" r=\"1\"/></g><rect x=\"6\" y=\"6\" width=\"1\" height=\"1\"/></svg>",
		"vex 1\ncanvas 10 10\n\nfill #00FF00\nrect 0 0 5 5\ncircle 1 1 1\nfill #000000\nrect 6 6 1 1\n", &buf[0])
	if rc ~= 0 then return 1000 + rc end

	rc = _ok_case("<svg viewBox=\"0 0 10 10\"><rect x=\"0\" y=\"0\" width=\"5\" height=\"5\" style=\"fill:#00ff00;stroke:#ff0000;stroke-width:2\"/></svg>",
		"vex 1\ncanvas 10 10\n\nfill #00FF00\nstroke #FF0000\nwidth 2\nrect 0 0 5 5\n", &buf[0])
	if rc ~= 0 then return 1100 + rc end

	rc = _ok_case("<svg viewBox=\"0 0 10 10\"><g transform=\"translate(2 3)\"><rect x=\"0\" y=\"0\" width=\"2\" height=\"2\"/></g><rect x=\"5\" y=\"5\" width=\"1\" height=\"1\"/></svg>",
		"vex 1\ncanvas 10 10\n\npush\ntranslate 2 3\nrect 0 0 2 2\npop\nrect 5 5 1 1\n", &buf[0])
	if rc ~= 0 then return 1200 + rc end

	rc = _ok_case("<svg viewBox=\"10 20 100 50\"><rect x=\"10\" y=\"20\" width=\"100\" height=\"50\"/></svg>",
		"vex 1\ncanvas 100 50\n\npush\ntranslate -10 -20\nrect 10 20 100 50\npop\n", &buf[0])
	if rc ~= 0 then return 1300 + rc end

	rc = _ok_case("<svg width=\"200\" height=\"100\" viewBox=\"0 0 300 100\"><rect width=\"300\" height=\"100\"/></svg>",
		"vex 1\ncanvas 200 100\n\npush\ntranslate 100 50\nscale 0.666667 0.666667\ntranslate -150 -50\nrect 0 0 300 100\npop\n", &buf[0])
	if rc ~= 0 then return 1400 + rc end
	rc = _ok_case("<svg width=\"200\" height=\"100\" viewBox=\"0 0 300 100\" preserveAspectRatio=\"none\"><rect width=\"300\" height=\"100\" fill=\"currentColor\"/></svg>",
		"vex 1\ncanvas 200 100\n\npush\nscale 0.666667 1\nfill current\nrect 0 0 300 100\npop\n", &buf[0])
	if rc ~= 0 then return 1410 + rc end

	rc = _ok_case("<svg viewBox=\"0 0 10 10\"><rect x=\"0\" y=\"0\" width=\"5\" height=\"5\" fill=\"#ff0000\" fill-opacity=\"0.5\" opacity=\"0.5\"/></svg>",
		"vex 1\ncanvas 10 10\n\nfill #FF000080\nopacity 0.5\nrect 0 0 5 5\n", &buf[0])
	if rc ~= 0 then return 1500 + rc end

	rc = _ok_case("<svg viewBox=\"0 0 10 10\"><rect width=\"10\" height=\"10\" visibility=\"hidden\"/><circle cx=\"5\" cy=\"5\" r=\"2\" fill=\"blue\"/></svg>",
		"vex 1\ncanvas 10 10\n\nfill #0000FF\ncircle 5 5 2\n", &buf[0])
	if rc ~= 0 then return 1600 + rc end

	rc = _ok_case("<svg/>",
		"vex 1\ncanvas 16 16\n", &buf[0])
	if rc ~= 0 then return 1700 + rc end

	rc = _ok_case("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!-- hi -->\n<svg viewBox=\"0 0 8 8\"><!-- c --><rect width=\"8\" height=\"8\" fill=\"#0f0\"/></svg>",
		"vex 1\ncanvas 8 8\n\nfill #00FF00\nrect 0 0 8 8\n", &buf[0])
	if rc ~= 0 then return 1800 + rc end

	rc = _ok_case("<svg width=\"10\" height=\"10\"><rect width=\"10\" height=\"10\" fill=\"rgb(255, 0, 128)\"/><circle cx=\"5\" cy=\"5\" r=\"2\" fill=\"rgba(0,0,255,0.5)\"/></svg>",
		"vex 1\ncanvas 10 10\n\nfill #FF0080\nrect 0 0 10 10\nfill #0000FF80\ncircle 5 5 2\n", &buf[0])
	if rc ~= 0 then return 1900 + rc end

	rc = _ok_case("<svg viewBox=\"0 0 10 10\"><path d=\"M0 0h10v10z\" fill=\"#000\" fill-rule=\"evenodd\"/></svg>",
		"vex 1\ncanvas 10 10\n\nwinding evenodd\npath\n    move 0 0\n    line 10 0\n    line 10 10\n    close\nend\n", &buf[0])
	if rc ~= 0 then return 2000 + rc end

	rc = _ok_case("<svg viewBox=\"0 0 10 10\"><g color=\"#ff0000\"><rect width=\"5\" height=\"5\" fill=\"currentColor\"/></g></svg>",
		"vex 1\ncanvas 10 10\n\nfill #FF0000\nrect 0 0 5 5\n", &buf[0])
	if rc ~= 0 then return 2100 + rc end

	rc = _ok_case("<svg width=\"100%\" height=\"100%\" viewBox=\"0 0 24 24\"><rect width=\"24\" height=\"24\" fill=\"#123456\"/></svg>",
		"vex 1\ncanvas 24 24\n\nfill #123456\nrect 0 0 24 24\n", &buf[0])
	if rc ~= 0 then return 2200 + rc end

	rc = _ok_case("<svg viewBox=\"0 0 10 10\"><polygon points=\"0,0 5-3 10,0\"/></svg>",
		"vex 1\ncanvas 10 10\n\npolygon 0 0 5 -3 10 0\n", &buf[0])
	if rc ~= 0 then return 2300 + rc end

	// --- Reject losses/unsupported and malformed documents ---
	rc = _err_case("<svg viewBox=\"0 0 10 10\"><text>hi</text></svg>", svg.ERR_UNSUPPORTED)
	if rc ~= 0 then return 3000 + rc end
	rc = _err_case("<svg viewBox=\"0 0 10 10\"><image href=\"x.png\"/></svg>", svg.ERR_UNSUPPORTED)
	if rc ~= 0 then return 3100 + rc end
	rc = _err_case("<svg viewBox=\"0 0 10 10\"><defs><rect width=\"2\" height=\"2\"/></defs></svg>", svg.ERR_UNSUPPORTED)
	if rc ~= 0 then return 3200 + rc end
	rc = _err_case("<svg viewBox=\"0 0 10 10\"><style>rect{fill:red}</style><rect width=\"2\" height=\"2\"/></svg>", svg.ERR_UNSUPPORTED)
	if rc ~= 0 then return 3300 + rc end
	rc = _err_case("<svg viewBox=\"0 0 10 10\"><rect width=\"5\" height=\"5\" fill=\"url(#g)\"/></svg>", svg.ERR_UNSUPPORTED)
	if rc ~= 0 then return 3400 + rc end
	rc = _err_case("<svg viewBox=\"0 0 10 10\"><g opacity=\"0.5\"><rect width=\"5\" height=\"5\"/></g></svg>", svg.ERR_UNSUPPORTED)
	if rc ~= 0 then return 3500 + rc end
	rc = _err_case("<svg viewBox=\"0 0 10 10\"><rect width=\"5\" height=\"5\" stroke-dasharray=\"1 2\"/></svg>", svg.ERR_UNSUPPORTED)
	if rc ~= 0 then return 3600 + rc end
	rc = _err_case("<svg viewBox=\"0 0 10 10\"><rect width=\"5\" height=\"5\" filter=\"url(#f)\"/></svg>", svg.ERR_UNSUPPORTED)
	if rc ~= 0 then return 3700 + rc end
	rc = _err_case("<svg viewBox=\"0 0 10 10\"><rect width=\"5\" height=\"5\" clip-path=\"url(#c)\"/></svg>", svg.ERR_UNSUPPORTED)
	if rc ~= 0 then return 3800 + rc end
	rc = _err_case("<svg viewBox=\"0 0 10 10\"><rect width=\"5\" height=\"5\" mask=\"url(#m)\"/></svg>", svg.ERR_UNSUPPORTED)
	if rc ~= 0 then return 3900 + rc end
	rc = _err_case("<svg viewBox=\"0 0 10 10\"><rect width=\"5\" height=\"5\" transform=\"skewX(10)\"/></svg>", svg.ERR_UNSUPPORTED)
	if rc ~= 0 then return 4000 + rc end
	rc = _err_case("<svg viewBox=\"0 0 10 10\"><rect width=\"5\" height=\"5\" fill=\"notacolor\"/></svg>", svg.ERR_UNSUPPORTED)
	if rc ~= 0 then return 4100 + rc end
	rc = _err_case("<svg viewBox=\"0 0 10 10\"><rect width=\"5\" height=\"5\" unknown-attr=\"1\"/></svg>", svg.ERR_UNSUPPORTED)
	if rc ~= 0 then return 4200 + rc end
	rc = _err_case("<svg viewBox=\"0 0 10 10\"><triangle points=\"0,0 1,1 2,0\"/></svg>", svg.ERR_UNSUPPORTED)
	if rc ~= 0 then return 4300 + rc end
	rc = _err_case("<svg width=\"200\" height=\"100\" viewBox=\"0 0 300 100\" preserveAspectRatio=\"xMidYMid slice\"><rect width=\"300\" height=\"100\"/></svg>", svg.ERR_UNSUPPORTED)
	if rc ~= 0 then return 4400 + rc end
	rc = _err_case("<svg viewBox=\"0 0 10 10\"><g><g><rect width=\"1\" height=\"1\"/></g></svg>", svg.ERR_UNBALANCED)
	if rc ~= 0 then return 4500 + rc end
	rc = _err_case("<svg viewBox=\"0 0 10 10\"><rect width=\"5\" height=\"5\"", svg.ERR_SYNTAX)
	if rc ~= 0 then return 4600 + rc end
	rc = _err_case("<svg viewBox=\"0 0 10 10\"><path d=\"M0 0 L\"/></svg>", svg.ERR_SYNTAX)
	if rc ~= 0 then return 4700 + rc end
	rc = _err_case("<svg viewBox=\"0 0 10 10\"><polygon points=\"0,0 1\"/></svg>", svg.ERR_SYNTAX)
	if rc ~= 0 then return 4800 + rc end
	rc = _err_case("<svg viewBox=\"0 0 10 10\"><rect width=\"-1\" height=\"2\"/></svg>", svg.ERR_RANGE)
	if rc ~= 0 then return 4900 + rc end
	rc = _err_case("<svg viewBox=\"0 0 0 10\"><rect width=\"2\" height=\"2\"/></svg>", svg.ERR_RANGE)
	if rc ~= 0 then return 5000 + rc end
	rc = _err_case("<svg viewBox=\"0 0 10 10\"><rect width=\"2\" height=\"2\" fill=\"#00ff0\"/></svg>", svg.ERR_SYNTAX)
	if rc ~= 0 then return 5100 + rc end
	rc = _err_case("<metadata/>", svg.ERR_SYNTAX)
	if rc ~= 0 then return 96 end
	rc = _err_case("<!DOCTYPE svg><svg/>", svg.ERR_UNSUPPORTED)
	if rc ~= 0 then return 5200 + rc end
	return 0
end

end
HYDRO

"$HYDRO" compile -t sysv_x64 "$TMP/driver.hydro" -o "$TMP/drv_x64.asm"
"$HYDRO" compile -t aapcs64 "$TMP/driver.hydro" -o "$TMP/drv_a64.asm"

gen_driver() {
	local drv_path="$1" out_path="$2"
	cat > "$out_path" <<EOF
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/svg/document.asm" as svg
import "$drv_path" as harness

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_exit_code:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
	end

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke harness.run
		a0 := r0
		invoke _exit_code
	end

emit svg.rodata
emit svg.text
emit harness.text
emit harness.rodata

_text_end:
align 4096
_mem_end:
EOF
}

gen_driver "$TMP/drv_x64.asm" "$TMP/root_x64.asm"
gen_driver "$TMP/drv_a64.asm" "$TMP/root_a64.asm"

"$SAPPHIRE" build --target sysv_x64 "$TMP/root_x64.asm" -o "$TMP/svg_x64"
chmod +x "$TMP/svg_x64"
set +e
run_x64 "$TMP/svg_x64"
rc_x64=$?
set -e
if [ "$rc_x64" -ne 0 ]; then
	echo "FAIL: sysv_x64 runtime harness returned $rc_x64"
	exit 1
fi
echo "PASS: sysv_x64 runtime (paths, primitives, groups/transforms/viewBox, paints, sizing, rejections)."

"$SAPPHIRE" build --target aapcs64 "$TMP/root_a64.asm" -o "$TMP/svg_a64"
chmod +x "$TMP/svg_a64"
set +e
run_a64 "$TMP/svg_a64"
rc_a64=$?
set -e
if [ "$rc_a64" -ne 0 ]; then
	echo "FAIL: aapcs64 runtime harness returned $rc_a64"
	exit 1
fi
echo "PASS: aapcs64 runtime (paths, primitives, groups/transforms/viewBox, paints, sizing, rejections)."

echo "ALL TESTS PASSED: tests/test_std_svg.sh"
