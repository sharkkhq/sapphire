#!/usr/bin/env bash
# tests/defogger/test_advise_gate.sh — Hard static contract & guidance gate for every Defogger entry point
# Runs `kyogre advise --strict --contracts` on every standalone driver, test driver, plugin, and stub image.
# Fails if ANY entry reports a VIOLATED contract, an UNPROVEN contract, or any advise finding.
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
SCRATCH="$ROOT/build/defogger/advise_gate_$$"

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
    "$ROOT/tools/defogger/descriptions/amd_pm4.asm" -o "$SCRATCH/amd_pm4.khd"
nice -n 10 "$KYOGRE" as --abi sysv_x64 --raw -I "$ROOT" \
    "$ROOT/tools/defogger/descriptions/adreno_a7xx.asm" -o "$SCRATCH/adreno_a7xx.khd"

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
check_entry "tools/defogger/main.asm"                     --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/main.asm"
check_entry "tools/defogger/target/kdp/kdpcli.asm"        --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/target/kdp/kdpcli.asm"
check_entry "tools/defogger/target/rsp/rspcli.asm"        --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/target/rsp/rspcli.asm"
check_entry "tools/defogger/target/rsp/mock_test.asm"     --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/target/rsp/mock_test.asm"
check_entry "tools/defogger/replay/native.asm"            --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/replay/native.asm"
check_entry "tools/defogger/replay/rec_driver.asm"        --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/replay/rec_driver.asm"
check_entry "tools/defogger/adapters/qemu/plugin.asm"     --arch x86 --abi sysv_x64 --format elf64-obj -I "$ROOT" "$ROOT/tools/defogger/adapters/qemu/plugin.asm"
check_entry "tools/defogger/capture/perf_driver.asm"      --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/capture/perf_driver.asm"
check_entry "tools/defogger/capture/gpu_driver.asm"       --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/capture/gpu_driver.asm"
check_entry "tools/defogger/capture/gpuperf_driver.asm"   --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/capture/gpuperf_driver.asm"
check_entry "tools/defogger/replay/gpu_driver.asm"        --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/replay/gpu_driver.asm"
check_entry "tools/defogger/ui/tui_driver.asm"            --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/ui/tui_driver.asm"
check_entry "tools/defogger/ui/gui_driver.asm"            --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/ui/gui_driver.asm"
check_entry "tools/defogger/ui/gpuimg_gui.asm"            --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/ui/gpuimg_gui.asm"
check_entry "tools/defogger/contract/check_driver.asm"    --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/contract/check_driver.asm"
check_entry "tools/defogger/diff/diff_driver.asm"         --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/diff/diff_driver.asm"

# Subsystem test drivers & decoder harnesses
check_entry "tools/defogger/script/test_driver.asm"       --arch x86 --abi sysv_x64 --gc -I "$ROOT" "$ROOT/tools/defogger/script/test_driver.asm"
check_entry "tools/defogger/trace/test_driver.asm"        --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/trace/test_driver.asm"
check_entry "tools/defogger/decode/test_driver.asm"       --arch x86 --abi sysv_x64 -I "$ROOT" -I "$SCRATCH" "$ROOT/tools/defogger/decode/test_driver.asm"
check_entry "tests/defogger/fixtures/a64dec/harness.asm"  --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/defogger/fixtures/a64dec/harness.asm"
check_entry "tests/defogger/fixtures/x86dec/harness.asm"  --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/defogger/fixtures/x86dec/harness.asm"
check_entry "tests/defogger/fixtures/gpuisa/harness.asm"      --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/defogger/fixtures/gpuisa/harness.asm"
check_entry "tests/defogger/fixtures/shaderprov/harness.asm"  --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/defogger/fixtures/shaderprov/harness.asm"
check_entry "tests/defogger/fixtures/kfd/test_cwsr_driver.asm" --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/defogger/fixtures/kfd/test_cwsr_driver.asm"
check_entry "tests/defogger/fixtures/kfd/test_kfd_sig_driver.asm" --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/defogger/fixtures/kfd/test_kfd_sig_driver.asm"
check_entry "tests/defogger/fixtures/kfd/test_kfd_hazard_driver.asm" --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/defogger/fixtures/kfd/test_kfd_hazard_driver.asm"
check_entry "tests/defogger/fixtures/kfd/kfd_idle.asm"        --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/defogger/fixtures/kfd/kfd_idle.asm"
check_entry "tests/defogger/fixtures/kfd/kfd_compute.asm"     --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/defogger/fixtures/kfd/kfd_compute.asm"
check_entry "tests/defogger/fixtures/kfd/kfd_spin.asm"        --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/defogger/fixtures/kfd/kfd_spin.asm"
check_entry "tests/defogger/fixtures/gpubreak/test_gpubreak_offline.asm" --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/defogger/fixtures/gpubreak/test_gpubreak_offline.asm"
check_entry "tests/defogger/fixtures/gpubreak/kfd_gpubreak_fixture.asm"  --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/defogger/fixtures/gpubreak/kfd_gpubreak_fixture.asm"

# Bare-metal stub images (x86-64, x86-32, x86-16, AArch64)
check_entry "tests/defogger/fixtures/bare/stubs/x64_image.asm"    --arch x86 -I "$ROOT" "$ROOT/tests/defogger/fixtures/bare/stubs/x64_image.asm"
check_entry "tests/defogger/fixtures/bare/stubs/x64_w3_image.asm" --arch x86 -I "$ROOT" "$ROOT/tests/defogger/fixtures/bare/stubs/x64_w3_image.asm"
check_entry "tests/defogger/fixtures/bare/stubs/x16_image.asm"    --arch x86 -I "$ROOT" "$ROOT/tests/defogger/fixtures/bare/stubs/x16_image.asm"
check_entry "tests/defogger/fixtures/bare/stubs/x32_image.asm"    --arch x86 -I "$ROOT" "$ROOT/tests/defogger/fixtures/bare/stubs/x32_image.asm"
check_entry "tests/defogger/fixtures/bare/stubs/a64_image.asm"    --arch aarch64 --abi aapcs64 -I "$ROOT" "$ROOT/tests/defogger/fixtures/bare/stubs/a64_image.asm"
check_entry "tests/defogger/fixtures/bare/stubs/a64_w3_image.asm" --arch aarch64 --abi aapcs64 -I "$ROOT" "$ROOT/tests/defogger/fixtures/bare/stubs/a64_w3_image.asm"

echo "=== Advise Gate Summary: $pass passed, $fail failed ==="
if [ "$fail" -ne 0 ]; then
    exit 1
fi
echo "[PASS] ALL $pass DEFOGGER ENTRY POINTS PASSED STRICT ADVISE CONTRACT GATE"
