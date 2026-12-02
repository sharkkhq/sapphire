#!/usr/bin/env bash
# tests/kdb/test_advise_gate.sh — Hard static contract & guidance gate for every kdb entry point
# Runs `kyogre advise --strict --contracts` on every standalone driver, test driver, plugin, and stub image.
# Fails if ANY entry reports a VIOLATED contract, an UNPROVEN contract, or any advise finding.
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
SCRATCH="$ROOT/build/kdb/advise_gate_$$"

cleanup() {
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

if [ ! -x "$KYOGRE" ]; then
    echo "ERROR: kyogre not found at $KYOGRE" >&2
    exit 1
fi

# Generate binary KHD descriptions needed by decode/test_driver.asm incbin
nice -n 10 "$KYOGRE" as --abi sysv_x64 --raw -I "$ROOT" \
    "$ROOT/tools/kdb/descriptions/amd_pm4.asm" -o "$SCRATCH/amd_pm4.khd"
nice -n 10 "$KYOGRE" as --abi sysv_x64 --raw -I "$ROOT" \
    "$ROOT/tools/kdb/descriptions/adreno_a7xx.asm" -o "$SCRATCH/adreno_a7xx.khd"

pass=0
fail=0

printf '%-48s %s\n' "ENTRY" "RESULT"
printf '%-48s %s\n' "-----" "------"

check_entry() {
    local label="$1"
    shift
    local out rc summary
    set +e
    out="$(nice -n 10 "$KYOGRE" advise --strict --contracts "$@" 2>&1)"
    rc=$?
    set -e
    summary="$(printf '%s\n' "$out" | grep '^# advise summary:' | tail -n 1 || true)"
    if [ "$rc" -eq 0 ] && [ -n "$summary" ]; then
        printf '%-48s PASS  %s\n' "$label" "$summary"
        pass=$((pass + 1))
    else
        printf '%-48s FAIL  (rc=%d) %s\n' "$label" "$rc" "${summary:-<no summary>}"
        printf '%s\n' "$out" | grep -E '^\[(VIOLATED|UNPROVEN)\]|^error:|^(tools|tests)/' | head -n 15 | sed 's/^/    /'
        fail=$((fail + 1))
    fi
}

# Core debugger & standalone drivers
check_entry "tools/kdb/main.asm"                     --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/kdb/main.asm"
check_entry "tools/kdb/target/kdp/kdpcli.asm"        --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/kdb/target/kdp/kdpcli.asm"
check_entry "tools/kdb/target/rsp/rspcli.asm"        --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/kdb/target/rsp/rspcli.asm"
check_entry "tools/kdb/target/rsp/mock_test.asm"     --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/kdb/target/rsp/mock_test.asm"
check_entry "tools/kdb/replay/native.asm"            --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/kdb/replay/native.asm"
check_entry "tools/kdb/replay/kdbrec.asm"            --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/kdb/replay/kdbrec.asm"
check_entry "tools/kdb/adapters/qemu/plugin.asm"     --arch x86 --abi sysv_x64 --format elf64-obj -I "$ROOT" "$ROOT/tools/kdb/adapters/qemu/plugin.asm"
check_entry "tools/kdb/capture/perf_driver.asm"      --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/kdb/capture/perf_driver.asm"
check_entry "tools/kdb/capture/gpu_driver.asm"       --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/kdb/capture/gpu_driver.asm"
check_entry "tools/kdb/capture/gpuperf_driver.asm"   --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/kdb/capture/gpuperf_driver.asm"
check_entry "tools/kdb/replay/gpu_driver.asm"        --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/kdb/replay/gpu_driver.asm"
check_entry "tools/kdb/ui/kdbtui.asm"                --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/kdb/ui/kdbtui.asm"
check_entry "tools/kdb/ui/kdbgui.asm"                --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/kdb/ui/kdbgui.asm"
check_entry "tools/kdb/ui/gpuimg_gui.asm"            --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/kdb/ui/gpuimg_gui.asm"
check_entry "tools/kdb/contract/kdbcheck.asm"        --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/kdb/contract/kdbcheck.asm"
check_entry "tools/kdb/diff/kdbdiff.asm"             --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/kdb/diff/kdbdiff.asm"

# Subsystem test drivers & decoder harnesses
check_entry "tools/kdb/script/test_driver.asm"       --arch x86 --abi sysv_x64 --gc -I "$ROOT" "$ROOT/tools/kdb/script/test_driver.asm"
check_entry "tools/kdb/trace/test_driver.asm"        --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/kdb/trace/test_driver.asm"
check_entry "tools/kdb/decode/test_driver.asm"       --arch x86 --abi sysv_x64 -I "$ROOT" -I "$SCRATCH" "$ROOT/tools/kdb/decode/test_driver.asm"
check_entry "tests/kdb/fixtures/a64dec/harness.asm"  --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/kdb/fixtures/a64dec/harness.asm"
check_entry "tests/kdb/fixtures/x86dec/harness.asm"  --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/kdb/fixtures/x86dec/harness.asm"
check_entry "tests/kdb/fixtures/gpuisa/harness.asm"      --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/kdb/fixtures/gpuisa/harness.asm"
check_entry "tests/kdb/fixtures/shaderprov/harness.asm"  --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/kdb/fixtures/shaderprov/harness.asm"
check_entry "tests/kdb/fixtures/kfd/test_cwsr_driver.asm" --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/kdb/fixtures/kfd/test_cwsr_driver.asm"
check_entry "tests/kdb/fixtures/kfd/test_kfd_sig_driver.asm" --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/kdb/fixtures/kfd/test_kfd_sig_driver.asm"
check_entry "tests/kdb/fixtures/kfd/test_kfd_hazard_driver.asm" --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/kdb/fixtures/kfd/test_kfd_hazard_driver.asm"
check_entry "tests/kdb/fixtures/kfd/kfd_idle.asm"        --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/kdb/fixtures/kfd/kfd_idle.asm"
check_entry "tests/kdb/fixtures/kfd/kfd_compute.asm"     --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/kdb/fixtures/kfd/kfd_compute.asm"
check_entry "tests/kdb/fixtures/kfd/kfd_spin.asm"        --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/kdb/fixtures/kfd/kfd_spin.asm"
check_entry "tests/kdb/fixtures/gpubreak/test_gpubreak_offline.asm" --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/kdb/fixtures/gpubreak/test_gpubreak_offline.asm"
check_entry "tests/kdb/fixtures/gpubreak/kfd_gpubreak_fixture.asm"  --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/kdb/fixtures/gpubreak/kfd_gpubreak_fixture.asm"

# Bare-metal stub images (x86-64, x86-32, x86-16, AArch64)
check_entry "tests/kdb/fixtures/bare/stubs/x64_image.asm"    --arch x86 -I "$ROOT" "$ROOT/tests/kdb/fixtures/bare/stubs/x64_image.asm"
check_entry "tests/kdb/fixtures/bare/stubs/x64_w3_image.asm" --arch x86 -I "$ROOT" "$ROOT/tests/kdb/fixtures/bare/stubs/x64_w3_image.asm"
check_entry "tests/kdb/fixtures/bare/stubs/x16_image.asm"    --arch x86 -I "$ROOT" "$ROOT/tests/kdb/fixtures/bare/stubs/x16_image.asm"
check_entry "tests/kdb/fixtures/bare/stubs/x32_image.asm"    --arch x86 -I "$ROOT" "$ROOT/tests/kdb/fixtures/bare/stubs/x32_image.asm"
check_entry "tests/kdb/fixtures/bare/stubs/a64_image.asm"    --arch aarch64 --abi aapcs64 -I "$ROOT" "$ROOT/tests/kdb/fixtures/bare/stubs/a64_image.asm"
check_entry "tests/kdb/fixtures/bare/stubs/a64_w3_image.asm" --arch aarch64 --abi aapcs64 -I "$ROOT" "$ROOT/tests/kdb/fixtures/bare/stubs/a64_w3_image.asm"

echo "=== Advise Gate Summary: $pass passed, $fail failed ==="
if [ "$fail" -ne 0 ]; then
    exit 1
fi
echo "[PASS] ALL $pass KDB ENTRY POINTS PASSED STRICT ADVISE CONTRACT GATE"
