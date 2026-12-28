#!/usr/bin/env bash
# tests/test_std_region_class_344.sh — Issue #344: std/ region classification & Hydro attribute preservation
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/sapphire_344.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

run_bin() {
	local machine=x86_64
	if [ "$1" = aapcs64 ]; then machine=aarch64; fi
	shift
	if [ "$(uname -m)" = "$machine" ]; then
		"$@"
	elif command -v "qemu-$machine" >/dev/null; then
		"qemu-$machine" "$@"
	else
		"qemu-$machine-static" "$@"
	fi
}

echo "=== 1. Unicode split regions (issue #344 example) on sysv_x64 & aapcs64 ==="
cat >"$TMP/unicode_root.asm" <<'ASM'
import "std/unicode.hydro" as u
link u.unicode_general_category as image
emit image.text
emit image.rodata
ASM

for abi in sysv_x64 aapcs64; do
	"$SAPPHIRE" check -t "$abi" "$TMP/unicode_root.asm" >/dev/null
	"$SAPPHIRE" build -t "$abi" "$TMP/unicode_root.asm" -o "$TMP/unicode_${abi}.bin" --link-report "$TMP/unicode_${abi}.report" >/dev/null
	grep -q "region u.text_props .* section=text status=planned" "$TMP/unicode_${abi}.report"
	grep -q "region u.rodata_props .* section=rodata status=planned" "$TMP/unicode_${abi}.report"
	if grep -q "u.text_simd\|u.text_avx2" "$TMP/unicode_${abi}.report"; then
		echo "FAIL: unexpected optional unicode SIMD region included on $abi" >&2
		cat "$TMP/unicode_${abi}.report" >&2
		exit 1
	fi
done
echo "  PASS: unicode_general_category links text_props->text, rodata_props->rodata, omits SIMD"

echo "=== 2. Hydro CLI using std/unicode.hydro without custom host ==="
cat >"$TMP/unicode_cli.hydro" <<'HYDRO'
import "std/unicode.hydro" as u

region text
export function main(argc: u64, argv: **const u8, envp: **const u8): i64
	local cat_a = u.unicode_general_category(65)
	local cat_0 = u.unicode_general_category(48)
	if cat_a == u.GC_LU and cat_0 == u.GC_ND then
		return 0
	end
	return 1
end
end
HYDRO

for abi in sysv_x64 aapcs64; do
	"$HYDRO" build -t "$abi" "$TMP/unicode_cli.hydro" -o "$TMP/unicode_cli_${abi}" >/dev/null
	run_bin "$abi" "$TMP/unicode_cli_${abi}"
done
echo "  PASS: Hydro CLI calling std/unicode.hydro builds and runs on sysv_x64 & aapcs64"

echo "=== 3. Decoder entry symbol (std/storage/spk.hydro) ==="
cat >"$TMP/spk_root.asm" <<'ASM'
import "std/storage/spk.hydro" as spk
link spk.spk_validate as image
emit image.text
emit image.rodata
ASM

for abi in sysv_x64 aapcs64; do
	"$SAPPHIRE" check -t "$abi" "$TMP/spk_root.asm" >/dev/null
	"$SAPPHIRE" build -t "$abi" "$TMP/spk_root.asm" -o "$TMP/spk_${abi}.bin" --link-report "$TMP/spk_${abi}.report" >/dev/null
	grep -q "region spk.decode .* section=text status=planned" "$TMP/spk_${abi}.report"
	if grep -q "spk.encode" "$TMP/spk_${abi}.report"; then
		echo "FAIL: unrelated spk.encode included on $abi" >&2
		cat "$TMP/spk_${abi}.report" >&2
		exit 1
	fi
done

cat >"$TMP/spk_cli.hydro" <<'HYDRO'
import "std/storage/spk.hydro" as spk

region text
export function main(argc: u64, argv: **const u8, envp: **const u8): i64
	local ok = spk.spk_path_is_normalized("textures/albedo.tex", 19)
	local bad = spk.spk_path_is_normalized("/abs/path", 9)
	if ok and not bad then
		return 0
	end
	return 1
end
end
HYDRO

for abi in sysv_x64 aapcs64; do
	"$HYDRO" build -t "$abi" "$TMP/spk_cli.hydro" -o "$TMP/spk_cli_${abi}" >/dev/null
	run_bin "$abi" "$TMP/spk_cli_${abi}"
done
echo "  PASS: spk decoder links decode->text, omits encode, and executes via Hydro CLI"

echo "=== 4. Graphics helper via alias (std/bifrost/ergo.asm) ==="
cat >"$TMP/ergo_root.asm" <<'ASM'
import "std/bifrost/ergo.asm" as ergo
link ergo.mat4_identity as image
emit image.text
emit image.rodata
ASM

