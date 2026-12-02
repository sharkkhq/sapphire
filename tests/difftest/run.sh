#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="./kyogre"
DIFFTEST="python3 $SCRIPT_DIR/difftest.py"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_difftest_run.XXXXXX")"
trap 'rm -rf "$TMP" /tmp/opencode/ky_difftest_wf.tmp' EXIT

echo "=== 1. Differential execution specs (portable + reference vs src/) ==="
for spec in "$SCRIPT_DIR"/specs/*.spec; do
    $DIFFTEST "$spec" --kyogre "$KY" --root "$ROOT"
done

echo "=== 2. New fixture verification (tests/difftest/fixtures/streq.asm) ==="
"$KY" as --abi aapcs64 tests/difftest/fixtures/streq.asm -o "$TMP/streq_port_a64.bin"
"$KY" as --abi sysv_x64 tests/difftest/fixtures/streq.asm -o "$TMP/streq_port_x64.bin"
awk '/^streq:/,/^    end$/' tests/difftest/ref/sys_a64.asm > "$TMP/streq_orig_a64.asm"
"$KY" as --abi aapcs64 "$TMP/streq_orig_a64.asm" -o "$TMP/streq_orig_a64.bin"

sz_port_a64="$(wc -c < "$TMP/streq_port_a64.bin")"
sz_orig_a64="$(wc -c < "$TMP/streq_orig_a64.bin")"
sz_port_x64="$(wc -c < "$TMP/streq_port_x64.bin")"
if ! cmp -s "$TMP/streq_port_a64.bin" "$TMP/streq_orig_a64.bin"; then
    echo "FAIL: tests/difftest/fixtures/streq.asm AArch64 (${sz_port_a64}B) differs from src/sys.asm streq (${sz_orig_a64}B)"
    exit 1
fi
echo "  PASS: streq AArch64 = ${sz_port_a64} bytes (byte-identical to src/sys.asm streq); x86-64 = ${sz_port_x64} bytes"

for abi in aapcs64 sysv_x64; do
    out="$("$KY" advise --abi "$abi" --contracts --strict tests/difftest/fixtures/streq.asm)"
    if ! printf '%s\n' "$out" | grep -q '\[PROVEN  \]' || ! printf '%s\n' "$out" | grep -q '0 violated, 0 unproven, 0 findings'; then
        echo "FAIL: advise --abi $abi --contracts --strict tests/difftest/fixtures/streq.asm"
        printf '%s\n' "$out"
        exit 1
    fi
    echo "  PASS: advise --abi $abi --contracts --strict tests/difftest/fixtures/streq.asm -> PROVEN (0 findings)"
done

echo "=== 3. Harness self-test (proving failure detection) ==="
expect_selftest_fail() {
    local name="$1"
    local spec="$2"
    local pattern="$3"
    local out rc
    set +e
    out="$($DIFFTEST "$spec" --kyogre "$KY" --root "$ROOT" 2>&1)"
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

echo "=== 4. WP4 Cross-host GPU lowering identity (shader_ir + adreno/ir3) ==="
bash "$SCRIPT_DIR/test_wp4_gpu_ir3.sh"

echo "=== 5. WP5 Cross-host GPU lowering identity (amd/rdna: RDNA2 + RDNA3) ==="
bash "$SCRIPT_DIR/test_wp5_gpu_rdna.sh"

echo "=== 6. WP6 Cross-host GPU lowering identity (std/gpu/spirv.asm) ==="
bash "$SCRIPT_DIR/test_wp6_gpu_spirv.sh"

echo "=== 7. WP8 Cross-ABI contracts & SHA-256 oracle (NIST + random vs sha256sum) ==="
bash "$SCRIPT_DIR/test_wp8_sha256.sh"

echo "=== 8. WP9 Strict contract verification (44/44 core_abi + core_decl on aapcs64 & sysv_x64) ==="
bash "$SCRIPT_DIR/test_wp9_contracts.sh"

echo "=== 9. WP18a Cross-ABI contracts & A64 disassembler stream identity ==="
bash "$SCRIPT_DIR/test_wp18a_a64_dis.sh"

echo "=== 10. WP15 Cross-ABI strict contracts (x86_x87 + x86_dis incl. deferred WP16/17) ==="
bash "$SCRIPT_DIR/test_wp15_contracts.sh"

echo "=== 11. WP14 Strict contract verification (15/15 shader on aapcs64 & sysv_x64) ==="
bash "$SCRIPT_DIR/test_wp14_contracts.sh"

echo "=== 12. WP10 Strict contract verification (16/16 core_emit on aapcs64 & sysv_x64) ==="
bash "$SCRIPT_DIR/test_wp10_contracts.sh"

echo "=== 13. WP18b Cross-ABI contracts & A64 encoder cross-host identity ==="
bash "$SCRIPT_DIR/test_wp18b_a64_enc.sh"

echo "=== 14. WP19 Cross-ABI contracts & A64 FP/SIMD encoder/disassembler cross-host identity ==="
bash "$SCRIPT_DIR/test_wp19_a64_simd.sh"

echo "=== 15. WP11 Strict contract verification (54/54 core on aapcs64 & sysv_x64) ==="
bash "$SCRIPT_DIR/test_wp11_contracts.sh"

echo "=== 16. WP16 Cross-ABI contracts & x86 encoder cross-host identity ==="
bash "$SCRIPT_DIR/test_wp16_x86_enc.sh"

echo "=== 17. WP12 Strict contract verification (31/31 frames on aapcs64 & sysv_x64) ==="
bash "$SCRIPT_DIR/test_wp12_contracts.sh"

echo "=== 18. WP20b Strict contract verification (39/39 advise_contracts on aapcs64 & sysv_x64) ==="
bash "$SCRIPT_DIR/test_wp20b_advise_contracts.sh"

echo "=== 19. WP20a Cross-ABI strict contracts (63/63 advise + advise_rules + advise_intent on aapcs64 & sysv_x64) ==="
bash "$SCRIPT_DIR/test_wp20a_advise.sh"

echo "=== 20. WP17 Cross-ABI contracts & x86 SIMD encoder/disassembler cross-host identity ==="
bash "$SCRIPT_DIR/test_wp17_x86_simd.sh"

echo "PASS: all differential execution tests and self-tests succeeded!"
