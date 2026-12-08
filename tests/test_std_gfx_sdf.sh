#!/usr/bin/env bash
# tests/test_std_gfx_sdf.sh — Dual-arch verification of std/gfx/sdf.asm (#73)
# Verifies: 0-byte import guarantee, zero syscalls, 41/41 PROVEN contracts on sysv_x64 + aapcs64,
# Hydro interop (with canonical diamond blit.BlitSurface identity), and live dual-arch execution
# of disc+ring zero-halo invariant, vgrad round-rect, single-pass bezel, long thin aa_seg16,
# order-independence, and hollow drop shadow.
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/kyogre"
HYDRO="$ROOT/hydro"
HOST_ARCH="$(uname -m)"

TMP="$(mktemp -d /tmp/opencode/test_std_gfx_sdf.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import Guarantee & Freestanding Check ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/gfx/sdf.asm" as sdf
EOF
for target in aapcs64 sysv_x64; do
    "$KY" build --target "$target" -I "$ROOT" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target"
        exit 1
    fi
done
if grep -qE '\b(svc|syscall|sys_trap)\b' "$ROOT/std/gfx/sdf.asm"; then
    echo "FAIL: std/gfx/sdf.asm must have 0 syscall instructions"; exit 1
fi
echo "PASS: std/gfx/sdf.asm emits 0 bytes on import and has 0 syscalls."

echo "=== 2. Dual-Arch Contract Verification ==="
cat > "$TMP/chk_sdf.asm" <<'EOF'
import "std/gfx/blit.asm" as blit
import "std/gfx/sdf.asm" as sdf
if_arch x86
    bits 64
end
org 0x400000
emit blit.text
emit sdf.text
EOF
OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts -I "$ROOT" "$TMP/chk_sdf.asm" 2>&1)
OK_CNT=$(printf '%s\n' "$OUT" | grep -c '41 proven, 0 violated, 0 unproven, 0 findings' || true)
if [ "$OK_CNT" -ne 2 ]; then
    printf '%s\n' "$OUT"
    echo "FAIL: expected 41 proven, 0 findings on BOTH sysv_x64 and aapcs64"
    exit 1
fi
echo "PASS: kyogre check blit.asm + sdf.asm (sysv_x64 + aapcs64) -> 41/41 PROVEN, 0 findings."

echo "=== 3. Hydro Interop + Dual-Arch Runtime Verification ==="
if [ ! -x "$HYDRO" ]; then
    "$KY" build --target sysv_x64 -I "$ROOT" "$ROOT/tools/hydro/hydro.asm" -o "$TMP/hydro_tmp"
    chmod +x "$TMP/hydro_tmp"
    HYDRO="$TMP/hydro_tmp"
fi

cat > "$TMP/sdf_tests.hydro" <<'EOF'
import "std/gfx/blit.asm" as blt
import "std/gfx/sdf.asm" as sdf

