#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE_BIN:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_prove_core.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Positive Proofs on BOTH sysv_x64 AND aapcs64 ==="
cat > "$TMP/pos.asm" <<'EOF'
org 0x400000

// 1. Overflow-guarded addition
contract add_safe
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
	requires  no_uadd_ovf(abi.arg0, abi.arg1)
	ensures   abi.ret0 == old(abi.arg0) + old(abi.arg1)
	ensures   abi.ret0 >=u old(abi.arg0) && abi.ret0 >=u old(abi.arg1)
end
add_safe:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		r := a
		r += b
		ret
	end

// 2. Branching clamp(x, lo, hi) with diamond CFG path-merging!
contract clamp_u64
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
	requires  abi.arg1 <=u abi.arg2
	ensures   abi.ret0 >=u old(abi.arg1) && abi.ret0 <=u old(abi.arg2)
	ensures   (old(abi.arg0) <u old(abi.arg1)) ==> (abi.ret0 == old(abi.arg1))
	ensures   (old(abi.arg0) >u old(abi.arg2)) ==> (abi.ret0 == old(abi.arg2))
	ensures   (old(abi.arg0) >=u old(abi.arg1) && old(abi.arg0) <=u old(abi.arg2)) ==> (abi.ret0 == old(abi.arg0))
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

// 3. Memory-safe bounded read/write (swap two u64 elements within declared writes slice)
contract swap_pair
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
	requires  abi.arg1 >=u 16 && no_uadd_ovf(abi.arg0, abi.arg1)
	writes    abi.arg0, abi.arg1
	ensures   mem64[old(abi.arg0)] == old(mem64[abi.arg0 + 8])
	ensures   mem64[old(abi.arg0) + 8] == old(mem64[abi.arg0])
	ensures   abi.ret0 == 1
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

// 4. Disjoint memcpy of 8 bytes proving src is untouched!
contract copy8_disjoint
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
	writes    abi.arg0, 8
	reads     abi.arg1, 8
	disjoint  abi.arg0, 8, abi.arg1, 8
	ensures   mem64[old(abi.arg0)] == old(mem64[abi.arg1])
	ensures   mem64[old(abi.arg1)] == old(mem64[abi.arg1])
	ensures   abi.ret0 == 8
end
copy8_disjoint:
	do
		let dst @ abi.arg0, src @ abi.arg1, t0 @ abi.t0, r @ abi.ret0
		t0 = mem64[src]
		mem64[dst] = t0
		r = 8
		ret
	end

// 5. Branching abs_diff_u64 (portable across sysv_x64 & aapcs64!)
contract abs_diff_u64
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == if(old(abi.arg0) >=u old(abi.arg1), old(abi.arg0) - old(abi.arg1), old(abi.arg1) - old(abi.arg0))
end
abs_diff_u64:
	do
		let a @ abi.arg0, b @ abi.arg1, t0 @ abi.t0, r @ abi.ret0
		if a >=u b then
			r := a
			r -= b
		else
			t0 = b
			t0 -= a
			r = t0
		end
		ret
	end
EOF

"$KY" prove --target sysv_x64,aapcs64 --check-mem "$TMP/pos.asm" > "$TMP/pos.out"
cat "$TMP/pos.out"
test "$(grep -c '# prove summary: 5 proven, 0 violated, 0 unproven, 0 bounded' "$TMP/pos.out")" -eq 2
echo "  PASS: 5/5 positive proofs on BOTH sysv_x64 AND aapcs64!"

echo "=== 2. Negative Proofs & Concrete Counterexamples (Overflow, OOB Write, Div-by-Zero) ==="
cat > "$TMP/neg_ovf.asm" <<'EOF'
org 0x400000
contract buggy_add
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
	// Missing no_uadd_ovf precondition -> wraparound counterexample!
	ensures   abi.ret0 >=u old(abi.arg0)
end
buggy_add:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		r := a
		r += b
		ret
	end
