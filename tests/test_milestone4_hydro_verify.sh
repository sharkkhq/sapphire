#!/usr/bin/env bash
# tests/test_milestone4_hydro_verify.sh — Milestone 4 Hydro verification & contract lowering suite
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
cd "$ROOT"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_m4_hydro.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Hydro verification & machine-contract lowering (all clauses + // prove: annotations) ==="
cat > "$TMP/clauses.hydro" <<'EOF'
module_version 1, 0, 0
region text
	export function all_clauses(dst: *u8, src: *const u8, len: usize, cap: i64): i64
		stack_max 32
		spills 0
		calls none
		allocations none
		syscalls none
		requires cap >= 0
		requires no_uadd_ovf(dst, len)
		requires no_uadd_ovf(src, len)
		reads src, len
		writes dst, len
		disjoint dst, len, src, len
		ensures result == old(cap)
		local i: usize = 0
		while i < len do
			invariant i <= len and dst == old(dst)
			decreases old(len) - i
			dst[i] = src[i]
			i += 1
		end
		return cap
	end

	export function span_rw(s: []u8, src: []const u8, i: usize, j: usize)
		requires i < s.len
		requires j < src.len
		reads src
		writes s
		local v: u8 = src[j]
		s[i] = v
	end

	export function trusted_assume(x: u64): u64
		trusted
		assume x < 100 or x == 100
		return x
	end
end
EOF

"$HYDRO" compile "$TMP/clauses.hydro" -o "$TMP/clauses.asm"
grep -q 'stack_max 32' "$TMP/clauses.asm"
grep -q 'spills 0' "$TMP/clauses.asm"
grep -q 'calls none' "$TMP/clauses.asm"
grep -q 'allocations none' "$TMP/clauses.asm"
grep -q 'syscalls none' "$TMP/clauses.asm"
grep -q 'requires (abi.arg3 >=s 0)' "$TMP/clauses.asm"
grep -q 'requires no_uadd_ovf(abi.arg0, abi.arg2)' "$TMP/clauses.asm"
grep -q 'reads abi.arg1, abi.arg2' "$TMP/clauses.asm"
grep -q 'writes abi.arg0, abi.arg2' "$TMP/clauses.asm"
grep -q 'disjoint abi.arg0, abi.arg2, abi.arg1, abi.arg2' "$TMP/clauses.asm"
grep -q 'ensures (abi.ret0 == old(abi.arg3))' "$TMP/clauses.asm"
grep -q '// prove: invariant ((.* <=u abi.arg2) && (abi.arg0 == old(abi.arg0)))' "$TMP/clauses.asm"
grep -q '// prove: decreases (old(abi.arg2) - ' "$TMP/clauses.asm"
grep -q 'reads abi.arg2, abi.arg3' "$TMP/clauses.asm"
grep -q 'writes abi.arg0, abi.arg1' "$TMP/clauses.asm"
grep -q 'trusted' "$TMP/clauses.asm"
grep -q '// prove: assume ((abi.arg0 <u 100) || (abi.arg0 == 100))' "$TMP/clauses.asm"
echo "  PASS: All Hydro verification & machine-contract clauses lower cleanly to Sapphire assembly"

echo "=== 2. End-to-end sapphire prove on Hydro-compiled routines (sysv_x64 & aapcs64) ==="
cat > "$TMP/prove_ok.hydro" <<'EOF'
module_version 1, 0, 0
region text
	export function clamped_add(a: u64, b: u64, cap: u64): u64
		stack_max 0
		requires a <= cap
		requires no_uadd_ovf(a, b)
		ensures result <= cap
		local sum: u64 = a + b
		if sum > cap then
			return cap
		end
		return sum
	end

	export function zero_bytes(dst: *u8, len: usize): usize
		stack_max 0
		requires no_uadd_ovf(dst, len)
		writes dst, len
		ensures result == old(len)
		local i: usize = 0
		while i < len do
			invariant i <= len
			invariant dst == old(dst) and len == old(len)
			decreases old(len) - i
			dst[i] = 0
			i += 1
		end
		return i
	end
end
EOF

"$HYDRO" compile "$TMP/prove_ok.hydro" -o "$TMP/prove_ok.asm"
cat > "$TMP/prove_ok_drv.asm" <<EOF
org 0x400000
import "$TMP/prove_ok.asm" as mod
emit mod.text
EOF
"$SAP" prove --target sysv_x64,aapcs64 --check-mem "$TMP/prove_ok_drv.asm" > "$TMP/prove_ok.out"
cat "$TMP/prove_ok.out"
test "$(grep -c '# prove summary: 2 proven, 0 violated, 0 unproven, 0 bounded' "$TMP/prove_ok.out")" -eq 2
echo "  PASS: clamped_add & zero_bytes formally proven on both sysv_x64 and aapcs64"

echo "=== 3. std/ds/writer.hydro put_byte: < capacity PROVEN vs <= capacity VIOLATED ==="
cat > "$TMP/writer_ok.hydro" <<'EOF'
module_version 1, 0, 0
export struct Writer
	output: *u8
	capacity: usize
	length: usize
	overflow: bool
	invalid: bool
end
region text
	export function put_byte(w: *Writer, value: u8)
		stack_max 0
		requires w ~= nil
		requires no_uadd_ovf(w, 32)
		requires no_uadd_ovf(w.output, w.capacity)
		writes w, 32
		writes w.output, w.capacity
		if w == nil or w.overflow or w.invalid then return end
		if w.length == usize.max then
			w.overflow = true
			return
		end
		if w.output ~= nil and w.length < w.capacity then
			w.output[w.length] = value
		end
		w.length += 1
	end
end
EOF
sed 's/w\.length < w\.capacity/w.length <= w.capacity/' "$TMP/writer_ok.hydro" > "$TMP/writer_bug.hydro"

"$HYDRO" compile "$TMP/writer_ok.hydro" -o "$TMP/writer_ok.asm"
"$HYDRO" compile "$TMP/writer_bug.hydro" -o "$TMP/writer_bug.asm"
cat > "$TMP/writer_ok_drv.asm" <<EOF
org 0x400000
import "$TMP/writer_ok.asm" as mod
emit mod.text
EOF
cat > "$TMP/writer_bug_drv.asm" <<EOF
org 0x400000
import "$TMP/writer_bug.asm" as mod
emit mod.text
EOF

"$SAP" prove --target sysv_x64,aapcs64 --check-mem "$TMP/writer_ok_drv.asm" > "$TMP/writer_ok.out"
test "$(grep -c '# prove summary: 1 proven, 0 violated, 0 unproven, 0 bounded' "$TMP/writer_ok.out")" -eq 2
echo "  PASS: writer.put_byte (< capacity) PROVEN on sysv_x64 and aapcs64"

if "$SAP" prove --target sysv_x64 --check-mem "$TMP/writer_bug_drv.asm" > "$TMP/writer_bug.out" 2>&1; then
	echo "FAIL: mutated writer.put_byte (<= capacity) should have been rejected by sapphire prove!"
	exit 1
fi
cat "$TMP/writer_bug.out"
grep -q '\[VIOLATED\]' "$TMP/writer_bug.out"
grep -qE 'out of declared writes bounds|verification condition violated' "$TMP/writer_bug.out"
grep -q 'counterexample:' "$TMP/writer_bug.out"
echo "  PASS: mutated writer.put_byte (<= capacity) caught with counterexample"

echo "=== 4. Forced-spill rejection under spills 0 ==="
cat > "$TMP/spill_fail.hydro" <<'EOF'
module_version 1, 0, 0
region text
	export function too_many_live(a: u64, b: u64): u64
		spills 0
		local v0: u64 = a + 1
		local v1: u64 = b + 2
		local v2: u64 = v0 + v1
		local v3: u64 = v2 + a
		local v4: u64 = v3 + b
		local v5: u64 = v4 + v0
		local v6: u64 = v5 + v1
		local v7: u64 = v6 + v2
		local v8: u64 = v7 + v3
		local v9: u64 = v8 + v4
		local v10: u64 = v9 + v5
		local v11: u64 = v10 + v6
		return v0 + v1 + v2 + v3 + v4 + v5 + v6 + v7 + v8 + v9 + v10 + v11
	end
end
EOF
if "$HYDRO" compile "$TMP/spill_fail.hydro" -o "$TMP/spill_fail.asm" > "$TMP/spill_fail.out" 2>&1; then
	echo "FAIL: forced-spill function should have been rejected under spills 0!"
	exit 1
fi
grep -q 'spills violated' "$TMP/spill_fail.out"
echo "  PASS: forced spill rejected under spills 0"

echo "=== 5. syscalls none enforcement in Hydro sema ==="
cat > "$TMP/sys_asm_fail.hydro" <<'EOF'
module_version 1, 0, 0
region text
	export function bad_sys(x: u64): u64
		syscalls none
		local out: u64 = 0
		asm portable (in(a = x @ abi.arg0), out(r = out @ abi.ret0), memory(none)) [=[
			sys_trap
			r := a
		]=]
		return out
	end
end
EOF
if "$HYDRO" check "$TMP/sys_asm_fail.hydro" > "$TMP/sys_asm_fail.out" 2>&1; then
	echo "FAIL: sys_trap inside syscalls none should have been rejected!"
	exit 1
fi
grep -q 'syscalls none violated' "$TMP/sys_asm_fail.out"
echo "  PASS: syscalls none rejects asm containing sys_trap/syscall/svc"

echo "=== 6. Contract predicate type checking ==="
cat > "$TMP/bad_pred.hydro" <<'EOF'
module_version 1, 0, 0
region text
	export function bad_inv(n: u64): u64
		local i: u64 = 0
		while i < n do
			invariant i + 1
			i += 1
		end
		return i
	end
end
EOF
if "$HYDRO" check "$TMP/bad_pred.hydro" > "$TMP/bad_pred.out" 2>&1; then
	echo "FAIL: non-bool invariant should have been rejected!"
	exit 1
fi
grep -q 'invalid function contract' "$TMP/bad_pred.out"
echo "  PASS: non-bool loop invariant rejected by Hydro sema"

echo "=== 7. Offline Embedded Unown (empty PATH, --no-cache) & --emit-vapor ==="
# Create a completely empty PATH so no external unown or z3 on /usr/bin can ever leak
EMPTY_BIN="$TMP/empty_bin"
mkdir -p "$EMPTY_BIN"

# 7a. Prove nontrivial writer.put_byte (< capacity) completely offline with --no-cache
env -u SAPPHIRE_SOLVER -u SAPPHIRE_CROSS_CHECK PATH="$EMPTY_BIN" \
	"$SAP" prove --no-cache --target sysv_x64 --check-mem --json "$TMP/writer_ok_drv.asm" > "$TMP/writer_offline_ok.json"
python3 - "$TMP/writer_offline_ok.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is True and d["summary"]["proven"] == 1 and d["summary"]["violated"] == 0, d
assert d["routines"][0]["solver"] == "unown-embedded (de40a0d3)", d
PY
echo "  PASS: writer.put_byte (< capacity) PROVEN offline with --no-cache and empty PATH (unown-embedded)"

# 7b. Mutated writer.put_byte (<= capacity) produces concrete counterexample + replayable --emit-vapor JSON
if env -u SAPPHIRE_SOLVER -u SAPPHIRE_CROSS_CHECK PATH="$EMPTY_BIN" \
	"$SAP" prove --no-cache --target sysv_x64 --check-mem --emit-vapor "$TMP/writer_bug.vapor" --json \
	"$TMP/writer_bug_drv.asm" > "$TMP/writer_offline_bug.json" 2>&1; then
	echo "FAIL: mutated writer.put_byte (<= capacity) should be VIOLATED offline!"
	exit 1
fi
python3 - "$TMP/writer_offline_bug.json" "$TMP/writer_bug.vapor" <<'PY'
import json, os, sys
d = json.load(open(sys.argv[1]))
assert d["ok"] is False and d["summary"]["violated"] == 1, d
r = d["routines"][0]
assert r["status"] == "violated", r
assert r["solver"] == "unown-embedded (de40a0d3)", r
assert r.get("witness") and r.get("inputs"), f"missing concrete witness/inputs: {r}"
vapor_path = sys.argv[2]
assert os.path.isfile(vapor_path) and os.path.getsize(vapor_path) > 0, f"missing --emit-vapor output: {vapor_path}"
v = json.load(open(vapor_path))
assert "put_byte" in v.get("symbol", ""), v
assert v.get("target") == "sysv_x64", v
assert v.get("solver") == "unown-embedded (de40a0d3)", v
assert isinstance(v.get("fail_offset"), int) and v["fail_offset"] >= 0, v
assert isinstance(v.get("fail_insn"), str) and len(v["fail_insn"]) > 0, v
assert isinstance(v.get("inputs"), dict) and len(v["inputs"]) > 0, v
# Every witness register value must parse as a concrete 64-bit unsigned integer
for k, val in v["inputs"].items():
    n = int(val, 0)
    assert 0 <= n < (1 << 64), (k, val)
PY
echo "  PASS: mutated writer.put_byte (<= capacity) caught offline with concrete witness & replayable --emit-vapor JSON"

echo "=== ALL MILESTONE 4 HYDRO VERIFICATION TESTS PASSED ==="
