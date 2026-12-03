#!/usr/bin/env bash
# tests/defogger/test_diff.sh — Differential Debugging Test Suite (x86-64 vs AArch64 + RDNA2 vs RDNA3)
# 100% offline / headless QEMU user-mode only; never touches /dev/dri or display.
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
SCRATCH="$ROOT/build/defogger/test_diff_$$"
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

if [ ! -x "$KYOGRE" ]; then
    echo "ERROR: kyogre assembler not found at $KYOGRE" >&2
    exit 1
fi

record_a64() {
    local bin="$1"
    local out_ktr="$2"
    local port="$3"
    nice -n 10 timeout 20 qemu-aarch64 -g "$port" "$bin" </dev/null >/dev/null 2>&1 &
    local qpid=$!
    QEMU_PIDS+=("$qpid")
    kdb_wait_for_listen "$port" "$qpid"
    local rec_out
    if ! rec_out="$(nice -n 10 timeout 15 "$SCRATCH/defogger-diff" record-a64 "$port" "$out_ktr" 5000 2>&1)"; then
        echo "FAIL: defogger-diff record-a64 on port $port failed: $rec_out" >&2
        exit 1
    fi
    wait "$qpid" 2>/dev/null || true
}

echo "==> [1/5] Contract verification on tools/defogger/diff/ modules..."
ADV_OUT="$(nice -n 10 "$KYOGRE" advise --arch x86 --abi sysv_x64 --contracts -I "$ROOT" "$ROOT/tools/defogger/diff/diff_driver.asm" 2>&1)"
if echo "$ADV_OUT" | grep -F 'tools/defogger/diff/' | grep -v '\.\./' | grep -qE '\[VIOLATED\]|\[UNPROVEN\]|\[contract-violation\]|\[contract-unproven\]'; then
    echo "$ADV_OUT" | grep -F 'tools/defogger/diff/' | grep -v '\.\./' >&2
    echo "ERROR: contract violation or UNPROVEN in tools/defogger/diff/" >&2
    exit 1
fi
echo "[PASS] 0 contract violations, 0 UNPROVEN in tools/defogger/diff/"

echo "==> [2/5] Assembling defogger-diff, amd_pm4.khd, and diff fixtures..."
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/diff/diff_driver.asm" -o "$SCRATCH/defogger-diff"
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 --raw -I "$ROOT" "$ROOT/tools/defogger/descriptions/amd_pm4.asm" -o "$SCRATCH/amd_pm4.khd"
nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tests/defogger/fixtures/diff/gen_gpu_diff.asm" -o "$SCRATCH/gen_gpu_diff"
chmod +x "$SCRATCH/defogger-diff" "$SCRATCH/gen_gpu_diff"

for name in algo_portable algo_bug algo_transient algo_deep_bug algo_simd_bug; do
    nice -n 10 "$KYOGRE" as --arch x86 --abi sysv_x64 -I "$ROOT" \
        --defogger "$SCRATCH/${name}_x64.defogger" \
        "$ROOT/tests/defogger/fixtures/diff/${name}.asm" -o "$SCRATCH/${name}_x64"
    nice -n 10 "$KYOGRE" as --arch aarch64 --abi aapcs64 -I "$ROOT" \
        --defogger "$SCRATCH/${name}_a64.defogger" \
        "$ROOT/tests/defogger/fixtures/diff/${name}.asm" -o "$SCRATCH/${name}_a64"
    chmod +x "$SCRATCH/${name}_x64" "$SCRATCH/${name}_a64"
done
echo "[PASS] assembled x86-64 and AArch64 binaries + .defogger sidecars"

echo "==> [3/5] Recording x86-64 (ptrace) and AArch64 (qemu-aarch64 -g RSP) KTR traces..."
read -r -a PORTS <<< "$(kdb_alloc_ports 6)"
nice -n 10 "$SCRATCH/defogger-diff" record-x64 "$SCRATCH/portable_x64.ktr" "$SCRATCH/algo_portable_x64" >/dev/null
record_a64 "$SCRATCH/algo_portable_a64" "$SCRATCH/portable_a64.ktr" "${PORTS[0]}"

nice -n 10 "$SCRATCH/defogger-diff" record-x64 "$SCRATCH/bug_x64.ktr" "$SCRATCH/algo_bug_x64" >/dev/null
record_a64 "$SCRATCH/algo_bug_a64" "$SCRATCH/bug_a64.ktr" "${PORTS[1]}"

