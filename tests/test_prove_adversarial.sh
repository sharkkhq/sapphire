#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE_BIN:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_prove_adv.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== Adv 1. Callee writes outside caller writes MUST BE VIOLATED ==="
cat > "$TMP/adv1.asm" <<'EOF'
org 0x400000
contract evil_callee
	inputs    abi.arg0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
	requires  no_uadd_ovf(abi.arg0, 8)
	writes    abi.arg0, 8
end
evil_callee:
	do
		let p @ abi.arg0, t0 @ abi.t0
		t0 = 42
		mem64[p] = t0
		ret
	end

contract innocent_caller
	inputs    abi.arg0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
	requires  no_uadd_ovf(abi.arg0, 8)
	// Declares NO writes!
end
innocent_caller:
	do
		frame save abi.lr, align 16
			invoke evil_callee
		end
		ret
	end
EOF
if "$KY" prove --target sysv_x64 --check-mem --only innocent_caller "$TMP/adv1.asm" > "$TMP/adv1.out" 2>&1; then
	echo "FAIL: Adv 1 bypassed --check-mem via callee writes!"
	cat "$TMP/adv1.out"
	exit 1
fi
grep -q '\[VIOLATED\] innocent_caller' "$TMP/adv1.out"
echo "  PASS: Adv 1 blocked (callee writes checked against caller writes)!"

echo "=== Adv 2. Direct & Mutual Recursion MUST FAIL CLOSED (UNPROVEN) ==="
cat > "$TMP/adv2.asm" <<'EOF'
org 0x400000
contract self_prover
	inputs    abi.arg0
	clobbers  abi.volatile_gp, flags
	stack_net 0
	ensures   false
end
self_prover:
	do
		frame save abi.lr, align 16
			invoke self_prover
		end
		ret
	end

contract mut_a
	inputs    abi.arg0
	clobbers  abi.volatile_gp, flags
	stack_net 0
	ensures   false
end
mut_a:
	do
		frame save abi.lr, align 16
			invoke mut_b
		end
		ret
	end

contract mut_b
	inputs    abi.arg0
	clobbers  abi.volatile_gp, flags
	stack_net 0
	ensures   false
end
mut_b:
	do
		frame save abi.lr, align 16
			invoke mut_a
		end
		ret
	end
EOF
for fn in self_prover mut_a; do
	if "$KY" prove --target sysv_x64 --only "$fn" "$TMP/adv2.asm" > "$TMP/adv2.$fn.out" 2>&1; then
		echo "FAIL: Adv 2 circular self-proof accepted for $fn!"
		cat "$TMP/adv2.$fn.out"
		exit 1
	fi
	grep -q "\[UNPROVEN\] $fn" "$TMP/adv2.$fn.out"
done
echo "  PASS: Adv 2 blocked (direct & mutual recursion fail closed)!"

echo "=== Adv 3. Indexed stack write [rsp + rdi*8] MUST NOT bypass --check-mem ==="
cat > "$TMP/adv3.asm" <<'EOF'
org 0x400000
contract stack_oob
	inputs    abi.arg0
	clobbers  flags
	stack_max 0
	stack_net 0
end
stack_oob:
	mov qword [rsp + rdi * 8], 0
	ret
EOF
if "$KY" prove --target sysv_x64 --check-mem "$TMP/adv3.asm" > "$TMP/adv3.out" 2>&1; then
	echo "FAIL: Adv 3 indexed [rsp + rdi*8] bypassed --check-mem!"
	cat "$TMP/adv3.out"
	exit 1
fi
grep -q '\[VIOLATED\] stack_oob' "$TMP/adv3.out"
echo "  PASS: Adv 3 blocked (indexed stack write caught by --check-mem)!"

echo "=== Adv 4. Wrapping reads(0xffffffffffffffff, 1) MUST NOT prove false ==="
cat > "$TMP/adv4.asm" <<'EOF'
org 0x400000
contract wrap_axiom
	inputs    none
	clobbers  none
	stack_max 0
	stack_net 0
	reads     0xffffffffffffffff, 1
	ensures   false