EOF
if "$KY" prove --target sysv_x64 "$TMP/neg_ovf.asm" > "$TMP/neg_ovf.out" 2>&1; then
	echo "FAIL: buggy_add without overflow precondition should be VIOLATED"
	cat "$TMP/neg_ovf.out"
	exit 1
fi
cat "$TMP/neg_ovf.out"
grep -q '\[VIOLATED\] buggy_add' "$TMP/neg_ovf.out"
grep -q 'counterexample:' "$TMP/neg_ovf.out"
echo "  PASS: integer wraparound caught with concrete counterexample!"

cat > "$TMP/neg_oob.asm" <<'EOF'
org 0x400000
contract oob_write
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
	requires  abi.arg1 >=u 8
	writes    abi.arg0, abi.arg1
	ensures   abi.ret0 == 1
end
oob_write:
	do
		let p @ abi.arg0, t0 @ abi.t0, r @ abi.ret0
		t0 = 42
		// Writes 8 bytes at p+4 -> spans [p+4, p+12), overflows when len == 8!
		mem64[p + 4] = t0
		r = 1
		ret
	end
EOF
for tgt in sysv_x64 aapcs64; do
	if "$KY" prove --target "$tgt" --check-mem "$TMP/neg_oob.asm" > "$TMP/neg_oob.$tgt.out" 2>&1; then
		echo "FAIL: oob_write ($tgt) should be VIOLATED"
		exit 1
	fi
	cat "$TMP/neg_oob.$tgt.out"
	grep -q '\[VIOLATED\] oob_write' "$TMP/neg_oob.$tgt.out"
	grep -q 'memory write out of declared writes bounds' "$TMP/neg_oob.$tgt.out"
done
echo "  PASS: multi-byte partial OOB write caught on BOTH sysv_x64 AND aapcs64!"

cat > "$TMP/neg_div0.asm" <<'EOF'
org 0x400000
contract unsafe_div
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 <=u old(abi.arg0)
end
unsafe_div:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		if_arch x86
			mov rax, @a
			xor edx, edx
			div @b
		elseif_arch aarch64
			udiv @r, @a, @b
		end
		ret
	end
EOF
if "$KY" prove --target sysv_x64 --check-arith "$TMP/neg_div0.asm" > "$TMP/neg_div0.out" 2>&1; then
	echo "FAIL: x86 unsafe_div without b != 0 should be VIOLATED under --check-arith"
	exit 1
fi
cat "$TMP/neg_div0.out"
grep -q 'division by zero possible' "$TMP/neg_div0.out"
echo "  PASS: x86 div-by-zero caught under --check-arith!"

echo "=== 3. JSON output & --emit-smt & fail-closed unannotated loop ==="
"$KY" prove --target sysv_x64 --json "$TMP/pos.asm" > "$TMP/pos.json"
python3 - "$TMP/pos.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["target"] == "sysv_x64" and d["ok"] is True, d
assert d["summary"] == {"proven": 5, "violated": 0, "unproven": 0, "bounded": 0, "trusted": 0}, d
assert len(d["routines"]) == 5 and all(r["status"] == "proven" and r["boundary"] == "complete" for r in d["routines"]), d
PY
echo "  PASS: --json schema verified!"

"$KY" prove --target sysv_x64 --only add_safe --emit-smt - "$TMP/pos.asm" > "$TMP/add.smt2"
grep -q "(set-logic QF_ABV)" "$TMP/add.smt2"
grep -q "(check-sat)" "$TMP/add.smt2"
echo "  PASS: --emit-smt - emits valid SMT-LIB2!"

cat > "$TMP/loop_unannot.asm" <<'EOF'
org 0x400000
contract spin_n
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == 0
end
spin_n:
	do
		let n @ abi.arg0, r @ abi.ret0
		r := n
		while r ~= 0 do
			r -= 1
		end
		ret
	end
EOF
if "$KY" prove --target sysv_x64 "$TMP/loop_unannot.asm" > "$TMP/loop.out" 2>&1; then
	echo "FAIL: unannotated loop must fail closed as UNPROVEN"
	exit 1
