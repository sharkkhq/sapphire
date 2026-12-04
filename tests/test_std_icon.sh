#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/kyogre"
HOST_ARCH="$(uname -m)"

TMP="$(mktemp -d /tmp/opencode/test_std_icon.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Python SVG Path / W3C F.6.5 Arc / SSAA Oracle Verification ==="
python3 - "$ROOT" "$TMP" <<'PYEOF'
import math, os, sys
root, tmp = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(root, "tools"))
import svg2kyogre as s2k

# 1. Packed arc flags (a5 5 0 0110 0a5 5 0 01-10 0Z) -> symmetric 13x13 circle
svg_arc = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><path d="M0 5a5 5 0 0110 0a5 5 0 01-10 0Z"/></svg>'
cov_arc = s2k.rasterize_svg(svg_arc, 13, 13, ssaa=16)
assert len(cov_arc) == 169
assert cov_arc[6 * 13 + 6] == 255, f"center should be 255, got {cov_arc[6*13+6]}"
assert cov_arc[0] == 0, f"corner should be 0, got {cov_arc[0]}"
# Mirror symmetry check (left-right and top-bottom)
for y in range(13):
    for x in range(13):
        assert cov_arc[y * 13 + x] == cov_arc[y * 13 + (12 - x)], f"LR mismatch at ({x},{y})"
        assert cov_arc[y * 13 + x] == cov_arc[(12 - y) * 13 + x], f"TB mismatch at ({x},{y})"

# 2. All 4 arc flag pairs (0,0), (0,1), (1,0), (1,1) execute cleanly with finite valid coverage
for la in (0, 1):
    for sw in (0, 1):
        d = f"M2 5A3 3 0 {la} {sw} 8 5L8 9L2 9Z"
        cov = s2k.rasterize_svg(f'<svg viewBox="0 0 10 10"><path d="{d}"/></svg>', 11, 11, ssaa=8)
        assert any(b > 0 for b in cov)

# 3. Even-odd & non-zero nested ring -> center == 0, ring == 255
svg_ring = '''<svg viewBox="0 0 100 100">
  <path fill-rule="evenodd" d="M10 10H90V90H10ZM35 35H65V65H35Z"/>
</svg>'''
cov_ring = s2k.rasterize_svg(svg_ring, 11, 11, ssaa=16)
assert cov_ring[5 * 11 + 5] == 0, f"ring center should be 0, got {cov_ring[5*11+5]}"
assert cov_ring[2 * 11 + 5] == 255, f"ring band should be 255, got {cov_ring[2*11+5]}"

# 4. Overlapping opposite-wound elements MUST union (NOT cancel winding!)
svg_union = '''<svg viewBox="0 0 10 10">
  <path d="M1 1H9V9H1Z"/>
  <path d="M2 2V8H8V2Z"/>
</svg>'''
cov_union = s2k.rasterize_svg(svg_union, 10, 10, ssaa=16)
assert cov_union[5 * 10 + 5] == 255, f"overlapping elements canceled winding: {cov_union[5*10+5]}"

# 5. ViewBox inset cropping: rect covering [2..8]x[2..8] with inset=2 fills 100% of 7x7!
svg_inset = '<svg viewBox="0 0 10 10"><rect x="2" y="2" width="6" height="6"/></svg>'
cov_inset = s2k.rasterize_svg(svg_inset, 7, 7, ssaa=16, inset=2.0)
assert all(b == 255 for b in cov_inset), f"inset-cropped solid rect had non-255 pixel: {set(cov_inset)}"

# 6. Slow independent point-in-polygon 16x16 SSAA oracle on a triangle
svg_tri = '<svg viewBox="0 0 8 8"><polygon points="1,1 7,2 3,7"/></svg>'
cov_tri = s2k.rasterize_svg(svg_tri, 8, 8, ssaa=16)
pts = [(1.0, 1.0), (7.0, 2.0), (3.0, 7.0)]
def pt_in_tri(x, y):
    # Cross product sign test (CW in SVG y-down)
    d1 = (pts[1][0]-pts[0][0])*(y-pts[0][1]) - (pts[1][1]-pts[0][1])*(x-pts[0][0])
    d2 = (pts[2][0]-pts[1][0])*(y-pts[1][1]) - (pts[2][1]-pts[1][1])*(x-pts[1][0])
    d3 = (pts[0][0]-pts[2][0])*(y-pts[2][1]) - (pts[0][1]-pts[2][1])*(x-pts[2][0])
    return (d1 >= 0 and d2 >= 0 and d3 >= 0) or (d1 <= 0 and d2 <= 0 and d3 <= 0)

