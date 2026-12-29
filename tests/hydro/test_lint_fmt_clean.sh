#!/usr/bin/env bash
# tests/hydro/test_lint_fmt_clean.sh — Issue #214 regression:
# Hydro-emitted .asm must pass `sapphire check --check-unemitted --contracts --lint --fmt`
# with 0 findings out of the box (single-tab indentation, no dead imports, no contract-volatile-gp).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="$ROOT/sapphire"
HOST_ARCH="$(uname -m)"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/hydro_lint_fmt.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

A64_RUNNER=()
if [ "$HOST_ARCH" != "aarch64" ]; then
    QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
    if [ -n "$QEMU_A64" ]; then
        A64_RUNNER=("$QEMU_A64")
    fi
fi
run_a64() {
    if [ "${#A64_RUNNER[@]}" -gt 0 ]; then
        "${A64_RUNNER[@]}" "$@"
    else
        "$@"
    fi
}

echo "=== 1. Build hydro_x64 & hydro_a64 ==="
HYDRO_X64="$TMP/hydro_x64"
HYDRO_A64="$TMP/hydro_a64"
"$KY" build --target sysv_x64 tools/hydro/hydro.asm -o "$HYDRO_X64"
"$KY" build --target aapcs64 tools/hydro/hydro.asm -o "$HYDRO_A64"
chmod +x "$HYDRO_X64" "$HYDRO_A64"
if [ "$HOST_ARCH" = "aarch64" ]; then
    HYDRO_HOST="$HYDRO_A64"
else
    HYDRO_HOST="$HYDRO_X64"
fi

cat > "$TMP/lint_clean.hydro" <<'HYDRO'
import "std/tui/vt.hydro" as vt        // type-only .asm import (never emitted as vt.*)
import "std/math/math.hydro" as math        // used .asm import (emitted invoke math.clz_u64)

struct Pair
    a: u64
    b: u64
end

export const LINT_CLEAN_LEGACY: u32 = 7 // advise:ignore prefix-stutter

enum Mode: u32
    A = 0
    B = 1
    C = 2
end

region text
const LINT_CLEAN_REGION: u32 = 8 // advise:ignore prefix-stutter
export function lint_clean_del(): u64 // advise:ignore prefix-stutter, c-ism-naming
	return 1
end

function gp_add(x: u64, y: u64): u64
    return x + y + (math.clz_u64(x) as u64)
end

function shift_div(a: u64, b: u64): u64
    local q: u64 = a / (b | 1)
    local r: u64 = a % (b | 1)
    local s: u64 = (a << b) >> (b & 7)
    return q + r + s
end

function fp_mix(a: f64, b: f32): f64
    return (a / 2.0 + (b as f64)) * 1.5
end

function simd_scale(a: f32x4, b: f32x4): f32x4
    return (a * b) + f32x4(1.0)
end

function types_only(x: u64): u64
    local ev: vt.VtEvent
    ev.kind = 0
    return x + (ev.kind as u64)
end

function mode_weight(m: Mode): u64
    match m
    when .A then return 3
    when .B then return 7
    when .C then return 11
    else return 0
    end
end

export "c" function lint_main(): u64
    local p: Pair = { a = 3, b = 4 }
    local acc: u64 = 0
    local i: u64 = 0
    while i < 5 do
        acc += i
        i += 1
    end
    for j in 0 ..< 4 do
        acc += j
    end
    if acc > 100 then
        acc -= 1
    elseif acc == 0 then
        acc += 2
    else
        acc += 1
    end
    local v: f32x4 = simd_scale(f32x4(2.0), f32x4(3.0))
    return gp_add(p.a, p.b) + shift_div(20, 3) + types_only(5) + mode_weight(.B) + acc + (fp_mix(2.0, 3.0) as u64) + (v.x as u64)
end
end
HYDRO

echo "=== 2. Compile portable output on x64 & a64 hosts (byte-identical) ==="
"$HYDRO_X64" compile --reproducible "$TMP/lint_clean.hydro" -o "$TMP/lint_clean_x64.asm"
run_a64 "$HYDRO_A64" compile --reproducible "$TMP/lint_clean.hydro" -o "$TMP/lint_clean_a64.asm"
cmp "$TMP/lint_clean_x64.asm" "$TMP/lint_clean_a64.asm"
cp "$TMP/lint_clean_x64.asm" "$TMP/lint_clean.asm"
echo "  PASS: portable .asm byte-identical across x64 and a64 hosts"

echo "=== 3. check --check-unemitted --contracts --lint --fmt (0 findings) ==="
CHECK_OUT="$("$KY" check --target sysv_x64,aapcs64 --check-unemitted --contracts --lint --fmt "$TMP/lint_clean.asm")"
grep -q '# check summary:' <<< "$CHECK_OUT"
if grep -Eq '[1-9][0-9]* (violated|unproven|findings)|error:' <<< "$CHECK_OUT"; then
    echo "FAIL: unexpected check findings on emitted .asm:"
    printf '%s\n' "$CHECK_OUT"
    exit 1
fi
echo "  PASS: sysv_x64 + aapcs64 check clean (0 violations, 0 unproven, 0 findings)"

