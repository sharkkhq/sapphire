#!/usr/bin/env bash
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
SCRATCH="$ROOT/build/defogger/test_kscript_$$"

cleanup() {
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

if [ ! -x "$SAPPHIRE" ]; then
    echo "ERROR: sapphire assembler not found at $SAPPHIRE" >&2
    exit 1
fi

echo "==> Checking Sapphire contracts on Kscript modules..."
ADV_OUT="$(nice -n 10 "$SAPPHIRE" advise --no-lint --no-fmt --target sysv_x64 --prune --contracts "$ROOT/tools/defogger/script/test_driver.asm" 2>&1)"
if echo "$ADV_OUT" | grep -qE '\[VIOLATED\]|\[UNPROVEN\]|\[contract-violation\]|\[contract-unproven\]'; then
    echo "$ADV_OUT" | grep -E '\[VIOLATED\]|\[UNPROVEN\]|\[contract-violation\]|\[contract-unproven\]' >&2
    echo "ERROR: contract violation or unproven routine detected" >&2
    exit 1
fi
FINDINGS="$(echo "$ADV_OUT" | grep -v '^# Sapphire' | grep -v '^\[PROVEN' | grep -v '^$' || true)"
if [ -n "$FINDINGS" ]; then
    echo "$FINDINGS" >&2
    echo "ERROR: unexpected advise findings detected" >&2
    exit 1
fi
PROVEN_CNT="$(echo "$ADV_OUT" | grep -c '^\[PROVEN' || true)"
echo "[PASS] ${PROVEN_CNT}/${PROVEN_CNT} contracts PROVEN, 0 advise findings"

echo "==> Assembling kscript_test twice to verify deterministic codegen..."
nice -n 10 "$SAPPHIRE" build --target sysv_x64 --prune "$ROOT/tools/defogger/script/test_driver.asm" -o "$SCRATCH/kscript_test_1"
nice -n 10 "$SAPPHIRE" build --target sysv_x64 --prune "$ROOT/tools/defogger/script/test_driver.asm" -o "$SCRATCH/kscript_test_2"
cmp -s "$SCRATCH/kscript_test_1" "$SCRATCH/kscript_test_2"
chmod +x "$SCRATCH/kscript_test_1"
echo "[PASS] deterministic assembly (byte-identical ELF64)"

echo "==> Running kscript_test..."
nice -n 10 "$SCRATCH/kscript_test_1" --fixtures "$ROOT/tests/defogger/fixtures/scripts"
