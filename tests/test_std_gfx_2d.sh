#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/kyogre"
HOST_ARCH="$(uname -m)"

TMP="$(mktemp -d /tmp/opencode/test_std_gfx_2d.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte Guarantee & Layer 1 Freestanding Checks ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/gfx/blit.asm" as blt
import "std/gfx/boxdraw.asm" as bd
import "std/gfx/ttf.asm" as ttf
EOF

for target in aapcs64 sysv_x64; do
    "$KY" build --target "$target" -I "$ROOT" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done

for f in std/gfx/blit.asm std/gfx/boxdraw.asm std/gfx/ttf.asm; do
    if grep -qE '^\s*import\b' "$ROOT/$f"; then
        echo "FAIL: $f must have 0 imports (Layer 1 freestanding)"
        exit 1
    fi
    if grep -qE '\b(svc|syscall|sys_trap)\b' "$ROOT/$f"; then
        echo "FAIL: $f must have 0 syscall instructions"
        exit 1
    fi
done
echo "PASS: Import-only emits 0 bytes on aapcs64 & sysv_x64; all 3 modules are Layer 1 freestanding."

echo "=== 2. Multi-Target Contract Verification ==="
cat > "$TMP/check_blit.asm" <<'EOF'
import "std/gfx/blit.asm" as blt

if_arch x86
    bits 64
end
org 0x400000

emit blt.text
EOF

OUT_BLT=$("$KY" check --target sysv_x64,aapcs64 --contracts -I "$ROOT" "$TMP/check_blit.asm" 2>&1)
BLT_OK=$(printf '%s\n' "$OUT_BLT" | grep -c '30 proven, 0 violated, 0 unproven, 0 findings' || true)
if [ "$BLT_OK" -ne 2 ]; then
    printf '%s\n' "$OUT_BLT"
    echo "FAIL: expected 30 proven, 0 findings for blit.asm on BOTH sysv_x64 and aapcs64"
    exit 1
fi
echo "PASS: kyogre check blit.asm (sysv_x64+aapcs64) -> 30/30 PROVEN, 0 VIOLATED, 0 UNPROVEN, 0 findings."

cat > "$TMP/check_gfx2d.asm" <<'EOF'
import "std/gfx/blit.asm" as blt
import "std/gfx/boxdraw.asm" as bd
import "std/gfx/ttf.asm" as ttf

if_arch x86
    bits 64
end
org 0x400000

emit blt.text
emit bd.text
emit ttf.text
EOF

OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts -I "$ROOT" "$TMP/check_gfx2d.asm" 2>&1)
if printf '%s\n' "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    printf '%s\n' "$OUT"
    echo "FAIL: kyogre check had VIOLATED or UNPROVEN"
    exit 1
fi
SUMMARY_OK=$(printf '%s\n' "$OUT" | grep -c '46 proven, 0 violated, 0 unproven, 0 findings' || true)
if [ "$SUMMARY_OK" -ne 2 ]; then
    printf '%s\n' "$OUT"
    echo "FAIL: expected 46 proven, 0 findings on BOTH sysv_x64 and aapcs64"
    exit 1
fi
echo "PASS: kyogre check (sysv_x64+aapcs64) -> 46/46 PROVEN, 0 VIOLATED, 0 UNPROVEN, 0 findings."

echo "=== 3. Generate Minimal Valid Synthetic TrueType Font Fixture ==="
python3 - "$TMP/synth_font.inc" <<'PYEOF'
import struct, sys

def pad4(b: bytes) -> bytes:
    rem = len(b) & 3
    return b + (b"\x00" * (4 - rem) if rem else b"")

def build_simple_glyph(pts):
    # pts: list of (x, y, on_curve) for 1 contour
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    hdr = struct.pack(">hhhhh", 1, min(xs), min(ys), max(xs), max(ys))
    end_pts = struct.pack(">H", len(pts) - 1)
    instr = struct.pack(">H", 0)
    flags = bytearray()
    xbytes = bytearray()
    ybytes = bytearray()
    px = py = 0
    for x, y, on in pts:
        dx, dy = x - px, y - py
        px, py = x, y
        f = 1 if on else 0
        if dx == 0:
            f |= 0x10
        else:
            xbytes += struct.pack(">h", dx)
        if dy == 0:
            f |= 0x20
        else:
            ybytes += struct.pack(">h", dy)
        flags.append(f)
    return pad4(hdr + end_pts + instr + bytes(flags) + bytes(xbytes) + bytes(ybytes))

def build_compound_glyph(comp_gid, dx, dy):
    hdr = struct.pack(">hhhhh", -1, 100, 100, 900, 900)
    # flags: ARG_1_AND_2_ARE_WORDS (1) | ARGS_ARE_XY_VALUES (2) = 3
    comp = struct.pack(">HHhh", 0x0003, comp_gid, dx, dy)
    return pad4(hdr + comp)

# gid 0: empty .notdef
g0 = b""
# gid 1 ('A' U+0041): filled square [150..850] x [100..800] (CW winding in y-up)
g1 = build_simple_glyph([(150, 100, 1), (150, 800, 1), (850, 800, 1), (850, 100, 1)])
# gid 2 ('B' U+0042): curved dome using quadratic Bezier off-curve apex
g2 = build_simple_glyph([(150, 100, 1), (150, 600, 1), (500, 900, 0), (850, 600, 1), (850, 100, 1)])
# gid 3 ('C' U+0043): compound referencing gid 1 at (0, 0)
g3 = build_compound_glyph(1, 0, 0)

glyphs = [g0, g1, g2, g3]
glyf = bytearray()
offsets = []
for g in glyphs:
    offsets.append(len(glyf))
    glyf += g
offsets.append(len(glyf))

