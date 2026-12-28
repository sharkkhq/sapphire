#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE_BIN:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_prove_eq.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Real std/math/f64_bits.hydro Cross-ABI --equiv & --opt-equiv safe Proofs ==="
"$KY" prove --check-unemitted --equiv --target sysv_x64,aapcs64 --only neg,abs,is_nan,is_finite "$ROOT/std/math/f64_bits.hydro" > "$TMP/std_eq.out"
cat "$TMP/std_eq.out"
grep -q '# equiv summary: 4 proven, 0 violated, 0 unproven' "$TMP/std_eq.out"

"$KY" prove --check-unemitted --opt-equiv safe --target sysv_x64,aapcs64 --only neg,abs,is_nan,is_finite "$ROOT/std/math/f64_bits.hydro" > "$TMP/std_opt.out"
cat "$TMP/std_opt.out"
grep -q '# opt-equiv summary: 8 proven, 0 violated, 0 unproven' "$TMP/std_opt.out"
echo "  PASS: Real std/ IEEE-754 bit routines PROVEN equivalent across x86-64/AArch64 & --opt safe!"

echo "=== 2. Portable Routines --equiv (sysv_x64 == aapcs64 == win64_x64) ==="
cat > "$TMP/port.asm" <<'EOF'
org 0x400000

contract clamp_u64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
	requires  abi.arg1 <=u abi.arg2
end
clamp_u64:
	do
		let x @ abi.arg0, lo @ abi.arg1, hi @ abi.arg2, r @ abi.ret0
		r := x
		if r <u lo then
			r = lo
		elseif r >u hi then
			r = hi
		end
		ret
	end

contract swap_pair
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
swap_pair:
	do
		let p @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, r @ abi.ret0
		t0 = mem64[p]
		t1 = mem64[p + 8]
		mem64[p] = t1
		mem64[p + 8] = t0
		r = 1
		ret
	end
EOF
"$KY" prove --equiv --target sysv_x64,aapcs64 "$TMP/port.asm" > "$TMP/port_eq.out"
cat "$TMP/port_eq.out"
grep -q '# equiv summary: 2 proven, 0 violated, 0 unproven' "$TMP/port_eq.out"

"$KY" prove --equiv --target win64_x64,aapcs64 "$TMP/port.asm" > "$TMP/port_w64.out"
cat "$TMP/port_w64.out"
grep -q '# equiv summary: 2 proven, 0 violated, 0 unproven' "$TMP/port_w64.out"
echo "  PASS: Portable branching + memory routines PROVEN equivalent across sysv_x64, win64_x64 & aapcs64!"

echo "=== 3. Cross-ABI Bug Detection (Catches Subtle AAPCS64 Alias Divergence with Counterexample!) ==="
cat > "$TMP/diverge.asm" <<'EOF'
org 0x400000
contract buggy_abs_diff
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end
buggy_abs_diff:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		if a >=u b then
			r := a
			r -= b
		else
			// Classic aapcs64 bug: r == a == x0, so r = b clobbers a!
			// Works on sysv_x64 (rax != rdi), fails on aapcs64 (x0 == x0)!
			if_arch x86
				mov rax, @b
				sub rax, @a
			elseif_arch aarch64
				mov x0, @b
				sub x0, x0, x0
			end
		end
		ret
	end
EOF
if "$KY" prove --equiv --target sysv_x64,aapcs64 "$TMP/diverge.asm" > "$TMP/div.out" 2>&1; then
	echo "FAIL: cross-ABI divergence in buggy_abs_diff was NOT caught!"
	exit 1
fi
cat "$TMP/div.out"
grep -q '\[VIOLATED\] buggy_abs_diff' "$TMP/div.out"
grep -q 'counterexample:' "$TMP/div.out"
echo "  PASS: Cross-ABI divergence caught statically with concrete counterexample!"

echo "=== 4. Optimizer Translation Validation (--opt-equiv safe & max) + JSON + --emit-smt ==="
"$KY" prove --opt-equiv max --target sysv_x64,aapcs64 --json "$TMP/port.asm" > "$TMP/opt.json"
python3 - "$TMP/opt.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["summary"]["proven"] == 4 and d["summary"]["violated"] == 0, d
PY
"$KY" prove --equiv --target sysv_x64,aapcs64 --json "$TMP/port.asm" > "$TMP/eq.json"
python3 - "$TMP/eq.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["summary"]["proven"] == 2 and d["summary"]["violated"] == 0, d
PY
"$KY" prove --equiv --target sysv_x64,aapcs64 --only clamp_u64 --emit-smt - "$TMP/port.asm" > "$TMP/eq.smt2"
grep -q "(set-logic QF_ABV)" "$TMP/eq.smt2"
grep -q "(check-sat)" "$TMP/eq.smt2"

if "$KY" prove --equiv --target sysv_x64 "$TMP/port.asm" > "$TMP/bad_tgt.out" 2>&1; then
	echo "FAIL: --equiv with 1 target should fail"
	exit 1
fi
echo "  PASS: --opt-equiv max, --json, --emit-smt & target validation OK!"

echo "=== 5. Adversarial --equiv Soundness Checks (Non-Canonical Outputs & Input Mismatches) ==="
cat > "$TMP/adv_out.asm" <<'EOF'
org 0x400000
contract custom_out
	inputs    abi.arg0
	outputs   abi.s0
	clobbers  flags
	stack_max 0
	stack_net 0
end
custom_out:
	do
		let a @ abi.arg0, o @ abi.s0
		if_arch x86
			mov @o, 1
		elseif_arch aarch64
			mov @o, 2
		end
		ret
	end
