#!/usr/bin/env bash
# tests/test_whismur_commands.sh — Dual-arch verification for std/audio/whismur_commands.hydro
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
source "$ROOT/tests/test_common.sh"
cd "$ROOT"

TMP="$(mktemp -d /tmp/opencode/test_whismur_commands.XXXXXX 2>/dev/null || mktemp -d /tmp/test_whismur_commands.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MOD="std/audio/whismur_commands.hydro"

echo "=== 1. Zero-Byte Import Across All 6 ABIs ==="
cat > "$TMP/import_only.asm" <<'EOS'
import "std/audio/whismur_commands.hydro" as whm
EOS
for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done
echo "PASS: 0-byte import across all 6 ABIs."

echo "=== 2. Layer 1 Freestanding Purity & Pin-Safety ==="
if grep -vE '^[[:space:]]*//' "$MOD" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
	echo "FAIL: $MOD contains syscall/svc/sys_trap"
	exit 1
fi
if grep -vE '^[[:space:]]*//' "$MOD" | grep -q 'abi\.s5'; then
	echo "FAIL: $MOD touches abi.s5 (violates pin-safety)"
	exit 1
fi
if grep -vE '^[[:space:]]*//' "$MOD" | grep -qE 'import[[:space:]]+".*os/|import[[:space:]]+".*abi/'; then
	echo "FAIL: Layer 1 module $MOD imports OS/ABI module"
	exit 1
fi
echo "PASS: Layer 1 freestanding purity and pin-safety verified."

echo "=== 3. Contract, Pin-Safe, Lint & Format Proof (sysv_x64, aapcs64) ==="
OUT=$("$SAPPHIRE" check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe --lint --fmt "$MOD" 2>&1)
if [ "$(printf '%s\n' "$OUT" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 2 ]; then
	printf '%s\n' "$OUT"
	echo "FAIL: dual-arch check on $MOD failed"
	exit 1
fi
echo "PASS: 0 violated, 0 unproven, 0 findings on sysv_x64 and aapcs64."

echo "=== 4. Dual-Arch Runtime Verification (x86-64 + AArch64) ==="
"$SAPPHIRE" build --target sysv_x64 tests/test_whismur_commands.asm -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
set +e
run_x64 "$TMP/test_x64"
rc=$?
set -e
if [ "$rc" -ne 0 ]; then
	echo "FAIL: sysv_x64 runtime test exited $rc"
	exit 1
fi
echo "PASS: sysv_x64 runtime test."

"$SAPPHIRE" build --target aapcs64 tests/test_whismur_commands.asm -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
set +e
run_a64 "$TMP/test_a64"
rc=$?
set -e
if [ "$rc" -ne 0 ]; then
	echo "FAIL: aapcs64 runtime test exited $rc"
	exit 1
fi
echo "PASS: aapcs64 runtime test."

echo "ALL TESTS PASSED: tests/test_whismur_commands.sh"
