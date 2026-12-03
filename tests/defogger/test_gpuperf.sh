#!/usr/bin/env bash
# tests/defogger/test_gpuperf.sh — Offline + Opt-In Live (DEFOGGER_GPU_LIVE=1) GPU Performance Test Suite
# Offline tests never touch /dev/dri, /dev/kfd, or display.
# Live tests (DEFOGGER_GPU_LIVE=1) serialize via flock /tmp/kdb-gpu.lock, run fail-closed D-state guard,
# and FAIL on any new kernel GPU page fault / ring timeout / GPU reset in journalctl.
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

KYOGRE="${KYOGRE:-./kyogre}"
DEFOGGER="${DEFOGGER:-$ROOT/defogger}"
SCRATCH="$ROOT/build/defogger/gpuperf_test_$$"
mkdir -p "$SCRATCH"
trap 'rm -rf "$SCRATCH"' EXIT

echo "=== [1/9] Strict contract verification (kyogre advise --strict --contracts) ==="
nice -n 10 "$KYOGRE" advise --abi sysv_x64 --strict --contracts -I . \
    tools/defogger/capture/gpuperf_driver.asm > "$SCRATCH/advise.out"
kdb_assert_grep_file "$SCRATCH/advise.out" '0 violated, 0 unproven, 0 findings' "gpuperf_driver advise"
echo "PASS: gpuperf_driver.asm contracts verified ($(grep '^# advise summary:' "$SCRATCH/advise.out"))"

echo "=== [2/9] KHD single-source perf/SQTT/SPM register table reproducibility ==="
if command -v go >/dev/null 2>&1; then
    nice -n 10 go -C tools/gpu-specgen run . -format khd-amd-asm -prefix amd_p_ \
        -in ../../tools/defogger/descriptions/amd_perf_regs.asm \
        -out "$SCRATCH/amd_perf_regs_gen.asm"
    diff -u tools/defogger/descriptions/amd_perf_regs_gen.asm "$SCRATCH/amd_perf_regs_gen.asm"
fi
nice -n 10 "$KYOGRE" as --abi sysv_x64 --raw -I . \
    tools/defogger/descriptions/amd_perf_pm4.asm -o "$SCRATCH/amd_perf_pm4.khd"
test -s "$SCRATCH/amd_perf_pm4.khd"
echo "PASS: amd_perf_pm4.khd compiled ($(wc -c < "$SCRATCH/amd_perf_pm4.khd") B)"

echo "=== [3/9] Build defogger-gpuperf & run offline selftest ==="
nice -n 10 "$KYOGRE" as --abi sysv_x64 -I . \
    tools/defogger/capture/gpuperf_driver.asm -o "$SCRATCH/defogger-gpuperf"
chmod +x "$SCRATCH/defogger-gpuperf"
st_out="$(nice -n 10 "$SCRATCH/defogger-gpuperf" selftest)"
echo "$st_out"
kdb_assert_grep "$st_out" 'GPUPERF_SELFTEST_PASS' "defogger-gpuperf selftest"

echo "=== [4/9] Offline real-hardware SQTT decode + .defogger GPU provenance attribution ==="
nice -n 10 "$KYOGRE" as --arch x86 --raw -I . \
    --defogger "$SCRATCH/bench_shaders.defogger" \
    tests/defogger/fixtures/gpuperf/bench_shaders.asm -o "$SCRATCH/bench_shaders.bin"

alu_sqtt="$(nice -n 10 "$SCRATCH/defogger-gpuperf" decode-sqtt \
    tests/defogger/fixtures/gpuperf/sqtt_gfx1032_alu.bin \
    --defogger "$SCRATCH/bench_shaders.defogger" --shader-id 0 --shader-base 0x20005000)"
mem_sqtt="$(nice -n 10 "$SCRATCH/defogger-gpuperf" decode-sqtt \
    tests/defogger/fixtures/gpuperf/sqtt_gfx1032_mem.bin \
    --defogger "$SCRATCH/bench_shaders.defogger" --shader-id 1 --shader-base 0x20005000)"