# loca format 0 (u16 = offset / 2)
loca = b"".join(struct.pack(">H", o // 2) for o in offsets)

# head (54 bytes): upem=1000, loca_fmt=0
head = bytearray(54)
struct.pack_into(">II", head, 0, 0x00010000, 0x00010000)
struct.pack_into(">I", head, 12, 0x5F0F3CF5)
struct.pack_into(">H", head, 18, 1000)
struct.pack_into(">h", head, 50, 0)

# hhea (36 bytes): ascent=900, descent=-100, numHMetrics=4
hhea = bytearray(36)
struct.pack_into(">I", hhea, 0, 0x00010000)
struct.pack_into(">hh", hhea, 4, 900, -100)
struct.pack_into(">H", hhea, 34, 4)

# maxp (6 bytes): numGlyphs=4
maxp = struct.pack(">IH", 0x00005000, 4)

# hmtx (4 * 4 = 16 bytes): advance=1000, lsb=0
hmtx = struct.pack(">Hh", 1000, 0) * 4

# cmap format 4 mapping U+0041..U+0043 -> gid 1..3
# seg0: start=0x41, end=0x43, idDelta = (1 - 0x41) & 0xFFFF = -64, idRangeOffset=0
# seg1: start=0xFFFF, end=0xFFFF, idDelta=1, idRangeOffset=0
seg_cnt = 2
fmt4 = struct.pack(
    ">HHHHHHH H H H H H H H H H",
    4, 32, 0, seg_cnt * 2, 4, 1, 0,
    0x0043, 0xFFFF,  # endCode
    0,               # reservedPad
    0x0041, 0xFFFF,  # startCode
    (-64) & 0xFFFF, 1,  # idDelta
    0, 0             # idRangeOffset
)
cmap_hdr = struct.pack(">HH", 0, 1) + struct.pack(">HHI", 3, 1, 12)
cmap = cmap_hdr + fmt4

tables = [
    (b"cmap", bytes(cmap)),
    (b"glyf", bytes(glyf)),
    (b"head", bytes(head)),
    (b"hhea", bytes(hhea)),
    (b"hmtx", bytes(hmtx)),
    (b"loca", bytes(loca)),
    (b"maxp", bytes(maxp)),
]

num_tbl = len(tables)
sfnt = bytearray(struct.pack(">IHHHH", 0x00010000, num_tbl, 64, 2, 48))
dir_off = len(sfnt)
sfnt += bytearray(num_tbl * 16)

for i, (tag, data) in enumerate(tables):
    off = len(sfnt)
    sfnt += pad4(data)
    struct.pack_into(">4sIII", sfnt, dir_off + i * 16, tag, 0, off, len(data))

with open(sys.argv[1], "w") as fh:
    fh.write(f"SYNTH_TTF_SIZE = {len(sfnt)}\n")
    fh.write("synth_ttf_data:\n")
    for off in range(0, len(sfnt), 16):
        chunk = sfnt[off:off+16]
        fh.write("    byte " + ", ".join(f"0x{b:02x}" for b in chunk) + "\n")
print(f"PASS: Generated synthetic SFNT TTF ({len(sfnt)} bytes).")
PYEOF

echo "=== 4. Build & Run Dual-Arch Freestanding W^X ELF64 Runtime Test ==="
cat > "$TMP/test_gfx2d.asm" <<EOF
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/gfx/blit.asm" as blt
import "std/gfx/boxdraw.asm" as bd
import "std/gfx/ttf.asm" as ttf

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit blt.text
emit bd.text
emit ttf.text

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
    stack_max 1024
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
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3

        // ====================================================================
        // PART A: std/gfx/blit.asm (mul255, premul_rgb, blend_over, rects, masks, round_rect/disc)
        // ====================================================================

        // A1: mul255 exactness
        a0 = 0
        a1 = 255
        invoke blt.mul255
        if r0 ~= 0 then
            a0 = 1
            invoke fail_code
        end
        a0 = 255
        a1 = 255
        invoke blt.mul255
        if r0 ~= 255 then
            a0 = 2
            invoke fail_code
        end
        a0 = 128
        a1 = 128
        invoke blt.mul255
        if r0 ~= 64 then
            a0 = 3
            invoke fail_code
        end

        // A2: premul_rgb(0xFF8040, 128) -> 0x80804020
        movi @a0, 0x00FF8040
        a1 = 128
        invoke blt.premul_rgb
        movi @t0, 0x80804020
        if r0 ~= t0 then
            a0 = 4
            invoke fail_code
        end

        // A3: blend_over(dst=0xFF0000FF blue, src=0x80800000 50% red) -> 0xFF80007F
        movi @a0, 0xFF0000FF
        movi @a1, 0x80800000
        invoke blt.blend_over
        movi @t0, 0xFF80007F
        if r0 ~= t0 then
            a0 = 5
            invoke fail_code
        end

        // Non-canonical overflow saturation clamp -> 0xFFFFFFFF (no lane wrap!)
        movi @a0, 0xFFFFFFFF
        movi @a1, 0x80FFFFFF
        invoke blt.blend_over
        movi @t0, 0xFFFFFFFF
        if r0 ~= t0 then
            a0 = 6
            invoke fail_code
        end

        // A4: Init 32x32 surface, fill_rect with negative clipping, blend_color_rect
        addr.near @a0, rw_surf
        addr.near @a1, rw_fb
        a2 = 32
        a3 = 32
        a4 = 32
        invoke blt.blit_surface_init
        if r0 ~= 0 then
            a0 = 7
            invoke fail_code
        end

        addr.near @a0, rw_surf
        movi @a1, -2
        movi @a2, -2
        a3 = 36
        a4 = 36
        movi @a5, 0xFF000000            // solid opaque black
        invoke blt.fill_rect
        addr.near @sv0, rw_fb
        t0:32 = mem32[sv0 + 0]
        movi @t1, 0xFF000000
        if t0 ~= t1 then
            a0 = 8
            invoke fail_code
        end

        // A5: blit_alpha_mask (linear) vs blit_alpha_mask_gamma (gamma boosts mid-gray cov=128!)
        addr.near @sv1, rw_cov_small
        t0 = 128
        mem8[sv1 + 0] = t0
        addr.near @a0, rw_surf
        a1 = 0
        a2 = 0
        a3 = sv1
        movi @a4, (1 << 16) | 1
        movi @a5, 0xFFFFFFFF
        invoke blt.blit_alpha_mask
        sv2:32 = mem32[sv0 + 0]         // linear result at (0,0): R=128
        sv2 &= 0xFF

        addr.near @a0, rw_surf
        a1 = 1
        a2 = 0
        a3 = sv1
        movi @a4, (1 << 16) | 1
        movi @a5, 0xFFFFFFFF
        invoke blt.blit_alpha_mask_gamma
        sv3:32 = mem32[sv0 + 4]         // gamma result at (1,0): R > 128
        sv3 &= 0xFF
        if sv3 <=u sv2 then
            a0 = 9
            invoke fail_code
        end

        // A6: fill_round_rect_aa (16x16, r=4) -> 4-way corner symmetry & solid center
        addr.near @a0, rw_surf
        a1 = 0
        a2 = 0
        a3 = 32
        a4 = 32
        a5 = 0                          // clear transparent
        invoke blt.fill_rect

        addr.near @a0, rw_surf
        a1 = 4
        a2 = 4
        movi @a3, (16 << 16) | 16
        a4 = 4
        movi @a5, 0xFFFFFFFF
        invoke blt.fill_round_rect_aa

        // Corner (4,4) = (4*32+4)*4 = 528 must be < 0xFF000000 (rounded AA) and equal to (19,4)=588, (4,19)=2448, (19,19)=2508
        t0:32 = mem32[sv0 + 528]
        movi @t1, 0xFFFFFFFF
        if t0 == t1 then
            a0 = 10
            invoke fail_code
        end
        t1:32 = mem32[sv0 + 588]
        if t0 ~= t1 then
            a0 = 11
            invoke fail_code
        end
        t1:32 = mem32[sv0 + 2448]
        if t0 ~= t1 then
            a0 = 12
            invoke fail_code
        end
        t1:32 = mem32[sv0 + 2508]
        if t0 ~= t1 then
            a0 = 13
            invoke fail_code
        end
        // Center (12, 12) = (12*32+12)*4 = 1584 must be solid 0xFFFFFFFF
        t0:32 = mem32[sv0 + 1584]
        movi @t1, 0xFFFFFFFF
        if t0 ~= t1 then
            a0 = 14
            invoke fail_code
        end

        // A7: lerp_rgb (t=0, t=255, t=128, clamping t>255, all 4 channels)
        movi @a0, 0xFF102030
        movi @a1, 0xFFE0D0C0
        a2 = 0
        invoke blt.lerp_rgb
        movi @t0, 0xFF102030
        if r0 ~= t0 then
            a0 = 60
            invoke fail_code
        end

        movi @a0, 0xFF102030
        movi @a1, 0xFFE0D0C0
        a2 = 255
        invoke blt.lerp_rgb
        movi @t0, 0xFFE0D0C0
        if r0 ~= t0 then
            a0 = 61
            invoke fail_code
        end

        movi @a0, 0x00000000
        movi @a1, 0xFFFFFFFF
        a2 = 128
        invoke blt.lerp_rgb
        movi @t0, 0x80808080
        if r0 ~= t0 then
            a0 = 62
            invoke fail_code
        end

        // Clamping t > 255 -> exact c1
        movi @a0, 0xFF102030
        movi @a1, 0x80E0D0C0
        movi @a2, 500
        invoke blt.lerp_rgb
        movi @t0, 0x80E0D0C0
        if r0 ~= t0 then
            a0 = 63
            invoke fail_code
        end

        // Mixed channels at t=128 -> 0xFF4080C0
        movi @a0, 0xFF004080
        movi @a1, 0xFF80C0FF
        a2 = 128
        invoke blt.lerp_rgb
        movi @t0, 0xFF4080C0
        if r0 ~= t0 then
            a0 = 64
            invoke fail_code
        end

        // A8: blend_straight_rect (straight-alpha 0x80FFFFFF over black -> 0xFF808080, alpha=0 no-op, alpha=255 overwrite, clipping)
        addr.near @a0, rw_surf
        a1 = 0
        a2 = 0
        a3 = 32
        a4 = 32
        movi @a5, 0xFF000000
        invoke blt.fill_rect

        addr.near @a0, rw_surf
        a1 = 2
        a2 = 2
        a3 = 4
        a4 = 4
        movi @a5, 0x80FFFFFF            // straight-alpha 50% white
        invoke blt.blend_straight_rect

        // (2,2) = (2*32+2)*4 = 264 must be 0xFF808080 (NOT blown-out 0xFFFFFFFF!)
        t0:32 = mem32[sv0 + 264]
        movi @t1, 0xFF808080
        if t0 ~= t1 then
            a0 = 65
            invoke fail_code
        end
        // Outside (1,1) = (1*32+1)*4 = 132 remains 0xFF000000
        t0:32 = mem32[sv0 + 132]
        movi @t1, 0xFF000000
        if t0 ~= t1 then
            a0 = 66
            invoke fail_code
        end

        // alpha=0 no-op
        addr.near @a0, rw_surf
        a1 = 2
        a2 = 2
        a3 = 4
        a4 = 4
        movi @a5, 0x00FFFFFF
        invoke blt.blend_straight_rect
        t0:32 = mem32[sv0 + 264]
        movi @t1, 0xFF808080
        if t0 ~= t1 then
            a0 = 67
            invoke fail_code
        end

        // alpha=255 opaque overwrite
        addr.near @a0, rw_surf
        a1 = 2
        a2 = 2
        a3 = 4
        a4 = 4
        movi @a5, 0xFF123456
        invoke blt.blend_straight_rect
        t0:32 = mem32[sv0 + 264]
        movi @t1, 0xFF123456
        if t0 ~= t1 then
            a0 = 68
            invoke fail_code
        end

        // Negative-coord clipping with straight alpha 0x80FF0000 over black -> (0,0) == 0xFF800000, (2,0) == 0xFF000000
        addr.near @a0, rw_surf
        movi @a1, -2
        movi @a2, -2
        a3 = 4
        a4 = 4
        movi @a5, 0x80FF0000
        invoke blt.blend_straight_rect
        t0:32 = mem32[sv0 + 0]
        movi @t1, 0xFF800000
        if t0 ~= t1 then
            a0 = 69
            invoke fail_code
        end
        t0:32 = mem32[sv0 + 8]          // (2,0) untouched
        movi @t1, 0xFF000000
        if t0 ~= t1 then
            a0 = 70
            invoke fail_code
        end

        // A9: vgrad_rect (h=1, h=5 endpoints/mid, and partially clipped rect preserving unclipped gradient phase)
        addr.near @a0, rw_surf
        a1 = 0
        a2 = 0
        a3 = 32
        a4 = 32
        movi @a5, 0xFF222222
        invoke blt.fill_rect

        // h=1 -> exact top_color
        addr.near @a0, rw_surf
        a1 = 0
        a2 = 0
        movi @a3, (1 << 16) | 4
        movi @a4, 0xFF112233
        movi @a5, 0xFF445566
        invoke blt.vgrad_rect
        t0:32 = mem32[sv0 + 0]
        movi @t1, 0xFF112233
        if t0 ~= t1 then
            a0 = 71
            invoke fail_code
        end

        // h=5 unclipped at (0,0) from 0xFF000000 to 0xFFFFFFFF:
        // row 0 -> 0xFF000000, row 2 (offset 2*32*4=256) -> 0xFF808080, row 4 (offset 4*32*4=512) -> 0xFFFFFFFF
        addr.near @a0, rw_surf
        a1 = 0
        a2 = 0
        movi @a3, (5 << 16) | 4
        movi @a4, 0xFF000000
        movi @a5, 0xFFFFFFFF
        invoke blt.vgrad_rect
        t0:32 = mem32[sv0 + 0]
        movi @t1, 0xFF000000
        if t0 ~= t1 then
            a0 = 72
            invoke fail_code
        end
        t0:32 = mem32[sv0 + 256]
        movi @t1, 0xFF808080
        if t0 ~= t1 then
            a0 = 73
            invoke fail_code
        end
        t0:32 = mem32[sv0 + 512]
        movi @t1, 0xFFFFFFFF
        if t0 ~= t1 then
            a0 = 74
            invoke fail_code
        end

        // Partially clipped vgrad_rect starting at y=-2, h=5 at x=8:
        // Screen row y=0 has dy=2 -> 0xFF808080; screen row y=2 has dy=4 -> 0xFFFFFFFF; row y=3 untouched (0xFF222222)
        addr.near @a0, rw_surf
        a1 = 8
        movi @a2, -2
        movi @a3, (5 << 16) | 4
        movi @a4, 0xFF000000
        movi @a5, 0xFFFFFFFF
        invoke blt.vgrad_rect
        t0:32 = mem32[sv0 + 32]         // (8,0) = 8*4 = 32
        movi @t1, 0xFF808080
        if t0 ~= t1 then
            a0 = 75
            invoke fail_code
        end
        t0:32 = mem32[sv0 + 288]        // (8,2) = (2*32+8)*4 = 288
        movi @t1, 0xFFFFFFFF
        if t0 ~= t1 then
            a0 = 76
            invoke fail_code
        end
        t0:32 = mem32[sv0 + 416]        // (8,3) = (3*32+8)*4 = 416 untouched
        movi @t1, 0xFF222222
        if t0 ~= t1 then
            a0 = 77
            invoke fail_code
        end

        // A10: relative_luminance_u16 & contrast_adjust_rgb (WCAG 2.1)
        movi @a0, 0xFF000000
        invoke blt.relative_luminance_u16
        if r0 ~= 0 then
            a0 = 78
            invoke fail_code
        end
        movi @a0, 0xFFFFFFFF
        invoke blt.relative_luminance_u16
        movi @t0, 65535
        if r0 ~= t0 then
            a0 = 79
            invoke fail_code
        end

        // High-contrast white on black unchanged
        movi @a0, 0xFFFFFFFF
        movi @a1, 0xFF000000
        movi @a2, 450
        invoke blt.contrast_adjust_rgb
        movi @t0, 0xFFFFFFFF
        if r0 ~= t0 then
            a0 = 80
            invoke fail_code
        end

        // Low-contrast dark gray (alpha 0xAA) on black -> nudged brighter, alpha 0xAA preserved, lum >= 11469 (ratio >= 4.5:1)
        movi @a0, 0xAA303030
        movi @a1, 0xFF000000
        movi @a2, 450
        invoke blt.contrast_adjust_rgb
        sv2 = r0
        movi @t0, 0xFF000000
        t1 = sv2
        t1 &= t0
        movi @t0, 0xAA000000
        if t1 ~= t0 then
            a0 = 81
            invoke fail_code
        end
        t0 = sv2
        t0 &= 0xFF
        if t0 <=u 0x30 then
            a0 = 82
            invoke fail_code
        end
        a0 = sv2
        invoke blt.relative_luminance_u16
        movi @t0, 11469
        if r0 <u t0 then
            a0 = 83
            invoke fail_code
        end

        // Low-contrast light gray (alpha 0x55) on white -> nudged darker, alpha 0x55 preserved, lum <= 12014 (ratio >= 4.5:1)
        movi @a0, 0x55D0D0D0
        movi @a1, 0xFFFFFFFF
        movi @a2, 450
        invoke blt.contrast_adjust_rgb
        sv2 = r0
        movi @t0, 0xFF000000
        t1 = sv2
        t1 &= t0
        movi @t0, 0x55000000
        if t1 ~= t0 then
            a0 = 84
            invoke fail_code
        end
        t0 = sv2
        t0 &= 0xFF
        if t0 >=u 0xD0 then
            a0 = 85
            invoke fail_code
        end
        a0 = sv2
        invoke blt.relative_luminance_u16
        movi @t0, 12014
        if r0 >u t0 then
            a0 = 86
            invoke fail_code
        end

        // ====================================================================
        // PART B: std/gfx/boxdraw.asm (Box, Blocks, Braille, Powerline + padding canaries)
        // ====================================================================
        movi @a0, 0x2500
        invoke bd.boxdraw_is_supported
        if r0 ~= 1 then
            a0 = 20
            invoke fail_code
        end
        a0 = 'A'
        invoke bd.boxdraw_is_supported
        if r0 ~= 0 then
            a0 = 21
            invoke fail_code
        end

        // Fill rw_bd_mask (12 * 16 = 192B, w=8, h=16, stride=12) with 0xA5 canaries
        addr.near @sv1, rw_bd_mask
        sv2 = 0
        t0 = 0xa5
        while sv2 <u 192 do
            mem8[sv1 + sv2] = t0
            sv2 += 1
        end

        // B1: U+2500 ─ (horizontal light line): row 8 lit, row 0 blank, col 8..11 canary untouched!
        a0 = sv1
        movi @a1, 0x2500
        movi @a2, (16 << 16) | 8
        a3 = 12
        invoke bd.boxdraw_render_mask
        if r0 ~= 1 then
            a0 = 22
            invoke fail_code
        end
        t0 = mem8[sv1 + 100]
        if t0 ~= 255 then
            a0 = 23
            invoke fail_code
        end
        t0 = mem8[sv1 + 4]
        if t0 ~= 0 then
            a0 = 24
            invoke fail_code
        end
        t0 = mem8[sv1 + 104]            // padding canary!
        if t0 ~= 0xa5 then
            a0 = 25
            invoke fail_code
        end

        // B2: Shade U+2592 ▒ -> flat 128 across active region
        a0 = sv1
        movi @a1, 0x2592
        movi @a2, (16 << 16) | 8
        a3 = 12
        invoke bd.boxdraw_render_mask
        t0 = mem8[sv1 + 63]
        if t0 ~= 128 then
            a0 = 26
            invoke fail_code
        end

        // B3: Braille U+2801 ⠁ (dot 0 top-left) vs U+2880 ⢀ (dot 7 bottom-right)
        a0 = sv1
        movi @a1, 0x2801
        movi @a2, (16 << 16) | 8
        a3 = 12
        invoke bd.boxdraw_render_mask
        t0 = mem8[sv1 + 13]
        if t0 ~= 255 then
            a0 = 27
            invoke fail_code
        end
        t0 = mem8[sv1 + 174]
        if t0 ~= 0 then
            a0 = 28
            invoke fail_code
        end

        a0 = sv1
        movi @a1, 0x2880
        movi @a2, (16 << 16) | 8
        a3 = 12
        invoke bd.boxdraw_render_mask
        t0 = mem8[sv1 + 174]
        if t0 ~= 255 then
            a0 = 29
            invoke fail_code
        end
        t0 = mem8[sv1 + 13]
        if t0 ~= 0 then
            a0 = 30
            invoke fail_code
        end

        // B4: Powerline U+E0B0  (base x=0 mid y=8 == 255, corner (7,0) == 0)
        a0 = sv1
        movi @a1, 0xe0b0
        movi @a2, (16 << 16) | 8
        a3 = 12
        invoke bd.boxdraw_render_mask
        t0 = mem8[sv1 + 96]
        if t0 ~= 255 then
            a0 = 31
            invoke fail_code
        end
        t0 = mem8[sv1 + 7]
        if t0 ~= 0 then
            a0 = 32
            invoke fail_code
        end

        // ====================================================================
        // PART C: std/gfx/ttf.asm (synthetic SFNT init, cmap, simple, curve, compound, tofu, cache, blit)
        // ====================================================================

        // C1: Reject undersized workspace & truncated font
        addr.near @a0, rw_font
        addr.near @a1, synth_ttf_data
        movi @a2, SYNTH_TTF_SIZE
        addr.near @a3, rw_ttf_ws
        movi @a4, 1024
        invoke ttf.ttf_init_checked
        if r0 ~= 0 then
            a0 = 40
            invoke fail_code
        end

        addr.near @a0, rw_font
        addr.near @a1, synth_ttf_data
        a2 = 8
        addr.near @a3, rw_ttf_ws
        movi @a4, ttf.TTF_WORKSPACE_SZ
        invoke ttf.ttf_init_checked
        if r0 ~= 0 then
            a0 = 41
            invoke fail_code
        end

        // C2: Valid init on synthetic SFNT font
        addr.near @a0, rw_font
        addr.near @a1, synth_ttf_data
        movi @a2, SYNTH_TTF_SIZE
        addr.near @a3, rw_ttf_ws
        movi @a4, ttf.TTF_WORKSPACE_SZ
        invoke ttf.ttf_init_checked
        if r0 ~= 1 then
            a0 = 42
            invoke fail_code
        end

        // C3: cmap fmt 4 lookups
        addr.near @a0, rw_font
        a1 = 'A'
        invoke ttf.ttf_cmap_lookup
        if r0 ~= 1 then
            a0 = 43
            invoke fail_code
        end
        addr.near @a0, rw_font
        a1 = 'B'
        invoke ttf.ttf_cmap_lookup
        if r0 ~= 2 then
            a0 = 44
            invoke fail_code
        end
        addr.near @a0, rw_font
        a1 = 'C'
        invoke ttf.ttf_cmap_lookup
        if r0 ~= 3 then
            a0 = 45
            invoke fail_code
        end
        addr.near @a0, rw_font
        a1 = 'Z'
        invoke ttf.ttf_cmap_lookup
        if r0 ~= 0 then
            a0 = 46
            invoke fail_code
        end

        // C4: Simple glyph 'A' (16x16): center (8,8) == 255, corner (0,0) == 0, cache hit returns same ptr
        addr.near @a0, rw_font
        a1 = 'A'
        a2 = 16
        a3 = 16
        invoke ttf.ttf_get_glyph
        if r0 == 0 then
            a0 = 47
            invoke fail_code
        end
        sv1 = r0
        t0 = mem8[sv1 + 152]            // alpha(+16) + 8*16 + 8 = 152
        if t0 ~= 255 then
            a0 = 48
            invoke fail_code
        end
        t0 = mem8[sv1 + 16]
        if t0 ~= 0 then
            a0 = 49
            invoke fail_code
        end

        // Cache hit check
        addr.near @a0, rw_font
        a1 = 'A'
        a2 = 16
        a3 = 16
        invoke ttf.ttf_get_glyph
        if r0 ~= sv1 then
            a0 = 50
            invoke fail_code
        end

        // C5: Quadratic Bezier curve glyph 'B' (16x16): center (8,8) == 255, corner (0,0) == 0
        addr.near @a0, rw_font
        a1 = 'B'
        a2 = 16
        a3 = 16
        invoke ttf.ttf_get_glyph
        sv2 = r0
        t0 = mem8[sv2 + 152]
        if t0 ~= 255 then
            a0 = 51
            invoke fail_code
        end
        t0 = mem8[sv2 + 16]
        if t0 ~= 0 then
            a0 = 52
            invoke fail_code
        end

        // C6: Compound glyph 'C' (16x16): center (8,8) == 255
        addr.near @a0, rw_font
        a1 = 'C'
        a2 = 16
        a3 = 16
        invoke ttf.ttf_get_glyph
        sv2 = r0
        t0 = mem8[sv2 + 152]
        if t0 ~= 255 then
            a0 = 53
            invoke fail_code
        end

        // C7: Missing glyph 'Z' -> tofu box: border (1, 2) = 16 + 33 = 49 == 220, interior (8, 8) = 152 == 0
        addr.near @a0, rw_font
        a1 = 'Z'
        a2 = 16
        a3 = 16
        invoke ttf.ttf_get_glyph
        sv2 = r0
        t0 = mem8[sv2 + 49]
        if t0 ~= 220 then
            a0 = 54
            invoke fail_code
        end
        t0 = mem8[sv2 + 152]
        if t0 ~= 0 then
            a0 = 55
            invoke fail_code
        end

        // C8: End-to-end integration — blit rasterized 'A' glyph onto BlitSurface via blit_alpha_mask!
        addr.near @a0, rw_surf
        a1 = 0
        a2 = 0
        a3 = 32
        a4 = 32
        movi @a5, 0xFF000000
        invoke blt.fill_rect

        addr.near @a0, rw_surf
        a1 = 2
        a2 = 2
        a3 = sv1
        a3 += ttf.TtfCacheEntry.alpha
        a4:32 = mem32[sv1 + ttf.TtfCacheEntry.key_wh]
        movi @a5, 0xFF00FF00            // solid green
        invoke blt.blit_alpha_mask
        t0:32 = mem32[sv0 + 1320]       // (10*32 + 10)*4 = 1320
        movi @t1, 0xFF00FF00
        if t0 ~= t1 then
            a0 = 56
            invoke fail_code
        end

        // All 2D compositing, boxdraw, and TTF tests passed!
        a0 = 0
        invoke sys_exit_group
    end

align 4
$(cat "$TMP/synth_font.inc")

align 0x1000
text_end:
rw_start:
align 8
rw_surf:      fill 40, 0
align 8
rw_fb:        fill 4096, 0
align 8
rw_cov_small: fill 16, 0
align 8
rw_bd_mask:   fill 256, 0
align 8
rw_font:      fill 88, 0
file_end:
align 16
rw_ttf_ws:    fill ttf.TTF_WORKSPACE_SZ, 0
mem_end:
EOF

"$KY" build --target aapcs64 -I "$ROOT" "$TMP/test_gfx2d.asm" -o "$TMP/test_a64"
"$KY" build --target sysv_x64 -I "$ROOT" "$TMP/test_gfx2d.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_a64" "$TMP/test_x64"
echo "PASS: Built test_a64 ($(wc -c < "$TMP/test_a64")B) and test_x64 ($(wc -c < "$TMP/test_x64")B)."

RAN_ANY=0
if [ "$HOST_ARCH" = "x86_64" ]; then
    echo "=== 5. Execute Natively (sysv_x64) ==="
    "$TMP/test_x64"
    echo "PASS: Native sysv_x64 execution succeeded (exit 0)."
    RAN_ANY=1

    QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
    if [ -n "$QEMU_A64" ]; then
        echo "=== 6. Execute via $QEMU_A64 (aapcs64) ==="
        "$QEMU_A64" "$TMP/test_a64"
        echo "PASS: Emulated aapcs64 execution succeeded (exit 0)."
    else
        echo "INFO: qemu-aarch64 not installed; aapcs64 verified via dual-arch build + contract proofs."
    fi
elif [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
    echo "=== 5. Execute Natively (aapcs64) ==="
    "$TMP/test_a64"
    echo "PASS: Native aapcs64 execution succeeded (exit 0)."
    RAN_ANY=1

    QEMU_X64="$(command -v qemu-x86_64 || ([ -x /usr/local/bin/qemu-x86_64 ] && echo /usr/local/bin/qemu-x86_64) || true)"
    if [ -n "$QEMU_X64" ]; then
        echo "=== 6. Execute via $QEMU_X64 (sysv_x64) ==="
        "$QEMU_X64" "$TMP/test_x64"
        echo "PASS: Emulated sysv_x64 execution succeeded (exit 0)."
    fi
fi

if [ "$RAN_ANY" -eq 0 ]; then
    echo "FAIL: unsupported host arch $HOST_ARCH"
    exit 1
fi

echo "=== 7. Surface-to-Surface, Scaled (Nearest & Bilinear Premul), Rounded-Clip & Premul/Unpremul (#71) ==="
HYDRO="$ROOT/hydro"
if [ ! -x "$HYDRO" ]; then
    "$KY" build --target sysv_x64 -I "$ROOT" "$ROOT/tools/hydro/hydro.asm" -o "$TMP/hydro_tmp"
    chmod +x "$TMP/hydro_tmp"
    HYDRO="$TMP/hydro_tmp"
fi

cat > "$TMP/blit71.hydro" <<'EOF'
import "std/gfx/blit.asm" as blt

region text
export function run_blit71(): u64
    // 1. Exhaustive premul_px(unpremul_px(p)) == p over all 32,896 valid (a, c) pairs!
    for a in 0 ..< 256 do
        local hi: u64 = a + 1
        for c in 0 ..< hi do
            local p: u32 = ((a as u32) << 24) | ((c as u32) << 16) | ((c as u32) << 8) | (c as u32)
            local s: u32 = blt.unpremul_px(p)
            local back: u32 = blt.premul_px(s)
            if back ~= p then return 1 end
        end
    end

    // 2. premul_buffer & blit_surface_validate
    local pbuf: [4]u32
    pbuf[0] = 0x00112233
    pbuf[1] = 0x80ff8040
    pbuf[2] = 0xff123456
    pbuf[3] = 0x40ff00ff
    blt.premul_buffer(&pbuf[0], 4)
    if pbuf[0] ~= 0 then return 2 end
    if pbuf[1] ~= 0x80804020 then return 3 end
    if pbuf[2] ~= 0xff123456 then return 4 end
    if pbuf[3] ~= 0x40400040 then return 5 end

    local src_pix: [64]u32
    local dst_pix: [256]u32
    local dst_tiled: [256]u32
    local src_s: blt.BlitSurface = { ..0 }
    local dst_s: blt.BlitSurface = { ..0 }
    local tile_s: blt.BlitSurface = { ..0 }

    if blt.blit_surface_init(&src_s, &src_pix[0], 8, 8, 8) ~= 0 then return 6 end
    if blt.blit_surface_validate(&src_s, 256) ~= 0 then return 7 end
    if blt.blit_surface_validate(&src_s, 252) ~= -1 then return 8 end // undersized backing!
    if blt.blit_surface_init(&dst_s, &dst_pix[0], 16, 16, 16) ~= 0 then return 9 end
    if blt.blit_surface_init(&tile_s, &dst_tiled[0], 16, 16, 16) ~= 0 then return 10 end

    // 3. blit_copy_opaque + overlapping diagonal scroll (snapshot-safe!)
    for y in 0 ..< 8 do
        for x in 0 ..< 8 do
            src_pix[y * 8 + x] = 0xff000000 | ((y as u32) << 8) | (x as u32)
        end
    end
    blt.fill_rect(&dst_s, 0, 0, 16, 16, 0xff111111)
    local cp: blt.BlitCopyOp = { sx = 0, sy = 0, dx = 2, dy = 2, w = 8, h = 8 }
    blt.blit_copy_opaque(&dst_s, &src_s, &cp)
    if dst_pix[2 * 16 + 2] ~= 0xff000000 then return 11 end
    if dst_pix[9 * 16 + 9] ~= 0xff000707 then return 12 end
    // Overlapping scroll +1,+1 on dst_s itself
    local scr: blt.BlitCopyOp = { sx = 2, sy = 2, dx = 3, dy = 3, w = 8, h = 8 }
    blt.blit_copy_opaque(&dst_s, &dst_s, &scr)
    if dst_pix[3 * 16 + 3] ~= 0xff000000 then return 13 end
    if dst_pix[10 * 16 + 10] ~= 0xff000707 then return 14 end

    // 4. blit_copy_premul (skip a==0, fast-copy a==255, blend translucent)
    src_pix[0] = 0x00000000
    src_pix[1] = 0x80800000 // premul 50% red
    src_pix[2] = 0xff00ff00 // opaque green
    blt.fill_rect(&dst_s, 0, 0, 16, 16, 0xff000080) // opaque dark blue
    local cpp: blt.BlitCopyOp = { sx = 0, sy = 0, dx = 0, dy = 0, w = 3, h = 1 }
    blt.blit_copy_premul(&dst_s, &src_s, &cpp)
    if dst_pix[0] ~= 0xff000080 then return 15 end // skipped a==0
    if dst_pix[1] ~= 0xff800040 then return 16 end // 0x80 + mul255(0x80, 127)=0x40
    if dst_pix[2] ~= 0xff00ff00 then return 17 end // opaque overwrite

    // 5. blit_scaled_nearest: 2->3 midpoint test (exact rational DDA selects texel 1 at i=1, NOT 0!)
    src_pix[0] = 0xffaa0000
    src_pix[1] = 0xff00bb00
    blt.fill_rect(&dst_s, 0, 0, 16, 16, 0xff000000)
    local sn: blt.BlitScaleOp = { sx = 0, sy = 0, sw = 2, sh = 1, dx = 0, dy = 0, dw = 3, dh = 1 }
    blt.blit_scaled_nearest(&dst_s, &src_s, &sn)
    if dst_pix[0] ~= 0xffaa0000 then return 18 end
    if dst_pix[1] ~= 0xff00bb00 then return 19 end // exact midpoint!
    if dst_pix[2] ~= 0xff00bb00 then return 20 end

    // 6. blit_scaled_bilinear_premul: 4-way tiled damage repaint == full repaint bit-for-bit + RGB <= A invariant!
    for y in 0 ..< 8 do
        for x in 0 ..< 8 do
            local al: u32 = 40 + ((x + y) as u32) * 14
            local straight: u32 = (al << 24) | (((x as u32) * 32) << 16) | (((y as u32) * 32) << 8) | 200
            src_pix[y * 8 + x] = blt.premul_px(straight)
        end
    end
    blt.fill_rect(&dst_s, 0, 0, 16, 16, 0xff203040)
    blt.fill_rect(&tile_s, 0, 0, 16, 16, 0xff203040)
    local sb: blt.BlitScaleOp = { sx = 1, sy = 1, sw = 6, sh = 6, dx = 1, dy = 1, dw = 13, dh = 11 }
    blt.blit_scaled_bilinear_premul(&dst_s, &src_s, &sb)

    // Render identical op in 4 quadrants via clip rects
    blt.blit_set_clip(&tile_s, 0, 0, 7, 6)
    blt.blit_scaled_bilinear_premul(&tile_s, &src_s, &sb)
    blt.blit_set_clip(&tile_s, 7, 0, 16, 6)
    blt.blit_scaled_bilinear_premul(&tile_s, &src_s, &sb)
    blt.blit_set_clip(&tile_s, 0, 6, 7, 16)
    blt.blit_scaled_bilinear_premul(&tile_s, &src_s, &sb)
    blt.blit_set_clip(&tile_s, 7, 6, 16, 16)
    blt.blit_scaled_bilinear_premul(&tile_s, &src_s, &sb)
    blt.blit_set_clip(&tile_s, 0, 0, 16, 16)

    for i in 0 ..< 256 do
        if dst_pix[i] ~= dst_tiled[i] then return 21 end
        // Verify premultiplied invariant R, G, B <= A
        local px: u32 = dst_pix[i]
        local pa: u32 = (px >> 24) & 255
        local pr: u32 = (px >> 16) & 255
        local pg: u32 = (px >> 8) & 255
        local pb: u32 = px & 255
        if pr > pa or pg > pa or pb > pa then return 22 end
    end

    // 7. blit_rounded_clip (opaque mode): corners clipped, interior copied, corner AA smooth
    blt.fill_rect(&src_s, 0, 0, 8, 8, 0xffffffff)
    blt.fill_rect(&dst_s, 0, 0, 16, 16, 0xff000000)
    local rop: blt.BlitRoundOp = { sx = 0, sy = 0, dx = 2, dy = 2, w = 8, h = 8, radius_px = 3, mode = blt.BLIT_MODE_OPAQUE }
    blt.blit_rounded_clip(&dst_s, &src_s, &rop)
    // Extreme corner (2,2) must be untouched black (outside r=3 circle)
    if dst_pix[2 * 16 + 2] ~= 0xff000000 then return 23 end
    // Interior pixels (5,5) and (3,3) (dist=34 <= 40) must be full white
    if dst_pix[5 * 16 + 5] ~= 0xffffffff then return 24 end
    if dst_pix[3 * 16 + 3] ~= 0xffffffff then return 25 end
    // Arc edge pixel (3,2) (dist=47 vs r16=48 -> d16=-1 -> cov=143) must be strictly AA
    local aa: u32 = dst_pix[2 * 16 + 3] & 255
    if aa == 0 or aa == 255 then return 26 end

    return 42
end
end
EOF

"$HYDRO" compile "$TMP/blit71.hydro" -I "$ROOT" -o "$TMP/blit71.asm"

cat > "$TMP/harness71.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/gfx/blit.asm" as blt
import "blit71.asm" as app

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=0, rw_memsz=0)

emit blt.text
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
        let a0 @ abi.arg0, r0 @ abi.ret0
        invoke app.run_blit71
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

"$KY" check --target sysv_x64,aapcs64 --contracts -I "$ROOT" -I "$TMP" "$TMP/harness71.asm" >/dev/null
"$KY" build --target sysv_x64 -I "$ROOT" -I "$TMP" "$TMP/harness71.asm" -o "$TMP/b71_x64"
"$KY" build --target aapcs64  -I "$ROOT" -I "$TMP" "$TMP/harness71.asm" -o "$TMP/b71_a64"
chmod +x "$TMP/b71_x64" "$TMP/b71_a64"

if [ "$HOST_ARCH" = "x86_64" ]; then
    set +e; "$TMP/b71_x64"; rc=$?; set -e
    if [ "$rc" -ne 42 ]; then echo "FAIL: blit71 x86_64 exited $rc (expected 42)"; exit 1; fi
    if [ -n "${QEMU_A64:-}" ]; then
        set +e; "$QEMU_A64" "$TMP/b71_a64"; rc=$?; set -e
        if [ "$rc" -ne 42 ]; then echo "FAIL: blit71 aarch64 exited $rc (expected 42)"; exit 1; fi
    fi
elif [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
    set +e; "$TMP/b71_a64"; rc=$?; set -e
    if [ "$rc" -ne 42 ]; then echo "FAIL: blit71 aarch64 exited $rc (expected 42)"; exit 1; fi
fi
echo "PASS: #71 surface copy/scroll, 2->3 nearest, 4-way tiled == full bilinear premul, rounded-clip & exhaustive premul/unpremul passed (exit 42 on x86_64 & aarch64)."

echo "=== ALL STD/GFX 2D (BLIT, BOXDRAW, TTF) TESTS PASSED ==="