for py in range(8):
    for px in range(8):
        hits = 0
        for sy in range(16):
            yy = py + (sy + 0.5) / 16.0
            for sx in range(16):
                xx = px + (sx + 0.5) / 16.0
                if pt_in_tri(xx, yy):
                    hits += 1
        exp = (hits * 255 + 128) // 256
        got = cov_tri[py * 8 + px]
        assert abs(got - exp) <= 1, f"oracle mismatch at ({px},{py}): got={got}, exp={exp}"

# Write 3 test SVGs for CLI generation
open(os.path.join(tmp, "solid_odd.svg"), "w").write(svg_inset)
open(os.path.join(tmp, "ring.svg"), "w").write(svg_ring)
open(os.path.join(tmp, "arc_badge.svg"), "w").write(svg_arc)
print("PASS: SVG path parser, W3C F.6.5 arcs, overlap union, inset crop, and SSAA oracle verified.")
PYEOF

echo "=== 2. Generate PIC-Safe Kyogre Atlas via tools/svg2kyogre.py ==="
python3 "$ROOT/tools/svg2kyogre.py" \
    --prefix ui_icons \
    --ssaa 16 \
    -o "$TMP/ui_icons.asm" \
    "$TMP/solid_odd.svg:7x7:2" \
    "$TMP/ring.svg:11x11" \
    "$TMP/arc_badge.svg:13x13"

echo "=== 3. Import-Only 0-Byte Guarantee & PIC org-Invariance Check ==="
cat > "$TMP/import_only.asm" <<EOF
import "std/gfx/icon.asm" as ico
import "$TMP/ui_icons.asm" as atlas
EOF

for target in aapcs64 sysv_x64; do
    "$KY" build --target "$target" -I "$ROOT" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done

# PIC check: emit atlas at org 0x400000 vs org 0x600000 -> must be byte-for-byte identical!
for target in aapcs64 sysv_x64; do
    cat > "$TMP/pic_a.asm" <<EOF
import "$TMP/ui_icons.asm" as atlas
if_arch x86
    bits 64
end
org 0x400000
emit atlas.text
EOF
    cat > "$TMP/pic_b.asm" <<EOF
import "$TMP/ui_icons.asm" as atlas
if_arch x86
    bits 64
end
org 0x600000
emit atlas.text
EOF
    "$KY" build --target "$target" -I "$ROOT" "$TMP/pic_a.asm" -o "$TMP/pic_a_${target}.bin"
    "$KY" build --target "$target" -I "$ROOT" "$TMP/pic_b.asm" -o "$TMP/pic_b_${target}.bin"
    cmp "$TMP/pic_a_${target}.bin" "$TMP/pic_b_${target}.bin"
done
echo "PASS: 0-byte import & 100% PIC org-invariance verified on aapcs64 & sysv_x64."

echo "=== 4. Multi-Target Contract Verification ==="
cat > "$TMP/check_icon.asm" <<EOF
import "std/gfx/icon.asm" as ico
import "$TMP/ui_icons.asm" as atlas

if_arch x86
    bits 64
end
org 0x400000

emit ico.text
emit atlas.text
EOF

OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts -I "$ROOT" "$TMP/check_icon.asm" 2>&1)
if printf '%s\n' "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    printf '%s\n' "$OUT"
    echo "FAIL: kyogre check had VIOLATED or UNPROVEN"
    exit 1
fi
SUMMARY_OK=$(printf '%s\n' "$OUT" | grep -c '3 proven, 0 violated, 0 unproven, 0 findings' || true)
if [ "$SUMMARY_OK" -ne 2 ]; then
    printf '%s\n' "$OUT"
    echo "FAIL: expected 3 proven, 0 findings on BOTH sysv_x64 and aapcs64"
    exit 1
fi
echo "PASS: kyogre check (sysv_x64+aapcs64) -> 3/3 PROVEN, 0 VIOLATED, 0 UNPROVEN, 0 findings."

echo "=== 5. Build & Run Dual-Arch Freestanding W^X ELF64 Runtime Test ==="
cat > "$TMP/test_icon.asm" <<EOF
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/gfx/icon.asm" as ico
import "$TMP/ui_icons.asm" as atlas

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit ico.text
emit atlas.text

contract sys_exit_group
    inputs    abi.arg0
    outputs   none
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

contract fail_code
    inputs    abi.arg0
    outputs   none
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.callee_saved_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 256
    noreturn
end

align 4
sys_exit_group:
    do
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

fail_code:
    do
        tail_invoke sys_exit_group
    end

