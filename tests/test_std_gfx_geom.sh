#!/usr/bin/env bash
# tests/test_std_gfx_geom.sh — Dual-arch verification of std/gfx/geom.asm (#72)
# Verifies: Layer 1 freestanding (0 imports, 0 syscalls, 0 bytes on import),
# 14/14 PROVEN contracts on sysv_x64 + aapcs64, Hydro interop, and live execution
# of Q16.16 fixed-point, seam-free pt_to_px_rect sweeps, checked_surface_bytes,
# RectI32 ops, and non-overlapping DamageRegion coalescing.
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/kyogre"
HYDRO="$ROOT/hydro"
HOST_ARCH="$(uname -m)"

TMP="$(mktemp -d /tmp/opencode/test_std_gfx_geom.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Layer 1 Freestanding & 0-Byte Import Guarantee ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/gfx/geom.asm" as geom
EOF
for target in aapcs64 sysv_x64; do
    "$KY" build --target "$target" -I "$ROOT" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target"
        exit 1
    fi
done
if grep -qE '^\s*import\b' "$ROOT/std/gfx/geom.asm"; then
    echo "FAIL: std/gfx/geom.asm must have 0 imports (Layer 1 freestanding)"; exit 1
fi
if grep -qE '\b(svc|syscall|sys_trap)\b' "$ROOT/std/gfx/geom.asm"; then
    echo "FAIL: std/gfx/geom.asm must have 0 syscall instructions"; exit 1
fi
echo "PASS: std/gfx/geom.asm is Layer 1 freestanding (0 imports, 0 syscalls, 0 bytes on import)."

echo "=== 2. Dual-Arch Contract Verification ==="
cat > "$TMP/chk_geom.asm" <<'EOF'
import "std/gfx/geom.asm" as geom
if_arch x86
    bits 64
end
org 0x400000
emit geom.text
EOF
OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts -I "$ROOT" "$TMP/chk_geom.asm" 2>&1)
OK_CNT=$(printf '%s\n' "$OUT" | grep -c '14 proven, 0 violated, 0 unproven, 0 findings' || true)
if [ "$OK_CNT" -ne 2 ]; then
    printf '%s\n' "$OUT"
    echo "FAIL: expected 14 proven, 0 findings on BOTH sysv_x64 and aapcs64"
    exit 1
fi
echo "PASS: kyogre check std/gfx/geom.asm (sysv_x64 + aapcs64) -> 14/14 PROVEN, 0 findings."

echo "=== 3. Hydro Interop + Dual-Arch Runtime Verification ==="
cat > "$TMP/geom_tests.hydro" <<'EOF'
import "std/gfx/geom.asm" as geom