for abi in sysv_x64 aapcs64; do
	"$SAPPHIRE" check -t "$abi" "$TMP/ergo_root.asm" >/dev/null
	"$SAPPHIRE" build -t "$abi" "$TMP/ergo_root.asm" -o "$TMP/ergo_${abi}.bin" --link-report "$TMP/ergo_${abi}.report" >/dev/null
	grep -q "section=text status=planned" "$TMP/ergo_${abi}.report"
	grep -q "\.math " "$TMP/ergo_${abi}.report"
	if grep -q "\.scene \|\.geometry \|\.tex2d \|\.gltf \|post\.text\|anim\.text\|dbg\.text\|pack\.text" "$TMP/ergo_${abi}.report"; then
		echo "FAIL: unrelated optional ergo region included on $abi" >&2
		cat "$TMP/ergo_${abi}.report" >&2
		exit 1
	fi
done

cat >"$TMP/ergo_cli.hydro" <<'HYDRO'
import "std/bifrost/ergo.asm" as ergo

region text
export function main(argc: u64, argv: **const u8, envp: **const u8): i64
	local m: ergo.Mat4
	ergo.mat4_identity(&m)
	local f = (&m) as *f32
	if f[0] == 1.0 and f[5] == 1.0 and f[10] == 1.0 and f[15] == 1.0 and f[1] == 0.0 then
		return 0
	end
	return 1
end
end
HYDRO

for abi in sysv_x64 aapcs64; do
	"$HYDRO" build -t "$abi" "$TMP/ergo_cli.hydro" -o "$TMP/ergo_cli_${abi}" >/dev/null
	run_bin "$abi" "$TMP/ergo_cli_${abi}"
done
echo "  PASS: ergo.mat4_identity alias links sc.math->text, omits unrelated regions, and runs"

echo "=== 5. std/os/linux.asm ipc split region ==="
cat >"$TMP/linux_ipc_root.asm" <<'ASM'
import "std/os/linux.asm" as l
link l.socket as image
emit image.text
emit image.rodata
ASM

for abi in sysv_x64 aapcs64; do
	"$SAPPHIRE" check -t "$abi" "$TMP/linux_ipc_root.asm" >/dev/null
	"$SAPPHIRE" build -t "$abi" "$TMP/linux_ipc_root.asm" -o "$TMP/ipc_${abi}.bin" --link-report "$TMP/ipc_${abi}.report" >/dev/null
	grep -q "region l.ipc .* section=text status=planned" "$TMP/ipc_${abi}.report"
	if grep -q "l.net" "$TMP/ipc_${abi}.report"; then
		echo "FAIL: unrelated l.net included on $abi" >&2
		exit 1
	fi
done
echo "  PASS: linux.socket links l.ipc->text and omits l.net"

echo "=== 6. Explicit placement & alignment preservation ==="
cat >"$TMP/explicit_root.asm" <<'ASM'
import "std/unicode.hydro" as u
link u.unicode_general_category as image
emit image.text
emit u.rodata_props
emit image.rodata
ASM

for abi in sysv_x64 aapcs64; do
	"$SAPPHIRE" check -t "$abi" "$TMP/explicit_root.asm" >/dev/null
	"$SAPPHIRE" build -t "$abi" "$TMP/explicit_root.asm" -o "$TMP/exp_${abi}.bin" --link-report "$TMP/exp_${abi}.report" >/dev/null
	cmp "$TMP/unicode_${abi}.bin" "$TMP/exp_${abi}.bin"
	grep -q "region u.rodata_props .* section=rodata status=explicit" "$TMP/exp_${abi}.report"
	grep -q "region u.text_props .* section=text status=planned" "$TMP/exp_${abi}.report"
done
echo "  PASS: explicit placement preserved alongside link plan"

echo "=== 7. Hydro region attribute preservation & validation ==="
cat >"$TMP/reg_attrs.hydro" <<'HYDRO'
region custom_code, exec, align=16
export function add1(x: u64): u64
	return x + 1
end
end

region extra_code, exec, align=32
export function add2(x: u64): u64
	return x + 2
end
end
HYDRO

"$HYDRO" compile "$TMP/reg_attrs.hydro" -o "$TMP/reg_attrs.asm"
grep -q "^region custom_code, exec, align=16$" "$TMP/reg_attrs.asm"
grep -q "^region extra_code, exec, align=32$" "$TMP/reg_attrs.asm"

cat >"$TMP/reg_attrs_root.asm" <<ASM
import "$TMP/reg_attrs.asm" as ra
link ra.add1 as image
emit image.text
ASM

