#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE_BIN:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_prove_fe.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Formal clauses & // prove: annotations emit 0 bytes on sysv_x64 & aapcs64 ==="
cat > "$TMP/plain.asm" <<'EOF'
org 0x400000

contract add_u64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

add_u64:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		r := a
		r += b
		ret
	end
EOF

cat > "$TMP/formal.asm" <<'EOF'
org 0x400000

contract add_u64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
	requires  no_uadd_ovf(abi.arg0, abi.arg1)
	ensures   abi.ret0 == old(abi.arg0) + old(abi.arg1)
	ensures   abi.ret0 >=u old(abi.arg0) && abi.ret0 >=u old(abi.arg1)
	reads     abi.arg0, 0
	writes    abi.arg1, 0
	disjoint  abi.arg0, 0, abi.arg1, 0
end

add_u64:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		// prove: assume abi.arg0 <=u 0x7fffffffffffffff
		r := a
		// prove: assert abi.ret0 == old(abi.arg0)
		r += b
		ret
	end
EOF

for tgt in sysv_x64 aapcs64; do
	"$KY" build --target "$tgt" "$TMP/plain.asm" -o "$TMP/plain.$tgt.bin"
	"$KY" build --target "$tgt" "$TMP/formal.asm" -o "$TMP/formal.$tgt.bin"
	cmp "$TMP/plain.$tgt.bin" "$TMP/formal.$tgt.bin"
	"$KY" check --target "$tgt" --contracts "$TMP/formal.asm" > "$TMP/chk.$tgt.out"
	grep -q "1 proven, 0 violated, 0 unproven, 0 findings" "$TMP/chk.$tgt.out"
done
echo "  PASS: 0-byte build invariance & strict contracts on sysv_x64 + aapcs64"

echo "=== 2. Empty formal clause rejected ==="
cat > "$TMP/bad_empty.asm" <<'EOF'
org 0x400000
contract bad_fn
	inputs    abi.arg0
	outputs   abi.ret0
	requires
end
bad_fn:
	do
		let a @ abi.arg0, r @ abi.ret0
		r := a
		ret
	end
EOF
if "$KY" build --target sysv_x64 "$TMP/bad_empty.asm" -o "$TMP/bad.bin" 2>"$TMP/bad.err"; then
	echo "FAIL: empty requires clause was accepted"
	exit 1
fi
grep -q "cannot be empty" "$TMP/bad.err"
echo "  PASS: empty formal clause rejected cleanly"

echo "=== 3. prove CLI alias --help & flag validation ==="
"$KY" prove --help > "$TMP/help.out"
grep -q 'check \[options\].*(--prove)' "$TMP/help.out"
if "$KY" prove --bmc 0 "$TMP/formal.asm" 2>"$TMP/bmc0.err"; then
	echo "FAIL: --bmc 0 should be rejected"
	exit 1
fi
if "$KY" prove --opt-equiv bogus "$TMP/formal.asm" 2>"$TMP/opteq.err"; then
	echo "FAIL: --opt-equiv bogus should be rejected"
	exit 1
fi
echo "  PASS: CLI validation ok"

echo "ALL PROVE FRONTEND TESTS PASSED"