fi
grep -q '\[UNPROVEN\] spin_n' "$TMP/loop.out"
echo "  PASS: unannotated loop fails closed as UNPROVEN!"

echo "=== 4. Bounded loops (--bmc), TRUSTED boundary, changed assumptions, cost & verified profile ==="
"$KY" prove --target sysv_x64 --bmc 4 --json "$TMP/loop_unannot.asm" > "$TMP/bmc.json"
python3 - "$TMP/bmc.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["summary"]["bounded"] == 1 and d["summary"]["proven"] == 0, d
assert d["routines"][0]["status"] == "bounded_ok" and d["routines"][0]["boundary"] == "bounded", d
PY
echo "  PASS: --bmc reports BOUNDED (never rebranded as PROVEN)!"

cat > "$TMP/trusted_and_assume.asm" <<'EOF'
org 0x400000
contract ext_trusted
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  none
	stack_max 0
	stack_net 0
	calls     none
	allocations none
	syscalls  none
	spills    0
	trusted
	ensures   abi.ret0 == old(abi.arg0)
end
ext_trusted:
	do
		let a @ abi.arg0, r @ abi.ret0
		r := a
		ret
	end

contract with_assume
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == 42
end
with_assume:
	do
		let a @ abi.arg0, r @ abi.ret0
		// prove: assume abi.arg0 == 42
		r := a
		ret
	end
EOF
"$KY" prove --target sysv_x64 --json "$TMP/trusted_and_assume.asm" > "$TMP/ta.json"
python3 - "$TMP/ta.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["summary"]["trusted"] == 1 and d["summary"]["proven"] == 1, d
by_name = {r["symbol"]: r for r in d["routines"]}
assert by_name["ext_trusted"]["status"] == "trusted" and by_name["ext_trusted"]["boundary"] == "trusted", d
assert by_name["with_assume"]["assumes"] == 1 and by_name["with_assume"]["boundary"] == "assumed", d
PY
# Changing the assumption to abi.arg0 == 41 MUST immediately fail with VIOLATED + witness
sed 's/abi.arg0 == 42/abi.arg0 == 41/' "$TMP/trusted_and_assume.asm" > "$TMP/ta_changed.asm"
if "$KY" prove --target sysv_x64 --only with_assume "$TMP/ta_changed.asm" > "$TMP/ta_changed.out" 2>&1; then
	echo "FAIL: weakened assumption must cause VIOLATED"
	cat "$TMP/ta_changed.out"
	exit 1
fi
grep -q '\[VIOLATED\] with_assume' "$TMP/ta_changed.out"
echo "  PASS: TRUSTED boundary & changed assumption verified!"

# sapphire inspect cost (human + JSON)
"$KY" inspect cost "$TMP/trusted_and_assume.asm" > "$TMP/cost.txt"
grep -q "ext_trusted" "$TMP/cost.txt"
"$KY" inspect cost --json "$TMP/trusted_and_assume.asm" > "$TMP/cost.json"
python3 - "$TMP/cost.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert len(d["routines"]) >= 2, d
r = [x for x in d["routines"] if x["symbol"] == "ext_trusted"][0]
assert r["target"] and r["calls"] == 0 and r["syscalls"] == 0 and r["allocations"] == 0 and r["spills"] == 0, r
PY
echo "  PASS: sapphire inspect cost (human + JSON) verified!"