for abi in sysv_x64 aapcs64; do
	"$SAPPHIRE" check -t "$abi" "$TMP/reg_attrs_root.asm" >/dev/null
	"$SAPPHIRE" build -t "$abi" "$TMP/reg_attrs_root.asm" -o "$TMP/ra_${abi}.bin" --link-report "$TMP/ra_${abi}.report" >/dev/null
	grep -q "region ra.custom_code .* section=text status=planned" "$TMP/ra_${abi}.report"
	if grep -q "ra.extra_code" "$TMP/ra_${abi}.report"; then
		echo "FAIL: unused extra_code included on $abi" >&2
		exit 1
	fi
done

cat >"$TMP/reg_simd.hydro" <<'HYDRO'
region simd_code, exec, allow_simd, align=32, requires=avx2+fma3
export function add3(x: u64): u64
	return x + 3
end
end
HYDRO
"$HYDRO" compile "$TMP/reg_simd.hydro" -o "$TMP/reg_simd.asm"
grep -q "^region simd_code, exec, allow_simd, align=32, requires=avx2+fma3$" "$TMP/reg_simd.asm"
cat >"$TMP/reg_simd_root.asm" <<ASM
import "$TMP/reg_simd.asm" as rs
link rs.add3 as image
emit image.text
ASM
"$SAPPHIRE" check -t sysv_x64 "$TMP/reg_simd_root.asm" >/dev/null

if printf 'region bad, bogus\nend\n' | "$HYDRO" check - >/dev/null 2>&1; then
	echo "FAIL: hydro accepted unknown region attribute" >&2
	exit 1
fi
if printf 'region bad, align=3\nend\n' | "$HYDRO" check - >/dev/null 2>&1; then
	echo "FAIL: hydro accepted non-power-of-two region align" >&2
	exit 1
fi
if printf 'region bad, align=18446744073709551632\nend\n' | "$HYDRO" check - >"$TMP/overflow.err" 2>&1; then
	echo "FAIL: hydro truncated overflowing region alignment" >&2
	exit 1
fi
grep -q 'integer literal overflows' "$TMP/overflow.err"
echo "  PASS: Hydro preserves valid region attributes and rejects invalid ones"

echo "=== 8. Diagnostics preserved for ambiguous, layout-bundle & parameterized regions ==="
cat >"$TMP/ambig_mod.asm" <<'ASM'
region custom_bundle
pub_fn:
	do
		ret
	end
end

region bad_wx, exec, write
wx_fn:
	do
		ret
	end
end

region param_reg(x)
param_fn:
	do
		ret
	end
end
ASM

cat >"$TMP/test_uncls.asm" <<ASM
import "$TMP/ambig_mod.asm" as m
link m.pub_fn as image
emit image.text
ASM
if "$SAPPHIRE" check -t sysv_x64 "$TMP/test_uncls.asm" >"$TMP/uncls.err" 2>&1; then
	echo "FAIL: unclassified custom_bundle should have been rejected" >&2
	exit 1
fi
grep -q "has no unambiguous section class" "$TMP/uncls.err"

cat >"$TMP/test_wx.asm" <<ASM
import "$TMP/ambig_mod.asm" as m
link m.wx_fn as image
emit image.text
ASM
if "$SAPPHIRE" check -t sysv_x64 "$TMP/test_wx.asm" >"$TMP/wx.err" 2>&1; then
	echo "FAIL: conflicting exec+write region should have been rejected" >&2
	exit 1
fi
grep -q "has conflicting attributes" "$TMP/wx.err"

cat >"$TMP/test_param.asm" <<ASM
import "$TMP/ambig_mod.asm" as m
link m.param_fn as image
emit image.text
ASM
if "$SAPPHIRE" check -t sysv_x64 "$TMP/test_param.asm" >"$TMP/param.err" 2>&1; then
	echo "FAIL: parameterized region should have been rejected" >&2
	exit 1
fi
grep -q "parameterized" "$TMP/param.err"

# Verify std/bifrost/ergo.asm mixed layout bundles remain unclassified (no exec/alloc)
if grep -E "^region (gltf|assets|pack_spk_deps|pack_tex_deps|pack_deps|pack_encode_deps),.*\b(exec|alloc|write|nobits|relro)\b" "$ROOT/std/bifrost/ergo.asm" >/dev/null; then
	echo "FAIL: ergo mixed layout bundle was erroneously annotated with section attributes" >&2
	exit 1
fi
echo "  PASS: ambiguous, conflicting, parameterized, and layout-bundle diagnostics preserved"

echo "=== ALL #344 REGION CLASSIFICATION TESTS PASSED ==="