kdb_assert_grep "$alu_sqtt" 'tt_version:     1' "alu sqtt tt_version"
kdb_assert_grep "$alu_sqtt" 'packet_lost:    0' "alu sqtt packet_lost"
kdb_assert_grep "$alu_sqtt" 'waves:          128' "alu sqtt waves"
kdb_assert_grep "$alu_sqtt" 'line=11 ' "alu sqtt line 11"
kdb_assert_grep "$mem_sqtt" 'tt_version:     1' "mem sqtt tt_version"
kdb_assert_grep "$mem_sqtt" 'waves:          128' "mem sqtt waves"
kdb_assert_grep "$mem_sqtt" 'line=48 ' "mem sqtt line 48"

# Assert qualitative SQTT mix: MEM fixture has far more VMEM & WAITCNT than ALU fixture
alu_vmem="$(echo "$alu_sqtt" | sed -n 's/.*VMEM=\([0-9]*\).*/\1/p')"
mem_vmem="$(echo "$mem_sqtt" | sed -n 's/.*VMEM=\([0-9]*\).*/\1/p')"
test "$mem_vmem" -gt $((alu_vmem * 50))
echo "PASS: SQTT offline decode + .defogger attribution (ALU VMEM=$alu_vmem vs MEM VMEM=$mem_vmem)"

echo "=== [5/9] Offline real-hardware SPM ring decode ==="
spm_out="$(nice -n 10 "$SCRATCH/defogger-gpuperf" decode-spm tests/defogger/fixtures/gpuperf/spm_gfx1032_alu.bin)"
kdb_assert_grep "$spm_out" 'num_samples:    38' "spm num_samples"
kdb_assert_grep "$spm_out" 'overflowed:     0' "spm overflowed"
kdb_assert_grep "$spm_out" 'ts_span_ticks:  564' "spm ts_span_ticks"
echo "PASS: SPM offline decode (38 samples, 0 overflow)"

echo "=== [6/9] Integrated Defogger CLI ('gpu perf') & deterministic Perfetto export ==="
if [ -x "$DEFOGGER" ]; then
    # Verify Defogger CLI recognizes `gpu perf` subcommand cleanly
    cli_out="$(printf 'gpu perf\nquit\n' | nice -n 10 "$DEFOGGER" 2>&1 || true)"
    kdb_assert_grep "$cli_out" 'usage: gpu perf' "Defogger CLI gpu perf routing"
    echo "PASS: Defogger CLI routes 'gpu perf' command"
fi

echo "=== [7/9] Offline KHD-decoded PM4 golden sequence & teardown ordering ==="
spm_pm4="$(nice -n 10 "$SCRATCH/defogger-gpuperf" dump-pm4 spm "$SCRATCH/amd_perf_pm4.khd")"
sqtt_pm4="$(nice -n 10 "$SCRATCH/defogger-gpuperf" dump-pm4 sqtt "$SCRATCH/amd_perf_pm4.khd")"
td_pm4="$(nice -n 10 "$SCRATCH/defogger-gpuperf" dump-pm4 teardown "$SCRATCH/amd_perf_pm4.khd")"

# SPM: wait_idle -> inhibit_clk -> CP_PERFMON_CNTL=0 (reset) -> RING_BASE/SIZE -> start -> wait_idle -> stop -> reset -> RING_SIZE=0 -> clk=0
# And NEVER writes kernel-owned RLC_SPM_MC_CNTL (0x3b1c4) from user PM4
kdb_assert_grep "$spm_pm4" 'EVENT_TYPE@w0\[5:0\]=CS_PARTIAL_FLUSH' "spm CS_PARTIAL_FLUSH"
kdb_assert_grep "$spm_pm4" 'RLC_SPM_PERFMON_RING_BASE_LO = 0x20020000' "spm RING_BASE_LO"
kdb_assert_grep "$spm_pm4" 'RLC_SPM_PERFMON_RING_SIZE = 0x00010000' "spm RING_SIZE"
kdb_assert_grep "$spm_pm4" 'CP_PERFMON_CNTL = 0x00000011' "spm CP_PERFMON_CNTL start"
kdb_assert_grep "$spm_pm4" 'CP_PERFMON_CNTL = 0x00000020' "spm CP_PERFMON_CNTL stop"
kdb_assert_grep "$spm_pm4" 'RLC_SPM_PERFMON_RING_SIZE = 0x00000000' "spm RING_SIZE=0"
if echo "$spm_pm4" | grep -q 'RLC_SPM_MC_CNTL\|0x3b1c4'; then
    echo "FAIL: user PM4 must never write kernel-owned RLC_SPM_MC_CNTL" >&2
    exit 1
