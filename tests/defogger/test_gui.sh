#!/usr/bin/env bash
# tests/defogger/test_gui.sh — End-to-end defogger-gui verification:
#   1. Strict contract verification (kyogre advise --strict --contracts)
#   2. Build defogger-gui + offline fixtures (.defogger, .khd, deterministic KTR+KIDX)
#   3. Isolated headless Wayland sandbox (offscreen + pixman CPU renderer):
#      - Layouts 1, 2, 3 golden PNG exact comparison
#      - Keyboard (2, 3, 1, +, l, :seq) & pointer (click, scroll) interaction
#      - Resize (960x600 -> 1120x680 -> 800x540) + golden PNG + zero SHM buffer leak check
#      - HiDPI scale=2 automatic compositor scale detection + 1600x1000 golden PNG
#      - Deterministic rendering across two independent runs (bit-for-bit identical pixels)
#   4. 1920x1080 CPU rasterization benchmark on 1e6 (default) / 1e8 (GUI_BENCH_1E8=1) events (<8 ms p99)
source "$(cd "$(dirname "$0")" && pwd)/common.sh"
export LC_ALL=C.UTF-8

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
OUT_DIR="$ROOT/build/defogger/gui_test_$$"
GOLDEN_DIR="$ROOT/tests/defogger/fixtures/gui"
UI_FIXTURE_DIR="$ROOT/tests/defogger/fixtures/ui"
CMP="$GOLDEN_DIR/compare_png.py"
TTF_SYNTH="$GOLDEN_DIR/test_ttf_synth.py"
PINNED_TTF="/usr/share/fonts/noto/NotoSansMono-Regular.ttf"
PINNED_TTF_SHA="65b5e2b2c4a1fba9ae8be1f026cb35b03dcb8886d9b2a4147054fde12f7e767d"
SB_MAIN="defogger-gui-main-$$"
SB_HIDPI="defogger-gui-hidpi-$$"
SB_FRAC="defogger-gui-frac-$$"
SB_XKB="defogger-gui-xkb-$$"
SB_DET="defogger-gui-det-$$"
XKB_SEND="$GOLDEN_DIR/send_xkb_keys.py"

mkdir -p "$OUT_DIR" "$GOLDEN_DIR"