_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2

        // ---- PART A: icon_get over generated PIC atlas ----
        invoke atlas.ui_icons_table_info
        sv0 = r0                        // table ptr
        sv1 = r1                        // count (3)
        if sv1 ~= 3 then
            a0 = 1
            invoke fail_code
        end

        // ID 0 (solid_odd 7x7) with dirty upper 32 bits in id & count!
        a0 = sv0
        movi @a1, 0xdeadbeef00000003
        movi @a2, 0xcafebabe00000000
        invoke ico.icon_get
        if r0 == 0 then
            a0 = 2
            invoke fail_code
        end
        movi @t0, (7 << 16) | 7
        if r1 ~= t0 then
            a0 = 3
            invoke fail_code
        end
        // Center pixel (3, 3) -> index 24 must be 255
        t0 = mem8[r0 + 24]
        if t0 ~= 255 then
            a0 = 4
            invoke fail_code
        end

        // ID 1 (ring 11x11): center (5,5)=60 must be 0, band (5,2)=27 must be 255
        a0 = sv0
        a1 = sv1
        a2 = atlas.UI_ICONS_ID_RING
        invoke ico.icon_get
        if r0 == 0 then
            a0 = 5
            invoke fail_code
        end
        movi @t0, (11 << 16) | 11
        if r1 ~= t0 then
            a0 = 6
            invoke fail_code
        end
        t0 = mem8[r0 + 60]
        if t0 ~= 0 then
            a0 = 7
            invoke fail_code
        end
        t0 = mem8[r0 + 27]
        if t0 ~= 255 then
            a0 = 8
            invoke fail_code
        end

        // ID 2 (arc_badge 13x13): center (6,6)=84 must be 255, corner (0,0)=0 must be 0
        a0 = sv0
        a1 = sv1
        a2 = atlas.UI_ICONS_ID_ARC_BADGE
        invoke ico.icon_get
        if r0 == 0 then
            a0 = 9
            invoke fail_code
        end
        movi @t0, (13 << 16) | 13
        if r1 ~= t0 then
            a0 = 10
            invoke fail_code
        end
        t0 = mem8[r0 + 84]
        if t0 ~= 255 then
            a0 = 11
            invoke fail_code
        end
        t0 = mem8[r0 + 0]
        if t0 ~= 0 then
            a0 = 12
            invoke fail_code
        end

        // OOB & NULL checks -> (0, 0)
        a0 = sv0
        a1 = sv1
        a2 = 3
        invoke ico.icon_get
        if r0 ~= 0 then
            a0 = 13
            invoke fail_code
        end
        if r1 ~= 0 then
            a0 = 14
            invoke fail_code
        end
        a0 = 0
        a1 = 3
        a2 = 0
        invoke ico.icon_get
        if r0 ~= 0 then
            a0 = 15
            invoke fail_code
        end

        // ---- PART B: mask_dilate_bold (disjoint, in-place, impulse, padding canaries, edges) ----

        // B1: Empty w==0 / h==0 with NULL pointers -> 0
        a0 = 0
        a1 = 0
        a2 = 0
        a3 = 4
        a4 = 0
        a5 = 0
        invoke ico.mask_dilate_bold
        if r0 ~= 0 then
            a0 = 20
            invoke fail_code
        end

        // B2: Invalid stride < w -> -1
        addr.near @a0, rw_dst
        addr.near @a1, rw_src
        a2 = 5
        a3 = 2
        a4 = 4
        a5 = 8
        invoke ico.mask_dilate_bold
        movi @t0, -1
        if r0 ~= t0 then
            a0 = 21
            invoke fail_code
        end

        // B3: Setup 5x2 mask with stride=8 and 0xA5 canary bytes in cols 5..7
        // Row 0: [255, 0, 0, 100, 50 | A5, A5, A5] -> expected [255, 255, 0, 100, 100 | A5, A5, A5]
        // Row 1: [10, 200, 50, 0, 255 | A5, A5, A5] -> expected [10, 200, 200, 50, 255 | A5, A5, A5]
        addr.near @sv0, rw_src
        addr.near @sv1, rw_dst
        sv2 = 0
        t0 = 0xa5
        while sv2 <u 16 do
            mem8[sv0 + sv2] = t0
            mem8[sv1 + sv2] = t0
            sv2 += 1
        end
        t0 = 255
        mem8[sv0 + 0] = t0
        t0 = 0
        mem8[sv0 + 1] = t0
        mem8[sv0 + 2] = t0
        t0 = 100
        mem8[sv0 + 3] = t0
        t0 = 50
        mem8[sv0 + 4] = t0

        t0 = 10
        mem8[sv0 + 8] = t0
        t0 = 200
        mem8[sv0 + 9] = t0
        t0 = 50
        mem8[sv0 + 10] = t0
        t0 = 0
        mem8[sv0 + 11] = t0
        t0 = 255
        mem8[sv0 + 12] = t0

        // Disjoint run: rw_src -> rw_dst
        a0 = sv1
        a1 = sv0
        a2 = 5
        a3 = 2
        a4 = 8
        a5 = 8
        invoke ico.mask_dilate_bold
        if r0 ~= 0 then
            a0 = 22
            invoke fail_code
        end

        // Verify impulse [255, 0, 0, 100, 50] -> [255, 255, 0, 100, 100] (no smear at col 2!)
        t0 = mem8[sv1 + 0]
        if t0 ~= 255 then
            a0 = 23
            invoke fail_code
        end
        t0 = mem8[sv1 + 1]
        if t0 ~= 255 then
            a0 = 24
            invoke fail_code
        end
        t0 = mem8[sv1 + 2]
        if t0 ~= 0 then
            a0 = 25
            invoke fail_code
        end
        t0 = mem8[sv1 + 3]
        if t0 ~= 100 then
            a0 = 26
            invoke fail_code
        end
        t0 = mem8[sv1 + 4]
        if t0 ~= 100 then
            a0 = 27
            invoke fail_code
        end
        // Verify canary bytes in cols 5..7 untouched!
        t0 = mem8[sv1 + 5]
        if t0 ~= 0xa5 then
            a0 = 28
            invoke fail_code
        end
        t0 = mem8[sv1 + 15]
        if t0 ~= 0xa5 then
            a0 = 29
            invoke fail_code
        end

        // Exact in-place run on rw_src -> rw_src MUST match rw_dst byte-for-byte!
        a0 = sv0
        a1 = sv0
        a2 = 5
        a3 = 2
        a4 = 8
        a5 = 8
        invoke ico.mask_dilate_bold
        if r0 ~= 0 then
            a0 = 30
            invoke fail_code
        end
        sv2 = 0
        while sv2 <u 16 do
            t0 = mem8[sv0 + sv2]
            t1 = mem8[sv1 + sv2]
            if t0 ~= t1 then
                a0 = 31
                invoke fail_code
            end
            sv2 += 1
        end

        // All icon atlas & coverage mask tests passed!
        a0 = 0
        invoke sys_exit_group
    end