fi
# Verify teardown order in SPM: SPM_START (0x11) < SPM_STOP (0x20) < RING_SIZE=0 < CLK_CNTL=0
l_start="$(echo "$spm_pm4" | grep -n 'CP_PERFMON_CNTL = 0x00000011' | head -n1 | cut -d: -f1)"
l_stop="$(echo "$spm_pm4" | grep -n 'CP_PERFMON_CNTL = 0x00000020' | head -n1 | cut -d: -f1)"
l_rzero="$(echo "$spm_pm4" | grep -n 'RLC_SPM_PERFMON_RING_SIZE = 0x00000000' | head -n1 | cut -d: -f1)"
l_clk0="$(echo "$spm_pm4" | grep -n 'RLC_PERFMON_CLK_CNTL = 0x00000000' | head -n1 | cut -d: -f1)"
test "$l_start" -lt "$l_stop" && test "$l_stop" -lt "$l_rzero" && test "$l_rzero" -lt "$l_clk0"

# SQTT: BUF0_SIZE (0x2341) before BUF0_BASE (0x2340), CTRL=ON (0x80422f41),
#       then teardown: THREAD_TRACE_FINISH -> WAIT_REG_MEM(NE, FINISH_DONE=0x00fff000) -> CTRL=OFF -> WAIT_REG_MEM(EQ, BUSY=0x02000000)
l_bsize="$(echo "$sqtt_pm4" | grep -n 'DST_LO@w3\[31:0\]=0x2341' | head -n1 | cut -d: -f1)"
l_bbase="$(echo "$sqtt_pm4" | grep -n 'DST_LO@w3\[31:0\]=0x2340' | head -n1 | cut -d: -f1)"
l_fin="$(echo "$sqtt_pm4" | grep -n 'THREAD_TRACE_FINISH' | head -n1 | cut -d: -f1)"
l_wfin="$(echo "$sqtt_pm4" | grep -n 'c0053c00 00000004 00002348 00000000 00000000 00fff000' | head -n1 | cut -d: -f1)"
l_coff="$(echo "$sqtt_pm4" | grep -n 'SRC_LO@w1\[31:0\]=0x80422f40' | head -n1 | cut -d: -f1)"
l_wbusy="$(echo "$sqtt_pm4" | grep -n 'c0053c00 00000003 00002348 00000000 00000000 02000000' | head -n1 | cut -d: -f1)"
test "$l_bsize" -lt "$l_bbase"
test "$l_fin" -lt "$l_wfin" && test "$l_wfin" -lt "$l_coff" && test "$l_coff" -lt "$l_wbusy"

# Emergency teardown stops both SPM and SQTT and waits BUSY==0
kdb_assert_grep "$td_pm4" 'CP_PERFMON_CNTL = 0x00000020' "teardown CP_PERFMON_CNTL stop"
kdb_assert_grep "$td_pm4" 'CP_PERFMON_CNTL = 0x00000000' "teardown CP_PERFMON_CNTL reset"
kdb_assert_grep "$td_pm4" 'RLC_SPM_PERFMON_RING_SIZE = 0x00000000' "teardown RING_SIZE=0"
kdb_assert_grep "$td_pm4" 'THREAD_TRACE_FINISH' "teardown THREAD_TRACE_FINISH"
kdb_assert_grep "$td_pm4" 'c0053c00 00000003 00002348 00000000 00000000 02000000' "teardown BUSY==0"
kdb_assert_grep "$td_pm4" 'RLC_PERFMON_CLK_CNTL = 0x00000000' "teardown CLK_CNTL=0"
echo "PASS: KHD-decoded SPM, SQTT & emergency teardown PM4 sequences match Mesa GFX10.3"