region text
export function run_sdf_all(pix_a: *u32, pix_b: *u32): u64
    // 1. Scalar primitives: isqrt64_round, sdf_cov16, sdf_combine2, sdf_smoothstep_inv
    if sdf.isqrt64_round(0) ~= 0 then return 1 end
    if sdf.isqrt64_round(15) ~= 4 then return 2 end       // sqrt(15)=3.87 -> rounds to 4
    if sdf.isqrt64_round(12) ~= 3 then return 3 end       // sqrt(12)=3.46 -> rounds to 3
    if sdf.sdf_cov16(-8) ~= 255 then return 4 end
    if sdf.sdf_cov16(0) ~= 128 then return 5 end
    if sdf.sdf_cov16(8) ~= 0 then return 6 end
    if sdf.sdf_combine2(0xff336699, 128, 0xff336699, 127) ~= 0xff336699 then return 7 end
    if sdf.sdf_smoothstep_inv(0) ~= 255 then return 8 end
    if sdf.sdf_smoothstep_inv(128) ~= 128 then return 9 end
    if sdf.sdf_smoothstep_inv(256) ~= 0 then return 10 end
    // Monotonicity of smoothstep_inv
    local prev_s: u32 = 255
    for u in 1 ..< 257 do
        local cur_s: u32 = sdf.sdf_smoothstep_inv(u as u32)
        if cur_s > prev_s then return 11 end
        prev_s = cur_s
    end

    local surf_a: blt.BlitSurface = { ..0 }
    local surf_b: blt.BlitSurface = { ..0 }
    if blt.blit_surface_init(&surf_a, pix_a, 32, 32, 32) ~= 0 then return 12 end
    if blt.blit_surface_init(&surf_b, pix_b, 32, 32, 32) ~= 0 then return 13 end

    // 2. sdf_disc_ring: ZERO double-blend halo proof!
    // Identical opaque fill & rim paint over transparent background MUST be bit-identical
    // for rim16=0, rim16=8 (0.5pt at 1x), and rim16=16 (1.0px at 2x)!
    blt.fill_rect(&surf_a, 0, 0, 32, 32, 0x00000000)
    blt.fill_rect(&surf_b, 0, 0, 32, 32, 0x00000000)
    local d_ref: sdf.SdfDiscRing = { cx16 = 256, cy16 = 256, r16 = 120, rim16 = 0, fill_premul = 0xff336699, rim_premul = 0xff336699 }
    local d_r8:  sdf.SdfDiscRing = { cx16 = 256, cy16 = 256, r16 = 120, rim16 = 8, fill_premul = 0xff336699, rim_premul = 0xff336699 }
    sdf.sdf_disc_ring(&surf_a, &d_ref)
    sdf.sdf_disc_ring(&surf_b, &d_r8)
    for i in 0 ..< 1024 do
        if pix_a[i] ~= pix_b[i] then return 14 end
    end
    blt.fill_rect(&surf_b, 0, 0, 32, 32, 0x00000000)
    local d_r16: sdf.SdfDiscRing = { cx16 = 256, cy16 = 256, r16 = 120, rim16 = 16, fill_premul = 0xff336699, rim_premul = 0xff336699 }
    sdf.sdf_disc_ring(&surf_b, &d_r16)
    for i in 0 ..< 1024 do
        if pix_a[i] ~= pix_b[i] then return 15 end
    end
    // Center pixel must be exact opaque fill; outer corner must be transparent
    if pix_a[16 * 32 + 16] ~= 0xff336699 then return 16 end
    if pix_a[0] ~= 0x00000000 then return 17 end

    // Distinct rim color: center is fill (red), rim pixel (23, 16) at dist=120 has rim (white)
    blt.fill_rect(&surf_a, 0, 0, 32, 32, 0xff000000)
    local d_rim: sdf.SdfDiscRing = { cx16 = 256, cy16 = 256, r16 = 128, rim16 = 16, fill_premul = 0xffff0000, rim_premul = 0xffffffff }
    sdf.sdf_disc_ring(&surf_a, &d_rim)
    if pix_a[16 * 32 + 16] ~= 0xffff0000 then return 18 end
    // Pixel (23, 16) center is at x16=376, dist=120, d_outer=-8 (co=255), d_inner=+8 (ci=0) -> 100% rim!
    if pix_a[16 * 32 + 23] ~= 0xffffffff then return 19 end

    // 3. sdf_round_rect_vgrad: top/bottom stops, rounded corner AA
    blt.fill_rect(&surf_a, 0, 0, 32, 32, 0xff000000)
    local vg: sdf.SdfRoundRectVGrad = { x = 4, y = 4, w = 24, h = 24, r16 = 64, top_premul = 0xff204080, bot_premul = 0xff80c0ff }
    sdf.sdf_round_rect_vgrad(&surf_a, &vg)
    if pix_a[4 * 32 + 4] ~= 0xff000000 then return 20 end   // outside r=4 corner
    if pix_a[4 * 32 + 16] ~= 0xff204080 then return 21 end  // exact top stop
    if pix_a[27 * 32 + 16] ~= 0xff80c0ff then return 22 end // exact bottom stop

    // 4. sdf_round_rect_bezel: vgrad + border + top specular + outer shadow in single pass
    blt.fill_rect(&surf_a, 0, 0, 32, 32, 0xffffffff)
    local bz: sdf.SdfRoundRectBezel = {
        x = 6, y = 6, w = 20, h = 18, r16 = 64, border16 = 16,
        top_premul = 0xff404040, bot_premul = 0xff202020,
        border_premul = 0xff101010, spec_premul = 0x80808080,
        sh_dx16 = 0, sh_dy16 = 32, sh_blur16 = 48, sh_premul = 0x80000000
    }
    sdf.sdf_round_rect_bezel(&surf_a, &bz)
    // Border top pixel (16, 6) should be dark border 0xff101010
    if pix_a[6 * 32 + 16] ~= 0xff101010 then return 23 end
    // Top specular row (16, 7) must be brighter than row below it (16, 8)
    local r_spec: u32 = pix_a[7 * 32 + 16] & 255
    local r_body: u32 = pix_a[8 * 32 + 16] & 255
    if r_spec <= r_body then return 24 end
    // Shadow pixel below bezel (16, 25) must be darker than white background 0xff
    local r_sh: u32 = pix_a[25 * 32 + 16] & 255
    if r_sh >= 255 then return 25 end

    // 5. sdf_aa_seg16: order independence (a->b == b->a) + long thin segment with ZERO gaps!
    blt.fill_rect(&surf_a, 0, 0, 32, 32, 0xff000000)
    blt.fill_rect(&surf_b, 0, 0, 32, 32, 0xff000000)
    local seg1: sdf.SdfSeg16 = { x0_16 = 48, y0_16 = 64, x1_16 = 448, y1_16 = 384, hw16 = 16, premul_argb = 0xffffffff }
    local seg2: sdf.SdfSeg16 = { x0_16 = 448, y0_16 = 384, x1_16 = 48, y1_16 = 64, hw16 = 16, premul_argb = 0xffffffff }
    sdf.sdf_aa_seg16(&surf_a, &seg1)
    sdf.sdf_aa_seg16(&surf_b, &seg2)
    for i in 0 ..< 1024 do
        if pix_a[i] ~= pix_b[i] then return 26 end
    end
    // Very long thin horizontal segment (-160000..+160000 = 20,000 pixels long!) across y=16 -> ZERO gaps!
    blt.fill_rect(&surf_a, 0, 0, 32, 32, 0xff000000)
    local long_seg: sdf.SdfSeg16 = { x0_16 = -160000, y0_16 = 264, x1_16 = 160000, y1_16 = 264, hw16 = 8, premul_argb = 0xffffffff }
    sdf.sdf_aa_seg16(&surf_a, &long_seg)
    for x in 0 ..< 32 do
        if pix_a[x + 512] ~= 0xffffffff then return 27 end
    end
    // hw16 == 0 draws nothing
    blt.fill_rect(&surf_a, 0, 0, 32, 32, 0xff123456)
    local z_seg: sdf.SdfSeg16 = { x0_16 = 0, y0_16 = 0, x1_16 = 512, y1_16 = 512, hw16 = 0, premul_argb = 0xffffffff }
    sdf.sdf_aa_seg16(&surf_a, &z_seg)
    if pix_a[16 * 32 + 16] ~= 0xff123456 then return 28 end

    // 6. sdf_round_rect_shadow: hollow interior untouched + smooth exterior falloff + zero-blur unoffset no-op
    blt.fill_rect(&surf_a, 0, 0, 32, 32, 0xffffffff)
    local sh_noop: sdf.SdfRoundRectShadow = { x = 8, y = 8, w = 16, h = 16, r16 = 32, dx16 = 0, dy16 = 0, blur16 = 0, shadow_premul = 0x80000000 }
    sdf.sdf_round_rect_shadow(&surf_a, &sh_noop)
    for i in 0 ..< 1024 do
        if pix_a[i] ~= 0xffffffff then return 29 end
    end

    local sh: sdf.SdfRoundRectShadow = { x = 8, y = 8, w = 16, h = 16, r16 = 32, dx16 = 0, dy16 = 32, blur16 = 64, shadow_premul = 0x80000000 }
    sdf.sdf_round_rect_shadow(&surf_a, &sh)
    // Interior core pixel (16, 16) MUST be 100% untouched white (hollow knockout!)
    if pix_a[16 * 32 + 16] ~= 0xffffffff then return 30 end
    // Exterior shadow below object (y=25, 26, 27, 28, 30) must darken and fade monotonically back toward 255
    local s0: u32 = pix_a[25 * 32 + 16] & 255
    local s1: u32 = pix_a[27 * 32 + 16] & 255
    local s2: u32 = pix_a[30 * 32 + 16] & 255
    if s0 >= 255 then return 31 end
    if s1 < s0 then return 32 end
    if s2 ~= 255 then return 33 end

    return 42