EOF
if "$KY" prove --equiv --target sysv_x64,aapcs64 "$TMP/adv_out.asm" > "$TMP/adv_out.out" 2>&1; then
	echo "FAIL: non-canonical output register abi.s0 must fail closed in --equiv"
	cat "$TMP/adv_out.out"
	exit 1
fi
grep -q '\[UNPROVEN\] custom_out' "$TMP/adv_out.out"

cat > "$TMP/adv_in.asm" <<'EOF'
org 0x400000
if_abi win64_x64
contract five_args
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end
else
contract five_args
	inputs    abi.arg0, abi.arg4
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end
end
five_args:
	do
		let a @ abi.arg0, r @ abi.ret0
		r := a
		ret
	end
EOF
if "$KY" prove --equiv --target sysv_x64,win64_x64 "$TMP/adv_in.asm" > "$TMP/adv_in.out" 2>&1; then
	echo "FAIL: mismatched input arity across ABIs must fail closed in --equiv"
	cat "$TMP/adv_in.out"
	exit 1
fi
grep -q '\[UNPROVEN\] five_args' "$TMP/adv_in.out"
echo "  PASS: Adversarial --equiv non-canonical output & arity mismatch blocked!"

echo "=== 6. Source-to-Machine Translation Validation (--trans-val & --profile verified) ==="
cat > "$TMP/trans_ok.asm" <<'EOF'
org 0x400000
contract inc_add
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
	calls     none
	allocations none
	syscalls  none
	spills    0
	requires  abi.arg0 <u 1000 && abi.arg1 <u 1000
	ensures   abi.ret0 == old(abi.arg0) + old(abi.arg1)
end
inc_add:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		r := a
		r += b
		ret
	end
EOF
"$KY" prove --trans-val --target sysv_x64,aapcs64 "$TMP/trans_ok.asm" > "$TMP/trans_ok.out"
grep -q '\[PROVEN  \] inc_add' "$TMP/trans_ok.out"
"$KY" check --profile verified --target sysv_x64 "$TMP/trans_ok.asm" > "$TMP/verified_ok.out"
grep -q '\[PROVEN  \] inc_add' "$TMP/verified_ok.out"

# Deliberately wrong lowering (x86 emits wrong subtraction/unguarded idiv) must be caught as VIOLATED
cat > "$TMP/trans_bad_div.asm" <<'EOF'
org 0x400000
contract bad_sdiv
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, flags
	stack_max 0
	stack_net 0
	requires  abi.arg1 ~= 0
end
bad_sdiv:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		if_arch x86
			mov rax, @a
			cqo
			idiv @b
		elseif_arch aarch64
			sdiv @r, @a, @b
		end
		ret
	end
EOF
if "$KY" prove --trans-val --target sysv_x64 "$TMP/trans_bad_div.asm" > "$TMP/trans_bad_div.out" 2>&1; then
	echo "FAIL: unguarded x86 idiv (INT_MIN / -1 trap) must be caught by --trans-val"
	cat "$TMP/trans_bad_div.out"
	exit 1
fi
grep -qE '\[(VIOLATED|UNPROVEN)\] bad_sdiv' "$TMP/trans_bad_div.out"

# Unsupported instruction must fail closed as UNPROVEN under --trans-val
cat > "$TMP/trans_unsup.asm" <<'EOF'
org 0x400000
contract unsup_insn
	inputs    none
	outputs   abi.ret0
	clobbers  abi.arg2, flags
	stack_max 0
	stack_net 0
end
unsup_insn:
	rdtsc
	ret
EOF
if "$KY" prove --trans-val --target sysv_x64 "$TMP/trans_unsup.asm" > "$TMP/trans_unsup.out" 2>&1; then
	echo "FAIL: unsupported instruction must fail closed as UNPROVEN under --trans-val"
	cat "$TMP/trans_unsup.out"
	exit 1
fi
grep -q '\[UNPROVEN\] unsup_insn' "$TMP/trans_unsup.out"
echo "  PASS: Source-to-machine translation validation (--trans-val & --profile verified) verified!"

echo "=== 7. CLI vs serve --trans-val & --profile verified Parity ==="
"$KY" prove --no-cache --profile verified --target sysv_x64 --json "$TMP/trans_ok.asm" > "$TMP/cli_ver.json"
printf '%s\n%s\n%s\n' \
	"{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"check\",\"params\":{\"file\":\"$TMP/trans_ok.asm\",\"target\":\"sysv_x64\",\"profile\":\"verified\"}}" \
	"{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"check\",\"params\":{\"file\":\"$TMP/trans_ok.asm\",\"target\":\"sysv_x64\",\"trans_val\":true}}" \
	'{"jsonrpc":"2.0","id":3,"method":"shutdown","params":{}}' \
	| "$KY" serve --no-cache > "$TMP/serve_ver.jsonl"
python3 - "$TMP/cli_ver.json" "$TMP/serve_ver.jsonl" <<'PY'
import json, sys
cli_v = json.load(open(sys.argv[1]))
resps = [json.loads(line) for line in open(sys.argv[2]) if line.strip()]
by_id = {r["id"]: r["result"] for r in resps if "result" in r}
assert cli_v["ok"] is True and by_id[1]["ok"] is True, (cli_v, by_id[1])
assert by_id[2]["ok"] is True and by_id[2].get("mode") == "trans-val", by_id[2]
assert by_id[3] == {"shutdown": True}, by_id[3]
PY
echo "  PASS: serve --profile verified and --trans-val parity verified!"

echo "ALL EQUIVALENCE & TRANSLATION VALIDATION TESTS PASSED"