echo "=== [8/9] Offline fail-closed guard unit tests (mocked sysfs + VMID + ACK) ==="
MSYS="$SCRATCH/mock_sysfs"
mkdir -p "$MSYS/renderD128" "$MSYS/renderD129" \
         "$MSYS/card1" "$MSYS/card1-DP-3" "$MSYS/card1-HDMI-A-1" \
         "$MSYS/card0" "$MSYS/card0-DP-4" "$MSYS/card0-Writeback-2"
ln -s ../../../0000:03:00.0 "$MSYS/renderD128/device"
ln -s ../../../0000:03:00.0 "$MSYS/card1/device"
printf 'connected\n'    > "$MSYS/card1-DP-3/status"
printf 'disconnected\n' > "$MSYS/card1-HDMI-A-1/status"
ln -s ../../../0000:12:00.0 "$MSYS/renderD129/device"
ln -s ../../../0000:12:00.0 "$MSYS/card0/device"
printf 'disconnected\n' > "$MSYS/card0-DP-4/status"
printf 'unknown\n'      > "$MSYS/card0-Writeback-2/status"

# 1. Missing ACK -> refused
out="$(env -u KDB_GPU_PROFILING_ACK "$SCRATCH/defogger-gpuperf" test-guards "$MSYS" /dev/dri/renderD129 1 5 5 || true)"
kdb_assert_grep "$out" 'KDB_GPU_PROFILING_ACK=issue-4-fixed' "guard 1 missing ACK"

# 2. Wrong ACK -> refused
out="$(KDB_GPU_PROFILING_ACK=wrong "$SCRATCH/defogger-gpuperf" test-guards "$MSYS" /dev/dri/renderD129 1 5 5 || true)"
kdb_assert_grep "$out" 'KDB_GPU_PROFILING_ACK=issue-4-fixed' "guard 2 wrong ACK"

# 3. VMID not reserved -> refused
out="$(KDB_GPU_PROFILING_ACK=issue-4-fixed "$SCRATCH/defogger-gpuperf" test-guards "$MSYS" /dev/dri/renderD129 0 5 5 || true)"
kdb_assert_grep "$out" 'AMDGPU_VM_OP_RESERVE_VMID' "guard 3 VMID not reserved"

# 4. VMID reserved on DIFFERENT fd/VM (vmid_fd=3 != drm_fd=5) -> refused
out="$(KDB_GPU_PROFILING_ACK=issue-4-fixed "$SCRATCH/defogger-gpuperf" test-guards "$MSYS" /dev/dri/renderD129 1 3 5 || true)"
kdb_assert_grep "$out" 'AMDGPU_VM_OP_RESERVE_VMID' "guard 4 VMID wrong fd"

# 5. Display GPU (renderD128 -> card1 -> card1-DP-3 connected) -> refused
out="$(KDB_GPU_PROFILING_ACK=issue-4-fixed "$SCRATCH/defogger-gpuperf" test-guards "$MSYS" /dev/dri/renderD128 1 5 5 || true)"
kdb_assert_grep "$out" 'driving a connected display' "guard 5 display GPU refused"

# 6. Missing sysfs -> fail-closed
out="$(KDB_GPU_PROFILING_ACK=issue-4-fixed "$SCRATCH/defogger-gpuperf" test-guards "$SCRATCH/no_such_sysfs" /dev/dri/renderD129 1 5 5 || true)"
kdb_assert_grep "$out" 'fail-closed' "guard 6 missing sysfs"

