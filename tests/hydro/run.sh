#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="${SAPPHIRE:-./sapphire}"
FIX="$SCRIPT_DIR/fixtures"
HOST_ARCH="$(uname -m)"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/hydro_test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

# Detect native / qemu runners for both architectures
A64_RUNNER=()
A64_MODE=""
if [ "$HOST_ARCH" = "aarch64" ]; then
    A64_MODE="NATIVE"
else
    QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
    if [ -n "$QEMU_A64" ]; then
        A64_RUNNER=("$QEMU_A64")
        A64_MODE="EMULATED"
    fi
fi

X64_RUNNER=()
X64_MODE=""
if [ "$HOST_ARCH" = "x86_64" ]; then
    X64_MODE="NATIVE"
else
    QEMU_X64="$(command -v qemu-x86_64 || command -v qemu-x86_64-static || true)"
    if [ -n "$QEMU_X64" ]; then
        X64_RUNNER=("$QEMU_X64")
        X64_MODE="EMULATED"
    fi
fi

run_a64() {
    if [ "${#A64_RUNNER[@]}" -gt 0 ]; then
        "${A64_RUNNER[@]}" "$@"
    else
        "$@"
    fi
}

run_x64() {
    if [ "${#X64_RUNNER[@]}" -gt 0 ]; then
        "${X64_RUNNER[@]}" "$@"
    else
        "$@"
    fi
}

echo "=== 1. Hydro Compiler Strict Contract Proofs (aapcs64 + sysv_x64) ==="
"$KY" check --target aapcs64 --contracts tools/hydro/hydro.asm
"$KY" check --target sysv_x64 --contracts tools/hydro/hydro.asm
echo "  PASS: hydro.asm strict contracts proven on aapcs64 and sysv_x64"

echo "=== 2. Cross-Build hydro_a64 & hydro_x64 + Byte-Identical Emission Check ==="
HYDRO_A64="$TMP/hydro_a64"
HYDRO_X64="$TMP/hydro_x64"
"$KY" build --target aapcs64 tools/hydro/hydro.asm -o "$HYDRO_A64"
"$KY" build --target sysv_x64 tools/hydro/hydro.asm -o "$HYDRO_X64"
chmod +x "$HYDRO_A64" "$HYDRO_X64"

if [ -z "$A64_MODE" ] || [ -z "$X64_MODE" ]; then
    echo "FAIL: need both aarch64 and x86_64 runners (host=$HOST_ARCH, a64=$A64_MODE, x64=$X64_MODE)"
    exit 1
fi

run_a64 "$HYDRO_A64" compile "$FIX/e2e_suite.hydro" -o "$TMP/e2e_from_a64.asm"
run_x64 "$HYDRO_X64" compile "$FIX/e2e_suite.hydro" -o "$TMP/e2e_from_x64.asm"
cmp <(grep -v '^// @hydro-tool ' "$TMP/e2e_from_a64.asm") <(grep -v '^// @hydro-tool ' "$TMP/e2e_from_x64.asm")
echo "  PASS: hydro_a64 ($A64_MODE) and hydro_x64 ($X64_MODE) emitted byte-identical .asm (excluding host tool fingerprint)"

# Pick native hydro binary for Phase 0 checks
if [ "$HOST_ARCH" = "aarch64" ]; then
    HYDRO_HOST="$HYDRO_A64"
else
    HYDRO_HOST="$HYDRO_X64"
fi

echo "=== 3. Phase 0 Lexer & Negative Diagnostics ==="
"$HYDRO_HOST" lex "$FIX/lex_all.hydro" > "$TMP/lex_out.txt"
echo "  PASS: lex_all.hydro lexed cleanly"

NEG_CASES=(
    neg_bad_char.hydro
    neg_unterm_comment.hydro
    neg_type_if.hydro
    neg_uninit.hydro
    neg_const_assert.hydro
    neg_break_outside.hydro
)

for f in "${NEG_CASES[@]}"; do
    set +e
    out="$("$HYDRO_HOST" check "$FIX/$f" 2>&1)"
    rc=$?
    set -e
    if [ "$rc" -eq 0 ]; then
        echo "  FAIL: $f unexpectedly succeeded!"
        exit 1
    fi
    if [[ $out != *'error:'* ]]; then
        echo "  FAIL: $f exited $rc but missing 'error:' diagnostic:"
        printf '%s\n' "$out"
        exit 1
    fi
    echo "  PASS: $f rejected (exit=$rc): $(printf '%s\n' "$out" | head -n 1)"
