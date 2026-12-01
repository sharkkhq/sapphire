#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
SCRATCH="$ROOT/build/kdb/test_kscript_$$"

cleanup() {
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

if [ ! -x "$KYOGRE" ]; then
    echo "ERROR: kyogre assembler not found at $KYOGRE" >&2
    exit 1
fi

echo "==> Checking Kyogre contracts on Kscript modules..."
ADV_OUT="$(nice -n 10 "$KYOGRE" advise --arch x86 --abi sysv_x64 --gc --contracts -I "$ROOT" "$ROOT/tools/kdb/script/test_driver.asm" 2>&1)"
if echo "$ADV_OUT" | grep -qE '\[VIOLATED\]|\[contract-violation\]'; then
    echo "$ADV_OUT" >&2
    echo "ERROR: contract violation detected" >&2
    exit 1
fi
echo "[PASS] 0 contract violations"

echo "==> Assembling kscript_test twice to verify deterministic codegen..."
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 --gc -I "$ROOT" "$ROOT/tools/kdb/script/test_driver.asm" -o "$SCRATCH/kscript_test_1"
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 --gc -I "$ROOT" "$ROOT/tools/kdb/script/test_driver.asm" -o "$SCRATCH/kscript_test_2"
cmp -s "$SCRATCH/kscript_test_1" "$SCRATCH/kscript_test_2"
chmod +x "$SCRATCH/kscript_test_1"
echo "[PASS] deterministic assembly (byte-identical ELF64)"

echo "==> Running kscript_test..."
nice -n 10 "$SCRATCH/kscript_test_1" --fixtures "$ROOT/tests/kdb/fixtures/scripts"
