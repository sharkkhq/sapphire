#!/usr/bin/env bash
# tests/kdb/test_gpuperf.sh — Offline + Opt-In Live (KDB_GPU_LIVE=1) GPU Performance Test Suite
# Offline tests never touch /dev/dri, /dev/kfd, or display.
# Live tests (KDB_GPU_LIVE=1) serialize via flock /tmp/kdb-gpu.lock, run fail-closed D-state guard,
# and FAIL on any new kernel GPU page fault / ring timeout / GPU reset in journalctl.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

KYOGRE="${KYOGRE:-./kyogre}"
KDB="${KDB:-$ROOT/kdb}"
SCRATCH="$ROOT/build/kdb/gpuperf_test_$$"
mkdir -p "$SCRATCH"
trap 'rm -rf "$SCRATCH"' EXIT

echo "=== [1/6] Strict contract verification (kyogre advise --strict --contracts) ==="
nice -n 10 "$KYOGRE" advise --abi sysv_x64 --strict --contracts -I . \
    tools/kdb/capture/gpuperf_driver.asm > "$SCRATCH/advise.out"
grep -q '0 violated, 0 unproven, 0 findings' "$SCRATCH/advise.out"
echo "PASS: gpuperf_driver.asm contracts verified ($(grep '^# advise summary:' "$SCRATCH/advise.out"))"

echo "=== [2/6] KHD single-source perf/SQTT/SPM register table reproducibility ==="
if command -v go >/dev/null 2>&1; then
    nice -n 10 go -C tools/gpu-specgen run . -format khd-amd-asm -prefix amd_p_ \
        -in ../../tools/kdb/descriptions/amd_perf_regs.asm \
        -out "$SCRATCH/amd_perf_regs_gen.asm"
    diff -u tools/kdb/descriptions/amd_perf_regs_gen.asm "$SCRATCH/amd_perf_regs_gen.asm"
fi
nice -n 10 "$KYOGRE" as --abi sysv_x64 --raw -I . \
    tools/kdb/descriptions/amd_perf_pm4.asm -o "$SCRATCH/amd_perf_pm4.khd"
test -s "$SCRATCH/amd_perf_pm4.khd"
echo "PASS: amd_perf_pm4.khd compiled ($(wc -c < "$SCRATCH/amd_perf_pm4.khd") B)"

echo "=== [3/6] Build kdbgpuperf & run offline selftest ==="
nice -n 10 "$KYOGRE" as --abi sysv_x64 -I . \
    tools/kdb/capture/gpuperf_driver.asm -o "$SCRATCH/kdbgpuperf"
chmod +x "$SCRATCH/kdbgpuperf"
st_out="$(nice -n 10 "$SCRATCH/kdbgpuperf" selftest)"
echo "$st_out"
echo "$st_out" | grep -q 'GPUPERF_SELFTEST_PASS'

echo "=== [4/6] Offline real-hardware SQTT decode + .kdbg GPU provenance attribution ==="
nice -n 10 "$KYOGRE" as --arch x86 --raw -I . \
    --kdbg "$SCRATCH/bench_shaders.kdbg" \
    tests/kdb/fixtures/gpuperf/bench_shaders.asm -o "$SCRATCH/bench_shaders.bin"

alu_sqtt="$(nice -n 10 "$SCRATCH/kdbgpuperf" decode-sqtt \
    tests/kdb/fixtures/gpuperf/sqtt_gfx1032_alu.bin \
    --kdbg "$SCRATCH/bench_shaders.kdbg" --shader-id 0 --shader-base 0x20005000)"
mem_sqtt="$(nice -n 10 "$SCRATCH/kdbgpuperf" decode-sqtt \
    tests/kdb/fixtures/gpuperf/sqtt_gfx1032_mem.bin \
    --kdbg "$SCRATCH/bench_shaders.kdbg" --shader-id 1 --shader-base 0x20005000)"

echo "$alu_sqtt" | grep -q 'tt_version:     1'
echo "$alu_sqtt" | grep -q 'packet_lost:    0'
echo "$alu_sqtt" | grep -q 'waves:          128'
echo "$alu_sqtt" | grep -q 'line=11 '
echo "$mem_sqtt" | grep -q 'tt_version:     1'
echo "$mem_sqtt" | grep -q 'waves:          128'
echo "$mem_sqtt" | grep -q 'line=48 '

# Assert qualitative SQTT mix: MEM fixture has far more VMEM & WAITCNT than ALU fixture
alu_vmem="$(echo "$alu_sqtt" | sed -n 's/.*VMEM=\([0-9]*\).*/\1/p')"
mem_vmem="$(echo "$mem_sqtt" | sed -n 's/.*VMEM=\([0-9]*\).*/\1/p')"
test "$mem_vmem" -gt $((alu_vmem * 50))
echo "PASS: SQTT offline decode + .kdbg attribution (ALU VMEM=$alu_vmem vs MEM VMEM=$mem_vmem)"

echo "=== [5/6] Offline real-hardware SPM ring decode ==="
spm_out="$(nice -n 10 "$SCRATCH/kdbgpuperf" decode-spm tests/kdb/fixtures/gpuperf/spm_gfx1032_alu.bin)"
echo "$spm_out" | grep -q 'num_samples:    38'
echo "$spm_out" | grep -q 'overflowed:     0'
echo "$spm_out" | grep -q 'ts_span_ticks:  564'
echo "PASS: SPM offline decode (38 samples, 0 overflow)"

