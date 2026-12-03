#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="./kyogre"
FIX="$SCRIPT_DIR/fixtures"
HOST_ARCH="$(uname -m)"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/hydro_interop.XXXXXX")"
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
    QEMU_X64=""
    if [ -x /usr/local/bin/qemu-x86_64 ]; then
        QEMU_X64="/usr/local/bin/qemu-x86_64"
    else
        QEMU_X64="$(command -v qemu-x86_64 || command -v qemu-x86_64-static || true)"
    fi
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

if [ -z "$A64_MODE" ] || [ -z "$X64_MODE" ]; then
    echo "FAIL: need both aarch64 and x86_64 runners (host=$HOST_ARCH, a64=$A64_MODE, x64=$X64_MODE)"
    exit 1
fi

echo "=== 1. Build hydro_a64 & hydro_x64 and Compile interop.hydro (Byte-Identical Check) ==="
HYDRO_A64="$TMP/hydro_a64"
HYDRO_X64="$TMP/hydro_x64"
"$KY" build --target aapcs64 tools/hydro/hydro.asm -o "$HYDRO_A64"
"$KY" build --target sysv_x64 tools/hydro/hydro.asm -o "$HYDRO_X64"
chmod +x "$HYDRO_A64" "$HYDRO_X64"

run_a64 "$HYDRO_A64" compile "$FIX/interop.hydro" -o "$TMP/interop_a64.asm"
run_x64 "$HYDRO_X64" compile "$FIX/interop.hydro" -o "$TMP/interop_x64.asm"
cmp "$TMP/interop_a64.asm" "$TMP/interop_x64.asm"
echo "  PASS: hydro_a64 ($A64_MODE) and hydro_x64 ($X64_MODE) emitted byte-identical interop.asm"

if [ "$HOST_ARCH" = "aarch64" ]; then
    HYDRO_HOST="$HYDRO_A64"
else
    HYDRO_HOST="$HYDRO_X64"
fi

echo "=== 2. Verify 0-Byte-on-Import Invariant (aapcs64 + sysv_x64) ==="
cp "$TMP/interop_a64.asm" "$TMP/interop_mod.asm"
cat > "$TMP/zero_import.asm" << 'EOF'
if_arch x86
    bits 64
end
import "interop_mod.asm" as hm
EOF

"$KY" build --target aapcs64 -I "$TMP" "$TMP/zero_import.asm" -o "$TMP/zero_a64.bin"
"$KY" build --target sysv_x64 -I "$TMP" "$TMP/zero_import.asm" -o "$TMP/zero_x64.bin"
SZ_A64="$(wc -c < "$TMP/zero_a64.bin" | tr -d ' ')"
SZ_X64="$(wc -c < "$TMP/zero_x64.bin" | tr -d ' ')"
if [ "$SZ_A64" -ne 0 ] || [ "$SZ_X64" -ne 0 ]; then
    echo "  FAIL: importing interop_mod.asm emitted non-zero bytes (aapcs64=$SZ_A64, sysv_x64=$SZ_X64)"
    exit 1
fi
echo "  PASS: importing interop_mod.asm emits 0 bytes on both aapcs64 and sysv_x64"

echo "=== 3. Verify emit alias.region Emission ==="
cat > "$TMP/test_emit.hydro" << 'EOF'
import "std/math.asm" as math
emit math.text
EOF
"$HYDRO_HOST" compile "$TMP/test_emit.hydro" -o "$TMP/test_emit.asm"
grep -q '^import "std/math.asm" as math$' "$TMP/test_emit.asm"
grep -q '^emit math.text$' "$TMP/test_emit.asm"
echo "  PASS: emit math.text emitted verbatim"

echo "=== 4. Strict Contract Proofs & Dual-Arch Execution (interop_harness.asm) ==="
cp "$FIX/interop_harness.asm" "$TMP/interop_harness.asm"
"$KY" check --target sysv_x64,aapcs64 --contracts -I "$TMP" "$TMP/interop_harness.asm"
echo "  PASS: interop_harness.asm strict contracts proven on sysv_x64 and aapcs64"

BIN_A64="$TMP/interop_a64"
BIN_X64="$TMP/interop_x64"
"$KY" build --target aapcs64 -I "$TMP" "$TMP/interop_harness.asm" -o "$BIN_A64"
"$KY" build --target sysv_x64 -I "$TMP" "$TMP/interop_harness.asm" -o "$BIN_X64"
chmod +x "$BIN_A64" "$BIN_X64"

set +e
run_a64 "$BIN_A64"
rc_a64=$?
set -e
if [ "$rc_a64" -ne 42 ]; then
    echo "  FAIL: interop_a64 ($A64_MODE) exited with $rc_a64 (expected 42)"
    exit 1
fi
echo "  PASS: interop_a64 ($A64_MODE) exited with 42"

set +e
run_x64 "$BIN_X64"
rc_x64=$?
set -e
if [ "$rc_x64" -ne 42 ]; then
    echo "  FAIL: interop_x64 ($X64_MODE) exited with $rc_x64 (expected 42)"
    exit 1
fi
echo "  PASS: interop_x64 ($X64_MODE) exited with 42"

echo "=== 5. Negative Diagnostics (unknown member, wrong arity, wrong type, dup alias) ==="
check_neg() {
    local name="$1"
    local src="$2"
    printf '%s\n' "$src" > "$TMP/$name.hydro"
    set +e
    local out
    out="$("$HYDRO_HOST" check "$TMP/$name.hydro" 2>&1)"
    local rc=$?
    set -e
    if [ "$rc" -eq 0 ]; then
        echo "  FAIL: $name unexpectedly succeeded!"
        exit 1
    fi
    if ! printf '%s\n' "$out" | grep -q "error:"; then
        echo "  FAIL: $name exited $rc without 'error:' diagnostic: $out"
        exit 1
    fi
    echo "  PASS: $name rejected (exit=$rc): $(printf '%s\n' "$out" | head -n 1)"
}

check_neg "neg_unk_member" '
import "std/math.asm" as math
function f(): u64
    return math.nope(1)
end
'

check_neg "neg_wrong_arity" '
import "std/math.asm" as math
function f(): u64
    return math.clz_u64(1, 2)
end
'

check_neg "neg_wrong_type" '
import "std/math.asm" as math
function f(): bool
    return math.is_pow2(true)
end
'

check_neg "neg_dup_alias" '
import "std/math.asm" as math
import "std/math.asm" as math
'

check_neg "neg_destr_single" '
import "std/math.asm" as math
function f(): u64
    local a, b = math.clz_u64(1)
    return a
end
'

echo "=== ALL HYDRO INTEROP TESTS PASSED ==="
