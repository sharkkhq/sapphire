#!/usr/bin/env bash
# tests/defogger/test_gpugfx.sh — Graphics-pipeline debugging test suite (offline + offscreen GUI + opt-in live GPU)
#   1. Offline GFX draw-state tracker (CONTEXT_CONTROL / CLEAR_STATE / LOAD_* / nested IB / T#+S# / .defogger shader hash)
#   2. Surface decoder & pixel inspector selftest (6 formats, RDNA2 swizzle bijectivity, DCC guard, diff, last-writer)
#   3. Offscreen headless Wayland GUI viewer verification (single + timeline, side-by-side diff, DCC, determinism)
#   4. Opt-in live GPU capture (DEFOGGER_GPU_LIVE=1): headless amd_hw_3d_cube under flock /tmp/kdb-gpu.lock + D-state guard
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
DEFOGGER="${DEFOGGER:-$ROOT/defogger}"
FIX="$ROOT/tests/defogger/fixtures/gpugfx"
CMP="$ROOT/tests/defogger/fixtures/gui/compare_png.py"
SCRATCH="$ROOT/build/defogger/gpugfx_test_$$"
SB_IMG="defogger-gpuimg-$$"

cleanup() {
    offscreen -n "$SB_IMG" stop >/dev/null 2>&1 || true
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

if [ ! -x "$KYOGRE" ]; then
    echo "ERROR: kyogre not found at $KYOGRE" >&2
    exit 1
fi

echo "==> 1. Build KHD table, sample_gfx.defogger, defogger-gpuimg & offline GFX capture fixture"
nice -n 10 "$KYOGRE" as --abi sysv_x64 --raw -I "$ROOT" \
    "$ROOT/tools/defogger/descriptions/amd_pm4.asm" -o "$SCRATCH/amd_pm4.khd"
nice -n 10 "$KYOGRE" as --abi sysv_x64 --raw --path-prefix-map "$ROOT/=" \
    --defogger "$SCRATCH/sample_gfx.defogger" "$FIX/sample_gfx.asm" -o "$SCRATCH/sample_gfx.bin"
nice -n 10 "$KYOGRE" as --abi sysv_x64 --gc -I "$ROOT" \
    "$ROOT/tools/defogger/ui/gpuimg_gui.asm" -o "$SCRATCH/defogger-gpuimg"
chmod +x "$SCRATCH/defogger-gpuimg"

if [ ! -x "$DEFOGGER" ]; then
    nice -n 10 "$KYOGRE" as --abi sysv_x64 -I "$ROOT" \
        "$ROOT/tools/defogger/main.asm" -o "$SCRATCH/defogger"
    chmod +x "$SCRATCH/defogger"
    DEFOGGER="$SCRATCH/defogger"
fi

python3 -B "$FIX/gen_gfx_fixture.py" "$SCRATCH/sample_gfx.bin" "$SCRATCH/sample_gfx.defogger" "$SCRATCH"

echo "==> 2. Offline GFX draw-state tracker, .defogger shader hash resolution, LOAD_*, T#/S#, RT/DB & determinism"
"$DEFOGGER" -g "$SCRATCH/sample_gfx.defogger" \
    -ex "gpu bin $SCRATCH/sample_gfx.bin" \
    -ex "gpu capture replay $SCRATCH/gfx_capture.kgpu --khd $SCRATCH/amd_pm4.khd" \
    -ex "gpu draws" \
    -ex "gpu draw 0 state" \
    -ex "gpu draw 0 shaders" \
    -ex "gpu draw 0 rt" \
    -ex "gpu draw 0 depth" \
    -ex "gpu draw 1 state" \
    -ex "gpu draw 1 rt" \
    -ex "gpu image 0x10020000" \
    -ex "gpu image 0x10060000" \
    -ex "quit" > "$SCRATCH/gfx1.out"

"$DEFOGGER" -g "$SCRATCH/sample_gfx.defogger" \
    -ex "gpu bin $SCRATCH/sample_gfx.bin" \
    -ex "gpu capture replay $SCRATCH/gfx_capture.kgpu --khd $SCRATCH/amd_pm4.khd" \
    -ex "gpu draws" \
    -ex "gpu draw 0 state" \
    -ex "gpu draw 0 shaders" \
    -ex "gpu draw 0 rt" \
    -ex "gpu draw 0 depth" \
    -ex "gpu draw 1 state" \
    -ex "gpu draw 1 rt" \
    -ex "gpu image 0x10020000" \
    -ex "gpu image 0x10060000" \
    -ex "quit" > "$SCRATCH/gfx2.out"

cmp "$SCRATCH/gfx1.out" "$SCRATCH/gfx2.out"

kdb_assert_grep_file "$SCRATCH/gfx1.out" "gfx draws=2 gfx_ibs=1"
kdb_assert_grep_file "$SCRATCH/gfx1.out" "graphics queues cannot be wave-debugged without root"
kdb_assert_grep_file "$SCRATCH/gfx1.out" "draw #0 submit=0 .* DRAW_INDEX_AUTO verts=36 inst=1 prim=TRILIST rt_mask=0x1 eop_ts=100050000"
kdb_assert_grep_file "$SCRATCH/gfx1.out" "draw #1 submit=0 .* DRAW_INDEX_2 verts=72 inst=1 prim=TRILIST rt_mask=0x1 eop_ts=100050000"
kdb_assert_grep_file "$SCRATCH/gfx1.out" "preamble: ctx_ctl=0x80000001 shadow=0x80000001 clear_state=1 load_pkts=0"
kdb_assert_grep_file "$SCRATCH/gfx1.out" "preamble: ctx_ctl=0x80000001 shadow=0x80000001 clear_state=1 load_pkts=1"
kdb_assert_grep_file "$SCRATCH/gfx1.out" "rasterizer: pa_su_sc_mode_cntl=0x2 cull=back"
kdb_assert_grep_file "$SCRATCH/gfx1.out" "blend: cb_blend0_control=0x0 enable=off"
kdb_assert_grep_file "$SCRATCH/gfx1.out" "blend: cb_blend0_control=0x65010501 enable=on"
kdb_assert_grep_file "$SCRATCH/gfx1.out" "T#\[0\]: va=0x10020000 dim=256x256 fmt=56 sw=SW_LINEAR dcc=0"
kdb_assert_grep_file "$SCRATCH/gfx1.out" "S#\[0\]: mag=1 min=1 clamp_x=2"
kdb_assert_grep_file "$SCRATCH/gfx1.out" "stage=VS va=0x10010000 .* name=.*tri_vs source=tests/defogger/fixtures/gpugfx/sample_gfx.asm:"
kdb_assert_grep_file "$SCRATCH/gfx1.out" "stage=PS va=0x10011000 .* name=.*tri_fs source=tests/defogger/fixtures/gpugfx/sample_gfx.asm:"
kdb_assert_grep_file "$SCRATCH/gfx1.out" "mrt0: va=0x10020000 dim=64x64 fmt=COLOR_8_8_8_8 swap=0 sw=SW_LINEAR dcc=off"
kdb_assert_grep_file "$SCRATCH/gfx1.out" "mrt0: va=0x10060000 dim=64x64 fmt=COLOR_8_8_8_8 swap=1 sw=SW_LINEAR dcc=on"
kdb_assert_grep_file "$SCRATCH/gfx1.out" "z_read_va=0x10070000 z_write_va=0x10070000"
kdb_assert_grep_file "$SCRATCH/gfx1.out" "z_fmt=Z_32_FLOAT sw=SW_64KB_Z_X"
kdb_assert_grep_file "$SCRATCH/gfx1.out" "z_en=on z_write=on zfunc=LESS stencil_en=off"
kdb_assert_grep_file "$SCRATCH/gfx1.out" "image: va=0x10020000 dim=64x64 fmt=RGBA8 sw=SW_LINEAR"
kdb_assert_grep_file "$SCRATCH/gfx1.out" "pixel(0,0) = rgba(0,0,64,255)"
kdb_assert_grep_file "$SCRATCH/gfx1.out" "pixel(32,32) = rgba(128,128,64,255)"
kdb_assert_grep_file "$SCRATCH/gfx1.out" "unavailable: DCC-compressed surface"
echo "    OK: offline draw-state tracker, LOAD_*, nested IB, T#/S#, .defogger shader hash, DCC guard & determinism passed"

echo "==> 3. Surface decoder selftest (6 formats, RDNA2 swizzle bijectivity, DCC, diff, last-writer)"
ST_GFX_OUT="$("$SCRATCH/defogger-gpuimg" --selftest)"
kdb_assert_grep "$ST_GFX_OUT" "SELFTEST PASS: formats=6 swizzles=7 bijective=1 dcc_guard=1 diff=1 last_writer=1" "defogger-gpuimg selftest"
echo "    OK: defogger-gpuimg --selftest passed"

echo "==> 4. Offscreen headless Wayland GUI viewer (single+timeline, diff, DCC, determinism)"
OFFSCREEN_RENDERER=pixman offscreen -n "$SB_IMG" start --size 960x560 --scale 1 >/dev/null

# 4a. Single surface + per-draw timeline + last-writer snapshots (run 1)
read -r PID1 WIN1 < <(offscreen -n "$SB_IMG" run -W -t 10 -- \
    "$SCRATCH/defogger-gpuimg" --img "$SCRATCH/surf_b.bin" \
    --snap "$SCRATCH/surf_a.bin" --snap "$SCRATCH/surf_b.bin" \
    --width 64 --height 64 --fmt RGBA8 --kgpu "$SCRATCH/gfx_capture.kgpu" \
    --win-w 960 --win-h 560 --app-id defogger-gpuimg)
sleep 0.25
offscreen -n "$SB_IMG" screenshot -w "$WIN1" -o "$SCRATCH/img_single1.png" >/dev/null
python3 -B "$CMP" dims "$SCRATCH/img_single1.png" 960 560
offscreen -n "$SB_IMG" exec -- wtype -s 50 -k q
sleep 0.15
offscreen -n "$SB_IMG" kill --all >/dev/null 2>&1 || true

# 4b. Determinism check (run 2 must be bit-for-bit identical)
read -r PID2 WIN2 < <(offscreen -n "$SB_IMG" run -W -t 10 -- \
    "$SCRATCH/defogger-gpuimg" --img "$SCRATCH/surf_b.bin" \
    --snap "$SCRATCH/surf_a.bin" --snap "$SCRATCH/surf_b.bin" \
    --width 64 --height 64 --fmt RGBA8 --kgpu "$SCRATCH/gfx_capture.kgpu" \
    --win-w 960 --win-h 560 --app-id defogger-gpuimg)
sleep 0.25
offscreen -n "$SB_IMG" screenshot -w "$WIN2" -o "$SCRATCH/img_single2.png" >/dev/null
python3 -B "$CMP" eq "$SCRATCH/img_single1.png" "$SCRATCH/img_single2.png" 0
offscreen -n "$SB_IMG" exec -- wtype -s 50 -k q
sleep 0.15
offscreen -n "$SB_IMG" kill --all >/dev/null 2>&1 || true

# 4c. Side-by-side diff view
read -r PID3 WIN3 < <(offscreen -n "$SB_IMG" run -W -t 10 -- \
    "$SCRATCH/defogger-gpuimg" --img "$SCRATCH/surf_a.bin" --diff "$SCRATCH/surf_b.bin" \
    --width 64 --height 64 --fmt RGBA8 --win-w 960 --win-h 560 --app-id defogger-gpuimg)
sleep 0.25
offscreen -n "$SB_IMG" screenshot -w "$WIN3" -o "$SCRATCH/img_diff.png" >/dev/null
python3 -B "$CMP" dims "$SCRATCH/img_diff.png" 960 560
offscreen -n "$SB_IMG" exec -- wtype -s 50 -k q
sleep 0.15
offscreen -n "$SB_IMG" kill --all >/dev/null 2>&1 || true

# 4d. DCC-compressed unavailable view
read -r PID4 WIN4 < <(offscreen -n "$SB_IMG" run -W -t 10 -- \
    "$SCRATCH/defogger-gpuimg" --img "$SCRATCH/surf_a.bin" --dcc \
    --width 64 --height 64 --fmt RGBA8 --win-w 960 --win-h 560 --app-id defogger-gpuimg)
sleep 0.25
offscreen -n "$SB_IMG" screenshot -w "$WIN4" -o "$SCRATCH/img_dcc.png" >/dev/null
python3 -B "$CMP" dims "$SCRATCH/img_dcc.png" 960 560
offscreen -n "$SB_IMG" exec -- wtype -s 50 -k q
sleep 0.15
offscreen -n "$SB_IMG" kill --all >/dev/null 2>&1 || true
echo "    OK: offscreen Wayland defogger-gpuimg (single+timeline, diff, DCC, exact 0-px determinism) passed"

# 5. Live opt-in GPU capture (DEFOGGER_GPU_LIVE=1)
if [ "${DEFOGGER_GPU_LIVE:-0}" = "1" ]; then
    echo "==> 5. Live GPU capture (DEFOGGER_GPU_LIVE=1): headless amd_hw_3d_cube under flock + D-state guard"
    # Fail-closed guard (docs/defogger/LANES.md): abort if any kfd/amdgpu task is in D state for >=2 samples 1s apart
    d_bad=0
    for s in 1 2; do
        if ps -eo stat,comm | awk '$1 ~ /^D/ && ($2 ~ /kfd|amdgpu/) { found=1 } END { exit !found }'; then
            d_bad=$((d_bad + 1))
        fi
        [ "$s" -eq 1 ] && sleep 1
    done
    if [ "$d_bad" -ge 2 ]; then
        echo "ERROR: fail-closed guard tripped (kfd/amdgpu task in D state)" >&2
        exit 1
    fi

    nice -n 10 "$KYOGRE" as --arch x86 --path-prefix-map "$ROOT/=" \
        --defogger "$SCRATCH/amd_cube.defogger" -I "$ROOT" \
        "$ROOT/examples/gpu/amd_hw_3d_cube.asm" -o "$SCRATCH/amd_cube"
    chmod +x "$SCRATCH/amd_cube"

    flock -w 600 /tmp/kdb-gpu.lock timeout --signal=TERM 30s "$DEFOGGER" -g "$SCRATCH/amd_cube.defogger" \
        -ex "gpu bin $SCRATCH/amd_cube" \
        -ex "gpu capture run --khd $SCRATCH/amd_pm4.khd -- $SCRATCH/amd_cube" \
        -ex "gpu draws" \
        -ex "gpu draw 0 state" \
        -ex "gpu draw 0 shaders" \
        -ex "gpu draw 0 rt" \
        -ex "gpu draw 0 depth" \
        -ex "quit" > "$SCRATCH/live.out"

    kdb_assert_grep_file "$SCRATCH/live.out" "gfx draws=[1-9]"
    kdb_assert_grep_file "$SCRATCH/live.out" "DRAW_INDEX_AUTO verts=36"
    kdb_assert_grep_file "$SCRATCH/live.out" "name=.*cube_vs source=examples/gpu/amd_hw_3d_cube.asm:"
    kdb_assert_grep_file "$SCRATCH/live.out" "name=.*cube_fs source=examples/gpu/amd_hw_3d_cube.asm:"
    kdb_assert_grep_file "$SCRATCH/live.out" "dim=256x256 fmt=COLOR_8_8_8_8 .* sw=SW_LINEAR dcc=off"
    kdb_assert_grep_file "$SCRATCH/live.out" "z_fmt=Z_32_FLOAT sw=SW_64KB_Z_X"
    echo "    OK: live RDNA2 amd_hw_3d_cube capture, .defogger shader hash resolution, RT & DB state verified!"
else
    echo "==> 5. Live GPU capture skipped (set DEFOGGER_GPU_LIVE=1 to run headless amd_hw_3d_cube)"
fi

echo "=== ALL GPUGFX TESTS PASSED ==="