end
end
EOF

"$HYDRO" compile "$TMP/sdf_tests.hydro" -I "$ROOT" -o "$TMP/sdf_tests.asm"

cat > "$TMP/harness.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/gfx/blit.asm" as blit
import "std/gfx/sdf.asm" as sdf
import "sdf_tests.asm" as app

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=8192)

emit blit.text
emit sdf.text
emit app.text

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 4096
    noreturn
end

_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        addr.near @a0, rw_pix_a
        addr.near @a1, rw_pix_b
        invoke app.run_sdf_all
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
rw_pix_a = rw_start
rw_pix_b = rw_start + 4096
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts -I "$ROOT" -I "$TMP" "$TMP/harness.asm" >/dev/null
"$KY" build --target sysv_x64 -I "$ROOT" -I "$TMP" "$TMP/harness.asm" -o "$TMP/sdf_x64"
"$KY" build --target aapcs64  -I "$ROOT" -I "$TMP" "$TMP/harness.asm" -o "$TMP/sdf_a64"
chmod +x "$TMP/sdf_x64" "$TMP/sdf_a64"

if [ "$HOST_ARCH" = "x86_64" ]; then
    set +e; "$TMP/sdf_x64"; rc=$?; set -e
    if [ "$rc" -ne 42 ]; then echo "FAIL: x86_64 sdf test exited $rc (expected 42)"; exit 1; fi
    echo "PASS: x86_64 native execution passed (exit 42)."
fi

QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
if [ "$HOST_ARCH" = "aarch64" ] || [ -n "$QEMU_A64" ]; then
    set +e
    if [ "$HOST_ARCH" = "aarch64" ]; then "$TMP/sdf_a64"; rc=$?; else "$QEMU_A64" "$TMP/sdf_a64"; rc=$?; fi
    set -e
    if [ "$rc" -ne 42 ]; then echo "FAIL: aarch64 sdf test exited $rc (expected 42)"; exit 1; fi
    echo "PASS: aarch64 execution passed (exit 42)."
fi

echo "=== ALL STD/GFX/SDF TESTS PASSED ==="
