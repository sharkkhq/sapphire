#!/usr/bin/env bash
# tests/kdb/test_contract.sh — Runtime Contract Validation Test Suite (live ptrace + offline KTR)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
SCRATCH="$ROOT/build/kdb/test_contract_$$"
QEMU_PIDS=()

cleanup() {
    for pid in "${QEMU_PIDS[@]}"; do
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
    done
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

wait_for_listen() {
    local port_hex
    port_hex="$(printf '%04X' "$1")"
    for _ in $(seq 1 80); do
        if grep -q ":${port_hex} 00000000:0000 0A" /proc/net/tcp 2>/dev/null; then
            return 0
        fi
        sleep 0.05
    done
    echo "ERROR: timed out waiting for TCP listener on port $1" >&2
    return 1
}

run_expect_a64_rsp() {
    local desc="$1"
    local expect_rc="$2"
    local expect_pat="$3"
    local port="$4"
    local kdbg="$5"
    shift 5
    nice -n 10 timeout 20 qemu-aarch64 -g "$port" "$@" </dev/null >/dev/null 2>&1 &
    local qpid=$!
    QEMU_PIDS+=("$qpid")
    wait_for_listen "$port"
    set +e
    local out
    out="$(nice -n 10 timeout 15 "$SCRATCH/kdbcheck" live-rsp "$kdbg" "127.0.0.1:$port" 2>&1)"
    local rc=$?
    set -e
    kill "$qpid" 2>/dev/null || true
    wait "$qpid" 2>/dev/null || true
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

for name in clean violations unwind mt_contracts; do
    nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" \
        --kdbg "$SCRATCH/$name.kdbg" \
        "$ROOT/tests/kdb/fixtures/contracts/$name.asm" -o "$SCRATCH/$name"
    chmod +x "$SCRATCH/$name"
done
nice -n 10 "$KYOGRE" as --arch aarch64 --abi aapcs64 -I "$ROOT" \
    --kdbg "$SCRATCH/a64_contracts.kdbg" \
    "$ROOT/tests/kdb/fixtures/contracts/a64_contracts.asm" -o "$SCRATCH/a64_contracts"
chmod +x "$SCRATCH/a64_contracts"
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

echo "==> [6/7] Live multi-threaded ptrace contract checks (per-thread activation stacks)..."
run_expect "live multithread clean (concurrent shared_add + worker recursion)" 0 "activations=7 ok=7 violations=0 inconclusive=0.*max_recursion=3" \
    "$SCRATCH/kdbcheck" live "$SCRATCH/mt_contracts.kdbg" "$SCRATCH/mt_contracts"
run_expect "live multithread worker GP clobber (rbx)" 1 "worker_bad gp-clobber reg=rbx" \
    "$SCRATCH/kdbcheck" live "$SCRATCH/mt_contracts.kdbg" "$SCRATCH/mt_contracts" v

echo "==> [7/7] Live AArch64 contract checks via target/common (RSP / qemu-aarch64)..."
BASE_PORT=$((26000 + ($$ % 10000)))
run_expect_a64_rsp "live AArch64 clean (recursion + tail call)" 0 "violations=0 inconclusive=0 tail_calls=1 max_recursion=3" \
    $((BASE_PORT + 0)) "$SCRATCH/a64_contracts.kdbg" "$SCRATCH/a64_contracts"
run_expect_a64_rsp "live AArch64 GP clobber (x19)" 1 "a64_viol_gp gp-clobber reg=x19" \
    $((BASE_PORT + 1)) "$SCRATCH/a64_contracts.kdbg" "$SCRATCH/a64_contracts" g
run_expect_a64_rsp "live AArch64 NZCV flags clobber" 1 "a64_viol_flags flags-clobber" \
    $((BASE_PORT + 2)) "$SCRATCH/a64_contracts.kdbg" "$SCRATCH/a64_contracts" f
run_expect_a64_rsp "live AArch64 stack_net mismatch" 1 "a64_viol_snet stack_net-mismatch" \
    $((BASE_PORT + 3)) "$SCRATCH/a64_contracts.kdbg" "$SCRATCH/a64_contracts" n
run_expect_a64_rsp "live AArch64 stack_max exceeded (poison lower-bound)" 1 "a64_viol_smax stack_max-exceeded expected=16 actual=96.*poison-lower-bound" \
    $((BASE_PORT + 4)) "$SCRATCH/a64_contracts.kdbg" "$SCRATCH/a64_contracts" m

echo "=== ALL RUNTIME CONTRACT TESTS PASSED ==="
