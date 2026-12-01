#!/usr/bin/env bash
# tests/kdb/test_contract.sh — Runtime Contract Validation Test Suite (live ptrace + offline KTR)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
SCRATCH="$ROOT/build/kdb/test_contract_$$"
trap 'rm -rf "$SCRATCH"' EXIT
mkdir -p "$SCRATCH"

if [ ! -x "$KYOGRE" ]; then
    echo "ERROR: kyogre assembler not found at $KYOGRE" >&2
    exit 1
fi

echo "==> [1/5] Contract verification (kyogre advise --contracts) on kdbcheck..."
ADV_OUT="$(nice -n 10 "$KYOGRE" advise --arch x86 --abi sysv_x64 --contracts -I "$ROOT" "$ROOT/tools/kdb/contract/kdbcheck.asm" 2>&1)"
if echo "$ADV_OUT" | grep -qE '\[VIOLATED\]|\[UNPROVEN\]|\[contract-violation\]|\[contract-unproven\]'; then
    echo "$ADV_OUT" | grep -E '\[VIOLATED\]|\[UNPROVEN\]|\[contract-violation\]|\[contract-unproven\]' >&2
    echo "ERROR: contract violation or UNPROVEN in kdbcheck" >&2
    exit 1
fi
echo "[PASS] 0 contract violations, 0 UNPROVEN"

echo "==> [2/5] Assembling kdbcheck, kdbdiff, and contract fixtures..."
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/kdb/contract/kdbcheck.asm" -o "$SCRATCH/kdbcheck"
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/kdb/diff/kdbdiff.asm" -o "$SCRATCH/kdbdiff"
chmod +x "$SCRATCH/kdbcheck" "$SCRATCH/kdbdiff"

for name in clean violations unwind; do
    nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" \
        --kdbg "$SCRATCH/$name.kdbg" \
        "$ROOT/tests/kdb/fixtures/contracts/$name.asm" -o "$SCRATCH/$name"
    chmod +x "$SCRATCH/$name"
done
echo "[PASS] assembled drivers and fixtures"

run_expect() {
    local desc="$1"
    local expect_rc="$2"
    local expect_pat="$3"
    shift 3
    set +e
    local out
    out="$(nice -n 10 "$@" 2>&1)"
    local rc=$?
    set -e
    if [ "$rc" -ne "$expect_rc" ]; then
        echo "FAIL [$desc]: expected rc=$expect_rc, got rc=$rc" >&2
        echo "$out" >&2
        exit 1
    fi
    if ! echo "$out" | tr '\n' ' ' | grep -qE "$expect_pat"; then
        echo "FAIL [$desc]: output missing pattern /$expect_pat/" >&2
        echo "$out" >&2
        exit 1
    fi
    echo "[PASS] $desc (rc=$rc)"
}

echo "==> [3/5] Live ptrace contract checks (clean + recursion + tail call + noreturn)..."
run_expect "live clean" 0 "violations=0 inconclusive=0 tail_calls=1 max_recursion=4" \
    "$SCRATCH/kdbcheck" live "$SCRATCH/clean.kdbg" "$SCRATCH/clean"

echo "==> [4/5] Live ptrace deliberate violations & longjmp unwind..."
run_expect "live GP clobber" 1 "gp-clobber reg=rbx" \
    "$SCRATCH/kdbcheck" live "$SCRATCH/violations.kdbg" "$SCRATCH/violations" g
run_expect "live XMM clobber" 1 "vec-clobber reg=xmm6" \
    "$SCRATCH/kdbcheck" live "$SCRATCH/violations.kdbg" "$SCRATCH/violations" x
run_expect "live flags clobber" 1 "flags-clobber" \
    "$SCRATCH/kdbcheck" live "$SCRATCH/violations.kdbg" "$SCRATCH/violations" f
run_expect "live stack_net mismatch" 1 "stack_net-mismatch expected=0 actual=8" \
    "$SCRATCH/kdbcheck" live "$SCRATCH/violations.kdbg" "$SCRATCH/violations" n