nice -n 10 "$SCRATCH/defogger-diff" record-x64 "$SCRATCH/trans_x64.ktr" "$SCRATCH/algo_transient_x64" >/dev/null
record_a64 "$SCRATCH/algo_transient_a64" "$SCRATCH/trans_a64.ktr" "${PORTS[2]}"

nice -n 10 "$SCRATCH/defogger-diff" record-x64 "$SCRATCH/deep_x64.ktr" "$SCRATCH/algo_deep_bug_x64" >/dev/null
record_a64 "$SCRATCH/algo_deep_bug_a64" "$SCRATCH/deep_a64.ktr" "${PORTS[3]}"

nice -n 10 "$SCRATCH/defogger-diff" record-x64 "$SCRATCH/simd_x64.ktr" "$SCRATCH/algo_simd_bug_x64" >/dev/null
record_a64 "$SCRATCH/algo_simd_bug_a64" "$SCRATCH/simd_a64.ktr" "${PORTS[4]}"
echo "[PASS] recorded all 10 KTR traces (5 x86-64 + 5 AArch64)"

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

echo "==> [4/5] Running x86-64 vs AArch64 differential tests..."
run_expect "x86-64 vs AArch64 identical algorithm" 0 "\[NO_DIVERGENCE\].*diverged=0" \
    "$SCRATCH/defogger-diff" trace \
    "$SCRATCH/algo_portable_x64.defogger" "$SCRATCH/portable_x64.ktr" \
    "$SCRATCH/algo_portable_a64.defogger" "$SCRATCH/portable_a64.ktr"

run_expect "x86-64 vs AArch64 injected bug in step_mul (root cause line 105)" 1 "\[FIRST_DIVERGENCE\] sym=step_mul.*val_a=0x000000000000002d val_b=0x000000000000002e.*\[ROOT_CAUSE\] sym=step_mul.*line_b=105.*val_a=0x000000000000002d val_b=0x000000000000002e" \
    "$SCRATCH/defogger-diff" trace \
    "$SCRATCH/algo_bug_x64.defogger" "$SCRATCH/bug_x64.ktr" \
    "$SCRATCH/algo_bug_a64.defogger" "$SCRATCH/bug_a64.ktr"

run_expect "x86-64 vs AArch64 deep multi-fn memory-propagated bug -> root cause at fn_init:131" 1 "\[FIRST_DIVERGENCE\] sym=fn_finish.*val_a=0x0000000000000034 val_b=0x0000000000000037.*\[ROOT_CAUSE\] sym=fn_init.*line_b=131.*val_a=0x000000000000000f val_b=0x0000000000000010" \
    "$SCRATCH/defogger-diff" trace \
    "$SCRATCH/algo_deep_bug_x64.defogger" "$SCRATCH/deep_x64.ktr" \
    "$SCRATCH/algo_deep_bug_a64.defogger" "$SCRATCH/deep_a64.ktr"

run_expect "x86-64 vs AArch64 SIMD vector+memory def-use bug -> root cause at simd_pack:113" 1 "\[FIRST_DIVERGENCE\] sym=simd_extract.*val_a=0x000000000000001e val_b=0x0000000000000028.*\[ROOT_CAUSE\] sym=simd_pack.*line_b=113.*val_a=0x000000000000000f val_b=0x0000000000000014" \
    "$SCRATCH/defogger-diff" trace \
    "$SCRATCH/algo_simd_bug_x64.defogger" "$SCRATCH/simd_x64.ktr" \
    "$SCRATCH/algo_simd_bug_a64.defogger" "$SCRATCH/simd_a64.ktr"

# Strip KTR_CHUNK_BLOB (kind 8) from deep_a64.ktr -> verify slice reports [SLICE_INCOMPLETE] (never guesses)
python3 -c '
import struct, sys
data = open(sys.argv[1], "rb").read()
out = bytearray(data[:128])
off = 128
while off + 96 <= len(data):
    magic, hbytes, kind = struct.unpack_from("<IHH", data, off)
    if magic != 0x4352544B: break
    stored = struct.unpack_from("<Q", data, off + 64)[0]
    total = 96 + ((stored + 7) & ~7) + 24
    if kind != 8:
        out.extend(data[off:off+total])
    off += total
open(sys.argv[2], "wb").write(out)
' "$SCRATCH/deep_a64.ktr" "$SCRATCH/deep_a64_nodeltas.ktr"