region text
export function run_all(): u64
    local out_q: i64 = 777

    // 1. mul_q16: exact rounding (nearest, ties away from zero) & overflow guard
    if geom.mul_q16(&out_q, 98304, 98304) ~= 0 then return 1 end   // 1.5 * 1.5 = 2.25 = 147456
    if out_q ~= 147456 then return 2 end
    if geom.mul_q16(&out_q, -98304, 65536) ~= 0 then return 3 end  // -1.5 * 1.0 = -98304
    if out_q ~= -98304 then return 4 end
    if geom.mul_q16(&out_q, 32768, 1) ~= 0 then return 5 end       // 0.5 * 1/65536 = 0.5 ulp -> tie away -> 1
    if out_q ~= 1 then return 6 end
    if geom.mul_q16(&out_q, -32768, 1) ~= 0 then return 7 end      // -0.5 ulp -> tie away -> -1
    if out_q ~= -1 then return 8 end

    // Overflow check leaves *out unchanged
    out_q = 12345
    local big: i64 = 0x7fffffffffffffff
    if geom.mul_q16(&out_q, big, 131072) ~= -1 then return 9 end   // INT64_MAX * 2.0 overflows
    if out_q ~= 12345 then return 10 end

    // 2. div_q16: exact rounding, div-by-0 & overflow rejection
    if geom.div_q16(&out_q, 65536, 196608) ~= 0 then return 11 end // 1.0 / 3.0 = 21845.333 -> 21845
    if out_q ~= 21845 then return 12 end
    if geom.div_q16(&out_q, 131072, 196608) ~= 0 then return 13 end // 2.0 / 3.0 = 43690.666 -> 43691
    if out_q ~= 43691 then return 14 end
    if geom.div_q16(&out_q, -131072, 196608) ~= 0 then return 15 end
    if out_q ~= -43691 then return 16 end
    out_q = 999
    if geom.div_q16(&out_q, 65536, 0) ~= -1 then return 17 end     // div by zero
    if out_q ~= 999 then return 18 end

    // 3. pt_to_px_rect: seam-free sweep across negative & positive coordinates at 1.0x, 1.25x, 1.5x, 1.75x, 2.0x
    local scales: [5]u32
    scales[0] = 65536
    scales[1] = 81920
    scales[2] = 98304
    scales[3] = 114688
    scales[4] = 131072
    for si in 0 ..< 5 do
        local sc: u32 = scales[si]
        local prev: geom.RectI32 = { ..0 }
        local cur: geom.RectI32 = { ..0 }
        local x: i32 = -15
        if geom.pt_to_px_rect(&prev, x, -7, 3, 5, sc) ~= 0 then return 19 end
        for step in 1 ..< 12 do
            local nx: i32 = x + (step as i32) * 3
            if geom.pt_to_px_rect(&cur, nx, -7, 3, 5, sc) ~= 0 then return 20 end
            // Exact edge identity: zero 1px seam and zero 1px overlap!
            if cur.x0 ~= prev.x1 then return 21 end
            if cur.y0 ~= prev.y0 then return 22 end
            if cur.y1 ~= prev.y1 then return 23 end
            if cur.x1 < cur.x0 then return 24 end
            prev.x0 = cur.x0
            prev.y0 = cur.y0
            prev.x1 = cur.x1
            prev.y1 = cur.y1
        end
    end
    // Reject zero scale & negative extents
    local badr: geom.RectI32 = { ..0 }
    if geom.pt_to_px_rect(&badr, 0, 0, 10, 10, 0) ~= -1 then return 25 end
    if geom.pt_to_px_rect(&badr, 0, 0, -1, 10, 65536) ~= -1 then return 26 end

    // 4. checked_surface_bytes & checked_view_bytes
    if geom.checked_surface_bytes(1920, 1080, 1920, 4, 2) ~= 16588800 then return 27 end
    if geom.checked_surface_bytes(100, 100, 99, 4, 1) ~= 0 then return 28 end   // stride < w
    if geom.checked_surface_bytes(0, 100, 100, 4, 1) ~= 0 then return 29 end    // w == 0
    if geom.checked_surface_bytes(100, 100, 0x30000000, 4, 1) ~= 0 then return 30 end // row > INT32_MAX
    if geom.checked_view_bytes(10, 4, 16, 4) ~= 232 then return 31 end          // ((4-1)*16 + 10) * 4 = 232

    // 5. RectI32 helpers
    local ra: geom.RectI32 = { x0 = 10, y0 = 20, x1 = 30, y1 = 40 }
    local rb: geom.RectI32 = { x0 = 20, y0 = 30, x1 = 50, y1 = 60 }
    local rc: geom.RectI32 = { ..0 }
    if geom.rect_is_empty(&ra) then return 32 end
    if not geom.rect_contains_pt(&ra, 10, 20) then return 33 end
    if geom.rect_contains_pt(&ra, 30, 20) then return 34 end
    if not geom.rect_intersect(&rc, &ra, &rb) then return 35 end
    if rc.x0 ~= 20 or rc.y0 ~= 30 or rc.x1 ~= 30 or rc.y1 ~= 40 then return 36 end
    geom.rect_union(&rc, &ra, &rb)
    if rc.x0 ~= 10 or rc.y0 ~= 20 or rc.x1 ~= 50 or rc.y1 ~= 60 then return 37 end
    geom.rect_inflate(&rc, &ra, 2, 3)
    if rc.x0 ~= 8 or rc.y0 ~= 17 or rc.x1 ~= 32 or rc.y1 ~= 43 then return 38 end

    // 6. DamageRegion coalescer (arbitrary caller capacity, non-overlapping guarantee)
    local dmg_buf: [3]geom.RectI32
    local dmg: geom.DamageRegion = { ..0 }
    if geom.damage_init(&dmg, &dmg_buf[0], 0) ~= -1 then return 39 end
    if geom.damage_init(&dmg, &dmg_buf[0], 3) ~= 0 then return 40 end

    local d0: geom.RectI32 = { x0 = 0, y0 = 0, x1 = 10, y1 = 10 }
    local d1: geom.RectI32 = { x0 = 10, y0 = 0, x1 = 20, y1 = 10 }   // touches d0 -> merges to [0,20)x[0,10)
    local d2: geom.RectI32 = { x0 = 5, y0 = 2, x1 = 8, y1 = 6 }      // contained -> no-op
    local d3: geom.RectI32 = { x0 = 50, y0 = 50, x1 = 60, y1 = 60 }  // disjoint #2
    local d4: geom.RectI32 = { x0 = 100, y0 = 0, x1 = 110, y1 = 10 } // disjoint #3
    local d5: geom.RectI32 = { x0 = 200, y0 = 0, x1 = 210, y1 = 10 } // overflows cap=3 -> collapses to bounds

    geom.damage_add(&dmg, &d0)
    geom.damage_add(&dmg, &d1)
    geom.damage_add(&dmg, &d2)
    if dmg.count ~= 1 then return 41 end
    if dmg_buf[0].x0 ~= 0 or dmg_buf[0].x1 ~= 20 then return 43 end
    geom.damage_add(&dmg, &d3)
    geom.damage_add(&dmg, &d4)
    if dmg.count ~= 3 then return 44 end
    geom.damage_add(&dmg, &d5)
    if dmg.count ~= 1 then return 45 end
    if dmg_buf[0].x0 ~= 0 or dmg_buf[0].x1 ~= 210 or dmg_buf[0].y1 ~= 60 then return 46 end

    geom.damage_clear(&dmg)
    if dmg.count ~= 0 then return 47 end

    return 42