echo "=== 5. Offline Embedded Unown, Plan Explainability, --emit-vapor & CLI vs serve Parity ==="
# 5a. Plan explainability (solver_backend + solver_id, including CLI --solver)
"$KY" inspect plan --json "$TMP/pos.asm" > "$TMP/plan.json"
python3 - "$TMP/plan.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d.get("solver_backend") in ("embedded", "external", "none"), d
assert "solver_id" in d, d
PY
SAPPHIRE_SOLVER=/usr/bin/unown "$KY" inspect plan --json "$TMP/pos.asm" > "$TMP/plan_ext.json"
python3 - "$TMP/plan_ext.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["solver_backend"] == "external" and d["solver_id"] == "/usr/bin/unown", d
PY
"$KY" inspect plan --solver /bin/false --json "$TMP/pos.asm" > "$TMP/plan_cli_solver.json"
python3 - "$TMP/plan_cli_solver.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["solver_backend"] == "external" and d["solver_id"] == "/bin/false", d
PY
echo "  PASS: inspect plan reports solver_backend & solver_id (env & --solver)!"

# 5b. True offline embedded Unown (--no-cache, empty PATH)
EMPTY_BIN="$TMP/empty_bin"
mkdir -p "$EMPTY_BIN"
env -u SAPPHIRE_SOLVER -u SAPPHIRE_CROSS_CHECK PATH="$EMPTY_BIN" \
	"$KY" prove --no-cache --target sysv_x64 --check-mem --json "$TMP/pos.asm" > "$TMP/pos_offline.json"
python3 - "$TMP/pos_offline.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["summary"]["proven"] == 5 and d["summary"]["violated"] == 0, d
assert all(r["solver"] == "unown-embedded (de40a0d3)" for r in d["routines"]), d
PY

# 5c. --emit-vapor concrete witness, provenance & replay verification on buggy_add
if env -u SAPPHIRE_SOLVER -u SAPPHIRE_CROSS_CHECK PATH="$EMPTY_BIN" \
	"$KY" prove --no-cache --target sysv_x64 --emit-vapor "$TMP/ovf.vapor" --json "$TMP/neg_ovf.asm" > "$TMP/neg_ovf.json" 2>&1; then
	echo "FAIL: neg_ovf should be VIOLATED offline"
	exit 1
fi
python3 - "$TMP/neg_ovf.json" "$TMP/ovf.vapor" <<'PY'
import json, os, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is False and d["summary"]["violated"] == 1, d
r = d["routines"][0]
assert r["status"] == "violated" and r["solver"] == "unown-embedded (de40a0d3)", r
assert r.get("witness") and r.get("inputs"), r
assert os.path.isfile(sys.argv[2]) and os.path.getsize(sys.argv[2]) > 0, "missing vapor file"
v = json.load(open(sys.argv[2]))
assert v.get("symbol") == "buggy_add", v
assert v.get("target") == "sysv_x64", v
assert v.get("solver") == "unown-embedded (de40a0d3)", v
assert isinstance(v.get("fail_offset"), int) and v["fail_offset"] >= 0, v
assert isinstance(v.get("fail_insn"), str) and len(v["fail_insn"]) > 0, v
assert isinstance(v.get("inputs"), dict) and len(v["inputs"]) > 0, v
# Replay witness on buggy_add(a=rdi/r7, b=rsi/r6): must trigger unsigned wraparound (a + b) mod 2^64 < a
a = int(v["inputs"].get("r7", "0"), 0)
b = int(v["inputs"].get("r6", "0"), 0)
res = (a + b) & ((1 << 64) - 1)
assert res < a, f"witness failed to trigger wraparound boundary violation: a={hex(a)} b={hex(b)} res={hex(res)}"
PY
echo "  PASS: offline embedded Unown & replayable --emit-vapor witness verified!"

# 5d. check --prove --trans-val on violated contract must fail (exit 1, VIOLATED)
set +e
"$KY" check --prove --trans-val --target sysv_x64 "$TMP/neg_ovf.asm" > "$TMP/chk_ptv.out" 2>&1
rc_ptv=$?
set -e
if [ "$rc_ptv" -ne 1 ]; then
	echo "FAIL: check --prove --trans-val on violated contract should exit 1 (got $rc_ptv)"
	cat "$TMP/chk_ptv.out"
	exit 1
fi
grep -q '\[VIOLATED\] buggy_add' "$TMP/chk_ptv.out"
echo "  PASS: check --prove --trans-val rejects violated contract (exit 1, VIOLATED)!"