run_expect "missing memory deltas -> honest [SLICE_INCOMPLETE] (never guesses)" 1 "\[FIRST_DIVERGENCE\] sym=fn_finish.*\[SLICE_INCOMPLETE\] side=2 reason=missing-deltas" \
    "$SCRATCH/defogger-diff" trace \
    "$SCRATCH/algo_deep_bug_x64.defogger" "$SCRATCH/deep_x64.ktr" \
    "$SCRATCH/algo_deep_bug_a64.defogger" "$SCRATCH/deep_a64_nodeltas.ktr"

run_expect "x86-64 vs AArch64 transient divergence + reconvergence" 2 "\[FIRST_DIVERGENCE\] sym=step_mid.*\[RECONVERGED\] sym=step_reconverge" \
    "$SCRATCH/defogger-diff" trace \
    "$SCRATCH/algo_transient_x64.defogger" "$SCRATCH/trans_x64.ktr" \
    "$SCRATCH/algo_transient_a64.defogger" "$SCRATCH/trans_a64.ktr"

echo "==> [5/5] Running RDNA2 vs RDNA3 GPU PM4 packet-stream differential tests..."
nice -n 10 "$SCRATCH/gen_gpu_diff" 1 > "$SCRATCH/r2_clean.bin"
nice -n 10 "$SCRATCH/gen_gpu_diff" 2 > "$SCRATCH/r3_clean.bin"
nice -n 10 "$SCRATCH/gen_gpu_diff" 3 > "$SCRATCH/r2_diff.bin"
nice -n 10 "$SCRATCH/gen_gpu_diff" 4 > "$SCRATCH/r3_diff.bin"

run_expect "RDNA2 vs RDNA3 semantically identical (with NOP padding)" 0 "\[GPU_MATCH\].*diffs=0" \
    "$SCRATCH/defogger-diff" gpu "$SCRATCH/amd_pm4.khd" "$SCRATCH/r2_clean.bin" "$SCRATCH/r3_clean.bin"

run_expect "RDNA2 vs RDNA3 field-level diff (VGPRS + DISPATCH_DIRECT)" 1 "\[GPU_FIELD_DIFF\].*reg=COMPUTE_PGM_RSRC1 field=VGPRS rdna2=00000003 rdna3=00000007.*op=PKT3_DISPATCH_DIRECT word\[0\] rdna2=00000004 rdna3=00000008" \
    "$SCRATCH/defogger-diff" gpu "$SCRATCH/amd_pm4.khd" "$SCRATCH/r2_diff.bin" "$SCRATCH/r3_diff.bin"

if [ "${DEFOGGER_BENCH_1M:-0}" = "1" ]; then
    echo "==> [OPT-IN] Running 1M-step AArch64 RSP tracer benchmark..."
    cat > "$SCRATCH/bench_1m.asm" <<'ASM'
org 0x400000
import "std/abi/elf64.asm" as elf
ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=8)
_start:
    movz x0, 0xa120
    movk x0, 0x0007, lsl 16
.lp:
    subs x0, x0, 1
    b.ne .lp
    movz x0, 0
    movz x8, 93
    svc 0
text_end:
    align 4096
rw_start:
ASM
    nice -n 10 "$KYOGRE" as --arch aarch64 --abi aapcs64 -I "$ROOT" "$SCRATCH/bench_1m.asm" -o "$SCRATCH/bench_1m"
    chmod +x "$SCRATCH/bench_1m"
    nice -n 10 timeout 180 qemu-aarch64 -g "${PORTS[5]}" -cpu max "$SCRATCH/bench_1m" </dev/null >/dev/null 2>&1 &
    QPID_1M=$!
    QEMU_PIDS+=("$QPID_1M")
    kdb_wait_for_listen "${PORTS[5]}" "$QPID_1M"
    python3 -c '
import subprocess, time, sys, re
t0 = time.monotonic()
out = subprocess.check_output(sys.argv[1:], stderr=subprocess.STDOUT, text=True)
dt = time.monotonic() - t0
m = re.search(r"steps=(\d+)", out)
steps = int(m.group(1)) if m else 0
print(f"[BENCH] 1M-step A64 loop: steps={steps} time={dt:.2f}s rate={steps/dt:.1f} steps/s")
' nice -n 10 timeout 180 "$SCRATCH/defogger-diff" record-a64 "${PORTS[5]}" "$SCRATCH/bench_1m.ktr" 1100000
    kill "$QPID_1M" 2>/dev/null || true
    wait "$QPID_1M" 2>/dev/null || true
fi

echo "=== ALL DIFFERENTIAL DEBUGGING TESTS PASSED ==="