echo "=== 4. Dead-import pruning + provenance + clobber spellings ==="
grep -q '^import "std/math/math\.hydro" as math$' "$TMP/lint_clean.asm"
grep -q '^// @hydro-input kind=hydro path=std/math/math\.hydro ' "$TMP/lint_clean.asm"
! grep -q '^import "std/tui/vt\.hydro" as vt$' "$TMP/lint_clean.asm"
grep -q '^// @hydro-input kind=hydro path=std/tui/vt\.hydro ' "$TMP/lint_clean.asm"
grep -q 'clobbers  abi\.volatile_gp, flags' "$TMP/lint_clean.asm"
grep -q 'clobbers  x0, x1, x2, x3, x4, x5, x9, x10, flags' "$TMP/lint_clean.asm"
grep -q 'clobbers  abi\.volatile, flags' "$TMP/lint_clean.asm"
grep -q '^LINT_CLEAN_LEGACY = 7 // advise:ignore prefix-stutter$' "$TMP/lint_clean.asm"
grep -q '^LINT_CLEAN_REGION = 8 // advise:ignore prefix-stutter$' "$TMP/lint_clean.asm"
if grep -q '^    ' "$TMP/lint_clean.asm"; then
    echo "FAIL: emitted .asm still contains 4-space indented lines"
    exit 1
fi
echo "  PASS: dead import pruned, provenance preserved, GP/FP clobbers + tabs clean"

echo "=== 5. Concrete targets: sysv_x64, aapcs64, win64_x64, darwin_a64 ==="
for tgt in sysv_x64 aapcs64 win64_x64 darwin_a64; do
    "$HYDRO_HOST" compile -t "$tgt" --reproducible "$TMP/lint_clean.hydro" -o "$TMP/lint_clean_${tgt}.asm"
    OUT="$("$KY" check --target "$tgt" --check-unemitted --contracts --lint --fmt "$TMP/lint_clean_${tgt}.asm")"
    grep -q '# check summary:' <<< "$OUT"
    if grep -Eq '[1-9][0-9]* (violated|unproven|findings)|error:' <<< "$OUT"; then
        echo "FAIL: concrete target $tgt check findings:"
        printf '%s\n' "$OUT"
        exit 1
    fi
done
echo "  PASS: all 4 concrete targets check clean"

echo "=== 6. Real format module: std/image/tex_codec.hydro ==="
"$HYDRO_HOST" compile --reproducible std/image/tex_codec.hydro -o "$TMP/tex_codec.asm"
OUT="$("$KY" check --target sysv_x64,aapcs64 --check-unemitted --contracts --lint --fmt "$TMP/tex_codec.asm")"
grep -q '# check summary:' <<< "$OUT"
if grep -Eq '[1-9][0-9]* (violated|unproven|findings)|error:' <<< "$OUT"; then
    echo "FAIL: tex_codec.hydro emitted .asm check findings:"
    printf '%s\n' "$OUT"
    exit 1
fi
! grep -q '^import "std/image/tex\.hydro" as tex$' "$TMP/tex_codec.asm"
grep -q '^// @hydro-input kind=hydro path=std/image/tex\.hydro ' "$TMP/tex_codec.asm"
if grep -q '^    ' "$TMP/tex_codec.asm"; then
    echo "FAIL: tex_codec.asm still contains 4-space indented lines"
    exit 1
fi
echo "  PASS: tex_codec.hydro emitted .asm clean with type-only tex import pruned"

echo "=== 7. Adversarial wide abi.volatile_gp on AArch64 else-branch (must stay wide) ==="
cat > "$TMP/wide_a64.asm" << 'EOF'
module_version 1, 0, 0
// hydro: function clob_x11(x: u64): u64
if_arch x86
	contract clob_x11
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end
else
	contract clob_x11
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile_gp, x0, flags
		stack_net 0
	end
end
region text, align=4
clob_x11:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		if_arch aarch64
			mov x11, 1
			add x0, x0, x11
		elseif_arch x86
			mov rax, rdi
			add rax, 1
		end
		ret
	end
end
EOF

cat > "$TMP/wide_caller.hydro" << 'EOF'
module_version 1, 0, 0
import "wide_a64.asm" as w64
region text
	export function call_wide(x: u64): u64
		return w64.clob_x11(x)
	end
end
EOF

"$HYDRO_HOST" compile --reproducible "$TMP/wide_caller.hydro" -o "$TMP/wide_caller.asm"
OUT="$("$KY" check --target sysv_x64,aapcs64 --check-unemitted --contracts --lint --fmt "$TMP/wide_caller.asm")"
grep -q '# check summary:' <<< "$OUT"
if grep -Eq '[1-9][0-9]* (violated|unproven|findings)|error:' <<< "$OUT"; then
    echo "FAIL: wide_caller check failed (interop misclassified wide AArch64 abi.volatile_gp!):"
    printf '%s\n' "$OUT"
    exit 1
fi
echo "  PASS: wide AArch64 abi.volatile_gp+x0 stays wide and proves cleanly on both targets"

echo "=== ALL LINT/FMT CLEAN REGRESSION TESTS PASSED ==="