echo "=== [6/6] Integrated kdb CLI ('gpu perf') & deterministic Perfetto export ==="
if [ -x "$KDB" ]; then
    # Verify kdb CLI recognizes `gpu perf` subcommand cleanly
    cli_out="$(printf 'gpu perf\nquit\n' | nice -n 10 "$KDB" 2>&1 || true)"
    echo "$cli_out" | grep -q 'usage: gpu perf'
    echo "PASS: kdb CLI routes 'gpu perf' command"
fi

if [ "${KDB_GPU_LIVE:-0}" = "1" ]; then
    echo "=== [LIVE] Fail-closed GPU guard + journal fault baseline ==="
    for s in 1 2; do
        bad="$(ps -eo pid,stat,wchan:24,comm | awk '$2 ~ /D/ && ($3 ~ /kfd|amdgpu|drm/ || $4 ~ /kfd|amdgpu|kdb/)' || true)"
        if [ -n "$bad" ]; then
            echo "FAIL: GPU D-state guard triggered: $bad" >&2
            exit 1
        fi
        [ "$s" -eq 1 ] && sleep 1
    done

    FAULTS_BEFORE="$(journalctl -k -b --no-pager | grep -cE 'page fault|ring .* timeout|GPU reset' || true)"

    flock -w 600 /tmp/kdb-gpu.lock timeout 45s nice -n 10 bash -c "
        set -euo pipefail
        B='$SCRATCH/kdbgpuperf'
        aud=\"\$(\$B audit)\"
        echo \"\$aud\"
        echo \"\$aud\" | grep -q 'kfd_profiler_pmc(gpu_id=57311) errno=1'
        echo \"\$aud\" | grep -q 'kfd_profiler_pmc(gpu_id=6471) errno=1'

        for dev in /dev/dri/renderD128 /dev/dri/renderD129; do
            echo \"--- Live ALU vs MEM on \$dev ---\"
            alu_out=\"\$(\$B bench --dev \$dev --mode alu --sqtt --spm --pstate standard -o '$SCRATCH/live_alu.ktr')\"
            mem_out=\"\$(\$B bench --dev \$dev --mode mem --sqtt --spm --pstate standard -o '$SCRATCH/live_mem.ktr')\"
            echo \"\$alu_out\" | grep -q 'EXACT PER-DISPATCH'
            echo \"\$alu_out\" | grep -q 'attribution:    ALU-BOUND'
            echo \"\$mem_out\" | grep -q 'EXACT PER-DISPATCH'
            echo \"\$mem_out\" | grep -q 'attribution:    MEM-BOUND'
            echo \"PASS: \$dev attributed ALU-BOUND vs MEM-BOUND\"
        done
    "

    FAULTS_AFTER="$(journalctl -k -b --no-pager | grep -cE 'page fault|ring .* timeout|GPU reset' || true)"
    if [ "$FAULTS_AFTER" -gt "$FAULTS_BEFORE" ]; then
        echo "FAIL: new GPU faults detected ($FAULTS_BEFORE -> $FAULTS_AFTER)" >&2
        journalctl -k -b --no-pager | grep -E 'page fault|ring .* timeout|GPU reset' | tail -n 10 >&2
        exit 1
    fi
    echo "PASS: LIVE GPU tests on both gfx1032 & gfx1036 passed with ZERO new kernel faults ($FAULTS_BEFORE -> $FAULTS_AFTER)"

    # Verify KTR report & deterministic Perfetto protobuf export on live-captured KTR
    rep_out="$(nice -n 10 "$SCRATCH/kdbgpuperf" report "$SCRATCH/live_alu.ktr")"
    echo "$rep_out" | grep -q 'EVT_GPU_COUNTER:    13'
    echo "$rep_out" | grep -q 'attribution:    ALU-BOUND'
    nice -n 10 "$SCRATCH/kdbgpuperf" export "$SCRATCH/live_alu.ktr" -o "$SCRATCH/a.pftrace"
    nice -n 10 "$SCRATCH/kdbgpuperf" export "$SCRATCH/live_alu.ktr" -o "$SCRATCH/b.pftrace"
    cmp "$SCRATCH/a.pftrace" "$SCRATCH/b.pftrace"
    python3 - "$SCRATCH/a.pftrace" <<'PYEOF'
import sys
data = open(sys.argv[1], "rb").read()
assert len(data) > 500, f"pftrace too small: {len(data)}"
pos, pkts = 0, 0
while pos < len(data):
    tag = data[pos]; pos += 1
    assert tag == 0x0a, f"expected Trace.packet field 1 (0x0a), got 0x{tag:02x} at {pos-1}"
    length, shift = 0, 0
    while True:
        b = data[pos]; pos += 1
        length |= (b & 0x7f) << shift
        if not (b & 0x80): break
        shift += 7
    assert pos + length <= len(data), "truncated TracePacket"
    pos += length
    pkts += 1
assert pkts >= 18, f"expected >= 18 TracePackets, got {pkts}"
print(f"PASS: Perfetto protobuf wire-valid ({pkts} packets, {len(data)} bytes, deterministic)")
PYEOF
fi

echo "=== ALL GPUPERF TESTS PASSED ==="
