#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="${SAPPHIRE:-./sapphire}"
DIFFTEST="python3 $SCRIPT_DIR/difftest.py"
MODE="both"
JOBS="${DIFFTEST_JOBS:-0}"

while [ $# -gt 0 ]; do
    case "$1" in
        --mode) MODE="$2"; shift 2 ;;
        --mode=*) MODE="${1#*=}"; shift ;;
        --portable-only) MODE="portable"; shift ;;
        -j|--jobs) JOBS="$2"; shift 2 ;;
        --jobs=*) JOBS="${1#*=}"; shift ;;
        *) echo "Unknown arg: $1" >&2; exit 2 ;;
    esac
done

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_difftest_run.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Differential execution specs (mode=$MODE, parallel) ==="
$DIFFTEST --quiet --mode "$MODE" --jobs "$JOBS" --sapphire "$KY" --root "$ROOT" "$SCRIPT_DIR"/specs/*.spec

echo "=== 2. New fixture verification (tests/difftest/fixtures/streq.asm) ==="
"$KY" build --target aapcs64 tests/difftest/fixtures/streq.asm -o "$TMP/streq_port_a64.bin"
"$KY" build --target sysv_x64 tests/difftest/fixtures/streq.asm -o "$TMP/streq_port_x64.bin"
awk '/^streq:/,/^    end$/' tests/difftest/ref/sys_a64.asm > "$TMP/streq_orig_a64.asm"
"$KY" build --target aapcs64 "$TMP/streq_orig_a64.asm" -o "$TMP/streq_orig_a64.bin"

sz_port_a64="$(wc -c < "$TMP/streq_port_a64.bin")"
sz_orig_a64="$(wc -c < "$TMP/streq_orig_a64.bin")"
sz_port_x64="$(wc -c < "$TMP/streq_port_x64.bin")"
if ! cmp -s "$TMP/streq_port_a64.bin" "$TMP/streq_orig_a64.bin"; then
    echo "FAIL: tests/difftest/fixtures/streq.asm AArch64 (${sz_port_a64}B) differs from src/sys.asm streq (${sz_orig_a64}B)"
    exit 1
fi
echo "  PASS: streq AArch64 = ${sz_port_a64} bytes (byte-identical to src/sys.asm streq); x86-64 = ${sz_port_x64} bytes"

for abi in aapcs64 sysv_x64; do
    out="$("$KY" check --target "$abi" --contracts tests/difftest/fixtures/streq.asm)"
    if ! printf '%s\n' "$out" | grep -q '\[PROVEN  \]' || ! printf '%s\n' "$out" | grep -q '0 violated, 0 unproven, 0 findings'; then
        echo "FAIL: check --target $abi --contracts tests/difftest/fixtures/streq.asm"
        printf '%s\n' "$out"
        exit 1
    fi
    echo "  PASS: check --target $abi --contracts tests/difftest/fixtures/streq.asm -> PROVEN (0 findings)"
done

echo "=== 3. Harness self-test (proving failure detection) ==="
expect_selftest_fail() {
    local name="$1"
    local spec="$2"
    local pattern="$3"
    local out rc
    set +e
    out="$($DIFFTEST "$spec" --sapphire "$KY" --root "$ROOT" 2>&1)"
    rc=$?
    set -e
    if [ "$rc" -eq 0 ]; then
        echo "  SELF-TEST FAIL [$name]: unexpectedly passed!"
        printf '%s\n' "$out" | sed 's/^/    /'
        exit 1
    fi
    if ! printf '%s\n' "$out" | grep -qE "$pattern"; then
        echo "  SELF-TEST FAIL [$name]: exit=$rc but output did not match /$pattern/"
        printf '%s\n' "$out" | sed 's/^/    /'
        exit 1
    fi
    local matched
    matched="$(printf '%s\n' "$out" | grep -E "$pattern" | head -n 1 | sed 's/^  //')"
    echo "  SELF-TEST PASS [$name]: caught (rc=$rc) -> $matched"
}

expect_selftest_fail "wrong_ret_one_target" \
    "$SCRIPT_DIR/selftest/bad_ret_x64.spec" \
    "ret0 mismatch: sysv_x64=0x2b \(43\) vs aapcs64=0x2a \(42\)"

expect_selftest_fail "clobbered_callee_saved" \
    "$SCRIPT_DIR/selftest/bad_clobber.spec" \
    "sysv_x64 clobbered callee-saved: rbx; aapcs64 clobbered callee-saved: x19"

expect_selftest_fail "sp_imbalance" \
    "$SCRIPT_DIR/selftest/bad_sp.spec" \
    "sysv_x64 SP imbalance: delta=-16 bytes; aapcs64 SP imbalance: delta=-16 bytes"

expect_selftest_fail "oob_write_guard_page" \
    "$SCRIPT_DIR/selftest/bad_oob_write.spec" \
    "FAIL \[01\] oob_past_guard: sysv_x64 crashed: SIGSEGV \(exit 139.*aapcs64 crashed: SIGSEGV \(exit 139"

echo "=== 4. Consolidated WP strict contract proofs (data-driven, parallel) ==="
python3 "$SCRIPT_DIR/run_wp_contracts.py" --sapphire "$KY" --root "$ROOT"

echo "=== 5. WP cross-host identity & oracle scripts (parallel) ==="
pids=()
names=()
logs=()
for wp_script in "$SCRIPT_DIR"/test_wp*.sh; do
    [ -f "$wp_script" ] || continue
    bname="$(basename "$wp_script")"
    log="$TMP/${bname}.log"
    bash "$wp_script" >"$log" 2>&1 &
    pids+=($!)
    names+=("$bname")
    logs+=("$log")
done

wp_fail=0
for i in "${!pids[@]}"; do
    if wait "${pids[$i]}"; then
        echo "  PASS: ${names[$i]}"
    else
        echo "  FAIL: ${names[$i]}"
        cat "${logs[$i]}" | sed 's/^/    /'
        wp_fail=1
    fi
done
if [ "$wp_fail" -ne 0 ]; then
    exit 1
fi

echo "=== 20. WP17 Cross-ABI contracts & x86 SIMD encoder/disassembler cross-host identity ==="
bash "$SCRIPT_DIR/test_wp17_x86_simd.sh"

echo "PASS: all differential execution tests and self-tests succeeded!"