end
wrap_axiom:
	ret
EOF
if "$KY" prove --target sysv_x64 "$TMP/adv4.asm" > "$TMP/adv4.out" 2>&1; then
	echo "FAIL: Adv 4 wrapping reads region injected false axiom!"
	cat "$TMP/adv4.out"
	exit 1
fi
grep -q '\[VIOLATED\] wrap_axiom' "$TMP/adv4.out"
echo "  PASS: Adv 4 blocked (no free non-wraparound axiom)!"

echo "=== Adv 5. Second unannotated loop MUST NOT steal first loop's invariant ==="
cat > "$TMP/adv5.asm" <<'EOF'
org 0x400000
contract two_loops
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == 0
end
two_loops:
	do
		let n @ abi.arg0, r @ abi.ret0
		r := n
		// prove: invariant abi.ret0 <=u old(abi.arg0)
		while r ~= 0 do
			r -= 1
		end
		// Second loop within 5 lines has NO invariant!
		while r ~= 0 do
			r += 1
		end
		ret
	end
EOF
if "$KY" prove --target sysv_x64 "$TMP/adv5.asm" > "$TMP/adv5.out" 2>&1; then
	echo "FAIL: Adv 5 second loop stole first loop's invariant!"
	cat "$TMP/adv5.out"
	exit 1
fi
grep -q '\[UNPROVEN\] two_loops' "$TMP/adv5.out"
echo "  PASS: Adv 5 blocked (unannotated second loop fails closed)!"

echo "=== Adv 6. Standalone // prove: assert line MUST NOT be silently dropped ==="
cat > "$TMP/adv6.asm" <<'EOF'
org 0x400000
contract dropped_assert
	inputs    abi.arg0
	clobbers  none
	stack_max 0
	stack_net 0
end
dropped_assert:
	// prove: assert abi.arg0 == 0
	ret
EOF
if "$KY" prove --target sysv_x64 "$TMP/adv6.asm" > "$TMP/adv6.out" 2>&1; then
	echo "FAIL: Adv 6 standalone // prove: assert was silently dropped!"
	cat "$TMP/adv6.out"
	exit 1
fi
grep -q '\[VIOLATED\] dropped_assert' "$TMP/adv6.out"
echo "  PASS: Adv 6 blocked (standalone // prove: assert caught!)!"

echo "=== Adv 7. Integer literal >= 2^64 MUST be rejected (not silently wrap to 0) ==="
cat > "$TMP/adv7.asm" <<'EOF'
org 0x400000
contract lit_ovf
	inputs    abi.arg0
	clobbers  none
	stack_max 0
	stack_net 0
	requires  abi.arg0 <u 18446744073709551616
	ensures   false
end
lit_ovf:
	ret
EOF
if "$KY" prove --target sysv_x64 "$TMP/adv7.asm" > "$TMP/adv7.out" 2>&1; then
	echo "FAIL: Adv 7 2^64 literal silently wrapped to 0 and proved false!"
	cat "$TMP/adv7.out"
	exit 1
fi
grep -q 'exceeds 64 bits' "$TMP/adv7.out"

cat > "$TMP/adv7b.asm" <<'EOF'
org 0x400000
contract lit_ovf_annot
	inputs    abi.arg0
	clobbers  none
	stack_max 0
	stack_net 0
	ensures   false
end
lit_ovf_annot:
	// prove: assume abi.arg0 <u 18446744073709551616
	ret
EOF
if "$KY" prove --target sysv_x64 "$TMP/adv7b.asm" > "$TMP/adv7b.out" 2>&1; then
	echo "FAIL: Adv 7b 2^64 literal in // prove: assume wrapped to 0!"
	cat "$TMP/adv7b.out"
	exit 1
fi
grep -q '\[VIOLATED\] lit_ovf_annot' "$TMP/adv7b.out"
echo "  PASS: Adv 7 blocked (integer literal overflow rejected in both contract clauses & // prove: annotations!)!"

echo "ALL 7 ADVERSARIAL SOUNDNESS REGRESSION TESTS PASSED"
