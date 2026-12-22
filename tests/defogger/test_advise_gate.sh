#!/usr/bin/env bash
# tests/defogger/test_advise_gate.sh — Hard static contract & guidance gate for every Defogger entry point
# Runs `sapphire check --contracts` on every standalone driver, test driver, plugin, and stub image.
# Fails if ANY entry reports a VIOLATED contract, an UNPROVEN contract, or any advise finding.
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
SCRATCH="$ROOT/build/defogger/advise_gate_$$"

cleanup() {
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

if [ ! -x "$SAPPHIRE" ]; then
    echo "ERROR: sapphire not found at $SAPPHIRE" >&2
    exit 1
fi

# Generate binary KHD descriptions needed by decode/test_driver.asm incbin
nice -n 10 "$SAPPHIRE" build --target sysv_x64 \
    "$ROOT/tools/defogger/descriptions/amd_pm4.asm" -o "$SCRATCH/amd_pm4.khd"
nice -n 10 "$SAPPHIRE" build --target sysv_x64 \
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
    out="$(nice -n 10 "$SAPPHIRE" check --contracts "$@" 2>&1)"
    rc=$?
    set -e
    summary="$(printf '%s\n' "$out" | grep '^# check summary:' | tail -n 1 || true)"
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
check_entry "tools/defogger/main.asm (sysv_x64)"          --target sysv_x64 "$ROOT/tools/defogger/main.asm"
check_entry "tools/defogger/main.asm (aapcs64)"           --target aapcs64 "$ROOT/tools/defogger/main.asm"
check_entry "tools/defogger/main.asm (darwin_a64)"        --target darwin_a64 "$ROOT/tools/defogger/main.asm"
check_entry "tools/defogger/linux_live.asm (sysv_x64)"    --target sysv_x64 "$ROOT/tools/defogger/linux_live.asm"
check_entry "tools/defogger/windows.asm (win64_x64)"     --target win64_x64 "$ROOT/tools/defogger/windows.asm"
check_entry "tools/defogger/main_remote.asm (sysv_x64)"   --target sysv_x64 "$ROOT/tools/defogger/main_remote.asm"
check_entry "tools/defogger/main_remote.asm (aapcs64)"    --target aapcs64 "$ROOT/tools/defogger/main_remote.asm"
check_entry "tools/defogger/main_remote.asm (darwin_a64)" --target darwin_a64 "$ROOT/tools/defogger/main_remote.asm"
check_entry "tools/defogger/target/kdp/kdpcli.asm"        --target sysv_x64 "$ROOT/tools/defogger/target/kdp/kdpcli.asm"
check_entry "tools/defogger/target/rsp/rspcli.asm"        --target sysv_x64 "$ROOT/tools/defogger/target/rsp/rspcli.asm"
check_entry "tools/defogger/target/rsp/mock_test.asm"     --target sysv_x64 "$ROOT/tools/defogger/target/rsp/mock_test.asm"
check_entry "tools/defogger/replay/native.asm"            --target sysv_x64 "$ROOT/tools/defogger/replay/native.asm"
check_entry "tools/defogger/replay/rec_driver.asm"        --target sysv_x64 "$ROOT/tools/defogger/replay/rec_driver.asm"
check_entry "tools/defogger/adapters/qemu/plugin.asm"     --target sysv_x64 --emit obj "$ROOT/tools/defogger/adapters/qemu/plugin.asm"
check_entry "tools/defogger/capture/perf_driver.asm"      --target sysv_x64 "$ROOT/tools/defogger/capture/perf_driver.asm"
check_entry "tools/defogger/capture/gpu_driver.asm"       --target sysv_x64 "$ROOT/tools/defogger/capture/gpu_driver.asm"
check_entry "tools/defogger/capture/gpuperf_driver.asm"   --target sysv_x64 "$ROOT/tools/defogger/capture/gpuperf_driver.asm"
check_entry "tools/defogger/replay/gpu_driver.asm"        --target sysv_x64 "$ROOT/tools/defogger/replay/gpu_driver.asm"
check_entry "tools/defogger/ui/tui_driver.asm"            --target sysv_x64 "$ROOT/tools/defogger/ui/tui_driver.asm"
check_entry "tools/defogger/ui/gui_driver.asm"            --target sysv_x64 "$ROOT/tools/defogger/ui/gui_driver.asm"
check_entry "tools/defogger/ui/gpuimg_gui.asm"            --target sysv_x64 "$ROOT/tools/defogger/ui/gpuimg_gui.asm"
check_entry "tools/defogger/contract/check_driver.asm"    --target sysv_x64 "$ROOT/tools/defogger/contract/check_driver.asm"
check_entry "tools/defogger/diff/diff_driver.asm"         --target sysv_x64 "$ROOT/tools/defogger/diff/diff_driver.asm"

# Subsystem test drivers & decoder harnesses
check_entry "tools/defogger/script/test_driver.asm"       --target sysv_x64 --prune "$ROOT/tools/defogger/script/test_driver.asm"
check_entry "tools/defogger/trace/test_driver.asm"        --target sysv_x64 "$ROOT/tools/defogger/trace/test_driver.asm"
check_entry "tools/defogger/decode/test_driver.asm"       --target sysv_x64 -I "$SCRATCH" "$ROOT/tools/defogger/decode/test_driver.asm"
check_entry "tests/defogger/fixtures/a64dec/harness.asm"  --target sysv_x64 "$ROOT/tests/defogger/fixtures/a64dec/harness.asm"
check_entry "tests/defogger/fixtures/x86dec/harness.asm"  --target sysv_x64 "$ROOT/tests/defogger/fixtures/x86dec/harness.asm"
check_entry "tests/defogger/fixtures/gpuisa/harness.asm"      --target sysv_x64 "$ROOT/tests/defogger/fixtures/gpuisa/harness.asm"
check_entry "tests/defogger/fixtures/shaderprov/harness.asm"  --target sysv_x64 "$ROOT/tests/defogger/fixtures/shaderprov/harness.asm"
check_entry "tests/defogger/fixtures/kfd/test_cwsr_driver.asm" --target sysv_x64 "$ROOT/tests/defogger/fixtures/kfd/test_cwsr_driver.asm"
check_entry "tests/defogger/fixtures/kfd/test_kfd_sig_driver.asm" --target sysv_x64 "$ROOT/tests/defogger/fixtures/kfd/test_kfd_sig_driver.asm"
check_entry "tests/defogger/fixtures/kfd/test_kfd_hazard_driver.asm" --target sysv_x64 "$ROOT/tests/defogger/fixtures/kfd/test_kfd_hazard_driver.asm"
check_entry "tests/defogger/fixtures/kfd/kfd_idle.asm"        --target sysv_x64 "$ROOT/tests/defogger/fixtures/kfd/kfd_idle.asm"
check_entry "tests/defogger/fixtures/kfd/kfd_compute.asm"     --target sysv_x64 "$ROOT/tests/defogger/fixtures/kfd/kfd_compute.asm"
check_entry "tests/defogger/fixtures/kfd/kfd_spin.asm"        --target sysv_x64 "$ROOT/tests/defogger/fixtures/kfd/kfd_spin.asm"
check_entry "tests/defogger/fixtures/gpubreak/test_gpubreak_offline.asm" --target sysv_x64 "$ROOT/tests/defogger/fixtures/gpubreak/test_gpubreak_offline.asm"
check_entry "tests/defogger/fixtures/gpubreak/kfd_gpubreak_fixture.asm"  --target sysv_x64 "$ROOT/tests/defogger/fixtures/gpubreak/kfd_gpubreak_fixture.asm"

# Bare-metal stub images (x86-64, x86-32, x86-16, AArch64)
check_entry "tests/defogger/fixtures/bare/stubs/x64_image.asm"    --target x86 "$ROOT/tests/defogger/fixtures/bare/stubs/x64_image.asm"
check_entry "tests/defogger/fixtures/bare/stubs/x64_w3_image.asm" --target x86 "$ROOT/tests/defogger/fixtures/bare/stubs/x64_w3_image.asm"
check_entry "tests/defogger/fixtures/bare/stubs/x16_image.asm"    --target x86 "$ROOT/tests/defogger/fixtures/bare/stubs/x16_image.asm"
check_entry "tests/defogger/fixtures/bare/stubs/x32_image.asm"    --target x86 "$ROOT/tests/defogger/fixtures/bare/stubs/x32_image.asm"
check_entry "tests/defogger/fixtures/bare/stubs/a64_image.asm"    --target aapcs64 "$ROOT/tests/defogger/fixtures/bare/stubs/a64_image.asm"
check_entry "tests/defogger/fixtures/bare/stubs/a64_w3_image.asm" --target aapcs64 "$ROOT/tests/defogger/fixtures/bare/stubs/a64_w3_image.asm"

echo "=== Advise Gate Summary: $pass passed, $fail failed ==="
if [ "$fail" -ne 0 ]; then
    exit 1
fi
echo "[PASS] ALL $pass DEFOGGER ENTRY POINTS PASSED STRICT ADVISE CONTRACT GATE"
