#!/usr/bin/env bash
# tests/defogger/test_tui.sh — End-to-end TUI verification: contracts, headless PTY
# golden snapshots, 256-color fallback, resize, mouse, paste, determinism, fuzz,
# and 1e6 (default) / 1e8 (opt-in TUI_BENCH_1E8=1) latency benchmarks (<16 ms p99).
source "$(cd "$(dirname "$0")" && pwd)/common.sh"
export LC_ALL=C.UTF-8

SAPPHIRE="${SAPPHIRE:-./sapphire}"
OUT_DIR="build/defogger/tui_test_$$"
GOLDEN_DIR="tests/defogger/fixtures/ui"
mkdir -p "$OUT_DIR"

cleanup() {
    rm -rf "$OUT_DIR"
}
trap cleanup EXIT

echo "=== [1/5] Contract verification (sapphire advise --target sysv_x64 --contracts) ==="
ADV_OUT="$(nice -n 10 "$SAPPHIRE" advise --target sysv_x64 --contracts tools/defogger/ui/tui_driver.asm 2>&1)"
if echo "$ADV_OUT" | grep -Eq 'UNPROVEN|FAIL|ERROR|VIOLATION'; then
    echo "$ADV_OUT" | grep -E 'UNPROVEN|FAIL|ERROR|VIOLATION'
    echo "[FAIL] advise reported findings or UNPROVEN"
    exit 1
fi
PROVEN_CNT="$(echo "$ADV_OUT" | grep -c 'PROVEN' || true)"
echo "[PASS] sapphire advise: ${PROVEN_CNT} routines PROVEN, 0 findings, 0 UNPROVEN"

echo "=== [2/5] Build defogger-tui, sample_prog (.defogger), amd_pm4.khd ==="
nice -n 10 "$SAPPHIRE" build --target sysv_x64 --prune tools/defogger/ui/tui_driver.asm -o "$OUT_DIR/defogger-tui"
chmod +x "$OUT_DIR/defogger-tui"

nice -n 10 "$SAPPHIRE" build --target sysv_x64 --remap-path "$(pwd)/=" --defogger "$OUT_DIR/sample.defogger" \
    "$GOLDEN_DIR/sample_prog.asm" -o "$OUT_DIR/sample.bin"

# Build a >100-char nested path + wide CJK/emoji source fixture for path-elision & wcwidth tests
LONG_SUBDIR="$OUT_DIR/deeply/nested/alpha/beta/gamma/delta/epsilon/zeta/eta/theta/dir"
mkdir -p "$LONG_SUBDIR"
LONG_SRC="$LONG_SUBDIR/file.asm"
cp "$GOLDEN_DIR/sample_prog.asm" "$LONG_SRC"
sed -i '14s|$| // 日本語 🔥🚀|' "$LONG_SRC"
nice -n 10 "$SAPPHIRE" build --target sysv_x64 --remap-path "$(pwd)/=" --defogger "$OUT_DIR/long.defogger" \
    "$LONG_SRC" -o "$OUT_DIR/long.bin"

nice -n 10 "$SAPPHIRE" build tools/defogger/descriptions/amd_pm4.asm -o "$OUT_DIR/amd_pm4.khd"

echo "=== [3/5] Generate deterministic 4096-event KTR+KIDX for PTY golden/fuzz tests ==="
nice -n 10 "$OUT_DIR/defogger-tui" --gen-ktr "$OUT_DIR/scale.ktr" "$OUT_DIR/scale.kidx" 4096

echo "=== [4/5] Headless PTY tests (golden snapshots, 256-color, resize, mouse, paste, determinism, fuzz) ==="
UPDATE_FLAG=""
if [ "${TUI_UPDATE_GOLDEN:-0}" = "1" ]; then
    UPDATE_FLAG="--update-golden"
fi
nice -n 10 python3 -B "$GOLDEN_DIR/pty_harness.py" \
    "$OUT_DIR/defogger-tui" \
    "$OUT_DIR/scale.ktr" \
    "$OUT_DIR/scale.kidx" \
    "$OUT_DIR/sample.defogger" \
    "$OUT_DIR/sample.bin" \
    "$GOLDEN_DIR/sample_prog.asm" \
    "$OUT_DIR/amd_pm4.khd" \
    "$GOLDEN_DIR" \
    --long-defogger "$OUT_DIR/long.defogger" \
    --long-code "$OUT_DIR/long.bin" \
    --long-src "$LONG_SRC" \
    $UPDATE_FLAG

echo "=== [5/5] Performance benchmark on 1e6-event KTR (budget: <16 ms p99) ==="
BENCH_EVENTS=1000000
if [ "${TUI_BENCH_1E8:-0}" = "1" ]; then
    BENCH_EVENTS=100000000
fi
nice -n 10 "$OUT_DIR/defogger-tui" --gen-ktr "$OUT_DIR/bench.ktr" "$OUT_DIR/bench.kidx" "$BENCH_EVENTS"
BENCH_OUT="$(nice -n 10 "$OUT_DIR/defogger-tui" \
    --ktr "$OUT_DIR/bench.ktr" \
    --kidx "$OUT_DIR/bench.kidx" \
    --defogger "$OUT_DIR/sample.defogger" \
    --code "$OUT_DIR/sample.bin" \
    --src "$GOLDEN_DIR/sample_prog.asm" \
    --khd "$OUT_DIR/amd_pm4.khd" \
    --bench)"
echo "$BENCH_OUT"

# Enforce <16000 us (16 ms) p99 budget on every view and navigation operation
echo "$BENCH_OUT" | awk '
/p99_us=/ {
    for (i = 1; i <= NF; i++) {
        if ($i ~ /^p99_us=/) {
            v = substr($i, 8) + 0
            if (v >= 16000) {
                print "[FAIL] Latency budget exceeded (>=16000 us): " $0 > "/dev/stderr"
                exit 1
            }
        }
    }
}
'
echo "[PASS] All views & navigation ops strictly <16 ms p99 on ${BENCH_EVENTS}-event KTR!"
