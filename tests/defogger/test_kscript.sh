#!/usr/bin/env bash
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
SCRATCH="$ROOT/build/defogger/test_kscript_$$"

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
ADV_OUT="$(nice -n 10 "$KYOGRE" advise --arch x86 --abi sysv_x64 --gc --contracts -I "$ROOT" "$ROOT/tools/defogger/script/test_driver.asm" 2>&1)"
if echo "$ADV_OUT" | grep -qE '\[VIOLATED\]|\[UNPROVEN\]|\[contract-violation\]|\[contract-unproven\]'; then
    echo "$ADV_OUT" | grep -E '\[VIOLATED\]|\[UNPROVEN\]|\[contract-violation\]|\[contract-unproven\]' >&2
    echo "ERROR: contract violation or unproven routine detected" >&2
    exit 1
fi
FINDINGS="$(echo "$ADV_OUT" | grep -v '^# Kyogre' | grep -v '^\[PROVEN' | grep -v '^$' || true)"
if [ -n "$FINDINGS" ]; then
    echo "$FINDINGS" >&2
    echo "ERROR: unexpected advise findings detected" >&2
    exit 1
fi
PROVEN_CNT="$(echo "$ADV_OUT" | grep -c '^\[PROVEN' || true)"
echo "[PASS] ${PROVEN_CNT}/${PROVEN_CNT} contracts PROVEN, 0 advise findings"

echo "==> Assembling kscript_test twice to verify deterministic codegen..."
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 --gc -I "$ROOT" "$ROOT/tools/defogger/script/test_driver.asm" -o "$SCRATCH/kscript_test_1"
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 --gc -I "$ROOT" "$ROOT/tools/defogger/script/test_driver.asm" -o "$SCRATCH/kscript_test_2"
cmp -s "$SCRATCH/kscript_test_1" "$SCRATCH/kscript_test_2"
chmod +x "$SCRATCH/kscript_test_1"
echo "[PASS] deterministic assembly (byte-identical ELF64)"

echo "==> Running kscript_test..."
nice -n 10 "$SCRATCH/kscript_test_1" --fixtures "$ROOT/tests/defogger/fixtures/scripts"
