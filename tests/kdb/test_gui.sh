#!/usr/bin/env bash
# tests/kdb/test_gui.sh — End-to-end kdbgui verification:
#   1. Strict contract verification (kyogre advise --strict --contracts)
#   2. Build kdbgui + offline fixtures (.kdbg, .khd, deterministic KTR+KIDX)
#   3. Isolated headless Wayland sandbox (offscreen + pixman CPU renderer):
#      - Layouts 1, 2, 3 golden PNG exact comparison
#      - Keyboard (2, 3, 1, +, l, :seq) & pointer (click, scroll) interaction
#      - Resize (960x600 -> 1120x680 -> 800x540) + golden PNG + zero SHM buffer leak check
#      - HiDPI scale=2 automatic compositor scale detection + 1600x1000 golden PNG
#      - Deterministic rendering across two independent runs (bit-for-bit identical pixels)
#   4. 1920x1080 CPU rasterization benchmark on 1e6 (default) / 1e8 (GUI_BENCH_1E8=1) events (<8 ms p99)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
OUT_DIR="$ROOT/build/kdb/gui_test_$$"
GOLDEN_DIR="$ROOT/tests/kdb/fixtures/gui"
UI_FIXTURE_DIR="$ROOT/tests/kdb/fixtures/ui"
CMP="$GOLDEN_DIR/compare_png.py"
SB_MAIN="kdbgui-main-$$"
SB_HIDPI="kdbgui-hidpi-$$"
SB_DET="kdbgui-det-$$"

mkdir -p "$OUT_DIR" "$GOLDEN_DIR"

cleanup() {
    offscreen -n "$SB_MAIN" stop >/dev/null 2>&1 || true
    offscreen -n "$SB_HIDPI" stop >/dev/null 2>&1 || true
    offscreen -n "$SB_DET" stop >/dev/null 2>&1 || true
    rm -rf "$OUT_DIR"
}
trap cleanup EXIT

check_or_update_golden() {
    local got="$1"
    local gold="$2"
    if [ "${GUI_UPDATE_GOLDEN:-0}" = "1" ]; then
        cp "$got" "$gold"
        echo "[GOLDEN UPDATED] $gold"
    else
        python3 -B "$CMP" eq "$got" "$gold" 0
    fi
}

echo "=== [1/6] Strict contract verification (kyogre advise --strict --contracts) ==="
ADV_OUT="$(nice -n 10 "$KYOGRE" advise --strict --contracts --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/kdb/ui/kdbgui.asm" 2>&1)"
SUMMARY="$(printf '%s\n' "$ADV_OUT" | grep '^# advise summary:' | tail -n 1 || true)"
if [ -z "$SUMMARY" ] || printf '%s\n' "$ADV_OUT" | grep -Eq '^\[(VIOLATED|UNPROVEN)\]'; then
    printf '%s\n' "$ADV_OUT" | grep -E '^\[(VIOLATED|UNPROVEN)\]|^tools/' | head -n 20
    echo "[FAIL] kyogre advise failed"
    exit 1
fi
echo "[PASS] $SUMMARY"

echo "=== [2/6] Build kdbgui and deterministic offline fixtures ==="
nice -n 10 "$KYOGRE" as --abi sysv_x64 --gc -I "$ROOT" "$ROOT/tools/kdb/ui/kdbgui.asm" -o "$OUT_DIR/kdbgui"
chmod +x "$OUT_DIR/kdbgui"

nice -n 10 "$KYOGRE" as --abi sysv_x64 --raw --path-prefix-map "$ROOT/=" --kdbg "$OUT_DIR/sample.kdbg" \
    "$UI_FIXTURE_DIR/sample_prog.asm" -o "$OUT_DIR/sample.bin"
nice -n 10 "$KYOGRE" as --raw -I "$ROOT" "$ROOT/tools/kdb/descriptions/amd_pm4.asm" -o "$OUT_DIR/amd_pm4.khd"
nice -n 10 "$OUT_DIR/kdbgui" --gen-ktr "$OUT_DIR/small.ktr" "$OUT_DIR/small.kidx" 4096

COMMON_ARGS=(
    --ktr "$OUT_DIR/small.ktr"
    --kidx "$OUT_DIR/small.kidx"
    --kdbg "$OUT_DIR/sample.kdbg"
    --code "$OUT_DIR/sample.bin"
    --src "$UI_FIXTURE_DIR/sample_prog.asm"
    --khd "$OUT_DIR/amd_pm4.khd"
)