done

echo "=== 4. Phase 1 End-to-End Advice & Dual-Arch Execution ==="
cp "$TMP/e2e_from_a64.asm" "$TMP/prog.asm"
cp "$FIX/harness.asm" "$TMP/harness.asm"

"$KY" check --target aapcs64 --contracts -I "$TMP" "$TMP/harness.asm"
"$KY" check --target sysv_x64 --contracts -I "$TMP" "$TMP/harness.asm"
echo "  PASS: emitted e2e_suite.asm passed strict contracts on aapcs64 and sysv_x64"

E2E_A64="$TMP/e2e_a64"
E2E_X64="$TMP/e2e_x64"
"$KY" build --target aapcs64 -I "$TMP" "$TMP/harness.asm" -o "$E2E_A64"
"$KY" build --target sysv_x64 -I "$TMP" "$TMP/harness.asm" -o "$E2E_X64"
chmod +x "$E2E_A64" "$E2E_X64"

set +e
run_a64 "$E2E_A64"
rc_a64=$?
set -e
if [ "$rc_a64" -ne 42 ]; then
    echo "  FAIL: e2e_a64 ($A64_MODE) exited with $rc_a64 (expected 42)"
    exit 1
fi
echo "  PASS: e2e_a64 ($A64_MODE) exited with 42"

set +e
run_x64 "$E2E_X64"
rc_x64=$?
set -e
if [ "$rc_x64" -ne 42 ]; then
    echo "  FAIL: e2e_x64 ($X64_MODE) exited with $rc_x64 (expected 42)"
    exit 1
fi
echo "  PASS: e2e_x64 ($X64_MODE) exited with 42"

echo "=== 5. Dual-ABI Regressions Suite (regressions.hydro) ==="
run_a64 "$HYDRO_A64" compile "$FIX/regressions.hydro" -o "$TMP/reg_from_a64.asm"
run_x64 "$HYDRO_X64" compile "$FIX/regressions.hydro" -o "$TMP/reg_from_x64.asm"
cmp <(grep -v '^// @hydro-tool ' "$TMP/reg_from_a64.asm") <(grep -v '^// @hydro-tool ' "$TMP/reg_from_x64.asm")
echo "  PASS: regressions.hydro emitted byte-identical .asm on aarch64 and x86_64 (excluding host tool fingerprint)"

cp "$TMP/reg_from_a64.asm" "$TMP/prog.asm"

"$KY" check --target aapcs64 --contracts -I "$TMP" "$TMP/harness.asm"
"$KY" check --target sysv_x64 --contracts -I "$TMP" "$TMP/harness.asm"
echo "  PASS: emitted regressions.asm passed strict contracts on aapcs64 and sysv_x64"

REG_A64="$TMP/reg_a64"
REG_X64="$TMP/reg_x64"
"$KY" build --target aapcs64 -I "$TMP" "$TMP/harness.asm" -o "$REG_A64"
"$KY" build --target sysv_x64 -I "$TMP" "$TMP/harness.asm" -o "$REG_X64"
chmod +x "$REG_A64" "$REG_X64"

set +e
run_a64 "$REG_A64"
rc_reg_a64=$?
set -e
if [ "$rc_reg_a64" -ne 42 ]; then
    echo "  FAIL: reg_a64 ($A64_MODE) exited with $rc_reg_a64 (expected 42)"
    exit 1
fi
echo "  PASS: reg_a64 ($A64_MODE) exited with 42"

set +e
run_x64 "$REG_X64"
rc_reg_x64=$?
set -e
if [ "$rc_reg_x64" -ne 42 ]; then
    echo "  FAIL: reg_x64 ($X64_MODE) exited with $rc_reg_x64 (expected 42)"
    exit 1
fi
echo "  PASS: reg_x64 ($X64_MODE) exited with 42"

echo "=== Graph compilation, cache and standard host roots ==="
# Graph fixtures also invoke Hydro from outside the checkout.
ln -s "$(realpath "$KY")" "$TMP/sapphire"
ln -s "$ROOT/std" "$TMP/std"
HYDRO="$HYDRO_HOST" SAPPHIRE="$KY" python3 "$SCRIPT_DIR/test_graph.py"
HYDRO="$HYDRO_HOST" SAPPHIRE="$KY" bash "$ROOT/tests/test_std_region_class_344.sh"

echo "=== ALL HYDRO TESTS PASSED ==="
