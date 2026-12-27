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

echo "=== Adv 8. Unsupported instruction MUST fail closed (UNPROVEN) ==="
cat > "$TMP/adv8.asm" <<'EOF'
org 0x400000
contract unsup_rdtsc
	inputs    none
	outputs   abi.ret0
	clobbers  abi.arg2, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == 0
end
unsup_rdtsc:
	rdtsc
	ret
EOF
if "$KY" prove --target sysv_x64 "$TMP/adv8.asm" > "$TMP/adv8.out" 2>&1; then
	echo "FAIL: Adv 8 unsupported instruction must fail closed as UNPROVEN"
	cat "$TMP/adv8.out"
	exit 1
fi
grep -q '\[UNPROVEN\] unsup_rdtsc' "$TMP/adv8.out"
echo "  PASS: Adv 8 blocked (unsupported instruction fails closed as UNPROVEN)!"

echo "=== Adv 9. Unknown/indirect callee MUST fail closed in prove AND violate calls/syscalls/allocations none ==="
cat > "$TMP/adv9.asm" <<'EOF'
org 0x400000
contract indirect_caller
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
	calls     none
	allocations none
	syscalls  none
	ensures   abi.ret0 == 0
end
indirect_caller:
	do
		let fn_ptr @ abi.arg0
		frame save abi.lr, align 16
			invoke_ind @fn_ptr
		end
		ret
	end
EOF
if "$KY" check --contracts --target sysv_x64 "$TMP/adv9.asm" > "$TMP/adv9_chk.out" 2>&1; then
	echo "FAIL: Adv 9 indirect call must violate calls/allocations/syscalls none"
	cat "$TMP/adv9_chk.out"
	exit 1
fi
grep -q 'calls none' "$TMP/adv9_chk.out"
grep -q 'allocations none' "$TMP/adv9_chk.out"
grep -q 'syscalls none' "$TMP/adv9_chk.out"
if "$KY" prove --target sysv_x64 "$TMP/adv9.asm" > "$TMP/adv9_prv.out" 2>&1; then
	echo "FAIL: Adv 9 indirect call must fail closed in prove"
	cat "$TMP/adv9_prv.out"
	exit 1
fi
echo "  PASS: Adv 9 blocked (indirect/unknown callee violates effect budgets & fails closed)!"

echo "=== Adv 10. Missing or failing solver MUST fail closed (UNPROVEN, nonzero exit) ==="
cat > "$TMP/adv10.asm" <<'EOF'
org 0x400000
contract need_solver
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
	requires  abi.arg0 <u 100 && abi.arg1 <u 100
	ensures   abi.ret0 <u 200
end
need_solver:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		r := a
		r += b
		ret
	end
EOF
if "$KY" prove --target sysv_x64 --solver /nonexistent/unown "$TMP/adv10.asm" > "$TMP/adv10_miss.out" 2>&1; then
	echo "FAIL: Adv 10 missing solver must fail closed!"
	cat "$TMP/adv10_miss.out"
	exit 1
fi
if "$KY" prove --target sysv_x64 --solver /bin/false "$TMP/adv10.asm" > "$TMP/adv10_fail.out" 2>&1; then
	echo "FAIL: Adv 10 crashing solver must fail closed!"
	cat "$TMP/adv10_fail.out"
	exit 1
fi
grep -q '\[UNPROVEN\] need_solver' "$TMP/adv10_fail.out"
echo "  PASS: Adv 10 blocked (missing/crashing solver fails closed as UNPROVEN)!"

echo "=== Adv 11. Cross-Check Disagreement MUST Fail Closed (Never Pick Whichever Passes) ==="
cat > "$TMP/disagree_solver.sh" <<'EOF'
#!/usr/bin/env bash
# Synthetic mock solver that always claims SAT (disagreeing with UNSAT proofs)
while IFS= read -r line; do
	case "$line" in
		*"(check-sat)"*) echo "sat" ;;
		*"(get-model)"*) echo "(model)" ;;
		*"(exit)"*) exit 0 ;;
	esac
done
EOF
chmod +x "$TMP/disagree_solver.sh"
if "$KY" prove --no-cache --target sysv_x64 --cross-check "$TMP/disagree_solver.sh" "$TMP/adv10.asm" > "$TMP/adv11_dis.out" 2>&1; then
	echo "FAIL: Adv 11 cross-check disagreement must fail closed (never pick whichever passes)!"
	cat "$TMP/adv11_dis.out"
	exit 1
fi
grep -qi 'disagree' "$TMP/adv11_dis.out"
echo "  PASS: Adv 11a blocked (synthetic disagreeing cross-check solver rejected with explicit disagreement)!"

