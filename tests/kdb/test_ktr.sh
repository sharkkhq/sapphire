#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
SCRATCH="$ROOT/build/kdb/test_ktr_$$"

cleanup() {
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

if [ ! -x "$KYOGRE" ]; then
    echo "ERROR: kyogre assembler not found at $KYOGRE" >&2
    exit 1
fi

echo "==> Checking Kyogre contracts on KTR/KIDX modules..."
ADV_OUT="$(nice -n 10 "$KYOGRE" advise --arch x86 --abi sysv_x64 --gc --contracts -I "$ROOT" "$ROOT/tools/kdb/trace/test_driver.asm" 2>&1)"
if echo "$ADV_OUT" | grep -qE '\[VIOLATED\]|\[contract-violation\]'; then
    echo "$ADV_OUT" | grep -E '\[VIOLATED\]|\[contract-violation\]' >&2
    echo "ERROR: contract violation detected" >&2
    exit 1
fi
echo "[PASS] 0 contract violations"

echo "==> Assembling ktr_test twice to verify deterministic codegen..."
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 --gc -I "$ROOT" "$ROOT/tools/kdb/trace/test_driver.asm" -o "$SCRATCH/ktr_test_1"
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 --gc -I "$ROOT" "$ROOT/tools/kdb/trace/test_driver.asm" -o "$SCRATCH/ktr_test_2"
cmp -s "$SCRATCH/ktr_test_1" "$SCRATCH/ktr_test_2"
chmod +x "$SCRATCH/ktr_test_1"
echo "[PASS] deterministic assembly (byte-identical ELF64)"

ARGS=(--dir "$SCRATCH")
if [ "${KTR_BENCH:-0}" = "1" ]; then
    if [ -n "${KTR_BENCH_EVENTS:-}" ]; then
        ARGS+=(--events "$KTR_BENCH_EVENTS")
    else
        ARGS+=(--bench)
    fi
fi

echo "==> Running ktr_test ${ARGS[*]}..."
nice -n 10 "$SCRATCH/ktr_test_1" "${ARGS[@]}"
