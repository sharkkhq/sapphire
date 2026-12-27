#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE_BIN:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_prove_m4.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Inductive Floyd-Hoare Loop Proofs + Termination + Memory Bounds (sysv_x64 & aapcs64) ==="
cat > "$TMP/loops.asm" <<'EOF'
org 0x400000

// 1. Inductive countdown proving both postcondition AND termination for ALL 2^64 inputs!
contract count_down
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == 0
end
count_down:
	do
		let n @ abi.arg0, r @ abi.ret0
		r := n
		// prove: invariant abi.ret0 <=u old(abi.arg0)
		// prove: decreases abi.ret0
		while r ~= 0 do
			r -= 1
		end
		ret
	end

// 2. Inductive bounded byte-fill loop: proves EVERY store stays inside writes[dst, len] AND terminates!
contract zero_bytes
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
	requires  no_uadd_ovf(abi.arg0, abi.arg1)
	writes    abi.arg0, abi.arg1
	ensures   abi.ret0 == old(abi.arg1)
end
zero_bytes:
	do
		let dst @ abi.arg0, len @ abi.arg1, i @ abi.t0, z @ abi.t1, r @ abi.ret0
		i = 0
		z = 0
		// prove: invariant abi.t0 <=u old(abi.arg1)
		// prove: invariant abi.arg0 == old(abi.arg0) && abi.arg1 == old(abi.arg1)
		// prove: decreases old(abi.arg1) - abi.t0
		while i <u len do
			mem8[dst + i] = z
			i += 1
		end
		r = i
		ret
	end
EOF

"$KY" prove --target sysv_x64,aapcs64 --check-mem "$TMP/loops.asm" > "$TMP/loops.out"
cat "$TMP/loops.out"
test "$(grep -c '# prove summary: 2 proven, 0 violated, 0 unproven, 0 bounded' "$TMP/loops.out")" -eq 2
echo "  PASS: Inductive loops + termination + memory bounds PROVEN on BOTH sysv_x64 AND aapcs64!"

echo "=== 2. Negative Loop Tests (Initiation, Consecution, Termination, Loop OOB) ==="
cat > "$TMP/bad_init.asm" <<'EOF'
org 0x400000
contract bad_init
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == 0
end
bad_init:
	do
		let n @ abi.arg0, r @ abi.ret0
		r := n
		// Fails initiation when arg0 > 10!
		// prove: invariant abi.ret0 <=u 10
		while r ~= 0 do
			r -= 1
		end
		ret
	end
EOF
if "$KY" prove --target sysv_x64 "$TMP/bad_init.asm" > "$TMP/bad_init.out" 2>&1; then
	echo "FAIL: bad_init should be VIOLATED"
	exit 1
fi
cat "$TMP/bad_init.out"
grep -q 'initiation' "$TMP/bad_init.out"
echo "  PASS: bad loop initiation caught!"

cat > "$TMP/bad_step.asm" <<'EOF'
org 0x400000
contract bad_step
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
	requires  abi.arg0 <=u 10
	ensures   abi.ret0 == 0
end
bad_step:
	do
		let n @ abi.arg0, r @ abi.ret0
		r := n
		// Fails consecution (body increments instead of decrementing -> breaks <=u 10 & decreases!)
		// prove: invariant abi.ret0 <=u 10
		// prove: decreases abi.ret0
		while r ~= 0 do
			r += 1
		end
		ret
	end
EOF
if "$KY" prove --target sysv_x64 "$TMP/bad_step.asm" > "$TMP/bad_step.out" 2>&1; then
	echo "FAIL: bad_step should be VIOLATED"
	exit 1
fi
cat "$TMP/bad_step.out"
grep -qE 'consecution|decreases' "$TMP/bad_step.out"
echo "  PASS: broken loop consecution/termination caught!"

cat > "$TMP/loop_oob.asm" <<'EOF'
org 0x400000
contract buggy_fill
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
	requires  abi.arg1 <u 0xffffffffffffffff
	writes    abi.arg0, abi.arg1
	ensures   abi.ret0 == 0
end
buggy_fill:
	do
		let dst @ abi.arg0, len @ abi.arg1, i @ abi.t0, z @ abi.t1, r @ abi.ret0
		i = 0
		z = 0
		// Off-by-one bug: i <=u len writes at dst[len] (invariant holds, memory safety fails!)
		// prove: invariant abi.t0 <=u old(abi.arg1) + 1
		// prove: invariant abi.arg0 == old(abi.arg0) && abi.arg1 == old(abi.arg1)
		while i <=u len do
			mem8[dst + i] = z
			i += 1
		end
		r = 0
		ret
	end
EOF
if "$KY" prove --target sysv_x64 --check-mem "$TMP/loop_oob.asm" > "$TMP/loop_oob.out" 2>&1; then
	echo "FAIL: loop_oob off-by-one write should be VIOLATED"
	exit 1
fi
cat "$TMP/loop_oob.out"
grep -q 'memory write out of declared writes bounds' "$TMP/loop_oob.out"
echo "  PASS: inductive loop off-by-one buffer overrun caught!"

