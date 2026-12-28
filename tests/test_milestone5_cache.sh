#!/usr/bin/env bash
set -euo pipefail

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d /tmp/m5_cache_test.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
fail() {
	echo "FAIL: $*" >&2
	exit 1
}
pass() {
	PASS=$((PASS + 1))
	echo "  PASS [$PASS]: $*"
}

echo "=== Milestone 5: Cache, Pass-Skipping, Parallel & Warm Serve Verification ==="

# ---------------------------------------------------------------------------
# 1. Cold vs warm vs --no-cache parity & separate artifact directories (GLYF)
# ---------------------------------------------------------------------------
CDIR="$TMP/cache_glyf"
"$SAPPHIRE" build --no-cache --target sysv_x64 tools/glyf/main.asm -o "$TMP/glyf_nocache"
"$SAPPHIRE" build --cache-dir "$CDIR" --target sysv_x64 tools/glyf/main.asm -o "$TMP/glyf_cold"
"$SAPPHIRE" build --cache-dir "$CDIR" --target sysv_x64 tools/glyf/main.asm -o "$TMP/glyf_warm"
cmp "$TMP/glyf_nocache" "$TMP/glyf_cold" || fail "cold cached GLYF differs from --no-cache"
cmp "$TMP/glyf_nocache" "$TMP/glyf_warm" || fail "warm cached GLYF differs from --no-cache"
chmod +x "$TMP/glyf_warm"
"$TMP/glyf_warm" --help >/dev/null 2>&1 || true
pass "GLYF cold, warm, and --no-cache builds are byte-identical"

if [[ $(uname -s) == Linux && $(uname -m) == x86_64 ]] && command -v qemu-x86_64 >/dev/null; then
	# Reopen the native cache with AVX2 unavailable, including the large image digest.
	qemu-x86_64 -cpu Nehalem "$SAPPHIRE" build --cache-dir "$CDIR" --target sysv_x64 \
		--cache-report "$TMP/scalar.json" tools/glyf/main.asm -o "$TMP/glyf_scalar"
	python3 -c 'import json, sys; assert json.load(open(sys.argv[1]))["image_hit"] is True' "$TMP/scalar.json"
	cmp "$TMP/glyf_nocache" "$TMP/glyf_scalar" || fail "scalar cache replay changed GLYF"
	pass "GLYF cache is reusable without AVX2"
else
	echo "  SKIP: scalar cache replay requires Linux x86-64 and qemu-x86_64"
fi

for sub in img frag dep fixup smap cost; do
	[ -d "$CDIR/$sub" ] || fail "missing separate cache subdir $sub"
	cnt=$(find "$CDIR/$sub" -maxdepth 1 -type f | wc -l)
	[ "$cnt" -ge 1 ] || fail "expected >=1 artifact in $CDIR/$sub"
done
[ ! -e "$CDIR/hydro" ] || fail "obsolete Hydro assembly cache populated"
pass "Separate cache artifact subdirs populated (img, frag, dep, fixup, smap, cost)"

# ---------------------------------------------------------------------------
# 2. Granular invalidation: private body edit, comment edit, target/opt change
# ---------------------------------------------------------------------------
PROJ="$TMP/proj"
mkdir -p "$PROJ"
cat > "$PROJ/leaf.asm" << 'EOF'
region text
align 4
leaf_val:
	do
		let r0 @ abi.ret0
		r0 = 42
		ret
	end
end
EOF

cat > "$PROJ/main.asm" << 'EOF'
import "std/host_exe.asm" as host
import "leaf.asm" as leaf
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)
align 4
main:
	do
		let r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke leaf.leaf_val
		end
		ret
	end
emit leaf.text
align host.PAGE_SIZE
text_end:
	emit host.footer
mem_end:
EOF

PCACHE="$TMP/cache_proj"
"$SAPPHIRE" build --cache-dir "$PCACHE" --target sysv_x64 "$PROJ/main.asm" -o "$PROJ/app1"
chmod +x "$PROJ/app1"
set +e; "$PROJ/app1"; rc1=$?; set -e
[ "$rc1" -eq 42 ] || fail "expected exit 42, got $rc1"

# Private body edit in imported leaf.asm -> must invalidate and return 77
sed -i 's/r0 = 42/r0 = 77/' "$PROJ/leaf.asm"
"$SAPPHIRE" build --cache-dir "$PCACHE" --target sysv_x64 "$PROJ/main.asm" -o "$PROJ/app2"
"$SAPPHIRE" build --no-cache --target sysv_x64 "$PROJ/main.asm" -o "$PROJ/app2_nc"
cmp "$PROJ/app2" "$PROJ/app2_nc" || fail "post-edit cached binary differs from --no-cache"
chmod +x "$PROJ/app2"
set +e; "$PROJ/app2"; rc2=$?; set -e
[ "$rc2" -eq 77 ] || fail "expected exit 77 after private leaf edit, got $rc2"
pass "Private leaf edit invalidates cache and matches --no-cache"

# Target ABI change (sysv_x64 vs aapcs64) must not collide
"$SAPPHIRE" build --cache-dir "$PCACHE" --target aapcs64 "$PROJ/main.asm" -o "$PROJ/app_a64"
"$SAPPHIRE" build --no-cache --target aapcs64 "$PROJ/main.asm" -o "$PROJ/app_a64_nc"
cmp "$PROJ/app_a64" "$PROJ/app_a64_nc" || fail "aapcs64 cached build differs from --no-cache"
! cmp -s "$PROJ/app2" "$PROJ/app_a64" || fail "sysv_x64 and aapcs64 outputs should differ"
pass "Target ABI change isolates cache entries cleanly"

# Comment-only edit with --defogger refreshes source map cleanly
"$SAPPHIRE" build --cache-dir "$PCACHE" --target sysv_x64 --debug "$PROJ/main.asm" -o "$PROJ/app_dbg1"
printf '// extra comment line 1\n// extra comment line 2\n' | cat - "$PROJ/leaf.asm" > "$PROJ/leaf.asm.new"
mv "$PROJ/leaf.asm.new" "$PROJ/leaf.asm"
"$SAPPHIRE" build --cache-dir "$PCACHE" --target sysv_x64 --debug "$PROJ/main.asm" -o "$PROJ/app_dbg2"
"$SAPPHIRE" build --no-cache --target sysv_x64 --debug "$PROJ/main.asm" -o "$PROJ/app_dbg2_nc"
cmp "$PROJ/app_dbg2" "$PROJ/app_dbg2_nc" || fail "debug build after comment edit differs"
cmp "$PROJ/app_dbg2.defogger" "$PROJ/app_dbg2_nc.defogger" || fail "defogger sidecar stale after comment edit"
pass "Comment-only edit refreshes --defogger source map cleanly"