echo "=== [3/6] Headless Wayland sandbox: Layouts 1-3, input, resize & zero SHM leak ==="
OFFSCREEN_RENDERER=pixman offscreen -n "$SB_MAIN" start --size 1280x720 --scale 1 >/dev/null
read -r PID WIN_ID < <(offscreen -n "$SB_MAIN" run -W -t 10 -- \
    "$OUT_DIR/kdbgui" "${COMMON_ARGS[@]}" --width 1280 --height 720 --app-id kdbgui)
sleep 0.25

REAL_PID="$(offscreen -n "$SB_MAIN" windows | awk '/kdbgui/{print $2; exit}')"
if [ -z "$REAL_PID" ] || [ ! -d "/proc/$REAL_PID" ]; then
    echo "[FAIL] Could not locate live kdbgui PID in sandbox"
    exit 1
fi

# Capture Layout 1 (Overview)
offscreen -n "$SB_MAIN" screenshot -w app:kdbgui -o "$OUT_DIR/layout1.png" >/dev/null
python3 -B "$CMP" dims "$OUT_DIR/layout1.png" 1280 720
check_or_update_golden "$OUT_DIR/layout1.png" "$GOLDEN_DIR/golden_layout1.png"

# Helper: send key via wtype with 50ms post-init settle so headless sway's
# transient virtual-keyboard wl_seat.capabilities -> get_keyboard round-trip always completes first.
send_key() {
    local sb="$1"
    shift
    offscreen -n "$sb" focus -w app:kdbgui >/dev/null 2>&1 || true
    offscreen -n "$sb" exec -- wtype -s 50 "$@"
}

# Switch to Layout 2 (Perf + Counters + Contract)
send_key "$SB_MAIN" -k 2
sleep 0.25
offscreen -n "$SB_MAIN" screenshot -w app:kdbgui -o "$OUT_DIR/layout2.png" >/dev/null
check_or_update_golden "$OUT_DIR/layout2.png" "$GOLDEN_DIR/golden_layout2.png"

# Switch to Layout 3 (Memory + Packet Inspector tree)
send_key "$SB_MAIN" -k 3
sleep 0.25
offscreen -n "$SB_MAIN" screenshot -w app:kdbgui -o "$OUT_DIR/layout3.png" >/dev/null
check_or_update_golden "$OUT_DIR/layout3.png" "$GOLDEN_DIR/golden_layout3.png"

# Return to Layout 1, test pointer click on Timeline + scroll + zoom/pan keys
send_key "$SB_MAIN" -k 1
sleep 0.2
offscreen -n "$SB_MAIN" click -w app:kdbgui 320 480
sleep 0.15
offscreen -n "$SB_MAIN" scroll -w app:kdbgui down 2
sleep 0.15
send_key "$SB_MAIN" -k plus -k l
sleep 0.2
offscreen -n "$SB_MAIN" screenshot -w app:kdbgui -o "$OUT_DIR/after_nav.png" >/dev/null
python3 -B "$CMP" neq "$OUT_DIR/after_nav.png" "$OUT_DIR/layout1.png"

# Measure FDs and SHM memfd mappings BEFORE resizes
FD_BEFORE="$(ls -1 "/proc/$REAL_PID/fd" | wc -l)"
SHM_BEFORE="$(grep -c 'memfd:kdbgui-shm' "/proc/$REAL_PID/maps" || true)"

# Perform 3 resizes via sway IPC
offscreen -n "$SB_MAIN" msg -w app:kdbgui resize set 960 600 >/dev/null
sleep 0.2
offscreen -n "$SB_MAIN" msg -w app:kdbgui resize set 1120 680 >/dev/null
sleep 0.2
offscreen -n "$SB_MAIN" msg -w app:kdbgui resize set 800 540 >/dev/null
sleep 0.25

offscreen -n "$SB_MAIN" screenshot -w app:kdbgui -o "$OUT_DIR/resized.png" >/dev/null
python3 -B "$CMP" dims "$OUT_DIR/resized.png" 800 540

# Measure FDs and SHM memfd mappings AFTER 3 resizes (must be zero leaks!)
FD_AFTER="$(ls -1 "/proc/$REAL_PID/fd" | wc -l)"
SHM_AFTER="$(grep -c 'memfd:kdbgui-shm' "/proc/$REAL_PID/maps" || true)"
if [ "$FD_AFTER" -gt "$FD_BEFORE" ]; then
    echo "[FAIL] FD leak detected across resizes: before=$FD_BEFORE after=$FD_AFTER"
    exit 1