run_expect "live stack_max exceeded (poison lower-bound)" 1 "stack_max-exceeded expected=16 actual=96.*poison-lower-bound" \
    "$SCRATCH/kdbcheck" live "$SCRATCH/violations.kdbg" "$SCRATCH/violations" m
run_expect "live CPU tier violation (AVX2 in sse2 region)" 1 "cpu-tier-violation.*via " \
    "$SCRATCH/kdbcheck" live "$SCRATCH/violations.kdbg" "$SCRATCH/violations" t
run_expect "live unwind/longjmp inconclusive" 2 "\[INCONCLUSIVE\].*inner_longjmp reason=unwind/longjmp" \
    "$SCRATCH/kdbcheck" live "$SCRATCH/unwind.kdbg" "$SCRATCH/unwind"

echo "==> [5/5] Offline KTR trace contract checks (exact stack_max + dataflow + tier)..."
nice -n 10 "$SCRATCH/kdbdiff" record-x64 "$SCRATCH/clean.ktr" "$SCRATCH/clean" >/dev/null
nice -n 10 "$SCRATCH/kdbdiff" record-x64 "$SCRATCH/viol_gp.ktr" "$SCRATCH/violations" g >/dev/null
nice -n 10 "$SCRATCH/kdbdiff" record-x64 "$SCRATCH/viol_xmm.ktr" "$SCRATCH/violations" x >/dev/null
nice -n 10 "$SCRATCH/kdbdiff" record-x64 "$SCRATCH/viol_smax.ktr" "$SCRATCH/violations" m >/dev/null
nice -n 10 "$SCRATCH/kdbdiff" record-x64 "$SCRATCH/viol_tier.ktr" "$SCRATCH/violations" t >/dev/null
nice -n 10 "$SCRATCH/kdbdiff" record-x64 "$SCRATCH/unwind.ktr" "$SCRATCH/unwind" >/dev/null

run_expect "offline clean (exact trace)" 0 "stack_peak=8 \[exact-trace\].*violations=0 inconclusive=0 tail_calls=1 max_recursion=4" \
    "$SCRATCH/kdbcheck" offline "$SCRATCH/clean.kdbg" "$SCRATCH/clean.ktr" "$SCRATCH/clean"
run_expect "offline GP clobber" 1 "gp-clobber reg=rbx.*\[exact-trace\]" \
    "$SCRATCH/kdbcheck" offline "$SCRATCH/violations.kdbg" "$SCRATCH/viol_gp.ktr" "$SCRATCH/violations"
run_expect "offline XMM clobber" 1 "vec-clobber reg=xmm6.*\[exact-trace\]" \
    "$SCRATCH/kdbcheck" offline "$SCRATCH/violations.kdbg" "$SCRATCH/viol_xmm.ktr" "$SCRATCH/violations"
run_expect "offline stack_max exceeded (exact)" 1 "stack_max-exceeded expected=16 actual=96 \[exact-trace\]" \
    "$SCRATCH/kdbcheck" offline "$SCRATCH/violations.kdbg" "$SCRATCH/viol_smax.ktr" "$SCRATCH/violations"
run_expect "offline CPU tier violation (exact)" 1 "cpu-tier-violation.*\[exact-trace\]" \
    "$SCRATCH/kdbcheck" offline "$SCRATCH/violations.kdbg" "$SCRATCH/viol_tier.ktr" "$SCRATCH/violations"
run_expect "offline unwind/longjmp inconclusive" 2 "\[INCONCLUSIVE\].*inner_longjmp reason=unwind/longjmp" \
    "$SCRATCH/kdbcheck" offline "$SCRATCH/unwind.kdbg" "$SCRATCH/unwind.ktr" "$SCRATCH/unwind"

echo "=== ALL RUNTIME CONTRACT TESTS PASSED ==="
