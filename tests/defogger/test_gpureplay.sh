#!/usr/bin/env bash
# tests/defogger/test_gpureplay.sh — Offline + opt-in live (DEFOGGER_GPU_LIVE=1) GPU replay & differential test suite
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
DEFOGGER="${DEFOGGER:-$ROOT/defogger}"
SCRATCH="$ROOT/build/defogger/gpureplay_test_$$"

cleanup() {
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

if [ ! -x "$KYOGRE" ]; then
    echo "ERROR: kyogre not found at $KYOGRE" >&2
    exit 1
fi

echo "==> 1. Build AMD KHD table, standalone defogger-gpurep driver, and shader-provenance .defogger"
nice -n 10 "$KYOGRE" as --abi sysv_x64 --raw -I "$ROOT" \
    "$ROOT/tools/defogger/descriptions/amd_pm4.asm" -o "$SCRATCH/amd_pm4.khd"
nice -n 10 "$KYOGRE" as --abi sysv_x64 -I "$ROOT" \
    "$ROOT/tools/defogger/replay/gpu_driver.asm" -o "$SCRATCH/defogger-gpurep"
chmod +x "$SCRATCH/defogger-gpurep"

nice -n 10 "$KYOGRE" as --arch x86 --defogger "$SCRATCH/amd_sgemm_atomic.defogger" -I "$ROOT" \
    "$ROOT/examples/gpu/amd_sgemm_atomic.asm" -o "$SCRATCH/amd_sgemm_atomic"
chmod +x "$SCRATCH/amd_sgemm_atomic"

if [ ! -x "$DEFOGGER" ]; then
    nice -n 10 "$KYOGRE" as --abi sysv_x64 -I "$ROOT" \
        "$ROOT/tools/defogger/main.asm" -o "$SCRATCH/defogger"
    chmod +x "$SCRATCH/defogger"
    DEFOGGER="$SCRATCH/defogger"
fi

echo "==> 2. Offline synthetic captures: plan validation, VA collision & BO unavailable refusal, KHD dispatch extraction"
python3 "$ROOT/tests/defogger/fixtures/gpureplay/gen_fixtures.py" "$SCRATCH/fx"

# 2a. Valid plan + KHD dispatch scan + single-dispatch extraction
"$SCRATCH/defogger-gpurep" plan "$SCRATCH/fx/valid_a.ktr" --khd "$SCRATCH/amd_pm4.khd" --dispatch 1 > "$SCRATCH/plan1.out"
"$SCRATCH/defogger-gpurep" plan "$SCRATCH/fx/valid_a.ktr" --khd "$SCRATCH/amd_pm4.khd" --dispatch 1 > "$SCRATCH/plan2.out"
cmp "$SCRATCH/plan1.out" "$SCRATCH/plan2.out"
kdb_assert_grep_file "$SCRATCH/plan1.out" "\[GPU_PLAN\] device=0x00000000000073df bos=2 vas=2 submits=2 ibs=2"
kdb_assert_grep_file "$SCRATCH/plan1.out" "status=valid"
kdb_assert_grep_file "$SCRATCH/plan1.out" "dispatch #0 shader_va=0x0000000010010000 grid=16x1x1"
kdb_assert_grep_file "$SCRATCH/plan1.out" "dispatch #1 shader_va=0x0000000010010400 grid=8x2x1"
kdb_assert_grep_file "$SCRATCH/plan1.out" "\[GPU_EXTRACT\] dispatch=#1 ib_bytes="

# Verify unified Defogger CLI produces identical output
"$DEFOGGER" -ex "gpu plan $SCRATCH/fx/valid_a.ktr --khd $SCRATCH/amd_pm4.khd --dispatch 1" -ex "quit" > "$SCRATCH/kdb_plan.out"
cmp "$SCRATCH/plan1.out" "$SCRATCH/kdb_plan.out"

# 2b. VA collision refusal (must fail non-zero and never fabricate)
set +e
"$SCRATCH/defogger-gpurep" plan "$SCRATCH/fx/va_collision.ktr" > "$SCRATCH/vacoll.out" 2>&1
rc_va=$?
set -e
[ "$rc_va" -ne 0 ]
kdb_assert_grep_file "$SCRATCH/vacoll.out" "\[REFUSED\] GPU VA collision: va_a=0x0000000010000000 va_b=0x0000000010008000"

# 2c. Unavailable BO refusal (must fail non-zero and never fabricate)
set +e
"$SCRATCH/defogger-gpurep" plan "$SCRATCH/fx/bo_unavail.ktr" > "$SCRATCH/unavail.out" 2>&1
rc_un=$?
set -e
[ "$rc_un" -ne 0 ]
kdb_assert_grep_file "$SCRATCH/unavail.out" "\[REFUSED\] BO unavailable at capture: handle=2"

# 2d. Dry-run replay + single-dispatch extract + GPU reverse goto submit
"$SCRATCH/defogger-gpurep" replay "$SCRATCH/fx/valid_a.ktr" --submit 0 --dispatch 0 --khd "$SCRATCH/amd_pm4.khd" --dry-run > "$SCRATCH/dry.out"
kdb_assert_grep_file "$SCRATCH/dry.out" "\[GPU_REPLAY\] dry-run ok"
"$SCRATCH/defogger-gpurep" goto submit "$SCRATCH/fx/valid_a.ktr" 1 --dry-run > "$SCRATCH/goto_dry.out"
kdb_assert_grep_file "$SCRATCH/goto_dry.out" "\[GPU_GOTO\] submit=1 mode=dry-run"
echo "    OK: offline plan, refusal, KHD state tracking, dispatch extraction, and GPU reverse dry-run passed"

echo "==> 3. Offline differential: two-capture KHD packet alignment + typed f32 ULP tolerance + .defogger provenance"
# 3a. Identical captures match
"$SCRATCH/defogger-gpurep" diff-cap "$SCRATCH/fx/valid_a.ktr" "$SCRATCH/fx/valid_a.ktr" --khd "$SCRATCH/amd_pm4.khd" --type f32 --ulp 0 > "$SCRATCH/dc_same.out"
kdb_assert_grep_file "$SCRATCH/dc_same.out" "\[GPU_DIFF_CAP_MATCH\]"

# 3b. Modified capture with --ulp 1 -> catches BOTH packet diff AND 2-ULP float diff + writer dispatch + .defogger shader source
set +e
"$SCRATCH/defogger-gpurep" diff-cap "$SCRATCH/fx/valid_a.ktr" "$SCRATCH/fx/valid_b.ktr" \
    --khd "$SCRATCH/amd_pm4.khd" --defogger "$SCRATCH/amd_sgemm_atomic.defogger" --type f32 --ulp 1 > "$SCRATCH/dc_ulp1.out"
rc_d1=$?
set -e
[ "$rc_d1" -eq 1 ]
kdb_assert_grep_file "$SCRATCH/dc_ulp1.out" "\[GPU_BUF_DIFF\] bo=1 va=0x0000000010000000 first_idx=3 byte_off=12 val_a=0x000000003f800000 val_b=0x000000003f800002 ulp=2 total_diffs=1"
kdb_assert_grep_file "$SCRATCH/dc_ulp1.out" "writer: dispatch=#0 buf_slot=0 shader=amd_sgemm_atomic.lds_barrier_atomic source=.*examples/gpu/amd_sgemm_atomic.asm:"
kdb_assert_grep_file "$SCRATCH/dc_ulp1.out" "\[GPU_DIFF_CAP_DIFF\] pkt_diffs=1 buf_diffs=1"

# 3c. Same captures with --ulp 2 -> float diff within explicit 2-ULP tolerance (buf_diffs=0), packet diff still caught!
set +e
"$SCRATCH/defogger-gpurep" diff-cap "$SCRATCH/fx/valid_a.ktr" "$SCRATCH/fx/valid_b.ktr" \
    --khd "$SCRATCH/amd_pm4.khd" --type f32 --ulp 2 > "$SCRATCH/dc_ulp2.out"
rc_d2=$?
set -e
[ "$rc_d2" -eq 1 ]
kdb_assert_grep_file "$SCRATCH/dc_ulp2.out" "\[GPU_DIFF_CAP_DIFF\] pkt_diffs=1 buf_diffs=0"
echo "    OK: offline two-capture KHD packet diff, f32 ULP tolerance, and writer/.defogger attribution passed"

# ============================================================================
# Part B: Opt-In Live Dual-GPU Replay & Differential Suite (DEFOGGER_GPU_LIVE=1)
# Follows docs/defogger/LANES.md: flock -w 600 /tmp/kdb-gpu.lock + fail-closed D-state guard
# ============================================================================
if [ "${DEFOGGER_GPU_LIVE:-0}" != "1" ]; then
    echo "==> 4. Live dual-GPU tests skipped (set DEFOGGER_GPU_LIVE=1 to run on renderD128/renderD129)"
    echo "[PASS] test_gpureplay.sh (offline) passed"
    exit 0
fi

echo "==> 4. Live dual-GPU replay & differential suite (DEFOGGER_GPU_LIVE=1)"

# Fail-closed D-state guard before touching any render node
gpu_guard_check() {
    python3 - << 'PY'
import glob, os, sys, time

def check_d_state():
    bad = []
    # Check any process holding /dev/kfd or /dev/dri/renderD* in D state
    for pid_dir in glob.glob("/proc/[0-9]*"):
        try:
            with open(os.path.join(pid_dir, "stat"), "r") as f:
                st = f.read().split()
            state = st[2] if len(st) > 2 else ""
            comm = st[1].strip("()") if len(st) > 1 else ""
            if state != "D":
                continue
            if any(k in comm.lower() for k in ("kfd", "amdgpu")):
                bad.append(f"kthread:{comm}({os.path.basename(pid_dir)})")
                continue
            for fd in glob.glob(os.path.join(pid_dir, "fd", "*")):
                try:
                    tgt = os.readlink(fd)
                    if tgt == "/dev/kfd" or tgt.startswith("/dev/dri/renderD"):
                        bad.append(f"proc:{comm}({os.path.basename(pid_dir)})->{tgt}")
                        break
                except OSError:
                    pass
        except OSError:
            pass
    return bad

s1 = check_d_state()
if s1:
    time.sleep(1.0)
    s2 = check_d_state()
    if s2:
        print(f"GPU GUARD ABORT: persistent D-state tasks: {s2}", file=sys.stderr)
        sys.exit(1)
PY
}

gpu_guard_check

if [ ! -r /dev/dri/renderD128 ] || [ ! -r /dev/dri/renderD129 ]; then
    echo "ERROR: renderD128 and renderD129 required for DEFOGGER_GPU_LIVE=1" >&2
    exit 1
fi

nice -n 10 "$KYOGRE" as --arch x86 -I "$ROOT" \
    "$ROOT/examples/gpu/amd_phase1.asm" -o "$SCRATCH/amd_phase1"
chmod +x "$SCRATCH/amd_phase1"

run_live_locked() {
    timeout --signal=TERM 60s flock -w 600 /tmp/kdb-gpu.lock "$@"
}

# 4a. Capture amd_sgemm_atomic (compute shader with LDS + barrier + global atomic)
run_live_locked "$DEFOGGER" \
    -ex "gpu capture run --out $SCRATCH/sgemm.ktr --khd $SCRATCH/amd_pm4.khd -- $SCRATCH/amd_sgemm_atomic" \
    -ex "quit" > "$SCRATCH/cap_sgemm.out"
kdb_assert_grep_file "$SCRATCH/cap_sgemm.out" "gpu capture: complete"

# 4b. Replay 3x bit-exact on renderD128 (gfx1032)
run_live_locked "$SCRATCH/defogger-gpurep" replay "$SCRATCH/sgemm.ktr" \
    --dev /dev/dri/renderD128 --repeat 3 > "$SCRATCH/rep3.out"
cat "$SCRATCH/rep3.out"
[ "$(grep -c "verify=bit-exact" "$SCRATCH/rep3.out")" -eq 3 ]

# 4c. Single-dispatch extraction live replay on renderD128
run_live_locked "$SCRATCH/defogger-gpurep" replay "$SCRATCH/sgemm.ktr" \
    --dev /dev/dri/renderD128 --submit 0 --dispatch 0 --khd "$SCRATCH/amd_pm4.khd" > "$SCRATCH/rep_disp.out"
cat "$SCRATCH/rep_disp.out"
kdb_assert_grep_file "$SCRATCH/rep_disp.out" "\[GPU_REPLAY\] run=0 dev=0x00000000000073df submit=0"

# 4d. GPU reverse (`gpu goto submit 0`) live on renderD128 with bit-exact post verification
run_live_locked "$SCRATCH/defogger-gpurep" goto submit "$SCRATCH/sgemm.ktr" 0 \
    --dev /dev/dri/renderD128 > "$SCRATCH/goto_live.out"
cat "$SCRATCH/goto_live.out"
kdb_assert_grep_file "$SCRATCH/goto_live.out" "\[GPU_GOTO\] submit=0 status=ok verified_bytes="

# 4e. Cross-GPU differential replay: gfx1032 (renderD128) vs gfx1036 (renderD129)
run_live_locked "$SCRATCH/defogger-gpurep" diff-replay "$SCRATCH/sgemm.ktr" \
    --dev-a /dev/dri/renderD128 --dev-b /dev/dri/renderD129 \
    --khd "$SCRATCH/amd_pm4.khd" --defogger "$SCRATCH/amd_sgemm_atomic.defogger" --type u32 > "$SCRATCH/diff_dual.out"
cat "$SCRATCH/diff_dual.out"
kdb_assert_grep_file "$SCRATCH/diff_dual.out" "\[GPU_DIFF_REPLAY_MATCH\] dev_a=0x00000000000073df dev_b=0x000000000000164e"

# 4f. Capture & replay amd_phase1 on both GPUs (--no-verify because RELEASE_MEM writes live GPU timestamp)
run_live_locked "$DEFOGGER" \
    -ex "gpu capture run --out $SCRATCH/phase1.ktr --khd $SCRATCH/amd_pm4.khd -- $SCRATCH/amd_phase1" \
    -ex "quit" > "$SCRATCH/cap_p1.out"
kdb_assert_grep_file "$SCRATCH/cap_p1.out" "gpu capture: complete"
run_live_locked "$SCRATCH/defogger-gpurep" replay "$SCRATCH/phase1.ktr" \
    --dev /dev/dri/renderD128 --repeat 3 --no-verify > "$SCRATCH/rep_p1_128.out"
[ "$(grep -c "\[GPU_REPLAY\]" "$SCRATCH/rep_p1_128.out")" -eq 3 ]
run_live_locked "$SCRATCH/defogger-gpurep" replay "$SCRATCH/phase1.ktr" \
    --dev /dev/dri/renderD129 --no-verify > "$SCRATCH/rep_p1_129.out"
kdb_assert_grep_file "$SCRATCH/rep_p1_129.out" "dev=0x000000000000164e"

echo "[PASS] test_gpureplay.sh (offline + live dual-GPU) passed"