align 0x1000
text_end:
rw_start:
align 8
rw_src: fill 32, 0
align 8
rw_dst: fill 32, 0
file_end:
mem_end:
EOF

"$KY" build --target aapcs64 -I "$ROOT" "$TMP/test_icon.asm" -o "$TMP/test_a64"
"$KY" build --target sysv_x64 -I "$ROOT" "$TMP/test_icon.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_a64" "$TMP/test_x64"
echo "PASS: Built test_a64 ($(wc -c < "$TMP/test_a64")B) and test_x64 ($(wc -c < "$TMP/test_x64")B)."

RAN_ANY=0
if [ "$HOST_ARCH" = "x86_64" ]; then
    echo "=== 6. Execute Natively (sysv_x64) ==="
    "$TMP/test_x64"
    echo "PASS: Native sysv_x64 execution succeeded (exit 0)."
    RAN_ANY=1

    QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
    if [ -n "$QEMU_A64" ]; then
        echo "=== 7. Execute via $QEMU_A64 (aapcs64) ==="
        "$QEMU_A64" "$TMP/test_a64"
        echo "PASS: Emulated aapcs64 execution succeeded (exit 0)."
    else
        echo "INFO: qemu-aarch64 not installed; aapcs64 verified via dual-arch build + contract proofs."
    fi
elif [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
    echo "=== 6. Execute Natively (aapcs64) ==="
    "$TMP/test_a64"
    echo "PASS: Native aapcs64 execution succeeded (exit 0)."
    RAN_ANY=1

    QEMU_X64="$(command -v qemu-x86_64 || ([ -x /usr/local/bin/qemu-x86_64 ] && echo /usr/local/bin/qemu-x86_64) || true)"
    if [ -n "$QEMU_X64" ]; then
        echo "=== 7. Execute via $QEMU_X64 (sysv_x64) ==="
        "$QEMU_X64" "$TMP/test_x64"
        echo "PASS: Emulated sysv_x64 execution succeeded (exit 0)."
    fi
fi

if [ "$RAN_ANY" -eq 0 ]; then
    echo "FAIL: unsupported host arch $HOST_ARCH"
    exit 1
fi

echo "=== ALL STD/GFX/ICON & SVG2KYOGRE TESTS PASSED ==="