# If an independent external solver (~/Sharkk/unown/build/unown, unown, or z3) is installed, verify agreeing cross-check passes
EXT_SOLVER=""
if [ -x "$HOME/Sharkk/unown/build/unown" ]; then
	EXT_SOLVER="$HOME/Sharkk/unown/build/unown"
else
	EXT_SOLVER="$(command -v unown 2>/dev/null || command -v z3 2>/dev/null || true)"
fi
if [ -n "$EXT_SOLVER" ]; then
	"$KY" prove --no-cache --target sysv_x64 --cross-check "$EXT_SOLVER" "$TMP/adv10.asm" > "$TMP/adv11_ok.out"
	grep -q '\[PROVEN  \] need_solver' "$TMP/adv11_ok.out"
	echo "  PASS: Adv 11b agreeing cross-check with $EXT_SOLVER succeeded!"
fi

echo "=== Adv 12. Resource Exhaustion (--solver-budget 1) MUST Fail Closed as UNPROVEN ==="
cat > "$TMP/adv12_hard.asm" <<'EOF'
org 0x400000
contract mul_comm
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == (old(abi.arg0) * old(abi.arg1))
end
mul_comm:
	do
		let a @ abi.arg0, b @ abi.arg1, t0 @ abi.t0, r @ abi.ret0
		r := b
		r *= a
		t0 := a
		t0 ^= b
		t0 ^= b
		if t0 ~= a then
			r = 0
		end
		ret
	end
EOF
if "$KY" prove --no-cache --target sysv_x64 --solver-budget 1 "$TMP/adv12_hard.asm" > "$TMP/adv12.out" 2>&1; then
	echo "FAIL: Adv 12 --solver-budget 1 should exhaust budget and report UNPROVEN"
	cat "$TMP/adv12.out"
	exit 1
fi
grep -q '\[UNPROVEN\] mul_comm' "$TMP/adv12.out"
if SAPPHIRE_SOLVER_BUDGET=1 "$KY" prove --no-cache --target sysv_x64 "$TMP/adv12_hard.asm" > "$TMP/adv12_env.out" 2>&1; then
	echo "FAIL: Adv 12 SAPPHIRE_SOLVER_BUDGET=1 should exhaust budget and report UNPROVEN"
	cat "$TMP/adv12_env.out"
	exit 1
fi
grep -q '\[UNPROVEN\] mul_comm' "$TMP/adv12_env.out"
for bad_bud in 0 -1 18446744073709551617; do
	set +e
	"$KY" prove --no-cache --target sysv_x64 --solver-budget "$bad_bud" "$TMP/adv10.asm" > "$TMP/adv12_bad.out" 2>&1
	rc_bud=$?
	set -e
	if [ "$rc_bud" -ne 2 ]; then
		echo "FAIL: Adv 12 --solver-budget $bad_bud should exit 2 (got $rc_bud)"
		cat "$TMP/adv12_bad.out"
		exit 1
	fi
done
# Overflowing SAPPHIRE_SOLVER_BUDGET must be ignored cleanly (not wrap to 1 and exhaust budget!)
SAPPHIRE_SOLVER_BUDGET=18446744073709551617 "$KY" prove --no-cache --target sysv_x64 "$TMP/adv12_hard.asm" > "$TMP/adv12_ovf_env.out"
grep -q '\[PROVEN  \] mul_comm' "$TMP/adv12_ovf_env.out"
echo "  PASS: Adv 12 blocked (--solver-budget 1, invalid/overflowing budgets rejected with exit 2, overflowing env rejected cleanly)!"

echo "=== Adv 13. Non-Circular Offline Bootstrap (-D SAPPHIRE_DISABLE_EMBEDDED_UNOWN=1) ==="
"$KY" build --target "${HOST_ABI:-sysv_x64}" -D SAPPHIRE_DISABLE_EMBEDDED_UNOWN=1 src/sapphire.asm -o "$TMP/sapphire-noverify"
chmod +x "$TMP/sapphire-noverify"
env -u SAPPHIRE_SOLVER "$TMP/sapphire-noverify" inspect plan --json --target sysv_x64 "$TMP/adv10.asm" > "$TMP/noverify_plan.json"
python3 - "$TMP/noverify_plan.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["solver_backend"] == "none" and d["solver_id"] is None, d
PY
"$TMP/sapphire-noverify" build --target sysv_x64 "$TMP/adv10.asm" -o "$TMP/adv10.bin"
test -s "$TMP/adv10.bin"
echo "  PASS: Adv 13 non-circular offline bootstrap (sapphire-noverify) verified!"

echo "ALL 13 ADVERSARIAL SOUNDNESS REGRESSION TESTS PASSED"