fi
if [ "$SHM_AFTER" -gt 1 ]; then
    echo "[FAIL] SHM buffer leak detected across resizes: live memfd mappings=$SHM_AFTER (expected 1)"
    exit 1
fi
echo "[PASS] Zero SHM/FD leaks across 3 resizes (fds: $FD_BEFORE -> $FD_AFTER, live shm maps: $SHM_BEFORE -> $SHM_AFTER)"

# Clean quit via keyboard 'q'
send_key "$SB_MAIN" -k q
sleep 0.25
if offscreen -n "$SB_MAIN" ps | grep -q "running"; then
    echo "[FAIL] kdbgui did not exit cleanly on 'q'"
    exit 1
fi
echo "[PASS] Clean exit on 'q'"
offscreen -n "$SB_MAIN" stop >/dev/null

echo "=== [4/6] HiDPI scale=2 automatic detection & crisp 2x rendering ==="
OFFSCREEN_RENDERER=pixman offscreen -n "$SB_HIDPI" start --size 1600x1000 --scale 2 >/dev/null
read -r HPID HWIN < <(offscreen -n "$SB_HIDPI" run -W -t 10 -- \
    "$OUT_DIR/kdbgui" "${COMMON_ARGS[@]}" --width 800 --height 500 --app-id kdbgui-hidpi)
sleep 0.3
offscreen -n "$SB_HIDPI" screenshot -w app:kdbgui-hidpi --crop -o "$OUT_DIR/hidpi2x.png" >/dev/null
python3 -B "$CMP" dims "$OUT_DIR/hidpi2x.png" 1600 1000
check_or_update_golden "$OUT_DIR/hidpi2x.png" "$GOLDEN_DIR/golden_hidpi_2x.png"
offscreen -n "$SB_HIDPI" key -w app:kdbgui-hidpi q
sleep 0.2
offscreen -n "$SB_HIDPI" stop >/dev/null

echo "=== [5/6] Deterministic rendering across independent runs ==="
OFFSCREEN_RENDERER=pixman offscreen -n "$SB_DET" start --size 1280x720 --scale 1 >/dev/null
read -r DPID DWIN < <(offscreen -n "$SB_DET" run -W -t 10 -- \
    "$OUT_DIR/kdbgui" "${COMMON_ARGS[@]}" --width 1280 --height 720 --app-id kdbgui-det)
sleep 0.25
offscreen -n "$SB_DET" screenshot -w app:kdbgui-det -o "$OUT_DIR/det_layout1.png" >/dev/null
python3 -B "$CMP" eq "$OUT_DIR/det_layout1.png" "$OUT_DIR/layout1.png" 0
offscreen -n "$SB_DET" key -w app:kdbgui-det q
sleep 0.2
offscreen -n "$SB_DET" stop >/dev/null

echo "=== [6/6] 1920x1080 CPU rasterization benchmark (budget: <8000 us = 8 ms p99) ==="
BENCH_EVENTS=1000000
if [ "${GUI_BENCH_1E8:-0}" = "1" ]; then
    BENCH_EVENTS=100000000
fi
nice -n 10 "$OUT_DIR/kdbgui" --gen-ktr "$OUT_DIR/bench.ktr" "$OUT_DIR/bench.kidx" "$BENCH_EVENTS"
BENCH_OUT="$(nice -n 10 "$OUT_DIR/kdbgui" \
    --ktr "$OUT_DIR/bench.ktr" \
    --kidx "$OUT_DIR/bench.kidx" \
    --kdbg "$OUT_DIR/sample.kdbg" \
    --code "$OUT_DIR/sample.bin" \
    --src "$UI_FIXTURE_DIR/sample_prog.asm" \
    --khd "$OUT_DIR/amd_pm4.khd" \
    --bench)"
echo "$BENCH_OUT"

echo "$BENCH_OUT" | awk '
/p99_us=/ {
    for (i = 1; i <= NF; i++) {
        if ($i ~ /^p99_us=/) {
            v = substr($i, 8) + 0
            if (v >= 8000) {
                print "[FAIL] Latency budget exceeded (>=8000 us): " $0 > "/dev/stderr"
                exit 1
            }
        }
    }
}
'
echo "[PASS] ALL kdbgui tests passed (contracts, golden PNGs, input, resize, zero SHM leaks, HiDPI 2x, determinism, <8 ms p99 @ 1920x1080 on ${BENCH_EVENTS} events)!"