# 5e. CLI vs serve verification parity, batch files, strict solver_budget & prove+trans_val
printf '%s\n%s\n%s\n%s\n%s\n%s\n%s\n%s\n%s\n' \
	"{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"check\",\"params\":{\"file\":\"$TMP/pos.asm\",\"target\":\"sysv_x64\",\"prove\":true,\"check_mem\":true}}" \
	"{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"prove\",\"params\":{\"file\":\"$TMP/neg_ovf.asm\",\"target\":\"sysv_x64\"}}" \
	"{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"prove\",\"params\":{\"file\":\"$TMP/pos.asm\",\"target\":\"sysv_x64\",\"check_mem\":true}}" \
	"{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"prove\",\"params\":{\"file\":\"$TMP/pos.asm\",\"target\":\"sysv_x64\",\"solver_budget\":0}}" \
	"{\"jsonrpc\":\"2.0\",\"id\":5,\"method\":\"prove\",\"params\":{\"file\":\"$TMP/pos.asm\",\"target\":\"sysv_x64\",\"solver_budget\":-1}}" \
	"{\"jsonrpc\":\"2.0\",\"id\":6,\"method\":\"prove\",\"params\":{\"file\":\"$TMP/pos.asm\",\"target\":\"sysv_x64\",\"solver_budget\":18446744073709551617}}" \
	"{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"check\",\"params\":{\"files\":[\"$TMP/pos.asm\",\"$TMP/neg_ovf.asm\"],\"target\":\"sysv_x64\",\"prove\":true,\"check_mem\":true}}" \
	"{\"jsonrpc\":\"2.0\",\"id\":8,\"method\":\"check\",\"params\":{\"file\":\"$TMP/neg_ovf.asm\",\"target\":\"sysv_x64\",\"prove\":true,\"trans_val\":true}}" \
	'{"jsonrpc":"2.0","id":9,"method":"shutdown","params":{}}' \
	| "$KY" serve --no-cache > "$TMP/serve_prove.jsonl"
python3 - "$TMP/pos_offline.json" "$TMP/neg_ovf.json" "$TMP/serve_prove.jsonl" <<'PY'
import json, sys
cli_pos = json.load(open(sys.argv[1]))
cli_neg = json.load(open(sys.argv[2]))
resps = [json.loads(line) for line in open(sys.argv[3]) if line.strip()]
by_id = {r["id"]: r for r in resps}
assert by_id[1]["result"]["ok"] == cli_pos["ok"] and by_id[1]["result"]["summary"] == cli_pos["summary"], by_id[1]
assert by_id[2]["result"]["ok"] == cli_neg["ok"] and by_id[2]["result"]["summary"] == cli_neg["summary"], by_id[2]
assert by_id[3]["result"]["ok"] == cli_pos["ok"] and by_id[3]["result"]["summary"] == cli_pos["summary"], by_id[3]
# Strict RPC solver_budget rejection (-32602)
for bad_id in (4, 5, 6):
    assert "error" in by_id[bad_id] and by_id[bad_id]["error"]["code"] == -32602, by_id[bad_id]
# Batch files with prove: true
b = by_id[7]["result"]
assert "files" in b and len(b["files"]) == 2, b
assert b["files"][0]["ok"] is True and b["files"][0]["summary"]["proven"] == 5, b["files"][0]
assert b["files"][1]["ok"] is False and b["files"][1]["summary"]["violated"] == 1, b["files"][1]
# prove: true + trans_val: true forwards both --prove and --trans-val
ptv = by_id[8]["result"]
if isinstance(ptv, list):
    assert any(x.get("ok") is False for x in ptv), ptv
else:
    assert ptv.get("ok") is False, ptv
assert by_id[9]["result"] == {"shutdown": True}, by_id[9]
PY
echo "  PASS: CLI vs serve verification parity, batch files, strict solver_budget & prove+trans_val verified!"

echo "ALL PROVE CORE TESTS PASSED"