echo "=== 3. Honest --bmc <k> (BOUNDED_OK never rebranded as PROVEN; catches bugs within k) ==="
cat > "$TMP/bmc_ok.asm" <<'EOF'
org 0x400000
contract spin_bmc
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == 0
end
spin_bmc:
	do
		let n @ abi.arg0, r @ abi.ret0
		r := n
		while r ~= 0 do
			r -= 1
		end
		ret
	end
EOF
"$KY" prove --target sysv_x64 --bmc 4 "$TMP/bmc_ok.asm" > "$TMP/bmc_ok.out"
cat "$TMP/bmc_ok.out"
grep -q '\[BOUNDED \] spin_bmc' "$TMP/bmc_ok.out"
grep -q '0 proven, 0 violated, 0 unproven, 1 bounded' "$TMP/bmc_ok.out"
"$KY" prove --target sysv_x64 --bmc 4 --json "$TMP/bmc_ok.asm" > "$TMP/bmc_ok.json"
python3 - "$TMP/bmc_ok.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["summary"]["bounded"] == 1 and d["summary"]["proven"] == 0, d
assert d["routines"][0]["status"] == "bounded_ok", d
PY
echo "  PASS: --bmc honestly reports [BOUNDED ] / bounded_ok (never PROVEN)!"

echo "=== 4. Modular Interprocedural Call Proofs (Positive & Negative Precondition Violation) ==="
cat > "$TMP/calls.asm" <<'EOF'
org 0x400000

contract add_safe
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
	requires  no_uadd_ovf(abi.arg0, abi.arg1)
	ensures   abi.ret0 == old(abi.arg0) + old(abi.arg1)
end
add_safe:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		r := a
		r += b
		ret
	end

contract add3_safe
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
	requires  abi.arg0 <=u 0x3fffffffffffffff
	requires  abi.arg1 <=u 0x3fffffffffffffff
	requires  abi.arg2 <=u 0x3fffffffffffffff
	ensures   abi.ret0 == old(abi.arg0) + old(abi.arg1) + old(abi.arg2)
end
add3_safe:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let sc @ abi.s0
		frame save abi.lr, abi.s0, align 16
			sc = a2
			invoke add_safe
			a0 := r0
			a1 = sc
			invoke add_safe
		end
		ret
	end
EOF

"$KY" prove --target sysv_x64,aapcs64 "$TMP/calls.asm" > "$TMP/calls.out"
cat "$TMP/calls.out"
test "$(grep -c '# prove summary: 2 proven, 0 violated, 0 unproven, 0 bounded' "$TMP/calls.out")" -eq 2
echo "  PASS: Modular interprocedural call proof (add3_safe -> add_safe) PROVEN on BOTH sysv_x64 & aapcs64!"

cat > "$TMP/calls_bad.asm" <<'EOF'
org 0x400000

contract add_safe
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
	requires  no_uadd_ovf(abi.arg0, abi.arg1)
	ensures   abi.ret0 == old(abi.arg0) + old(abi.arg1)
end
add_safe:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		r := a
		r += b
		ret
	end

contract bad_caller
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
	// Missing requires no_uadd_ovf -> violates callee's requires!
	ensures   abi.ret0 == old(abi.arg0) + old(abi.arg1)
end
bad_caller:
	do
		frame save abi.lr, align 16
			invoke add_safe
		end
		ret
	end
EOF
if "$KY" prove --target sysv_x64 --only bad_caller "$TMP/calls_bad.asm" > "$TMP/calls_bad.out" 2>&1; then
	echo "FAIL: bad_caller violating callee requires should be VIOLATED"
	exit 1
fi
cat "$TMP/calls_bad.out"
grep -q 'callee requires precondition violated at callsite' "$TMP/calls_bad.out"
echo "  PASS: Callsite precondition violation caught with concrete counterexample!"

echo "=== 5. Offline Embedded Unown Loop & Call Proofs (empty PATH, --no-cache) ==="
EMPTY_BIN="$TMP/empty_bin"
mkdir -p "$EMPTY_BIN"
env -u SAPPHIRE_SOLVER -u SAPPHIRE_CROSS_CHECK PATH="$EMPTY_BIN" \
	"$KY" prove --no-cache --target sysv_x64 --check-mem "$TMP/loops.asm" > "$TMP/loops_off.out"
grep -q '# prove summary: 2 proven, 0 violated, 0 unproven, 0 bounded' "$TMP/loops_off.out"
grep -q 'unown-embedded (de40a0d3)' "$TMP/loops_off.out"
env -u SAPPHIRE_SOLVER -u SAPPHIRE_CROSS_CHECK PATH="$EMPTY_BIN" \
	"$KY" prove --no-cache --target sysv_x64 "$TMP/calls.asm" > "$TMP/calls_off.out"
grep -q '# prove summary: 2 proven, 0 violated, 0 unproven, 0 bounded' "$TMP/calls_off.out"
grep -q 'unown-embedded (de40a0d3)' "$TMP/calls_off.out"
echo "  PASS: Offline embedded Unown loop & call proofs verified (empty PATH, unown-embedded)!"

echo "ALL MILESTONE 4 LOOP & CALL PROOF TESTS PASSED"