# 7. Non-display GPU (renderD129 -> card0 -> all disconnected/unknown) + VMID on same fd + ACK -> PASS
out="$(KDB_GPU_PROFILING_ACK=issue-4-fixed "$SCRATCH/defogger-gpuperf" test-guards "$MSYS" /dev/dri/renderD129 1 5 5)"
kdb_assert_grep "$out" 'GUARD_OK' "guard 7 non-display GPU allowed"

# 8. Pre-open CLI guard: bench --spm and --sqtt refuse immediately without ACK (never opens /dev/dri/*)
out="$(env -u KDB_GPU_PROFILING_ACK "$SCRATCH/defogger-gpuperf" bench --dev /dev/dri/renderD129 --spm || true)"
kdb_assert_grep "$out" 'KDB_GPU_PROFILING_ACK=issue-4-fixed' "guard 8a bench --spm"
out="$(env -u KDB_GPU_PROFILING_ACK "$SCRATCH/defogger-gpuperf" bench --dev /dev/dri/renderD129 --sqtt || true)"
kdb_assert_grep "$out" 'KDB_GPU_PROFILING_ACK=issue-4-fixed' "guard 8b bench --sqtt"
echo "PASS: all 8 fail-closed SPM/SQTT guard unit tests passed (mocked sysfs, VMID, ACK)"

echo "=== [9/9] Offline deterministic RGP (.rgp) SQTT v1.6 export & structural validation ==="
rgp_a_out="$(nice -n 10 "$SCRATCH/defogger-gpuperf" export-rgp \
    tests/defogger/fixtures/gpuperf/sqtt_gfx1032_alu.bin \
    --spm tests/defogger/fixtures/gpuperf/spm_gfx1032_alu.bin \
    --asic gfx1032 -o "$SCRATCH/off_a.rgp" 2>&1)"
kdb_assert_grep "$rgp_a_out" 'RGP_EXPORT_OK' "RGP export off_a"
rgp_b_out="$(nice -n 10 "$SCRATCH/defogger-gpuperf" export-rgp \
    tests/defogger/fixtures/gpuperf/sqtt_gfx1032_alu.bin \
    --spm tests/defogger/fixtures/gpuperf/spm_gfx1032_alu.bin \
    --asic gfx1032 -o "$SCRATCH/off_b.rgp" 2>&1)"
kdb_assert_grep "$rgp_b_out" 'RGP_EXPORT_OK' "RGP export off_b"
cmp "$SCRATCH/off_a.rgp" "$SCRATCH/off_b.rgp"
python3 tests/defogger/fixtures/gpuperf/validate_rgp.py "$SCRATCH/off_a.rgp" --expect-spm

# Also validate SQTT-only (no SPM) export for gfx1036 preset and Defogger CLI export-rgp
rgp_mem_out="$(nice -n 10 "$SCRATCH/defogger-gpuperf" export-rgp \
    tests/defogger/fixtures/gpuperf/sqtt_gfx1032_mem.bin \
    --asic gfx1036 -o "$SCRATCH/off_mem.rgp" 2>&1)"
kdb_assert_grep "$rgp_mem_out" 'RGP_EXPORT_OK' "RGP export off_mem"
python3 tests/defogger/fixtures/gpuperf/validate_rgp.py "$SCRATCH/off_mem.rgp"
if [ -x "$DEFOGGER" ]; then
    rgp_cli_out="$(printf 'gpu perf export-rgp tests/defogger/fixtures/gpuperf/sqtt_gfx1032_alu.bin -o %s/cli.rgp\nquit\n' "$SCRATCH" \
        | nice -n 10 "$DEFOGGER" 2>&1 || true)"
    kdb_assert_grep "$rgp_cli_out" 'exported RGP trace' "Defogger CLI gpu perf export-rgp"
    test -s "$SCRATCH/cli.rgp"
fi
echo "PASS: RGP (.rgp) offline export deterministic & structurally valid (all 11 chunks + PAL ELF64 MsgPack)"