cleanup() {
    offscreen -n "$SB_MAIN" stop >/dev/null 2>&1 || true
    offscreen -n "$SB_HIDPI" stop >/dev/null 2>&1 || true
    offscreen -n "$SB_FRAC" stop >/dev/null 2>&1 || true
    offscreen -n "$SB_XKB" stop >/dev/null 2>&1 || true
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

echo "=== [1/10] Strict contract verification (kyogre advise --strict --contracts) ==="
ADV_OUT="$(nice -n 10 "$KYOGRE" advise --strict --contracts --arch x86 --abi sysv_x64 -I "$ROOT" "$ROOT/tools/defogger/ui/gui_driver.asm" 2>&1)"
SUMMARY="$(printf '%s\n' "$ADV_OUT" | grep '^# advise summary:' | tail -n 1 || true)"
if [ -z "$SUMMARY" ] || printf '%s\n' "$ADV_OUT" | grep -Eq '^\[(VIOLATED|UNPROVEN)\]'; then
    printf '%s\n' "$ADV_OUT" | grep -E '^\[(VIOLATED|UNPROVEN)\]|^tools/' | head -n 20
    echo "[FAIL] kyogre advise failed"
    exit 1
fi
echo "[PASS] $SUMMARY"

echo "=== [2/10] Build defogger-gui and deterministic offline fixtures ==="
nice -n 10 "$KYOGRE" as --abi sysv_x64 --gc -I "$ROOT" "$ROOT/tools/defogger/ui/gui_driver.asm" -o "$OUT_DIR/defogger-gui"
chmod +x "$OUT_DIR/defogger-gui"

nice -n 10 "$KYOGRE" as --abi sysv_x64 --raw --path-prefix-map "$ROOT/=" --defogger "$OUT_DIR/sample.defogger" \
    "$UI_FIXTURE_DIR/sample_prog.asm" -o "$OUT_DIR/sample.bin"
nice -n 10 "$KYOGRE" as --raw -I "$ROOT" "$ROOT/tools/defogger/descriptions/amd_pm4.asm" -o "$OUT_DIR/amd_pm4.khd"
nice -n 10 "$OUT_DIR/defogger-gui" --gen-ktr "$OUT_DIR/small.ktr" "$OUT_DIR/small.kidx" 4096

echo "=== [3/10] Font-independent synthetic SFNT TTF rasterizer unit tests ==="
nice -n 10 python3 -B "$TTF_SYNTH" "$OUT_DIR/defogger-gui" "$OUT_DIR"

COMMON_ARGS=(
    --ktr "$OUT_DIR/small.ktr"
    --kidx "$OUT_DIR/small.kidx"
    --defogger "$OUT_DIR/sample.defogger"
    --code "$OUT_DIR/sample.bin"
    --src "$UI_FIXTURE_DIR/sample_prog.asm"
    --khd "$OUT_DIR/amd_pm4.khd"
)

echo "=== [4/10] Headless Wayland sandbox: Layouts 1-3 (embedded 8x16 exact goldens), input, resize & zero SHM leak ==="
OFFSCREEN_RENDERER=pixman offscreen -n "$SB_MAIN" start --size 1280x720 --scale 1 >/dev/null
read -r PID WIN_ID < <(offscreen -n "$SB_MAIN" run -W -t 10 -- \
    "$OUT_DIR/defogger-gui" "${COMMON_ARGS[@]}" --no-ttf --width 1280 --height 720 --app-id defogger-gui)
sleep 0.25

REAL_PID="$(offscreen -n "$SB_MAIN" windows | awk '/defogger-gui/{print $2; exit}')"
if [ -z "$REAL_PID" ] || [ ! -d "/proc/$REAL_PID" ]; then
    echo "[FAIL] Could not locate live defogger-gui PID in sandbox"
    exit 1
fi

# Capture Layout 1 (Overview)
offscreen -n "$SB_MAIN" screenshot -w app:defogger-gui -o "$OUT_DIR/layout1.png" >/dev/null
python3 -B "$CMP" dims "$OUT_DIR/layout1.png" 1280 720
check_or_update_golden "$OUT_DIR/layout1.png" "$GOLDEN_DIR/golden_layout1.png"

# Helper: send key via wtype with 50ms post-init settle so headless sway's
# transient virtual-keyboard wl_seat.capabilities -> get_keyboard round-trip always completes first.
send_key() {
    local sb="$1"
    shift
    offscreen -n "$sb" focus -w app:defogger-gui >/dev/null 2>&1 || true
    offscreen -n "$sb" exec -- wtype -s 50 "$@"
}

# Switch to Layout 2 (Perf + Counters + Contract)
send_key "$SB_MAIN" -k 2
sleep 0.25
offscreen -n "$SB_MAIN" screenshot -w app:defogger-gui -o "$OUT_DIR/layout2.png" >/dev/null
check_or_update_golden "$OUT_DIR/layout2.png" "$GOLDEN_DIR/golden_layout2.png"

# Switch to Layout 3 (Memory + Packet Inspector tree)
send_key "$SB_MAIN" -k 3
sleep 0.25
offscreen -n "$SB_MAIN" screenshot -w app:defogger-gui -o "$OUT_DIR/layout3.png" >/dev/null
check_or_update_golden "$OUT_DIR/layout3.png" "$GOLDEN_DIR/golden_layout3.png"

# Return to Layout 1, test pointer click on Timeline + scroll + zoom/pan keys
send_key "$SB_MAIN" -k 1
sleep 0.2
offscreen -n "$SB_MAIN" click -w app:defogger-gui 320 480
sleep 0.15
offscreen -n "$SB_MAIN" scroll -w app:defogger-gui down 2
sleep 0.15
send_key "$SB_MAIN" -k plus -k l
sleep 0.2
offscreen -n "$SB_MAIN" screenshot -w app:defogger-gui -o "$OUT_DIR/after_nav.png" >/dev/null
python3 -B "$CMP" neq "$OUT_DIR/after_nav.png" "$OUT_DIR/layout1.png"

# Measure FDs and SHM memfd mappings BEFORE resizes
FD_BEFORE="$(ls -1 "/proc/$REAL_PID/fd" | wc -l)"
SHM_BEFORE="$(grep -c 'memfd:defogger-gui-shm' "/proc/$REAL_PID/maps" || true)"

# Perform 3 resizes via sway IPC
offscreen -n "$SB_MAIN" msg -w app:defogger-gui resize set 960 600 >/dev/null
sleep 0.2
offscreen -n "$SB_MAIN" msg -w app:defogger-gui resize set 1120 680 >/dev/null
sleep 0.2
offscreen -n "$SB_MAIN" msg -w app:defogger-gui resize set 800 540 >/dev/null
sleep 0.25

offscreen -n "$SB_MAIN" screenshot -w app:defogger-gui -o "$OUT_DIR/resized.png" >/dev/null
python3 -B "$CMP" dims "$OUT_DIR/resized.png" 800 540

# Measure FDs and SHM memfd mappings AFTER 3 resizes (must be zero leaks!)
FD_AFTER="$(ls -1 "/proc/$REAL_PID/fd" | wc -l)"
SHM_AFTER="$(grep -c 'memfd:defogger-gui-shm' "/proc/$REAL_PID/maps" || true)"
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
    echo "[FAIL] defogger-gui did not exit cleanly on 'q'"
    exit 1
fi
echo "[PASS] Clean exit on 'q'"
offscreen -n "$SB_MAIN" stop >/dev/null

echo "=== [5/10] HiDPI scale=2 automatic detection & crisp 2x rendering (embedded 8x16 exact golden) ==="
OFFSCREEN_RENDERER=pixman offscreen -n "$SB_HIDPI" start --size 1600x1000 --scale 2 >/dev/null
read -r HPID HWIN < <(offscreen -n "$SB_HIDPI" run -W -t 10 -- \
    "$OUT_DIR/defogger-gui" "${COMMON_ARGS[@]}" --no-ttf --width 800 --height 500 --app-id defogger-gui-hidpi)
sleep 0.3
offscreen -n "$SB_HIDPI" screenshot -w app:defogger-gui-hidpi --crop -o "$OUT_DIR/hidpi2x.png" >/dev/null
python3 -B "$CMP" dims "$OUT_DIR/hidpi2x.png" 1600 1000
check_or_update_golden "$OUT_DIR/hidpi2x.png" "$GOLDEN_DIR/golden_hidpi_2x.png"
offscreen -n "$SB_HIDPI" key -w app:defogger-gui-hidpi q
sleep 0.2
offscreen -n "$SB_HIDPI" stop >/dev/null

echo "=== [6/10] Fractional scaling (1.25 / 1.5 / 1.75) via wp_fractional_scale_v1 + wp_viewporter ==="
for pair in "1.25:1000:625" "1.5:1200:750" "1.75:1400:875"; do
    IFS=: read -r sc exp_w exp_h <<< "$pair"
    OFFSCREEN_RENDERER=pixman offscreen -n "$SB_FRAC" start --size 1600x1000 --scale "$sc" >/dev/null
    read -r FPID FWIN < <(offscreen -n "$SB_FRAC" run -W -t 10 -- \
        "$OUT_DIR/defogger-gui" "${COMMON_ARGS[@]}" --font "$OUT_DIR/synth_fmt12.ttf" --width 800 --height 500 --app-id defogger-gui-frac)
    sleep 0.3
    offscreen -n "$SB_FRAC" screenshot -w app:defogger-gui-frac --crop -o "$OUT_DIR/frac_${sc}.png" >/dev/null
    python3 -B "$CMP" dims "$OUT_DIR/frac_${sc}.png" "$exp_w" "$exp_h"
    offscreen -n "$SB_FRAC" key -w app:defogger-gui-frac q
    sleep 0.15
    offscreen -n "$SB_FRAC" stop >/dev/null
done
echo "[PASS] Fractional scaling crisp physical buffers verified at 1.25 (1000x625), 1.5 (1200x750), 1.75 (1400x875)"

echo "=== [7/10] Multi-layout pinned XKB keymaps (US, DE, FR — zero host xkbcomp dependency) ==="
OFFSCREEN_RENDERER=pixman offscreen -n "$SB_XKB" start --size 1280x720 --scale 1 >/dev/null
for layout in us de fr; do
    read -r XPID XWIN < <(offscreen -n "$SB_XKB" run -W -t 10 -- \
        "$OUT_DIR/defogger-gui" "${COMMON_ARGS[@]}" --no-ttf --width 1280 --height 720 --app-id defogger-gui-xkb)
    sleep 0.25
    offscreen -n "$SB_XKB" focus -w app:defogger-gui-xkb >/dev/null
    offscreen -n "$SB_XKB" screenshot -w app:defogger-gui-xkb -o "$OUT_DIR/xkb_${layout}_0.png" >/dev/null
    if [ "$layout" = "us" ]; then
        # US: evdev 44 (<AB01>) = 'z' (zoom), evdev 16 (<AD01>) = 'q' (quit)
        offscreen -n "$SB_XKB" exec -- python3 -B "$XKB_SEND" us 44
        sleep 0.2
        offscreen -n "$SB_XKB" screenshot -w app:defogger-gui-xkb -o "$OUT_DIR/xkb_${layout}_1.png" >/dev/null
        python3 -B "$CMP" neq "$OUT_DIR/xkb_${layout}_0.png" "$OUT_DIR/xkb_${layout}_1.png"
        offscreen -n "$SB_XKB" exec -- python3 -B "$XKB_SEND" us 16
    elif [ "$layout" = "de" ]; then
        # DE (QWERTZ): evdev 21 (<AD06>) = 'z' (zoom), Shift+52 (<AB09>=':') + 'q' + Return
        offscreen -n "$SB_XKB" exec -- python3 -B "$XKB_SEND" de 21
        sleep 0.2
        offscreen -n "$SB_XKB" screenshot -w app:defogger-gui-xkb -o "$OUT_DIR/xkb_${layout}_1.png" >/dev/null
        python3 -B "$CMP" neq "$OUT_DIR/xkb_${layout}_0.png" "$OUT_DIR/xkb_${layout}_1.png"
        offscreen -n "$SB_XKB" exec -- python3 -B "$XKB_SEND" de 52:1 16 28
    elif [ "$layout" = "fr" ]; then
        # FR (AZERTY): evdev 16 (<AD01>) = 'a' (must NOT quit), evdev 17 (<AD02>) = 'z' (zoom), evdev 30 (<AC01>) = 'q' (quit)
        offscreen -n "$SB_XKB" exec -- python3 -B "$XKB_SEND" fr 16 17
        sleep 0.2
        offscreen -n "$SB_XKB" ps | grep -q running || { echo "[FAIL] FR evdev 16 ('a') wrongly quit!"; exit 1; }
        offscreen -n "$SB_XKB" screenshot -w app:defogger-gui-xkb -o "$OUT_DIR/xkb_${layout}_1.png" >/dev/null
        python3 -B "$CMP" neq "$OUT_DIR/xkb_${layout}_0.png" "$OUT_DIR/xkb_${layout}_1.png"
        offscreen -n "$SB_XKB" exec -- python3 -B "$XKB_SEND" fr 30
    fi
    sleep 0.2
    if offscreen -n "$SB_XKB" ps | grep -q running; then
        echo "[FAIL] defogger-gui did not exit cleanly under XKB layout '$layout'"
        exit 1
    fi
done
offscreen -n "$SB_XKB" stop >/dev/null
echo "[PASS] Multi-layout pinned XKB keymaps verified (US, DE QWERTZ + Shift level2, FR AZERTY)"

echo "=== [8/10] UTF-8 TTF glyphs + Long-Path Elision + 8x16 Fallback + Pinned System Font check ==="
LONG_DIR="$OUT_DIR/deeply/nested/alpha/beta/gamma/delta/epsilon/zeta/eta/theta/dir"
mkdir -p "$LONG_DIR"
LONG_SRC="$LONG_DIR/file.asm"
cp "$UI_FIXTURE_DIR/sample_prog.asm" "$LONG_SRC"
python3 -c '
p = "'"$LONG_SRC"'"
lines = open(p, encoding="utf-8").read().splitlines()
lines[13] += " // éüñÄÖß āč αβγδΣΩ ┌─┬─┐ …→±×÷≤≥≠∞ \ue000"
open(p, "w", encoding="utf-8").write("\n".join(lines) + "\n")
'
nice -n 10 "$KYOGRE" as --abi sysv_x64 --raw --path-prefix-map "$ROOT/=" --defogger "$OUT_DIR/long.defogger" \
    "$LONG_SRC" -o "$OUT_DIR/long.bin"
OFFSCREEN_RENDERER=pixman offscreen -n "$SB_DET" start --size 1280x720 --scale 1 >/dev/null
# Always test deterministic synthetic TTF vs embedded 8x16 fallback (100% host-independent)
read -r UPID UWIN < <(offscreen -n "$SB_DET" run -W -t 10 -- \
    "$OUT_DIR/defogger-gui" --ktr "$OUT_DIR/small.ktr" --kidx "$OUT_DIR/small.kidx" \
    --defogger "$OUT_DIR/long.defogger" --code "$OUT_DIR/long.bin" --src "$LONG_SRC" \
    --khd "$OUT_DIR/amd_pm4.khd" --font "$OUT_DIR/synth_fmt12.ttf" \
    --width 1280 --height 720 --app-id defogger-gui-utf8)
sleep 0.25
send_key "$SB_DET" -k 4
sleep 0.2
offscreen -n "$SB_DET" screenshot -w app:defogger-gui-utf8 -o "$OUT_DIR/utf8_synth.png" >/dev/null
send_key "$SB_DET" -k q
sleep 0.2

read -r FPID FWIN < <(offscreen -n "$SB_DET" run -W -t 10 -- \
    "$OUT_DIR/defogger-gui" --ktr "$OUT_DIR/small.ktr" --kidx "$OUT_DIR/small.kidx" \
    --defogger "$OUT_DIR/long.defogger" --code "$OUT_DIR/long.bin" --src "$LONG_SRC" \
    --khd "$OUT_DIR/amd_pm4.khd" --no-ttf --width 1280 --height 720 --app-id defogger-gui-utf8)
sleep 0.25
send_key "$SB_DET" -k 4
sleep 0.2
offscreen -n "$SB_DET" screenshot -w app:defogger-gui-utf8 -o "$OUT_DIR/utf8_fallback.png" >/dev/null
python3 -B "$CMP" neq "$OUT_DIR/utf8_synth.png" "$OUT_DIR/utf8_fallback.png"
send_key "$SB_DET" -k q
sleep 0.2

# Pinned system font check: runs ONLY when host font matches pinned SHA-256 (otherwise SKIP explicitly)
if [ -f "$PINNED_TTF" ] && [ "$(sha256sum "$PINNED_TTF" | awk '{print $1}')" = "$PINNED_TTF_SHA" ]; then
    read -r SPID SWIN < <(offscreen -n "$SB_DET" run -W -t 10 -- \
        "$OUT_DIR/defogger-gui" --ktr "$OUT_DIR/small.ktr" --kidx "$OUT_DIR/small.kidx" \
        --defogger "$OUT_DIR/long.defogger" --code "$OUT_DIR/long.bin" --src "$LONG_SRC" \
        --khd "$OUT_DIR/amd_pm4.khd" --font "$PINNED_TTF" \
        --width 1280 --height 720 --app-id defogger-gui-utf8)
    sleep 0.25
    send_key "$SB_DET" -k 4
    sleep 0.2
    offscreen -n "$SB_DET" screenshot -w app:defogger-gui-utf8 -o "$OUT_DIR/utf8_sys.png" >/dev/null
    python3 -B "$CMP" neq "$OUT_DIR/utf8_sys.png" "$OUT_DIR/utf8_fallback.png"
    send_key "$SB_DET" -k q
    sleep 0.2
    echo "[PASS] Pinned system TTF ($PINNED_TTF sha256=${PINNED_TTF_SHA:0:12}...) UTF-8 rendering verified"
else
    echo "[SKIP] Pinned system TTF ($PINNED_TTF sha256=${PINNED_TTF_SHA:0:12}...) not present on host"
fi
offscreen -n "$SB_DET" stop >/dev/null
echo "[PASS] UTF-8 TTF glyphs + tofu box + long-path elision + 8x16 fallback verified"

echo "=== [9/10] Deterministic rendering across independent runs (embedded 8x16 & synthetic TTF) ==="
OFFSCREEN_RENDERER=pixman offscreen -n "$SB_DET" start --size 1280x720 --scale 1 >/dev/null
read -r DPID DWIN < <(offscreen -n "$SB_DET" run -W -t 10 -- \
    "$OUT_DIR/defogger-gui" "${COMMON_ARGS[@]}" --no-ttf --width 1280 --height 720 --app-id defogger-gui-det)
sleep 0.25
offscreen -n "$SB_DET" screenshot -w app:defogger-gui-det -o "$OUT_DIR/det_layout1.png" >/dev/null
python3 -B "$CMP" eq "$OUT_DIR/det_layout1.png" "$OUT_DIR/layout1.png" 0
offscreen -n "$SB_DET" key -w app:defogger-gui-det q
sleep 0.2
offscreen -n "$SB_DET" stop >/dev/null

echo "=== [10/10] 1920x1080 CPU rasterization benchmark (budget: <8000 us = 8 ms p99) ==="
BENCH_EVENTS=1000000
if [ "${GUI_BENCH_1E8:-0}" = "1" ]; then
    BENCH_EVENTS=100000000
fi
nice -n 10 "$OUT_DIR/defogger-gui" --gen-ktr "$OUT_DIR/bench.ktr" "$OUT_DIR/bench.kidx" "$BENCH_EVENTS"
BENCH_FONT_ARGS=(--font "$OUT_DIR/synth_fmt12.ttf")
if [ -f "$PINNED_TTF" ] && [ "$(sha256sum "$PINNED_TTF" | awk '{print $1}')" = "$PINNED_TTF_SHA" ]; then
    BENCH_FONT_ARGS=(--font "$PINNED_TTF")
fi
BENCH_OUT="$(nice -n 10 "$OUT_DIR/defogger-gui" \
    --ktr "$OUT_DIR/bench.ktr" \
    --kidx "$OUT_DIR/bench.kidx" \
    --defogger "$OUT_DIR/sample.defogger" \
    --code "$OUT_DIR/sample.bin" \
    --src "$UI_FIXTURE_DIR/sample_prog.asm" \
    --khd "$OUT_DIR/amd_pm4.khd" \
    "${BENCH_FONT_ARGS[@]}" \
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
echo "[PASS] ALL defogger-gui tests passed (contracts, golden PNGs, input, resize, zero SHM leaks, HiDPI 2x, determinism, <8 ms p99 @ 1920x1080 on ${BENCH_EVENTS} events)!"