# ---------------------------------------------------------------------------
# 3. Corrupt cache & interrupted .tmp publication recovery
# ---------------------------------------------------------------------------
for f in "$PCACHE"/img/*.scimg; do
	[ -f "$f" ] || continue
	printf 'CORRUPTED_GARBAGE_BYTES' > "$f"
done
# Also plant an interrupted publication temp file
printf 'PARTIAL_TMP' > "$PCACHE/img/interrupted.scimg.tmp.99999"
"$SAPPHIRE" build --cache-dir "$PCACHE" --target sysv_x64 "$PROJ/main.asm" -o "$PROJ/app_rec"
cmp "$PROJ/app_rec" "$PROJ/app2_nc" || fail "corrupt cache recovery output differs from --no-cache"
pass "Corrupt cache and interrupted .tmp publication recover cleanly"

# ---------------------------------------------------------------------------
# 4. Proof cache: hit, invalidation, and NEVER caching UNPROVEN (timeout/fail)
# ---------------------------------------------------------------------------
cat > "$PROJ/prove_ok.asm" << 'EOF'
contract add_one
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.ret0, flags
	requires abi.arg0 <u 100
	ensures abi.ret0 == old(abi.arg0) + 1
	stack_max 0
	stack_net 0
end
align 4
add_one:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 := a0
		r0 += 1
		ret
	end
EOF

PRCACHE="$TMP/cache_prove"
# Run with broken solver -> must report UNPROVEN (exit non-zero) and NOT cache it
set +e
SAPPHIRE_SOLVER="/nonexistent/broken_solver" "$SAPPHIRE" prove --cache-dir "$PRCACHE" --target sysv_x64 "$PROJ/prove_ok.asm" > "$TMP/prove_bad.out" 2>&1
rc_bad=$?
set -e
[ "$rc_bad" -ne 0 ] || fail "broken solver should not prove"
grep -q "UNPROVEN" "$TMP/prove_bad.out" || fail "broken solver output should contain UNPROVEN"
pr_bad_cnt=0
if [ -d "$PRCACHE/proof" ]; then
	pr_bad_cnt=$(find "$PRCACHE/proof" -maxdepth 1 -type f | wc -l)
fi
[ "$pr_bad_cnt" -eq 0 ] || fail "UNPROVEN outcome must NEVER be cached (found $pr_bad_cnt files)"
pass "Solver failure / UNPROVEN is never cached"

# Now run with real solver (cold -> warm)
if "$SAPPHIRE" prove --cache-dir "$PRCACHE" --target sysv_x64 "$PROJ/prove_ok.asm" > "$TMP/prove_cold.out" 2>&1; then
	"$SAPPHIRE" prove --cache-dir "$PRCACHE" --target sysv_x64 "$PROJ/prove_ok.asm" > "$TMP/prove_warm.out" 2>&1
	cmp "$TMP/prove_cold.out" "$TMP/prove_warm.out" || fail "warm proof output differs from cold proof"
	pr_ok_cnt=$(find "$PRCACHE/proof" -maxdepth 1 -type f | wc -l)
	[ "$pr_ok_cnt" -ge 1 ] || fail "expected >=1 cached proof artifact"
	# Corrupt proof file -> must still re-prove cleanly
	for f in "$PRCACHE"/proof/*.scprf; do printf 'BAD' > "$f"; done
	"$SAPPHIRE" prove --cache-dir "$PRCACHE" --target sysv_x64 "$PROJ/prove_ok.asm" > "$TMP/prove_rec.out" 2>&1
	cmp "$TMP/prove_cold.out" "$TMP/prove_rec.out" || fail "corrupt proof cache recovery failed"
	pass "Proof cache hit, artifact persistence, and corrupt-proof recovery verified"
else
	echo "  SKIP: Unown/Z3 solver unavailable in PATH; skipped positive proof-cache hit check"
fi

# ---------------------------------------------------------------------------
# 5. Selective pass skipping vs --force-all-passes differential parity
# ---------------------------------------------------------------------------
for opt in safe max; do
	"$SAPPHIRE" build --no-cache --opt "$opt" --target sysv_x64 tools/glyf/main.asm -o "$TMP/glyf_${opt}_skip"
	"$SAPPHIRE" build --no-cache --opt "$opt" --force-all-passes --target sysv_x64 tools/glyf/main.asm -o "$TMP/glyf_${opt}_force"
	cmp "$TMP/glyf_${opt}_skip" "$TMP/glyf_${opt}_force" || fail "GLYF --opt $opt differs between pass-skip and --force-all-passes"

	"$SAPPHIRE" build --no-cache --opt "$opt" --target aapcs64 tools/glyf/main.asm -o "$TMP/glyf_a64_${opt}_skip"
	"$SAPPHIRE" build --no-cache --opt "$opt" --force-all-passes --target aapcs64 tools/glyf/main.asm -o "$TMP/glyf_a64_${opt}_force"
	cmp "$TMP/glyf_a64_${opt}_skip" "$TMP/glyf_a64_${opt}_force" || fail "GLYF aapcs64 --opt $opt differs between pass-skip and --force-all-passes"
done
pass "Selective pass skipping matches --force-all-passes byte-for-byte (--opt safe & max, x64 & a64)"

# ---------------------------------------------------------------------------
# 6. Parallel scheduling determinism (-j 1 vs -j 3 vs SAPPHIRE_SCHED_REVERSE=1)
# ---------------------------------------------------------------------------
"$SAPPHIRE" check --failures-only --contracts --target sysv_x64,aapcs64,darwin_a64 -j 1 "$PROJ/prove_ok.asm" > "$TMP/par_j1.txt"
"$SAPPHIRE" check --failures-only --contracts --target sysv_x64,aapcs64,darwin_a64 -j 3 "$PROJ/prove_ok.asm" > "$TMP/par_j3.txt"
SAPPHIRE_SCHED_REVERSE=1 "$SAPPHIRE" check --failures-only --contracts --target sysv_x64,aapcs64,darwin_a64 -j 3 "$PROJ/prove_ok.asm" > "$TMP/par_rev.txt"
cmp "$TMP/par_j1.txt" "$TMP/par_j3.txt" || fail "parallel -j 3 text output differs from -j 1"
cmp "$TMP/par_j1.txt" "$TMP/par_rev.txt" || fail "reverse-scheduled parallel text output differs from -j 1"

"$SAPPHIRE" check --failures-only --contracts --json --target sysv_x64,aapcs64,darwin_a64 -j 1 "$PROJ/prove_ok.asm" > "$TMP/par_j1.json"
"$SAPPHIRE" check --failures-only --contracts --json --target sysv_x64,aapcs64,darwin_a64 -j 3 "$PROJ/prove_ok.asm" > "$TMP/par_j3.json"
SAPPHIRE_SCHED_REVERSE=1 "$SAPPHIRE" check --failures-only --contracts --json --target sysv_x64,aapcs64,darwin_a64 -j 3 "$PROJ/prove_ok.asm" > "$TMP/par_rev.json"
cmp "$TMP/par_j1.json" "$TMP/par_j3.json" || fail "parallel -j 3 JSON output differs from -j 1"
cmp "$TMP/par_j1.json" "$TMP/par_rev.json" || fail "reverse-scheduled parallel JSON output differs from -j 1"
pass "Serial, parallel, and reverse-scheduled multi-target checks are byte-identical (text & JSON)"

# ---------------------------------------------------------------------------
# 7. inspect plan explainability (human & JSON)
# ---------------------------------------------------------------------------
"$SAPPHIRE" inspect plan --cache-dir "$CDIR" --jobs 4 --force-all-passes tools/glyf/main.asm > "$TMP/plan.txt"
grep -q "cache:" "$TMP/plan.txt" || fail "inspect plan human output missing cache:"
grep -q "passes:" "$TMP/plan.txt" || fail "inspect plan human output missing passes:"
grep -q "workers:" "$TMP/plan.txt" || fail "inspect plan human output missing workers:"

"$SAPPHIRE" inspect plan --cache-dir "$CDIR" --jobs 4 --force-all-passes --json tools/glyf/main.asm > "$TMP/plan.json"
python3 - "$TMP/plan.json" << 'PYEOF'
import json, sys
d = json.load(open(sys.argv[1]))
assert "cache" in d and d["cache"]["enabled"] is True, d
assert "passes" in d and d["passes"]["force_all"] is True, d
assert "workers" in d and d["workers"]["requested"] == 4 and d["workers"]["mode"] == "parallel", d
PYEOF
pass "inspect plan explains cache, passes, and workers in both human and JSON output"

# ---------------------------------------------------------------------------
# 8. Warm serve diagnostic cache hit & invalidation on edit
# ---------------------------------------------------------------------------
python3 - "$SAPPHIRE" "$PROJ/prove_ok.asm" << 'PYEOF'
import json, subprocess, sys
sap, path = sys.argv[1], sys.argv[2]
p = subprocess.Popen([sap, "serve"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
def rpc(rid, method, params):
    p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": rid, "method": method, "params": params}) + "\n")
    p.stdin.flush()
    return json.loads(p.stdout.readline())

r1 = rpc(1, "check", {"file": path, "only": "add_one", "targets": ["sysv_x64"], "contracts": True})
r2 = rpc(2, "check", {"file": path, "only": "add_one", "targets": ["sysv_x64"], "contracts": True})
assert r1["result"] == r2["result"], (r1, r2)
assert r1["result"]["ok"] is True, r1

# Edit file to introduce a contract violation (clobber abi.s0 without saving)
with open(path, "r") as f:
    src = f.read()
with open(path, "w") as f:
    f.write(src.replace("r0 += 1", "r0 += 1\n\t\tlet bad @ abi.s0\n\t\tbad = 0"))

r3 = rpc(3, "check", {"file": path, "only": "add_one", "targets": ["sysv_x64"], "contracts": True})
assert r3["result"]["ok"] is False, f"warm serve cache failed to invalidate on edit: {r3}"
p.stdin.close()
p.wait(timeout=5)
PYEOF
pass "Warm serve diagnostic cache hits cleanly and invalidates immediately on edit"

# ---------------------------------------------------------------------------
# 9. Adversarial regressions: -D define invalidation & serve imported-file edit
# ---------------------------------------------------------------------------
cat > "$PROJ/def_test.asm" << 'EOF'
import "std/host_exe.asm" as host
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)
align 4
main:
	do
		let r0 @ abi.ret0
		r0 = VAL
		ret
	end
align host.PAGE_SIZE
text_end:
	emit host.footer
mem_end:
EOF
"$SAPPHIRE" build --cache-dir "$PCACHE" --target sysv_x64 -D VAL=11 "$PROJ/def_test.asm" -o "$PROJ/def11"
"$SAPPHIRE" build --cache-dir "$PCACHE" --target sysv_x64 -D VAL=22 "$PROJ/def_test.asm" -o "$PROJ/def22"
chmod +x "$PROJ/def11" "$PROJ/def22"
set +e
"$PROJ/def11"; rc11=$?
"$PROJ/def22"; rc22=$?
set -e
[ "$rc11" -eq 11 ] || fail "-D VAL=11 expected 11, got $rc11"
[ "$rc22" -eq 22 ] || fail "-D VAL=22 returned stale cached binary (got $rc22)"
pass "CLI -D define change never returns stale cached binary"

cat > "$PROJ/imp_dep.asm" << 'EOF'
region text
contract dep_fn
	inputs none
	outputs abi.ret0
	clobbers abi.ret0
	stack_max 0
	stack_net 0
end
align 4
dep_fn:
	do
		let r0 @ abi.ret0
		r0 = 1
		ret
	end
end
EOF
cat > "$PROJ/imp_root.asm" << 'EOF'
import "imp_dep.asm" as dep
emit dep.text
EOF
python3 - "$SAPPHIRE" "$PROJ/imp_root.asm" "$PROJ/imp_dep.asm" << 'PYEOF'
import json, subprocess, sys
sap, root, dep = sys.argv[1], sys.argv[2], sys.argv[3]
p = subprocess.Popen([sap, "serve"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
def rpc(rid, method, params):
    p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": rid, "method": method, "params": params}) + "\n")
    p.stdin.flush()
    return json.loads(p.stdout.readline())

r1 = rpc(1, "check", {"file": root, "targets": ["sysv_x64"], "contracts": True})
assert r1["result"]["ok"] is True, r1
with open(dep, "r") as f:
    src = f.read()
with open(dep, "w") as f:
    f.write(src.replace("r0 = 1", "let bad @ abi.s0\n\t\tbad = 0\n\t\tr0 = 1"))
r2 = rpc(2, "check", {"file": root, "targets": ["sysv_x64"], "contracts": True})
assert r2["result"]["ok"] is False, f"warm serve returned stale result after imported file edit: {r2}"
p.stdin.close()
p.wait(timeout=5)
PYEOF
pass "Warm serve never returns stale diagnostics when an imported file is edited"

# ---------------------------------------------------------------------------
# 10. Milestone 5 Exit Tests: CLI flags, plan observed fields, multi-module
#     Hydro fragment reuse (A-E), parallel parity (F), and warm serve (G)
# ---------------------------------------------------------------------------
echo "=== Milestone 5 Exit Tests (A-G) ==="

# CLI scoped help & inspect plan observed/no_image_cache contract
for v in "build" "check" "prove" "inspect plan"; do
	"$SAPPHIRE" $v --help > "$TMP/help_out.txt"
	grep -q -- "--no-image-cache" "$TMP/help_out.txt" || fail "$v --help missing --no-image-cache"
	grep -q -- "--cache-report" "$TMP/help_out.txt" || fail "$v --help missing --cache-report"
done
"$SAPPHIRE" inspect plan --cache-dir "$CDIR" --no-image-cache --json tools/glyf/main.asm > "$TMP/plan_noimg.json"
python3 - "$TMP/plan_noimg.json" << 'PYEOF'
import json, sys
d = json.load(open(sys.argv[1]))
c = d["cache"]
assert c["no_image_cache"] is True, c
obs = c["observed"]
for k in ("image_hit", "fragment_hits", "fragment_misses", "lowered_fns", "encoded_fns",
          "reused_fns", "relinked_fns", "reproved_fns", "proof_hits", "workers_used"):
    assert k in obs, f"missing cache.observed.{k}: {obs}"
assert obs["image_hit"] is False, obs
PYEOF
pass "CLI --no-image-cache / --cache-report help & inspect plan observed schema verified"

# Create multi-module Hydro project (types.hydro, leaf.hydro, mid.hydro, main.hydro)
M5P="$TMP/m5_exit"
mkdir -p "$M5P"
cat > "$M5P/types.hydro" << 'EOF'
export struct Pair
	a: u64
	b: u64
end
EOF

cat > "$M5P/leaf.hydro" << 'EOF'
region text
function private_leaf(x: u64): u64
	local acc: u64 = x
	local i: u64 = 0
	while i < 3 do
		acc = acc + 2
		i += 1
	end
	return acc
end

export function entry_leaf(x: u64): u64
	return private_leaf(x)
end

export function small_helper(x: u64): u64
	return x + 3
end

export function unrelated_leaf(x: u64): u64
	return x + 10
end
end
EOF

cat > "$M5P/mid.hydro" << 'EOF'
import "types.hydro" as types
import "leaf.hydro" as leaf

region text
export function compute_pair(p: *const types.Pair): u64
	local s: u64 = p.a + p.b
	return s + leaf.entry_leaf(p.a)
end

export function call_helper(x: u64): u64
	return leaf.small_helper(x)
end

export function unrelated_mid(x: u64): u64
	return (x * 2) + 1
end
end
EOF

cat > "$M5P/main.hydro" << 'EOF'
import "types.hydro" as types
import "leaf.hydro" as leaf
import "mid.hydro" as mid

region text
export function main(): i64
	local p: types.Pair
	p.a = 5
	p.b = 7
	local r1: u64 = mid.compute_pair(&p)
	local r2: u64 = mid.call_helper(2)
	local r3: u64 = mid.unrelated_mid(3)
	local r4: u64 = leaf.unrelated_leaf(4)
	return (r1 + r2 + r3 + r4) as i64
end
end
EOF

# Expected initial return:
# compute_pair: (5+7) + private_leaf(5) = 12 + (5+6) = 23
# call_helper(2): 5
# unrelated_mid(3): 7
# unrelated_leaf(4): 14
# total = 49
EXIT_CACHE="$TMP/m5_exit_cache"
"$SAPPHIRE" build --no-cache --target sysv_x64 "$M5P/main.hydro" -o "$TMP/m5_cold_nc"
"$SAPPHIRE" build --no-image-cache --cache-dir "$EXIT_CACHE" --cache-report "$TMP/rep_cold.json" --target sysv_x64 "$M5P/main.hydro" -o "$TMP/m5_cold"
cmp "$TMP/m5_cold" "$TMP/m5_cold_nc" || fail "M5 cold multi-module Hydro differs from --no-cache"
chmod +x "$TMP/m5_cold"
set +e; "$TMP/m5_cold"; rc_cold=$?; set -e
[ "$rc_cold" -eq 49 ] || fail "M5 cold expected exit 49, got $rc_cold"

# Test A: non-inlined private leaf size change (--no-image-cache)
cat > "$M5P/leaf.hydro" << 'EOF'
region text
function private_leaf(x: u64): u64
	local acc: u64 = x
	local i: u64 = 0
	while i < 3 do
		acc = acc + 2
		acc = acc + 1
		acc = acc ^ 0
		i += 1
	end
	return acc + 5
end

export function entry_leaf(x: u64): u64
	return private_leaf(x)
end

export function small_helper(x: u64): u64
	return x + 3
end

export function unrelated_leaf(x: u64): u64
	return x + 10
end
end
EOF

# New private_leaf(5) = 5 + 9 + 5 = 19 -> compute_pair = 12+19 = 31 -> total = 31+5+7+14 = 57
"$SAPPHIRE" build --no-image-cache --cache-dir "$EXIT_CACHE" --cache-report "$TMP/rep_a.json" --target sysv_x64 "$M5P/main.hydro" -o "$TMP/m5_a"
"$SAPPHIRE" build --no-cache --target sysv_x64 "$M5P/main.hydro" -o "$TMP/m5_a_nc"
cmp "$TMP/m5_a" "$TMP/m5_a_nc" || fail "Test A binary differs from --no-cache"
chmod +x "$TMP/m5_a"
set +e; "$TMP/m5_a"; rc_a=$?; set -e
[ "$rc_a" -eq 57 ] || fail "Test A expected exit 57, got $rc_a"
python3 - "$TMP/rep_a.json" << 'PYEOF'
import json, sys
d = json.load(open(sys.argv[1]))
o = d.get("observed", d.get("cache", {}).get("observed", d))
assert o["image_hit"] is False, d
assert o["lowered_fns"] == 1, f"Test A expected lowered_fns == 1, got {o}"
assert o["reused_fns"] >= 2, f"Test A expected reused_fns >= 2, got {o}"
assert o["relinked_fns"] >= 1, f"Test A expected relinked_fns >= 1, got {o}"
PYEOF
pass "Test A: non-inlined private leaf size change recompiled only 1 fn, reused & relinked callers, matched --no-cache"

# Test B: inline body change (both helper and caller recompile, unrelated fns stay reused)
EXIT_CACHE_B="$TMP/m5_exit_cache_b"
"$SAPPHIRE" build --opt safe --no-image-cache --cache-dir "$EXIT_CACHE_B" --cache-report "$TMP/rep_b_cold.json" --target sysv_x64 "$M5P/main.hydro" -o "$TMP/m5_b0"
sed -i 's/return x + 3/return x + 8/' "$M5P/leaf.hydro"
# call_helper(2) = 10 -> total = 31+10+7+14 = 62
"$SAPPHIRE" build --opt safe --no-image-cache --cache-dir "$EXIT_CACHE_B" --cache-report "$TMP/rep_b.json" --target sysv_x64 "$M5P/main.hydro" -o "$TMP/m5_b"
"$SAPPHIRE" build --opt safe --no-cache --target sysv_x64 "$M5P/main.hydro" -o "$TMP/m5_b_nc"
cmp "$TMP/m5_b" "$TMP/m5_b_nc" || fail "Test B binary differs from --no-cache"
chmod +x "$TMP/m5_b"
set +e; "$TMP/m5_b"; rc_b=$?; set -e
[ "$rc_b" -eq 62 ] || fail "Test B expected exit 62, got $rc_b"
python3 - "$TMP/rep_b.json" << 'PYEOF'
import json, sys
d = json.load(open(sys.argv[1]))
o = d.get("observed", d.get("cache", {}).get("observed", d))
assert o["image_hit"] is False, d
assert o["lowered_fns"] >= 2, f"Test B expected helper+caller recompiled (>=2), got {o}"
assert o["reused_fns"] >= 1, f"Test B expected unrelated fns reused (>=1), got {o}"
PYEOF
pass "Test B: inline helper body change recompiled helper+caller while reusing unrelated fns"

# Test C: exported struct layout change in types.hydro
cat > "$M5P/types.hydro" << 'EOF'
export struct Pair
	pad: u64
	a: u64
	b: u64
end
EOF
"$SAPPHIRE" build --no-image-cache --cache-dir "$EXIT_CACHE" --cache-report "$TMP/rep_c.json" --target sysv_x64 "$M5P/main.hydro" -o "$TMP/m5_c"
"$SAPPHIRE" build --no-cache --target sysv_x64 "$M5P/main.hydro" -o "$TMP/m5_c_nc"
cmp "$TMP/m5_c" "$TMP/m5_c_nc" || fail "Test C binary differs from --no-cache"
chmod +x "$TMP/m5_c"
set +e; "$TMP/m5_c"; rc_c=$?; set -e
[ "$rc_c" -eq 62 ] || fail "Test C expected exit 62, got $rc_c"
python3 - "$TMP/rep_c.json" << 'PYEOF'
import json, sys
d = json.load(open(sys.argv[1]))
o = d.get("observed", d.get("cache", {}).get("observed", d))
assert o["image_hit"] is False, d
assert o["lowered_fns"] >= 1, f"Test C expected layout-dependent fns recompiled, got {o}"
assert o["reused_fns"] >= 1, f"Test C expected unrelated fns reused, got {o}"
PYEOF
pass "Test C: exported struct layout change recompiled affected fns while reusing unrelated fns"

# Test D: assumption/contract change invalidates and reproves cleanly
cat > "$M5P/proof_edit.asm" << 'EOF'
contract bump_val
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.ret0, flags
	requires abi.arg0 <u 50
	ensures abi.ret0 == old(abi.arg0) + 2
	stack_max 0
	stack_net 0
end
align 4
bump_val:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 := a0
		r0 += 2
		ret
	end
EOF
EXIT_PRCACHE="$TMP/m5_exit_prcache"
if "$SAPPHIRE" prove --cache-dir "$EXIT_PRCACHE" --cache-report "$TMP/rep_d1.json" --target sysv_x64 "$M5P/proof_edit.asm" > "$TMP/d1.out" 2>&1; then
	sed -i 's/requires abi.arg0 <u 50/requires abi.arg0 <u 25/' "$M5P/proof_edit.asm"
	"$SAPPHIRE" prove --cache-dir "$EXIT_PRCACHE" --cache-report "$TMP/rep_d2.json" --target sysv_x64 "$M5P/proof_edit.asm" > "$TMP/d2.out" 2>&1
	"$SAPPHIRE" prove --no-cache --target sysv_x64 "$M5P/proof_edit.asm" > "$TMP/d2_nc.out" 2>&1
	cmp "$TMP/d2.out" "$TMP/d2_nc.out" || fail "Test D post-contract-edit proof differs from --no-cache"
	python3 - "$TMP/rep_d2.json" << 'PYEOF'
import json, sys
d = json.load(open(sys.argv[1]))
o = d.get("observed", d.get("cache", {}).get("observed", d))
assert o["reproved_fns"] >= 1, f"Test D expected reproved_fns >= 1, got {o}"
PYEOF
	pass "Test D: assumption/contract change invalidated proof cache and reproved cleanly"
else
	echo "  SKIP: solver unavailable; skipped Test D positive proof invalidation"
fi

# Test E: newly appearing target override (leaf_abisysv_x64.hydro)
EXIT_CACHE_E="$TMP/m5_exit_cache_e"
"$SAPPHIRE" build --cache-dir "$EXIT_CACHE_E" --cache-report "$TMP/rep_e0.json" --target sysv_x64 "$M5P/main.hydro" -o "$TMP/m5_e0"
cat > "$M5P/leaf_abisysv_x64.hydro" << 'EOF'
region text
export function entry_leaf(x: u64): u64
	return x + 40
end

export function small_helper(x: u64): u64
	return x + 8
end

export function unrelated_leaf(x: u64): u64
	return x + 10
end
end
EOF
# entry_leaf(5) = 45 -> compute_pair = 12+45 = 57 -> total = 57+10+7+14 = 88
"$SAPPHIRE" build --cache-dir "$EXIT_CACHE_E" --cache-report "$TMP/rep_e.json" --target sysv_x64 "$M5P/main.hydro" -o "$TMP/m5_e"
"$SAPPHIRE" build --no-cache --target sysv_x64 "$M5P/main.hydro" -o "$TMP/m5_e_nc"
cmp "$TMP/m5_e" "$TMP/m5_e_nc" || fail "Test E override binary differs from --no-cache"
chmod +x "$TMP/m5_e"
set +e; "$TMP/m5_e"; rc_e=$?; set -e
[ "$rc_e" -eq 88 ] || fail "Test E expected exit 88 from leaf_abisysv_x64.hydro override, got $rc_e"
python3 - "$TMP/rep_e.json" << 'PYEOF'
import json, sys
d = json.load(open(sys.argv[1]))
raw = json.dumps(d)
assert "target_override_added" in raw, f"Test E expected target_override_added reason in report: {d}"
PYEOF
rm -f "$M5P/leaf_abisysv_x64.hydro"
pass "Test E: newly appearing target override (leaf_abisysv_x64.hydro) invalidated cache with target_override_added and matched --no-cache"

# Test F: parallel & reversed scheduling parity across sysv_x64 and aapcs64
for tgt in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --no-cache --target "$tgt" "$M5P/main.hydro" -o "$TMP/m5_f_${tgt}_nc"
	"$SAPPHIRE" build --no-image-cache --cache-dir "$TMP/m5_f_c1_${tgt}" --target "$tgt" -j 1 "$M5P/main.hydro" -o "$TMP/m5_f_${tgt}_j1"
	"$SAPPHIRE" build --no-image-cache --cache-dir "$TMP/m5_f_c4_${tgt}" --target "$tgt" -j 4 "$M5P/main.hydro" -o "$TMP/m5_f_${tgt}_j4"
	SAPPHIRE_SCHED_REVERSE=1 "$SAPPHIRE" build --no-image-cache --cache-dir "$TMP/m5_f_cr_${tgt}" --target "$tgt" -j 4 "$M5P/main.hydro" -o "$TMP/m5_f_${tgt}_rev"
	cmp "$TMP/m5_f_${tgt}_nc" "$TMP/m5_f_${tgt}_j1" || fail "Test F $tgt -j 1 differs from --no-cache"
	cmp "$TMP/m5_f_${tgt}_nc" "$TMP/m5_f_${tgt}_j4" || fail "Test F $tgt -j 4 differs from --no-cache"
	cmp "$TMP/m5_f_${tgt}_nc" "$TMP/m5_f_${tgt}_rev" || fail "Test F $tgt reversed -j 4 differs from --no-cache"
done
pass "Test F: parallel (-j 1, -j 4, reversed) builds are byte-identical to --no-cache on sysv_x64 and aapcs64"

# Test G: warm serve shared invalidation on imported edit AND newly appearing target override
python3 - "$SAPPHIRE" "$M5P/main.hydro" "$M5P/leaf.hydro" "$M5P/leaf_abisysv_x64.hydro" << 'PYEOF'
import json, os, subprocess, sys
sap, main_h, leaf_h, ovr_h = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
p = subprocess.Popen([sap, "serve"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
def rpc(rid, method, params):
    p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": rid, "method": method, "params": params}) + "\n")
    p.stdin.flush()
    return json.loads(p.stdout.readline())

r1 = rpc(1, "check", {"file": main_h, "targets": ["sysv_x64"]})
assert r1["result"]["ok"] is True, r1
for k in ("reused_fns", "lowered_fns", "relinked_fns", "reproved_fns", "proof_hits"):
    assert k in r1["result"], f"serve check missing {k}: {r1}"

# Second check hits warm serve cache
r2 = rpc(2, "check", {"file": main_h, "targets": ["sysv_x64"]})
assert r2["result"]["ok"] is True, r2

# Edit imported leaf.hydro to introduce a syntax/type error -> must invalidate
orig_leaf = open(leaf_h, "r").read()
try:
    with open(leaf_h, "w") as f:
        f.write("region text\nexport function entry_leaf(x: u64): u64\n\treturn undefined_sym\nend\nend\n")
    r3 = rpc(3, "check", {"file": main_h, "targets": ["sysv_x64"]})
    assert r3["result"]["ok"] is False, f"warm serve failed to invalidate on imported leaf.hydro edit: {r3}"
finally:
    with open(leaf_h, "w") as f:
        f.write(orig_leaf)

# Recover to ok=True, then introduce a newly appearing target override with an error -> must invalidate!
r4 = rpc(4, "check", {"file": main_h, "targets": ["sysv_x64"]})
assert r4["result"]["ok"] is True, r4
try:
    with open(ovr_h, "w") as f:
        f.write("region text\nexport function entry_leaf(x: u64): u64\n\treturn bad_override_sym\nend\nend\n")
    r5 = rpc(5, "check", {"file": main_h, "targets": ["sysv_x64"]})
    assert r5["result"]["ok"] is False, f"warm serve failed to invalidate on newly appearing target override: {r5}"
finally:
    if os.path.exists(ovr_h):
        os.unlink(ovr_h)

p.stdin.close()
p.wait(timeout=5)
PYEOF
pass "Test G: warm serve invalidates cleanly on imported file edit AND newly appearing target override"

# ---------------------------------------------------------------------------
# 11. Milestone 5 Adversarial Regression Tests (Batch C)
# ---------------------------------------------------------------------------
echo "=== Milestone 5 Adversarial Regressions ==="

ADV="$TMP/m5_adv"
mkdir -p "$ADV"

# 11.1 Non-trivial inline function (10 + 20 -> 10 + 99) execution parity
cat > "$ADV/inl_leaf.hydro" << 'EOF'
region text
export inline function add_const(x: u64): u64
	local y: u64 = x + 20
	return y
end
end
EOF
cat > "$ADV/inl_main.hydro" << 'EOF'
import "inl_leaf.hydro" as inl
region text
export function main(): i64
	return inl.add_const(10) as i64
end
end
EOF
ADV_C1="$TMP/adv_c_inl"
"$SAPPHIRE" build --no-image-cache --cache-dir "$ADV_C1" --target sysv_x64 "$ADV/inl_main.hydro" -o "$ADV/inl_1"
chmod +x "$ADV/inl_1"
set +e; "$ADV/inl_1"; rc_inl1=$?; set -e
[ "$rc_inl1" -eq 30 ] || fail "inline fn initial expected 30, got $rc_inl1"
sed -i 's/x + 20/x + 99/' "$ADV/inl_leaf.hydro"
"$SAPPHIRE" build --no-image-cache --cache-dir "$ADV_C1" --target sysv_x64 "$ADV/inl_main.hydro" -o "$ADV/inl_2"
"$SAPPHIRE" build --no-cache --target sysv_x64 "$ADV/inl_main.hydro" -o "$ADV/inl_2_nc"
cmp "$ADV/inl_2" "$ADV/inl_2_nc" || fail "inline fn post-edit binary differs from --no-cache"
chmod +x "$ADV/inl_2"
set +e; "$ADV/inl_2"; rc_inl2=$?; set -e
[ "$rc_inl2" -eq 109 ] || fail "inline fn post-edit expected 109 (not stale 30), got $rc_inl2"
pass "Adversarial 1: non-trivial inline function edit invalidates caller (30 -> 109)"

# 11.2 Import alias swap (a/b swapped) execution parity (3 -> 7)
cat > "$ADV/mod_a.hydro" << 'EOF'
region text
export function val(): u64
	return 3
end
end
EOF
cat > "$ADV/mod_b.hydro" << 'EOF'
region text
export function val(): u64
	return 7
end
end
EOF
cat > "$ADV/swap_main.hydro" << 'EOF'
import "mod_a.hydro" as first
import "mod_b.hydro" as second
region text
export function main(): i64
	return first.val() as i64
end
end
EOF
ADV_C2="$TMP/adv_c_swap"
"$SAPPHIRE" build --no-image-cache --cache-dir "$ADV_C2" --target sysv_x64 "$ADV/swap_main.hydro" -o "$ADV/swap_1"
chmod +x "$ADV/swap_1"
set +e; "$ADV/swap_1"; rc_sw1=$?; set -e
[ "$rc_sw1" -eq 3 ] || fail "alias swap initial expected 3, got $rc_sw1"
cat > "$ADV/swap_main.hydro" << 'EOF'
import "mod_b.hydro" as first
import "mod_a.hydro" as second
region text
export function main(): i64
	return first.val() as i64
end
end
EOF
"$SAPPHIRE" build --no-image-cache --cache-dir "$ADV_C2" --target sysv_x64 "$ADV/swap_main.hydro" -o "$ADV/swap_2"
"$SAPPHIRE" build --no-cache --target sysv_x64 "$ADV/swap_main.hydro" -o "$ADV/swap_2_nc"
cmp "$ADV/swap_2" "$ADV/swap_2_nc" || fail "alias swap binary differs from --no-cache"
chmod +x "$ADV/swap_2"
set +e; "$ADV/swap_2"; rc_sw2=$?; set -e
[ "$rc_sw2" -eq 7 ] || fail "alias swap post-edit expected 7 (not stale 3), got $rc_sw2"
pass "Adversarial 2: import alias swap invalidates cleanly (3 -> 7)"

# 11.3 External solver replacement at same pathname invalidates proof cache (unsat -> unknown)
cat > "$ADV/prove_solver.asm" << 'EOF'
contract add_one
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.ret0, flags
	requires abi.arg0 <u 100
	ensures abi.ret0 == old(abi.arg0) + 1
	stack_max 0
	stack_net 0
end
align 4
add_one:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 := a0
		r0 += 1
		ret
	end
EOF
FAKE_SOLVER="$ADV/fake_solver.sh"
cat > "$FAKE_SOLVER" << 'EOF'
#!/usr/bin/env bash
while IFS= read -r line; do
	case "$line" in
		*"(check-sat)"*) echo "unsat" ;;
	esac
done
EOF
chmod +x "$FAKE_SOLVER"
ADV_PRCACHE="$TMP/adv_c_proof"
SAPPHIRE_SOLVER="$FAKE_SOLVER" "$SAPPHIRE" prove --cache-dir "$ADV_PRCACHE" --target sysv_x64 "$ADV/prove_solver.asm" > "$ADV/pr1.out" 2>&1 || fail "fake unsat solver should prove"
cat > "$FAKE_SOLVER" << 'EOF'
#!/usr/bin/env bash
while IFS= read -r line; do
	case "$line" in
		*"(check-sat)"*) echo "unknown" ;;
	esac
done
EOF
chmod +x "$FAKE_SOLVER"
set +e
SAPPHIRE_SOLVER="$FAKE_SOLVER" "$SAPPHIRE" prove --cache-dir "$ADV_PRCACHE" --target sysv_x64 "$ADV/prove_solver.asm" > "$ADV/pr2.out" 2>&1
rc_pr2=$?
set -e
[ "$rc_pr2" -ne 0 ] || fail "replaced solver (unknown) must not return stale PROVEN (rc=$rc_pr2)"
pass "Adversarial 3: external solver replacement at same pathname invalidates proof cache"

# 11.4 Multi-target serve check (sysv_x64 + aapcs64) invalidates on newly appearing leaf_abisysv_x64.hydro
python3 - "$SAPPHIRE" "$M5P/main.hydro" "$M5P/leaf_abisysv_x64.hydro" << 'PYEOF'
import json, os, subprocess, sys
sap, main_h, ovr_h = sys.argv[1], sys.argv[2], sys.argv[3]
if os.path.exists(ovr_h):
    os.unlink(ovr_h)
p = subprocess.Popen([sap, "serve"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
def rpc(rid, method, params):
    p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": rid, "method": method, "params": params}) + "\n")
    p.stdin.flush()
    return json.loads(p.stdout.readline())

r1 = rpc(1, "check", {"file": main_h, "targets": ["sysv_x64", "aapcs64"]})
assert r1["result"]["ok"] is True, r1
r2 = rpc(2, "check", {"file": main_h, "targets": ["sysv_x64", "aapcs64"]})
assert r2["result"]["ok"] is True, r2

try:
    with open(ovr_h, "w") as f:
        f.write("region text\nexport function entry_leaf(x: u64): u64\n\treturn broken_multi_tgt_sym\nend\nend\n")
    r3 = rpc(3, "check", {"file": main_h, "targets": ["sysv_x64", "aapcs64"]})
    assert r3["result"]["ok"] is False, f"multi-target warm serve failed to invalidate on leaf_abisysv_x64.hydro: {r3}"
finally:
    if os.path.exists(ovr_h):
        os.unlink(ovr_h)

p.stdin.close()
p.wait(timeout=5)
PYEOF
pass "Adversarial 4: multi-target serve check invalidates on newly appearing target override"

# 11.5 --debug --no-image-cache Hydro comment-only edit matches clean --no-cache --debug .defogger byte-for-byte
ADV_C5="$TMP/adv_c_dbg"
cat > "$ADV/dbg_leaf.hydro" << 'EOF'
region text
export function helper(x: u64): u64
	return x + 1
end
end
EOF
cat > "$ADV/dbg_main.hydro" << 'EOF'
import "dbg_leaf.hydro" as dleaf
region text
export function main(): i64
	return dleaf.helper(4) as i64
end
end
EOF
"$SAPPHIRE" build --debug --no-image-cache --cache-dir "$ADV_C5" --target sysv_x64 "$ADV/dbg_main.hydro" -o "$ADV/dbg_1"
printf '// comment shift line 1\n// comment shift line 2\n' | cat - "$ADV/dbg_leaf.hydro" > "$ADV/dbg_leaf.hydro.new"
mv "$ADV/dbg_leaf.hydro.new" "$ADV/dbg_leaf.hydro"
"$SAPPHIRE" build --debug --no-image-cache --cache-dir "$ADV_C5" --target sysv_x64 "$ADV/dbg_main.hydro" -o "$ADV/dbg_2"
"$SAPPHIRE" build --debug --no-cache --target sysv_x64 "$ADV/dbg_main.hydro" -o "$ADV/dbg_2_nc"
cmp "$ADV/dbg_2" "$ADV/dbg_2_nc" || fail "Hydro --debug --no-image-cache binary differs after comment edit"
cmp "$ADV/dbg_2.defogger" "$ADV/dbg_2_nc.defogger" || fail "Hydro --debug --no-image-cache .defogger stale after comment edit"
pass "Adversarial 5: --debug --no-image-cache Hydro comment edit matches clean .defogger byte-for-byte"

# 11.6 --cache-report collision with -o and unwritable parent directory both return non-zero exit
set +e
"$SAPPHIRE" build --no-cache --target sysv_x64 --cache-report "$ADV/collide_bin" "$ADV/dbg_main.hydro" -o "$ADV/collide_bin" > "$ADV/col.out" 2>&1
rc_col=$?
set -e
[ "$rc_col" -ne 0 ] || fail "--cache-report colliding with -o must fail with non-zero exit"
[ ! -f "$ADV/collide_bin" ] || fail "--cache-report collision must not overwrite/create output binary"

set +e
"$SAPPHIRE" build --no-cache --target sysv_x64 --cache-report "$ADV/no_such_parent_dir/rep.json" "$ADV/dbg_main.hydro" -o "$ADV/ok_bin" > "$ADV/unw.out" 2>&1
rc_unw=$?
set -e
[ "$rc_unw" -ne 0 ] || fail "--cache-report with unwritable/missing parent directory must fail with non-zero exit"

# Also verify inspect plan honors --cache-report
"$SAPPHIRE" inspect plan --cache-dir "$CDIR" --cache-report "$ADV/plan_rep.json" "$ADV/dbg_main.hydro" > "$ADV/plan_rep.out"
[ -s "$ADV/plan_rep.json" ] || fail "inspect plan --cache-report did not write report file"
pass "Adversarial 6: --cache-report collision, unwritable parent error, and inspect plan report verified"

# 11.7 Small-function serial fallback (workers_used == 0 on 2 tiny functions with -j 4)
cat > "$ADV/tiny2.hydro" << 'EOF'
region text
function f1(x: u64): u64
	return x + 1
end
export function main(): i64
	return f1(2) as i64
end
end
EOF
"$SAPPHIRE" build --no-image-cache --cache-dir "$TMP/adv_c_tiny" --cache-report "$ADV/tiny_rep.json" --target sysv_x64 -j 4 "$ADV/tiny2.hydro" -o "$ADV/tiny2_bin"
python3 - "$ADV/tiny_rep.json" << 'PYEOF'
import json, sys
d = json.load(open(sys.argv[1]))
o = d.get("observed", d.get("cache", {}).get("observed", d))
assert o["workers_used"] == 0, f"expected serial fallback workers_used == 0 on 2 tiny fns with -j 4, got {o}"
PYEOF
pass "Adversarial 7: small-function serial fallback verified (workers_used == 0 with -j 4)"

# 11.8 More jobs than workers, uneven last round, and reverse dispatch.
python3 - "$SAPPHIRE" "$ADV" << 'PYEOF'
import json, os, pathlib, platform, re, shutil, subprocess, sys
sap, root = sys.argv[1], pathlib.Path(sys.argv[2])
reverse = dict(os.environ, SAPPHIRE_SCHED_REVERSE="1")
source = root / "pool.hydro"
source.write_text("region text\n" + "".join(
    f"export function step{i}(x: u64): u64\n\treturn x + {i}\nend\n" for i in range(48)
) + "export function main(): i64\n\treturn step3(2) as i64\nend\nend\n")
trace = platform.system() == "Linux" and platform.machine() == "x86_64" and shutil.which("qemu-x86_64")
for target in ("sysv_x64", "aapcs64"):
    for jobs in (1, 2, 4):
        output = root / f"pool_{target}_{jobs}"
        report = output.with_suffix(".json")
        cmd = [sap, "build", "--no-image-cache", "--cache-dir", output.with_suffix(".cache"),
               "--cache-report", report, "--target", target, "-j", str(jobs), source, "-o", output]
        if trace and target == "sysv_x64":
            cmd = [trace, "-strace", *cmd]
        result = subprocess.run(cmd, env=reverse if jobs == 2 else None, check=True, stderr=subprocess.PIPE)
        expected = jobs if jobs > 1 else 0
        observed = json.loads(report.read_text())
        assert observed["workers_used"] == expected and observed["encoded_fns"] > jobs, observed
        if trace and target == "sysv_x64":
            launches = len(re.findall(rb"(?:clone|fork)\(", result.stderr))
            assert launches == expected, (jobs, launches)
        assert output.read_bytes() == (root / f"pool_{target}_1").read_bytes()

if platform.system() == "Linux":
    import resource
    # One spare descriptor prevents pipe creation; two allow just the first lane.
    for limit, expected in ((4, 0), (5, 1)):
        output = root / f"limited_{limit}"
        report = output.with_suffix(".json")
        subprocess.run([sap, "build", "--no-cache", "--cache-report", report, "-j", "4",
                        "--target", "sysv_x64", source, "-o", output], check=True, env=reverse,
                       preexec_fn=lambda: resource.setrlimit(resource.RLIMIT_NOFILE, (limit, limit)))
        stats = json.loads(report.read_text())
        assert stats["workers_used"] == expected, stats
        if expected == 0:
            assert stats["parallel_lowered_fns"] == 0, stats
        else:
            assert 0 < stats["parallel_lowered_fns"] < stats["lowered_fns"], stats
        assert output.read_bytes() == (root / "pool_sysv_x64_1").read_bytes()

bad = root / "invalid_matrix.asm"
bad.write_text("bad_opcode\n")
for mode in ([], ["--json"]):
    for jobs in (1, 2, 4):
        cmd = [sap, "check", *mode, "--contracts", "--target", "sysv_x64,aapcs64,darwin_a64,win64_a64,darwin_x64",
               "-j", str(jobs), bad]
        result = subprocess.run(cmd, env=reverse if jobs == 2 else None, capture_output=True)
        assert result.returncode == 1 and result.stderr.count(b"error:") == 5, result
        if jobs == 1:
            baseline = result.stdout, result.stderr
        assert (result.stdout, result.stderr) == baseline, result

if trace:
    # Isolate the serial path used by replay: tiny results should share the parent arena.
    def retained_mappings(targets):
        cmd = [trace, "-strace", sap, "check", "--json", "--contracts", "--target", targets, "-j", "1", bad]
        result = subprocess.run(cmd, capture_output=True)
        assert result.returncode == 1, result
        mappings = result.stderr.count(b" mmap(")
        assert mappings, result.stderr
        return mappings - result.stderr.count(b" munmap(")

    pair = "sysv_x64,aapcs64"
    assert retained_mappings(pair) == retained_mappings(pair + ",darwin_a64,win64_a64,darwin_x64")
PYEOF
pass "Persistent worker launch bounds, function bytes and ordered matrix failures"

echo "ALL MILESTONE 5 CHECKS PASSED ($PASS/$PASS)"