if [ "${DEFOGGER_GPU_LIVE:-0}" = "1" ]; then
    echo "=== [LIVE] Fail-closed GPU guard + journal fault baseline ==="
    for s in 1 2; do
        bad="$(ps -eo pid,stat,wchan:24,comm | awk '$2 ~ /D/ && ($3 ~ /kfd|amdgpu|drm/ || $4 ~ /kfd|amdgpu|kdb|defogger/)' || true)"
        if [ -n "$bad" ]; then
            echo "FAIL: GPU D-state guard triggered: $bad" >&2
            exit 1
        fi
        [ "$s" -eq 1 ] && sleep 1
    done

    FAULTS_BEFORE="$(journalctl -k -b --no-pager | grep -cE 'page fault|ring .* timeout|GPU reset|VRAM is lost' || true)"

    flock -w 600 /tmp/kdb-gpu.lock timeout 45s nice -n 10 bash -c "
        set -euo pipefail
        B='$SCRATCH/defogger-gpuperf'
        aud=\"\$(\$B audit)\"
        echo \"\$aud\"
        echo \"\$aud\" | grep -q 'kfd_profiler_pmc(gpu_id=57311) errno=1'
        echo \"\$aud\" | grep -q 'kfd_profiler_pmc(gpu_id=6471) errno=1'

        # Live SPM/SQTT runs ONLY on non-display iGPU (renderD129) with explicit ACK
        dev=/dev/dri/renderD129
        echo \"--- Live ALU vs MEM on \$dev (non-display iGPU) ---\"
        alu_out=\"\$(KDB_GPU_PROFILING_ACK=issue-4-fixed \$B bench --dev \$dev --mode alu --sqtt --spm --pstate standard -o '$SCRATCH/live_alu.ktr' --export-rgp '$SCRATCH/live_alu.rgp')\"
        mem_out=\"\$(KDB_GPU_PROFILING_ACK=issue-4-fixed \$B bench --dev \$dev --mode mem --sqtt --spm --pstate standard -o '$SCRATCH/live_mem.ktr')\"
        echo \"\$alu_out\" | grep -q 'EXACT PER-DISPATCH'
        echo \"\$alu_out\" | grep -q 'attribution:    ALU-BOUND'
        echo \"\$mem_out\" | grep -q 'EXACT PER-DISPATCH'
        echo \"\$mem_out\" | grep -q 'attribution:    MEM-BOUND'
        echo \"PASS: \$dev attributed ALU-BOUND vs MEM-BOUND\"
    "

    FAULTS_AFTER="$(journalctl -k -b --no-pager | grep -cE 'page fault|ring .* timeout|GPU reset|VRAM is lost' || true)"
    if [ "$FAULTS_AFTER" -gt "$FAULTS_BEFORE" ]; then
        echo "FAIL: new GPU faults detected ($FAULTS_BEFORE -> $FAULTS_AFTER)" >&2
        journalctl -k -b --no-pager | grep -E 'page fault|ring .* timeout|GPU reset|VRAM is lost' | tail -n 10 >&2
        exit 1
    fi
    echo "PASS: LIVE GPU tests on iGPU gfx1036 passed with ZERO new kernel faults ($FAULTS_BEFORE -> $FAULTS_AFTER)"
    python3 tests/defogger/fixtures/gpuperf/validate_rgp.py "$SCRATCH/live_alu.rgp" --expect-spm

    # Verify KTR report & deterministic Perfetto protobuf export on live-captured KTR
    rep_out="$(nice -n 10 "$SCRATCH/defogger-gpuperf" report "$SCRATCH/live_alu.ktr")"
    kdb_assert_grep "$rep_out" 'EVT_GPU_COUNTER:    13'
    kdb_assert_grep "$rep_out" 'attribution:    ALU-BOUND'
    nice -n 10 "$SCRATCH/defogger-gpuperf" export "$SCRATCH/live_alu.ktr" -o "$SCRATCH/a.pftrace"
    nice -n 10 "$SCRATCH/defogger-gpuperf" export "$SCRATCH/live_alu.ktr" -o "$SCRATCH/b.pftrace"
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