end
end
EOF

"$HYDRO" compile "$TMP/geom_tests.hydro" -I "$ROOT" -o "$TMP/geom_tests.asm"

cat > "$TMP/harness.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/gfx/geom.asm" as geom
import "geom_tests.asm" as app

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=0)

emit geom.text
emit app.text

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 1024
    noreturn
end

_start:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        invoke app.run_all
        a0 := r0
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

align 0x1000
text_end:
rw_start:
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts -I "$ROOT" -I "$TMP" "$TMP/harness.asm" >/dev/null

# Run on x86_64
if [ "$HOST_ARCH" = "x86_64" ]; then
    "$KY" build --target sysv_x64 -I "$ROOT" -I "$TMP" "$TMP/harness.asm" -o "$TMP/run_x64"
    chmod +x "$TMP/run_x64"
    set +e; "$TMP/run_x64"; rc=$?; set -e
    if [ "$rc" -ne 42 ]; then echo "FAIL: x86_64 geom test exited $rc (expected 42)"; exit 1; fi
    echo "PASS: x86_64 native execution passed (exit 42)."
fi

# Run on aarch64 (native or qemu-aarch64)
QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
if [ "$HOST_ARCH" = "aarch64" ] || [ -n "$QEMU_A64" ]; then
    "$KY" build --target aapcs64 -I "$ROOT" -I "$TMP" "$TMP/harness.asm" -o "$TMP/run_a64"
    chmod +x "$TMP/run_a64"
    set +e
    if [ "$HOST_ARCH" = "aarch64" ]; then "$TMP/run_a64"; rc=$?; else "$QEMU_A64" "$TMP/run_a64"; rc=$?; fi
    set -e
    if [ "$rc" -ne 42 ]; then echo "FAIL: aarch64 geom test exited $rc (expected 42)"; exit 1; fi
    echo "PASS: aarch64 execution passed (exit 42)."
fi

echo "=== ALL STD/GFX/GEOM TESTS PASSED ==="
