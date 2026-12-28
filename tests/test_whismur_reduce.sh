#!/usr/bin/env bash
# tests/test_whismur_reduce.sh — Verification suite for std/audio/whismur_reduce.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/test_whismur_reduce.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

ALL_6_ABIS="sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64"
MOD="std/audio/whismur_reduce.hydro"

echo "=== 1. Zero-Byte Import & Layer 1 Purity Across All 6 ABIs ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/audio/whismur_types.asm" as wt
import "std/audio/whismur_reduce.hydro" as wr
EOF

for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

if grep -vE '^[[:space:]]*//' "$MOD" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
	echo "FAIL: $MOD contains syscall/svc/sys_trap"
	exit 1
fi
if grep -vE '^[[:space:]]*//' "$MOD" | grep -q 'abi\.s5'; then
	echo "FAIL: $MOD touches abi.s5 (violates pin-safety)"
	exit 1
fi
if grep -vE '^[[:space:]]*//' "$MOD" | grep -qE 'import[[:space:]]+".*os/|import[[:space:]]+".*abi/'; then
	echo "FAIL: Layer 1 module $MOD has OS/ABI import"
	exit 1
fi
echo "PASS: 0-byte import across all 6 ABIs; Layer 1 purity & pin-safety verified."

echo "=== 2. Direct 6-ABI Contract, Pin-Safety, Lint & Format Proofs ==="
out=$("$SAPPHIRE" check --target "$ALL_6_ABIS" --check-unemitted --std-pin --pin-safe --lint --fmt "$MOD" 2>&1)
if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 6 ]; then
	printf '%s\n' "$out"
	echo "FAIL: 6-ABI check failed on $MOD"
	exit 1
fi
echo "PASS: $MOD proven with 0 findings across all 6 ABIs."

if [ -x "$HYDRO" ]; then
	echo "=== 3. Hydro FFI Surface Check ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/audio/whismur_types.asm" as wt
import "std/audio/whismur_reduce.hydro" as wr

region text
export function check_reduce(lanes: *const wt.Lane, count: usize, dst: *f32, samples: usize)
	wr.reduce(lanes, count, dst, samples)
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1 || true)
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		printf '%s\n' "$hydro_out"
		echo "FAIL: ./hydro check failed"
		exit 1
	fi
	echo "PASS: ./hydro check verified whismur_reduce FFI surface."
fi

echo "=== 4. Dual-Arch Runtime Verification (sysv_x64 + aapcs64) ==="
"$SAPPHIRE" build --target sysv_x64 tests/test_whismur_reduce.asm -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
if [ "$X64_CAN_RUN" -eq 1 ]; then
	run_x64 "$TMP/test_x64"
	echo "PASS [sysv_x64]: all runtime vectors verified."
else
	echo "FAIL: cannot execute sysv_x64 binary on this host"
	exit 1
fi

"$SAPPHIRE" build --target aapcs64 tests/test_whismur_reduce.asm -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
if [ "$A64_CAN_RUN" -eq 1 ]; then
	run_a64 "$TMP/test_a64"
	echo "PASS [aapcs64]: all runtime vectors verified."
else
	echo "FAIL: cannot execute aapcs64 binary on this host"
	exit 1
fi

echo "ALL TESTS PASSED: tests/test_whismur_reduce.sh"
